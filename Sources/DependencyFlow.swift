import Cocoa

// Link identity is independent of row numbering, folding and the camera.
struct DependencyFlow {
    struct Key:Hashable {
        let source,target:Int
        let type:Relation
        init(_ link:Link,_ target:Int) {
            source = link.id; self.target = target; type = link.type
        }
    }
    struct Beat {
        let level:Int
        let growing:Bool
    }
    let beats:[Key:Beat]
    let duration:CGFloat
    var progress:CGFloat = 0

    // Follow the schedule's topological order. Independent branches start
    // together. Bound the extra time even for a plan imported in one operation.
    init?(_ board:Board,shifted:Set<Int> = [],previous:(Int)->[Link]) {
        guard board.gantt,board.showLinks else { return nil }
        var changes = [Key:Beat](),depth = [Int:Int]()
        let schedule = board.schedule
        for id in schedule.order {
            guard let i = schedule.outline.index[id],board.indices[id] != nil else { continue }
            let links = board.plan.tasks[i].links
            if links.isEmpty { continue }
            let earlier = previous(id)
            for link in links where board.indices[link.id] != nil {
                let growing = !earlier.contains(link)
                // A rescheduled link retains its full length. Only a glint
                // travels through it after the two endpoints settle.
                if !growing && !shifted.contains(id) && !shifted.contains(link.id) { continue }
                let level = min(2,depth[link.id] ?? 0)
                changes[Key(link,id)] = Beat(level:level,growing:growing)
                depth[id] = max(depth[id] ?? 0,level+1)
            }
        }
        guard !changes.isEmpty else { return nil }
        beats = changes
        duration = 0.60+0.27*CGFloat(changes.values.map(\.level).max() ?? 0)
    }

    func stroke(for route:DependencyRoute,in viewport:Rect = .infinite) -> DependencyStroke? {
        guard progress<1,let beat = beats[Key(route.link,route.target)] else { return nil }
        let p = Motion.unit(progress*duration-CGFloat(beat.level)*0.27,0,0.60)
        if p>=1 || (!beat.growing && p<=0) { return nil }
        return DependencyStroke(route,phase:p,growing:beat.growing,in:viewport)
    }
}

// The first subpath is the routed line, including rounded bends and shared
// junctions. The second is the arrow. Never draw through a corner as a chord.
struct DependencyStroke {
    let line:CGPath
    var glint:CGPath?
    var tip:Point?
    var light:CGFloat = 0
    var arrowScale:CGFloat = 0

    init(_ route:DependencyRoute,phase:CGFloat,growing:Bool,in viewport:Rect = .infinite) {
        guard phase>0 else { line = CGMutablePath(); return }
        var points = [(point:Point,at:CGFloat)]()
        var done = false
        route.path.flattened(threshold:0.065).applyWithBlock { element in
            if done { return }
            let item = element.pointee
            if item.type == .moveToPoint && !points.isEmpty { done = true; return }
            let p = item.points[0]
            if let last = points.last {
                let step = hypot(p.x-last.point.x,p.y-last.point.y)
                if step>0 { points.append((p,last.at+step)) }
            } else { points.append((p,0)) }
        }
        // Spend the beat on the visible run. Otherwise a link from row 2
        // to row 222 would spend nearly its entire life outside this pane.
        var start:CGFloat = 0,finish = points.last!.at
        if !viewport.contains(route.path.boundingBox) {
            start = finish; finish = 0
            for (a,b) in zip(points,points.dropFirst()) {
                var low:CGFloat = 0,high:CGFloat = 1
                for (p,q,left,right) in [(a.point.x,b.point.x,viewport.minX,viewport.maxX),
                                         (a.point.y,b.point.y,viewport.minY,viewport.maxY)] {
                    if p == q {
                        if p<left || p>right { high = -1; break }
                    } else {
                        let near = (left-p)/(q-p),far = (right-p)/(q-p)
                        low = max(low,min(near,far)); high = min(high,max(near,far))
                    }
                }
                if low<=high {
                    start = min(start,Motion.mix(a.at,b.at,low))
                    finish = max(finish,Motion.mix(a.at,b.at,high))
                }
            }
            guard finish>start else { line = route.path; return }
        }
        let transit = Motion.unit(phase,0,0.81)
        let end = Motion.mix(start,finish,0.72*transit+0.28*Motion.ease(transit))
        let wake = max(start,end-min(23,0.42*(finish-start)))
        func section(from low:CGFloat) -> CGMutablePath {
            let path = CGMutablePath()
            for (a,b) in zip(points,points.dropFirst()) where b.at>low && a.at<end {
                let left = Motion.unit(low,a.at,b.at),right = Motion.unit(end,a.at,b.at)
                if path.isEmpty {
                    path.move(to:Point(x:Motion.mix(a.point.x,b.point.x,left),y:Motion.mix(a.point.y,b.point.y,left)))
                }
                path.addLine(to:Point(x:Motion.mix(a.point.x,b.point.x,right),y:Motion.mix(a.point.y,b.point.y,right)))
            }
            return path
        }
        arrowScale = growing ? Motion.ease(phase,0.81,0.96):1
        if growing {
            let ink = section(from:0)
            if arrowScale>0 { ink.addPath(DependencyRoute.arrow(route.points,scale:arrowScale)) }
            line = ink
        } else { line = route.path }
        light = Motion.ease(phase,0,0.12)*(1-Motion.ease(phase,0.78,1))
        if light>0,end>start {
            let tail = section(from:wake)
            glint = tail
            tip = tail.currentPoint
        }
    }

    func illuminate(_ route:DependencyRoute) {
        guard let glint,let tip else { return }
        let c = NSGraphicsContext.current!.cgContext
        c.saveGState(); defer { c.restoreGState() }
        let hue = route.critical ? Ink.pair(0xED404E,0xFF8475):Ink.pair(0x247BF0,0x61C9FF)
        let glimmer = route.critical ? NSColor(0xFFDED1):NSColor(0xD2F6FF)
        let w = route.strokeUnit
        c.setAlpha(light)
        glint.strokeConnector(hue.withAlphaComponent(0.16),weight:route.weight+2.2*w)
        glint.strokeConnector(hue,weight:route.weight+0.32*w)
        let radius = (route.critical ? 1.48:1.32)*w
        let head = Rect(x:tip.x-radius,y:tip.y-radius,width:2*radius,height:2*radius)
        c.setFillColor(hue.cgColor); c.fillEllipse(in:head)
        c.setFillColor(glimmer.cgColor); c.fillEllipse(in:head.insetBy(dx:radius*0.48,dy:radius*0.48))
    }
}

extension Board {
    func drawDependencyInk() {
        guard !routes.isEmpty else { return }
        // Keep the complete route for label clearance and hit testing.
        // Only the ink, including its clearance, grows with time.
        var strokes = [Int:DependencyStroke]()
        if let flow = motionGrid?.flow ?? feedback?.flow,flow.progress<1 {
            let viewport = NSGraphicsContext.current!.cgContext.boundingBoxOfClipPath
            for (index,route) in routes.enumerated() {
                strokes[index] = flow.stroke(for:route,in:viewport)
            }
        }
        for critical in [false,true] {
            // Paint all clearances first so shared branches never erase one another's arrows.
            for (index,route) in routes.enumerated() where route.critical == critical && (critical || route.related || route.hot) {
                (strokes[index]?.line ?? route.path).strokeConnector(Ink.paper,weight:route.weight+2.4)
            }
            // A normal arrow can enter the same end that a critical link leaves.
            if critical {
                let sources = Set(routes.lazy.filter(\.critical).map { $0.link.id })
                for (index,route) in routes.enumerated() where !route.critical && sources.contains(route.target) {
                    let scale = strokes[index]?.arrowScale ?? 1
                    if scale>0 { DependencyRoute.arrow(route.points,scale:scale).strokeConnector(route.color,weight:route.weight) }
                }
            }
            // Stroke shared segments together so multiple links don't darken their common stem.
            for layer in (critical ? 3...5:0...2) {
                let path = CGMutablePath()
                var pen:DependencyRoute?
                for (index,route) in routes.enumerated() where route.layer == layer {
                    if relationPlan != nil,let i = numbers.index[route.target],!plan.tasks[i].links.contains(route.link) {
                        let context = NSGraphicsContext.current!.cgContext
                        context.saveGState(); context.setLineDash(phase:0,lengths:[5,3])
                        route.path.strokeConnector(Ink.blue,weight:1.8); context.restoreGState()
                    } else { path.addPath(strokes[index]?.line ?? route.path); pen = route }
                }
                guard let pen else { continue }
                path.strokeConnector(pen.color,weight:pen.weight)
            }
            if !strokes.isEmpty {
                for (index,route) in routes.enumerated() where route.critical == critical {
                    strokes[index]?.illuminate(route)
                }
            }
        }
    }
}
