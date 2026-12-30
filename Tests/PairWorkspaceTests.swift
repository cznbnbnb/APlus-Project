import Cocoa

// Exercise the real toolbar, small editor and the two live native surfaces.
// The only plan and preferences touched by this test are in the test sandbox.
func testViewPairs(_ host:Planner) throws {
    let day = try Day("2026-12-14")
    var plan = Plan.blank(.waterfall,name:"对照安排",start:day)
    for id in 1...18 {
        var task = Task(id:id,title:"卡片\(id)",duration:1)
        if id==2 { task.links = try Link.parse("1") }
        task.due = day + id
        plan.tasks.append(task)
    }
    plan.nextId = 19
    plan.enableFlexibleDates()
    let file = Library.root.appendingPathComponent("对照安排.aproj")
    let bytes = try Library().save(plan,end:Schedule(plan).end,to:file,source:"测试",summary:"组合视图")
    let page = try host.openPlan(plan,file:file,bytes:bytes)
    precondition(page.window.alphaValue==0 && page.window.ignoresMouseEvents)
    page.window.contentMinSize = NSSize(width:410,height:320)
    let b = page.board!
    b.today = day; b.cardWeek = day
    func paint(_ width:Int = 1260,_ height:Int = 720) {
        page.window.setContentSize(NSSize(width:width,height:height))
        b.layoutSubtreeIfNeeded()
        _ = renderedImage(NSSize(width:1,height:1)) { b.draw(b.bounds) }
        if let pair = b.kanban?.pair {
            for pane in pair.members {
                if let grid = pane.grid {
                    _ = renderedImage(NSSize(width:1,height:1)) { grid.draw(grid.bounds) }
                }
                if let cards = pane.cards {
                    _ = renderedImage(NSSize(width:1,height:1)) { cards.draw(cards.bounds) }
                }
            }
        }
    }
    func unchanged() throws {
        let disk = try Data(contentsOf:file)
        precondition(disk==bytes && page.past.isEmpty && !page.dirty && page.plan==plan)
    }
    paint()
    precondition(b.currentView=="chart" && b.gantt && b.split>0)
    precondition(b.controls.contains { $0.0=="chart" && $0.2.contains("瀑布") })
    let anchor = b.pairAnchor
    page.command("combine"); paint()
    precondition(b.shelf.drawer!.entries.contains { $0.item.key=="chart" && $0.style == .selected })
    b.shelf.close()
    page.command("timelineOnly"); paint()
    precondition(b.currentView=="timeline" && b.gantt && b.split==0 && !b.onDivider(Point(x:1,y:b.body)))
    precondition(b.pairAnchor==anchor && b.chartWidth>b.bounds.width-30)
    page.command("chart"); paint()
    precondition(b.split>0 && b.currentView=="chart")
    b.switchView("board"); paint()
    b.editPair()
    let picker = b.comboPicker!.contentViewController as! PairPicker
    precondition(picker.choice.first == .board && picker.choice.second == .calendar)
    picker.second.selectItem(withTitle:"看板"); picker.update(picker.second)
    precondition(picker.choice.first == .calendar && picker.choice.second == .board)
    picker.update(picker.swapButton)
    picker.second.selectItem(withTitle:"表格"); picker.update(picker.second)
    picker.name.stringValue = "瀑布"; picker.save()
    precondition(b.savedPairs.isEmpty && picker.hint.stringValue.contains("同名"))
    picker.name.stringValue = "分工对照"; picker.save(); paint()
    let view = b.kanban!, pair = view.pair!
    precondition(pair.choice.title=="分工对照" && b.currentView=="pair" && b.otherView=="board")
    precondition(b.pairAnchor==anchor && view.tools["combine"]!.style == .selected)
    let card = pair.members[0].cards!, table = pair.members[1].grid!
    precondition(card.lists.count>0 && table.indices.count==plan.tasks.count)
    card.focus(2)
    precondition(table.selected==2 && b.selection==[2])
    table.select(3)
    precondition(b.chosen?.id==3 && card.selectedCard?.id==3)
    view.search.stringValue = "#7"; view.searchChanged(); paint()
    precondition(card.resultIDs==[7] && Array(table.indices.keys)==[7] && b.selection.isEmpty)
    view.search.stringValue = "空结果"; view.searchChanged(); paint()
    precondition(card.resultIDs.isEmpty && table.indices.isEmpty)
    view.performTool("clear"); paint()
    precondition(card.resultIDs.count==18 && table.indices.count==18)
    b.selectAll(nil)
    precondition(table.selection.count==18 && table.selection==b.selection)
    table.select(2)
    table.selectAll(nil)
    precondition(card.selectedIDs.count==18 && table.selection==b.selection)
    table.select(3)
    pair.resize(0.38); paint()
    precondition(abs(pair.divider.minX/pair.extent-0.38)<0.01)
    pair.swapSides(); paint()
    precondition(pair.members[0].grid===table && pair.choice.first == .table && abs(pair.choice.ratio-0.62)<0.01)
    pair.rotate(); paint()
    precondition(pair.vertical && pair.members[0].frame.maxY<pair.members[1].frame.minY)
    let handle = Point(x:pair.divider.midX,y:pair.divider.midY)
    pair.mouseDown(with:mouseEvent(.leftMouseDown,pair,handle))
    pair.mouseDragged(with:mouseEvent(.leftMouseDragged,pair,Point(x:30,y:206)))
    pair.mouseUp(with:mouseEvent(.leftMouseUp,pair,Point(x:30,y:206)))
    paint()
    precondition(pair.choice.ratio<0.5 && b.savedPairs==[pair.choice])
    pair.mouseDown(with:mouseEvent(.leftMouseDown,pair,Point(x:pair.divider.midX,y:pair.divider.midY),clicks:2))
    precondition(pair.choice.ratio==0.5 && b.savedPairs==[pair.choice])
    let saved = pair.choice
    pair.members[0].expand.pressed(); paint()
    precondition(b.currentView=="table" && b.otherView=="pair" && b.controls.contains { $0.0=="workspaceToggle" && $0.2.hasPrefix("回到组合") })
    page.command("workspaceToggle"); paint()
    precondition(b.kanban?.pair?.choice==saved && b.otherView=="table")
    b.kanban!.pair!.members[1].expand.pressed(); paint()
    precondition(b.currentView=="board" && b.otherView=="pair")
    page.command("workspaceToggle"); paint()
    precondition(b.kanban?.pair?.choice==saved && b.otherView=="board")
    try unchanged()

    var count = 0
    for first in ViewPair.Part.allCases {
        for second in ViewPair.Part.allCases where first != second {
            for stacked in [false,true] {
                let choice = ViewPair(first:first,second:second,stacked:stacked)
                b.openPair(choice); paint()
                let active = b.kanban!.pair!
                precondition(active.members.map(\.part)==[first,second] && active.vertical==stacked)
                precondition(b.pairAnchor==anchor)
                for size in [(410,520),(1280,740)] {
                    paint(size.0,size.1)
                    let a = active.members[0].frame, c = active.members[1].frame
                    precondition(!a.intersects(c) && active.bounds.contains(a) && active.bounds.contains(c))
                    precondition(active.divider.width==10 || active.divider.height==10)
                    for pane in active.members {
                        if let grid = pane.grid {
                            precondition(grid.gantt==(pane.part == .timeline) && grid.indices.count==18)
                            precondition(grid.pairParent===active && grid.top==0)
                            grid.select(5)
                        } else {
                            let k = pane.cards!
                            precondition(k.resultIDs.count==18 && k.mode==pane.part.rawValue)
                            precondition(k.mode=="board" ? !k.lists.isEmpty:k.canvas != nil)
                            k.focus(5)
                        }
                        precondition(b.selected==5)
                    }
                }
                count += 1
            }
        }
    }
    precondition(count==60)
    try unchanged()

    b.switchView("chart"); paint()
    b.editPair()
    let template = b.comboPicker!.contentViewController as! PairPicker
    precondition(template.choice.first == .table && template.choice.second == .timeline)
    template.update(template.swapButton); template.close()
    b.openPair(template.choice); paint(1130,510)
    let linked = b.kanban!.pair!
    let timeline = linked.members[0].grid!, sheet = linked.members[1].grid!
    precondition(timeline.timelineOnly && !sheet.gantt && timeline.top==0 && sheet.body==timeline.body)
    timeline.scrollY = 110; timeline.clamp()
    precondition(sheet.scrollY==timeline.scrollY && sheet.scrollY>0)
    sheet.scrollY = 40; sheet.clamp()
    precondition(sheet.scrollY==timeline.scrollY && sheet.scrollY==40)
    func click(_ key:String,in target:Board) {
        let rect = target.controls.first { $0.0==key }!.1
        let p = Point(x:rect.midX,y:rect.midY)
        target.mouseDown(with:mouseEvent(.leftMouseDown,target,p))
        target.mouseUp(with:mouseEvent(.leftMouseUp,target,p))
    }
    click("zoomIn",in:timeline); paint(1130,510)
    precondition(timeline.zoom != nil && b.kanban?.pair===linked && b.zoom==nil)
    click("fit",in:timeline); paint(1130,510)
    precondition(timeline.zoom==nil && b.kanban?.pair===linked)
    page.command("zoomIn"); paint(1130,510)
    precondition(timeline.zoom != nil && b.kanban?.pair===linked && b.zoom==nil)
    page.command("fit"); paint(1130,510)
    precondition(timeline.zoom==nil && b.kanban?.pair===linked)
    timeline.select(9); sheet.scrollY=36;sheet.clamp()
    linked.members[0].expand.pressed(); paint(1130,510)
    precondition(b.timelineOnly && b.otherView=="pair" && b.selected==9)
    page.command("workspaceToggle"); paint(1130,510)
    let restored = b.kanban!.pair!
    precondition(restored.choice==linked.choice && restored.members.allSatisfy{$0.grid!.selected==9})
    precondition(restored.members.allSatisfy{$0.grid!.scrollY==36})
    try unchanged()

    b.openPair(ViewPair(first:.list,second:.table)); paint()
    let dual = b.kanban!, compact = dual.pair!.members[0].cards!, canvas = compact.canvas!
    dual.search.stringValue = "#11"; dual.searchChanged(); paint()
    let sortHeader = Point(x:106,y:14)
    canvas.mouseDown(with:mouseEvent(.leftMouseDown,canvas,sortHeader))
    canvas.mouseUp(with:mouseEvent(.leftMouseUp,canvas,sortHeader)); paint()
    precondition(!dual.query.sort.isEmpty && dual.query.text=="#11" && compact.resultIDs==[11])
    precondition(dual.pair!.members[1].grid!.indices.keys.sorted()==[11])
    dual.search.stringValue = ""; dual.query.sort = [];dual.searchChanged()
    b.switchView("timeline"); paint()
    b.select(1,.title); b.beginEdit()
    let titleEditor = b.editor!
    precondition(titleEditor.frame.width>=80 && b.bounds.contains(titleEditor.frame))
    precondition(b.finishEdit(cancel:true))
    page.command("add");paint()
    precondition(b.editor != nil && b.bounds.contains(b.editor!.frame) && b.draftBase != nil)
    precondition(b.finishEdit(cancel:true))
    try unchanged()
    b.switchView("board");paint()

    b.openPair(saved); paint()
    let live = b.kanban!.pair!, grid = live.members[0].grid!, lanes = live.members[1].cards!
    lanes.focus(1)
    b.keyDown(with:keyEvent(page.window,125,""))
    precondition(b.selected==2 && grid.selected==2)
    b.keyDown(with:keyEvent(page.window,120,""))
    precondition(b.kanban?.quickPanel?.input.stringValue=="卡片2")
    b.keyDown(with:keyEvent(page.window,53,""))
    var openedExisting = false
    inModal { form in
        openedExisting = form.panel.title=="卡片详情 · #2"
        form.cancel.performClick(nil)
    }
    b.keyDown(with:keyEvent(page.window,36,"\r"))
    precondition(openedExisting && b.kanban?.quickPanel==nil)
    lanes.focus(1)
    let list = lanes.lists[0], title = list.face(0).areas.first { $0.key=="title" }!.rect
    let tap = Point(x:title.midX,y:title.midY)
    list.mouseDown(with:mouseEvent(.leftMouseDown,list,tap))
    list.mouseUp(with:mouseEvent(.leftMouseUp,list,tap))
    let field = b.kanban!.quickPanel!
    field.input.stringValue = "同步标题"
    field.controlTextDidChange(Notification(name:NSControl.textDidChangeNotification))
    field.confirm(); paint()
    precondition(grid.chosen?.title=="同步标题" && list.tasks.first?.title=="同步标题")
    page.undo(false); paint()
    precondition(grid.plan.tasks[0].title=="卡片1" && lanes.task(1)?.title=="卡片1")
    grid.select(3,.title)
    grid.beginEdit("表格里的修改")
    precondition(grid.editor != nil)
    precondition(grid.finishEdit()); paint()
    precondition(lanes.task(3)?.title=="表格里的修改" && grid.chosen?.id==3)
    page.undo(false); paint()
    precondition(page.plan==plan && lanes.task(3)?.title=="卡片3")
    precondition(!lanes.commit(lanes.task(2),to:.done) && page.plan==plan)
    let scope = try ProposalScope(ids:[2],columns:["owner"],allowInsert:false,outline:page.schedule.outline)
    let proposal = try Proposal(data:Data(#"[{"op":"update","id":2,"owner":"林"}]"#.utf8),plan:page.plan,scope:scope)
    try b.showReview(proposal); paint()
    precondition(b.kanban==nil && b.review != nil)
    b.finishReview(adopt:false); paint()
    precondition(b.kanban?.pair?.choice==saved)
    page.beginTrial(); paint()
    precondition(page.trial != nil && b.kanban==nil)
    precondition(page.endTrial(adopt:false)); paint()
    precondition(b.kanban?.pair?.choice==saved)
    var menu:NSMenu?
    b.kanban!.inspectMenu = { menu = $0 }
    b.kanban!.tools["combine"]!.pressed(); paint()
    let entry = b.shelf.drawer!.entries.first { $0.item.key==saved.shortcut }!
    entry.rightMouseDown(with:mouseEvent(.rightMouseDown,entry,Point(x:17,y:10)))
    let remove = menu!.items.first { $0.title=="移除组合" }!.submenu!.items[0] as! Choice
    remove.run(); paint()
    precondition(b.savedPairs.isEmpty && b.otherView != "pair" && page.plan==plan)

    b.openPair(ViewPair(first:.table,second:.free)); paint()
    let stacked = b.kanban!.pair!, free = stacked.members[1].cards!.canvas!, left = stacked.members[0].grid!
    left.select(1)
    precondition(free.applyLayout(.stack,ids:[1,2,3],summary:"叠放 3 张")); paint()
    precondition(free.itemID(1)==1)
    left.select(2); paint()
    precondition(free.itemID(1)==2 && b.kanban!.selectedIDs==[2] && b.chosen?.id==2)
    left.select(3,reveal:false,toggle:true); paint(1180,640)
    precondition(b.selection==[2,3] && left.selection==[2,3] && free.itemID(1)==3)
    page.undo(false); paint()
    precondition(page.plan==plan && free.groups.isEmpty && b.kanban?.pair===stacked)
    page.window.performClose(nil)
    try testPairedPhase(host,day:day)
    print("✓ 组合视图 · 60 种排列、瀑布和纯甘特、调整比例与交换、放大返回、筛选、双向编辑和撤销、前置约束、AI 预览与试排")
}

private func testPairedPhase(_ host:Planner,day:Day) throws {
    let plan = Plan(version:4,name:"组合阶段",start:day,calendar:WorkCalendar(preset:"none"),nextId:5,tasks:[
        Task(id:1,title:"试装",owner:"原负责人",note:"解散后保留"),
        Task(id:2,title:"装配首件",duration:2),
        Task(id:3,title:"检查",duration:2,links:try Link.parse("2FS")),
        Task(id:4,title:"交付",start:day+8)
    ])
    let file = Library.root.appendingPathComponent("组合阶段.aproj")
    let bytes = try Library().save(plan,end:Schedule(plan).end,to:file,source:"测试",summary:"组合阶段")
    let page = try host.openPlan(plan,file:file,bytes:bytes)
    precondition(page.window.alphaValue==0 && page.window.ignoresMouseEvents)
    page.window.setContentSize(NSSize(width:1280,height:720))
    let b = page.board!, choice = ViewPair(first:.timeline,second:.table)
    b.today = day
    b.openPair(choice)
    b.layoutSubtreeIfNeeded()
    let pair = b.kanban!.pair!
    let timeline = pair.members[0].grid!, table = pair.members[1].grid!
    precondition(!pair.vertical && timeline.timelineOnly && !table.gantt)

    table.select(2,.id); table.select(3,.id,extend:true)
    let grip = Point(x:9,y:table.y(table.indices[2]!)+table.rowH/2)
    let indent = Point(x:grip.x+28,y:grip.y)
    table.mouseDown(with:mouseEvent(.leftMouseDown,table,grip))
    table.mouseDragged(with:mouseEvent(.leftMouseDragged,table,indent))
    precondition(table.reorder?.target?.parentId==1 && page.past.isEmpty)
    table.mouseUp(with:mouseEvent(.leftMouseUp,table,indent))
    b.layoutSubtreeIfNeeded()
    var grouped = plan
    grouped.tasks[1].parentId = 1; grouped.tasks[2].parentId = 1
    precondition(page.plan==grouped && page.past.count==1)
    let saved = try Data(contentsOf:file)
    let original = Span(start:day,end:day+3)
    let row = timeline.indices[1]!
    precondition(timeline.phaseAt(row)?.span==original && table.childSummaries[1]?.span==original)
    let track = timeline.phaseRect(original,row)
    let pt = Point(x:track.midX,y:track.midY)
    let later = Point(x:pt.x+timeline.unit,y:pt.y)
    timeline.mouseDown(with:mouseEvent(.leftMouseDown,timeline,pt))
    timeline.mouseDragged(with:mouseEvent(.leftMouseDragged,timeline,later))
    guard case .phase = timeline.drag else { preconditionFailure("时间轴未抓住阶段条") }
    for pane in [timeline,table] {
        _ = renderedImage(NSSize(width:1,height:1)) { pane.draw(pane.bounds) }
        precondition(pane.childSummaries[1]?.span==Span(start:day+1,end:day+4))
        precondition(pane.displayedSchedule.dates[2]==Span(start:day+1,end:day+2))
        precondition(pane.displayedSchedule.dates[3]==Span(start:day+3,end:day+4))
        precondition(pane.projected.keys.sorted()==[2,3])
    }
    precondition(table.cellText(plan.tasks[0],.start)==(day+1).description)
    precondition(table.cellText(plan.tasks[0],.end)==(day+4).description)
    precondition(page.plan==grouped && page.past.count==1)
    timeline.keyDown(with:keyEvent(page.window,53,""))
    precondition(timeline.drag==nil && timeline.traceDay==nil)
    for pane in [timeline,table] {
        precondition(pane.projectedSchedule==nil && pane.projected.isEmpty && pane.childSummaries[1]?.span==original)
    }
    timeline.mouseUp(with:mouseEvent(.leftMouseUp,timeline,later))
    let afterCancel = try Data(contentsOf:file)
    precondition(afterCancel==saved && page.plan==grouped && page.past.count==1)

    let menu = page.actionMenu("phase",point:pt,in:timeline)
    (menu.item(withTitle:"解散阶段") as! Choice).run()
    precondition(page.plan==plan && page.past.count==2)
    precondition(timeline.phaseAt(row)==nil && table.childSummaries[1]==nil)
    page.command("undo")
    b.layoutSubtreeIfNeeded()
    let restored = b.kanban!.pair!
    precondition(restored.choice==choice && page.plan==grouped && page.past.count==1)
    precondition(restored.members.allSatisfy { $0.grid?.childSummaries[1]?.span==original })
    let view = b.kanban!
    view.search.stringValue = "#3"; view.searchChanged()
    let left = restored.members[0].grid!, right = restored.members[1].grid!
    for pane in [left,right] {
        precondition(pane.indices.keys.sorted()==[1,3] && pane.filterHits==[3])
        precondition(pane.childSummaries[1]?.span==original)
    }
    right.selectAll(nil)
    precondition(b.selection==[3] && left.selection==[3] && right.selection==[3])
    left.step(row:-1,col:0)
    precondition(left.selected==3)
    view.performTool("clear")
    precondition(left.indices.count==4 && right.indices.count==4 && page.past.count==1)
    let disk = try readPlan(Data(contentsOf:file))
    precondition(disk==grouped)
    page.window.performClose(nil)
    print("✓ 时间轴与表格 · 多选移入阶段、同步日期预览、Esc 取消、阶段菜单解散与撤销")
}
