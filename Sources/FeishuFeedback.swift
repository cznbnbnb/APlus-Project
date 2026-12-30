import Foundation

// Compare with the exact local revision last published. Never infer identity from today's row order.
struct FeishuFeedback {
    let plan:Plan
    let differences:[[String]]
    let reviewed:FeishuBinding

    init(_ remote:[[String]],binding:FeishuBinding,base:Plan,current:Plan) throws {
        let published = try Schedule(base)
        var original = Array(FeishuOutline(base,published).tasks.dropFirst())
        var digest = try FeishuTable.fingerprint([FeishuTable.headers]+original)
        if digest != binding.digest && !published.childPhases.isEmpty {
            original = try FeishuTable(base.scheduleBeforePhaseRollup(),legacyOutline:published.outline).rows
            if binding.isBase {
                for i in original.indices { original[i][8] = base.statusText(base.tasks[i]) }
            }
            digest = try FeishuTable.fingerprint([FeishuTable.headers]+original)
        }
        try require(digest==binding.digest,
                    "上次同步的内容与本地历史不一致，无法自动核对。")
        try require(remote.first==FeishuTable.headers && remote.count==original.count+1,"云表的表头或行数已改变。")
        let local = try Schedule(current)
        let localRows = Array(FeishuOutline(current,local).tasks.dropFirst())
        let allowed = [2:"owner",7:"progress",8:"status",10:"note"]
        // Base has already verified the unique fixed IDs. A colleague's
        // feedback follows that ID even when the displayed order is damaged.
        let byID = binding.isBase ? Dictionary(uniqueKeysWithValues:remote.dropFirst().map { ($0[15],$0) }) : [:]
        var changes = [[String]](), result = current
        for (i,old) in original.enumerated() {
            var row = remote[i+1]
            if binding.isBase {
                guard let record = byID[old[15]] else {
                    throw Issue("飞书中找不到「\(base.tasks[i].title)」的固定 ID，请检查原表。")
                }
                row = record
                let indent = min(8,max(1,Int(row[14]) ?? 1)-1)
                if row[1] == String(repeating:"　",count:indent)+base.tasks[i].title { row[1] = old[1] }
                for j in FeishuOutline.structureColumns where j<row.count { row[j] = old[j] }
            }
            guard row != old else { continue }
            let id = base.tasks[i].id
            guard let k = local.outline.index[id] else { throw Issue("飞书修改了本机已移除的任务 #\(id)。") }
            let now = localRows[k], task = current.tasks[k], title = "#\(id) "+task.title
            var fields = Fields()
            for j in old.indices where row[j] != old[j] {
                let name = FeishuTable.headers[j]
                guard let key = allowed[j] else {
                    throw Issue("飞书第 \(i+2) 行的「\(name)」有改动。仅支持回填责任人、进度、状态和任务描述。")
                }
                if row[j]==now[j] { continue }
                if (j==7 || j==8) && local.isPhase(id) {
                    throw Issue("「\(title)」现在是阶段，进度由子任务汇总。请在飞书中调整子任务，保留阶段原来的进度和状态。")
                }
                try require(now[j]==old[j],"「\(title)」的\(name)在两边都被修改了。")
                fields[key] = row[j]
            }
            guard !fields.isEmpty else { continue }
            if fields["progress"] != nil || fields["status"] != nil {
                let before = base.tasks[i]
                try require(now[7]==old[7] && now[8]==old[8] && before.actual==task.actual &&
                            before.blocked==task.blocked && before.remaining==task.remaining && before.asOf==task.asOf,
                            "「\(title)」的执行情况在两边都被修改了。")
                if let value = fields["progress"] {
                    try require(value.hasSuffix("%") && Int(value.dropLast()) != nil,"请在飞书第 \(i+2) 行填写 0% 到 100% 的整数百分比。")
                }
            }
            if let status = fields["status"] { fields["status"] = base.fields?.statusKey(forLabel:status) ?? status }
            try result.change("update",id:id,fields:fields,deferProgress:true)
            let after = result.tasks[k]
            for (field,oldValue,newValue) in [
                ("责任人",task.owner,after.owner),("进度",task.progressText,after.progressText),
                ("状态",current.statusText(task),result.statusText(after)),("任务描述",task.note,after.note),
                ("受阻原因",task.blocked ?? "",after.blocked ?? ""),
                ("剩余工期",task.remaining.map(String.init) ?? "",after.remaining.map(String.init) ?? ""),
                ("统计日",task.asOf?.description ?? "",after.asOf?.description ?? "")
            ] where oldValue != newValue {
                changes.append([title,field,oldValue.isEmpty ? "—":oldValue,newValue.isEmpty ? "—":newValue])
            }
        }
        try result.validateProgress(from:current)
        _ = try Schedule(result)
        var checked = binding
        checked.digest = try FeishuTable.fingerprint(remote)
        plan = result; differences = changes; reviewed = checked
    }

#if os(macOS)
    func preview() -> Form {
        let form = Form("飞书回填确认",424,width:748,accept:"合并并同步")
        form.caption("飞书反馈会更新下列 \(differences.count) 个格子，包含联动变化。其他本机修改保留。",22,16,704)
        let grid = DataGrid(form,Rect(x:20,y:50,width:708,height:278),label:"本机与飞书差异",height:42)
        grid.display([("任务",190),("字段",98),("本机",190),("合并后",202)],differences)
        form.caption("确认后先保存本机版本，再同步完整计划。取消不会改动两边的内容。",22,344,704,hint:true)
        return form
    }
#endif
}
