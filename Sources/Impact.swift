import Foundation

struct RevisionChange {
    let id: Int?
    let title: String
    let field: String
    let before: String
    let after: String

    var object:[String:Any] {
        var result:[String:Any] = ["title":title,"field":field,"before":before,"after":after]
        if let id { result["id"] = id }
        return result
    }
}

struct Shift {
    let id: Int
    let title: String
    let direct: Bool
    let before: Span
    let after: Span

    var object:[String:Any] {
        ["id":id,"title":title,"direct":direct,
         "before":[before.start.description,before.end.description],
         "after":[after.start.description,after.end.description]]
    }
}

// The CLI, history browser and live editor all compare stable task IDs.
struct Impact {
    let original: Plan?
    let revised: Plan
    let beforeEnd: Day?
    let afterEnd: Day
    let awaitingDates:Bool
    var scheduling = [(id:Int,title:String,before:String,after:String,direct:Bool)]()
    var shifted = [Shift]()
    var updated = [Int]()
    var added = [Int]()
    var removed = [Int]()
    var moved = [[String:Int]]()
    var orderChanged = false
    var days: Int { awaitingDates ? 0:afterEnd - (beforeEnd ?? afterEnd) }
    var followers: Int { shifted.lazy.filter { !$0.direct }.count + scheduling.lazy.filter { !$0.direct }.count }

    init(_ old:Plan?, _ new:Plan, after:Schedule, before:Schedule? = nil, direct:Set<Int>? = nil,
         movedIDs:Set<Int>? = nil) throws {
        let prior = try before ?? old.map(Schedule.init)
        original = old
        revised = new
        beforeEnd = prior?.allPending == true ? nil:prior?.end
        afterEnd = after.end
        awaitingDates = after.allPending
        let previous = Dictionary(uniqueKeysWithValues:(old?.tasks ?? []).map { ($0.id,$0) })
        for t in new.tasks {
            guard let earlier = previous[t.id], let from = prior?.dates[t.id] else { added.append(t.id); continue }
            if earlier != t { updated.append(t.id) }
            if after.isPhase(t.id) || prior?.isPhase(t.id) == true { continue }
            let to = after.dates[t.id]!
            let was = prior?.pendingLabel(t.id), now = after.pendingLabel(t.id)
            if was != now {
                scheduling.append((t.id,t.title,was ?? "\(from.start) – \(from.end)",now ?? "\(to.start) – \(to.end)",direct?.contains(t.id) ?? (earlier != t)))
            } else if from != to,now == nil {
                shifted.append(Shift(id:t.id,title:t.title,direct:direct?.contains(t.id) ?? (earlier != t),before:from,after:to))
            }
        }
        guard let old else { return }
        removed = old.tasks.compactMap { after.dates[$0.id] == nil ? $0.id : nil }
        let oldOrder = old.tasks.map(\.id), newOrder = new.tasks.map(\.id)
        orderChanged = oldOrder != newOrder
        if orderChanged {
            let positions = Dictionary(uniqueKeysWithValues:oldOrder.enumerated().map { ($1,$0+1) })
            let common = newOrder.filter { positions[$0] != nil }
            if movedIDs != nil || common != oldOrder.filter({ after.dates[$0] != nil }) {
                for (i,id) in newOrder.enumerated() where movedIDs?.contains(id) ?? true {
                    if let from = positions[id], from != i+1 { moved.append(["id":id,"before":from,"after":i+1]) }
                }
            }
        }
    }
    var delivery:String {
        if awaitingDates { return "交付日期待排" }
        guard let beforeEnd else { return "交付 \(afterEnd)" }
        if days == 0 { return "交付日不变 · \(afterEnd)" }
        return "\(beforeEnd) → \(afterEnd) · \(days > 0 ? "推迟" : "提前") \(abs(days)) 个自然日"
    }
    var summary:String {
        var parts = [String]()
        if !added.isEmpty { parts.append("新增 \(added.count) 项") }
        if !removed.isEmpty { parts.append("删除 \(removed.count) 项") }
        if updated.count == 1, let task = revised.tasks.first(where: { $0.id == updated[0] }) {
            parts.append("修改「\(task.title.prefix(26))」")
        } else if !updated.isEmpty { parts.append("修改 \(updated.count) 项") }
        if !moved.isEmpty { parts.append("调整任务顺序") }
        if let original {
            if original.calendar != revised.calendar { parts.append("修改工作日历") }
            if original.start != revised.start { parts.append("调整项目开始日") }
            if original.name != revised.name { parts.append("修改项目名称") }
            if original.baseline != revised.baseline { parts.append(revised.baseline == nil ? "清除基线" : "设置基线") }
            if original.name != revised.name { parts.append(original.name+" → "+revised.name) }
            if original.edition != revised.edition { parts.append("交付命名") }
            if original.fields != revised.fields { parts.append("自定义字段") }
            if original.layout != revised.layout { parts.append("调整排版") }
            if original.cardWorkspace != revised.cardWorkspace { parts.append("调整共享视图或自由板") }
        }
        if followers > 0 { parts.append("联动 \(followers) 项") }
        if days != 0 { parts.append("交付\(days > 0 ? "推迟" : "提前") \(abs(days)) 天") }
        return parts.isEmpty ? "保存项目" : parts.joined(separator:" · ")
    }
    func object(limit:Int = .max) throws -> [String:Any] {
        let counts = ["added":added.count,"updated":updated.count,"deleted":removed.count,
                      "moved":moved.count,"shifted":shifted.count,"linked":followers]
        var result:[String:Any] = ["added":Array(added.prefix(limit)),"updated":Array(updated.prefix(limit)),
                                  "deleted":Array(removed.prefix(limit)),"counts":counts,
                                  "shifted":shifted.prefix(limit).map(\.object),"afterEnd":afterEnd.description]
        if awaitingDates { result["afterEnd"] = NSNull() }
        if !scheduling.isEmpty {
            result["scheduling"] = scheduling.prefix(limit).map { ["id":$0.id,"before":$0.before,"after":$0.after,"direct":$0.direct] as [String:Any] }
        }
        if scheduling.count>limit || counts.values.contains(where:{ $0 > limit }) { result["truncated"] = true }
        if let original {
            result["beforeEnd"] = beforeEnd?.description as Any? ?? NSNull()
            result["calendarDays"] = (beforeEnd == nil || awaitingDates) ? NSNull() as Any : days
            result["calendarChanged"] = original.calendar != revised.calendar
            result["orderChanged"] = orderChanged
            result["baselineChanged"] = original.baseline != revised.baseline
            if !moved.isEmpty { result["moved"] = Array(moved.prefix(limit)) }
            let earlier = original.layout ?? PlanLayout()
            if earlier != (revised.layout ?? PlanLayout()) {
                result["beforeLayout"] = try JSONSerialization.jsonObject(with:encoder.encode(earlier))
            }
        }
        return result
    }
    var changes:[RevisionChange] {
        guard let original else { return [] }
        var items = [RevisionChange]()
        func compare(_ field:String,_ old:String,_ new:String,task:Task? = nil) {
            if old != new {
                items.append(RevisionChange(id:task?.id,title:task?.title ?? "项目",field:field,before:old,after:new))
            }
        }
        compare("项目名称",original.name,revised.name)
        if original.edition != revised.edition {
            compare("交付文件名",(original.edition ?? DeliveryEdition()).name(original.name),(revised.edition ?? DeliveryEdition()).name(revised.name))
        }
        compare("项目开始",original.start.description,revised.start.description)
        compare("预计交付",beforeEnd?.description ?? "待排",awaitingDates ? "待排":afterEnd.description)
        compare("日历",original.calendar.preset,revised.calendar.preset)
        compare("每周休息",original.calendar.weekend.description,revised.calendar.weekend.description)
        compare("休假日",original.calendar.holidays.description,revised.calendar.holidays.description)
        compare("补班日",original.calendar.workdays.description,revised.calendar.workdays.description)
        if original.baseline != revised.baseline {
            let names = [original,revised].map { $0.baseline.map { "\($0.name) · \($0.created)" } ?? "无" }
            compare("基线",names[0],names[1])
        }
        if original.fields != revised.fields {
            for c in Column.allCases { compare("列名 · "+c.label,original.columnName(c),revised.columnName(c)) }
            for key in ProjectFields.states { compare("状态名 · "+key,original.fields?.statesByName[key] ?? key,revised.fields?.statesByName[key] ?? key) }
            func options(_ p:Plan)->String {
                guard let fields = p.fields else { return "" }
                return (fields.columns.map { $0.name+" "+$0.options.map(\.name).joined(separator:"、") }+fields.business.map(\.name)+[fields.showLate ? "显示已延期":""]).joined(separator:"  ")
            }
            compare("选项",options(original),options(revised))
        }
        if original.cardWorkspace != revised.cardWorkspace {
            let old = original.cardWorkspace ?? CardWorkspace(), new = revised.cardWorkspace ?? CardWorkspace()
            compare("共享视图与自由板",old.summary,new.summary == old.summary ? new.summary+"（布局或内容已调整）":new.summary)
        }
        if original.layout != revised.layout {
            let layouts = [original,revised].map { p in
                let l = p.layout ?? PlanLayout()
                let widths = l.widths.keys.sorted().map { "\($0)=\(l.widths[$0]!)" }.joined(separator:",")
                return [l.view.rawValue,l.density.label,l.scale.label,l.links ? "依赖线" : "隐藏依赖线",
                        l.critical == true ? "关键路径" : "",l.showBaseline == true ? "显示基线" : "",
                        l.split.map { "\($0)%" } ?? "自动分栏",l.ganttColumns.map(\.label).joined(separator:"/"),
                        l.tableColumns.map(\.label).joined(separator:"/"),widths].filter { !$0.isEmpty }.joined(separator:" · ")
            }
            compare("排版",layouts[0],layouts[1])
        }
        let prior = Dictionary(uniqueKeysWithValues:original.tasks.map { ($0.id,$0) })
        let current = Dictionary(uniqueKeysWithValues:revised.tasks.map { ($0.id,$0) })
        func cardFields(_ a:Task?,_ b:Task?) {
            compare("优先级",a?.priority ?? "",b?.priority ?? "",task:b ?? a)
            compare("受阻",a?.blocked ?? "",b?.blocked ?? "",task:b ?? a)
            compare("目标日",a?.due?.description ?? "",b?.due?.description ?? "",task:b ?? a)
        }
        for id in added {
            let t = current[id]!
            compare("新增","",t.title,task:t)
            cardFields(nil,t)
        }
        for id in removed {
            let t = prior[id]!
            compare("删除",t.title,"",task:t)
            cardFields(t,nil)
        }
        for row in moved {
            compare("行序",String(row["before"]!),String(row["after"]!),task:current[row["id"]!])
        }
        for id in updated {
            let a = prior[id]!, b = current[id]!
            compare("名称",a.title,b.title,task:b)
            compare("责任人",a.owner,b.owner,task:b)
            cardFields(a,b)
            compare("阶段",a.phase,b.phase,task:b)
            if a.parentId != b.parentId {
                let from = a.parentId.map { "#\($0) " + prior[$0]!.title } ?? "顶层"
                let to = b.parentId.map { "#\($0) " + current[$0]!.title } ?? "顶层"
                compare("父任务",from,to,task:b)
            }
            compare("工期",String(a.duration),String(b.duration),task:b)
            compare("最早开始",a.start?.description ?? "自动",b.start?.description ?? "自动",task:b)
            compare("前置",a.pred,b.pred,task:b)
            compare("进度",a.progressText,b.progressText,task:b)
            if a.businessState != b.businessState { compare("业务状态",original.statusText(a),revised.statusText(b),task:b) }
            if a.values != b.values {
                for c in revised.fields?.columns ?? [] {
                    compare(c.name,c.display(a.values?[c.id] ?? []),c.display(b.values?[c.id] ?? []),task:b)
                }
            }
            if a.state != b.state { compare("状态",a.status,b.status,task:b) }
            compare("排期方式",a.unscheduled == true ? "待排":(a.fixed == nil ? "自动":"原表"),b.unscheduled == true ? "待排":(b.fixed == nil ? "自动":"原表"),task:b)
            compare("计时",a.continuous == true ? "连续":"工作日",b.continuous == true ? "连续":"工作日",task:b)
            compare("任务补班",(a.extraDays ?? []).description,(b.extraDays ?? []).description,task:b)
            compare("缓冲",a.links.compactMap(\.bufferUntil).description,b.links.compactMap(\.bufferUntil).description,task:b)
            compare("描述",a.note,b.note,task:b)
            compare("实际完工",a.actual?.description ?? "",b.actual?.description ?? "",task:b)
            compare("剩余工期",a.remaining.map(String.init) ?? "",b.remaining.map(String.init) ?? "",task:b)
            compare("统计日",a.asOf?.description ?? "",b.asOf?.description ?? "",task:b)
        }
        for state in scheduling {
            compare(state.direct ? "排期":"联动",state.before,state.after,task:current[state.id])
        }
        for s in shifted {
            let ranges = [s.before,s.after].map { $0.start == $0.end ? $0.start.description : "\($0.start) – \($0.end)" }
            compare(s.direct ? "排期" : "联动",ranges[0],ranges[1],task:current[s.id])
        }
        return items
    }
}

struct Variance {
    let id:Int
    let title:String
    let planned:Span?
    let current:Span?
    var days:Int? {
        guard let planned, let current else { return nil }
        return current.end - planned.end
    }
    var object:[String:Any] {
        var json:[String:Any] = ["id":id,"title":title]
        if let planned { json["baseline"] = [planned.start.description,planned.end.description] }
        if let current { json["actual"] = [current.start.description,current.end.description] }
        if let days { json["calendarDays"] = days }
        return json
    }
}
extension Baseline {
    func variances(_ plan:Plan,_ schedule:Schedule) -> [Variance] {
        var result = plan.tasks.map { Variance(id:$0.id,title:$0.title,planned:dates[$0.id],current:schedule.dates[$0.id]) }
        for id in dates.keys.sorted() where schedule.dates[id] == nil {
            result.append(Variance(id:id,title:titles[id] ?? "#\(id)",planned:dates[id],current:nil))
        }
        return result
    }
}
