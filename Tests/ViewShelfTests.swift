import Cocoa

// Send actual press/drag/release events to the canvas buttons and the card
// toolbar, then use a separate CLI process against this same isolated library.
func testViewShelf(_ host:Planner) throws {
    var plan = Plan.blank(.waterfall,name:"顶栏操作",start:try Day("2026-12-14"))
    plan.tasks = [Task(id:1,title:"确认安排",duration:1)]
    plan.nextId = 2
    let file = Library.root.appendingPathComponent("顶栏操作.aproj")
    let bytes = try Library().save(plan,end:Schedule(plan).end,to:file,source:"测试",summary:"顶栏")
    let page = try host.openPlan(plan,file:file,bytes:bytes)
    precondition(page.window.ignoresMouseEvents && page.window.alphaValue==0)
    let b = page.board!, shelf = b.shelf
    page.window.contentMinSize = NSSize(width:410,height:320)
    func paint(_ width:Int = 1360) {
        page.window.setContentSize(NSSize(width:width,height:725))
        b.layoutSubtreeIfNeeded()
        _ = renderedImage(NSSize(width:1,height:1)) { b.draw(b.bounds) }
    }
    func point(_ key:String) -> Point {
        let r = shelf.slots.first { $0.item.key==key }!.rect
        return Point(x:r.midX,y:r.midY)
    }
    func gesture(_ source:String,to end:Point? = nil,row:Bool = false,cancel:Bool = false) {
        let view:NSView, start:Point
        if row {
            let button = shelf.drawer!.entries.first { $0.item.key==source }!
            view = button
            start = b.convert(Point(x:50,y:16),from:button)
        } else {
            view = b.kanban?.tools[source] as NSView? ?? b
            start = point(source)
        }
        view.mouseDown(with:mouseEvent(.leftMouseDown,b,start))
        if let end { view.mouseDragged(with:mouseEvent(.leftMouseDragged,b,end)) }
        if cancel { b.keyDown(with:keyEvent(page.window,53,"\u{1b}")) }
        view.mouseUp(with:mouseEvent(.leftMouseUp,b,end ?? start))
        paint()
    }
    func cli(_ args:String...) throws {
        let process = Process(), sink = Pipe()
        process.executableURL = fileURL(ProcessInfo.processInfo.environment["APLUS_PROJECT_BIN"] ?? "aplus-project")
        process.arguments = ["--agent"]+args
        process.standardOutput = sink
        try process.run()
        let data = sink.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        precondition(process.terminationStatus==0 && !data.isEmpty)
        page.reloadViewsIfChanged()
        let local = try LocalViews.load()
        precondition(page.viewSettings==local,"CLI 顶栏修改未在开着的窗口生效")
        paint()
    }
    var keys:[String] { shelf.pinned.map(\.key) }
    paint()
    precondition(keys==LocalViews.defaults && keys==Board.workModes.map(\.key))
    let original = b.pairAnchor
    gesture("timeline")
    precondition(b.currentView=="timeline" && b.split==0 && b.pairAnchor==original)
    gesture("timeline",to:point("combine"))
    precondition(!keys.contains("timeline") && shelf.moreSelected && b.currentView=="timeline")
    gesture("combine")
    precondition(shelf.drawer!.entries.first?.item.key=="timeline")
    gesture("timeline",to:Point(x:point("list").x-8,y:point("list").y),row:true)
    precondition(keys.first=="timeline" && !shelf.moreSelected && shelf.drawer==nil)
    gesture("chart")
    precondition(b.currentView=="chart" && b.split>0)
    gesture("board")
    precondition(b.currentView=="board" && b.pairAnchor==original)
    let before = keys
    gesture("free",to:Point(x:134,y:510))
    gesture("calendar",to:point("combine"),cancel:true)
    precondition(keys==before && b.currentView=="board")
    gesture("free",to:point("combine"))
    precondition(!keys.contains("free") && b.kanban!.tools["free"]!.isHidden)
    gesture("combine")
    gesture("free",row:true)
    precondition(b.currentView=="free" && !keys.contains("free"))
    gesture("combine")
    gesture("free",to:point("combine"),row:true)
    precondition(keys.first=="free" && b.currentView=="free")
    gesture("free",to:Point(x:point("chart").x+10,y:point("chart").y))
    precondition(keys.firstIndex(of:"free")! == keys.firstIndex(of:"chart")!+1)
    var menu:NSMenu?
    b.kanban!.inspectMenu = { menu = $0 }
    let calendar = b.kanban!.tools["calendar"]!
    calendar.rightMouseDown(with:mouseEvent(.rightMouseDown,b,point("calendar")))
    (menu!.items.first { $0.title=="从顶栏收起" } as! Choice).run()
    precondition(!keys.contains("calendar"))
    gesture("combine")
    let panel = shelf.drawer!
    panel.keyDown(with:keyEvent(page.window,125,""))
    panel.keyDown(with:keyEvent(page.window,49," "))
    precondition(keys.first=="calendar")
    panel.keyDown(with:keyEvent(page.window,53,"\u{1b}"))
    precondition(shelf.drawer==nil)

    try cli("views","create","看板","甘特图","--name","周会","--pin")
    let pairKey = keys[0]
    precondition(pairKey.hasPrefix("pair/"))
    gesture(pairKey)
    precondition(b.kanban?.pair?.choice.title=="周会")
    try cli("views","edit","周会","--name","周会安排","--axis","上下")
    precondition(keys[0]==pairKey && b.kanban?.pair?.choice.title=="周会安排" && b.kanban?.pair?.choice.stacked==true)
    try cli("views","hide",pairKey)
    precondition(b.currentView=="pair" && shelf.moreSelected)
    try cli("views","remove","周会安排")
    precondition(b.currentView=="free" && b.backToPair==nil && b.savedPairs.isEmpty)

    for item in shelf.pinned { shelf.place(item,before:nil) }
    paint()
    precondition(shelf.slots.count==1 && shelf.moreSelected && b.pairAnchor==original)
    gesture("combine")
    gesture("chart",to:point("combine"),row:true)
    precondition(keys==["chart"])
    shelf.reset(); paint()
    precondition(keys==LocalViews.defaults)
    for i in 1...7 {
        let pair = ViewPair(first:.list,second:.calendar,name:"计划 \(i)")
        precondition(b.keepPair(pair))
        shelf.toggle(ViewShortcut(pair))
    }
    paint(475); b.choosePair()
    precondition(shelf.drawer!.entries.count==14 && shelf.slots.count<keys.count)
    let extra = shelf.drawer!.entries.first { $0.item.key=="timeline" }!.item
    let drop = b.pairAnchor
    gesture(extra.key,to:Point(x:drop.minX-1,y:drop.midY),row:true)
    paint(475)
    precondition(shelf.slots.contains { $0.item.key==extra.key })
    shelf.reset()
    precondition(b.savedPairs.count==7)
    for pair in b.savedPairs { precondition(b.keepPair(pair,remove:true)) }
    host.home.reload()
    try cli("star",file.path)
    host.home.reloadIfChanged()
    precondition(host.home.projects.contains { $0.file==file && $0.pinned })
    try cli("unstar",file.path)
    host.home.reloadIfChanged()
    precondition(host.home.projects.contains { $0.file==file && !$0.pinned })
    let previous = try PersonalSettings.load()
    try cli("settings","--appearance","dark","--resume","on","--tips","off")
    host.refreshPersonalSettings()
    precondition(host.theme==2 && host.home.resume.state == .on && !b.tipsEnabled)
    try cli("settings","--appearance",previous.appearance.rawValue,"--resume",previous.resume ? "on":"off","--tips",previous.tips ? "on":"off")
    host.refreshPersonalSettings()
    let disk = try Data(contentsOf:file)
    precondition(disk==bytes && page.plan==plan && page.past.isEmpty && !page.dirty)
    page.window.performClose(nil)
    print("✓ 更多视图 · 甘特与瀑布、双向拖拽与取消、右键与键盘、窄窗口找回、CLI 变更组合和星标即时刷新，文件及撤销栈不变")
}
