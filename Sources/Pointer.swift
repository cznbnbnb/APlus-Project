import Cocoa

extension Board {
    func at(_ event:NSEvent) -> Point { convert(event.locationInWindow,from:nil) }
    func controlAt(_ p:Point) -> (String,Rect,String)? { controls.last { $0.1.contains(p) } }
    func resizing(_ p:Point) -> Column? {
        guard p.x < split-4, p.y >= top && p.y < body else { return nil }
        return columns.first { (isFrozen($0) || p.x >= frozen+4) && abs(colX($0)+width($0)-p.x) < 4 }
    }
    func onDivider(_ p:Point) -> Bool { gantt && !timelineOnly && abs(p.x-split)<5 && p.y>=top && p.y<body+bodyH }
    func inBody(_ p:Point) -> Bool { p.y >= body && p.y < body+bodyH }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = tracking { removeTrackingArea(a) }
        let a = NSTrackingArea(rect:.zero,options:[.mouseMoved,.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self)
        tracking = a; addTrackingArea(a)
    }
    override func mouseExited(with event:NSEvent) {
        dismissMarker()
        hoverRow = -1; hover = ""; hoveredRoute = nil; pointer = .zero; needsDisplay = true
    }
    override func mouseMoved(with event:NSEvent) {
        let p = at(event), key = controlAt(p)
        if kanban != nil && p.y >= 57 { hover = ""; return }
        if replay != nil {
            hover = key?.0 ?? ""; hoverRow = -1; hoveredRoute = nil
            (key == nil ? NSCursor.arrow:NSCursor.pointingHand).set()
            return
        }
        if let idleTip,idleTip.isValid,tip == nil { idleTip.fireDate = Date(timeIntervalSinceNow:7) }
        pointer = p; hoveredRoute = route(at:p)
        if hoveredRoute != nil,inBody(p),rows.indices.contains(rowAt(p.y)),case let .task(i) = rows[rowAt(p.y)] {
            let task = plan.tasks[i], r = barRect(task,rowAt(p.y))
            if !schedule.pending.contains(task.id) && (r.contains(p) || onCaption(task.id,p) || handle(at:p,task:task,rect:r) != nil) {
                hoveredRoute = nil
            }
        }
        if p.x>=split || hoverRow != -1 && hoverRow == rowAt(p.y) { needsDisplay = true }
        let row = inBody(p) ? rowAt(p.y) : -1, name = key?.0 ?? ""
        var cursor = NSCursor.arrow, help = key?.2 ?? ""
        if key != nil { cursor = .pointingHand }
        else if let route = hoveredRoute {
            cursor = .pointingHand
            help = taskLabel(route.link.id)+" → "+taskLabel(route.target)+"  ·  "+route.link.type.label+"  ·  单击选中，双击编辑，Delete 解除依赖"
        } else if p.x>=split && p.y>=top && p.y<body {
            cursor = .crosshair; help = "滚轮横移 · ⌘ 滚轮缩放整体 · ⌥ 滚轮缩放时间轴 · 单击后用方向键平移"
        } else if p.x>=split && inBody(p) && row>=rows.count && browsing {
            cursor = .crosshair; help = "横划新建任务，按项目日历计算工期"
        }
        if onDivider(p) || resizing(p) != nil {
            cursor = .resizeLeftRight; help = "拖动调整宽度，双击恢复默认宽度"
        } else if key == nil,review == nil,p.x < tableWidth,p.y >= top,p.y < body,let c = colAt(p.x),c != .id {
            cursor = .openHand
            help = "左右拖动调整列序，右键管理列。任务名称放在序号后时固定。"
        }
        else if let phase = phaseAt(row),p.x >= split || colAt(p.x) != .id {
            hoveredRoute = nil
            if gantt,p.x>=split {
                if let span = phase.span,phaseRect(span,row).insetBy(dx:-4,dy:-5).contains(p) {
                    cursor = .openHand
                    help = "\(phase.name)    \(span.start) 至 \(span.end)\n左右拖动整组平移，子任务工期不变。右键可解散。"
                } else {
                    cursor = .pointingHand
                    help = phase.span == nil ? "阶段待排，给子任务安排日期后自动汇总":"单击折叠或展开，右键管理阶段"
                }
            } else if colAt(p.x) == .title {
                cursor = .pointingHand
                help = phase.name+" · 单击箭头折叠，双击标题更名，右键管理阶段"
            } else { help = "随子任务自动汇总。拖动阶段条可整组移动，右键可解散。" }
        }
        else if rows.indices.contains(row) {
            switch rows[row] {
            case let .group(g):
                cursor = .pointingHand; help = "\(g.name) · 单击折叠，双击更名，拖到另一窗口复制阶段"
            case let .task(idx):
                let t = plan.tasks[idx], span = schedule.dates[t.id]!
                if p.x >= split && gantt {
                    let r = barRect(t,row)
                    if let status = schedule.pendingLabel(t.id) { help = status+" · "+t.title+" · 双击安排开始日期" }
                    else if let handle = handle(at:p,task:t,rect:r) {
                        if case let .bar(_,_,part,_) = handle {
                            cursor = .resizeLeftRight
                            help = part == .start ? "拖动调整开始日期，保留结束日期":"拖动调整结束日期，保留开始日期"
                        } else if case .progress = handle {
                            hoveredRoute = nil; cursor = .crosshair; help = "拖动调整完成百分比"
                        } else if hoveredRoute == nil {
                            cursor = .crosshair; help = "拖到另一条任务的开始或结束端，建立依赖"
                        }
                    } else if r.contains(p) || onCaption(t.id,p) {
                        hoveredRoute = nil
                        cursor = r.contains(p) ? .openHand:.pointingHand
                        help = "\(t.title)  \(span.start) 至 \(span.end)  ·  \(t.duration) 天  ·  "+t.progressText
                    }
                } else if let c = colAt(p.x) {
                    if c == .id { cursor = .openHand; help = "第 \(numbers.index[t.id].map { String($0+1) } ?? "—") 行 · 固定 ID #\(t.id) · 拖动排序或停在另一项上成为子任务" }
                    else if c == .title {
                        if hasVisibleChildren(idx) && disclosure(idx,row).contains(p) {
                            cursor = .pointingHand; help = folded.contains(t.id) ? "展开子任务" : "折叠子任务"
                        } else { help = t.title+"\n拖选行，双击编辑。拖动序号左侧手柄调整顺序或层级" }
                    }
                    else if c == .pred { if !t.links.isEmpty { cursor = .pointingHand }; help = (t.links.isEmpty ? "" : numbers.predecessors(t)+"\n单击预览，⌥ 单击定位，双击编辑\n") + "可输入 2FS, 3SS+1 或 #19FF" }
                    else if c == .owner || c == .status {
                        if p.x >= cell(c,row).maxX-17 { cursor = .pointingHand }
                        var value = c == .owner ? t.owner:(t.blocked == nil ? plan.statusText(t):"受阻 · "+plan.statusText(t))
                        if c == .status,plan.fields?.showLate == true,let days = plan.late(t,schedule) { value = "已延期 \(days) 天 · \(value)" }
                        help = (value.isEmpty ? "":value+"\n")+"单击选中，双击编辑，点箭头"+(c == .owner ? "勾选多人或查看负荷":"选择状态")
                    }
                    else if c == .duration && selected == t.id && column == .duration && p.x >= cell(c,row).maxX-20 {
                        cursor = .pointingHand; help = "单击或长按，每次增减一个工作日，松开应用"
                    }
                    else if c.isDate {
                        let date = c == .actual ? (t.actual?.description ?? "未填"):(schedule.pendingLabel(t.id) ?? c.value(t,span,in:numbers))
                        help = c.label+"  "+date+"\n单击选中，⌘C 复制，⌘V 粘贴，双击或回车打开日历"
                        if c == .start,t.start != nil || t.fixed != nil { help += "\n在日历中选「恢复自动」解除限制。" }
                    }
                    else if case .custom = c { help = plan.columnName(c)+" · "+cellText(t,c)+"\n双击或回车编辑" }
                    else if c == .phase || c == .note || c == .remaining {
                        let value = c.value(t,span,in:numbers)
                        help = (value.isEmpty ? "":value+"\n")+"单击选中，双击或回车编辑"
                    }
                    else { help = c.value(t,span,in:numbers) }
                    if c == .status || c == .progress || c == .actual || c == .pred {
                        let checks = progressChecks(t)
                        if let warning = checks.progressConflict ?? checks.progressTimingNote ?? checks.finishBlocker {
                            help = warning+"\n"+help
                        }
                    }
                }
            }
        }
        if let review,rows.indices.contains(row),case let .task(i) = rows[row],let col = colAt(p.x),
           let diff = review.cells[CellKey(id:plan.tasks[i].id,column:col)] {
            help = (diff.direct ? "直接建议":"自动联动")+"    "+diff.original+" → "+diff.latest
            cursor = .arrow
        }
        cursor.set()
        if hoverMarker(p) { help = "" }
        if toolTip != help { toolTip = help.isEmpty ? nil : help }
        if name != hover || row != hoverRow { hover = name; hoverRow = row; needsDisplay = true }
    }
    override func mouseDown(with event:NSEvent) {
        let p = at(event)
        if kanban != nil && p.y >= 57 { return }
        dismissMarker()
        pointer = p; dragPoint = p
        let key = controlAt(p)?.0
        if let key,key.hasPrefix("change/") { handleChange(key); return }
        if replay != nil {
            takeControl(p)
            if p.y>=top { return }
        }
        // Resolve this click in the same layout the user saw, including any expanded rows.
        let collapseAfterClick = !extraRows.isEmpty
        defer { if collapseAfterClick && drag == nil { collapseChanges() } }
        if let key,key.hasPrefix("key/") { runFooter(key); return }
        if key=="footerInfo" { return }
        if let key,key.hasPrefix("trace/"),let id = Int(key.dropFirst(6)) { jumpToTask(id); return }
        if let key { observeAction(key,keyboard:false) }
        idleLater()
        if let i = hintFrames.firstIndex(where:{ $0.contains(p) }),hints.indices.contains(i) { acceptHint(i); return }
        if let key,let action = relationActions[key] { action(); return }
        guard resolveRelations() else { return }
        hidePredecessors()
        axisFocused = false
        if key == "dismissPred" { return }
        if review != nil {
            if let key,key.hasPrefix("review") { app.command(key) }
            else if inBody(p),rows.indices.contains(rowAt(p.y)),case let .task(i) = rows[rowAt(p.y)] {
                select(plan.tasks[i].id,colAt(p.x) ?? .title,reveal:false)
            }
            return
        }
        pendingLink?.cancel()

        if chainHold != nil { return }
        if let key, key == "appearance" || key == "toggleTheme" {
            app.command(key); return
        }
        guard finishEdit() else { return }
        window?.makeFirstResponder(self)
        if onDivider(p) {
            if event.clickCount == 2 {
                prefs.split = nil; needsLayout = true; clamp(); saveLayout()
            } else { drag = .divider }
            return
        }
        if let c = resizing(p) {
            if event.clickCount == 2 { prefs.widths[c.key] = nil; clamp(); saveLayout() }
            else { drag = .resize(c,p.x,width(c)) }
            return
        }
        if let pairParent,let key {
            switch key {
            case "zoomIn","zoomOut": zoomTimeline(inward:key=="zoomIn"); return
            case "fit": fitOrigin = nil; zoom = nil; prefs.scale = .fit; chartScroll = 0; needsLayout = true; clamp(); return
            case "addBottom": pairParent.host.edit(); return
            default: break
            }
        }
        if let key,pairParent==nil,p.y>=65,p.y<=96,let slot = shelf.slots.first(where:{$0.item.command==key}) {
            shelf.begin(slot.item,event)
            return
        }
        if let key,key != "toggleCompleted" { app.command(key); return }
        if p.y>=top,p.y<body,p.x<tableWidth {
            if let c = colAt(p.x),c != .id { drag = .header(ColumnMotion(c,at:p,scroll:scrollX)) }
            return
        }
        let i = rowAt(p.y)
        if gantt,p.x>=split,p.x<split+chartWidth {
            if p.y>=top && p.y<body {
                drag = .brush(axisDay(at:p.x)); return
            }
            if inBody(p) {
                if i>=rows.count && browsing { select(nil); traceDay = axisDay(at:p.x); drag = .create(axisDay(at:p.x)); return }
                if let phase = phaseAt(i) {
                    if let span = phase.span,phaseRect(span,i).insetBy(dx:-4,dy:-5).contains(p) {
                        if phase.depth == nil { select(phase.first,.title,reveal:false) }
                        traceDay = span.start
                        drag = .phase(PhaseMotion(phase,start:span.start,at:p.x,unit:unit))
                        NSCursor.closedHand.set()
                    } else if !browsing { flash("请先回到完整计划，再折叠阶段") }
                    else if case let .group(group) = rows[i] { drag = .group(group,p) }
                    else {
                        select(phase.first,.title,reveal:false)
                        toggleChildren(phase.first)
                    }
                    return
                }
                var onBar = false
                if rows.indices.contains(i),case let .task(k) = rows[i] {
                    let t = plan.tasks[k], r = barRect(t,i)
                    if schedule.pending.contains(t.id) {
                        if let edge = route(at:p) { chooseLine(edge,point:p,edit:event.clickCount>1); return }
                        select(t.id,.start,reveal:false)
                        if event.clickCount > 1 { openDate() }
                        return
                    }
                    if let handle = handle(at:p,task:t,rect:r) {
                        if event.clickCount>1,let edge = route(at:p),edge.contains(p,within:2),!r.contains(p) {
                            chooseLine(edge,point:p,edit:true); return
                        }
                        select(t.id,.title,reveal:false)
                        if case let .bar(_,_,part,_) = handle {
                            if event.clickCount>1 {
                                column = part == .start ? .start:.end
                                openDate(); return
                            }
                            traceDay = part == .start ? schedule.dates[t.id]?.start:schedule.dates[t.id]?.end
                            NSCursor.resizeLeftRight.set()
                        } else { NSCursor.crosshair.set() }
                        drag = handle; return
                    }
                    onBar = r.contains(p) || onCaption(t.id,p)
                }
                if !onBar,let edge = route(at:p) { chooseLine(edge,point:p,edit:event.clickCount>1); return }
            }
        }
        guard inBody(p), rows.indices.contains(i) else { select(nil); return }
        switch rows[i] {
        case .group(let group):
            if event.clickCount > 1 && p.x > cell(.title,i).minX + 24 + 14*CGFloat(group.key.depth) { app.renameGroup(group); return }
            if !browsing { flash("请先清除筛选，再折叠阶段"); return }
            drag = .group(group,p)
        case .task(let k):
            let t = plan.tasks[k]
            if event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.command) {
                select(t.id,colAt(p.x) ?? column,reveal:false,extend:event.modifierFlags.contains(.shift),toggle:event.modifierFlags.contains(.command))
                return
            }
            if p.x < split {
                let c = colAt(p.x) ?? .title
                if c == .title && hasVisibleChildren(k) && disclosure(k,i).contains(p) {
                    guard browsing else { flash("请先回到完整计划，再折叠子任务"); return }
                    toggleChildren(t.id)
                    if selection.isEmpty { select(t.id,.title,reveal:false) }
                    return
                }
                if childSummaries[t.id] != nil,c != .title && c != .id {
                    select(t.id,c,reveal:false)
                    if event.clickCount > 1 { flash("阶段随子任务自动汇总，拖动阶段条可整组移动") }
                    return
                }
                if case .custom = c,p.x >= cell(c,i).maxX-18 {
                    if !selection.contains(t.id) { select(t.id,c,reveal:false) }
                    editCustomCell(c); return
                }
                if (c == .owner || c == .status) && p.x >= cell(c,i).maxX-17 {
                    if c == .status && selection.contains(t.id) && selection.count>1 { selected = t.id; column = c }
                    else { select(t.id,c,reveal:false) }
                    openCell(c); return
                }
                if c == .duration,childSummaries[t.id] == nil,selected == t.id,column == .duration,selection.count == 1 {
                    let r = cell(c,i)
                    if p.x>=r.maxX-20 {
                        drag = .stepper(t.id,p.y<r.midY ? 1:-1,r)
                        changeDuration()
                        let timer = Timer(fire:Date().addingTimeInterval(0.42),interval:0.11,repeats:true) { [weak self] _ in self?.changeDuration() }
                        repeatStep = timer
                        RunLoop.main.add(timer,forMode:.common)
                        return
                    }
                }
                if event.clickCount > 1 {
                    select(t.id,c,reveal:false)
                    if c == .id { openCell(.id) }
                    else if c.isDate { openDate() }
                    else { beginEdit() }
                } else if c == .id || c == .title {
                    if c == .id && p.x < 18 {
                        if !selection.contains(t.id) { select(t.id,c,reveal:false) }
                        drag = .row(t.id,p,c)
                    } else {
                        select(t.id,c,reveal:false)
                        drag = .sweep(t.id,c)
                    }
                } else {
                    select(t.id,c,reveal:false)
                    if c.isDate && width(c) <= fieldWidth { revealColumn(c); clamp() }
                    if c == .pred {
                        if event.modifierFlags.contains(.option) { followLink(t,at:p,row:i) }
                        else { showPredecessors = true }
                    }
                }
            } else {
                select(t.id,.title,reveal:false)
                traceDay = axisDay(at:p.x)
                if event.clickCount > 1 { app.command("edit"); return }
                let r = barRect(t,i)
                if r.insetBy(dx:-max(2,5-r.width/2),dy:-2).contains(p) {
                    drag = .bar(t.id,p.x,.move,unit)
                    NSCursor.closedHand.set()
                } else if event.modifierFlags.contains(.option), !onCaption(t.id,p) && p.x < r.minX && axisDay(at:p.x)>=plan.start {
                    app.waitDialog(t.id)
                }
            }
        }
    }
    override func mouseDragged(with event:NSEvent) {
        let p = at(event)
        if shelf.press != nil { shelf.move(p); return }
        dragPoint = p
        switch drag {
        case .stepper: break
        case .header(let motion): beginMovingColumn(motion)
        case .phase(let motion): previewPhase(motion,at:p.x)
        case let .group(group,origin):
            if hypot(p.x-origin.x,p.y-origin.y)>5 { dragGroup(group,event:event) }
        case .brush(let day),.create(let day):
            let d = axisDay(at:max(split,min(split+chartWidth,p.x)))
            let a = min(day,d), b = max(day,d)
            drawnSpan = Span(start:a,end:b)
            if case .create = drag {
                let n = plan.calendar.count(from:a,to:b)
                previewText = "新任务    \(a) 至 \(b)    ·    \(n) 个工作日    ·    松开填写名称"
            } else { previewText = "筛选    \(a) 至 \(b)    ·    含跨期任务与里程碑    ·    Esc 恢复" }
        case let .link(id,end):
            clearPreview()
            if let (target,edge) = linkTarget(p,from:id,end:end) {
                let cycle = schedule.outline.cycle(adding:[edge],to:target)
                if !cycle.isEmpty { describeCycle(cycle,adding:[edge],in:schedule.outline) }
                else {
                    previewText = "\(taskLabel(id))   →   \(taskLabel(target))     ·     \(edge.type.label)  \(edge.type.rawValue)"
                }
            } else { previewText = end ? "从完成端连接，拖到另一任务的左端或右端":"从开始端连接，拖到另一任务的左端或右端" }
        case let .progress(id,r):
            let percent = min(100,max(0,Int(round((p.x-r.minX)*100/r.width))))
            updatePreview(id,fields:["progress":String(percent)])
            previewText = taskLabel(id)+"    ·    已完成 \(percent)%    ·    松开确认"
        case .divider: prefs.split = min(80,max(25,Int(round(p.x*100/bounds.width)))); needsLayout = true; clamp()
        case let .resize(c,x,old): prefs.widths[c.key] = min(650,max(c.minWidth,round(old+p.x-x))); clamp()
        case let .bar(id,x,part,originalUnit):
            if part == .move,let i = indices[id],abs(p.y-y(i)-rowH/2)>rowH/2 && updateSplice(id,at:p) { break }
            spliceRoute = nil
            let delta = abs(p.x-x)<2 ? 0:Int(round((p.x-x)/originalUnit))
            if let fields = proposedBar(id,delta:delta,part:part) {
                updatePreview(id,fields:fields)
                if let span = projectedSchedule?.dates[id],let proposed {
                    traceDay = part == .end ? span.end:span.start
                    previewText = part.rawValue+"    ·    "+String(proposed.duration)+" 天    ·    "+previewText
                }
            } else {
                clearPreview()
                traceDay = part == .end ? schedule.dates[id]?.end:schedule.dates[id]?.start
            }
        case let .sweep(id,c):
            if hypot(p.x-pointer.x,p.y-pointer.y)>=4 {
                scrollY += p.y<body ? -rowH:(p.y>body+bodyH ? rowH:0); clamp()
                let row = max(0,min(rows.count-1,rowAt(p.y)))
                if rows.indices.contains(row),case let .task(idx) = rows[row] {
                    anchor = id; select(plan.tasks[idx].id,c,reveal:false,extend:true)
                }
            }
        case let .row(_,origin,_):
            if event.modifierFlags.contains(.option) || (!bounds.contains(p) && app.projectWindows.count>1 && !inOutdentMargin(p,from:origin)) {
                dragGroup(nil,event:event); return
            }
            if reorder == nil && hypot(p.x-origin.x,p.y-origin.y) >= 4 { startReorder(origin) }
            updateReorder(p)
        case nil: break
        }
        needsDisplay = true
    }
    override func mouseUp(with event:NSEvent) {
        let p = at(event)
        if shelf.press != nil { shelf.end(p); return }
        let collapseAfterDrag = drag != nil && !extraRows.isEmpty
        defer {
            if collapseAfterDrag { collapseChanges() }
            drag = nil; spliceRoute = nil; drawnSpan = nil; pointer = p; hoverRow = inBody(p) ? rowAt(p.y):-1
            if cycleEdges.isEmpty { clearPreview() }
            NSCursor.arrow.set()
        }
        switch drag {
        case .header(let motion): dropColumn(motion,at:p); return
        case let .stepper(id,_,rect):
            repeatStep?.invalidate(); repeatStep = nil
            if let value = proposed,rect.contains(p),value.id == id {
                app.change("update",id:id,fields:["duration":String(value.duration)])
            }
            return
        case .phase(let motion): finishPhase(motion,at:p); return
        case .group(let group,_):
            if !collapsed.insert(group.key).inserted { collapsed.remove(group.key) }
            refreshDisclosure(); return
        case .brush:
            if let span = drawnSpan,inBody(p) || (p.y>=top && p.y<body) { showLens(.dates(span)) }
            else if p.y>=top && p.y<body { axisFocused = true; needsDisplay = true }
            return
        case .create:
            guard let span = drawnSpan,inBody(p),p.x>=split else { return }
            let first = span.start
            let days = max(1,plan.calendar.count(from:first,to:span.end))
            app.startDraft(["title":"新任务","start":first.description,"duration":String(days),"phase":plan.tasks.last?.phase ?? ""])
            return
        case let .progress(id,r):
            if proposed?.id == id {
                let percent = min(100,max(0,Int(round((p.x-r.minX)*100/r.width))))
                app.change("update",id:id,fields:["progress":String(percent)])
            }
            return
        case let .link(id,end):
            // Handle drags take precedence over connector picking.
            if hypot(p.x-pointer.x,p.y-pointer.y)<3,let existing = route(at:pointer) {
                drag = nil
                chooseLine(existing,point:pointer,edit:false)
                return
            }
            guard let (target,edge) = linkTarget(p,from:id,end:end) else { return }
            let cycle = schedule.outline.cycle(adding:[edge],to:target)
            if !cycle.isEmpty { describeCycle(cycle,adding:[edge],in:schedule.outline); return }
            guard let i = schedule.outline.index[target] else { return }
            if plan.tasks[i].links.contains(where:{ $0.id == id && $0.type == edge.type }) {
                flash("已有这条关系，双击连线可修改")
                return
            }
            do {
                var copy = plan
                copy.tasks[i].links.append(edge)
                try app.apply(copy,summary:taskLabel(id)+" → "+taskLabel(target)+" · "+edge.type.rawValue)
                select(target,.title,reveal:false)
            } catch { app.problem(error) }
            return
        case .divider,.resize: saveLayout(); return
        default: break
        }
        switch drag {
        case let .bar(id,x,part,originalUnit):
            if let edge = spliceRoute { commitSplice(id,route:edge); return }
            let delta = abs(p.x-x)<2 ? 0:Int(round((p.x-x)/originalUnit))
            if delta == 0,part != .move,hypot(p.x-pointer.x,p.y-pointer.y)<2,
               let edge = route(at:pointer),edge.contains(pointer,within:2),let row = indices[id],let t = chosen,
               !barRect(t,row).contains(pointer) {
                chooseLine(edge,point:pointer,edit:false); return
            }
            guard let fields = proposedBar(id,delta:delta,part:part),let task = chosen,task.id == id else { return }
            clearPreview()
            traceDay = part == .end ? schedule.dates[id]?.end:schedule.dates[id]?.start
            guard confirmInterval(task,fields) else { return }
            do {
                guard let change = try app.resolveEdits([PlanEdit(op:"update",id:id,fields:fields)]) else { return }
                let result = try Schedule(change.plan)
                if let problem = barConstraint(part,id:id,result:result) { flash(problem); return }
                try app.apply(change.plan)
                traceDay = part == .end ? schedule.dates[id]?.end:schedule.dates[id]?.start
            } catch { flash(error.localizedDescription) }
        case let .row(id,_,c):
            guard let motion = reorder else { select(id,c,reveal:false); return }
            updateReorder(p)
            // Record the pre-drag viewport for undo, then reveal the drop at its scrolled position.
            let dropScroll = scrollY
            stopReorder(restoreScroll:true)
            if let edge = spliceRoute { commitSplice(id,route:edge); return }
            if let slot = motion.target { commitMove(motion.block,to:slot,hint:motion.hint,dropScroll:dropScroll) }
        default: break
        }
    }
    func jumpToTask(_ id:Int) {
        guard schedule.outline.index[id] != nil else { return }
        returnPosition = workspace
        revealTask(id)
        select(id,.title)
        notification = ""
    }

    // Wait out a double click so editing a predecessor never navigates away.
    func followLink(_ task:Task,at point:Point,row:Int) {
        let r = cell(.pred,row).insetBy(dx:5,dy:0)
        let parts = numbers.predecessors(task).parts
        let font = NSFont.monospacedDigitSystemFont(ofSize:11.5,weight:.regular)
        var x = r.minX, target:Int? = task.links.count == 1 ? task.links[0].id : nil
        for (part,link) in zip(parts,task.links) {
            let end = x+(part as NSString).size(withAttributes:[.font:font]).width
            if point.x >= x && point.x <= end && end <= r.maxX { target = link.id; break }
            x = end+(", " as NSString).size(withAttributes:[.font:font]).width
        }
        let jump = DispatchWorkItem { [weak self] in
            guard let self,self.editor == nil,self.selected == task.id,self.drag == nil,!self.app.showingHome else { return }
            if let target { self.jumpToTask(target); return }
            let menu = NSMenu()
            for link in task.links {
                guard let idx = self.schedule.outline.index[link.id] else { continue }
                let title = "第 \(idx+1) 行   "+self.plan.tasks[idx].title
                menu.addItem(Choice(title) { [weak self] in self?.jumpToTask(link.id) })
            }
            menu.popUp(positioning:nil,at:point,in:self)
        }
        pendingLink = jump
        DispatchQueue.main.asyncAfter(deadline:.now()+NSEvent.doubleClickInterval,execute:jump)
    }
    override func rightMouseDown(with event:NSEvent) {
        if kanban != nil && at(event).y >= 57 { return }
        if replay != nil { takeControl(at(event)); return }
        dismissMarker()
        guard resolveRelations() else { return }
        hidePredecessors()
        guard review == nil else { reviewGroups(); return }
        pendingLink?.cancel()
        guard finishEdit() else { return }
        let p = at(event), i = rowAt(p.y)
        if p.y >= body+bodyH+12 { app.popup("lateMenu",point:p); return }
        if pairParent==nil,let key = controlAt(p)?.0,let slot = shelf.slots.first(where:{$0.item.command==key}) {
            shelf.context(slot.item,at:p); return
        }
        if controlAt(p)?.0 == "search" { app.popup("searchMenu",point:p); return }
        if controlAt(p)?.0 == "feishu" { app.popup("feishuOptions",point:p); return }
        let chart = gantt && p.x >= split
        if inBody(p),let phase = phaseAt(i) {
            window?.makeFirstResponder(self)
            if phase.depth == nil { select(phase.first,.title,reveal:false) }
            app.popup("phase",point:p,in:self)
            return
        }
        if chart,let edge = route(at:p) {
            let onBar:Bool
            if rows.indices.contains(i),case .task(let k) = rows[i] {
                let task = plan.tasks[k]
                onBar = !schedule.pending.contains(task.id) && (barRect(task,i).contains(p) || onCaption(task.id,p))
            }
            else { onBar = false }
            if !onBar {
                window?.makeFirstResponder(self)
                chooseLine(edge,point:p,edit:false)
                dependencyMenu(edge,at:p).popUp(positioning:nil,at:p,in:self)
                return
            }
        }
        if inBody(p), rows.indices.contains(i), case let .task(k) = rows[i] {
            window?.makeFirstResponder(self)
            let id = plan.tasks[k].id
            if !selection.contains(id) || selection.count <= 1 {
                select(id,p.x < tableWidth ? colAt(p.x) ?? .title:.title,reveal:false)
            } else if p.x < tableWidth,let c = colAt(p.x) {
                selected = id; column = c; needsDisplay = true
            }
            app.popup(chart ? "chartContext":"context",point:p)
        } else if p.y >= top && p.y < body { app.popup(chart ? "chartHeader":"columns",point:p) }
        else if inBody(p) { app.popup(chart ? "chartHeader":"addMore",point:p) }
    }
    override func scrollWheel(with event:NSEvent) {
        if kanban != nil && !event.modifierFlags.contains(.command) { return }
        if replay != nil { takeControl(at(event)) }
        let p = at(event), onChart = gantt && p.x >= split && p.y >= top && p.y < body+bodyH+12
        let precise = event.hasPreciseScrollingDeltas
        let page = event.modifierFlags.contains(.command)
        if page || (gantt && event.modifierFlags.contains(.option)) {
            var delta = event.scrollingDeltaY != 0 ? event.scrollingDeltaY : event.scrollingDeltaX
            let wheel = event.phase.isEmpty && event.momentumPhase.isEmpty
            // Some mice report only a fractional line or only a point delta.
            if wheel && delta == 0 {
                delta = event.deltaY != 0 ? event.deltaY : event.deltaX
                if delta == 0,let raw = event.cgEvent {
                    let y = raw.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
                    delta = CGFloat(y != 0 ? y : raw.getIntegerValueField(.scrollWheelEventPointDeltaAxis2))
                }
            }
            guard delta != 0 else { return }
            if drag != nil || panOrigin != nil {
                // Never commit a preview after a missed mouse-up. A live drag still owns the pointer.
                guard NSEvent.pressedMouseButtons & (panOrigin == nil ? 1:4) == 0 else { return }
                cancelOperation(nil)
            }
            pendingLink?.cancel()
            let step:CGFloat
            if precise {
                // A single wheel tick should be visible in the percentage. Keep gestures smooth.
                step = (delta > 0 ? 1 : -1) * min(2,max(wheel ? 0.1:0,abs(delta)/32))
            } else { step = (delta > 0) != event.isDirectionInvertedFromDevice ? 1 : -1 }
            if page {
                observeAction("pageIn",keyboard:true)
                resizePage(to:pageZoom + step*0.1,at:p)
            } else {
                observeAction("zoomIn",keyboard:true)
                magnify(at:onChart ? min(split+chartWidth,p.x):split+chartWidth/2,by:step*0.24)
            }
            return
        }
        // Releasing Command before a gesture ends can send an unmodified, zero-distance event.
        guard !movingHeader,event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0 else { return }
        pendingLink?.cancel()
        idleLater()
        if hintFrames.contains(.zero),hintFrames.contains(where:{ $0.contains(p) }) {
            let dy = event.scrollingDeltaY
            if dy != 0 {
                hintIndex = min(hints.count-1,max(0,hintIndex+(dy<0 ? 1:-1)))
                needsDisplay = true
            }
            return
        }
        let mult:CGFloat = precise ? 1/pageZoom : rowH
        var dx = event.scrollingDeltaX*mult, dy = event.scrollingDeltaY*mult
        guard finishEdit() else { return }
        if event.modifierFlags.contains(.shift) || onChart && p.y < body {
            if dx == 0 { dx = dy }
            dy = 0
        }
        if onChart && dx != 0 { observeAction("axis",keyboard:true); panTimeline(-dx) }
        else if !onChart { scrollX -= dx }
        scrollY -= dy
        clamp()
        if let reorder { updateReorder(reorder.point) }
    }
    override func otherMouseDown(with event:NSEvent) {
        if kanban != nil { return }
        if replay != nil { takeControl(at(event)) }
        let p = at(event)
        guard event.buttonNumber == 2,gantt,p.x >= split,p.y >= top,drag == nil,editor == nil else { super.otherMouseDown(with:event); return }
        dismissMarker(); panOrigin = (p.x,chartScroll,p.y,scrollY)
        NSCursor.closedHand.set()
    }
    override func otherMouseDragged(with event:NSEvent) {
        guard let origin = panOrigin,event.buttonNumber == 2 else { super.otherMouseDragged(with:event); return }
        let p = at(event)
        scrollY = origin.vertical + origin.y - p.y
        chartScroll = origin.scroll + origin.x - p.x; clamp()
    }
    override func otherMouseUp(with event:NSEvent) {
        guard panOrigin != nil,event.buttonNumber == 2 else { super.otherMouseUp(with:event); return }
        panOrigin = nil; NSCursor.arrow.set()
    }
}
