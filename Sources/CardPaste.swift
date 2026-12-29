import Foundation

struct CardPasteOption:Encodable {
    let key:String
    let title:String
}
struct CardPasteMapping:Encodable {
    let header:Bool
    let columns:[String]
    let samples:[String]
    let count:Int
    let options:[CardPasteOption]
}
struct CardPasteRow:Encodable {
    let id:Int
    let title:String
    let detail:String
}
struct CardPastePreview {
    let edits:[PlanEdit]
    let proposed:ProposedEdit
    let rows:[CardPasteRow]
    let summary:String
    let reopen:[Int]
}

extension Plan {
    private func pasteSource(_ text:String,preferred:String) throws -> (CardPasteMapping,[InputLine]) {
        // Preserve blank spreadsheet rows so lower values keep their selected task.
        let sheet = try ImportSheet.delimited(text,name:"工作台",separator:"\t",keepBlankRows:true)
        let lines = sheet.lines
        guard let first = lines.first, lines.contains(where:{ $0.cells.contains { !$0.clean.isEmpty } }) else {
            throw Issue("请先复制任务文字或表格中的内容。")
        }
        let width = lines.map { $0.cells.count }.max()!
        let samples = first.cells + Array(repeating:"",count:width-first.cells.count)
        var options:[CardPasteOption] = [
            .init(key:"",title:"忽略"),.init(key:"title",title:"任务名称"),.init(key:"owner",title:"负责人"),
            .init(key:"status",title:"状态"),.init(key:"phase",title:agile ? "迭代":"阶段"),
            .init(key:"priority",title:"优先级"),.init(key:"progress",title:"进度"),.init(key:"due",title:"交期"),
            .init(key:"blocked",title:"受阻原因"),.init(key:"note",title:"备注")
        ]
        options += (fields?.columns ?? []).map { CardPasteOption(key:$0.id,title:$0.name) }
        let keys = Set(options.map(\.key))
        var aliases = ImportSheet.names
        for (key,label) in fields?.names ?? [:] where keys.contains(key) {
            aliases[ImportSheet.normalized(label)] = key
        }
        for item in options where !item.key.isEmpty {
            aliases[ImportSheet.normalized(item.title)] = item.key
            aliases[ImportSheet.normalized(item.key)] = item.key
        }
        for alias in ["迭代","迭代名","sprint"] { aliases[alias] = "phase" }
        var columns = samples.map { aliases[ImportSheet.normalized($0)] ?? "" }
        if !columns.contains("title"),sheet.header == 0,let index = sheet.keys.firstIndex(of:"title") {
            columns[index] = "title"
        }
        if sheet.header == 0 {
            for i in columns.indices where columns[i] == "progress" && sheet.keys[i] == "status" {
                columns[i] = "status"
            }
        }
        // A single "受阻" is a status value, not a column label.
        let known = columns.filter { !$0.isEmpty }
        let header = lines.count > 1 && (known.count >= 2 || columns.contains("title") ||
            (width == 1 && !known.isEmpty && samples[0].clean != "受阻"))
        if header {
            var used = Set<String>()
            for i in columns.indices where !keys.contains(columns[i]) || !used.insert(columns[i]).inserted {
                columns[i] = ""
            }
        } else {
            columns = Array(repeating:"",count:width)
            columns[0] = !preferred.isEmpty && keys.contains(preferred) ? preferred:"title"
        }
        return (CardPasteMapping(header:header,columns:columns,samples:samples,count:lines.count,options:options),lines)
    }

    func cardPasteMapping(_ text:String,preferred:String = "title") throws -> CardPasteMapping {
        try pasteSource(text,preferred:preferred).0
    }

    func cardPaste(_ text:String,ids:[Int] = [],columns:[String]? = nil,header:Bool? = nil,defaults:Fields = [:]) throws -> CardPastePreview {
        let (mapping,source) = try pasteSource(text,preferred:"title")
        let keys = columns ?? mapping.columns
        let selected = keys.filter { !$0.isEmpty }
        let allowed = Set(mapping.options.map(\.key)).subtracting([""])
        try require(keys.count == mapping.columns.count,"映射列数与剪贴板不一致，请重新粘贴。")
        try require(!selected.isEmpty && Set(selected).isSubset(of:allowed),"请为至少一列选择有效字段。")
        try require(selected.count == Set(selected).count,"同一字段只能选择一次，请忽略重复列。")
        let adding = ids.isEmpty
        if adding {
            try require(selected.contains("title"),"新增卡片需要选择任务名称列。")
            try require(Set(defaults.keys).isSubset(of:allowed),"新增卡片的预填字段无效。")
        }
        let lines = source.dropFirst((header ?? mapping.header) ? 1:0)
        try require(!lines.isEmpty,"表头下面没有可粘贴的内容。")
        try require(adding || lines.count == 1 || lines.count == ids.count,
                    "已选 \(ids.count) 张卡片，请粘贴一行统一填写，或按当前顺序粘贴 \(ids.count) 行。")
        try require(Set(ids).count == ids.count,"每张卡片只能选择一次。")
        let before = try Schedule(self)
        var edits = [PlanEdit](), reopen = [Int]()
        let count = adding ? lines.count:ids.count
        for i in 0..<count {
            let line = lines[lines.startIndex + (lines.count == 1 ? 0:i)]
            var patch = Fields(), unknownProgress = false
            do {
                for (key,raw) in zip(keys,line.cells) where !key.isEmpty && !raw.clean.isEmpty {
                    let text = raw.clean
                    switch key {
                    case "due": patch[key] = try importedDay(text,excel1904:false).description
                    case "status": patch[key] = fields?.statusKey(forLabel:text) ?? text
                    case "progress":
                        if text == "待估" { unknownProgress = true; patch[key] = "0" }
                        else { patch[key] = try String(importedNumber(text,progress:true)) }
                    case "note": patch[key] = raw
                    default: patch[key] = text
                    }
                }
                if unknownProgress && patch["status"] == nil { patch["status"] = "进行中" }
                if adding {
                    if line.cells.allSatisfy({ $0.clean.isEmpty }) { continue }
                    try require(patch["title"] != nil,"请填写任务名称。")
                    var fields = defaults
                    if patch["progress"] != nil,let status = fields["status"],KanbanLane(rawValue:status) != nil {
                        fields["status"] = nil
                    }
                    fields.merge(patch) { _,new in new }
                    edits.append(PlanEdit(op:"add",fields:fields))
                } else {
                    let id = ids[i]
                    guard let index = before.outline.index[id] else { throw Issue("找不到任务 #\(id)，请重新选择。") }
                    if patch.isEmpty { continue }
                    let task = tasks[index]
                    if patch["status"] == "受阻" && task.blocked != nil && patch["blocked"] == nil { patch["status"] = nil }
                    if task.actual != nil && (patch["status"] != nil || patch["progress"] != nil) {
                        // Run the same status aliases and progress rules as a normal edit.
                        // Clear the real date only if this would genuinely reopen the task.
                        var probe = task
                        probe.actual = nil
                        if let fields { try fields.edit(&probe,patch) } else { try probe.track(patch) }
                        if probe.progress < 100 {
                            patch["actual"] = "auto"
                            reopen.append(id)
                        }
                    }
                    edits.append(PlanEdit(op:"update",id:id,fields:patch))
                }
            } catch { throw Issue("第 \(line.number) 行 · \(error.localizedDescription)") }
        }
        try require(!edits.isEmpty,"没有可写入的内容，空白格会保留原值。")
        let proposed = try applying(edits,references:before.outline), next = proposed.plan
        let after = try Schedule(next)
        let impact = try Impact(self,next,after:after,before:before,direct:Set(proposed.ids))
        let changes = Dictionary(grouping:impact.changes,by:\.id)
        let targets = Set(proposed.ids)
        let related = impact.updated.filter { !targets.contains($0) }
        var rows = [CardPasteRow]()
        for id in proposed.ids + related {
            let task = next.tasks[after.outline.index[id]!]
            var parts = [String]()
            if adding {
                let values = task.inputs
                for option in mapping.options where !option.key.isEmpty && option.key != "title" {
                    let value:String
                    switch option.key {
                    case "status": value = next.statusText(task)
                    case "progress": value = task.progress == 0 ? "":task.progressText
                    default:
                        if let field = next.fields?.columns.first(where:{ $0.id == option.key }) {
                            value = field.display(task.values?[option.key] ?? [])
                        } else { value = values[option.key] ?? "" }
                    }
                    if !value.isEmpty { parts.append(option.title+" "+value) }
                }
            } else {
                for change in changes[id] ?? [] {
                    parts.append(change.field+" "+(change.before.isEmpty ? "—":change.before)+" → "+(change.after.isEmpty ? "清空":change.after))
                }
                if !targets.contains(id) { parts.insert("联动",at:0) }
            }
            if !parts.isEmpty { rows.append(CardPasteRow(id:id,title:task.title,detail:parts.joined(separator:" · "))) }
        }
        try require(!rows.isEmpty,"粘贴内容与原值相同。")
        var summary = (adding ? "新增 ":"更新 ") + "\(rows.count-related.count) 张卡片"
        if !related.isEmpty { summary += " · 联动 \(related.count) 项" }
        if !reopen.isEmpty { summary += " · 将清除 \(reopen.count) 个实际完工日" }
        return CardPastePreview(edits:edits,proposed:proposed,rows:rows,summary:summary,reopen:reopen)
    }
}
