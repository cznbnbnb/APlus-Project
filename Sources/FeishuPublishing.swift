import Foundation
import CryptoKit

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

    func publish(to destination:FeishuSync.Destination,from account:Data,using sync:FeishuSync,preferBase:Bool = false) throws
        -> (binding:FeishuBinding,written:Bool,file:URL) {
        // Share the app's one-at-a-time publishing rule with CLI processes. Do not lock the plan.
        let folder = Library.root.appendingPathComponent("Feishu",isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let fd = Darwin.open(folder.path,O_RDONLY)
        guard fd>=0 else { throw FeishuFailure.configuration }
        defer { Darwin.close(fd) }
        guard flock(fd,LOCK_EX|LOCK_NB)==0 else {
            throw Issue("另一窗口或 Agent 正在同步飞书。请等本次完成后再试。",code:"feishu_busy")
        }
        let library = try Library()
        guard try library.feishu(for:library.projectFile(project)) == binding else {
            throw Issue("飞书绑定已发生变化，请重新核对目标。",code:"feishu_binding_changed")
        }
        if case .reconnect = destination,let binding {
            guard binding.accountDigest == account else { throw FeishuFailure.confirmAccount }
            try require(binding.pendingRemoval == nil,"请先处理上次替换的原表，再重新关联。")
        }
        var sync = sync; sync.fileTitle = title
        let receipt = try sync.send(plan,schedule:schedule,to:destination,from:account,preferBase:preferBase)
        var verified = receipt.binding
        verified.sourceDigest = Data(SHA256.hash(data:bytes))
        verified.accountDigest = account
        let file = try library.projectFile(project)
        try library.bindFeishu(verified,for:file)
        return (verified,receipt.written,file)
    }
}
