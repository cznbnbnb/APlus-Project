import Cocoa

// Use real AppKit tabs in an isolated project library, including the launch path.
precondition(ProcessInfo.processInfo.environment["APLUS_PROJECT_HOME"] != nil)
let app = NSApplication.shared
let launch = Notification(name:NSApplication.didFinishLaunchingNotification)
let owner = Planner()
let library = try Library()
var files = [URL]()
for name in ["设计排期","试产验证","交付检查"] {
    let file = Library.root.appendingPathComponent(name+".aproj")
    var plan = Plan.sample()
    plan.name = name
    try library.save(plan,end:Schedule(plan).end,to:file,source:"测试",summary:"标签页")
    files.append(file)
}
for file in files.prefix(2) { precondition(owner.application(app,openFile:file.path)) }
owner.applicationDidFinishLaunching(launch)
let a = owner.openProjectWindow(files[0]), b = owner.openProjectWindow(files[1])
let home = owner.home!
#if APLUS_BACKGROUND_TESTS
precondition(app.activationPolicy() == .accessory)
precondition(owner.projectWindows.allSatisfy { $0.window.alphaValue == 0 && $0.window.ignoresMouseEvents })
#endif
precondition(owner.showingHome && owner.projectWindows.count == 3)
precondition(owner.projectTabGroup?.windows == [owner.window,a.window,b.window])
precondition(b.isFrontTab && !a.isFrontTab && b.window.tab.title == "试产验证")
precondition(b.window.tab.toolTip == files[1].path && b.projectTabGroup?.isTabBarVisible == true)
do {
    let source = a.plan
    var plan = source
    plan.tasks[3].note = "只更新后台标签"
    let before = try Data(contentsOf:files[0])
    try library.save(plan,end:Schedule(plan).end,to:files[0],expected:before,
                     source:"AI · update",summary:"后台变化")
    a.refreshExternal()
    precondition(a.plan==plan && !a.isFrontTab && b.isFrontTab && a.board.replay==nil)
    precondition(a.board.replayNotice?.unread==true && b.board.replayNotice==nil)
    let changed = plan.tasks[3].id
    precondition(a.board.displayedMarks[changed] == .edit && b.board.displayedMarks.isEmpty)
    a.focusProject()
    precondition(a.board.replay==nil && a.board.replayNotice?.actor=="AI")
    _ = renderedImage(a.board.bounds.size) { a.board.draw(a.board.bounds) }
    precondition(a.board.controls.contains { $0.0=="change/report" })
    a.board.handleChange("change/later")
    _ = renderedImage(a.board.bounds.size) { a.board.draw(a.board.bounds) }
    precondition(a.board.controls.contains { $0.0=="change/report" } && a.board.replayLater)
    precondition(a.board.controls.contains { $0.0=="change/marks" })
    a.board.handleChange("change/marks")
    precondition(a.board.displayedMarks.isEmpty)
    a.board.handleChange("change/marks")
    precondition(a.board.displayedMarks[changed] == .edit)
    try a.apply(source)
    precondition(a.board.replayNotice==nil && a.board.replay==nil)
    a.past.removeAll()
    b.focusProject()
    print("Replay · background tab, badge, return without autoplay, defer and clear on manual commit OK")
}
do {
    let page = b.window as! ProjectWindow, group = b.projectTabGroup!
    let frame = page.frame
    precondition(page.tabKind == .plan && (owner.window as! ProjectWindow).tabKind == .home)
    precondition(page.titleVisibility == .hidden && page.toolbarStyle == .unifiedCompact)
    for width:CGFloat in [620,1060,1390] {
        page.setFrame(Rect(x:40,y:50,width:width,height:600),display:true)
        RunLoop.main.run(until:Date().addingTimeInterval(0.055))
        page.strip.layoutSubtreeIfNeeded()
        let area = page.strip.convert(page.strip.bounds,to:nil)
        let zoom = page.standardWindowButton(.zoomButton)!
        precondition(zoom.convert(zoom.bounds,to:nil).maxX <= area.minX)
        precondition(page.frame.height-page.contentLayoutRect.height <= 48 && area.minY == page.contentLayoutRect.maxY)
        precondition(page.contentLayoutRect.size == b.board.frame.size && b.board.frame.height>=500)
        let cells = page.strip.subviews.compactMap { $0 as? NSButton }.filter { $0.accessibilitySubrole() == .tabButtonSubrole }
        precondition(cells.map(\.title) == ["最近项目","设计排期","试产验证"])
        precondition(cells.filter { $0.state == .on }.map(\.title) == ["试产验证"])
        for button in cells {
            let width = (button.title as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:13,weight:.medium)]).width
            precondition(button.frame.width>=width+65 && button.frame.width<=135 && page.strip.bounds.contains(button.frame))
        }
    }
    page.setFrame(frame,display:true)
    page.strip.move(page,to:group,at:1)
    precondition(group.windows == [owner.window,b.window,a.window])
    page.moveTabToNewWindow(nil)
    precondition(page.tabGroup !== group && group.windows == [owner.window,a.window])
    page.strip.move(page,to:group,at:group.windows.count)
    precondition(group.windows == [owner.window,a.window,b.window] && b.isFrontTab)
    print("Native 2.9.1: one title row, complete labels, page graphics, resize, reorder, tear off and rejoin OK")
}
let alias = Library.root.appendingPathComponent("同一计划.aproj")
try FileManager.default.createSymbolicLink(at:alias,withDestinationURL:files[0])
precondition(b.openProjectWindow(alias) === a && a.isFrontTab && owner.projectWindows.count == 3)
a.command("nextTab")
precondition(b.isFrontTab)
b.command("previousTab")
precondition(a.isFrontTab)
a.command("home")
precondition(owner.isFrontTab)
home.reload()
home.table.selectAll(nil)
precondition(home.selectedProjects.count == 3)
home.openSelection()
precondition(owner.projectWindows.count == 4)
let c = owner.openProjectWindow(files[2])
precondition(c.projectTabGroup === a.projectTabGroup)
let entry = home.projects.first { $0.file == files[1] }!
home.perform("rename",entry)
precondition(b.isFrontTab && FileManager.default.fileExists(atPath:files[1].path))

let initial = a.plan, before = b.plan
var edited = initial
edited.tasks[0].title = "修改只属于设计排期"
a.focusProject()
try a.apply(edited)
a.board.select(6,.duration)
a.board.zoom = 27
let editor = a.board!, saved = editor.workspace
let unmodified = try Data(contentsOf:files[1])
b.focusProject()
b.board.select(3,.pred)
a.focusProject()
a.command("splitTab")
precondition(a.projectTabGroup !== b.projectTabGroup && a.projectTabGroup?.windows.count == 1)
precondition(a.board === editor && a.board.workspace == saved && a.past.count == 1)
a.command("undo")
precondition(a.plan == initial && b.plan == before && b.past.isEmpty && b.board.selected == 3)
a.command("redo")
precondition(a.plan == edited)
let untouched = try Data(contentsOf:files[1])
precondition(untouched == unmodified)

func keyEvent(_ window:NSWindow,_ code:UInt16,_ text:String) -> NSEvent {
    NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                     windowNumber:window.windowNumber,context:nil,characters:text,charactersIgnoringModifiers:text,
                     isARepeat:false,keyCode:code)!
}
func mouseEvent(_ type:NSEvent.EventType,_ view:NSView,_ point:Point,clicks:Int = 1) -> NSEvent {
    NSEvent.mouseEvent(with:type,location:view.convert(point,to:nil),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                       windowNumber:view.window!.windowNumber,context:nil,eventNumber:1,clickCount:clicks,pressure:1)!
}
func inModal(_ action:@escaping (Form)->Void) {
    let choice = Timer(timeInterval:0.05,repeats:false) { _ in
        let form = NSApp.modalWindow!.contentView as! Form
        #if APLUS_BACKGROUND_TESTS
        precondition(form.panel.alphaValue == 0 && form.panel.ignoresMouseEvents)
        #endif
        let timeout = Timer(timeInterval:2,repeats:false) { [weak form] _ in
            if let form,NSApp.modalWindow === form.panel { preconditionFailure("未关闭 \(form.panel.title), 焦点 \(String(describing:form.panel.firstResponder))") }
        }
        RunLoop.main.add(timeout,forMode:.modalPanel)
        action(form)
    }
    RunLoop.main.add(choice,forMode:.modalPanel)
}
// Native "+" and keyboard shortcuts must not discard another tab's pending cell.
func pickProject(_ kind:ProjectKind?,keyboard:Bool = false) {
    inModal { form in
        let buttons = form.subviews.compactMap { $0 as? ProjectChoice }
        let options = buttons.sorted { $0.frame.minX < $1.frame.minX }
        precondition(options.map(\.kind) == [.waterfall,.agile], "Unexpected choices \(buttons.map(\.title))")
        precondition(form.panel.defaultButtonCell === options[0].cell || options[0].keyEquivalent == "\r", "Missing default action")
        if keyboard {
            precondition(form.panel.firstResponder === options[0],String(describing:form.panel.firstResponder))
            let event = kind == nil ? keyEvent(form.panel,53,"\u{1b}"):keyEvent(form.panel,36,"\r")
            form.panel.sendEvent(event)
        } else if let kind { buttons.first { $0.kind == kind }!.performClick(nil) }
        else { form.cancel.performClick(nil) }
    }
}
a.board.select(2,.title)
a.board.beginEdit("尚未提交的名称")
let input = a.board.editor!
pickProject(nil,keyboard:true)
a.command("new")
precondition(owner.projectWindows.count == 4 && a.board.editor === input)
pickProject(.waterfall,keyboard:true)
a.window.newWindowForTab(nil)
let empty = owner.projectWindows.last!
precondition(empty.board.editor != nil && empty.url == nil && empty.projectTabGroup === a.projectTabGroup)
pickProject(.waterfall)
empty.command("newTab")
precondition(owner.projectWindows.last!.window.tab.title != empty.window.tab.title)
owner.projectWindows.last!.window.performClose(nil)
empty.window.performClose(nil)
a.focusProject()
precondition(a.board.editor === input && (input.currentEditor()?.string ?? input.stringValue) == "尚未提交的名称")
a.board.finishEdit(cancel:true)
precondition(a.plan == edited)
for _ in 0..<16 {
    autoreleasepool {
        a.newProject(.waterfall)
        owner.activePlanner.command("nextTab")
        owner.activePlanner.command("previousTab")
        owner.activePlanner.window.performClose(nil)
    }
    RunLoop.main.run(until:Date().addingTimeInterval(0.02))
    precondition(owner.projectWindows.count == 4 && a.isFrontTab)
}
precondition(a.projectTabGroup?.isTabBarVisible == true)
a.command("home")
precondition(owner.activePlanner.showingHome && a.projectTabGroup?.windows.first === owner.activePlanner.window)
a.focusProject()
a.command("joinTabs")
precondition(owner.projectWindows.filter(\.showingHome).count == 1 && owner.projectWindows.count == 4)
precondition(b.projectTabGroup === a.projectTabGroup && a.isFrontTab)
let sheet = try ImportBook(fileURL("Examples/Trial.xml")).read(0)
try a.acceptImport(ImportPreview(sheet),append:false,source:"测试导入")
let imported = owner.activePlanner
precondition(imported !== a && imported.draft && imported.plan.tasks.count == 4 && a.plan == edited)
precondition((imported.window as! ProjectWindow).tabKind == .draft && imported.window.tab.title == imported.plan.name)
precondition(imported.projectTabGroup === a.projectTabGroup)
imported.window.performClose(nil)
try a.acceptImport(ImportPreview(sheet,appending:a.plan),append:true,source:"测试追加")
precondition(a.plan.tasks.count == edited.tasks.count+4 && owner.projectWindows.count == 4)
a.command("undo")
precondition(a.plan == edited)

a.focusProject()
a.command("newWindow")
let other = owner.activePlanner
precondition(other.showingHome && other.projectTabGroup !== a.projectTabGroup)
let d = try other.openPlan(Plan(name:"独立草稿",start:.today))
try d.saveDocument(to:Library.draftFile(),copy:false)
let draft = d.url!
precondition(d.projectTabGroup === other.projectTabGroup && d.draft)
other.window.performClose(nil)
a.focusProject()
b.focusProject()
b.board.select(5,.duration)
let order = b.projectTabGroup!.windows.map { $0.tab.title }
owner.preferences.set(true,forKey:"resumeLast")
precondition(owner.applicationShouldTerminate(app) == .terminateNow)
for page in owner.projectWindows {
    precondition(!FileManager.default.fileExists(atPath:page.recoveryLocation.path))
    page.window.close()
}
let restored = Planner()
restored.applicationDidFinishLaunching(launch)
let pages = restored.projectWindows
let restoredB = pages.first { $0.url == files[1] }!
let restoredD = pages.first { $0.url == draft }!
precondition(pages.count == 5 && pages.filter(\.isFrontTab).count == 2)
precondition(restoredB.isFrontTab && restoredB.projectTabGroup!.windows.map { $0.tab.title } == order)
precondition(restoredB.board.selected == 5 && restoredB.board.column == .duration)
precondition(restoredD.isFrontTab && restoredD.projectTabGroup?.windows.count == 1)
precondition(restoredD.projectTabGroup !== restoredB.projectTabGroup)
restored.preferences.set(false,forKey:"resumeLast")
precondition(restored.applicationShouldTerminate(app) == .terminateNow)
for page in pages { page.window.close() }
let clean = Planner()
clean.applicationDidFinishLaunching(launch)
precondition(clean.showingHome && clean.projectWindows.count == 1)
inModal { form in
    let sample = form.subviews.compactMap { $0 as? ActionButton }.first { $0.title == "试用示例看板" }!
    precondition(!sample.frame.intersects(form.cancel.frame))
    sample.performClick(nil)
}
clean.command("new")
let samplePage = clean.activePlanner
precondition(samplePage.demo == Plan.agileSample() && samplePage.url == nil && !samplePage.dirty)
precondition(samplePage.board.kanban?.lists.map { $0.tasks.count } == [3,2,2])
samplePage.command("table")
samplePage.board.selectAll(nil)
precondition(samplePage.board.selection.count == 7)
samplePage.command("kanban")
precondition(samplePage.board.selection.count == 7 && !samplePage.dirty && samplePage.url == nil)
samplePage.window.performClose(nil)
try testCardWorkspace(clean)
try testCardStacks(clean)
try testViewPairs(clean)
try testViewShelf(clean)
try testWorkspaceJourneys(clean)
precondition(clean.showingHome && clean.projectWindows.count == 1)
pickProject(.agile)
clean.home.actions[0].pressed()
let agile = clean.activePlanner
let kanban = agile.board.kanban!
precondition(agile.plan.agile && agile.plan.tasks.isEmpty && agile.url == nil && agile.board.editor == nil)
agile.board.layoutSubtreeIfNeeded()
let todo = kanban.lists[0], doing = kanban.lists[1]
let start = Point(x:todo.rect(0).midX,y:todo.rect(0).midY)
todo.mouseDown(with:mouseEvent(.leftMouseDown,todo,start))
do {
    let panel = kanban.quickPanel!
    precondition(panel.task == nil && panel.key=="title" && NSApp.modalWindow == nil)
    let field = panel.input.currentEditor() as! NSTextView
    field.insertText("   ",replacementRange:field.selectedRange())
    panel.confirm()
    precondition(kanban.quickPanel === panel)
    field.insertText("试用反馈",replacementRange:field.selectedRange())
    field.doCommand(by:#selector(NSResponder.cancelOperation(_:)))
    precondition(kanban.quickPanel == nil)
}
precondition(agile.plan.tasks.isEmpty && agile.url == nil && agile.past.isEmpty)
agile.command("add")
precondition(kanban.quickPanel?.input.stringValue.clean == "试用反馈")
inModal { f in
    let fields = f.subviews.compactMap { $0 as? NSTextField }.filter(\.isEditable).sorted { $0.frame.minY < $1.frame.minY }
    precondition(fields[0].stringValue.clean == "试用反馈")
    f.panel.makeFirstResponder(fields[1])
    let owner = fields[1].currentEditor() as! NSTextView
    owner.insertText("林然",replacementRange:owner.selectedRange())
    fields[2].stringValue = "迭代一"
    precondition(f.ok.isEnabled)
    f.panel.sendEvent(keyEvent(f.panel,36,"\r"))
}
kanban.quickPanel!.subviews.compactMap { $0 as? ActionButton }.first { $0.title == "详情" }!.pressed()
precondition(kanban.cardDraft == nil)
let agileFile = agile.url!
precondition(agile.draft && agile.schedule.allPending && agile.plan.name == "试用反馈")
precondition(kanban.lists.map { $0.tasks.count } == [1,0,0])
let t = agile.plan.tasks[0]
precondition(t.owner == "林然" && t.phase == "迭代一" && agile.window.firstResponder === agile.board)
let otherLane = Point(x:kanban.columnFrame(1).midX,y:kanban.columnFrame(1).midY)
let sameLane = Point(x:kanban.columnFrame(0).midX,y:kanban.columnFrame(0).midY)
for p in [sameLane,.zero,otherLane] {
    todo.mouseDown(with:mouseEvent(.leftMouseDown,todo,start))
    todo.mouseDragged(with:mouseEvent(.leftMouseDragged,kanban,otherLane))
    precondition(kanban.target == .doing)
    if p == otherLane { agile.board.keyDown(with:keyEvent(agile.window,53,"\u{1b}")) }
    if p != .zero { todo.mouseDragged(with:mouseEvent(.leftMouseDragged,kanban,p)) }
    todo.mouseUp(with:mouseEvent(.leftMouseUp,kanban,p))
    precondition(kanban.target == nil && agile.plan.tasks == [t] && agile.past.count == 1)
}
todo.mouseDown(with:mouseEvent(.leftMouseDown,todo,start))
todo.mouseDragged(with:mouseEvent(.leftMouseDragged,kanban,otherLane))
todo.mouseUp(with:mouseEvent(.leftMouseUp,kanban,otherLane))
precondition(agile.plan.tasks[0].unknownProgress && kanban.lists[1].tasks.first?.id == t.id)
let complete = Point(x:doing.rect(0).maxX-42,y:doing.rect(0).maxY-23)
doing.mouseDown(with:mouseEvent(.leftMouseDown,doing,complete))
doing.mouseUp(with:mouseEvent(.leftMouseUp,doing,complete))
precondition(agile.plan.tasks[0].progress == 100 && kanban.lists[2].tasks.count == 1)
let toolbar = kanban.subviews.compactMap { $0 as? ActionButton }
let undo = toolbar.first { $0.symbol == "arrow.uturn.backward" }!
let redo = toolbar.first { $0.symbol == "arrow.uturn.forward" }!
precondition(undo.isEnabled && !redo.isEnabled)
undo.performClick(nil)
precondition(agile.plan.tasks[0].kanbanLane == .doing && kanban.lists[1].tasks.count == 1)
precondition(redo.isEnabled)
redo.performClick(nil)
precondition(agile.plan.tasks[0].kanbanLane == .done && !redo.isEnabled)
agile.command("table")
precondition(agile.board.kanban == nil && !agile.board.gantt)
precondition(agile.change("update",id:t.id,fields:["progress":"45"]))
_ = renderedImage(agile.board.bounds.size) { agile.board.draw(agile.board.bounds) }
let back = agile.board.controls.first { $0.0 == "kanban" }!.1
agile.board.mouseDown(with:mouseEvent(.leftMouseDown,agile.board,Point(x:back.midX,y:back.midY)))
agile.board.mouseUp(with:mouseEvent(.leftMouseUp,agile.board,Point(x:back.midX,y:back.midY)))
let again = agile.board.kanban!
precondition(again.lists[1].tasks.first?.progress == 45)
precondition(again.commit(agile.plan.tasks[0],to:.doing,fields:["note":"下一轮复测"]))
precondition(agile.plan.tasks[0].progress == 45)
precondition(again.commit(nil,to:.todo,fields:["title":"分配任务"]))
let extra = agile.plan.tasks.last!
testCardFields(agile)
agile.command("search")
let inputSearch = again.search.currentEditor() as! NSTextView
for word in ["试用","林然","迭代一","复测","不匹配"] {
    inputSearch.selectAll(nil)
    inputSearch.insertText(word,replacementRange:inputSearch.selectedRange())
    let counts = again.lists.map { $0.tasks.count }
    precondition(counts == (word == "不匹配" ? [0,0,0]:[0,1,0]),"\(word) \(again.search.stringValue) \(counts)")
}
agile.command("delete")
precondition(agile.plan.tasks.count == 2)
inputSearch.doCommand(by:#selector(NSResponder.cancelOperation(_:)))
precondition(agile.window.firstResponder === agile.board && again.search.stringValue.isEmpty)
precondition(again.lists.map { $0.tasks.count } == [1,1,0])
agile.command("search")
let searchEditor = again.search.currentEditor() as! NSTextView
searchEditor.insertText("任务",replacementRange:searchEditor.selectedRange())
precondition(again.lists.map { $0.tasks.count } == [1,0,0])
(again.search.cell as! NSSearchFieldCell).cancelButtonCell!.performClick(again.search)
precondition(again.search.stringValue.isEmpty && again.lists.map { $0.tasks.count } == [1,1,0])
agile.window.makeFirstResponder(agile.board)
agile.board.keyDown(with:keyEvent(agile.window,125,"\u{f701}"))
precondition(agile.board.selected == extra.id)
agile.board.keyDown(with:keyEvent(agile.window,124,"\u{f703}"))
precondition(agile.board.selected == t.id)
agile.board.keyDown(with:keyEvent(agile.window,123,"\u{f702}"))
precondition(agile.board.selected == extra.id)
let testPasteboard = NSPasteboard.withUniqueName()
testPasteboard.setString("不应覆盖",forType:.string)
agile.board.cellPasteboard = testPasteboard
agile.board.selectAll(nil)
precondition(agile.board.selection == [t.id,extra.id])
again.focus(extra.id)
agile.board.paste(nil)
precondition(again.quickPanel?.input.stringValue=="不应覆盖" && again.quickPanel?.task==nil)
again.closeQuick()
agile.board.keyDown(with:keyEvent(agile.window,0,"a"))
agile.board.mouseDown(with:mouseEvent(.leftMouseDown,again.lists[1],start))
agile.board.rightMouseDown(with:mouseEvent(.rightMouseDown,again.lists[1],start))
precondition(agile.board.editor == nil && agile.board.selection == [extra.id] && agile.plan.tasks.last == extra)
testPasteboard.releaseGlobally()
inModal { f in
    precondition((f.first as! NSTextField).stringValue == extra.title)
    f.subviews.compactMap { $0 as? NSButton }.first { $0.title == "删除卡片" }!.performClick(nil)
}
again.lists[0].mouseDown(with:mouseEvent(.leftMouseDown,again.lists[0],start,clicks:2))
again.lists[0].mouseUp(with:mouseEvent(.leftMouseUp,again.lists[0],start,clicks:2))
precondition(agile.plan.tasks.map(\.id) == [t.id] && again.lists[0].tasks.isEmpty)
agile.command("undo")
precondition(agile.plan.tasks.last == extra)
again.focus(extra.id)
agile.board.keyDown(with:keyEvent(agile.window,51,"\u{7f}"))
precondition(agile.plan.tasks.map(\.id) == [t.id])
agile.command("chart")
precondition(agile.board.kanban == nil && agile.board.gantt && agile.plan.agile)
agile.window.performClose(nil)
let reopened = clean.openProjectWindow(agileFile)
precondition(reopened.board.kanban?.lists[1].tasks.first?.note == "下一轮复测" && reopened.schedule.allPending)
precondition(reopened.plan.tasks.first?.owner == "林然")
reopened.window.performClose(nil)
print("新建选择、取消、卡片编辑、拖动、搜索、撤销、删除、表格互通、甘特图和看板重开通过")
do {
    var load = Plan.blank(.agile,name:"长看板")
    load.tasks = (1...20_000).map { Task(id:$0,title:"反馈 \($0)",unscheduled:true) }
    load.nextId = load.tasks.count+1
    let page = try clean.openPlan(load,sample:true)
    let view = page.board.kanban!, list = view.lists[0]
    page.board.layoutSubtreeIfNeeded()
    let last = list.rect(load.tasks.count-1)
    view.focus(load.tasks.count)
    page.window.displayIfNeeded()
    precondition(list.visibleRect.contains(last) && list.subviews.isEmpty)
    page.board.keyDown(with:keyEvent(page.window,126,"\u{f700}"))
    precondition(page.board.selected == load.tasks.count-1 && page.board.scrollY == 0)
    view.search.stringValue = "反馈 20000"
    view.searchChanged()
    page.board.layoutSubtreeIfNeeded()
    precondition(list.tasks.count == 1 && list.visibleRect.minY == 0)
    page.board.cancelOperation(nil)
    precondition(list.tasks.count == load.tasks.count && page.plan == load && page.past.isEmpty)
    page.window.performClose(nil)
    print("长看板 20,000 张卡片 · 滚动、选择、筛选和清除通过")
}
clean.window.close()
print("Native 2.9 OK: Finder, recent multi-open, deduplication, tab routing, editor and undo isolation, detach, repeat close, merge, import and window restoration")
