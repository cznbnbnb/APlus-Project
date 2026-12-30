import Cocoa

// Capture only our views, with an isolated library and the same bundled art as the app.
// No screen recording, screen permissions, system chrome or personal project files.
precondition(ProcessInfo.processInfo.environment["APLUS_PROJECT_HOME"] != nil)
let output = fileURL(CommandLine.arguments[1])
let app = NSApplication.shared
let host = Planner()
let library = try Library()
let folder = Library.root.appendingPathComponent("示例计划")
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
let source = try readPlan(Data(contentsOf:fileURL("Examples/Review.aproj")))
let outline = try readPlan(Data(contentsOf:fileURL("Examples/Outline.aproj")))
let sample = Plan.sample(at:try Day("2026-12-14"))
try sample.fileData().write(to:output.appendingPathComponent("Showcase.aproj"))
let file = folder.appendingPathComponent("试产与交付.aproj")
let draft = Library.draftFile()
for (path,plan) in [(folder.appendingPathComponent("交付评审.aproj"),source),
                    (draft,outline),(file,sample)] {
    try library.save(plan,end:Schedule(plan).end,to:path,source:"示例",summary:"导入计划")
}
try library.setPin(true,for:file)
host.applicationDidFinishLaunching(Notification(name:NSApplication.didFinishLaunchingNotification))
host.showHome()
let project = host.openProjectWindow(file)
let other = host.openProjectWindow(draft)
let board = project.board!
board.endFeedback() // Reference workspaces show the settled editor.
func capture(_ page:Planner,_ name:String,dark:Bool = false,width:CGFloat = 1440,height:CGFloat = 780) throws {
    page.focusProject()
    page.setTheme(dark ? 2:1)
    let window = page.window as! ProjectWindow
    window.setContentSize(NSSize(width:width,height:height))
    let view = window.contentView!
    RunLoop.main.run(until:Date().addingTimeInterval(0.08))
    window.strip.layoutSubtreeIfNeeded()
    view.layoutSubtreeIfNeeded()
    board.today = try Day("2026-12-15")
    let bounds = view.bounds
    let strip = window.strip
    let fullHeight = bounds.height + strip.bounds.height
    let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(bounds.width)*2,pixelsHigh:Int(fullHeight)*2,
        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    image.size = NSSize(width:bounds.width,height:fullHeight)
    let context = NSGraphicsContext(bitmapImageRep:image)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    view.effectiveAppearance.performAsCurrentDrawingAppearance {
        Ink.tabRail.setFill()
        NSRect(origin:.zero,size:image.size).fill()
        for (part,offset) in [(view,CGFloat(0)),(strip as NSView,bounds.height)] {
            NSGraphicsContext.saveGraphicsState()
            context.cgContext.translateBy(x:0,y:offset)
            part.displayIgnoringOpacity(part.bounds,in:context)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try image.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(name+".png"))
    print(name, image.pixelsWide, image.pixelsHigh)
}
board.select(8)
try capture(project,"workspace-light")
try capture(project,"workspace-dark",dark:true)
board.select(8,.pred)
board.showPredecessors = true
try capture(project,"predecessors")
board.select(8)
board.traceDay = board.schedule.dates[8]!.start
try capture(project,"date-range")
board.traceDay = nil
let incoming = board.routes.first { $0.target == 8 && $0.link.id == 6 }!
board.chooseLine(incoming,point:incoming.points[1],edit:false)
try capture(project,"dependency-selected")
board.select(8)
board.prefs.view = .table
board.refresh()
try capture(project,"table")
board.prefs.view = .gantt
board.refresh()
try capture(project,"compact",width:960,height:600)
host.home.reload()
try capture(host,"home-light")
try capture(host,"home-dark",dark:true)
host.setTheme(1)
let service = host.softwareUpdate
let preview = SoftwareUpdate(version:"2.13.16",feed:"https://example.invalid/test.xml",message:"",
    summary:"• 在首页直接查看哪些项目即将交付。\n• 搜索任务时，可按责任人缩小结果范围。\n• 修复窄窗口下日期显示不全的问题。",upToDate:false)
let initialUpdate = try SoftwareUpdate.select(Data("[]".utf8),current:"2.13.15",platform:.appleSilicon)
let updateButtons = renderedImage(NSSize(width:606,height:64)) {
    box(Rect(x:0,y:0,width:606,height:64),Ink.rail)
    for index in 0..<3 {
        if index == 1 { service.present(preview) }
        if index == 2 { service.waitForInstall(install:{},discard:{}) }
        let button = host.home.update
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current!.cgContext.translateBy(x:CGFloat(index*202+17),y:16)
        button.draw(button.bounds)
        NSGraphicsContext.restoreGraphicsState()
    }
}
try png(updateButtons).write(to:output.appendingPathComponent("update-button.png"))
_ = service.leavingApplication()
service.present(initialUpdate)

// Freeze the real playback at the same point in each action, independent of render speed.
let replay = try library.replayExample(at:folder)
let rect = Rect(x:0,y:0,width:1280,height:720)
let view = ReplayReportView(replay,library:library,viewport:ReplayViewport(nil,layout:nil),frame:rect,demo:true)
let panel = NSPanel(contentRect:rect,styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
panel.contentView = view
panel.appearance = NSAppearance(named:.aqua)
let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2560,pixelsHigh:1440,
    bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
    bytesPerRow:0,bitsPerPixel:0)!
bitmap.size = rect.size
func captureReplay(_ name:String) throws {
    view.layoutSubtreeIfNeeded()
    view.cacheDisplay(in:rect,to:bitmap)
    try bitmap.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(name+".png"))
    print(name,bitmap.pixelsWide,bitmap.pixelsHigh)
}
try captureReplay("replay-report")
view.showCause()
view.player!.seek(0.9)
try captureReplay("replay-dates")
view.overView()
view.all()
for n in replay.steps.indices {
    let player = view.player!, scene = player.scene
    if n==4 {
        player.seek(1)
        try captureReplay("replay-marks")
    }
    if n==0 || n==replay.steps.count-1 {
        if n>0 { panel.appearance = NSAppearance(named:.darkAqua) }
        let fraction:CGFloat = n==0 ? 0.285:0.11
        player.seek((scene.begin+scene.action*fraction)/scene.duration)
        try captureReplay(n==0 ? "replay-add":"replay-split")
        if n==0,let flow = scene.grid.flow {
            player.seek((scene.begin+scene.action+flow.duration*0.60)/scene.duration)
            try captureReplay("replay-links")
        }
    }
    player.advance(scene.duration)
}
try captureReplay("replay-marks-dark")

// Capture the actual search and field controls with synthetic data. Cancel the forms
// after rendering, so the fixture and the active workspace are left unchanged.
func capturePanel(_ panel:NSWindow,_ name:String) throws {
    let view = panel.contentView!
    view.layoutSubtreeIfNeeded()
    let bounds = view.bounds
    let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(bounds.width)*2,pixelsHigh:Int(bounds.height)*2,
        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    image.size = bounds.size
    let context = NSGraphicsContext(bitmapImageRep:image)!
    view.effectiveAppearance.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        panel.backgroundColor.setFill()
        bounds.fill()
        view.displayIgnoringOpacity(bounds,in:context)
        if name == "software-update" {
            NSColor.white.setFill()
            bounds.fill(using:.destinationOver)
        }
        NSGraphicsContext.restoreGraphicsState()
    }
    try image.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(name+".png"))
    print(name,image.pixelsWide,image.pixelsHigh)
}
project.focusProject()
project.setTheme(1)
let update = project.coordinator.softwareUpdate.progress()
update.icon = NSImage(contentsOfFile:"Packaging/Icon/APlusProject.icns")
update.layout()
try capturePanel(update.window,"software-update")
let help = HelpPanel(try HelpGuide.load())
try capturePanel(help.form.panel,"help")
help.select(help.guide.topics.firstIndex { $0.demo == true })
RunLoop.main.run(until:Date().addingTimeInterval(3.75))
try capturePanel(help.form.panel,"ai-intro")
help.form.dispose()
service.present(preview)
let notes = service.notesPanel(preview)
try capturePanel(notes.panel,"update-notes")
notes.dispose()
service.present(initialUpdate)
let timeline = ReplayTimeline(versions:try library.revisions(replay.file).reversed(),previous:2,current:6)
let grabRange = Timer(timeInterval:0.15,repeats:false) { _ in
    try! capturePanel(NSApp.modalWindow!,"replay-range")
    NSApp.stopModal(withCode:.cancel)
}
RunLoop.main.add(grabRange,forMode:.modalPanel)
_ = try timeline.choose(timeline.interval(from:4,to:7,onlyAI:true))
let finder = TaskFinder(board)
finder.panel.setContentSize(NSSize(width:730,height:303))
finder.show()
finder.input.stringValue = "试产"
finder.reload()
finder.go(1)
RunLoop.main.run(until:Date().addingTimeInterval(0.12))
try capturePanel(finder.panel,"task-finder")
finder.panel.close()

let fieldsHost = Planner()
fieldsHost.plan = try readPlan(Data(contentsOf:fileURL("Shared/Fixtures/Fields.aproj")))
for (key,name) in [("status","field-status"),("field-group","field-options")] {
    let grab = Timer(timeInterval:0.15,repeats:false) { _ in
        try! capturePanel(NSApp.modalWindow!,name)
        NSApp.stopModal(withCode:.cancel)
    }
    RunLoop.main.add(grab,forMode:.modalPanel)
    fieldsHost.editFields("options/"+key)
    precondition(!grab.isValid)
}

let setup = FeishuSetup(count:25,account:"测试用户",base:true)
setup.mode.selectedSegment = 2
setup.form.actions[setup.mode]?()
setup.link.stringValue = "https://example.feishu.cn/base/Example"
setup.form.textChanged?()
try capturePanel(setup.form.panel,"feishu-reconnect")
setup.form.dispose()

let teamTables = ["设备验证","样机跟进","试制进度","测试清单","资料检查","量产准备","发布计划","每周复盘","材料到货","需求跟进","一线反馈","用户访谈","样品出库","常用资料","项目归档"]
let directory = FeishuTableDirectory(book:"https://example.feishu.cn/base/Example",name:"产品研发与试制",
    tables:teamTables.enumerated().map { .init(id:"tbl\($0.offset)",name:$0.element,
        url:"https://example.feishu.cn/base/Example?table=tbl\($0.offset)",count:(31*$0.offset+15)%97) },selectedID:"tbl2")
let tablePicker = FeishuTablePicker(directory,restore:false)
try capturePanel(tablePicker.form.panel,"feishu-tables")
tablePicker.form.dispose()
let stagePanel = Timer(timeInterval:0.13,repeats:false) { _ in
    let panel = NSApp.modalWindow!,form = panel.contentView as! Form
    let fields = form.subviews.compactMap { $0 as? NSTextField }.filter(\.isEditable)
    fields[0].stringValue = "样机验证"; fields[1].stringValue = "确认测试清单"
    form.textChanged?()
    panel.makeFirstResponder(form.ok)
    try! capturePanel(panel,"phase-create")
    NSApp.stopModal(withCode:.cancel)
}
RunLoop.main.add(stagePanel,forMode:.modalPanel)
project.command("newPhase")
precondition(!stagePanel.isValid)
do {
    project.focusProject()
    project.window.setContentSize(NSSize(width:1390,height:710))
    board.layoutSubtreeIfNeeded()
    let before = project.plan
    board.select(11,.id)
    board.select(12,.id,extend:true)
    let y = board.y(board.indices[11]!)+board.rowH/2
    func gripEvent(_ type:NSEvent.EventType,_ x:CGFloat) -> NSEvent {
        NSEvent.mouseEvent(with:type,location:board.convert(Point(x:x,y:y),to:nil),modifierFlags:[],
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:project.window.windowNumber,context:nil,
            eventNumber:1,clickCount:1,pressure:1)!
    }
    board.mouseDown(with:gripEvent(.leftMouseDown,9))
    board.mouseDragged(with:gripEvent(.leftMouseDragged,37))
    RunLoop.main.run(until:Date().addingTimeInterval(0.26))
    precondition(board.reorder?.target?.parentId == 10 && board.selection == [11,12])
    try capture(project,"phase-indent",width:1390,height:710)
    board.cancelOperation(nil)
    precondition(board.reorder == nil && project.plan == before)
    board.select(8)
}
other.board.select(nil)
other.board.today = try Day("2026-12-15")
other.board.endFeedback()
try capture(other,"phase-rollup",width:1390,height:710)
do {
    let b = other.board!, before = other.plan
    let span = b.childSummaries[8]!.span!, track = b.phaseRect(span,b.indices[8]!)
    func event(_ type:NSEvent.EventType,_ days:CGFloat) -> NSEvent {
        let point = Point(x:track.minX+b.unit*days,y:track.midY)
        return NSEvent.mouseEvent(with:type,location:b.convert(point,to:nil),modifierFlags:[],
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:other.window.windowNumber,context:nil,
            eventNumber:1,clickCount:1,pressure:1)!
    }
    b.mouseDown(with:event(.leftMouseDown,0))
    b.mouseDragged(with:event(.leftMouseDragged,2))
    precondition(b.childSummaries[8]?.start == span.start+2 && b.projected[6] != nil && b.projected[7] != nil)
    try capture(other,"phase-move",width:1390,height:710)
    b.cancelOperation(nil)
    precondition(b.projectedSchedule == nil && other.plan == before)
}
project.focusProject()
project.setTheme(1)
let picker = ProjectPicker()
try capturePanel(picker.form.panel,"project-picker")
picker.form.dispose()
let agilePlan = try readPlan(Data(contentsOf:fileURL("Examples/Agile.aproj")))
precondition(agilePlan.tasks == Plan.agileSample().tasks)
var sprint = agilePlan
let monday = try Day("2026-12-14")
for (i,days) in [1,2,4,3,8,10].enumerated() { sprint.tasks[i].due = monday+days }
sprint.tasks[0].priority = "高"
sprint.tasks[1].priority = "中"
sprint.tasks[3].blocked = "等软垫样品到货"
sprint.tasks[4].priority = "高"
var space = CardWorkspace()
space.stacks = [.init(ids:[1,2,4])]
space.notes = [.init(text:"周五一起试戴，记下两款软垫的差异。",x:316,y:35)]
try sprint.setCardWorkspace(space)
let agilePage = try host.openPlan(sprint,sample:true)
agilePage.board.today = monday+1
let cards = agilePage.board.kanban!
cards.week = monday
try capture(agilePage,"agile-board",width:1200,height:710)
let todo = cards.lists[0]
let area = todo.face(2).areas.first { $0.key=="owner" }!.rect
cards.focus(todo.tasks[2].id)
cards.quickEdit(todo.tasks[2],field:"owner",from:todo,rect:area)
try capture(agilePage,"card-owner",width:1200,height:710)
cards.closeQuick()
for mode in ["list","free","calendar"] {
    cards.changeMode(mode)
    try capture(agilePage,"card-"+mode,width:1200,height:710)
}
cards.changeMode("board")
cards.query.group = "priority"
cards.query.filters = ["open"]
cards.query.rules = [CardRule(key:"phase",value:"第二轮试用")]
cards.query.sort = [CardSort(key:"due")]
cards.reload()
try capture(agilePage,"card-filter",width:1200,height:710)
cards.query = CardQuery()
cards.reload()
let reviewScope = try ProposalScope(ids:[2,3],columns:["priority","due","blocked"],allowInsert:false,outline:agilePage.schedule.outline)
let suggested = Data(#"[{"op":"update","id":2,"priority":"高","due":"2026-12-18"},{"op":"update","id":3,"blocked":"需确定试用名单"}]"#.utf8)
try agilePage.board.showReview(Proposal(data:suggested,plan:sprint,scope:reviewScope))
try capture(agilePage,"card-review",width:1200,height:710)
agilePage.board.finishReview(adopt:false)
agilePage.board.notification = ""
try capture(agilePage,"agile-board-dark",dark:true,width:960,height:600)

// Verify the actual blocker action and arm the same hover timer as a real drag.
var linked = sprint
linked.name = "样机反馈 · 前置任务"
linked.cardWorkspace = nil
linked.tasks[1].links = try Link.parse("1")
let connected = try host.openPlan(linked,sample:true)
connected.board.today = monday+1
let linkedCards = connected.board.kanban!
connected.window.setContentSize(NSSize(width:1200,height:710))
connected.board.layoutSubtreeIfNeeded()
linkedCards.focus(2)
precondition(!linkedCards.commit(linkedCards.task(2),to:.done) && linkedCards.blockedBy == 1)
try capture(connected,"card-wait",width:1200,height:710)
linkedCards.cancel()
linkedCards.changeMode("free")
linkedCards.layoutSubtreeIfNeeded()
let canvas = linkedCards.canvas!
func stackEvent(_ type:NSEvent.EventType,_ id:Int) -> NSEvent {
    let r = canvas.locations[id]!
    return NSEvent.mouseEvent(with:type,location:canvas.convert(Point(x:r.midX,y:r.midY),to:nil),modifierFlags:[],
        timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:connected.window.windowNumber,context:nil,
        eventNumber:1,clickCount:1,pressure:1)!
}
canvas.mouseDown(with:stackEvent(.leftMouseDown,2))
canvas.mouseDragged(with:stackEvent(.leftMouseDragged,1))
RunLoop.main.run(until:Date().addingTimeInterval(0.58))
precondition(canvas.stackPreview==1 && connected.plan==linked)
try capture(connected,"card-stack-preview",width:1200,height:710)
canvas.stopGesture()
canvas.mouseDown(with:stackEvent(.leftMouseDown,2))
canvas.mouseDragged(with:stackEvent(.leftMouseDragged,1))
RunLoop.main.run(until:Date().addingTimeInterval(0.58))
canvas.mouseUp(with:stackEvent(.leftMouseUp,1))
precondition(canvas.groups[1] == [1,2])
canvas.turn("expand",1)
precondition(canvas.expanded.contains(1) && connected.plan.tasks==linked.tasks)
try capture(connected,"card-take",width:1200,height:710)
project.focusProject()
board.switchView("board")
board.switchView("chart")
board.select(8)
precondition(board.otherView=="board" && board.gantt)
try capture(project,"card-return")

// Stack the seven native strips from the same window without scaling them.
project.window.setContentSize(NSSize(width:1490,height:710))
let left = board.viewStrip { _,_,_,_,_ in }
let strip = Rect(x:left-8,y:57,width:board.bounds.maxX-left,height:board.top-57)
let sheet = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(strip.width)*2,pixelsHigh:Int(strip.height)*2*Board.workModes.count,
    bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
let rows = NSGraphicsContext(bitmapImageRep:sheet)!.cgContext
for (i,mode) in Board.workModes.enumerated() {
    board.switchView(mode.key)
    RunLoop.main.run(until:Date().addingTimeInterval(0.08))
    board.layoutSubtreeIfNeeded()
    let row = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:sheet.pixelsWide,pixelsHigh:Int(strip.height)*2,
        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    row.size = strip.size
    board.cacheDisplay(in:strip,to:row)
    rows.draw(row.cgImage!,in:Rect(x:0,y:sheet.pixelsHigh-(i+1)*row.pixelsHigh,width:row.pixelsWide,height:row.pixelsHigh))
}
try sheet.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent("view-strip.png"))

let combination = ViewPair(first:.board,second:.timeline,ratio:0.51,name:"执行与排期")
board.switchView("chart")
board.openPair(combination)
board.kanban?.focus(8)
try capture(project,"pair-board-gantt",width:1490,height:835)
try capture(project,"pair-narrow",dark:true,width:530,height:772)
board.switchView("timeline")
try capture(project,"timeline-only",width:1200,height:710)
precondition(board.split==0 && board.otherView=="pair")
let calendarPair = ViewPair(first:.list,second:.calendar,stacked:true,ratio:0.46)
agilePage.board.cardWeek = monday
agilePage.board.openPair(calendarPair)
agilePage.board.kanban?.focus(2)
try capture(agilePage,"pair-list-calendar",width:1190,height:905)
let configure = PairPicker(agilePage.board,ViewPair(first:.board,second:.calendar),editing:false)
let sheetPanel = NSPanel(contentRect:configure.view.bounds,styleMask:[.borderless],backing:.buffered,defer:false)
sheetPanel.appearance = NSAppearance(named:.aqua)
sheetPanel.contentView = configure.view
try capturePanel(sheetPanel,"pair-picker")

agilePage.board.openPair(ViewPair(first:.free,second:.table,name:"整理与核对"))
try capture(agilePage,"pair-free-table",dark:true,width:1320,height:795)

// A pinned personal pair, another available in the drawer, and a hidden
// built-in show all three operations without any private project data.
precondition(board.keepPair(combination))
precondition(board.keepPair(ViewPair(first:.list,second:.calendar,stacked:true,name:"周会安排")))
board.shelf.place(ViewShortcut(combination),before:0)
board.shelf.place(Board.workModes.first { $0.key=="free" }!,before:nil)
board.switchView("chart")
board.choosePair()
try capture(project,"more-views",width:1460,height:840)
board.shelf.close()

// Drive the same file-watcher path as an AI save, with animations disabled.
let changedFile = folder.appendingPathComponent("样机试用.aproj")
let initial = try library.save(agilePlan,end:Schedule(agilePlan).end,to:changedFile,source:"示例",summary:"试用准备")
let changed = host.openProjectWindow(changedFile)
var revised = agilePlan
revised.tasks[0].owner = "陈嘉"
revised.tasks[4].progress = 100
revised.tasks.remove(at:2)
revised.tasks.insert(Task(id:8,title:"核对试用记录",owner:"林然",duration:1,progress:40),at:1)
revised.nextId = 9
try library.save(revised,end:Schedule(revised).end,to:changedFile,expected:initial,source:"AI · batch",summary:"调整试用安排")
changed.refreshExternal(animate:false)
precondition(changed.board.replayLegend.marks.removed.map(\.id)==[3])
try capture(changed,"card-marks",width:1150,height:690)
changed.board.switchView("chart")
try capture(changed,"live-marks",width:1150,height:630)
