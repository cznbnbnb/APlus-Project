import Foundation

enum ReplayScope {
    case events, ai, all
}

struct ReplayNotice:Equatable {
    let first:Int
    let last:Int
    var seen:Int
    let source:String
    var scope:ReplayScope = .events
    var rangeName:String = ""
    var actor:String { source.hasPrefix("AI · ") ? "AI" : source.hasPrefix("CLI · ") ? "命令行" : "外部" }
    var unread:Bool { seen == 0 }
}

struct ReplayVersion {
    let revision:Revision
    let moved:Set<Int>?
}

enum ReplayAction:String,Codable {
    case add = "新增", remove = "删除", move = "移动", edit = "修改", finish = "完成", cascade = "联动", project = "项目"
    static let displayOrder:[ReplayAction] = [.add,.edit,.move,.finish,.cascade,.project,.remove]
    var swatch:String {
        switch self {
        case .add: return "blue"
        case .remove: return "amber"
        case .move: return "replayMove"
        case .edit: return "replayEdit"
        case .finish: return "done"
        case .cascade: return "replayCascade"
        case .project: return "sub"
        }
    }
}

// The report and the player read the same fields. User text may itself contain
// arrows, bullets, newlines and URLs, so it must never be parsed as a diff.
struct ReplayField {
    let name:String
    let before:String
    let after:String
    var changed:Bool { before != after }
    var comparison:String {
        if before.isEmpty { return after.isEmpty ? "—":after }
        if after.isEmpty { return before+" → 已清除" }
        return changed ? before+" → "+after:after
    }
    init(_ name:String,_ before:String,_ after:String) {
        self.name = name; self.before = before; self.after = after
    }
}

struct ReplayItem {
    let id:Int?
    let name:String
    let action:ReplayAction
    let dates:[ReplayField]
    let fields:[ReplayField]
    let shift:String
    let direction:Int
    var rescheduled:Bool { !shift.isEmpty }
    var timeChange:Bool {
        dates.contains(where:\.changed) || fields.contains { ["目标日","最早开始","工期","实际完工","剩余工期","项目开始","排期方式"].contains($0.name) }
    }
    var brief:String {
        if rescheduled { return shift }
        if action == .add || action == .remove {
            let labels = dates.map { action == .add ? $0.after:$0.before }
            return labels.first == labels.last ? (labels.first ?? ""):labels.joined(separator:" 至 ")
        }
        guard let first = fields.first else { return "排期不变" }
        if first.name == "描述" { return first.before.isEmpty ? "补充任务描述":first.after.isEmpty ? "清除任务描述":"更新任务描述" }
        if first.name == "名称" { return "任务更名" }
        if first.name == "前置" { return "调整前置关系" }
        if first.name == "行序" { return "第 \(first.before) 行 → 第 \(first.after) 行" }
        if first.before.count+first.after.count > 32 { return "更新"+first.name }
        return first.name+"  "+first.comparison
    }
    let milestone:Bool
    let oldRow:Int?
    let newRow:Int?
    var row:Int? { newRow ?? oldRow }
    var location:String {
        guard let id,let row else { return "项目设置" }
        let label = action == .remove ? "原第 \(row) 行" : "第 \(row) 行"
        return "\(label)  ·  ID #\(id)"
    }
}

// Only the last played action for a task is visible. Never keep whole plans,
// long notes or animation surfaces in the editor just to colour a row.
struct ReplayMarks:Codable,Equatable {
    struct Snapshot:Codable,Equatable {
        let revision:String
        let marks:ReplayMarks
        let hidden:Bool
    }
    struct Removal:Codable,Equatable {
        let id:Int
        let row:Int
        let name:String
        var title:String { "原第 \(row) 行 · \(name)" }
    }
    private(set) var rows = [Int:ReplayAction]()
    private(set) var removed = [Removal]()
    private(set) var counts = [ReplayAction:Int]()
    var isEmpty:Bool { counts.isEmpty }

    mutating func record(_ items:[ReplayItem],in schedule:Schedule) {
        var project = counts[.project] != nil
        // The selected steps can have intervening manual versions. A restored
        // task is no longer a deletion, and a deleted task cannot tint a neighbour.
        let index = schedule.outline.index
        var deleted = Dictionary(uniqueKeysWithValues:removed.map { ($0.id,$0) })
        for item in items {
            guard let id = item.id else { project = true; continue }
            if item.action == .remove,let row = item.oldRow {
                deleted[id] = Removal(id:id,row:row,name:item.name)
                rows[id] = nil
            } else {
                deleted[id] = nil
                rows[id] = item.action
            }
        }
        rows = rows.filter { index[$0.key] != nil }
        removed = deleted.values.filter { index[$0.id] == nil }.sorted { ($0.row,$0.id)<($1.row,$1.id) }
        counts.removeAll(keepingCapacity:true)
        for action in rows.values { counts[action,default:0] += 1 }
        if project { counts[.project] = 1 }
        if !removed.isEmpty { counts[.remove] = removed.count }
    }
}

// A transition is one committed before/after pair. It is never applied to the open document.
struct ReplayTransition {
    let before:Schedule
    let after:Schedule
    let impact:Impact
    let items:[ReplayItem]
    let deliveryTitle:String
    let deliveryDates:String
    var delivery:String { deliveryDates.isEmpty ? deliveryTitle:deliveryTitle+"  ·  "+deliveryDates }
    var old:Plan { impact.original! }
    var new:Plan { impact.revised }
    var priority:ReplayItem? { items.first(where:\.milestone) ?? items.first }
    var summary:String {
        var counts = [String]()
        for key in [ReplayAction.add,.edit,.move,.finish,.remove,.cascade,.project] {
            let n = items.lazy.filter { $0.action == key }.count
            if n > 0 { counts.append(key.rawValue+" \(n)") }
        }
        return counts.isEmpty ? "计划内容无净变化" : counts.joined(separator:"  ·  ")
    }

    init(_ old:Plan,_ new:Plan,before previous:Schedule? = nil,after current:Schedule? = nil,
         moved:Set<Int>? = nil) throws {
        let a = try previous ?? Schedule(old)
        let b = try current ?? Schedule(new)
        before = a; after = b
        // A file diff can't tell which displaced neighbours the author touched. Keep
        // the longest ordered subsequence fixed. Explicit CLI move targets take precedence.
        var realMoves = moved ?? []
        if moved == nil {
            let common = new.tasks.compactMap { a.outline.index[$0.id] }
            var tails = [Int](), parent = [Int](repeating:-1,count:common.count)
            for i in common.indices {
                var low = 0, high = tails.count
                while low < high {
                    let mid = (low+high)/2
                    if common[tails[mid]] < common[i] { low = mid+1 } else { high = mid }
                }
                if low > 0 { parent[i] = tails[low-1] }
                if low == tails.count { tails.append(i) } else { tails[low] = i }
            }
            if tails.count < common.count {
                var cursor = tails.last ?? -1
                realMoves = Set(common.map { old.tasks[$0].id })
                while cursor >= 0 { realMoves.remove(old.tasks[common[cursor]].id); cursor = parent[cursor] }
            }
        }
        let diff = try Impact(old,new,after:b,before:a,movedIDs:realMoves)
        impact = diff
        func offset(_ start:Day,_ end:Day) -> String {
            guard start != end else { return "不变" }
            let count = new.calendar.count(from:min(start,end)+1,to:max(start,end))
            let direction = end > start ? "推迟" : "提前"
            return direction+(count == 0 ? " \(abs(end-start)) 个自然日" : " \(count) 个工作日")
        }
        let oldEnd = old.tasks.isEmpty ? nil:diff.beforeEnd
        let newEnd = diff.awaitingDates || new.tasks.isEmpty ? nil:diff.afterEnd
        switch (oldEnd,newEnd) {
        case let (start?,end?):
            deliveryTitle = "交付"+offset(start,end)
            deliveryDates = start == end ? end.description:"\(start) → \(end)"
        case let (nil,end?):
            deliveryTitle = "确定交付日"; deliveryDates = end.description
        case let (start?,nil):
            deliveryTitle = "交付日期待排"; deliveryDates = "\(start) → 待排"
        case (nil,nil):
            deliveryTitle = "交付日期待排"; deliveryDates = "暂无已排期任务"
        }
        let byID = Dictionary(grouping:diff.changes,by:\.id)
        var result = [ReplayItem]()
        for (key,changes) in byID {
            guard let id = key else {
                let fields = changes.filter { $0.field != "预计交付" }.map { ReplayField($0.field,$0.before,$0.after) }
                if !fields.isEmpty {
                    result.append(ReplayItem(id:nil,name:new.name,action:.project,dates:[],fields:fields,
                        shift:"",direction:0,milestone:false,oldRow:nil,newRow:nil))
                }
                continue
            }
            let i = a.outline.index[id], j = b.outline.index[id]
            let earlier = i.map { old.tasks[$0] }, later = j.map { new.tasks[$0] }
            let task = later ?? earlier!
            let phase = (j == nil ? a:b).childPhases[id]
            let stone = phase == nil && (earlier?.duration == 0 || later?.duration == 0)
            let action:ReplayAction
            if i == nil { action = .add }
            else if j == nil { action = .remove }
            else if phase == nil && earlier?.progress != 100 && task.progress == 100 { action = .finish }
            else if realMoves.contains(id) && i != j { action = .move }
            else if earlier == later { action = .cascade }
            else { action = .edit }

            // Pending entries have internal placeholder dates, not real commitments.
            let prior = a.pendingLabel(id), current = b.pendingLabel(id)
            let x = prior == nil ? a.dates[id]:nil, y = current == nil ? b.dates[id]:nil
            let single = stone && (earlier?.duration ?? 0) == 0 && (later?.duration ?? 0) == 0
            var dates = [ReplayField(single ? "里程碑日":"开始",prior ?? x?.start.description ?? "",current ?? y?.start.description ?? "")]
            if !single && (x != nil || y != nil) {
                dates.append(ReplayField("结束",x?.end.description ?? "",y?.end.description ?? ""))
            }
            var shift = "", direction = 0
            if let x,let y,x != y {
                let finish = x.end != y.end
                let from = finish ? x.end:x.start, to = finish ? y.end:y.start
                direction = to-from
                shift = (single ? "":finish ? "结束":"开始")+offset(from,to)
            } else if i != nil && j != nil && prior != current {
                shift = current.map { "转为"+$0 } ?? "已排期"
            }

            var fields = [ReplayField]()
            if action == .add || action == .remove {
                func attribute(_ name:String,_ value:String) {
                    if !value.isEmpty { fields.append(ReplayField(name,i == nil ? "":value,j == nil ? "":value)) }
                }
                if let phase {
                    attribute("阶段","\(phase.count) 项任务")
                    attribute("工期",phase.duration.map { "\($0) 天" } ?? "待排")
                    attribute("进度","\(phase.progress)%")
                } else {
                    attribute("目标日",task.due?.description ?? "")
                    attribute("优先级",task.priority ?? "")
                    attribute("受阻",task.blocked ?? "")
                    if !stone { attribute("工期","\(task.duration) 天") }
                    attribute("责任人",task.owner)
                    attribute("阶段",task.phase)
                    attribute("前置",(i == nil ? b:a).outline.predecessors(task))
                    attribute("状态",(i == nil ? new:old).statusText(task))
                }
                if action == .remove {
                    let dependents = old.tasks.filter { target in
                        b.outline.index[target.id] != nil && target.links.contains { $0.id == id }
                    }.map(\.title)
                    attribute("解除依赖",dependents.joined(separator:"、"))
                }
                if phase == nil { attribute("描述",task.note) }
            } else {
                // Dates first, then other edited values. Long free text stays last.
                for field in changes where field.field != "排期" && field.field != "联动" {
                    switch field.field {
                    case "工期","剩余工期":
                        fields.append(ReplayField(field.field,field.before.isEmpty ? "":field.before+" 天",
                                                   field.after.isEmpty ? "":field.after+" 天"))
                    case "前置":
                        fields.append(ReplayField("前置",a.outline.predecessors(earlier!),b.outline.predecessors(task)))
                    default: fields.append(ReplayField(field.field,field.before,field.after))
                    }
                }
                let order = ["目标日","最早开始","工期","实际完工","剩余工期","行序","前置","进度"]
                fields.sort { (order.firstIndex(of:$0.name) ?? order.count) < (order.firstIndex(of:$1.name) ?? order.count) }
            }
            result.append(ReplayItem(id:id,name:task.title,action:action,dates:dates,fields:fields,shift:shift,
                                     direction:direction,milestone:stone,oldRow:i.map { $0+1 },newRow:j.map { $0+1 }))
        }
        items = result.sorted {
            let r1 = $0.row ?? 0, r2 = $1.row ?? 0
            return r1 == r2 ? ($0.id ?? 0) < ($1.id ?? 0) : r1 < r2
        }
    }
}

struct ReplayRegion {
    let lower:Int
    var upper:Int
    var changes:[ReplayItem]
    var focus:ReplayItem { changes.first(where:\.milestone) ?? changes[0] }
    var label:String {
        let rows = changes.compactMap(\.row)
        guard let low = rows.min(),let high = rows.max() else { return "项目" }
        return low == high ? "第 \(low) 行" : "\(low)–\(high) 行"
    }
}

struct ReplayFraming {
    let groups:[ReplayRegion]
    let featured:[Int]

    init(_ items:[ReplayItem],capacity:Int,selected:Int? = nil,page:Int? = nil,position:(ReplayItem)->Int?) {
        let ordered = items.compactMap { item in position(item).map { ($0,item) } }.sorted { $0.0 < $1.0 }
        let space = max(1,capacity-3)
        var parts = [ReplayRegion]()
        for (row,item) in ordered {
            if let last = parts.last,row-last.lower < space {
                let n = parts.count-1
                parts[n].upper = row; parts[n].changes.append(item)
            } else {
                parts.append(ReplayRegion(lower:row,upper:row,changes:[item]))
            }
        }
        groups = parts
        if let selected,let match = parts.firstIndex(where:{ $0.changes.contains { $0.id==selected } }) {
            featured = [match]
        } else if parts.count == 2,capacity>=7,parts.allSatisfy({ $0.upper-$0.lower+1 <= (capacity-3)/2 }) {
            featured = [0,1]
        } else if !parts.isEmpty {
            featured = [page.map { min($0,parts.count-1) } ?? parts.firstIndex(where:{ $0.changes.contains(where:\.milestone) }) ?? 0]
        } else { featured = [] }
    }
}

extension Library {
    func transition(_ version:ReplayVersion,of file:URL) throws -> ReplayTransition {
        let number = version.revision.number
        let a = try scheduledVersion(number-1,of:file)
        let b = try scheduledVersion(number,of:file)
        return try ReplayTransition(a.plan,b.plan,before:a.schedule,after:b.schedule,moved:version.moved)
    }
}

// Only the net result and the row descriptions stay resident in the report.
// During playback we decode the current pair of snapshots on demand.
struct ReplayReport {
    let file:URL
    let notice:ReplayNotice
    let versions:[ReplayVersion]
    let net:ReplayTransition
    let steps:[[ReplayItem]]
    let actor:String
    // A personal edit between two AI saves must not appear as an AI change.
    // Compare each retained step with its own immediate predecessor in that case.
    var interleaved:Bool { versions.last!.revision.number - versions[0].revision.number + 1 != versions.count }
    var changes:[ReplayItem] { interleaved ? steps.flatMap { $0 }:net.items }
    // Follow a real chain of driving dependencies. A nearby edit alone is not
    // evidence that it caused a milestone to move.
    var milestonePath:[ReplayItem] {
        if interleaved {
            let stones = changes.filter(\.milestone)
            guard let focus = stones.first(where:\.rescheduled) ?? stones.first else { return [] }
            return [focus]
        }
        let changes = net.items.filter { $0.milestone }
        let moved = Set(net.impact.shifted.map(\.id))
        let dated = changes.filter { moved.contains($0.id!) }
        guard let focus = dated.max(by:{ net.after.dates[$0.id!]!.end < net.after.dates[$1.id!]!.end }) ?? changes.first
        else { return [] }
        var path = [focus]
        if dated.isEmpty { return path }
        let shifted = Dictionary(uniqueKeysWithValues:net.items.compactMap { item in item.id.map { ($0,item) } })
        var current = focus.id!
        let schedule = net.after.dates[current]!.end >= net.before.dates[current]!.end ? net.after:net.before
        while let parent = schedule.driving[current]?.first(where:moved.contains),let item = shifted[parent] {
            path.append(item); current = parent
            if item.action != .cascade { break }
        }
        return path.reversed()
    }
    init(file:URL,notice:ReplayNotice,library:Library) throws {
        self.file = file; self.notice = notice
        let entries = try library.replayVersions(file,from:notice.first,through:notice.last,scope:notice.scope)
        guard notice.first>1,notice.first<=notice.last else { throw Issue("请选择两个不同的版本。") }
        guard let first = entries.first else {
            throw Issue(notice.scope == .ai ? "所选区间没有 AI 修改，请调整范围或选择全部来源。":"所选区间没有可回放的修改。")
        }
        versions = entries
        let sources = Set(entries.map { $0.revision.source.components(separatedBy:" · ").first ?? "" })
        actor = sources == ["AI"] ? "AI" : sources == ["CLI"] ? "命令行" : "变更"
        if entries.count == 1 {
            let only = try library.transition(entries[0],of:file)
            net = only; steps = [only.items]
        } else {
            var changes = [[ReplayItem]]()
            var moves = Set<Int>(), annotated = true
            let start = try library.scheduledVersion(first.revision.number-1,of:file)
            var last = start,number = first.revision.number-1
            for entry in entries {
                let n = entry.revision.number
                let prior = try number==n-1 ? last:library.scheduledVersion(n-1,of:file)
                last = try library.scheduledVersion(n,of:file); number = n
                let pair = try ReplayTransition(prior.plan,last.plan,before:prior.schedule,after:last.schedule,moved:entry.moved)
                changes.append(pair.items)
                if let ids = entry.moved { moves.formUnion(ids) }
                else if !pair.impact.moved.isEmpty { annotated = false }
            }
            steps = changes
            net = try ReplayTransition(start.plan,last.plan,before:start.schedule,after:last.schedule,
                                       moved:annotated ? moves:nil)
        }
    }
}
