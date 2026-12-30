import Foundation

struct CardOwner:Encodable,Equatable {
    let name:String
    let reason:String
    let related:Int
    let open:Int
    let selected:Bool
    let initials:String
    let pinyin:String
}

extension Plan {
    // Only look at this project's assignees. A person listed twice on the
    // same task still has one assignment. Never count this card as evidence.
    func cardOwners(for task:Task?) -> [CardOwner] {
        struct History {
            var assigned:Int?
            var total = 0
            var open = 0
            var phase = 0
            var related = 0
            var first:Int
        }
        var people = [String:History]()
        for (i,name) in (task?.owner.parts ?? []).enumerated() where people[name] == nil {
            people[name] = History(assigned:i,first:i)
        }
        let predecessors = Set(task?.links.map(\.id) ?? [])
        for t in tasks where !t.owner.isEmpty {
            let other = t.id != task?.id
            let same = other && !t.phase.isEmpty && t.phase == task?.phase
            let linked = other && (predecessors.contains(t.id) || t.links.contains { $0.id == task?.id } ||
                (t.parentId != nil && (t.parentId == task?.parentId || t.parentId == task?.id)) || t.id == task?.parentId)
            var seen = Set<String>()
            for name in t.owner.parts where seen.insert(name).inserted {
                var item = people[name] ?? History(first:people.count)
                item.total += 1
                if t.progress < 100 { item.open += 1 }
                if same { item.phase += 1 }
                if same || linked { item.related += 1 }
                people[name] = item
            }
        }
        // Already selected names keep their order. Prefer relevant experience,
        // then fewer unfinished assignments, then more project experience.
        let ordered = people.sorted { a,b in
            let x = a.value,y = b.value
            if x.assigned != y.assigned { return (x.assigned ?? Int.max) < (y.assigned ?? Int.max) }
            if x.related != y.related { return x.related > y.related }
            if x.open != y.open { return x.open < y.open }
            if x.total != y.total { return x.total > y.total }
            if x.first != y.first { return x.first < y.first }
            return a.key < b.key
        }
        let locale = Locale(identifier:"zh_CN")
        return ordered.map { name,item in
            let reason:String
            if item.related == 0 { reason = "共 \(item.total) 项" }
            else if item.phase == item.related { reason = (agile ? "同迭代":"同阶段")+" \(item.phase) 项" }
            else { reason = "相关 \(item.related) 项" }
            let latin = (name.applyingTransform(.toLatin,reverse:false) ?? name)
                .folding(options:[.diacriticInsensitive,.caseInsensitive],locale:locale)
                .split(whereSeparator:\.isWhitespace)
            return CardOwner(name:name,reason:reason+" · 未完成 \(item.open)",related:item.related,
                             open:item.open,selected:item.assigned != nil,
                             initials:String(latin.compactMap(\.first)),pinyin:latin.joined())
        }
    }

    func cardPhases(for task:Task?) -> [String] {
        var counts = [String:Int](), names = [String]()
        for t in tasks where !t.phase.isEmpty {
            if counts[t.phase] == nil { names.append(t.phase) }
            counts[t.phase,default:0] += 1
        }
        return names.sorted { a,b in
            if a == task?.phase || b == task?.phase { return a == task?.phase && a != b }
            return counts[a]! > counts[b]!
        }
    }
}

struct CardRule:Codable,Equatable {
    var key:String
    var op = "eq"
    var value = ""
}
struct CardSort:Codable,Equatable {
    var key:String
    var descending = false
}
struct CardQuery:Codable,Equatable {
    var text = ""
    var group = "status"
    var filters = [String]()
    var rules = [CardRule]()
    var any = false
    var sort = [CardSort]()
    var order = [Int]()

    func validate() throws {
        let groups:Set<String> = ["status","owner","phase","priority"]
        let keys = groups.union(["id","title","progress","due","blocked","note"])
        let filters:Set<String> = ["open","unowned","nodate","blocked","late","risk","high"]
        let operations:Set<String> = ["eq","no","has","blank","filled","lt","gt","today","soon","late"]
        try require(groups.contains(group) || group.hasPrefix("field-"),"此字段不能用于看板分列。")
        try require(Set(self.filters).isSubset(of:filters),"无法识别快捷筛选。")
        for key in rules.map(\.key)+sort.map(\.key) {
            try require(keys.contains(key) || key.hasPrefix("field-"),"无法识别字段「\(key)」。")
        }
        try require(rules.allSatisfy { operations.contains($0.op) },"无法识别筛选条件。")
        try require(Set(sort.map(\.key)).count == sort.count,"每个字段只能设置一次排序。")
        try require(Set(order).count == order.count && order.allSatisfy { $0 > 0 },"手动顺序需要不重复的任务编号。")
    }
}

// WPF can send just the options that differ from the defaults. Keep the same
// defaults for persisted views when a later version adds another option.
extension CardRule {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        key = try c.decode(String.self,forKey:.key)
        op = try c.decodeIfPresent(String.self,forKey:.op) ?? op
        value = try c.decodeIfPresent(String.self,forKey:.value) ?? value
    }
}
extension CardSort {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        key = try c.decode(String.self,forKey:.key)
        descending = try c.decodeIfPresent(Bool.self,forKey:.descending) ?? descending
    }
}
extension CardQuery {
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        text = try c.decodeIfPresent(String.self,forKey:.text) ?? text
        group = try c.decodeIfPresent(String.self,forKey:.group) ?? group
        filters = try c.decodeIfPresent([String].self,forKey:.filters) ?? filters
        rules = try c.decodeIfPresent([CardRule].self,forKey:.rules) ?? rules
        any = try c.decodeIfPresent(Bool.self,forKey:.any) ?? any
        sort = try c.decodeIfPresent([CardSort].self,forKey:.sort) ?? sort
        order = try c.decodeIfPresent([Int].self,forKey:.order) ?? order
    }
}
struct CardColumn:Encodable,Equatable {
    let key:String
    let title:String
    var ids = [Int]()
    var enabled = true
}
struct CardBoard:Encodable,Equatable {
    let ids:[Int]
    let columns:[CardColumn]
}
extension Task {
    var cardStatus:String {
        if progress < 100, let businessState { return businessState }
        return kanbanLane.rawValue
    }
}

extension Plan {
    // Enumerate choices before filtering so a filtered-out column remains a
    // valid drop target. Keys are stored values, never localized labels.
    func cardColumns(_ group:String) -> [CardColumn] {
        func option(_ o:FieldOption) -> CardColumn {
            CardColumn(key:o.id,title:o.name,enabled:o.disabled != true)
        }
        switch group {
        case "owner","phase":
            var names = Set<String>(), result = [CardColumn]()
            for task in tasks {
                let values = group == "owner" ? task.owner.parts : [task.phase]
                for name in values where !name.isEmpty && names.insert(name).inserted {
                    result.append(CardColumn(key:name,title:name))
                }
            }
            result.append(CardColumn(key:"",title:group == "owner" ? "未指派":agile ? "未安排迭代":"未分阶段"))
            return result
        case "priority":
            return ["高","中","低",""].map { CardColumn(key:$0,title:$0.isEmpty ? "无优先级":$0+"优先级") }
        default:
            if let field = fields?.columns.first(where:{ $0.id == group && $0.kind == .single }) {
                return field.options.map(option)+[CardColumn(key:"",title:"未填写")]
            }
            var result = KanbanLane.allCases.map {
                CardColumn(key:$0.rawValue,title:fields?.statesByName[$0.rawValue] ?? $0.title)
            }
            if let fields {
                result.insert(contentsOf:fields.business.map(option),at:result.count-1)
            }
            return result
        }
    }

    // Only return this column's edits. The normal save path handles schedule
    // checks, actual finish confirmation, revision history and undo.
    func cardMove(_ task:Task?, group:String, from:String, to:String) throws -> Fields {
        if task != nil && from == to { return [:] }
        switch group {
        case "owner":
            var names = task?.owner.parts ?? []
            let index = names.firstIndex(of:from) ?? names.count
            try require(from.isEmpty || index < names.count,"该任务已不在原负责人列，请重新选择。")
            names.removeAll { $0 == from }
            if !to.isEmpty && !names.contains(to) {
                try require(to.parts == [to],"请选择一位负责人。")
                names.insert(to,at:index)
            }
            var seen = Set<String>()
            return ["owner":names.filter { seen.insert($0).inserted }.joined(separator:"、")]
        case "phase":
            try require(task?.parentId == nil,"子任务沿用父任务的阶段，请在瀑布中拖动行首手柄调整层级。")
            return ["phase":to]
        case "priority":
            try require(["高","中","低",""].contains(to),"请选择高、中、低优先级或清空。")
            return ["priority":to]
        case "status":
            if KanbanLane(rawValue:to) == nil {
                try require(fields?.business.contains { $0.id == to && $0.disabled != true } == true,"该业务状态已移除或停用。")
                try require(task?.progress != 100,"请先重开已完成的任务，再设置业务状态。")
            }
            return ["status":to]
        default:
            guard let column = fields?.columns.first(where:{ $0.id == group && $0.kind == .single }) else {
                throw Issue("分列字段已移除，请重新选择。")
            }
            try require(to.isEmpty || column.options.contains { $0.id == to && $0.disabled != true },"该选项已移除或停用。")
            return [group:to]
        }
    }

    func cardBoard(_ view:CardQuery, today:Day = .today) -> CardBoard {
        let custom = fields?.columns ?? []
        let customByKey = Dictionary(uniqueKeysWithValues:custom.map { ($0.id,$0) })
        let group = view.group.hasPrefix("field-") && customByKey[view.group]?.kind != .single ? "status":view.group
        var columns = cardColumns(group)
        let columnIndex = Dictionary(columns.indices.map { (columns[$0].key,$0) },uniquingKeysWith:{ first,_ in first })
        let query = view.text.clean.lowercased()
        let exactID = query.first == "#" ? Int(query.dropFirst()):nil
        let locale = Locale(identifier:"zh_CN")
        let filters = Set(view.filters)

        // Comparisons use IDs. Text search also sees each custom option's label.
        var ranks = [String:[String:Int]]()
        var labels = [String:Fields]()
        for key in ["status","priority"] {
            for (i,item) in cardColumns(key).enumerated() where !item.key.isEmpty {
                ranks[key,default:[:]][item.key] = i
                labels[key,default:[:]][item.key] = item.title
            }
        }
        for column in custom {
            for (i,option) in column.options.enumerated() {
                ranks[column.id,default:[:]][option.id] = i
                labels[column.id,default:[:]][option.id] = option.name
            }
        }
        var dateStrings = [Day:String]()
        func dateText(_ day:Day) -> String {
            if let text = dateStrings[day] { return text }
            let text = day.description
            dateStrings[day] = text
            return text
        }
        func values(_ t:Task,_ key:String) -> [String] {
            switch key {
            case "id": return [String(t.id)]
            case "owner": return t.owner.parts
            case "phase": return t.phase.isEmpty ? []:[t.phase]
            case "title": return [t.title]
            case "note": return t.note.clean.isEmpty ? []:[t.note]
            case "status": return [t.cardStatus]
            case "priority": return t.priority.map { [$0] } ?? []
            case "due": return t.due.map { [dateText($0)] } ?? []
            case "blocked": return t.blocked.map { [$0] } ?? []
            case "progress": return t.unknownProgress ? []:[String(t.progress)]
            default: return t.values?[key] ?? []
            }
        }
        func compare(_ a:String,_ b:String,_ key:String) -> ComparisonResult {
            if a == b { return .orderedSame }
            if key == "due" { return a < b ? .orderedAscending:.orderedDescending }
            if let ai = ranks[key]?[a], let bi = ranks[key]?[b] { return ai < bi ? .orderedAscending:.orderedDescending }
            return a.compare(b,options:[.numeric,.caseInsensitive],locale:locale)
        }
        func overdue(_ t:Task) -> Bool {
            t.progress < 100 && (t.due ?? today) < today
        }
        func matches(_ t:Task,_ rule:CardRule) -> Bool {
            let key = rule.key
            if rule.op == "late" { return key == "due" && overdue(t) }
            if rule.op == "today" { return key == "due" && t.due == today }
            if rule.op == "soon" { return key == "due" && t.due.map { (today...today+6).contains($0) } == true }
            let actual = values(t,key)
            switch rule.op {
            case "blank": return actual.isEmpty
            case "filled": return !actual.isEmpty
            case "eq","no":
                let equal = rule.value.isEmpty ? actual.isEmpty:actual.contains(rule.value)
                return rule.op == "eq" ? equal:!equal
            case "has": return actual.contains { (labels[key]?[$0] ?? $0).lowercased().contains(rule.value) }
            case "lt","gt":
                guard let first = actual.first else { return false }
                // High priority sorts first, but "higher than medium" means high.
                let earlier = key == "priority" ? rule.op == "gt":rule.op == "lt"
                return compare(first,rule.value,key) == (earlier ? .orderedAscending:.orderedDescending)
            default: return false
            }
        }
        var rules = view.rules
        for i in rules.indices {
            let key = rules[i].key, v = rules[i].value.clean
            rules[i].value = v
            if rules[i].op == "has" { rules[i].value = v.lowercased() }
            else if key == "progress" { rules[i].value = v.trimmingCharacters(in:CharacterSet(charactersIn:"%％")) }
            else if key == "id", v.first == "#" { rules[i].value = String(v.dropFirst()) }
            else if key == "due", !v.isEmpty, let d = try? Day(v) { rules[i].value = d.description }
            else if let list = labels[key], list[v] == nil,let option = list.first(where:{ $0.value == v }) {
                rules[i].value = option.key
            }
        }
        // The first child follows its parent. Carry a matching phase name
        // down the outline before applying the filters to the leaf tasks.
        var matchingPhases = Set<Int>()
        var indices = tasks.indices.filter { i in
            let t = tasks[i]
            let inherited = t.parentId.map(matchingPhases.contains) ?? false
            if i+1 < tasks.count,tasks[i+1].parentId == t.id {
                if !query.isEmpty,exactID == nil,inherited || t.title.lowercased().contains(query) {
                    matchingPhases.insert(t.id)
                }
                return false
            }
            for token in filters {
                switch token {
                case "open": if t.progress == 100 { return false }
                case "unowned": if !t.owner.parts.isEmpty { return false }
                case "nodate": if t.due != nil { return false }
                case "blocked": if t.blocked == nil { return false }
                case "late": if !overdue(t) { return false }
                case "risk": if t.blocked == nil && !overdue(t) { return false }
                case "high": if t.priority != "高" { return false }
                default: return false
                }
            }
            if !rules.isEmpty {
                let keep = view.any ? rules.contains { matches(t,$0) }:rules.allSatisfy { matches(t,$0) }
                if !keep { return false }
            }
            if let exactID { return t.id == exactID }
            if query.isEmpty || inherited { return true }
            if t.title.lowercased().contains(query) { return true }
            let shown = [t.owner.isEmpty ? "未指派":t.owner,t.phase,t.note,t.blocked ?? "",t.status,
                         labels["status"]?[t.cardStatus] ?? "",t.priority.flatMap { labels["priority"]?[$0] } ?? "无优先级",
                         t.progressText,t.due.map(dateText) ?? "未设交期"]
            if shown.contains(where:{ $0.lowercased().contains(query) }) { return true }
            return (t.values ?? [:]).contains { key,items in
                items.contains { (labels[key]?[$0] ?? $0).lowercased().contains(query) }
            }
        }
        if !view.sort.isEmpty || !view.order.isEmpty {
            let order = Dictionary(view.order.enumerated().map { ($1,$0) },uniquingKeysWith:{ first,_ in first })
            // Precompute expensive owner splitting and date formatting once,
            // independent of the number of comparisons made by the sort.
            let sortValues = view.sort.map { item in
                tasks.map { values($0,item.key).first ?? "" }
            }
            indices.sort { a,b in
                for (i,item) in view.sort.enumerated() {
                    let x = sortValues[i][a], y = sortValues[i][b]
                    if x.isEmpty != y.isEmpty { return y.isEmpty }
                    let result = compare(x,y,item.key)
                    if result != .orderedSame { return item.descending ? result == .orderedDescending:result == .orderedAscending }
                }
                let x = order[tasks[a].id] ?? Int.max, y = order[tasks[b].id] ?? Int.max
                return x == y ? a < b:x < y
            }
        }
        for i in indices {
            let task = tasks[i], keys = values(task,group)
            if keys.count <= 1 {
                if let index = columnIndex[keys.first ?? ""] { columns[index].ids.append(task.id) }
            } else {
                for key in Set(keys) {
                    if let index = columnIndex[key] { columns[index].ids.append(task.id) }
                }
            }
        }
        return CardBoard(ids:indices.map { tasks[$0].id },columns:columns)
    }
}
