import Cocoa

// List, calendar and free board are three presentations of the same result.
// Only visible rows and cards are drawn. Scrolling never creates another editor.
final class CardCanvas:NSView {
    unowned let host:KanbanView
    var board:Board { host.board }
    var mode:String { host.mode }
    var space:CardWorkspace { host.app.plan.cardWorkspace ?? CardWorkspace() }
    var currentIDs:[Int] { host.resultIDs }
    var calendar = [(day:Day?,rect:Rect,ids:[Int])]()
    var calendarItems = [(id:Int,rect:Rect)]()
    var tileIDs = [Int]()
    var locations = [Int:Rect]()
    var groups = [Int:[Int]]()
    var totals = [Int:Int]()
    var stacksWithPhases = Set<Int>()
    var stackRoot = [Int:Int]()
    var manualSelection = Set<Int>()
    var freeColumns:Int { max(1,Int((max(600,canvasSize.width)-16)/290)) }
    var visibleCardIDs:[Int] {
        guard mode=="free",!groups.isEmpty else { return currentIDs }
        let faces = Set(tileIDs.map(itemID))
        return currentIDs.filter(faces.contains)
    }
    var expanded:Set<Int> {
        get { board.stackExpanded }
        set { board.stackExpanded = newValue }
    }
    var front:[Int:Int] {
        get { board.stackFront }
        set { board.stackFront = newValue }
    }
    var noteLocations = [String:Rect]()
    var canvasSize = NSSize.zero
    var dirtyLayout = true
    var press:(point:Point,id:Int?,note:String?,key:String,rect:Rect,clicks:Int)?
    var translation = NSSize.zero
    var hover:(id:Int,key:String)?
    var dragPoint:Point?
    var stackHover:(target:Int,point:Point)?
    var stackTimer:Timer?
    var stackPreview:Int?
    var lastWheel = TimeInterval(0)
    var animation:Timer?
    var rolling:(id:Int,before:Task,after:Task,direction:CGFloat,percent:CGFloat)?
    let rowH:CGFloat = 48
    let tileSize = NSSize(width:270,height:132)
    override var isFlipped:Bool { true }
    init(_ view:KanbanView) {
        host = view
        super.init(frame:.zero)
        setAccessibilityLabel(view.modeName)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.mouseMoved,.activeInKeyWindow,.inVisibleRect],owner:self))
    }
    required init?(coder:NSCoder) { fatalError() }
    override func viewWillMove(toWindow window:NSWindow?) {
        if window == nil { animation?.invalidate(); stopGesture() }
        super.viewWillMove(toWindow:window)
    }
    func refresh() {
        stopGesture(); hover = nil; dirtyLayout = true
        animation?.invalidate(); rolling = nil
        if let clip = enclosingScrollView { resize(to:clip.contentSize) }
        needsDisplay = true
    }
    func resize(to size:NSSize) {
        guard dirtyLayout || canvasSize != size else { return }
        canvasSize = size; dirtyLayout = false
        var w = size.width, h = size.height
        switch mode {
        case "list":
            w = max(w,720)
            h = max(h,CGFloat(currentIDs.count+1)*rowH+36)
        case "calendar":
            calendar.removeAll(); calendarItems.removeAll()
            w = max(w,900)
            let width = floor(w/7), start = host.week
            var buckets = [[Int]](repeating:[],count:16)
            for id in currentIDs {
                let bucket = host.task(id)?.due.map { (0..<14).contains($0-start) ? $0-start:15 } ?? 14
                buckets[bucket].append(id)
            }
            var y:CGFloat = 32
            for week in 0..<2 {
                let count = buckets[(week*7)..<(week*7+7)].map(\.count).max() ?? 0
                let height = max(134,CGFloat(count)*33+43)
                for day in 0..<7 {
                    let i = week*7+day
                    let r = Rect(x:CGFloat(day)*width,y:y,width:width,height:height)
                    calendar.append((start+i,r,buckets[i]))
                    for (j,id) in buckets[i].enumerated() {
                        calendarItems.append((id,Rect(x:r.minX+5,y:y+33+CGFloat(j)*33,width:width-10,height:29)))
                    }
                }
                y += height
            }
            let cols = max(1,Int(w/214))
            for i in 14...15 where i==14 || !buckets[i].isEmpty {
                y += 12
                let height = max(77,CGFloat((buckets[i].count+cols-1)/cols)*35+43)
                calendar.append((nil,Rect(x:0,y:y,width:w,height:height),buckets[i]))
                let cw = floor((w-8)/CGFloat(cols))
                for (j,id) in buckets[i].enumerated() {
                    calendarItems.append((id,Rect(x:8+CGFloat(j%cols)*cw,y:y+33+CGFloat(j/cols)*35,width:cw-7,height:30)))
                }
                y += height
            }
            h = max(h,y+4)
        case "free":
            w = max(w,600)
            let doc = space, visible = Set(currentIDs)
            groups.removeAll(); totals.removeAll(); stacksWithPhases.removeAll(); stackRoot.removeAll(); locations.removeAll(); tileIDs.removeAll(); noteLocations.removeAll()
            let layout = CardLayout(host.app.plan,columns:freeColumns)
            var covered = Set<Int>()
            for stack in doc.stacks {
                let ids = stack.ids.filter(visible.contains)
                guard let key = ids.first else { continue }
                groups[key] = ids
                totals[key] = stack.ids.count
                if stack.ids.contains(where:board.schedule.isPhase) { stacksWithPhases.insert(key) }
                for id in ids { stackRoot[id] = key }
                if !expanded.contains(key) {
                    covered.formUnion(ids.dropFirst())
                    if let selected = board.selected, ids.contains(selected) { front[key] = selected }
                    else if let old = front[key], !ids.contains(old) { front[key] = key }
                }
            }
            for t in host.app.plan.tasks where visible.contains(t.id) && !covered.contains(t.id) {
                let pos = layout.points[t.id]!
                let r = Rect(origin:Point(x:pos.x,y:pos.y),size:tileSize)
                locations[t.id] = r; tileIDs.append(t.id)
                w = max(w,r.maxX+56); h = max(h,r.maxY+83)
            }
            for n in doc.notes {
                let r = Rect(x:n.x,y:n.y,width:232,height:130)
                noteLocations[n.id] = r
                w = max(w,r.maxX+56); h = max(h,r.maxY+60)
            }
            if host.paneMode == nil && !covered.isEmpty && !board.selection.isEmpty {
                board.selection.formIntersection(visibleCardIDs)
                if let id=board.anchor,!board.selection.contains(id) { board.anchor = board.selected }
            }
            if let id = board.selected,let i = tileIDs.firstIndex(where:{ itemID($0)==id }) { tileIDs.append(tileIDs.remove(at:i)) }
        default: break
        }
        setFrameSize(NSSize(width:w,height:h))
    }
    func reveal(_ id:Int) {
        if mode=="free" {
            let anchor = groups.first(where:{ !expanded.contains($0.key) && $0.value.contains(id) })?.key ?? id
            if let r = locations[anchor] {
                front[anchor] = id
                if let i = tileIDs.firstIndex(of:anchor) { tileIDs.append(tileIDs.remove(at:i)) }
                scrollToVisible(r.insetBy(dx:-8,dy:-18))
            }
        } else if mode=="calendar" {
            if let item = calendarItems.first(where:{ $0.id==id }) { scrollToVisible(item.rect) }
        } else if let i = currentIDs.firstIndex(of:id) { scrollToVisible(rowRect(i)) }
    }
    func rowRect(_ i:Int)->Rect {
        Rect(x:0,y:CGFloat(i)*rowH+33,width:bounds.width,height:rowH)
    }
    func cells(_ r:Rect)->[(String,Rect)] {
        let fields:[(String,CGFloat)] = [("status",39),("title",r.width-540),("phase",103),("priority",71),("owner",121),("due",99),("progress",66),("note",40)]
        var x = r.minX
        return fields.map { key,w in
            defer { x += w }
            return (key,Rect(x:x+2,y:r.minY+3,width:w-4,height:r.height-6))
        }
    }
    override func draw(_ dirty:Rect) {
        box(dirty,Ink.paper)
        switch mode {
        case "list":
            let header = Rect(x:0,y:0,width:bounds.width,height:33)
            box(header,Ink.rail,6)
            for (key,r) in cells(header) {
                if ["status","note"].contains(key) { icon(key=="status" ? "checkmark.circle":"note.text",r.midX,r.midY,13) }
                else {
                    let order = host.query.sort.first { $0.key==key }
                    let symbol = order.map { $0.descending ? " ↓":" ↑" } ?? ""
                    label(host.fieldName(key)+symbol,r.insetBy(dx:5,dy:0),12,order == nil ? Ink.sub:Ink.blue,.medium)
                }
            }
            let a = max(0,Int((dirty.minY-33)/rowH))
            let b = max(a,min(currentIDs.count,Int((dirty.maxY-33)/rowH)+1))
            for i in a..<b {
                guard let task = host.task(currentIDs[i]) else { continue }
                let r = rowRect(i), lane = task.kanbanLane
                if board.selection.contains(task.id) || host.highlighted.contains(task.id) { box(r,Ink.focus,6) }
                if let mark = board.displayedMarks[task.id] {
                    box(r,mark.ink.withAlphaComponent(0.13),6)
                    box(Rect(x:r.minX,y:r.minY+3,width:4,height:r.height-6),mark.ink,2)
                }
                line(0,r.maxY-1,r.maxX,r.maxY-1,Ink.rule)
                for (key,area) in cells(r) {
                    let hot = hover?.id == task.id && hover?.key == key
                    if hot { box(area,Ink.stage,5) }
                    var value = "", color = Ink.text
                    switch key {
                    case "status" where board.progressChecks(task).progressConflict != nil:
                        icon("exclamationmark.triangle.fill",area.midX,area.midY,15,Ink.warn)
                    case "status":
                        icon(lane == .done ? "checkmark.circle.fill":lane == .doing ? "circle.lefthalf.filled":"circle",area.midX,area.midY,16,lane.color)
                    case "note":
                        icon(task.blocked != nil ? "exclamationmark.octagon":task.note.isEmpty ? "note.text.badge.plus":"note.text",area.midX,area.midY,14,task.blocked != nil ? Ink.risk:Ink.sub)
                    case "title": value = task.title; color = lane == .done ? Ink.sub:Ink.text
                    case "owner": value = task.owner.isEmpty ? "未指派":task.owner; color = task.owner.isEmpty ? Ink.sub:Ink.text
                    case "phase":
                        let phase = host.cardPhase(task)
                        value = phase.isEmpty ? "未设置":phase; color = Ink.sub
                    case "priority": value = task.priority ?? "—"; color = value=="高" ? Ink.warn:Ink.sub
                    case "due":
                        value = task.due?.short ?? "未设交期"
                        if let day = task.due, lane != .done {
                            if day < board.today { value = "逾期 "+day.short; color = Ink.risk }
                            else if day == board.today { value = "今天"; color = Ink.blue }
                        } else { color = Ink.sub }
                    case "progress": value = task.progressText; color = lane.color
                    default: break
                    }
                    label(value,area.insetBy(dx:5,dy:0),key=="title" ? 14:12.5,hot ? Ink.blue:color,key=="title" ? .medium:.regular)
                }
            }
            let add = rowRect(currentIDs.count)
            icon("plus",add.minX+18,add.midY,13,Ink.blue)
            label("添加任务",add.offsetBy(dx:40,dy:0),13,Ink.blue,.medium)
        case "calendar":
            for i in 0..<7 {
                let r = calendar[i].rect
                box(Rect(x:r.minX,y:0,width:r.width,height:32),Ink.rail)
                label("周"+["一","二","三","四","五","六","日"][i],Rect(x:r.minX,y:0,width:r.width,height:32),12,Ink.sub,.medium,.center)
            }
            for (i,cell) in calendar.enumerated() where cell.rect.intersects(dirty) {
                let r = cell.rect
                let drop = dragPoint.map(r.contains) == true && i<=14
                box(r,drop ? Ink.blue:Ink.grid,cell.day==nil ? 8:0)
                let isToday = cell.day==board.today
                let work = cell.day.map(board.plan.calendar.works) ?? true
                box(r.insetBy(dx:drop ? 2:0.5,dy:drop ? 2:0.5),isToday || drop ? Ink.focus:work ? Ink.paper:Ink.off,cell.day==nil ? 7:0)
                let title = cell.day.map { $0.short+(isToday ? "  今天":"") } ?? ((i==14 ? "未设交期":"其他日期")+"　\(cell.ids.count) 项")
                label(title,Rect(x:r.minX+10,y:r.minY+4,width:r.width-37,height:24),12.5,isToday ? Ink.blue:Ink.sub,.semibold)
                if i<15 { icon("plus",r.maxX-16,r.minY+16,12,Ink.sub) }
                if i==14 && cell.ids.isEmpty { label("把卡片拖到这里可清除目标交期。",r.insetBy(dx:10,dy:0).offsetBy(dx:0,dy:10),12,Ink.faint) }
            }
            for item in calendarItems where item.rect.intersects(dirty) {
                guard let task = host.task(item.id) else { continue }
                let r = item.rect
                let due = task.due, late = task.progress<100 && (due ?? board.today) < board.today
                let conflict = board.progressChecks(task).progressConflict != nil
                let tone = conflict ? Ink.warn:task.blocked != nil || late ? Ink.risk:task.kanbanLane.color
                let selected = board.selection.contains(item.id) || host.highlighted.contains(item.id) || hover?.id==item.id
                box(r,selected ? Ink.blue:tone.withAlphaComponent(0.12),5)
                if selected { box(r.insetBy(dx:1,dy:1),Ink.focus,4) }
                box(Rect(x:r.minX,y:r.minY+2,width:3,height:r.height-4),tone,1)
                if let mark = board.displayedMarks[item.id] {
                    box(r,mark.ink.withAlphaComponent(0.13),5)
                    box(Rect(x:r.maxX-5,y:r.minY+2,width:4,height:r.height-4),mark.ink,2)
                }
                let outside = due.map { $0<host.week || $0>=host.week+14 } == true
                label((conflict ? "⚠ ":"")+(outside ? (due?.short ?? "")+"  ":"")+task.title,r.insetBy(dx:7,dy:0),12.5,Ink.text,.medium)
            }
            if let dragPoint,let id = press?.id,let task = host.task(id) {
                let r = Rect(x:dragPoint.x+5,y:dragPoint.y+6,width:163,height:28)
                box(r,Ink.blue,6); label(task.title,r.insetBy(dx:6,dy:0),12,.white)
            }
        case "free": drawFree(dirty)
        default: break
        }
    }
}
