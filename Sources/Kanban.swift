import Cocoa

extension KanbanLane {
    var color:NSColor {
        switch self { case .todo: return Ink.sub; case .doing: return Ink.blue; case .done: return Ink.done }
    }
}

extension Board {
    @discardableResult func loadPersonalViews() -> Bool {
        guard let url = app.url else { return true }
        do { personalViews = try PersonalCardViews(project:url).load() }
        catch { flash("个人视图无法读取 · "+error.localizedDescription); return false }
        return true
    }
    @discardableResult func storePersonalViews(_ views:[CardPreset]? = nil) -> Bool {
        let next = views ?? personalViews
        if let url = app.url {
            do { try PersonalCardViews(project:url).save(next) }
            catch { flash("个人视图未保存 · "+error.localizedDescription); return false }
        }
        personalViews = next
        return true
    }
    func showKanban(_ visible:Bool) {
        guard visible != (kanban != nil) else { return }
        if visible {
            guard app.trial == nil, review == nil, presentation == nil else { return }
            endFeedback(); hidePredecessors()
            finder?.panel.close()
            search?.removeFromSuperview(); search = nil
            pickedLine = nil; axisFocused = false
            let view = KanbanView(self)
            kanban = view
            addSubview(view)
            view.reload()
            visitedCards = true
        } else {
            guard kanban?.finishQuick() != false else { return }
            kanban?.rememberScroll()
            kanban?.canvas?.stopGesture()
            kanban?.removeFromSuperview()
            kanban = nil
            if review == nil { visitedSchedule = true }
            if !query.isEmpty { find(); search?.stringValue = query }
        }
        controls.removeAll()
        window?.makeFirstResponder(self)
        needsLayout = true; needsDisplay = true
    }
}

// View state belongs to this project tab. Only explicit shared views and
// free-board edits are part of the file. All modes resolve the same task IDs.
final class KanbanView:NSView, NSSearchFieldDelegate {
    unowned let board:Board
    var app:Planner { board.app }
    var pair:PairedWorkspace?
    let paneMode:String?
    var mode:String { paneMode ?? board.cardView.mode }
    var modeName:String { ["list":"清单","calendar":"交期日历","free":"自由板"][mode] ?? (app.plan.agile ? "敏捷看板":"看板") }
    var query:CardQuery {
        get { board.cardView.query }
        set { board.cardView.query = newValue }
    }
    var cardField:ProjectColumn? {
        let key = board.cardView.field
        return app.plan.fields?.columns.first { $0.id == key && $0.kind == .single }
    }
    var quickPanel:CardQuickPanel?
    let search = NSSearchField()
    var lists = [KanbanCards]()
    private var scrolls = [NSScrollView]()
    private var adds = [ActionButton]()
    var tools = [String:ActionButton]()
    #if APLUS_BACKGROUND_TESTS
    var inspectMenu:((NSMenu)->Void)?
    #endif
    var chips = [ActionButton]()
    var resultIDs = [Int]()
    var columns = [CardColumn]()
    var firstColumn:Int {
        get { board.cardFirstColumn }
        set { board.cardFirstColumn = newValue }
    }
    var target:KanbanLane?
    var targetIndex:Int? { didSet {
        if oldValue != targetIndex { needsDisplay = true }
        target = targetIndex.map { lists[$0].lane }
    }}
    private let hint = NSTextField(labelWithString:"")
    let showPredecessor = ActionButton("查看前置","arrow.turn.up.left",.selected) {}
    private var waiting:(id:Int,completing:Bool,ids:[Int])?
    var blockedBy:Int? { waiting?.ids.first }
    private(set) var dragBlocker:Int?
    private var restoringScroll = true
    private var displayedDay:Day?
    private var completion = 0
    var inProgress = 0
    var canvas:CardCanvas?
    var canvasScroll:NSScrollView?
    var week:Day {
        get { board.cardWeek }
        set { board.cardWeek = newValue }
    }
    var highlighted = Set<Int>()
    private var legendVisible = false
    var pulse:Timer?
    var activePopover:NSPopover?
    var isEditingCard:Bool {
        if let pair,pair.members.contains(where:{$0.cards?.isEditingCard==true || $0.grid?.editor != nil}) { return true }
        return quickPanel != nil || activePopover?.isShown == true || canvas?.press != nil || lists.contains { $0.picked != nil }
    }
    func markChanges(_ ids:Set<Int>) {
        if let pair {
            for pane in pair.members { pane.cards?.markChanges(ids) }
            return
        }
        pulse?.invalidate()
        highlighted = ids
        for list in lists { list.needsDisplay = true }
        canvas?.needsDisplay = true
        guard !ids.isEmpty else { return }
        pulse = Timer.scheduledTimer(withTimeInterval:1.4,repeats:false) { [weak self] _ in
            guard let self else { return }
            self.highlighted.removeAll()
            for list in self.lists { list.needsDisplay = true }
            self.canvas?.needsDisplay = true
        }
    }
    var pageSize:Int { min(columns.count,max(1,Int((bounds.width-12)/236))) }
    override var isFlipped:Bool { true }
    var columnWidth:CGFloat { floor((bounds.width-20)/CGFloat(max(lists.count,1)))-12 }
    func columnFrame(_ index:Int) -> Rect {
        Rect(x:16+CGFloat(index)*(columnWidth+12),y:contentTop,width:columnWidth,height:max(50,bounds.height-contentTop-(paneMode == nil ? 36:5)))
    }
    init(_ board:Board,paneMode:String? = nil) {
        self.board = board; self.paneMode = paneMode
        super.init(frame:Rect(x:0,y:57,width:board.bounds.width,height:max(0,board.bounds.height-57)))
        setAccessibilityLabel("项目工作台")
        let items = [
            ("新增卡片","plus","add"),("撤销","arrow.uturn.backward","undo"),("重做","arrow.uturn.forward","redo"),
            ("编辑组合","slider.horizontal.3","pairSettings"),
            ("视图","square.stack","views"),("筛选","line.3.horizontal.decrease.circle","filters"),
            ("排序","arrow.up.arrow.down","sort"),("按状态","rectangle.split.3x1","group"),
            ("显示","slider.horizontal.3","display"),("清除","xmark.circle","clear"),
            ("上一列","chevron.left","back"),("下一列","chevron.right","next"),
            ("今天","","today"),("便签","note.text.badge.plus","note"),("叠放","square.3.layers.3d","stack"),
            ("整理","square.grid.2x2","arrange"),("AI","sparkles","ai"),("更多","ellipsis","more")
        ]
        for (name,symbol,key) in items {
            let button = ActionButton(name,symbol,key == "add" ? .primary:.quiet) { [weak self] in self?.performTool(key) }
            let tip = ["add":board.cardDraft.map { "继续草稿 · "+$0.title } ?? name,"undo":"撤销  ⌘Z","redo":"重做  ⇧⌘Z","views":"打开或保存视图","stack":"拖到另一张卡片中央停一下，或按住 ⌘ 点选后叠放",
                       "chart":Board.waterfallHint,"combine":Board.pairHint,"calendar":"交期日历","ai":"按当前范围授权 AI 或核对修改建议","more":"更多操作"][key] ?? name
            button.toolTip = tip; button.setAccessibilityLabel(tip)
            button.isHidden = paneMode != nil
            tools[key] = button; addSubview(button)
        }
        if paneMode==nil {
            for item in Board.workModes+[ViewShelf.more] {
                let button = ViewShortcutButton(board.shelf,item)
                tools[item.key] = button; addSubview(button)
            }
        }
        search.isHidden = paneMode != nil
        search.placeholderString = "搜索任务、负责人或 #编号"
        search.setAccessibilityLabel("搜索卡片")
        search.stringValue = query.text
        search.delegate = self
        addSubview(search)
        hint.isHidden = true; hint.isBordered = true; hint.drawsBackground = true
        hint.backgroundColor = Ink.paper; hint.textColor = Ink.blue
        hint.lineBreakMode = .byTruncatingTail; hint.font = .systemFont(ofSize:13,weight:.medium)
        addSubview(hint)
        showPredecessor.isHidden = true
        showPredecessor.actionHandler = { [weak self] in self?.inspectWait() }
        addSubview(showPredecessor)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func viewWillMove(toWindow newWindow:NSWindow?) {
        if newWindow == nil { closeQuick(); activePopover?.close(); pulse?.invalidate() }
        super.viewWillMove(toWindow:newWindow)
    }
    func rememberScroll() {
        pair?.rememberScroll()
        for (i,list) in lists.enumerated() { board.cardScroll[query.group+":"+list.groupKey] = scrolls[i].contentView.bounds.origin }
        if let canvasScroll { board.cardScroll[mode] = canvasScroll.contentView.bounds.origin }
    }
    // Never make an AppKit view per member or task. Reuse only the columns on screen.
    func populate() {
        let n = pair == nil && mode == "board" ? pageSize:0
        firstColumn = max(0,min(firstColumn,columns.count-n))
        for i in 0..<max(n,lists.count) {
            let j = firstColumn+i
            let lane = i<n && query.group=="status" ? KanbanLane(rawValue:columns[j].key) ?? .doing:.todo
            if i<lists.count && (i >= n || lists[i].lane != lane) {
                for old in scrolls[i...] { old.removeFromSuperview() }
                for old in adds[i...] { old.removeFromSuperview() }
                lists.removeSubrange(i...); scrolls.removeSubrange(i...); adds.removeSubrange(i...)
            }
            if i >= n { break }
            let group = columns[j]
            if i == lists.count {
                let scroll = NSScrollView()
                scroll.hasVerticalScroller = true
                scroll.autohidesScrollers = true
                scroll.drawsBackground = false
                scroll.scrollerStyle = .overlay
                let cards = KanbanCards(self,lane)
                scroll.documentView = cards
                lists.append(cards); scrolls.append(scroll); addSubview(scroll,positioned:.below,relativeTo:hint)
                let plus = ActionButton("","plus") { [weak self, weak cards] in
                    guard let self,let cards else { return }
                    self.addCard(in:cards,from:self,rect:self.adds[i].frame)
                }
                adds.append(plus); addSubview(plus,positioned:.below,relativeTo:hint)
                restoringScroll = true
            }
            let list = lists[i]
            if list.groupKey != group.key { restoringScroll = true }
            list.groupKey = group.key
            list.setAccessibilityLabel(group.title)
            list.tasks = group.ids.compactMap(task)
            list.needsDisplay = true
            adds[i].isEnabled = group.enabled
            adds[i].toolTip = "在「\(group.title)」新增卡片"
            adds[i].setAccessibilityLabel(adds[i].toolTip)
        }
        if pair == nil && mode != "board" {
            if canvas == nil {
                let scroll = NSScrollView()
                scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true
                scroll.autohidesScrollers = true; scroll.drawsBackground = false
                scroll.scrollerStyle = .overlay
                let surface = CardCanvas(self)
                canvas = surface; scroll.documentView = surface
                canvasScroll = scroll; addSubview(scroll,positioned:.below,relativeTo:hint)
                restoringScroll = true
            }
            canvas?.refresh()
        } else {
            canvasScroll?.removeFromSuperview(); canvasScroll = nil; canvas = nil
        }
        needsLayout = true; needsDisplay = true
    }
    func task(_ id:Int) -> Task? {
        app.schedule.outline.index[id].map { app.plan.tasks[$0] }
    }
    func cardPhase(_ member:Task) -> String {
        member.parentId.flatMap(task)?.title ?? member.phase
    }
    override func layout() {
        super.layout()
        showPredecessor.frame = Rect(x:bounds.width-160,y:bounds.height-34,width:144,height:29)
        if pair == nil && mode == "board" && lists.count != pageSize { populate() }
        if paneMode == nil { layoutTools(); layoutCriteria() }
        if let pair { pair.frame = Rect(x:0,y:contentTop-4,width:bounds.width,height:max(1,bounds.height-contentTop-29)) }
        for i in lists.indices {
            let r = columnFrame(i)
            adds[i].frame = Rect(x:r.maxX-39,y:r.minY+8,width:30,height:28)
            scrolls[i].frame = Rect(x:r.minX+5,y:r.minY+43,width:r.width-10,height:r.height-49)
            let size = scrolls[i].contentSize
            lists[i].setFrameSize(NSSize(width:size.width,height:max(size.height,CGFloat(lists[i].tasks.count)*KanbanCards.step+4)))
            if restoringScroll { lists[i].scroll(board.cardScroll[query.group+":"+lists[i].groupKey] ?? .zero) }
        }
        if let canvas,let canvasScroll {
            canvasScroll.frame = Rect(x:16,y:contentTop,width:max(10,bounds.width-32),height:max(50,bounds.height-contentTop-(paneMode == nil ? 36:5)))
            canvas.resize(to:canvasScroll.contentSize)
            if restoringScroll { canvas.scroll(board.cardScroll[mode] ?? .zero) }
        }
        restoringScroll = false
    }
    func controlTextDidChange(_ notification:Notification) {
        if (search.currentEditor() as? NSTextView)?.hasMarkedText() != true { searchChanged() }
    }
    func searchChanged() {
        reload(resetColumns:true)
        for list in lists { list.scroll(.zero) }
        canvas?.scroll(.zero)
    }
    func refreshDay() {
        if paneMode != nil { board.kanban?.refreshDay(); return }
        guard displayedDay != board.today,!isEditingCard else { return }
        reload()
    }
    var selectedCard:Task? {
        guard let task = board.chosen,actionIDs.contains(task.id) else { return nil }
        return task
    }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy commandSelector:Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            search.stringValue = ""; searchChanged()
            window?.makeFirstResponder(board)
        case #selector(NSResponder.insertNewline(_:)):
            if let id = resultIDs.first { focus(id) }
        default: return false
        }
        return true
    }
    func reload(resetColumns:Bool = false) {
        if paneMode != nil,let root = board.kanban {
            root.reload(resetColumns:resetColumns)
            return
        }
        displayedDay = board.today
        waiting = nil; showPredecessor.isHidden = true
        canvas?.manualSelection.removeAll()
        closeQuick()
        activePopover?.close(); activePopover = nil
        query.text = search.stringValue.clean
        if query.group.hasPrefix("field-") && app.plan.fields?.columns.contains(where:{ $0.id == query.group && $0.kind == .single }) != true {
            query.group = "status"
        }
        let result = app.plan.cardBoard(query,today:board.today)
        resultIDs = result.ids; columns = result.columns
        if let scope = board.scheduleScope {
            resultIDs = resultIDs.filter(scope.contains)
            for i in columns.indices { columns[i].ids.removeAll { !scope.contains($0) } }
        }
        if resetColumns {
            firstColumn = 0
            // Empty columns remain drop targets, but a search should show a match immediately.
            if mode == "board",hasConditions,let hit = columns.firstIndex(where:{ !$0.ids.isEmpty }),hit >= pageSize {
                firstColumn = hit
            }
        }
        // Narrow selection together with the results, including secondary picks.
        // A later Delete or batch action must never include filtered-out cards.
        if !board.selection.isEmpty || board.selected != nil {
            board.selection.formIntersection(resultIDs)
            if let id = board.selected,!board.selection.contains(id) {
                board.selected = resultIDs.first(where:board.selection.contains)
            }
            if let id = board.anchor,!board.selection.contains(id) { board.anchor = board.selected }
        }
        completion = resultIDs.reduce(0) { $0 + (task($1)?.kanbanLane == .done ? 1:0) }
        inProgress = app.plan.tasks.reduce(0) { $0 + ($1.kanbanLane == .doing && !app.schedule.isPhase($1.id) ? 1:0) }
        populate(); updateHistoryButtons()
        pair?.reload(resetColumns:resetColumns)
        board.needsDisplay = true
    }
    func updateHistoryButtons() {
        tools["undo"]?.isEnabled = !app.past.isEmpty
        tools["redo"]?.isEnabled = !app.future.isEmpty
    }
    override func draw(_ dirtyRect:Rect) {
        box(bounds,Ink.paper)
        if paneMode == nil { box(Rect(x:0,y:board.top-frame.minY-1,width:bounds.width,height:1),Ink.rule) }
        for (i,list) in lists.enumerated() {
            let r = columnFrame(i), group = columns[firstColumn+i]
            let over = targetIndex == i
            let status = query.group == "status", running = status && group.key == KanbanLane.doing.rawValue
            let overLimit = running && board.cardView.limit>0 && inProgress>board.cardView.limit
            let color = over && dragBlocker != nil ? Ink.risk:status ? list.lane.color:Ink.blue
            box(r,over ? color:Ink.rail,11)
            if over { box(r.insetBy(dx:2,dy:2),Ink.focus,10) }
            let y = r.minY+22
            let glyph = ["owner":"person","phase":"square.stack","priority":"flag"][query.group] ??
                (status ? (list.lane == .done ? "checkmark.circle.fill":list.lane == .doing ? "circle.lefthalf.filled":"circle"):"tag")
            icon(glyph,r.minX+20,y,14,color)
            let count = String(list.tasks.count)
            let size = CGFloat(max(26,12+8*count.count))
            let summary = running && board.cardView.limit>0 ? "全部 \(inProgress)/\(board.cardView.limit)":""
            let space = summary.isEmpty ? 0:min(106,CGFloat(9*summary.count))
            let maxW = r.width-84-size-space
            let title = group.title
            let width = max(25,min(maxW,ceil((title as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:14,weight:.semibold)]).width)+4))
            label(title,Rect(x:r.minX+36,y:y-11,width:width,height:22),14,Ink.text,.semibold)
            let badge = Rect(x:r.minX+42+width,y:y-10,width:size,height:20)
            box(badge,Ink.paper,7)
            label(count,badge,11.5,color,.semibold,.center,digits:true)
            if !summary.isEmpty {
                label(summary,Rect(x:r.maxX-43-space,y:y-10,width:space,height:20),11,overLimit ? Ink.risk:Ink.sub,.medium,.right,digits:true)
            }
        }
        if paneMode != nil { return }
        let notice = blockedBy != nil && board.notification.isEmpty ? (showPredecessor.toolTip ?? ""):board.notification
        let detail = ["board":"单击改一项，双击看详情。跨列修改「\(fieldName(query.group))」，列内拖动调整顺序。",
                      "list":"单击字段直接修改，双击看详情。按回车打开任务，⌘↩ 连续添加。",
                      "calendar":"日历按目标交期显示。拖到另一天只改交期，甘特排期不变。",
                      "free":"拖到另一张卡中央停半秒，看到提示再松手。点张数展开，拖左侧手柄移动整叠。"][mode]!
        let count = "完成 \(completion) / \(resultIDs.count)"
        let width = bounds.width
        legendVisible = !board.replayLegend.marks.isEmpty && notice.isEmpty && blockedBy == nil
        if legendVisible {
            board.replayLegend.draw(in:Rect(x:18,y:bounds.height-31,width:width-184,height:24))
        } else {
            label(notice.isEmpty ? (pair == nil ? detail:"两边共用任务和筛选。拖动中间的分隔线调整大小，双击等分。"):notice,Rect(x:18,y:bounds.height-31,width:width-184,height:24),11.5,notice.isEmpty ? Ink.sub:blockedBy != nil ? Ink.risk:Ink.blue)
        }
        if width>420 && blockedBy == nil {
            let r = Rect(x:width-151,y:bounds.height-21,width:58,height:5)
            box(r,Ink.stage,3)
            if !resultIDs.isEmpty { box(Rect(x:r.minX,y:r.minY,width:r.width*CGFloat(completion)/CGFloat(resultIDs.count),height:r.height),Ink.done,3) }
            label(count,Rect(x:r.maxX+6,y:bounds.height-31,width:81,height:24),11,Ink.sub,.medium,.right,digits:true)
        }
    }
    override func mouseDown(with event:NSEvent) {
        if legendVisible {
            let point = convert(event.locationInWindow,from:nil)
            if board.replayLegend.toggle.contains(point) { board.toggleReplayMarks(); return }
            if board.replayLegend.deletions.contains(point) { board.replayLegend.showRemoved(in:self); return }
        }
        window?.makeFirstResponder(board)
    }
    func lane(at p:Point) -> KanbanLane? {
        lists.indices.first(where:{ columnFrame($0).contains(p) }).map { lists[$0].lane }
    }
    func constraint(_ task:Task,status:String?,progress:Int? = nil) -> (id:Int,reason:String)? {
        let done = status == KanbanLane.done.rawValue || progress == 100
        let starting = status == KanbanLane.doing.rawValue && !task.hasStarted
        guard task.progress < 100,done || starting || (progress ?? 0) > task.progress else { return nil }
        return app.schedule.progressConstraint(task.id,completing:done)
    }
    func explain(_ task:Task,completing:Bool,reason:String) {
        let checks = board.progressChecks(task)
        let ids = completing ? checks.finishBlockerIds:checks.startBlockerIds
        guard let first = ids.first else { return }
        waiting = (task.id,completing,ids)
        showPredecessor.title = ids.count == 1 ? "查看前置 #\(first)":"查看 \(ids.count) 项前置"
        showPredecessor.toolTip = reason
        showPredecessor.isHidden = false
        board.flash(reason)
    }
    func inspectWait(at anchor:Rect? = nil) {
        guard let waiting,let first = waiting.ids.first else { return }
        func inspect(_ id:Int) {
            guard let parent = task(id) else { return }
            // This action leaves a rejected edit without trying to submit it again.
            if quickPanel?.refusedProgress == true && quickPanel?.task?.id == waiting.id { closeQuick() }
            if app.schedule.isPhase(id) {
                board.flash("前置「\(parent.title)」已转为阶段，请在瀑布中查看子任务。")
                return
            }
            quickEdit(parent,field:"status",from:self,rect:anchor ?? showPredecessor.frame,returnTo:(waiting.id,waiting.completing))
            if quickPanel?.task?.id == id {
                board.flash("正在查看前置 #\(id)「\(parent.title)」，#\(waiting.id) 的进度未改动。")
            }
        }
        if waiting.ids.count == 1 { inspect(first); return }
        let menu = NSMenu()
        for id in waiting.ids {
            guard let parent = task(id) else { continue }
            menu.addItem(Choice("#\(id)  \(parent.title)  ·  \(app.plan.statusText(parent))") { inspect(id) })
        }
        if let anchor { showMenu(menu,from:self,at:Point(x:anchor.minX,y:anchor.maxY)) }
        else { showMenu(menu,from:showPredecessor) }
    }
    func drag(_ task:Task?,at p:Point,from source:KanbanCards? = nil) {
        for list in lists where list.insertion != nil { list.insertion = nil }
        hint.isHidden = task == nil
        let destination = lists.indices.first(where:{ columnFrame($0).contains(p) })
        dragBlocker = nil
        targetIndex = task == nil ? nil:destination
        if let task {
            var message = task.title
            if let i = destination {
                let col = columns[firstColumn+i]
                if source === lists[i] {
                    message = query.sort.isEmpty ? "调整手动顺序":"自动排序中，先切换到手动顺序"
                    if query.sort.isEmpty { lists[i].insertion = lists[i].insertionIndex(at:p) }
                } else if query.group == "status",let blocker = constraint(task,status:col.key) {
                    dragBlocker = blocker.id
                    message = blocker.reason
                } else if query.group=="owner",let from = source?.groupKey,!from.isEmpty {
                    if col.key.isEmpty || task.owner.parts.contains(col.key) {
                        let names = task.owner.parts.filter { $0 != from }
                        message = "移除 "+from+(names.isEmpty ? "":"，保留 "+names.joined(separator:"、"))
                    } else { message = "负责人 "+from+" → "+col.title }
                } else { message = "\(fieldName(query.group)) → "+col.title }
            }
            hint.stringValue = "  "+message
            hint.textColor = dragBlocker == nil ? Ink.blue:Ink.risk
            let w = min(bounds.width-16,max(200,ceil(hint.intrinsicContentSize.width)+18))
            hint.frame = Rect(x:min(max(8,p.x+9),bounds.width-w-8),y:min(bounds.height-33,max(5,p.y+7)),width:w,height:26)
        }
    }
    func focus(_ id:Int,reveal:Bool = true) {
        board.select(id,reveal:false)
        if paneMode != nil,let owner = board.kanban?.pair {
            owner.activePane = superview as? WorkspaceMember
            owner.reveal(id,excluding:self)
        }
        if let pair { pair.reveal(id); window?.makeFirstResponder(board); return }
        if reveal && mode == "board" && !lists.contains(where:{ $0.tasks.contains { $0.id == id } }),
           let col = columns.firstIndex(where:{ $0.ids.contains(id) }) {
            firstColumn = col; populate()
        }
        layoutSubtreeIfNeeded()
        for list in lists {
            if reveal,let i = list.tasks.firstIndex(where:{ $0.id == id }) { list.scrollToVisible(list.rect(i)) }
            list.needsDisplay = true
        }
        if reveal { canvas?.reveal(id) }
        canvas?.needsDisplay = true
        window?.makeFirstResponder(board)
    }

    @discardableResult
    func commit(_ task:Task?,to lane:KanbanLane,fields:Fields = [:],position:CardWorkspace.Position? = nil) -> Bool {
        var edits = fields
        if task?.kanbanLane != lane && edits["status"] == nil {
            edits["status"] = lane.rawValue
        }
        if let task,let blocker = constraint(task,status:edits["status"],progress:edits["progress"].flatMap(Int.init)) {
            explain(task,completing:edits["status"] == KanbanLane.done.rawValue || edits["progress"].flatMap(Int.init) == 100,reason:blocker.reason)
            return false
        }
        let origin = quickPanel?.returnToTask
        if !edits.isEmpty {
            // The regular edit path also protects actual finish dates when reopening a card.
            guard app.change(task == nil ? "add":"update",id:task?.id,fields:edits,cardPosition:position) else { return false }
        }
        let id = task?.id ?? app.plan.nextId-1
        if let origin,actionIDs.contains(origin.id),let child = self.task(origin.id) {
            focus(origin.id)
            if let next = app.schedule.progressConstraint(origin.id,completing:origin.completing) {
                explain(child,completing:origin.completing,reason:next.reason)
            } else {
                board.flash("已更新前置 #\(id)，回到 #\(origin.id)。请确认这项任务的进度。")
            }
        } else if !resultIDs.contains(id) {
            board.select(nil,reveal:false)
            board.flash("已保存 #\(id)，不符合当前筛选。清除条件可查看。")
            needsDisplay = true
        } else { focus(id) }
        return true
    }
    func edit(_ task:Task? = nil,in lane:KanbanLane = .todo) {
        if let task { editDetails(task) }
        else { quickAdd(in:lane,from:self,rect:tools["add"]!.frame) }
    }
    func cancel() {
        if quickPanel != nil { closeQuick(); return }
        if blockedBy != nil {
            waiting = nil; showPredecessor.isHidden = true; board.flash("")
            return
        }
        if cancelAuxiliary() { return }
        if lists.contains(where:{ $0.picked != nil }) {
            for list in lists { list.picked = nil }
            drag(nil,at:.zero)
        } else if !search.stringValue.isEmpty {
            search.stringValue = ""; searchChanged()
        }
    }
    func key(_ event:NSEvent) {
        if event.keyCode == 53 {
            if quickPanel==nil,let cards = pair?.activePane?.cards,
               cards.blockedBy != nil || cards.canvas?.press != nil || cards.lists.contains(where:{$0.picked != nil}) {
                cards.cancel()
            } else { cancel() }
            return
        }
        if let quickPanel { quickPanel.keyDown(with:event); return }
        if let pair,let pane = pair.activePane ?? pair.members.first {
            if let cards = pane.cards { cards.key(event) }
            else if let grid = pane.grid,[36,48,49,51,76,117,120,123,124,125,126].contains(event.keyCode) {
                window?.makeFirstResponder(grid)
                grid.keyDown(with:event)
            }
            return
        }
        if mode != "board",auxiliaryKey(event) { return }
        guard !lists.contains(where:{ $0.picked != nil }) else { return }
        let selected = board.chosen
        let column = lists.firstIndex { list in list.tasks.contains { $0.id == selected?.id } }
        let row = column.flatMap { lists[$0].tasks.firstIndex { $0.id == selected?.id } }
        switch event.keyCode {
        case 36,76,49:
            if event.isARepeat { return }
            if row != nil,!event.modifierFlags.contains(.command) { edit(selected) } else { edit() }
        case 120,48:
            guard let column,let row,let task = selected else { return }
            let field = event.keyCode == 120 ? "title":"owner"
            let list = lists[column]
            list.scrollToVisible(list.rect(row))
            let box = list.face(row).areas.first { $0.key == field }!.rect
            quickEdit(task,field:field,from:list,rect:box)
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
    static let step:CGFloat = CardFace.height+10
    unowned let view:KanbanView
    let lane:KanbanLane
    var groupKey = ""
    var tasks = [Task]() { didSet { hover = nil; picked = nil } }
    fileprivate var picked:(task:Task,start:Point,clicks:Int)?
    var insertion:Int? { didSet { needsDisplay = true } }
    func insertionIndex(at p:Point) -> Int {
        let y = convert(p,from:view).y
        return max(0,min(tasks.count,Int(y/Self.step+0.5)))
    }
    private var dragging = false
    private var hover:(id:Int,key:String)?
    override var isFlipped:Bool { true }
    init(_ view:KanbanView,_ lane:KanbanLane) {
        self.view = view; self.lane = lane
        super.init(frame:.zero)
        setAccessibilityLabel(lane.title)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.mouseMoved,.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self))
    }
    required init?(coder:NSCoder) { fatalError() }
    func rect(_ index:Int) -> Rect {
        Rect(x:6,y:CGFloat(index)*Self.step+2,width:bounds.width-12,height:CardFace.height)
    }
    func face(_ index:Int) -> CardFace {
        CardFace(tasks[index],in:rect(index),field:view.cardField)
    }
    override func draw(_ dirtyRect:Rect) {
        if tasks.isEmpty {
            let tip = view.search.stringValue.isEmpty ? "点击添加卡片或拖到这里":"没有匹配的卡片"
            let r = rect(0)
            box(r,Ink.paper.withAlphaComponent(0.58),9)
            icon(view.search.stringValue.isEmpty ? "plus.circle":"magnifyingglass",r.midX,r.midY-14,19,lane.color)
            label(tip,Rect(x:r.minX+5,y:r.midY+4,width:r.width-10,height:24),12,Ink.sub,.regular,.center)
            return
        }
        let visible = dirtyRect.intersection(visibleRect)
        guard !visible.isEmpty else { return }
        let first = min(tasks.count,max(0,Int(visible.minY/Self.step)))
        let end = max(first,min(tasks.count,Int(visible.maxY/Self.step)+1))
        for i in first..<end {
            let id = tasks[i].id
            face(i).draw(in:view,selected:view.board.selection.contains(id),
                         hovered:hover?.id == id ? hover?.key:nil,highlighted:view.highlighted.contains(id),
                         mark:view.board.displayedMarks[id],checks:view.board.progressChecks(tasks[i]))
        }
        if let insertion {
            let y = min(bounds.height-4,max(0,CGFloat(insertion)*Self.step-4))
            box(Rect(x:6,y:y,width:bounds.width-12,height:3),Ink.blue,1.5)
        }
    }
    override func mouseMoved(with event:NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        let i = Int(p.y/Self.step)
        guard tasks.indices.contains(i),let area = face(i).hit(p) else { mouseExited(with:event); return }
        let task = tasks[i]
        if hover?.id == task.id && hover?.key == area.key { return }
        hover = (task.id,area.key)
        let value:String
        switch area.key {
        case "owner": value = task.owner.isEmpty ? "指派负责人":"负责人 · "+task.owner
        case "phase" where task.parentId != nil:
            toolTip = "所属阶段 · "+view.cardPhase(task)+(task.phase.isEmpty ? "":"\n"+view.fieldName("phase")+" · "+task.phase)
            needsDisplay = true
            return
        case "phase": value = view.fieldName("phase")+(task.phase.isEmpty ? "":" · "+task.phase)
        case "status": value = "状态 · "+view.app.plan.statusText(task)
        case "due":
            let late = task.due.map { view.board.today-$0 } ?? 0
            let risk = late>0 && task.progress<100 ? " · 已逾期 \(late) 天":""
            value = "目标交期 · "+(task.due?.description ?? "未设定")+risk+"，不影响排期"
        case "priority": value = "优先级 · "+(task.priority ?? "未设置")
        case "progress": value = "进度 · "+task.progressText
        case "title": value = task.title
        case "note": value = task.note.isEmpty ? "添加备注":String(task.note.prefix(150))
        case "blocked": value = "受阻 · "+(task.blocked ?? "")
        case "detail": value = "查看完整任务"
        case "action":
            let status:KanbanLane = task.kanbanLane == .doing ? .done:.doing
            value = view.constraint(task,status:status.rawValue)?.reason ??
                    (task.kanbanLane == .todo ? "开始任务":task.kanbanLane == .doing ? "标为已完成":"重新打开")
        default: value = view.cardField?.name ?? ""
        }
        let checks = view.board.progressChecks(task)
        let info = checks.progressConflict ?? checks.progressTimingNote
        toolTip = value+(info.map { "\n"+$0 } ?? "")+(area.key == "detail" || area.key == "action" ? "":"\n单击修改，双击打开详情")
        needsDisplay = true
    }
    override func mouseExited(with event:NSEvent) {
        if hover != nil { hover = nil; toolTip = nil; needsDisplay = true }
    }
    override func mouseDown(with event:NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        view.closeQuick()
        window?.makeFirstResponder(view.board)
        if tasks.isEmpty && view.search.stringValue.isEmpty && rect(0).contains(p) {
            view.addCard(in:self,from:self,rect:rect(0)); return
        }
        let i = Int(p.y/Self.step)
        guard tasks.indices.contains(i),rect(i).contains(p) else { return }
        if !event.modifierFlags.intersection([.command,.shift]).isEmpty {
            picked = nil
            view.toggleSelection(tasks[i].id); return
        }
        picked = (tasks[i],p,event.clickCount); dragging = false
        view.focus(tasks[i].id,reveal:false)
    }
    override func mouseDragged(with event:NSEvent) {
        guard let picked else { return }
        let p = convert(event.locationInWindow,from:nil)
        if !dragging && hypot(p.x-picked.start.x,p.y-picked.start.y)<5 { return }
        dragging = true
        let destination = view.convert(event.locationInWindow,from:nil)
        if let i = view.lists.firstIndex(where:{ $0 === self }),view.columnFrame(i).contains(destination) { autoscroll(with:event) }
        view.drag(picked.task,at:destination,from:self)
    }
    override func mouseUp(with event:NSEvent) {
        guard let picked else { return }
        self.picked = nil
        defer { view.refreshDay() }
        if dragging {
            view.drop(picked.task,from:self,at:view.convert(event.locationInWindow,from:nil))
            return
        }
        let i = Int(picked.start.y/Self.step), p = convert(event.locationInWindow,from:nil)
        guard rect(i).contains(p) else { return }
        let target = face(i).hit(picked.start)
        if picked.clicks == 2 || event.clickCount == 2 {
            if target?.key != "action" { view.edit(picked.task) }
        } else if let target,target.rect.contains(p) {
            view.activate(picked.task,field:target.key,from:self,rect:target.rect,double:false)
        }
    }
    override func menu(for event:NSEvent) -> NSMenu? {
        let p = convert(event.locationInWindow,from:nil)
        let i = Int(p.y/Self.step)
        guard tasks.indices.contains(i),rect(i).contains(p) else { return nil }
        view.closeQuick()
        let task = tasks[i], layout = face(i)
        view.focus(task.id,reveal:false)
        let menu = NSMenu()
        var keys = [("detail","完整任务详情"),("title","任务名称"),("owner","负责人"),("phase",view.fieldName("phase")),
                    ("status","状态"),("progress","进度"),("priority","优先级"),("due","目标交期"),
                    ("note","备注")]
        if task.progress<100 { keys.append(("blocked",task.blocked == nil ? "标记受阻":"修改或解除受阻")) }
        if let field = view.cardField { keys.append((field.id,field.name)) }
        for (key,name) in keys {
            let anchor = layout.areas.first { $0.key == key }?.rect ?? layout.card
            menu.addItem(Choice(name) { [weak self] in
                guard let self else { return }
                self.view.activate(task,field:key,from:self,rect:anchor,double:false)
            })
            if key == "detail" { menu.addItem(.separator()) }
        }
        return menu
    }
}
