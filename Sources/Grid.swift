import Cocoa

struct TodayFocus {
    let span:Span
    let today:Day
    let offset:Int
    let strength:CGFloat

    init?(_ span:Span,today:Day) {
        self.span = span
        self.today = today
        // Signed calendar days to the interval, including both endpoints.
        offset = span.start>today ? span.start-today:min(span.end-today,0)
        switch abs(offset) {
        case 0: strength = 1
        case 1: strength = 0.60
        case 2: strength = 0.34
        case 3: strength = 0.17
        default: return nil
        }
    }
    var label:String {
        if offset < 0 { return offset == -1 ? "计划昨天结束，尚未完成":"计划在 \(-offset) 天前结束，尚未完成" }
        if offset > 0 { return offset == 1 ? "计划明天开始":"计划 \(offset) 天后开始" }
        if span.start == span.end { return "安排在今天" }
        if span.end == today { return "计划今天结束" }
        if span.start == today { return "计划今天开始" }
        return "排期包含今天"
    }
}

extension Board {
    func todayFocus(_ task:Task) -> TodayFocus? {
        guard highlightToday,review == nil,lit == nil,task.progress < 100,
              draftBase == nil || editingID != task.id,!displayedSchedule.pending.contains(task.id) else { return nil }
        return TodayFocus(displayedSchedule.dates[task.id]!,today:today)
    }

    // Avoid drawing partial glyphs against the frozen columns or the divider handle.
    private func fieldTextRect(_ rect:Rect) -> Rect {
        let left = max(rect.minX,frozen+2)
        let right = min(rect.maxX,tableWidth-(gantt ? 5:2))
        guard right-left >= min(20,rect.size.width) else { return .zero }
        return Rect(x:left,y:rect.minY,width:right-left,height:rect.height)
    }
    func table(_ visible:Range<Int>) {
        box(Rect(x:0,y:top,width:split,height:body-top),Ink.head)
        NSGraphicsContext.saveGraphicsState()
        for c in columns {
            if c == scrollingColumns.first { NSBezierPath(rect:Rect(x:frozen,y:top,width:fieldWidth,height:body-top)).addClip() }
            let r = Rect(x:colX(c),y:top,width:width(c),height:body-top)
            let left = [Column.title,.phase,.note].contains(c)
            var header = r
            if c == .title {
                header = r.intersection(Rect(x:width(.id),y:top,width:tableWidth-width(.id)-(gantt ? 5:0),height:scrollY>0 ? 21:body-top))
                if header.isEmpty { continue }
            }
            var text = header.insetBy(dx:left ? 12 : 2,dy:0)
            if pairParent == nil && c == .title && header.width>=36 && review == nil && presentation == nil && replayDivider == nil {
                let wide = header.width >= 167
                let w:CGFloat = wide ? 92:26
                let toggle = Rect(x:header.maxX-w-6,y:header.midY-10,width:w,height:20)
                let hint = hideCompleted ? "显示已隐藏的 \(hiddenCompleted.count) 项任务":"隐藏已完成任务，保留仍有未完成子项的父任务"
                if hideCompleted || hover == "toggleCompleted" { box(toggle,hideCompleted ? Ink.focus:Ink.stage,5) }
                let ink = hideCompleted ? Ink.blue:Ink.sub
                icon(hideCompleted ? "eye":"eye.slash",toggle.minX+13,toggle.midY,12,ink)
                if wide {
                    label(hideCompleted ? "显示已完成":"隐藏已完成",Rect(x:toggle.minX+25,y:toggle.minY,width:w-26,height:20),11.5,ink,.medium)
                }
                hit("toggleCompleted",toggle,hint+"    ⌘4")
                text.size.width = max(0,toggle.minX-text.minX-2)
            }
            if c != .title || text.size.width >= 48 {
                let name = replayDivider != nil && [.title,.start,.end,.duration].contains(c) ? c.label:(review == nil ? nil:ProposalReview.cardNames[c.key]) ?? plan.columnName(c)
                label(name,isFrozen(c) ? text:fieldTextRect(text),12,Ink.sub,.medium,left ? .left : .center)
            }
            box(Rect(x:r.maxX-1,y:top,width:1,height:body-top),Ink.rule)
        }
        NSGraphicsContext.restoreGraphicsState()
        drawBreadcrumb(visible)
        clipped(Rect(x:0,y:body,width:tableWidth,height:bodyH)) { tableBody(visible,fullDates) }
    }
    func tableBody(_ visible:Range<Int>,_ fullDates:Bool,idsOnly:Bool = false) {
        let tintWidth = min(325,frozen)
        for i in visible {
            if motionGrid?.concealed.contains(i) == true { continue }
            let frame = Rect(x:0,y:y(i),width:split,height:rowH)
            switch rows[i] {
            case .group(let group):
                let g = projectedGroups[group.key] ?? group
                box(frame,Ink.stage)
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(rect:Rect(x:width(.id),y:frame.minY,width:tableWidth-width(.id),height:rowH)).addClip()
                let name = cell(.title,i)
                let offset = min(max(0,name.width-90),CGFloat(g.key.depth)*14)
                icon(collapsed.contains(g.key) && query.isEmpty && filter.isEmpty ? "chevron.right" : "chevron.down",name.minX+13+offset,name.midY,10,Ink.sub)
                label(g.name,Rect(x:name.minX+26+offset,y:name.minY,width:name.width-53-offset,height:rowH),12.5,Ink.text,.semibold)
                label(String(g.count),Rect(x:name.maxX-29,y:name.minY,width:24,height:rowH),11,Ink.faint,.medium,.center)
                NSBezierPath(rect:Rect(x:frozen,y:frame.minY,width:fieldWidth,height:rowH)).addClip()
                for (c,s) in [(Column.duration,"\(g.workdays) 天"),(.start,fullDates && width(.start) >= 82 ? g.span.start.description : g.span.start.short),(.end,fullDates && width(.end) >= 82 ? g.span.end.description : g.span.end.short),(.progress,"\(g.progress)%")] where columns.contains(c) {
                    label(g.pending && c != .progress ? "待排":s,fieldTextRect(cell(c,i)),11.5,Ink.sub,.semibold,.center,digits:true)
                }
                NSGraphicsContext.restoreGraphicsState()
            case .task(let idx):
                let task = proposed?.id == plan.tasks[idx].id ? proposed! : plan.tasks[idx]
                let span = displayedSchedule.dates[task.id]!
                let on = selection.contains(task.id)
                let focus = todayFocus(task)
                if projected[task.id] != nil { box(frame,Ink.changed) }
                else if on || hoverRow == i { box(frame,on ? Ink.focus : Ink.head) }
                else if schedule.outline.hasChildren(idx) { box(frame,Ink.stage) }
                else if let focus {
                    let strip = Rect(x:0,y:frame.minY,width:tintWidth,height:rowH)
                    Ink.todayTint.draw(in:strip,from:.zero,operation:.sourceOver,fraction:focus.strength)
                }
                NSGraphicsContext.saveGraphicsState()
                for c in idsOnly ? [.id]:columns {
                    if c == scrollingColumns.first { NSBezierPath(rect:Rect(x:frozen,y:frame.minY,width:fieldWidth,height:rowH)).addClip() }
                    let r = cell(c,i)
                    if r.maxX <= 0 || r.minX >= tableWidth { continue }
                    box(Rect(x:r.maxX-1,y:r.minY,width:1,height:rowH),Ink.grid)
                    let field = !isFrozen(c)
                    if field && fieldTextRect(r).isEmpty { continue }
                    if let change = review?.cells[CellKey(id:task.id,column:c)] {
                        drawDelta(change,in:field ? fieldTextRect(r):r); continue
                    }
                    if let group = childSummaries[task.id],c == .duration || c == .start || c == .end {
                        let date = c == .start ? group.start:group.end
                        let value = c == .duration ? "\(group.duration) 天":(fullDates && width(c)>=82 ? date.description:date.short)
                        label(value,fieldTextRect(r),11.5,Ink.sub,.semibold,.center,digits:true)
                        continue
                    }
                    var text = c.value(task,span,in:numbers), align = NSTextAlignment.center, size:CGFloat = 12, color = Ink.text
                    var inset:CGFloat = 4, right:CGFloat = 7, bold = false, digits = true
                    switch c {
                    case .id:
                        color = on ? Ink.blue : Ink.faint; size = text.count>=5 && r.width<60 ? 10:11.5; bold = on
                        if let m = motionGrid,let old = m.oldNumbers[task.id],old != idx {
                            if m.numbers<0.5 { text = String(old+1) }
                            color = color.withAlphaComponent(1-0.42*sin(.pi*m.numbers))
                        }
                        if let focus {
                            let w = min(r.width-20,max(25,CGFloat(text.count)*7.5+9))
                            let badge = Rect(x:round(r.midX+6-w/2),y:r.midY-8.5,width:w,height:17)
                            let fill = focus.offset==0 ? Ink.todayFill:Ink.amber.withAlphaComponent(0.34*focus.strength)
                            box(badge,fill,5)
                            color = focus.offset==0 ? Ink.onToday:Ink.amberText
                            bold = abs(focus.offset)<=1
                        }
                        if replayDivider == nil && (task.id != editingID || draftBase == nil) {
                            for a in 0...1 { for b in 0...2 {
                                box(Rect(x:7+CGFloat(a)*4,y:r.midY-5+CGFloat(b)*4,width:2,height:2),
                                    on ? Ink.blue : (hoverRow == i ? Ink.sub : Ink.split),1)
                            }}
                        }
                        inset = replayDivider == nil ? 15:3; right = 3
                    case .title:
                        align = .left; size = 12.5; digits = false
                        inset = titleInset(idx)
                        if hasVisibleChildren(idx) {
                            let fold = disclosure(idx,i)
                            icon(folded.contains(task.id) && browsing ? "chevron.right" : "chevron.down",fold.midX,fold.midY,10,Ink.sub)
                            bold = true
                            if width(.title)-inset > 100,let n = numbers.index[task.id],numbers.hasChildren(n) {
                                right = 64
                                let count = numbers.end[n]-n-1-hiddenCompleted.count(in:idx+1..<schedule.outline.end[idx])
                                label("阶段 · \(count)",Rect(x:r.maxX-63,y:r.minY,width:56,height:rowH),10.5,Ink.sub,.medium,.right,digits:true)
                            }
                        }
                        if highlightCritical && !displayedSchedule.pending.contains(task.id) && displayedSchedule.slack[task.id] == 0 {
                            box(Rect(x:r.minX+5,y:r.midY-5,width:2.5,height:10),Ink.risk,1.25)
                        }
                        if task.duration == 0 {
                            diamond(r.minX+inset+4,r.midY,4.5,Ink.orange)
                            inset += 15; bold = true
                        }
                    case .actual: color = Ink.done; size = 11.5
                    case .remaining:
                        color = Ink.blue; size = 11.5
                        if let n = task.remaining { text = "\(n) 天" }
                    case .owner:
                        digits = false; color = Ink.sub; align = .left; inset = 7; right = 17
                        if review==nil && replayDivider==nil { icon("chevron.down",r.maxX-9,r.midY,8,Ink.sub) }
                        if conflictSpans[task.id] != nil {
                            right = 24
                            box(Rect(x:r.maxX-20,y:r.midY-2.5,width:5,height:5),Ink.orange,2.5)
                            color = Ink.warn
                        }
                    case .duration:
                        color = Ink.sub
                        if column == .duration && selected == task.id && selection.count == 1 && editor == nil && review == nil {
                            let control = Rect(x:r.maxX-19,y:r.minY+2,width:17,height:r.height-4)
                            box(control,Ink.paper,4)
                            icon("chevron.up",control.midX,r.midY-rowH/4,9,task.duration==10000 ? Ink.disabled:Ink.blue)
                            icon("chevron.down",control.midX,r.midY+rowH/4,9,task.duration==0 ? Ink.disabled:Ink.blue)
                            label(String(task.duration),Rect(x:r.minX+1,y:r.minY,width:r.width-21,height:r.height),task.duration>999 ? 10:12,Ink.text,.medium,.center,digits:true)
                            continue
                        }
                        text = "\(task.duration) 天"
                    case .start,.end:
                        if let pending = displayedSchedule.pendingLabel(task.id) {
                            text = c == .start ? pending:"—"; color = Ink.warn; size = 11.5; break
                        }
                        text = fullDates && width(c) >= 82 ? text : (c == .start ? span.start.short : span.end.short)
                        size = 11.5; color = Ink.sub
                        if c == .end,let original = baseline?.dates[task.id],span.end > original.end { color = Ink.warn; bold = true }
                        if projected[task.id] != nil { color = Ink.warn; bold = true }
                        if c == .start && (task.start != nil || task.fixed != nil) { box(Rect(x:r.minX+3,y:r.midY-2,width:4,height:4),Ink.blue,2) }
                    case .pred:
                        size = 11.5; color = hoverRow == i ? Ink.blue : Ink.sub
                        inset = 5; right = 5; align = .left
                    case .progress:
                        color = task.progress == 100 ? Ink.done : (task.progress == 0 ? Ink.faint : Ink.blue)
                        text = task.progressText; size = 11.5; bold = task.progress > 0
                        if progressChecks(task).progressConflict != nil { text = "⚠ "+text; color = Ink.warn }
                    case .status:
                        color = task.blocked != nil ? Ink.risk:(task.progress == 100 ? Ink.done:(task.status == "未开始" ? Ink.faint:Ink.blue))
                        digits = false; align = .left; inset = 7; right = 15
                        text = task.blocked == nil ? plan.statusText(task):"受阻 · "+plan.statusText(task)
                        if let id = task.businessState,task.progress < 100,task.blocked == nil { color = plan.fields?.business.first { $0.id == id }?.ink ?? Ink.blue }
                        if plan.fields?.showLate == true,let days = plan.late(task,schedule) {
                            text = "逾期\(days)天 · "+text; color = .systemPink; bold = true
                        }
                        if progressChecks(task).progressConflict != nil {
                            icon("exclamationmark.triangle.fill",r.minX+9,r.midY,10,Ink.warn)
                            inset = 18; color = Ink.warn
                        }
                        if review==nil && replayDivider==nil { icon("chevron.down",r.maxX-9,r.midY,8,Ink.sub) }
                    case .custom(let key):
                        digits = false; align = .left; inset = 7
                        if review != nil,ProposalReview.cardNames[key] != nil {
                            text = task.inputs[key] ?? ""
                        } else if let col = plan.fields?.columns.first(where:{ $0.id == key }) {
                            let ids = task.values?[key] ?? []
                            text = col.display(ids)
                            if col.kind != .text {
                                if let first = ids.first { color = col.options.first(where:{ $0.id==first })?.ink ?? Ink.text }
                                right = 17; icon("chevron.down",r.maxX-9,r.midY,8,Ink.sub)
                            }
                        }
                    case .phase,.note: align = .left; inset = 9; color = Ink.sub; digits = false
                    }
                    if draftBase != nil && task.id == editingID && c != .id { continue }
                    let tx = Rect(x:r.minX+inset,y:r.minY,width:r.width-inset-(align == .center && c != .id ? inset : right),height:rowH)
                    let weight:NSFont.Weight = bold ? .semibold : (c == .title && focus?.offset==0 ? .medium:.regular)
                    label(text,field ? fieldTextRect(tx):tx,size,color,weight,align,digits:digits)
                }
                NSGraphicsContext.restoreGraphicsState()
                if on {
                    box(Rect(x:0,y:y(i),width:3,height:rowH),Ink.blue)
                    if task.id == selected && columns.contains(column) && editor == nil {
                        let left:CGFloat = isFrozen(column) ? 0 : frozen
                        let shown = cell(column,i).intersection(Rect(x:left,y:frame.minY,width:tableWidth-left,height:rowH))
                        let border = NSBezierPath(rect:shown.isEmpty ? .zero : shown.insetBy(dx:0.75,dy:0.75))
                        Ink.blue.setStroke(); border.lineWidth = 1.5; border.stroke()
                    }
                }
            }
            box(Rect(x:0,y:frame.maxY-1,width:split,height:1),Ink.rule)
        }
        if review == nil && browsing && y(rows.count) < body+bodyH {
            let r = Rect(x:0,y:y(rows.count),width:tableWidth,height:rowH+5)
            icon("plus",23,r.midY,12,Ink.blue)
            label("新增任务",Rect(x:width(.id)+9,y:r.minY,width:64,height:r.height),12,Ink.blue,.medium)
            let visible = r.intersection(Rect(x:0,y:body,width:tableWidth,height:bodyH))
            let left = width(.id)+81
            let showPhase = left+100<=tableWidth && pairParent == nil
            hit("addBottom",showPhase ? Rect(x:0,y:visible.minY,width:left,height:visible.height):visible,"在末尾新增任务")
            if showPhase {
                box(Rect(x:left,y:r.midY-6,width:1,height:12),Ink.split)
                icon("folder.badge.plus",left+22,r.midY,13,Ink.blue)
                label("新增阶段",Rect(x:left+36,y:r.minY,width:64,height:r.height),12,Ink.blue,.medium)
                hit("newPhase",Rect(x:left,y:visible.minY,width:100,height:visible.height),"创建阶段并添加第一项任务")
            }
            box(Rect(x:0,y:r.maxY-1,width:split,height:1),Ink.grid)
        }
    }
    // Reuse the same geometry in the editor and over the replay's cached
    // rows. Only the text pass needs to collect reserved label space.
    func drawDependencies(_ visible:Range<Int>,bars positions:[Int:Rect],reserveLabels:Bool)
        -> ([Int:ClosedRange<CGFloat>],[Int:[CGFloat]]) {
        var reserved = [Int:ClosedRange<CGFloat>]()
        var crossings = [Int:[CGFloat]]()
        guard !visible.isEmpty,showLinks || lit != nil else { return (reserved,crossings) }
        // Align milestones and bars on the same day to their outermost edge.
        var starts = [Day:CGFloat](), finishes = [Day:CGFloat]()
        for (id,bar) in positions {
            let dates = displayedSchedule.dates[id]!
            starts[dates.start] = min(starts[dates.start] ?? bar.minX,bar.minX)
            finishes[dates.end] = max(finishes[dates.end] ?? bar.maxX,bar.maxX)
        }
        // Below one physical pixel per point, keep thin arrows legible on 1× displays.
        let strokeUnit = max(1,NSGraphicsContext.current!.cgContext.convertToUserSpace(CGSize(width:1,height:0)).width)
        // Keep true offscreen endpoints. Route against visible obstacles only.
        var targets = IndexSet(integersIn:visible)
        var offscreen = [Int:Rect]()
        for pair in crossLinks where min(pair.source,pair.target)<visible.upperBound && max(pair.source,pair.target)>=visible.lowerBound {
            targets.insert(pair.target)
            for row in [pair.source,pair.target] where !visible.contains(row) {
                guard case let .task(idx) = rows[row] else { continue }
                let t = plan.tasks[idx]
                if offscreen[t.id] == nil && !displayedSchedule.pending.contains(t.id) { offscreen[t.id] = barRect(t,row) }
            }
        }
        for i in targets {
            guard case let .task(k) = rows[i] else { continue }
            let t = relationPlan?.tasks[k] ?? (proposed?.id == plan.tasks[k].id ? proposed! : plan.tasks[k])
            for dep in t.links {
                guard let from = positions[dep.id] ?? offscreen[dep.id],let to = positions[t.id] ?? offscreen[t.id] else { continue }
                let illuminated = lit?.contains(dep.id) == true && lit?.contains(t.id) == true
                if !showLinks && !illuminated { continue }
                let a = displayedSchedule.dates[dep.id]!, b = displayedSchedule.dates[t.id]!
                let end = dep.type == .FS || dep.type == .FF
                let edge = end ? finishes[dep.type == .FS ? b.start-1:b.end] : starts[dep.type == .SF ? b.end+1:b.start]
                var route = DependencyRoute(link:dep,target:t.id,from:from,to:to,height:rowH,bars:positions,
                                            sourceEdge:end ? finishes[a.end]:starts[a.start],
                                            targetEdge:edge)
                route.critical = highlightCritical && displayedSchedule.slack[t.id] == 0 && displayedSchedule.driving[t.id]?.contains(dep.id) == true
                route.strokeUnit = strokeUnit
                route.related = selection.contains(dep.id) || selection.contains(t.id) || illuminated
                route.hot = (pickedLine ?? hoveredRoute)?.same(as:route) == true || spliceRoute?.same(as:route) == true
                routes.append(route)
                if reserveLabels {
                    // The longest vertical segment spans the intervening rows.
                    if let source = indices[dep.id],abs(source-i)>1 {
                        let p = route.points
                        let column = p.count >= 5 && abs(p[1].y-p[2].y)>rowH ? p[1].x:p[p.count-2].x
                        for row in ((min(source,i)+1)..<max(source,i)).clamped(to:visible) {
                            crossings[row,default:[]].append(column)
                        }
                    }
                    // Long FF / SS returns can cross a caption at either end.
                    for (id,bar,turn) in [(dep.id,from,route.points[1]),(t.id,to,route.points[route.points.count-2])] {
                        if turn.x<bar.minX-10 || turn.x>bar.maxX+10 {
                            let area = reserved[id] ?? bar.minX...bar.maxX
                            reserved[id] = min(area.lowerBound,turn.x)...max(area.upperBound,turn.x)
                        }
                    }
                }
            }
        }
        // Use the same stack for painting and picking. The last link wins at a shared point.
        DependencyRoute.joinBranches(&routes)
        routes.sort { $0.layer < $1.layer }
        if motionGrid?.caching != true { drawDependencyInk() }
        return (reserved,crossings)
    }

    func timeline(_ visible:Range<Int>) {
        let captions = timelineOnly && pairParent != nil ? captionMode.union([.title]):captionMode
        let upper = top+20, bottom = body+bodyH
        box(Rect(x:split,y:top,width:chartWidth+12,height:body-top),Ink.head)
        let first = Int(floor((split-axisX)/unit))
        let final = Int(ceil((bounds.width-axisX)/unit))
        let days = first...max(first,final)
        let daily = unit >= 15
        let weekly = !daily && unit >= 3.8
        // Only a single-date heading shares its cells with the working calendar.
        let gridTop = daily && zeroDay == nil ? upper : body
        let controls = review == nil && presentation == nil
        let compact = chartWidth < 270
        let headingLimit = split+chartWidth-(controls ? (compact ? 74:90):0)
        if compact {
            let from = startAxis+first, through = startAxis+Int(floor((split+chartWidth-axisX-1)/unit))
            let a = String(from.description.prefix(7)), b = String(through.description.prefix(7))
            let width = headingLimit-split-10
            let title = (a != b && width>=113) ? a+" 至 "+b : a
            label(title,Rect(x:split+6,y:top,width:width,height:20),10.5,Ink.sub,.semibold,digits:true)
        }
        var ticks = [(text:String, rect:Rect, origin:Bool)]()
        var lastTop = split-200, lastBottom = split-100
        let tick = unit < 0.3 ? 365 : (unit < 1.1 ? 90 : (unit < 3.8 ? 30 : 1))
        var previousMonth = -1, previousYear = -1
        for i in stride(from:days.lowerBound,through:days.upperBound,by:tick) {
            let d = startAxis+i, p = d.components, xx = floor(x(d))
            let monthChange = previousMonth != p.month, yearChange = previousYear != p.year
            previousMonth = p.month!; previousYear = p.year!
            let off = tick == 1 && !plan.calendar.works(d)
            if off && (daily || weekly) {
                box(Rect(x:xx,y:gridTop,width:ceil(x(d+1))-xx,height:bottom-gridTop),Ink.off)
            }
            if daily || weekly && d.weekday == 1 || !daily && !weekly && monthChange {
                let major = d.weekday == 1 || monthChange
                if gridTop<body { box(Rect(x:xx,y:gridTop,width:1,height:body-gridTop),Ink.rule) }
                box(Rect(x:xx,y:body,width:major ? 0.85:0.5,height:bottom-body),major ? Ink.rule:Ink.chartGrid)
            }
            let tooShort = (daily || weekly) && i == first && xx+CGFloat(32-p.day!)*unit < split+90
            let place = max(split+7,xx+7)
            let room = headingLimit-place
            if !compact && (monthChange && unit >= 3.8 || yearChange) && xx-lastTop > 87 && !tooShort && room >= 38 {
                let name = unit < 3.8 ? "\(p.year!) 年" : (room >= 76 ? "\(p.year!) 年 \(p.month!) 月":"\(p.month!) 月")
                label(name,Rect(x:place,y:top,width:room,height:20),11.5,Ink.sub,.semibold)
                if xx > split { box(Rect(x:xx,y:top,width:1,height:20),Ink.rule) }
                lastTop = xx
            }
            if let zeroDay {
                let day = d-zeroDay
                if day == 0 || xx-lastBottom > 45 && abs(CGFloat(day)*unit)>45 {
                    let value = day == 0 ? "第 0 天" : (day>0 ? "+":"")+String(day)
                    let r = Rect(x:xx+unit/2-23,y:upper+1,width:46,height:19)
                    if r.minX<split || r.maxX>split+chartWidth { continue }
                    ticks.append((value,r,day==0))
                    lastBottom = xx
                }
            } else if daily {
                let r = Rect(x:xx,y:upper,width:unit,height:22)
                if r.midX-7<split || r.midX+7>split+chartWidth { continue }
                if d == today { box(Rect(x:r.midX-min(10,unit/2),y:upper+2,width:min(20,unit),height:18),highlightToday ? Ink.todayFill:Ink.today,5) }
                let ink = d == today ? (highlightToday ? Ink.onToday:NSColor.white) : (off ? Ink.faint : Ink.sub)
                label(String(p.day!),r,unit < 19 ? 10 : 11.5,ink,.medium,.center,digits:true)
            } else if (weekly && d.weekday == 1 || !daily && !weekly && monthChange) && xx-lastBottom > 40 {
                let text = weekly ? d.short : (unit < 0.3 ? String(p.year!) : "\(p.month!) 月")
                if xx<split || xx+37>split+chartWidth { continue }
                box(Rect(x:xx,y:upper,width:1,height:body-upper),Ink.rule)
                ticks.append((text,Rect(x:xx+3,y:upper,width:38,height:22),false))
                lastBottom = xx
            }
        }
        // Week labels and relative-day labels span several cells. Paint them
        // after the background of every day they cover.
        for tick in ticks {
            if tick.origin { box(tick.rect,Ink.primary,5) }
            label(tick.text,tick.rect,10.5,tick.origin ? .white:Ink.sub,.medium,
                  zeroDay == nil ? .left:.center,digits:zeroDay != nil)
        }
        if controls {
            let right = split+chartWidth
            button("zoomOut",Rect(x:headingLimit,y:top,width:24,height:20),"minus","","缩小时间轴  ⌥⌘－ 或 ⌥ 滚轮")
            let fit = Rect(x:headingLimit+24,y:top,width:right-headingLimit-48,height:20)
            let all = maxChart < 1 && minChart == 0
            if hover == "fit" || all { box(fit.insetBy(dx:1,dy:1),Ink.focus,4) }
            if compact { icon("arrow.left.and.right",fit.midX,fit.midY,11,Ink.blue) }
            else { label(all ? "全程":"适应",fit,11,Ink.blue,.medium,.center) }
            hit("fit",fit,"显示全部日期  ⌥⌘0")
            button("zoomIn",Rect(x:right-24,y:top,width:24,height:20),"plus","","放大时间轴  ⌥⌘＋ 或 ⌥ 滚轮")
        }
        box(Rect(x:split,y:upper,width:chartWidth+12,height:1),Ink.rule)
        if axisFocused { box(Rect(x:split,y:body-2,width:chartWidth,height:2),Ink.blue) }
        clipped(Rect(x:split,y:body,width:chartWidth,height:bodyH)) {
            var positions = [Int:Rect]()
            let nowX = round(x(today) + unit/2)
            if highlightToday && unit>=4 {
                box(Rect(x:x(today),y:body,width:unit,height:bodyH),Ink.amber.withAlphaComponent(0.09))
            }
            for i in visible {
                // The incoming bar still occupies a routing lane while its
                // surface is revealed by the row animation.
                let concealed = motionGrid?.concealed.contains(i) == true
                let r = Rect(x:split,y:y(i),width:chartWidth,height:rowH)
                switch rows[i] {
                case .group(let group):
                    box(r,Ink.stage)
                    let g = projectedGroups[group.key] ?? group
                    if !g.pending {
                        let a = x(g.span.start)+1, b = max(a+4,x(g.span.end+1)-1)
                        let track = Rect(x:a,y:r.midY-3,width:b-a,height:6)
                        box(track,Ink.summary.withAlphaComponent(0.38),3)
                        if g.progress>0 {
                            box(Rect(x:a,y:track.minY,width:max(3,track.width*CGFloat(g.progress)/100),height:6),Ink.summary,3)
                        }
                    }
                    if timelineOnly {
                        let w = min(chartWidth*0.48,ceil((g.name as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:12,weight:.semibold)]).width)+36)
                        let tag = Rect(x:0,y:r.minY,width:w,height:rowH)
                        box(tag,Ink.stage)
                        icon(collapsed.contains(g.key) ? "chevron.right":"chevron.down",12,tag.midY,10,Ink.sub)
                        label(g.name,Rect(x:23,y:tag.minY,width:w-26,height:rowH),12,Ink.text,.semibold)
                    }
                case .task(let idx):
                    let task = plan.tasks[idx]
                    let t = proposed?.id == task.id ? proposed! : task
                    if projected[task.id] != nil { box(r,Ink.changed) }
                    else if selection.contains(task.id) { box(r,Ink.focus) }
                    else if hoverRow == i { box(r,Ink.head.withAlphaComponent(0.7)) }
                    else if schedule.outline.hasChildren(idx) { box(r,Ink.stage) }
                    if let group = childSummaries[task.id] {
                        let a = x(group.start)+1, b = max(a+4,x(group.end+1)-1)
                        box(Rect(x:a,y:r.minY+1,width:b-a,height:3),Ink.summary.withAlphaComponent(0.65),1.5)
                    }
                    if !displayedSchedule.pending.contains(task.id) {
                        let bar = barRect(t,i)
                        positions[task.id] = bar
                        if !concealed && (draftBase == nil || t.id != editingID) { drawBarDetails(t,bar,row:i) }
                    }
                }
                box(Rect(x:split,y:r.maxY-0.5,width:r.width,height:0.5),Ink.chartGrid)
            }
            drawTraceBand()
            if nowX >= split && nowX < bounds.width {
                box(Rect(x:nowX,y:body,width:1,height:bodyH),highlightToday ? Ink.amber:Ink.today.withAlphaComponent(0.67))
            }
            let (reserved,crossings) = drawDependencies(visible,bars:positions,reserveLabels:!captions.isEmpty)
            for (target,edge) in cycleEdges {
                guard let from = positions[edge.id],let to = positions[target] else { continue }
                DependencyRoute(link:edge,target:target,from:from,to:to,height:rowH,bars:positions).path.strokeConnector(Ink.risk,weight:2.4)
            }
            for i in visible {
                if motionGrid?.concealed.contains(i) == true { continue }
                let cy = y(i) + rowH/2
                guard case .task(let k) = rows[i] else { continue }
                let t = proposed?.id == plan.tasks[k].id ? proposed! : plan.tasks[k]
                if draftBase != nil && t.id == editingID { continue }
                // Draw the target after the bar, including rows with no scheduled dates.
                defer {
                    if let due = t.due {
                        let dx = x(due)+unit/2
                        let late = displayedSchedule.pending.contains(t.id) ? 0 : (displayedSchedule.forecast[t.id] ?? displayedSchedule.dates[t.id]!.end)-due
                        let color = late>0 ? Ink.risk:Ink.warn
                        if selected == t.id { line(dx,body,dx,body+bodyH,color.withAlphaComponent(0.4),1) }
                        line(dx,y(i)+1,dx,y(i)+rowH-1,color,2)
                        if late>0 || selected == t.id {
                            let text = late>0 ? "晚 \(late) 天":"目标 "+due.short
                            let after = max(dx+5,(positions[t.id]?.maxX ?? dx)+7,(chartLabels[t.id]?.maxX ?? dx)+6,(chartDetails[t.id]?.maxX ?? dx)+6)
                            let before = min(dx-5,(positions[t.id]?.minX ?? dx)-7,(chartLabels[t.id]?.minX ?? dx)-6,(chartDetails[t.id]?.minX ?? dx)-6)
                            let w = CGFloat(text.count*10+6)
                            let left = after+w<split+chartWidth ? after:before-w
                            if left>=split && dx>=split && dx<=split+chartWidth {
                                label(text,Rect(x:left,y:y(i),width:w,height:rowH),11,color,.semibold)
                            }
                        }
                    }
                }
                guard let r = positions[t.id] else {
                    if timelineOnly || !captions.isEmpty,let pending = displayedSchedule.pendingLabel(t.id) {
                        // Unscheduled rows have no bar, date or drag handles.
                        let text = timelineOnly ? t.title+"  ·  "+pending:t.ganttCaption(captions,dates:pending)
                        let marker = t.due.map { x($0)+unit/2 } ?? split-10
                        let left = marker<split+chartWidth/2 ? max(split+10,marker+7):split+10
                        let right = marker<split+chartWidth/2 ? split+chartWidth-6:min(split+chartWidth-6,marker-7)
                        let rect = Rect(x:left,y:cy-8,width:right-left,height:16)
                        let style = NSMutableParagraphStyle()
                        style.lineBreakMode = .byClipping
                        (text as NSString).draw(in:rect,withAttributes:[.font:NSFont.systemFont(ofSize:11.5),.foregroundColor:Ink.sub,.paragraphStyle:style])
                    }
                    continue
                }
                let critical = highlightCritical && displayedSchedule.slack[t.id] == 0
                if let old = baseline?.dates[t.id] {
                    let start = x(old.start)
                    box(Rect(x:start,y:y(i)+rowH-4,width:max(3,x(old.end+1)-start),height:2.5),Ink.line,1)
                }
                if projected[t.id] != nil,let old = schedule.dates[t.id] {
                    box(Rect(x:x(old.start),y:y(i)+2,width:max(3,x(old.end+1)-x(old.start)),height:2.5),Ink.orange,1)
                }
                if t.duration == 0 {
                    diamond(r.midX,cy,7,critical ? Ink.risk : Ink.orange)
                    drawBarName(t,in:r,mode:captions,reserved:reserved[t.id],crossings:crossings[i] ?? [])
                } else {
                    let fill = t.progress==100 ? NSColor(0x0B806F) : Ink.plannedBar
                    box(r,fill,3.5)
                    if let focus = todayFocus(t) {
                        box(r,Ink.nearBar.withAlphaComponent(focus.strength),3.5)
                    }
                    if t.progress > 0 && t.progress < 100 {
                        let w = r.width * (motionGrid?.progress[t.id] ?? CGFloat(t.progress))/100
                        clipped(Rect(x:r.minX,y:r.minY,width:w,height:r.height)) { box(r,Ink.primary,3.5) }
                    }
                    if critical {
                        box(Rect(x:r.minX+1,y:r.maxY+0.5,width:r.width-2,height:2),Ink.risk,1)
                    }
                    drawBarName(t,in:r,mode:captions,reserved:reserved[t.id],crossings:crossings[i] ?? [])
                    if selected == t.id {
                        let p = NSBezierPath(roundedRect:r.insetBy(dx:-1,dy:-1),xRadius:4,yRadius:4)
                        Ink.blue.setStroke(); p.lineWidth = 1.5; p.stroke()
                    }
                }
                if selected == t.id,t.progress<100,t.due==nil,let slack = displayedSchedule.slack[t.id],slack>0,
                   let latest = displayedSchedule.latestEnds[t.id] {
                    let xx = max(x(latest+1)+5,r.maxX+14,(chartLabels[t.id]?.maxX ?? r.maxX)+6,(chartDetails[t.id]?.maxX ?? r.maxX)+6)
                    let area = Rect(x:xx,y:cy-8,width:104,height:16)
                    let forecast = displayedSchedule.forecast[t.id].map { x($0)+unit/2 }
                    let coversDate = forecast.map { abs($0-area.midX)<area.width/2+5 } ?? false
                    if xx>=split && area.maxX<=split+chartWidth-4 && !coversDate && !routes.contains(where:{ $0.path.intersectsBox(area.insetBy(dx:-3,dy:-2)) }) {
                        box(area,Ink.focus,4)
                        label("还能推 \(slack) 天",area,11,Ink.blue,.medium,.center)
                    }
                }
                if !isLinking { drawHandles(t,r,row:i) }
            }
            drawChartDrag(positions)
            if case let .link(id,fromEnd) = drag {
                // Keep the connection dots above the existing and preview paths.
                let target = linkTarget(dragPoint,from:id,end:fromEnd)?.0
                for key in [id,target].compactMap({ $0 }) {
                    if let row = indices[key],let r = positions[key],let i = schedule.outline.index[key] {
                        drawHandles(plan.tasks[i],r,row:row)
                    }
                }
            }
            drawTraceExits(visible)
        }
    }
}
