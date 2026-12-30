import Foundation

// Only the desktop uses this compact typed response. The public CLI schema is unchanged.
private struct RenderTask:Encodable {
    let id:Int, row:Int, depth:Int, parentId:Int?, title:String, owner:String, phase:String, note:String
    let start:String?,end:String?, rowPred:String, status:String, lane:String, cardStatus:String, priority:String?, progress:Int?, duration:Int
    let childSchedule:Schedule.PhaseSummary?, phaseSummary:Schedule.PhaseSummary?
    let groupSummaries:[Int:Schedule.PhaseSummary]?
    let successors:[Int],drivingPredecessors:[Int],critical:Bool,slackWorkdays:Int?
    let displayStatus:String?, displayValues:[String:String]?, overdue:Int?
    let startBlocker:String?, startBlockerId:Int?, finishBlocker:String?, finishBlockerId:Int?
    let startBlockerIds:[Int]?, finishBlockerIds:[Int]?, progressConflict:String?, progressTimingNote:String?
    let due:Day?, blocked:String?, continuous:Bool?, extraDays:[Day]?, actual:Day?, remaining:Int?, asof:Day?, forecast:Day?, scheduling:String?
}
private struct Payload:Encodable {
    let plan:Plan
    let tasks:[RenderTask]
}
private var cache=[(String,Plan,Day)]()
func cachedPlan(_ key:String?) -> Plan? {
    guard let key else {return nil}
    return cache.first(where:{$0.0==key})?.1
}
// Only non-scheduling changes may reuse a previously validated delivery date.
func cachedEnd(_ key:String)->Day? { cache.first(where:{$0.0==key})?.2 }
func rememberTextEdit(_ plan:Plan,_ end:Day)->String {
    let key=UUID().uuidString
    cache.append((key,plan,end))
    if cache.count>4 {cache.removeFirst()}
    return key
}
// The first row ID and depth distinguish adjacent segments even if the names repeat.
func namedPhases(_ plan:Plan,_ schedule:Schedule) -> [Int:[Int:Schedule.PhaseSummary]] {
    var groups = [Int:[Int:Schedule.PhaseSummary]]()
    if plan.tasks.contains(where:{ !$0.phase.isEmpty }) {
        for case .group(let group) in grouped(plan,schedule) {
            groups[group.key.first,default:[:]][group.key.depth] = group.summary
        }
    }
    return groups
}
func renderPayload(_ plan:Plan,_ s:Schedule,_ body:inout SheetJSON) throws {
    let key=UUID().uuidString
    cache.append((key,plan,s.end))
    if cache.count>4 {cache.removeFirst()}
    var strings=[Int:String]()
    func date(_ d:Day)->String {
        if let value=strings[d.n]{return value}
        let value=d.description;strings[d.n]=value;return value
    }
    let phases = namedPhases(plan,s)
    let rows=plan.tasks.enumerated().map { (i,t) -> RenderTask in
        let id=t.id, span=s.dates[id]!,pending=s.pending.contains(id)
        let checks=s.progressChecks(id), summary=s.childPhases[id]
        return RenderTask(id:id,row:i+1,depth:s.outline.depth[i],parentId:t.parentId,title:t.title,owner:t.owner,phase:t.phase,note:t.note,
            start:pending ? nil:date(span.start),end:pending ? nil:date(span.end),rowPred:s.outline.predecessors(t),status:t.status,
            lane:t.kanbanLane.rawValue,cardStatus:t.cardStatus,priority:t.priority,
            progress:t.unknownProgress ? nil:t.progress,duration:t.duration,childSchedule:summary?.start == nil ? nil:summary,
            phaseSummary:summary,groupSummaries:phases[id],
            successors:s.successors[id] ?? [],drivingPredecessors:s.driving[id] ?? [],
            critical:!pending && s.slack[id]==0,slackWorkdays:pending ? nil:s.slack[id],
            displayStatus:plan.fields == nil ? nil : plan.statusText(t),
            displayValues:plan.fields.map { schema in Dictionary(uniqueKeysWithValues:schema.columns.map { ($0.id,$0.display(t.values?[$0.id] ?? [])) }) },
            overdue:plan.fields?.showLate == true ? plan.late(t,s):nil,
            startBlocker:checks.startBlocker,startBlockerId:checks.startBlockerIds.first,
            finishBlocker:checks.finishBlocker,finishBlockerId:checks.finishBlockerIds.first,
            startBlockerIds:checks.startBlockerIds.isEmpty ? nil:checks.startBlockerIds,
            finishBlockerIds:checks.finishBlockerIds.isEmpty ? nil:checks.finishBlockerIds,
            progressConflict:checks.progressConflict,progressTimingNote:checks.progressTimingNote,
            due:t.due,blocked:t.blocked,continuous:t.continuous,
            extraDays:t.extraDays,actual:t.actual,remaining:t.remaining,asof:t.asOf,forecast:s.forecast[id],scheduling:s.pendingLabel(id))
    }
    body["ok"]=true;body["token"]=key
    body["cardLanes"] = KanbanLane.allCases.map { ["status":$0.rawValue,"title":$0.title] }
    if plan.agile { body["lanes"] = body["cardLanes"] }
    body["start"]=date(s.projectStart);body["end"]=date(s.end);body["workdays"]=s.workCount
    body["forecastEnd"]=date(s.forecastEnd);body["style"]=try object(plan.layout ?? PlanLayout())
    body["holidays"]=WorkCalendar.cnHolidays.map(\.description);body["workdates"]=WorkCalendar.cnWorkdays.map(\.description)
    try plan.reportLayout(in:&body)
    body["_render"]=try JSONEncoder().encode(Payload(plan:plan,tasks:rows))
}
func desktopResponse(_ request:SheetJSON) throws->Data {
    var response=try desktop(request)
    let rendered=response.removeValue(forKey:"_render") as? Data
    var result=try JSONSerialization.data(withJSONObject:response,options:[.withoutEscapingSlashes])
    if let rendered {
        // Both fragments come exclusively from JSON encoders and have object roots.
        result.removeLast();result.append(44);result.append(rendered.dropFirst())
    }
    result.append(10)
    return result
}
