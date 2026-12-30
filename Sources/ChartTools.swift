import Cocoa

// Stay tangent to the straight sections, including the shortest steps at a narrow scale.
func roundedConnector(_ points:[Point],radius:CGFloat = 4.5,junctions:Set<Int> = []) -> CGMutablePath {
    let path = CGMutablePath()
    path.move(to:points[0])
    for i in 1..<(points.count-1) {
        let a = points[i-1], b = points[i], c = points[i+1]
        let r = min(radius,hypot(b.x-a.x,b.y-a.y)/2,hypot(c.x-b.x,c.y-b.y)/2)
        if r>0 && !junctions.contains(i) { path.addArc(tangent1End:b,tangent2End:c,radius:r) }
        else { path.addLine(to:b) }
    }
    path.addLine(to:points.last!)
    return path
}

extension CGPath {
    func strokeConnector(_ color:NSColor,weight:CGFloat) {
        let context = NSGraphicsContext.current!.cgContext
        context.saveGState()
        context.setLineJoin(.round); context.setLineCap(.round)
        context.setLineWidth(weight)
        color.setStroke()
        context.addPath(self); context.strokePath()
        context.restoreGState()
    }
}

struct DependencyRoute {
    let link:Link
    let target:Int
    let points:[Point]
    private(set) var path:CGPath
    var critical = false
    var related = false
    var hot = false
    var strokeUnit:CGFloat = 1
    var simple:Bool { link.type == .FS && link.lag == 0 }
    // Ordinary links stay underneath critical links even during pointer and selection feedback.
    var layer:Int { (critical ? 3:0) + (hot ? 2:(related ? 1:0)) }
    // Highlight the active path without fading unrelated links into the grid.
    var color:NSColor {
        if critical { return related || hot ? Ink.risk:Ink.criticalLink }
        return related || hot ? Ink.blue:Ink.connector
    }
    var weight:CGFloat { strokeUnit * (hot ? 2.2:(related ? 1.7:(critical ? 1.5:1.25))) }

    init(link:Link,target:Int,from a:Rect,to b:Rect,height:CGFloat,bars:[Int:Rect] = [:],
         sourceEdge:CGFloat? = nil,targetEdge:CGFloat? = nil) {
        self.link = link; self.target = target
        let sourceEnd = link.type == .FS || link.type == .FF
        let targetEnd = link.type == .FF || link.type == .SF
        // Work in the outgoing direction. SS and SF mirror FF and FS.
        let dir:CGFloat = sourceEnd ? 1:-1
        let start = (sourceEnd ? a.maxX:a.minX)*dir, end = (targetEnd ? b.maxX:b.minX)*dir
        let exit = (sourceEdge.map { $0*dir } ?? start)+10
        let y0 = a.midY, y1 = b.midY, down:CGFloat = y1>y0 ? 1:-1
        var blocks = [ClosedRange<CGFloat>]()
        if abs(y1-y0)>height {
            for r in bars.values where r.midY>min(y0,y1) && r.midY<max(y0,y1) {
                let x = r.midX*dir, half = r.width/2+4
                blocks.append((x-half)...(x+half))
            }
        }
        // A detour hugs the outside of a whole stack, never the middle of an intervening bar.
        func clear(_ x:CGFloat,towardsRight:Bool) -> CGFloat {
            var column = x
            if blocks.contains(where:{ $0.contains(column) }) {
                for block in blocks.sorted(by:{ towardsRight ? $0.lowerBound<$1.lowerBound:$0.upperBound>$1.upperBound }) where block.contains(column) {
                    column = towardsRight ? block.upperBound+6:block.lowerBound-6
                }
            }
            return column
        }
        var pts = [Point(x:start*dir,y:y0)]
        if sourceEnd == targetEnd {
            let column = clear(max(exit,(targetEdge.map { $0*dir } ?? end)+10),towardsRight:true)*dir
            pts += [Point(x:column,y:y0),Point(x:column,y:y1),Point(x:(end+1)*dir,y:y1)]
        } else {
            let entry = end-10
            let side = clear(entry,towardsRight:false)
            let inset = min(6,b.width/2)
            let limit = max(inset,min(16,b.width-3))
            let shared = max(exit,targetEdge.map { $0*dir+10 } ?? exit)
            let landing = min(end+limit,max(end+inset,shared))
            let top = y1-down*(b.height/2+1.25)
            if end-start>=15 && side>=start+4 {
                pts += [Point(x:side*dir,y:y0),Point(x:side*dir,y:y1),Point(x:(end-1)*dir,y:y1)]
            } else if targetEdge != nil && shared>end+limit && end-start >= -7 && y0 != y1 &&
                        !blocks.contains(where:{ $0.contains(shared) }) {
                // At month scale the bar may be narrower than its arrow. Stay on the shared
                // stem until the final row gap, then turn towards the near end of the bar.
                let mid = y1-down*(height/2)
                let tip = (end+inset)*dir
                pts += [Point(x:shared*dir,y:y0),Point(x:shared*dir,y:mid),Point(x:tip,y:mid),Point(x:tip,y:top)]
            } else if landing>start+1 && y0 != y1 && !blocks.contains(where:{ $0.contains(landing) }) {
                pts += [Point(x:landing*dir,y:y0),Point(x:landing*dir,y:top)]
            } else {
                // Cross the row gap at the less obstructed end of the route.
                let outside = clear(exit,towardsRight:true)
                let late = outside-exit < entry-side
                let mid = late ? y1-down*height/2:y0+down*height/2
                let first = (late ? outside:exit)*dir, last = (late ? entry:side)*dir
                pts += [Point(x:first,y:y0),Point(x:first,y:mid),Point(x:last,y:mid),
                        Point(x:last,y:y1),Point(x:(end-1)*dir,y:y1)]
            }
        }
        points = pts
        path = Self.connector(pts)
    }

    // Round isolated elbows, but keep true T junctions straight where two links share a stem.
    static func joinBranches(_ routes:inout [DependencyRoute]) {
        var stems = [CGFloat:[ClosedRange<CGFloat>]]()
        for route in routes {
            let points = route.points
            for i in stride(from:1,to:points.count-1,by:2) {
                let a = points[i], b = points[i+1]
                stems[a.x,default:[]].append(min(a.y,b.y)...max(a.y,b.y))
            }
        }
        for i in routes.indices {
            let pts = routes[i].points
            var joins = Set<Int>()
            for j in 1..<(pts.count-1) {
                let p = pts[j], q = pts[j%2==0 ? j-1:j+1]
                if stems[p.x]?.contains(where:{ $0.contains(p.y) && (q.y>p.y ? $0.lowerBound<p.y:$0.upperBound>p.y) }) == true {
                    joins.insert(j)
                }
            }
            if !joins.isEmpty { routes[i].path = connector(pts,junctions:joins) }
        }
    }

    private static func connector(_ points:[Point],junctions:Set<Int> = []) -> CGPath {
        let curve = roundedConnector(points,junctions:junctions)
        curve.addPath(arrow(points))
        return curve
    }

    static func arrow(_ points:[Point],scale:CGFloat = 1) -> CGPath {
        let curve = CGMutablePath()
        let tip = points.last!, prior = points[points.count-2]
        let dx:CGFloat = prior.x == tip.x ? 0 : (prior.x<tip.x ? -1:1)
        let dy:CGFloat = prior.y == tip.y ? 0 : (prior.y<tip.y ? -1:1)
        let base = Point(x:tip.x+dx*3.6*scale,y:tip.y+dy*3.6*scale)
        curve.move(to:Point(x:base.x-dy*2.7*scale,y:base.y+dx*2.7*scale))
        curve.addLine(to:tip)
        curve.addLine(to:Point(x:base.x+dy*2.7*scale,y:base.y-dx*2.7*scale))
        return curve
    }
    func same(as route:DependencyRoute) -> Bool {
        target == route.target && link.id == route.link.id && link.type == route.link.type
    }
    func contains(_ p:Point,within radius:CGFloat = 4) -> Bool {
        guard path.boundingBox.insetBy(dx:-radius,dy:-radius).contains(p) else { return false }
        return path.copy(strokingWithWidth:radius*2,lineCap:.round,lineJoin:.round,miterLimit:1).contains(p)
    }
}

extension Board {
    func route(at p:Point) -> DependencyRoute? {
        guard gantt,p.x>=split,inBody(p) else { return nil }
        // Test visible ink in front-to-back order before offering a larger mouse target.
        let front = routes.reversed()
        return front.first { $0.contains(p,within:$0.weight/2+0.5) } ?? front.first { $0.contains(p) }
    }
    func sharedRoutes(_ route:DependencyRoute,at point:Point) -> [DependencyRoute] {
        // The arrow keeps the direct edit action for the foremost (usually critical) link.
        let tip = route.points.last!
        if hypot(point.x-tip.x,point.y-tip.y)<=7 { return [route] }
        return [route] + routes.reversed().filter { !$0.same(as:route) && $0.contains(point,within:$0.weight/2+0.5) }
    }
    func taskLabel(_ id:Int) -> String {
        guard let i = schedule.outline.index[id] else { return "#\(id)" }
        return "\(i+1) · \(plan.tasks[i].title)"
    }
    // Only the controls expand on short bars. The dated rectangle stays to scale.
    func dateHandle(_ r:Rect,end:Bool) -> Point {
        let offset = max(10,r.width/2-4)
        return Point(x:r.midX+(end ? offset:-offset),y:r.midY)
    }
    func linkHandle(_ r:Rect,end:Bool) -> Point {
        let grip = dateHandle(r,end:end)
        return Point(x:grip.x+(end ? 14:-14),y:grip.y)
    }
    func progressHandle(_ r:Rect,_ percent:Int) -> Point {
        Point(x:r.minX+r.width*CGFloat(percent)/100,y:r.maxY+2.5)
    }
    func handle(at p:Point,task:Task,rect:Rect) -> Drag? {
        guard childSummaries[task.id] == nil else { return nil }
        if task.duration>0 {
            if abs(p.y-rect.midY)<=rect.height/2 {
                for end in [false,true] where abs(p.x-dateHandle(rect,end:end).x)<=5 {
                    return .bar(task.id,p.x,end ? .end:.start,unit)
                }
            } else if selected == task.id && task.actual == nil {
                let h = progressHandle(rect,task.progress)
                if abs(h.x-p.x)<=5 && abs(h.y-p.y)<=3 { return .progress(task.id,rect) }
            }
        }
        for end in [false,true] {
            let h = linkHandle(rect,end:end)
            if hypot(p.x-h.x,p.y-h.y)<=6 { return .link(task.id,end) }
        }
        return nil
    }
    func linkTarget(_ p:Point,from id:Int,end:Bool) -> (Int,Link)? {
        let row = rowAt(p.y)
        guard p.x >= split,p.x < split+chartWidth,inBody(p),rows.indices.contains(row),case let .task(idx) = rows[row] else { return nil }
        let t = plan.tasks[idx], rect = barRect(t,row)
        guard t.id != id,childSummaries[t.id] == nil,!schedule.pending.contains(t.id),
              abs(p.y-rect.midY)<=rowH/2,abs(p.x-rect.midX)<=linkHandle(rect,end:true).x-rect.midX+6 else { return nil }
        let right = p.x>=rect.midX
        let type:Relation = end ? (right ? .FF:.FS) : (right ? .SF:.SS)
        return (t.id,Link(id:id,type:type,lag:0))
    }
    func drawHandles(_ t:Task,_ r:Rect,row:Int) {
        guard motionGrid == nil,review == nil,presentation == nil else { return }
        let hovered = hoverRow == row && pointer.x>=split && abs(pointer.x-r.midX)<=linkHandle(r,end:true).x-r.midX+7
        guard selected == t.id || hovered || isLinking else { return }
        let hover = hovered ? handle(at:pointer,task:t,rect:r):nil
        let focus = drag ?? hover
        if selected == t.id && t.duration>0 && t.actual == nil && !isLinking {
            let p = progressHandle(r,t.progress)
            box(Rect(x:p.x-5,y:p.y-3,width:10,height:6),Ink.paper,2.5)
            box(Rect(x:p.x-4,y:p.y-2,width:8,height:4),Ink.blue,1.5)
        }
        for end in [false,true] {
            if !isLinking && t.duration>0 {
                let h = dateHandle(r,end:end)
                let hot:Bool
                if case let .bar(id,_,part,_) = focus {
                    hot = id == t.id && part == (end ? .end:.start)
                } else { hot = false }
                let height = min(13,r.height) + (hot ? 2:0)
                let frame = Rect(x:h.x-2.5,y:h.y-height/2,width:5,height:height)
                box(frame,Ink.paper,2.5)
                box(frame.insetBy(dx:1,dy:1),hot ? Ink.text:Ink.blue,1.5)
            }
            let h = linkHandle(r,end:end)
            let hot:Bool
            if case let .link(id,fromEnd) = focus {
                hot = id == t.id ? end == fromEnd : (dragPoint.x>=r.midX)==end
            } else { hot = false }
            let ring = Rect(x:h.x-4.5,y:h.y-4.5,width:9,height:9)
            box(ring.insetBy(dx:-1,dy:-1),Ink.paper,5.5)
            box(ring,Ink.blue,4.5)
            if !hot { box(ring.insetBy(dx:1.6,dy:1.6),Ink.paper,3) }
        }
    }
    var isLinking:Bool { if case .link = drag { return true }; return false }
    func drawBarDetails(_ t:Task,_ r:Rect,row:Int) {
        if let spans = conflictSpans[t.id] {
            for span in spans {
                let lo = max(span.start,axisDay(at:split)), hi = min(span.end,axisDay(at:split+chartWidth))
                if hi<lo { continue }
                for n in lo.n...hi.n where t.calendar(plan.calendar).works(Day(n:n)) {
                    box(Rect(x:x(Day(n:n)),y:y(row)+1,width:max(1,unit-0.5),height:2),Ink.orange,1)
                }
            }
        }
        if let estimate = displayedSchedule.forecast[t.id],let end = displayedSchedule.dates[t.id]?.end {
            let xx = x(estimate)+unit/2
            let c = estimate>end ? Ink.warn:Ink.done
            line(xx,y(row)+2,xx,y(row)+rowH-2,c,1.5)
            diamond(xx,y(row)+4,3,c)
        }
        guard selected == t.id,t.progress<100,let slack = displayedSchedule.slack[t.id],slack>0,
              let latest = displayedSchedule.latestEnds[t.id] else { return }
        let right = x(latest+1)
        let path = NSBezierPath()
        path.move(to:Point(x:r.maxX,y:r.midY)); path.line(to:Point(x:right,y:r.midY))
        path.lineWidth = 1.15; path.lineCapStyle = .round; path.setLineDash([2.5,3.5],count:2,phase:0)
        Ink.blue.withAlphaComponent(0.8).setStroke(); path.stroke()
        line(right,r.midY-4,right,r.midY+4,Ink.blue,1.4)
    }
    func drawChartDrag(_ bars:[Int:Rect]) {
        if let zeroDay { line(x(zeroDay)+unit/2,body,x(zeroDay)+unit/2,body+bodyH,Ink.blue,1.5) }
        if let span = drawnSpan {
            let creating:Bool
            if case .create = drag { creating = true } else { creating = false }
            let top = creating ? y(rows.count):body
            let r = Rect(x:x(span.start),y:top,width:max(1,x(span.end+1)-x(span.start)),height:creating ? rowH:bodyH)
            box(r,Ink.blue.withAlphaComponent(creating ? 0.3:0.09),creating ? 4:0)
            line(r.minX,r.minY,r.minX,r.maxY,Ink.blue)
            line(r.maxX,r.minY,r.maxX,r.maxY,Ink.blue)
        }
        if case let .link(id,end) = drag,let i = indices[id],let k = schedule.outline.index[id] {
            let h = linkHandle(barRect(plan.tasks[k],i),end:end)
            let point = dragPoint
            let color = cycleEdges.isEmpty ? Ink.blue:Ink.risk
            if let (target,link) = linkTarget(point,from:id,end:end),let dest = bars[target] {
                let preview = DependencyRoute(link:link,target:target,from:barRect(plan.tasks[k],i),to:dest,height:rowH,bars:bars)
                preview.path.strokeConnector(Ink.paper,weight:4.4)
                preview.path.strokeConnector(color,weight:2)
            } else {
                let mid = (h.x+point.x)/2
                let path = roundedConnector([h,Point(x:mid,y:h.y),Point(x:mid,y:point.y),point],radius:6)
                path.strokeConnector(color,weight:1.8)
            }
        }
    }
    func updateSplice(_ id:Int,at point:Point) -> Bool {
        spliceRoute = nil
        guard let edge = route(at:point),edge.link.id != id,edge.target != id else { return false }
        clearPreview()
        spliceRoute = edge
        let text = edge.simple ? "\(taskLabel(edge.link.id)) → \(taskLabel(id)) → \(taskLabel(edge.target))":"仅能插入无间隔 FS，松开取消"
        if let reorder { reorder.hint = text; reorder.target = nil }
        else { previewText = text }
        return true
    }
    func commitSplice(_ id:Int,route:DependencyRoute) {
        guard route.simple else { flash("此关系有间隔或不是 FS，请手动调整"); return }
        do {
            var copy = plan
            try copy.splice(id,from:route.link.id,to:route.target)
            try app.apply(copy,summary:"插入流程 · "+taskLabel(id))
            flash("已插入流程，⌘Z 撤销")
        } catch { flash(error.localizedDescription) }
    }
    func describeCycle(_ cycle:[Int],adding links:[Link],in outline:TaskOutline) {
        // Keep each actual endpoint, including new edges from a multi-row chain.
        cycleEdges = [:]
        for (source,target) in zip(cycle,cycle.dropFirst()) {
            let candidates = target == cycle.first ? links:outline.tasks[outline.index[target]!].links
            cycleEdges[target] = candidates.first { $0.id == source }
        }
        previewText = "循环依赖    "+cycle.map { String(schedule.outline.row($0)) }.joined(separator:" → ")+"    ·    调整前置关系或按 Esc"
        needsDisplay = true
    }
    func dependencyMenu(_ route:DependencyRoute,at point:Point) -> NSMenu {
        let menu = NSMenu()
        let edges = sharedRoutes(route,at:point)
        for edge in edges {
            let title = taskLabel(edge.link.id)+"  →  "+taskLabel(edge.target)+"   "+edge.link.type.rawValue
            let pair = NSMenuItem(title:title,action:nil,keyEquivalent:"")
            menu.addItem(pair)
            let actions = edges.count>1 ? NSMenu():menu
            if edges.count>1 { pair.submenu = actions }
            actions.addItem(Choice("编辑依赖") { [weak self] in
                self?.chooseLine(edge,point:point,edit:false)
                self?.editRoute(edge)
            })
            actions.addItem(Choice("解除依赖") { [weak self] in
                self?.chooseLine(edge,point:point,edit:false)
                self?.app.remove()
            })
        }
        return menu
    }
    func editRoute(_ route:DependencyRoute,at point:Point? = nil) {
        if let point {
            let links = sharedRoutes(route,at:point)
            if links.count>1 {
                let menu = NSMenu()
                for edge in links {
                    let title = taskLabel(edge.link.id)+"  →  "+taskLabel(edge.target)+"   "+edge.link.type.rawValue
                    menu.addItem(Choice(title) { [weak self] in self?.editRoute(edge) })
                }
                menu.popUp(positioning:nil,at:point,in:self)
                return
            }
        }
        editLink(route.link,target:route.target)
    }
    func editLink(_ link:Link,target:Int,adding:Bool = false) {
        var base = relationPlan ?? plan
        guard let i = schedule.outline.index[target] else { return }
        if adding { base.tasks[i].links.append(link) }
        guard let j = adding ? base.tasks[i].links.indices.last : base.tasks[i].links.firstIndex(of:link) else { return }
        let route = (link:link,target:target)
        let form = Form(adding ? "添加依赖关系":"编辑依赖关系",262,width:512,accept:showPredecessors ? "加入预演":"应用")
        defer { form.dispose() }
        form.caption(taskLabel(route.link.id)+"  →  "+taskLabel(route.target),22,16,465)
        let relations = Relation.allCases
        let pick = form.pick(relations.map { $0.rawValue+"  ·  "+$0.label },20,62,225)
        pick.selectItem(at:relations.firstIndex(of:route.link.type)!)
        form.caption("关系",23,42,175)
        let lag = form.input("间隔（工作日）",String(route.link.lag),265,42,213)
        let info = form.caption("",22,99,465,hint:true)
        let buffer = form.check("间隔作为缓冲，可吸收上游延误",21,128,368,route.link.bufferUntil != nil)
        let same = form.check("同刻衔接里程碑",21,155,280,link.sameTime == true)
        let remove = form.check("移除此依赖",21,211,165,false)
        remove.isHidden = adding
        var pending:Plan?
        func preview() {
            do {
                var copy = base
                if remove.state == .on { copy.tasks[i].links.remove(at:j) }
                else {
                    copy.tasks[i].links[j].type = relations[pick.indexOfSelectedItem]
                    copy.tasks[i].links[j].lag = try integer(lag.stringValue,"间隔")
                    let edge = copy.tasks[i].links[j]
                    same.isEnabled = edge.type == .FS && copy.tasks[i].duration == 0
                    copy.tasks[i].links[j].sameTime = same.isEnabled && same.state == .on ? true:nil
                    buffer.isEnabled = edge.lag>0
                    if edge.lag<=0 || buffer.state != .on { copy.tasks[i].links[j].bufferUntil = nil }
                    else if edge.bufferUntil==nil || edge != route.link {
                        var fixed = copy.tasks[i].links[j]; fixed.bufferUntil = nil
                        let t = copy.tasks[i]
                        copy.tasks[i].links[j].bufferUntil = try fixed.earliest(after:displayedSchedule.dates[fixed.id]!,offset:max(0,t.duration-1),calendar:t.calendar(copy.calendar))
                        copy.enableFlexibleDates()
                    }
                }
                if copy.tasks[i].links.contains(where:{ $0.sameTime != nil }) || Set(copy.tasks[i].links.map(\.id)).count < copy.tasks[i].links.count { copy.enableFlexibleDates() }
                let after = try Schedule(copy)
                let span = after.dates[route.target]!
                info.stringValue = "后续任务  \(span.start) 至 \(span.end)    ·    项目交付 \(after.end)"
                info.textColor = Ink.sub
                form.ok.isEnabled = copy != (relationPlan ?? plan); pending = copy
            } catch {
                info.stringValue = error.localizedDescription; info.textColor = Ink.risk
                form.ok.isEnabled = false; pending = nil
            }
        }
        form.textChanged = preview; form.onChange(pick,preview); form.onChange(remove,preview); form.onChange(buffer,preview); form.onChange(same,preview)
        preview()
        if form.run(),let pending {
            do { if showPredecessors { try stageRelations(pending) } else { try app.apply(pending) } } catch { app.problem(error) }
        }
    }
}
