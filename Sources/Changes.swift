import Foundation

// Scheduling determines *when* a task can run. Reporting progress checks
// which predecessor events have actually happened, even on undated tasks.
private extension Link {
    var needsFinish:Bool { type == .FS || type == .FF }
    func waits(for parent:TaskOutline.Events, completing:Bool) -> Bool {
        guard lag >= 0, completing || type == .FS || type == .SS else { return false }
        return needsFinish ? !parent.finished : !parent.started
    }
    func waitingFor(_ parent:Task) -> String {
        let event = needsFinish ? "完成":"开始"
        let relation = type == .FS ? "":"（\(type.rawValue)）"
        return "#\(parent.id)「\(parent.title)」尚未\(event)"+relation
    }
}

private struct ProgressWait {
    var ids = [Int]()
    var reasons = [String]()
    mutating func append(_ link:Link,_ parent:Task) {
        ids.append(parent.id)
        reasons.append(link.waitingFor(parent))
    }
    func reason(_ task:Task,completing:Bool) -> String? {
        guard !reasons.isEmpty else { return nil }
        let action = completing ? "完成":"开始"
        return "前置任务 "+reasons.joined(separator:"、")+"。#\(task.id)「\(task.title)」暂不能\(action)。"
    }
    var predecessors:[Int] {
        guard ids.count > 1 else { return ids }
        var seen = Set<Int>()
        return ids.filter { seen.insert($0).inserted }
    }
}

struct ProgressChecks:Encodable {
    var startBlocker:String?
    var finishBlocker:String?
    var startBlockerIds = [Int]()
    var finishBlockerIds = [Int]()
    var progressConflict:String?
    var progressTimingNote:String?
}

extension Schedule {
    // Fast path for drag feedback. No date calculations or full-project scans.
    func progressConstraint(_ id:Int, completing:Bool) -> (id:Int, reason:String)? {
        guard let index = outline.index[id],!outline.hasChildren(index) else { return nil }
        let task = outline.tasks[index]
        var waiting = ProgressWait()
        for link in task.links {
            let parent = outline.index[link.id]!
            if let events = outline.predecessorEvents(parent,for:index),link.waits(for:events,completing:completing) {
                waiting.append(link,outline.tasks[parent])
            }
        }
        guard let first = waiting.ids.first,let reason = waiting.reason(task,completing:completing) else { return nil }
        return (first,reason)
    }
    func blockingPredecessor(_ id:Int, completing:Bool) -> Int? {
        progressConstraint(id,completing:completing)?.id
    }
    func progressBlocker(_ id:Int, completing:Bool) -> String? {
        progressConstraint(id,completing:completing)?.reason
    }

    // Read-only details for a selected row or a desktop snapshot. Dates are
    // advisory and never inferred from today's date or the scheduled finish.
    func progressChecks(_ id:Int) -> ProgressChecks {
        guard let index = outline.index[id],!outline.hasChildren(index) else { return ProgressChecks() }
        let task = outline.tasks[index]
        guard !task.links.isEmpty else { return ProgressChecks() }
        var start = ProgressWait(), finish = ProgressWait()
        var notes = [String](), conflicts = [String]()
        for link in task.links {
            let row = outline.index[link.id]!
            guard let events = outline.predecessorEvents(row,for:index) else { continue }
            let parent = outline.tasks[row]
            if link.waits(for:events,completing:true) { finish.append(link,parent) }
            if link.waits(for:events,completing:false) { start.append(link,parent) }
            guard link.lag != 0 || (link.needsFinish && events.actual != nil && task.actual != nil) else { continue }
            let name = "#\(parent.id)「\(parent.title)」"
            let unit = task.continuous == true ? "天":"个工作日"
            let interval = link.lag < 0 ? "允许提前 \(abs(link.lag)) \(unit)":"需要多等 \(link.lag) \(unit)"
            let relation = link.lag == 0 ? link.type.rawValue:link.type.rawValue+"，"+interval
            guard link.needsFinish,let actual = events.actual else {
                let event = link.needsFinish ? "实际完工日":"实际开始日"
                notes.append("\(name)（\(relation)）未记录\(event)，请核实间隔。")
                continue
            }
            let cal = task.calendar(calendar)
            // Only a flexible buffer is bounded by this task's start date.
            let offset = link.type == .FF && link.bufferUntil != nil ? max(0,task.duration-1):0
            let event = link.type == .FS ? "开始":"完成"
            do {
                let earliest = try link.earliest(after:Span(start:actual,end:actual),offset:offset,calendar:cal)
                let bound = offset == 0 ? earliest : try cal.shift(earliest,by:offset)
                let limit = "\(name)（\(relation)）\(actual) 完工，本项最早可于 \(bound) \(event)。"
                if let date = task.actual,date < bound {
                    conflicts.append("已保留实际完工日 \(date)，请核实日期。"+limit)
                } else if link.lag != 0 { notes.append(limit) }
            } catch { notes.append("\(name)（\(relation)）请核实间隔。"+error.localizedDescription) }
        }
        let starting = start.reason(task,completing:false), completing = finish.reason(task,completing:true)
        let pending = task.progress == 100 ? finish:start
        if task.hasStarted,!pending.ids.isEmpty {
            conflicts.insert("已保留原进度 \(task.progressText)。请核实前置任务是否已按要求开始或完成。尚在等待 "+pending.reasons.joined(separator:"、")+"。",at:0)
        }
        return ProgressChecks(startBlocker:starting,finishBlocker:completing,startBlockerIds:start.predecessors,
                              finishBlockerIds:finish.predecessors,progressConflict:conflicts.isEmpty ? nil:conflicts.joined(separator:"\n"),
                              progressTimingNote:notes.isEmpty ? nil:notes.joined(separator:"\n"))
    }
}

extension Plan {
    // Compare the two snapshots, never intermediate rows. Readers and recovery
    // can retain historical inconsistencies without permitting new ones.
    func validateProgress(from original:Plan) throws {
        guard tasks.contains(where:{ !$0.links.isEmpty && $0.hasStarted }) else { return }
        let prior = try TaskOutline(original.tasks)
        // Moving rows in or out of a phase can expose a historical conflict.
        // Preserve the reported work unless a progress event or link is edited.
        guard tasks.contains(where:{ task in
            guard let i = prior.index[task.id] else { return task.hasStarted }
            let old = original.tasks[i]
            return task.progress != old.progress || task.hasStarted != old.hasStarted ||
                task.actual != old.actual || (task.hasStarted && task.links != old.links)
        }) else { return }
        let current = try TaskOutline(tasks)
        for (row,task) in tasks.enumerated() where !task.links.isEmpty && task.hasStarted && !current.hasChildren(row) {
            let completing = task.progress == 100
            var waiting = ProgressWait()
            for link in task.links {
                guard let index = current.index[link.id],let events = current.predecessorEvents(index,for:row),
                      link.waits(for:events,completing:completing) else { continue }
                let parent = tasks[index]
                if let oldIndex = prior.index[task.id],let parentIndex = prior.index[parent.id],
                   let previous = prior.predecessorEvents(parentIndex,for:oldIndex) {
                    let old = original.tasks[oldIndex]
                    if old.hasStarted,task.progress <= old.progress,
                       task.actual == nil || task.actual == old.actual,
                       old.links.contains(where:{ $0.id == link.id && $0.type == link.type &&
                           $0.waits(for:previous,completing:old.progress == 100) }) {
                        continue
                    }
                }
                waiting.append(link,parent)
            }
            if let reason = waiting.reason(task,completing:completing) { throw Issue(reason) }
        }
    }
}

extension Task {
    // An independent business label (for example “awaiting materials”) does
    // not record an actual start. An explicitly started, unestimated task does.
    var hasStarted:Bool { progress > 0 || state == "进行中" }
    // All entry points use this transition, including imports and clipboard edits.
    mutating func track(_ f:Fields,importing:Bool = false) throws {
        let unestimated = f["progress"]?.clean == "待估"
        let raw = f["status"]?.clean ?? (unestimated && !unknownProgress ? "进行中":nil)
        var value = unestimated ? (raw == nil ? nil:0) : try f["progress"].map { text in
            let number = text.clean
            return try integer(number.hasSuffix("%") || number.hasSuffix("％") ? String(number.dropLast()):number,"进度")
        }
        if let value { try require((0...100).contains(value),"进度应在 0 至 100 之间。") }
        if let date = f["actual"] { actual = date.isEmpty || date == "auto" ? nil : try Day(date) }
        if let raw {
            let key = raw.lowercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
            switch key {
            case "未开始","未启动","待开始","待办","notstarted","todo","planned","pending":
                try require(value == nil || value == 0,"状态「\(raw)」与进度 \(value ?? 0)% 冲突。")
                value = 0; state = nil
            case "已完成","已结束","完成","完工","已完工","已交付","done","finished","complete","completed","closed":
                try require(value == nil || value == 100,"状态「\(raw)」与进度 \(value ?? 0)% 冲突。")
                value = 100; state = nil
            case "进行中","正在进行","执行中","处理中","ongoing","inprogress","doing","started":
                try require(value != 100,"进行中与进度 100% 冲突。")
                value = value ?? (progress == 100 ? 0:progress)
                state = value == 0 ? "进行中":nil
            case "open","未关闭":
                try require(value != 100,"未关闭与进度 100% 冲突。")
                value = value ?? (progress == 100 ? 0:progress)
                state = "未关闭"
            case "受阻","blocked":
                blocked = f["blocked"] ?? "受阻"
            default:
                try require(importing && !raw.isEmpty,"状态请填写未开始、进行中或已完成。")
                state = raw
            }
        } else if value != nil { state = nil }
        if f["actual"] != nil,actual != nil {
            try require(!unestimated && (value == nil || value == 100) && (raw == nil || !["进行中","未关闭"].contains(state ?? "")),"实际完工日需要已完成和 100% 进度。")
            value = 100; state = nil
        }
        if let value { progress = value }
        if let reason = f["blocked"]?.clean { blocked = reason.isEmpty || reason == "off" ? nil:reason }
        if progress==100 {
            try require((f["blocked"] == nil && !["受阻","blocked"].contains(raw?.lowercased() ?? "")) || blocked == nil,"已完成的任务不能标记受阻。")
            state = nil; blocked = nil; remaining = nil; asOf = nil
        } else if actual != nil {
            throw Issue("#\(id) 已有实际完工日 \(actual!)。确认重开请同时清除实际完工日（--actual auto）。")
        }
        if let value = f["remaining"] {
            if value.clean.isEmpty || value == "auto" {
                remaining = nil; asOf = nil
            } else {
                remaining = try integer(value.replacingOccurrences(of:"天",with:""),"剩余工期")
                asOf = try f["asof"].map(Day.init) ?? asOf ?? Day.today
            }
        } else if let date = f["asof"] {
            try require(remaining != nil,"请先填写剩余工期。")
            asOf = try Day(date)
        }
    }
}

struct RestDate {
    let id:Int
    let column:String
    let day:Day
    let next:Day
    var object:[String:Any] { ["id":id,"field":column,"requested":day.description,"next":next.description] }
}

struct PlanEdit {
    let op:String
    var id:Int?
    var fields:Fields
    var moving:[Int]?
}
struct ProposedEdit {
    let plan:Plan
    let ids:[Int]
    let moved:Set<Int>
    let requests:[RestDate]
}

extension Plan {
    func applying(_ edits:[PlanEdit],references:TaskOutline? = nil,nonwork:String? = nil) throws -> ProposedEdit {
        var copy = self, ids = [Int](), moved = Set<Int>(), requests = [RestDate]()
        // Only all-update batches keep row positions stable for the entire edit.
        // A move/insert/delete still resolves each ID against the changing plan.
        let positions:[Int:Int]
        if edits.count > 1 && edits.allSatisfy({ $0.op == "update" }) {
            positions = references?.index ?? Dictionary(uniqueKeysWithValues:tasks.indices.map { (tasks[$0].id,$0) })
        } else { positions = [:] }
        for (i,edit) in edits.enumerated() {
            do {
                if edit.op == "move" {
                    try require(edit.id == nil || edit.moving == nil,"id 与 ids 只能选择一个。")
                    let members = try copy.moveTasks(edit.moving ?? [edit.id].compactMap { $0 },fields:edit.fields)
                    ids += members; moved.formUnion(members)
                } else if edit.op == "move-phase" || edit.op == "dissolve-phase" {
                    try require(edit.moving == nil,"阶段操作只接受阶段首项 ID。")
                    ids += try copy.changePhase(edit.op,id:edit.id,fields:edit.fields)
                } else if let target = try copy.change(edit.op,id:edit.id,fields:edit.fields,references:references,
                                                       updateIndex:edit.id.flatMap { positions[$0] },deferProgress:true,choose:{ request in
                    requests.append(request)
                    return nonwork ?? "task"
                }) {
                    ids.append(target)
                }
            } catch {
                if edits.count==1 { throw error }
                throw Issue("第 \(i+1) 项操作失败。\(error.localizedDescription)")
            }
        }
        try copy.validateProgress(from:self)
        return ProposedEdit(plan:copy,ids:ids,moved:moved,requests:requests)
    }

    func previewNonwork(_ edits:[PlanEdit],references:TaskOutline? = nil) throws -> [RestOption] {
        let before = try Schedule(self)
        return ["task","project","next"].map { policy in
            do {
                let candidate = try applying(edits,references:references,nonwork:policy)
                let scheduled = try Schedule(candidate.plan)
                let impact = try Impact(self,candidate.plan,after:scheduled,before:before,direct:Set(candidate.ids))
                return RestOption(policy:policy,proposal:candidate,impact:impact,after:scheduled)
            } catch { return RestOption(policy:policy,error:error.localizedDescription) }
        }
    }
}

struct RestOption {
    let policy:String
    var proposal:ProposedEdit?
    var impact:Impact?
    var after:Schedule?
    var error:String?
    var title:String {
        switch policy {
        case "task": return "仅所改任务当天工作"
        case "project": return "全项目当天补班"
        default: return "顺延至下一工作日"
        }
    }
    var detail:String {
        guard let proposal,let impact,let after else { return error ?? "" }
        let ids = Set(proposal.ids)
        let direct = proposal.plan.tasks.filter { ids.contains($0.id) }
        let info = direct.count <= 2 ? direct.map { task in
            let span = after.dates[task.id]!
            let when = after.pendingLabel(task.id) ?? "\(span.start.short)–\(span.end.short)"
            return String(task.title.prefix(14))+" "+when
        }.joined(separator:"、") : "直接修改 \(direct.count) 项"
        let others = impact.shifted.filter { !$0.direct }
        let linked = others.isEmpty ? "其他任务不动" : (others.count<=2 ? "联动 "+others.map { String($0.title.prefix(12))+" "+$0.after.end.short }.joined(separator:"、"):"联动 \(others.count) 项")
        return "\(info)  ·  \(linked)  ·  \(impact.delivery)"
    }
    var object:[String:Any] {
        guard let proposal,let impact,let after else { return ["nonwork":policy,"error":error ?? "无法应用"] }
        return ["nonwork":policy,"scope":title,"delivery":after.end.description,
                "previousDelivery":impact.beforeEnd?.description as Any? ?? NSNull(),
                "linked":impact.shifted.filter { !$0.direct }.map(\.object),
                "direct":Set(proposal.ids).sorted().compactMap { id -> [String:Any]? in
                    guard let span = after.dates[id] else { return nil }
                    if let pending = after.pendingLabel(id) { return ["id":id,"status":pending] }
                    return ["id":id,"start":span.start.description,"end":span.end.description]
                }]
    }
}
