import Cocoa

extension CGPath {
    func intersectsBox(_ rect:Rect) -> Bool {
        guard boundingBox.intersects(rect) else { return false }
        var previous = CGPoint.zero, hit = false
        applyWithBlock { ptr in
            let e = ptr.pointee
            if e.type == .closeSubpath { return }
            let next = e.points[e.type == .addCurveToPoint ? 2:e.type == .addQuadCurveToPoint ? 1:0]
            if e.type != .moveToPoint && CGRect(origin:previous,size:CGSize(width:next.x-previous.x,height:next.y-previous.y)).standardized.insetBy(dx:-1,dy:-1).intersects(rect) { hit = true }
            previous = next
        }
        return hit
    }
}

extension Board {
    func chooseLine(_ edge:DependencyRoute,point:Point,edit:Bool) {
        // A dependency is its own selection. A second Delete cannot fall through to a task.
        selected = nil; selection = []; anchor = nil
        pickedLine = edge; traceDay = nil; axisFocused = false
        notification = ""; idleLater(); needsDisplay = true
        if edit { editRoute(edge,at:point) }
    }
    var traceSpan:Span? {
        if case .phase(let motion) = drag { return motion.destination ?? motion.phase.span }
        guard let task = chosen else { return nil }
        if let phase = childSummaries[task.id] { return phase.span }
        return displayedSchedule.pending.contains(task.id) ? nil:displayedSchedule.dates[task.id]
    }
    func drawTraceBand() {
        guard traceDay != nil,let span = traceSpan else { return }
        let left = x(span.start), right = x(span.end+1)
        let milestone:Bool
        if case .phase = drag { milestone = false } else { milestone = chosen?.duration == 0 }
        if !milestone { box(Rect(x:left,y:body,width:right-left,height:bodyH),Ink.blue.withAlphaComponent(0.055)) }
        let path = NSBezierPath()
        for px in milestone ? [(left+right)/2]:[left,right] {
            path.move(to:Point(x:px,y:body)); path.line(to:Point(x:px,y:body+bodyH))
        }
        path.setLineDash([4,3],count:2,phase:0)
        Ink.blue.withAlphaComponent(0.65).setStroke(); path.stroke()
    }
    func drawTraceHeader() {
        guard let day = traceDay,review == nil,presentation == nil else { return }
        let r = Rect(x:split,y:body-21,width:chartWidth,height:20)
        let week = Array("日一二三四五六")[day.weekday]
        var date = "\(day) 周\(week)"
        var detail = ""
        if case .phase(let move) = drag,let span = traceSpan {
            date = "移动阶段    \(span.start) 至 \(span.end)"
            detail = move.offset == 0 ? "松开不移动":(move.result == nil ? "日期未变":"保留子任务工期")
        } else if let t = chosen,let s = traceSpan {
            let a = x(s.start)<split ? "← ":"", b = x(s.end+1)>r.maxX ? " →":""
            date += "   ·   "+a+s.start.short+(s.end==s.start ? "":" – "+s.end.short)+b
            if rows.indices.contains(hoverRow),case let .task(k) = rows[hoverRow] {
                let id = plan.tasks[k].id
                if id != t.id,childSummaries[id] == nil,!displayedSchedule.pending.contains(id),let other = displayedSchedule.dates[id] {
                    let overlap = min(s.end,other.end)-max(s.start,other.start)+1
                    if overlap>0 { detail = "重叠 \(overlap) 天" }
                    else if overlap==0 { detail = "紧接" }
                    else {
                        let first = min(s.end,other.end)+1,last = max(s.start,other.start)-1
                        detail = "间隔 \(-overlap) 天 · \(plan.calendar.count(from:first,to:last)) 工作日"
                    }
                }
            }
        }
        let full = date+(detail.isEmpty ? "":"   |   "+detail)
        box(r,Ink.focus)
        label(r.width<223 ? (detail.isEmpty ? day.description:detail):full,r.insetBy(dx:3,dy:0),11,Ink.blue,.semibold,.center,digits:true)
        let xx = x(day)+unit/2
        if r.contains(Point(x:xx,y:r.midY)) {
            line(xx,body,xx,body+bodyH,Ink.blue.withAlphaComponent(0.43))
            box(Rect(x:xx-2,y:body-3,width:4,height:4),Ink.blue,2)
        }
        hit("traceDay",r,full)
    }
    func drawTraceExits(_ visible:Range<Int>) {
        guard showLinks,!showPredecessors else { return }
        if case .phase = drag { return }
        let relatives:Set<Int>
        if let edge = pickedLine { relatives = [edge.link.id,edge.target] }
        else if let t = chosen,traceDay != nil { relatives = Set(t.links.map(\.id)+(schedule.successors[t.id] ?? [])) }
        else { return }
        var groups = [String:[Int]]()
        for id in relatives.sorted(by:{ numbers.row($0)<numbers.row($1) }) {
            var side = ""
            if let i = indices[id] {
                if i < visible.lowerBound { side = "↑" }
                else if i >= visible.upperBound { side = "↓" }
                else if let span = schedule.dates[id] {
                    if x(span.end+1)<split { side = "←" }
                    if x(span.start)>split+chartWidth { side = "→" }
                }
            } else { side = browsing ? "已折叠":"已筛除" }
            if !side.isEmpty { groups[side,default:[]].append(id) }
        }
        var cx = split+3
        for side in groups.keys.sorted() {
            guard let group = groups[side],let id = group.first else { continue }
            let w = min(172,split+chartWidth-cx-2)
            if w<55 { break }
            let cy = side=="↓" ? body+bodyH-21:body+2
            let rect = Rect(x:cx,y:cy,width:w,height:19)
            let more = group.count>1 ? " +\(group.count-1)":""
            box(rect,Ink.focus,4)
            label(side+" "+taskLabel(id)+more,rect.insetBy(dx:5,dy:0),11,Ink.blue,.medium)
            hit("trace/"+String(id),rect,group.map(taskLabel).joined(separator:"\n"))
            cx += w+5
        }
    }
}
