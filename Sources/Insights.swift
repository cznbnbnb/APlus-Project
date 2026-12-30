import Foundation

struct DeadlineRow {
    let task:Task
    let latest:Span
    let margin:Int
}
struct StaffingConflict {
    let owner:String
    let ids:[Int]
    let span:Span
    let count:Int
}
struct WorkReview {
    var ready = [Int]()
    var verify = [Int:[String]]()
    var blocked = [Int:[String]]()
    var unlocks = [Int:[Int]]()
}

extension Schedule {
    func relatives(of id:Int) -> Set<Int> {
        var result:Set<Int> = [id]
        for up in [true,false] {
            var stack = [id]
            while let current = stack.popLast() {
                let ids = up ? outline.tasks[outline.index[current]!].links.map(\.id) : successors[current] ?? []
                for linked in ids where result.insert(linked).inserted { stack.append(linked) }
            }
        }
        return result
    }

    // Propagate an absolute deadline backward through each edge, including FF/SF offsets.
    func latest(_ target:Day,milestone:Int?,calendar:WorkCalendar) throws -> [DeadlineRow] {
        if let milestone { try require(dates[milestone] != nil && !pending.contains(milestone),"目标任务不存在或尚未排期。") }
        if mixed {
            let lookup = Dictionary(uniqueKeysWithValues:outline.tasks.map { ($0.id,timingTask($0)) })
            let upper = try Self.backward(order,lookup,calendar,target,milestone,phaseMembers,dates)
            return outline.tasks.compactMap { t in
                guard let latest = upper[t.id] else { return nil }
                let cal = t.calendar(calendar), start = dates[t.id]!.start
                let margin = latest.start >= start ? cal.count(from:start+1,to:latest.start) : -cal.count(from:latest.start+1,to:start)
                return DeadlineRow(task:t,latest:latest,margin:margin)
            }
        }
        let finish = try calendar.shift(target,by:0,backward:true)
        guard let first = workdays.first else { return [] }
        let d = finish>=first ? calendar.count(from:first,to:finish)-1 : -calendar.count(from:finish,to:first-1)
        let upper = Self.latestStarts(order,positions,phaseMembers,d,milestone) { id in
            timingTask(outline.tasks[outline.index[id]!]).links
        }
        var previous = [Day](), upcoming = workdays
        func date(_ index:Int) throws -> Day {
            if index<0 {
                while previous.count < -index { previous.append(try calendar.shift(previous.last ?? first,by:-1)) }
                return previous[-index-1]
            }
            while index>=upcoming.count { upcoming.append(try calendar.shift(upcoming.last!,by:1)) }
            return upcoming[index]
        }
        return try outline.tasks.compactMap { t in
            guard let s = upper[t.id] else { return nil }
            return DeadlineRow(task:t,latest:try Span(start:date(s),end:date(s+max(0,t.duration-1))),margin:s-positions[t.id]!.0)
        }
    }

    // A one-day reduction only helps when every path to delivery uses that day's
    // work. Each chain holds the mandatory finishes shared by all binding paths.
    // Intersect at joins; never treat parallel zero-slack paths as independent wins.
    func compressionCandidates() -> [Task] {
        if mixed {
            // Different calendars can absorb a reduction. Only show a verified gain.
            var plan = Plan(version:4,name:"试算",start:defaultStart,calendar:calendar,nextId:(outline.index.keys.max() ?? 0)+1,tasks:outline.tasks)
            var results = [Task]()
            for i in plan.tasks.indices {
                let t = plan.tasks[i]
                guard !isPhase(t.id),t.duration>1,t.progress<100,t.fixed==nil,slack[t.id]==0,!pending.contains(t.id) else { continue }
                plan.tasks[i].duration -= 1
                if let revised = try? Schedule(plan),revised.end<end { results.append(t) }
                plan.tasks[i].duration += 1
            }
            return results
        }
        var parent = [0], depth = [0], nodes = [0], starts = [Int:Int](), finishes = [Int:Int]()
        func common(_ a:Int,_ b:Int) -> Int {
            var l = a, r = b
            while l != r {
                if depth[l] >= depth[r] { l = parent[l] } else { r = parent[r] }
            }
            return l
        }
        var delivery:Int?
        for id in order {
            let task = timingTask(outline.tasks[outline.index[id]!])
            let (a,b) = positions[id]!
            if let members = phaseMembers[id] {
                for member in members {
                    if positions[member]!.0 == a {
                        let cause = starts[member]!
                        starts[id] = common(starts[id] ?? cause,cause)
                    }
                    if positions[member]!.1 == b {
                        let cause = finishes[member]!
                        finishes[id] = common(finishes[id] ?? cause,cause)
                    }
                }
                continue
            }
            var head:Int? = a == 0 || (task.start ?? workdays[0]) > workdays[a-1] ? 0:nil
            var fixedFinish = false
            for link in task.links {
                let (s,f) = positions[link.id]!
                guard link.bound(s,f,b-a) == a else { continue }
                let cause = (link.type == .SS || link.type == .SF) ? starts[link.id]! : finishes[link.id]!
                head = common(head ?? cause,cause)
                if link.type == .FF || link.type == .SF { fixedFinish = true }
            }
            let start = head ?? 0
            starts[id] = start
            let finish:Int
            if !fixedFinish && b>a && task.progress<100 && !isPhase(id) {
                finish = nodes.count
                nodes.append(id); parent.append(start); depth.append(depth[start]+1)
            } else { finish = start }
            finishes[id] = finish
            if workdays[b] == end { delivery = common(delivery ?? finish,finish) }
        }
        var i = delivery ?? 0, candidates = Set<Int>()
        while i != 0 { candidates.insert(nodes[i]); i = parent[i] }
        return outline.tasks.filter { candidates.contains($0.id) }
    }

    func waitDetails(for id:Int,calendar:WorkCalendar) -> [[String]] {
        guard let i = outline.index[id] else { return [] }
        guard !isPhase(id) else { return [["—","—","阶段起止由子任务汇总"]] }
        let t = timingTask(outline.tasks[i]), span = dates[id]!
        if let label = pendingLabel(id) { return [["—","—",label]] }
        if let fixed = t.fixed { return [[fixed.start.description,fixed.end.description,"保留原表日期"]] }
        let calendar = t.calendar(calendar)
        let (a,b) = positions[id]!
        var bounds = [(String,Int,Int)]()
        for edge in t.links {
            let (s,f) = positions[edge.id]!
            var limit = edge.bound(s,f,b-a)
            if mixed,let date = try? edge.earliest(after:dates[edge.id]!,offset:max(0,t.duration-1),calendar:calendar) {
                limit = min(a,date-workdays[0])
            }
            let name = outline.tasks[outline.index[edge.id]!].title
            bounds.append(("\(outline.row(edge.id)) \(name) · \(edge.type.rawValue)",limit-edge.lag,limit))
        }
        let earliest = t.start.map { d in workdays.firstIndex { $0 >= d } ?? a } ?? 0
        var rows = [[String]]()
        func explain(_ day:Day) -> String {
            if !calendar.works(day) {
                return calendar.holidays.contains(day) ? "自定义休息日" : (calendar.preset=="CN" && WorkCalendar.cnHolidays.contains(day) ? "节假日" : "每周休息日")
            }
            var reasons = [String]()
            if let d = t.start,day<d { reasons.append("最早开始 \(d)") }
            for (name,base,limit) in bounds where limit>0 && limit<workdays.count && day<workdays[limit] {
                reasons.append((base<=0 || (base<workdays.count && day>=workdays[base]) ? "等待间隔 · ":"等待前置 · ")+name)
            }
            return reasons.isEmpty ? "项目起点" : reasons.joined(separator:"、")
        }
        let anchors = bounds.map { max(0,min(a,$0.1,$0.2)-1) }
        let first = anchors.min() ?? 0
        var day = first == 0 ? min(defaultStart,projectStart):workdays[first]
        if let start = t.start,first>0 && start<day { day = max(workdays[0],start) }
        var from = day, last = ""
        while day<span.start {
            let reason = explain(day)
            if reason != last {
                if !last.isEmpty { rows.append([from.description,(day-1).description,last]) }
                last = reason; from = day
            }
            day = day+1
        }
        if !last.isEmpty { rows.append([from.description,(day-1).description,last]) }
        var causes = bounds.filter { $0.2==a }.map { $0.0 }
        if t.start != nil && earliest==a { causes.append("最早开始日") }
        if causes.isEmpty { causes.append("项目起点") }
        rows.append([span.start.description,span.end.description,"排定 · "+causes.joined(separator:"、")])
        return rows
    }

    private func staffingEvents(owner:String?) -> [String:[Int:[Int]]] {
        var events = [String:[Int:[Int]]]()
        for t in outline.tasks where t.duration>0 && !t.owner.isEmpty && !pending.contains(t.id) && !isPhase(t.id) {
            let (a,b) = positions[t.id]!
            var ranges = [a..<(b+1)]
            if mixed && t.continuous != true {
                let cal = t.calendar(calendar)
                ranges = []
                var first = a
                for i in a...b where !cal.works(workdays[i]) {
                    if first<i { ranges.append(first..<i) }
                    first = i+1
                }
                if first<=b { ranges.append(first..<(b+1)) }
            }
            for who in Set(t.owner.parts) where owner == nil || owner == who {
                for range in ranges {
                    events[who,default:[:]][range.lowerBound,default:[]].append(t.id)
                    events[who,default:[:]][range.upperBound,default:[]].append(-t.id)
                }
            }
        }
        return events
    }

    // The board only needs the union of overlapping dates, never the cross
    // product of concurrent tasks. Keep the detailed lists for the owner report.
    func overlapSpans() -> [Int:[Span]] {
        var result = [Int:[Span]]()
        for points in staffingEvents(owner:nil).values {
            var active = Set<Int>(), start = 0
            for index in points.keys.sorted() {
                let previous = active.count
                for change in points[index]! where change<0 {
                    let id = -change
                    if previous>1 {
                        let lo = max(start,positions[id]!.0)
                        result[id,default:[]].append(Span(start:workdays[lo],end:workdays[index-1]))
                    }
                    active.remove(id)
                }
                for change in points[index]! where change>0 { active.insert(change) }
                if previous<2 && active.count>1 { start = index }
                if previous>1 && active.count==1,let id = active.first,positions[id]!.0<index {
                    let lo = max(start,positions[id]!.0)
                    result[id,default:[]].append(Span(start:workdays[lo],end:workdays[index-1]))
                }
            }
        }
        return result
    }

    func conflicts(owner:String? = nil) -> [StaffingConflict] {
        let events = staffingEvents(owner:owner)
        var reports = [StaffingConflict]()
        for who in events.keys.sorted() {
            let points = events[who]!
            var prior = 0, active = Set<Int>()
            for index in points.keys.sorted() {
                if active.count>1 {
                    reports.append(StaffingConflict(owner:who,ids:active.sorted { outline.row($0)<outline.row($1) },
                        span:Span(start:workdays[prior],end:workdays[index-1]),count:index-prior))
                }
                for event in points[index]! {
                    if event<0 { active.remove(-event) } else { active.insert(event) }
                }
                prior = index
            }
        }
        return reports
    }

    func readiness(on day:Day,calendar:WorkCalendar) throws -> WorkReview {
        var report = WorkReview()
        // Completion today can enable an FS successor no earlier than the next working day.
        for (row,task) in outline.tasks.enumerated() where task.progress<100 && !outline.hasChildren(row) {
            if let reason = task.blocked ?? pendingLabel(task.id) { report.blocked[task.id] = [reason]; continue }
            if task.hasStarted { continue }
            let calendar = task.calendar(calendar)
            let next = try calendar.shift(day,by:1,backward:true)
            var blockers = [String](), doubts = [String](), waiting = Set<Int>()
            if !calendar.works(day) { blockers.append("非工作日") }
            let earliest = task.fixed?.start ?? task.start ?? (task.links.isEmpty ? defaultStart:projectStart)
            if earliest>day { blockers.append("最早开始 \(earliest)") }
            var canUnlock = calendar.works(day) && earliest <= next
            for edge in task.links {
                let index = outline.index[edge.id]!
                guard let events = outline.predecessorEvents(index,for:row) else { continue }
                let parent = outline.tasks[index]
                let finishBased = edge.type == .FS || edge.type == .FF
                let bound = edge.bound(0,0,max(task.duration-1,0))
                if finishBased && events.finished,let actual = events.actual {
                    let anchorBefore = edge.type == .FS || edge.lag>0
                    let date = try calendar.shift(actual,by:bound,backward:anchorBefore)
                    if date>day { blockers.append("\(parent.title) · 最早 \(date)") }
                    if date>next { canUnlock = false }
                } else if finishBased && !events.finished {
                    if bound>0 { blockers.append("等待 \(parent.title) 完成") }
                    else { doubts.append("核实 \(parent.title) 能否按期完成") }
                    if let last = events.lastOpen { waiting.insert(last) }
                    else { canUnlock = false }
                    if bound>1 { canUnlock = false }
                } else if !finishBased && !events.started {
                    if bound>0 { blockers.append("等待 \(parent.title) 开始") }
                    else { doubts.append("核实 \(parent.title) 开始时间") }
                    canUnlock = false
                } else if finishBased || bound>0 {
                    doubts.append("核实 \(parent.title) 的实际\(finishBased ? "完工":"开始")时间")
                    canUnlock = false
                }
            }
            if blockers.isEmpty && doubts.isEmpty { report.ready.append(task.id) }
            if !blockers.isEmpty { report.blocked[task.id] = blockers+doubts }
            else if !doubts.isEmpty { report.verify[task.id] = doubts }
            if canUnlock,waiting.count == 1,let id = waiting.first {
                report.unlocks[id,default:[]].append(task.id)
            }
        }
        return report
    }

    func addInsights(_ result:inout [String:Any],options f:Fields,calendar:WorkCalendar) throws {
        let day = try f["date"].map(Day.init) ?? Day.today
        let report = try readiness(on:day,calendar:calendar)
        let anchor = try f["milestone"].map { try integer($0,"里程碑 ID") }
        if let anchor {
            guard let i = outline.index[anchor],isScheduledMilestone(outline.tasks[i]) else { throw Issue("请选择已排期的里程碑。") }
        }
        let target = try f["deadline"].map(Day.init) ?? anchor.flatMap { dates[$0]?.end } ?? end
        result["date"] = day.description
        result["deadline"] = target.description
        result["latest"] = try latest(target,milestone:anchor,calendar:calendar).map { r -> [String:Any] in
            ["id":r.task.id,"start":r.latest.start.description,"end":r.latest.end.description,"margin":r.margin]
        }
        result["compression"] = compressionCandidates().map(\.id)
        result["ready"] = report.ready
        result["verify"] = Dictionary(uniqueKeysWithValues:report.verify.map { (String($0.key),$0.value) })
        result["blocked"] = Dictionary(uniqueKeysWithValues:report.blocked.map { (String($0.key),$0.value) })
        result["unlocks"] = Dictionary(uniqueKeysWithValues:report.unlocks.map { (String($0.key),$0.value) })
        result["overlap"] = conflicts(owner:f["owner"]).map { c -> [String:Any] in
            ["owner":c.owner,"ids":c.ids,"start":c.span.start.description,"end":c.span.end.description,"workdays":c.count]
        }
        if let raw = f["task"] {
            let id = try integer(raw,"任务 ID")
            try require(outline.index[id] != nil,"找不到该任务。")
            result["chain"] = relatives(of:id).sorted { outline.row($0)<outline.row($1) }
            result["wait"] = waitDetails(for:id,calendar:calendar)
            result["progressChecks"] = try JSONSerialization.jsonObject(with:encoder.encode(progressChecks(id)))
        }
    }
}
