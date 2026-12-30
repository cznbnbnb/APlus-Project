import Foundation
#if os(macOS)
import CryptoKit
#endif

extension Data {
    var projectRevision:String { SHA256.hash(data:self).map { String(format:"%02x",$0) }.joined() }
}

typealias Fields = [String:String]
func integer(_ s:String, _ name:String) throws -> Int {
    guard let value = Int(s.clean) else { throw Issue("\(name) 需要整数。") }
    return value
}
func checkKeys(_ options:Fields,_ allowed:[String]) throws {
    if let wrong = options.keys.first(where: { !allowed.contains($0) }) { throw Issue("无法识别字段 \(wrong)。可用字段 " + allowed.joined(separator:", ")) }
}
extension Plan {
    func reportLayout(in result:inout [String:Any]) throws {
        let style = layout ?? PlanLayout()
        // Keep layout identical to saved and previewed layouts, including older documents.
        result["layout"] = try JSONSerialization.jsonObject(with:encoder.encode(style))
        result["visibleCaptions"] = GanttField.allCases.filter(style.visibleCaptions.contains).map(\.rawValue)
    }

    func insertionSlot(_ f:Fields) throws -> TaskSlot {
        let keys = ["before","after","parent"].filter { f[$0] != nil }
        try require(keys.count <= 1,"before、after 和 parent 只能选择一个。")
        let override = f["phase"]?.clean
        guard let key = keys.first else {
            return TaskSlot(index:tasks.count,parentId:nil,phase:override ?? "")
        }
        let anchor = try integer(f[key]!,"目标 ID")
        if key == "parent",anchor == 0 {
            return TaskSlot(index:tasks.count,parentId:nil,phase:override ?? tasks.last?.phase ?? "")
        }
        var slot:TaskSlot
        if key == "parent",let last = tasks.last,last.id == anchor || last.parentId == anchor {
            // Adding a run of siblings at the end needs no outline rebuild per item.
            slot = TaskSlot(index:tasks.count,parentId:anchor,phase:last.phase)
        } else {
            let i = try index(anchor)
            if key == "before" { slot = TaskSlot(index:i,parentId:tasks[i].parentId,phase:tasks[i].phase) }
            else {
                let outline = try TaskOutline(tasks)
                slot = key == "after" ? outline.beside(i,after:true) : outline.inside(i)
            }
        }
        if let override {
            try require(slot.parentId == nil || override == slot.phase,"子任务需要与父任务在同一阶段。")
            slot.phase = override
        }
        return slot
    }

    mutating func moveTasks(_ ids:[Int],fields f:Fields) throws -> [Int] {
        try checkKeys(f,["before","after","parent","phase","direction"])
        let outline = try TaskOutline(tasks), selected = Set(ids)
        try require(!ids.isEmpty && ids.count == selected.count,"移动需要一组不重复的任务 ID。")
        if let missing = ids.first(where:{ outline.index[$0] == nil }) { throw Issue("找不到任务 #\(missing)。") }
        let block = outline.block(selected)
        let slot:TaskSlot
        if let raw = f["direction"] {
            guard f.count == 1,let direction = TaskDirection(rawValue:raw) else {
                throw Issue("direction 请单独使用，可选 indent、outdent、up、down。")
            }
            guard let relative = outline.destination(direction,for:block) else {
                throw Issue("选区需在同一父任务和阶段下，且该方向有可用位置。")
            }
            slot = relative
        } else if f["before"] == nil && f["after"] == nil && f["parent"] == nil {
            slot = TaskSlot(index:tasks.count,parentId:nil,phase:f["phase"]?.clean ?? tasks[block.roots[0]].phase)
        } else {
            slot = try insertionSlot(f)
            if let target = f["before"] ?? f["after"], let id = Int(target.clean),let i = outline.index[id] {
                try require(!block.indices.contains(i),"目标不能是正在移动的任务或它的后代。")
            }
        }
        let moving = block.indices.map { tasks[$0].id }
        try move(block,to:slot)
        return moving
    }

    mutating func changePhase(_ op:String,id:Int?,fields:Fields) throws -> [Int] {
        guard let id else { throw Issue("请指定阶段首项或母任务的固定 ID。") }
        let moving = op == "move-phase"
        try checkKeys(fields,moving ? ["depth","start"]:["depth"])
        let depth = try fields["depth"].map { try integer($0,"阶段层级") }
        let schedule = try Schedule(self)
        let phase = try schedule.phase(first:id,depth:depth)
        if moving {
            guard let start = fields["start"] else { throw Issue("请用 --start 指定阶段的新开始日期。") }
            self = try movingPhase(first:id,depth:depth,to:Day(start),schedule:schedule)
            return phase.range.compactMap { i in
                let member = tasks[i].id
                return schedule.isPhase(member) || schedule.pending.contains(member) ? nil:member
            }
        }
        self = try dissolvingPhase(first:id,depth:depth,schedule:schedule)
        return phase.range.compactMap { i in
            let task = schedule.outline.tasks[i]
            return depth != nil || task.parentId == id ? task.id:nil
        }
    }

    // The caller always edits a value copy and validates the whole result before committing.
    @discardableResult
    mutating func change(_ op:String, id:Int? = nil, fields f:Fields = [:],references:TaskOutline? = nil,
                         updateIndex:Int? = nil,deferProgress:Bool = false,choose:((RestDate)->String)? = nil) throws -> Int? {
        if !deferProgress && !Set(f.keys).isDisjoint(with:["status","progress","actual","pred","adjust-link"]) {
            var candidate = self
            let target = try candidate.change(op,id:id,fields:f,references:references,updateIndex:updateIndex,
                                              deferProgress:true,choose:choose)
            try candidate.validateProgress(from:self)
            self = candidate
            return target
        }
        let fields = ["title","owner","phase","start","end","duration","pred","progress","note","remaining","asof","actual","status","blocked","due","priority","continuous","extra-days","nonwork","end-mode","buffer","adjust-link"] + (self.fields?.columns.map(\.id) ?? [])
        func taskID() throws -> Int {
            guard let id else { throw Issue("需要指定任务 ID。") }
            return id
        }
        switch op {
        case "layout":
            try require(id == nil, "排版不接受任务 ID。")
            try checkKeys(f,["view","density","columns","widths","split","scale","links","critical","baseline","captions","reset"])
            var style = layout ?? PlanLayout()
            if let v = f["reset"] {
                try require(["1","true"].contains(v), "reset 需要 true。")
                style = PlanLayout()
            }
            if let v = f["view"] {
                guard let view = PlanLayout.View(rawValue:v) else { throw Issue("视图可选 gantt 或 table。") }
                style.view = view
            }
            if let v = f["density"] {
                guard let density = Density(rawValue:v) else { throw Issue("行距可选 compact、standard 或 relaxed。") }
                style.density = density
            }
            if let v = f["scale"] {
                guard let scale = Scale(rawValue:v) else { throw Issue("时间刻度可选 fit、day、week 或 month。") }
                style.scale = scale
            }
            if let v = f["captions"] {
                if v == "default" { style.visibleCaptions = GanttField.standard }
                else if let preset = GanttCaption(rawValue:v) { style.visibleCaptions = preset.fields }
                else {
                    let fields = v.parts
                    let chosen = Set(fields.compactMap(GanttField.init(rawValue:)))
                    try require(!chosen.isEmpty && chosen.count == fields.count,
                                "标注可用逗号组合 title、duration、dates、owner、progress、status，每项限一次。也可用 default、both 或 none。")
                    style.visibleCaptions = chosen
                }
            }
            for key in ["links","critical","baseline"] {
                guard let v = f[key] else { continue }
                try require(["on","off","1","0","true","false"].contains(v),"\(key) 可选 on 或 off。")
                let on = ["on","1","true"].contains(v)
                if key == "links" { style.links = on }
                if key == "critical" { style.critical = on }
                if key == "baseline" { style.showBaseline = on }
            }
            if let v = f["split"] { style.split = v == "auto" ? nil : try integer(v,"表格宽度占比") }
            if let v = f["columns"] {
                style.columns = try v.parts.map { key in
                    guard let col = Column(rawValue:key) else { throw Issue("未知列 \(key)。") }
                    return col
                }
            }
            if let v = f["widths"] {
                if v.isEmpty { style.widths.removeAll() }
                for pair in v.parts {
                    let parts = pair.components(separatedBy:"=")
                    guard parts.count == 2, let col = Column(rawValue:parts[0].clean) else {
                        throw Issue("列宽示例 title=240,owner=80。")
                    }
                    style.widths[col.key] = parts[1].clean == "auto" ? nil : CGFloat(try integer(parts[1],"列宽"))
                }
            }
            try style.validate()
            layout = style
        case "baseline":
            try checkKeys(f,["set","clear"])
            try require(id == nil && f.count == 1,"用 --set 名称 或 --clear 设置基线。")
            if let name = f["set"] { baseline = try Baseline(self,name:name) }
            else {
                try require(["true","1"].contains(f["clear"] ?? ""),"clear 需要 true。")
                baseline = nil
            }
        case "project":
            try require(id == nil, "项目设置不接受任务 ID。")
            try checkKeys(f,["name","start","shift"])
            if let n = f["name"] { name = n.clean }
            if let s = f["start"] {
                let day = try Day(s)
                if day != start && tasks.contains(where:{ $0.start != nil }) { enableFlexibleDates() }
                start = day
            }
            if let s = f["shift"] {
                try require(f["start"] == nil,"默认起点和整份平移请分开操作。")
                let by = try integer(s,"平移工作日数")
                start = try calendar.shift(start,by:by)
                for i in tasks.indices {
                    let cal = tasks[i].calendar(calendar)
                    if let d = tasks[i].start { tasks[i].start = try cal.shift(d,by:by) }
                    if let span = tasks[i].fixed {
                        tasks[i].fixed = try Span(start:cal.shift(span.start,by:by),end:cal.shift(span.end,by:by))
                    }
                    for j in tasks[i].links.indices {
                        if let day = tasks[i].links[j].bufferUntil { tasks[i].links[j].bufferUntil = try cal.shift(day,by:by) }
                    }
                }
            }
        case "calendar":
            try require(id == nil, "工作日历不接受任务 ID。")
            try checkKeys(f,["preset","weekend","holidays","workdays"])
            if let s = f["preset"] { calendar.preset = s }
            if let s = f["weekend"] { calendar.weekend = try s.parts.map { try integer($0,"星期") } }
            if let s = f["holidays"] { calendar.holidays = try s.parts.map(Day.init) }
            if let s = f["workdays"] { calendar.workdays = try s.parts.map(Day.init) }
            try calendar.validate()
        case "add","insert","update":
            let adding = op != "update"
            try checkKeys(f,fields + (adding ? ["before","after","parent"] : []))
            let i: Int
            if adding {
                try require(id == nil && nextId < Int.max - 1, "新增任务会自动分配 ID。")
                if op == "insert" {
                    try require(f["before"] != nil || f["after"] != nil || f["parent"] != nil,"插入时请指定 before、after 或 parent。")
                }
                let slot = try insertionSlot(f)
                i = slot.index
                let backlog = agile && f["start"] == nil && f["end"] == nil && (f["pred"] ?? "").clean.isEmpty
                tasks.insert(Task(id:nextId,title:"",phase:slot.phase,parentId:slot.parentId,unscheduled:backlog ? true:nil),at:i)
                if slot.parentId != nil { version = max(2,version) }
                nextId += 1
            } else { i = try updateIndex ?? index(taskID()) }
            let initial = tasks[i]
            var t = initial
            if let v = f["title"] { t.title = v.clean }
            if let v = f["phase"]?.clean,v != t.phase {
                try require(t.parentId == nil,"请修改顶层任务的阶段，或先将此子任务升至顶层。")
                if tasks.indices.contains(i+1),tasks[i+1].parentId == t.id {
                    let end = try TaskOutline(tasks).end[i]
                    for child in (i+1)..<end { tasks[child].phase = v }
                }
                t.phase = v
            }
            if let v = f["owner"] { t.owner = v.clean }
            if let v = f["priority"]?.clean { t.priority = v.isEmpty || v == "auto" ? nil:v }
            if let v = f["note"] { t.note = v }
            if let v = f["pred"] {
                var links = try references?.resolve(v) ?? Link.parse(v)
                for j in links.indices {
                    let edge = links[j]
                    links[j].bufferUntil = t.links.first { $0.id == edge.id && $0.type == edge.type && $0.lag == edge.lag }?.bufferUntil
                }
                t.links = links
            }
            if let v = f["duration"] { t.duration = try integer(v.replacingOccurrences(of:"天",with:""), "工期") }
            if let d = f["due"] { t.due = d.isEmpty || d == "auto" ? nil : try Day(d) }
            if let v = f["continuous"] {
                try require(["true","false","on","off","1","0"].contains(v),"连续计时可选 on 或 off。")
                t.continuous = ["true","on","1"].contains(v) ? true:nil
            }
            if let v = f["extra-days"] { t.extraDays = v.clean.isEmpty ? nil : try Set(v.parts.map(Day.init)).sorted() }
            if let v = f["nonwork"] { try require(["task","project","next"].contains(v),"休息日选项可用 task、project 或 next。") }
            if let v = f["end-mode"] { try require(f["end"] != nil && ["move","duration"].contains(v),"配合结束日使用 move 或 duration。") }
            // Repeating a source value must not discard the imported interval.
            if f["end"] != nil || t.duration != initial.duration || t.links != initial.links ||
               t.continuous != initial.continuous || t.extraDays != initial.extraDays {
                t.fixed = nil
            }
            if let schema = self.fields { try schema.edit(&t,f) }
            else { try t.track(f) }
            func working(_ date:Day,column:String,task:inout Task,calendar:inout WorkCalendar) throws -> Day {
                let cal = task.calendar(calendar)
                if cal.works(date) { return date }
                let request = RestDate(id:task.id,column:column,day:date,next:try cal.shift(date,by:0))
                switch f["nonwork"] ?? choose?(request) {
                case "task": task.extraDays = ((task.extraDays ?? [])+[date]).sorted()
                case "project":
                    calendar.holidays.removeAll { $0 == date }
                    calendar.workdays.append(date); calendar.workdays.sort()
                case "next": return request.next
                default: throw Issue("\(date) 是休息日。可选择仅此任务补班、全项目补班或顺延至 \(request.next)。")
                }
                return date
            }
            if let v = f["start"],v != initial.startInput || f["nonwork"] != nil ||
                t.continuous != initial.continuous || t.extraDays != initial.extraDays {
                t.legacyStart = nil
                t.unscheduled = ["pending","待排"].contains(v.clean) ? true:nil
                if v.clean.isEmpty || v == "auto" || t.unscheduled == true { t.start = nil }
                else {
                    let relative = v.clean.first == "+" || v.clean.first == "-"
                    let from = relative && !adding ? try Schedule(self).dates[t.id]!.start : t.start ?? start
                    let requested = try t.calendar(calendar).resolveDate(v,from:from)
                    t.start = try working(requested,column:"start",task:&t,calendar:&calendar)
                }
                if t.start != initial.start || t.unscheduled != initial.unscheduled { t.fixed = nil }
            }
            if let v = f["end"] {
                try require(f["duration"] == nil && (t.unscheduled != true || f["start"] == nil),"结束日期与工期或待排请只指定一个。")
                t.unscheduled = nil
                if t.needsV4 || (t.start ?? start)<start { enableFlexibleDates() }
                if t.actual != nil || t.remaining != nil { version = max(3,version) }
                tasks[i] = t
                let existing = try Schedule(self)
                try require(!existing.pending.contains(t.id),"请先为待排的前置安排日期。")
                let scheduled = existing.dates[t.id]!
                let requested = try t.calendar(calendar).resolveDate(v,from:scheduled.end)
                let finish = try working(requested,column:"end",task:&t,calendar:&calendar)
                let cal = t.calendar(calendar)
                if t.duration == 0 || f["end-mode"] == "move" {
                    t.start = try cal.shift(finish,by:-max(0,t.duration-1))
                } else {
                    try require(finish >= scheduled.start, "结束不能早于排定的开始日 \(scheduled.start)。可选整体移动。")
                    t.duration = cal.count(from:scheduled.start,to:finish)
                    if finish > scheduled.end,t.links.contains(where: { $0.type == .FF || $0.type == .SF }) {
                        tasks[i] = t
                        if try Schedule(self).dates[t.id]!.end < finish { t.start = scheduled.start }
                    }
                }
                if t.needsV4 || (t.start ?? start)<start { enableFlexibleDates() }
                tasks[i] = t
                if f["adjust-link"] == nil {
                    let scheduledEnd = try Schedule(self).dates[t.id]!.end
                    let hint = f["end-mode"] == "move" && scheduledEnd > finish
                        ? "保留工期时，请选择 \(scheduledEnd) 或更晚的日期，或调整前置关系。"
                        : "请调整连接或采用最早可用日期。"
                    try require(scheduledEnd == finish, "该结束日期与前置约束冲突。" + hint)
                }
            }
            if f["buffer"] != nil || f["adjust-link"] != nil {
                if t.actual != nil || t.remaining != nil { version = max(3,version) }
                if t.needsV4 || (t.start ?? start)<start { enableFlexibleDates() }
                tasks[i] = t
            }
            if let v = f["adjust-link"] {
                guard let day = t.start,let j = t.links.firstIndex(where:{ "\($0.id)\($0.type)" == v }) else {
                    throw Issue("请指定目标开始日和要调整的连接，例如 1FS。")
                }
                let prior = try Schedule(self), link = t.links[j]
                guard let span = prior.dates[link.id],!prior.pending.contains(link.id) else { throw Issue("该前置尚未排定。") }
                let cal = t.calendar(calendar)
                var zero = link; zero.lag = 0; zero.bufferUntil = nil
                let base = try zero.earliest(after:span,offset:max(0,t.duration-1),calendar:cal)
                t.links[j].lag = day >= base ? cal.count(from:base+1,to:day) : -cal.count(from:day+1,to:base)
                t.links[j].bufferUntil = nil
                t.start = day<start ? day:nil
            }
            if let v = f["buffer"] {
                var keys = Set(v.parts)
                let original = try Schedule(self)
                for j in t.links.indices {
                    let l = t.links[j]
                    t.links[j].bufferUntil = nil
                    if keys.remove("\(l.id)\(l.type)") != nil {
                        if let prior = l.bufferUntil { t.links[j].bufferUntil = prior; continue }
                        try require(l.lag>0,"只有正间隔可以设为缓冲。")
                        guard let span = original.dates[l.id],!original.pending.contains(l.id) else { throw Issue("缓冲的前置尚未排定。") }
                        var fixed = l; fixed.bufferUntil = nil
                        t.links[j].bufferUntil = try fixed.earliest(after:span,offset:max(0,t.duration-1),calendar:t.calendar(calendar))
                    }
                }
                try require(keys.isEmpty,"缓冲请指定已有的前置连接，例如 1FS,3FF。")
            }
            if t.actual != nil || t.remaining != nil { version = max(3,version) }
            if t.needsV4 || (t.start ?? start)<start {
                if version<4 && f["start"] == nil && f["end"] == nil,let prior = t.start,prior<start {
                    t.legacyStart = prior; t.start = start
                }
                enableFlexibleDates()
            }
            tasks[i] = t
            return t.id
        case "delete":
            try checkKeys(f,["detach"])
            let target = try taskID()
            _ = try index(target)
            let used = tasks.filter { $0.links.contains { $0.id == target } }.map { String($0.id) }
            if !used.isEmpty && !["true","1"].contains(f["detach"] ?? "") {
                throw Issue("任务 \(used.joined(separator:", ")) 依赖当前任务。确认解除关系时加 --detach。")
            }
            deleteTasks([target])
            return target
        case "move":
            let target = try taskID()
            _ = try moveTasks([target],fields:f)
            return target
        case "move-phase","dissolve-phase":
            _ = try changePhase(op,id:id,fields:f)
            return id
        default: throw Issue("不支持的操作「\(op)」。")
        }
        return nil
    }
}

let encoder: JSONEncoder = {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return e
}()
extension Plan {
    // A 2.1 reader rejects unknown column names and widths. Showing a column
    // alone should not upgrade an otherwise compatible project.
    func fileData() throws -> Data {
        guard var layout else { return try encoder.encode(self) }
        var file = self
        if layout.ganttColumns[1] != .title || layout.tableColumns[1] != .title {
            file.columnLayout = layout
            layout.ganttColumns = [.id,.title] + layout.ganttColumns.filter { $0 != .id && $0 != .title }
            layout.tableColumns = [.id,.title] + layout.tableColumns.filter { $0 != .id && $0 != .title }
            file.layout = layout
        }
        guard version < 3 else { return try encoder.encode(file) }
        var earlier = layout
        earlier.ganttColumns.removeAll { $0 == .actual || $0 == .remaining }
        earlier.tableColumns.removeAll { $0 == .actual || $0 == .remaining }
        earlier.widths["actual"] = nil; earlier.widths["remaining"] = nil
        guard earlier != layout else { return try encoder.encode(file) }
        file.trackingLayout = layout
        file.layout = earlier
        return try encoder.encode(file)
    }
}
func readPlan(_ data:Data) throws -> Plan {
    try readScheduledPlan(data).plan
}
func readScheduledPlan(_ data:Data) throws -> (plan:Plan,schedule:Schedule) {
    var plan: Plan
    do { plan = try JSONDecoder().decode(Plan.self,from:data) }
    catch let e as Issue { throw e }
    catch { throw Issue("读不到有效的 APlus Project 项目。请检查文件格式和字段。") }
    plan.layout = plan.columnLayout ?? plan.trackingLayout ?? plan.layout
    plan.columnLayout = nil; plan.trackingLayout = nil
    try plan.layout?.validate()
    return (plan,try Schedule(plan))
}
func fileURL(_ raw:String) -> URL {
    let url = URL(fileURLWithPath:(raw as NSString).expandingTildeInPath).standardizedFileURL
#if os(Windows)
    // Windows expands 8.3 aliases only for paths that already exist. Resolve the
    // parent before creating a file so its library key survives creation and removal.
    if !FileManager.default.fileExists(atPath:url.path) {
        let parent = url.deletingLastPathComponent()
        if parent.path != url.path {
            return fileURL(parent.path).appendingPathComponent(url.lastPathComponent,isDirectory:url.hasDirectoryPath)
        }
    }
#endif
    return url.resolvingSymlinksInPath()
}
// Serialize the compare-and-replace step across CLI and GUI processes without leaving lock files.
func saveFile(_ bytes:Data, to url:URL, expected:Data? = nil, replace:Bool = false) throws {
    try withWriteAccess(to:url,expected:expected,replace:replace) {
        try bytes.write(to:url,options:.atomic)
    }
}
func withWriteAccess(to url:URL, expected:Data?, replace:Bool, _ write:() throws -> Void) throws {
#if os(Windows)
    guard let mutex = acquireLock("write-"+url.path.lowercased()) else { throw Issue("文件正在使用，请稍后重试。") }
    defer { releaseLock(mutex) }
#else
    let fd = Darwin.open(url.deletingLastPathComponent().path, O_RDONLY)
    guard fd >= 0 else { throw Issue("找不到可写入的目录 \(url.deletingLastPathComponent().path)。") }
    defer { Darwin.close(fd) }
    guard flock(fd, LOCK_EX) == 0 else { throw Issue("文件正在使用，请稍后重试。") }
    defer { flock(fd, LOCK_UN) }
#endif
    if let expected {
        guard (try? Data(contentsOf:url)) == expected else { throw Issue.staleProject }
    } else if !replace && FileManager.default.fileExists(atPath:url.path) {
        throw Issue("目标文件已存在。请换一个名称或明确指定 --force。")
    }
    try write()
}
func taskJSON(_ task:Task, _ s:Schedule,plan:Plan? = nil) -> [String:Any] {
    let span = s.dates[task.id]!
    let i = s.outline.index[task.id]!
    var data:[String:Any] = ["id":task.id,"row":i+1,"parentId":task.parentId as Any? ?? NSNull(),"depth":s.outline.depth[i],
            "rowPred":s.outline.predecessors(task),"title":task.title,"phase":task.phase,"owner":task.owner,
            "start":span.start.description,"end":span.end.description,"earliest":task.start?.description ?? "auto",
            "duration":task.duration,"progress":task.progress,"status":task.status,"note":task.note,
            "pred":task.pred,"successors":s.successors[task.id] ?? [],
            "critical":!s.isPhase(task.id) && s.slack[task.id] == 0,"slackWorkdays":s.slack[task.id]!,
            "actual":task.actual?.description as Any? ?? NSNull(),"remaining":task.remaining as Any? ?? NSNull(),
            "asof":task.asOf?.description as Any? ?? NSNull(),"forecast":s.forecast[task.id]?.description as Any? ?? NSNull(),
            "drivingPredecessors":s.driving[task.id] ?? []]
    if let phase = s.childPhases[task.id] { data["phaseSummary"] = phase.object }
    if plan?.agile == true { data["lane"] = task.kanbanLane.rawValue }
    if let plan,let fields = plan.fields {
        data["displayStatus"] = plan.statusText(task)
        data["displayValues"] = Dictionary(uniqueKeysWithValues:fields.columns.map { ($0.id,$0.display(task.values?[$0.id] ?? [])) })
        data["overdueDays"] = plan.late(task,s) ?? 0
    }
    data["values"] = task.values
    data["businessState"] = task.businessState
    data["priority"] = task.priority
    if let status = s.pendingLabel(task.id) {
        data["start"] = NSNull(); data["end"] = NSNull(); data["scheduling"] = status
        data["critical"] = false; data["slackWorkdays"] = NSNull()
    }
    if task.unknownProgress { data["progress"] = NSNull() }
    if let blocked = task.blocked { data["blocked"] = blocked }
    if let due = task.due {
        data["due"] = due.description
        if !s.pending.contains(task.id) { data["lateDays"] = max(0,(s.forecast[task.id] ?? span.end)-due) }
    }
    if task.continuous == true { data["continuous"] = true }
    if let days = task.extraDays { data["extraDays"] = days.map(\.description) }
    if let legacy = task.legacyStart ?? (task.start.flatMap { $0<s.defaultStart && span.start>=s.defaultStart ? $0:nil }) { data["legacyStart"] = legacy.description }
    if task.fixed != nil { data["fixedSource"] = true }
    if let source = task.source,let bytes = try? encoder.encode(source) { data["source"] = try? JSONSerialization.jsonObject(with:bytes) }
    let buffers = task.links.compactMap { link in link.bufferUntil.map { ["link":"\(link.id)\(link.type)","until":$0.description] } }
    if !buffers.isEmpty { data["buffers"] = buffers }
    return data
}
func printJSON(_ data:Any, error:Bool = false) {
    let out = error ? FileHandle.standardError : FileHandle.standardOutput
    if let bytes = try? JSONSerialization.data(withJSONObject:data,options:[.sortedKeys,.withoutEscapingSlashes]) {
        // A client can stop reading after the plan has already been saved.
        // Do not raise an Objective-C exception or replay a committed edit.
        do { try out.write(contentsOf:bytes + Data([10])) }
        catch { exit(74) }
    }
}
let summaryLimit = 20
#if os(macOS)
let appVersion = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "开发版"
#endif
let usage = """
APlus Project \(appVersion) · 本地项目计划
  aplus-project agent status|install
  aplus-project --agent COMMAND ...    标记由 AI 发起的写入，供本机回放。批量操作仍只提交一次。
  aplus-project locate FILE (--row N | --id ID | --name NAME) [--phase NAME] [--if-match REVISION]
  行号只用于定位。修改前核对名称、阶段、固定 ID 和 revision。
  aplus-project capabilities [--query 关键词]    例如 --query 取消星标
  aplus-project sync [FILE] [--status | --dry-run] [--if-match REVISION] [--to URL | --new | --reconnect URL] [--base]
  aplus-project sync FILE --unbind [--dry-run] [--if-match REVISION]    仅解除本机绑定，保留原云表
  aplus-project sync --help
  aplus-project create [计划.json|-] [--output 新项目.aproj] [--nonwork task|project|next] [--dry-run] [--summary] [--open]
  aplus-project create --example
  aplus-project create --help
  aplus-project projects [--starred] [--query 名称]    含已从最近项目移除的计划
  aplus-project recent [--starred] [--query 名称]
  aplus-project star FILE [其他.aproj ...] [--dry-run]    标星
  aplus-project unstar FILE [其他.aproj ...] [--dry-run]    取消星标
  aplus-project recent --add|--remove FILE [其他.aproj ...] [--dry-run]
  aplus-project uncollect FILE [其他.aproj ...] [--dry-run]
  aplus-project collect 合集名称 计划.aproj [其他.aproj ...] [--dry-run]
  aplus-project collections [--query 名称]
  aplus-project drafts [--query 名称]
  aplus-project settings [--appearance system|light|dark] [--resume on|off] [--tips on|off] [--dry-run]
  aplus-project open FILE [--dry-run]
  aplus-project copy FILE [--output 新文件.aproj] [--name 项目名] [--open] [--dry-run]  默认另存为草稿
  aplus-project replay FILE [--from 旧版本号 [--to 新版本号] [--ai]] [--summary]
  aplus-project replay FILE --mark-read 版本号 [--dry-run]
  aplus-project views [list]    本机顶栏和组合，不改项目。以下写操作均支持 --dry-run
  aplus-project views pin 名称或key [--before 参照视图 | --after 参照视图]
  aplus-project views hide 名称或key
  aplus-project views create 视图一 视图二 [--name 组合名] [--axis 左右|上下] [--ratio 0.5] [--pin]
  aplus-project views edit 组合 [--first 视图] [--second 视图] [--axis 左右|上下] [--ratio 0.5] [--name 新名称] [--pin]
  aplus-project views swap|remove 组合
  aplus-project views reset    还原顶栏，保留组合
  aplus-project import SOURCE.xlsx|.csv|.tsv|.xml [DEST.aproj] [--draft | --append] [--sheet 工作表名称]
      [--sheets] [--dates auto|keep|source|reflow] [--header 行号] [--columns id,title,owner,-,duration,pred]
      [--from-row 首行] [--to-row 末行] [--resolve status|progress|actual] [--template 名称] [--save-template 名称]
      [--name 名称] [--start YYYY-MM-DD] [--dry-run] [--summary]
  aplus-project merge FILE 回填.xlsx [--use 2.owner,3.duration] [--if-match REVISION] [--dry-run]
  aplus-project init FILE [--project-type waterfall|agile] [--name 项目名] [--start YYYY-MM-DD] [--force]
  aplus-project demo FILE [--force]
  aplus-project fields FILE [--set schema.json|-] [--dry-run] [--if-match REVISION]
  aplus-project workspace FILE [--view 共享视图名 | --query 查询.json|-] [--owners ID] [--include-notes] [--summary]
  aplus-project workspace FILE --set 工作台.json|- [--view 共享视图名] [--dry-run] [--if-match REVISION]
  aplus-project workspace FILE [--personal] [--put-view 视图.json|- | --remove-view 名称] [--view 名称] [--dry-run] [--if-match REVISION]
  aplus-project list FILE [--owner 姓名] [--phase 阶段] [--status 进行中] [--query 关键词] [--critical]
  aplus-project get FILE ID
  aplus-project add FILE --title 任务名 [--parent ID] [字段…]
  aplus-project insert FILE --before ID|--after ID|--parent ID --title 任务名 [字段…]
  aplus-project update FILE ID [字段…]
  aplus-project duplicate FILE ID[,ID…] [--from 来源.aproj] [--exact] [--before ID|--after ID|--parent ID] [--detach] [--dry-run]
  aplus-project templates [list | show 名称 | remove 名称] [--kind task|layout|import] [--dry-run]
  aplus-project templates save FILE 名称 [--ids ID,ID | --kind layout] [--force] [--dry-run] [--if-match REVISION]
  aplus-project template FILE 名称 [--kind task|layout] [--before ID|--after ID|--parent ID] [--detach] [--dry-run] [--if-match REVISION]
  aplus-project move FILE ID[,ID…] [--before ID|--after ID|--parent ID] [--phase 阶段]
  aplus-project move FILE ID[,ID…] --direction indent|outdent|up|down
  aplus-project move-phase FILE ID [--depth 0] --start YYYY-MM-DD [--dry-run] [--if-match REVISION]
  aplus-project dissolve-phase FILE ID [--depth 0] [--dry-run] [--if-match REVISION]
  aplus-project outline FILE LIST.txt|- [--before ID|--after ID|--parent ID] [--phase 阶段]
  aplus-project chain FILE ID,ID,…
  aplus-project adjust FILE ID[,ID…] --by +2
  aplus-project splice FILE ID --from ID --to ID
  aplus-project insights FILE [--date YYYY-MM-DD] [--deadline 日期] [--milestone ID] [--task ID] [--owner 姓名]
  aplus-project delete FILE ID [--detach]
  aplus-project project FILE [--name 项目名] [--start YYYY-MM-DD]
  aplus-project calendar FILE [--preset CN|none] [--weekend 0,6] [--holidays 日期列表] [--workdays 日期列表]
  aplus-project layout FILE [--view gantt|table] [--density compact|standard|relaxed]
      [--columns id,title,owner,duration,start,end,pred,progress,status,phase,note,actual,remaining]
      [--widths title=230,owner=90] [--split 25..80|auto] [--scale fit|day|week|month]
      [--captions title,duration|default|both|none] [--links on|off] [--critical on|off] [--baseline on|off] [--reset]
      标注可组合 title,duration,dates,owner,progress,status。default 显示名称和工期，both 显示名称和日期。
  aplus-project context FILE --ids 2,3 [--columns duration,pred] [--allow-insert] [--if-match REVISION]
  aplus-project review FILE 建议.json|- --ids 2,3 [--columns duration,pred] [--allow-insert] [--groups 1,3] [--apply] [--if-match REVISION]
  aplus-project batch FILE operations.json|- [--label 批次名称] [--dry-run] [--summary]
  aplus-project impact FILE [operations.json|- | ID 字段…] [--summary]
  aplus-project history FILE [--name 版本名称 | --version N]
  aplus-project history FILE --id ID --field 字段名
  aplus-project history FILE --delivery | --since 版本号
  aplus-project diff FILE 旧版本号 [新版本号]
  aplus-project restore FILE 版本号 [--output 新路径] [--dry-run]
  aplus-project restore FILE 版本号 --id ID --field 字段名 [--source ID.来源字段] [--dry-run] [--if-match REVISION]
  aplus-project baseline FILE [--set 基线名称 | --clear]
  aplus-project critical FILE [--summary]
  aplus-project check FILE [--summary]
  aplus-project export FILE OUTPUT.xlsx|OUTPUT.pdf [--external] [--force]
  aplus-project export FILE OUTPUT.pdf --brief [--ids 1,3,7] [--force]

create 从文件或标准输入读取一份完整计划，默认保存为本地草稿。--example 输出可编辑的 JSON 示例。
字段  --title --owner --phase --duration 工作日数 --start 日期|auto|pending --end 日期 [--end-mode move|duration]
      --pred '1FS,2SS+1,3FF-1,4SF' --progress 0..100|待估 --note '说明'
      --status 未开始|进行中|已完成 --blocked 原因|off --due 日期|auto --priority 高|中|低|auto
      --nonwork task|project|next --extra-days 日期列表 --continuous true|false --buffer 1FS --adjust-link 1FS
      --actual 日期|auto --remaining 天数|auto --asof 统计日（含当日）
开始和结束支持下周三和 +2天，相对天数按项目工作日计算。insights 只试算，不修改文件。
工期为 0 表示里程碑。FS 在下一工作日开始。多个前置取最晚约束。日期使用 YYYY-MM-DD。
进度用整数百分比。默认 FS 需等前置完成后才能开始或完成。批量修改按最终状态核对全部前置。
insights FILE --task ID 的 wait 解释计划日期，progressChecks 列出实际执行前置、历史冲突和间隔提示。
日历使用 0 代表周日。自定义列表用逗号分隔，传空字符串清空。CN 内置 2026 和 2027 年放假调休。
并发编辑时，list、check 和预演返回 revision。提交时带 --if-match REVISION，若返回 stale_project 则重读并核对。
批处理为 JSON 数组，如 [{"op":"add","title":"开工"},{"op":"update","id":1,"progress":50}]。
CLI 参数、pred 和 parent 使用固定 ID。row 和 rowPred 是界面顺序号，parentId 是父任务固定 ID。
批量移动会带上全部后代。parent 为 0 时放到末尾顶层。batch 示例 [{"op":"move","ids":[3,5],"parent":2}]。
阶段指定连续段首项 ID 和从 0 开始的深度，省略 --depth 时以母任务 ID 定位。母任务的 phaseSummary 汇总末级任务。
移动阶段保留工期和工作日间隔，跳过待排任务，前置冲突时整次取消。解散只移除该层，不删除任务。
阶段批处理示例 [{"op":"move-phase","id":3,"depth":0,"start":"2027-01-11"},{"op":"dissolve-phase","id":5}]。
排版按项目保存。columns 以 id 开头且包含 title，只改变当前视图。widths 用 title=auto 恢复单列。
项目写入（不含命名版本和导出）支持 --dry-run 预演。--summary 省略任务列表，
编号、影响清单和导入提示每类最多返回 \(summaryLimit) 项。truncated 为 true 时，去掉 --summary 查看全部。
review 默认只读，--apply 才写入。建议使用 groups 数组，每组含 name 和 operations。
--groups 按回执中的编号从 1 选组。start 用 pending 表示待排，auto 表示自动排期。解除原表日期需授权 start。
context 和 review 的授权列默认为 duration，可选 \(ProposalScope.fields.joined(separator:","))。
受阻任务完成时将清除受阻原因，需同时授权 blocked。priority、due 和 blocked 均可用空字符串清除。
workspace 默认只读，返回共享视图、分列和任务 ID。--owners 按指定任务推荐项目成员。--include-notes 可读取共享便签。
查询示例 {"group":"owner","filters":["open","high"],"sort":[{"key":"due"}]}。交期 due 独立于排期。
workspace --set 只替换 JSON 中指定的 views、positions、stacks、notes，未提供的分区保留。个人视图留在本机。
impact 只预演不写入。阶段使用 / 分隔层级。batch 可用 --label 名称标记本次修改。
history --name 保存命名版本。diff 省略新版本号时与当前文件比较。恢复会保留历史。
import 默认新建文件，省略目标时创建本地草稿。--append 追加，--sheets 列出工作表。
merge 默认采用无冲突项。linked 按 changes 从 0 编号，--use 须列出同组全部 ID.字段。含 warning 的项须先修正。
--dates 默认智能识别，keep 设为最早日，source 沿用原表并标出待核对值，reflow 按依赖重排。
--header 0 表示无表头。--save-template 会保存本机匹配规则，即使有 --dry-run。
遇休息日会返回 nonworking_date 和候选影响。用 --nonwork task 单项补班，project 全部补班，next 顺延。
进行中可不填百分比。未知进度为 null。待排任务的 start 和 end 为 null。project --shift 整体平移工作日数。
成功返回 JSON 到 stdout，错误返回 JSON 到 stderr 且退出码为 1。
"""
func arguments(_ a:[String],flags:Set<String> = []) throws -> Fields {
    var fields = Fields(), i = 0
    while i < a.count {
        try require(a[i].hasPrefix("--"), "无法识别「\(a[i])」，用 --help 查看示例。")
        let key = String(a[i].dropFirst(2))
        try require(fields[key] == nil, "重复字段 \(key)。")
        i += 1
        if flags.contains(key) || ["force","detach","dry-run","reset","summary","clear","starred","append","draft","sheets"].contains(key) { fields[key] = "true"; continue }
        try require(i < a.count, "字段 \(key) 缺少值。")
        fields[key] = a[i]
        i += 1
    }
    return fields
}
extension Plan {
    func applyingCLI(_ changes:[PlanEdit],policy:String?) throws -> ProposedEdit {
        if let policy { try require(["task","project","next"].contains(policy),"休息日选项可用 task、project 或 next。") }
        let result = try applying(changes,nonwork:policy)
        if policy == nil && !result.requests.isEmpty {
            let options = try previewNonwork(changes)
            printJSON(["ok":false,"saved":false,"code":"nonworking_date",
                       "error":"有 \(result.requests.count) 个日期为休息日。请指定 --nonwork task、project 或 next。",
                       "dates":result.requests.map(\.object),"options":options.map(\.object)],error:true)
            exit(1)
        }
        return result
    }
}
func cli(_ args:[String]) throws {
    guard var cmd = args.first, !["-h","--help","help"].contains(cmd) else { print(usage); return }
    if cmd == "--version" { print("APlus Project \(appVersion)"); return }
    if cmd == "capabilities" {
        if args.count>1 {
            let f = try arguments(Array(args.dropFirst()))
            try checkKeys(f,["query"])
            let term = f["query"]!.clean
            try require(!term.isEmpty,"请提供要查找的名称或命令，例如 --query 星标。")
            let matches = agentActions.keys.sorted().compactMap { label -> [String:String]? in
                let example = agentActions[label]!
                guard label.localizedCaseInsensitiveContains(term) || example.localizedCaseInsensitiveContains(term) else { return nil }
                return ["action":label,"example":example]
            }
            printJSON(["ok":true,"version":appVersion,"query":term,"count":matches.count,"matches":matches])
            return
        }
        printJSON(agentCapabilities)
        return
    }
    if cmd == "agent" {
        try require(args.count == 2 && ["status","install"].contains(args[1]),"用 agent status 查看状态，agent install 安装本机命令与技能。")
        let info = try AgentTools(install:args[1]=="install")
#if os(Windows)
        let executable = appFolder.appendingPathComponent("aplus-project.exe").path
#else
        let executable = Bundle.main.executableURL!.path
#endif
        printJSON(["ok":true,"bundled":true,"installed":info.installed,"skill":info.skill.path,"executable":executable,
                   "cli":info.cli.path,"message":info.message])
        return
    }
#if os(Windows)
    if cmd == "--desktop-cloud" { try desktopCloud(Array(args.dropFirst())); return }
    let feedback = cmd == "--desktop-sync" ? args.dropFirst().first:nil
    let isSync = cmd == "sync" || cmd == "--desktop-sync"
#else
    let feedback:String? = nil
    let isSync = cmd == "sync"
#endif
    if isSync {
        let options = Array(args.dropFirst(feedback == nil ? 1:2))
        if options == ["--help"] || options == ["-h"] { print(syncHelp); return }
        let client = FeishuClient()
        do { printJSON(try syncCommand(options,account:client.account,using:FeishuSync(call:client.call),feedbackDigest:feedback)) }
        catch let error as FeishuFailure { throw error.commandIssue }
        catch let conflict as FeishuConflict {
            throw Issue(conflict.detail+" 请先核对云端修改，或在应用内预览回填。",code:"feishu_conflict")
        }
        return
    }
    if cmd == "create" {
        try createCommand(Array(args.dropFirst()))
        return
    }
    if cmd == "views" {
        try localViewsCommand(Array(args.dropFirst()))
        return
    }
    if cmd == "settings" {
        printJSON(try PersonalSettings.update(arguments(Array(args.dropFirst()))))
        return
    }
    if cmd == "templates" {
        try templatesCommand(Array(args.dropFirst()))
        return
    }
    if cmd == "collect" {
        try require(args.count>=3,"用 collect 合集名称 文件.aproj … [--dry-run] 加入项目。")
        let label = args[1].clean, dry = args.last=="--dry-run"
        let files = args.dropFirst(2).dropLast(dry ? 1:0).map(fileURL)
        try require(Set(files).count==files.count,"同一文件请只指定一次。")
        let count = try Library().collect(files,label:label,dry:dry)
        printJSON(["ok":true,"saved":!dry,"collection":label,"count":files.count,"tasks":count])
        return
    }
    if ["star","unstar","uncollect"].contains(cmd) || cmd=="recent" && ["--add","--remove"].contains(args.dropFirst().first ?? "") {
        let list:ProjectList = cmd=="recent" ? .recent:cmd=="uncollect" ? .collection:.starred
        let adding = cmd=="star" || cmd=="recent" && args[1]=="--add"
        let input = args.dropFirst(cmd=="recent" ? 2:1)
        let paths = input.filter { !$0.hasPrefix("--") }
        let options = try arguments(input.filter { $0.hasPrefix("--") })
        try checkKeys(options,["dry-run"])
        let dry = options["dry-run"] != nil
        let files = paths.map(fileURL)
        try require(!files.isEmpty && Set(files).count==files.count,"请提供一个或多个不同的项目路径，可先用 projects --query 名称 查找。")
        let library = try Library()
        let index = Dictionary(uniqueKeysWithValues:try library.projects(includeUnlisted:true).map { ($0.file.path,$0) })
        var register = [ProjectEntry](),changed = [ProjectEntry](),output = [SheetJSON]()
        for file in files {
            let entry:ProjectEntry
            if let existing = index[file.path] { entry = existing }
            else {
                try require(adding && file.pathExtension.lowercased()=="aproj" && FileManager.default.fileExists(atPath:file.path),
                            "项目库中找不到「\(file.path)」，请用 projects --query 核对路径。")
                let (plan,schedule) = try readScheduledPlan(Data(contentsOf:file))
                let modified = try file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate ?? Date()
                entry = ProjectEntry(file:file,name:plan.name,count:plan.tasks.count,end:schedule.end.description,
                                     opened:Date(timeIntervalSince1970:0),modified:modified,pinned:false,exists:true,collection:"")
                register.append(entry)
            }
            let before:Bool
            switch list {
            case .starred: before = entry.pinned
            case .collection: before = !entry.collection.isEmpty
            case .recent: before = entry.recent
            }
            if before != adding { changed.append(entry) }
            var row:SheetJSON = ["file":entry.object["file"]!,"name":entry.name,"changed":before != adding,
                                 "starred":list == .starred ? adding:entry.pinned,"recent":list == .recent ? adding:entry.recent]
            if !entry.collection.isEmpty {
                row[list == .collection ? "previousCollection":"collection"] = entry.collection
            }
            output.append(row)
        }
        if !dry && !changed.isEmpty {
            try library.changeMembership(list,entries:changed,restore:adding,register:register)
        }
        printJSON(["ok":true,"scope":"local","dryRun":dry,"saved":!dry && !changed.isEmpty,
                   "changed":changed.count,"count":files.count,"projects":output])
        return
    }
    if cmd == "projects" || cmd == "recent" || cmd == "drafts" || cmd == "collections" {
        let options = try arguments(Array(args.dropFirst()))
        try checkKeys(options,["starred","query"])
        let projects = try Library().projects(includeUnlisted:cmd=="projects").filter { entry in
            if cmd == "drafts" && !entry.draft { return false }
            if cmd == "recent" && !entry.recent && options["starred"] == nil { return false }
            if cmd == "collections" && entry.collection.isEmpty { return false }
            if options["starred"] != nil && !entry.pinned { return false }
            if let q = options["query"] { return (entry.name+" "+entry.file.path+" "+entry.collection).localizedCaseInsensitiveContains(q) }
            return true
        }
        printJSON(["ok":true,"count":projects.count,"projects":projects.map(\.object)])
        return
    }
    try require(args.count >= 2, "请指定项目文件。用 --help 查看用法。")
    let url = fileURL(args[1])
    if cmd == "copy" || cmd == "open" {
        try copyOrOpenProject(cmd,file:url,args:Array(args.dropFirst(2)))
        return
    }
    if cmd=="replay" {
        try replayCommand(url,args:Array(args.dropFirst(2)))
        return
    }
    if cmd == "context" || cmd == "review" {
        try proposalCommand(cmd,file:url,args:Array(args.dropFirst(2)))
        return
    }
    if cmd == "import" {
        try importCommand(url,Array(args.dropFirst(2)))
        return
    }
    if cmd == "history" {
        let f = try arguments(Array(args.dropFirst(2)),flags:["delivery"])
        let library = try Library()
        if f["id"] != nil || f["field"] != nil {
            try checkKeys(f,["id","field"])
            let key = try CellKey(options:f)
            let rows = try library.cellRecords(key,file:url).map { row -> SheetJSON in
                var item = row.version.object
                item["value"] = row.value; item["input"] = row.input
                return item
            }
            printJSON(["ok":true,"cell":key.reference,"file":url.path,"count":rows.count,"history":rows])
            return
        }
        try checkKeys(f,["name","version","delivery","since"])
        try require(f.count <= 1,"一次只能选择一种历史操作。")
        if f["delivery"] != nil {
            let rows = try library.deliveryRecords(url).map { record -> SheetJSON in
                var row = record.version.object
                row["before"] = record.before.description; row["after"] = record.after.description
                row["changes"] = record.changes.map(\.object)
                return row
            }
            printJSON(["ok":true,"file":url.path,"count":rows.count,"history":rows])
            return
        }
        if let since = f["since"] {
            let number = try integer(since,"版本号")
            let bytes = try Data(contentsOf:url)
            let rows = try readPlan(bytes).meetingSummary(since:library.version(number,of:url))
            printJSON(["ok":true,"file":url.path,"revision":bytes.projectRevision,"since":number,"count":rows.count,
                       "columns":["变化","任务","责任人","原来","现在"],"rows":rows])
            return
        }
        if let raw = f["version"] {
            let number = try integer(raw,"版本号"), plan = try library.version(number,of:url)
            printJSON(["ok":true,"version":number,"file":url.path,
                       "plan":try JSONSerialization.jsonObject(with:encoder.encode(plan))])
            return
        }
        if let name = f["name"] {
            let data = try Data(contentsOf:url), plan = try readPlan(data)
            try library.snapshot(plan,end:Schedule(plan).end,file:url,bytes:data,name:name,source:"CLI 标记")
        }
        let history = try library.revisions(url)
        printJSON(["ok":true,"count":history.count,"file":url.path,"history":history.map(\.object)])
        return
    }
    if cmd == "diff" {
        try require((3...4).contains(args.count),"用法为 diff FILE 旧版本号 [新版本号]。")
        let library = try Library(), a = try integer(args[2],"旧版本号")
        let b = args.count == 4 ? try integer(args[3],"新版本号") : nil
        let old = try library.version(a,of:url)
        let new = try b.map { try library.version($0,of:url) } ?? readPlan(Data(contentsOf:url))
        let impact = try Impact(old,new,after:Schedule(new))
        printJSON(["ok":true,"file":url.path,"from":a,"to":b.map(String.init) ?? "current",
                   "impact":try impact.object(),"changes":impact.changes.map(\.object)])
        return
    }
    let preview = cmd == "impact" && args.count >= 3 && !args[2].hasPrefix("--")
    if preview { cmd = Int(args[2]) == nil ? "batch" : "update" }
    let supported = ["init","demo","add","insert","update","delete","duplicate","template","move","move-phase","dissolve-phase","project","calendar","layout","batch","list","get","check","locate","fields","workspace","export","restore","baseline","critical","impact","insights","outline","adjust","splice","chain","merge"]
    try require(supported.contains(cmd), "未知命令 \(cmd)。请使用 --help。")
    let needsID = ["update","delete","move","move-phase","dissolve-phase","get","restore","splice"].contains(cmd)
    let extra = needsID || ["batch","export","outline","chain","adjust","duplicate","template","merge"].contains(cmd)
    try require(!extra || args.count > 2, "缺少 ID、输入或导出路径。")
    let id = needsID && cmd != "move" ? try integer(args[2],cmd == "restore" ? "版本号" : "任务 ID") : nil
    let rawOptions = Array(args.dropFirst(extra ? 3 : 2))
    let flags:Set<String>
    switch cmd {
    case "list": flags = ["critical"]
    case "export": flags = ["brief","external"]
    case "workspace": flags = ["include-notes","personal"]
    case "duplicate": flags = ["exact"]
    default: flags = []
    }
    var f = try arguments(rawOptions,flags:flags)
    let onlyCritical = cmd == "list" && f.removeValue(forKey:"critical") != nil
    var mergePreview:ExcelMerge?, workspace:[String:Any]?
    var write = false, changed = [Int](), movedIDs = Set<Int>()
    let dry = f.removeValue(forKey:"dry-run") != nil || preview
    let summary = f.removeValue(forKey:"summary") != nil
    try require(!summary || !["list","get","export"].contains(cmd),"该命令不支持 --summary。")
    let limit = summary ? summaryLimit : Int.max
    let label = cmd == "batch" ? f.removeValue(forKey:"label") : nil
    if let label { try require(!label.clean.isEmpty && label.count <= 120,"批次名称需为 1 至 120 个字符。") }
    let creating = ["init","demo"].contains(cmd)
    let force = f.removeValue(forKey:"force") != nil
    try require(!force || creating || cmd == "export", "--force 仅用于新建或导出。")
    let output = cmd == "restore" ? f.removeValue(forKey:"output").map(fileURL) : nil
    try require(output != url,"副本路径不能与当前文件相同。")
    let before = creating || output != nil ? nil : try Data(contentsOf:url)
    let revision = before?.projectRevision
    if let expected = f.removeValue(forKey:"if-match") {
        try require(revision != nil,"--if-match 仅用于已有计划。")
        guard expected == revision else { throw Issue.staleProject }
    }
    let projectType = cmd == "init" ? f.removeValue(forKey:"project-type") : nil
    var p = try before.map(readPlan) ?? (cmd == "demo" ? Plan.sample() :
        Plan.blank(ProjectKind.requested(projectType),name:url.deletingPathExtension().lastPathComponent))
    if cmd == "locate" {
        try checkKeys(f,["id","row","name","phase"])
        try require(["id","row","name"].contains { f[$0]?.clean.isEmpty == false },"请指定 --row、--id 或 --name。")
        let row = try f["row"].map { try integer($0,"行号") }
        let stable = try f["id"].map { try integer($0,"固定 ID") }
        let outline = try Schedule(p).outline
        var matches = [[String:Any]]()
        for (i,t) in p.tasks.enumerated() {
            if let row,row != i+1 { continue }
            if let stable,stable != t.id { continue }
            if let q = f["name"],!t.title.localizedCaseInsensitiveContains(q) { continue }
            if let phase = f["phase"],t.phase != phase { continue }
            var item:[String:Any] = ["id":t.id,"row":i+1,"title":t.title,"phase":t.phase,
                "pred":t.pred,"rowPred":outline.predecessors(t),"label":"第 \(i+1) 行 · \(t.title) · ID #\(t.id)"]
            if i>0 { item["previous"] = p.tasks[i-1].title }
            if i+1<p.tasks.count { item["next"] = p.tasks[i+1].title }
            if let parent = t.parentId { item["parentId"] = parent }
            matches.append(item)
        }
        printJSON(["ok":true,"revision":revision!,"file":url.path,"matches":matches,"count":matches.count,
                   "unique":matches.count==1,"writeBy":"id","verifyWith":"--if-match"])
        return
    }
    let original = before == nil ? nil : p
    var restoredCell:CellKey?
    var detached = [String]()
    func edit(_ changes:[PlanEdit],policy:String? = nil) throws {
        let result = try p.applyingCLI(changes,policy:policy)
        p = result.plan; changed = result.ids; movedIDs = result.moved; write = true
    }
    switch cmd {
    case "workspace":
        let personal = f.removeValue(forKey:"personal") == nil ? nil:PersonalCardViews(project:url)
        workspace = try p.workspaceCommand(f,summary:summary,personal:personal,dry:dry)
        write = p.cardWorkspace != original?.cardWorkspace
    case "fields":
        try checkKeys(f,["set"])
        if let path = f["set"] {
            let bytes = path == "-" ? FileHandle.standardInput.readDataToEndOfFile():try Data(contentsOf:fileURL(path))
            try p.configureFields(JSONDecoder().decode(ProjectFields.self,from:bytes))
            write = true
        }
    case "restore":
        try checkKeys(f,["id","field","source"])
        let old = try Library().version(id!,of:url)
        if f.isEmpty {
            p = old
            if let original { p.nextId = max(p.nextId,original.nextId) }
        } else {
            try require(output==nil,"单格恢复请在当前项目里操作，可先加 --dry-run 预览。")
            let key = try CellKey(options:f)
            let choices = try p.restoreOptions(key,from:old)
            let selected = f["source"].flatMap { name in choices.first { $0.reference==name } }
            guard let cell = selected ?? (choices.count==1 && f["source"]==nil ? choices[0]:nil) else {
                let available = choices.map(\.reference).joined(separator:"、")
                throw Issue(choices.isEmpty ? "此格没有可单独恢复的来源。":"请选择要还原的来源，用 --source 指定其中一项："+available)
            }
            p = try p.restoring(cell,from:old)
            changed = [cell.id]
            restoredCell = cell
        }
        write = true
    case "critical","impact": try checkKeys(f,[])
    case "insights": try checkKeys(f,["date","deadline","milestone","owner","task"])
    case "merge":
        try checkKeys(f,["use"])
        let book = try ImportBook(fileURL(args[2]))
        let merge = try ExcelMerge(book.read(book.sheets.firstIndex(of:"项目计划") ?? 0),file:url,plan:p,bytes:before)
        mergePreview = merge
        var selected = merge.defaults
        if let use = f["use"] {
            selected = []
            for item in use.parts {
                guard let i = merge.changes.firstIndex(where:{ "\($0.id).\($0.key)" == item }) else {
                    throw Issue("没有可回填的单元格 \(item)。")
                }
                selected.insert(i)
            }
        }
        let next = try merge.applying(selected)
        changed = Array(Set(selected.map { merge.changes[$0].id })).sorted()
        write = next != p
        p = next
    case "template":
        guard let kind = LocalPresets(rawValue:f.removeValue(forKey:"kind") ?? "task") else {
            throw Issue("套用类型可选 task 或 layout。导入规则请用 import --template。")
        }
        let data = try kind.value(args[2])
        switch kind {
        case .layout:
            try checkKeys(f,[])
            var layout = try JSONDecoder().decode(PlanLayout.self,from:data)
            let keys = Set(Column.allCases.map(\.key)+(p.fields?.columns.map(\.id) ?? []))
            layout.tableColumns.removeAll { !keys.contains($0.key) }
            layout.ganttColumns.removeAll { !keys.contains($0.key) }
            layout.widths = layout.widths.filter { keys.contains($0.key) }
            try layout.validate()
            p.layout = layout
        case .task:
            try checkKeys(f,["before","after","parent","phase","detach"])
            var package = try JSONDecoder().decode(TaskPackage.self,from:data)
            package.prepareTemplate()
            detached = package.outside
            try require(dry || detached.isEmpty || f["detach"] != nil,"模板不带组外前置关系，请先用 --dry-run 查看 detached，再用 --detach 确认。")
            let slot = try p.insertionSlot(f)
            changed = try package.insert(into:&p,at:slot)
        }
        write = true
    case "duplicate":
        try checkKeys(f,["from","exact","before","after","parent","phase","detach"])
        let ids = try args[2].parts.map { try integer($0,"任务 ID") }
        let source = try f["from"].map { try readPlan(Data(contentsOf:fileURL($0))) } ?? p
        let outline = try TaskOutline(source.tasks)
        try require(!ids.isEmpty && Set(ids).count==ids.count && ids.allSatisfy { outline.index[$0] != nil },"请提供来源计划中不重复的任务 ID。")
        var package = try TaskPackage(outline,ids:Set(ids),name:"复制任务",template:false,exact:f["exact"] != nil,fields:source.fields)
        package.resetExecution()
        detached = package.outside
        try require(dry || detached.isEmpty || f["detach"] != nil,"副本会解除组外前置关系。请先用 --dry-run 查看 detached，再用 --detach 确认。")
        let slot:TaskSlot
        if f["from"]==nil && ["before","after","parent","phase"].allSatisfy({f[$0]==nil}) {
            slot = outline.beside(ids.compactMap { outline.index[$0] }.max()!,after:true)
        } else { slot = try p.insertionSlot(f) }
        changed = try package.insert(into:&p,at:slot,preservePhases:f["from"] != nil && slot.parentId==nil && f["phase"]==nil)
        write = true
    case "adjust","chain":
        try checkKeys(f,cmd == "adjust" ? ["by"]:[])
        changed = try args[2].parts.map { try integer($0,"任务 ID") }
        let ids = Set(changed)
        try require(ids.count == changed.count,"请勿重复指定同一任务。")
        if cmd == "chain" { try p.chain(ids) }
        else { try p.adjustDurations(ids,by:integer(f["by"] ?? "","增减天数")) }
        write = true
    case "splice":
        try checkKeys(f,["from","to"])
        let to = try integer(f["to"] ?? "","终点 ID")
        try p.splice(id!,from:integer(f["from"] ?? "","起点 ID"),to:to)
        changed = [id!,to]; write = true
    case "outline":
        try checkKeys(f,["before","after","parent","phase"])
        let data = args[2] == "-" ? FileHandle.standardInput.readDataToEndOfFile() : try Data(contentsOf:fileURL(args[2]))
        guard let source = String(data:data,encoding:.utf8) else { throw Issue("清单请用 UTF-8 文本。") }
        let slot = try p.insertionSlot(f)
        changed = try p.insertOutline(source,at:slot)
        write = true
    case "init","demo":
        try p.change("project",fields:f)
        write = true
    case "move":
        let ids = try args[2].split(separator:",",omittingEmptySubsequences:false).map { try integer(String($0),"任务 ID") }
        changed = try p.moveTasks(ids,fields:f)
        movedIDs = Set(changed)
        write = true
    case "add","insert","update","delete","move-phase","dissolve-phase","project","calendar","layout","baseline":
        if !f.isEmpty || !["calendar","project","layout","baseline"].contains(cmd) {
            try edit([PlanEdit(op:cmd,id:id,fields:f)])
        }
    case "batch":
        let policy = f.removeValue(forKey:"nonwork")
        try checkKeys(f,[])
        var edits = [PlanEdit]()
        let data = args[2] == "-" ? FileHandle.standardInput.readDataToEndOfFile() : try Data(contentsOf:fileURL(args[2]))
        guard let ops = try JSONSerialization.jsonObject(with:data) as? [[String:Any]] else { throw Issue("batch 需要一个操作数组。") }
        for (i,entry) in ops.enumerated() {
            do {
                var fields = Fields()
                var moving:[Int]?
                for (key,value) in entry {
                    if key == "ids",entry["op"] as? String == "move" {
                        guard let ids = value as? [Int] else { throw Issue("ids 需要固定 ID 数组。") }
                        moving = ids
                        continue
                    }
                    if let v = value as? String { fields[key] = v }
                    else if let v = value as? NSNumber { fields[key] = v.stringValue }
                    else { throw Issue("字段 \(key) 需要字符串、数字或布尔值。") }
                }
                let op = fields.removeValue(forKey:"op") ?? ""
                let target = try fields.removeValue(forKey:"id").map { try integer($0,"任务 ID") }
                edits.append(PlanEdit(op:op,id:target,fields:fields,moving:moving))
            } catch { throw Issue("第 \(i+1) 项操作失败。\(error.localizedDescription)") }
        }
        try edit(edits,policy:policy)
    case "list": try checkKeys(f,["query","owner","phase","status","dates"])
    case "get","check": try checkKeys(f,[])
    case "export":
        try checkKeys(f,["brief","external","ids"])
        try require(!dry, "导出不支持 --dry-run。")
        let out = fileURL(args[2])
        try require(out != url, "导出文件不能与项目同名。")
        let bytes:Data
        if f["brief"] != nil {
            try require(out.pathExtension.lowercased()=="pdf","里程碑简报请输出至 .pdf")
            let ids = try f["ids"].map { try Set($0.parts.map { try integer($0,"固定 ID") }) }
            bytes = try (f["external"] == nil ? p:p.externalCopy).briefPDF(ids)
        } else {
            try require(f["ids"] == nil,"--ids 仅用于单页简报。")
            bytes = try exportData(p,format:out.pathExtension,external:f["external"] != nil,source:before)
        }
        try saveFile(bytes,to:out,replace:force)
        printJSON(["ok":true,"output":out.path,"count":p.tasks.count])
        return
    default: throw Issue("未知命令 \(cmd)。请使用 --help。")
    }
    let s = try Schedule(p)
    var result:[String:Any] = ["ok":true,"name":p.name,"start":s.projectStart.description,"defaultStart":p.start.description,"end":s.end.description,
                                 "workdays":s.workCount,"count":p.tasks.count,"nextId":p.nextId,"file":url.path]
    result["projectType"] = (p.projectType ?? .waterfall).rawValue
    result["revision"] = revision
    if cmd=="duplicate" || cmd=="template" { result["detached"] = detached }
    if let restoredCell { result["restoredCell"] = restoredCell.reference }
    if let workspace { result.merge(workspace) { _,value in value } }
    if cmd == "fields" {
        result["fields"] = try JSONSerialization.jsonObject(with:encoder.encode(p.fields ?? ProjectFields()))
        result["builtin"] = Column.allCases.map { ["key":$0.key,"meaning":$0.label,"display":p.columnName($0)] }
        result["states"] = ProjectFields.states.map { ["key":$0,"display":p.fields?.statesByName[$0] ?? $0] }
    }
    if let merge = mergePreview {
        result["changes"] = merge.changes.map(\.object)
        result["linked"] = merge.linked.map { $0.sorted() }
        result["skipped"] = merge.skipped
        result["saved"] = write && !dry
    }
    result["forecastEnd"] = s.forecastEnd.description
    if !s.pending.isEmpty { result["pendingCount"] = s.pending.count }
    if s.allPending { result["start"] = NSNull(); result["end"] = NSNull(); result["forecastEnd"] = NSNull() }
    if cmd == "insights" { try s.addInsights(&result,options:f,calendar:p.calendar) }
    if write {
        result["saved"] = !dry; result["ids"] = Array(changed.prefix(limit))
        if changed.count > limit { result["truncated"] = true; result["idsCount"] = changed.count }
    }
    if cmd == "get", let id { result["task"] = taskJSON(p.tasks[try p.index(id)],s,plan:p) }
    if !summary && cmd != "workspace" && (cmd == "list" || dry || write) {
        let ids = Set(changed)
        let tasks = p.tasks.filter { t in
            if dry { return true }
            if cmd != "list" { return ids.contains(t.id) }
            if onlyCritical && (s.isPhase(t.id) || s.slack[t.id] != 0 || s.pending.contains(t.id)) { return false }
            if f["status"] == "已延期" { if p.late(t,s) == nil { return false } }
            else if f["status"] == "受阻" { if t.blocked == nil { return false } }
            else if let status = f["status"],status != p.statusText(t),status != t.status,status != s.pendingLabel(t.id),
                    !(p.agile && status == t.kanbanLane.title) { return false }
            if f["dates"] == "manual" && t.start == nil && t.fixed == nil && t.extraDays == nil && t.continuous == nil { return false }
            if let q = f["query"], ![t.title,t.owner,t.note,t.phase,t.status,t.blocked ?? "",t.priority ?? "",String(t.id)].joined(separator:" ").localizedCaseInsensitiveContains(q) { return false }
            return (f["phase"] ?? t.phase) == t.phase && (f["owner"] ?? t.owner) == t.owner
        }
        result["tasks"] = tasks.map { taskJSON($0,s,plan:p) }
    }
    if ["calendar","project","check"].contains(cmd) || creating {
        result["calendar"] = try JSONSerialization.jsonObject(with:encoder.encode(p.calendar))
    }
    if ["layout","check","batch"].contains(cmd) || creating || dry {
        try p.reportLayout(in:&result)
    }
    if ["critical","impact","check"].contains(cmd) {
        let critical = p.tasks.filter { !s.isPhase($0.id) && !s.pending.contains($0.id) && s.slack[$0.id] == 0 }
        result["criticalIDs"] = critical.prefix(limit).map(\.id)
        result["criticalCount"] = critical.count
        if critical.count > limit { result["truncated"] = true }
        if cmd != "check" && !summary { result["tasks"] = critical.map { taskJSON($0,s,plan:p) } }
    }
    if cmd == "baseline" || cmd == "check" || cmd == "impact" || cmd == "restore" {
        if let baseline = p.baseline {
            var comparison:[String:Any] = ["name":baseline.name,"created":baseline.created,
                     "end":baseline.end.description,"calendarDays":s.end-baseline.end]
            if !summary && cmd != "check" { comparison["tasks"] = baseline.variances(p,s).map(\.object) }
            result["baseline"] = comparison
        } else { result["baseline"] = NSNull() }
    }
    if write {
        let restored = cmd == "restore"
        if let original,!restored { try s.validatePhaseEdit(from:Schedule(original)) }
        let impact = try Impact(original,p,after:s,direct:restored ? nil : Set(changed),movedIDs:restored ? nil : movedIDs)
        let details = try impact.object(limit:limit)
        result["impact"] = details
        if let original {
            let wanted = Set((changed + impact.removed + impact.added).prefix(limit))
            var transitions = [Int:[String:Any]]()
            for (i,t) in original.tasks.enumerated() where wanted.contains(t.id) {
                transitions[t.id] = ["id":t.id,"before":["row":i+1,"title":t.title,"phase":t.phase] as [String:Any]]
            }
            for (i,t) in p.tasks.enumerated() where wanted.contains(t.id) {
                transitions[t.id,default:["id":t.id]]["after"] = ["row":i+1,"title":t.title,"phase":t.phase] as [String:Any]
            }
            result["locations"] = transitions.keys.sorted().compactMap { transitions[$0] }
        }
        if details["truncated"] != nil { result["truncated"] = true }
        result["file"] = (output ?? url).path
        if restored {
            result["restoredFrom"] = id!
            if !summary { result["tasks"] = p.tasks.map { taskJSON($0,s,plan:p) } }
        }
        if !dry {
            let info = restored ? "恢复 V\(id!)"+(restoredCell.map { " · "+$0.reference } ?? "") : (creating ? "新建项目" : (label ?? impact.summary))
            let bytes = try Library().save(p,end:s.end,to:output ?? url,expected:before,replace:force,source:"CLI · "+cmd,
                                           summary:info,forceVersion:restored || cmd == "batch" || cmd == "workspace",moved:restored ? nil : movedIDs)
            result["revision"] = bytes.projectRevision
        }
    }
    printJSON(result)
}
