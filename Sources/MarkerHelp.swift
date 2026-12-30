import Cocoa

struct MarkerHelp {
    let title:String
    let detail:String
    let color:NSColor
    init(_ title:String,_ detail:String,_ color:NSColor) {
        self.title = title; self.detail = detail; self.color = color
    }
}

extension Board {
    private var todayMarker:MarkerHelp {
        let detail = highlightToday ? "序号底色越深，排期离今天越近。可在「显示」菜单中关闭。":"竖线标出今天，点击「今天」可定位。"
        return MarkerHelp("今天 · \(today) · "+plan.calendar.reason(today),detail,highlightToday ? Ink.amber:Ink.today)
    }

    func marker(at p:Point) -> MarkerHelp? {
        guard editor==nil,drag==nil,panOrigin==nil,cellMenu==nil,datePicker==nil,labelPicker==nil,review==nil,presentation==nil,
              !showPredecessors,!menuOpen,chainHold==nil,!app.modal else { return nil }
        if p.y >= bounds.height-foot { return legendHelp.first { $0.0.contains(p) }?.1 }
        let chart = gantt && p.x>=split && p.x<split+chartWidth
        if chart,p.y>=top+21,p.y<body,unit>=15,zeroDay == nil {
            let d = axisDay(at:p.x)
            if d == today { return todayMarker }
            if !plan.calendar.works(d) { return MarkerHelp("\(d) · "+plan.calendar.reason(d),"浅灰为休息日，可在项目工作日历修改。",Ink.sub) }
        }
        let i = rowAt(p.y)
        guard inBody(p),rows.indices.contains(i) else { return nil }
        if let phase = phaseAt(i) {
            if chart,let span = phase.span,phaseRect(span,i).insetBy(dx:-4,dy:-5).contains(p) {
                return MarkerHelp("阶段 · \(span.start) 至 \(span.end)","左右拖动整组平移，工期不变。右键可解散。",Ink.summary)
            }
            return nil
        }
        if chart,case .task(let k) = rows[i] {
            let t = plan.tasks[k]
            if !schedule.pending.contains(t.id),let action = handle(at:p,task:t,rect:barRect(t,i)) {
                switch action {
                case .progress: return MarkerHelp("进度 · "+t.progressText,"拖动条底的横柄调整完成百分比。",Ink.blue)
                case .bar(_,_,let part,_):
                    let span = schedule.dates[t.id]!
                    let start = part == .start
                    let hint = start ? "拖左竖条，结束日期不变。":"拖右竖条，开始日期不变。"
                    return MarkerHelp(part.rawValue+" · "+(start ? span.start:span.end).description,hint+"双击可选日期。",Ink.blue)
                case .link(_,let end):
                    let destinations = end ? "左端建立 FS，右端建立 FF。":"左端建立 SS，右端建立 SF。"
                    return MarkerHelp(end ? "结束连接点":"开始连接点","拖到另一任务的"+destinations,Ink.blue)
                default: break
                }
            }
        }
        if chart,let route = hoveredRoute,route.contains(p) {
            let name = (route.critical ? "关键路径 · ":"")+route.link.type.rawValue+" · "+route.link.type.label
            let pair = taskLabel(route.link.id)+" → "+taskLabel(route.target)
            let count = sharedRoutes(route,at:p).count
            if count>1 { return MarkerHelp(name,pair+"\n这里有 \(count) 条依赖，右键按任务名选择编辑或解除。",route.critical ? Ink.risk:Ink.blue) }
            return MarkerHelp(name,pair+"\n"+(route.link.bufferUntil == nil ? "":"这段间隔可吸收上游延误。\n")+"单击选中 · 双击编辑 · Delete 解除依赖",route.critical ? Ink.risk:Ink.blue)
        }
        if chart && abs(x(today)+unit/2-p.x)<2 && hoverRow == i {
            let onBar:Bool
            if case .task(let k) = rows[i] { onBar = barRect(plan.tasks[k],i).contains(p) || onCaption(plan.tasks[k].id,p) } else { onBar = false }
            if !onBar { return todayMarker }
        }
        guard case .task(let k) = rows[i] else {
            if chart,case .group(let g) = rows[i],!g.pending,p.x>=x(g.span.start),p.x<=x(g.span.end+1) {
                return MarkerHelp(g.name+" · \(g.count) 项","阶段汇总  \(g.span.start) 至 \(g.span.end)",Ink.summary)
            }
            return nil
        }
        let t = plan.tasks[k], pending = schedule.pendingLabel(t.id)
        let critical = highlightCritical && pending==nil && schedule.slack[t.id]==0
        let cy = y(i)+rowH/2
        if chart {
            if let due = t.due,abs(x(due)+unit/2-p.x)<=4 {
                let gap = (schedule.forecast[t.id] ?? schedule.dates[t.id]!.end)-due
                let info = pending ?? (gap>0 ? "预计晚 \(gap) 天":"预计按期")
                return MarkerHelp("承诺日 · \(due)",info+"。在「排期与承诺」中调整。",gap>0 ? Ink.risk:Ink.warn)
            }
            if let pending { return MarkerHelp(t.title,pending+" · 双击安排开始日期",Ink.warn) }
            let span = displayedSchedule.dates[t.id]!
            let dates = span.start == span.end ? span.start.description:"\(span.start) 至 \(span.end)"
            let r = barRect(t,i)
            if let estimate = schedule.forecast[t.id],abs(x(estimate)+unit/2-p.x)<5,p.y<y(i)+9 {
                return MarkerHelp((t.actual==nil ? "预计完工 · ":"实际完工 · ")+estimate.description,"细线标出跟踪结果，原计划日期保留。",Ink.done)
            }
            if let base = baseline?.dates[t.id],p.y>=y(i)+rowH-5,p.x>=x(base.start),p.x<=x(base.end+1) {
                return MarkerHelp("基线 · \(base.start.short) 至 \(base.end.short)","灰条是保存基线时的计划，方便对比变化。",Ink.line)
            }
            if t.duration==0 && abs(p.x-r.midX)<=7 && abs(p.y-cy)<8 {
                return MarkerHelp(critical ? "关键里程碑":"里程碑",t.title+"  ·  "+dates+"  ·  工期 0 天",critical ? Ink.risk:Ink.orange)
            }
            if let spans = conflictSpans[t.id],p.y<=y(i)+4 {
                let d = axisDay(at:p.x)
                if t.calendar(plan.calendar).works(d) && spans.contains(where:{ $0.start<=d && d<=$0.end }) {
                    return MarkerHelp("责任人时间重叠","\(d) 分配了多项任务，点击责任人格箭头查看负荷。",Ink.orange)
                }
            }
            if critical,p.x>=r.minX,p.x<=r.maxX,abs(p.y-r.maxY-1)<3 {
                return MarkerHelp("关键路径","这项任务没有可用余量，延误可能推迟交付。",Ink.risk)
            }
            if r.contains(p) || onCaption(t.id,p) {
                var detail = dates+"   ·   "+(t.duration == 0 ? "里程碑":"\(t.duration) 天")+"   ·   "+t.progressText
                if !t.owner.isEmpty { detail += "   ·   "+t.owner }
                if captionMode.contains(.status) { detail += "   ·   "+(t.blocked == nil ? t.status:"受阻") }
                if let focus = todayFocus(t) { detail += "\n"+focus.label }
                if t.duration>0 && r.contains(p) { detail += "\n拖中间平移，工期不变 · 拖两端竖条改日期" }
                return MarkerHelp(t.title,detail,t.duration == 0 ? Ink.orange:Ink.blue)
            }
            if selected==t.id,let latest = schedule.latestEnds[t.id],let slack = schedule.slack[t.id],
               slack>0,p.x>r.maxX,p.x<=x(latest+1)+4,abs(p.y-cy)<=6 {
                return MarkerHelp("可用余量 · \(slack) 天","虚线表示不推迟当前交付的可移动范围。",Ink.blue)
            }
            return nil
        }
        guard let c = colAt(p.x) else { return nil }
        let r = cell(c,i)
        switch c {
        case .start:
            if let pending { return MarkerHelp(pending,pending=="待排" ? "双击开始格安排日期，或恢复自动排期。":"请先为尚未排定的前置任务安排日期。",Ink.warn) }
            if p.x<=r.minX+15,let d = t.fixed?.start ?? t.start {
                return MarkerHelp((t.fixed != nil ? "保留原表日期 · ":"最早开始日 · ")+d.description,"双击开始日期，选「恢复自动」解除限制。",Ink.blue)
            }
        case .title:
            if t.duration==0 && abs(p.x-r.minX-titleInset(k)-4)<=7 {
                return MarkerHelp("里程碑","工期为 0，常用于评审、验收或交付节点。",Ink.orange)
            }
            if hasVisibleChildren(k) {
                if disclosure(k,i).contains(p) {
                    return MarkerHelp(folded.contains(t.id) ? "展开子任务":"收起子任务","只改变可见范围，子任务和排期不会删除。",Ink.sub)
                }
                if p.x>=r.maxX-30 && r.width-titleInset(k)>100 {
                    return MarkerHelp("下级任务数",hideCompleted ? "不计已隐藏的完成项，折叠的未完成项仍计入。":"包含所有层级的子任务，折叠后仍计入。",Ink.sub)
                }
            }
            if hideCompleted && t.progress==100 && hasVisibleChildren(k) {
                return MarkerHelp("已完成的父任务","还有未完成的子任务，因此保留这一行。",Ink.done)
            }
            if critical && p.x<r.minX+13 { return MarkerHelp("关键任务","红线表示没有可用余量，延误可能推迟交付。",Ink.risk) }
            let available = min(r.maxX,tableWidth)-r.minX-titleInset(k)-(hasVisibleChildren(k) ? 34:8)
            if (t.title as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:12)]).width>available {
                let span = displayedSchedule.dates[t.id]!
                return MarkerHelp(t.title,pending ?? "\(span.start) 至 \(span.end)  ·  \(t.duration) 天",Ink.blue)
            }
        case .id:
            if p.x<16 { return MarkerHelp("移动任务","拖到两行之间排序，停在任务上成为子任务。",Ink.sub) }
            if let focus = todayFocus(t) {
                return MarkerHelp(focus.label,"\(focus.span.ganttDates)  ·  \(t.title)  ·  固定 ID #\(t.id)\n今天及前后 3 天的未完成任务会高亮，越近颜色越深。",Ink.amber)
            }
        case .owner:
            if conflictSpans[t.id] != nil && abs(p.x-r.maxX+18)<7 {
                return MarkerHelp("责任人时间重叠","同一天安排了多项工作，点下拉箭头查看负荷。",Ink.orange)
            }
        case .status:
            if let reason = t.blocked { return MarkerHelp("受阻 · "+t.progressText,reason+"。点状态格右侧箭头可解除。",Ink.warn) }
        case .progress:
            if t.unknownProgress { return MarkerHelp("进度待估","已有状态但尚未给出完成比例，双击可填写。",Ink.sub) }
        case .duration:
            if let raw = t.source?.duration,raw.contains(".") || raw.contains("小时") || raw.contains("?") || raw.contains("约") {
                return MarkerHelp("原表工期 · "+raw,"APlus 按整日排期，当前工期为 \(t.duration) 天。",Ink.blue)
            }
            if t.continuous==true { return MarkerHelp("连续自然日","周末与节假日照常计入工期。",Ink.blue) }
        default: break
        }
        return nil
    }
    func dismissMarker() {
        markerTimer?.invalidate(); markerTimer = nil; markerPoint = nil
        if markerPopup != nil { markerPopup = nil; needsDisplay = true }
    }
    func hoverMarker(_ point:Point) -> Bool {
        guard let hint = marker(at:point) else { dismissMarker(); return false }
        if let last = markerPoint,abs(last.y-point.y)<rowH/2,abs(last.x-point.x)<72,
           let prior = markerPopup ?? marker(at:last),prior.title==hint.title,prior.detail==hint.detail {
            markerPoint = point
            return true
        }
        dismissMarker()
        markerPoint = point
        markerTimer = Timer.scheduledTimer(withTimeInterval:0.35,repeats:false) { [weak self] _ in
            guard let self,self.window?.isKeyWindow==true,let current = self.markerPoint,let hint = self.marker(at:current) else { return }
            self.markerPopup = hint; self.needsDisplay = true
        }
        return true
    }
    func drawMarker() {
        guard markerPopup != nil,let point = markerPoint,let hint = marker(at:point) else { return }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byCharWrapping; style.lineSpacing = 2
        let title = NSAttributedString(string:hint.title,attributes:[.font:NSFont.systemFont(ofSize:12.5,weight:.semibold),.foregroundColor:Ink.text,.paragraphStyle:style])
        let detail = NSAttributedString(string:hint.detail,attributes:[.font:NSFont.systemFont(ofSize:11.5),.foregroundColor:Ink.sub,.paragraphStyle:style])
        let width = min(470,bounds.width-18,max(178,ceil(title.size().width)+42,ceil(detail.size().width)+30))
        let options:NSString.DrawingOptions = [.usesLineFragmentOrigin,.usesFontLeading]
        let titleHeight = ceil(title.boundingRect(with:NSSize(width:width-39,height:0),options:options).height)+1
        let detailHeight = ceil(detail.boundingRect(with:NSSize(width:width-27,height:0),options:options).height)+1
        let bottom = body+bodyH-4
        let height = min(bottom-7,titleHeight+detailHeight+25)
        let above = point.y-height-18>=top || point.y+height+19>bottom
        let y = min(bottom-height,max(7,above ? point.y-height-16:point.y+18))
        let rect = Rect(x:max(7,min(bounds.width-width-7,point.x-20)),y:y,width:width,height:height)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
        shadow.shadowBlurRadius = 9; shadow.shadowOffset = NSSize(width:0,height:-2)
        shadow.set()
        box(rect,Ink.line.withAlphaComponent(0.65),10)
        NSGraphicsContext.restoreGraphicsState()
        box(rect.insetBy(dx:0.7,dy:0.7),Ink.paper,9)
        box(Rect(x:rect.minX+13,y:rect.minY+15,width:7,height:7),hint.color,3.5)
        // Preserve the measured second line even when the title is only one line tall.
        let bottomText = min(detailHeight,height-24-min(titleHeight,18))
        title.draw(with:Rect(x:rect.minX+26,y:y+10,width:width-39,height:height-bottomText-24),options:options)
        detail.draw(with:Rect(x:rect.minX+13,y:rect.maxY-bottomText-9,width:width-27,height:bottomText),options:options)
    }
}
