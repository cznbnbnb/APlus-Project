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
    a.focusProject()
    precondition(a.board.replay==nil && a.board.replayNotice?.actor=="AI")
    _ = renderedImage(a.board.bounds.size) { a.board.draw(a.board.bounds) }
    precondition(a.board.controls.contains { $0.0=="change/report" })
    a.board.handleChange("change/later")
    _ = renderedImage(a.board.bounds.size) { a.board.draw(a.board.bounds) }
    precondition(a.board.controls.contains { $0.0=="change/report" } && a.board.replayLater)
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

// Native "+" and keyboard shortcuts must not discard another tab's pending cell.
a.board.select(2,.title)
a.board.beginEdit("尚未提交的名称")
let input = a.board.editor!
a.window.newWindowForTab(nil)
let empty = owner.projectWindows.last!
precondition(empty.board.editor != nil && empty.url == nil && empty.projectTabGroup === a.projectTabGroup)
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
        a.command("newTab")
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
clean.window.close()
print("Native 2.9 OK: Finder, recent multi-open, deduplication, tab routing, editor and undo isolation, detach, repeat close, merge, import and window restoration")
