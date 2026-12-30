import Foundation

let syncHelp = """
aplus-project sync --status
aplus-project sync --tables URL
aplus-project sync FILE --unbind [--dry-run] [--if-match REVISION]
aplus-project sync FILE [--status | --dry-run] [--if-match REVISION]
    [--new | --to URL | --reconnect URL | --append-to URL] [--base] [--replace-sheet] [--allow-empty]

首次发布新建并绑定云表，后续同步原表。带阶段、子任务或责任人的计划自动使用飞书多维表格。
--status 查询应用内登录状态，指定项目时也返回绑定与本地是否有新版本，不检查云端改动。
--tables URL 只读列出多维表格里的数据表、记录数和独立链接，不读取任务，不更改绑定。
--unbind 只解除本机绑定，不登录、不联网，保留项目和原云表。下次同步请先核对目标。
--dry-run 只在本地预览目标、行数、字段和所需确认。正式同步才核对账号、远端改动和回读结果。
--new 另建云表并改绑。--to URL 在指定文件中新增专用表并改绑，保留已有表。--base 强制使用多维表格。
--reconnect URL 只读核对已有多维表格。与本地一致才恢复绑定，不新建或写入云表。
--append-to URL 明确选择 --tables 返回的单张数据表链接，保留原有记录，补列并追加本项目。
后续直接 sync FILE 更新本项目记录。不要把 --to 当作 --append-to 使用。
--replace-sheet 明确允许使用升级后的多维表格替换原普通工作表。--allow-empty 允许清空已绑定的任务。
同名责任人会复用当前项目和账号已确认的选择。未确认的姓名保留待匹配，右键应用内云朵可管理同名责任人。
使用应用内的飞书登录。成功时 synced 为 true，url 为云表链接，written 表示是否实际写入。
"""

extension FeishuFailure {
    var commandIssue:Issue {
        let code:String
        switch self {
        case .signedOut: code = "signed_out"
        case .confirmAccount: return Issue("登录账号与上次同步不同，请在应用内核对绑定。",code:"feishu_account_mismatch")
        case .scope: code = "scope"
        case .access: code = "access"
        case .missingBook: code = "missing_book"
        case .missingSheet: code = "missing_sheet"
        case .hiddenSheet: code = "hidden_sheet"
        case .network: code = "network"
        case .unavailable: code = "unavailable"
        case .configuration: code = "configuration"
        case .component: code = "component"
        }
        return Issue(localizedDescription,code:"feishu_"+code)
    }
}

func syncCommand(_ args:[String],account:() throws -> FeishuAccount?,using sync:FeishuSync,feedbackDigest:String? = nil) throws -> SheetJSON {
    if args.first=="--tables" {
        guard args.count==2 else { throw Issue(syncHelp) }
        guard try account()?.ready == true else { throw FeishuFailure.signedOut }
        let directory = try sync.tableDirectory(args[1])
        var result = try JSONSerialization.jsonObject(with:JSONEncoder().encode(directory)) as! SheetJSON
        result["ok"] = true; result["written"] = false; result["synced"] = false
        return result
    }
    let status = args == ["--status"]
    guard let first = args.first,status || !first.hasPrefix("--") else { throw Issue(syncHelp) }
    let f = try arguments(Array(args.dropFirst()),flags:["status","new","base","replace-sheet","allow-empty","unbind"])
    try checkKeys(f,["status","dry-run","new","to","reconnect","append-to","base","replace-sheet","allow-empty","if-match","unbind"])
    let checking = status || f["status"] != nil, dry = f["dry-run"] != nil
    if checking { try checkKeys(f,["status","if-match"]) }
    if f["unbind"] != nil { try checkKeys(f,["unbind","dry-run","if-match"]) }
    try require(["new","to","reconnect","append-to"].filter { f[$0] != nil }.count <= 1,"--new、--to、--reconnect 与 --append-to 只能选一个。")
    if f["reconnect"] != nil { try checkKeys(f,["reconnect","dry-run","if-match","base"]) }
    if f["append-to"] != nil { try checkKeys(f,["append-to","dry-run","if-match","base"]) }
    var result:SheetJSON = ["ok":true,"synced":false,"written":false,"dryRun":dry]
    var user:FeishuAccount?
    if checking {
        user = try account()
        result["loggedIn"] = user?.ready == true
        if let user { result["account"] = user.name }
        if status { return result }
    }
    let file = fileURL(first), bytes = try Data(contentsOf:file)
    let revision = bytes.projectRevision
    if let expected = f["if-match"],expected != revision { throw Issue.staleProject }
    let (plan,schedule) = try readScheduledPlan(bytes)
    let indexed = FileManager.default.fileExists(atPath:Library.root.appendingPathComponent("library.sqlite3").path)
    let library = indexed ? try Library():nil
    let previous = try library?.feishu(for:file)
    result["file"] = file.path; result["name"] = plan.name; result["revision"] = revision
    result["count"] = plan.tasks.count; result["bound"] = previous != nil
    if let previous {
        if let user { result["accountMatches"] = user.digest == previous.accountDigest }
        result["lastSynced"] = ISO8601DateFormatter().string(from:previous.synced)
        result["boundType"] = previous.isBase ? "base":"sheets"
        result["boundURL"] = previous.link?.absoluteString
        result["pendingRemoval"] = previous.pendingRemoval != nil
        let last = previous.sourceDigest?.map { String(format:"%02x",$0) }.joined()
        result["lastRevision"] = last
        result["rememberedPeopleCount"] = previous.peopleChoices?.count ?? 0
        result["peopleChanged"] = previous.peopleNeedSync == true
        result["localChanged"] = previous.peopleNeedSync == true || last != revision || previous.localTitle.map { $0 != (Library.isDraft(file) ? (plan.edition?.name(plan.name) ?? plan.name):file.deletingPathExtension().lastPathComponent) } == true
        result["warnings"] = previous.syncWarnings
    }
    if checking { return result }
    if f["unbind"] != nil {
        let changed = previous != nil
        if changed && !dry { try library?.bindFeishu(nil,for:file) }
        result["action"] = "unbind"; result["scope"] = "local"
        result["changed"] = changed; result["saved"] = changed && !dry
        result["bound"] = dry && changed
        result["previousURL"] = result.removeValue(forKey:"boundURL")
        return result
    }

    let current = f["new"] == nil && f["to"] == nil && f["reconnect"] == nil && f["append-to"] == nil ? previous:nil
    let base = f["append-to"] != nil || f["reconnect"] != nil || plan.prefersBase || current?.isBase == true || f["base"] != nil || f["to"]?.contains("/base/") == true
    let upgrade = current?.isBase == false && base
    let cleanup = current?.pendingRemoval != nil
    let clearing = plan.tasks.isEmpty && (current?.count ?? 0)>0
    let destination:FeishuSync.Destination
    if let raw = f["reconnect"] {
        _ = try FeishuBinding.bookURL(raw,base:true)
        result["target"] = raw
        result["action"] = "reconnect"; destination = .reconnect(raw)
    } else if let raw = f["append-to"] {
        _ = try FeishuBinding.bookURL(raw,base:true)
        let query = URLComponents(string:raw.clean)?.queryItems?.filter { $0.name=="table" } ?? []
        guard query.count==1,query[0].value?.isEmpty == false else {
            throw Issue("必须指定一张数据表。请用 sync --tables 查看可选链接。",code:"feishu_table_required")
        }
        result["target"] = raw
        result["action"] = "append_table"; destination = .appendTable(raw)
    } else if let raw = f["to"] {
        let url = try FeishuBinding.bookURL(raw,base:base)
        result["target"] = url
        result["action"] = "new_table"; destination = .newSheet(url)
    } else if let current {
        result["target"] = current.link?.absoluteString
        result["action"] = upgrade ? "replace_sheet":"update"; destination = .update(current)
    } else { result["action"] = "new_book"; destination = .newBook }
    try require(current != nil || !plan.tasks.isEmpty,"空计划无法新建飞书云表。")
    try require(f["replace-sheet"] == nil || upgrade || cleanup,"当前目标没有要替换的普通表格。")
    result["type"] = base ? "base":"sheets"
    result["hierarchy"] = plan.hasTaskHierarchy
    if dry {
        var required = [String]()
        if (upgrade || cleanup) && f["replace-sheet"] == nil { required.append("--replace-sheet") }
        if clearing && f["allow-empty"] == nil { required.append("--allow-empty") }
        result["requiredFlags"] = required
        result["remoteChecked"] = false
        result["changesBinding"] = current == nil || upgrade
        if base {
            let outline = FeishuOutline(plan,schedule)
            var fields = outline.fields.compactMap { $0["name"] as? String }
            if plan.hasTaskHierarchy { fields.append(FeishuOutline.parent) }
            result["fields"] = fields; result["recordCount"] = outline.lines.count
            result["ownerLookup"] = plan.hasOwners
            result["fieldDefinitions"] = outline.fields
            result["cloudTitle"] = Library.isDraft(file) ? (plan.edition?.name(plan.name) ?? plan.name):file.deletingPathExtension().lastPathComponent
        } else {
            result["fields"] = FeishuTable(schedule).usedColumns.map { FeishuTable.headers[$0] }
            result["recordCount"] = plan.tasks.count
        }
        return result
    }
    if (upgrade || cleanup) && f["replace-sheet"] == nil {
        throw Issue("原表需要替换或清理。确认移除原表后使用 --replace-sheet。也可以 --new 保留原表并改绑。",code:"feishu_replace_required")
    }
    if clearing && f["allow-empty"] == nil {
        throw Issue("空计划会移除云表中的任务，确认后使用 --allow-empty。",code:"feishu_empty_plan")
    }
    guard let user = try account(),user.ready else {
        throw Issue("请先在 APlus Project 的「飞书登录与退出」中登录。",code:"feishu_signed_out")
    }
    if let current,current.accountDigest != user.digest { throw FeishuFailure.confirmAccount }
    let index = try library ?? Library()
    // An independently copied .aproj may not yet have a local library entry.
    if previous == nil { try index.opened(plan,end:schedule.end,file:file,bytes:bytes) }
    let snapshot = try FeishuSnapshot(file:file,plan:plan,schedule:schedule,bytes:bytes,library:index)
    guard snapshot.binding == previous else { throw Issue("飞书绑定已变化，请重新核对。",code:"feishu_binding_changed") }
    let receipt:(binding:FeishuBinding,written:Bool,file:URL)
    var published=bytes
    do {
        receipt=try snapshot.publish(to:destination,from:user.digest,using:sync,preferBase:base)
    } catch let conflict as FeishuConflict {
        guard let token=feedbackDigest,let remote=conflict.remote,let old=current,let hash=old.sourceDigest else {throw conflict}
        let prior=try index.exportBase(hash,file:file,current:plan,bytes:bytes)
        let feedback=try FeishuFeedback(remote,binding:old,base:prior,current:plan)
        let digest=feedback.reviewed.digest.base64EncodedString()
        if token != digest {
            result["feedback"]=feedback.differences
            result["reviewDigest"]=digest
            return result
        }
        let calculated=try Schedule(feedback.plan)
        published=try index.save(feedback.plan,end:calculated.end,to:file,expected:bytes,source:"飞书",summary:"合并云端反馈")
        let updated=try FeishuSnapshot(file:file,plan:feedback.plan,schedule:calculated,bytes:published,library:index)
        guard updated.binding == old else {throw Issue("同步目标已改变，请重新确认。")}
        receipt=try updated.publish(to:.update(feedback.reviewed),from:user.digest,using:sync,preferBase:base)
    }
    var binding = receipt.binding
    result["synced"] = true; result["written"] = receipt.written
    result["bound"] = true; result["url"] = binding.link?.absoluteString
    result["boundURL"] = binding.link?.absoluteString
    result["boundType"] = binding.isBase ? "base":"sheets"
    result["lastRevision"] = published.projectRevision
    result["peopleChanged"] = false
    result["rememberedPeopleCount"] = binding.peopleChoices?.count ?? 0
    result["lastSynced"] = ISO8601DateFormatter().string(from:binding.synced)
    result["file"] = receipt.file.path; result["table"] = binding.name
    result["localChanged"] = (try? Data(contentsOf:receipt.file)) != published
    result["pendingOwnerIDs"] = plan.tasks.compactMap { task in
        binding.members?[String(task.id)]?.pending.isEmpty == false ? task.id:nil
    }
    result["warnings"] = binding.syncWarnings
    result["pendingOwners"] = plan.tasks.compactMap { task -> SheetJSON? in
        guard let member = binding.members?[String(task.id)],!member.pending.isEmpty else { return nil }
        return ["id":task.id,"title":task.title,"pending":member.pending,"reasons":member.reasons ?? [:],"matchedCount":member.ids.count]
    }
    if let old = binding.pendingRemoval {
        do {
            try sync.removeOriginal(old)
            binding.pendingRemoval = nil
            try index.bindFeishu(binding,for:receipt.file)
        } catch {
            // Publication was verified and saved. A retry must use this link, not create a second copy.
            result["pendingRemoval"] = true
            result["warning"] = "已同步，新表已绑定，原表移除待确认。"+error.localizedDescription
            return result
        }
    }
    result["pendingRemoval"] = false
    return result
}
