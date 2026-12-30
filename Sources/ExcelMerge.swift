import Foundation

struct ExcelEdit {
    let id:Int
    let title:String
    let key:String
    let original:String
    let current:String
    let value:String
    var conflict:Bool
    var derived = false
    var warning:String?
    var name:String {
        if key == "start" && derived { return "倒推开始日" }
        if key == "due" { return "目标日" }
        if key == "blocked" { return "受阻原因" }
        if key == "asof" { return "统计日" }
        if key == "earliest" { return "最早开始日" }
        return Column(rawValue:key)?.label ?? key
    }
    var object:[String:Any] {
        var data:[String:Any] = ["id":id,"title":title,"field":key,"base":original,"current":current,"value":value,"conflict":conflict,"derived":derived]
        data["warning"] = warning
        return data
    }
}

struct ExcelMerge {
    private(set) var changes:[ExcelEdit]
    let skipped:[Int]
    let plan:Plan
    let linked:[Set<Int>]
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
        // An untouched pre-2.16.3 sheet can show a different date on every
        // successor of a phase. Compare against the dates the recipient saw.
        var printed = old
        if !old.childPhases.isEmpty,let column = sheet.keys.firstIndex(of:"fixedId"),
           let phase = sheet.lines.dropFirst(header+1).first(where:{ line in
               guard line.cells.indices.contains(column),let id = Int(line.cells[column].clean) else { return false }
               return old.isPhase(id)
           }) {
            let cell = sheet.keys.firstIndex(of:"extension").flatMap { phase.cells.indices.contains($0) ? phase.cells[$0]:nil }
            let options = try cell.flatMap { $0.isEmpty ? nil:try JSONDecoder().decode(WorkbookOptions.self,from:Data($0.utf8)) }
            if options?.phaseTask == nil { printed = try source.scheduleBeforePhaseRollup() }
        }
        let sourceColumns = Dictionary(uniqueKeysWithValues:(source.fields?.columns ?? []).map { ($0.id,$0) })
        let localColumns = Dictionary(uniqueKeysWithValues:(plan.fields?.columns ?? []).map { ($0.id,$0) })
        let additional = source.fields?.columns.map(\.id) ?? []
        let execution:Set<String> = ["status","progress","remaining","asof","actual","blocked"]
        let dates:Set<String> = ["start","duration","end","earliest","pred"]
        var seen = Set<Int>(), changes = [ExcelEdit](), skipped = [Int](), linked = [Set<Int>]()
        for line in sheet.lines.dropFirst(header+1) {
            var fields = Fields(), errors = Fields()
            for (i,key) in sheet.keys.enumerated() where key != "-" {
                let cell = line.cells.indices.contains(i) ? line.cells[i]:""
                fields[key] = key == "note" || sourceColumns[key]?.kind == .text ? cell:cell.clean
                errors[key] = line.errors[i]
            }
            if let error = errors["fixedId"] { throw Issue(error+" 无法核对固定 ID。") }
            guard let id = Int(fields["fixedId"] ?? ""),id>0,seen.insert(id).inserted else {
                throw Issue("第 \(line.number) 行固定 ID 无效或重复，不能按行号猜测。")
            }
            guard let a = old.outline.index[id],let b = local.outline.index[id] else { skipped.append(id); continue }
            let before = source.tasks[a], now = plan.tasks[b]
            var originals = before.inputs, currents = now.inputs
            originals["earliest"] = before.start?.description ?? "auto"
            currents["earliest"] = now.start?.description ?? "auto"
            originals["start"] = printed.dates[id]!.start.description
            originals["end"] = printed.dates[id]!.end.description
            currents["start"] = local.dates[id]!.start.description
            currents["end"] = local.dates[id]!.end.description
            if let label = printed.pendingLabel(id) { originals["start"] = label; originals["end"] = "" }
            if let label = local.pendingLabel(id) { currents["start"] = label; currents["end"] = "" }
            originals["status"] = source.statusText(before)
            currents["status"] = plan.statusText(now)
            for (key,column) in sourceColumns {
                originals[key] = column.display(before.values?[key] ?? [])
                currents[key] = localColumns[key]?.display(now.values?[key] ?? []) ?? "列已移除"
            }
            let startIndex = changes.count
            let phase = old.isPhase(id) || local.isPhase(id)
            for key in ["title","owner","phase","duration","start","end","pred","progress","status","note","earliest","remaining","asof","actual","due","blocked"]+additional {
                // Never turn a displayed rollup or its empty cells into edits
                // to the saved task, including after it has been dissolved.
                if phase && key != "title" && key != "phase" { continue }
                guard let raw = fields[key] else { continue }
                let initial = originals[key]!, current = currents[key]!
                let name = sourceColumns[key]?.name ?? Column(rawValue:key)?.label ?? sheet.heading(sheet.keys.firstIndex(of:key)!)
                if let error = errors[key] {
                    changes.append(ExcelEdit(id:id,title:now.title,key:key,original:initial,current:current,value:raw,
                                             conflict:true,warning:"#\(id)「\(name)」\(error)"))
                    continue
                }
                if key == "progress",before.unknownProgress,raw == "待估" { continue }
                if let label = printed.pendingLabel(id) {
                    if key == "start",raw == label { continue }
                    if key == "end",raw.isEmpty { continue }
                }
                let value:String
                do {
                    switch key {
                    case "start","end","earliest","actual","asof","due":
                        value = raw.isEmpty || raw == "自动" || raw == "auto" ? (key == "earliest" || key == "start" ? "auto":""):try importedDay(raw,excel1904:sheet.excel1904).description
                        try require(key != "end" || !value.isEmpty,"结束日期由工期和开始日期确定，不能单独清空。")
                    case "progress","duration","remaining":
                        value = key == "remaining" && raw.isEmpty ? "":String(try importedNumber(raw,progress:key == "progress"))
                    case "pred":
                        // Only the exported order gives meaning to a visible predecessor number.
                        value = try old.outline.resolve(raw).map(\.description).joined(separator:", ")
                    default: value = raw
                    }
                } catch {
                    changes.append(ExcelEdit(id:id,title:now.title,key:key,original:initial,current:current,value:raw,
                                             conflict:true,warning:"#\(id)「\(name)」\(error.localizedDescription) 请核对后重新填表。"))
                    continue
                }
                if value == initial { continue }
                // The origin of a returned label is the exported schema. If it
                // now resolves to a different ID, never redirect that response.
                var warning:String?
                if key == "status" {
                    let sent = source.fields?.statusKey(forLabel:value) ?? value
                    let received = plan.fields?.statusKey(forLabel:value) ?? value
                    if sent != received {
                        warning = "#\(id)「状态」的「\(value)」已改名或对应其他选项，请按最新状态重新填表。"
                    }
                } else if let col = sourceColumns[key] {
                    if let cur = localColumns[key],cur.kind == col.kind {
                        if cur.kind != .text {
                            for part in value.parts {
                                let oldID = col.options.first { $0.id == part || $0.name == part }?.id
                                guard let option = cur.options.first(where:{ $0.id == part || $0.name == part }),
                                      option.id == oldID,option.disabled != true || now.values?[key]?.contains(option.id) == true else {
                                    warning = "#\(id)「\(name)」的「\(part)」已变更或不可用，请重新导出并核对选项。"
                                    break
                                }
                            }
                        }
                    } else { warning = "#\(id)「\(name)」已移除或类型改变，请核对最新项目的列。" }
                }
                if value == current && warning == nil { continue }
                let startConflict = key == "start" && before.start != now.start
                let durationConflict = key == "end" && (before.duration != now.duration || before.start != now.start)
                let choicesChanged = sourceColumns[key] != nil && before.values?[key] != now.values?[key]
                changes.append(ExcelEdit(id:id,title:now.title,key:key,original:initial,current:current,value:value,
                                         conflict:warning != nil || initial != current || startConflict || durationConflict || choicesChanged,
                                         warning:warning))
            }
            // Derive side effects using the same status names and business fields as the editor.
            guard startIndex < changes.count else { continue }
            let row = Dictionary(uniqueKeysWithValues:changes[startIndex...].map { ($0.key,$0.value) })
            if !execution.isDisjoint(with:row.keys) {
                var group = Set((startIndex..<changes.count).filter { execution.contains(changes[$0].key) })
                if !group.contains(where:{ changes[$0].warning != nil }) {
                    var probe = now
                    var patch = row.filter { execution.contains($0.key) }
                    do {
                        try Self.trackingFields(&patch,for:now,schema:plan.fields)
                        if let schema = plan.fields { try schema.edit(&probe,patch) } else { try probe.track(patch) }
                        var after = probe.inputs
                        after["status"] = plan.statusText(probe)
                        for key in ["status","progress","remaining","asof","blocked"] where row[key] == nil && currents[key] != after[key] {
                            group.insert(changes.count)
                            changes.append(ExcelEdit(id:id,title:now.title,key:key,original:originals[key]!,current:currents[key]!,
                                                     value:after[key]!,conflict:originals[key] != currents[key],derived:true))
                        }
                    } catch {
                        // A stale status may contradict an actual finish added locally.
                        // Keep the local execution data and still offer independent cells.
                        for index in group {
                            changes[index].conflict = true
                            changes[index].warning = "#\(id)「\(changes[index].name)」\(error.localizedDescription) 请核对本机执行记录后重新填表。"
                        }
                    }
                }
                if group.count > 1 { linked.append(group) }
            }
            // A pending row has no real start. Show the start calculated from the submitted
            // finish and duration in the preview instead of skipping the selected finish.
            let dateCells = Set((startIndex..<changes.count).filter { dates.contains(changes[$0].key) })
            if dateCells.contains(where:{ changes[$0].warning != nil }) {
                // Without all requested dates the other edits could schedule
                // this row against a duration or predecessor the user replaced.
                if dateCells.count > 1 { linked.append(dateCells) }
            } else if let end = row["end"], now.unscheduled == true, row["start"] == nil, row["earliest"] == nil {
                let duration = row["duration"].flatMap(Int.init) ?? now.duration
                let day = try now.calendar(plan.calendar).shift(Day(end),by:-max(0,duration-1))
                changes.append(ExcelEdit(id:id,title:now.title,key:"start",original:originals["start"]!,
                                         current:currents["start"]!,value:day.description,conflict:false,derived:true))
                linked.append(Set((startIndex..<changes.count).filter { ["start","duration","end"].contains(changes[$0].key) }))
            }
        }
        self.changes = changes; self.skipped = skipped; self.linked = linked
        for group in linked where group.contains(where:{ changes[$0].conflict }) {
            let warning = group.sorted().compactMap { changes[$0].warning }.first
            for i in group {
                self.changes[i].conflict = true
                if self.changes[i].warning == nil { self.changes[i].warning = warning }
            }
        }
        // The visible start is a scheduled date, whereas the input used by
        // change() is only a lower bound. Project all date edits together so
        // an upstream change in the workbook can make a requested start valid.
        let dateEdits = Set(defaults.filter { dates.contains(changes[$0].key) })
        if dateEdits.contains(where:{ changes[$0].key == "start" && changes[$0].value != "auto" }) {
            let issues:[Int:String]
            do { issues = try projected(dateEdits).invalidStarts }
            catch {
                issues = Dictionary(uniqueKeysWithValues:dateEdits.map {
                    ($0,"#\(changes[$0].id)「\(changes[$0].name)」日期无法一起回填。\(error.localizedDescription) 请核对工作簿中的排期。")
                })
            }
            for (i,reason) in issues {
                let group = linked.first { $0.contains(i) } ?? [i]
                for item in group { self.changes[item].conflict = true; self.changes[item].warning = reason }
            }
        }
    }

    private static func trackingFields(_ fields:inout Fields,for task:Task,schema:ProjectFields?) throws {
        if fields["remaining"]?.isEmpty == false && fields["asof"] == nil {
            guard let day = task.asOf else { throw Issue("新增剩余工期时需一并选取统计日。") }
            fields["asof"] = day.description
        }
        if fields["asof"] == "" {
            fields["asof"] = nil
            try require(fields["remaining"] == "","清空统计日时请一并清空剩余工期。")
        }
        if let label = fields["status"] { fields["status"] = schema?.statusKey(forLabel:label) ?? label }
    }

    private func projected(_ indices:Set<Int>) throws -> (plan:Plan,invalidStarts:[Int:String]) {
        var result = plan, edits = [Int:Fields]()
        for group in linked where !indices.isDisjoint(with:group) && !group.isSubset(of:indices) {
            let first = changes[group.min()!]
            let names = group.sorted().map { changes[$0].name }.joined(separator:"、")
            throw Issue("#\(first.id) \(names) 会一起变动，请同时勾选或一起保留本机值。")
        }
        for i in changes.indices where indices.contains(i) {
            let cell = changes[i], key = cell.key == "earliest" ? "start":cell.key
            if let warning = cell.warning { throw Issue(warning) }
            // A status calculated from progress is display-only. Applying
            // that label as another command could erase a business marker.
            if cell.derived && key == "status" { continue }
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
            try Self.trackingFields(&fields,for:t,schema:plan.fields)
            try result.change("update",id:t.id,fields:fields,deferProgress:true)
            let changed = result.tasks[index]
            let before = t.inputs, after = changed.inputs
            for key in ["progress","remaining","asof","actual","blocked"] where edits[t.id]?[key] == nil {
                try require(before[key] == after[key],"#\(t.id) 状态、进度、受阻原因、实际日期和剩余工期互相关联，请一起勾选相关改动。")
            }
        }
        if !finishes.isEmpty {
            let schedule = try Schedule(result)
            if let id = finishes.keys.sorted().first(where:schedule.pending.contains) {
                throw Issue("#\(id) 仍在待排，请先安排此任务及其前置的开始日期，或取消勾选结束日。")
            }
            for id in schedule.order {
                guard let end = finishes[id] else { continue }
                if edits[id]?["duration"] != nil {
                    try require(try Schedule(result).dates[id]?.end.description == end,"#\(id) 新工期和结束日不一致，请二选一。")
                } else { try result.change("update",id:id,fields:["end":end],deferProgress:true) }
            }
        }
        let schedule = try Schedule(result)
        var issues = [Int:String]()
        for i in indices {
            let cell = changes[i]
            guard cell.key == "start",cell.value != "auto",let span = schedule.dates[cell.id] else { continue }
            let actual = schedule.pendingLabel(cell.id) ?? span.start.description
            if actual != cell.value {
                issues[i] = "#\(cell.id) 开始日受前置或日历约束，实际为 \(actual)，无法采用 \(cell.value)。请调整排期后再回填。"
            }
        }
        return (result,issues)
    }

    func applying(_ indices:Set<Int>) throws -> Plan {
        let candidate = try projected(indices)
        if let index = candidate.invalidStarts.keys.min() { throw Issue(candidate.invalidStarts[index]!) }
        try candidate.plan.validateProgress(from:plan)
        return candidate.plan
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
            let warnings = changes.filter { $0.warning != nil }.count
            f.caption("双击切换采用，联动项一起选择    ·    冲突默认保留本机    ·    \(warnings) 格需核对    ·    跳过 \(merge.skipped.count) 个未匹配 ID",22,16,891)
            let grid = DataGrid(f,Rect(x:20,y:53,width:902,height:309),label:"Excel 三方差异")
            grid.table.allowsMultipleSelection = true
            let info = f.caption("",22,379,888)
            var candidate:Plan?
            func preview() {
                let selection = grid.table.selectedRowIndexes
                grid.display([("采用",53),("任务",173),("字段",93),("导出时",164),("本机",163),("Excel",169),("状态",66)],changes.enumerated().map { i,c in
                    [chosen.contains(i) ? "✓":"—","#\(c.id) "+c.title,c.name,c.original,c.current,c.warning ?? (c.value.isEmpty ? "清空":c.value),c.warning != nil ? "需核对":c.conflict ? "冲突":c.derived ? "联动":"变化"]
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
            func choose(_ rows:IndexSet,accept:Bool) {
                var target = Set(rows.filter { changes[$0].warning == nil })
                for group in merge.linked where !target.isDisjoint(with:group) { target.formUnion(group) }
                if accept { chosen.formUnion(target) } else { chosen.subtract(target) }
                preview()
                if let warning = rows.compactMap({ changes[$0].warning }).first {
                    info.stringValue = warning; info.toolTip = warning; info.textColor = Ink.risk
                }
            }
            grid.onSelect = { i in
                guard changes.indices.contains(i),let warning = changes[i].warning else { return }
                info.stringValue = warning; info.toolTip = warning; info.textColor = Ink.risk
            }
            grid.onOpen = { i in choose(IndexSet(integer:i),accept:!chosen.contains(i)) }
            defer { grid.onOpen = nil; grid.onSelect = nil }
            f.button("采用 Excel",15,448,125) { choose(grid.table.selectedRowIndexes,accept:true) }
            f.button("保留本机",145,448,111) { choose(grid.table.selectedRowIndexes,accept:false) }
            f.button("仅无冲突项",262,448,126) { chosen = merge.defaults; preview() }
            preview()
            if f.run(),let candidate { try apply(candidate,source:"Excel 回填",summary:"回填 \(chosen.count) 格",force:true) }
        } catch { problem(error) }
    }
}
#endif
