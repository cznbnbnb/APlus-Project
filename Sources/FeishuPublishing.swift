import Foundation
#if os(macOS)
import CryptoKit
#endif

// A window and a command both send exactly the captured document, even if editing continues.
struct FeishuSnapshot {
    let project:Int
    let plan:Plan
    let schedule:Schedule
    let bytes:Data
    let binding:FeishuBinding?
    let title:String

    init(file:URL,plan:Plan,schedule:Schedule,bytes:Data,library:Library) throws {
        project = try library.projectID(for:file)
        binding = try library.feishu(for:file)
        title = Library.isDraft(file) ? (plan.edition?.name(plan.name) ?? plan.name):file.deletingPathExtension().lastPathComponent
        self.plan = plan; self.schedule = schedule; self.bytes = bytes
    }

    private func withBinding<T>(_ action:(Library) throws -> T) throws -> T {
        // Share the app's one-at-a-time publishing rule with CLI processes. Do not lock the plan.
        let folder = Library.root.appendingPathComponent("Feishu",isDirectory:true)
#if os(Windows)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        guard let mutex = acquireLock("feishu-"+folder.path.lowercased(),wait:false) else {
            throw Issue("另一窗口或 Agent 正在同步飞书。请等本次完成后再试。",code:"feishu_busy")
        }
        defer { releaseLock(mutex) }
#else
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let fd = Darwin.open(folder.path,O_RDONLY)
        guard fd>=0 else { throw FeishuFailure.configuration }
        defer { Darwin.close(fd) }
        guard flock(fd,LOCK_EX|LOCK_NB)==0 else {
            throw Issue("另一窗口或 Agent 正在同步飞书。请等本次完成后再试。",code:"feishu_busy")
        }
#endif
        let library = try Library()
        guard try library.feishu(for:library.projectFile(project)) == binding else {
            throw Issue("飞书绑定已发生变化，请重新核对目标。",code:"feishu_binding_changed")
        }
        return try action(library)
    }

    func reviewPeople(using sync:FeishuSync) throws -> String {
        try withBinding { library in
            guard var current = binding,current.isBase else { throw Issue("请先绑定飞书多维表格。") }
            let resolved = try sync.resolveMembers(plan.tasks,previous:current.members ?? [:],
                                                    saved:current.peopleChoices ?? [:],review:true)
            if resolved.groups.isEmpty {
                return resolved.members.values.contains { !$0.pending.isEmpty } ?
                    "暂时没有可选的同名人员，仍有姓名待匹配":"当前项目没有重名责任人"
            }
            guard resolved.choices != (current.peopleChoices ?? [:]) else { return "已保留原来的人员选择" }
            current.peopleChoices = resolved.choices.isEmpty ? nil:resolved.choices
            current.peopleNeedSync = true
            try library.bindFeishu(current,for:library.projectFile(project))
            return "已保存本机选择，下次同步时生效"
        }
    }

    func publish(to destination:FeishuSync.Destination,from account:Data,using sync:FeishuSync,preferBase:Bool = false) throws
        -> (binding:FeishuBinding,written:Bool,file:URL) {
        try withBinding { library in
            switch destination {
            case .reconnect,.appendTable:
                if let binding {
                    guard binding.accountDigest == account else { throw FeishuFailure.confirmAccount }
                    try require(binding.pendingRemoval == nil,"请先处理上次替换的原表，再关联其他表。")
                }
            default: break
            }
            var sync = sync; sync.fileTitle = title
            if binding?.accountDigest == account { sync.savedPeople = binding?.peopleChoices ?? [:] }
            let digest = Data(SHA256.hash(data:bytes))
            if let old = binding,old.isBase,let source = old.sourceDigest,source != digest {
                sync.matchesHistory = { remote,people in
                    let file = try library.projectFile(project)
                    versions: for n in try library.syncVersions(of:project,from:source,before:digest) {
                        let version = try library.scheduledVersion(n,of:file)
                        let tasks = version.plan.tasks
                        guard tasks.count==remote.count else { continue }
                        // A local reassignment after a partial upload must not
                        // invalidate a person verified in the previous receipt.
                        var owners = [String:FeishuMembers]()
                        for task in tasks where !task.owner.clean.isEmpty {
                            let key = String(task.id)
                            guard let row = remote[key],let member = [old.members?[key],people[key]].compactMap({ $0 }).first(where:{
                                $0.text==task.owner && $0.ids==row.people && $0.pending==row.pending
                            }) else { continue versions }
                            owners[key] = member
                        }
                        let candidate = FeishuOutline(version.plan,version.schedule,members:owners)
                        if candidate.taskContent==remote { return true }
                    }
                    return false
                }
            }
            let receipt = try sync.send(plan,schedule:schedule,to:destination,from:account,preferBase:preferBase,priorBinding:binding)
            var verified = receipt.binding
            verified.sourceDigest = digest
            verified.accountDigest = account
            let file = try library.projectFile(project)
            try library.bindFeishu(verified,for:file)
            return (verified,receipt.written,file)
        }
    }
}
