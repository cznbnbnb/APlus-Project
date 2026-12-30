import Foundation

extension WorkCalendar {
    func resolveDate(_ input:String,from original:Day,today:Day = .today) throws -> Day {
        let s = input.clean.replacingOccurrences(of:" ",with:"")
        if s == "今天" { return today }
        if s == "明天" { return today+1 }
        if s == "后天" { return today+2 }
        for (prefix,weeks) in [("本周",0),("这周",0),("下周",1),("下下周",2),("上周",-1)] where s.hasPrefix(prefix) {
            let weekday = String(s.dropFirst(prefix.count))
            if let i = ["一","二","三","四","五","六","日"].firstIndex(of:weekday == "天" ? "日" : weekday) {
                return today.monday + (7*weeks+i)
            }
        }
        if s.first == "+" || s.first == "-" {
            let number = s.hasSuffix("天") ? String(s.dropLast()) : s
            let n = try integer(number,"工作日偏移")
            return try shift(original,by:n,backward:n<0)
        }
        let bits = s.replacingOccurrences(of:"/",with:"-").split(separator:"-",omittingEmptySubsequences:false)
        if bits.count == 2 { return try Day("\(original.components.year!)-"+bits.joined(separator:"-")) }
        return try Day(s)
    }
}

struct QuickEntry {
    var title:String
    var days:Int?
    var owner:String?
    init?(_ source:String) {
        var parts = source.clean.split(whereSeparator:\.isWhitespace).map(String.init)
        while parts.count > 1, let tail = parts.last {
            if tail.first == "@",tail.count>1,owner == nil { owner = String(tail.dropFirst()) }
            else if (tail.hasSuffix("天") || tail.lowercased().hasSuffix("d")),days == nil,
                    let n = Int(tail.dropLast()), (0...10000).contains(n) { days = n }
            else { break }
            parts.removeLast()
        }
        guard days != nil || owner != nil else { return nil }
        title = parts.joined(separator:" ")
    }
    var fields:Fields {
        var f = ["title":title]
        f["owner"] = owner; f["duration"] = days.map(String.init)
        return f
    }
    var hint:String { [title,days.map { "\($0) 天" },owner].compactMap { $0 }.joined(separator:"  ·  ") }
}

extension TaskOutline {
    func ownerSuggestions(_ input:String,excluding used:Set<String>) -> [String] {
        let q = input.clean.lowercased()
        let locale = Locale(identifier:"zh_CN")
        var seen = used, exact = [String](), fuzzy = [String]()
        for t in tasks where !t.owner.isEmpty {
            for name in t.owner.parts where seen.insert(name).inserted {
                if name == input { continue }
                if name.lowercased().contains(q) { exact.append(name) }
                else if q.first?.isASCII == true,let p = name.applyingTransform(.toLatin,reverse:false)?.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:locale) {
                    let syllables = p.split(whereSeparator:\.isWhitespace)
                    if String(syllables.compactMap(\.first)).hasPrefix(q) || syllables.joined().hasPrefix(q) { fuzzy.append(name) }
                }
            }
        }
        return exact+fuzzy
    }

    func predecessorSuggestions(_ input:String,excluding used:Set<Int>) -> [Int] {
        let words = input.lowercased().split(whereSeparator:\.isWhitespace)
        let initials = input.allSatisfy { $0.isASCII && $0.isLetter } && input.count >= 2
        var ranks = Array(repeating:[Int](),count:5)
        for task in tasks where !used.contains(task.id) {
            let name = task.title.lowercased()
            if name == input.lowercased() { ranks[0].append(task.id) }
            else if name.hasPrefix(input.lowercased()) { ranks[1].append(task.id) }
            else if words.allSatisfy({ name.contains($0) }) { ranks[2].append(task.id) }
            else if initials,let latin = name.applyingTransform(.toLatin,reverse:false)?.applyingTransform(.stripDiacritics,reverse:false),
                    String(latin.split(separator:" ").compactMap(\.first)).lowercased().contains(input.lowercased()) { ranks[3].append(task.id) }
            else if task.phase.localizedCaseInsensitiveContains(input) { ranks[4].append(task.id) }
        }
        return ranks.flatMap { $0 }
    }

    // A new source -> target edge closes a cycle iff target already reaches source.
    func cycle(adding links:[Link],to id:Int) -> [Int] {
        var queue = links.map(\.id), previous = [Int:Int](), seen = Set(queue)
        var i = 0
        while i<queue.count {
            let next = queue[i]; i += 1
            if next == id {
                var path = [id]
                while let p = previous[path.last!] { path.append(p) }
                return path+[id]
            }
            guard let j = index[next] else { continue }
            for parent in tasks[j].links where seen.insert(parent.id).inserted {
                previous[parent.id] = next; queue.append(parent.id)
            }
        }
        return []
    }
}

extension Plan {
    // Indentation is relative to the first nonempty line. A tab equals four spaces.
    mutating func insertOutline(_ input:String,at slot:TaskSlot) throws -> [Int] {
        var inserted = [Task](), stack = [(width:Int,id:Int)](), firstIndent:Int?
        let lines = input.components(separatedBy:.newlines)
        for (i,raw) in lines.enumerated() {
            var name = raw.clean
            if name.isEmpty { continue }
            let width = raw.prefix(while:\.isWhitespace).reduce(0) { $0+($1=="\t" ? 4:1) }
            if firstIndent == nil { firstIndent = width }
            try require(width >= firstIndent!, "第 \(i+1) 行缩进小于首行。")
            if ["- ","* ","• "].contains(String(name.prefix(2))) { name = String(name.dropFirst(2)).clean }
            try require(!name.isEmpty && !name.contains("\t"),"第 \(i+1) 行应只有缩进与任务名。")
            while let last = stack.last,width<last.width { stack.removeLast() }
            if let last = stack.last,width==last.width { stack.removeLast() }
            try require(nextId<Int.max-1 && inserted.count+tasks.count<20000,"任务数或编号已达上限。")
            let parent = stack.last?.id ?? slot.parentId
            if parent != nil { version = max(2,version) }
            inserted.append(Task(id:nextId,title:name,phase:slot.phase,parentId:parent,unscheduled:agile ? true:nil))
            stack.append((width,nextId)); nextId += 1
        }
        try require(!inserted.isEmpty,"清单中没有任务。")
        tasks.insert(contentsOf:inserted,at:slot.index)
        return inserted.map(\.id)
    }

    // A phase can be the source of a dependency, but a bulk task operation
    // must never change its archived duration or incoming links.
    private func requireTaskRows(_ rows:[Int]) throws {
        for i in rows where i+1 < tasks.count && tasks[i+1].parentId == tasks[i].id {
            throw Issue("「\(tasks[i].title)」是阶段，请只选择要调整的子任务。")
        }
    }

    mutating func adjustDurations(_ ids:Set<Int>,by delta:Int) throws {
        try require(!ids.isEmpty && delta != 0 && (-10000...10000).contains(delta),"请选择任务并输入非零的工期增减量。")
        let indices = tasks.indices.filter { ids.contains(tasks[$0].id) }
        try require(indices.count == ids.count,"有任务已不存在，请重选。")
        try requireTaskRows(indices)
        for i in indices {
            let t = tasks[i]
            try require(t.duration>0,"「\(t.title)」为里程碑，请从选区移除。")
            try require((1...10000).contains(t.duration+delta),"「\(t.title)」调整后工期应为 1 至 10000 天。需要改为里程碑时请单独调整。")
        }
        for i in indices { tasks[i].duration += delta }
    }

    mutating func chain(_ ids:Set<Int>) throws {
        let rows = tasks.indices.filter { ids.contains(tasks[$0].id) }
        try require(rows.count>=2 && rows.count==ids.count,"请选择至少两条有效任务。")
        try requireTaskRows(rows)
        var candidate = self
        for (a,b) in zip(rows,rows.dropFirst()) {
            let edge = Link(id:tasks[a].id,type:.FS,lag:0)
            if let current = tasks[b].links.first(where:{ $0.id == edge.id }) {
                try require(current == edge,"第 \(a+1) 和 \(b+1) 行已有不同的依赖，请先确认。")
            } else { candidate.tasks[b].links.append(edge) }
        }
        try candidate.validateProgress(from:self)
        self = candidate
    }

    mutating func splice(_ id:Int,from source:Int,to target:Int) throws {
        let i = try index(id), j = try index(target)
        try requireTaskRows([i,j])
        let edge = Link(id:source,type:.FS,lag:0)
        guard let k = tasks[j].links.firstIndex(of:edge), id != source, id != target else {
            throw Issue("请选择另一条无间隔的 FS 连线。")
        }
        try require(!tasks[j].links.contains { $0.id == id },"目标已经依赖这条任务。")
        var candidate = self
        if let existing = tasks[i].links.first(where:{ $0.id == source }) {
            try require(existing==edge,"插入项和上游有不同的关系，请先调整。")
        } else { candidate.tasks[i].links.append(edge) }
        candidate.tasks[j].links[k].id = id
        try candidate.validateProgress(from:self)
        self = candidate
    }
}

struct TaskPackage:Codable {
    var name:String
    var tasks:[Task]
    var outside:[String]
    var fields:ProjectFields?

    init(_ source:TaskOutline,ids:Set<Int>,name:String,template:Bool,exact:Bool = false,fields:ProjectFields? = nil) throws {
        self.fields = fields
        let block = source.block(ids)
        try require(!block.indices.isEmpty && !name.clean.isEmpty,"请选中要复制的任务并填写名称。")
        self.name = name.clean
        let included = exact ? ids:Set(block.indices.map { source.tasks[$0].id })
        var rows = [Task](), warnings = [String]()
        for index in block.indices where !exact || ids.contains(source.tasks[index].id) {
            var t = source.tasks[index]
            if let p = t.parentId,!included.contains(p) { t.parentId = nil }
            for edge in t.links where !included.contains(edge.id) {
                warnings.append("\(t.title) ← \(source.tasks[source.index[edge.id]!].title)（\(edge.description)）")
            }
            t.links.removeAll { !included.contains($0.id) }
            rows.append(t)
        }
        tasks = rows; outside = warnings
        if template { prepareTemplate() }
    }
    mutating func prepareTemplate() {
        resetExecution()
        for i in tasks.indices {
            tasks[i].owner = ""; tasks[i].start = nil; tasks[i].due = nil
            tasks[i].fixed = nil; tasks[i].extraDays = nil; tasks[i].legacyStart = nil
            tasks[i].source = nil
            for j in tasks[i].links.indices { tasks[i].links[j].bufferUntil = nil }
        }
    }
    mutating func resetExecution() {
        for j in tasks.indices {
            tasks[j].progress = 0; tasks[j].actual = nil
            tasks[j].asOf = nil; tasks[j].remaining = nil
            tasks[j].blocked = nil; tasks[j].state = nil; tasks[j].businessState = nil
        }
    }
    func insert(into plan:inout Plan,at slot:TaskSlot,preservePhases:Bool = false) throws -> [Int] {
        try require(plan.tasks.count+tasks.count<=20000 && plan.nextId<Int.max-tasks.count,"计划任务过多。")
        if let fields,fields != plan.fields {
            var config = plan.fields ?? ProjectFields()
            for col in fields.columns where tasks.contains(where:{ $0.values?[col.id] != nil }) {
                if !config.columns.contains(where:{ $0.id==col.id }) { config.columns.append(col) }
            }
            for option in fields.business where tasks.contains(where:{ $0.businessState==option.id }) {
                if !config.business.contains(where:{ $0.id==option.id }) { config.business.append(option) }
            }
            if config != (plan.fields ?? ProjectFields()) { try plan.configureFields(config) }
        }
        if tasks.contains(where:\.needsV4) { plan.enableFlexibleDates() }
        var ids = [Int:Int]()
        for t in tasks {
            try require(ids[t.id]==nil,"模板含重复 ID。")
            ids[t.id] = plan.nextId; plan.nextId += 1
        }
        let copies = try tasks.map { task -> Task in
            var copy = task
            copy.id = ids[task.id]!
            if let p = task.parentId {
                guard let parent = ids[p] else { throw Issue("模板缺少父任务。") }
                copy.parentId = parent
            } else { copy.parentId = slot.parentId }
            if !preservePhases || slot.parentId != nil { copy.phase = slot.phase }
            if copy.parentId != nil { plan.version = max(2,plan.version) }
            if copy.actual != nil || copy.remaining != nil { plan.version = max(3,plan.version) }
            copy.links = try task.links.map { link in
                guard let target = ids[link.id] else { throw Issue("模板缺少内部前置任务。") }
                var remapped = link; remapped.id = target; return remapped
            }
            return copy
        }
        plan.tasks.insert(contentsOf:copies,at:slot.index)
        return copies.map(\.id)
    }
}
