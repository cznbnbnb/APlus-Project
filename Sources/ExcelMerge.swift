import Foundation

struct ExcelEdit {
    let id:Int
    let title:String
    let key:String
    let original:String
    let current:String
    let value:String
    var conflict:Bool
    var name:String {
        if key == "asof" { return "统计日" }
        if key == "earliest" { return "最早开始日" }
        return Column(rawValue:key)?.label ?? key
    }
    var object:[String:Any] {
        ["id":id,"title":title,"field":key,"base":original,"current":current,"value":value,"conflict":conflict]
    }
}

struct ExcelMerge {
    let changes:[ExcelEdit]
    let skipped:[Int]
    let plan:Plan
    var defaults:Set<Int> { Set(changes.indices.filter { !changes[$0].conflict }) }

    init(_ sheet:ImportSheet,file:URL,plan:Plan,bytes:Data? = nil) throws {
        self.plan = plan
        guard let digest = sheet.exportDigest,let header = sheet.header else {
            throw Issue("请使用 APlus Project 2.2 或更高版本导出的原始工作簿。缺少导出版本时只能导入为新计划。")
        }
        let keys = sheet.keys.filter { $0 != "-" }
        try require(keys.contains("fixedId") && keys.count == Set(keys).count,"固定 ID 缺失或列重复，无法回填。")
        let source = try Library().exportBase(digest,file:file,current:plan,bytes:bytes)
        let old = try Schedule(source), local = try Schedule(plan)
        var seen = Set<Int>(), changes = [ExcelEdit](), skipped = [Int]()
        for line in sheet.lines.dropFirst(header+1) {
            var fields = Fields()
            for (i,key) in sheet.keys.enumerated() where key != "-" {
                let cell = line.cells.indices.contains(i) ? line.cells[i]:""
                fields[key] = key == "note" ? cell:cell.clean
            }
            guard let id = Int(fields["fixedId"] ?? ""),id>0,seen.insert(id).inserted else {
                throw Issue("第 \(line.number) 行固定 ID 无效或重复，不能按行号猜测。")
            }
            guard let a = old.outline.index[id],let b = local.outline.index[id] else { skipped.append(id); continue }
            let before = source.tasks[a], now = plan.tasks[b]
            var originals = before.inputs, currents = now.inputs
            originals["earliest"] = originals["start"]
            currents["earliest"] = currents["start"]
            originals["start"] = old.dates[id]!.start.description
            originals["end"] = old.dates[id]!.end.description
            currents["start"] = local.dates[id]!.start.description
            currents["end"] = local.dates[id]!.end.description
            if let label = old.pendingLabel(id) { originals["start"] = label; originals["end"] = "" }
            if let label = local.pendingLabel(id) { currents["start"] = label; currents["end"] = "" }
            if before.unknownProgress { originals["progress"] = "待估" }
            if now.unknownProgress { currents["progress"] = "待估" }
            var additional = [String]()
            if let schema = source.fields {
                for col in schema.columns {
                    guard let current = plan.fields?.columns.first(where:{ $0.id==col.id }) else { continue }
                    originals[col.id] = col.display(before.values?[col.id] ?? [])
                    currents[col.id] = current.display(now.values?[col.id] ?? [])
                    additional.append(col.id)
                }
                originals["status"] = source.statusText(before)
                currents["status"] = plan.statusText(now)
                additional.append("status")
            }
            let startIndex = changes.count
            for key in ["title","owner","phase","duration","start","end","pred","progress","note","earliest","remaining","asof","actual"]+additional {
                guard let raw = fields[key] else { continue }
                if key == "progress",before.unknownProgress,raw == "待估" { continue }
                if let label = old.pendingLabel(id) {
                    if key == "start",raw == label { continue }
                    if key == "end",raw.isEmpty { continue }
                }
                let value:String
                switch key {
                case "start","end","earliest","actual","asof":
                    value = raw.isEmpty || raw == "自动" || raw == "auto" ? (key == "earliest" || key == "start" ? "auto":""):try importedDay(raw,excel1904:sheet.excel1904).description
                case "progress","duration","remaining":
                    value = key == "remaining" && raw.isEmpty ? "":String(try importedNumber(raw,progress:key == "progress"))
                case "pred":
                    // Only the exported order gives meaning to a visible predecessor number.
                    value = try old.outline.resolve(raw).map(\.description).joined(separator:", ")
                default: value = raw
                }
                let initial = originals[key]!, current = currents[key]!
                if value == initial || value == current { continue }
                let startConflict = key == "start" && before.start != now.start
                let durationConflict = key == "end" && (before.duration != now.duration || before.start != now.start)
                changes.append(ExcelEdit(id:id,title:now.title,key:key,original:initial,current:current,value:value,
                                         conflict:initial != current || startConflict || durationConflict))
            }
            // A completion also clears an in-progress estimate. Surface every
            // related input in the checklist instead of silently changing it.
            let row = Dictionary(uniqueKeysWithValues:changes[startIndex...].map { ($0.key,$0.value) })
            if row["progress"] == "100" || row["actual"]?.isEmpty == false {
                for (key,value) in [("progress","100"),("remaining",""),("asof","")] where row[key] == nil && currents[key] != value {
                    changes.append(ExcelEdit(id:id,title:now.title,key:key,original:originals[key]!,current:currents[key]!,value:value,
                                             conflict:originals[key] != currents[key]))
                }
                let execution = ["progress","remaining","asof","actual"]
                if changes[startIndex...].contains(where:{ $0.conflict && execution.contains($0.key) }) {
                    for i in startIndex..<changes.count where execution.contains(changes[i].key) { changes[i].conflict = true }
                }
            }
        }
        self.changes = changes; self.skipped = skipped
    }

    func applying(_ indices:Set<Int>) throws -> Plan {
        var result = plan, edits = [Int:Fields]()
        for i in changes.indices where indices.contains(i) {
            let cell = changes[i], key = cell.key == "earliest" ? "start":cell.key
            try require(edits[cell.id]?[key] == nil || edits[cell.id]?[key] == cell.value,"#\(cell.id) 开始日与最早开始日重复修改，请保留一个。")
            edits[cell.id,default:[:]][key] = cell.value
        }
        var finishes = [Int:String]()
        for (index,t) in plan.tasks.enumerated() {
            guard var fields = edits[t.id] else { continue }
            finishes[t.id] = fields.removeValue(forKey:"end")
            if let phase = fields.removeValue(forKey:"phase") {
                // Let the full outline check all phase changes together, with no
                // automatic edits to unchecked or absent child rows.
                result.tasks[index].phase = phase
            }
            if fields["remaining"]?.isEmpty == false && fields["asof"] == nil {
                guard let day = t.asOf else { throw Issue("#\(t.id) 新增剩余工期时需一并选取统计日。") }
                fields["asof"] = day.description
            }
            if fields["asof"] == "" { fields["asof"] = nil; try require(fields["remaining"] == "","清空统计日时请一并清空剩余工期。") }
            try result.change("update",id:t.id,fields:fields)
            let changed = result.tasks[index]
            for key in ["progress","remaining","asof","actual"] where edits[t.id]?[key] == nil && edits[t.id]?["status"] == nil {
                try require(changed.inputs[key] == t.inputs[key],"#\(t.id) 完工进度、实际日期和剩余工期互相关联，请一起勾选相关改动。")
            }
        }
        if !finishes.isEmpty {
            let ordered = try Schedule(result).order
            for id in ordered {
                guard let end = finishes[id] else { continue }
                if edits[id]?["duration"] != nil {
                    try require(try Schedule(result).dates[id]?.end.description == end,"#\(id) 新工期和结束日不一致，请二选一。")
                } else { try result.change("update",id:id,fields:["end":end]) }
            }
        }
        _ = try Schedule(result)
        return result
    }
}

#if os(macOS)
import Cocoa
import UniformTypeIdentifiers

extension Planner {
    func mergeExcel(_ selected:URL? = nil) {
        guard let url else { board.flash("请先保存当前项目再回填"); return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension:"xlsx") ?? .spreadsheet]
        panel.title = "选择导出后填写的 Excel 工作簿"
        guard let file = selected ?? (panel.runModal() == .OK ? panel.url:nil) else { return }
        do {
            let book = try ImportBook(file)
            let merge = try ExcelMerge(book.read(book.sheets.firstIndex(of:"项目计划") ?? 0),file:url,plan:plan,bytes:trial == nil && !dirty ? original:nil)
            let changes = merge.changes
            guard !changes.isEmpty else { board.flash("没有待回填的格子，跳过 \(merge.skipped.count) 个未匹配 ID"); return }
            var chosen = merge.defaults
            let f = Form("Excel 增量回填",495,width:942,accept:"应用所选")
            defer { f.dispose() }
            f.caption("仅列出有变化的格子    ·    双击一行切换采用    ·    冲突默认保留本机    ·    跳过 \(merge.skipped.count) 个未匹配 ID",22,16,891)
            let grid = DataGrid(f,Rect(x:20,y:53,width:902,height:309),label:"Excel 三方差异")
            grid.table.allowsMultipleSelection = true
            let info = f.caption("",22,379,888)
            var candidate:Plan?
            func preview() {
                let selection = grid.table.selectedRowIndexes
                grid.display([("采用",53),("任务",173),("字段",93),("导出时",164),("本机",163),("Excel",169),("状态",66)],changes.enumerated().map { i,c in
                    [chosen.contains(i) ? "✓":"—","#\(c.id) "+c.title,c.name,c.original,c.current,c.value,c.conflict ? "冲突":"变化"]
                })
                grid.table.selectRowIndexes(selection,byExtendingSelection:false)
                do {
                    let next = try merge.applying(chosen)
                    let delta = try Impact(plan,next,after:Schedule(next),before:schedule)
                    info.stringValue = "采用 \(chosen.count) / \(changes.count) 格    ·    联动 \(delta.followers) 项    ·    \(delta.delivery)"
                    info.textColor = Ink.sub; f.ok.isEnabled = next != plan; candidate = next
                } catch {
                    info.stringValue = error.localizedDescription; info.textColor = Ink.risk
                    f.ok.isEnabled = false; candidate = nil
                }
                info.toolTip = info.stringValue
            }
            grid.onOpen = { i in
                if !chosen.insert(i).inserted { chosen.remove(i) }
                preview()
            }
            defer { grid.onOpen = nil }
            f.button("采用 Excel",15,448,125) { chosen.formUnion(grid.table.selectedRowIndexes); preview() }
            f.button("保留本机",145,448,111) { chosen.subtract(grid.table.selectedRowIndexes); preview() }
            f.button("仅无冲突项",262,448,126) { chosen = merge.defaults; preview() }
            preview()
            if f.run(),let candidate { try apply(candidate,source:"Excel 回填",summary:"回填 \(chosen.count) 格",force:true) }
        } catch { problem(error) }
    }
}
#endif
