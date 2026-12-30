import Foundation

enum ImportDates:String,CaseIterable {
    case auto, keep, reflow, source
    var label:String {
        switch self {
        case .auto: return "智能识别 · 差异保留原表"
        case .source: return "沿用原表日期"
        case .keep: return "原开始日作为最早日期"
        case .reflow: return "按依赖重新排期"
        }
    }
}

struct InputLine {
    let number:Int
    var cells:[String]
    var level = 0
    var indents = [Int:Int]()
    var numeric = Set<Int>()
    var merged = false
    var errors = [Int:String]()
    var originalPred:String?
}
struct ImportSheet {
    var name:String
    var lines:[InputLine]
    var header:Int? // Position in nonempty rows. nil means no header.
    var keys:[String]
    var start:Day?
    var calendar:WorkCalendar?
    var warnings = [String]()
    var excel1904 = false
    var exportDigest:Data?
    var projectFields:ProjectFields?
    var projectType:ProjectKind = .waterfall
    var excel = false
    var headings = [String]()
    var firstRow:Int?
    var lastRow:Int?
    var template:String?
    var suggestions = [Int:String]()

    static let standard = ["title","owner","duration","start","end","pred","progress","phase","note"]
    static let fields = ["id"] + standard + ["earliest","status","fixedId","parentId","actual","remaining","asof","due","level","parent","relation","blocked","extension","-"]
    static let labels = ["外部编号","任务名称","责任人","工期","开始日期","结束日期","前置任务","进度","阶段","任务描述","最早开始日","状态","固定 ID","父任务 ID","实际完工","剩余工期","统计日","目标日","大纲级别","父记录","连接类型","受阻原因","排期选项","忽略"]
    static let names:[String:String] = {
        let aliases = [
            "id":["ID","编号","原编号","外部编号","任务编号","任务ID","序号","标识号","UID","WBS","WBS编号","No.","No","大纲编号","工作分解编号","任务编码","序列号","任务序号","项目序号","項目序號","序號","Item序列"],
            "title":["任务名称","任务名","任务","任务内容","工作内容","工作项","事项","名称","Task Name","Task","Name","任务阶段/任务名称","开发阶段","任务标题","事项名称","项目任务","操作内容","活动名称","工作任务","工作包","项目事项","拆解事项","阶段/任务名称","负责任务","项目任务描述","需求","里程碑","关口","标题","Title","Activity","Activity关键活动","項目事項","项目事项名称","项目实现的目标","项目里程碑","需求标题"],
            "owner":["责任人","负责人","负责人员","执行人","资源名称","资源","Resource Names","Resources","Assignee","牵头人","牵头/对接","对接团队","对接人","主责人","主责","负责","执行者","责任人姓名","担当","任务执行人","建议负责人","建议主责","项目责任人","项目负责人","跟进人","研发人员","负责Agent","負責人","DRI负责人","跟进人","Owner","Assigned To"],
            "duration":["工期","工期天","工作日","工期工作日","建议工期","建议工期工作日","预计工期工作日","预计工作日","Duration时间Days","持续时间","天数","工时工作日","开发工作周期","工时天","Duration Days","Duration d"],
            "start":["开始","开始日期","开始时间","计划开始","计划开始时间","计划开始日期","Start Date","修订开始","修订开始日","预计开始","预计开始时间","预计开始日期","预估开始时间","预估开始日期","开工日期","启动日期","起始日期"],
            "end":["结束","结束日期","结束时间","完成","完成时间","完成日期","计划完成时间","计划结束时间","计划结束日期","计划完成日期","Finish","Finish Date","End Date","修订结束","修订结束日","计划完成","预计完成","预计完成日期","预计结束日期","预计结束时间","预计完成时间","预估完成日期","预估完成时间","完成日期自动计算","最后一项测试结束时间","完工日期","完工时间"],
            "pred":["前置任务","前置","前置节点","前置任务ID","前置条件","依赖的任务序号","依赖","依赖关系","Predecessor","Predecessors"],
            "progress":["进度","进度%","完成进度","完成百分比","完成率","完成百分比%","Percent Complete","% Complete","Progress %","已完成百分比","完成度%"],
            "phase":["阶段","项目阶段","工作流","模块","分组","所属项目","所属阶段","任务分组","归属功能模块","Group","Stage"],
            "note":["任务描述","描述","备注","说明","任务说明","Notes","Description","备注/风险点","联调内容备注","最新反馈/依赖","交付物与完成条件","关键交付物","交付/验收重点","协创跟进事项","工作描述","任务详情","备注说明","交付及验收","验收标准","判定标准","任务进展结论（由责任人填写）","约束/风险","最新进展记录","数量 / 验收口径","排期边界","进展情况","风险应对","本周进展","备注与附件","目标拆解","交付物"],
            "earliest":["最早开始","最早开始日","开始限制","约束开始日"],
            "status":["状态","任务状态","执行状态","当前状态","跟进状态","任务完成情况","完成状态","工作状态","进展","当前状态/待核","Status","Task Status","Status状态","是否完成"],
            "fixedId":["固定ID","稳定ID"],
            "parentId":["父任务ID","父任务编号"],
            "actual":["实际完工","实际完工日","实际完成日期","Actual Finish","实际完成日","实际完成时间","实际完工时间","实际结束时间","实际结束日期"],
            "remaining":["剩余工期","还需工作日","Remaining Duration"],
            "asof":["统计日","进度统计日","Status Date"],
            "due":["目标日","目标日期","交期","目标交期","交付日期","到期日","到期日期","目标完成时间","计划时间","交付目标","目标完成日期","承诺日期","计划交付","截止日","截止日期","截止时间","目标结案时间","计划结项时间","Deadline","Due Date"],
            "level":["大纲级别","层级","级别","任务层级","Outline Level","Level"],
            "parent":["父记录","父级任务","上级任务","父任务","Parent","Parent Task"],
            "relation":["前置关系类型","前置类型","连接类型","依赖类型"],
            "blocked":["受阻原因","阻塞原因","受阻"],
            "extension":["排期选项"]
        ]
        var table = [String:String]()
        for (key,list) in aliases { for item in list+[key] { table[normalized(item)] = key } }
        return table
    }()
    static func normalized(_ raw:String) -> String {
        raw.lowercased().filter { !$0.isWhitespace && !"（）()_-：:".contains($0) }
    }
    mutating func detectHeader(_ number:Int? = nil) throws {
        let width = lines.map { $0.cells.count }.max() ?? 0
        try require(width > 0,"所选工作表没有内容。")
        let explicit = number.flatMap { n in lines.firstIndex { $0.number==n } }
        try require(number == nil || number == 0 || explicit != nil,"找不到第 \(number ?? 0) 行表头。")
        header = nil; headings = []; firstRow = nil; lastRow = nil; template = nil; suggestions = [:]
        var best = 0
        for i in lines.indices.prefix(40) where number == nil || i==explicit {
            let row = lines[i].cells
            var labels = row + Array(repeating:"",count:width-row.count)
            var mapped = labels.map { Self.names[Self.normalized($0)] ?? "-" }
            if i>0 && lines[i-1].number+1 == lines[i].number &&
                (mapped.contains("title") || mapped.filter { $0 != "-" }.count>=2 || row.contains(where:{ ["日期","时间","名称","开始","结束"].contains($0) })) {
                let above = lines[i-1].cells
                var group = ""
                for j in labels.indices {
                    let top = j<above.count ? above[j].clean:""
                    if !top.isEmpty { group = top }
                    let combined = (labels[j].isEmpty ? top:group)+labels[j]
                    if let key = Self.names[Self.normalized(combined)],key != mapped[j] {
                        labels[j] = combined; mapped[j] = key
                    }
                }
            }
            if !mapped.contains("phase"),mapped.contains("title"),let j = labels.firstIndex(of:"项目名称"),mapped.contains("parent") { mapped[j] = "phase" }
            if mapped.contains("title"),let j = labels.firstIndex(of:"关口"),mapped[j]=="title",let k = labels.firstIndex(of:"日期") { mapped[k] = "due" }
            if !mapped.contains("title"), !Set(mapped).isDisjoint(with:["start","end","due","duration","owner","status","progress","parent"]) {
                for key in ["项目描述","详情","项目型号","产品名称","工作事项","工作项名称","文本","内容","重要节点","模块"] {
                    guard let j = labels.firstIndex(where:{ Self.normalized($0)==key }) else { continue }
                    if key == "文本",!mapped.contains("parent") && !mapped.contains("start") { continue }
                    if key == "模块" {
                        guard let group = labels.firstIndex(of:"项目"),mapped.contains("start") else { continue }
                        mapped[group] = "phase"
                    }
                    if key == "内容" && !mapped.contains("id") && !mapped.contains("start") { continue }
                    mapped[j] = "title"
                    break
                }
            }
            if !mapped.contains("title"),let j = labels.firstIndex(where:{ ["任务描述","工作描述","description","描述"].contains(Self.normalized($0)) }) {
                let samples = lines.dropFirst(i+1).prefix(12).compactMap { j<$0.cells.count ? $0.cells[j]:nil }
                if !samples.isEmpty && samples.filter({ $0.count<=70 && !$0.contains("\n") }).count*2>=samples.count { mapped[j] = "title" }
            }
            let recognized = Set(mapped).subtracting(["-"])
            let score = recognized.count*4+(recognized.contains("title") ? 14:0)
            guard i==explicit || (number == nil && score>best && (recognized.contains("title") || recognized.count>=3)) else { continue }
            best = score; header = i; headings = labels; keys = mapped
        }
        guard let header else {
            keys = Array(Self.standard.prefix(width))+Array(repeating:"-",count:max(0,width-Self.standard.count))
            if number == 0 { firstRow = lines.first?.number; lastRow = lines.last?.number }
            return
        }
        let data = lines.dropFirst(header+1)
        var seen = Set<String>()
        for j in keys.indices where keys[j] != "-" && keys[j] != "note" {
            let key = keys[j]
            if key == "status" || key == "progress" {
                let samples = data.prefix(30).compactMap { j<$0.cells.count ? $0.cells[j].clean:nil }.filter { !$0.isEmpty && !["-","—","待估"].contains($0) }
                if !samples.isEmpty,["进展","进度","状态"].contains(headings[j]) {
                    // Keep invalid numeric percentages in the progress column
                    // so validation can report them instead of importing a label.
                    let count = samples.filter { Double($0.trimmingCharacters(in:CharacterSet(charactersIn:"%％")).clean) != nil }.count
                    if count == 0 { keys[j] = "status" }
                    else if count == samples.count && (headings[j] != "状态" || samples.contains(where:{ $0.contains("%") })) { keys[j] = "progress" }
                    else if key == "progress",keys.contains("status") { keys[j] = "note"; suggestions[j] = "文字进展已并入描述"; continue }
                }
            }
            if key=="pred" && ["依赖","依赖关系","前置条件"].contains(headings[j]) {
                let examples = data.prefix(30).flatMap { j<$0.cells.count ? $0.cells[j].parts:[] }
                let refs = [keys.firstIndex(of:"id"),keys.firstIndex(of:"title")].compactMap { $0 }
                let known = Set(data.flatMap { line in refs.compactMap { $0<line.cells.count ? line.cells[$0].clean:nil } })
                if !examples.isEmpty && examples.allSatisfy({ token in
                    if token.first?.isNumber == true || known.contains(token) { return false }
                    guard let index = token.firstIndex(where:\.isNumber) else { return true }
                    let digits = token[index...].prefix(while:\.isNumber)
                    return !known.contains(String(token[..<digits.endIndex]))
                }) {
                    keys[j] = "note"; suggestions[j] = "文字依赖已并入描述，可改为前置任务"; continue
                }
            }
            if !seen.insert(keys[j]).inserted {
                let key = keys[j]
                let old = keys.firstIndex(of:key)!
                let ignored = headings[j].contains("修订") ? old:j
                keys[ignored] = "-"
                suggestions[ignored] = "重复候选「\(headings[ignored])」，请核对匹配"
            }
        }
        if let j = keys.firstIndex(of:"title") {
            if ["任务描述","工作描述","description","项目描述","详情","项目型号","文本","产品名称"].contains(Self.normalized(headings[j])) { suggestions[j] = "根据短文本建议用作任务名" }
            detectRange()
        }
    }
    mutating func detectRange() {
        firstRow = nil; lastRow = nil
        if let j = keys.firstIndex(of:"title") {
            let candidates = lines.dropFirst((header ?? -1)+1).filter { line in
                guard j<line.cells.count else { return false }
                let title = line.cells[j].clean
                if title.isEmpty || Self.summary(title) { return false }
                return !line.merged || line.cells.filter { !$0.clean.isEmpty }.count>1 || keys.contains("id")
            }
            firstRow = candidates.first?.number; lastRow = candidates.last?.number
        }
    }
    static func summary(_ text:String) -> Bool {
        ["小计","总计","合计","说明","备注","汇总","合 计","subtotal","total"].contains(text.lowercased()) ||
        ["说明：","注：","备注：","合计：","小计："].contains(where:text.hasPrefix)
    }
    func heading(_ index:Int) -> String {
        if index<headings.count,!headings[index].clean.isEmpty { return headings[index].clean }
        if let header,index<lines[header].cells.count,!lines[header].cells[index].clean.isEmpty { return lines[header].cells[index].clean }
        return "第 \(index+1) 列"
    }
    func score(_ name:String) -> Int {
        guard let h = header,keys.contains("title"),lines.count>h+1 else { return -10 }
        let keyset = Set(keys)
        var result = 10+keyset.intersection(["start","end","pred","duration","due","level","parent","owner","status","progress"]).count*5
        if ["任务","计划","排期"].contains(where:name.contains) { result += 6 }
        if name == "项目计划" { result += 5 }
        if firstRow == nil { result -= 70 }
        else { result += min(5,(lastRow ?? 0)/10) }
        if ["说明","资源","索引","花名册","分配","记录","依据"].contains(where:name.contains) { result -= 45 }
        return result
    }
    static func delimited(_ raw:String,name:String,separator:Character? = nil,keepBlankRows:Bool = false) throws -> ImportSheet {
        let text = raw.first == "\u{feff}" ? String(raw.dropFirst()) : raw
        let sep:Character
        if let separator { sep = separator }
        else {
            let row = text.split(maxSplits:10,omittingEmptySubsequences:true,whereSeparator:\.isNewline).prefix(10)
                .first { $0.contains("\t") || $0.contains(";") || $0.contains(",") } ?? ""
            if row.contains("\t") { sep = "\t" }
            else { sep = row.filter({$0 == ";"}).count > row.filter({$0 == ","}).count ? ";" : "," }
        }
        var rows = [InputLine](), cells = [String](), cell = "", number = 1, start = 1
        var quoted = false, closing = false
        func endRow(final:Bool = false) {
            let includeBlank = keepBlankRows && (!final || !cells.isEmpty || !cell.isEmpty)
            cells.append(cell)
            if includeBlank || cells.contains(where:{ !$0.clean.isEmpty }) { rows.append(InputLine(number:start,cells:cells)) }
            cells = []; cell = ""
        }
        for c in text {
            if quoted {
                if c == "\"" { quoted = false; closing = true }
                else { cell.append(c); if c.isNewline { number += 1 } }
            } else if c == sep {
                cells.append(cell); cell = ""; closing = false
            } else if c.isNewline {
                endRow(); number += 1; start = number; closing = false
            } else if c == "\"" && (cell.isEmpty || closing) {
                if closing { cell.append(c) }
                quoted = true; closing = false
            } else if closing {
                try require(c.isWhitespace,"第 \(number) 行引号后有多余字符。")
            } else { cell.append(c) }
        }
        try require(!quoted,"第 \(start) 行引号没有闭合。")
        endRow(final:true)
        var sheet = ImportSheet(name:name,lines:rows,keys:[])
        try sheet.detectHeader()
        return sheet
    }
}

struct ImportBook {
    let sheets:[String]
    let read:(Int)throws->ImportSheet
    var scores = [Int]()
    var recommended:Int { scores.indices.max { scores[$0]<scores[$1] } ?? 0 }
    init(_ url:URL,scoreSheets:Bool = true) throws {
        let name = url.deletingPathExtension().lastPathComponent
        switch url.pathExtension.lowercased() {
        case "xlsx":
            let book = try ExcelBook(url)
            sheets = book.sheets.map(\.name)
            let templates = try MappingTemplate.all()
            func load(_ i:Int) throws -> ImportSheet {
                var sheet = try book.sheet(i)
                if sheet.exportDigest == nil { try sheet.useTemplate(templates) }
                return sheet
            }
            if !scoreSheets { read = load; return }
            let pages = book.sheets.indices.map { i in Result { try load(i) } }
            scores = pages.enumerated().map { i,page in
                guard case .success(let sheet) = page else { return -100 }
                return sheet.score(book.sheets[i].name)
            }
            read = { try pages[$0].get() }
        case "csv","tsv","txt":
            let data = try Data(contentsOf:url)
            let unicode = data.starts(with:[0xff,0xfe]) || data.starts(with:[0xfe,0xff])
            let decoded = String(data:data,encoding:unicode ? .utf16 : .utf8)
#if os(Windows)
            let content = (decoded ?? windowsText(data))?.replacingOccurrences(of:"\r\n",with:"\n")
#else
            let gb = String.Encoding(rawValue:CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
            let content = decoded ?? String(data:data,encoding:gb)
#endif
            guard let text = content else {
                throw Issue("读不到文本，请以 UTF-8 格式另存后再试。")
            }
            var sheet = try ImportSheet.delimited(text,name:name,separator:url.pathExtension.lowercased() == "tsv" ? "\t" : nil)
            try sheet.useTemplate(MappingTemplate.all())
            sheets = [name]; read = { _ in sheet }
        case "xml":
            let sheet = try projectXML(url)
            sheets = [sheet.name]; read = { _ in sheet }
        case "mpp": throw Issue("请先在 Microsoft Project 中另存为 Project XML，再导入 XML。")
        case "xls": throw Issue("请先将旧版 .xls 另存为 .xlsx 或 CSV。")
        default: throw Issue("支持 Excel (.xlsx)、CSV、TSV 或 Microsoft Project XML。")
        }
    }
}

func importedDay(_ text:String,excel1904:Bool) throws -> Day {
    var raw = text.clean
    if let n = Double(raw), n.isFinite, n >= 0 && n < 110000 {
        if raw.count == 4 && raw.first != "0" && raw.contains(".") == false && n < 2200 {
            throw Issue("无效日期「\(raw)」，请提供年月日。")
        }
        return try Day(Day(n:Int(n) - (excel1904 ? 24107 : 25569)).description)
    }
    if raw.count == 8 && raw.allSatisfy(\.isNumber) {
        raw = String(raw.prefix(4)) + "-" + String(raw.dropFirst(4).prefix(2)) + "-" + String(raw.suffix(2))
    }
    raw = raw.replacingOccurrences(of:"年",with:"-").replacingOccurrences(of:"月",with:"-")
        .replacingOccurrences(of:"日",with:"").replacingOccurrences(of:".",with:"-")
    let date = raw.prefix { !$0.isWhitespace && $0 != "T" }
    return try Day(String(date))
}

func importedNumber(_ raw:String,progress:Bool) throws -> Int {
    var text = raw.lowercased().clean
    for suffix in progress ? ["%","％"] : ["个工作日","工作日","天","days","day","d","日"] {
        if text.hasSuffix(suffix) { text = String(text.dropLast(suffix.count)).clean; break }
    }
    guard let n = Double(text), n.isFinite, n >= 0, n <= 10000 else {
        throw Issue("无效的\(progress ? "进度" : "工期")「\(raw)」。")
    }
    if progress {
        let amount = n < 1 && !raw.contains("%") && !raw.contains("％") ? n * 100 : n
        try require(amount <= 100,"进度须为 0 至 100。")
        // Excel can encode 29% as 28.999999999999996. Tolerate binary
        // representation noise, but never infer completion by rounding up.
        try require(abs(amount-amount.rounded()) < 1e-9 && (amount == 100 || amount.rounded() < 100),
                    "进度「\(raw)」请填写整数百分比。确认完工后再填 100%。")
        return Int(amount.rounded())
    }
    try require(n.rounded() == n,"工期须为整工作日，收到「\(raw)」。")
    return Int(n)
}

struct ImportedRow {
    let line:Int
    let source:String
    var task:Task
    let sourcePred:String
    let begin:Day?
    let finish:Day?
    var rawDates:String
    var reordered = false
    var changed = false
}

struct ImportPreview {
    let plan:Plan
    let schedule:Schedule
    let projection:Schedule
    let rows:[ImportedRow]
    let warnings:[String]
    let skipped:[Int]
    var links:Int { rows.reduce(0) { $0 + $1.task.links.count } }
    var parents:Int { rows.filter { $0.task.parentId != nil }.count }
    var differences:[ImportedRow] { rows.filter(\.changed) }
    var milestones:Int { rows.filter { $0.task.links.contains { $0.sameTime == true } }.count }
    init(_ sheet:ImportSheet,appending base:Plan? = nil,dates:ImportDates = .auto,start:Day? = nil,resolve:String? = nil) throws {
        let keys = sheet.keys.filter { $0 != "-" && $0 != "note" }
        guard let titleColumn = sheet.keys.firstIndex(of:"title") else { throw Issue("需要一列任务名称。请检查表头或手动匹配列。") }
        let custom = Set(sheet.projectFields?.columns.map(\.id) ?? [])
        try require(keys.allSatisfy { ImportSheet.fields.contains($0) || custom.contains($0) } && Set(keys).count == keys.count,"字段重复或无法识别，请检查列映射。")
        let lines = sheet.lines.dropFirst((sheet.header ?? -1)+1)
        try require(!lines.isEmpty,"没有可导入的任务。")
        var notes = sheet.warnings, skippedLines = [Int]()
        if sheet.header == nil && sheet.keys.first == "title" {
            if sheet.excel && sheet.firstRow == nil && sheet.template == nil { throw Issue("此页没有明确的任务表头。请切换工作表或手动指定表头及列。") }
            notes.append("无表头，按当前列顺序读取。")
        }
        let ignored = sheet.keys.indices.filter { sheet.keys[$0] == "-" }.map { sheet.heading($0) }
        if !ignored.isEmpty { notes.append("已忽略列 "+ignored.joined(separator:"、")) }
        for j in sheet.suggestions.keys.sorted() { notes.append(sheet.heading(j)+" · "+sheet.suggestions[j]!) }
        var p = base ?? Plan.blank(sheet.projectType,name:sheet.name,start:start ?? sheet.start ?? .today,calendar:sheet.calendar ?? WorkCalendar())
        if let base, let calendar = sheet.calendar, calendar != base.calendar { notes.append("追加时沿用目标项目的工作日历。") }
        if let schema = sheet.projectFields {
            try require(base == nil || p.fields == schema,"两份项目使用不同的自定义列，请先作为独立计划导入。")
            try p.configureFields(schema,importing:true)
        }
        let own = sheet.calendar != nil && keys.contains("fixedId")
        let originalRows = p.tasks.count
        let preserveReferences = dates == .source && !own && base == nil
        var missingDates = Set<Int>()
        var numbered = [(line:Int,source:String,fixed:Int?,fields:Fields,indent:Int)]()
        var sources = [String:Int](), fixedSource = [Int:String](), byTitle = [String:[String]]()
        let noteColumns = sheet.keys.filter { $0=="note" }.count
        var fractionalProgress = false
        if sheet.excel,let j = sheet.keys.firstIndex(of:"progress") {
            let values = lines.compactMap { line in j<line.cells.count ? Double(line.cells[j]):nil }
            fractionalProgress = values.contains { $0>0 && $0<1 } && values.allSatisfy { $0>=0 && $0<=1 }
            if fractionalProgress { notes.append("进度列使用 0 至 1 小数，按比例换算，1 表示 100%。") }
        }
        let canRenumber = (preserveReferences || sheet.excel && !own) && keys.contains("id") &&
            !keys.contains("parentId") && !keys.contains("parent") && !keys.contains("level") &&
            !keys.contains("pred") && !keys.contains("fixedId") &&
            (preserveReferences || !sheet.headings.contains(where:{ $0.lowercased().contains("wbs") }))
        var duplicates = Set<String>()
        let idColumn = sheet.keys.firstIndex(of:"id")
        for line in lines {
            if line.number<(sheet.firstRow ?? 0) || line.number>(sheet.lastRow ?? Int.max) { skippedLines.append(line.number); continue }
            var fields = Fields()
            fields["originalPred"] = line.originalPred
            for j in sheet.keys.indices where sheet.keys[j] != "-" && j<line.cells.count {
                let key = sheet.keys[j], raw = line.cells[j]
                if let error = line.errors[j] {
                    guard preserveReferences,["id","start","end","duration","progress","actual","due"].contains(key) else { throw Issue(error) }
                    if key == "start" || key == "end" { missingDates.insert(line.number) }
                    notes.append(error+" 该格留空待核对。")
                    continue
                }
                if raw.clean.isEmpty { continue }
                if key == "note" {
                    let text = noteColumns>1 ? sheet.heading(j)+" · "+raw:raw
                    fields[key] = [fields[key],text].compactMap { $0 }.joined(separator:"\n")
                } else { fields[key] = raw.clean }
            }
            guard let title = fields["title"],!ImportSheet.summary(title) || fields["id"] != nil else {
                skippedLines.append(line.number); continue
            }
            if let value = fields["id"],value.isEmpty || value == "0" { throw Issue("第 \(line.number) 行编号无效。") }
            var source = fields["id"] ?? (keys.contains("id") ? "@\(line.number)":String(numbered.count+1))
            if let idColumn,line.numeric.contains(idColumn),source.contains("."),let value = Double(source) {
                source = String(format:"%.15g",value)
                notes.append("第 \(line.number) 行编号 \(source) 为数值，末尾的 0 可能已被 Excel 去掉，请核对。")
            }
            if canRenumber,sources[source] != nil,preserveReferences || !source.contains(".") {
                duplicates.insert(source)
                fields["duplicateCode"] = source
                notes.append("第 \(line.number) 行序号 \(source) 重复，没有引用列，按行分配独立 ID。")
                source = "@\(line.number)"
            }
            if keys.contains("id"),fields["id"] == nil {
                if line.merged || fields.count==1 { skippedLines.append(line.number); continue }
                notes.append("第 \(line.number) 行没有编号，以原行号暂代。")
            }
            try require(sources[source] == nil,"第 \(line.number) 行编号 \(source) 重复，请核对数值编号的末尾零。")
            sources[source] = numbered.count
            byTitle[title,default:[]].append(source)
            var fixed:Int?
            if let raw = fields["fixedId"] {
                guard let id = Int(raw),id>0,id<Int.max-1 else { throw Issue("第 \(line.number) 行固定 ID 无效。") }
                try require(fixedSource[id] == nil,"第 \(line.number) 行固定 ID #\(id) 重复。")
                fixedSource[id] = source
                fixed = id
                if base == nil { p.nextId = max(p.nextId,id+1) }
            }
            let spaces = line.cells[titleColumn].prefix(while:\.isWhitespace).count
            let indent = line.level>0 ? line.level : (line.indents[titleColumn] ?? spaces)
            numbered.append((line.number,source,fixed,fields,indent))
        }
        try require(!numbered.isEmpty,"没有可导入的任务。")
        if !skippedLines.isEmpty { notes.append("未纳入 \(skippedLines.count) 行，检查原表第 "+skippedLines.prefix(12).map(String.init).joined(separator:"、")+" 行。") }
        try require(p.tasks.count+numbered.count<=20000,"导入后将超过 20,000 项任务。")
        var ids = [String:Int]()
        for item in numbered {
            if base == nil,let fixed = item.fixed { ids[item.source] = fixed }
            else {
                try require(p.nextId < Int.max-1,"可分配的任务编号不足。")
                ids[item.source] = p.nextId
                p.nextId += 1
            }
        }
        // Explicit parent IDs have priority. Indentation is the final fallback.
        var parents = [String:String](), children = [String:[String]](), roots = [String]()
        var stack = [(level:Int,source:String)]()
        let visual = !keys.contains("level") && !keys.contains("parentId") && !keys.contains("parent") && !numbered.contains { $0.source.contains(".") }
        for (line,source,_,f,indent) in numbered {
            var parent:String?, inferred:String?
            let code = f["duplicateCode"] ?? source
            if let raw = f["level"] {
                guard let level = Int(raw),level>=0 else { throw Issue("第 \(line) 行大纲级别「\(raw)」无效。") }
                while let last = stack.last,last.level>=level { stack.removeLast() }
                if let last = stack.last { inferred = last.source }
                if level>(stack.last?.level ?? 0)+1 {
                    throw Issue("第 \(line) 行大纲跳级到 \(level)，请核对上级任务。")
                }
                stack.append((level,source))
            } else if let dot = code.lastIndex(of:"."),code.allSatisfy({ $0.isNumber || $0 == "." }) {
                let prefix = String(code[..<dot])
                if duplicates.contains(prefix) {
                    notes.append("第 \(line) 行父编号 \(prefix) 不唯一，保留原编号，暂列顶层。")
                } else { inferred = prefix }
            } else if visual {
                while let last = stack.last,last.level>=indent { stack.removeLast() }
                inferred = stack.last?.source
                stack.append((indent,source))
            }
            if let raw = f["parentId"] {
                if keys.contains("fixedId") {
                    guard let key = Int(raw),let found = fixedSource[key] else { throw Issue("第 \(line) 行找不到父任务 #\(raw)。") }
                    parent = found
                } else { parent = raw }
            } else if let raw = f["parent"],!["-","—"].contains(raw) {
                let matches = byTitle[raw] ?? []
                if matches.count==1 && matches[0] != source { parent = matches[0] }
                else if sources[raw] != nil { parent = raw }
                else if f["title"]==raw && sheet.excel && sheet.headings.contains("父记录") {
                    notes.append("第 \(line) 行父记录与自身同名，保留为顶层。")
                } else {
                    let local = matches.filter { numbered[sources[$0]!].fields["phase"] == f["phase"] }
                    if local.count==1 && local[0] != source { parent = local[0] }
                    else if preserveReferences { notes.append("第 \(line) 行父记录「\(raw)」缺失或重名，保留原文，暂列顶层。") }
                    else { throw Issue("第 \(line) 行父记录「\(raw)」不存在或有重名，请用唯一编号或选择沿用原表。") }
                }
            } else { parent = inferred }
            if let raw = parent,sources[raw] == nil,preserveReferences {
                notes.append("第 \(line) 行缺少父项 \(raw)，保留原编号，暂列顶层。"); parent = nil
            }
            if let parent {
                try require(parent != source && sources[parent] != nil,"第 \(line) 行找不到合法的父任务 \(parent)。")
                if let inferred,inferred != parent { notes.append("第 \(line) 行层级有冲突，优先使用明确的父记录 \(parent)。") }
                parents[source] = parent; children[parent,default:[]].append(source)
            } else { roots.append(source) }
        }
        var sequence = [String](), todo = Array(roots.reversed())
        while let id = todo.popLast() {
            sequence.append(id)
            if let list = children[id] { todo += list.reversed() }
        }
        if sequence.count != numbered.count {
            let seen = Set(sequence)
            let line = numbered.first(where:{ !seen.contains($0.source) })!.line
            throw Issue("第 \(line) 行父子任务循环引用。")
        }
        var imported = [ImportedRow](), soonest:Day?, sameCount = 0
        let dateColumns = keys.contains("start") || keys.contains("end") || keys.contains("due")
        func day(_ raw:String) throws -> Day { try importedDay(raw,excel1904:sheet.excel1904) }
        func instant(_ raw:String) throws -> Int? {
            let seconds:Int
            if let n = Double(raw),n.isFinite,n>0,n<110000,n != floor(n) { seconds = Int(((n-floor(n))*86400).rounded()) }
            else {
                guard let time = raw.split(whereSeparator:{ $0.isWhitespace || $0=="T" }).last,time.contains(":") else { return nil }
                let pieces = time.split(separator:":").compactMap { Int($0) }
                guard pieces.count>=2,(0...23).contains(pieces[0]),(0...59).contains(pieces[1]) else { return nil }
                seconds = pieces[0]*3600+pieces[1]*60+(pieces.count>2 ? min(59,max(0,pieces[2])):0)
            }
            return try day(raw).n*86400+seconds
        }
        for (index,key) in sequence.enumerated() {
            let (line,source,fixed,cells,_) = numbered[sources[key]!]
            do {
                let options = try cells["extension"].map { try JSONDecoder().decode(WorkbookOptions.self,from:Data($0.utf8)) }
                // A rolled-up duration can exceed the limit for one task.
                // Keep the displayed dates for comparison, never as restored inputs.
                let f = options?.phaseTask == nil ? cells : cells.filter { ["title","phase","start","end"].contains($0.key) }
                let skip = ["自动","auto","待排","待确认","待定","-","—","/","暂无","TBD"]
                func inputDate(_ key:String) throws -> Day? {
                    guard let raw = f[key],!skip.contains(raw) else { return nil }
                    do { return try day(raw) }
                    catch {
                        guard preserveReferences else { throw error }
                        notes.append("第 \(line) 行日期「\(raw)」缺少年月日或无效，保留原文待核对。")
                        if key == "start" || key == "end" { missingDates.insert(line) }
                        return nil
                    }
                }
                var begin = try inputDate("start"), finish = try inputDate("end")
                let earliest = try inputDate("earliest")
                if let start = begin,let end = finish,end < start {
                    guard preserveReferences else { throw Issue("结束日期早于开始日期。") }
                    notes.append("第 \(line) 行结束日期早于开始日，保留原文，暂不排期。")
                    missingDates.insert(line); begin = nil; finish = nil
                }
                if let d = begin ?? earliest { soonest = min(soonest ?? d,d) }
                var precision = f["originalPred"] != nil, duration = 1, continuous = false, unresolved = false
                if let raw = f["duration"],!skip.contains(raw) {
                    let estimate = raw.trimmingCharacters(in:CharacterSet(charactersIn:"约?？~～ "))
                    let digits = estimate.prefix { $0.isNumber || $0 == "." }
                    let unit = String(estimate.dropFirst(digits.count)).clean.lowercased()
                    continuous = ["自然日","天自然日","个自然日","日历日"].contains(unit)
                    let hours = ["小时","h","hrs","hours"].contains(unit)
                    if let n = Double(digits),n.isFinite,n>=0,n<=10000,
                       continuous || hours || ["","天","日","d","day","days","工作日","个工作日"].contains(unit) {
                        let days = hours ? n/8:n
                        duration = Int(days.rounded(.up))
                        if hours || days != days.rounded() || estimate != raw {
                            precision = true
                            notes.append("第 \(line) 行工期「\(raw)」已保留。日级试排按 \(duration) 天计算"+(hours ? "（8 小时折 1 天）。":"。"))
                        }
                    } else if let begin,let finish,["Q1","Q2","Q3","Q4"].contains(estimate.uppercased()) || preserveReferences {
                        duration = max(1,p.calendar.count(from:begin,to:finish))
                        precision = true
                        notes.append("第 \(line) 行「\(raw)」不是日工期，按原起止日估算 \(duration) 天。")
                    } else if preserveReferences {
                        notes.append("第 \(line) 行工期「\(raw)」超出范围或无法识别，保留原文待估。")
                        precision = true; missingDates.insert(line)
                    } else { duration = try importedNumber(raw,progress:false) }
                } else if let finish,let begin { duration = max(1,p.calendar.count(from:begin,to:finish)) }
                let raw = f["pred"] ?? ""
                var links = [Link]()
                let tokens = byTitle[raw] == nil ? raw.parts:[raw]
                for token in tokens where !skip.contains(token) && !["无","无前置","并行启动","无前置任务"].contains(token) {
                    var external = String(token.prefix { $0.isNumber || $0=="." })
                    var tail = String(token.dropFirst(external.count)).clean
                    if sources[token] != nil { external = token; tail = "" }
                    else if let matches = byTitle[token],matches.count==1 { external = matches[0]; tail = "" }
                    else if let index = token.firstIndex(where:\.isNumber),index != token.startIndex {
                        let digits = token[index...].prefix(while:\.isNumber)
                        let key = String(token[..<digits.endIndex])
                        if sources[key] != nil { external = key; tail = String(token[digits.endIndex...]).clean }
                    }
                    guard let j = sources[external],let newID = ids[external] else {
                        if preserveReferences {
                            notes.append("第 \(line) 行前置「\(token)」缺失或不唯一，保留原文，不参与排期。")
                            precision = true; unresolved = true; continue
                        }
                        throw Issue("原表找不到唯一的前置「\(token)」，请补齐或选择沿用原表。")
                    }
                    if external==source && preserveReferences {
                        notes.append("第 \(line) 行前置「\(token)」指向自身，保留原文，不参与排期。")
                        precision = true; unresolved = true; continue
                    }
                    try require(external != source,"任务不能引用自己。")
                    var relation = tail.isEmpty ? f["relation"] ?? "":tail
                    if relation.hasPrefix("（") && relation.hasSuffix("）") {
                        let body = relation.dropFirst().dropLast().uppercased()
                        if let kind = ["FS","SS","FF","SF"].first(where:body.hasSuffix) { relation = kind }
                    }
                    guard var edge = try? Link.parse("1"+relation).first else {
                        if preserveReferences {
                            unresolved = true
                            notes.append("第 \(line) 行「\(token)」仅保留原文，不参与排期。")
                            precision = true; continue
                        }
                        throw Issue("「\(token)」关系无法用于日排期，选择沿用原表可保留原文。")
                    }
                    edge.id = newID
                    if duration==0,edge.type == .FS,edge.lag==0,edge.sameTime==nil,
                       let a = numbered[j].fields["end"],let b = f["start"] ?? f["end"],
                       let time = try instant(a),try instant(b)==time {
                        edge.sameTime = true; sameCount += 1
                    }
                    if links.contains(where:{ $0.id==edge.id && $0.type==edge.type && $0 != edge }),preserveReferences {
                        notes.append("第 \(line) 行同一连接有多个偏移，保留原文，仅采用首个偏移。")
                        precision = true
                    } else if links.contains(edge) {
                        notes.append("第 \(line) 行「\(token)」完全重复，保留原文，排期仅计一次。")
                        precision = true
                    } else { links.append(edge) }
                }
                let bound:Day?
                switch dates {
                case .keep: bound = begin ?? earliest
                case .reflow: bound = nil
                case .auto,.source: bound = keys.contains("earliest") ? earliest:(links.isEmpty ? begin:nil)
                }
                let parentId = parents[source].flatMap { ids[$0] }
                var phase = f["phase"] ?? ""
                if let parentKey = parents[source] {
                    phase = numbered[sources[parentKey]!].fields["phase"] ?? ""
                    if let existing = f["phase"],!existing.isEmpty,existing != phase { notes.append("第 \(line) 行阶段随父任务调整。") }
                    numbered[sources[source]!].fields["phase"] = phase
                }
                var t = Task(id:ids[source]!,title:f["title"]!,phase:phase,owner:f["owner"] ?? "",duration:duration,
                             start:bound,links:links,note:f["note"] ?? "",parentId:parentId)
                if continuous { t.continuous = true }
                var tracking = Fields()
                if let raw = f["status"],!skip.contains(raw) {
                    if f["progress"] == nil && (raw.hasSuffix("%") || raw.hasSuffix("％")), Double(String(raw.dropLast()).clean) != nil {
                        tracking["progress"] = String(try importedNumber(raw,progress:true))
                    } else { tracking["status"] = raw }
                }
                if let raw = f["progress"],!skip.contains(raw),raw != "待估" {
                    tracking["progress"] = fractionalProgress && Double(raw)==1 ? "100":String(try importedNumber(raw,progress:true))
                }
                if let actual = try inputDate("actual") { tracking["actual"] = actual.description }
                if let raw = f["remaining"] { tracking["remaining"] = String(try importedNumber(raw,progress:false)) }
                if let raw = f["asof"] { tracking["asof"] = try day(raw).description }
                if let raw = f["blocked"] { tracking["blocked"] = raw }
                let initial = t
                if let schema = sheet.projectFields {
                    for col in schema.columns { tracking[col.id] = f[col.id] }
                }
                do {
                    if let schema = sheet.projectFields { try schema.edit(&t,tracking,importing:true) }
                    else { try t.track(tracking,importing:true) }
                }
                catch {
                    guard let preferred = resolve,tracking[preferred] != nil else { throw error }
                    t = initial
                    let option = preferred == "status" ? "状态" : (preferred == "actual" ? "实际完工日":"进度")
                    for key in ["progress","status","actual"] where key != preferred { tracking[key] = nil }
                    if let schema = sheet.projectFields { try schema.edit(&t,tracking,importing:true) }
                    else { try t.track(tracking,importing:true) }
                    if t.progress == 100,let completed = try inputDate("actual") { t.actual = completed }
                    notes.append("第 \(line) 行状态、进度或完工日冲突，采用\(option)，原值已保留。")
                    precision = true
                }
                t.due = try inputDate("due")
                let explicitPending = ["待排","待确认","待定","TBD"].contains(f["start"] ?? "")
                let noAnchor = links.isEmpty && (dates == .source || dateColumns && (f["duration"] == nil || duration==0 || t.due != nil || finish != nil))
                if !own && begin == nil && earliest == nil && (explicitPending || missingDates.contains(line) || unresolved || noAnchor) {
                    t.unscheduled = true
                    if let finish { t.due = t.due ?? finish; notes.append("第 \(line) 行仅有结束日，保留为目标日，开始待排。") }
                }
                func formatted(_ raw:String?,_ value:Day?) throws -> String? {
                    guard let raw,let value else { return nil }
                    guard let moment = try instant(raw) else { return value.description }
                    let seconds = moment-value.n*86400
                    return value.description+String(format:" %02d:%02d",seconds/3600,(seconds%3600)/60)
                }
                let originalDate = try [formatted(f["start"],begin),formatted(f["end"],finish)].compactMap { $0 }.joined(separator:" → ")
                let timed = originalDate.contains(":")
                if !own && (timed || precision || preserveReferences || source.hasPrefix("@") || source.contains(".") || f["parent"] != nil || f["status"].map { $0 != t.status } == true || (sheet.excel && dateColumns)) {
                    t.source = SourceTask(number:f["id"] ?? source,parent:f["parent"] ?? f["parentId"],start:f["start"],end:f["end"],duration:f["duration"],pred:f["originalPred"] ?? f["pred"],status:f["status"],progress:f["progress"],actual:f["actual"],due:f["due"])
                }
                if let options {
                    try t.readOptions(options,fixedID:fixed) { id in fixedSource[id].flatMap { ids[$0] } }
                }
                if t.parentId != nil { p.version = max(2,p.version) }
                if t.actual != nil || t.remaining != nil { p.version = max(3,p.version) }
                if t.needsV4 || base != nil && (t.start ?? p.start)<p.start { p.enableFlexibleDates() }
                imported.append(ImportedRow(line:line,source:source,task:t,sourcePred:raw,begin:begin,finish:finish,rawDates:originalDate,reordered:sources[source] != index))
                p.tasks.append(t)
            } catch { throw Issue("第 \(line) 行（原编号 \(source)）\(error.localizedDescription)") }
        }
        if base == nil && start == nil && sheet.start == nil,let first = soonest { p.start = first }
        let projected = try Schedule(p)
        var keepCount = 0
        for i in imported.indices {
            let row = imported[i], span = projected.dates[row.task.id]!
            if projected.pending.contains(row.task.id) { continue }
            if row.begin.map({ $0 != span.start }) == true || row.finish.map({ $0 != span.end }) == true {
                imported[i].changed = true
            }
        }
        let changes = imported.filter(\.changed)
        if dates == .source || dates == .auto && sheet.excel && !own && !changes.isEmpty {
            // Walk in dependency order. Restoring a predecessor can move a row
            // that matched the first projection, or make a later pin redundant.
            var spans = projected.dates, floors = [Int:Day]()
            for id in projected.order {
                if let members = projected.phaseMembers[id] {
                    let first = members.min { spans[$0]!.start < spans[$1]!.start }!
                    spans[id] = Span(start:spans[first]!.start,end:members.map { spans[$0]!.end }.max()!)
                    floors[id] = floors[first]
                    continue
                }
                let position = projected.outline.index[id]!, i = position-originalRows
                let task = projected.timingTask(p.tasks[position]), origin = task.origin(p,after:floors)
                floors[id] = min(origin,task.fixed?.start ?? origin)
                if i<0 { continue }
                let row = imported[i]
                if dates == .auto && !task.links.isEmpty {
                    spans[id] = try task.placement(from:origin,after:spans,calendar:p.calendar).span
                }
                guard let begin = row.begin,let span = spans[id],
                      dates == .source || begin != span.start || (row.finish ?? span.end) != span.end else { continue }
                var end = row.finish ?? begin
                if row.finish == nil && task.duration>1 {
                    end = try task.calendar(p.calendar).shift(begin+1,by:task.duration-2)
                }
                let original = Span(start:begin,end:end)
                p.enableFlexibleDates()
                p.tasks[position].fixed = original
                imported[i].task.fixed = original; keepCount += 1
                spans[id] = original; floors[id] = min(origin,begin)
            }
        }
        if let first = changes.first {
            notes.append("\(changes.count) 项日期与日级试排不同，首处为原表第 \(first.line) 行。"+(keepCount>0 ? "核对联动后固定 \(keepCount) 项原始日期。":"请核对日历和连接。"))
        }
        if sameCount>0 { notes.append("已按原时刻识别 \(sameCount) 条里程碑同刻衔接，标记为 FS=。") }
        let moved = imported.filter(\.reordered)
        if !moved.isEmpty { notes.append("按父子顺序重排 \(moved.count) 行，原编号和前置映射保留。") }
        plan = p; schedule = keepCount>0 ? try Schedule(p):projected
        projection = projected; rows = imported; warnings = notes; skipped = skippedLines
    }
}

func importCommand(_ source:URL,_ args:[String]) throws {
    let destination = args.first.flatMap { $0.hasPrefix("--") ? nil : fileURL($0) }
    let f = try arguments(Array(args.dropFirst(destination == nil ? 0 : 1)))
    try checkKeys(f,["append","sheet","sheets","dates","header","columns","draft","dry-run","summary","name","start","from-row","to-row","template","save-template","resolve"])
    let book = try ImportBook(source,scoreSheets:f["sheet"] == nil || f["sheets"] != nil)
    if f["sheets"] != nil {
        printJSON(["ok":true,"source":source.path,"sheets":book.sheets,"recommended":book.sheets[book.recommended],"scores":book.scores,"templates":try MappingTemplate.all().map(\.name)])
        return
    }
    let append = f["append"] != nil, dry = f["dry-run"] != nil
    try require(!append || destination != nil,"追加需要指定目标项目文件。")
    try require(!append || (f["name"] == nil && f["start"] == nil),"追加时使用当前项目的名称和开始日。")
    try require(f["draft"] == nil || destination == nil,"导入为草稿时请省略目标文件。")
    try require(source != destination,"不能覆盖导入源文件。")
    if let destination, !append {
        try require(!FileManager.default.fileExists(atPath:destination.path),"目标已存在。需要追加请使用 --append。")
        try require(["aproj","json"].contains(destination.pathExtension.lowercased()),"目标文件请使用 .aproj 或 .json。")
    }
    let sheetName = f["sheet"] ?? book.sheets[book.recommended]
    guard let i = book.sheets.firstIndex(of:sheetName) else { throw Issue("找不到工作表「\(sheetName)」。可用工作表 "+book.sheets.joined(separator:"、")) }
    guard let policy = ImportDates(rawValue:f["dates"] ?? "auto") else { throw Issue("日期模式可选 auto、keep、reflow、source。") }
    var sheet = try book.read(i)
    if let header = f["header"] { try sheet.detectHeader(integer(header,"表头行号")) }
    if let name = f["template"] { try sheet.useTemplate(MappingTemplate.all(),named:name) }
    if let raw = f["resolve"] { try require(["status","progress","actual"].contains(raw),"冲突值取舍可选 status、progress 或 actual。") }
    if let columns = f["columns"] {
        let keys = columns.parts
        try require(keys.count == sheet.keys.count,"需要指定全部 \(sheet.keys.count) 列，不需要的列用 - 表示。")
        sheet.keys = keys
        sheet.detectRange()
    }
    if let first = f["from-row"] { sheet.firstRow = try integer(first,"起始行") }
    if let last = f["to-row"] { sheet.lastRow = try integer(last,"终止行") }
    if let name = f["name"] { sheet.name = name.clean }
    let bytes = append ? try Data(contentsOf:destination!) : nil
    let old = try bytes.map(readPlan)
    let report = try ImportPreview(sheet,appending:old,dates:policy,start:f["start"].map(Day.init),resolve:f["resolve"])
    if let save = f["save-template"] { try sheet.saveTemplate(save); sheet.template = save }
    let file = destination ?? Library.draftFile(), plan = report.plan, schedule = report.schedule
    let impact = try Impact(old,plan,after:schedule)
    if !dry {
        try Library().save(plan,end:schedule.end,to:file,expected:bytes,source:"CLI · 导入",
                           summary:"从 \(source.lastPathComponent) 导入 \(report.rows.count) 项")
    }
    let limit = f["summary"] == nil ? Int.max : summaryLimit
    let details = try impact.object(limit:limit)
    var result:[String:Any] = ["ok":true,"saved":!dry,"draft":Library.isDraft(file),"source":source.path,
                                "sheet":sheetName,"name":plan.name,"count":plan.tasks.count,"imported":report.rows.count,
                                "projectType":(plan.projectType ?? .waterfall).rawValue,
                                "start":schedule.projectStart.description,"end":schedule.end.description,"links":report.links,
                                "parents":report.parents,"dateDifferences":report.differences.count,"projectedEnd":report.projection.end.description,
                                "sameTimeLinks":report.milestones,"skippedRows":Array(report.skipped.prefix(limit)),"template":sheet.template as Any? ?? NSNull(),
                                "columns":sheet.keys,"warnings":Array(report.warnings.prefix(limit)),
                                "warningCount":report.warnings.count,"impact":details]
    if !schedule.pending.isEmpty { result["pendingCount"] = schedule.pending.count }
    if schedule.allPending { result["start"] = NSNull(); result["end"] = NSNull(); result["projectedEnd"] = NSNull() }
    if details["truncated"] != nil || report.warnings.count > limit { result["truncated"] = true }
    if destination != nil || !dry { result["file"] = file.path }
    if f["summary"] == nil {
        result["mapping"] = report.rows.map { row -> [String:Any] in
#if os(Windows)
            let span=report.projection.dates[row.task.id]
            return ["row":row.line,"source":Int(row.source) as Any? ?? row.source,"id":row.task.id,"reordered":row.reordered,
                    "originalDates":row.rawDates,"projectedStart":span?.start.description ?? "","projectedEnd":span?.end.description ?? ""]
#else
            ["row":row.line,"source":Int(row.source) as Any? ?? row.source,"id":row.task.id,"reordered":row.reordered]
#endif
        }
        result["differences"] = report.differences.map { row -> [String:Any] in
            let span = report.projection.dates[row.task.id]!
            return ["row":row.line,"source":row.rawDates,"projected":[span.start.description,span.end.description]]
        }
        result["tasks"] = report.rows.map { taskJSON($0.task,schedule,plan:plan) }
    }
    printJSON(result)
}
