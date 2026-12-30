import Cocoa

extension KanbanView {
    func detachPair() {
        guard let pair else { return }
        pair.rememberScroll()
        pair.removeFromSuperview()
        self.pair = nil
        reload()
    }
}

// One project controller owns the selection, task data, edits, undo and filter.
// Panes keep their own geometry, scrollers and transient pointer gestures.
final class PairedWorkspace:NSView {
    unowned let host:KanbanView
    var choice:ViewPair
    var members = [WorkspaceMember]()
    weak var activePane:WorkspaceMember?
    var divider = Rect.zero
    private var initialRatio:Double?
    override var isFlipped:Bool { true }
    var vertical:Bool { choice.stacked || bounds.width < 620 && bounds.height >= 308 }
    var extent:CGFloat { max(1,(vertical ? bounds.height:bounds.width)-10) }
    var minimum:CGFloat { min(extent/2,vertical ? 128:276) }
    init(_ host:KanbanView,_ choice:ViewPair) {
        self.host = host; self.choice = choice
        super.init(frame:host.bounds)
        for part in [choice.first,choice.second] {
            let view = WorkspaceMember(self,part)
            if let grid = view.grid,let origin = host.board.gridOrigins[choice.id.uuidString+part.rawValue] {
                grid.scrollX = origin.x; grid.scrollY = origin.y; grid.zoom = origin.zoom; grid.chartScroll = origin.pan
            }
            members.append(view); addSubview(view)
        }
        setAccessibilityLabel(choice.title)
    }
    required init?(coder:NSCoder) { fatalError() }
    func contains(_ part:ViewPair.Part) -> Bool { members.contains { $0.part==part } }
    func finishEditing(cancel:Bool = false) -> Bool {
        for pane in members where pane.grid?.finishEdit(cancel:cancel)==false { return false }
        return true
    }
    func rememberScroll() {
        for pane in members {
            pane.cards?.rememberScroll()
            if let grid = pane.grid {
                host.board.gridOrigins[choice.id.uuidString+pane.part.rawValue] = (grid.scrollX,grid.scrollY,grid.chartScroll,grid.zoom)
            }
        }
    }
    // In a horizontal table/timeline pair both canvases share a row height.
    // Update the peer directly, without replaying its pointer or wheel event.
    func alignRows(from source:Board,disclosure:Bool = false) {
        guard !vertical else { return }
        for pane in members {
            guard let peer = pane.grid,peer !== source else { continue }
            if disclosure {
                peer.collapsed = source.collapsed; peer.folded = source.folded
                peer.refreshDisclosure(hold:false)
            }
            let y = min(peer.maxY,source.scrollY)
            if peer.scrollY != y {
                peer.scrollY = y; peer.vertical.update(y,peer.bodyH,peer.maxY)
                peer.needsDisplay = true
            }
        }
    }
    func previewRows(from source:Board) {
        for member in members {
            guard let peer = member.grid,peer !== source else { continue }
            peer.projected = source.projected
            peer.proposed = source.proposed
            peer.projectedSchedule = source.projectedSchedule
            peer.projectedGroups = source.projectedGroups
            peer.needsDisplay = true
        }
    }
    func reload(resetColumns:Bool) {
        for pane in members {
            if let cards = pane.cards {
                cards.search.stringValue = host.query.text
                cards.closeQuick()
                cards.resultIDs = host.resultIDs
                cards.columns = host.columns
                cards.inProgress = host.inProgress
                if resetColumns {
                    cards.firstColumn = 0
                    if cards.mode=="board",host.hasConditions,let i = cards.columns.firstIndex(where:{!$0.ids.isEmpty}),i>=cards.pageSize {
                        cards.firstColumn = i
                    }
                    for list in cards.lists { list.scroll(.zero) }
                    cards.canvas?.scroll(.zero)
                }
                cards.populate()
                cards.needsDisplay = true
            }
            if let grid = pane.grid {
                grid.today = host.board.today
                grid.lens = host.hasConditions ? .cards(Set(host.resultIDs)):nil
                grid.refresh(revealing:host.board.selection)
                grid.needsLayout = true
            }
            pane.needsLayout = true
        }
        syncSelection(from:host.board)
        needsLayout = true
    }
    func syncSelection(from source:Board) {
        let root = host.board
        if source !== root {
            activePane = members.first { $0.grid === source }
            root.selected = source.selected
            root.selection = source.selection
            root.anchor = source.anchor
            root.column = source.column
        }
        for pane in members {
            if let grid = pane.grid,grid !== source {
                if let id = root.selected,grid.indices[id] == nil,grid.browsing,host.resultIDs.contains(id) {
                    grid.refresh(revealing:[id])
                }
                grid.selected = root.selected
                grid.selection = root.selection
                grid.anchor = root.anchor
                if let id = root.selected,let row = grid.indices[id],grid.bodyH>0 {
                    if grid.y(row)<grid.body { grid.scrollY += grid.y(row)-grid.body }
                    else if grid.y(row)+grid.rowH>grid.body+grid.bodyH { grid.scrollY += grid.y(row)+grid.rowH-grid.body-grid.bodyH }
                    grid.clamp()
                }
                grid.needsDisplay = true
            }
            if let cards = pane.cards {
                for list in cards.lists { list.needsDisplay = true }
                cards.canvas?.needsDisplay = true
            }
        }
        host.needsDisplay = true
        if source !== root,let id = root.selected { reveal(id) }
    }
    func reveal(_ id:Int,excluding source:KanbanView? = nil) {
        for pane in members {
            guard let card = pane.cards,card !== source else { continue }
            if card.mode == "calendar",let due = card.task(id)?.due,(due<card.week || due>=card.week+14) {
                card.week = due.monday; card.canvas?.refresh()
            }
            if card.mode == "board", !card.lists.contains(where:{$0.tasks.contains { $0.id==id }}),
               let column = card.columns.firstIndex(where:{$0.ids.contains(id)}) {
                card.firstColumn = column; card.populate(); pane.needsLayout = true
            }
            card.layoutSubtreeIfNeeded()
            for list in card.lists {
                if let index = list.tasks.firstIndex(where:{$0.id==id}) { list.scrollToVisible(list.rect(index)) }
            }
            card.canvas?.reveal(id)
        }
    }
    func swapSides() {
        guard host.finishQuick() else { return }
        choice.swap(); members.swapAt(0,1)
        save()
    }
    func rotate() {
        guard host.finishQuick() else { return }
        choice.stacked.toggle()
        save()
    }
    func resize(_ proportion:Double) {
        choice.ratio = max(0.15,min(0.85,proportion))
        save()
    }
    private func save() {
        if host.board.keepPair(choice) { host.needsLayout = true }
        needsLayout = true; needsDisplay = true
    }
    override func layout() {
        super.layout()
        let split = round(max(minimum,min(extent-minimum,extent*choice.ratio)))
        if vertical {
            members[0].frame = Rect(x:0,y:0,width:bounds.width,height:split)
            divider = Rect(x:0,y:split,width:bounds.width,height:10)
            members[1].frame = Rect(x:0,y:divider.maxY,width:bounds.width,height:max(0,extent-split))
        } else {
            members[0].frame = Rect(x:0,y:0,width:split,height:bounds.height)
            divider = Rect(x:split,y:0,width:10,height:bounds.height)
            members[1].frame = Rect(x:divider.maxX,y:0,width:max(0,extent-split),height:bounds.height)
        }
        window?.invalidateCursorRects(for:self)
        needsDisplay = true
    }
    override func resetCursorRects() {
        addCursorRect(divider,cursor:vertical ? .resizeUpDown:.resizeLeftRight)
    }
    override func draw(_ dirtyRect:NSRect) {
        box(divider,Ink.rail)
        let color = initialRatio == nil ? Ink.line:Ink.blue
        if vertical { box(Rect(x:divider.midX-17,y:divider.midY-1.5,width:34,height:3),color,1.5) }
        else { box(Rect(x:divider.midX-1.5,y:divider.midY-17,width:3,height:34),color,1.5) }
    }
    override func mouseDown(with event:NSEvent) {
        guard divider.contains(convert(event.locationInWindow,from:nil)),host.finishQuick() else { return }
        if event.clickCount==2 { resize(0.5); return }
        initialRatio = choice.ratio
        window?.makeFirstResponder(self); needsDisplay = true
    }
    override var acceptsFirstResponder:Bool { true }
    override func mouseDragged(with event:NSEvent) {
        guard initialRatio != nil else { return }
        let p = convert(event.locationInWindow,from:nil)
        choice.ratio = max(0.15,min(0.85,max(minimum,min(extent-minimum,(vertical ? p.y:p.x)-5))/extent))
        needsLayout = true
    }
    override func mouseUp(with event:NSEvent) {
        guard initialRatio != nil else { return }
        initialRatio = nil; save(); window?.makeFirstResponder(host.board)
    }
    override func cancelOperation(_ sender:Any?) {
        if let initialRatio {
            choice.ratio = initialRatio; self.initialRatio = nil
            needsLayout = true; window?.makeFirstResponder(host.board)
        }
    }
}

final class WorkspaceMember:NSView {
    unowned let parent:PairedWorkspace
    let part:ViewPair.Part
    let cards:KanbanView?
    let grid:Board?
    let title:ActionButton
    let expand = ActionButton("","arrow.up.left.and.arrow.down.right") {}
    private var buttons = [ActionButton]()
    override var isFlipped:Bool { true }
    init(_ parent:PairedWorkspace,_ part:ViewPair.Part) {
        self.parent = parent; self.part = part
        title = ActionButton(part.name,"chevron.down") {}
        if part == .table || part == .timeline {
            grid = Board(parent,part:part); cards = nil
        } else {
            grid = nil; cards = KanbanView(parent.host.board,paneMode:part.rawValue)
        }
        super.init(frame:.zero)
        if #available(macOS 14,*) { clipsToBounds = true }
        setAccessibilityLabel(part.name+"窗格")
        addSubview((cards as NSView?) ?? grid!)
        title.toolTip = "更换这块视图"
        title.actionHandler = { [weak self] in self?.changePart() }
        expand.toolTip = "单独打开"+part.name+"，可在左上角回到组合"
        expand.setAccessibilityLabel("单独打开"+part.name)
        expand.actionHandler = { [weak self] in
            guard let self else { return }
            self.parent.host.board.switchView(self.part.rawValue)
        }
        addSubview(title); addSubview(expand)
        func add(_ text:String,_ symbol:String,_ help:String,_ action:@escaping ()->Void) {
            let button = ActionButton(text,symbol,.quiet,action)
            button.toolTip = help; button.setAccessibilityLabel(help)
            buttons.append(button); addSubview(button)
        }
        if let cards {
            switch part {
            case .calendar,.board:
                add("","chevron.left",part == .calendar ? "上两周":"上一列") { [weak self] in self?.step("back") }
                if part == .calendar { add("今天","","回到今天") { [weak self] in self?.step("today") } }
                add("","chevron.right",part == .calendar ? "下两周":"下一列") { [weak self] in self?.step("next") }
            case .free:
                add("","square.3.layers.3d","管理叠放") { [weak self] in
                    guard let self,let cards = self.cards,cards.finishQuick() else { return }
                    let menu = NSMenu()
                    cards.canvas?.stackCommands(menu)
                    cards.showMenu(menu,from:self.buttons[0])
                }
                add("","square.grid.2x2","整齐排列") { [weak cards] in cards?.canvas?.arrange() }
                add("","note.text.badge.plus","添加便签") { [weak cards] in cards?.canvas?.editNote(nil) }
            default: break
            }
        }
    }
    required init?(coder:NSCoder) { fatalError() }
    func step(_ key:String) {
        cards?.performTool(key)
        needsLayout = true
    }
    func changePart() {
        guard parent.host.finishQuick() else { return }
        let menu = NSMenu()
        for option in ViewPair.Part.allCases {
            menu.addItem(Choice(option.name,check:option==part) { [weak self] in
                guard let self,option != self.part else { return }
                var next = self.parent.choice
                if self.parent.contains(option) { self.parent.swapSides(); return }
                if self === self.parent.members[0] { next.first = option } else { next.second = option }
                let board = self.parent.host.board
                if board.savedPairs.contains(where:{$0.id != next.id && $0.title == next.title}) {
                    next.name = self.parent.choice.title
                }
                if board.keepPair(next) { board.openPair(next) }
            })
        }
        parent.host.showMenu(menu,from:title)
    }
    override func layout() {
        super.layout()
        title.frame = Rect(x:8,y:2,width:86,height:29)
        expand.frame = Rect(x:bounds.width-38,y:2,width:30,height:29)
        var x = expand.frame.minX-4
        for button in buttons.reversed() {
            let w:CGFloat = button.title.isEmpty ? 29:44
            x -= w
            button.frame = Rect(x:x,y:2,width:w,height:29)
            button.isHidden = x < title.frame.maxX
            x -= 2
        }
        let body = Rect(x:0,y:34,width:bounds.width,height:max(0,bounds.height-34))
        cards?.frame = body; grid?.frame = body
        if let cards,part == .board {
            let count = max(1,Int((body.width-12)/236))
            for button in buttons where count >= cards.columns.count { button.isHidden = true }
            buttons[0].isEnabled = cards.firstColumn>0
            buttons[1].isEnabled = cards.firstColumn+count<cards.columns.count
        }
    }
    override func draw(_ dirtyRect:Rect) {
        box(bounds,Ink.paper)
        box(Rect(x:0,y:0,width:bounds.width,height:33),Ink.head)
        box(Rect(x:0,y:33,width:bounds.width,height:1),Ink.rule)
    }
}
