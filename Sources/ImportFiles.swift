#if os(Windows)
import FoundationXML
#endif
import Foundation

private extension XMLElement {
    func children(_ local:String) -> [XMLElement] {
        (children ?? []).compactMap { $0 as? XMLElement }.filter { $0.localName == local }
    }
    func child(_ local:String) -> XMLElement? {
        (children ?? []).first { $0.kind == .element && $0.localName == local } as? XMLElement
    }
    func value(_ local:String) -> String { child(local)?.stringValue?.clean ?? "" }
    func attr(_ local:String) -> String {
        attributes?.first(where:{ $0.localName == local })?.stringValue ?? ""
    }
    var richText:String {
        // Feishu exports can prefix formatted runs with an empty <t/>.
        let plain = child("t")?.stringValue ?? ""
        return plain + children("r").map { $0.child("t")?.stringValue ?? "" }.joined()
    }
}

private func rootElement(_ bytes:Data) throws -> XMLElement {
    let doc = try XMLDocument(data:bytes,options:[.nodeLoadExternalEntitiesNever])
    guard let root = doc.rootElement() else { throw Issue("XML 中没有数据。") }
    return root
}

// Read only the requested XML parts, without unpacking the workbook to disk.
private func unzip(_ file:URL,_ part:String? = nil) throws -> Data {
#if os(Windows)
    let result = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? FileManager.default.removeItem(at:result)}
    try windowsTool(["--zip-read",file.path,result.path,part ?? "-"])
    return try Data(contentsOf:result)
#else
    let job = Process(), output = Pipe()
    job.executableURL = URL(fileURLWithPath:"/usr/bin/unzip")
    job.arguments = part.map { ["-p",file.path,$0] } ?? ["-Z1",file.path]
    job.standardOutput = output
    job.standardInput = FileHandle.nullDevice
    job.standardError = FileHandle.nullDevice
    try job.run()
    let bytes = output.fileHandleForReading.readDataToEndOfFile()
    job.waitUntilExit()
    try require(job.terminationStatus == 0,"无法读取 Excel 工作簿\(part.map { "中的 "+$0 } ?? "")。请用未加密的 .xlsx 文件。")
    return bytes
#endif
}

struct ExcelBook {
    let url:URL
    let sheets:[(name:String,path:String)]
    let strings:[String]
    let percentages:Set<Int>
    let indents:[Int:Int]
    let excel1904:Bool

    init(_ url:URL) throws {
        self.url = url
        let parts = Set(String(decoding:try unzip(url),as:UTF8.self).split(whereSeparator:\.isNewline).map(String.init))
        let workbook = try rootElement(unzip(url,"xl/workbook.xml"))
        excel1904 = ["1","true"].contains(workbook.child("workbookPr")?.attr("date1904") ?? "")
        let rels = try rootElement(unzip(url,"xl/_rels/workbook.xml.rels"))
        var paths = [String:String]()
        for rel in rels.children("Relationship") where rel.attr("Type").hasSuffix("/worksheet") {
            let target = rel.attr("Target")
            let path = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/"+target
            if parts.contains(path) { paths[rel.attr("Id")] = path }
        }
        sheets = (workbook.child("sheets")?.children("sheet") ?? []).compactMap { item in
            guard let path = paths[item.attr("id")] else { return nil }
            return (item.attr("name"),path)
        }
        try require(!sheets.isEmpty,"没有找到可以读取的 Excel 工作表。")
        if parts.contains("xl/sharedStrings.xml") {
            strings = try rootElement(unzip(url,"xl/sharedStrings.xml")).children("si").map(\.richText)
        } else { strings = [] }
        var styles = Set<Int>(), spacing = [Int:Int]()
        if parts.contains("xl/styles.xml") {
            let formats = try rootElement(unzip(url,"xl/styles.xml"))
            var percentIDs = Set(["9","10"])
            for format in formats.child("numFmts")?.children("numFmt") ?? [] where format.attr("formatCode").contains("%") {
                percentIDs.insert(format.attr("numFmtId"))
            }
            for (i,style) in (formats.child("cellXfs")?.children("xf") ?? []).enumerated() {
                if percentIDs.contains(style.attr("numFmtId")) { styles.insert(i) }
                if let n = Int(style.child("alignment")?.attr("indent") ?? ""),n>0 { spacing[i] = n }
            }
        }
        percentages = styles; indents = spacing
    }

    func sheet(_ index:Int) throws -> ImportSheet {
        let root = try rootElement(unzip(url,sheets[index].path))
        var lines = [InputLine](), notes = [String]()
        let merged = Set((root.child("mergeCells")?.children("mergeCell") ?? []).compactMap { cell -> Int? in
            let range = cell.attr("ref").split(separator:":")
            guard range.count==2,range[0].prefix(while:\.isLetter) != range[1].prefix(while:\.isLetter) else { return nil }
            return Int(range[0].drop(while:\.isLetter))
        })
        let rows = root.child("sheetData")?.children("row") ?? []
        for (i,row) in rows.enumerated() {
            let number = Int(row.attr("r")) ?? i+1
            var cells = [String](), next = 0, spacing = [Int:Int](), numeric = Set<Int>(), errors = [Int:String]()
            for c in row.children("c") {
                let ref = c.attr("r")
                let letters = ref.uppercased().utf8.prefix { (65...90).contains($0) }
                try require(letters.count <= 3,"无效的单元格位置 \(ref)。")
                let col = letters.isEmpty ? next : letters.reduce(0) { $0*26+Int($1)-64 }-1
                next = col+1
                var value = c.value("v")
                if c.child("f") != nil && value.isEmpty {
                    errors[col] = "单元格 \(ref) 的公式没有缓存结果。请重新计算并保存。"
                }
                switch c.attr("t") {
                case "s":
                    guard let id = Int(value),strings.indices.contains(id) else { throw Issue("单元格 \(ref) 的文本索引无效。") }
                    value = strings[id]
                case "inlineStr": value = c.child("is")?.richText ?? ""
                case "e": errors[col] = "单元格 \(ref) 是公式错误 \(value)。请修正公式并重新计算。"
                case "n","":
                    if let v = Double(value), v.isFinite {
                        numeric.insert(col)
                        if percentages.contains(Int(c.attr("s")) ?? 0) { value = "\(v*100)%" }
                        else if let integer = Int(exactly:v) { value = String(integer) }
                    }
                default: break
                }
                if let indent = indents[Int(c.attr("s")) ?? 0] { spacing[col] = indent }
                if value.isEmpty && errors[col] == nil { continue }
                if cells.count <= col { cells.append(contentsOf:repeatElement("",count:col+1-cells.count)) }
                cells[col] = value
            }
            if !cells.isEmpty { lines.append(InputLine(number:number,cells:cells,level:Int(row.attr("outlineLevel")) ?? 0,indents:spacing,numeric:numeric,merged:merged.contains(number),errors:errors)) }
        }
        var sheet = ImportSheet(name:url.deletingPathExtension().lastPathComponent,lines:lines,keys:[],excel1904:excel1904,excel:true)
        if let row = lines.first(where:{ $0.number == 2 }),row.cells.count>19,row.cells[19].hasPrefix("AP213 "),
           let data = Data(base64Encoded:String(row.cells[19].dropFirst(6))),let h = lines.firstIndex(where:{ $0.number==4 }) {
            let fields = try JSONDecoder().decode(ProjectFields.self,from:data)
            var probe = Plan(name:"导入",start:.today)
            try probe.configureFields(fields,importing:true)
            sheet.projectFields = fields
            try sheet.detectHeader(4)
            sheet.header = h
            let standard = ["id","title","owner","duration","start","end","pred","progress","status","phase","note","earliest","fixedId","parentId","actual","remaining","asof","due","blocked","extension"]
            let original = ["序号","任务名称","责任人","工期（天）","开始日期","结束日期","前置任务","进度","状态","阶段","任务描述","最早开始日","固定ID","父任务ID","实际完工","剩余工期","统计日","目标日","受阻原因","排期选项"]
            sheet.keys = lines[h].cells.map { name in
                if let col = fields.columns.first(where:{ $0.name==name }) { return col.id }
                if let key = fields.names.first(where:{ $0.value==name })?.key { return key }
                return original.firstIndex(of:name).map { standard[$0] } ?? "-"
            }
            sheet.detectRange()
        } else { try sheet.detectHeader() }
        if let h = sheet.header, lines[h].number == 4,
           let info = lines.first(where:{ $0.number == 3 })?.cells,let summary = info.first,
           summary.contains(" 个工作日"),summary.contains(" 至 ") || summary.hasPrefix("日期待排") {
            if !summary.hasPrefix("日期待排") { sheet.start = try Day(String(summary.prefix(10))) }
            if let row = lines.first(where:{ $0.number == 2 }) {
                if row.cells.count>13,row.cells[11].hasPrefix("APlus Project 2.3 ") { sheet.start = try Day(row.cells[13]) }
                if let title = row.cells.first,!title.clean.isEmpty { sheet.name = title.clean }
                if row.cells.count>12,row.cells[12].hasPrefix("AP22 ") {
                    sheet.exportDigest = Data(base64Encoded:String(row.cells[12].dropFirst(5)))
                }
                if row.cells.count > 11,let tag = ["APlus Project 2.3 ","APlus Project 2.2 ","APlus Project 2.1 ","Planline 2 "].first(where:{ row.cells[11].hasPrefix($0) }) {
                    sheet.calendar = try JSONDecoder().decode(WorkCalendar.self,from:Data(row.cells[11].dropFirst(tag.count).utf8))
                    try sheet.calendar?.validate()
                    if info.count>11 && info[11]=="AP214 agile" { sheet.projectType = .agile }
                } else {
                    notes.append("旧版导出表没有开始限制，带前置的任务默认重新排期。")
                }
            }
        }
        sheet.warnings += notes
        return sheet
    }
}

// Microsoft Project Data Interchange. Relationships use UID, not the displayed
// row number. Summary tasks become phase paths, never extra days of work.
func projectXML(_ file:URL) throws -> ImportSheet {
    let root = try rootElement(Data(contentsOf:file))
    try require(root.localName == "Project","请选择 Microsoft Project 导出的 Project XML。")
    let minuteDay = Double(root.value("MinutesPerDay")) ?? 480
    try require(minuteDay.isFinite && minuteDay > 0 && minuteDay <= 1440,"Project 的每日工作分钟数无效。")
    let title = [root.value("Title"),root.value("Name"),file.deletingPathExtension().lastPathComponent].first { !$0.isEmpty }!
    var resource = [String:String](), owners = [String:[String]]()
    for person in root.child("Resources")?.children("Resource") ?? [] where !person.value("Name").isEmpty {
        resource[person.value("UID")] = person.value("Name")
    }
    for row in root.child("Assignments")?.children("Assignment") ?? [] {
        if let name = resource[row.value("ResourceUID")],owners[row.value("TaskUID")]?.contains(name) != true {
            owners[row.value("TaskUID"),default:[]].append(name)
        }
    }
    let keys = ["id","title","owner","phase","duration","start","end","earliest","pred","progress","note"]
    var warnings = [String](), summaries = [(level:Int,name:String)](), lines = [InputLine]()
    if root.child("Calendars") != nil {
        warnings.append("Project 工时与资源日历不会覆盖本机日历，日期按目标计划重新核算。")
    }
    let durationPattern = try NSRegularExpression(pattern:#"^P(?:(\d+(?:\.\d+)?)D)?(?:T(?:(\d+(?:\.\d+)?)H)?(?:(\d+(?:\.\d+)?)M)?(?:(\d+(?:\.\d+)?)S)?)?$"#)
    for (i,t) in (root.child("Tasks")?.children("Task") ?? []).enumerated() {
        let uid = t.value("UID"), name = t.value("Name"), level = Int(t.value("OutlineLevel")) ?? 1
        if uid == "0" || ["1","true"].contains(t.value("IsNull")) { continue }
        while let last = summaries.last, last.level >= level { summaries.removeLast() }
        let prior = t.children("PredecessorLink")
        if ["1","true"].contains(t.value("Summary")) {
            try require(prior.isEmpty,"摘要任务「\(name)」带有前置关系，请先在 Project 中将连接移至具体任务。")
            summaries.append((level,name))
            continue
        }
        var duration = ""
        if ["1","true"].contains(t.value("Milestone")) { duration = "0" }
        else if !t.value("Duration").isEmpty {
            let raw = t.value("Duration") as NSString
            guard let match = durationPattern.firstMatch(in:raw as String,range:NSRange(location:0,length:raw.length)),raw.length > 2 else {
                throw Issue("任务「\(name)」的工期 \(raw) 无法转换。")
            }
            let parts:[Double] = (1...4).map { idx in
                let range = match.range(at:idx)
                return range.location == NSNotFound ? 0 : (Double(raw.substring(with:range)) ?? 0)
            }
            let days = parts[0]+(parts[1]*60+parts[2]+parts[3]/60)/minuteDay
            try require(days <= 10000,"任务「\(name)」的工期超出范围。")
            duration = days == ceil(days) ? String(Int(days)):String(days)
        }
        var sourceLinks = [String]()
        let pred = try prior.map { rel -> String in
            try require(!["1","true"].contains(rel.value("CrossProject")),"「\(name)」有跨项目连接，请先合并项目。")
            let raw = rel.value("Type")
            let types = ["0":"FF","1":"FS","2":"SF","3":"SS","":"FS"]
            guard let type = types[raw], let id = Int(rel.value("PredecessorUID")) else {
                throw Issue("「\(name)」的前置类型或 UID 无效。")
            }
            let lagText = rel.value("LinkLag")
            guard let lag = Double(lagText.isEmpty ? "0" : lagText), lag.isFinite, abs(lag/(minuteDay*10)) <= 10000 else {
                throw Issue("「\(name)」的前置偏移无效。")
            }
            let format = rel.value("LagFormat")
            if lag != 0 && ["19","20","51","52"].contains(format) {
                throw Issue("「\(name)」使用了百分比偏移，请先在 Project 中改为工作日。")
            }
            if lag != 0 && ["4","6","8","10","12","36","38","40","42","44"].contains(format) {
                warnings.append("「\(name)」的连续时间偏移按工作日换算，请核对日期。")
            }
            let days = lag/(minuteDay*10)
            if days.rounded() != days {
                warnings.append("「\(name)」含不足整日的偏移，按不早于原约束向上取整为 \(Int(ceil(days))) 个工作日。")
            }
            let link = Link(id:id,type:Relation(rawValue:type)!,lag:Int(ceil(days))).description
            sourceLinks.append(days.rounded() == days ? link:"\(id)\(type)"+(days>0 ? "+":"")+String(days))
            return link
        }.joined(separator:", ")
        let constraint = t.value("ConstraintType")
        var earliest = ""
        if ["2","4"].contains(constraint) {
            earliest = t.value("ConstraintDate")
            if constraint == "2" { warnings.append("「\(name)」的固定开始日按最早开始日处理。") }
        } else if !["","0"].contains(constraint) {
            warnings.append("「\(name)」的特殊日期约束无法完全保留，请核对排期。")
        }
        if ["1","true"].contains(t.value("Manual")) {
            earliest = t.value("ManualStart").isEmpty ? t.value("Start") : t.value("ManualStart")
        }
        let phase = summaries.map(\.name).joined(separator:" / ")
        let owner = owners[uid]?.joined(separator:"、") ?? t.value("ResourceNames")
        let sourcePred = sourceLinks.joined(separator:", ")
        lines.append(InputLine(number:i+1,cells:[uid,name,owner,phase,duration,t.value("Start"),t.value("Finish"),
                                                earliest,pred,t.value("PercentComplete"),t.value("Notes")],
                               originalPred:sourcePred == pred ? nil:sourcePred))
    }
    let start = root.value("StartDate")
    let headings = InputLine(number:0,cells:keys.map { ImportSheet.labels[ImportSheet.fields.firstIndex(of:$0)!] })
    return ImportSheet(name:title,lines:[headings]+lines,header:0,keys:keys,
                       start:start.isEmpty ? nil : try Day(String(start.prefix(10))),warnings:warnings)
}
