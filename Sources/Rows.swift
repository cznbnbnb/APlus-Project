import Foundation

enum Column:RawRepresentable,CaseIterable,Codable,Hashable {
    case id, title, owner, duration, start, end, pred, progress, status, phase, note, actual, remaining
    case custom(String)
    static let allCases:[Column] = [.id,.title,.owner,.duration,.start,.end,.pred,.progress,.status,.phase,.note,.actual,.remaining]
    private static let keys = ["id","title","owner","duration","start","end","pred","progress","status","phase","note","actual","remaining"]
    var rawValue:String {
        switch self {
        case .id: return "id"
        case .title: return "title"
        case .owner: return "owner"
        case .duration: return "duration"
        case .start: return "start"
        case .end: return "end"
        case .pred: return "pred"
        case .progress: return "progress"
        case .status: return "status"
        case .phase: return "phase"
        case .note: return "note"
        case .actual: return "actual"
        case .remaining: return "remaining"
        case .custom(let key): return key
        }
    }
    init?(rawValue:String) {
        if let i = Self.keys.firstIndex(of:rawValue) { self = Self.allCases[i] }
        else if rawValue.hasPrefix("field-"),rawValue.count>6,rawValue.allSatisfy({ $0.isLetter || $0.isNumber || $0=="-" }) { self = .custom(rawValue) }
        else { return nil }
    }
    init(from decoder:Decoder) throws {
        let key = try decoder.singleValueContainer().decode(String.self)
        guard let col = Column(rawValue:key) else { throw Issue("未知列 \(key)") }
        self = col
    }
    func encode(to encoder:Encoder) throws {
        var c = encoder.singleValueContainer(); try c.encode(rawValue)
    }
    var label:String {
        switch self {
        case .id: return "序号"
        case .title: return "任务名称"
        case .owner: return "责任人"
        case .duration: return "工期"
        case .start: return "开始"
        case .end: return "结束"
        case .pred: return "前置任务"
        case .progress: return "进度"
        case .status: return "状态"
        case .phase: return "阶段"
        case .note: return "任务描述"
        case .actual: return "实际完工"
        case .remaining: return "剩余工期"
        case .custom(let key): return key
        }
    }
    var isDate:Bool { self == .start || self == .end || self == .actual }
    var opensPanel:Bool { isDate || self == .status || self == .note || self == .remaining }
    var minWidth:CGFloat { self == .title ? 100 : (self == .id ? 32 : 40) }
    var width:CGFloat {
        switch self {
        case .id: return 57
        case .title: return 184
        case .owner: return 72
        case .duration: return 53
        case .start,.end: return 68
        case .pred: return 87
        case .progress: return 65
        case .status: return 75
        case .phase: return 125
        case .note: return 230
        case .actual: return 92
        case .remaining: return 78
        case .custom: return 130
        }
    }
    var key:String { rawValue }
    func value(_ t:Task, _ span:Span, in outline:TaskOutline, editing:Bool = false) -> String {
        switch self {
        case .id: return outline.index[t.id].map { String($0+1) } ?? "+"
        case .title: return t.title
        case .owner: return t.owner
        case .duration: return String(t.duration)
        case .start: return editing ? (t.start?.description ?? "") : span.start.description
        case .end: return span.end.description
        case .pred: return outline.predecessors(t)
        case .progress: return String(t.progress)
        case .status: return t.status
        case .phase: return t.phase
        case .note: return t.note
        case .actual: return t.actual?.description ?? ""
        case .remaining: return t.remaining.map(String.init) ?? ""
        case .custom(let key): return t.values?[key]?.joined(separator:"、") ?? ""
        }
    }
}

enum GanttField:String,Codable,CaseIterable {
    case title, duration, dates, owner, progress, status
    static let standard:Set<GanttField> = [.title,.duration]
    var label:String {
        switch self {
        case .title: return "任务名称"
        case .duration: return "工期"
        case .dates: return "起止日期"
        case .owner: return "责任人"
        case .progress: return "进度"
        case .status: return "状态"
        }
    }
}

// Keep the four explicit 2.8 choices readable by both versions.
enum GanttCaption:String,Codable,CaseIterable {
    case both, title, dates, none
    var fields:Set<GanttField> {
        switch self {
        case .both: return [.title,.dates]
        case .title: return [.title]
        case .dates: return [.dates]
        case .none: return []
        }
    }
    var title:String {
        switch self {
        case .both: return "任务名称和起止日期"
        case .title: return "仅显示任务名称"
        case .dates: return "仅显示起止日期"
        case .none: return "隐藏文字标注"
        }
    }
}

enum Scale:String,Codable,CaseIterable {
    case fit, day, week, month
    var label:String {
        switch self {
        case .fit: return "适应窗口"
        case .day: return "日"
        case .week: return "周"
        case .month: return "月"
        }
    }
}
enum Density:String,Codable,CaseIterable {
    case compact, standard, relaxed
    var height:CGFloat {
        switch self { case .compact: return 23; case .standard: return 28; case .relaxed: return 36 }
    }
    var label:String {
        switch self { case .compact: return "紧凑"; case .standard: return "标准"; case .relaxed: return "宽松" }
    }
}
struct PlanLayout:Codable,Equatable {
    enum View:String,Codable { case gantt, table }
    var view = View.gantt
    var density = Density.compact
    var scale = Scale.fit
    var links = true
    var critical: Bool?
    var showBaseline: Bool?
    var captions:GanttCaption?
    var captionFields:[GanttField]?
    var visibleCaptions:Set<GanttField> {
        get {
            if let captionFields { return Set(captionFields) }
            return captions?.fields ?? GanttField.standard
        }
        set {
            captions = GanttCaption.allCases.first { $0.fields == newValue }
            captionFields = captions == nil && newValue != GanttField.standard ? GanttField.allCases.filter(newValue.contains) : nil
        }
    }
    var split:Int?
    var widths = [String:CGFloat]()
    var ganttColumns = Array(Column.allCases.prefix(8))
    var tableColumns = Array(Column.allCases.prefix(11))
    var columns:[Column] {
        get { view == .gantt ? ganttColumns : tableColumns }
        set { if view == .gantt { ganttColumns = newValue } else { tableColumns = newValue } }
    }

    func validate() throws {
        for cols in [ganttColumns,tableColumns] {
            try require(cols.first == .id && cols.contains(.title) && Set(cols).count == cols.count,
                        "序号 id 必须在首列，必须包含任务名称 title，每列只能出现一次。")
        }
        for (name,width) in widths {
            guard let col = Column(rawValue:name) else { throw Issue("未知列 \(name)。") }
            try require((col.minWidth...650).contains(width), "\(col.label)列宽范围为 \(Int(col.minWidth)) 至 650。")
        }
        if let split { try require((25...80).contains(split),"表格宽度占比须为 25 至 80。") }
    }
}
struct GroupKey: Hashable, Codable {
    let first: Int
    let depth: Int
}
extension Task {
    var phases:[String] {
        phase.split(whereSeparator:{ $0 == "/" || $0 == "／" }).map { String($0).clean }.filter { !$0.isEmpty }
    }
}
struct Group {
    let key: GroupKey
    let name: String
    let range: Range<Int>
    let span: Span
    let summary: Schedule.PhaseSummary
    var count:Int { summary.count }
    var progress:Int { summary.progress }
    var workdays:Int { summary.duration ?? 0 }
    var pending:Bool { summary.start == nil }
}
enum Row {
    case group(Group)
    case task(Int)
}
func grouped(_ plan:Plan,_ schedule:Schedule, collapsed:Set<GroupKey> = [], folded:Set<Int> = [], query:String = "", status:String = "",placeholder:Int? = nil,visibleIDs:Set<Int>? = nil,retained:Int? = nil,hidden:IndexSet = [],onMatches:(([Int])->Void)? = nil) -> [Row] {
    var rows = [Row]()
    let paths = plan.tasks.map(\.phases)
    let number = Int(query), fixed = query.first == "#" ? Int(query.dropFirst()) : nil
    let browsing = query.isEmpty && status.isEmpty && visibleIDs == nil
    var hiddenUntil = 0
    var matches = plan.tasks.enumerated().map { i,t -> Bool in
        if hidden.contains(i) { return false }
        if retained==t.id { return true }
        if let visibleIDs,!visibleIDs.contains(t.id) { return false }
        if schedule.isPhase(t.id) {
            guard status.isEmpty else { return false }
            if let fixed { return t.id == fixed }
            if let number { return i+1 == number }
            return query.isEmpty || t.title.localizedCaseInsensitiveContains(query) || t.phase.localizedCaseInsensitiveContains(query)
        }
        if status == "未完成" { if t.progress==100 { return false } }
        else if status == "受阻" { if t.blocked==nil { return false } }
        else if status == "已延期" { if plan.late(t,schedule) == nil { return false } }
        else if !status.isEmpty && status != plan.statusText(t) && status != t.status && status != schedule.pendingLabel(t.id) { return false }
        if let fixed { return t.id == fixed }
        if let number { return i+1 == number }
        return query.isEmpty || [t.title,t.phase,t.note,t.owner,t.status,plan.statusText(t),t.blocked ?? ""].joined(separator:" ").localizedCaseInsensitiveContains(query)
    }
    // Keep the original hits for search and selection. Parent rows give the
    // same context as named phases, even when they were folded before filtering.
    onMatches?(plan.tasks.indices.compactMap { matches[$0] ? plan.tasks[$0].id:nil })
    if !browsing && !schedule.childPhases.isEmpty {
        for i in plan.tasks.indices.reversed() where matches[i] {
            if let parent = plan.tasks[i].parentId { matches[schedule.outline.index[parent]!] = true }
        }
    }
    func append(_ range:Range<Int>, depth:Int) {
        var i = range.lowerBound
        while i < range.upperBound {
            if depth == paths[i].count {
                if matches[i] && i >= hiddenUntil {
                    rows.append(.task(i))
                    if browsing && folded.contains(plan.tasks[i].id) { hiddenUntil = schedule.outline.end[i] }
                }
                i += 1
                continue
            }
            let first = i, name = paths[i][depth]
            repeat { i += 1 } while i < range.upperBound && depth < paths[i].count && paths[i][depth] == name
            // Hiding rows is a view preference. A visible phase still summarizes the entire phase.
            let visible = (first..<i).filter { matches[$0] && plan.tasks[$0].id != placeholder }
            if visible.isEmpty {
                if let placeholder,let j = schedule.outline.index[placeholder],(first..<i).contains(j) { rows.append(.task(j)) }
                continue
            }
            let key = GroupKey(first:plan.tasks[first].id,depth:depth)
            let summary = schedule.phaseSummary(in:first..<i,excluding:placeholder)
            rows.append(.group(Group(key:key,name:name,range:first..<i,
                                     span:summary.span ?? Span(start:plan.start,end:plan.start),summary:summary)))
            if !collapsed.contains(key) || !browsing { append(first..<i,depth:depth+1) }
        }
    }
    append(plan.tasks.indices,depth:0)
    return rows
}
