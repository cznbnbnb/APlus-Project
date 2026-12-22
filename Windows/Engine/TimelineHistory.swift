import Foundation

struct CellKey:Hashable {
    var id:Int
    var column:Column
}
extension Task {
    // Canonical input values, never presentation row numbers or calculated spans.
    var inputs:Fields {
        ["title":title,"phase":phase,"owner":owner,"duration":String(duration),"start":start?.description ?? "auto",
         "pred":pred,"progress":String(progress),"note":note,"actual":actual?.description ?? "",
         "remaining":remaining.map(String.init) ?? "","asof":asOf?.description ?? ""]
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
            let input = task.inputs[cell.column == .status ? "progress":cell.column.key] ?? ""
            let value:String
            switch cell.column {
            case .start,.end:
                let schedule = try Schedule(p), dates = schedule.dates[cell.id]!
                value = schedule.pendingLabel(cell.id) ?? (cell.column == .start ? dates.start:dates.end).description
            case .status: value = task.blocked.map { "受阻 · "+$0+" · "+task.status } ?? task.status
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
        if ![.start,.end].contains(cell.column) { return [cell] }
        let a = try TaskOutline(tasks), b = try TaskOutline(old.tasks)
        var result = [CellKey](), queue = [cell.id], visited = Set<Int>(), i = 0
        while i<queue.count {
            let id = queue[i]; i += 1
            guard visited.insert(id).inserted,let u = a.index[id],let v = b.index[id] else { continue }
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
        let former = old.tasks[try old.index(cell.id)], current = tasks[try index(cell.id)]
        if cell.column == .status || cell.column == .progress || cell.column == .start || cell.column == .pred {
            var copy = self, t = current
            switch cell.column {
            case .status,.progress:
                t.progress = former.progress
                t.state = former.state
                if cell.column == .status { t.blocked = former.blocked }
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
            _ = try Schedule(copy)
            return copy
        }
        guard let value = former.inputs[cell.column.key] else { throw Issue("计算结果需要选择一个来源字段。") }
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
        for t in tasks {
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
        for t in old.tasks where b.dates[t.id] == nil {
            result.append(["取消",t.title,t.owner,a.pendingLabel(t.id) ?? a.dates[t.id]!.end.description,"—"])
        }
        return result
    }
}

