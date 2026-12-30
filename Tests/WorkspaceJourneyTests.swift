import Cocoa

// Follow the same user across the project header, the six view buttons,
// the system Edit menu and a real (private) clipboard. Re-read the file
// independently after both rejected and successful actions.
func testWorkspaceJourneys(_ host:Planner) throws {
    let day = try Day("2026-12-14")
    let pb = NSPasteboard.withUniqueName()
    defer { pb.releaseGlobally() }
    func open(_ kind:ProjectKind,_ name:String,_ count:Int) throws -> Planner {
        var plan = Plan.blank(kind,name:name,start:day)
        plan.nextId = count+1
        for id in 1...count {
            var task = Task(id:id,title:"任务\(id)",duration:id == 1 ? 4:1)
            if id == 2 { task.links = try Link.parse("1") }
            if id == 1 { task.due = day+4 }
            if id == 2 { task.due = day }
            if kind == .agile { task.unscheduled = true }
            plan.tasks.append(task)
        }
        plan.enableFlexibleDates()
        let file = Library.root.appendingPathComponent(name+".aproj")
        let data = try Library().save(plan,end:Schedule(plan).end,to:file,source:"测试",summary:name)
        let page = try host.openPlan(plan,file:file,bytes:data)
        precondition(page.window.alphaValue==0 && page.window.ignoresMouseEvents)
        page.window.contentMinSize = NSSize(width:410,height:320)
        page.window.setContentSize(NSSize(width:1190,height:680))
        page.board.cellPasteboard = pb
        page.board.today = day
        page.board.cardWeek = day
        return page
    }
    func disk(_ p:Planner) throws -> Plan { try readPlan(Data(contentsOf:p.url!)) }
    func center(_ r:Rect) -> Point { Point(x:r.midX,y:r.midY) }
    func paint(_ b:Board) {
        b.layoutSubtreeIfNeeded()
        b.kanban?.layoutSubtreeIfNeeded()
        _ = renderedImage(NSSize(width:1,height:1)) { b.draw(b.bounds) }
    }
    func switchTo(_ key:String,_ b:Board) {
        paint(b)
        let destination = key=="workspaceToggle" ? b.otherView:key
        if let cards = b.kanban,key != "workspaceToggle" {
            let button = cards.tools[key]!
            precondition(!button.isHidden && button.isEnabled && button.window === b.window)
            button.pressed()
        } else {
            let command = Board.workModes.first { $0.key==key }?.command ?? key
            guard let control = b.controls.first(where:{ $0.0==command }) else { preconditionFailure("\(b.currentView) 缺少 \(command)") }
            let p = center(control.1)
            precondition(b.controlAt(p)?.0==command)
            b.mouseDown(with:mouseEvent(.leftMouseDown,b,p))
            if b.shelf.press != nil { b.mouseUp(with:mouseEvent(.leftMouseUp,b,p)) }
        }
        paint(b)
        precondition(b.currentView==destination,"从 \(b.currentView) 无法到达 \(destination)")
    }
    func drag(_ view:KanbanView,id:Int,to:KanbanLane,blocked:Int? = nil) {
        view.layoutSubtreeIfNeeded()
        let list = view.lists.first { $0.tasks.contains { $0.id==id } }!
        let item = list.rect(list.tasks.firstIndex { $0.id==id }!)
        let target = view.columnFrame(view.lists.firstIndex { $0.lane == to }!)
        let point = Point(x:target.midX,y:target.minY+82)
        list.mouseDown(with:mouseEvent(.leftMouseDown,list,center(item)))
        list.mouseDragged(with:mouseEvent(.leftMouseDragged,view,point))
        precondition(view.dragBlocker == blocked && view.target==to)
        list.mouseUp(with:mouseEvent(.leftMouseUp,view,point))
        precondition(view.dragBlocker==nil && view.blockedBy==blocked)
        precondition(view.showPredecessor.isHidden == (blocked==nil))
    }

    for kind in [ProjectKind.waterfall,.agile] {
        let page = try open(kind,"六种布局-\(kind.rawValue)",27)
        let board = page.board!, original = page.plan
        let bytes = try Data(contentsOf:page.url!)
        let scope = try ProposalScope(ids:[2],columns:["owner"],allowInsert:false,outline:page.schedule.outline)
        let proposal = try Proposal(data:Data(#"[{"op":"update","id":2,"owner":"林"}]"#.utf8),plan:original,scope:scope)
        paint(board)
        precondition(board.otherView == (kind == .agile ? "chart":"board"))
        precondition(board.controls.first { $0.0=="workspaceToggle" }!.2.hasPrefix(kind == .agile ? "去瀑布":"去看板"))
        board.select(1,reveal:false); board.select(2,reveal:false,toggle:true)
        let wasVisited = board.visitedSchedule
        let startView = board.currentView
        try board.showReview(proposal)
        paint(board)
        precondition(board.controls.contains { $0.0=="reviewCancel" } && !board.controls.contains { $0.0=="insertHere" })
        board.finishReview(adopt:false); paint(board)
        precondition(board.selection==[1,2] && board.currentView==startView && board.visitedSchedule==wasVisited)
        var paths = Set<String>()
        for source in Board.workModes {
            for dest in Board.workModes where source.key != dest.key {
                switchTo(source.key,board)
                switchTo(dest.key,board)
                precondition(board.selection==[1,2] && board.selected==2 && board.chosen?.title=="任务2")
                precondition(page.past.isEmpty && page.future.isEmpty && !page.dirty && page.plan==original)
                paths.insert("\(source.key)/\(dest.key)")
            }
        }
        precondition(paths.count==42)
        // Equal hit rectangles alone missed a jump between NSButtons and
        // the canvas. Compare their rendered pixels within the same window.
        let widths = [410,500,540,590,620,720,890,999,1000,1190,1200,1322,1323,1489,1490,1550]
        for width in widths {
            page.window.setContentSize(NSSize(width:width,height:600))
            var positions = [String:Rect]()
            var images = [String:Data]()
            for view in ["list","board","free","calendar","table","chart","timeline"] {
                switchTo(view,board)
                let bar = Rect(x:0,y:0,width:board.bounds.width,height:board.top)
                let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(bar.width)*2,pixelsHigh:Int(bar.height)*2,
                    bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
                bitmap.size = bar.size
                board.cacheDisplay(in:bar,to:bitmap)
                func checkPaint(_ key:String,_ r:Rect) {
                    precondition(bar.contains(r))
                    var data = Data()
                    for y in Int(r.minY*2)..<Int(r.maxY*2) {
                        data.append(bitmap.bitmapData!+y*bitmap.bytesPerRow+Int(r.minX)*8,count:Int(r.width)*8)
                    }
                    if let old = images[key] { precondition(old==data,"\(width) \(view) changed \(key)") }
                    else { images[key] = data }
                }
                checkPaint("divider",Rect(x:0,y:board.top-2,width:bar.width,height:2))
                var targets = board.controls.filter { $0.0=="workspaceToggle" || $0.0=="project" || $0.0=="search" }
                var slot:NSSize?
                for mode in Board.workModes {
                    if let k = board.kanban {
                        let button = k.tools[mode.key]!
                        precondition(!button.isHidden && (button.style == .selected) == (mode.key==view))
                        targets.append((mode.command,board.convert(button.frame,from:k),""))
                    } else {
                        targets.append(board.controls.first { $0.0==mode.command }!)
                    }
                    let r = targets.last!.1
                    if let slot { precondition(slot==r.size,"\(width) unequal view buttons") }
                    else { slot = r.size }
                    if mode.key != view { checkPaint(mode.command,r) }
                    else { checkPaint("selection",Rect(x:r.minX,y:r.minY,width:4,height:r.height)) }
                }
                let combo = board.pairAnchor
                targets.append(("combine",combo,""))
                checkPaint("combine",combo)
                for key in ["filter","ai"] {
                    if let k = board.kanban {
                        let button = k.tools[key=="filter" ? "filters":key]!
                        precondition(!button.isHidden)
                        targets.append((key,board.convert(button.frame,from:k),""))
                    } else { targets.append(board.controls.first { $0.0==key }!) }
                    checkPaint(key,targets.last!.1)
                }
                if board.kanban == nil {
                    targets += board.controls.filter { ["columns","edit","after","delete","task/outdent","task/indent"].contains($0.0) }
                }
                for (i,item) in targets.enumerated() {
                    precondition(board.bounds.contains(item.1),"\(width) \(view) \(item)")
                    if let old = positions[item.0] {
                        precondition(old==item.1,"\(width) \(view) \(item.0) \(old) vs \(item.1)")
                    } else { positions[item.0] = item.1 }
                    for other in targets.dropFirst(i+1) {
                        precondition(!item.1.intersects(other.1),"\(width) \(view) \(item) vs \(other)")
                    }
                }
            }
        }
        page.window.setContentSize(NSSize(width:1190,height:600))
        switchTo("free",board); switchTo("table",board)
        board.scrollY = 180; board.clamp()
        let tableY = board.scrollY
        switchTo("chart",board)
        board.scrollY = 70; board.zoom = 42; board.chartScroll = 65; board.clamp()
        let ganttY = board.scrollY, ganttX = board.chartScroll
        let back = board.controls.first { $0.0=="workspaceToggle" }!
        precondition(back.2.hasPrefix("回到自由板"))
        switchTo("workspaceToggle",board)
        precondition(board.currentView=="free" && board.selection==[1,2])
        let forward = board.controls.first { $0.0=="workspaceToggle" }!
        precondition(forward.1==back.1 && forward.2.hasPrefix("回到瀑布"))
        switchTo("workspaceToggle",board)
        precondition(board.currentView=="chart" && board.scrollY==ganttY && board.chartScroll==ganttX && board.zoom==42)
        switchTo("table",board)
        precondition(board.scrollY==tableY && board.selection==[1,2])
        board.showLens(.tasks("两项待验证",[1,2]))
        switchTo("list",board)
        let scoped = board.kanban!
        precondition(board.scheduleScope==[1,2] && scoped.resultIDs==[1,2])
        scoped.search.stringValue = "#2"; scoped.searchChanged(); board.selectAll(nil)
        precondition(board.selection==[2])
        switchTo("table",board); switchTo("chart",board)
        precondition(Set(board.indices.keys)==[2] && board.selection==[2])
        try board.showReview(proposal)
        board.finishReview(adopt:false); paint(board)
        precondition(Set(board.indices.keys)==[2] && board.selection==[2] && board.lens != nil)
        switchTo("workspaceToggle",board)
        precondition(board.currentView=="list" && board.kanban?.resultIDs==[2])
        board.kanban!.search.stringValue = "无结果"; board.kanban!.searchChanged()
        precondition(board.selection.isEmpty && board.selected==nil)
        switchTo("chart",board); board.selectAll(nil)
        precondition(board.indices.isEmpty && board.selection.isEmpty)
        switchTo("board",board)
        let cards = board.kanban!
        cards.search.stringValue = ""; cards.searchChanged()
        precondition(cards.resultIDs==[1,2])
        cards.performTool("clear")
        precondition(cards.resultIDs.count==27)
        let after = try Data(contentsOf:page.url!)
        precondition(bytes==after && page.plan==original && page.past.isEmpty)
        print("✓ \(kind.rawValue) · \(paths.count) 条切换、\(widths.count) 档窗口工具栏对齐、双向返回、选区与日期位置、范围叠加和空筛选，项目字节不变")
        let list = cards.lists.first { $0.tasks.contains { $0.id==2 } }!
        let action = center(list.face(list.tasks.firstIndex { $0.id==2 }!).areas.first { $0.key=="action" }!.rect)
        list.mouseDown(with:mouseEvent(.leftMouseDown,list,action))
        list.mouseUp(with:mouseEvent(.leftMouseUp,list,action))
        precondition(cards.quickPanel?.task?.id==1 && cards.quickPanel?.returnToTask?.id==2 && board.selection==[2])
        cards.cancel()
        drag(cards,id:2,to:.done,blocked:1)
        drag(cards,id:2,to:.doing,blocked:1)
        let refused = try Data(contentsOf:page.url!)
        precondition(refused==bytes && page.past.isEmpty && page.plan==original && board.selected==2)
        cards.showPredecessor.pressed()
        precondition(cards.quickPanel?.task?.id==1 && cards.quickPanel?.key=="status")
        cards.cancel()
        precondition(board.selected==2)
        precondition(cards.commit(cards.task(1),to:.todo,fields:["progress":"99"]))
        let before = try Data(contentsOf:page.url!)
        drag(cards,id:2,to:.done,blocked:1)
        let rejected = try Data(contentsOf:page.url!)
        precondition(rejected==before && page.past.count==1)
        if kind == .agile {
            let progress = edit(cards,2,"progress")
            text(progress,"100％")
            progress.confirm()
            precondition(cards.quickPanel === progress && cards.blockedBy==1)
            let point = center(cards.showPredecessor.frame)
            precondition(progress.allowClick(mouseEvent(.leftMouseDown,cards,point)))
            cards.showPredecessor.pressed()
            let parent = cards.quickPanel!
            precondition(parent.task?.id==1 && parent.key=="status" && board.selected==2)
            parent.choose(parent.rows.firstIndex { $0.value == KanbanLane.done.rawValue }!)
            let stayed = try disk(page)
            precondition(stayed.tasks[0].progress==100 && stayed.tasks[1].progress==0 && board.selection==[2])
        } else { drag(cards,id:1,to:.done) }
        drag(cards,id:2,to:.done)
        let accepted = try disk(page)
        precondition(accepted.tasks.prefix(2).allSatisfy { $0.progress==100 } && page.past.count==3)
        page.undo(false); page.undo(false); page.undo(false)
        let restored = try disk(page)
        precondition(restored.tasks==original.tasks)
        page.window.performClose(nil)
    }

    do {
        let page = try open(.agile,"所有前置都可查看",3)
        let board = page.board!
        precondition(page.change("update",id:2,fields:["pred":"1FS,3SS"]))
        paint(board)
        let cards = board.kanban!
        drag(cards,id:2,to:.done,blocked:1)
        var entries = [Choice]()
        cards.inspectMenu = { entries = $0.items.compactMap { $0 as? Choice } }
        cards.showPredecessor.pressed(); cards.inspectMenu = nil
        precondition(entries.count==2 && entries[0].title.contains("#1") && entries[1].title.contains("#3"))
        entries[1].callback()
        let parent = cards.quickPanel!
        precondition(parent.task?.id==3)
        parent.choose(parent.rows.firstIndex { $0.value == KanbanLane.doing.rawValue }!)
        let stayed = try disk(page)
        precondition(stayed.tasks[2].hasStarted && !stayed.tasks[1].hasStarted)
        precondition(board.selected==2 && cards.blockedBy==1 && cards.showPredecessor.title.contains("#1"))
        page.window.performClose(nil)
    }

    do {
        var plan = Plan.agileSample()
        plan.tasks[1].parentId = 1
        plan.tasks[0].progress = 50
        try plan.setCardWorkspace(CardWorkspace(stacks:[.init(ids:[1,2])]))
        let file = Library.root.appendingPathComponent("选项被折叠.aproj")
        let data = try Library().save(plan,end:Schedule(plan).end,to:file,source:"测试",summary:"选区")
        let page = try host.openPlan(plan,file:file,bytes:data)
        let b = page.board!
        page.window.setContentSize(NSSize(width:1190,height:680))
        let workbench = b.kanban!
        for mode in ["list","calendar","free","board"] {
            switchTo(mode,b)
            precondition(workbench.resultIDs == [2,3,4,5,6,7] && workbench.inProgress == 2)
            precondition(workbench.cardPhase(workbench.task(2)!) == plan.tasks[0].title)
            if mode == "free" {
                let free = workbench.canvas!
                precondition(free.groups[2] == [2] && free.partialHint(2).contains("阶段"))
                precondition(free.itemID(2) == 2 && free.locations[1] == nil)
            }
            workbench.search.stringValue = plan.tasks[0].title; workbench.searchChanged()
            precondition(workbench.actionIDs == [2])
            workbench.search.stringValue = ""; workbench.searchChanged()
        }
        precondition(page.plan == plan && page.past.isEmpty)
        switchTo("table",b)
        // An outdent starts outside the window even with several other plans open.
        let y = b.y(b.indices[2]!)+b.rowH/2
        b.mouseDown(with:mouseEvent(.leftMouseDown,b,Point(x:9,y:y)))
        b.mouseDragged(with:mouseEvent(.leftMouseDragged,b,Point(x:-14,y:y)))
        precondition(b.reorder?.target != nil && b.reorder?.hint.contains("移出") == true)
        b.cancelOperation(nil)
        b.select(nil)
        b.folded = [1]
        b.refreshDisclosure()
        let p = center(b.cell(.title,0))
        b.mouseDown(with:mouseEvent(.leftMouseDown,b,p))
        b.mouseUp(with:mouseEvent(.leftMouseUp,b,p))
        precondition(b.collapsed.count==1 && b.indices[1]==nil && b.indices[2]==nil)
        switchTo("chart",b); switchTo("workspaceToggle",b)
        let cards = b.kanban!
        cards.focus(2); cards.toggleSelection(4)
        switchTo("workspaceToggle",b)
        precondition(b.selection==[2,4] && b.indices[2] != nil && b.folded.isEmpty && b.collapsed.isEmpty)
        page.command("done")
        let wrote = try disk(page)
        precondition(wrote.tasks[1].progress==100 && wrote.tasks[3].progress==100)
        precondition(wrote.tasks[0]==plan.tasks[0] && wrote.cardWorkspace==plan.cardWorkspace)
        page.window.performClose(nil)
    }

    for viaTable in [false,true] {
        let plan = Plan.sample(at:day)
        let file = Library.root.appendingPathComponent("折叠后重开-\(viaTable).aproj")
        let data = try Library().save(plan,end:Schedule(plan).end,to:file,source:"测试",summary:"折叠")
        let page = try host.openPlan(plan,file:file,bytes:data)
        let b = page.board!
        page.window.setContentSize(NSSize(width:1190,height:680))
        let phases = b.rows.compactMap { row -> GroupKey? in
            if case .group(let group) = row { return group.key }
            return nil
        }
        b.collapsed = [phases[0],phases.last!]
        b.refreshDisclosure()
        precondition(b.indices[2]==nil)
        switchTo("board",b)
        let view = b.kanban!
        view.focus(2)
        let task = view.task(2)!
        precondition(view.commit(task,to:task.kanbanLane,fields:["owner":"测试负责人"]))
        if viaTable {
            view.search.stringValue = "#2"; view.searchChanged()
            switchTo("chart",b)
        } else { view.toggleSelection(5) }
        page.window.performClose(nil)
        let reopened = host.openProjectWindow(file)
        precondition(reopened.board.selection==(viaTable ? [2]:[2,5]))
        precondition(reopened.board.collapsed==[phases.last!] && reopened.plan.tasks[1].owner=="测试负责人")
        reopened.window.performClose(nil)
    }

    // Re-use the same toolbar and actual grid cells, then read the saved IDs.
    // The file assertions matter: a stale highlight used to write a different row.
    for path in ["隐藏完成","表格搜索","分析范围","交叉一项","交叉空集","试排","退出范围","重开","卡片试排"] {
        let plan = Plan.agileSample()
        let file = Library.root.appendingPathComponent("范围-\(path).aproj")
        let data = try Library().save(plan,end:Schedule(plan).end,to:file,source:"测试",summary:path)
        let page = try host.openPlan(plan,file:file,bytes:data)
        let b = page.board!
        page.window.setContentSize(NSSize(width:1190,height:680))
        paint(b)
        let cards = b.kanban!
        cards.focus(1)
        if ["隐藏完成","表格搜索","分析范围"].contains(path) {
            switchTo("table",b)
            switch path {
            case "隐藏完成": page.command("toggleCompleted")
            case "表格搜索": b.query="#1"; b.refresh()
            default: b.showLens(.tasks("两项",[1,2]))
            }
            switchTo("chart",b); switchTo("workspaceToggle",b)
            let filtered = b.kanban!
            let id = path == "隐藏完成" ? 6:3
            precondition(!filtered.resultIDs.contains(id))
            filtered.performTool("clear")
            filtered.focus(id)
            let task = filtered.task(id)!
            precondition(filtered.commit(task,to:task.kanbanLane,fields:["owner":"新负责人"]))
            switchTo("workspaceToggle",b)
            precondition(b.selection==[id] && b.selected==id && b.indices.count==7)
            if id == 6 { page.command("done") }
            let check = try disk(page)
            precondition(check.tasks[id-1].owner=="新负责人")
            for (old,new) in zip(plan.tasks,check.tasks) where old.id != id { precondition(old==new) }
            switchTo("workspaceToggle",b)
            precondition(b.kanban?.resultIDs.count==7 && b.selection==[id])
        } else {
            cards.search.stringValue = "第二轮试用"; cards.searchChanged()
            let scope = Set(cards.actionIDs)
            precondition(scope.count==3)
            switchTo("table",b); switchTo("chart",b)
            let p = center(b.cell(.title,b.indices[2]!))
            b.mouseDown(with:mouseEvent(.leftMouseDown,b,p))
            b.mouseUp(with:mouseEvent(.leftMouseUp,b,p))
            precondition(b.selection==[2])
            switch path {
            case "交叉一项","交叉空集":
                let expected:Set<Int> = path == "交叉一项" ? [2]:[]
                b.query = expected.isEmpty ? "#999":"#2"; b.refresh()
                switchTo("workspaceToggle",b)
                let view = b.kanban!
                view.search.stringValue = ""; view.searchChanged()
                precondition(b.scheduleScope==expected && Set(view.actionIDs)==expected)
                switchTo("workspaceToggle",b); b.selectAll(nil)
                precondition(Set(b.indices.keys)==expected && b.selection==expected)
                let disabled = page.configure(page.menuItem("done",title:"标为已完成"),key:"done") != nil
                precondition(disabled == expected.isEmpty)
                if !disabled { page.command("done") }
                let after = try disk(page)
                let written = Set(zip(plan.tasks,after.tasks).filter { $0 != $1 }.map { $0.0.id })
                precondition(written==expected)
            case "重开":
                precondition(page.change("update",id:2,fields:["owner":"新负责人"]))
                page.command("save"); page.window.performClose(nil)
                let reread = host.openProjectWindow(file)
                precondition(reread.board.selection==[2] && reread.plan.tasks[1].owner=="新负责人")
                reread.window.performClose(nil)
                continue
            default:
                if path == "退出范围" { page.command("exitLens") }
                else {
                    if path == "卡片试排" { switchTo("workspaceToggle",b) }
                    page.command("trial")
                    precondition(page.trial != nil && b.selection==[2] && Set(b.indices.keys)==scope)
                    precondition(page.change("update",id:2,fields:["owner":"试排临时修改"]))
                    page.command("clear")
                    precondition(page.endTrial(adopt:false))
                    let unchanged = try Data(contentsOf:file)
                    precondition(unchanged==data)
                    if path == "卡片试排" { precondition(b.kanban.map { Set($0.actionIDs) } == scope) }
                    else { precondition(Set(b.indices.keys)==scope) }
                }
                precondition(b.selection==[2] && b.selected==2)
                page.command("done")
                let after = try disk(page)
                precondition(after.tasks[1].progress==100 && after.tasks[0]==plan.tasks[0])
            }
        }
        page.window.performClose(nil)
    }
    print("✓ 清除隐藏/搜索/报告范围、交叉 1 和 0 项、退出范围、卡片与甘特试排、选中改写后重开")
    let page = try open(.agile,"同一份项目连续操作",3)
    let board = page.board!, original = page.plan
    let file = page.url!
    let bytes = try Data(contentsOf:file)
    let saved = { try disk(page) }
    func edit(_ view:KanbanView,_ id:Int,_ key:String) -> CardQuickPanel {
        view.focus(id)
        view.quickEdit(view.task(id)!,field:key,from:view,rect:view.tools["add"]!.frame)
        return view.quickPanel!
    }
    func text(_ panel:CardQuickPanel,_ value:String) {
        panel.input.stringValue = value
        panel.controlTextDidChange(Notification(name:NSControl.textDidChangeNotification))
    }
    func commandKey(_ key:String,_ code:UInt16) {
        precondition(host.activePlanner === page)
        let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.command],
                                     timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:page.window.windowNumber,
                                     context:nil,characters:key,charactersIgnoringModifiers:key,isARepeat:false,keyCode:code)!
        _ = NSApp.mainMenu!.performKeyEquivalent(with:event)
    }
    paint(board)
    for mode in ["board","free","calendar","list"] {
        switchTo(mode,board); board.selectAll(nil)
        precondition(board.selection==[1,2,3])
        let item = page.menuItem("fillDown",title:"向下填充")
        precondition(page.configure(item,key:"fillDown") != nil)
        precondition(page.actionIndex().contains { $0.key=="fillDown" && $0.reason != nil })
        for key in ["insert","after","fillDown"] {
            precondition(page.configure(page.menuItem(key,title:key),key:key) != nil)
            page.command(key)
        }
        commandKey("d",2)
        let now = try Data(contentsOf:file)
        precondition(board.currentView==mode && page.plan==original && bytes==now && page.past.isEmpty)
    }
    switchTo("table",board)
    board.select(1,.title); board.select(3,.title,extend:true)
    commandKey("d",2)
    precondition(page.plan.tasks.map(\.title)==["任务1","任务1","任务1"])
    page.undo(false)
    precondition(page.plan==original)
    switchTo("board",board)
    let cards = board.kanban!
    board.selectAll(nil)
    var batch = [String]()
    cards.inspectMenu = { menu in batch = menu.items.map(\.title) }
    page.command("edit")
    cards.inspectMenu = nil
    precondition(batch.first?.contains("3 项")==true && batch.contains("添加负责人…") && cards.quickPanel==nil)
    cards.batchField("owner",title:"添加负责人",ids:cards.selectedIDs,button:cards.tools["more"]!)
    let picker = cards.activePopover!.contentViewController as! CardCondition
    picker.value.stringValue = "甲"; picker.apply()
    let batchSaved = try saved()
    precondition(batchSaved.tasks.allSatisfy { $0.owner=="甲" })
    page.undo(false)
    precondition(page.plan==original)

    // A cancelled creation in Done never leaks into a pasted title. The
    // unrelated draft also survives both cancelling and confirming the paste.
    let add = cards.tools["add"]!
    cards.quickAdd(in:.done,from:cards,rect:add.frame,prefill:["status":"已完成"])
    text(cards.quickPanel!,"已完成草稿")
    cards.cancel()
    pb.clearContents(); pb.setString("粘贴到待办",forType:.string)
    board.paste(nil); precondition(cards.quickPanel?.lane == .todo)
    cards.cancel(); precondition(cards.cardDraft?.title=="已完成草稿")
    board.paste(nil); cards.quickPanel!.confirm()
    let pasted = try saved()
    precondition(pasted.tasks.last?.title=="粘贴到待办" && pasted.tasks.last?.progress==0 && cards.cardDraft?.title=="已完成草稿")
    cards.quickAdd(in:.doing,from:cards,rect:add.frame,prefill:["phase":"新阶段"])
    text(cards.quickPanel!,"另一张卡")
    cards.performTool("list")
    precondition(cards.mode=="board" && cards.quickPanel?.input.stringValue=="另一张卡")
    cards.cancel()
    page.command("add")
    precondition(cards.quickPanel?.lane == .done && cards.quickPanel?.input.stringValue=="已完成草稿")
    cards.quickPanel!.confirm()
    let added = try saved()
    precondition(added.tasks.last?.progress==100 && cards.cardDraft==nil)
    page.undo(false); page.undo(false)
    precondition(page.plan==original)

    // First save a note from the project menu. On an invalid edit the user
    // stays put, and Escape explicitly abandons that edit.
    let note = edit(cards,1,"note")
    note.note.string = "备注第一行\n下次复核"
    commandKey("s",1)
    let wrote = try saved()
    precondition(wrote.tasks[0].note=="备注第一行\n下次复核" && cards.quickPanel==nil && page.past.count==1)
    let progress = edit(cards,1,"progress")
    for invalid in ["99.5%","10%0","10%%","％"] {
        text(progress,invalid)
        page.command("table")
        precondition(board.kanban===cards && cards.quickPanel===progress && page.plan==wrote)
    }
    cards.cancel()
    let next = edit(cards,1,"note")
    next.note.string = "保留这次输入"
    board.today = day+1
    precondition(cards.quickPanel===next && next.note.string=="保留这次输入")
    switchTo("list",board)
    let switched = try saved()
    precondition(switched.tasks[0].note=="保留这次输入" && page.past.count==2)
    page.undo(false); page.undo(false)
    precondition(page.plan==original)
    switchTo("board",board)

    // On committing the title, task 2 is replaced at the same pixel by task
    // 3. The old mouse down must not activate task 3.
    cards.search.stringValue = "任务"; cards.searchChanged(); paint(board)
    let lane = cards.lists[0]
    let title = lane.face(0).areas.first { $0.key=="title" }!.rect
    let point = center(lane.face(1).areas.first { $0.key=="action" }!.rect)
    cards.focus(1)
    cards.quickEdit(cards.task(1)!,field:"title",from:lane,rect:title)
    let field = cards.quickPanel!
    text(field,"离开筛选")
    precondition(!field.bounds.contains(field.convert(point,from:lane)))
    precondition(!field.allowClick(mouseEvent(.leftMouseDown,lane,point)))
    precondition(cards.resultIDs==[2,3] && page.plan.tasks[2].kanbanLane == .todo && board.selection.isEmpty)
    page.undo(false)
    cards.search.stringValue = "#3"; cards.searchChanged()
    cards.focus(3)
    cards.key(keyEvent(page.window,51,"\u{8}"))
    precondition(cards.actionIDs.isEmpty && board.selected==nil && board.selection.isEmpty)
    let done = page.menuItem("done",title:"标为已完成")
    precondition(page.configure(done,key:"done") != nil)
    page.command("done")
    let afterDelete = try saved()
    precondition(afterDelete.tasks==Array(original.tasks.prefix(2)) && page.past.count==1)
    page.undo(false); cards.performTool("clear")
    precondition(page.plan==original)

    // A manual reorder interleaves with document undo, leaving the most
    // recent file on disk alone until the second undo.
    precondition(cards.commit(cards.task(1),to:.todo,fields:["owner":"甲"]))
    let ownerBytes = try Data(contentsOf:file)
    let list = cards.lists[0]
    let start = center(list.rect(1)), end = Point(x:start.x,y:list.rect(0).minY+5)
    list.mouseDown(with:mouseEvent(.leftMouseDown,list,start))
    list.mouseDragged(with:mouseEvent(.leftMouseDragged,list,end))
    list.mouseUp(with:mouseEvent(.leftMouseUp,list,end))
    precondition(cards.resultIDs==[2,1,3] && page.past.count==2)
    cards.tools["undo"]!.pressed()
    let afterOrder = try Data(contentsOf:file)
    precondition(cards.resultIDs==[1,2,3] && ownerBytes==afterOrder)
    cards.tools["undo"]!.pressed()
    precondition(page.plan==original)
    cards.tools["redo"]!.pressed(); cards.tools["redo"]!.pressed()
    precondition(cards.resultIDs==[2,1,3] && page.plan.tasks[0].owner=="甲")
    page.undo(false); page.undo(false)
    precondition(page.plan==original && page.past.isEmpty)

    cards.week = day; cards.query.sort = [CardSort(key:"due",descending:true)]
    switchTo("calendar",board)
    board.selectAll(nil)
    precondition(cards.selectedIDs==[2,1,3])
    board.copy(nil)
    precondition(pb.string(forType:.string)=="任务2\n任务1\n任务3")
    inModal { form in
        let grid = form.subviews.compactMap { $0 as? DataGrid }.first!
        precondition(grid.values.map { $0[0] }==["#2","#1","#3"] && form.ok.isEnabled)
        form.ok.performClick(nil)
    }
    cards.pasteCards("负责人\t目标交期\n周一\t2026-12-19\n周五\t2026-12-14\n待定\t2026-12-16",ids:cards.selectedIDs)
    let assigned = try saved()
    precondition(assigned.tasks.map(\.owner)==["周五","周一","待定"])
    precondition(assigned.tasks.map(\.due)==[day,day+5,day+2] && cards.selectedIDs==[1,3,2])
    page.undo(false); cards.query.sort = []
    cards.query.rules = [CardRule(key:"due",op:"today")]; board.today = day
    cards.reload(); board.selectAll(nil)
    precondition(board.selection==[2])
    board.today = day+1
    precondition(cards.resultIDs.isEmpty && board.selection.isEmpty)
    cards.query.rules = []; cards.query.filters = ["late"]; cards.reload()
    precondition(cards.resultIDs==[2])
    board.today = day+5
    precondition(cards.resultIDs==[1,2])
    cards.query.filters = ["risk"]; cards.reload()
    board.today = day+1
    precondition(cards.resultIDs==[2])
    cards.query.filters = []; cards.query.rules = [CardRule(key:"due",op:"soon")]; cards.reload()
    precondition(cards.resultIDs==[1])
    board.today = day+5
    precondition(cards.resultIDs.isEmpty)
    cards.performTool("clear")

    // Copy a linked set into a document whose IDs are already in use.
    switchTo("board",board)
    precondition(cards.commit(cards.task(1),to:.todo,fields:["owner":"测试甲"]))
    cards.focus(1); cards.toggleSelection(2)
    page.command("copyGroup")
    let sourceBytes = try Data(contentsOf:file)
    let other = try open(.agile,"粘贴到不同项目",3)
    let b = other.board!
    b.select(nil,reveal:false); b.paste(nil)
    let imported = try disk(other)
    precondition(b.kanban != nil && imported.nextId==6 && b.selection==[4,5])
    precondition(imported.tasks[3].duration==4 && imported.tasks[3].owner=="测试甲")
    precondition(imported.tasks[4].pred=="4FS" && imported.tasks[4].due==day)
    other.undo(false); precondition(other.plan.tasks.count==3)
    other.window.performClose(nil)
    let unchanged = try Data(contentsOf:file)
    precondition(sourceBytes==unchanged && board.selection==[1,2] && page.past.count==1)
    page.undo(false)
    switchTo("chart",board)
    page.beginTrial()
    page.command("cardFree")
    precondition(page.trial != nil && board.kanban==nil && board.gantt)
    precondition(page.endTrial(adopt:false))
    page.window.performClose(nil)
    let reopened = host.openProjectWindow(file)
    precondition(reopened.plan.tasks==original.tasks && reopened.board.kanban?.mode=="board")
    reopened.window.performClose(nil)
    print("✓ 前置拖动、菜单和快捷键、草稿与快改、筛选后点击和删除、重排撤销、日历复制粘贴、跨日、任务组和试排重开")
}
