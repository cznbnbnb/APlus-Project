import Cocoa

// These properties only affect the private, read-only render boards. The document,
// input focus, filters and undo stack never travel through historical states.
final class MotionGrid {
    let start:Day
    var positions = [Int:CGFloat]()
    var concealed = IndexSet()
    var earlier = [Int:Span]()
    var progress = [Int:CGFloat]()
    var oldNumbers = [Int:Int]()
    var numbers:CGFloat = 1
    var delay = [Int:CGFloat]()
    var time:CGFloat = 1
    func shift(_ id:Int) -> CGFloat { Motion.ease(time-(delay[id] ?? 0),0.055,0.83) }
    init(_ start:Day) { self.start = start }
}

struct ReplayViewport {
    var prefs:PlanLayout
    var zoom:CGFloat?
    var scale:CGFloat
    var scroll:CGFloat
    var chart:CGFloat
    var left:CGFloat
    var selection:Set<Int>
    var column:Column
    var folded:Set<Int>
    var collapsed:Set<GroupKey>
    var hideCompleted:Bool
    init(_ board:Board?,layout:PlanLayout?) {
        prefs = board?.prefs ?? layout ?? PlanLayout()
        zoom = board?.zoom; scale = board?.pageZoom ?? 1
        scroll = board?.scrollY ?? 0; chart = board?.chartScroll ?? 0; left = board?.scrollX ?? 0
        selection = board?.selection ?? []; column = board?.column ?? .title
        folded = board?.folded ?? []; collapsed = board?.collapsed ?? []
        hideCompleted = board?.hideCompleted ?? false
    }
}

private enum ReplayRow:Hashable {
    case task(Int), stage(GroupKey)
    init(_ row:Row,plan:Plan) {
        switch row {
        case .task(let i): self = .task(plan.tasks[i].id)
        case .group(let g): self = .stage(g.key)
        }
    }
}

final class ReplayScene {
    let transition:ReplayTransition
    let viewport:ReplayViewport
    let previous:Planner
    let revised:Planner
    var old:Board { previous.board }
    var new:Board { revised.board }
    let from:[Int]
    let to:[Int]
    let grid:MotionGrid
    var framing:ReplayFraming
    let selected:Int?
    let reduced:Bool
    private(set) var size:NSSize = .zero
    private(set) var foldY:CGFloat?
    private var fragments = [Int:RowDissolve]()
    private var strips = [Int:ReplayStrip]()
    private var changedColumns = [Int:[Column]]()
    private let moves:Set<Int>
    private var seams = [CGFloat]()
    private var initialY:CGFloat = 0
    private var initialX:CGFloat = 0
    private var focusX:CGFloat = 0
    private var focus = [(before:CGFloat,after:CGFloat)]()
    private var height:CGFloat { new.rowH }
    private(set) var travel:CGFloat = 0
    private(set) var action:CGFloat = 0
    private(set) var duration:CGFloat = 0
    private(set) var begin:CGFloat = 0
    private(set) var cameraY:CGFloat = 0
    private var far = false
    private var split:Bool { framing.featured.count == 2 }
    var subject:ReplayItem? {
        if let selected { return transition.items.first { $0.id == selected } }
        return framing.featured.first.map { framing.groups[$0].focus } ?? transition.priority
    }
    var title:String {
        if split { return framing.featured.map { framing.groups[$0].label }.joined(separator:" 和 ")+"  ·  同批更新" }
        guard let item = subject else { return transition.impact.summary }
        return item.action.rawValue+"「"+item.name+"」"
    }
    var targetScroll:CGFloat { split ? initialY:(focus.first?.after ?? initialY) }

    init(_ transition:ReplayTransition,viewport:ReplayViewport,size:NSSize,selected:Int? = nil,
         reduced:Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
        self.transition = transition; self.viewport = viewport; self.selected = selected; self.reduced = reduced
        moves = Set(transition.impact.moved.compactMap { $0["id"] })
        func stage(_ plan:Plan,_ schedule:Schedule) -> Planner {
            let controller = Planner()
            controller.plan = plan; controller.schedule = schedule; controller.demo = nil
            let board = Board(controller,frame:Rect(x:0,y:0,width:max(420,size.width),height:max(340,size.height+144)))
            controller.board = board
            board.prefs = viewport.prefs; board.zoom = viewport.zoom
            board.scrollX = viewport.left
            board.folded = viewport.folded; board.collapsed = viewport.collapsed; board.hideCompleted = viewport.hideCompleted
            board.selection = viewport.selection; board.column = viewport.column
            if board.hideCompleted || !board.folded.isEmpty || !board.collapsed.isEmpty { board.refresh() }
            return controller
        }
        let lhs = stage(transition.old,transition.before),rhs = stage(transition.new,transition.after)
        previous = lhs; revised = rhs
        let a = lhs.board!, b = rhs.board!
        // Hidden rows are revealed in the playback only.
        if transition.items.contains(where:{ item in
            guard let id = item.id else { return false }
            return item.oldRow != nil && a.indices[id] == nil || item.newRow != nil && b.indices[id] == nil
        }) {
            for board in [a,b] {
                board.folded = []; board.collapsed = []; board.hideCompleted = false; board.refresh()
            }
        }
        let axis = min(a.startAxis,b.startAxis)
        grid = MotionGrid(axis); a.motionGrid = MotionGrid(axis); b.motionGrid = grid
        grid.oldNumbers = transition.before.outline.index
        for (i,shift) in transition.impact.shifted.enumerated() {
            grid.earlier[shift.id] = shift.before
            grid.delay[shift.id] = shift.direct ? 0 : min(0.155,0.055+CGFloat(i)*0.019)
        }
        for item in transition.items where item.action == .edit || item.action == .cascade || item.action == .finish {
            guard let id = item.id,let i = a.schedule.outline.index[id],let j = b.schedule.outline.index[id] else { continue }
            let prior = a.plan.tasks[i],after = b.plan.tasks[j]
            changedColumns[id] = b.columns.filter { c in
                if c == .id { return false }
                if c == .status && prior.businessState != after.businessState { return true }
                if c == .pred { return prior.links != after.links }
                return c.value(prior,a.schedule.dates[id]!,in:a.schedule.outline) !=
                       c.value(after,b.schedule.dates[id]!,in:b.schedule.outline)
            }
        }
        // An absent row maps to the gap immediately before the next surviving
        // row, even when an earlier edit in this batch renumbered the whole file.
        func anchors(_ board:Board,_ other:Board) -> [Int] {
            var indexes = [ReplayRow:Int]()
            for (i,row) in other.rows.enumerated() { indexes[ReplayRow(row,plan:other.plan)] = i }
            var map = [Int](repeating:other.rows.count,count:board.rows.count+1)
            for i in board.rows.indices.reversed() {
                map[i] = indexes[ReplayRow(board.rows[i],plan:board.plan)] ?? map[i+1]
            }
            return map
        }
        from = anchors(b,a); to = anchors(a,b)
        framing = ReplayFraming([],capacity:0) { _ in nil }
        resize(size)
    }

    func resize(_ size:NSSize) {
        guard self.size != size else { return }
        self.size = size; fragments.removeAll(); strips.removeAll()
        let a = old,b = new,h = height
        for board in [a,b] {
            board.frame.size = NSSize(width:size.width*viewport.scale,height:(size.height+144)*viewport.scale)
            board.pageZoom = viewport.scale
            board.setBoundsSize(NSSize(width:size.width,height:size.height+144))
            board.scrollX = min(board.maxX,viewport.left)
        }
        if viewport.zoom == nil,b.prefs.scale == .fit {
            let unit = min(a.fitUnit,b.fitUnit)
            a.zoom = unit; b.zoom = unit
        }
        let count = max(1,Int(b.bodyH/h))
        initialY = min(max(0,viewport.scroll),max(0,a.maxY))
        initialX = min(viewport.chart,max(a.maxChart,b.maxChart))
        framing = ReplayFraming(transition.items,capacity:count,selected:selected) { item in
            guard let id = item.id else { return nil }
            return b.indices[id] ?? a.indices[id]
        }
        let space = split ? floor((b.bodyH-26)/(2*h))*h : b.bodyH
        focus = framing.featured.map { index in
            let group = framing.groups[index]
            let item = group.changes.first { $0.id == selected } ?? group.focus
            let id = item.id!
            let i = a.indices[id] ?? from[b.indices[id]!]
            let j = b.indices[id] ?? to[i]
            let span = CGFloat(group.upper-group.lower+1)*h
            let before = CGFloat(i)*h
            let inset = min(space*0.39,max(0,(space-span)/2))
            var target = before-inset
            if group.changes.count>1 && selected == nil {
                target = CGFloat(group.lower)*h-max(0,(space-span)/2)
            }
            if !split,before>=initialY,before+h*1.42<=initialY+space,
               CGFloat(group.lower)*h>=initialY,CGFloat(group.upper+1)*h<=initialY+space { target = initialY }
            target = max(0,min(target,CGFloat(a.rows.count+2)*h-space))
            if split { target = round(target/h)*h }
            let after = max(0,min(target+CGFloat(j-i)*h,CGFloat(b.rows.count+2)*h-space))
            // A real move must cross rows instead of being cancelled by the camera.
            if item.action == .move || (selected != nil && group.changes.count>1) {
                let at = CGFloat(j)*h
                if at>=initialY,at+h<=initialY+space { return (initialY,initialY) }
                let centered = max(0,min(at-space*0.39,CGFloat(b.rows.count+2)*h-space))
                return (centered,centered)
            }
            return (target,after)
        }
        if focus.isEmpty { focus = [(initialY,initialY)] }
        cameraY = initialY
        focusX = initialX
        if b.gantt,let id = subject?.id,let span = b.schedule.dates[id] ?? a.schedule.dates[id] {
            let bar = CGFloat(span.start-b.startAxis)*b.unit
            if bar<initialX || bar>initialX+b.chartWidth-12 {
                focusX = max(0,min(max(a.maxChart,b.maxChart),bar-b.chartWidth*0.30))
            }
        }
        let distance = abs(focus[0].before-initialY)
        far = distance>max(h*52,b.bodyH*3.3)
        travel = split ? 0.94 : far ? 1.23 : distance>1 || abs(focusX-initialX)>1 ? min(1.17,0.34+distance/h*0.038):0
        begin = reduced ? 0 : travel+(travel>0 ? 0.21:0.09)
        if !transition.impact.removed.isEmpty { action = Motion.death }
        else if !transition.impact.added.isEmpty { action = Motion.birth }
        else if !transition.impact.shifted.isEmpty { action = 1.15 }
        else { action = 0.86 }
        duration = reduced ? 0.92 : begin+action+0.44+(split ? 0.79:0)
    }
}

extension ReplayScene {
    func draw(at time:CGFloat,in rect:Rect) {
        resize(rect.size)
        let c = NSGraphicsContext.current!.cgContext
        c.saveGState(); defer { c.restoreGState() }
        c.clip(to:rect); c.translateBy(x:rect.minX,y:rect.minY-new.top)
        let top = new.body, bottom = top+new.bodyH
        let arrival = travel>0 ? Motion.ease(time,0,travel) : 1
        let finish = split ? Motion.ease(time,begin+action+0.44,duration):0
        let u = reduced ? 1 : arrival*(1-finish)
        let elapsed = reduced ? action : time-begin
        cameraY = Motion.mix(initialY,focus[0].before,u)
        let x = Motion.mix(initialX,focusX,u)
        old.chartScroll = x; new.chartScroll = x
        foldY = nil
        let width = new.bounds.width
        let whole = Rect(x:0,y:top,width:width,height:bottom-top)
        if split && u>0 {
            let cut = Motion.mix(bottom,top+floor((new.bodyH-26)/(2*height))*height,u)
            foldY = cut-top
            let offset = (cut+26)-top
            let first = (cameraY,Motion.mix(initialY,focus[0].after,u))
            let last = (focus[1].before-offset,focus[1].after-offset)
            drawPane(top:top,bottom:cut,offset:first,elapsed:elapsed,slot:0)
            if cut+26<bottom { drawPane(top:cut+26,bottom:bottom,offset:last,elapsed:elapsed,slot:1) }
            let base = elapsed>=action*0.5 ? first.1 : first.0
            let lower = elapsed>=action*0.5 ? focus[1].after : focus[1].before
            let hidden = max(0,Int(floor(lower/height))-Int(ceil((base+cut-top)/height)))
            divider(cut,hidden>0 && u>0.96 ? "中间 \(hidden) 行暂时收起" : title,fast:false)
        } else if far && u>0 && u<1 && elapsed<0 {
            let forward = focus[0].before>initialY
            let direction:CGFloat = forward ? 1:-1
            let start = initialY+direction*3*height*Motion.ease(u,0,0.72)
            let target = focus[0].before-direction*3*height*(1-Motion.ease(u,0.25,1))
            let cut = Motion.mix(bottom+2,top-28,Motion.ease(forward ? u : 1-u,0.10,0.90))
            foldY = cut-top
            let upper = forward ? start:target,lower = forward ? target:start
            drawPane(top:top,bottom:min(cut,bottom),offset:(upper,upper),elapsed:-1,slot:0)
            if cut+26<bottom { drawPane(top:max(top,cut+26),bottom:bottom,offset:(lower,lower),elapsed:-1,slot:1) }
            let hidden = max(0,Int(round((lower-upper)/height))-1)
            divider(cut,"略过中间 \(hidden) 行",fast:true)
            cameraY = u<0.5 ? start:target
        } else {
            let next = split ? initialY:focus[0].after
            if elapsed>=0 { cameraY = next }
            drawPane(top:whole.minY,bottom:whole.maxY,offset:(elapsed<0 ? cameraY:focus[0].before,next),elapsed:elapsed,slot:0)
        }
    }

    private func divider(_ y:CGFloat,_ title:String,fast:Bool) {
        let w = new.bounds.width,cy = y+13
        clipped(Rect(x:0,y:new.body,width:w,height:new.bodyH)) {
            box(Rect(x:0,y:y,width:w,height:26),Ink.tabRail)
            let tw = min(w-36,CGFloat(title.count)*11.5+36)
            icon(fast ? "chevron.down.2":"arrow.down.to.line.compact",w/2-tw/2+8,cy,11,Ink.blue)
            label(title,Rect(x:(w-tw)/2+14,y:y,width:tw-14,height:26),11.5,Ink.sub,.medium,.center)
            let context = NSGraphicsContext.current!.cgContext
            context.setLineDash(phase:0,lengths:[3,4]); context.setLineWidth(0.8)
            context.setStrokeColor(Ink.line.cgColor)
            for (left,right) in [(12.0,(w-tw)/2-8),((w+tw)/2+8,w-12)] {
                context.move(to:Point(x:left,y:cy)); context.addLine(to:Point(x:right,y:cy))
            }
            context.strokePath()
        }
    }

    private func drawPane(top:CGFloat,bottom:CGFloat,offset:(CGFloat,CGFloat),elapsed:CGFloat,slot:Int) {
        let a = old,b = new,h = height
        let start = top<=b.body ? b.top:top
        guard bottom>start else { return }
        let area = Rect(x:0,y:start,width:b.bounds.width,height:bottom-start)
        let board = elapsed<0 ? a:b
        a.scrollY = offset.0; b.scrollY = offset.1
        let c = NSGraphicsContext.current!.cgContext
        c.saveGState(); defer { c.restoreGState() }
        c.clip(to:area)
        box(area,Ink.paper)
        let pad = 3
        let first = max(0,min(board.rows.count,board.rowAt(max(board.body,top))-pad))
        let end = min(board.rows.count,max(first,board.rowAt(bottom)+pad+1))
        let t = Motion.unit(elapsed,0,action)
        let birth = Motion.unit(elapsed,0,Motion.birth),death = Motion.unit(elapsed,0,Motion.death)
        let inserted = Motion.height(birth,deleting:false),removed = Motion.height(death,deleting:true)
        let direct = Motion.ease(t,0.055,0.87)
        let group = framing.featured.indices.contains(slot) ? framing.groups[framing.featured[slot]] : nil
        let focus = group?.changes.first { $0.id == selected } ?? group?.focus
        let move = group?.changes.first { $0.action == .move }?.id
        let structural = group?.changes.filter { $0.action == .add || $0.action == .remove } ?? []
        let dense = structural.count>3
        let primary = structural.first { $0.id == focus?.id } ?? structural.first
        let deleting = primary?.action == .remove
        let combined = !transition.impact.removed.isEmpty && !transition.impact.added.isEmpty
        let count = group?.changes.count ?? 1
        var lift:CGFloat = 0
        if t>0 && t<1 && count<6 && !dense {
            if deleting {
                let pinch = Motion.ease(death,0.74,0.992)
                lift = h*(0.29*sin(.pi*pinch)+0.44*(1-pinch-removed))
            } else if focus?.action == .add {
                lift = -h*(max(0,inserted-1)*0.53+0.082*sin(.pi*Motion.unit(birth,0,0.315)))
            }
        }
        let anchor = (group?.lower ?? 0)
        let shift = { (index:Int) in lift*Motion.unit(CGFloat(index-anchor+3),0,3) }
        grid.positions.removeAll(keepingCapacity:true); grid.concealed = []
        grid.time = t; grid.progress.removeAll(keepingCapacity:true)
        grid.numbers = combined ? Motion.ease(t,0.39,0.57) : deleting ? Motion.ease(death,0.76,0.955):Motion.ease(birth,0.065,0.26)
        var lifted = IndexSet()
        if board === b,t<1,!dense {
            for i in first...end {
                let was = CGFloat(from[i])*h-offset.0,now = CGFloat(i)*h-offset.1
                let diff = was-now
                var amount = direct
                if !transition.impact.added.isEmpty && diff<0 { amount = inserted }
                if !transition.impact.removed.isEmpty && diff>0 { amount = 1-removed }
                if case let .task(j)? = i<b.rows.count ? b.rows[i]:nil {
                    let task = b.plan.tasks[j]
                    if moves.contains(task.id) {
                        // Lift, travel and settle. The task is painted once, above the
                        // other rows, so their text cannot bleed through it.
                        grid.concealed.insert(i); lifted.insert(i)
                        amount = Motion.ease(t,0.145,0.82)
                    } else if moves.count==1,let move,let source = a.indices[move],let destination = b.indices[move],
                              destination != source,from[i] != i {
                        let along = Motion.unit(CGFloat(from[i]-source)/CGFloat(destination-source))
                        let start = 0.04+0.38*along
                        amount = Motion.ease(t,start,start+0.33)
                    }
                    if let oldIndex = a.schedule.outline.index[task.id] {
                        let previous = a.plan.tasks[oldIndex]
                        if previous.progress != task.progress {
                            grid.progress[task.id] = Motion.mix(CGFloat(previous.progress),CGFloat(task.progress),direct)
                        }
                    } else if birth<1 { grid.concealed.insert(i) }
                }
                grid.positions[i] = b.body+Motion.mix(was,now,amount)+shift(i)
            }
        }
        board.routes.removeAll(keepingCapacity:true); board.chartLabels.removeAll(keepingCapacity:true)
        board.chartDetails.removeAll(keepingCapacity:true); board.controls.removeAll(keepingCapacity:true)
        let scale = min(2.5,max(1,abs(c.convertToDeviceSpace(CGSize(width:1,height:0)).width)))
        let dark = NSAppearance.currentDrawing().bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        let tile = (board === a ? 0:2)+slot
        let window = max(0,board.rowAt(max(board.body,top))-pad)..<max(1,board.rowAt(bottom)+pad+1)
        if let strip = strips[tile],strip.first>window.lowerBound || strip.end<window.upperBound ||
           strip.scale != scale || strip.dark != dark {
            strips[tile] = nil
        }
        if strips[tile] == nil {
            strips[tile] = ReplayStrip(board,visible:window,scale:scale,dark:dark)
        } else if board === a,elapsed > -0.16,strips[slot+2] == nil {
            // Use the still beat after the camera settles to prepare the next
            // surface. The first ripple need not pay for all of the text layout.
            let next = max(0,b.rowAt(max(b.body,top))-pad)..<max(1,b.rowAt(bottom)+pad+1)
            strips[slot+2] = ReplayStrip(b,visible:next,scale:scale,dark:dark)
        }
        if board === b,t<0.77,(!changedColumns.isEmpty || dense) {
            let earlier = max(0,a.rowAt(top))..<max(1,a.rowAt(bottom)+1)
            if strips[slot].map({ $0.first>earlier.lowerBound || $0.end<earlier.upperBound ||
                $0.scale != scale || $0.dark != dark }) ?? true {
                strips[slot] = ReplayStrip(a,visible:earlier,scale:scale,dark:dark)
            }
        }
        if let strip = strips[tile] {
            let chartMoves = board === b && t<1 && (!grid.earlier.isEmpty || !grid.progress.isEmpty || move != nil)
            let liveChart = board.gantt && (chartMoves || strip.chart != board.chartScroll)
            strip.paint(board,area:area,range:first..<end,liveChart:liveChart)
            if board === b,!dense,grid.numbers<1,(!transition.impact.added.isEmpty || !transition.impact.removed.isEmpty || move != nil) {
                let ids = Rect(x:0,y:b.body,width:b.width(.id),height:b.bodyH)
                clipped(ids) {
                    box(ids,Ink.paper); b.tableBody(first..<end,b.fullDates,idsOnly:true)
                }
            }
            if liveChart { board.drawChart(first..<end) }
        } else { board.drawGrid(first..<end) }
        guard elapsed>=0 else { return }
        c.clip(to:Rect(x:0,y:b.body,width:b.bounds.width,height:b.bodyH))
        // A block uses a single leading row. The surrounding cells change behind
        // one quiet wipe instead of repeating dozens of simultaneous crests.
        if dense,t<0.77,let prior = strips[slot] {
            let start = max(b.body,area.minY)
            let p = Motion.ease(t,0.08,0.77)
            let y = start+ceil((bottom-start)*p/h)*h
            let lower = Rect(x:0,y:y,width:area.width,height:max(0,bottom-y))
            clipped(lower) { prior.paint(a,area:lower,range:0..<0,liveChart:false) }
            let light = (deleting ? Ink.orange:Ink.blue).withAlphaComponent(0.11)
            NSGradient(starting:light.withAlphaComponent(0),ending:light)?.draw(
                in:Rect(x:0,y:y-h,width:area.width,height:h),angle:90)
        }
        for row in lifted {
            let floating = Motion.ease(t,0,0.17)*(1-Motion.ease(t,0.78,1))
            let surface = Rect(x:0,y:b.y(row),width:b.bounds.width-12,height:h)
            grid.concealed.remove(row)
            c.saveGState()
            c.setShadow(offset:CGSize(width:0,height:-2*floating),blur:8*floating,
                        color:NSColor(0x101F3C,0.24*floating).cgColor)
            box(surface,Ink.paper)
            c.restoreGState()
            clipped(surface) {
                if let strip = strips[tile] { strip.cell(surface,row:row,board:b,offset:0,alpha:1) }
                else { b.drawGrid(row..<row+1) }
                for edge in [surface.minY,surface.maxY-1] {
                    box(Rect(x:0,y:edge,width:surface.width,height:1),ReplayAction.move.ink.withAlphaComponent(floating*0.52))
                }
            }
        }
        if t<1 && (!transition.impact.added.isEmpty || !transition.impact.removed.isEmpty) {
            seams = b.columns.map { b.colX($0)+b.width($0) }.filter { $0<=b.tableWidth && $0>0 }
            if b.gantt {
                seams.append(b.split)
                var x = b.split-b.chartScroll.truncatingRemainder(dividingBy:max(10,b.unit))
                while x<b.bounds.width-12 { seams.append(x); x += max(10,b.unit) }
            }
        }
        for item in transition.items {
            guard let id = item.id else { continue }
            let width = b.bounds.width-12
            if item.action == .remove,let i = a.indices[id] {
                if dense && id != primary?.id { continue }
                let j = to[i]
                let y = dense ? a.y(i):b.body+Motion.mix(CGFloat(j)*h-offset.1,CGFloat(i)*h-offset.0,removed)+shift(j)
                guard y<bottom,y+h*removed>top,removed>0.015 else { continue }
                if fragments[id] == nil {
                    fragments[id] = RowDissolve(size:NSSize(width:width,height:h),scale:scale,id:id,dark:dark,
                                                seams:seams,density:min(1,4/CGFloat(count))) {
                        let context = NSGraphicsContext.current!.cgContext
                        context.translateBy(x:0,y:-a.y(i))
                        a.chartLabels.removeAll(); a.chartDetails.removeAll(); a.routes.removeAll()
                        a.drawGrid(i..<i+1)
                    }
                }
                let r = Rect(x:0,y:y,width:width,height:h*(dense ? min(1,removed):removed))
                fragments[id]?.paint(r,death)
                box(Rect(x:0,y:y,width:width,height:0.7),Ink.rule)
                box(Rect(x:0,y:r.maxY-0.8,width:width,height:0.8),Ink.rule)
                continue
            }
            guard let j = b.indices[id],j>=first,j<end else { continue }
            let y = b.y(j)
            guard y<bottom,y+2*h>top else { continue }
            let r = Rect(x:0,y:y,width:width,height:h)
            if item.action == .add,birth<1,!dense || id==primary?.id {
                var channel = r; channel.size.height *= dense ? min(1,inserted):inserted
                // The calendar belongs to the grid. Keep its day marker and
                // nonworking-day shading continuous ahead of the crest.
                clipped(channel) {
                    box(channel,Ink.paper)
                    for x in seams where x<b.tableWidth {
                        box(Rect(x:x-1,y:y,width:1,height:channel.height),Ink.grid)
                    }
                    if b.gantt { b.drawChart(0..<0) }
                }
                Motion.wave(channel,birth,seams:seams,phase:CGFloat((j+slot)%5)*0.32) {
                    // Reveal the actual row, including the frozen number, custom columns and Gantt.
                    // Keep its text on a physical pixel as the gap settles around it.
                    let center = round((channel.midY-r.midY)*scale)/scale
                    c.translateBy(x:0,y:center)
                    let content = Rect(x:0,y:y,width:width,height:h-1)
                    if let strip = strips[tile] { strip.cell(content,row:j,board:b,offset:0,alpha:1) }
                    else {
                        grid.concealed.remove(j)
                        clipped(content) { b.drawGrid(j..<j+1) }
                    }
                }
                box(Rect(x:0,y:channel.maxY-0.8,width:width,height:0.8),Ink.rule)
            } else {
                let accent = item.milestone ? Ink.amber : item.action == .finish || item.action == .move ? item.action.ink:Ink.blue
                let delay = grid.delay[id] ?? 0
                let energy = reduced ? 1:Motion.ease(t-delay,0,0.16)*(1-0.68*Motion.ease(t,0.68,1))
                if !reduced,t<0.98,let fields = changedColumns[id],let i = a.indices[id] {
                    for (n,column) in fields.enumerated() {
                        let left = b.isFrozen(column) ? 0:b.frozen
                        let cell = b.cell(column,j).intersection(Rect(x:left,y:y,width:b.tableWidth-left,height:h))
                        if cell.width<3 || cell.isNull { continue }
                        let start = delay+min(0.12,CGFloat(n)*0.035)
                        let roll = Motion.ease(t-start,0.095,0.485)
                        if roll<1,let prior = strips[slot],let after = strips[slot+2],i>=prior.first,i<prior.end {
                            box(cell,Ink.paper)
                            prior.cell(cell,row:i,board:a,offset:-h*roll,alpha:1-roll)
                            if roll>0 { after.cell(cell,row:j,board:b,offset:h*(1-roll),alpha:roll) }
                        }
                        let shimmer = Motion.ease(t-start,0.12,0.4)*(1-Motion.ease(t,0.62,0.96))
                        box(cell.insetBy(dx:1,dy:1),accent.withAlphaComponent(shimmer*0.10),3)
                        let length = (cell.width-2)*shimmer
                        box(Rect(x:cell.midX-length/2,y:cell.maxY-1.6,width:length,height:1.4),accent.withAlphaComponent(0.65))
                    }
                }
                box(r,accent.withAlphaComponent(energy*0.105))
                if !reduced && item.action == .finish { Motion.completion(r,t) }
                if b.gantt,let span = grid.earlier[id],let k = b.schedule.outline.index[id] {
                    clipped(Rect(x:b.split,y:r.minY,width:b.chartWidth,height:h)) {
                        let task = b.plan.tasks[k]
                        let bar = b.barRect(task,j)
                        let outline = NSBezierPath()
                        if task.duration == 0 {
                            let x = b.x(span.start)+b.unit/2
                            outline.move(to:Point(x:x,y:r.midY-7))
                            for pt in [Point(x:x+7,y:r.midY),Point(x:x,y:r.midY+7),Point(x:x-7,y:r.midY)] { outline.line(to:pt) }
                            outline.close()
                        } else {
                            let w = max(3,b.x(span.end+1)-b.x(span.start)-4)
                            outline.appendRoundedRect(Rect(x:b.x(span.start)+2,y:bar.minY-1.5,width:w,height:bar.height+3),xRadius:3,yRadius:3)
                        }
                        outline.setLineDash([3,2.5],count:2,phase:0)
                        Ink.sub.withAlphaComponent(0.66*energy).setStroke(); outline.stroke()
                    }
                }
            }
            if item.action != .add || birth>0.3 {
                let mark = item.milestone ? Ink.amber:item.action == .finish || item.action == .move ? item.action.ink:Ink.blue
                box(Rect(x:0,y:y+2,width:3,height:h-4),mark,1.5)
            }
        }
    }
}
