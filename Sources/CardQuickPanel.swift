import Cocoa

extension NSTextField {
    var cardProgressInput:String {
        let text = stringValue.clean
        if text.count>1 && (text.hasSuffix("%") || text.hasSuffix("％")) { return String(text.dropLast()).clean }
        return text
    }
}

extension KanbanView {
    var cardDraft:(title:String,lane:KanbanLane,fields:Fields,position:CardWorkspace.Position?)? {
        get { board.cardDraft }
        set {
            board.cardDraft = newValue
            let name = newValue.map { "继续草稿 · "+$0.title } ?? "新增卡片"
            tools["add"]?.toolTip = name
            tools["add"]?.setAccessibilityLabel(name)
            needsLayout = true
        }
    }
    func activate(_ task:Task,field:String,from source:NSView,rect:Rect,double:Bool) {
        if field == "action" {
            guard !double else { return }
            let next:KanbanLane = task.kanbanLane == .doing ? .done:.doing
            if let wait = constraint(task,status:next.rawValue) {
                explain(task,completing:next == .done,reason:wait.reason)
                inspectWait(at:convert(rect,from:source))
            } else { commit(task,to:next) }
        }
        else if double || field == "detail" { edit(task) }
        else { quickEdit(task,field:field,from:source,rect:rect) }
    }

    func quickEdit(_ task:Task,field:String,from source:NSView,rect:Rect,returnTo:(id:Int,completing:Bool)? = nil) {
        if paneMode != nil,let root = board.kanban {
            root.quickEdit(task,field:field,from:source,rect:rect,returnTo:returnTo); return
        }
        guard finishQuick() else { return }
        activePopover?.close()
        if field == "phase",task.parentId != nil {
            board.flash("这项任务属于「\(cardPhase(task))」。可在瀑布中拖动行首手柄调整层级。")
            return
        }
        let editor = CardQuickPanel(self,task:task,key:field,lane:task.kanbanLane,prefill:[:])
        editor.returnToTask = returnTo
        editor.show(at:convert(rect,from:source))
    }

    func quickAdd(in lane:KanbanLane,from source:NSView,rect:Rect,prefill:Fields = [:],position:CardWorkspace.Position? = nil) {
        if paneMode != nil,let root = board.kanban {
            root.quickAdd(in:lane,from:source,rect:rect,prefill:prefill,position:position); return
        }
        guard finishQuick() else { return }
        activePopover?.close()
        var fields = prefill
        let title = fields.removeValue(forKey:"title")
        let restoring = prefill.isEmpty && position == nil && lane == .todo ? cardDraft:nil
        let editor = CardQuickPanel(self,task:nil,key:"title",lane:restoring?.lane ?? lane,
                                    prefill:restoring?.fields ?? fields,position:restoring?.position ?? position)
        editor.usesDraft = restoring != nil || (cardDraft == nil && title == nil)
        editor.input.stringValue = title ?? restoring?.title ?? ""
        editor.show(at:convert(rect,from:source))
    }

    // Click-away and Save share the same commit path. Escape and the close
    // button are explicit cancellations. Search text is not a chosen person.
    func finishQuick(saving:Bool = false) -> Bool {
        if paneMode != nil { return board.kanban?.finishQuick(saving:saving) ?? true }
        if pair?.finishEditing() == false { return false }
        guard let panel = quickPanel else { return true }
        return panel.finish(saving:saving)
    }

    func closeQuick() {
        guard let panel = quickPanel else { return }
        quickPanel = nil
        if let responder = window?.firstResponder as? NSView,
           responder === panel || responder.isDescendant(of:panel) || panel.input.currentEditor() != nil {
            window?.makeFirstResponder(board)
        }
        panel.removeFromSuperview()
        refreshDay()
    }
}

// In-window, non-modal. Keep the tapped field uncovered so the second click in
// the same window reaches the same card, including when the list is scrolled.
final class CardQuickPanel:NSView, NSTextFieldDelegate, NSTextViewDelegate, NSTableViewDataSource, NSTableViewDelegate {
    unowned let host:KanbanView
    let task:Task?
    let key:String
    let lane:KanbanLane
    let prefill:Fields
    let position:CardWorkspace.Position?
    var usesDraft = false
    var returnToTask:(id:Int,completing:Bool)?
    private var refusedValue:String?
    var refusedProgress:Bool { key == "progress" && input.stringValue == refusedValue && !composing }
    private var anchor = Rect.zero
    private var monitor:Any?
    let input = NSTextField()
    let note = NSTextView()
    private let footer = NSTextField(labelWithString:"")
    private let picker = NSTableView()
    private let viewport = NSScrollView()
    private var accept:ActionButton?
    private var multiple = false
    private var selected = [String]()
    private var people = [CardOwner]()
    private var phases = [String]()
    private var grid:MonthGrid?
    private var initialDay:Day?
    private var initial:NSView?
    private var composing:Bool {
        key == "note" ? note.hasMarkedText():(input.currentEditor() as? NSTextView)?.hasMarkedText()==true
    }
    struct Option {
        let value:String
        let title:String
        var hint = ""
        var color:NSColor?
        var adding = false
        var enabled = true
    }
    private(set) var rows = [Option]()
    override var isFlipped:Bool { true }
    override var acceptsFirstResponder:Bool { true }

    init(_ host:KanbanView,task:Task?,key:String,lane:KanbanLane,prefill:Fields,position:CardWorkspace.Position? = nil) {
        self.host = host; self.task = task; self.key = key; self.lane = lane; self.prefill = prefill
        self.position = position
        super.init(frame:.zero)
        input.cell = CardEntryCell(textCell:"")
        input.isBezeled = true; input.isEditable = true; input.isSelectable = true
        wantsLayer = true
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.17)
        shadow.shadowOffset = NSSize(width:0,height:-4); shadow.shadowBlurRadius = 14
        self.shadow = shadow
    }
    required init?(coder:NSCoder) { fatalError() }
    override func draw(_ dirtyRect:Rect) {
        box(bounds,Ink.split,11)
        box(bounds.insetBy(dx:1,dy:1),Ink.paper,10)
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        if window == nil { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown,.scrollWheel]) { [weak self] event in
            self?.allowClick(event) == false ? nil:event
        }
    }
    func allowClick(_ event:NSEvent) -> Bool {
        guard NSApp.modalWindow == nil,event.window === window,
              !bounds.contains(convert(event.locationInWindow,from:nil)) else { return true }
        if event.type == .scrollWheel && hasChanges { return false }
        let point = host.board.convert(event.locationInWindow,from:nil)
        let key = host.board.controlAt(point)?.0
        // Committing may regroup, reorder or filter out this card. Only
        // deliver the click if it still addresses the same task and field.
        let p = host.convert(event.locationInWindow,from:nil)
        if event.type == .leftMouseDown,refusedProgress,!host.showPredecessor.isHidden,
           host.showPredecessor.frame.contains(p) { return true }
        func target() -> (Int,String) {
            if let canvas = host.canvas,let item = canvas.target(canvas.convert(p,from:host)),let id = item.id {
                return (canvas.itemID(id),item.key)
            }
            for list in host.lists {
                let point = list.convert(p,from:host)
                let row = Int(point.y/KanbanCards.step)
                if list.visibleRect.contains(point),list.tasks.indices.contains(row),list.rect(row).contains(point) {
                    return (list.tasks[row].id,list.face(row).hit(point)?.key ?? "")
                }
            }
            return (0,"")
        }
        let check = hasChanges && p.y >= host.contentTop && p.y < host.bounds.height-36
        let before = check ? target():(0,"")
        guard finish(saving:key == "save") else { return false }
        if check {
            host.layoutSubtreeIfNeeded()
            if target() != before {
                host.board.flash("修改已保存，卡片位置有变化。请重新点选要操作的卡片。")
                return false
            }
        }
        return true
    }

    @discardableResult
    private func button(_ label:String,_ rect:Rect,_ style:ActionButton.Style = .quiet,
                        symbol:String = "",_ handler:@escaping (CardQuickPanel)->Void) -> ActionButton {
        let b = ActionButton(label,symbol,style) { [weak self] in if let self { handler(self) } }
        b.frame = rect; addSubview(b)
        return b
    }

    func show(at anchor:Rect) {
        self.anchor = anchor
        let plan = host.app.plan
        let field = plan.fields?.columns.first { $0.id == key }
        let caption:String
        var size:NSSize
        switch key {
        case "owner":
            people = plan.cardOwners(for:task)
            selected = people.filter(\.selected).map(\.name)
            multiple = selected.count>1
            caption = "负责人"
            size = NSSize(width:310,height:130+CGFloat(max(2,min(6,people.count)))*34)
        case "phase":
            phases = plan.cardPhases(for:task)
            if let value = task?.phase,!value.isEmpty { selected = [value] }
            caption = host.fieldName(key)
            size = NSSize(width:273,height:129+CGFloat(min(5,max(2,phases.count)))*33)
        case "due":
            caption = "目标交期"; size = NSSize(width:306,height:344)
        case "note":
            caption = "备注"; size = NSSize(width:326,height:183)
        case "progress":
            caption = "进度"; size = NSSize(width:334,height:157)
        case "title":
            caption = task == nil ? "新增卡片":"任务名称"; size = NSSize(width:330,height:120)
        case "blocked":
            caption = "受阻原因"; size = NSSize(width:298,height:120)
        default:
            caption = returnToTask != nil ? "前置状态":key == "status" ? "状态":key == "priority" ? "优先级":field?.name ?? ""
            let value = key == "status" ? task?.cardStatus:key == "priority" ? task?.priority:task?.values?[key]?.first
            selected = [value ?? ""]
            for item in plan.cardColumns(key) where item.enabled || item.key == value {
                let custom = key == "status" && KanbanLane(rawValue:item.key) == nil
                let needsReopen = custom && task?.kanbanLane == .done
                let mark = key == "status" ? plan.fields?.business.first { $0.id == item.key }:field?.options.first { $0.id == item.key }
                let color = key == "priority" ? ["高":Ink.warn,"中":Ink.blue,"低":Ink.sub][item.key]:mark?.ink ?? KanbanLane(rawValue:item.key)?.color
                var hint = !item.enabled ? "已停用":needsReopen ? "先重开任务":""
                if key == "status",let task,task.cardStatus != item.key {
                    if item.key == KanbanLane.todo.rawValue && task.progress>0 { hint = "进度回到 0%" }
                    if item.key == KanbanLane.done.rawValue && task.blocked != nil { hint = "解除受阻" }
                    if !custom && task.actual != nil { hint = "需确认重开" }
                    if let blocker = host.constraint(task,status:item.key) { hint = "等待 #\(blocker.id)" }
                }
                rows.append(Option(value:item.key,title:item.title,hint:hint,color:color,enabled:item.enabled && !needsReopen))
            }
            let showBlock = key == "status" && task?.kanbanLane != .done
            size = NSSize(width:returnToTask != nil ? 340:key == "priority" ? 198:244,height:(showBlock ? 80:46)+CGFloat(min(7,rows.count))*32)
        }
        let frame = host.bounds.insetBy(dx:8,dy:8)
        // On the smallest window, a wide list cell may leave no room on
        // either side. Keep the actual click point free for the double click.
        var edge = anchor
        if anchor.maxY+5+size.height>frame.maxY && anchor.minY-5-size.height<frame.minY &&
            anchor.maxX+5+size.width>frame.maxX && anchor.minX-5-size.width<frame.minX {
            var x = anchor.midX
            if let event = NSApp.currentEvent,event.type == .leftMouseUp,event.window === host.window {
                let p = host.convert(event.locationInWindow,from:nil)
                if anchor.contains(p) { x = p.x }
            }
            edge = Rect(x:x-2,y:anchor.minY,width:4,height:anchor.height)
            size.width = min(size.width,floor(max(edge.minX-frame.minX,frame.maxX-edge.maxX)-5))
        }
        setFrameSize(size)
        let w = bounds.width,h = bounds.height
        let title = NSTextField(labelWithString:caption)
        title.font = .systemFont(ofSize:13,weight:.semibold); title.textColor = Ink.text
        title.frame = Rect(x:14,y:9,width:w-106,height:22); title.lineBreakMode = .byTruncatingTail
        addSubview(title); setAccessibilityLabel(caption)
        if let task,key != "title" {
            let x = title.frame.minX+ceil(title.intrinsicContentSize.width)+7
            if w-x>154 {
                let context = NSTextField(labelWithString:"#\(task.id) "+task.title)
                context.frame = Rect(x:x,y:10,width:w-x-89,height:20)
                context.font = .systemFont(ofSize:11.5); context.textColor = Ink.sub
                context.lineBreakMode = .byTruncatingTail; context.toolTip = task.title
                addSubview(context)
            }
        }
        let detail = button("详情",Rect(x:w-83,y:6,width:45,height:27)) { $0.details() }
        detail.toolTip = "打开完整卡片 · 也可以双击卡片"
        let close = button("",Rect(x:w-35,y:6,width:27,height:27),symbol:"xmark") { $0.host.closeQuick() }
        close.setAccessibilityLabel("关闭"); close.toolTip = "关闭  Esc"
        footer.font = .systemFont(ofSize:11.5)
        footer.textColor = Ink.sub; footer.lineBreakMode = .byTruncatingTail
        footer.frame = Rect(x:14,y:h-38,width:w-106,height:26)
        if ["title","progress","owner","phase","blocked"].contains(key) {
            input.frame = Rect(x:13,y:41,width:w-26,height:27)
            input.font = .systemFont(ofSize:13)
            input.delegate = self; input.usesSingleLineMode = true
            input.setAccessibilityLabel(caption)
            addSubview(input); initial = input
        }
        switch key {
        case "owner","phase":
            input.placeholderString = key == "owner" ? "输入姓名或拼音，回车选人":"查找或输入新名称"
            setupList(top:76,bottom:48,rowHeight:key == "owner" ? 34:33)
            if key == "owner" {
                let multi = button("多选",Rect(x:11,y:h-39,width:56,height:28),.selected) { panel in
                    panel.multiple = true; panel.updateMemberControls()
                }
                multi.identifier = NSUserInterfaceItemIdentifier("multiple")
                if !selected.isEmpty {
                    let clear = button("取消指派",Rect(x:76,y:h-39,width:75,height:28)) { $0.save(["owner":""]) }
                    clear.identifier = NSUserInterfaceItemIdentifier("unassign")
                }
                updateMemberControls()
            } else {
                if !selected.isEmpty {
                    button("清除",Rect(x:11,y:h-39,width:56,height:28)) { $0.save(["phase":""]) }
                }
                footer.frame = Rect(x:75,y:h-39,width:w-89,height:28)
                footer.alignment = .right
                footer.stringValue = "回车采用输入的名称"; addSubview(footer)
                filterChoices()
            }
        case "due":
            let now = host.board.today
            let calendar = MonthGrid(Rect(x:6,y:35,width:w-12,height:226),day:task?.due ?? now,
                                     calendar:task?.calendar(plan.calendar) ?? plan.calendar)
            calendar.showsToday = false
            calendar.change = { [weak self] in self?.dateFeedback() }
            calendar.done = { [weak self] in self?.confirm() }
            calendar.dismiss = { [weak self] in self?.host.closeQuick() }
            grid = calendar; initialDay = calendar.selected; addSubview(calendar); initial = calendar
            let step = floor((w-18)/(task?.due == nil ? 3:4))
            for (i,pair) in [("今天",now),("明天",now+1),("下周一",now.monday+7)].enumerated() {
                button(pair.0,Rect(x:11+CGFloat(i)*step,y:264,width:step-4,height:29),.selected) { panel in
                    panel.save(["due":pair.1.description])
                }
            }
            if task?.due != nil {
                button("清除",Rect(x:w-76,y:264,width:64,height:29)) { $0.save(["due":""]) }
            }
            dateFeedback()
        case "note":
            let scroll = NSScrollView(frame:Rect(x:13,y:40,width:w-26,height:93))
            scroll.hasVerticalScroller = true; scroll.borderType = .bezelBorder
            note.frame = Rect(origin:.zero,size:scroll.contentSize)
            note.isRichText = false; note.isVerticallyResizable = true; note.isHorizontallyResizable = false
            note.autoresizingMask = [.width]; note.textContainer?.widthTracksTextView = true
            note.textContainerInset = NSSize(width:5,height:4)
            note.font = .systemFont(ofSize:13); note.string = task?.note ?? ""
            note.delegate = self; note.allowsUndo = true; scroll.documentView = note
            addSubview(scroll); initial = note
            footer.stringValue = "↩ 换行    ⌘↩ 保存"
        case "progress":
            let value = task?.progress ?? 0
            input.stringValue = task?.unknownProgress == true ? "":String(value)
            input.placeholderString = "待估"
            input.frame.size.width = 76
            footer.frame = Rect(x:100,y:41,width:w-173,height:27)
            button("待估",Rect(x:w-68,y:41,width:56,height:27),.selected) { panel in
                panel.save(["progress":"0","status":"进行中"])
            }
            let slider = NSSlider(value:Double(value),minValue:0,maxValue:100,target:self,action:#selector(slide(_:)))
            slider.isContinuous = true; slider.setAccessibilityLabel("进度百分比")
            slider.frame = Rect(x:13,y:75,width:w-26,height:22); addSubview(slider)
            let step = floor((w-90)/5)
            for i in 0...4 {
                button("\(i*25)%",Rect(x:9+CGFloat(i)*step,y:h-41,width:step-4,height:30),.selected) { panel in
                    panel.save(["progress":String(i*25)])
                }
            }
        case "title":
            if let task { input.stringValue = task.title }
            input.placeholderString = task == nil ? "先写标题，其他内容可以稍后再填":"任务名称"
            let scope = prefill.first.map { key,value in
                if key=="status" || key.hasPrefix("field-") {
                    return plan.cardColumns(key).first { $0.key == value }?.title ?? lane.title
                }
                return host.fieldName(key)+" · "+(value.isEmpty ? "未填写":value)
            } ?? lane.title
            footer.stringValue = task == nil ? scope+" · 回车连续添加":"回车保存，Esc 取消"
            footer.toolTip = footer.stringValue
        case "blocked":
            input.stringValue = task?.blocked ?? ""
            input.placeholderString = "例如，等候样件"
            if task?.blocked != nil {
                button("解除受阻",Rect(x:10,y:h-40,width:80,height:30)) { $0.save(["blocked":""]) }
                footer.frame = Rect(x:95,y:h-40,width:w-185,height:30)
            } else { footer.stringValue = "保留当前进度" }
        default:
            let flag = key == "status" && task?.kanbanLane != .done
            setupList(top:38,bottom:flag ? 42:8,rowHeight:32)
            if flag {
                button(task?.blocked == nil ? "标记受阻":"修改或解除受阻",Rect(x:10,y:h-39,width:w-20,height:30),.selected) { panel in
                    if let task = panel.task { panel.host.quickEdit(task,field:"blocked",from:panel.host,rect:panel.anchor) }
                }
            }
            picker.reloadData()
        }
        if ["title","note","blocked","progress","due"].contains(key) {
            addSubview(footer)
            accept = button(task == nil ? "添加":"保存",Rect(x:w-81,y:h-41,width:68,height:31),.primary) { $0.confirm() }
            if key == "note" { accept?.keyEquivalent = "\r"; accept?.keyEquivalentModifierMask = .command }
            updateInput()
        }
        var x = min(max(frame.minX,anchor.minX-3),frame.maxX-w)
        var y = anchor.maxY+5
        if y+h > frame.maxY {
            if anchor.minY-5-h >= frame.minY { y = anchor.minY-5-h }
            else {
                y = max(frame.minY,min(frame.maxY-h,anchor.midY-h/2))
                if edge.maxX+5+w <= frame.maxX { x = edge.maxX+5 }
                else if edge.minX-5-w >= frame.minX { x = edge.minX-5-w }
            }
        }
        setFrameOrigin(Point(x:round(x),y:round(min(frame.maxY-h,max(frame.minY,y)))))
        host.quickPanel = self; host.addSubview(self)
        window?.makeFirstResponder(initial ?? self)
        if task == nil { input.currentEditor()?.selectedRange = NSRange(location:input.stringValue.utf16.count,length:0) }
        else if key=="title" || key=="progress" || key=="blocked" { input.selectText(nil) }
        if key=="note" { note.setSelectedRange(NSRange(location:note.string.utf16.count,length:0)) }
    }

    private func setupList(top:CGFloat,bottom:CGFloat,rowHeight:CGFloat) {
        let column = NSTableColumn(identifier:.init("cardOption"))
        viewport.frame = Rect(x:7,y:top,width:bounds.width-14,height:bounds.height-top-bottom)
        viewport.drawsBackground = false; viewport.hasVerticalScroller = true
        viewport.autohidesScrollers = true; viewport.scrollerStyle = .overlay
        picker.headerView = nil; picker.backgroundColor = .clear
        picker.focusRingType = .none; picker.selectionHighlightStyle = .none
        picker.intercellSpacing = .zero; picker.rowHeight = rowHeight
        picker.style = .plain; picker.usesAutomaticRowHeights = false
        picker.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        picker.addTableColumn(column); column.width = viewport.contentSize.width
        picker.frame = NSRect(origin:.zero,size:viewport.contentSize)
        picker.delegate = self; picker.dataSource = self; picker.target = self; picker.action = #selector(picked)
        viewport.documentView = picker; addSubview(viewport)
    }
    func numberOfRows(in tableView:NSTableView) -> Int { rows.count }
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int) -> NSView? {
        let reuse = NSUserInterfaceItemIdentifier("card-choice")
        let cell = tableView.makeView(withIdentifier:reuse,owner:nil) as? CardOptionCell ?? CardOptionCell()
        cell.identifier = reuse
        let rowValue = rows[row]
        cell.choice = rowValue
        cell.checked = !rowValue.adding && selected.contains(rowValue.value)
        cell.person = key=="owner" && !rowValue.adding && rowValue.enabled
        cell.multiple = multiple && rowValue.enabled
        cell.onPick = { [weak self] in self?.choose(row) }
        let label = [rowValue.title,rowValue.hint].filter { !$0.isEmpty }.joined(separator:"，")
        cell.setAccessibilityRole(.button)
        cell.setAccessibilityEnabled(rowValue.enabled)
        cell.setAccessibilityLabel(label+(cell.checked ? "，已选":""))
        cell.toolTip = label; cell.needsDisplay = true
        return cell
    }
    func tableView(_ tableView:NSTableView,shouldSelectRow row:Int) -> Bool { rows[row].enabled }
    func tableViewSelectionDidChange(_ notification:Notification) {
        picker.enumerateAvailableRowViews { row,_ in (row.view(atColumn:0) as? NSView)?.needsDisplay = true }
    }

    private func filterChoices() {
        let query = input.stringValue.clean
        let lower = query.lowercased().filter { !$0.isWhitespace }
        if key=="owner" {
            rows = people.compactMap { person in
                guard query.isEmpty || person.name.localizedCaseInsensitiveContains(query) ||
                    person.initials.contains(lower) || person.pinyin.contains(lower) else { return nil }
                return Option(value:person.name,title:person.name,hint:person.reason,
                              color:person.related>0 ? Ink.blue:Ink.sub)
            }
            if !query.parts.isEmpty && !people.contains(where:{ $0.name == query }) {
                let names = query.parts.joined(separator:"、")
                rows.append(Option(value:names,title:"添加「\(names)」",color:Ink.blue,adding:true))
            }
        } else {
            rows = phases.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }.map { Option(value:$0,title:$0) }
            if !query.isEmpty && !phases.contains(query) {
                rows.append(Option(value:query,title:"新增「\(query)」",color:Ink.blue,adding:true))
            }
        }
        if rows.isEmpty {
            rows = [Option(value:"",title:key=="owner" ? "输入姓名，添加第一位负责人":"输入名称，新建"+host.fieldName(key),enabled:false)]
        }
        if multiple {
            let action = query.isEmpty ? "完成":"选择"
            accept?.title = action; accept?.setAccessibilityLabel(action)
            accept?.isEnabled = query.isEmpty || rows.contains(where:\.enabled)
        }
        picker.deselectAll(nil)
        picker.reloadData()
        picker.scrollRowToVisible(0)
        if !query.isEmpty,let i = rows.firstIndex(where:{ $0.value == query && (key=="phase" || !$0.adding) }) {
            picker.selectRowIndexes(IndexSet(integer:i),byExtendingSelection:false); picker.scrollRowToVisible(i)
        }
    }
    private func updateMemberControls() {
        let w = bounds.width,h = bounds.height
        let controls = subviews.compactMap { $0 as? ActionButton }
        controls.first { $0.identifier?.rawValue == "multiple" }?.isHidden = multiple
        controls.first { $0.identifier?.rawValue == "unassign" }?.isHidden = multiple
        if footer.superview == nil { addSubview(footer) }
        if multiple {
            if accept == nil {
                accept = button("完成",Rect(x:w-81,y:h-39,width:68,height:29),.primary) { $0.confirm() }
                accept?.keyEquivalent = "\r"; accept?.keyEquivalentModifierMask = .command
                button("清空",Rect(x:9,y:h-39,width:50,height:29)) { panel in
                    panel.selected.removeAll()
                    panel.input.stringValue = ""
                    panel.updateMemberControls()
                }
            }
            footer.frame = Rect(x:65,y:h-38,width:w-153,height:26)
            footer.stringValue = selected.isEmpty ? "将取消指派":"已选 \(selected.count) 人 · "+selected.joined(separator:"、")
            footer.toolTip = selected.joined(separator:"、")
        } else if !people.isEmpty {
            let x:CGFloat = selected.isEmpty ? 73:155
            footer.frame = Rect(x:x,y:h-38,width:w-x-14,height:26)
            footer.alignment = .right
            footer.stringValue = "本项目 · \(people.count) 人"
            footer.toolTip = "先显示已选人员，再按相关任务、未完成数和参与次数推荐。"
        }
        filterChoices()
    }
    @objc private func picked() {
        let row = picker.clickedRow
        if rows.indices.contains(row) { choose(row) }
    }

    func choose(_ index:Int) {
        guard !composing else { return }
        let option = rows[index]
        guard option.enabled else { return }
        if key=="owner" {
            if multiple {
                if option.adding {
                    for name in option.value.parts where !selected.contains(name) {
                        if !people.contains(where:{ $0.name == name }) {
                            people.append(CardOwner(name:name,reason:"本次新增",related:0,open:0,selected:false,initials:"",pinyin:""))
                        }
                        selected.append(name)
                    }
                } else if let i = selected.firstIndex(of:option.value) { selected.remove(at:i) }
                else { selected.append(option.value) }
                let filtered = !input.stringValue.isEmpty
                input.stringValue = ""; updateMemberControls()
                if !filtered && rows.indices.contains(index) {
                    picker.selectRowIndexes(IndexSet(integer:index),byExtendingSelection:false)
                    picker.scrollRowToVisible(index)
                }
                window?.makeFirstResponder(input)
            } else {
                var seen = Set<String>()
                let names = option.value.parts.filter { seen.insert($0).inserted }
                save(["owner":names.joined(separator:"、")])
            }
        } else {
            if selected.contains(option.value) { host.closeQuick(); return }
            save([key:option.value])
        }
    }
    private func dateFeedback() {
        guard let grid else { return }
        footer.stringValue = grid.selected.description+" · "+grid.calendar.reason(grid.selected)
        footer.toolTip = "只设置目标交期，开始日期和预计完成日期保持不变。"
    }
    @objc private func slide(_ slider:NSSlider) {
        input.stringValue = String(Int(slider.doubleValue.rounded()))
        updateInput()
    }
    func controlTextDidChange(_ obj:Notification) {
        if (input.currentEditor() as? NSTextView)?.hasMarkedText() != true { updateInput() }
    }
    private var progressValue:String {
        input.cardProgressInput
    }
    private func updateInput() {
        let text = input.stringValue.clean
        switch key {
        case "owner","phase": filterChoices()
        case "progress":
            let value = Int(progressValue)
            let valid = text.isEmpty || (0...100).contains(value ?? -1)
            accept?.isEnabled = valid
            if !valid { footer.stringValue = "输入 0 到 100 的整数" }
            else if text.isEmpty { footer.stringValue = "待估 · 进行中" }
            else if let value {
                let state = host.app.plan.fields?.business.first { $0.id == task?.businessState }?.name
                let status = value==100 ? "已完成":state ?? (value==0 ? "待办":"进行中")
                footer.stringValue = "\(value)% · "+status
            }
            footer.textColor = valid ? Ink.sub:Ink.risk
            if valid { subviews.compactMap { $0 as? NSSlider }.first?.doubleValue = Double(value ?? 0) }
        case "title":
            let long = text.count>500
            accept?.isEnabled = !text.isEmpty && !long
            footer.stringValue = long ? "标题最多 500 个字":footer.toolTip ?? ""
            footer.textColor = long ? Ink.risk:Ink.sub
            if usesDraft { host.cardDraft = text.isEmpty ? nil:(input.stringValue,lane,prefill,position) }
        case "blocked": accept?.isEnabled = !text.isEmpty
        default: break
        }
    }

    private func moveChoice(_ direction:Int) {
        let valid = rows.indices.filter { rows[$0].enabled }
        guard !valid.isEmpty else { return }
        let current = valid.firstIndex(of:picker.selectedRow) ?? (direction>0 ? -1:0)
        let index = valid[(current+direction+valid.count)%valid.count]
        picker.selectRowIndexes(IndexSet(integer:index),byExtendingSelection:false)
        picker.scrollRowToVisible(index)
    }
    private func enter() {
        if key == "owner" || key == "phase" || !rows.isEmpty {
            if picker.selectedRow>=0 { choose(picker.selectedRow) }
            else if !input.stringValue.clean.isEmpty,let i = rows.firstIndex(where:\.enabled) { choose(i) }
            else if multiple { confirm() }
            return
        }
        confirm(again:task == nil)
    }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy commandSelector:Selector) -> Bool {
        if textView.hasMarkedText() { return false }
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)): host.closeQuick()
        case #selector(NSResponder.insertNewline(_:)): enter()
        case #selector(NSResponder.moveDown(_:)) where !rows.isEmpty: moveChoice(1)
        case #selector(NSResponder.moveUp(_:)) where !rows.isEmpty: moveChoice(-1)
        default: return false
        }
        return true
    }
    func textView(_ textView:NSTextView,doCommandBy commandSelector:Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)),!textView.hasMarkedText() {
            host.closeQuick(); return true
        }
        return false
    }
    override func keyDown(with event:NSEvent) {
        guard !composing else { return }
        switch event.keyCode {
        case 53: host.closeQuick()
        case 125,126: moveChoice(event.keyCode == 125 ? 1:-1)
        case 36,76: enter()
        default: break
        }
    }
    private var hasChanges:Bool {
        let value = input.stringValue
        guard let task else { return !value.clean.isEmpty }
        switch key {
        case "note": return note.string != task.note
        case "title": return value != task.title
        case "blocked": return value != (task.blocked ?? "")
        case "progress": return progressValue != (task.unknownProgress ? "":String(task.progress))
        case "owner": return multiple && selected != task.owner.parts
        case "due": return grid?.selected != initialDay
        default: return false
        }
    }
    func finish(saving:Bool) -> Bool {
        guard !composing else { return false }
        if task == nil && !usesDraft && hasChanges && !saving {
            footer.stringValue = "回车添加，Esc 放弃本张"
            footer.textColor = Ink.warn
            host.board.flash("这张卡还没添加。按回车添加，或按 Esc 放弃这张卡。")
            return false
        }
        if hasChanges && (task != nil || saving) {
            if key == "owner" { save(["owner":selected.joined(separator:"、")]) }
            else { confirm() }
            if host.quickPanel === self {
                if accept?.isEnabled != true { host.board.flash("这处修改还没保存，请检查输入或按 Esc 取消。") }
                return false
            }
        } else {
            if task == nil && usesDraft { updateInput() }
            host.closeQuick()
        }
        return true
    }
    func confirm(again:Bool = false) {
        guard !composing else { return }
        if key == "title" || key == "progress" || key == "blocked" { updateInput() }
        guard accept?.isEnabled == true else { return }
        switch key {
        case "owner":
            if input.stringValue.clean.isEmpty { save(["owner":selected.joined(separator:"、")]) }
            else if let i = picker.selectedRow >= 0 ? picker.selectedRow:rows.firstIndex(where:\.enabled) { choose(i) }
        case "due": if let grid { save(["due":grid.selected.description]) }
        case "note": save(["note":note.string])
        case "progress":
            if progressValue.isEmpty { save(["status":"进行中","progress":"0"]) }
            else { save(["progress":progressValue]) }
        default: save([key:input.stringValue.clean],again:again)
        }
    }

    private func save(_ fields:Fields,again:Bool = false) {
        let edits = prefill.merging(fields) { _,new in new }
        if host.commit(task,to:lane,fields:edits,position:position) {
            host.closeQuick()
            if task == nil {
                if usesDraft { host.cardDraft = nil }
                if again {
                    let next = position.map { CardWorkspace.Position(x:$0.x,y:$0.y+191) }
                    host.quickAdd(in:lane,from:host,rect:anchor,prefill:prefill,position:next)
                }
            }
        } else if key == "progress",host.blockedBy != nil,edits["progress"] == progressValue {
            refusedValue = input.stringValue
        }
    }
    private func details() {
        guard !composing else { return }
        var edits = prefill
        if key=="title" || key=="blocked" { edits[key] = input.stringValue }
        if key=="note" { edits[key] = note.string }
        if key=="owner" && multiple { edits[key] = selected.joined(separator:"、") }
        if key=="phase" && !input.stringValue.clean.isEmpty { edits[key] = input.stringValue.clean }
        if key=="progress" { edits[key] = input.stringValue }
        if let grid,grid.selected != initialDay { edits["due"] = grid.selected.description }
        host.editDetails(task,in:lane,prefill:edits,position:position)
    }
}

private final class CardOptionCell:NSTableCellView {
    var choice:CardQuickPanel.Option!
    var onPick:(()->Void)?
    var checked = false,person = false,multiple = false
    private var hovered = false
    private var tracking:NSTrackingArea?
    override var isFlipped:Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.mouseEnteredAndExited,.inVisibleRect],owner:self)
        addTrackingArea(area); tracking = area
    }
    override func mouseEntered(with event:NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event:NSEvent) { hovered = false; needsDisplay = true }
    // Keep the field editor active. Focusing the table consumes the first click
    // in a search result and interrupts consecutive multi-selection.
    override func mouseDown(with event:NSEvent) {}
    override func mouseUp(with event:NSEvent) {
        if bounds.contains(convert(event.locationInWindow,from:nil)) { onPick?() }
    }
    override func accessibilityPerformPress() -> Bool {
        guard choice.enabled else { return false }
        onPick?(); return true
    }
    override func prepareForReuse() { super.prepareForReuse(); hovered = false }
    override func draw(_ dirtyRect:Rect) {
        let chosen = (superview as? NSTableRowView)?.isSelected == true
        if choice.enabled && (hovered || chosen) { box(bounds.insetBy(dx:0,dy:1),Ink.focus,6) }
        let y = bounds.midY
        var x:CGFloat = 9
        if person {
            let chip = Rect(x:8,y:y-11,width:22,height:22)
            box(chip,Ink.stage,11)
            label(String(choice.title.prefix(1)),chip,11,Ink.blue,.semibold,.center)
            x = 38
        } else if choice.adding {
            icon("plus",x+7,y,12,Ink.blue); x += 21
        } else if let color = choice.color {
            box(Rect(x:x,y:y-4,width:8,height:8),color,4); x += 18
        }
        let end = bounds.width-29
        let hintWidth:CGFloat = choice.hint.isEmpty ? 0:min(142,ceil((choice.hint as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:11.5)]).width)+6)
        let color = !choice.enabled ? Ink.faint:choice.adding || checked ? Ink.blue:Ink.text
        label(choice.title,Rect(x:x,y:0,width:end-x-hintWidth,height:bounds.height),13,color,.medium)
        if !choice.hint.isEmpty {
            label(choice.hint,Rect(x:end-hintWidth,y:0,width:hintWidth,height:bounds.height),11.5,choice.color ?? Ink.sub,.regular,.right)
        }
        if multiple && !choice.adding { icon(checked ? "checkmark.square.fill":"square",bounds.width-15,y,14,checked ? Ink.blue:Ink.faint) }
        else if checked { icon("checkmark",bounds.width-15,y,12,Ink.blue) }
    }
}
