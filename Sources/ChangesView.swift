import Cocoa

final class ChangeFeedback {
    var flow:DependencyFlow?
    var bars = [Int:Rect]()
    var offsets = [Int:Shift]()
    var faded = [(Int,String)]()
    var ids = [Int]()
    var completed = Set<Int>()
    var pinned = false
    var progress:CGFloat = 0
}
extension Board {
    func endFeedback() {
        feedbackClock?.invalidate(); feedbackClock = nil
        extraRows = []; feedback = nil; needsDisplay = true
    }
    func collapseChanges() {
        guard !extraRows.isEmpty else { return }
        if feedback?.pinned == true { endFeedback() }
        else { extraRows = []; feedback?.pinned = false }
        clamp(); positionEditor()
    }
    func showFeedback(_ delta:Impact,previous:[Int:Int]) {
        endFeedback()
        guard let previousPlan = delta.original,delta.revised == plan else { return }
        let changes = ChangeFeedback()
        let moved = delta.moved.compactMap { $0["id"] }
        var seen = Set<Int>()
        changes.ids = (delta.added+delta.updated+moved+delta.shifted.map(\.id)+delta.scheduling.map(\.id)).filter { seen.insert($0).inserted }
        guard changes.ids.count+delta.removed.count<=30,!changes.ids.isEmpty || !delta.removed.isEmpty else { return }
        let motion = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let old = Dictionary(uniqueKeysWithValues:previousPlan.tasks.map { ($0.id,$0) })
        for id in delta.removed {
            if let i = previous[id],let t = old[id] { changes.faded.append((i,t.title)) }
        }
        for id in delta.updated where old[id]?.progress != 100 && plan.tasks[schedule.outline.index[id]!].progress == 100 {
            changes.completed.insert(id)
        }
        for shift in delta.shifted {
            changes.offsets[shift.id] = shift
            if !shift.direct,extraRows.count<3,let i = indices[shift.id],y(i)>=body,y(i)+rowH*2<=body+bodyH {
                extraRows.append(i)
            }
        }
        extraRows.sort()
        if motion {
            if !delta.added.isEmpty || delta.updated.contains(where:{ id in
                old[id]?.links != plan.tasks[schedule.outline.index[id]!].links
            }) {
                changes.flow = DependencyFlow(self) { old[$0]?.links ?? [] }
            }
            for id in changes.ids {
                guard let i = previous[id],let span = changes.offsets[id]?.before ?? schedule.dates[id],indices[id] != nil else { continue }
                changes.bars[id] = Rect(x:x(span.start),y:body+CGFloat(i)*rowH-scrollY,width:CGFloat(span.end-span.start+1)*unit,height:rowH)
            }
        }
        playFeedback(changes,motion:motion)
    }
    // Play once on entry. Scroll, zoom, repaint and tab activation never
    // restart the flow. A retained date comparison stays under user control.
    func revealDependencies() {
        guard kanban == nil,extraRows.isEmpty,!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let flow = DependencyFlow(self,previous:{ _ in [] }) else { return }
        endFeedback()
        let changes = ChangeFeedback()
        changes.flow = flow
        playFeedback(changes,motion:true)
    }
    private func playFeedback(_ changes:ChangeFeedback,motion:Bool) {
        feedback = changes
        if !motion { changes.progress = 1 }
        let overview = changes.ids.isEmpty && changes.faded.isEmpty
        let traceStart:CGFloat = overview ? 0.10:0.32
        let traceEnd = traceStart+(changes.flow?.duration ?? 0)
        let lifetime = overview ? traceEnd:max(0.85,traceEnd)
        let start = ProcessInfo.processInfo.systemUptime
        var expire = start+4
        let timer = Timer(timeInterval:motion ? (changes.flow == nil ? 1/45:1/60):0.25,repeats:true) { [weak self] timer in
            guard let self,let f = self.feedback else { timer.invalidate(); return }
            let now = ProcessInfo.processInfo.systemUptime
            if now-start<lifetime {
                if motion { f.progress = min(1,(now-start)/(f.completed.isEmpty ? 0.32:0.82)) }
                f.flow?.progress = Motion.unit(now-start,traceStart,traceEnd)
                self.needsDisplay = true
            } else {
                if overview { self.endFeedback(); return }
                f.progress = 1
                if f.flow != nil { f.flow = nil; self.needsDisplay = true }
                if f.pinned { timer.invalidate(); return }
                if self.extraRows.contains(where:{ self.hoverRow == $0 }) { expire = now+4 }
                if self.drag != nil || self.editor != nil { expire = now+4; return }
                if now >= expire { self.collapseChanges() }
                if now >= expire { self.endFeedback(); timer.invalidate() }
            }
        }
        feedbackClock = timer; RunLoop.main.add(timer,forMode:.common)
        needsDisplay = true
    }
    func drawFeedback(_ visible:Range<Int>) {
        guard let f = feedback else { return }
        clipped(Rect(x:0,y:body,width:bounds.width-12,height:bodyH)) {
            if f.progress < 1 {
                for id in f.ids {
                    if let row = indices[id],visible.contains(row) {
                        box(Rect(x:0,y:y(row),width:bounds.width,height:rowH),Ink.blue.withAlphaComponent((1-f.progress)*0.19))
                    }
                }
                for (i,name) in f.faded where visible.contains(i) {
                    let r = Rect(x:width(.id),y:y(i),width:width(.title),height:rowH)
                    box(r,Ink.paper.withAlphaComponent(1-f.progress))
                    label("−  "+name,r,12,Ink.risk.withAlphaComponent(1-f.progress))
                }
                for id in f.completed {
                    if let row = indices[id],visible.contains(row) {
                        Motion.completion(Rect(x:0,y:y(row),width:bounds.width-12,height:rowH),f.progress)
                    }
                }
            }
            for row in extraRows where visible.contains(row) {
                guard case .task(let i) = rows[row],let shift = f.offsets[plan.tasks[i].id] else { continue }
                let r = Rect(x:0,y:y(row)+rowH,width:bounds.width-12,height:rowH)
                let d = shift.after.end-shift.before.end
                let delta = d==0 ? "结束日不变":(d>0 ? "晚 \(d) 天":"早 \(-d) 天")
                let text = "联动改期    \(shift.before.start.short) – \(shift.before.end.short)   →   \(shift.after.start.short) – \(shift.after.end.short)    ·    \(delta)"
                box(r,Ink.focus); label(text+(f.pinned ? "    ·    已暂留":"    ·    点此暂留"),r.insetBy(dx:width(.id),dy:0),11.5,Ink.blue)
                hit("change/pin",r,text)
            }
        }
    }
}
