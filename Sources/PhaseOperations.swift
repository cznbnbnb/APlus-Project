import Foundation

struct PhaseSelection {
    let first:Int
    let depth:Int?
    let name:String
    let range:Range<Int>
    let span:Span?
}

extension Schedule {
    // A link may be acyclic by itself but turn into a loop when its source
    // becomes the phase that contains a predecessor of that same source.
    func validatePhaseEdit(from original:@autoclosure () throws -> Schedule) throws {
        let pinned = mixed && !phaseMembers.isEmpty && outline.tasks.contains { $0.fixed != nil && !$0.links.isEmpty }
        guard pinned || !phaseConflict.isEmpty else { return }
        let old = try original()
        if !phaseConflict.isEmpty,let phase = outline.tasks.first(where:{
            isPhase($0.id) && phaseConflict.contains($0.id) && !old.phaseConflict.contains($0.id)
        }) {
            throw Issue("「\(phase.title)」和子任务会通过前置关系相互等待。请先调整前置关系，或把任务放在其他阶段。")
        }
        if pinned && phaseMembers.keys.contains(where:{ dates[$0] != old.dates[$0] }) {
            try validatePinnedSuccessors(from:old)
        }
    }

    // An unchanged imported interval bypasses link scheduling. Don't
    // introduce or worsen a conflict with that fixed start.
    func validatePinnedSuccessors(from old:Schedule) throws {
        for task in outline.tasks where task.fixed != nil && !isPhase(task.id) && !pending.contains(task.id) {
            let cal = task.calendar(calendar), offset = max(0,task.duration-1)
            for link in timingTask(task).links {
                guard let before = old.dates[link.id],before != dates[link.id],!old.pending.contains(link.id) else { continue }
                let limit = try link.earliest(after:dates[link.id]!,offset:offset,calendar:cal)
                guard limit > task.fixed!.start else { continue }
                let previous = try link.earliest(after:before,offset:offset,calendar:cal)
                if limit > previous {
                    throw Issue("「\(task.title)」#\(task.id) 保留了原表日期 \(task.fixed!.start)，移动后受前置任务 #\(link.id) 限制，最早只能从 \(limit) 开始。未更改排期。")
                }
            }
        }
    }

    // Named phases are contiguous runs of the same path, not global names.
    // A task phase owns its descendants but keeps its own original task intact.
    func phase(first:Int,depth:Int?) throws -> PhaseSelection {
        guard let i = outline.index[first] else { throw Issue("找不到阶段首项 #\(first)。") }
        let tasks = outline.tasks, name:String, range:Range<Int>, span:Span?
        if let depth {
            let path = tasks[i].phases
            try require(path.indices.contains(depth),"任务 #\(first) 没有指定层级的阶段。")
            let prefix = path.prefix(depth+1)
            try require(i == 0 || !tasks[i-1].phases.starts(with:prefix),"任务 #\(first) 不是该阶段的首项，请重新选择阶段。")
            var end = i+1
            while end < tasks.count && (tasks[end].phase == tasks[i].phase || tasks[end].phases.starts(with:prefix)) { end += 1 }
            name = path[depth]
            range = i..<end
            span = phaseSummary(in:range).span
        } else {
            guard let summary = childPhases[first] else { throw Issue("任务 #\(first) 没有子任务，无法作为阶段操作。") }
            name = tasks[i].title
            range = i+1..<outline.end[i]
            span = summary.span
        }
        return PhaseSelection(first:first,depth:depth,name:name,range:range,span:span)
    }
}

extension Plan {
    // Before 2.16.3 hierarchy only affected presentation. Rebuild that exact
    // date projection when checking feedback against an older published copy.
    func scheduleBeforePhaseRollup() throws -> Schedule {
        var flat = self
        for i in flat.tasks.indices { flat.tasks[i].parentId = nil }
        return try Schedule(flat)
    }

    func dissolvingPhase(first:Int,depth:Int?,schedule:Schedule) throws -> Plan {
        let phase = try schedule.phase(first:first,depth:depth)
        var copy = self
        if let depth {
            for i in phase.range {
                var path = tasks[i].phases
                path.remove(at:depth)
                copy.tasks[i].phase = path.joined(separator:" / ")
            }
            // A promoted child must not silently become part of its neighbour.
            let lo = phase.range.lowerBound, hi = phase.range.upperBound
            for (inside,outside) in [(lo,lo-1),(hi-1,hi)] where tasks.indices.contains(outside) {
                let path = copy.tasks[inside].phases
                if path.indices.contains(depth),tasks[outside].phases.starts(with:path.prefix(depth+1)) {
                    throw Issue("解散「\(phase.name)」会将相邻的两个「\(path[depth])」阶段合并。请先给其中一个同名阶段改名。")
                }
            }
        } else {
            let parent = tasks[phase.range.lowerBound-1].parentId
            for i in phase.range where tasks[i].parentId == first { copy.tasks[i].parentId = parent }
        }
        _ = try Schedule(copy)
        return copy
    }

    func movingPhase(first:Int,depth:Int?,to day:Day,schedule:Schedule) throws -> Plan {
        let phase = try schedule.phase(first:first,depth:depth)
        guard let span = phase.span else { throw Issue("「\(phase.name)」全部待排，请先为任务安排日期。") }
        guard day != span.start else { return self }
        if !schedule.phaseConflict.isEmpty && phase.range.contains(where:{ schedule.phaseConflict.contains(tasks[$0].id) }) {
            throw Issue("阶段与后续任务相互等待，请先调整子任务的前置关系。整个阶段未移动。")
        }
        let rows = phase.range.filter { !schedule.isPhase(tasks[$0].id) && !schedule.pending.contains(tasks[$0].id) }
        var anchor:Day?
        for i in rows where schedule.dates[tasks[i].id]!.start == span.start {
            let next = try tasks[i].calendar(calendar).shift(day,by:0)
            anchor = min(anchor ?? next,next)
            if next == day { break }
        }
        guard let anchor,anchor != span.start else { return self }

        // Count project workdays once for the phase. Individual make-up days
        // only change the difference between the two calendars at each end.
        var offsets = [0], destinations = [Day](), cursor = anchor
        var targets = [Int:Day](), copy = self
        if anchor < start { copy.enableFlexibleDates() }
        for i in rows {
            let task = tasks[i], date = schedule.dates[task.id]!.start
            let target:Day
            if task.continuous == true {
                target = anchor + (date-span.start)
            } else {
                while offsets.count <= date-span.start {
                    let work = calendar.works(span.start + (offsets.count-1))
                    offsets.append(offsets.last! + (work ? 1:0))
                }
                let offset = offsets[date-span.start]
                while destinations.count <= offset {
                    let work = try calendar.shift(cursor,by:0)
                    destinations.append(work)
                    cursor = work+1
                }
                let base = destinations[offset]
                if let extra = task.extraDays {
                    var correction = 0
                    for d in Set(extra) where !calendar.works(d) {
                        if d >= span.start && d < date { correction += 1 }
                        if d >= anchor && d < base { correction -= 1 }
                    }
                    target = try task.calendar(calendar).shift(base,by:correction)
                } else { target = base }
            }
            targets[task.id] = target
            if let fixed = task.fixed {
                let cal = task.calendar(calendar), offset = max(0,task.duration-1)
                guard cal.works(fixed.start),try cal.shift(fixed.start,by:offset) == fixed.end else {
                    throw Issue("「\(task.title)」#\(task.id) 的原表日期 \(fixed.start) 至 \(fixed.end) 与当前日历下的工期 \(task.duration) 天不一致。请先调整这项任务的日期或工期，再移动阶段。")
                }
                copy.tasks[i].fixed = try Span(start:target,end:cal.shift(target,by:offset))
                if task.start != nil { copy.tasks[i].start = target }
            } else { copy.tasks[i].start = target }
            copy.tasks[i].legacyStart = nil
        }

        // First solve the requested positions together. Release temporary
        // anchors in dependency order wherever the same dates follow naturally.
        let projected = try Schedule(copy)
        var floors = [Int:Day](), recheck = false
        for id in projected.order {
            if let members = projected.phaseMembers[id] {
                let first = members.min { projected.dates[$0]!.start < projected.dates[$1]!.start }!
                floors[id] = floors[first]
                continue
            }
            let i = projected.outline.index[id]!
            var task = projected.timingTask(copy.tasks[i])
            if let target = targets[id],tasks[i].start == nil,tasks[i].fixed == nil {
                task.start = nil
                let origin = task.origin(copy,after:floors)
                let natural = try task.calendar(calendar).shift(origin,by:0)
                if natural == target || (natural < target && projected.driving[id]?.isEmpty == false) {
                    copy.tasks[i].start = nil
                    // Only a floor earlier than the project's default start
                    // can change a successor's placement after release.
                    if origin < min(start,target) { recheck = true }
                    floors[id] = origin
                    continue
                }
                task.start = target
            }
            let origin = task.origin(copy,after:floors)
            floors[id] = min(origin,task.fixed?.start ?? origin)
        }
        let result = try recheck ? Schedule(copy):projected
        for i in rows {
            let task = tasks[i], requested = targets[task.id]!, actual = result.dates[task.id]!.start
            if task.fixed != nil {
                // Fixed rows bypass normal placement even when moved toward a
                // predecessor whose dates did not change.
                let cal = task.calendar(calendar)
                for link in result.timingTask(task).links {
                    let limit = try link.earliest(after:result.dates[link.id]!,offset:max(0,task.duration-1),calendar:cal)
                    if requested < limit {
                        throw Issue("「\(task.title)」#\(task.id) 受前置任务 #\(link.id) 限制，最早只能从 \(limit) 开始。整个阶段未移动。")
                    }
                }
            }
            guard actual != requested else { continue }
            let reason = result.driving[task.id]?.first.map { "受前置任务 #\($0) 限制，" } ?? ""
            throw Issue("「\(task.title)」#\(task.id) \(reason)无法从 \(requested) 开始，排期结果为 \(actual)。整个阶段未移动。")
        }
        if schedule.mixed { try result.validatePinnedSuccessors(from:schedule) }
        return copy
    }
}
