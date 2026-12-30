import Cocoa

struct Trial {
    let plan:Plan
    let schedule:Schedule
    let workspace:Workspace
    let anchor:Int?
    let lens:PlanLens?
    let lensOrigin:Workspace?
    let previousLens:(lens:PlanLens,origin:Workspace?)?
    let cardMode:String?
    let pair:ViewPair?
    let timelineOnly:Bool
    let layout:PlanLayout
    let localLayout:String?
    let past:[Planner.EditState]
    let future:[Planner.EditState]
}

extension Planner {
    func beginTrial() {
        guard trial == nil,!showingHome,board.finishEdit() else { return }
        guard !dirty else { board.flash("请先保存未写入的修改"); return }
        let cardMode = board.kanban?.mode
        let pair = board.kanban?.pair?.choice
        let timelineOnly = board.timelineOnly
        if cardMode != nil { board.switchView(board.visitedSchedule && !board.gantt ? "table":"chart") }
        else if timelineOnly { board.switchView("chart") }
        rememberSession()
        trial = Trial(plan:plan,schedule:schedule,workspace:board.workspace,anchor:board.anchor,
                      lens:board.lens,lensOrigin:board.lensOrigin,previousLens:board.previousLens,cardMode:cardMode,
                      pair:pair,timelineOnly:timelineOnly,
                      layout:board.prefs,localLayout:board.localLayout,past:past,future:future)
        past = []; future = []
        board.notification = ""; board.needsLayout = true; board.clamp()
    }
    @discardableResult
    func endTrial(adopt:Bool) -> Bool {
        guard let trial else { return true }
        guard board.finishEdit(cancel:!adopt) else { return false }
        let changed = adopt && trial.plan != plan
        if changed {
            do {
                let file = url ?? Library.draftFile()
                let impact = try Impact(trial.plan,plan,after:schedule,before:trial.schedule)
                let bytes = try Library().save(plan,end:schedule.end,to:file,expected:original,source:"采用试排",summary:impact.summary,forceVersion:true)
                original = bytes; url = file; demo = nil
                board.setNotice(nil); board.priorChangeView = nil; board.replayPaused = false
            } catch {
                // The original may have changed in another editor. Keep both the
                // trial and the on-disk version intact until the user decides.
                problem(error); return false
            }
        }
        self.trial = nil; past = trial.past; future = trial.future
        dirty = false
        board.localLayout = trial.localLayout; board.prefs = trial.layout
        if !board.columns.contains(board.column) { board.column = .title }
        if changed {
            past.append(EditState(plan:trial.plan,position:trial.workspace)); future.removeAll()
            board.refresh()
        } else {
            plan = trial.plan; schedule = trial.schedule
            board.lens = trial.lens; board.lensOrigin = trial.lensOrigin; board.previousLens = trial.previousLens
            board.restore(trial.workspace)
            if let id = trial.anchor,board.selection.contains(id) { board.anchor = id }
        }
        board.timelineOnly = trial.timelineOnly
        if let pair = trial.pair { board.openPair(pair,restoring:true) }
        else if let mode = trial.cardMode { board.switchView(mode) }
        board.needsLayout = true; board.clamp()
        updateFile(); rememberSession()
        board.flash(changed ? "已一次采用试排，⌘Z 可整组撤销":(adopt ? "试排没有变化":"已放弃试排，原计划未改动"))
        return true
    }
    func resolveTrial() -> Bool {
        guard let trial else { return true }
        if trial.plan == plan && board.editor == nil { return endTrial(adopt:false) }
        switch alert("如何处理试排？","正式计划交付 \(trial.schedule.end)，试排交付 \(schedule.end)。",
                     buttons:["继续试排","采用试排","放弃试排"]) {
        case 1: return endTrial(adopt:true)
        case 2: return endTrial(adopt:false)
        default: return false
        }
    }
}

extension Board {
    func drawTrial(_ trial:Trial) {
        let delta = schedule.end-trial.schedule.end
        let impact = delta == 0 ? "交付不变" : (delta>0 ? "晚 ":"早 ")+"\(abs(delta)) 天"
        let w = bounds.width, y = body+bodyH+12
        let r = Rect(x:0,y:y,width:w,height:38)
        box(r,Ink.sand)
        icon("flask",21,r.midY,14,Ink.warn)
        label("试排中    \(trial.schedule.end)  →  \(schedule.end)     ·    \(impact)    ·    尚未写入",Rect(x:38,y:y,width:w-254,height:38),12.5,Ink.warn,.semibold)
        button("discardTrial",Rect(x:w-208,y:y+5,width:94,height:28),"","放弃试排","恢复正式计划与原选区")
        button("adoptTrial",Rect(x:w-108,y:y+5,width:95,height:28),"checkmark","采用试排","一次保存，可撤销",primary:true)
    }
}
