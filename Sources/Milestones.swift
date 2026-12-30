import Cocoa
import UniformTypeIdentifiers

struct MilestoneProject {
    let name:String
    let file:URL?
    let window:Planner?
    let gates:[(Int,String,Day)]

    init(_ plan:Plan,_ schedule:Schedule,file:URL?,window:Planner?) {
        name = plan.name
        self.file = file; self.window = window
        gates = plan.tasks.filter(schedule.isScheduledMilestone).map { ($0.id,$0.title,schedule.dates[$0.id]!.end) }.sorted { $0.2<$1.2 }
    }
}

final class MilestoneTimeline:NSView {
    override var isFlipped:Bool { true }
    let projects:[MilestoneProject]
    let first:Day
    let last:Day
    private var groups = [(String,CGFloat,CGFloat)]()
    private var marks = [(project:Int,id:Int,title:String,day:Day,x:CGFloat,rect:Rect)]()
    var target:(Int,Int)?
    init(_ projects:[MilestoneProject],width:CGFloat) {
        self.projects = projects
        let dates = projects.flatMap { $0.gates.map { $0.2 } }
        first = dates.min() ?? .today; last = max(first+1,dates.max() ?? first)
        super.init(frame:Rect(x:0,y:0,width:width,height:0))
        var y:CGFloat = 44
        for (i,project) in projects.enumerated() {
            var lines = [CGFloat]()
            for (id,title,day) in project.gates {
                let center = x(day), left = min(width-149,max(159,center-72))
                let level = lines.firstIndex(where:{ $0+5<left }) ?? lines.count
                if level == lines.count { lines.append(0) }
                let rect = Rect(x:left,y:y+22+CGFloat(level)*42,width:143,height:37)
                marks.append((i,id,title,day,center,rect))
                lines[level] = rect.maxX
            }
            let bottom = y+31+CGFloat(max(1,lines.count))*42
            groups.append((project.name,y,bottom))
            y = bottom
        }
        setFrameSize(NSSize(width:width,height:y))
        for mark in marks { addToolTip(mark.rect,owner:self,userData:nil) }
        setAccessibilityLabel("多项目里程碑时间轴")
    }
    required init?(coder:NSCoder) { fatalError() }
    func x(_ date:Day) -> CGFloat {
        174+CGFloat(date-first)/CGFloat(last-first)*(bounds.width-203)
    }
    override func draw(_ dirtyRect:Rect) {
        box(bounds,Ink.paper)
        box(Rect(x:0,y:0,width:bounds.width,height:44),Ink.head)
        label("项目 / 节点",Rect(x:16,y:0,width:134,height:44),12,Ink.sub,.semibold)
        for i in 0...min(6,last-first) {
            let day = first+(last-first)*i/min(6,last-first)
            let xx = x(day)
            line(xx,41,xx,bounds.height,Ink.grid)
            label(day.description,Rect(x:min(bounds.width-90,xx-44),y:0,width:88,height:42),10.5,Ink.sub,.medium,.center,digits:true)
        }
        for (index,group) in groups.enumerated() {
            let (name,top,bottom) = group
            box(Rect(x:0,y:top,width:151,height:bottom-top),Ink.rail)
            label(name,Rect(x:12,y:top+11,width:130,height:23),12,Ink.text,.semibold)
            label("\(projects[index].gates.count) 个里程碑",Rect(x:12,y:top+35,width:125,height:18),11,Ink.sub)
            line(0,bottom-1,bounds.width,bottom-1,Ink.rule)
            line(169,top+12,bounds.width-24,top+12,Ink.split)
            if projects[index].gates.isEmpty {
                label("没有里程碑",Rect(x:172,y:top+26,width:225,height:26),12,Ink.faint)
            }
        }
        for mark in marks {
            let y = groups[mark.project].1+12
            line(mark.x,y,mark.x,mark.rect.minY,Ink.split)
            diamond(mark.x,y,5,Ink.orange)
        }
        for mark in marks {
            let r = mark.rect
            box(r,Ink.focus,6)
            label(mark.title,Rect(x:r.minX+7,y:r.minY+1,width:r.width-14,height:19),12,Ink.blue,.medium)
            label(mark.day.description,Rect(x:r.minX+7,y:r.minY+19,width:r.width-14,height:16),10.5,Ink.sub,.regular,.left,digits:true)
        }
    }
    override func resetCursorRects() {
        for mark in marks { addCursorRect(mark.rect,cursor:.pointingHand) }
    }
    @objc func view(_ view:NSView,stringForToolTip tag:NSView.ToolTipTag,point:NSPoint,userData:UnsafeMutableRawPointer?) -> String {
        guard let mark = marks.first(where:{ $0.rect.contains(point) }) else { return "" }
        return projects[mark.project].name+" · "+mark.title+" · "+mark.day.description
    }
    override func mouseDown(with event:NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        guard let m = marks.first(where:{ $0.rect.contains(p) }) else { return }
        target = (m.project,m.id)
        NSApp.stopModal(withCode:.OK)
    }
}

extension Planner {
    func alignMilestones() {
        let windows = projectWindows.filter { $0 !== self && !$0.showingHome && $0.board.review == nil && $0.board.presentation == nil }
        guard !windows.isEmpty else { board.flash("请先用 ⌘O 打开另一份计划"); return }
        let here = plan.tasks.filter(schedule.isScheduledMilestone)
        guard !here.isEmpty else { board.flash("请先添加一个里程碑"); return }
        let f = Form("按里程碑对齐时间轴",262,width:614,accept:"对齐")
        defer { f.dispose() }
        f.caption("当前项目  ·  "+plan.name,23,17,569)
        let left = f.pick(here.map { board.taskLabel($0.id) },20,44,563)
        left.selectItem(at:here.firstIndex(where:{ $0.id == board.selected }) ?? 0)
        f.caption("对照项目和里程碑",23,86,500)
        let other = f.pick(windows.enumerated().map { "\($0.offset+1)  ·  \($0.element.plan.name)" },20,110,236)
        let right = f.pick([],268,110,315)
        var there = [Task]()
        func update() {
            let b = windows[other.indexOfSelectedItem].board!
            there = b.plan.tasks.filter(b.schedule.isScheduledMilestone)
            right.removeAllItems()
            right.addItems(withTitles:there.map { b.taskLabel($0.id) })
            if !there.isEmpty { right.selectItem(at:there.firstIndex(where:{ $0.id == b.selected }) ?? 0) }
            else { right.addItem(withTitle:"该项目没有里程碑") }
            f.ok.isEnabled = !there.isEmpty
        }
        f.onChange(other,update); update()
        f.caption("两张图都以选定日期为第 0 天。按 ⌥⌘0 恢复实际日期刻度。",23,160,570,hint:true)
        if f.run(),!there.isEmpty {
            let peer = windows[other.indexOfSelectedItem]
            guard peer.board.finishEdit() else { return }
            let dates = [(self,here[left.indexOfSelectedItem].id),(peer,there[right.indexOfSelectedItem].id)]
            for (app,id) in dates {
                guard let day = app.schedule.dates[id]?.end else { continue }
                let b = app.board!
                if b.alignmentOrigin == nil { b.alignmentOrigin = b.workspace }
                b.zeroDay = day; b.zoom = 22; b.fitOrigin = nil; b.needsLayout = true
                b.revealTask(id); b.select(id)
                b.chartScroll = (CGFloat(day-b.startAxis)+0.5)*b.unit+b.chartInset-b.chartWidth/2
                b.clamp()
            }
            if let group = projectTabGroup,peer.projectTabGroup === group { peer.command("splitTab") }
            peer.window.orderFront(nil); focusProject()
        }
    }

    func milestoneOverview() {
        var projects = projectWindows.filter { !$0.showingHome }.map { MilestoneProject($0.plan,$0.schedule,file:$0.url,window:$0) }
        let f = Form("选择要汇总的项目",414,width:726,accept:"查看时间轴")
        defer { f.dispose() }
        let grid = DataGrid(f,Rect(x:20,y:56,width:685,height:289),label:"选择项目")
        grid.table.allowsMultipleSelection = true
        f.caption("按 ⌘ 选择多个项目。汇总只读取里程碑。",22,19,560)
        func refresh(_ selected:IndexSet) {
            grid.display([("项目",230),("节点数",67),("位置",361)],projects.map { [$0.name,String($0.gates.count),$0.file?.path ?? "当前窗口"] })
            grid.table.selectRowIndexes(selected,byExtendingSelection:false)
            f.ok.isEnabled = !selected.isEmpty
        }
        refresh(IndexSet(integersIn:projects.indices))
        f.button("添加项目",15,370,119) { [weak self] in
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [UTType(filenameExtension:"aproj") ?? .json,.json]
            panel.allowsMultipleSelection = true
            guard panel.runModal() == .OK else { return }
            var picked = grid.table.selectedRowIndexes
            for url in panel.urls.map({ $0.resolvingSymlinksInPath() }) {
                if let i = projects.firstIndex(where:{ $0.file == url }) { picked.insert(i); continue }
                do {
                    let p = try readPlan(Data(contentsOf:url))
                    picked.insert(projects.count)
                    projects.append(try MilestoneProject(p,Schedule(p),file:url,window:nil))
                } catch { self?.problem(error) }
            }
            refresh(picked)
        }
        guard f.run() else { return }
        let selected = grid.table.selectedRowIndexes.map { projects[$0] }
        guard !selected.isEmpty else { board.flash("请选择至少一个项目"); return }
        let report = Form("多项目里程碑",528,width:946,accept:"关闭")
        defer { report.dispose() }
        report.cancel.isHidden = true
        report.caption("共 \(selected.count) 个项目    ·    点击节点回到原项目相应任务",23,16,898)
        let timeline = MilestoneTimeline(selected,width:885)
        let scroll = NSScrollView(frame:Rect(x:20,y:48,width:905,height:414))
        scroll.documentView = timeline; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.backgroundColor = Ink.paper; scroll.borderType = .bezelBorder; report.addSubview(scroll)
        _ = report.run()
        if let (index,id) = timeline.target {
            let project = selected[index]
            guard let p = project.window ?? project.file.map(openProjectWindow),!p.showingHome,p.url == project.file else { return }
            p.focusProject()
            if p.board.finishEdit() { p.board.jumpToTask(id) }
        }
    }
}
