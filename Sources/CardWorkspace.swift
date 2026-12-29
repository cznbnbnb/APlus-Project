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
    struct Position:Codable,Hashable {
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

// The grid is only a fallback. A partial overlap is a valid free-board layout.
// Include the whole project, even when only one task matches the current query.
struct CardLayout {
    typealias Position = CardWorkspace.Position
    let columns:Int
    let workspace:CardWorkspace
    private(set) var points = [Int:Position]()

    struct Placement {
        let columns:Int
        private var slots = Set<Int>()
        private var nearby = [Position:[Position]]()
        private var cursor = 0

        init(_ columns:Int) { self.columns = columns }
        func tile(_ i:Int) -> Position {
            Position(x:14+i%columns*290,y:14+i/columns*191)
        }
        // Reserve all grid cells intersecting an existing card or note. A stack
        // also needs space for controls below the face.
        mutating func reserve(_ p:Position,note:Bool = false) {
            let bucket = Position(x:p.x/290,y:p.y/191)
            nearby[bucket,default:[]].append(p)
            for y in max(0,bucket.y-1)...(bucket.y+1) {
                for x in (bucket.x-1)...(bucket.x+1) where x>=0 && x<columns {
                    let i = y*columns+x, cell = tile(i)
                    if cell.x+270>p.x && p.x+(note ? 232:270)>cell.x &&
                        cell.y+174>p.y && p.y+(note ? 130:174)>cell.y { slots.insert(i) }
                }
            }
        }
        mutating func next() -> Position {
            while slots.contains(cursor) { cursor += 1 }
            let point = tile(cursor)
            cursor += 1
            return point
        }
        func covered(_ p:Position,spread:Bool = false) -> Bool {
            let x = p.x/290, y = p.y/191
            for j in y-1...y+1 {
                for i in x-1...x+1 {
                    guard let matches = nearby[Position(x:i,y:j)] else { continue }
                    if matches.contains(where:{ abs($0.x-p.x)<(spread ? 270:68) &&
                        abs($0.y-p.y)<(spread ? 174:44) }) { return true }
                }
            }
            return false
        }
        mutating func drop(_ requested:Position,spread:Bool = false) -> Position {
            if !covered(requested,spread:spread) { return requested }
            // A quick pass over another card must not create a stack or leave
            // the target completely covered. Keep the result near the pointer.
            let dx = spread ? 290:80, dy = spread ? 191:52
            for (x,y) in [(dx,dy),(-dx,dy),(dx,-dy),(-dx,-dy),(dx,0),(0,dy)] {
                let p = Position(x:requested.x+x,y:requested.y+y)
                if p.valid && !covered(p,spread:spread) { return p }
            }
            return next()
        }
    }

    init(_ plan:Plan,columns:Int) {
        self.columns = columns
        let space = plan.cardWorkspace ?? CardWorkspace()
        workspace = space
        var occupied = Placement(columns)
        if space.positions.isEmpty && space.notes.isEmpty {
            for (i,t) in plan.tasks.enumerated() { points[t.id] = occupied.tile(i) }
            return
        }
        for note in space.notes { occupied.reserve(Position(x:note.x,y:note.y),note:true) }
        // Explicit positions survive a resize. Resolve old collisions in the
        // projection without silently rewriting the file on open.
        var displaced = [(Int,Position)]()
        for explicit in [true,false] {
            for (i,t) in plan.tasks.enumerated() {
                let saved = space.positions[String(t.id)]
                guard (saved != nil) == explicit else { continue }
                let p = saved ?? occupied.tile(i)
                if occupied.covered(p) { displaced.append((t.id,p)) }
                else { points[t.id] = p; occupied.reserve(p) }
            }
        }
        for (id,p) in displaced {
            let place = occupied.drop(p,spread:true)
            points[id] = place; occupied.reserve(place)
        }
    }

    enum Operation:String { case stack,move,take,split,arrange }
    func applying(_ operation:Operation,ids:[Int],visible:Set<Int>,to target:Int? = nil,
                  point:Position? = nil) throws -> CardWorkspace {
        var space = workspace
        let picked = Set(ids)
        guard let first = ids.first,picked.count==ids.count,picked.isSubset(of:visible),
              ids.allSatisfy({ points[$0] != nil }) else { throw Issue("请选择当前可见的卡片。") }
        let partial = "筛选隐藏了部分卡片，请清除筛选后再调整这一叠。"
        let group = space.stacks.firstIndex { $0.ids.contains(first) }
        if operation != .arrange && operation != .stack {
            try require(ids.count==1,"请选择一张卡片或一叠卡片。")
        }
        if operation != .arrange,let group {
            try require(visible.isSuperset(of:space.stacks[group].ids),partial)
        }
        var moving = ids
        switch operation {
        case .stack:
            try require(!space.stacks.contains { !picked.isDisjoint(with:$0.ids) },"请选择未叠放的卡片，或先取出要移动的卡片。")
            if let target {
                try require(visible.contains(target) && !picked.contains(target) && points[target] != nil,"请选择另一张可见的卡片。")
                if let i = space.stacks.firstIndex(where:{ $0.ids.contains(target) }) {
                    try require(visible.isSuperset(of:space.stacks[i].ids),partial)
                    space.stacks[i].ids += ids
                    moving = space.stacks[i].ids
                } else { moving = [target]+ids; space.stacks.append(.init(ids:moving)) }
            } else {
                try require(ids.count>=2,"请手动选中至少两张卡片。")
                space.stacks.append(.init(ids:ids))
            }
            for id in moving { space.positions[String(id)] = points[id] }
            return space
        case .take,.split:
            guard let group else { throw Issue("这张卡片已经不在叠放中。") }
            if operation == .take {
                space.stacks[group].ids.removeAll { $0==first }
                if space.stacks[group].ids.count<2 { space.stacks.remove(at:group) }
            } else { moving = space.stacks.remove(at:group).ids }
        case .move:
            if let group { moving = space.stacks[group].ids }
        case .arrange:
            var skip = Set<Int>()
            for stack in space.stacks where !picked.isSuperset(of:stack.ids) { skip.formUnion(stack.ids) }
            moving.removeAll(where:skip.contains)
            if moving.isEmpty { throw Issue(partial) }
        }
        if let point { try require(point.valid,"请把卡片放在自由板范围内。") }
        let affected = Set(moving)
        var occupied = Placement(columns)
        for (id,p) in points where !affected.contains(id) { occupied.reserve(p) }
        for note in space.notes { occupied.reserve(Position(x:note.x,y:note.y),note:true) }
        let origin = points[moving[0]]!
        for id in moving {
            let previous = points[id]!
            let destination:Position
            if operation == .arrange { destination = occupied.next() }
            else if let point {
                let proposed = Position(x:max(0,min(5000000,previous.x+point.x-origin.x)),
                                        y:max(0,min(5000000,previous.y+point.y-origin.y)))
                destination = occupied.drop(proposed)
            } else { destination = occupied.drop(previous,spread:true) }
            space.positions[String(id)] = destination
            occupied.reserve(destination)
        }
        return space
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
