import Foundation

struct PersonalCardViews {
    let project:URL
    private var file:URL {
        var path = project.standardizedFileURL.path
#if os(Windows)
        path = path.replacingOccurrences(of:"/",with:"\\").uppercased()
#endif
        return Library.root.appendingPathComponent("card-views").appendingPathComponent(Data(path.utf8).projectRevision.uppercased()+".json")
    }
    func load() throws -> [CardPreset] {
        let data:Data
        if FileManager.default.fileExists(atPath:file.path) {
            data = try Data(contentsOf:file)
        } else {
#if os(macOS)
            guard ProcessInfo.processInfo.environment["APLUS_PROJECT_HOME"] == nil,
                  let old = UserDefaults(suiteName:"local.aplus.project")?.data(forKey:"cardViews."+project.standardizedFileURL.path) else { return [] }
            data = old
#else
            let old = Library.root.appendingPathComponent("Windows/views/"+file.lastPathComponent)
            guard FileManager.default.fileExists(atPath:old.path),
                  let saved = try JSONSerialization.jsonObject(with:Data(contentsOf:old)) as? SheetJSON,
                  let views = saved["cardViews"] as? [SheetJSON] else { return [] }
            data = try JSONSerialization.data(withJSONObject:views)
#endif
        }
        let views = try JSONDecoder().decode([CardPreset].self,from:data)
        try CardWorkspace(views:views).validate()
        return views
    }
    func save(_ views:[CardPreset]) throws {
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try encoder.encode(views).write(to:file,options:.atomic)
    }
}

extension Plan {
    // A workspace edit replaces just the named sections. A normal read omits
    // notes entirely so reusing that result cannot clear or expose their text.
    mutating func workspaceCommand(_ options:Fields,summary:Bool,personal:PersonalCardViews? = nil,dry:Bool = false) throws -> [String:Any] {
        try checkKeys(options,personal==nil ? ["query","view","owners","set","include-notes","put-view","remove-view"]:["view","put-view","remove-view"])
        try require(["query","set","put-view","remove-view"].filter { options[$0] != nil }.count<=1,
                    "自定义查询、分区替换、保存视图和移除视图请分别操作。")
        try require(options["query"] == nil || (options["view"] == nil && options["set"] == nil),
                    "自定义查询 --query 请与 --view 或 --set 分开使用。")
        func read(_ path:String) throws -> Data {
            path == "-" ? FileHandle.standardInput.readDataToEndOfFile():try Data(contentsOf:fileURL(path))
        }
        func object<T:Encodable>(_ value:T) throws -> Any {
            try JSONSerialization.jsonObject(with:JSONEncoder().encode(value))
        }
        let old = try personal.map { CardWorkspace(views:try $0.load()) } ?? cardWorkspace ?? CardWorkspace()
        var space = old, query = CardQuery(), result:[String:Any] = ["saved":false]
        if let path = options["put-view"] {
            let preset = try JSONDecoder().decode(CardPreset.self,from:read(path))
            let columns = fields?.columns ?? []
            try require(preset.field.isEmpty || columns.contains { $0.id==preset.field && $0.kind == .single },
                        "卡片附加字段需选择已有的单选列。")
            try preset.query.checkReferences(ids:Set(tasks.map(\.id)),columns:columns)
            if let i = space.views.firstIndex(where:{$0.name==preset.name}) { space.views[i] = preset }
            else { space.views.append(preset) }
        } else if let name = options["remove-view"] {
            guard let i = space.views.firstIndex(where:{$0.name==name}) else { throw Issue("找不到视图「\(name)」，请核对名称和个人或共享范围。") }
            space.views.remove(at:i)
        }
        if space != old {
            if personal != nil { try space.validate() }
            else { try setCardWorkspace(space) }
            result["replacedSections"] = ["views"]
        }
        if let path = options["set"] {
            guard let patch = try JSONSerialization.jsonObject(with:read(path)) as? [String:Any], !patch.isEmpty else {
                throw Issue("请提供要替换的共享视图或自由板设置。")
            }
            let sections = ["views","positions","stacks","notes"]
            if let key = patch.keys.first(where:{ !sections.contains($0) }) {
                throw Issue("无法识别工作台设置「\(key)」，可选 views、positions、stacks、notes。")
            }
            var combined = try object(old) as! [String:Any]
            combined.merge(patch) { _,new in new }
            space = try JSONDecoder().decode(CardWorkspace.self,from:JSONSerialization.data(withJSONObject:combined))
            if patch["views"] != nil {
                let ids = Set(tasks.map(\.id)), columns = fields?.columns ?? []
                for view in space.views {
                    try require(view.field.isEmpty || columns.contains { $0.id == view.field && $0.kind == .single },
                                "卡片附加字段需选择已有的单选列。")
                    try view.query.checkReferences(ids:ids,columns:columns)
                }
            }
            try setCardWorkspace(space)
            result["replacedSections"] = patch.keys.sorted()
            result["previousSummary"] = old.summary
        }
        if let name = options["view"] {
            guard let view = space.views.first(where:{ $0.name == name }) else { throw Issue("找不到视图「\(name)」，请核对名称和个人或共享范围。") }
            query = view.query
            result["view"] = name
        } else if let path = options["query"] {
            query = try JSONDecoder().decode(CardQuery.self,from:read(path))
            try query.validate()
            try query.checkReferences(ids:Set(tasks.map(\.id)),columns:fields?.columns ?? [])
        }
        let board = cardBoard(query)
        result["workspaceSummary"] = space.summary
        result["noteCount"] = space.notes.count
        result["viewNames"] = space.views.map(\.name)
        result["matchedCount"] = board.ids.count
        if !summary {
            var visible = try object(space) as! [String:Any]
            if options["include-notes"] == nil { visible["notes"] = nil }
            result["workspace"] = visible
            result["board"] = try object(board)
        }
        if let raw = options["owners"] {
            let task = tasks[try index(integer(raw,"固定任务 ID"))]
            let owners = cardOwners(for:task)
            result["ownerCount"] = owners.count
            if !summary { result["owners"] = try object(owners) }
        }
        if let personal {
            let changed = old != space
            result["scope"] = "local"; result["changed"] = changed
            result["dryRun"] = dry; result["saved"] = changed && !dry
            if changed && !dry { try personal.save(space.views) }
        }
        return result
    }
}

private extension CardQuery {
    func checkReferences(ids:Set<Int>,columns:[ProjectColumn]) throws {
        if let id = order.first(where:{ !ids.contains($0) }) { throw Issue("手动顺序里找不到任务 #\(id)。") }
        if group.hasPrefix("field-") {
            try require(columns.contains { $0.id == group && $0.kind == .single },"分列需要已有的单选字段。")
        }
        for key in rules.map(\.key)+sort.map(\.key) where key.hasPrefix("field-") {
            try require(columns.contains { $0.id == key },"找不到筛选或排序字段「\(key)」。")
        }
    }
}
