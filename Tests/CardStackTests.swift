import Cocoa

// Exercise the actual down/drag/up paths. Calling turn() directly skips the
// old failure where the mouse press selected the stack's hidden first member.
func testCardStacks(_ host:Planner) throws {
    var plan = Plan.agileSample()
    plan.tasks[0].title = "同组甲"
    plan.tasks[1].title = "同组乙"
    let file = Library.root.appendingPathComponent("自由板叠放.aproj")
    let bytes = try Library().save(plan,end:Schedule(plan).end,to:file,source:"测试",summary:"叠放与取出")
    let page = try host.openPlan(plan,file:file,bytes:bytes)
    page.window.setContentSize(NSSize(width:1200,height:710))
    let board = page.board!, view = board.kanban!
    view.changeMode("free")
    board.layoutSubtreeIfNeeded(); view.layoutSubtreeIfNeeded()
    let free = view.canvas!
    func center(_ r:Rect) -> Point { Point(x:r.midX,y:r.midY) }
    func down(_ p:Point) { free.mouseDown(with:mouseEvent(.leftMouseDown,free,p)) }
    func drag(_ p:Point) { free.mouseDragged(with:mouseEvent(.leftMouseDragged,free,p)) }
    func up(_ p:Point) { free.mouseUp(with:mouseEvent(.leftMouseUp,free,p)) }
    func rest() { RunLoop.main.run(until:Date().addingTimeInterval(0.56)) }
    func control(_ key:String,_ id:Int = 1) {
        let p = center(free.stackTools(id,free.locations[id]!).first { $0.0==key }!.2)
        down(p); up(p)
    }
    func commands(_ source:KanbanView? = nil) -> [Choice] {
        let target = source ?? view
        var options:[Choice]?
        target.inspectMenu = { menu in options = menu.items.compactMap { $0 as? Choice } }
        target.tools["stack"]!.pressed()
        target.inspectMenu = nil
        return options!
    }
    func pick(_ id:Int,adding:Bool = false) {
        let r = free.locations[id]!, p = Point(x:r.minX+4,y:r.midY)
        let event = NSEvent.mouseEvent(with:.leftMouseDown,location:free.convert(p,to:nil),modifierFlags:adding ? [.command]:[],
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:page.window.windowNumber,context:nil,
            eventNumber:1,clickCount:1,pressure:1)!
        free.mouseDown(with:event); up(p)
    }

    board.selectAll(nil)
    precondition(board.selection.count==7 && commands().isEmpty)
    free.stackSelection()
    precondition(page.plan==plan && page.past.isEmpty)
    pick(1); pick(2,adding:true)
    precondition(commands().map(\.title)==["叠放这 2 张"])
    commands()[0].run()
    precondition(free.groups[1]==[1,2] && page.past.count==1)
    control("next"); control("expand"); control("collapse")
    precondition(free.itemID(1)==2 && board.selected==2 && board.selection==[2] && view.selectedIDs==[2])
    precondition(!view.actionIDs.contains(1) && view.actionIDs.count==6)
    precondition(page.past.count==1)
    view.key(keyEvent(page.window,51,"\u{8}"))
    precondition(page.plan.tasks.map(\.id)==[1,3,4,5,6,7] && free.groups.isEmpty)
    page.undo(false)
    precondition(page.plan.tasks==plan.tasks && free.groups[1]==[1,2])
    page.undo(false)
    precondition(page.plan==plan)
    let a = center(free.locations[1]!), b = center(free.locations[2]!)
    down(b); drag(a); up(a)
    precondition(free.groups.isEmpty && free.locations[1] != free.locations[2])
    page.undo(false)
    down(b); drag(a); rest()
    precondition(free.stackPreview==1 && page.plan==plan)
    drag(Point(x:a.x+124,y:a.y))
    precondition(free.stackPreview==nil)
    drag(a); rest()
    precondition(free.stackPreview==1)
    view.key(keyEvent(page.window,53,"\u{1b}"))
    up(a)
    precondition(free.stackPreview==nil && page.plan==plan)
    down(b); drag(a); rest(); up(a)
    precondition(free.groups[1]==[1,2] && free.itemID(1)==2 && board.selected==2)
    let c = center(free.locations[3]!)
    down(c); drag(a); rest(); up(a)
    precondition(free.groups[1]==[1,2,3] && free.itemID(1)==3 && board.selection==[3])
    let grouped = page.plan
    let grip = Point(x:free.locations[1]!.minX+4,y:a.y)
    let moved = Point(x:grip.x,y:grip.y+43)
    down(grip); drag(moved); up(moved)
    precondition(free.itemID(1)==3 && free.locations[1]!.midY==a.y+43)
    page.undo(false)
    precondition(page.plan==grouped && free.locations[1]!.midY==a.y)

    view.search.stringValue = "同组"; view.searchChanged()
    precondition(free.partial(1) && free.groups[1]==[1,2])
    precondition(free.stackTools(1,free.locations[1]!).contains { $0.1=="显示 2 / 共 3 张" })
    control("next")
    precondition(!commands().contains { $0.title.contains("取出") || $0.title.contains("拆开") })
    down(grip); drag(moved); up(moved)
    free.arrange()
    precondition(page.plan==grouped)
    view.performTool("clear")
    let untouched = free.locations[1]!
    view.search.stringValue = "#4"; view.searchChanged()
    free.arrange()
    view.performTool("clear")
    precondition(untouched==free.locations[1] && !untouched.intersects(free.locations[4]!))
    precondition(page.plan.cardWorkspace!.positions["4"] != nil)
    page.undo(false)
    precondition(page.plan==grouped)

    control("expand")
    // A button belongs to the card above it even if another member is selected.
    for id in [2,1] {
        board.select(3,reveal:false)
        control("take",id)
        precondition(board.selected==id && free.groups.values.first==[1,2,3].filter { $0 != id })
        precondition(page.plan.tasks==grouped.tasks)
        page.undo(false)
        precondition(page.plan==grouped)
        if !free.expanded.contains(1) { control("expand") }
    }
    let blank = Point(x:1005,y:520)
    precondition(free.target(blank)==nil)
    down(b); drag(blank); up(blank)
    precondition(free.groups[1]==[1,3] && free.locations[2]!.contains(blank))
    precondition(page.plan.tasks==grouped.tasks)
    page.undo(false)
    precondition(page.plan==grouped && free.groups[1]==[1,2,3])
    if !free.expanded.contains(1) { control("expand") }
    down(b); drag(blank); up(blank)
    let pair = page.plan
    control("next")
    let last = board.selected!
    commands().first { $0.title=="取出这张" }!.run()
    precondition(free.groups.isEmpty && free.locations.count==7 && board.selected==last)
    page.undo(false)
    precondition(page.plan==pair && free.groups[1]==[1,3])
    control("expand"); control("split")
    precondition(free.groups.isEmpty && page.plan.tasks==plan.tasks)
    page.undo(false)
    precondition(page.plan==pair)
    let disk = try readPlan(Data(contentsOf:file))
    precondition(disk==pair)
    page.window.performClose(nil)
    let reopened = host.openProjectWindow(file)
    precondition(reopened.plan==pair)
    let revived = reopened.board.kanban!
    revived.changeMode("free")
    reopened.board.layoutSubtreeIfNeeded(); revived.layoutSubtreeIfNeeded()
    precondition(revived.canvas?.groups[1]==[1,3] && revived.canvas?.locations[2]?.contains(blank)==true)
    let surface = revived.canvas!
    surface.turn("next",1)
    let face = surface.itemID(1)
    surface.turn("expand",1)
    surface.scroll(Point(x:0,y:52))
    let origin = surface.visibleRect.origin
    precondition(origin.y>0)
    for mode in ["list","table","chart","calendar"] {
        reopened.board.switchView(mode)
        reopened.board.layoutSubtreeIfNeeded()
        reopened.board.switchView("free")
        reopened.board.layoutSubtreeIfNeeded(); reopened.board.kanban!.layoutSubtreeIfNeeded()
        let restored = reopened.board.kanban!.canvas!
        precondition(restored.expanded.contains(1) && restored.front[1]==face)
        precondition(restored.visibleRect.origin==origin && reopened.board.selection==[face])
        precondition(reopened.plan==pair && reopened.past.isEmpty)
    }
    reopened.window.performClose(nil)

    let empty = Plan.blank(.agile,name:"粘贴后切页")
    let other = Library.root.appendingPathComponent("粘贴后切页.aproj")
    let data = try Library().save(empty,end:Schedule(empty).end,to:other,source:"测试",summary:"七张")
    let pasted = try host.openPlan(empty,file:other,bytes:data)
    let cards = pasted.board.kanban!
    inModal { form in precondition(form.ok.isEnabled); form.ok.performClick(nil) }
    cards.pasteCards((1...7).map { "测试任务\($0)" }.joined(separator:"\n"),ids:[])
    cards.changeMode("free")
    pasted.board.layoutSubtreeIfNeeded(); cards.layoutSubtreeIfNeeded()
    let afterPaste = cards.canvas!
    precondition(pasted.board.selection.count==7 && !afterPaste.canStackSelection)
    precondition(commands(cards).isEmpty)
    pasted.board.select(nil,reveal:false)
    cards.toggleSelection(1); cards.toggleSelection(2)
    precondition(afterPaste.canStackSelection)
    pasted.board.switchView("table"); pasted.board.switchView("free")
    let returned = pasted.board.kanban!
    pasted.board.layoutSubtreeIfNeeded(); returned.layoutSubtreeIfNeeded()
    precondition(pasted.board.selection==[1,2] && !returned.canvas!.canStackSelection)
    precondition(commands(returned).isEmpty)
    precondition((pasted.plan.cardWorkspace?.stacks ?? []).isEmpty && pasted.past.count==1)
    pasted.window.performClose(nil)

    // Older documents may contain exactly coincident coordinates. Resolve
    // these on display; an unrelated read must never dirty the file.
    plan.cardWorkspace = .init(positions:["1":.init(x:14,y:14),"2":.init(x:14,y:14)],
                               notes:[.init(text:"便签",x:594,y:14)])
    let layout = CardLayout(plan,columns:3)
    precondition(Set(layout.points.values).count==7 && layout.workspace==plan.cardWorkspace)
    let changed = try layout.applying(.arrange,ids:[4],visible:[4])
    precondition(changed.positions["4"] != .init(x:14,y:14) && changed.positions["4"] != .init(x:594,y:14))
    precondition(changed.positions["1"]==plan.cardWorkspace?.positions["1"] && changed.notes==plan.cardWorkspace?.notes)
}
