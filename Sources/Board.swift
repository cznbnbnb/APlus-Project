import Cocoa

final class Board: ProjectView, NSSearchFieldDelegate {
    var kanban:KanbanView?
    var cardDraft:(title:String,lane:KanbanLane,fields:Fields,position:CardWorkspace.Position?)?
    var returnToCards = false
    var cardView = CardPreset(name:"全部任务")
    var personalViews = [CardPreset]()
    var cardScroll = [String:CGPoint]()
    var cardWeek = Day.today.monday
    var cardFirstColumn = 0
    var stackFront = [Int:Int]()
    var stackExpanded = Set<Int>()
    var review:ProposalReview?
    var scope:ProposalScope?
    var plan:Plan { review?.plan ?? app.plan }
    var schedule:Schedule { review?.schedule ?? app.schedule }
    var rows = [Row]()
    private var expandedRows = [Row]()
    private var expandedStart = [Int]()
    var axisFocused = false
    var completedCount = 0
    var idleTip:Timer?
    var tip:ShortcutTip?
    var legendHelp = [(Rect,MarkerHelp)]()
    var markerPoint:Point?
    var markerTimer:Timer?
    var markerPopup:MarkerHelp?
    var seenTips = Set<String>()
    var menuOpen = false
    var panOrigin:(x:CGFloat,scroll:CGFloat,y:CGFloat,vertical:CGFloat)?
    var traceDay:Day?
    var pickedLine:DependencyRoute?
    var crossLinks = [(source:Int,target:Int)]()
    var foldSpace:CGFloat = 0
    var indices = [Int:Int]()
    var selected:Int?
    var selection = Set<Int>()
    var anchor:Int?
    var selectedTasks:[Task] { plan.tasks.filter { selection.contains($0.id) } }
    var column:Column = .title
    var cellPasteboard:NSPasteboard = .general
    var collapsed = Set<GroupKey>()
    var folded = Set<Int>()
    var hideCompleted = false
    private(set) var hiddenCompleted = IndexSet()
    func hasVisibleChildren(_ i:Int) -> Bool {
        let end = schedule.outline.end[i]
        return end > i+1 && !hiddenCompleted.contains(integersIn:i+1..<end)
    }
    func toggleCompleted() {
        if filter == "已完成" || filter == "未完成" { filter = "" }
        let focused = selected.flatMap { indices[$0] }.flatMap { y($0)+rowH>body && y($0)<body+bodyH ? $0:nil }
        let oldRow = focused ?? rowAt(body)
        let top = rows.indices.contains(oldRow) ? rows[oldRow] : nil
        let offset = y(oldRow)-body
        hideCompleted.toggle()
        retained = nil
        refresh()
        var newRow = focused == nil ? nil : selected.flatMap { indices[$0] }
        if newRow == nil,let top {
            let index:Int
            switch top {
            case .task(let k): index = k
            case .group(let group): index = group.range.lowerBound
            }
            newRow = rows.firstIndex {
                switch $0 {
                case .task(let k): return k>=index
                case .group(let group): return group.range.lowerBound>=index
                }
            }
        }
        if let newRow { scrollY = CGFloat(newRow)*rowH-offset; clamp() }
        app.rememberSession()
    }
    var browsing:Bool { query.isEmpty && filter.isEmpty && lens == nil }
    var lens:PlanLens?
    var lensOrigin:Workspace?
    var chainHold:DispatchWorkItem?
    var chainOrigin:Workspace?
    var lit:Set<Int>?
    var zoom:CGFloat?
    // AppKit scales this window's content and maps pointer events back to logical points.
    // The Gantt time unit and the document's column/row preferences stay independent.
    var pageZoom:CGFloat = 1 {
        didSet {
            guard pageZoom != oldValue else { return }
            setBoundsSize(NSSize(width:frame.width/pageZoom,height:frame.height/pageZoom))
            needsLayout = true
            needsDisplay = true
        }
    }
    var maxPageZoom:CGFloat { max(1,min(2,floor(min(frame.width/410,frame.height/320)*100)/100)) }
    var fitOrigin:(CGFloat?,CGFloat)?
    var alignmentOrigin:Workspace?
    var zeroDay:Day?
    var cycleEdges = [Int:Link]()
    var routes = [DependencyRoute]()
    var chartLabels = [Int:Rect]()
    var chartDetails = [Int:Rect]()
    var pointer = Point.zero
    var dragPoint = Point.zero
    var hoveredRoute:DependencyRoute?
    var spliceRoute:DependencyRoute?
    var drawnSpan:Span?
    var hints = [EntryHint]()
    var hintIndex = 0
    var hintFrames = [Rect]()
    var conflictSpans = [Int:[Span]]()
    var showPredecessors = false
    var relationPlan:Plan?
    var relationPage = [0,0]
    var relationActions = [String:()->Void]()
    var finder:TaskFinder?
    var feedback:ChangeFeedback?
    // Set only on the isolated boards used to render a replay.
    var motionGrid:MotionGrid?
    // A report has its own pixel-precise divider. Live follow uses the editor layout.
    var replayDivider:CGFloat?
    var replay:ReplayPlayer?
    var replayNotice:ReplayNotice? {
        didSet {
            if oldValue != replayNotice {
                replayLater = false
                needsDisplay = true
                for case let page as ProjectWindow in app.projectTabGroup?.windows ?? [] {
                    page.strip.needsLayout = true
                    page.strip.subviews.forEach { $0.needsDisplay = true }
                }
            }
        }
    }
    var replayLater = false
    var replayPaused = false
    var extraRows = [Int]()
    var feedbackClock:Timer?
    var priorChangeView:Workspace?
    var returnPosition:Workspace?
    var query = "", filter = ""
    var retained:Int?
    var prefs = PlanLayout()
    var localLayout:String?
    var presentation:Presentation?
    var columns:[Column] { prefs.columns }
    var scale:Scale { prefs.scale }
    var gantt:Bool { prefs.view == .gantt || zeroDay != nil || fitOrigin != nil }
    var showLinks:Bool { prefs.links }
    var scrollY:CGFloat = 0, scrollX:CGFloat = 0, chartScroll:CGFloat = 0
    let vertical = PlanScroller("任务列表",vertical:true)
    let horizontal = PlanScroller("计划表")
    let chartHorizontal = PlanScroller("甘特图")
    var controls = [(String,Rect,String)]()
    var hover = "", hoverRow = -1
    var tracking:NSTrackingArea?
    var draftBase:Plan?
    var draftSchedule:Schedule?
    var numbers:TaskOutline { draftSchedule?.outline ?? schedule.outline }
    var draftOrigin:Workspace?
    var editor:NSTextField?, editingID:Int?, editingColumn:Column = .title
    var datePicker:TaskDate?
    var cellMenu:CellMenu?
    var labelPicker:GanttLabelPicker?
    var search:NSSearchField?
    var drag:Drag?
    var repeatStep:Timer?
    var reorder:RowMotion?
    var pendingLink:DispatchWorkItem?
    var projected = [Int:Span]()
    var previewText = ""
    var proposed:Task?
    var projectedSchedule:Schedule?
    var projectedGroups = [GroupKey:Group]()
    var displayedSchedule:Schedule { projectedSchedule ?? schedule }
    var baseline:Baseline? { prefs.showBaseline == true ? plan.baseline : nil }
    var highlightCritical:Bool { prefs.critical != false }
    var highlightToday:Bool { replayDivider == nil && app.coordinator.highlightToday }
    var today = Day.today {
        didSet {
            if today != oldValue { dismissMarker(); needsDisplay = true }
        }
    }
    var notification = "", notificationToken = 0
    enum BarAction:String {
        case start = "调整开始", move = "移动任务", end = "调整结束"
    }
    enum Drag {
        case sweep(Int,Column), divider, resize(Column,CGFloat,CGFloat), bar(Int,CGFloat,BarAction,CGFloat), row(Int,Point,Column)
        case group(Group,Point), header(ColumnMotion)
        case stepper(Int,Int,Rect)
        case brush(Day), create(Day), link(Int,Bool), progress(Int,Rect)
    }
    var rowH:CGFloat { review == nil ? prefs.density.height:42 }
    let top:CGFloat = 102, body:CGFloat = 144, foot:CGFloat = 30
    var bodyH:CGFloat { max(0,bounds.height - body - foot - 12 - (app.trial == nil && review == nil ? 0:38)) }
    var split:CGFloat {
        if !gantt { return bounds.width }
        let normal = min(815,max(636,round(frame.width*0.555)))
        let proposed = replayDivider ?? prefs.split.map { CGFloat($0)*bounds.width/100 } ?? min(frame.width-250,normal)/pageZoom
        let minimum = min(345,max(247,round(bounds.width*0.54)))
        return min(bounds.width-min(250,max(146,round(bounds.width*0.36))),max(minimum,round(proposed)))
    }
    var chartWidth:CGFloat { gantt ? bounds.width - split - 12 : 0 }
    var fullDates:Bool { replayDivider != nil || !gantt || schedule.projectStart.components.year != displayedSchedule.end.components.year }
    func columnWidth(_ c:Column) -> CGFloat {
        prefs.widths[c.key] ?? ((c == .start || c == .end) && fullDates ? 90 : c.width)
    }
    var baseWidth:CGFloat { columns.reduce(CGFloat(0)) { $0 + columnWidth($1) } }
    var tableWidth:CGFloat { split - (gantt ? 0 : 12) }
    func width(_ c:Column) -> CGFloat {
        if c == .id { return max(53,min(columnWidth(c),tableWidth-226)) }
        guard c == .title else { return columnWidth(c) }
        let desired = columnWidth(c)+(prefs.widths[c.key] == nil ? max(0,tableWidth-baseWidth) : 0)
        guard pinsTitle else { return desired }
        let reserve:CGFloat = columns.count > 2 ? min(125,columnWidth(columns[2])+20) : 0
        return min(desired,max(100,tableWidth-width(.id)-reserve))
    }
    var pinsTitle:Bool { columns[1] == .title }
    func isFrozen(_ c:Column) -> Bool { c == .id || (c == .title && pinsTitle) }
    var scrollingColumns:ArraySlice<Column> { columns.dropFirst(pinsTitle ? 2:1) }
    var frozen:CGFloat { width(.id)+(pinsTitle ? width(.title):0) }
    var fieldWidth:CGFloat { max(0,tableWidth-frozen) }
    var maxX:CGFloat { max(0,scrollingColumns.reduce(0) { $0+width($1) }-fieldWidth) }
    var maxY:CGFloat { max(foldSpace,CGFloat(rows.count+2+extraRows.count)*rowH - bodyH) }
    var startAxis:Day {
        if let motionGrid { return motionGrid.start }
        let d = schedule.projectStart
        return min(d,baseline?.start ?? d,schedule.firstDue ?? d)-1
    }
    var spanDays:Int { max(10,max(schedule.end,baseline?.end ?? schedule.end,displayedSchedule.end,schedule.lastDue ?? schedule.end) - startAxis + 3) }
    // The axis already has one spare day on each side. At lower zoom keep
    // enough room for the outer sockets, even for a single-day bar.
    private var socketMargin:CGFloat { 36 }
    var chartInset:CGFloat { max(0,socketMargin-unit) }
    var fitUnit:CGFloat {
        let days = CGFloat(spanDays)
        return min(38,max(0.035,min(chartWidth/days,(chartWidth-2*socketMargin)/(days-2))))
    }
    var unit:CGFloat {
        if case let .bar(_,_,_,originalUnit) = drag { return originalUnit }
        if let zoom { return zoom }
        switch scale {
        case .fit: return fitUnit
        case .day: return 34
        case .week: return 12
        case .month: return 4
        }
    }
    var minChart:CGFloat { zeroDay == nil ? 0 : -chartWidth }
    var maxChart:CGFloat {
        let width = CGFloat(spanDays)*unit + 2*chartInset
        return zeroDay != nil ? width : (width-chartWidth < 0.5 ? 0 : width-chartWidth)
    }
    var axisX:CGFloat { split + chartInset - chartScroll }
    func x(_ date:Day) -> CGFloat { axisX + CGFloat(date - startAxis)*unit }
    func y(_ idx:Int) -> CGFloat {
        if let top = motionGrid?.positions[idx] { return top }
        let origin = body+CGFloat(idx+extraRows.lazy.filter { $0<idx }.count)*rowH-scrollY
        guard let motion = reorder,case .gap(let gap) = motion.zone else { return origin }
        return origin+(idx < gap ? -motion.gap : motion.gap)
    }
    func rowAt(_ y:CGFloat) -> Int {
        var row = Int(floor((y - body + scrollY)/rowH))
        for index in extraRows where row > index { row -= 1 }
        return row
    }
    func colX(_ c:Column) -> CGFloat {
        if c == .id { return 0 }
        if isFrozen(c) { return width(.id) }
        return scrollingColumns.prefix(while:{ $0 != c }).reduce(frozen-scrollX) { $0+width($1) }
    }
    func colAt(_ x:CGFloat) -> Column? { columns.first { x >= colX($0) && x < colX($0)+width($0) } }
    func cell(_ c:Column,_ i:Int) -> Rect { Rect(x:colX(c),y:y(i),width:width(c),height:rowH) }
    func titleInset(_ idx:Int) -> CGFloat {
        let phases = plan.tasks[idx].phases.count
        return min(width(.title)-61,18+CGFloat(max(0,phases-1))*14+CGFloat(schedule.outline.depth[idx])*16)
    }
    func disclosure(_ idx:Int,_ row:Int) -> Rect {
        Rect(x:colX(.title)+titleInset(idx)-17,y:y(row),width:17,height:rowH)
    }
    func barRect(_ t:Task,_ idx:Int) -> Rect {
        let span = projected[t.id] ?? schedule.dates[t.id]!
        var start = x(span.start), end = x(span.end+1), top = y(idx)
        if let motionGrid,let old = motionGrid.earlier[t.id] {
            let u = motionGrid.shift(t.id)
            start = Motion.mix(x(old.start),start,u)
            end = Motion.mix(x(old.end+1),end,u)
        }
        if let feedback,feedback.progress<1,let old = feedback.bars[t.id] {
            let fraction = pow(1-feedback.progress,3)
            start += (old.minX-start)*fraction; end += (old.maxX-end)*fraction
            top += (old.minY-top)*fraction
        }
        let h:CGFloat = min(16,round(rowH*0.47))
        if t.duration == 0 { return Rect(x:start+unit/2-6,y:top+(rowH-12)/2,width:12,height:12) }
        let pad = min(2,unit*0.1)
        return Rect(x:start+pad,y:top+(rowH-h)/2,width:max(3,end-start-2*pad),height:h)
    }
    var chosen:Task? {
        guard let id = selected, let i = schedule.outline.index[id] else { return nil }
        return plan.tasks[i]
    }
    override var acceptsFirstResponder:Bool { true }
    override init(_ controller: Planner, frame:Rect) {
        super.init(controller,frame:frame)
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(self,selector:#selector(calendarChanged(_:)),name:name,object:nil)
        }
        for s in [vertical,horizontal,chartHorizontal] { addSubview(s) }
        setAccessibilityLabel("项目计划与甘特图")
        refresh(reset:true)
    }
    @objc private func calendarChanged(_ note:Notification) { today = .today }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        if pageZoom > maxPageZoom { pageZoom = maxPageZoom }
        kanban?.frame = Rect(x:0,y:57,width:bounds.width,height:max(0,bounds.height-57))
        vertical.frame = Rect(x:bounds.width-12,y:body,width:12,height:bodyH)
        horizontal.frame = Rect(x:frozen,y:body+bodyH,width:fieldWidth,height:12)
        chartHorizontal.frame = Rect(x:split,y:body+bodyH,width:chartWidth,height:12)
        positionSearch()
        clamp()
        positionEditor()
    }
    func refresh(reset:Bool = false) {
        if reset {
            endFeedback(); priorChangeView = nil; stopReplay(); replayNotice = nil; replayPaused = false
            finder?.panel.close(); finder = nil
            relationPlan = nil; hidePredecessors()
            datePicker?.close(); cellMenu?.close(); labelPicker?.popup.close()
            controls.removeAll(keepingCapacity:true)
            scope = nil; review = nil; axisFocused = false; panOrigin = nil
            collapsed.removeAll(); folded.removeAll(); returnPosition = nil; hideCompleted = false
            chainHold?.cancel(); chainHold = nil; chainOrigin = nil; lit = nil
            pageZoom = 1; zoom = nil; fitOrigin = nil; zeroDay = nil; alignmentOrigin = nil; lens = nil; lensOrigin = nil
            traceDay = nil; pickedLine = nil; routes = []; hoveredRoute = nil; hints = []; drawnSpan = nil
            draftBase = nil; draftSchedule = nil; draftOrigin = nil
            query = ""; filter = ""; search?.removeFromSuperview(); search = nil
            retained = nil; selected = nil; selection.removeAll(); anchor = nil; column = .title
            hover = ""; hoverRow = -1; notification = ""; stopReorder(); pendingLink?.cancel()
            clearPreview()
            scrollX = 0; scrollY = 0; chartScroll = 0
            prefs = plan.layout ?? PlanLayout(); localLayout = nil
            kanban?.closeQuick(); kanban?.removeFromSuperview(); kanban = nil
            returnToCards = false; cardDraft = nil
            cardView = CardPreset(name:"全部任务"); cardScroll.removeAll()
            cardWeek = Day.today.monday; cardFirstColumn = 0
            stackFront.removeAll(); stackExpanded.removeAll()
            personalViews = []
            if let key = cardPreferencesKey,let data = app.preferences.data(forKey:key) {
                do {
                    let values = try JSONDecoder().decode([CardPreset].self,from:data)
                    for value in values { try value.validate() }
                    personalViews = values
                } catch { notification = "个人视图无法读取，已保留原项目。" }
            }
            if plan.agile { showKanban(true) }
            needsLayout = true
        }
        folded = folded.filter { id in schedule.outline.index[id].map(schedule.outline.hasChildren) ?? false }
        foldSpace = 0
        completedCount = plan.tasks.filter { $0.progress==100 }.count
        hiddenCompleted = hideCompleted && review == nil ? schedule.outline.completedBranches : []
        conflictSpans = schedule.overlapSpans()
        idleLater()
        if browsing {
            retained = nil
            expandedRows = grouped(plan,schedule,placeholder:draftBase?.nextId,hidden:hiddenCompleted)
            // First visible header or task at each source index. Both kinds of
            // disclosure can skip straight to the row following their range.
            expandedStart = Array(repeating:expandedRows.count,count:plan.tasks.count+1)
            for i in expandedRows.indices.reversed() {
                switch expandedRows[i] {
                case .task(let k): expandedStart[k] = i
                case .group(let g): expandedStart[g.range.lowerBound] = i
                }
            }
            // A fold can end at a hidden row. Continue at the next visible boundary.
            for i in hiddenCompleted.reversed() where expandedStart[i] == expandedRows.count {
                expandedStart[i] = expandedStart[i+1]
            }
        } else {
            let visibleIDs = lens?.ids(plan,schedule)
            rows = grouped(plan,schedule,query:query,status:filter,placeholder:draftBase?.nextId,visibleIDs:visibleIDs,hidden:hiddenCompleted)
            if let retained,let j = schedule.outline.index[retained],!hiddenCompleted.contains(j),!rows.contains(where:{ if case .task(let k) = $0 { return j==k }; return false }) {
                rows = grouped(plan,schedule,query:query,status:filter,placeholder:draftBase?.nextId,visibleIDs:visibleIDs,retained:retained,hidden:hiddenCompleted)
            } else { retained = nil }
        }
        refreshDisclosure(hold:false)
        if !reset { kanban?.reload() }
        finder?.reload()
    }
    func refreshDisclosure(hold:Bool = true) {
        extraRows = []
        // The former add row may now be an ordinary task, even before the next paint.
        controls.removeAll { $0.0 == "addBottom" || $0.0 == "showCompleted" }
        if browsing {
            if collapsed.isEmpty && folded.isEmpty { rows = expandedRows }
            else {
                var visible = [Row](), i = 0
                let tasks = plan.tasks, outline = schedule.outline
                while i < expandedRows.count {
                    let row = expandedRows[i]
                    visible.append(row)
                    switch row {
                    case .task(let k) where folded.contains(tasks[k].id): i = expandedStart[outline.end[k]]
                    case .group(let g) where collapsed.contains(g.key): i = expandedStart[g.range.upperBound]
                    default: i += 1
                    }
                }
                rows = visible
            }
        }
        foldSpace = 0
        if hold && scrollY > maxY { foldSpace = scrollY }
        indices.removeAll(keepingCapacity:true)
        for (i,row) in rows.enumerated() {
            if case let .task(idx) = row { indices[plan.tasks[idx].id] = i }
        }
        indexLinks(relationPlan ?? plan)
        if let edge = pickedLine, !gantt || !showLinks || indices[edge.link.id] == nil || indices[edge.target] == nil ||
            schedule.outline.index[edge.target].map({ plan.tasks[$0].links.contains(edge.link) }) != true {
            pickedLine = nil
        }
        selection = selection.filter { indices[$0] != nil }
        if let id = selected, indices[id] == nil {
            selected = selection.min { indices[$0]! < indices[$1]! }
            if selected == nil,let old = schedule.outline.index[id],hiddenCompleted.contains(old) {
                // When a status edit hides the current row, stay on its next visible neighbor.
                selectNeighbor(at:old)
            }
        }
        if let id = anchor, indices[id] == nil { anchor = selected }
        clamp()
    }
    func selectNeighbor(at index:Int) {
        var neighbor:Int?
        for case .task(let k) in rows {
            neighbor = plan.tasks[k].id
            if k>=index { break }
        }
        if let neighbor { selected = neighbor; selection = [neighbor]; anchor = neighbor }
    }
    // Only open the groups that contain the destination, keeping other sections folded.
    func revealTask(_ id:Int) {
        guard indices[id] == nil,let index = plan.tasks.firstIndex(where:{ $0.id == id }) else { return }
        if hiddenCompleted.contains(index) { hideCompleted = false }
        if !browsing { clearFilter() }
        var cursor = index
        while let parent = plan.tasks[cursor].parentId {
            folded.remove(parent)
            cursor = schedule.outline.index[parent]!
        }
        for case let .group(group) in grouped(plan,schedule) where group.range.contains(index) {
            collapsed.remove(group.key)
        }
        refresh()
    }
    func saveLayout() {
        guard prefs != (plan.layout ?? PlanLayout()) else { return }
        if app.trial != nil || review != nil || localLayout != nil { return }
        app.plan.layout = prefs
        if !plan.agile && NSApp.delegate === app && plan.fields?.columns.isEmpty != false {
            do { app.preferences.set(try encoder.encode(prefs),forKey:"defaultLayout") }
            catch { app.problem(error) }
        }
        if app.url != nil {
            do { try app.autosave(source:"手动",summary:"调整排版") }
            catch {
                app.dirty = true; window?.isDocumentEdited = true
                app.rememberSession(); app.problem(error)
            }
        }
    }
    func clamp() {
        dismissMarker()
        if foldSpace>0 && scrollY<foldSpace { foldSpace = max(0,scrollY) }
        scrollY = round(max(0,min(maxY,scrollY)))
        scrollX = round(max(0,min(maxX,scrollX)))
        chartScroll = max(minChart,min(maxChart,chartScroll))
        if horizontal.frame.minX != frozen || horizontal.frame.width != fieldWidth { needsLayout = true }
        vertical.update(scrollY,bodyH,maxY)
        horizontal.update(scrollX,fieldWidth,maxX)
        chartHorizontal.update(chartScroll-minChart,chartWidth,maxChart-minChart)
        needsDisplay = true
    }
    func revealColumn(_ c:Column) {
        guard !isFrozen(c), columns.contains(c) else { return }
        let left = colX(c)
        if left < frozen || width(c) > fieldWidth { scrollX += left-frozen }
        else if left+width(c) > tableWidth { scrollX += left+width(c)-tableWidth }
    }
    func select(_ id:Int?, _ c:Column = .title, reveal:Bool = true, extend:Bool = false, toggle:Bool = false) {
        if id != selected || c != .pred || extend || toggle { hidePredecessors() }
        traceDay = nil; pickedLine = nil
        if selected != id && !cycleEdges.isEmpty { clearPreview() }
        if let kept = retained,id != kept,!extend,!toggle {
            retained = nil
            let previous = id.flatMap { indices[$0] }
            refresh()
            if let id,let previous,let current = indices[id] { scrollY += CGFloat(current-previous)*rowH; clamp() }
        }
        if extend, let anchor, let first = indices[anchor], let id, let last = indices[id] {
            selection.removeAll()
            for row in rows[min(first,last)...max(first,last)] {
                if case let .task(index) = row { selection.insert(plan.tasks[index].id) }
            }
            selected = id
        } else if toggle, let id {
            if !selection.insert(id).inserted {
                selection.remove(id)
                selected = plan.tasks.first { selection.contains($0.id) }?.id
            } else { selected = id }
            anchor = selected
        } else {
            selected = id; anchor = id
            selection = id.map { [$0] } ?? []
        }
        column = c; axisFocused = false; idleLater()
        if reveal, let id = selected, let i = indices[id] {
            if y(i) < body { scrollY -= body-y(i) }
            if y(i)+rowH > body+bodyH { scrollY += y(i)+rowH-body-bodyH }
            revealColumn(c)
            clamp()
        }
        needsDisplay = true
    }
    func flash(_ msg:String) {
        notification = msg; notificationToken += 1
        let token = notificationToken; needsDisplay = true; kanban?.needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline:.now()+3.6) { [weak self] in
            if let self, self.notificationToken == token { self.notification = ""; self.needsDisplay = true; self.kanban?.needsDisplay = true }
        }
    }
    func drawGrid(_ visible:Range<Int>) {
        let left = Rect(x:0,y:top,width:tableWidth,height:bodyH+body-top)
        clipped(left) { table(visible) }
        drawChart(visible)
    }
    func drawChart(_ visible:Range<Int>) {
        if gantt {
            let right = Rect(x:split,y:top,width:chartWidth+12,height:bodyH+body-top)
            clipped(right) { timeline(visible) }
            box(Rect(x:split-1,y:top,width:1,height:body+bodyH-top),Ink.split)
            box(Rect(x:split-3,y:top+16,width:5,height:16),Ink.line,2.5)
        }
        box(Rect(x:0,y:body-1,width:bounds.width,height:1),Ink.rule)
        if gantt { drawTraceHeader() }
    }
    override func draw(_ dirtyRect:Rect) {
        box(bounds,Ink.paper)
        controls.removeAll(keepingCapacity:true)
        routes.removeAll(keepingCapacity:true)
        chartLabels.removeAll(keepingCapacity:true)
        chartDetails.removeAll(keepingCapacity:true)
        toolbar()
        if let kanban {
            kanban.needsDisplay = true
            return
        }
        if let replay {
            replay.draw(in:Rect(x:0,y:top,width:bounds.width,height:body+bodyH-top))
            drawReplayControls()
            return
        }
        let first = max(0,min(rows.count,rowAt(body)))
        let visible = first..<max(first,min(rows.count,rowAt(body+bodyH)+1))
        drawGrid(visible)
        if feedback != nil,editor == nil { drawFeedback(visible) }
        drawAttention(visible)
        if let reorder { drawReorder(reorder,visible) }
        drawEntryHints()
        if rows.isEmpty && !hiddenCompleted.isEmpty && browsing {
            let show = Rect(x:16,y:body+rowH+16,width:min(242,tableWidth-24),height:30)
            box(show,Ink.focus,6)
            label("已隐藏 \(hiddenCompleted.count) 项已完成任务，点击显示",show,12,Ink.blue,.medium,.center)
            hit("showCompleted",show,"显示已完成任务  ⌘4")
        } else if rows.isEmpty && !browsing {
            label(hideCompleted ? "无匹配项，试试显示已完成任务":"没有符合条件的任务",Rect(x:20,y:body+17,width:tableWidth-24,height:24),13,Ink.sub)
        }
        if let review { drawReview(review) }
        else if let trial = app.trial { drawTrial(trial) }
        footer()
        if replayNotice != nil { drawReplayControls() }
        drawMarker()
        if case .header(let motion) = drag,motion.moving { drawColumnMotion(motion) }
    }
    func hit(_ name:String,_ r:Rect,_ help:String = "") { controls.append((name,r,help)) }
    func button(_ key:String,_ rect:Rect,_ symbol:String,_ title:String = "",_ hint:String = "",primary:Bool = false, active:Bool = false, caret:Bool = false, disabled:Bool = false, border:Bool = false) {
        let sync = key == "feishu" ? app.coordinator.feishuActivity:nil
        let active = active || sync != nil
        let hint = sync.map { $0+" · 可继续编辑，后续修改需再次同步" } ?? hint
        let symbol = sync == nil ? symbol:"arrow.triangle.2.circlepath"
        let over = (hover == key || key == "insertHere" && hover == "addMore") && !disabled
        if !disabled {
            if key == "insertHere" {
                let (menu,main) = rect.divided(atDistance:24,from:.maxXEdge)
                hit(key,main,hint)
                hit("addMore",menu,"新增里程碑或批量粘贴")
            } else { hit(key,rect,hint) }
        }
        if border { box(rect,Ink.rule,7); box(rect.insetBy(dx:1,dy:1),Ink.paper,6) }
        if primary { box(rect,over ? NSColor(0x244DD1) : Ink.primary,7) }
        else if active || over { box(rect,active ? Ink.focus : Ink.stage,6) }
        let c:NSColor = primary ? .white : (disabled ? Ink.disabled : (active ? Ink.blue : Ink.sub))
        let cx = title.isEmpty ? rect.midX : rect.minX + 16
        if sync != nil,!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let context = NSGraphicsContext.current!.cgContext
            context.saveGState(); context.translateBy(x:cx,y:rect.midY)
            context.rotate(by:ProcessInfo.processInfo.systemUptime.truncatingRemainder(dividingBy:1)*2 * .pi)
            icon(symbol,0,0,13,c); context.restoreGState()
        } else if !symbol.isEmpty { icon(symbol,cx,rect.midY,13,c) }
        let dx:CGFloat = symbol.isEmpty ? 8 : 29
        let nameRect = Rect(x:rect.minX+dx,y:rect.minY,width:rect.width-dx-(caret ? 18 : 5),height:rect.height)
        if !title.isEmpty { label(title,nameRect,12.5,primary || active || disabled ? c : Ink.text,.medium) }
        if caret { icon("chevron.down",rect.maxX-12,rect.midY,9,c) }
    }
    func appearanceButton(_ left:CGFloat) {
        let dark = effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        button("toggleTheme",Rect(x:left,y:13,width:24,height:31),dark ? "sun.max":"moon","","切到"+(dark ? "浅色":"深色"))
        icon("chevron.down",left+29,29,8,Ink.sub)
        hit("appearance",Rect(x:left+24,y:13,width:12,height:31),"跟随系统、浅色或深色")
    }
    func captionButton(at x:CGFloat,width:CGFloat) {
        let fields = captionMode
        let labels = GanttField.allCases.filter(fields.contains).map(\.label)
        let summary = fields.isEmpty ? "已隐藏" : (fields == GanttField.standard ? "名称＋工期":"自选 \(fields.count) 项")
        let hint = fields.isEmpty ? "选择甘特图标注":"甘特图标注 · "+labels.joined(separator:"、")
        button("captionPicker",Rect(x:x,y:64,width:width,height:30),width>=82 ? "textformat":"",
               width>=148 ? "标注 · "+summary:"标注",hint,active:labelPicker != nil,caret:true,border:true)
    }
    func toolbar() {
        let w = bounds.width
        if w < 620 {
            button("home",Rect(x:8,y:12,width:32,height:32),"house","","最近项目",border:true)
            let right = w-188
            if search == nil {
                let title = Rect(x:49,y:plan.agile ? 6:11,width:right-72,height:plan.agile ? 22:34)
                label(plan.name,title,14,Ink.text,.semibold)
                icon("chevron.down",title.maxX+8,title.midY,9,Ink.sub)
                hit("project",Rect(x:43,y:title.minY,width:right-47,height:title.height),"项目与文件")
                if plan.agile { projectSubtitle("敏捷项目",at:49,width:right-62) }
            }
            for (i,v) in [("search","magnifyingglass","搜索"),("analysis","chart.xyaxis.line","分析"),("save","square.and.arrow.down","保存"),("feishu","icloud.and.arrow.up","后台同步当前快照  ⌥⌘S · 右键打开云表或管理绑定"),("export","square.and.arrow.up","导出")].enumerated() {
                button(v.0,Rect(x:right+CGFloat(i)*36,y:12,width:34,height:32),v.1,"",v.2)
            }
            box(Rect(x:0,y:56,width:w,height:1),Ink.rule)
            if kanban != nil { return }
            button("insertHere",Rect(x:10,y:64,width:80,height:30),"plus",selected == nil ? "新增":"上插","⌘↩ 原位插入",primary:true,caret:true)
            let tools = [("undo","arrow.uturn.backward","撤销"),("filter","line.3.horizontal.decrease.circle","筛选"),("columns","tablecells","列与行距")]
            for (i,v) in tools.suffix(gantt && w<450 ? 2:3).enumerated() {
                button(v.0,Rect(x:96+CGFloat(i)*34,y:64,width:32,height:30),v.1,"",v.2)
            }
            if gantt {
                button("critical",Rect(x:w-247,y:64,width:32,height:30),"point.3.connected.trianglepath.dotted","","关键路径",active:highlightCritical)
                captionButton(at:w-212,width:55)
                button("scale",Rect(x:w-154,y:64,width:70,height:30),"","刻度","时间刻度  ⌥ 滚轮",caret:true,border:true)
            }
            button("table",Rect(x:w-78,y:64,width:33,height:30),"list.bullet","","表格",active:!gantt)
            button("chart",Rect(x:w-43,y:64,width:33,height:30),"chart.bar.xaxis","","甘特图",active:gantt)
            box(Rect(x:0,y:top-1,width:w,height:1),Ink.rule)
            return
        }
        if w < 1080 { compactToolbar(); return }
        button("home",Rect(x:15,y:12,width:36,height:34),"house","","返回最近项目  ⇧⌘0",border:true)
        let nameW = min(w-(search == nil ? 736 : 882),max(94,ceil((plan.name as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:16,weight:.semibold)]).width)+4))
        let titleRect = Rect(x:62,y:7,width:nameW,height:23)
        label(plan.name,titleRect,16,Ink.text,.semibold)
        icon("chevron.down",titleRect.maxX+9,19,10,Ink.sub)
        hit("project",Rect(x:58,y:4,width:nameW+25,height:26),"项目设置、新建、打开和另存为")
        let range = schedule.allPending ? "日期待排":"\(schedule.projectStart)   –   \(schedule.end)    /    \(schedule.workCount) 个工作日"
        let status = review != nil ? "预览":app.trial != nil ? "试排" : app.dirty ? "未保存" : (app.draft ? "草稿" : (app.url != nil ? "已保存" : (app.demo != nil ? "示例" : "新项目")))
        let badge = Rect(x:titleRect.maxX+25,y:10,width:status.count == 2 ? 39 : 54,height:18)
        box(badge,app.dirty ? Ink.sand : Ink.stage,5)
        label(status,badge,10.5,app.dirty ? Ink.warn : Ink.sub,.medium,.center)
        hit("save",badge,"保存项目  ⌘S")
        let offset:CGFloat = search == nil ? 0 : 168
        if search != nil && w < 1100 {
            button("analysis",Rect(x:w-607,y:13,width:33,height:31),"chart.xyaxis.line","","排期、交付、执行与基线 · ⌘K 查找功能",active:highlightCritical || baseline != nil)
            button("history",Rect(x:w-570,y:13,width:33,height:31),"clock.arrow.circlepath","","版本历史  ⇧⌘Y",disabled:app.url == nil)
        } else {
            button("analysis",Rect(x:w-533-offset,y:13,width:83,height:31),"chart.xyaxis.line","分析","排期、交付、执行与基线 · ⌘K 查找功能",active:highlightCritical || baseline != nil,caret:true)
            button("history",Rect(x:w-447-offset,y:13,width:79,height:31),"clock.arrow.circlepath","历史","版本历史  ⇧⌘Y",disabled:app.url == nil)
        }
        let themeX = w-(search != nil && w<1100 ? 644:570+offset)
        let showFind = badge.maxX+108<=themeX
        projectSubtitle(range,at:62,width:min(315,themeX-(showFind ? 164:67)))
        if showFind {
            button("findAction",Rect(x:themeX-97,y:13,width:91,height:31),"command","找功能","查找功能与快捷键  ⌘K",border:true)
        }
        appearanceButton(themeX)
        if search == nil { button("search",Rect(x:w-363,y:13,width:32,height:31),"magnifyingglass","","搜索任务  ⌘F") }
        button("open",Rect(x:w-324,y:13,width:32,height:31),"folder","","打开项目  ⌘O")
        button("save",Rect(x:w-287,y:13,width:32,height:31),"square.and.arrow.down","","保存项目  ⌘S")
        button("feishu",Rect(x:w-249,y:13,width:34,height:31),"icloud.and.arrow.up","","后台同步当前快照  ⌥⌘S · 右键打开云表或管理绑定")
        button("calendar",Rect(x:w-211,y:13,width:98,height:31),"calendar","工作日历","每周休息日、法定假期和补班")
        button("export",Rect(x:w-107,y:13,width:89,height:31),"square.and.arrow.up","导出","导出全部任务",caret:true,border:true)
        box(Rect(x:0,y:56,width:w,height:1),Ink.rule)
        if kanban != nil { return }
        button("insertHere",Rect(x:16,y:64,width:102,height:30),"plus",selected == nil ? "新增任务":"上方插入","原位新增  ⌘↩",primary:true,caret:true)
        button("after",Rect(x:125,y:64,width:73,height:30),"rectangle.stack.badge.plus","下插","在所选任务下方插入  ⇧⌘I",disabled:selected == nil)
        let lineSelected = pickedLine != nil
        button("edit",Rect(x:198,y:64,width:70,height:30),"slider.horizontal.3",lineSelected ? "依赖":(selection.count > 1 ? "批量":"详情"),lineSelected ? "编辑依赖  ↩":"编辑所选任务  空格",active:selection.count > 1,disabled:selected == nil && !lineSelected)
        button("delete",Rect(x:268,y:64,width:30,height:30),"trash","",lineSelected ? "只解除选中依赖  ⌫":"删除选中任务  ⌘⌫",disabled:selected == nil && !lineSelected)
        box(Rect(x:308,y:70,width:1,height:18),Ink.rule)
        button("undo",Rect(x:317,y:64,width:32,height:30),"arrow.uturn.backward","","撤销  ⌘Z",disabled:app.past.isEmpty)
        button("redo",Rect(x:351,y:64,width:32,height:30),"arrow.uturn.forward","","重做  ⇧⌘Z",disabled:app.future.isEmpty)
        button("filter",Rect(x:394,y:64,width:92,height:30),"line.3.horizontal.decrease.circle",filter.isEmpty ? "筛选" : (filter.count>3 ? "已筛选":filter),filter.isEmpty ? "按状态筛选":"当前筛选 · "+filter,active:!filter.isEmpty,caret:true)
        button("columns",Rect(x:488,y:64,width:82,height:30),"tablecells","列","显示列与行距",caret:true)
        button("task/outdent",Rect(x:574,y:64,width:33,height:30),"decrease.indent","","升为同级任务  ⌥←",disabled:selected == nil || !browsing)
        button("task/indent",Rect(x:609,y:64,width:33,height:30),"increase.indent","","移为上一项的子任务  ⌥→",disabled:selected == nil || !browsing)
        let compactViews = gantt && w<1238
        if gantt {
            let right = compactViews ? w+93:w
            let width:CGFloat = w>=1320 ? 148:82
            let picker = right-333-width
            let full = picker>=820
            button("critical",Rect(x:picker-(full ? 174:106),y:64,width:full ? 102:34,height:30),"point.3.connected.trianglepath.dotted",full ? "关键路径":"","显示关键路径  ⌘3",active:highlightCritical)
            button("today",Rect(x:picker-70,y:64,width:65,height:30),"scope","今天","定位到今天")
            captionButton(at:picker,width:width)
            button("scale",Rect(x:right-327,y:64,width:102,height:30),"",zeroDay != nil ? "里程碑对齐":(zoom == nil ? scale.label:"自由缩放"),"时间刻度  ⌥ 滚轮",caret:true,border:true)
            button("links",Rect(x:right-218,y:64,width:32,height:30),"link","","显示依赖线",active:showLinks)
        }
        if compactViews {
            button("table",Rect(x:w-78,y:64,width:33,height:30),"list.bullet","","表格")
            button("chart",Rect(x:w-43,y:64,width:33,height:30),"chart.bar.xaxis","","甘特图",active:true)
            box(Rect(x:0,y:top-1,width:w,height:1),Ink.rule)
            return
        }
        let segment = Rect(x:w-171,y:63,width:153,height:32)
        box(segment,Ink.stage,8)
        let a = Rect(x:w-169,y:65,width:68,height:28), b = Rect(x:w-100,y:65,width:80,height:28)
        box(gantt ? b : a,Ink.paper,6)
        for (r,key,sym,name,on) in [(a,"table","list.bullet","表格",!gantt),(b,"chart","chart.bar.xaxis","甘特图",gantt)] {
            hit(key,r,name)
            icon(sym,r.minX+16,r.midY,12,on ? Ink.blue : Ink.sub)
            label(name,Rect(x:r.minX+29,y:r.minY,width:47,height:28),12,on ? Ink.blue : Ink.sub,.medium)
        }
        box(Rect(x:0,y:top-1,width:w,height:1),Ink.rule)
    }
    func projectSubtitle(_ range:String,at x:CGFloat,width:CGFloat) {
        let r = Rect(x:x,y:30,width:width,height:19)
        if let kanban {
            label("\(kanban.modeName)  ·  \(kanban.resultIDs.count) / \(plan.tasks.count) 项任务",r,11.5,Ink.sub)
        } else if plan.agile && app.trial == nil && review == nil {
            icon("rectangle.split.3x1",x+7,r.midY,11,Ink.blue)
            label("返回看板",r.offsetBy(dx:20,dy:0),11.5,Ink.blue,.medium)
            hit("kanban",Rect(x:x-3,y:30,width:88,height:22),"返回敏捷看板")
            if width>250 { label(range,Rect(x:x+91,y:r.minY,width:width-91,height:r.height),11,Ink.sub) }
        } else {
            let cards = app.trial == nil && review == nil && presentation == nil && width >= 165
            let length = min(width-(cards ? 72:0),244)
            label(range,Rect(x:x,y:r.minY,width:length,height:r.height),11,Ink.sub,.regular,.left,digits:true)
            hit("deliveryHistory",Rect(x:x,y:r.minY,width:length,height:r.height),"\(range) · 追溯交付日期变化")
            if cards {
                icon("rectangle.split.3x1",x+length+8,r.midY,11,Ink.blue)
                label("看板",Rect(x:x+length+20,y:r.minY,width:45,height:r.height),11.5,Ink.blue,.medium)
                hit("kanban",Rect(x:x+length,y:r.minY,width:65,height:r.height),"在看板、清单、自由板或交期日历查看")
            }
        }
    }
    func compactToolbar() {
        let w = bounds.width
        button("home",Rect(x:10,y:12,width:32,height:32),"house","","最近项目",border:true)
        let maxName = min(max(72,w-(search == nil ? 432:544)),max(62,ceil((plan.name as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:15,weight:.semibold)]).width)+5))
        label(plan.name,Rect(x:49,y:7,width:maxName,height:23),15,Ink.text,.semibold)
        icon("chevron.down",maxName+56,18,10,Ink.sub)
        hit("project",Rect(x:47,y:4,width:maxName+19,height:25),"项目与文件")
        let tag = app.dirty ? "未保存":(app.draft ? "草稿":(app.url == nil ? "示例":"已保存"))
        let badge = Rect(x:maxName+74,y:10,width:51,height:17)
        box(badge,app.dirty ? Ink.sand:Ink.stage,4)
        label(tag,badge,10.5,app.dirty ? Ink.warn:Ink.sub,.medium,.center)
        projectSubtitle(schedule.allPending ? "日期待排":"\(schedule.projectStart) – \(schedule.end)",at:49,width:min(246,w-(search == nil ? 357:454)))
        let items = [("search","magnifyingglass","搜索"),("appearance","circle.lefthalf.filled","外观"),("analysis","chart.xyaxis.line","分析"),("history","clock.arrow.circlepath","历史"),("save","square.and.arrow.down","保存"),("feishu","icloud.and.arrow.up","后台同步当前快照  ⌥⌘S · 右键打开云表或管理绑定"),("calendar","calendar","工作日历"),("export","square.and.arrow.up","导出")]
        for (i,v) in items.enumerated() where i != 0 || search == nil {
            if v.0 == "appearance" { appearanceButton(w-267); continue }
            button(v.0,Rect(x:w-301+CGFloat(i)*37,y:12,width:34,height:32),v.1,"",v.2,active:v.0=="save" && app.dirty)
        }
        if kanban != nil { return }
        box(Rect(x:0,y:56,width:w,height:1),Ink.rule)
        button("insertHere",Rect(x:10,y:64,width:86,height:30),"plus",selected == nil ? "新增":"上插","⌘↩ 原位插入",primary:true,caret:true)
        let tools = [("insert","rectangle.stack.badge.plus","插入"),("edit","slider.horizontal.3","详情"),("undo","arrow.uturn.backward","撤销"),("redo","arrow.uturn.forward","重做"),("filter","line.3.horizontal.decrease.circle","筛选"),("columns","tablecells","列与行距")]
        let compact = w<661 && gantt ? tools.filter { $0.0 != "insert" && $0.0 != "redo" }:tools
        for (i,v) in compact.enumerated() {
            button(v.0,Rect(x:101+CGFloat(i)*36,y:64,width:34,height:30),v.1,"",v.2,active:v.0=="filter" && !browsing)
        }
        if gantt {
            let width:CGFloat = w<750 ? 58:82
            let picker = w-208-width
            let full = w>=750
            button("critical",Rect(x:picker-(full ? 136:70),y:64,width:full ? 100:33,height:30),"point.3.connected.trianglepath.dotted",full ? "关键路径":"","关键路径  ⌘3",active:highlightCritical)
            button("today",Rect(x:picker-35,y:64,width:33,height:30),"scope","","今天")
            captionButton(at:picker,width:width)
            button("scale",Rect(x:w-204,y:64,width:90,height:30),"",zoom == nil ? scale.label:"自由缩放","时间刻度",caret:true,border:true)
            button("links",Rect(x:w-112,y:64,width:33,height:30),"link","","依赖线",active:showLinks)
        }
        button("table",Rect(x:w-78,y:64,width:33,height:30),"list.bullet","","表格",active:!gantt)
        button("chart",Rect(x:w-43,y:64,width:33,height:30),"chart.bar.xaxis","","甘特图",active:gantt)
        box(Rect(x:0,y:top-1,width:w,height:1),Ink.rule)
    }
}
