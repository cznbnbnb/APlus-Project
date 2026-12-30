import Foundation
#if os(macOS)
import CryptoKit
#endif

// A small, offline XLSX writer. User text is stored as inline strings, never as formulas.
private func xml(_ value:String) -> String {
    var s = String(value.unicodeScalars.filter { scalar in
        let n = scalar.value
        return n == 9 || n == 10 || n == 13 || (n >= 32 && n != 65534 && n != 65535)
    })
    s = s.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
    return s.replacingOccurrences(of:"\"",with:"&quot;")
}
func workbook(_ plan:Plan,_ s:Schedule,external:Bool = false,source:Data? = nil) throws -> Data {
    let header = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#
    let ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    let rels = "http://schemas.openxmlformats.org/package/2006/relationships"
    let type = "application/vnd.openxmlformats-officedocument.spreadsheetml"
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("APlus Project-"+UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    for part in ["_rels","xl/_rels","xl/worksheets","xl/theme"] {
        try FileManager.default.createDirectory(at:dir.appendingPathComponent(part),withIntermediateDirectories:true)
    }
    func part(_ path:String,_ body:String) throws {
        try (header+body).write(to:dir.appendingPathComponent(path),atomically:false,encoding:.utf8)
    }
    try part("[Content_Types].xml","""
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
    <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
    <Default Extension="xml" ContentType="application/xml"/>
    <Override PartName="/xl/workbook.xml" ContentType="\(type).sheet.main+xml"/>
    <Override PartName="/xl/worksheets/sheet1.xml" ContentType="\(type).worksheet+xml"/>
    <Override PartName="/xl/styles.xml" ContentType="\(type).styles+xml"/>
    <Override PartName="/xl/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>
    </Types>
    """)
    try part("_rels/.rels","""
    <Relationships xmlns="\(rels)"><Relationship Id="rId1" Type="\(rel)/officeDocument" Target="xl/workbook.xml"/></Relationships>
    """)
    try part("xl/_rels/workbook.xml.rels","""
    <Relationships xmlns="\(rels)">
    <Relationship Id="rId1" Type="\(rel)/worksheet" Target="worksheets/sheet1.xml"/>
    <Relationship Id="rId2" Type="\(rel)/styles" Target="styles.xml"/>
    <Relationship Id="rId3" Type="\(rel)/theme" Target="theme/theme1.xml"/></Relationships>
    """)
    let palette = zip(["dk1","lt1","dk2","lt2","accent1","accent2","accent3","accent4","accent5","accent6","hlink","folHlink"],
                      ["1B293D","FFFFFF","344B69","F2F5FA","315FE4","15A28A","EB9425","749BF9","56667E","ED5B51","2351CE","614292"])
    let colors = palette.map { "<a:\($0)><a:srgbClr val=\"\($1)\"/></a:\($0)>" }.joined()
    let faces = #"<a:latin typeface="PingFang SC"/><a:ea typeface="PingFang SC"/><a:cs typeface=""/>"#
    let solid = #"<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>"#
    let strokes = [6350,12700,19050].map { "<a:ln w=\"\($0)\">\(solid)</a:ln>" }.joined()
    let effects = String(repeating:"<a:effectStyle><a:effectLst/></a:effectStyle>",count:3)
    try part("xl/theme/theme1.xml","""
    <a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="APlus Project"><a:themeElements>
    <a:clrScheme name="APlus Project">\(colors)</a:clrScheme>
    <a:fontScheme name="APlus Project"><a:majorFont>\(faces)</a:majorFont><a:minorFont>\(faces)</a:minorFont></a:fontScheme>
    <a:fmtScheme name="APlus Project"><a:fillStyleLst>\(solid)\(solid)\(solid)</a:fillStyleLst>
    <a:lnStyleLst>\(strokes)</a:lnStyleLst><a:effectStyleLst>\(effects)</a:effectStyleLst>
    <a:bgFillStyleLst>\(solid)\(solid)\(solid)</a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>
    """)
    let endRow = plan.tasks.count + 4
    let execution = plan.version>=3
    let advanced = plan.version>=4 && !external
    // Earlier file versions can carry a priority without enabling any extra
    // scheduling columns. Keep their visible workbook layout unchanged.
    let options = !external && (advanced || !s.childPhases.isEmpty || plan.tasks.contains { $0.priority != nil })
    let optionsColumn = advanced ? 20:execution ? 18:15
    func letter(_ index:Int)->String {
        var n = index+1, result = ""
        while n>0 { n -= 1; result = String(UnicodeScalar(65+n%26)!)+result; n /= 26 }
        return result
    }
    let extras = external ? []:plan.fields?.columns ?? []
    let lastColumn = extras.isEmpty ? (options ? letter(optionsColumn-1):(execution ? "Q":"N")):letter(19+extras.count)
    let printed = extras.isEmpty ? (advanced ? "S":(execution ? "Q":"K")):lastColumn
    try part("xl/workbook.xml","""
    <workbook xmlns="\(ns)" xmlns:r="\(rel)"><sheets><sheet name="项目计划" sheetId="1" r:id="rId1"/></sheets>
    <definedNames><definedName name="_xlnm.Print_Area" localSheetId="0">'项目计划'!$A$1:$\(printed)$\(endRow)</definedName><definedName name="_xlnm.Print_Titles" localSheetId="0">'项目计划'!$1:$4</definedName></definedNames>
    <calcPr calcMode="autoNoTable" iterate="1" iterateCount="100" iterateDelta="0.001"/></workbook>
    """)
    let fonts = [(10,"243651",false),(14,"162C4F",true),(10,"31496B",true),(10,"08745F",true),
                 (10,"2351CE",true),(10,"56667E",false),(10,"9B5709",true)].map { size,color,bold in
        "<font>\(bold ? "<b/>" : "")<sz val=\"\(size)\"/><color rgb=\"FF\(color)\"/><name val=\"PingFang SC\"/></font>"
    }.joined()
    let fills = ["E1EBFD","DFF5EF","E8F0FF","F4F6FA","FFF3DF"].map {
        "<fill><patternFill patternType=\"solid\"><fgColor rgb=\"FF\($0)\"/><bgColor indexed=\"64\"/></patternFill></fill>"
    }.joined()
    func xf(_ font:Int,_ fill:Int,_ number:Int = 0,_ alignment:String = "left",wrap:Bool = false,border:Int = 1,indent:Int = 0) -> String {
        "<xf numFmtId=\"\(number)\" fontId=\"\(font)\" fillId=\"\(fill)\" borderId=\"\(border)\" xfId=\"0\" applyFont=\"1\" applyAlignment=\"1\" applyFill=\"1\" applyBorder=\"1\" applyNumberFormat=\"1\"><alignment vertical=\"center\" horizontal=\"\(alignment)\" wrapText=\"\(wrap ? 1 : 0)\" indent=\"\(indent)\"/></xf>"
    }
    var formats = [xf(0,0,border:0),xf(1,0,border:2),xf(2,2,0,"center",border:2),
                   xf(0,0,164,"center"),xf(5,0,9,"center"),xf(0,0,0,"center"),
                   xf(3,3,0,"center"),xf(4,4,0,"center"),xf(0,0,wrap:true),xf(5,5,0,"center"),
                   xf(6,6,wrap:true),xf(5,0,wrap:true),xf(5,0,border:0),xf(3,0,9,"center"),
                   xf(4,0,9,"center"),xf(0,0,0,"center",wrap:true)]
    // Excel uses seven outline levels. The hidden IDs retain the full tree at any depth.
    let titleStyle = formats.count
    for level in 0...7 {
        formats += [xf(0,0,wrap:true,indent:level),xf(2,0,wrap:true,indent:level),xf(6,6,wrap:true,indent:level)]
    }
    try part("xl/styles.xml","""
    <styleSheet xmlns="\(ns)">
    <numFmts count="1"><numFmt numFmtId="164" formatCode="yyyy-mm-dd"/></numFmts>
    <fonts count="7">\(fonts)</fonts>
    <fills count="7"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>\(fills)</fills>
    <borders count="3"><border><left/><right/><top/><bottom/><diagonal/></border>
    <border><left/><right/><top/><bottom style="thin"><color rgb="FFE8EDF4"/></bottom><diagonal/></border>
    <border><left/><right/><top/><bottom style="thin"><color rgb="FFACC2E7"/></bottom><diagonal/></border></borders>
    <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
    <cellXfs count="\(formats.count)">\(formats.joined())</cellXfs>
    <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
    </styleSheet>
    """)
    func text(_ ref:String,_ value:String,_ style:Int = 0) -> String {
        "<c r=\"\(ref)\" t=\"inlineStr\" s=\"\(style)\"><is><t xml:space=\"preserve\">\(xml(value))</t></is></c>"
    }
    func num(_ ref:String,_ value:Any,_ style:Int = 5) -> String {
        "<c r=\"\(ref)\" s=\"\(style)\"><v>\(value)</v></c>"
    }
    let widths = [9,32,13,14,16,16,24,11,13,20,45]
    let cols = widths.enumerated().map { i,w in "<col"+(external && (i == 2 || i == 10) ? " hidden=\"1\"":"")+" min=\"\(i+1)\" max=\"\(i+1)\" width=\"\(w)\" customWidth=\"1\"/>" }.joined()
    var heads = ["序号","任务名称","责任人","工期（天）","开始日期","结束日期","前置任务","进度","状态","阶段","任务描述","最早开始日","固定ID","父任务ID"]
    if external { heads[2] = ""; heads[10] = "" }
    if execution { heads += ["实际完工","剩余工期","统计日"] }
    if advanced { heads += ["目标日","受阻原因"] }
    if options { heads.append("排期选项") }
    var definition = ""
    if let schema = plan.fields,!external {
        let keys = ["id","title","owner","duration","start","end","pred","progress","status","phase","note","earliest","fixedId","parentId","actual","remaining","asof","due","blocked","extension"]
        for i in heads.indices { heads[i] = schema.names[keys[i]] ?? heads[i] }
        heads += extras.map(\.name)
        let data = try JSONEncoder().encode(schema).base64EncodedString()
        try require(data.count<32750,"字段配置超过 Excel 隐藏单元格限制。")
        definition = text("T2","AP213 "+data)
    }
    let row = heads.enumerated().map { text(letter($0.offset)+"4",$0.element,2) }.joined()
    let fingerprint = external ? "" : "AP22 "+Data(SHA256.hash(data:try source ?? plan.fileData())).base64EncodedString()
    var extraCols = execution ? #"<col min="15" max="17" width="16" customWidth="1"/>"#:""
    if advanced { extraCols += #"<col min="18" max="19" width="18" customWidth="1"/>"# }
    if options { extraCols += #"<col min="\#(optionsColumn)" max="\#(optionsColumn)" hidden="1" width="12" customWidth="1"/>"# }
    let metadata = "APlus Project 2.3 "+String(decoding:try JSONEncoder().encode(plan.calendar),as:UTF8.self)
    try require(metadata.utf16.count <= 32767,"日历例外过多，无法写入 Excel 的隐藏日历信息。")
    let completed = plan.tasks.filter { $0.progress == 100 && !s.isPhase($0.id) }.count
    let range = "\(s.timeRange)       \(s.workCount) 个工作日       共 \(plan.tasks.count-s.childPhases.count) 项任务，已完成 \(completed) 项"
    let kind = !external && plan.agile ? text("L3","AP214 agile") : ""
    var sheet = """
    <worksheet xmlns="\(ns)"><sheetPr><outlinePr summaryBelow="0"/><pageSetUpPr fitToPage="1"/></sheetPr><dimension ref="A1:\(lastColumn)\(endRow)"/>
    <sheetViews><sheetView workbookViewId="0" showGridLines="0"><pane xSplit="2" ySplit="4" topLeftCell="C5" activePane="bottomRight" state="frozen"/></sheetView></sheetViews>
    <sheetFormatPr defaultRowHeight="16" outlineLevelRow="\(min(7,s.outline.depth.max() ?? 0))"/><cols>\(cols)<col min="12" max="14" width="16" hidden="1" customWidth="1"/>\(extraCols)</cols><sheetData>
    <row r="1" ht="6" customHeight="1"/><row r="2" ht="27" customHeight="1">\(text("A2",plan.name,1))\(text("L2",metadata))\(text("M2",fingerprint))\(text("N2",plan.start.description))\(definition)</row>
    <row r="3" ht="21" customHeight="1">\(text("A3",range,12))\(kind)</row>
    <row r="4" ht="23" customHeight="1">\(row)</row>
    """
    for (i,task) in plan.tasks.enumerated() {
        // The row has a single role. Only the ordinary workbook carries the
        // original task, in the same hidden column as calendar exceptions.
        let phase = s.childPhases[task.id]
        let t = phase.map { Task(id:task.id,title:task.title,phase:task.phase,duration:$0.duration ?? 0,
                                progress:$0.progress,parentId:task.parentId) } ?? task
        let r = i+5, span = phase?.span ?? s.dates[t.id]!
        let status = t.progress == 100 ? 6 : (t.progress > 0 ? 7 : 9)
        let level = min(7,s.outline.depth[i]), pred = s.outline.predecessors(t)
        let style = titleStyle + 3*level + (phase != nil ? 1 : (t.duration == 0 ? 2 : 0))
        var cells = [num("A\(r)",i+1),text("B\(r)",t.title,style),text("C\(r)",t.owner,15),num("D\(r)",t.duration),
                     num("E\(r)",span.start.n+25569,3),num("F\(r)",span.end.n+25569,3),text("G\(r)",pred,15),
                     num("H\(r)",Double(t.progress)/100,t.progress == 100 ? 13 : (t.progress > 0 ? 14 : 4)),
                     text("I\(r)",external ? t.status:plan.statusText(t),status),text("J\(r)",t.phase,11),text("K\(r)",t.note,11),
                     text("L\(r)",t.start?.description ?? "自动"),text("M\(r)",String(t.id)),
                     text("N\(r)",t.parentId.map(String.init) ?? "")]
        if let phase {
            cells[8] = text("I\(r)","阶段",11)
            cells[11] = text("L\(r)","")
            if phase.span == nil {
                cells[3] = text("D\(r)",""); cells[4] = text("E\(r)","待排"); cells[5] = text("F\(r)","")
            }
        } else if let reason = s.pendingLabel(t.id) {
            cells[4] = text("E\(r)",reason); cells[5] = text("F\(r)","")
        }
        if t.unknownProgress { cells[7] = text("H\(r)","待估") }
        if execution {
            cells += [t.actual.map { num("O\(r)",$0.n+25569,3) } ?? text("O\(r)",""),
                      t.remaining.map { num("P\(r)",$0) } ?? text("P\(r)",""),
                      t.asOf.map { num("Q\(r)",$0.n+25569,3) } ?? text("Q\(r)","")]
        }
        if advanced { cells += [text("R\(r)",t.due?.description ?? ""),text("S\(r)",t.blocked ?? "")] }
        if options { cells.append(text(letter(optionsColumn-1)+String(r),try task.workbookOptions(phase:phase != nil))) }
        for (j,col) in extras.enumerated() {
            cells.append(text(letter(20+j)+String(r),col.display(t.values?[col.id] ?? []),11))
        }
        // Estimate wrapped CJK lines without starting a GUI session for CLI exports.
        var lines = 1
        for (value,column) in [(t.title,1),(t.owner,2),(pred,6),(t.phase,9),(t.note,10)] {
            let width = widths[column] - 3 - (column == 1 ? 3*level : 0)
            var count = 1, used = 0
            for ch in value {
                if ch.isNewline { count += 1; used = 0; continue }
                let size = ch.isASCII ? 1 : 2
                if used + size > width { count += 1; used = 0 }
                used += size
            }
            lines = max(lines,count)
        }
        sheet += "<row r=\"\(r)\" outlineLevel=\"\(level)\" ht=\"\(min(408,lines*16))\" customHeight=\"1\">" + cells.joined() + "</row>"
    }
    sheet += """
    </sheetData><autoFilter ref="A4:\(lastColumn)\(endRow)"/><mergeCells count="2"><mergeCell ref="A2:K2"/><mergeCell ref="A3:K3"/></mergeCells>
    <pageMargins left="0.25" right="0.25" top="0.25" bottom="0.25" header="0.1" footer="0.1"/>
    <pageSetup paperSize="9" orientation="landscape" fitToWidth="1" fitToHeight="0"/>
    <headerFooter><oddFooter>&amp;LAPlus Project&amp;R&amp;P / &amp;N</oddFooter></headerFooter></worksheet>
    """
    try part("xl/worksheets/sheet1.xml",sheet)
    let archive = dir.appendingPathComponent("plan.xlsx")
#if os(Windows)
    try windowsTool(["--zip-write",dir.path,archive.path])
#else
    let job = Process()
    job.executableURL = URL(fileURLWithPath:"/usr/bin/zip")
    job.currentDirectoryURL = dir
    job.arguments = ["-q","-X","-r",archive.path,"[Content_Types].xml","_rels","xl"]
    job.standardOutput = FileHandle.nullDevice
    try job.run()
    job.waitUntilExit()
    try require(job.terminationStatus == 0, "打包 Excel 文件失败。")
#endif
    return try Data(contentsOf:archive)
}

struct WorkbookOptions:Codable {
    var priority:String?
    var continuous:Bool?
    var extraDays:[Day]?
    var unscheduled:Bool?
    var legacyStart:Day?
    var fixed:Span?
    var source:SourceTask?
    var buffers:[Day?]
    var phaseTask:Task?
}
extension Task {
    func workbookOptions(phase:Bool) throws -> String {
        let options = phase ? WorkbookOptions(buffers:[],phaseTask:self) :
            WorkbookOptions(priority:priority,continuous:continuous,extraDays:extraDays,unscheduled:unscheduled,legacyStart:legacyStart,
                            fixed:fixed,source:source,buffers:links.map(\.bufferUntil))
        let text = String(decoding:try JSONEncoder().encode(options),as:UTF8.self)
        try require(text.utf16.count<=32767,"#\(id) 原始排期信息超过 Excel 单元格容量。")
        return text
    }
    mutating func readOptions(_ values:WorkbookOptions,fixedID:Int?,importedID:(Int)->Int?) throws {
        if var original = values.phaseTask {
            try require(original.id == fixedID,"阶段的固定 ID 已改变，请核对原始工作簿。")
            original.id = id
            original.parentId = parentId
            original.title = title
            original.phase = phase
            for i in original.links.indices {
                let prior = original.links[i].id
                guard let mapped = importedID(prior) else { throw Issue("阶段原任务的前置 #\(prior) 缺失，请核对原始工作簿。") }
                original.links[i].id = mapped
            }
            self = original
            return
        }
        priority = values.priority
        continuous = values.continuous; extraDays = values.extraDays; unscheduled = values.unscheduled
        legacyStart = values.legacyStart; fixed = values.fixed; source = values.source
        if values.buffers.contains(where:{ $0 != nil }) {
            try require(links.count==values.buffers.count,"前置数量已变化，请重新设置缓冲。")
            for i in links.indices { links[i].bufferUntil = values.buffers[i] }
        }
    }
}
