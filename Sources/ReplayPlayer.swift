import Cocoa
import QuartzCore

// The run loop retains a display link's target even when its view is closed.
private final class ReplayPulse:NSObject {
    weak var player:ReplayPlayer?
    @objc func tick() { player?.tick() }
}

// Live follow keeps at most the current shot and the most recent pending state.
// History still contains every real commit, even when the viewer falls behind.
final class ReplayPlayer {
    private(set) var scene:ReplayScene
    private(set) var time:CGFloat = 0
    private(set) var running = false
    var rate:CGFloat = 1
    var refresh:(()->Void)?
    var finished:(()->Void)?
    var failed:((Error)->Void)?
    var progress:CGFloat { min(1,time/max(0.01,scene.duration)) }
    private var queued:(Plan,Schedule)?
    private var stopClock:(()->Void)?
    private var stamp:TimeInterval?
    init(_ scene:ReplayScene) { self.scene = scene }
    deinit { stopClock?() }
    func enqueue(_ plan:Plan,_ schedule:Schedule) { queued = (plan,schedule) }
    func start(in view:NSView) {
        if running { return }
        if progress>=1 { time = 0 }
        running = true; stamp = nil
        if #available(macOS 14.0,*),!scene.reduced,view.window != nil {
            let target = ReplayPulse()
            target.player = self
            let link = view.displayLink(target:target,selector:#selector(ReplayPulse.tick))
            link.add(to:.main,forMode:.common)
            stopClock = { link.invalidate() }
        } else {
            let timer = Timer(timeInterval:scene.reduced ? 0.1:1.0/60,repeats:true) { [weak self] _ in
                self?.tick()
            }
            RunLoop.main.add(timer,forMode:.common)
            stopClock = { timer.invalidate() }
        }
        refresh?()
    }
    fileprivate func tick() {
        guard let stamp else { return }
        let now = ProcessInfo.processInfo.systemUptime
        self.stamp = now
        advance(min(0.10,now-stamp)*rate)
    }
    func pause() {
        stopClock?(); stopClock = nil; running = false; stamp = nil
    }
    func seek(_ portion:CGFloat) {
        pause(); time = Motion.unit(portion)*scene.duration; refresh?()
    }
    func advance(_ delta:CGFloat) {
        time = min(scene.duration,time+delta)
        if progress>=1 {
            if let (plan,schedule) = queued {
                queued = nil
                do {
                    let next = try ReplayTransition(scene.transition.new,plan,before:scene.transition.after,after:schedule)
                    var viewport = scene.viewport
                    viewport.scroll = scene.targetScroll
                    viewport.chart = scene.new.chartScroll
                    scene = ReplayScene(next,viewport:viewport,size:scene.size,previousMarks:scene.marks)
                    time = 0; stamp = nil
                } catch { pause(); failed?(error); return }
            } else { pause(); finished?(); return }
        }
        refresh?()
    }
    func draw(in rect:Rect) {
        scene.draw(at:time,in:rect)
        // Loading fonts and preparing the first surface should not use up any
        // of the camera motion, especially on a cold launch or in a large file.
        if running && stamp == nil { stamp = ProcessInfo.processInfo.systemUptime }
    }
}

extension Board {
    var replaySize:NSSize { NSSize(width:bounds.width,height:body+bodyH-top) }
    var followingAllowed:Bool {
        kanban == nil && app.ready && app.isFrontTab && window?.isKeyWindow == true && NSApp.isActive &&
        window?.attachedSheet == nil && !replayPaused && !menuOpen && !showPredecessors &&
        browsing && !axisFocused && panOrigin == nil && search == nil &&
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    func setNotice(_ notice:ReplayNotice?) {
        replayNotice = notice?.seen == 2 ? nil:notice
    }
    func follow(_ transition:ReplayTransition,previousMarks:ReplayMarks = ReplayMarks()) {
        guard !transition.items.isEmpty else { return }
        if let replay { replay.enqueue(transition.new,transition.after); return }
        endFeedback(); dismissMarker()
        if priorChangeView == nil { priorChangeView = workspace }
        let scene = ReplayScene(transition,viewport:ReplayViewport(self,layout:nil),size:replaySize,previousMarks:previousMarks)
        let player = ReplayPlayer(scene)
        replay = player
        player.refresh = { [weak self] in
            guard let self else { return }
            if !self.followingAllowed { self.stopReplay(); return }
            self.needsDisplay = true
        }
        player.failed = { [weak self] error in self?.stopReplay(); self?.flash(error.localizedDescription) }
        player.finished = { [weak self] in
            guard let self,let scene = self.replay?.scene else { return }
            self.stopReplay()
            if scene.framing.featured.count == 1,let item = scene.subject {
                if let id = item.id,let row = self.indices[id],let virtual = scene.new.indices[id] {
                    self.scrollY = scene.targetScroll+CGFloat(row-virtual)*self.rowH
                    self.chartScroll = scene.new.chartScroll
                } else if item.action == .remove && self.rows.count == scene.new.rows.count {
                    self.scrollY = scene.targetScroll
                }
                self.clamp()
            }
            self.replayLater = true
        }
        player.start(in:self)
    }
    func stopReplay() {
        replay?.pause(); replay = nil
        needsDisplay = true
    }
    // The first pointer action during a moving scene just takes control. An old
    // screen coordinate must never edit a different task on the current plan.
    func takeControl(_ point:Point? = nil) {
        guard let player = replay else { return }
        let scene = player.scene
        replayPaused = true
        var item = scene.subject
        if let point,let cut = scene.foldY,scene.framing.featured.count == 2 {
            let slot = point.y-body>cut ? 1:0
            item = scene.framing.groups[scene.framing.featured[slot]].focus
        }
        if let target = item?.id,let index = indices[target] {
            if scene.framing.featured.count==2 {
                scrollY = CGFloat(index)*rowH-bodyH*0.36
            } else {
                scrollY = scene.cameraY
            }
        } else if let row = item?.oldRow {
            scrollY = CGFloat(row-1)*rowH-bodyH*0.36
        }
        stopReplay(); clamp()
    }
    func drawReplayControls() {
        guard let notice = replayNotice,editor == nil,app.trial == nil,review == nil,presentation == nil,
              drag == nil,datePicker == nil,cellMenu == nil,previewText.isEmpty else { return }
        let r = Rect(x:0,y:bounds.height-foot,width:bounds.width,height:foot)
        let active = replay != nil
        let banner = notice.unread && !replayLater && !replayPaused
        if !active && !banner && (!replayPaused || !notification.isEmpty || app.syncingFeishu) { return }
        let accent = active || banner
        box(r,accent ? Ink.focus:Ink.head)
        hit("change/none",r)
        var right = r.maxX-8
        func control(_ key:String,_ title:String,_ width:CGFloat,_ bold:Bool = false) {
            right -= width
            let frame = Rect(x:right,y:r.midY-11,width:width-5,height:22)
            let lit = hover == "change/"+key
            box(frame,bold ? Ink.primary:lit ? Ink.rule:Ink.paper,6)
            label(title,frame,11.5,bold ? .white:Ink.blue,.medium,.center)
            hit("change/"+key,frame,title)
        }
        control("report",banner ? "查看回放":notice.actor+" 回放",notice.actor == "命令行" ? 88:78,accent)
        if active { control("pause","暂停跟随",75) }
        else if banner { control("later","稍后",50) }
        else if replayPaused { control("resume","继续跟随",76) }
        if priorChangeView != nil && !active && right>286 { control("origin","回到原位",77) }
        if !active && !replayLegend.marks.isEmpty {
            drawReplayLegend(in:Rect(x:14,y:r.minY,width:right-20,height:foot))
            return
        }
        let color = notice.unread ? Ink.amber:Ink.blue
        if active {
            let amount = replay!.progress
            box(Rect(x:0,y:r.minY,width:r.width*amount,height:1.6),Ink.blue)
        }
        icon(active ? "waveform.path":"play.circle.fill",18,r.midY,14,color)
        let text:String
        if let player = replay {
            let scene = player.scene
            let count = scene.framing.groups.count
            let prefix = player.time<scene.travel ? "定位中" : notice.actor+" 跟随"
            text = prefix+"   ·   "+scene.title+(count>2 ? "   ·   共 \(count) 处，回放可逐处查看":"")
        } else if replayPaused { text = "已暂停跟随   ·   已显示最新计划" }
        else if banner { text = notice.actor+" 更新了这份计划   ·   可查看任务和里程碑变化" }
        else { text = notice.actor+" 更新   ·   V\(notice.first-1) → V\(notice.last)" }
        label(text,Rect(x:33,y:r.minY,width:right-40,height:foot),12,accent ? Ink.blue:Ink.sub,.medium)
    }

    func handleChange(_ key:String) {
        switch key {
        case "change/marks": toggleReplayMarks()
        case "change/removed": replayLegend.showRemoved(in:self)
        case "change/pin": feedback?.pinned = true; needsDisplay = true
        case "change/later": replayLater = true; needsDisplay = true
        case "change/pause": takeControl()
        case "change/resume":
            replayPaused = false
            guard let url = app.url,let notice = replayNotice else { return }
            do {
                let library = try Library()
                if let last = try library.replayVersions(url,from:notice.last,through:notice.last).last,followingAllowed {
                    follow(try library.transition(last,of:url))
                }
            } catch { app.problem(error) }
            needsDisplay = true
        case "change/report":
            guard let file = app.url,let replayNotice else { return }
            stopReplay(); app.replayReport(file,replayNotice)
        case "change/origin":
            if let priorChangeView { self.priorChangeView = nil; restore(priorChangeView) }
        default: break
        }
    }
}
