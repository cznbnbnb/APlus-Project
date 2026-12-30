import Cocoa

func testCardFields(_ agile:Planner) {
    let again = agile.board.kanban!
    let extra = agile.plan.tasks.last!
    let original = agile.plan
    let past = agile.past.count
    func cardClick(_ key:String,_ count:Int = 1) {
        let list = again.lists[0]
        let r = list.face(0).areas.first { $0.key == key }!.rect
        let point = Point(x:r.midX,y:r.midY)
        list.mouseDown(with:mouseEvent(.leftMouseDown,list,point,clicks:count))
        list.mouseUp(with:mouseEvent(.leftMouseUp,list,point,clicks:count))
        if count==1 {
            let panel = again.quickPanel!
            precondition(panel.key == key && NSApp.modalWindow == nil)
            precondition(again.bounds.contains(panel.frame) && !panel.frame.contains(again.convert(point,from:list)))
        }
    }
    func insert(_ text:String,enter:Bool = true) {
        let input = again.quickPanel!.input.currentEditor() as! NSTextView
        input.selectAll(nil)
        input.insertText(text,replacementRange:input.selectedRange())
        if enter { input.doCommand(by:#selector(NSResponder.insertNewline(_:))) }
    }
    func press(_ name:String) {
        again.quickPanel!.subviews.compactMap { $0 as? ActionButton }.first { $0.title == name }!.pressed()
    }
    cardClick("owner")
    precondition(again.quickPanel!.rows.first?.title == "林然")
    precondition(!again.quickPanel!.rows.first!.hint.isEmpty)
    inModal { form in
        precondition((form.first as! NSTextField).stringValue == extra.title)
        form.cancel.performClick(nil)
    }
    cardClick("owner",2)
    precondition(again.quickPanel == nil && agile.plan == original && agile.past.count == past)
    cardClick("owner")
    insert("lr")
    precondition(agile.plan.tasks.last!.owner == "林然" && agile.past.count == past+1)
    cardClick("owner")
    press("多选")
    do {
        let panel = again.quickPanel!
        let editor = panel.input.currentEditor() as! NSTextView
        editor.setMarkedText("suhe",selectedRange:NSRange(location:1,length:0),replacementRange:editor.selectedRange())
        precondition(editor.hasMarkedText())
        precondition(!panel.control(panel.input,textView:editor,doCommandBy:#selector(NSResponder.insertNewline(_:))))
        precondition(!panel.control(panel.input,textView:editor,doCommandBy:#selector(NSResponder.cancelOperation(_:))))
        panel.choose(0); panel.confirm()
        precondition(again.quickPanel === panel && agile.past.count==past+1)
        editor.insertText("苏禾",replacementRange:editor.markedRange())
        press("选择")
    }
    precondition(agile.plan.tasks.last!.owner == "林然")
    press("完成")
    precondition(agile.plan.tasks.last!.owner == "林然、苏禾")
    cardClick("owner")
    do {
        let panel = again.quickPanel!
        let table = panel.subviews.compactMap { ($0 as? NSScrollView)?.documentView as? NSTableView }.first!
        panel.layoutSubtreeIfNeeded()
        let point = Point(x:55,y:table.rect(ofRow:0).midY)
        let hit = agile.window.contentView!.hitTest(table.convert(point,to:nil))!
        hit.mouseDown(with:mouseEvent(.leftMouseDown,table,point))
        hit.mouseUp(with:mouseEvent(.leftMouseUp,table,point))
    }
    press("完成")
    precondition(agile.plan.tasks.last!.owner == "苏禾")
    for _ in 0..<3 { agile.command("undo") }
    precondition(agile.plan == original)
    cardClick("phase")
    insert("迭代二")
    precondition(agile.plan.tasks.last!.phase == "迭代二")
    cardClick("priority")
    let choices = again.quickPanel!
    choices.keyDown(with:keyEvent(agile.window,125,"\u{f701}"))
    choices.keyDown(with:keyEvent(agile.window,36,"\r"))
    precondition(agile.plan.tasks.last!.priority == "高")
    again.rulePicker(again.tools["add"]!)
    precondition(again.activePopover?.isShown == true)
    cardClick("due")
    precondition(again.activePopover?.isShown != true)
    let grid = again.quickPanel!.subviews.compactMap { $0 as? MonthGrid }.first!
    grid.keyDown(with:keyEvent(agile.window,124,"\u{f703}"))
    grid.keyDown(with:keyEvent(agile.window,53,"\u{1b}"))
    precondition(again.quickPanel == nil && agile.plan.tasks.last!.due == nil)
    cardClick("due")
    press("明天")
    precondition(agile.plan.tasks.last!.due == agile.board.today+1 && agile.schedule.allPending)
    cardClick("status")
    press("标记受阻")
    insert("待测试")
    precondition(agile.plan.tasks.last!.blocked == "待测试")
    cardClick("blocked")
    press("解除受阻")
    precondition(agile.plan.tasks.last!.blocked == nil)
    cardClick("note")
    again.quickPanel!.note.string = "第一行\n第二行"
    press("保存")
    precondition(agile.plan.tasks.last!.note == "第一行\n第二行")
    cardClick("title")
    insert("重新分配")
    precondition(agile.plan.tasks.last!.title == "重新分配")
    cardClick("progress")
    insert("105")
    precondition(again.quickPanel != nil && agile.plan.tasks.last!.progress == 0)
    insert("42%")
    precondition(again.quickPanel == nil && agile.plan.tasks.last!.progress == 42 && again.lists[1].tasks.count == 2)
    for _ in 0..<8 { agile.command("undo") }
    precondition(agile.plan == original && agile.past.count == past)
    again.quickAdd(in:.doing,from:again,rect:again.tools["add"]!.frame,prefill:["phase":"专项测试"])
    insert("跑通功能",enter:false)
    again.cancel()
    precondition(agile.past.count == past)
    agile.command("add")
    precondition(again.quickPanel!.input.currentEditor()?.selectedRange == NSRange(location:4,length:0))
    insert("跑通功能")
    insert("核对结果")
    precondition(again.quickPanel?.input.stringValue == "")
    precondition(agile.plan.tasks.suffix(2).allSatisfy { $0.phase == "专项测试" && $0.unknownProgress })
    again.cancel()
    agile.command("undo")
    agile.command("undo")
    precondition(agile.plan == original && agile.past.count == past)
    print("卡片字段小窗、双击详情、拼音筛选、多人、迭代、目标交期、进度、受阻、撤销及连续录入通过")
    testCardPaste(agile)
    testCardBatchPhase(agile)
}

private func testCardPaste(_ page:Planner) {
    let view = page.board.kanban!
    let original = page.plan, history = page.past.count
    let anchor = view.tools["add"]!.frame
    let clip = NSPasteboard.withUniqueName()
    defer { clip.releaseGlobally() }
    func paste(_ text:String) {
        clip.clearContents()
        clip.setString(text,forType:.string)
        let field = view.quickPanel!.input.currentEditor() as! NSTextView
        precondition(field.readSelection(from:clip,type:.string))
    }
    func choices(_ form:Form) -> [NSPopUpButton] {
        let source = form.subviews.compactMap { $0 as? NSScrollView }.first { !($0 is DataGrid) }!
        return source.documentView!.subviews.compactMap { $0 as? NSPopUpButton }
    }
    view.quickAdd(in:.doing,from:view,rect:anchor,prefill:["title":"预填标题","phase":"试制批次"],position:.init(x:400,y:315))
    precondition(view.quickPanel?.input.stringValue == "预填标题")
    inModal { form in
        precondition(form.ok.isEnabled && page.plan==original)
        let grid = form.subviews.compactMap { $0 as? DataGrid }.first!
        precondition(grid.values.map { $0[1] } == ["检查样件","检查包装"])
        precondition(choices(form).map(\.title) == ["任务名称","负责人","优先级","忽略"])
        form.ok.performClick(nil)
    }
    paste("任务名称\t负责人\t优先级\t不导入\r\n检查样件\t苏禾\t高\t备注一\r\n检查包装\t方林\t中\t备注二")
    let added = page.plan.tasks.suffix(2)
    precondition(view.quickPanel == nil && page.past.count==history+1 && page.plan.tasks.count==original.tasks.count+2)
    precondition(added.map(\.owner) == ["苏禾","方林"] && added.map(\.priority) == ["高","中"])
    precondition(added.allSatisfy { $0.phase == "试制批次" && $0.unknownProgress })
    precondition(page.plan.cardWorkspace?.positions[String(added.last!.id)] == .init(x:400,y:506))
    page.undo(false)
    precondition(page.plan == original)

    let ids = original.tasks.reversed().map(\.id)
    inModal { form in
        let picks = choices(form)
        precondition(picks.map(\.title) == ["任务名称","忽略"])
        picks[1].selectItem(withTitle:"任务名称"); form.clicked(picks[1])
        precondition(!form.ok.isEnabled && page.plan == original)
        picks[1].selectItem(withTitle:"负责人"); form.clicked(picks[1])
        let grid = form.subviews.compactMap { $0 as? DataGrid }.first!
        precondition(form.ok.isEnabled && grid.values.map { $0[0] } == ids.map { "#\($0)" })
        form.ok.performClick(nil)
    }
    view.pasteCards("后项\t时雨\n前项\t程云",ids:ids)
    precondition(page.plan.tasks.map(\.owner) == ["程云","时雨"] && page.plan.tasks.map(\.title) == ["前项","后项"])
    page.undo(false)
    precondition(page.plan == original && page.past.count == history)
    view.focus(ids[0])
    view.toggleSelection(ids[1])
    view.quickEdit(view.task(ids[0])!,field:"owner",from:view,rect:anchor)
    inModal { form in
        precondition(choices(form).first?.title == "负责人" && form.ok.isEnabled)
        form.cancel.performClick(nil)
    }
    paste("程云\n时雨")
    view.closeQuick()
    view.focus(ids[0])
    precondition(page.plan == original && page.past.count == history)
    precondition(page.change("update",id:ids[0],fields:["actual":Day.today.description]))
    let completed = page.plan
    inModal { form in
        precondition(form.ok.isEnabled && page.plan == completed)
        precondition(!form.subviews.compactMap { $0 as? NSButton }.contains { !$0.isHidden && $0.title.hasPrefix("确认重开") })
        let grid = form.subviews.compactMap { $0 as? DataGrid }.first!
        precondition(grid.values.count == 1 && grid.values[0][2].contains("验收通过"))
        form.ok.performClick(nil)
    }
    view.pasteCards("任务名称\t状态\n验收通过\t已结束",ids:[ids[0]])
    var renamed = completed
    renamed.tasks[renamed.tasks.count-1].title = "验收通过"
    precondition(page.plan == renamed && page.past.count == history+2)
    page.undo(false)
    precondition(page.plan == completed)
    inModal { form in
        let confirmation = form.subviews.compactMap { $0 as? NSButton }.first { $0.title.hasPrefix("确认重开") }!
        precondition(!form.ok.isEnabled && !confirmation.isHidden)
        confirmation.performClick(nil)
        precondition(form.ok.isEnabled && page.plan.tasks.last?.actual == Day.today)
        form.ok.performClick(nil)
    }
    view.pasteCards("进行中",ids:[ids[0]],field:"status")
    precondition(page.plan.tasks.last?.actual == nil && page.plan.tasks.last!.unknownProgress)
    page.undo(false)
    precondition(page.plan.tasks.last?.actual == Day.today && page.plan.tasks.last?.progress == 100)
    page.undo(false)
    precondition(page.plan == original && page.past.count == history)
    print("粘贴 · 表头、忽略列、手动映射、按选中顺序覆盖、错误不写、完成别名保留实际完工日、确认重开、取消和整批撤销通过")
}

private func testCardBatchPhase(_ page:Planner) {
    let view = page.board.kanban!
    let original = page.plan, history = page.past.count, query = view.query
    let parent = original.tasks[0].id, child = original.nextId, grandchild = child+1, sibling = child+2
    precondition(page.change("add",fields:["title":"子任务","parent":String(parent)]))
    precondition(page.change("add",fields:["title":"末级任务","parent":String(child)]))
    precondition(page.change("add",fields:["title":"同阶段任务","parent":String(parent)]))
    let group = page.plan
    view.query.sort = [.init(key:"id",descending:true)]
    view.reload()
    precondition(!view.resultIDs.contains(parent) && !view.resultIDs.contains(child))
    view.focus(sibling)
    view.toggleSelection(original.tasks.last!.id)
    func applyPhase() -> CardCondition {
        view.batchField("phase",title:"迭代",ids:view.selectedIDs,button:view.tools["more"]!)
        let prompt = view.activePopover!.contentViewController as! CardCondition
        prompt.value.stringValue = "迭代二"
        prompt.apply()
        return prompt
    }
    precondition(view.selectedIDs == [sibling,original.tasks.last!.id])
    let incomplete = applyPhase()
    precondition(incomplete.message.stringValue.contains("所有子任务") && incomplete.pop.isShown)
    precondition(page.plan == group && page.past.count == history+3)
    incomplete.pop.close()
    view.toggleSelection(original.tasks.last!.id)
    view.toggleSelection(grandchild)
    precondition(view.selectedIDs == [sibling,grandchild])
    _ = applyPhase()
    var expected = group
    for i in 0..<4 { expected.tasks[i].phase = "迭代二" }
    precondition(page.plan == expected && page.past.count == history+4)
    page.undo(false)
    precondition(page.plan == group)
    page.undo(false)
    page.undo(false)
    page.undo(false)
    view.query = query
    view.reload()
    view.focus(original.tasks.last!.id)
    precondition(page.plan == original && page.past.count == history)
    print("批量改迭代 · 只显示末级卡片、保护漏选的子任务、保留无关任务和整组撤销通过")
}
