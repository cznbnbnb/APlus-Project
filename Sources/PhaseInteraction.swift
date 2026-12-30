import Cocoa

// Hold the original scale and dates until mouse-up, even in fit-to-window mode.
final class PhaseMotion {
    let phase:PhaseSelection, origin:CGFloat, unit:CGFloat, start:Day
    var offset = 0
    var destination:Span?
    var result:Plan?
    init(_ phase:PhaseSelection,start:Day,at x:CGFloat,unit:CGFloat) {
        self.phase = phase
        self.start = start
        self.origin = x
        self.unit = unit
    }
}

extension Schedule.PhaseSummary {
    func field(_ column:Column,fullDate:Bool = true) -> String {
        switch column {
        case .progress: return "\(progress)%"
        case .duration: return duration.map { "\($0) 天" } ?? "待排"
        case .start,.end:
            guard let day = column == .start ? start:end else { return "待排" }
            return fullDate ? day.description:day.short
        default: return ""
        }
    }
}

extension Board {
    func toggleChildren(_ id:Int) {
        if !folded.insert(id).inserted { folded.remove(id) }
        refreshDisclosure()
    }
    func phaseAt(_ row:Int) -> PhaseSelection? {
        guard rows.indices.contains(row) else { return nil }
        switch rows[row] {
        case .group(let group):
            return PhaseSelection(first:group.key.first,depth:group.key.depth,name:group.name,range:group.range,span:group.summary.span)
        case .task(let i):
            let t = plan.tasks[i]
            guard let summary = schedule.childPhases[t.id] else { return nil }
            return PhaseSelection(first:t.id,depth:nil,name:t.title,range:i+1..<schedule.outline.end[i],span:summary.span)
        }
    }

    func phaseRect(_ span:Span,_ row:Int) -> Rect {
        let left = x(span.start)+1
        return Rect(x:left,y:y(row)+rowH/2-4,width:max(5,x(span.end+1)-1-left),height:8)
    }
    func drawPhase(_ name:String,_ summary:Schedule.PhaseSummary,row:Int,closed:Bool,active:Bool) {
        let mid = y(row)+rowH/2
        var left = split+6, right = split+chartWidth-5
        if let span = summary.span {
            let track = phaseRect(span,row)
            let lit = active || (hoverRow == row && pointer.x >= split && track.insetBy(dx:-4,dy:-5).contains(pointer))
            let ink = lit ? Ink.blue:Ink.summary
            box(track,ink.withAlphaComponent(lit ? 0.42:0.31),4)
            if summary.progress>0 {
                box(Rect(x:track.minX,y:track.minY,width:max(3,track.width*CGFloat(summary.progress)/100),height:8),ink,4)
            }
            if lit {
                for edge in [track.minX,track.maxX] {
                    box(Rect(x:edge-1.5,y:mid-5,width:3,height:10),ink,1.5)
                }
            }
            if track.minX-left >= min(220,chartWidth*0.35) { right = track.minX-5 }
            else if right-track.maxX > 92 { left = track.maxX+6 }
            else if timelineOnly {
                // Keep both ends of a full-width phase grabbable.
                left = max(left,track.minX+9)
                right = min(right,track.maxX-9)
            }
        }
        guard timelineOnly,right-left>=35 else { return }
        let title = summary.start == nil ? name+" · 待排":name
        let w = min(right-left,ceil((title as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:12,weight:.semibold)]).width)+31)
        let tag = Rect(x:left,y:mid-9,width:w,height:18)
        box(tag,Ink.stage,4)
        icon(closed ? "chevron.right":"chevron.down",left+9,mid,10,Ink.sub)
        label(title,Rect(x:left+19,y:tag.minY,width:w-22,height:18),12,Ink.text,.semibold)
    }

    func previewPhase(_ motion:PhaseMotion,at x:CGFloat) {
        let offset = abs(x-motion.origin)<2 ? 0:Int(round((x-motion.origin)/motion.unit))
        guard offset != motion.offset else { return }
        motion.offset = offset
        motion.result = nil
        motion.destination = nil
        clearPreview()
        traceDay = motion.start
        guard offset != 0 else { return }
        let phase = motion.phase
        do {
            let target = motion.start+offset
            let next = try plan.movingPhase(first:phase.first,depth:phase.depth,to:target,schedule:schedule)
            guard next != plan else {
                previewText = "已按工作日历对齐，阶段日期不变"
                return
            }
            let revised = try Schedule(next)
            let summary = revised.phaseSummary(in:phase.range)
            guard let span = summary.span else { return }
            motion.result = next
            motion.destination = span
            traceDay = span.start
            projected = revised.dates.filter { schedule.dates[$0.key] != $0.value && !revised.isPhase($0.key) }
            projectedSchedule = revised
            for case .group(let group) in grouped(next,revised,collapsed:collapsed,folded:folded,query:query,status:filter) {
                projectedGroups[group.key] = group
            }
            pairParent?.previewRows(from:self)
            let snapped = target == span.start ? "":"    ·    已按日历对齐"
            previewText = "移动阶段    \(span.start) 至 \(span.end)    ·    保持子任务工期"+snapped
        } catch {
            previewText = error.localizedDescription
        }
    }
    func finishPhase(_ motion:PhaseMotion,at point:Point) {
        previewPhase(motion,at:point.x)
        traceDay = nil
        guard let next = motion.result else {
            if !previewText.isEmpty { flash(previewText) }
            return
        }
        clearPreview()
        do {
            try app.apply(next,summary:"移动阶段「\(motion.phase.name)」")
        } catch { app.problem(error) }
    }

    func dissolvePhase(_ phase:PhaseSelection) {
        do {
            let next = try plan.dissolvingPhase(first:phase.first,depth:phase.depth,schedule:schedule)
            try app.apply(next,summary:"解散阶段「\(phase.name)」")
            if let depth = phase.depth {
                collapsed.remove(GroupKey(first:phase.first,depth:depth))
                refreshDisclosure()
            }
            select(phase.first,.title,reveal:false)
            flash("已解散「\(phase.name)」，保留全部任务    ·    ⌘Z 撤销")
        } catch { app.problem(error) }
    }
}
