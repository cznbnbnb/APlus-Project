import Foundation

func isJSONBoolean(_ value:NSNumber) -> Bool {
#if os(Windows)
    return String(cString:value.objCType) == "c"
#else
    return CFGetTypeID(value) == CFBooleanGetTypeID()
#endif
}

private let creationHelp = """
用一份 JSON 新建项目。省略文件名时从标准输入读取，省略 --output 时保存为本机草稿。
  aplus-project create [输入.json|-] [--output 新项目.aproj] [--summary] [--dry-run] [--open]
  aplus-project create --example | aplus-project create - --dry-run --summary

最简输入 {"name":"发布计划","tasks":[{"title":"测试","duration":2},{"title":"发布","pred":"测试","duration":0}]}
name 项目名，start 默认今天，可填 YYYY-MM-DD 或下周一。tasks 按显示顺序排列。
projectType 默认 waterfall（瀑布计划）。设为 agile 创建敏捷看板，未填起止日和前置的任务默认待排，可用 start 为 auto 启用排期。
每项含 title。可填 owner、phase、duration、start、end、progress、status、note、due、priority 等任务字段。
工期默认 1 个工作日，0 为里程碑。phase 用 / 分组，children 创建真正的子任务。
pred 可填固定编号 "1FS,2SS+1"、唯一任务名、名称数组或 {"任务名":"FF","短代号":"FS+2"}。
key 可为同名任务指定不同代号，不能与其他任务的名称冲突。FS 次工作日开始，SS 同日开始，FF 同日完成，SF 开始到完成。
calendar 和 layout 可直接使用 calendar、layout 命令对应的字段。--nonwork task|project|next 处理指定的休息日。
甘特图默认标注名称和工期。可用 "layout":{"captions":["title","duration","owner"]} 选择标注。
--dry-run 只排期，不保存或打开。--summary 省略逐行信息。--open 保存成功后请求 APlus Project 打开。
已存在的文件不会被覆盖。成功时读取 saved、draft 和 file，失败时读取标准错误中的 JSON。
"""

private let creationExample = """
{
  "name": "样机试产",
  "start": "下周一",
  "calendar": {"preset": "CN", "weekend": [0, 6]},
  "layout": {"view": "gantt", "density": "compact", "critical": true},
  "tasks": [
    {"title": "需求确认", "phase": "准备", "owner": "产品", "duration": 1},
    {"title": "硬件打样", "phase": "研发", "owner": "硬件", "duration": 4, "pred": "需求确认"},
    {"title": "固件开发", "phase": "研发", "owner": "固件", "duration": 3, "pred": {"硬件打样": "SS"}},
    {"title": "整机联调", "phase": "验证", "owner": "测试", "duration": 2, "pred": ["硬件打样", "固件开发"]},
    {"title": "验收通过", "phase": "验证", "duration": 0, "pred": {"整机联调": "FF"}}
  ]
}
"""

// Convert the incoming JSON once. All project and schedule rules stay in Plan.change and Schedule.
private func creationFields(_ input:[String:Any],at path:String) throws -> Fields {
    var fields = Fields()
    for (key,value) in input {
        if let text = value as? String { fields[key] = text }
        else if let n = value as? NSNumber {
            if isJSONBoolean(n) {
                try require(["continuous","critical","links","baseline","reset"].contains(key),"\(path).\(key) 不接受布尔值。")
            }
            fields[key] = n.stringValue
        } else if ["columns","captions","holidays","workdays","extra-days"].contains(key),let values = value as? [String] {
            fields[key] = values.joined(separator:",")
        } else if key == "weekend",let days = value as? [Int] {
            fields[key] = days.map(String.init).joined(separator:",")
        } else if key == "widths",let widths = value as? [String:Int] {
            fields[key] = widths.map { "\($0.key)=\($0.value)" }.joined(separator:",")
        } else { throw Issue("\(path).\(key) 的值无效。可选字段没有值时请省略。") }
    }
    return fields
}

func createCommand(_ args:[String]) throws {
    if args == ["--help"] || args == ["-h"] { print(creationHelp); return }
    if args == ["--example"] { print(creationExample); return }
    let source = args.first.flatMap { $0.hasPrefix("--") ? nil:$0 }
    let options = try arguments(Array(args.dropFirst(source == nil ? 0:1)),flags:["open"])
    try checkKeys(options,["output","draft","dry-run","summary","nonwork","open"])
    let output = options["output"].map(fileURL)
    let dry = options["dry-run"] != nil, summary = options["summary"] != nil
    if let output {
        try require(options["draft"] == nil,"保存为草稿请省略 --output。")
        try require(output.pathExtension.lowercased()=="aproj","新项目的扩展名请用 .aproj。")
        try require(!FileManager.default.fileExists(atPath:output.path),"目标已存在，请换一个新路径。修改现有计划可使用 batch。")
        try require(FileManager.default.isWritableFile(atPath:output.deletingLastPathComponent().path),"请先准备好可写的目标文件夹。")
    }
    let data:Data
    if let source,source != "-" { data = try Data(contentsOf:fileURL(source)) }
    else {
#if os(Windows)
        try require(_isatty(STDIN_FILENO) == 0,"请传入计划 JSON 文件或通过管道输入。可用 create --example 查看示例。")
#else
        try require(isatty(STDIN_FILENO) == 0,"请传入计划 JSON 文件或通过管道输入。可用 create --example 查看示例。")
#endif
        data = FileHandle.standardInput.readDataToEndOfFile()
    }
    let object:Any
    do { object = try JSONSerialization.jsonObject(with:data,options:.fragmentsAllowed) }
    catch {
        let detail = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String
        throw Issue("计划 JSON 无效。"+(detail ?? error.localizedDescription))
    }
    guard let input = object as? [String:Any],
          let name = input["name"] as? String,let tasks = input["tasks"] as? [[String:Any]],!tasks.isEmpty else {
        throw Issue("新建需要 name 和非空 tasks 数组。示例见 aplus-project create --example。")
    }
    let allowed = ["name","start","tasks","calendar","layout","projectType"]
    if let wrong = input.keys.first(where:{ !allowed.contains($0) }) {
        throw Issue("未知项目字段 \(wrong)。可用字段 "+allowed.joined(separator:", ")+"。")
    }
    var plan = try Plan.blank(ProjectKind.requested(input["projectType"]),name:name.clean)
    for key in ["calendar","layout"] {
        guard let value = input[key] else { continue }
        guard let config = value as? [String:Any] else { throw Issue("\(key) 需要一个 JSON 对象。") }
        try plan.change(key,fields:creationFields(config,at:key))
    }
    if let start = input["start"] {
        guard let text = start as? String else { throw Issue("start 请填写日期，例如 2026-12-14。") }
        plan.start = try plan.calendar.resolveDate(text,from:plan.start)
    }

    // Allocate IDs in display order first, so dependencies can point to a later row.
    var rows = [(fields:Fields,pred:Any?)]()
    var titles = [String:[Int]](), keys = [String:Int]()
    func append(_ list:[[String:Any]],parent:Int? = nil) throws {
        for var item in list {
            let id = rows.count+1
            guard let title = (item["title"] as? String)?.clean,!title.isEmpty else { throw Issue("第 \(id) 行缺少任务名称 title。") }
            titles[title,default:[]].append(id)
            if let value = item.removeValue(forKey:"key") {
                guard let key = (value as? String)?.clean,!key.isEmpty,keys[key] == nil else {
                    throw Issue("第 \(id) 行的 key 必须是不重复的非空文字。")
                }
                keys[key] = id
            }
            let children = item.removeValue(forKey:"children")
            let pred = item.removeValue(forKey:"pred")
            let path = "第 \(id) 行「\(title)」"
            try require(item["parent"] == nil && item["before"] == nil && item["after"] == nil,"\(path) 请用 children 表示子任务，按数组顺序排列。")
            var fields = try creationFields(item,at:path)
            if let parent { fields["parent"] = String(parent) }
            rows.append((fields,pred))
            if let children {
                guard let nested = children as? [[String:Any]] else { throw Issue("\(path) 的 children 应为任务数组。") }
                try append(nested,parent:id)
            }
        }
    }
    try append(tasks)
    for (key,id) in keys {
        if let other = titles[key]?.first(where:{ $0 != id }) {
            throw Issue("第 \(id) 行的 key「\(key)」与第 \(other) 行的任务名称冲突，请换一个代号。")
        }
    }
    var calculated = [Int:Fields]()
    var edits = try rows.enumerated().map { index,row -> PlanEdit in
        var fields = row.fields
        let path = "第 \(index+1) 行「\(fields["title"]!)」"
        func resolve(_ raw:String) throws -> Int {
            let reference = raw.clean
            if let id = keys[reference] { return id }
            guard let matches = titles[reference] else { throw Issue("\(path) 找不到前置任务「\(reference)」。") }
            try require(matches.count==1,"\(path) 的前置「\(reference)」有重名，请指定唯一 key。")
            return matches[0]
        }
        if let pred = row.pred {
            if let text = pred as? String {
                let ref = text.clean
                if ref.isEmpty || (ref.first?.isNumber == true && keys[ref] == nil && titles[ref] == nil) {
                    fields["pred"] = ref
                } else { fields["pred"] = String(try resolve(ref)) }
            } else if let number = pred as? NSNumber,!isJSONBoolean(number) {
                fields["pred"] = number.stringValue
            } else if let names = pred as? [String] {
                fields["pred"] = try names.map { String(try resolve($0)) }.joined(separator:",")
            } else if let map = pred as? [String:String] {
                let links = try map.map { ref,relation -> (Int,String) in
                    let id = try resolve(ref)
                    let suffix = relation.clean.uppercased()
                    try require(Relation(rawValue:String(suffix.prefix(2))) != nil && suffix.parts.count==1,
                                "\(path) 的连接「\(relation)」无效。示例 FS、SS+1、FF-2、SF。")
                    return (id,"\(id)\(suffix)")
                }
                fields["pred"] = links.sorted { $0.0<$1.0 }.map(\.1).joined(separator:",")
            } else { throw Issue("\(path) 的 pred 可填前置名称、名称数组、连接对象或固定 ID 表达式。") }
        }
        // A fixed finish or buffer needs the final dates of all predecessors, even on later rows.
        if fields["end"] != nil || fields["buffer"] != nil || fields["adjust-link"] != nil {
            if fields["end"] != nil {
                if plan.agile && fields["start"] == nil { fields["start"] = "auto" }
                try require(fields["duration"] == nil && !["pending","待排"].contains(fields["start"]?.clean ?? ""),
                            "\(path) 结束日期与工期或待排请只指定一个。")
            }
            var later = Fields()
            for key in ["end","end-mode","buffer","adjust-link"] { later[key] = fields.removeValue(forKey:key) }
            later["nonwork"] = fields["nonwork"]
            calculated[index+1] = later
        }
        return PlanEdit(op:"add",fields:fields)
    }
    if !calculated.isEmpty {
        let initial = try Schedule(plan.applying(edits,nonwork:options["nonwork"]).plan)
        if let id = calculated.keys.sorted().first(where:initial.pending.contains) {
            throw Issue("第 \(id) 行依赖待排任务，请先安排日期。")
        }
        for id in initial.order {
            if let fields = calculated[id] { edits.append(PlanEdit(op:"update",id:id,fields:fields)) }
        }
    }
    plan = try plan.applyingCLI(edits,policy:options["nonwork"]).plan
    let s = try Schedule(plan)
    let file = output ?? Library.draftFile()
    let critical = plan.tasks.filter { !s.isPhase($0.id) && s.slack[$0.id]==0 && !s.pending.contains($0.id) }
    let milestones = plan.tasks.filter { !s.isPhase($0.id) && $0.duration==0 }
    let limit = summary ? summaryLimit:Int.max
    var result:[String:Any] = [
        "ok":true,"saved":!dry,"draft":Library.isDraft(file),"name":plan.name,"count":plan.tasks.count,
        "projectType":(plan.projectType ?? .waterfall).rawValue,
        "defaultStart":plan.start.description,"start":s.projectStart.description,"end":s.end.description,
        "workdays":s.workCount,"pendingCount":s.pending.count,"criticalCount":critical.count,
        "criticalIDs":critical.prefix(limit).map(\.id),"milestoneCount":milestones.count
    ]
    result["file"] = dry && output == nil ? NSNull() as Any:file.path
    if s.allPending { result["start"] = NSNull(); result["end"] = NSNull() }
    result["milestones"] = milestones.prefix(limit).map { t -> [String:Any] in
        ["id":t.id,"title":t.title,"date":s.pending.contains(t.id) ? NSNull() as Any:s.dates[t.id]!.end.description]
    }
    if !keys.isEmpty { result["keyIDs"] = Dictionary(uniqueKeysWithValues:keys.sorted { $0.value<$1.value }.prefix(limit).map { ($0.key,$0.value) }) }
    if max(keys.count,critical.count,milestones.count)>limit { result["truncated"] = true }
    if !summary {
        result["tasks"] = plan.tasks.map { taskJSON($0,s,plan:plan) }
        result["calendar"] = try JSONSerialization.jsonObject(with:encoder.encode(plan.calendar))
        try plan.reportLayout(in:&result)
    }
    if !dry {
        let bytes = try Library().save(plan,end:s.end,to:file,source:"CLI · create",summary:"新建项目 · \(plan.tasks.count) 项任务")
        result["revision"] = bytes.projectRevision
        if options["open"] != nil { requestProjectWindow(file,result:&result) }
    }
    printJSON(result)
}

func requestProjectWindow(_ file:URL,result:inout SheetJSON) {
#if os(Windows)
    do {try windowsTool([file.path],wait:false); result["openRequested"] = true}
    catch {result["openRequested"] = false; result["openError"] = error.localizedDescription}
#else
    let open = Process()
    open.executableURL = URL(fileURLWithPath:"/usr/bin/open")
    open.arguments = ["-a",Bundle.main.bundlePath,file.path]
    let errors = Pipe()
    open.standardError = errors
    do {
        try open.run()
        let message = String(decoding:errors.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self).clean
        open.waitUntilExit()
        result["openRequested"] = open.terminationStatus==0
        if open.terminationStatus != 0 { result["openError"] = message }
    } catch {
        result["openRequested"] = false
        result["openError"] = error.localizedDescription
    }
#endif
}

func copyOrOpenProject(_ action:String,file:URL,args:[String]) throws {
    let f = try arguments(args,flags:["open"])
    try checkKeys(f,action=="open" ? ["dry-run","if-match"]:["output","name","open","dry-run","if-match"])
    let dry = f["dry-run"] != nil
    let data = try Data(contentsOf:file)
    if let expected = f["if-match"],data.projectRevision != expected { throw Issue.staleProject }
    var plan = try readPlan(data)
    let out:URL
    if action=="copy" {
        out = f["output"].map(fileURL) ?? Library.draftFile()
        try require(out.pathExtension.lowercased()=="aproj" && !FileManager.default.fileExists(atPath:out.path),
                    "请选择尚不存在的 .aproj 路径，原文件和同名文件不会被替换。")
        plan.name = f["name"]?.clean ?? String(plan.name.prefix(194))+" 副本"
        try require(!plan.name.isEmpty && plan.name.count<=200,"请输入 1 至 200 字的项目名称。")
    } else { out = file }
    let end = try Schedule(plan).end
    var result:SheetJSON = ["ok":true,"name":plan.name,"count":plan.tasks.count,"dryRun":dry,"saved":!dry && action=="copy",
                            "draft":Library.isDraft(out),"openRequested":false,"sourceRevision":data.projectRevision]
    result["file"] = dry && action=="copy" && f["output"]==nil ? NSNull() as Any:out.path
    if !dry {
        if action=="copy" {
            let library = try Library()
            try require(try library.revisions(out).isEmpty,"该路径已有项目历史，请另选新路径。")
            let bytes = try library.save(plan,end:end,to:out,source:"CLI · copy",summary:"复制项目")
            result["revision"] = bytes.projectRevision
        }
        if action=="open" || f["open"] != nil { requestProjectWindow(out,result:&result) }
        if action=="open",let message = result["openError"] as? String { throw Issue("无法打开项目 · "+message) }
    }
    printJSON(result)
}
