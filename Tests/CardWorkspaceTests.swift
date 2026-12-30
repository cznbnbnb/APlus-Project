import Cocoa

// Real AppKit events, project files and the same isolated library as the tab tests.
func testCardWorkspace(_ host:Planner) throws {
    var plan = Plan.agileSample()
    let monday = try Day("2026-12-14")
    plan.tasks[0].priority = "中"
    plan.tasks[1].priority = "高"
    plan.tasks[3].blocked = "等样品"
    let file = Library.root.appendingPathComponent("隔离工作台.aproj")
    let bytes = try Library().save(plan,end:Schedule(plan).end,to:file,source:"测试",summary:"六种布局")
    let page = try host.openPlan(plan,file:file,bytes:bytes)
    let board = page.board!, view = board.kanban!
    board.today = monday
    page.window.setContentSize(NSSize(width:1200,height:710))
    board.layoutSubtreeIfNeeded()
    precondition(view.resultIDs.count==7 && view.lists.count==3)
    func center(_ r:Rect) -> Point { Point(x:r.midX,y:r.midY) }
    func drag(_ canvas:CardCanvas,_ start:Point,_ end:Point) {
        canvas.mouseDown(with:mouseEvent(.leftMouseDown,canvas,start))
        canvas.mouseDragged(with:mouseEvent(.leftMouseDragged,canvas,end))
        canvas.mouseUp(with:mouseEvent(.leftMouseUp,canvas,end))
    }
    func choose(_ mode:String)->CardCanvas {
        view.performTool(mode)
        board.layoutSubtreeIfNeeded(); view.layoutSubtreeIfNeeded()
        precondition(view.mode==mode && view.lists.isEmpty)
        return view.canvas!
    }

    // Empty owner columns are drag targets. They should not hide a result beyond the first page.
    view.query.group = "owner"
    view.search.stringValue = "#3"; view.searchChanged()
    precondition(view.columns.count>view.pageSize && view.firstColumn>0 && view.lists.flatMap(\.tasks).map(\.id)==[3])
    let preset = view.board.cardView
    view.performTool("clear")
    precondition(view.firstColumn==0)
    view.reloadView(preset)
    precondition(view.firstColumn>0 && view.lists.flatMap(\.tasks).map(\.id)==[3])
    view.query.group = "status"; view.performTool("clear")
    view.focus(1)
    view.toggleSelection(2)
    _ = choose("free")
    precondition(board.selection==[1,2] && board.selected==2 && board.anchor==1)
    view.performTool("board")
    precondition(board.selection==[1,2] && board.selected==2 && board.anchor==1)
    board.layoutSubtreeIfNeeded(); view.layoutSubtreeIfNeeded()
    view.search.stringValue = "#2"; view.searchChanged()
    precondition(board.selection==[2] && board.selected==2 && board.anchor==2)
    board.select(nil,reveal:false)
    inModal { form in
        let labels = form.subviews.compactMap { $0 as? NSTextField }.map(\.stringValue)
        precondition(labels.contains { $0.contains("允许修改 1 项") && $0.contains("#2") })
        form.cancel.performClick(nil)
    }
    page.command("aiContext")
    precondition(board.selection.isEmpty && board.selected==nil && board.anchor==nil)
    view.focus(2)
    view.performTool("clear")
    precondition(board.selection==[2])
    let list = choose("list")
    let owner = center(list.cells(list.rowRect(2)).first { $0.0=="owner" }!.1)
    list.mouseDown(with:mouseEvent(.leftMouseDown,list,owner))
    list.mouseUp(with:mouseEvent(.leftMouseUp,list,owner))
    precondition(view.quickPanel?.key=="owner" && view.quickPanel?.task?.id==3)
    precondition(view.quickPanel!.rows.prefix(2).map(\.title)==["林然","周航"])
    precondition(!page.canRefresh)
    view.closeQuick()
    precondition(page.canRefresh)
    view.key(keyEvent(page.window,120,"\u{f705}"))
    precondition(view.quickPanel?.key=="title")
    view.closeQuick()
    let heading = center(list.cells(Rect(x:0,y:0,width:list.bounds.width,height:33)).first { $0.0=="priority" }!.1)
    for expected in [2,1,1] {
        list.mouseDown(with:mouseEvent(.leftMouseDown,list,heading))
        precondition(view.resultIDs.first==expected)
    }
    precondition(view.query.sort.isEmpty)
    view.query.filters = ["open"]
    view.query.rules = [.init(key:"priority",op:"gt",value:"中")]
    view.query.sort = [.init(key:"priority")]
    view.reload()
    precondition(view.resultIDs==[2] && !page.dirty)
    view.layoutSubtreeIfNeeded()
    precondition(view.chips.first?.title=="优先级 高于 中")
    view.chips[0].pressed()
    let editRule = view.activePopover!.contentViewController as! CardCondition
    precondition(editRule.value.stringValue=="中")
    editRule.value.stringValue = "低"
    editRule.apply()
    precondition(view.resultIDs==[2,1])
    let copied = NSPasteboard.withUniqueName()
    board.cellPasteboard = copied
    board.selectAll(nil)
    precondition(board.selection==[1,2] && board.selected==2 && board.anchor==2)
    board.copy(nil)
    precondition(copied.string(forType:.string)==[plan.tasks[1].title,plan.tasks[0].title].joined(separator:"\n"))
    copied.releaseGlobally()
    board.select(nil,reveal:false)
    view.layoutSubtreeIfNeeded()
    view.chips[1].pressed()
    precondition(view.query.rules.isEmpty && view.resultIDs.count==5)
    view.rulePicker(view.tools["filters"]!)
    let rule = view.activePopover!.contentViewController as! CardCondition
    rule.first.selectItem(at:rule.fields.firstIndex(of:"priority")!)
    rule.changed(rule.first)
    rule.op.selectItem(at:rule.operations.firstIndex { $0.0=="gt" }!)
    rule.value.stringValue = "中"
    rule.apply()
    precondition(view.resultIDs==[2])
    view.savePreset(false,view.tools["views"]!)
    let local = view.activePopover!.contentViewController as! CardCondition
    local.value.stringValue = "我的重点"
    local.apply()
    precondition(board.personalViews.first?.name=="我的重点" && page.plan==plan && page.past.isEmpty)
    view.savePreset(true,view.tools["views"]!)
    let sharing = view.activePopover!.contentViewController as! CardCondition
    sharing.value.stringValue = "每周同步"
    sharing.apply()
    precondition(page.plan.cardWorkspace?.views.map(\.name)==["每周同步"])
    view.performTool("clear")
    precondition(view.resultIDs.count==7 && !view.query.sort.isEmpty)
    view.query.sort = []
    view.week = monday
    let dates = choose("calendar")
    precondition(dates.calendar.count==15 && dates.calendar[14].ids.count==7)
    let before = page.schedule.dates
    let start = dates.calendarItems.first { $0.id==3 }!.rect
    drag(dates,center(start),center(dates.calendar[4].rect))
    precondition(view.task(3)?.due==monday+4 && dates.calendar[4].ids==[3] && page.schedule.dates==before)
    page.undo(false)
    precondition(view.task(3)?.due==nil && dates.calendar[4].ids.isEmpty)
    page.undo(true)
    precondition(view.task(3)?.due==monday+4 && dates.calendar[4].ids==[3])
    drag(dates,center(dates.calendarItems.first { $0.id==3 }!.rect),center(dates.calendar[14].rect))
    precondition(view.task(3)?.due==nil && dates.calendar[4].ids.isEmpty && page.schedule.dates==before)

    let free = choose("free")
    let first = free.locations[1]!
    drag(free,center(first),Point(x:first.midX+17,y:first.midY+21))
    let expected = CardWorkspace.Position(x:Int(first.minX)+17,y:Int(first.minY)+21)
    precondition(page.plan.cardWorkspace?.positions["1"]==expected)
    precondition(page.plan.tasks==plan.tasks)
    page.undo(false)
    precondition(free.locations[1]==first)
    let pick = Point(x:first.minX+4,y:first.midY)
    free.mouseDown(with:mouseEvent(.leftMouseDown,free,pick))
    free.mouseUp(with:mouseEvent(.leftMouseUp,free,pick))
    view.toggleSelection(2); view.toggleSelection(4)
    free.stackSelection()
    let anchor = free.groups.keys.first!
    precondition(free.groups[anchor]?.count==3 && free.tileIDs.count==5)
    let stackStart = Point(x:free.locations[anchor]!.midX,y:free.locations[anchor]!.minY+20)
    let members = free.groups[anchor]!
    let history = page.past.count
    drag(free,stackStart,Point(x:stackStart.x,y:stackStart.y-62))
    precondition(free.itemID(anchor)==members[1] && page.past.count==history)
    view.key(keyEvent(page.window,123,"\u{f702}"))
    precondition(free.itemID(anchor)==members[0])
    free.turn("risk",anchor)
    precondition(free.itemID(anchor)==4 && page.past.count==history)
    free.turn("expand",anchor)
    precondition(free.tileIDs.count==7)
    free.turn("collapse",anchor)
    precondition(free.tileIDs.count==5)
    view.search.stringValue = "#2"; view.searchChanged()
    precondition(free.tileIDs==[2] && free.groups[2]==[2] && free.partial(2))
    view.performTool("clear")
    precondition(free.groups[anchor]==members && page.plan.tasks==plan.tasks)
    let blank = Point(x:850,y:370)
    precondition(free.target(blank)==nil)
    free.mouseDown(with:mouseEvent(.leftMouseDown,free,blank,clicks:2))
    let input = view.quickPanel!.input
    input.stringValue = "空白处新增"
    view.quickPanel!.confirm()
    precondition(page.plan.tasks.count==8 && page.plan.cardWorkspace?.positions["8"] == .init(x:850,y:370))
    page.undo(false)
    precondition(page.plan.tasks==plan.tasks && page.plan.cardWorkspace?.positions["8"]==nil)
    free.editNote(nil)
    let note = view.activePopover!.contentViewController as! CardCondition
    note.text.string = "周五试样"
    note.apply()
    precondition(page.plan.cardWorkspace?.notes.first?.text=="周五试样" && page.plan.tasks==plan.tasks)
    let saved = try readPlan(Data(contentsOf:file))
    precondition(saved==page.plan)
    page.window.performClose(nil)

    let reopen = host.openProjectWindow(file)
    let next = reopen.board!
    precondition(next.personalViews.map(\.name)==["我的重点"] && reopen.plan.cardWorkspace?.views.map(\.name)==["每周同步"])
    next.kanban!.reloadView(next.personalViews[0])
    precondition(next.kanban!.mode=="list" && next.kanban!.resultIDs==[2])
    do {
        let scope = try ProposalScope(ids:[1,2],columns:["start","owner"],allowInsert:false,outline:reopen.schedule.outline)
        let changes = #"{"groups":[{"operations":[{"op":"update","id":1,"start":"auto"}]},{"operations":[{"op":"update","id":2,"owner":"甲"}]}]}"#
        let proposal = try Proposal(data:Data(changes.utf8),plan:saved,scope:scope)
        try next.showReview(proposal)
        let preview = next.review!
        let first = CellKey(id:1,column:.start)
        precondition(preview.cells[first]?.original=="待排" && preview.cells[first]?.latest=="自动")
        precondition(preview.cells[first]?.direct==true && preview.cells[.init(id:2,column:.owner)]?.direct==true)
        try preview.setGroups([0])
        precondition(preview.cells[first]?.direct==true && !preview.cells.keys.contains { $0.id == 2 })
        next.finishReview(adopt:false)
        let untouched = try readPlan(Data(contentsOf:file))
        precondition(reopen.plan==saved && untouched==saved)
        try next.showReview(proposal)
        next.finishReview(adopt:true)
        let accepted = try readPlan(Data(contentsOf:file))
        precondition(accepted.tasks[0].unscheduled==nil && accepted.tasks[1].owner=="甲")
        reopen.undo(false)
        precondition(reopen.plan==saved && next.kanban!.resultIDs==[2])
    }
    let scope = try ProposalScope(ids:[2],columns:["priority","blocked","due"],allowInsert:false,outline:reopen.schedule.outline)
    let proposal = try Proposal(data:Data(#"[{"op":"update","id":2,"priority":"低","due":"2026-12-25","blocked":"等待验证"}]"#.utf8),plan:saved,scope:scope)
    try next.showReview(proposal)
    precondition(next.kanban==nil && next.review!.cells.count==3)
    precondition(ProposalReview.cardColumns.allSatisfy { next.columns.contains($0) && next.review!.cells[.init(id:2,column:$0)]?.direct==true })
    let _ = renderedImage(next.bounds.size) { next.draw(next.bounds) }
    next.finishReview(adopt:false)
    precondition(next.kanban?.mode=="list" && reopen.plan==saved)
    try next.showReview(proposal)
    next.finishReview(adopt:true)
    precondition(next.kanban?.mode=="list" && next.kanban!.resultIDs.isEmpty && next.kanban!.highlighted==[2])
    precondition(reopen.plan.tasks[1].blocked=="等待验证" && reopen.plan.tasks[1].priority=="低" && reopen.plan.tasks[1].due?.description=="2026-12-25")
    reopen.undo(false)
    precondition(reopen.plan==saved && next.kanban!.resultIDs==[2])
    reopen.command("table"); precondition(!next.gantt && next.kanban==nil && Set(next.indices.keys)==[2])
    reopen.command("chart"); precondition(next.gantt && next.kanban==nil && Set(next.indices.keys)==[2])
    reopen.command("cardFree")
    precondition(next.kanban?.resultIDs==[2] && next.lens==nil)
    next.kanban!.performTool("clear")
    precondition(next.kanban?.canvas?.groups[anchor]==members)
    reopen.command("kanban")
    let boardView = next.kanban!
    boardView.createColumn(boardView.tools["group"]!)
    let field = boardView.activePopover!.contentViewController as! CardCondition
    field.value.stringValue = "样件状态"
    field.options.stringValue = "未测试、试用中、已确认"
    field.apply()
    let column = reopen.plan.fields!.columns.last!
    precondition(boardView.query.group==column.id && boardView.columns.map(\.title)==["未测试","试用中","已确认","未填写"])
    let assign = try reopen.plan.cardMove(boardView.task(3),group:column.id,from:"",to:column.options[1].id)
    precondition(boardView.commit(boardView.task(3),to:.todo,fields:assign))
    precondition(boardView.columns[1].ids==[3] && boardView.task(3)?.progress==0)
    reopen.undo(false); reopen.undo(false)
    precondition(reopen.plan.fields==saved.fields && boardView.query.group=="status")
    boardView.focus(1); boardView.toggleSelection(2)
    boardView.search.stringValue = "#2"; boardView.searchChanged()
    boardView.key(keyEvent(reopen.window,51,"\u{7f}"))
    precondition(reopen.plan.tasks.map(\.id)==[1,3,4,5,6,7])
    reopen.undo(false)
    precondition(reopen.plan.tasks==saved.tasks)
    boardView.performTool("clear")
    boardView.focus(2)
    boardView.layoutSubtreeIfNeeded()
    let todo = boardView.lists[0]
    let ownerBox = todo.face(1).areas.first { $0.key=="owner" }!.rect
    boardView.quickEdit(todo.tasks[1],field:"owner",from:todo,rect:ownerBox)
    var external = reopen.plan
    external.tasks[2].owner = "林然"
    try Library().save(external,end:Schedule(external).end,to:file,expected:reopen.original,source:"AI · update",summary:"分工")
    reopen.refreshExternal()
    precondition(boardView.quickPanel != nil && boardView.task(3)?.owner=="")
    boardView.closeQuick()
    reopen.refreshExternal()
    precondition(boardView.task(3)?.owner=="林然" && boardView.highlighted==[3])
    precondition(next.selected==2 && next.kanban===boardView && next.replayNotice?.actor=="AI")
    boardView.pulse?.fire()
    precondition(boardView.highlighted.isEmpty && next.displayedMarks[3] == .edit)
    let edits = reopen.past.count, snapshot = reopen.plan
    for mode in ["list","table","free","chart","timeline","calendar","board"] {
        next.switchView(mode)
        precondition(next.currentView==mode && next.displayedMarks[3] == .edit)
    }
    next.openPair(ViewPair(first:.board,second:.table))
    let paired = next.kanban!.pair!.members.compactMap(\.grid).first!
    precondition(paired.displayedMarks[3] == .edit)
    next.toggleReplayMarks()
    precondition(paired.displayedMarks.isEmpty && next.displayedMarks.isEmpty)
    next.toggleReplayMarks()
    precondition(paired.displayedMarks[3] == .edit && reopen.past.count==edits && reopen.plan==snapshot)
    let confirmed = try Data(contentsOf:file)
    reopen.window.performClose(nil)
    let marked = host.openProjectWindow(file)
    precondition(marked !== reopen && marked.board.displayedMarks[3] == .edit)
    marked.board.notification = ""
    let markedBoard = marked.board!.kanban!
    marked.board.layoutSubtreeIfNeeded()
    _ = renderedImage(markedBoard.bounds.size) { markedBoard.draw(markedBoard.bounds) }
    markedBoard.mouseDown(with:mouseEvent(.leftMouseDown,markedBoard,center(marked.board.replayLegend.toggle)))
    precondition(marked.board.displayedMarks.isEmpty && marked.board.replayLegend.hidden)
    marked.window.performClose(nil)
    let quiet = host.openProjectWindow(file)
    precondition(quiet.board.replayLegend.hidden && quiet.board.displayedMarks.isEmpty)
    quiet.board.toggleReplayMarks()
    precondition(quiet.board.displayedMarks[3] == .edit)
    quiet.window.performClose(nil)
    let untouched = try Data(contentsOf:file)
    precondition(untouched==confirmed)
    external.tasks[0].note = "关闭后由其他人修改"
    try Library().save(external,end:Schedule(external).end,to:file,expected:confirmed,source:"手动",summary:"其他版本")
    let newer = host.openProjectWindow(file)
    precondition(newer.board.replayLegend.marks.isEmpty)
    newer.window.performClose(nil)
    print("回放标记 · 动画结束、切换七个视图、组合、隐藏、同版重开、另一版不串色通过")

    let waterfall = Plan.sample(at:monday)
    let project = try host.openPlan(waterfall,sample:true)
    let originalDates = project.schedule.dates
    precondition(project.board.kanban==nil && !project.plan.agile)
    project.command("cardCalendar")
    let calendar = project.board.kanban!
    let t = waterfall.tasks[0]
    precondition(calendar.commit(t,to:t.kanbanLane,fields:["due":"2026-12-31","priority":"高"]))
    precondition(project.schedule.dates==originalDates && !project.plan.agile)
    project.undo(false)
    precondition(project.plan==waterfall)
    calendar.query.filters = ["open"]
    calendar.query.rules = [.init(key:"priority",op:"blank")]
    calendar.query.sort = [.init(key:"owner"),.init(key:"due")]
    calendar.reload()
    for width in [410,430,431,500,619,620,730,775,776,830,959,990,1080,1199,1440] {
        project.window.setContentSize(NSSize(width:width,height:550))
        for mode in ["calendar","list","free","board"] {
            calendar.changeMode(mode)
            project.board.layoutSubtreeIfNeeded(); calendar.layoutSubtreeIfNeeded()
            let items = (Array(calendar.tools.values)+calendar.chips).filter { !$0.isHidden }
            for (i,button) in items.enumerated() {
                precondition(calendar.bounds.contains(button.frame),"\(mode) \(width) \(button.title) outside")
                precondition(!button.frame.intersects(calendar.search.frame))
                for other in items.dropFirst(i+1) {
                    precondition(!button.frame.intersects(other.frame),"\(mode) \(width) \(button.title) \(button.frame) vs \(other.title) \(other.frame)")
                }
            }
        }
    }
    project.window.performClose(nil)
    print("✓ 卡片工作台 · 六种布局、筛选与视图、日历、叠放、位置和便签、AI 卡片预览及整组撤销")
}
