import Foundation

// An insertion boundary in the original (unfiltered) list, before removing any rows.
struct TaskSlot:Equatable {
    var index:Int
    var parentId:Int?
    var phase:String
}
struct TaskBlock {
    var roots = [Int]()
    var indices = IndexSet()
    var hiddenCount = 0
}
enum TaskDirection:String { case indent, outdent, up, down }

// Parents precede one contiguous subtree. The stack also detects orphaned,
// cyclic or interleaved input without recursively walking a long plan.
struct TaskOutline {
    // Progress events differ from the displayed average. One task marked
    // “进行中” can start a phase even when its rounded progress is still 0%.
    struct Events {
        var started:Bool
        var finished:Bool
        var actual:Day?
        var lastOpen:Int?
        init(_ task:Task) {
            started = task.hasStarted
            finished = task.progress == 100
            actual = task.actual
            lastOpen = finished ? nil:task.id
        }
        mutating func merge(_ child:Events) {
            if finished { lastOpen = child.lastOpen }
            else if !child.finished { lastOpen = nil }
            started = started || child.started
            finished = finished && child.finished
            if let date = actual,let other = child.actual { actual = max(date,other) }
            else { actual = nil }
        }
    }
    let tasks:[Task]
    let index:[Int:Int]
    let depth:[Int]
    let end:[Int] // exclusive end of each subtree
    private let phaseEvents:[Int:Events]

    init(_ tasks:[Task]) throws {
        var pending = [Int](), levels = [Int](), positions = [Int:Int]()
        var ends = [Int](repeating:tasks.count,count:tasks.count)
        for (i,t) in tasks.enumerated() {
            while let last = pending.last, tasks[last].id != t.parentId {
                ends[last] = i
                pending.removeLast()
            }
            if let parent = t.parentId {
                guard let j = pending.last else { throw Issue("任务 #\(t.id) 必须紧随父任务 #\(parent) 或其子树，不能形成循环。") }
                try require(tasks[j].phase == t.phase,"任务 #\(t.id) 需要和父任务 #\(parent) 在同一阶段。")
            }
            positions[t.id] = i
            levels.append(pending.count)
            pending.append(i)
        }
        var events = [Int:Events]()
        for task in tasks.reversed() {
            guard let parent = task.parentId else { continue }
            let member = events[task.id] ?? Events(task)
            if events[parent] == nil { events[parent] = member }
            else { events[parent]!.merge(member) }
        }
        self.tasks = tasks; index = positions; depth = levels; end = ends; phaseEvents = events
    }

    func row(_ id:Int) -> Int { index[id]!+1 }
    func hasChildren(_ i:Int) -> Bool { end[i] > i+1 }
    func phaseStatus(_ id:Int) -> String? {
        guard let events = phaseEvents[id] else { return nil }
        return events.finished ? "已完成":(events.started ? "进行中":"未开始")
    }

    func predecessorEvents(_ parent:Int,for row:Int) -> Events? {
        // Keep inherited ancestor links in the file for later dissolution,
        // but never require a member to finish itself before it can start.
        guard row <= parent || row >= end[parent] else { return nil }
        return phaseEvents[tasks[parent].id] ?? Events(tasks[parent])
    }

    func predecessors(_ task:Task) -> String {
        task.links.map { link in
            Link(id:row(link.id),type:link.type,lag:link.lag,sameTime:link.sameTime).description
        }.joined(separator:", ")
    }
    func names(_ links:[Link]) -> String {
        links.compactMap { link in
            guard let i = index[link.id] else { return nil }
            return "\(i+1) · "+tasks[i].title
        }.joined(separator:"，")
    }
    // Only editable UI fields use row references. Files and automation use fixed IDs.
    func resolve(_ text:String) throws -> [Link] {
        try text.parts.map { token in
            let stable = token.first == "#"
            let part = stable ? String(token.dropFirst()).clean : token
            guard var link = try Link.parse(part).first else { throw Issue("请在 # 后输入固定任务 ID。") }
            if stable {
                try require(index[link.id] != nil,"找不到固定 ID #\(link.id)。")
            } else {
                try require(link.id <= tasks.count,"没有第 \(link.id) 行。使用 # 加固定 ID 可直接指定任务。")
                link.id = tasks[link.id-1].id
            }
            return link
        }
    }
    // Keep completed ancestors as context whenever their subtree still has work.
    var completedBranches:IndexSet {
        var hidden = IndexSet(), nextOpen = tasks.count
        for i in tasks.indices.reversed() {
            if !hasChildren(i) && tasks[i].progress < 100 { nextOpen = i }
            else if end[i] <= nextOpen { hidden.insert(i) }
        }
        return hidden
    }
    func block(_ ids:Set<Int>,bridging hidden:IndexSet = []) -> TaskBlock {
        var result = TaskBlock(), next = 0
        for (i,t) in tasks.enumerated() where i >= next && ids.contains(t.id) {
            // Only structural moves bridge a gap of completed siblings. Never widen the edit selection.
            if let previous = result.roots.last, next < i, hidden.contains(integersIn:next..<i),
               tasks[previous].parentId == t.parentId, tasks[previous].phase == t.phase,
               tasks[next..<i].allSatisfy({ $0.phase == t.phase }) {
                while next < i {
                    result.roots.append(next)
                    result.indices.insert(integersIn:next..<end[next])
                    next = end[next]
                }
            }
            result.roots.append(i)
            next = end[i]
            result.indices.insert(integersIn:i..<next)
        }
        if !hidden.isEmpty { result.hiddenCount = result.indices.intersection(hidden).count }
        return result
    }
    func beside(_ i:Int,after:Bool = false) -> TaskSlot {
        TaskSlot(index:after ? end[i] : i,parentId:tasks[i].parentId,phase:tasks[i].phase)
    }
    func inside(_ i:Int) -> TaskSlot { TaskSlot(index:end[i],parentId:tasks[i].id,phase:tasks[i].phase) }
    func destination(_ direction:TaskDirection,for block:TaskBlock,skipping hidden:IndexSet = []) -> TaskSlot? {
        guard let first = block.roots.first,let last = block.roots.last else { return nil }
        let current = tasks[first]
        func sibling(_ i:Int) -> Bool { tasks[i].parentId == current.parentId && tasks[i].phase == current.phase }
        guard block.roots.allSatisfy(sibling) else { return nil }
        switch direction {
        case .outdent:
            guard let parent = current.parentId else { return nil }
            return beside(index[parent]!,after:true)
        case .indent,.up:
            var prev = first
            repeat {
                guard prev > 0 else { return nil }
                prev -= 1
                while depth[prev] > depth[first] { prev = index[tasks[prev].parentId!]! }
                guard sibling(prev) else { return nil }
            } while hidden.contains(prev)
            return direction == .indent ? inside(prev) : beside(prev)
        case .down:
            var next = end[last]
            while next < tasks.count && sibling(next) && hidden.contains(next) { next = end[next] }
            guard next < tasks.count,sibling(next) else { return nil }
            return beside(next,after:true)
        }
    }
}

extension Plan {
    // A single replace preserves selection order, stable IDs and every dependency.
    mutating func move(_ block:TaskBlock,to slot:TaskSlot) throws {
        guard !block.indices.isEmpty else { throw Issue("请先选择任务。") }
        if let parent = slot.parentId {
            try require(!block.indices.contains(where:{ tasks[$0].id == parent }),"不能把任务移入它自己或其子任务。")
        }
        let roots = Set(block.roots)
        let members = block.indices.map { i -> Task in
            var t = tasks[i]
            if roots.contains(i) { t.parentId = slot.parentId }
            t.phase = slot.phase
            return t
        }
        let dest = slot.index-block.indices.count(in:0..<slot.index)
        var kept = tasks.indices.compactMap { block.indices.contains($0) ? nil : tasks[$0] }
        kept.insert(contentsOf:members,at:dest)
        tasks = kept
        if slot.parentId != nil { version = max(version,2) }
    }
    // If a parent alone is deleted, keep each surviving child at the nearest surviving level.
    mutating func deleteTasks(_ ids:Set<Int>) {
        var promoted = [Int:Int]()
        for i in tasks.indices {
            if let parent = tasks[i].parentId,ids.contains(parent) { tasks[i].parentId = promoted[parent] }
            if ids.contains(tasks[i].id) { promoted[tasks[i].id] = tasks[i].parentId }
            else { tasks[i].links.removeAll { ids.contains($0.id) } }
        }
        tasks.removeAll { ids.contains($0.id) }
        cardWorkspace?.remove(ids)
        if cardWorkspace == CardWorkspace() { cardWorkspace = nil }
    }
}
