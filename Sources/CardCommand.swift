import Foundation

extension Plan {
    // A workspace edit replaces just the named sections. A normal read omits
    // notes entirely so reusing that result cannot clear or expose their text.
    mutating func workspaceCommand(_ options:Fields,summary:Bool) throws -> [String:Any] {
        try checkKeys(options,["query","view","owners","set","include-notes"])
        try require(options["query"] == nil || (options["view"] == nil && options["set"] == nil),
                    "自定义查询 --query 请与 --view 或 --set 分开使用。")
        func read(_ path:String) throws -> Data {
            path == "-" ? FileHandle.standardInput.readDataToEndOfFile():try Data(contentsOf:fileURL(path))
        }
        func object<T:Encodable>(_ value:T) throws -> Any {
            try JSONSerialization.jsonObject(with:JSONEncoder().encode(value))
        }
        let old = cardWorkspace ?? CardWorkspace()
        var space = old, query = CardQuery(), result:[String:Any] = ["saved":false]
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
            guard let view = space.views.first(where:{ $0.name == name }) else { throw Issue("找不到项目共享视图「\(name)」。") }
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
