import Cocoa

enum PlanLens {
    case dates(Span)
    case tasks(String,Set<Int>)
    var title:String {
        switch self {
        case .dates(let span): return "\(span.start) 至 \(span.end)"
        case .tasks(let text,_): return text
        }
    }
    func ids(_ plan:Plan,_ schedule:Schedule) -> Set<Int> {
        switch self {
        case .dates(let range):
            return Set(schedule.dates.compactMap { id,span in
                !schedule.pending.contains(id) && span.start<=range.end && span.end>=range.start ? id:nil
            })
        case .tasks(_,let ids): return ids
        }
    }
}

extension Board {
    func showLens(_ new:PlanLens) {
        if lensOrigin == nil { lensOrigin = workspace }
        if case .tasks = new {
            query = ""; filter = ""; search?.removeFromSuperview(); search = nil
        }
        lens = new; scrollY = 0
        refresh()
        if let id = selected,let index = indices[id] {
            scrollY = max(0,y(index)-body-bodyH/3)
            clamp()
        }
    }
    func closeLens() {
        lens = nil
        if let origin = lensOrigin { lensOrigin = nil; restore(origin) }
        else { refresh() }
    }
    func holdSpace() {
        guard let id = selected,chainHold == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self,self.selected == id,self.editor == nil,self.window?.firstResponder === self else { return }
            self.hidePredecessors()
            self.chainOrigin = self.workspace
            self.lit = self.schedule.relatives(of:id)
            self.needsDisplay = true
        }
        chainHold = work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.24,execute:work)
    }
    func releaseSpace(open:Bool = false) {
        guard let chainHold else { return }
        chainHold.cancel(); self.chainHold = nil
        if let old = chainOrigin {
            chainOrigin = nil; lit = nil
            if workspace != old { restore(old) }
            needsDisplay = true
        } else if open { app.command("edit") }
    }
    override func keyUp(with event:NSEvent) {
        if event.keyCode == 49 { releaseSpace(open:true) }
        else { super.keyUp(with:event) }
    }
    func axisDay(at xx:CGFloat) -> Day {
        startAxis+Int(floor((xx-axisX)/unit))
    }
    func resizePage(to requested:CGFloat,at point:Point? = nil) {
        guard drag == nil,panOrigin == nil,reorder == nil else { return }
        let scale = min(maxPageZoom,max(0.7,requested))
        guard abs(scale-pageZoom)>0.00001 else {
            if requested < 0.7 || requested > maxPageZoom {
                let maximum = Int((maxPageZoom*100).rounded())
                let hint = requested < 0.7 ? "最小比例为 70%　·　⌘0 还原" :
                    (maximum<200 ? "当前窗口最多放大到 \(maximum)%，拉大窗口可继续" : "最大比例为 200%　·　⌘0 还原")
                if notification != hint { flash(hint) }
            }
            return
        }
        hidePredecessors()
        var focus = point ?? Point(x:split+chartWidth/2,y:body+bodyH/2)
        if let id = editingID ?? (point == nil ? selected:nil),let i = indices[id],inBody(Point(x:0,y:y(i)+rowH/2)) {
            let r = cell(column,i)
            focus = Point(x:r.midX,y:r.midY)
        }
        let ratio = pageZoom/scale
        let field = focus.x>=frozen && focus.x<tableWidth ? focus.x-frozen+scrollX : nil
        let pointsPerDay = unit
        let day = gantt && focus.x>=split ? (focus.x-axisX)/pointsPerDay : nil
        if inBody(focus) { scrollY += focus.y*(1-ratio) }
        pageZoom = scale
        // Fitting again here would shrink each day as the page grows, cancelling
        // the zoom of the bars and changing weeks into months.
        if gantt && prefs.scale == .fit {
            zoom = abs(fitUnit-pointsPerDay)<0.00001 ? nil : pointsPerDay
        }
        if let field { scrollX = field+frozen-focus.x*ratio }
        if let day { chartScroll = day*unit+split-focus.x*ratio }
        if let id = editingID,let i = indices[id] {
            // Keep the live field in view without ending an edit or touching its text.
            scrollY += min(0,y(i)-body)+max(0,y(i)+rowH-body-bodyH)
            revealColumn(editingColumn)
        }
        hoverRow = -1; hoveredRoute = nil; hover = ""
        clamp()
        layoutSubtreeIfNeeded()
        // Confirming or cancelling a provisional row restores its previous selection, not the old scale.
        draftOrigin?.pageZoom = pageZoom == 1 ? nil : pageZoom
        draftOrigin?.zoom = zoom
        presentation?.frame = bounds
        presentation?.needsDisplay = true
    }
    override func magnify(with event:NSEvent) {
        let p = at(event)
        guard gantt,p.x>=split,p.y>=top,drag == nil,finishEdit() else { return }
        magnify(at:p.x,by:event.magnification)
    }
    func magnify(at xx:CGFloat,by change:CGFloat) {
        hidePredecessors()
        let anchor = (xx-axisX)/unit
        zoom = max(0.035,min(250,unit*exp(change)))
        chartScroll = anchor*unit-(xx-split)
        if prefs.view == .gantt { fitOrigin = nil }
        clamp()
        draftOrigin?.zoom = zoom
        draftOrigin?.chartScroll = chartScroll
    }
    func panTimeline(_ amount:CGFloat) {
        let old = chartScroll
        chartScroll += amount
        clamp()
        guard amount != 0,old == chartScroll else { return }
        let hint = maxChart == minChart ? "已显示全程，用 ⌥ 滚轮放大时间轴后横移" : (amount<0 ? "已到时间轴开头":"已到时间轴末尾")
        if notification != hint { flash(hint) }
    }
    func zoomTimeline(inward:Bool) {
        guard gantt else { flash("按 ⌘1 显示甘特图"); return }
        let center = split + chartWidth/2
        var anchor = center
        if let id = selected,let span = displayedSchedule.dates[id] {
            let day = (x(span.start)+x(span.end+1))/2
            if day<split || day>split+chartWidth { chartScroll += day-center }
            else { anchor = day }
        }
        magnify(at:anchor,by:inward ? 0.30 : -0.30)
    }
    func fitSelected() {
        if let (value,offset) = fitOrigin {
            fitOrigin = nil; zoom = value; chartScroll = offset; needsLayout = true; clamp()
            return
        }
        let dates = selection.subtracting(schedule.pending).compactMap { schedule.dates[$0] }
        guard let a = dates.map(\.start).min(),let b = dates.map(\.end).max() else { flash("请先选择要放大的任务"); return }
        fitOrigin = (zoom,chartScroll); needsLayout = true
        let days = CGFloat(b-a+1)
        zoom = max(0.01,chartWidth/(days+min(2,days*0.22)))
        chartScroll = (CGFloat(a-startAxis)+days/2)*unit-chartWidth/2
        clamp()
    }
    func drawBreadcrumb(_ visible:Range<Int>) {
        guard scrollY>0 else { return }
        for i in visible {
            guard case let .task(idx) = rows[i] else { continue }
            let task = plan.tasks[idx]
            var trail = [(String,Int)]()
            var parent = task.parentId
            while let id = parent,let index = schedule.outline.index[id] {
                let t = plan.tasks[index]
                trail.append((t.title,id)); parent = t.parentId
            }
            trail.reverse()
            for depth in task.phases.indices.reversed() {
                if let row = rows[..<i].lastIndex(where:{ row in
                    if case let .group(g) = row { return g.key.depth == depth && g.range.contains(idx) }
                    return false
                }), case let .group(g) = rows[row] {
                    let first = g.range.first { !hiddenCompleted.contains($0) } ?? idx
                    trail.insert((g.name,plan.tasks[first].id),at:0)
                }
            }
            guard !trail.isEmpty else { return }
            let area = Rect(x:colX(.title)+5,y:top+21,width:width(.title)-10,height:19)
                .intersection(Rect(x:width(.id),y:top,width:tableWidth-width(.id),height:body-top))
            guard area.width >= 72 else { return }
            if trail.count>3 || (trail.count>2 && area.width<150) {
                trail = [trail.first!,("+"+String(trail.count-2),0),trail.last!]
            }
            let per = (area.width-CGFloat(trail.count-1)*10)/CGFloat(trail.count)
            var xx = area.minX
            for (k,item) in trail.enumerated() {
                if k>0 { label("›",Rect(x:xx,y:area.minY,width:10,height:18),11,Ink.faint,.medium,.center); xx += 10 }
                let r = Rect(x:xx,y:area.minY,width:per,height:18)
                label(item.0,r,10.5,Ink.blue,.medium,.center)
                if item.1 != 0 { hit("trail/\(item.1)",r,"定位至 "+item.0) }
                xx += per
            }
            return
        }
    }
    func drawAttention(_ visible:Range<Int>) {
        let bodyRect = Rect(x:0,y:body,width:bounds.width-12,height:bodyH)
        clipped(bodyRect) {
            for i in visible {
                guard case let .task(idx) = rows[i] else { continue }
                let t = plan.tasks[idx], bar = barRect(t,i)
                let row = Rect(x:0,y:y(i),width:bodyRect.width,height:rowH)
                if let lit {
                    if lit.contains(t.id) { box(Rect(x:0,y:row.minY,width:3,height:rowH),Ink.blue) }
                    else { box(row,Ink.paper.withAlphaComponent(0.78)) }
                }
                if cycleEdges[t.id] != nil {
                    box(row,Ink.risk.withAlphaComponent(0.14))
                    box(Rect(x:0,y:row.minY,width:4,height:rowH),Ink.risk)
                }
                if gantt,selected == t.id,!displayedSchedule.pending.contains(t.id),drag == nil, (bar.maxX < split || bar.minX>split+chartWidth) {
                    let right = bar.minX>split+chartWidth
                    let days = max(1,Int(ceil((right ? bar.minX-split-chartWidth:split-bar.maxX)/unit)))
                    let r = Rect(x:right ? split+chartWidth-112:split+4,y:row.midY-9,width:108,height:18)
                    box(r,Ink.primary,7)
                    label("向\(right ? "右":"左") \(days) 天",r,11,.white,.medium,.center)
                    if r.intersects(bodyRect) { hit("locate",r.intersection(bodyRect),"仅移动时间轴到此任务") }
                }
            }
            if showPredecessors,let task = chosen,editor == nil,drag == nil,datePicker == nil,lit == nil,review == nil,
               presentation == nil,cycleEdges.isEmpty,selection.count == 1,let row = indices[task.id],visible.contains(row),
               !task.links.isEmpty,y(row)>=body,y(row)+rowH<=bodyRect.maxY {
                drawPredecessors(task,row:row,area:bodyRect)
            }
        }
    }
}


extension Board {
    func hidePredecessors() {
        guard showPredecessors else { return }
        showPredecessors = false
        // Discard the overlay's hit regions before the next mouse event, even before repaint.
        let top = body
        controls.removeAll { key,rect,_ in
            key == "dismissPred" || key == "allPred" || (key.hasPrefix("trail/") && rect.minY >= top)
        }
        needsDisplay = true
    }
    func drawPredecessors(_ task:Task,row:Int,area:Rect) {
        let links = task.links.sorted { numbers.row($0.id)<numbers.row($1.id) }
        let above = Int((y(row)-body)/rowH), below = Int((area.maxY-y(row)-rowH)/rowH)
        let useBelow = above<min(4,links.count) && below>above
        let count = max(0,min(4,links.count,useBelow ? below:above))
        let deciding = Set(schedule.driving[task.id] ?? [])
        for (i,edge) in links.prefix(count).enumerated() {
            let index = numbers.index[edge.id]!, t = numbers.tasks[index], span = schedule.dates[edge.id]!
            let top = y(row)+rowH*CGFloat(useBelow ? i+1:i-count)
            let r = Rect(x:0,y:top,width:area.width,height:rowH)
            let relation = Link(id:index+1,type:edge.type,lag:edge.lag,sameTime:edge.sameTime).description
            let active = deciding.contains(t.id)
            let pending = schedule.pendingLabel(t.id)
            let detail = "前置 \(relation) · \(t.title) · "+(pending ?? "\(span.start) 至 \(span.end)")+(active ? " · 决定开始":"")
            box(r,Ink.sand); box(Rect(x:0,y:top,width:3,height:rowH),Ink.orange)
            box(Rect(x:3,y:r.maxY-1,width:r.width-3,height:1),Ink.orange.withAlphaComponent(0.22))
            hit("dismissPred",r,detail+" · 单击收起")
            let tag = cell(.id,row).offsetBy(dx:0,dy:top-y(row))
            icon("link",12,tag.midY,10,Ink.warn)
            label("\(index+1)",Rect(x:19,y:top,width:tag.width-20,height:rowH),11.5,Ink.warn,.semibold,.center,digits:true)
            let extra = i==count-1 && count<links.count
            let end = area.maxX-(extra ? 116:36)
            let nameWidth = min(width(.title),min(tableWidth,end)-tag.maxX)
            let summaryEnd = tag.maxX+nameWidth
            let beak = min(86,nameWidth*0.47)
            let badge = Rect(x:summaryEnd-beak-3,y:r.midY-8,width:beak,height:16)
            box(badge,active ? Ink.orange.withAlphaComponent(0.25):Ink.paper.withAlphaComponent(0.5),5)
            label(relation,badge,11,Ink.warn,active ? .semibold:.regular,.center,digits:true)
            label(t.title,Rect(x:tag.maxX+7,y:top,width:nameWidth-beak-14,height:rowH),12,Ink.warn,.medium)
            clipped(Rect(x:summaryEnd,y:top,width:min(tableWidth,end)-summaryEnd,height:rowH)) {
                for c in scrollingColumns where c != .title {
                    var text = c.value(t,span,in:numbers)
                    if c == .start || c == .end { text = pending ?? (c == .start ? span.start:span.end).short }
                    if c == .pred { text = active ? "决定开始":"前置" }
                    if c == .duration { text += " 天" }
                    if c == .progress { text = t.progressText }
                    label(text,Rect(x:colX(c)+3,y:top,width:width(c)-6,height:rowH),11.5,Ink.warn,.regular,.center,digits:c != .owner)
                }
            }
            if gantt && pending == nil {
                let axis = Rect(x:split,y:top,width:end-split,height:rowH)
                clipped(axis) {
                    let a = x(span.start), b = x(span.end+1)
                    if a>axis.maxX || b<split {
                        let direction = a>axis.maxX ? "\(span.start.short) →":"← \(span.end.short)"
                        label(direction,axis.insetBy(dx:6,dy:0),11,Ink.warn,.medium,a>axis.maxX ? .right:.left)
                    } else if t.duration == 0 { diamond((a+b)/2,r.midY,5,Ink.orange) }
                    else { box(Rect(x:a+1,y:r.midY-4,width:max(3,b-a-2),height:8),Ink.orange.withAlphaComponent(active ? 0.86:0.49),3) }
                }
            }
            if extra {
                let more = Rect(x:end,y:r.midY-9,width:78,height:18)
                box(more,Ink.paper,5); label("全部 \(links.count) 条",more,11,Ink.warn,.medium,.center)
                hit("allPred",more,"查看全部前置与排期限制")
            }
            let jump = Rect(x:area.maxX-31,y:top,width:30,height:rowH)
            icon("arrow.up.right",jump.midX,jump.midY,12,Ink.warn)
            hit("trail/\(t.id)",jump,"定位至"+detail+" · Esc 返回")
        }
    }
    func showAllPredecessors() {
        guard let t = chosen,!t.links.isEmpty else { return }
        let links = t.links.sorted { numbers.row($0.id)<numbers.row($1.id) }
        let f = Form("第 \(numbers.row(t.id)) 行的前置任务",414,width:706,accept:"定位至所选任务",dismiss:"关闭")
        defer { f.dispose() }
        f.caption(t.title+"    ·    "+(t.start.map { "最早开始 \($0)" } ?? "自动排期"),23,17,655)
        let grid = DataGrid(f,Rect(x:20,y:49,width:666,height:300),label:"前置任务")
        let causes = Set(schedule.driving[t.id] ?? [])
        grid.display([("序号",49),("任务",183),("关系",102),("开始",99),("结束",99),("作用",104)],links.map { link in
            let n = numbers.row(link.id), s = schedule.dates[link.id]!
            return ["\(n)",numbers.tasks[n-1].title,Link(id:n,type:link.type,lag:link.lag,sameTime:link.sameTime).description,
                    schedule.pendingLabel(link.id) ?? s.start.description,schedule.pending.contains(link.id) ? "—":s.end.description,causes.contains(link.id) ? "决定开始":"前置"]
        })
        grid.onOpen = { _ in NSApp.stopModal(withCode:.OK) }
        if f.run(),links.indices.contains(grid.table.selectedRow) { jumpToTask(links[grid.table.selectedRow].id) }
    }
}
