import Foundation

// Layouts are personal. Neither changing the split nor choosing a different
// combination changes a plan, its file version or its undo history.
struct ViewPair:Codable,Equatable {
    enum Part:String,Codable,CaseIterable {
        case list, board, table, free, timeline, calendar
        var name:String {
            switch self {
            case .list: return "清单"
            case .board: return "看板"
            case .table: return "表格"
            case .free: return "自由板"
            case .timeline: return "甘特图"
            case .calendar: return "日历"
            }
        }
    }
    var id = UUID()
    var first:Part
    var second:Part
    var stacked = false
    var ratio = 0.5
    var name = ""
    var shortcut:String { "pair/"+id.uuidString.lowercased() }
    var title:String { name.isEmpty ? first.name+" + "+second.name:name }
    var description:String { first.name+" + "+second.name+(stacked ? " · 上下":" · 左右") }
    mutating func swap() {
        (first,second) = (second,first)
        ratio = 1-ratio
    }
}

struct LocalViews:Codable,Equatable {
    static let file = Library.root.appendingPathComponent("views.json")
    static let defaults = ["list","board","table","free","chart","timeline","calendar"]
    var pinned = defaults
    var pairs = [ViewPair]()

    static func load() throws -> LocalViews {
        var result = LocalViews()
        if FileManager.default.fileExists(atPath:file.path) {
            result = try JSONDecoder().decode(Self.self,from:Data(contentsOf:file))
        } else {
            // 2.16.0 stored pairs separately in each desktop's preferences.
            // Keep reads and previews side-effect free until the first actual edit.
#if os(macOS)
            if ProcessInfo.processInfo.environment["APLUS_PROJECT_HOME"] == nil,
               let bytes = UserDefaults(suiteName:"local.aplus.project")?.data(forKey:"workspace.pairs") {
                result.pairs = try JSONDecoder().decode([ViewPair].self,from:bytes)
            }
#else
            let prefs = Library.root.appendingPathComponent("Windows/preferences.json")
            if FileManager.default.fileExists(atPath:prefs.path),
               let previous = try JSONSerialization.jsonObject(with:Data(contentsOf:prefs)) as? SheetJSON,
               let pairs = previous["workspace.pairs"] as? [SheetJSON] {
                let converted = pairs.map { row in
                    Dictionary(uniqueKeysWithValues:["Id","First","Second","Stacked","Ratio","Name"].compactMap { key in
                        row[key].map { (key.lowercased(),$0) }
                    })
                }
                result.pairs = try JSONDecoder().decode([ViewPair].self,from:JSONSerialization.data(withJSONObject:converted))
            }
#endif
        }
        try result.validate()
        return result
    }
    func validate() throws {
        let keys = Set(Self.defaults+pairs.map(\.shortcut))
        try require(keys.count == Self.defaults.count+pairs.count && Set(pinned).count==pinned.count && Set(pinned).isSubset(of:keys),
                    "顶栏含有无效或重复的视图。")
        var used = Set<String>()
        for pair in pairs {
            try require(pair.first != pair.second,"组合需要两种不同的视图。")
            try require((0.15...0.85).contains(pair.ratio),"分隔比例应在 0.15 到 0.85 之间。")
            try require(pair.title.count<=22 && !pair.title.contains(where:\.isNewline),"名称请用一行，最多 22 个字。")
            try require(used.insert(pair.title).inserted,"已有同名组合，请换一个名称。")
        }
    }
    func save() throws {
        try validate()
        try FileManager.default.createDirectory(at:Library.root,withIntermediateDirectories:true)
        try encoder.encode(self).write(to:Self.file,options:.atomic)
    }
    mutating func keep(_ choice:ViewPair,remove:Bool = false) {
        if remove {
            pairs.removeAll { $0.id == choice.id }
            pinned.removeAll { $0 == choice.shortcut }
        } else if let i = pairs.firstIndex(where:{$0.id == choice.id}) {
            pairs[i] = choice
        } else { pairs.append(choice) }
    }
    static func builtin(_ key:String) -> String? {
        switch key.lowercased() {
        case "瀑布","waterfall","chart": return "chart"
        case "甘特图","gantt","timeline": return "timeline"
        case "自由版": return "free"
        default: return ViewPair.Part.allCases.first { $0.rawValue==key.lowercased() || $0.name==key }?.rawValue
        }
    }
    static func reserved(_ name:String) -> Bool {
        builtin(name) != nil || name == "更多视图" || name.lowercased().hasPrefix("pair/") || name.hasPrefix("--")
    }
    func resolve(_ key:String) throws -> String {
        if let builtIn = Self.builtin(key) { return builtIn }
        guard let pair = pairs.first(where:{$0.shortcut==key.lowercased() || $0.title==key}) else {
            throw Issue("找不到「\(key)」，用 views 查看名称或 key。")
        }
        return pair.shortcut
    }
}

func localViewsCommand(_ args:[String]) throws {
    if args.first=="--help" || args.first=="-h" {
        print(usage.split(separator:"\n").filter{$0.contains("aplus-project views")}.joined(separator:"\n"))
        return
    }
    let action = args.first ?? "list"
    var next = try LocalViews.load()
    let previous = next
    let count = action=="create" ? 2:["list","reset"].contains(action) ? 0:1
    let names = Array(args.dropFirst().prefix(count))
    try require(names.count==count && !names.contains(where:{$0.hasPrefix("--")}),"请提供视图名称，用 views --help 查看用法。")
    var f = try arguments(Array(args.dropFirst(1+count)),flags:["pin"])
    let dry = f.removeValue(forKey:"dry-run") != nil
    func part(_ name:String) throws -> ViewPair.Part {
        guard let value = ViewPair.Part(rawValue:LocalViews.builtin(name) ?? "") else {
            throw Issue("「\(name)」不能作为一侧，请从清单、看板、表格、自由板、甘特图和日历中选。")
        }
        return value
    }
    switch action {
    case "list","reset":
        try checkKeys(f,[])
        if action=="reset" { next.pinned = LocalViews.defaults }
    case "pin","hide","unpin":
        try checkKeys(f,action=="pin" ? ["before","after"]:[])
        try require(f.count<=1,"只能选 --before 或 --after 其中之一。")
        let key = try next.resolve(names[0])
        if action=="pin" {
            if let anchor = f["before"] ?? f["after"] {
                let other = try next.resolve(anchor)
                try require(key != other && next.pinned.contains(other),"参照位置必须是顶栏上的另一个视图。")
                next.pinned.removeAll { $0==key }
                let index = next.pinned.firstIndex(of:other)!
                next.pinned.insert(key,at:index+(f["after"] == nil ? 0:1))
            } else if !next.pinned.contains(key) { next.pinned.insert(key,at:0) }
        } else { next.pinned.removeAll { $0==key } }
    case "create","edit","swap","remove":
        var choice:ViewPair
        if action=="create" {
            try checkKeys(f,["name","axis","ratio","pin"])
            choice = try ViewPair(first:part(names[0]),second:part(names[1]))
        } else {
            try checkKeys(f,action=="edit" ? ["first","second","name","axis","ratio","pin"]:[])
            let key = try next.resolve(names[0])
            guard let pair = next.pairs.first(where:{$0.shortcut==key}) else { throw Issue("内置视图只能收起，请用 views hide。") }
            choice = pair
            if action=="swap" { choice.swap() }
        }
        if let first = f["first"] { choice.first = try part(first) }
        if let second = f["second"] { choice.second = try part(second) }
        if let axis = f["axis"] {
            try require(["horizontal","vertical","左右","上下"].contains(axis),"排列方向可用 horizontal（左右）或 vertical（上下）。")
            choice.stacked = axis=="vertical" || axis=="上下"
        }
        if let ratio = f["ratio"] { choice.ratio = Double(ratio) ?? .nan }
        if let name = f["name"] { choice.name = name.clean }
        if action != "remove" {
            try require(!LocalViews.reserved(choice.title),
                        "不能与内置视图同名或以 --、pair/ 开头。")
        }
        next.keep(choice,remove:action=="remove")
        if f["pin"] != nil && !next.pinned.contains(choice.shortcut) { next.pinned.insert(choice.shortcut,at:0) }
    default: throw Issue("用 views --help 查看视图操作。")
    }
    let changed = next != previous
    let saved = changed && !dry
    if saved { try next.save() } else if changed { try next.validate() }
    let items:[SheetJSON] = (LocalViews.defaults+next.pairs.map(\.shortcut)).map { key in
        var item:SheetJSON = ["key":key,"pinned":next.pinned.contains(key)]
        if let pair = next.pairs.first(where:{$0.shortcut==key}) {
            item["title"] = pair.title
            item["first"] = pair.first.rawValue
            item["second"] = pair.second.rawValue
            item["axis"] = pair.stacked ? "vertical":"horizontal"
            item["ratio"] = pair.ratio
        } else { item["title"] = ViewPair.Part(rawValue:key)?.name ?? "瀑布" }
        return item
    }
    printJSON(["ok":true,"scope":"local","changed":changed,"dryRun":dry,"saved":saved,"pinned":next.pinned,"views":items])
}
