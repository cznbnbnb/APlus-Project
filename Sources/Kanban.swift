import Cocoa

extension KanbanLane {
    var color:NSColor {
        switch self { case .todo: return Ink.sub; case .doing: return Ink.blue; case .done: return Ink.done }
    }
}

extension Board {
    func showKanban(_ visible:Bool) {
        guard visible != (kanban != nil) else { return }
        if visible {
            guard plan.agile, app.trial == nil, review == nil, presentation == nil else { return }
            endFeedback()
            hidePredecessors()
            finder?.panel.close()
            search?.removeFromSuperview(); search = nil
            pickedLine = nil; axisFocused = false
            let view = KanbanView(self)
            kanban = view
            addSubview(view)
            view.reload()
            if let selected { view.focus(selected) }
        } else {
            kanban?.removeFromSuperview()
            kanban = nil
            if !query.isEmpty { find(); search?.stringValue = query }
        }
        controls.removeAll()
        window?.makeFirstResponder(self)
        needsLayout = true; needsDisplay = true
    }
}

// A view of the same tasks. A card edit goes through the normal project commit and undo stack.
final class KanbanView:NSView, NSSearchFieldDelegate {
    unowned let board:Board
    var app:Planner { board.app }
    let search = NSSearchField()
    var lists = [KanbanCards]()
    private var scrolls = [NSScrollView]()
    private var buttons = [ActionButton]()
    var target:KanbanLane? { didSet { if oldValue != target { needsDisplay = true } } }
    private let hint = NSTextField(labelWithString:"")
    private var completion = 0
    override var isFlipped:Bool { true }
    var columnWidth:CGFloat { floor((bounds.width-56)/3) }
    func columnFrame(_ index:Int) -> Rect {
        Rect(x:16+CGFloat(index)*(columnWidth+12),y:60,width:columnWidth,height:max(50,bounds.height-96))
    }
    init(_ board:Board) {
        self.board = board
        super.init(frame:Rect(x:0,y:57,width:board.bounds.width,height:max(0,board.bounds.height-57)))
        setAccessibilityLabel("敏捷看板")
        for (name,symbol,key) in [("新增卡片","plus","add"),("","arrow.uturn.backward","undo"),("","arrow.uturn.forward","redo"),
                                  ("看板","rectangle.split.3x1","kanban"),("表格","tablecells","table"),("甘特图","chart.bar.xaxis","chart")] {
            let b = ActionButton(name,symbol,key == "add" ? .primary:key == "kanban" ? .selected:.quiet) { [weak self] in
                guard let self else { return }
                self.window?.makeFirstResponder(self.board)
                self.app.command(key)
            }
            b.toolTip = key == "undo" ? "撤销  ⌘Z":key == "redo" ? "重做  ⇧⌘Z":name
            b.setAccessibilityLabel(b.toolTip)
            buttons.append(b); addSubview(b)
        }
        search.placeholderString = "搜索卡片、负责人或迭代"
        search.setAccessibilityLabel("搜索卡片")
        search.delegate = self
        addSubview(search)
        for lane in KanbanLane.allCases {
            let scroll = NSScrollView()
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.drawsBackground = false
            scroll.scrollerStyle = .overlay
            let cards = KanbanCards(self,lane)
            scroll.documentView = cards
            lists.append(cards); scrolls.append(scroll); addSubview(scroll)
            let plus = ActionButton("","plus") { [weak self] in self?.edit(in:lane) }
            plus.toolTip = "在「\(lane.title)」新增卡片"
            plus.setAccessibilityLabel(plus.toolTip)
            buttons.append(plus); addSubview(plus)
        }
        hint.isHidden = true; hint.isBordered = true; hint.drawsBackground = true
        hint.backgroundColor = Ink.paper; hint.textColor = Ink.blue
        hint.lineBreakMode = .byTruncatingTail; hint.font = .systemFont(ofSize:13,weight:.medium)
        addSubview(hint)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        let w = bounds.width
        let small = w < 776
        buttons[0].frame = Rect(x:16,y:12,width:106,height:32)
        buttons[1].frame = Rect(x:132,y:12,width:32,height:32)
        buttons[2].frame = Rect(x:166,y:12,width:32,height:32)
        let widths:[CGFloat] = small ? [34,34,34]:[78,78,92]
        var x = w-16-widths.reduce(0,+)-8
        search.frame = Rect(x:210,y:15,width:min(252,max(54,x-220)),height:26)
        search.isHidden = x < 274
        for (i,size) in widths.enumerated() {
            let b = buttons[3+i]
            b.title = small ? "":b.toolTip!
            b.frame = Rect(x:x,y:12,width:size,height:32)
            x += size+4
        }
        for i in lists.indices {
            let r = columnFrame(i)
            buttons[i+6].frame = Rect(x:r.maxX-39,y:r.minY+8,width:30,height:28)
            scrolls[i].frame = Rect(x:r.minX+5,y:r.minY+43,width:r.width-10,height:r.height-49)
            let size = scrolls[i].contentSize
            lists[i].setFrameSize(NSSize(width:size.width,height:max(size.height,CGFloat(lists[i].tasks.count)*KanbanCards.step+4)))
        }
    }
    func controlTextDidChange(_ notification:Notification) {
        if (search.currentEditor() as? NSTextView)?.hasMarkedText() != true { searchChanged() }
    }
    func searchChanged() {
        reload()
        for list in lists { list.scroll(.zero) }
        if board.selected != nil && selectedCard == nil { board.select(nil,reveal:false) }
    }
    var selectedCard:Task? {
        guard let task = board.chosen else { return nil }
        return search.stringValue.isEmpty || lists.contains(where:{ $0.tasks.contains { $0.id == task.id } }) ? task:nil
    }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy commandSelector:Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            search.stringValue = ""; searchChanged()
            window?.makeFirstResponder(board)
        case #selector(NSResponder.insertNewline(_:)):
            if let task = lists.lazy.compactMap({ $0.tasks.first }).first { focus(task.id) }
        default: return false
        }
        return true
    }
    func reload() {
        let query = search.stringValue.clean
        let tasks = app.plan.tasks
        var visible = [KanbanLane:[Task]]()
        completion = 0
        for t in tasks {
            if t.kanbanLane == .done { completion += 1 }
            if query.isEmpty || [t.title,t.phase,t.owner,t.note].contains(where:{ $0.localizedCaseInsensitiveContains(query) }) {
                visible[t.kanbanLane,default:[]].append(t)
            }
        }
        for list in lists {
            list.tasks = visible[list.lane] ?? []
            list.needsDisplay = true
        }
        updateHistoryButtons()
        needsLayout = true; needsDisplay = true
    }
    func updateHistoryButtons() {
        buttons[1].isEnabled = !app.past.isEmpty
        buttons[2].isEnabled = !app.future.isEmpty
    }
    override func draw(_ dirtyRect:Rect) {
        box(bounds,Ink.paper)
        line(0,51,bounds.width,51,Ink.rule)
        let count = app.plan.tasks.count
        let progress = buttons[3].frame.minX - 164
        if count>0 && progress > search.frame.maxX+18 {
            let w:CGFloat = 74
            box(Rect(x:progress,y:25,width:w,height:6),Ink.stage,3)
            box(Rect(x:progress,y:25,width:w*CGFloat(completion)/CGFloat(count),height:6),Ink.done,3)
            label("\(completion)/\(count)",Rect(x:progress+w+8,y:18,width:78,height:20),11,Ink.sub,.medium,.left,digits:true)
        }
        for (i,list) in lists.enumerated() {
            let r = columnFrame(i), lane = list.lane
            let over = target == lane
            box(r,over ? lane.color:Ink.rail,11)
            if over { box(r.insetBy(dx:2,dy:2),Ink.focus,10) }
            let compact = r.width < 162
            let x = r.minX+(compact ? 10:37), y = r.minY+22
            if !compact { icon(["circle","circle.lefthalf.filled","checkmark.circle.fill"][i],x-16,y,14,lane.color) }
            label(lane.title,Rect(x:x,y:y-11,width:55,height:22),14,Ink.text,.semibold)
            let badge = Rect(x:x+(i == 0 ? 38:53),y:y-10,width:CGFloat(max(27,13+8*String(list.tasks.count).count)),height:20)
            if badge.maxX < r.maxX-37 {
                box(badge,Ink.paper,7)
                label(String(list.tasks.count),badge,11.5,lane.color,.semibold,.center,digits:true)
            }
        }
        let message = board.notification.isEmpty ? "点卡片编辑，拖到另一列更新状态。需要安排日期时切到表格或甘特图。":board.notification
        label(message,Rect(x:18,y:bounds.height-31,width:bounds.width-36,height:24),11.5,Ink.sub)
    }
    override func mouseDown(with event:NSEvent) { window?.makeFirstResponder(board) }
    func lane(at p:Point) -> KanbanLane? {
        lists.indices.first(where:{ columnFrame($0).contains(p) }).map { lists[$0].lane }
    }
    func drag(_ task:Task?,at p:Point) {
        hint.isHidden = task == nil
        let destination = lane(at:p)
        target = task == nil || destination == task?.kanbanLane ? nil:destination
        if let task {
            hint.stringValue = "  "+task.title
            hint.frame = Rect(x:min(p.x+9,bounds.width-207),y:p.y+7,width:200,height:26)
        }
    }
    func focus(_ id:Int,reveal:Bool = true) {
        board.select(id,reveal:false)
        layoutSubtreeIfNeeded()
        for list in lists {
            if reveal,let i = list.tasks.firstIndex(where:{ $0.id == id }) { list.scrollToVisible(list.rect(i)) }
            list.needsDisplay = true
        }
        window?.makeFirstResponder(board)
    }
    @discardableResult
    func commit(_ task:Task?,to lane:KanbanLane,fields:Fields = [:]) -> Bool {
        var edits = fields
        if task?.kanbanLane != lane {
            if let actual = task?.actual {
                guard app.confirmRemoval("重新打开这张卡片？","这将清除实际完工日 \(actual)。","重新打开") else { return false }
                edits["actual"] = "auto"
            }
            edits["status"] = lane.rawValue
        }
        if !edits.isEmpty {
            guard app.change(task == nil ? "add":"update",id:task?.id,fields:edits) else { return false }
        }
        let id = task?.id ?? app.plan.nextId-1
        if !search.stringValue.isEmpty && !lists.contains(where:{ $0.tasks.contains { $0.id == id } }) {
            search.stringValue = ""; reload()
        }
        focus(id)
        return true
    }
    func edit(_ task:Task? = nil,in lane:KanbanLane = .todo) {
        let f = Form(task == nil ? "新增卡片":"编辑卡片",339,width:500,accept:task == nil ? "添加":"保存")
        defer { f.dispose() }
        let title = f.input("任务名称",task?.title ?? "",22,16,456,placeholder:"例如，确认样机试用反馈")
        let owner = f.input("负责人",task?.owner ?? "",22,77,212,placeholder:"可稍后指派")
        f.caption("状态",250,77,228)
        let status = f.pick(KanbanLane.allCases.map(\.title),247,96,233)
        status.selectItem(withTitle:(task?.kanbanLane ?? lane).title)
        let phase = f.input("迭代或阶段",task?.phase ?? "",22,137,456,placeholder:"可选，例如「第一轮试用」")
        phase.isEnabled = task?.parentId == nil
        f.caption("备注",22,197,400)
        let sc = NSScrollView(frame:Rect(x:22,y:218,width:456,height:57))
        sc.hasVerticalScroller = true; sc.borderType = .bezelBorder
        let note = NSTextView(frame:Rect(origin:.zero,size:sc.contentSize))
        note.isRichText = false; note.isVerticallyResizable = true; note.isHorizontallyResizable = false
        note.autoresizingMask = [.width]; note.textContainer?.widthTracksTextView = true
        note.font = .systemFont(ofSize:13); note.string = task?.note ?? ""
        note.allowsUndo = true; sc.documentView = note; f.addSubview(sc)
        var deleting = false
        if task != nil {
            f.button("删除卡片",18,293,94) {
                deleting = true
                NSApp.stopModal(withCode:.cancel)
            }.contentTintColor = Ink.risk
        }
        f.textChanged = { [weak f] in f?.ok.isEnabled = !title.stringValue.clean.isEmpty }
        for field in [title,owner,phase] {
            f.onChange(field) { [weak f] in f?.ok.performClick(nil) }
        }
        f.textChanged?()
        while f.run() {
            let edits = ["title":title.stringValue,"owner":owner.stringValue,"phase":phase.stringValue,"note":note.string]
            if commit(task,to:KanbanLane.allCases[status.indexOfSelectedItem],fields:edits) { break }
        }
        if deleting,let task {
            board.select(task.id,reveal:false)
            app.remove()
        }
    }
    func cancel() {
        if lists.contains(where:{ $0.picked != nil }) {
            for list in lists { list.picked = nil }
            drag(nil,at:.zero)
        } else if !search.stringValue.isEmpty {
            search.stringValue = ""; searchChanged()
        }
    }
    func key(_ event:NSEvent) {
        if event.keyCode == 53 { cancel(); return }
        guard !lists.contains(where:{ $0.picked != nil }) else { return }
        let selected = board.chosen
        let column = lists.firstIndex { $0.lane == selected?.kanbanLane }
        let row = column.flatMap { lists[$0].tasks.firstIndex { $0.id == selected?.id } }
        switch event.keyCode {
        case 36,76,49:
            if event.isARepeat { return }
            if row != nil,!event.modifierFlags.contains(.command) { edit(selected) } else { edit() }
        case 51,117:
            if row != nil && !event.isARepeat { app.remove() }
        case 123...126:
            guard let column,let row else {
                if let task = lists.lazy.compactMap({ $0.tasks.first }).first { focus(task.id) }
                return
            }
            let direction = [123,126].contains(event.keyCode) ? -1:1
            if [125,126].contains(event.keyCode) {
                let tasks = lists[column].tasks
                if tasks.indices.contains(row+direction) { focus(tasks[row+direction].id) }
            } else {
                var next = column+direction
                while lists.indices.contains(next) {
                    let tasks = lists[next].tasks
                    if !tasks.isEmpty { focus(tasks[min(row,tasks.count-1)].id); break }
                    next += direction
                }
            }
        default: break
        }
    }
}

final class KanbanCards:NSView {
    static let step:CGFloat = 108
    unowned let view:KanbanView
    let lane:KanbanLane
    var tasks = [Task]()
    fileprivate var picked:(task:Task,start:Point)?
    private var dragging = false
    override var isFlipped:Bool { true }
    init(_ view:KanbanView,_ lane:KanbanLane) {
        self.view = view; self.lane = lane
        super.init(frame:.zero)
        setAccessibilityLabel(lane.title)
    }
    required init?(coder:NSCoder) { fatalError() }
    func rect(_ index:Int) -> Rect {
        Rect(x:6,y:CGFloat(index)*Self.step+2,width:bounds.width-12,height:Self.step-10)
    }
    func actionRect(_ card:Rect) -> Rect {
        let compact = card.width < 180
        return Rect(x:card.maxX-(compact ? 50:72),y:card.minY+65,width:compact ? 42:59,height:23)
    }
    override func draw(_ dirtyRect:Rect) {
        if tasks.isEmpty {
            let tips = ["点击这里添加第一个待办","开始时，把待办拖到这里","完成的任务会留在这里"]
            let tip = view.search.stringValue.isEmpty ? tips[KanbanLane.allCases.firstIndex(of:lane)!]:"没有匹配的卡片"
            let r = rect(0)
            box(r,Ink.paper.withAlphaComponent(0.58),9)
            icon(view.search.stringValue.isEmpty ? "plus.circle":"magnifyingglass",r.midX,r.minY+31,19,lane.color)
            label(tip,Rect(x:r.minX+5,y:r.minY+50,width:r.width-10,height:24),12,Ink.sub,.regular,.center)
            return
        }
        let visible = dirtyRect.intersection(visibleRect)
        guard !visible.isEmpty else { return }
        let first = min(tasks.count,max(0,Int(visible.minY/Self.step)))
        let end = max(first,min(tasks.count,Int(visible.maxY/Self.step)+1))
        for i in first..<end {
            let t = tasks[i], r = rect(i), x = r.minX+14, y = r.minY
            let selected = view.board.selected == t.id
            box(r,selected ? lane.color:Ink.rule,9)
            box(r.insetBy(dx:selected ? 1.5:1,dy:selected ? 1.5:1),Ink.paper,8)
            label(t.title,Rect(x:x,y:y+11,width:r.width-28,height:22),14,Ink.text,.semibold)
            let detail = [t.phase,t.note].filter { !$0.isEmpty }.joined(separator:"  ·  ")
            let subtitle = t.blocked.map { "受阻 · "+$0 } ?? (detail.isEmpty ? "任务 #\(t.id)":detail)
            label(subtitle,Rect(x:x,y:y+37,width:r.width-28,height:19),12,t.blocked != nil ? Ink.warn:Ink.sub)
            let next = lane == .todo ? "开始":lane == .doing ? "完成":"重开"
            let action = actionRect(r)
            let estimated = t.progress > 0 && t.progress < 100
            if estimated {
                label(t.progressText,Rect(x:action.minX-44,y:action.minY,width:36,height:23),11.5,Ink.blue,.medium,.right,digits:true)
            }
            let chip = Rect(x:x,y:y+66,width:22,height:22)
            let ownerEnd = action.minX-(estimated ? 50:8)
            if ownerEnd >= chip.maxX {
                box(chip,Ink.stage,11)
                if t.owner.isEmpty { icon("person",chip.midX,chip.midY,10,Ink.sub) }
                else { label(String(t.owner.prefix(1)),chip,11,Ink.sub,.medium,.center) }
                label(t.owner.isEmpty ? "未指派":t.owner,Rect(x:x+29,y:y+65,width:ownerEnd-x-29,height:24),11.5,Ink.sub)
            }
            box(action,lane == .doing ? Ink.mint:lane == .todo ? Ink.focus:Ink.stage,6)
            label(next,action,11.5,lane == .doing ? Ink.done:lane == .todo ? Ink.blue:Ink.sub,.medium,.center)
        }
    }
    override func mouseDown(with event:NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        window?.makeFirstResponder(view.board)
        if tasks.isEmpty && view.search.stringValue.isEmpty && rect(0).contains(p) { view.edit(in:lane); return }
        let i = Int(p.y/Self.step)
        guard tasks.indices.contains(i),rect(i).contains(p) else { return }
        picked = (tasks[i],p); dragging = false
        view.focus(tasks[i].id,reveal:false)
    }
    override func mouseDragged(with event:NSEvent) {
        guard let picked else { return }
        let p = convert(event.locationInWindow,from:nil)
        if !dragging && hypot(p.x-picked.start.x,p.y-picked.start.y)<5 { return }
        dragging = true
        view.drag(picked.task,at:view.convert(event.locationInWindow,from:nil))
    }
    override func mouseUp(with event:NSEvent) {
        guard let picked else { return }
        self.picked = nil
        let t = picked.task
        if dragging {
            let lane = view.lane(at:view.convert(event.locationInWindow,from:nil))
            view.drag(nil,at:.zero)
            if let lane, lane != self.lane { view.commit(t,to:lane) }
        } else {
            let r = rect(Int(picked.start.y/Self.step))
            guard r.contains(convert(event.locationInWindow,from:nil)) else { return }
            if actionRect(r).contains(picked.start) {
                view.commit(t,to:lane == .doing ? .done:.doing)
            } else { view.edit(t) }
        }
    }
}
