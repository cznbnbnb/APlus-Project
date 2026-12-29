import Foundation

extension Task {
    // All entry points use this transition, including imports and clipboard edits.
    mutating func track(_ f:Fields,importing:Bool = false) throws {
        let raw = f["status"]?.clean
        var value = try f["progress"].map { try integer($0.replacingOccurrences(of:"%",with:"").replacingOccurrences(of:"％",with:""),"进度") }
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
            try require((value == nil || value == 100) && (raw == nil || !["进行中","未关闭"].contains(state ?? "")),"实际完工日需要已完成和 100% 进度。")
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
                } else if let target = try copy.change(edit.op,id:edit.id,fields:edit.fields,references:references,
                                                       updateIndex:edit.id.flatMap { positions[$0] },choose:{ request in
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
