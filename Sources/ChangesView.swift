import Cocoa

final class ChangeFeedback {
    var bars = [Int:Rect]()
    var offsets = [Int:Shift]()
    var faded = [(Int,String)]()
    var ids = [Int]()
    var index = -1
    var particle:Int?
    var pinned = false
    var progress:CGFloat = 0
    var external = false
    var summary = ""
}
extension Board {
    func endFeedback() {
        feedbackClock?.invalidate(); feedbackClock = nil
        extraRows = []; feedback = nil; needsDisplay = true
    }
    func collapseChanges() {
        guard !extraRows.isEmpty else { return }
        if feedback?.pinned == true && feedback?.index == -1 { endFeedback() }
        else { extraRows = []; feedback?.pinned = false }
        clamp(); positionEditor()
    }
    func showFeedback(_ delta:Impact,previous:[Int:Int],external:Bool) {
        endFeedback()
        guard let previousPlan = delta.original,delta.revised == plan else { return }
        let changes = ChangeFeedback()
        changes.external = external
        let moved = delta.moved.compactMap { $0["id"] }
        var seen = Set<Int>()
        changes.ids = (delta.added+delta.updated+moved+delta.shifted.map(\.id)+delta.scheduling.map(\.id)).filter { seen.insert($0).inserted }
        changes.summary = "外部更新 · 新增 \(delta.added.count) · 修改 \(delta.updated.count) · 移动 \(moved.count) · 删除 \(delta.removed.count) · 改期 \(delta.shifted.count)"
        let small = changes.ids.count+delta.removed.count<=30
        guard external || small && !changes.ids.isEmpty else { return }
        let motion = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && small
        let old = Dictionary(uniqueKeysWithValues:previousPlan.tasks.map { ($0.id,$0) })
        if small {
            for id in delta.removed {
                if let i = previous[id],let t = old[id] { changes.faded.append((i,t.title)) }
            }
            if changes.ids.count == 1,let id = changes.ids.first,let j = numbers.index[id] {
                if delta.added == [id] || old[id]?.progress != 100 && plan.tasks[j].progress == 100 {
                    changes.particle = indices[id] ?? previous[id]
                }
            }
            for shift in delta.shifted {
                changes.offsets[shift.id] = shift
                if !shift.direct,extraRows.count<3,let i = indices[shift.id],y(i)>=body,y(i)+rowH*2<=body+bodyH {
                    extraRows.append(i)
                }
            }
            extraRows.sort()
            if motion {
                for id in changes.ids {
                    guard let i = previous[id],let span = changes.offsets[id]?.before ?? schedule.dates[id],indices[id] != nil else { continue }
                    changes.bars[id] = Rect(x:x(span.start),y:body+CGFloat(i)*rowH-scrollY,width:CGFloat(span.end-span.start+1)*unit,height:rowH)
                }
            }
        }
        feedback = changes
        if !motion { changes.progress = 1; changes.particle = nil }
        let start = ProcessInfo.processInfo.systemUptime
        var expire = start+4
        let timer = Timer(timeInterval:motion ? 1/45:0.25,repeats:true) { [weak self] timer in
            guard let self,let f = self.feedback else { timer.invalidate(); return }
            let now = ProcessInfo.processInfo.systemUptime
            if now-start<0.6 {
                if motion { f.progress = min(1,(now-start)/(f.particle == nil ? 0.32:0.52)) }
                self.needsDisplay = true
            } else {
                f.progress = 1
                if f.pinned || f.index >= 0 { timer.invalidate(); return }
                if self.extraRows.contains(where:{ self.hoverRow == $0 }) { expire = now+4 }
                if self.drag != nil || self.editor != nil { expire = now+4; return }
                if now >= expire { self.collapseChanges() }
                if now >= (external ? max(expire,start+10):expire) { self.endFeedback(); timer.invalidate() }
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
                if let i = f.particle {
                    for n in 0..<26 {
                        let t = f.progress, u = CGFloat(n)/26
                        let a = u*CGFloat.pi*2
                        let c = NSColor(calibratedHue:u,saturation:0.86,brightness:0.96,alpha:1-t)
                        let x = min(tableWidth-32,CGFloat(300))+cos(a)*t*95
                        let y = self.y(i)+rowH/2+sin(a)*t*27+10*t*t
                        box(Rect(x:x,y:y,width:4,height:3),c,1)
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
    func drawChangeControls() {
        guard let f = feedback,previewText.isEmpty,app.trial == nil,review == nil else { return }
        let r = Rect(x:0,y:body+bodyH+12,width:bounds.width,height:bounds.height-(body+bodyH+12))
        box(r,Ink.head); hit("change/none",r)
        var right = r.maxX-12
        func control(_ key:String,_ name:String,_ width:CGFloat) {
            right -= width
            let area = Rect(x:right,y:r.midY-10,width:width-4,height:20)
            box(area,Ink.focus,5); label(name,area,11,Ink.blue,.medium,.center)
            hit("change/"+key,area,name)
        }
        control("close","×",28)
        control("follow",followChange ? "停止跟随":"跟随更新",74)
        if !f.ids.isEmpty {
            control("next",f.index<0 ? "查看变化":"下一项",73)
            if f.index>=0 { control("back","上一项",70) }
        }
        label((f.index<0 ? "":"\(f.index+1)/\(f.ids.count)   ")+f.summary,Rect(x:12,y:r.minY,width:right-20,height:r.height),11.5,Ink.blue,.medium)
    }
    func handleChange(_ key:String) {
        switch key {
        case "change/pin": feedback?.pinned = true; needsDisplay = true
        case "change/close": followChange = false; priorChangeView = nil; endFeedback(); clamp()
        case "change/follow": followChange.toggle(); if followChange { visitChange(1) }; needsDisplay = true
        case "change/next": visitChange(1)
        case "change/back": visitChange(-1)
        default: break
        }
    }
    func visitChange(_ step:Int) {
        guard let f = feedback,!f.ids.isEmpty,finishEdit(),resolveRelations() else { return }
        if priorChangeView == nil { priorChangeView = workspace }
        f.index = (f.index+step+f.ids.count)%f.ids.count
        let id = f.ids[f.index]
        revealTask(id); select(id)
        if gantt { app.command("locate") }
    }
}
