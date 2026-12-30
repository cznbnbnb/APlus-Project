import Foundation

// Local templates are shared by the app and its CLI, never embedded in a
// project. Read older desktop formats until the user first edits that library.
enum LocalPresets:String {
    case task, layout
    var file:URL { Library.root.appendingPathComponent(rawValue+"-templates.json") }
    func load() throws -> [String:Data] {
        if FileManager.default.fileExists(atPath:file.path) {
            return try JSONDecoder().decode([String:Data].self,from:Data(contentsOf:file))
        }
#if os(macOS)
        let defaults = ProcessInfo.processInfo.environment["APLUS_PROJECT_HOME"] == nil ?
            UserDefaults(suiteName:"local.aplus.project"):UserDefaults(suiteName:"local.aplus.project.test.\(ProcessInfo.processInfo.processIdentifier)")
        return defaults?.dictionary(forKey:self == .task ? "taskTemplates":"namedLayouts") as? [String:Data] ?? [:]
#else
        let folder = Library.root.appendingPathComponent("Windows")
        var records = [String:Data]()
        func add(_ name:String,_ value:Data) {
            var title = name, index = 2
            while records[title] != nil { title = "\(name) (\(index))"; index += 1 }
            records[title] = value
        }
        switch self {
        case .task:
            let path = folder.appendingPathComponent("templates")
            if FileManager.default.fileExists(atPath:path.path) {
                for url in try FileManager.default.contentsOfDirectory(at:path,includingPropertiesForKeys:nil).sorted(by:{$0.path<$1.path}) where url.pathExtension=="json" {
                    let data = try Data(contentsOf:url)
                    add(try JSONDecoder().decode(TaskPackage.self,from:data).name,data)
                }
            }
        case .layout:
            let prefs = folder.appendingPathComponent("preferences.json")
            if FileManager.default.fileExists(atPath:prefs.path),
               let previous = try JSONSerialization.jsonObject(with:Data(contentsOf:prefs)) as? SheetJSON {
                for view in [PlanLayout.View.gantt,.table] {
                    guard let items = previous["layouts-"+view.rawValue] as? [String:SheetJSON] else { continue }
                    for (name,entry) in items {
                        if let style = entry["layout"] as? SheetJSON {
                            add(name,try JSONSerialization.data(withJSONObject:style))
                        } else if let columns = entry["columns"] as? [String] {
                            var style = PlanLayout()
                            style.view = view
                            style.columns = columns.compactMap(Column.init(rawValue:))
                            style.widths = (entry["widths"] as? [String:NSNumber] ?? [:]).mapValues { CGFloat($0.doubleValue) }
                            style.density = Density(rawValue:entry["density"] as? String ?? "") ?? .compact
                            add(name,try encoder.encode(style))
                        }
                    }
                }
            }
        }
        return records
#endif
    }
    func save(_ records:[String:Data]) throws {
        try FileManager.default.createDirectory(at:Library.root,withIntermediateDirectories:true)
        try encoder.encode(records).write(to:file,options:.atomic)
    }
    func value(_ name:String) throws -> Data {
        guard let bytes = try load()[name] else { throw Issue("本机没有「\(name)」，请用 templates --kind \(rawValue) 核对。") }
        return bytes
    }
}

func templatesCommand(_ args:[String]) throws {
    let action = args.first.flatMap { $0.hasPrefix("--") ? nil:$0 } ?? "list"
    let start = action=="list" && args.first != "list" ? 0:1
    let count = action=="list" ? 0:action=="save" ? 2:1
    let values = Array(args.dropFirst(start).prefix(count))
    try require(["list","show","save","remove"].contains(action) && count==values.count && !values.contains(where:{$0.hasPrefix("--")}),
                "用 templates [list]、templates show 名称、templates save FILE 名称 或 templates remove 名称。")
    let name = values.last?.clean ?? ""
    let f = try arguments(Array(args.dropFirst(start+count)))
    try checkKeys(f,action=="save" ? ["kind","ids","force","dry-run","if-match"]:action=="remove" ? ["kind","dry-run"]:["kind"])
    let kind = f["kind"] ?? "task", dry = f["dry-run"] != nil
    let catalog = LocalPresets(rawValue:kind)
    var items:[String:Data]
    var mappings = [MappingTemplate]()
    if let catalog { items = try catalog.load() }
    else {
        try require(kind=="import" && action != "save","类型可选 task、layout 或 import。导入规则请用 import --save-template 保存。")
        mappings = try MappingTemplate.all()
        items = try Dictionary(mappings.map { ($0.name,try encoder.encode($0)) },uniquingKeysWith:{ _,last in last })
    }
    var result:SheetJSON = ["ok":true,"scope":"local","kind":kind,"dryRun":dry,"saved":false]
    if action=="list" {
        result["count"] = items.count
        result["names"] = items.keys.sorted()
    } else if action=="save" {
        try require(!name.isEmpty && name.count<=80,"名称长度为 1 至 80 个字符。")
        try require(f["force"] != nil || items[name]==nil,"同名模板已经存在。要替换请加 --force。")
        let data = try Data(contentsOf:fileURL(values[0]))
        if let expected = f["if-match"],data.projectRevision != expected { throw Issue.staleProject }
        let (plan,schedule) = try readScheduledPlan(data)
        result["revision"] = data.projectRevision
        if kind=="task" {
            let ids = try (f["ids"] ?? "").parts.map { try integer($0,"任务 ID") }
            try require(!ids.isEmpty && Set(ids).count==ids.count && ids.allSatisfy{schedule.outline.index[$0] != nil},"请用 --ids 指定已有且不重复的任务 ID。")
            let group = try TaskPackage(schedule.outline,ids:Set(ids),name:name,template:true,fields:plan.fields)
            items[name] = try encoder.encode(group)
            result["count"] = group.tasks.count
            result["detached"] = group.outside
        } else {
            try require(f["ids"]==nil,"列布局不接受任务 ID。")
            items[name] = try encoder.encode(plan.layout ?? PlanLayout())
        }
    } else {
        guard let data = items[name] else { throw Issue("找不到「\(name)」模板。") }
        if action=="show" { result["template"] = try JSONSerialization.jsonObject(with:data) }
        else { items[name] = nil }
    }
    if action=="save" || action=="remove" {
        result["name"] = name; result["saved"] = !dry
        if !dry {
            if let catalog { try catalog.save(items) }
            else {
                mappings.removeAll { $0.name==name }
                try encoder.encode(mappings).write(to:MappingTemplate.file,options:.atomic)
            }
        }
    }
    printJSON(result)
}
