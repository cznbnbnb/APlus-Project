import Foundation

struct Issue: LocalizedError {
    let message: String
    let code:String?
    init(_ s:String,code:String? = nil) { message = s; self.code = code }
    static let staleProject = Issue("原文件已更新或移走，本次未写入。请重新读取并核对修改。",code:"stale_project")
    var errorDescription: String? { message }
}
func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw Issue(message) }
}
extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var parts: [String] { components(separatedBy: CharacterSet(charactersIn: ",，;；、\n")).map(\.clean).filter { !$0.isEmpty } }
}

// Store civil dates as ISO strings. Arithmetic uses integral Gregorian days, never local timestamps.
struct Day: Comparable, Hashable, Codable, CustomStringConvertible {
    let n: Int
    static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }()
    static func < (a: Day, b: Day) -> Bool { a.n < b.n }
    static func + (d: Day, k: Int) -> Day { Day(n: d.n + k) }
    static func - (d: Day, k: Int) -> Day { Day(n: d.n - k) }
    static func - (a: Day, b: Day) -> Int { a.n - b.n }
    var weekday: Int { ((n + 4) % 7 + 7) % 7 } // Sunday = 0
    var monday: Day { self - ((weekday + 6) % 7) }
    var components: DateComponents { Self.utc.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(n) * 86400)) }
    var description: String {
        let c = components
        return String(format:"%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    var short: String { String(description.suffix(5)).replacingOccurrences(of: "-", with: "/") }
    var localDate: Date { var c = components; c.hour = 12; return Calendar(identifier:.gregorian).date(from:c)! }
    static var today: Day { Day(local:Date()) }
    init(n: Int) { self.n = n }
    init(local date: Date) {
        let c = Calendar(identifier:.gregorian).dateComponents([.year,.month,.day], from:date)
        n = Int(Self.utc.date(from:c)!.timeIntervalSince1970 / 86400)
    }
    init(_ raw: String) throws {
        let s = raw.clean.replacingOccurrences(of:"/",with:"-")
        let bits = s.components(separatedBy:"-")
        guard bits.count == 3, let y = Int(bits[0]), let m = Int(bits[1]), let d = Int(bits[2]),
              (1901...2199).contains(y), (1...12).contains(m), (1...31).contains(d),
              let date = Self.utc.date(from:DateComponents(year:y,month:m,day:d)),
              Self.utc.component(.day,from:date) == d else { throw Issue("无效日期「\(raw)」，请使用 YYYY-MM-DD。") }
        n = Int(date.timeIntervalSince1970 / 86400)
    }
    init(from decoder: Decoder) throws { try self.init(decoder.singleValueContainer().decode(String.self)) }
    func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(description) }
}

struct WorkCalendar: Codable, Equatable {
    var preset = "CN"
    var weekend = [0,6]
    var holidays = [Day]()
    var workdays = [Day]()
    // 国办发明电〔2025〕7号 and 国办发明电〔2026〕10号. Ranges include both endpoints.
    static let cnHolidays: Set<Day> = {
        var result = Set<Day>()
        for (year, periods) in [(2026,["0101-0103","0215-0223","0404-0406","0501-0505","0619-0621","0925-0927","1001-1007"]),
                                (2027,["0101-0103","0205-0213","0403-0405","0501-0505","0609-0609","0915-0915","1001-1007"])] {
            for period in periods {
                let pair = period.split(separator:"-").map { try! Day("\(year)-\($0.prefix(2))-\($0.suffix(2))") }
                for n in pair[0].n...pair[1].n { result.insert(Day(n:n)) }
            }
        }
        return result
    }()
    static let cnWorkdays = Set(["2026-01-04","2026-02-14","2026-02-28","2026-05-09","2026-09-20","2026-10-10",
                                 "2027-01-31","2027-02-14","2027-05-08","2027-09-26","2027-10-09"].map { try! Day($0) })
    func validate() throws {
        try require(["CN","none"].contains(preset), "日历预设可选 CN 或 none。")
        try require(Set(weekend).count < 7 && weekend.allSatisfy { (0...6).contains($0) }, "每周至少保留一个工作日。")
        try require(Set(holidays).isDisjoint(with: workdays), "同一天不能既休假又补班。")
    }
    func works(_ d: Day) -> Bool {
        if workdays.contains(d) { return true }
        if holidays.contains(d) { return false }
        if preset == "CN" {
            if Self.cnWorkdays.contains(d) { return true }
            if Self.cnHolidays.contains(d) { return false }
        }
        return !weekend.contains(d.weekday)
    }
    // Anchor on a working day. Zero snaps forward unless a deadline is being read.
    func shift(_ day:Day,by delta:Int,backward:Bool = false) throws -> Day {
        try require((-36600...36600).contains(delta),"工作日偏移过大。")
        var d = day, n = abs(delta)
        let step = delta < 0 ? -1 : 1
        while !works(d) { d = d + (backward ? -1 : 1) }
        while n > 0 {
            d = d + step
            if works(d) { n -= 1 }
        }
        try require((-25202...84005).contains(d.n),"日期超出可用范围。")
        return d
    }
    func count(from a: Day, to b: Day) -> Int {
        guard a <= b else { return 0 }
        return (a.n...b.n).reduce(0) { $0 + (works(Day(n:$1)) ? 1 : 0) }
    }
}

enum Relation: String, Codable, CaseIterable {
    case FS, SS, FF, SF
    var label: String {
        switch self { case .FS: return "完成 → 开始"; case .SS: return "开始 → 开始"
        case .FF: return "完成 → 完成"; case .SF: return "开始 → 完成" }
    }
}
struct Link: Codable, Equatable, CustomStringConvertible {
    var id: Int
    var type: Relation
    var lag: Int
    var bufferUntil:Day?
    var sameTime:Bool?
    var fsStep:Int { sameTime == true ? 0:1 }
    func bound(_ s:Int,_ f:Int,_ offset:Int) -> Int {
        switch type {
        case .FS: return f+fsStep+lag
        case .SS: return s+lag
        case .FF: return f-offset+lag
        case .SF: return s-offset+lag
        }
    }
    var description: String { "\(id)\(type.rawValue)" + (sameTime == true ? "=":"") + (lag == 0 ? "" : (lag > 0 ? "+" : "") + String(lag)) }
    static func parse(_ text: String) throws -> [Link] {
        try text.parts.map { raw in
            let s = raw.uppercased().replacingOccurrences(of:" ",with:"")
            let number = s.prefix(while: { $0.isNumber })
            var tail = s.dropFirst(number.count)
            let kind = tail.prefix(while: { $0.isLetter })
            tail = tail.dropFirst(kind.count)
            let same = tail.first == "="
            if same { tail = tail.dropFirst() }
            if tail.last == "D" || tail.last == "天" { tail = tail.dropLast() }
            guard let id = Int(number), id > 0, let type = Relation(rawValue:kind.isEmpty ? "FS" : String(kind)),
                  tail.isEmpty || tail.first == "+" || tail.first == "-",
                  let lag = Int(tail.isEmpty ? "0" : String(tail)), (-10000...10000).contains(lag) else {
                throw Issue("前置「\(raw)」无效。示例 2FS, 4SS+1, 6FF-2。")
            }
            try require(!same || type == .FS,"仅完成到开始关系可标记同刻衔接。")
            return Link(id:id,type:type,lag:lag,sameTime:same ? true:nil)
        }
    }
}
// Keep source precision independent of any day-level conversion.
struct SourceTask: Codable, Equatable {
    var number:String?
    var parent:String?
    var start:String?
    var end:String?
    var duration:String?
    var pred:String?
    var status:String?
    var progress:String?
    var actual:String?
    var due:String?
}
enum ProjectKind:String,Codable,CaseIterable {
    case waterfall, agile

    static func requested(_ value:Any?) throws -> ProjectKind {
        guard let value else { return .waterfall }
        guard let key = value as? String, let kind = ProjectKind(rawValue:key) else {
            throw Issue("projectType 可选 waterfall（瀑布计划）或 agile（敏捷看板）。")
        }
        return kind
    }
}

enum KanbanLane:String,CaseIterable {
    case todo = "未开始", doing = "进行中", done = "已完成"
    var title:String { self == .todo ? "待办":rawValue }
}

struct Task: Codable, Equatable {
    var id: Int
    var title: String
    var phase = ""
    var owner = ""
    var duration = 1
    var start: Day? = nil // explicit earliest date, never an output of the scheduler
    var links = [Link]()
    var progress = 0
    var note = ""
    var parentId:Int? = nil
    var actual:Day?
    var remaining:Int?
    var asOf:Day?
    var state:String?
    var blocked:String?
    var due:Day?
    var unscheduled:Bool?
    var continuous:Bool?
    var extraDays:[Day]?
    var legacyStart:Day?
    var fixed:Span?
    var source:SourceTask?
    var values:[String:[String]]?
    var businessState:String?
    var priority:String?
    var needsV4:Bool {
        state != nil || blocked != nil || due != nil || unscheduled != nil || continuous != nil ||
        extraDays != nil || legacyStart != nil || fixed != nil || source != nil ||
        links.contains { $0.bufferUntil != nil || $0.sameTime != nil } || Set(links.map(\.id)).count<links.count
    }
    var unknownProgress:Bool { progress == 0 && state != nil }
    var progressText:String { unknownProgress ? "待估":"\(progress)%" }
    func calendar(_ project:WorkCalendar) -> WorkCalendar {
        if continuous == true { return WorkCalendar(preset:"none",weekend:[]) }
        guard let days = extraDays else { return project }
        var result = project
        result.workdays += days
        return result
    }
    func origin(_ project:Plan,after floors:[Int:Day]) -> Day {
        if project.version<4 { return max(project.start,start ?? project.start) }
        return start ?? links.reduce(project.start) { min($0,floors[$1.id]!) }
    }
    func placement(from origin:Day,after dates:[Int:Span],calendar project:WorkCalendar) throws -> (span:Span,drivers:[Int]) {
        let cal = calendar(project), offset = max(0,duration-1)
        var day = try cal.shift(origin,by:0), drivers = [Int]()
        for link in links {
            let limit = try link.earliest(after:dates[link.id]!,offset:offset,calendar:cal)
            if limit>day { drivers.removeAll(keepingCapacity:true) }
            if limit>=day && !drivers.contains(link.id) { drivers.append(link.id) }
            day = max(day,limit)
        }
        return (try Span(start:day,end:cal.shift(day,by:offset)),drivers)
    }
    var pred: String { links.map(\.description).joined(separator:", ") }
    var status: String { state ?? (progress == 100 ? "已完成" : (progress == 0 ? "未开始" : "进行中")) }
    var kanbanLane:KanbanLane {
        if progress == 100 { return .done }
        return progress > 0 || state != nil || businessState != nil ? .doing:.todo
    }
}
struct Plan: Codable, Equatable {
    var version = 1
    var name: String
    var start: Day
    var calendar = WorkCalendar()
    var nextId = 1
    var tasks = [Task]()
    var layout: PlanLayout?
    var baseline: Baseline?
    // Optional on-disk extension for pre-v3 plans, consumed by readPlan.
    var trackingLayout: PlanLayout?
    // Earlier versions require a pinned title even when all fields are known.
    var columnLayout: PlanLayout?
    var fields:ProjectFields?
    var edition:DeliveryEdition?
    // The project type travels with the tasks, independently of any local table layout.
    var projectType:ProjectKind?
    var cardWorkspace:CardWorkspace?
    var agile:Bool { projectType == .agile }
    static func blank(_ kind:ProjectKind,name:String,start:Day = .today,calendar:WorkCalendar = WorkCalendar()) -> Plan {
        var plan = Plan(name:name,start:start,calendar:calendar)
        if kind == .agile {
            plan.projectType = .agile
            plan.version = 5
            plan.layout = PlanLayout(view:.table,tableColumns:[.id,.title,.owner,.status,.progress,.phase,.note])
        }
        return plan
    }
    // Preserve dates that the previous scheduler used to clamp to project start.
    mutating func enableFlexibleDates() {
        guard version<4 else { return }
        for i in tasks.indices where (tasks[i].start ?? start)<start {
            tasks[i].legacyStart = tasks[i].start
            tasks[i].start = start
        }
        version = 4
    }
    func index(_ id: Int) throws -> Int {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { throw Issue("找不到任务 #\(id)。") }
        return i
    }
    static func agileSample() -> Plan {
        var p = Plan.blank(.agile,name:"样机试用反馈")
        let first = "第一轮试用", second = "第二轮试用"
        p.tasks = [
            Task(id:1,title:"整理首轮佩戴反馈",phase:second,owner:"林然",note:"按使用场景归类",unscheduled:true),
            Task(id:2,title:"复测充电盒开合手感",phase:second,owner:"周航",note:"准备两种阻尼样件",unscheduled:true),
            Task(id:3,title:"确认体验问卷的发放时间",phase:second,unscheduled:true),
            Task(id:4,title:"减轻耳后压迫感",phase:first,owner:"许明",note:"对比两种软垫",state:"进行中",unscheduled:true),
            Task(id:5,title:"优化配对失败提示",phase:first,owner:"苏禾",progress:65,note:"补充重新连接的入口",unscheduled:true),
            Task(id:6,title:"收集体验人员名单",phase:first,owner:"林然",progress:100,note:"已确认 12 位体验者",unscheduled:true),
            Task(id:7,title:"准备借用登记表",phase:first,owner:"陈嘉",progress:100,unscheduled:true)
        ]
        p.nextId = p.tasks.count + 1
        return p
    }
    static func sample(at date: Day = .today) -> Plan {
        var p = Plan(name:"头戴采集终端试产计划",start: date.monday - 7)
        func row(_ phase:String, _ title:String, _ owner:String, _ duration:Int, _ pred:String, _ progress:Int, _ note:String = "") {
            p.tasks.append(Task(id:p.nextId,title:title,phase:phase,owner:owner,duration:duration,links:try! Link.parse(pred),progress:progress,note:note))
            p.nextId += 1
        }
        let a = "需求与方案", b = "硬件与结构", c = "样机联调", d = "试产与交付"
        row(a,"确认采集场景与指标","林然",2,"",100,"核对多目同步精度、续航与重量目标。")
        row(a,"镜头视场角评估","陈嘉",3,"1SS+1",100)
        row(a,"整机堆叠设计","周航",3,"1",100)
        row(a,"方案评审","林然",0,"2FF, 3FF",100)
        row(b,"主板布局与布线","许明",5,"4",80)
        row(b,"外壳与绑带打样","周航",6,"4",65)
        row(b,"关键物料备齐","陈嘉",3,"5FF",50)
        row(b,"首版样机装配","周航",2,"5, 6, 7",0)
        row(b,"样机点亮","许明",0,"8FF",0)
        row(c,"相机驱动适配","许明",4,"5SS+2",40)
        row(c,"六目同步标定","陈嘉",3,"9, 10",0)
        row(c,"佩戴与温升测试","林然",3,"11SS+1",0)
        row(c,"采集数据验收","陈嘉",2,"11, 12FF",0)
        row(c,"冻结试产版本","林然",0,"13FF",0)
        row(d,"试产物料齐套","周航",4,"14FF",0)
        row(d,"小批量试产","许明",3,"14, 15",0)
        row(d,"出货检验","陈嘉",2,"16",0)
        row(d,"首批交付","林然",0,"17FF",0)
        return p
    }
}
struct Span: Codable, Equatable {
    var start: Day
    var end: Day
}
struct Baseline: Codable, Equatable {
    var name: String
    var created: String
    var start: Day
    var end: Day
    var dates: [Int:Span]
    var titles: [Int:String]

    init(_ plan:Plan, name:String) throws {
        try require(!name.clean.isEmpty && name.count <= 120,"基线名称需为 1 至 120 个字符。")
        let schedule = try Schedule(plan)
        self.name = name.clean
        created = ISO8601DateFormatter().string(from:Date())
        start = schedule.projectStart
        end = schedule.end
        dates = schedule.dates.filter { !schedule.pending.contains($0.key) }
        titles = Dictionary(uniqueKeysWithValues:plan.tasks.map { ($0.id,$0.title) })
    }
}
struct Schedule {
    // A parent may also have its own links and work. Derive its child span
    // without feeding the result back into the dependency graph or the file.
    struct ChildSchedule: Encodable {
        let start:Day, end:Day, duration:Int
    }
    func childSchedules() -> [Int:ChildSchedule] {
        guard outline.tasks.contains(where: { $0.parentId != nil }) else { return [:] }
        // Mixed schedules index civil days. Count project workdays once, even
        // for deeply nested trees. A single child retains its own calendar.
        var prefix = [0]
        if mixed {
            for day in workdays { prefix.append(prefix.last! + (calendar.works(day) ? 1 : 0)) }
        }
        typealias RangeInfo = (first:Int, last:Int, duration:Int)
        var ranges = [Int:RangeInfo]()
        for task in outline.tasks.reversed() {
            guard let parent = task.parentId else { continue }
            var span:RangeInfo
            if let children = ranges[task.id] {
                span = children
            } else if !pending.contains(task.id), let (a,b) = positions[task.id] {
                span = (a,b,task.duration)
            } else { continue }
            if let other = ranges[parent] {
                span.first = min(span.first,other.first)
                span.last = max(span.last,other.last)
                let days = mixed ? prefix[span.last+1]-prefix[span.first] : span.last-span.first+1
                let milestones = span.first == span.last && span.duration == 0 && other.duration == 0
                span.duration = milestones ? 0 : max(days,span.duration,other.duration)
            }
            ranges[parent] = span
        }
        return ranges.mapValues { ChildSchedule(start:workdays[$0.first],end:workdays[$0.last],duration:$0.duration) }
    }

    let outline:TaskOutline
    let projectStart:Day
    let defaultStart:Day
    let firstDue:Day?
    let lastDue:Day?
    let pending:Set<Int>
    let mixed:Bool
    let calendar:WorkCalendar
    let latestEnds:[Int:Day]
    let dates: [Int:Span]
    let end: Day
    let workCount: Int
    let successors: [Int:[Int]]
    let slack: [Int:Int]
    let driving: [Int:[Int]]
    let order:[Int]
    let workdays:[Day]
    let positions:[Int:(Int,Int)]
    let forecast:[Int:Day]
    let forecastEnd:Day
    var allPending:Bool { !pending.isEmpty && order.isEmpty }
    var timeRange:String { allPending ? "日期待排":"\(projectStart) 至 \(end)" }

    init(_ plan: Plan) throws {
        defaultStart = plan.start
        calendar = plan.calendar
        try plan.calendar.validate()
        try plan.cardWorkspace?.validate()
        if plan.fields != nil { try plan.validateFields() }
        else {
            try require(!plan.tasks.contains { $0.values != nil || $0.businessState != nil },"缺少自定义列或业务状态定义。")
            try require(!((plan.layout?.ganttColumns ?? [])+(plan.layout?.tableColumns ?? [])).contains { $0.key.hasPrefix("field-") },"列布局含有未定义的自定义列。")
        }
        if let edition = plan.edition { try require(plan.version == 5 && (1...999999).contains(edition.number),"交付版号或文件版本无效。") }
        try require((1...5).contains(plan.version), "此项目的格式版本不受支持。")
        try require(!plan.name.clean.isEmpty && plan.name.count <= 200, "项目名称需为 1 至 200 个字符。")
        try require(plan.tasks.count <= 20000, "单个计划最多支持 20,000 条任务。")
        var lookup = [Int:Task](), incoming = [Int:Int](), uses = [Int:[Int]](), ready = [Int]()
        for t in plan.tasks {
            try require(t.id > 0 && t.id < plan.nextId && lookup[t.id] == nil, "任务编号重复或无效。")
            try require(!t.title.clean.isEmpty && t.title.count <= 500, "#\(t.id) 任务名称需为 1 至 500 个字符。")
            try require((0...10000).contains(t.duration) && (0...100).contains(t.progress), "#\(t.id) 工期须为 0 至 10000，进度为 0 至 100。")
            if let priority = t.priority { try require(["高","中","低"].contains(priority),"#\(t.id) 优先级可选高、中、低或留空。") }
            try require(t.owner.count <= 200 && t.phase.count <= 200 && t.note.utf16.count <= 32000, "#\(t.id) 责任人或阶段过长，或备注超过 32,000 字符。")
            try require(t.parentId == nil || plan.version >= 2,"含有父子任务的计划必须使用第 2 版文件格式。")
            if t.actual != nil || t.remaining != nil || t.asOf != nil {
                try require(plan.version >= 3,"实际进度信息需要第 3 版文件格式。")
                try require((t.remaining == nil) == (t.asOf == nil),"剩余工期与统计日须同时设置。")
                if let days = t.remaining {
                    try require((1...10000).contains(days) && t.progress < 100 && t.duration > 0,"#\(t.id) 未完任务才可估算剩余 1 至 10000 个工作日。")
                }
                try require(t.actual == nil || t.progress == 100,"#\(t.id) 已记录实际完工日，请先清除该日期再调整进度。")
            }
            if let span = t.fixed { try require(span.start<=span.end,"#\(t.id) 原表结束日早于开始日。") }
            if let state = t.state { try require(!state.clean.isEmpty && state.count <= 200 && t.progress<100 && (state != "进行中" || t.progress==0),"#\(t.id) 状态和进度不一致。") }
            try require(t.progress<100 || t.blocked == nil,"#\(t.id) 完成后无需保留受阻标记。")
            lookup[t.id] = t
        }
        outline = try TaskOutline(plan.tasks)
        try require(plan.nextId > 0 && plan.nextId < Int.max, "项目编号计数器无效。")
        for t in plan.tasks {
            var used = Set<Int>(), relations = Set<String>()
            for l in t.links {
                try require(l.id != t.id, "#\(t.id) 不能依赖自己。")
                try require(lookup[l.id] != nil, "#\(t.id) 的前置任务 #\(l.id) 不存在。")
                try require(relations.insert("\(l.id)-\(l.type)").inserted, "#\(t.id) 重复引用前置 #\(l.id)。")
                try require((-10000...10000).contains(l.lag), "前置偏移超出范围。")
                try require(l.bufferUntil == nil || l.lag > 0,"#\(t.id) 只有正间隔可以设为缓冲。")
                try require(l.sameTime == nil || (l.type == .FS && t.duration==0),"#\(t.id) 同刻衔接只适用于里程碑。")
                if used.insert(l.id).inserted { uses[l.id,default:[]].append(t.id) }
            }
            incoming[t.id] = used.count
            if t.links.isEmpty { ready.append(t.id) }
        }
        firstDue = plan.tasks.compactMap(\.due).min()
        lastDue = plan.tasks.compactMap(\.due).max()
        let special = plan.tasks.contains { t in
            t.continuous == true || t.extraDays != nil || t.fixed != nil || t.links.contains { $0.bufferUntil != nil }
        }
        mixed = special
        // Ordinary plans keep a compact index of working days. With multiple
        // calendars the index is civil days and each task converts its own bounds.
        let first = plan.tasks.reduce(plan.start) { d,t in
            if t.unscheduled == true { return d }
            return min(d,t.fixed?.start ?? (plan.version>=4 ? t.start:nil) ?? plan.start)
        }
        var work = [Day](), cursor = first
        func extend(through d: Day? = nil, index: Int = 0) throws {
            while work.count <= index || (d != nil && work.last! < d!) {
                try require(cursor - first <= 36600 && cursor.n <= 84005, "项目排期跨度过大，请检查日期、工期和日历。")
                if special || plan.calendar.works(cursor) { work.append(cursor) }
                cursor = cursor + 1
            }
        }
        func lowerBound(_ day:Day) throws -> Int {
            try extend(through:day)
            var lo = 0, hi = work.count
            while lo < hi { let m = (lo + hi)/2; if work[m] < day { lo = m+1 } else { hi = m } }
            return lo
        }
        var pos = [Int:(Int,Int)](), result = [Int:Span](), i = 0, last = -1, unscheduled = Set<Int>()
        var tight = [Int:[Int]](), floor = [Int:Day](), earliest:Day?
        while i < ready.count {
            let id = ready[i], t = lookup[id]!
            i += 1
            for next in uses[id] ?? [] {
                incoming[next]! -= 1
                if incoming[next] == 0 { ready.append(next) }
            }
            if t.unscheduled == true || t.links.contains(where:{ unscheduled.contains($0.id) }) {
                unscheduled.insert(id)
                // A neutral anchor is only for editing. Pending rows never
                // participate in the schedule, baselines, forecasts or delivery.
                result[id] = Span(start:plan.start,end:plan.start)
                pos[id] = (0,0)
                continue
            }
            let origin = t.origin(plan,after:floor)
            floor[id] = min(origin,t.fixed?.start ?? origin)
            let offset = max(0,t.duration-1)
            let a:Int, b:Int
            if let span = t.fixed {
                a = try lowerBound(span.start); b = try lowerBound(span.end)
            } else if special {
                let next = try t.placement(from:origin,after:result,calendar:plan.calendar)
                if !next.drivers.isEmpty { tight[id] = next.drivers }
                a = try lowerBound(next.span.start); b = try lowerBound(next.span.end)
            } else {
                var candidate = try lowerBound(origin)
                for l in t.links {
                    let (s,f) = pos[l.id]!
                    let limit = l.bound(s,f,offset)
                    if limit>candidate { tight[id] = [] }
                    if limit>=candidate && tight[id]?.last != l.id { tight[id,default:[]].append(l.id) }
                    candidate = max(candidate,limit)
                }
                a = candidate; b = a+offset
                try extend(index:b)
            }
            pos[id] = (a,b)
            result[id] = Span(start:work[a],end:work[b])
            earliest = min(earliest ?? work[a],work[a])
            last = max(last,b)
        }
        if result.count != plan.tasks.count {
            var path = [Int](), seen = Set<Int>()
            var id = plan.tasks.first { result[$0.id] == nil }!.id
            while seen.insert(id).inserted {
                path.append(id)
                id = lookup[id]!.links.first { result[$0.id] == nil }!.id
            }
            let cycle = Array(path.drop(while: { $0 != id })) + [id]
            throw Issue("循环依赖：" + cycle.map { "#\($0)" }.joined(separator:" → "))
        }
        pending = unscheduled
        projectStart = earliest ?? plan.start
        end = last < 0 ? plan.start : work[last]
        dates = result
        successors = uses
        workCount = last < 0 ? 0 : plan.calendar.count(from:projectStart,to:end)
        driving = tight
        let scheduled = ready.filter { !unscheduled.contains($0) }
        order = scheduled; workdays = work; positions = pos
        // Actual dates are facts, including weekend finishes. Remaining work
        // runs on the task's own calendar and never rewrites the baseline.
        var estimates = [Int:Day](), predictedEnd = end
        if scheduled.contains(where:{ lookup[$0]!.actual != nil || lookup[$0]!.remaining != nil }) {
            var predictions = [Int:Span]()
            predictedEnd = Day(n:-25202)
            for id in scheduled {
                let t = lookup[id]!, offset = max(0,t.duration-1)
                let cal = t.calendar(plan.calendar)
                var day = result[id]!.start
                if t.progress == 0 && t.state != "进行中" && t.fixed == nil {
                    day = try cal.shift(floor[id]!,by:0)
                    for l in t.links {
                        day = max(day,try l.earliest(after:predictions[l.id]!,offset:offset,calendar:cal))
                    }
                }
                let finish:Day
                if let actual = t.actual { finish = actual }
                else if let n = t.remaining,let asOf = t.asOf { finish = try cal.shift(max(day,asOf),by:n-1) }
                else if let fixed = t.fixed { finish = fixed.end }
                else { finish = try cal.shift(day,by:offset) }
                predictions[id] = Span(start:day,end:finish)
                if t.actual != nil || t.remaining != nil || finish != result[id]!.end { estimates[id] = finish }
                predictedEnd = max(predictedEnd,finish)
            }
        }
        forecast = estimates; forecastEnd = predictedEnd
        var floats = [Int:Int](), ends = [Int:Day]()
        if special {
            let limits = try Schedule.backward(scheduled,lookup,plan.calendar,end,nil)
            for id in scheduled {
                let t = lookup[id]!, latest = limits[id]!, span = result[id]!
                floats[id] = t.calendar(plan.calendar).count(from:span.start+1,to:latest.start)
                ends[id] = max(latest.end,span.end)
            }
        } else {
            for id in scheduled.reversed() {
                let (_,b) = pos[id]!
                let free = min(floats[id] ?? last-b,last-b)
                floats[id] = free
                ends[id] = work[b+free]
                for l in lookup[id]!.links {
                    let (s,f) = pos[l.id]!
                    let gap = pos[id]!.0 - l.bound(s,f,max(0,lookup[id]!.duration-1))
                    floats[l.id] = min(floats[l.id] ?? last-f,free+gap)
                }
            }
        }
        for id in unscheduled { floats[id] = 0 }
        slack = floats
        latestEnds = ends
    }

    // The inverse of a link is evaluated in the receiving calendar, then
    // snapped back onto the upstream calendar. This also supports deadlines.
    static func backward(_ order:[Int],_ lookup:[Int:Task],_ project:WorkCalendar,_ target:Day,_ milestone:Int?) throws -> [Int:Span] {
        var upper = [Int:Day](), limits = [Int:Span]()
        for id in order.reversed() {
            let t = lookup[id]!, cal = t.calendar(project)
            let offset = max(0,t.duration-1)
            if milestone == nil || milestone == id {
                let latest = try cal.shift(target,by:-offset,backward:true)
                upper[id] = min(upper[id] ?? latest,latest)
            }
            guard let start = upper[id] else { continue }
            let finish = try cal.shift(start,by:offset)
            limits[id] = Span(start:start,end:finish)
            if t.fixed != nil { continue }
            for link in t.links {
                let source = lookup[link.id]!, before = source.calendar(project)
                let bound = link.type == .FF || link.type == .SF ? finish:start
                let lag = link.bufferUntil.map { start >= $0 ? 0:link.lag } ?? link.lag
                let latest = try cal.shift(bound,by:-lag) - (link.type == .FS ? link.fsStep:0)
                let n = link.type == .FS || link.type == .FF ? max(0,source.duration-1):0
                let allowed = try before.shift(latest,by:-n,backward:true)
                upper[link.id] = min(upper[link.id] ?? allowed,allowed)
            }
        }
        return limits
    }

    func pendingLabel(_ id:Int) -> String? {
        guard pending.contains(id) else { return nil }
        return outline.tasks[outline.index[id]!].unscheduled == true ? "待排":"待确认"
    }
}

extension Link {
    func earliest(after span:Span,offset:Int,calendar:WorkCalendar) throws -> Day {
        let anchor = type == .FS || type == .FF ? span.end:span.start
        let first = anchor + (type == .FS ? fsStep:0)
        let shift = type == .FF || type == .SF ? offset:0
        let normal = try calendar.shift(first,by:lag-shift)
        guard let until = bufferUntil else { return normal }
        let required = try calendar.shift(first,by:-shift)
        return max(required,min(until,normal))
    }
}
