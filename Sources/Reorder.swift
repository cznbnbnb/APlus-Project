import Cocoa

// Keep the document unchanged while the pointer moves. The marker uses original
// row boundaries, independently of the small animated offset used for painting.
final class RowMotion {
    enum Zone:Equatable { case none, gap(Int), over(Int), adjust(TaskDirection,ready:Bool) }
    let block:TaskBlock
    let origin:Point
    let originalScroll:CGFloat
    let screens:[Rect]
    var point:Point
    var zone = Zone.none
    var since:TimeInterval = 0
    var crossedRow = false
    var target:TaskSlot?
    var highlight:Int?
    var hint = "移到行间调整顺序，停在任务上移入"
    var gap:CGFloat = 0
    var progress:CGFloat = 1
    var timer:Timer?
    var reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    func levelShift(for idx:Int) -> CGFloat {
        guard case .adjust(let direction,_) = zone,target != nil,block.indices.contains(idx) else { return 0 }
        // One gentle overshoot (about 2 pt for a 16 pt indent), then stop exactly on the new level.
        let t = progress
        let shift = 1+(t-1)*(t-1)*(3*t-1)
        return direction == .indent ? shift:-shift
    }
    init(_ block:TaskBlock,from point:Point,scroll:CGFloat,screens:[Rect]) {
        self.block = block; origin = point; self.point = point; originalScroll = scroll
        self.screens = screens
    }
    // A full-screen grip may have less than one indent of travel. A monitor seam is not a stop.
    func outdentAtEdge(_ p:Point) -> Bool {
        guard origin.x-p.x >= 6,let edge = screens.first(where:{ $0.contains(p) })?.minX,
              p.x-edge <= 1,origin.x-edge < 18 else { return false }
        return !screens.contains { $0.contains(Point(x:edge-1,y:p.y)) }
    }
    deinit { timer?.invalidate() }
}

extension TaskBlock {
    var moveCount:String {
        "\(indices.count) 项"+(hiddenCount>0 ? "（含 \(hiddenCount) 项已隐藏）":"")
    }
}

extension Board {
    // The six-dot grip sits less than one indent from the left edge, even with several windows open.
    func inOutdentMargin(_ p:Point,from origin:Point) -> Bool {
        p.x < 0 && p.x >= -48 && inBody(p) && reorder?.crossedRow != true && abs(p.y-origin.y) < rowH*0.52
    }
    func startReorder(_ origin:Point) {
        guard browsing else {
            flash("当前仅显示部分任务，请点底部「回到完整计划」再移动")
            drag = nil
            return
        }
        let screens = window.map { w in NSScreen.screens.map { convert(w.convertFromScreen($0.frame),from:nil) } } ?? []
        let motion = RowMotion(schedule.outline.block(selection,bridging:hiddenCompleted),from:origin,scroll:scrollY,screens:screens)
        reorder = motion
        notification = ""; hoverRow = -1; toolTip = nil
        NSCursor.closedHand.set()
        let timer = Timer(timeInterval:1.0/60.0,repeats:true) { [weak self] timer in
            guard let self,let drag = self.reorder else { timer.invalidate(); return }
            let p = drag.point, edge:CGFloat = 26
            let old = self.scrollY
            if drag.crossedRow && self.bounds.contains(p) && self.inBody(p) {
                let distance = max(0,p.y-(self.body+self.bodyH-edge))-max(0,self.body+edge-p.y)
                if distance != 0 {
                    self.scrollY += (distance > 0 ? 1 : -1)*max(1,round(abs(distance)*0.34))
                    self.clamp()
                }
            }
            if old != self.scrollY || drag.progress < 1 { self.updateReorder(p) }
            else if case .gap = drag.zone,drag.target != nil,drag.gap < 5 { self.updateReorder(p) }
        }
        motion.timer = timer
        RunLoop.main.add(timer,forMode:.common)
    }
    func updateReorder(_ p:Point) {
        guard let m = reorder else { return }
        let oldPoint = m.point
        m.point = p
        if p.x>=split && gantt {
            m.zone = .none; m.target = nil; m.highlight = nil; m.gap = 0; m.progress = 1
            m.hint = "拖到无间隔 FS 连线插入流程，移回表格调整行序"
            if selection.count == 1,let id = selected { _ = updateSplice(id,at:p) }
            needsDisplay = true
            return
        }
        spliceRoute = nil
        let time = ProcessInfo.processInfo.systemUptime
        let dx = p.x-m.origin.x, dy = p.y-m.origin.y+scrollY-m.originalScroll
        if abs(dy) >= rowH*0.52 { m.crossedRow = true }
        var zone = RowMotion.Zone.none
        if (bounds.contains(p) || inOutdentMargin(p,from:m.origin)) && inBody(p) {
            let i = rowAt(p.y), fraction = p.y-body+scrollY-CGFloat(i)*rowH
            let band = round(rowH*0.26)
            if !m.crossedRow && abs(dx) >= 4 && (abs(dx) >= 18 || abs(dx) > abs(dy)) {
                zone = .adjust(dx > 0 ? .indent : .outdent,ready:abs(dx) >= 18 || m.outdentAtEdge(p))
            } else if !m.crossedRow && abs(dy) < 4 { zone = .none }
            else if i >= rows.count { zone = .gap(rows.count) }
            else if fraction < band { zone = .gap(i) }
            else if rowH-fraction <= band { zone = .gap(i+1) }
            else { zone = .over(i) }
        }
        if oldPoint != p { needsDisplay = true }
        if m.zone != zone {
            m.zone = zone; m.since = time; m.target = nil; m.highlight = nil
            m.progress = 1; m.gap = 0
            m.hint = "松开取消"
            needsDisplay = true
            let outline = schedule.outline
            switch zone {
            case .none: break
            case .adjust(let direction,let ready):
                guard ready else {
                    m.hint = (direction == .indent ? "继续右拖降一级":"继续左拖升一级")+" · 松开取消"
                    return
                }
                guard let slot = outline.destination(direction,for:m.block,skipping:hiddenCompleted) else {
                    let first = plan.tasks[m.block.roots[0]]
                    if m.block.roots.contains(where:{ plan.tasks[$0].parentId != first.parentId || plan.tasks[$0].phase != first.phase }) {
                        m.hint = "请选择同一阶段、同一父任务下的任务"
                    } else {
                        m.hint = direction == .indent ? "上方没有同级任务，无法降级":"已在顶层，无法升级"
                    }
                    return
                }
                m.target = slot; m.progress = 0
                let id = direction == .indent ? slot.parentId! : plan.tasks[m.block.roots[0]].parentId!
                let parent = outline.index[id]!, title = plan.tasks[parent].title
                m.highlight = indices[id]
                if direction == .indent {
                    m.hint = "降一级 · 移入「\(title)」"+(outline.hasChildren(parent) ? "" : " · 该任务转为阶段")
                } else {
                    let last = m.block.indices.contains(integersIn:parent+1..<outline.end[parent])
                    m.hint = "升一级 · 移出「\(title)」"+(last ? " · 原阶段恢复为普通任务" : "")
                }
            case .over(let i):
                switch rows[i] {
                case .group(let group):
                    let phase = plan.tasks[group.range.lowerBound].phases.prefix(group.key.depth+1).joined(separator:" / ")
                    m.target = TaskSlot(index:group.range.lowerBound,parentId:nil,phase:phase)
                    m.highlight = i
                    m.hint = "移入阶段「\(phase)」的顶层"
                case .task(let idx):
                    guard !m.block.indices.contains(idx) else {
                        m.hint = "不能移入自身或后代，松开取消"; return
                    }
                    m.highlight = i; m.progress = 0
                    m.hint = "停留后移入「\(plan.tasks[idx].title)」，现在松开取消"
                }
            case .gap(let i):
                let slot:TaskSlot
                var label = "移至末尾"
                if rows.indices.contains(i) {
                    switch rows[i] {
                    case .task(let idx):
                        slot = outline.beside(idx)
                        label = "插到「\(plan.tasks[idx].title)」之前"
                    case .group(let group):
                        let n = group.range.lowerBound
                        slot = TaskSlot(index:n,parentId:nil,phase:n > 0 ? plan.tasks[n-1].phase : "")
                        label = "插到阶段「\(group.name)」之前"
                    }
                } else { slot = TaskSlot(index:plan.tasks.count,parentId:nil,phase:plan.tasks.last?.phase ?? "") }
                if let id = slot.parentId,m.block.indices.contains(outline.index[id]!) {
                    m.hint = "不能移入自身或后代，松开取消"; return
                }
                let owner = slot.parentId.map { "隶属「\(plan.tasks[outline.index[$0]!].title)」" } ?? "顶层"
                m.hint = label+"    ·    "+owner+(slot.phase.isEmpty ? "" : "    ·    "+slot.phase)
                m.target = slot
            }
        }
        if case .adjust = zone,m.progress < 1 {
            m.progress = m.reduced ? 1:min(1,(time-m.since)/0.22)
            needsDisplay = true
        } else if case .over(let i) = zone,m.progress < 1,case .task(let idx) = rows[i] {
            m.progress = min(1,(time-m.since)/0.32)
            if m.progress == 1 {
                m.target = schedule.outline.inside(idx)
                let task = plan.tasks[idx]
                m.hint = "作为「\(task.title)」的子任务，自动汇总工期" + (task.phase.isEmpty ? "" : "    ·    "+task.phase)
            }
            needsDisplay = true
        } else if case .gap = zone,m.gap < 5,m.target != nil {
            let progress = m.reduced ? 1 : min(1,(time-m.since)/0.12)
            m.gap = 5*(1-pow(1-progress,3))
            needsDisplay = true
        }
    }
    func stopReorder(restoreScroll:Bool = false) {
        repeatStep?.invalidate(); repeatStep = nil
        if case .header(let motion) = drag {
            motion.timer?.invalidate()
            if restoreScroll { scrollX = motion.originalScroll; clamp() }
        }
        if let motion = reorder {
            motion.timer?.invalidate()
            reorder = nil
            if restoreScroll { scrollY = motion.originalScroll; clamp() }
        }
        drag = nil; NSCursor.arrow.set(); needsDisplay = true
    }

    func commitMove(_ block:TaskBlock,to slot:TaskSlot,hint:String,dropScroll:CGFloat? = nil) {
        let moved = block.roots.map { plan.tasks[$0].id }
        let selectedBefore = selection
        var copy = plan
        do {
            try copy.move(block,to:slot)
            guard copy != plan else { return }
            let summary = "移动 "+block.moveCount+" · "+hint
            try app.apply(copy,summary:summary)
            if let dropScroll { scrollY = dropScroll; clamp() }
            revealTask(moved[0])
            select(moved[0],.title)
            selection = selectedBefore.filter { indices[$0] != nil }
            app.rememberSession()
            if !app.dirty { flash(summary) }
        } catch { app.problem(error) }
    }
    func adjust(_ direction:TaskDirection) {
        guard browsing else { flash("请先回到完整计划，再调整任务"); return }
        let block = schedule.outline.block(selection,bridging:hiddenCompleted)
        guard let slot = schedule.outline.destination(direction,for:block,skipping:hiddenCompleted) else {
            flash("请在相同父任务和阶段下选择可以调整的任务")
            return
        }
        let hint:String
        switch direction {
        case .indent: hint = "移入「\(plan.tasks[schedule.outline.index[slot.parentId!]!].title)」"
        case .outdent: hint = "升一级"
        case .up: hint = "上移"
        case .down: hint = "下移"
        }
        commitMove(block,to:slot,hint:hint)
    }

    func drawReorder(_ m:RowMotion,_ visible:Range<Int>) {
        let right = bounds.width-12
        clipped(Rect(x:0,y:body,width:right,height:bodyH)) {
            let n = String(m.block.indices.count)
            let countWidth = max(26,CGFloat(12+n.count*8))
            if case .adjust(let direction,let ready) = m.zone {
                let valid = m.target != nil
                let tint = valid ? Ink.blue : (ready ? Ink.warn:Ink.sub)
                let arrow = direction == .indent ? "arrow.right":"arrow.left"
                var bottom = m.point.y+rowH/2
                for i in visible {
                    guard case let .task(idx) = rows[i],m.block.indices.contains(idx) else { continue }
                    let r = cell(.title,i)
                    bottom = max(bottom,r.maxY)
                    box(Rect(x:3,y:r.midY-8,width:15,height:16),Ink.focus,4)
                    icon(arrow,10.5,r.midY,11,tint)
                    if valid {
                        // The tick stays at the new text inset while the title settles above it.
                        let x = r.minX+titleInset(idx,levelShift:direction == .indent ? 1:-1)
                        if x >= width(.id) && x < tableWidth-8 {
                            box(Rect(x:x,y:r.maxY-3,width:min(24,tableWidth-6-x),height:2),tint,1)
                        }
                    }
                }
                if let row = m.highlight {
                    let r = cell(.title,row).intersection(Rect(x:width(.id),y:body,width:tableWidth-width(.id),height:bodyH))
                    if !r.isEmpty {
                        box(r,Ink.blue.withAlphaComponent(0.10))
                        let outline = NSBezierPath(roundedRect:r.insetBy(dx:1,dy:1),xRadius:4,yRadius:4)
                        Ink.blue.setStroke(); outline.lineWidth = 1.5; outline.stroke()
                    }
                }
                let textWidth = (m.hint as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:12,weight:.medium)]).width
                let w = min(right-12,countWidth+40+ceil(textWidth))
                let x = min(max(6,m.point.x+14),right-w-6)
                let below = min(bottom,m.point.y+rowH*2.5)+5
                let top = below+38 <= body+bodyH ? below:max(body+4,m.point.y-rowH/2-40)
                let r = Rect(x:x,y:round(top),width:w,height:34)
                box(r.offsetBy(dx:0,dy:2).insetBy(dx:-1,dy:-1),NSColor.black.withAlphaComponent(0.12),10)
                box(r,tint.withAlphaComponent(0.65),9)
                box(r.insetBy(dx:1,dy:1),Ink.paper,8)
                let badge = Rect(x:x+4,y:r.minY+4,width:countWidth,height:26)
                box(badge,valid ? Ink.primary : (ready ? Ink.sand:Ink.stage),13)
                label(n,badge,13,valid ? .white:tint,.semibold,.center,digits:true)
                icon(arrow,badge.maxX+13,r.midY,13,tint)
                label(m.hint,Rect(x:badge.maxX+25,y:r.minY,width:w-countWidth-36,height:r.height),12,tint,.medium)
                return
            }
            for i in visible {
                if case let .task(idx) = rows[i],m.block.indices.contains(idx) {
                    box(Rect(x:0,y:y(i),width:right,height:rowH-1),Ink.paper.withAlphaComponent(0.74))
                }
            }
            if let row = m.highlight {
                let r = Rect(x:0,y:y(row),width:right,height:rowH)
                box(r,Ink.blue.withAlphaComponent(m.target == nil ? 0.07 : 0.14))
                if m.target != nil {
                    let outline = NSBezierPath(roundedRect:r.insetBy(dx:1,dy:1),xRadius:4,yRadius:4)
                    Ink.blue.setStroke(); outline.lineWidth = 1.5; outline.stroke()
                } else {
                    let start = min(tableWidth-30,max(width(.id),colX(.title)))
                    box(Rect(x:start,y:r.maxY-2,width:min(tableWidth-start,width(.title))*m.progress,height:2),Ink.blue)
                }
            }
            if case .gap(let row) = m.zone,let slot = m.target {
                let center = max(body+2,body+CGFloat(row)*rowH-scrollY)
                let level = slot.parentId.map { schedule.outline.depth[schedule.outline.index[$0]!]+1 } ?? 0
                let stage = max(0,slot.phase.split(separator:"/").count-1)
                let x = max(width(.id),min(tableWidth-8,colX(.title) + min(width(.title)-61,18+CGFloat(level)*16+CGFloat(stage)*14)))
                box(Rect(x:0,y:center-m.gap,width:right,height:2*m.gap),Ink.focus)
                line(x,center,right,center,Ink.blue,2)
                box(Rect(x:x-3.5,y:center-3.5,width:7,height:7),Ink.blue,3.5)
            }
            let x = min(max(3,m.point.x+13),right-countWidth-3)
            let yy = m.point.y < body+35 ? m.point.y+10 : m.point.y-33
            let r = Rect(x:x,y:yy,width:countWidth,height:26)
            box(r.offsetBy(dx:0,dy:2).insetBy(dx:-2,dy:-2),NSColor.black.withAlphaComponent(0.09),15)
            box(r.insetBy(dx:-1.5,dy:-1.5),Ink.paper,15)
            box(r,Ink.primary,13)
            label(n,r,13,.white,.semibold,.center,digits:true)
        }
    }
}
