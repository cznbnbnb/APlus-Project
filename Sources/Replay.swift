import Foundation

struct ReplayNotice:Equatable {
    let first:Int
    let last:Int
    var seen:Int
    let source:String
    var actor:String { source.hasPrefix("AI · ") ? "AI" : source.hasPrefix("CLI · ") ? "命令行" : "外部" }
    var unread:Bool { seen == 0 }
}

struct ReplayVersion {
    let revision:Revision
    let moved:Set<Int>?
}

enum ReplayAction:String {
    case add = "新增", remove = "删除", move = "移动", edit = "修改", finish = "完成", cascade = "联动", project = "项目"
}

struct ReplayItem {
    let id:Int?
    let name:String
    let action:ReplayAction
    let detail:String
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
            let direction = end > start ? "晚" : "早"
            return direction+(count == 0 ? " \(abs(end-start)) 个自然日" : " \(count) 个工作日")
        }
        if let start = diff.beforeEnd,!diff.awaitingDates,start != diff.afterEnd {
            deliveryTitle = "交付"+offset(start,diff.afterEnd)
            deliveryDates = "\(start) → \(diff.afterEnd)"
        } else { deliveryTitle = diff.delivery; deliveryDates = "" }
        let byID = Dictionary(grouping:diff.changes,by:\.id)
        var result = [ReplayItem]()
        for key in byID.keys {
            let fields = byID[key]!
            guard let id = key else {
                let details = fields.filter { $0.field != "预计交付" }
                if !details.isEmpty {
                    result.append(ReplayItem(id:nil,name:new.name,action:.project,
                        detail:details.map { "\($0.field)  \($0.before) → \($0.after)" }.joined(separator:"   ·   "),
                        milestone:false,oldRow:nil,newRow:nil))
                }
                continue
            }
            let i = a.outline.index[id], j = b.outline.index[id]
            let earlier = i.map { old.tasks[$0] }, later = j.map { new.tasks[$0] }
            let task = later ?? earlier!
            let stone = earlier?.duration == 0 || later?.duration == 0
            let action:ReplayAction
            var details = [String]()
            if i == nil || j == nil {
                action = i == nil ? .add : .remove
                let s = i == nil ? b : a
                if let pending = s.pendingLabel(id) { details.append(pending) }
                else if let span = s.dates[id] {
                    details.append(span.start == span.end ? span.end.description : "\(span.start) 至 \(span.end)")
                    details.append(stone ? "里程碑":"\(task.duration) 天")
                }
                if !task.owner.isEmpty { details.append(task.owner) }
                if action == .remove {
                    let dependents = old.tasks.filter { target in
                        b.outline.index[target.id] != nil && target.links.contains { $0.id == id }
                    }.map(\.title)
                    if !dependents.isEmpty { details.append("解除依赖 · "+dependents.joined(separator:"、")) }
                }
            } else {
                if earlier?.progress != 100 && task.progress == 100 { action = .finish }
                else if realMoves.contains(id) && i != j { action = .move }
                else if earlier == later { action = .cascade }
                else { action = .edit }
                for field in fields {
                    if field.field == "行序" { details.append("第 \(field.before) 行 → 第 \(field.after) 行") }
                    else if (field.field=="联动" || field.field=="排期"),let x = a.dates[id],let y = b.dates[id],
                            !a.pending.contains(id),!b.pending.contains(id),x.end != y.end {
                        let hint = offset(x.end,y.end)
                        details.append("\(field.before) → \(field.after)（\(hint)）")
                    } else {
                        details.append("\(field.field)  \(field.before.isEmpty ? "空" : field.before) → \(field.after.isEmpty ? "空" : field.after)")
                    }
                }
            }
            result.append(ReplayItem(id:id,name:task.title,action:action,detail:details.joined(separator:"   ·   "),
                                     milestone:stone,oldRow:i.map { $0+1 },newRow:j.map { $0+1 }))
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

    init(_ items:[ReplayItem],capacity:Int,selected:Int? = nil,position:(ReplayItem)->Int?) {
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
            featured = [parts.firstIndex(where:{ $0.changes.contains(where:\.milestone) }) ?? 0]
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
    // Follow a real chain of driving dependencies. A nearby edit alone is not
    // evidence that it caused a milestone to move.
    var milestonePath:[ReplayItem] {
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
        let entries = try library.replayVersions(file,from:notice.first,through:notice.last)
        guard !entries.isEmpty,notice.first>1 else { throw Issue("该版本没有可对照的上一版。") }
        versions = entries
        let sources = Set(entries.map { $0.revision.source.components(separatedBy:" · ").first ?? "" })
        actor = sources == ["AI"] ? "AI" : sources == ["CLI"] ? "命令行" : "变更"
        if entries.count == 1 {
            let only = try library.transition(entries[0],of:file)
            net = only; steps = [only.items]
        } else {
            var changes = [[ReplayItem]]()
            var moves = Set<Int>(), annotated = true
            let start = try library.scheduledVersion(notice.first-1,of:file)
            var last = start,number = notice.first-1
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
