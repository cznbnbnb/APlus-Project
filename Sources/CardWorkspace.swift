import Foundation

// A named view is a lens on stable task IDs. Saving it never reorders the plan.
struct CardPreset:Codable,Equatable {
    var name:String
    var mode = "board"
    var query = CardQuery()
    var field = ""
    var limit = 0

    func validate() throws {
        try require(!name.clean.isEmpty && name.count <= 80,"请为视图填写 1 至 80 个字符的名称。")
        try require(["board","list","free","calendar"].contains(mode),"请选择看板、清单、自由板或交期日历。")
        try require(field.isEmpty || Column(rawValue:field) == .custom(field),"卡片附加字段无效。")
        try require((0...20000).contains(limit),"进行中上限应在 0 至 20000 之间。")
        try query.validate()
    }
}

extension CardPreset {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        self.init(name:try c.decode(String.self,forKey:.name))
        mode = try c.decodeIfPresent(String.self,forKey:.mode) ?? mode
        query = try c.decodeIfPresent(CardQuery.self,forKey:.query) ?? query
        field = try c.decodeIfPresent(String.self,forKey:.field) ?? field
        limit = try c.decodeIfPresent(Int.self,forKey:.limit) ?? limit
    }
}

struct CardWorkspace:Codable,Equatable {
    struct Position:Codable,Equatable {
        var x:Int
        var y:Int
        var valid:Bool { (0...5000000).contains(x) && (0...5000000).contains(y) }
    }
    struct Stack:Codable,Equatable { var ids:[Int] }
    struct Note:Codable,Equatable {
        var id = UUID().uuidString
        var text:String
        var x:Int
        var y:Int
    }
    var views = [CardPreset]()
    var positions = [String:Position]()
    var stacks = [Stack]()
    var notes = [Note]()

    func validate() throws {
        var names = Set<String>()
        for view in views {
            try view.validate()
            try require(names.insert(view.name.clean.lowercased()).inserted,"项目里已有名为「\(view.name)」的视图。")
        }
        for (key,point) in positions {
            guard let id = Int(key), id > 0, String(id) == key, point.valid else { throw Issue("自由板卡片编号或位置无效。") }
        }
        var used = Set<Int>()
        for stack in stacks {
            try require(stack.ids.count > 1 && stack.ids.allSatisfy { $0 > 0 && used.insert($0).inserted },"请至少选择两张卡片，每项任务只能叠放一次。")
        }
        var noteIDs = Set<String>()
        for note in notes {
            try require(!note.id.isEmpty && noteIDs.insert(note.id).inserted &&
                        Position(x:note.x,y:note.y).valid && !note.text.clean.isEmpty && note.text.count <= 500,"自由板便签需要有效位置和 1 至 500 个字符的内容。")
        }
    }
    mutating func remove(_ ids:Set<Int>) {
        for id in ids { positions[String(id)] = nil }
        for i in stacks.indices { stacks[i].ids.removeAll(where:ids.contains) }
        stacks.removeAll { $0.ids.count < 2 }
        for i in views.indices { views[i].query.order.removeAll(where:ids.contains) }
    }
    var summary:String {
        "\(views.count) 个视图、\(positions.count) 张已摆放卡片、\(stacks.count) 组叠放、\(notes.count) 张便签"
    }
}

extension Plan {
    mutating func setCardWorkspace(_ value:CardWorkspace) throws {
        try value.validate()
        if !value.positions.isEmpty || !value.stacks.isEmpty {
            let ids = Set(tasks.map(\.id))
            try require(value.positions.keys.allSatisfy { ids.contains(Int($0)!) } &&
                        value.stacks.allSatisfy { ids.isSuperset(of:$0.ids) },"请检查自由板位置和叠放，里面包含不存在的任务。")
        }
        cardWorkspace = value == CardWorkspace() ? nil:value
    }
}
