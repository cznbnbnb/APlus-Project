import Foundation

struct CellKey:Hashable {
    var id:Int
    var column:Column
}
extension CellKey {
    init(options:Fields) throws {
        guard let raw = options["id"],let field = options["field"],let column = Column(rawValue:field) else {
            throw Issue("请同时指定 --id 任务ID 和 --field 字段名。可用 fields 查看字段名。")
        }
        self.init(id:try integer(raw,"任务 ID"),column:column)
    }
    var reference:String { "\(id).\(column.rawValue)" }
}
extension Task {
    // Canonical input values, never presentation row numbers or calculated spans.
    var startInput:String { unscheduled == true ? "pending":start?.description ?? "auto" }
    var inputs:Fields {
        ["title":title,"phase":phase,"owner":owner,"duration":String(duration),"start":startInput,
         "pred":pred,"progress":unknownProgress ? "待估":String(progress),"note":note,"actual":actual?.description ?? "",
         "remaining":remaining.map(String.init) ?? "","asof":asOf?.description ?? "",
         "priority":priority ?? "","due":due?.description ?? "","blocked":blocked ?? ""]
    }
}

struct CellRecord {
    let version:Revision
    let value:String
    let input:String
}
struct DeliveryRecord {
    let version:Revision
    let before:Day
    let after:Day
    let changes:[RevisionChange]
}
extension Library {
    func cellRecords(_ cell:CellKey,file:URL) throws -> [CellRecord] {
        var records = [CellRecord]()
        var present = false
        for version in try revisions(file).reversed() {
            let p = try self.version(version.number,of:file)
            guard let i = p.tasks.firstIndex(where:{ $0.id == cell.id }) else { present = false; continue }
            let task = p.tasks[i]
            var input = task.inputs[cell.column == .status ? "progress":cell.column.key] ?? ""
            let value:String
            switch cell.column {
            case .start,.end:
                let schedule = try Schedule(p), dates = schedule.dates[cell.id]!
                value = schedule.pendingLabel(cell.id) ?? (cell.column == .start ? dates.start:dates.end).description
            case .status: value = task.blocked.map { "受阻 · "+$0+" · "+p.statusText(task) } ?? p.statusText(task)
            case .custom(let key):
                guard let field = p.fields?.columns.first(where:{$0.id==key}) else { present = false; continue }
                let values = task.values?[key] ?? []
                input = values.joined(separator:",")
                value = field.display(values)
            case .progress: value = task.progressText
            case .id: value = String(i+1)
            case .remaining: value = task.asOf.map { input+" 天 · "+$0.description } ?? ""
            default: value = input
            }
            if !present || records.last?.value != value || records.last?.input != input {
                records.append(CellRecord(version:version,value:value,input:input))
            }
            present = true
        }
        return records.reversed()
    }
    func deliveryRecords(_ file:URL) throws -> [DeliveryRecord] {
        var prior:(Plan,Schedule)?, events = [DeliveryRecord]()
        for version in try revisions(file).reversed() {
            let plan = try self.version(version.number,of:file)
            let current = try Schedule(plan)
            if let (old,before) = prior,before.end != current.end {
                let impact = try Impact(old,plan,after:current,before:before)
                events.append(DeliveryRecord(version:version,before:before.end,after:current.end,changes:impact.changes.filter { $0.field != "排版" && $0.field != "预计交付" }))
            }
            prior = (plan,current)
        }
        return events.reversed()
    }
}

extension Plan {
    func restoreOptions(_ cell:CellKey,from old:Plan) throws -> [CellKey] {
        if cell.column == .id { return [] }
        let a = try TaskOutline(tasks), b = try TaskOutline(old.tasks)
        if let index = a.index[cell.id],a.hasChildren(index),cell.column != .title { return [] }
        if ![.start,.end].contains(cell.column) { return [cell] }
        var result = [CellKey](), queue = [cell.id], visited = Set<Int>(), i = 0
        while i<queue.count {
            let id = queue[i]; i += 1
            guard visited.insert(id).inserted,let u = a.index[id],let v = b.index[id] else { continue }
            if a.hasChildren(u) {
                var child = u+1
                while child<a.end[u] { queue.append(tasks[child].id); child = a.end[child] }
                continue
            }
            let now = tasks[u], past = old.tasks[v]
            if now.start != past.start || now.unscheduled != past.unscheduled || now.fixed != past.fixed {
                result.append(CellKey(id:id,column:.start))
            }
            if now.duration != past.duration { result.append(CellKey(id:id,column:.duration)) }
            if now.links != past.links { result.append(CellKey(id:id,column:.pred)) }
            queue += now.links.map(\.id)+past.links.map(\.id)
        }
        return result
    }

    func restoring(_ cell:CellKey,from old:Plan) throws -> Plan {
        let position = try index(cell.id)
        if position+1<tasks.count,tasks[position+1].parentId == cell.id,cell.column != .title {
            throw Issue("阶段只显示汇总，请在子任务上还原单元格。")
        }
        let former = old.tasks[try old.index(cell.id)], current = tasks[position]
        if cell.column == .status || cell.column == .progress || cell.column == .start || cell.column == .pred {
            var copy = self, t = current
            switch cell.column {
            case .status,.progress:
                t.progress = former.progress
                t.state = former.state
                if cell.column == .status {
                    t.blocked = former.blocked
                    t.businessState = former.businessState
                }
                try require(t.actual == nil || t.progress == 100,"请先核对实际完工日，再还原进度。")
                try require(t.progress < 100 || t.remaining == nil && t.blocked == nil,"请先核对剩余工期和受阻标记，再还原已完成状态。")
            case .start:
                t.start = former.start; t.fixed = former.fixed; t.unscheduled = former.unscheduled
                t.legacyStart = former.legacyStart
            case .pred: t.links = former.links
            default: break
            }
            if t.needsV4 || old.version == 4 && (t.start ?? start)<start { copy.enableFlexibleDates() }
            copy.tasks[try index(cell.id)] = t
            try copy.validateProgress(from:self)
            _ = try Schedule(copy)
            return copy
        }
        let value:String
        if case .custom(let key) = cell.column {
            guard let field = old.fields?.columns.first(where:{$0.id==key}),
                  fields?.columns.contains(where:{$0.id==key && $0.kind==field.kind}) == true else {
                throw Issue("原版本和当前版本需要有同类型的对应列。")
            }
            value = (former.values?[key] ?? []).joined(separator:",")
        } else if let raw = former.inputs[cell.column.key] { value = raw }
        else { throw Issue("计算结果需要选择一个来源字段。") }
        var fields = [cell.column.key:value]
        if cell.column == .remaining { fields["asof"] = former.asOf?.description }
        var copy = self
        try copy.change("update",id:cell.id,fields:fields)
        let revised = copy.tasks[try index(cell.id)]
        for key in revised.inputs.keys where key != cell.column.key && !(cell.column == .remaining && key == "asof") {
            try require(current.inputs[key] == revised.inputs[key],"还原此格会覆盖其他输入，请先核对进度与实际完工日。")
        }
        try require(!zip(tasks,copy.tasks).contains(where:{ $0.id != cell.id && $0 != $1 }),"此阶段会带动子任务一起变更，请在任务详情里统一调整。")
        _ = try Schedule(copy)
        return copy
    }

    func meetingSummary(since old:Plan) throws -> [[String]] {
        let a = try Schedule(old), b = try Schedule(self)
        var result = [[String]]()
        for t in tasks where !b.isPhase(t.id) {
            let end = b.dates[t.id]!.end
            guard let i = a.outline.index[t.id] else {
                result.append(["新增",t.title,t.owner,"—",b.pendingLabel(t.id) ?? end.description]); continue
            }
            let prior = old.tasks[i], from = a.dates[t.id]!, to = b.dates[t.id]!
            if t.progress == 100 && prior.progress<100 {
                result.append(["已完成",t.title,t.owner,a.pendingLabel(t.id) ?? from.end.description,t.actual?.description ?? "已完成 · 日期待核实"])
            } else if t.progress != prior.progress || t.state != prior.state {
                result.append(["进度",t.title,t.owner,prior.status+" · "+prior.progressText,t.status+" · "+t.progressText])
            }
            if t.blocked != prior.blocked { result.append(["受阻",t.title,t.owner,prior.blocked ?? "—",t.blocked ?? "—"]) }
            if t.priority != prior.priority { result.append(["优先级",t.title,t.owner,prior.priority ?? "—",t.priority ?? "—"]) }
            if t.due != prior.due { result.append(["目标日",t.title,t.owner,prior.due?.description ?? "—",t.due?.description ?? "—"]) }
            if a.pending.contains(t.id) || b.pending.contains(t.id) {
                if a.pendingLabel(t.id) != b.pendingLabel(t.id) {
                    result.append(["改期",t.title,t.owner,a.pendingLabel(t.id) ?? from.end.description,b.pendingLabel(t.id) ?? to.end.description])
                }
            } else if from != to {
                result.append(["改期",t.title,t.owner,"\(from.start) – \(from.end)","\(to.start) – \(to.end)"])
            }
            if t.actual != prior.actual && prior.progress == 100 {
                result.append(["实际完工",t.title,t.owner,prior.actual?.description ?? "—",t.actual?.description ?? "—"])
            }
            if b.forecast[t.id] != a.forecast[t.id] && t.actual == nil && (t.remaining != nil || prior.remaining != nil) {
                result.append(["预计完工",t.title,t.owner,a.pendingLabel(t.id) ?? (a.forecast[t.id] ?? from.end).description,b.pendingLabel(t.id) ?? (b.forecast[t.id] ?? to.end).description])
            }
        }
        for t in old.tasks where b.dates[t.id] == nil && !a.isPhase(t.id) {
            result.append(["取消",t.title,t.owner,a.pendingLabel(t.id) ?? a.dates[t.id]!.end.description,"—"])
        }
        return result
    }
}

#if os(macOS)
import Cocoa

extension Planner {
    func cellHistory() {
        guard let id = board.selected,let file = url else { board.flash("选中已保存的任务格后可回看历史"); return }
        let cell = CellKey(id:id,column:board.column)
        do {
            let library = try Library(), records = try library.cellRecords(cell,file:file)
            guard !records.isEmpty else { board.flash("此格暂无本机历史"); return }
            let f = Form("单元格历史 · #\(id) \(board.column.label)",520,width:800,accept:"仅还原所选输入",dismiss:"关闭")
            defer { f.dispose() }
            let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd HH:mm:ss"
            f.caption(board.taskLabel(id)+"     ·     前置按固定 ID 显示，日期按当前日历重算",23,16,750)
            let grid = DataGrid(f,Rect(x:20,y:45,width:760,height:194),label:"单元格版本")
            let dates = cell.column == .start || cell.column == .end
            grid.display([("版本",64),("本地时间",158),("已知来源",135),("此版本的值",365)],records.map { r in
                let extra = cell.column == .start ? "   ·   最早开始 "+(r.input=="auto" ? "自动":r.input):""
                return ["V\(r.version.number)",df.string(from:r.version.created),r.version.source,(r.value.isEmpty ? "空白":r.value)+extra]
            })
            let chooser = f.pick([],20,248,429)
            let info = f.caption("",22,285,751,hint:true)
            let diff = DataGrid(f,Rect(x:20,y:312,width:760,height:143),label:"直接还原与联动预览")
            var old:Plan?, options = [CellKey](), next:Plan?, note = ""
            func preview() {
                next = nil; f.ok.isEnabled = false
                let columns:[(String,CGFloat)] = [("任务",189),("字段",92),("现在",223),("还原后",227)]
                diff.display(columns,[])
                guard let old,options.indices.contains(chooser.indexOfSelectedItem) else { return }
                let source = options[chooser.indexOfSelectedItem]
                do {
                    let updated = try plan.restoring(source,from:old)
                    let schedule = try Schedule(updated)
                    let delta = try Impact(plan,updated,after:schedule,before:self.schedule)
                    diff.display(columns,delta.changes.map { [$0.title,$0.field,$0.before,$0.after] })
                    info.stringValue = updated == plan ? "该输入与当前一致":(dates ? "日期由排期计算。只恢复上方的输入，":"只恢复所选输入，")+delta.delivery
                    info.textColor = Ink.sub; next = updated; f.ok.isEnabled = updated != plan
                    note = "\(board.taskLabel(source.id)) · 还原\(source.column.label)"
                } catch { info.stringValue = error.localizedDescription; info.textColor = Ink.risk }
            }
            func choose(_ i:Int) {
                do {
                    let saved = try library.version(records[i].version.number,of:file)
                    old = saved
                    options = try plan.restoreOptions(cell,from:saved)
                    chooser.removeAllItems()
                    chooser.addItems(withTitles:options.map { key in
                        let name = key.column == .start ? "最早开始日":key.column.label
                        return board.taskLabel(key.id)+"   ·   "+name
                    })
                    if options.isEmpty {
                        info.stringValue = cell.column == .id ? "序号随行序变化，固定 ID 始终不变。":"此日期由日历、项目起点或已删除的前置决定。没有可单独恢复的输入。"
                        info.textColor = Ink.sub
                    }
                    preview()
                } catch { next = nil; f.ok.isEnabled = false; info.stringValue = error.localizedDescription }
            }
            grid.onSelect = choose; f.onChange(chooser,preview)
            defer { grid.onSelect = nil }
            grid.table.selectRowIndexes(IndexSet(integer:0),byExtendingSelection:false)
            if f.run(),let next { try apply(next,source:"单格还原",summary:note) }
        } catch { problem(error) }
    }

    func deliveryHistory() {
        guard let file = url else { board.flash("保存项目后可以追溯交付变化"); return }
        do {
            let events = try Library().deliveryRecords(file)
            guard !events.isEmpty else { board.flash("已保存的版本中没有交付日变化"); return }
            let f = Form("交付日变化",490,width:811,accept:"关闭")
            defer { f.dispose() }
            f.cancel.isHidden = true
            let grid = DataGrid(f,Rect(x:20,y:49,width:771,height:157),label:"交期变更")
            let changes = DataGrid(f,Rect(x:20,y:248,width:771,height:172),label:"同版修改原因")
            let df = DateFormatter(); df.dateFormat = "yy-MM-dd HH:mm"
            f.caption("只列出改变交付日的版本，正数为推迟的自然日。",23,17,760)
            grid.display([("版本",59),("时间",119),("来源",113),("原交付",95),("新交付",95),("偏差",57),("摘要",198)],events.map { event in
                let v = event.version, d = event.after-event.before
                return ["V\(v.number)",df.string(from:v.created),v.source,event.before.description,event.after.description,(d>0 ? "+":"")+"\(d)",v.summary]
            })
            f.caption("同一版本的全部直接修改与联动排期",22,218,698)
            grid.onSelect = { i in
                changes.display([("任务",181),("字段",91),("原值",226),("新值",244)],events[i].changes.map { [$0.title,$0.field,$0.before,$0.after] })
            }
            grid.table.selectRowIndexes(IndexSet(integer:0),byExtendingSelection:false)
            _ = f.run()
        } catch { problem(error) }
    }

    func meetingDialog() {
        guard let url,let original,!dirty,trial == nil else { board.flash("请先保存或结束试排"); return }
        do {
            let library = try Library(), records = try library.revisions(url)
            let f = Form("周会变化",461,width:799,accept:"标记本次周会",dismiss:"关闭")
            defer { f.dispose() }
            f.caption("对比起点",22,20,79)
            let df = DateFormatter(); df.dateFormat = "MM-dd HH:mm"
            let pick = f.pick(records.map { "V\($0.number)    \(df.string(from:$0.created))    \($0.summary)" },102,15,668)
            pick.selectItem(at:records.firstIndex(where:{ $0.source == "周会" }) ?? records.firstIndex(where:{ $0.source.contains("标记") }) ?? max(0,records.count-1))
            let grid = DataGrid(f,Rect(x:20,y:80,width:759,height:301),label:"周会待讨论的变更")
            let note = f.caption("",23,50,745,hint:true)
            func compare() {
                guard records.indices.contains(pick.indexOfSelectedItem) else { return }
                do {
                    let old = try library.version(records[pick.indexOfSelectedItem].number,of:url)
                    let rows = try plan.meetingSummary(since:old)
                    grid.display([("变化",81),("任务",184),("责任人",86),("之前",189),("当前",192)],rows)
                    note.stringValue = rows.isEmpty ? "项目执行与排期没有变化。":"共 \(rows.count) 条变化，已忽略列布局等显示调整。"
                    f.ok.isEnabled = true
                } catch { note.stringValue = error.localizedDescription; f.ok.isEnabled = false }
            }
            f.onChange(pick,compare); compare()
            f.caption("标记后，下次自动从本次周会起对比。",23,422,410,hint:true)
            if f.run() {
                try library.snapshot(plan,end:schedule.end,file:url,bytes:original,name:"周会 · \(df.string(from:Date()))",source:"周会")
                board.flash("已标记本次周会")
            }
        } catch { problem(error) }
    }
}
#endif
