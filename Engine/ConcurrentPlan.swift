import Foundation

// Only reached after the file lock has rejected a stale save. Compare stored
// fields by immutable task ID. Derived dates and row numbers are recomputed.
struct ConcurrentPlan {
    let plan:Plan
    let conflicts:[String]

    init(base:Plan,local:Plan,disk:Plan,preferLocal:Bool = true) throws {
        var conflicts = [String]()
        func choose<T:Equatable>(_ original:T,_ mine:T,_ theirs:T,_ label:String) -> T {
            if mine == original { return theirs }
            if theirs == original || mine == theirs { return mine }
            func shown(_ value:T) -> String {
                let text = String(describing:value)
                if text.isEmpty || text=="nil" { return "空" }
                if text.hasPrefix("Optional(") { return String(text.dropFirst(9).dropLast().prefix(64)) }
                return String(text.prefix(64))
            }
            conflicts.append("\(label)\n我的修改  \(shown(mine))\n文件修改  \(shown(theirs))")
            return preferLocal ? mine:theirs
        }
        var result = disk
        result.fields = choose(base.fields,local.fields,disk.fields,"字段设置")
        result.edition = choose(base.edition,local.edition,disk.edition,"交付版本")
        result.name = choose(base.name,local.name,disk.name,"项目名称")
        result.calendar = choose(base.calendar,local.calendar,disk.calendar,"工作日历")
        result.start = choose(base.start,local.start,disk.start,"项目开始日")
        result.layout = choose(base.layout,local.layout,disk.layout,"表格排版")
        result.baseline = choose(base.baseline,local.baseline,disk.baseline,"项目基线")
        result.version = max(local.version,disk.version)
        result.nextId = max(local.nextId,disk.nextId)
        let before = Dictionary(uniqueKeysWithValues:base.tasks.map { ($0.id,$0) })
        let mine = Dictionary(uniqueKeysWithValues:local.tasks.map { ($0.id,$0) })
        let theirs = Dictionary(uniqueKeysWithValues:disk.tasks.map { ($0.id,$0) })
        let priorIDs = base.tasks.map(\.id), localIDs = local.tasks.map(\.id), diskIDs = disk.tasks.map(\.id)
        // A provisional row and a CLI add can independently reserve the same ID.
        // Keep published IDs and insert the local run before its original neighbor.
        if (diskIDs != priorIDs || disk.nextId > base.nextId),local.tasks.count > base.tasks.count,
           let first = local.tasks.firstIndex(where:{ $0.id >= base.nextId }),
           local.tasks.filter({ $0.id < base.nextId }) == base.tasks {
            let count = local.tasks.count-base.tasks.count
            let block = local.tasks[first..<(first+count)]
            let parent = local.tasks[first].parentId
            let start = max(disk.nextId,base.nextId)
            try require(start < Int.max-count && block.allSatisfy { task in
                task.id >= base.nextId && task.parentId == parent && (task.parentId ?? 0)<base.nextId &&
                task.links.allSatisfy { $0.id < base.nextId }
            },"新增的任务层级或依赖无法直接合并。")
            var fields = Fields()
            if first<base.tasks.count,base.tasks[first].parentId==parent {
                fields["before"] = String(base.tasks[first].id)
            } else if let parent { fields["parent"] = String(parent) }
            let slot = try disk.insertionSlot(fields)
            try require(slot.parentId==parent,"插入位置的父任务已经改变。")
            let rows = block.enumerated().map { offset,task -> Task in
                var copy = task
                copy.id = start+offset
                return copy
            }
            result.tasks.insert(contentsOf:rows,at:slot.index)
            result.nextId = start+count
            plan = result
            self.conflicts = conflicts
            return
        }
        if localIDs != priorIDs && diskIDs != priorIDs {
            try require(localIDs == diskIDs && localIDs.allSatisfy { before[$0] != nil },
                        "双方同时增删或调整了任务顺序。")
        }
        for t in base.tasks {
            if mine[t.id] == nil,let remote = theirs[t.id],remote != t {
                throw Issue("你移除的「\(t.title)」已被其他程序修改。")
            }
            if theirs[t.id] == nil,let local = mine[t.id],local != t {
                throw Issue("你修改的「\(t.title)」已在文件中移除。")
            }
        }
        result.tasks = (localIDs == priorIDs ? disk.tasks:local.tasks).map { item in
            guard let b = before[item.id],let l = mine[item.id],let r = theirs[item.id] else { return item }
            if b == l { return r }
            if b == r || l == r { return l }
            var combined = r
            func field<T:Equatable>(_ key:WritableKeyPath<Task,T>,_ name:String) {
                combined[keyPath:key] = choose(b[keyPath:key],l[keyPath:key],r[keyPath:key],"「\(b.title.prefix(36))」· \(name)")
            }
            field(\.values,"自定义字段"); field(\.businessState,"业务状态")
            field(\.title,"任务名称"); field(\.owner,"责任人"); field(\.phase,"阶段")
            field(\.note,"任务描述"); field(\.due,"目标日"); field(\.parentId,"父任务")
            field(\.start,"开始日期"); field(\.duration,"工期"); field(\.links,"前置任务")
            field(\.progress,"进度"); field(\.state,"状态"); field(\.actual,"实际完工")
            field(\.blocked,"受阻原因"); field(\.remaining,"剩余工期"); field(\.asOf,"统计日")
            field(\.unscheduled,"待排"); field(\.continuous,"连续工作"); field(\.extraDays,"补班日")
            field(\.legacyStart,"原开始日"); field(\.fixed,"固定日期"); field(\.source,"导入来源")
            return combined
        }
        plan = result
        self.conflicts = conflicts
    }
}
