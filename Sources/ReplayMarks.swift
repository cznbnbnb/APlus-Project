import Cocoa

// Keep the same key in the player, the schedule footer and the card footer.
// Removed tasks have no hit target in the grid. Only this read-only list
// knows their former positions.
final class ReplayLegend {
    var marks = ReplayMarks() {
        didSet { popover?.close() }
    }
    var hidden = false
    private var popover:NSPopover?
    private(set) var toggle = Rect.zero, deletions = Rect.zero

    func draw(in frame:Rect) {
        let y = frame.midY
        toggle = Rect(x:frame.maxX-91,y:y-11,width:90,height:22)
        deletions = .zero
        box(toggle,Ink.focus,6)
        icon(hidden ? "eye":"eye.slash",toggle.minX+14,y,12,Ink.blue)
        label(hidden ? "显示标记":"隐藏标记",Rect(x:toggle.minX+26,y:y-10,width:60,height:20),11.5,Ink.blue,.medium)
        if hidden {
            if frame.width>240 { label("已隐藏变化标记",Rect(x:frame.minX,y:y-10,width:toggle.minX-frame.minX-4,height:20),11.5,Ink.sub) }
            return
        }
        var x = frame.minX
        let right = toggle.minX-10
        let space = right-(marks.removed.isEmpty ? 0:120)
        let badges = ReplayAction.displayOrder.filter { $0 != .remove && marks.counts[$0] != nil }
        let cell = min(85,(space-x)/CGFloat(max(1,badges.count)))
        if cell<60 && !badges.isEmpty {
            label("变动 \(marks.rows.count) 项",Rect(x:x,y:y-10,width:space-x,height:20),11.5,Ink.sub,.medium)
            x += min(98,max(0,space-x))
        } else {
            for action in badges {
                let count = marks.counts[action]!
                let title = action.rawValue+" \(count)"
                box(Rect(x:x+1,y:y-4,width:8,height:8),action.ink,2)
                label(title,Rect(x:x+14,y:y-10,width:cell-15,height:20),11.5,Ink.text,.medium,.left,digits:true)
                x += cell
            }
        }
        guard let first = marks.removed.first else { return }
        let w = min(480,right-x)
        guard w>62 else { return }
        deletions = Rect(x:x,y:y-11,width:w,height:22)
        box(deletions,Ink.replayDeletion,6)
        box(Rect(x:x+8,y:y-1,width:10,height:2),Ink.amberText,1)
        let title = "删除 \(marks.removed.count)" + (w>140 ? "　"+first.title:"")
        label(title,Rect(x:x+24,y:y-10,width:w-45,height:20),11.5,Ink.amberText,.medium)
        icon("chevron.down",deletions.maxX-12,y,10,Ink.amberText)
    }

    func removalList() -> NSView {
        let h = CGFloat(min(10,marks.removed.count))*38+56
        let body = NSView(frame:Rect(x:0,y:0,width:396,height:h))
        let title = NSTextField(labelWithString:"已删除 \(marks.removed.count) 项　·　删除前的位置")
        title.font = .systemFont(ofSize:13,weight:.semibold)
        title.textColor = Ink.amberText
        title.frame = Rect(x:16,y:h-35,width:362,height:24)
        body.addSubview(title)
        let scroll = NSScrollView(frame:Rect(x:14,y:10,width:370,height:h-50))
        scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        let text = NSTextView(frame:Rect(origin:.zero,size:scroll.contentSize))
        text.isEditable = false; text.isSelectable = true; text.drawsBackground = false
        text.textContainer?.widthTracksTextView = true
        text.font = .systemFont(ofSize:13); text.textColor = Ink.text
        text.string = marks.removed.map { "原第 \($0.row) 行　#\($0.id)　\($0.name)" }.joined(separator:"\n\n")
        scroll.documentView = text
        body.addSubview(scroll)
        return body
    }

    func showRemoved(in view:NSView) {
        guard !marks.removed.isEmpty,!deletions.isEmpty else { return }
        let panel = NSPopover()
        panel.behavior = .transient
        let controller = NSViewController()
        controller.view = removalList(); panel.contentViewController = controller
        popover = panel
        panel.show(relativeTo:deletions,of:view,preferredEdge:.minY)
    }
}

extension Board {
    // A combined view has several drawing surfaces but just one set of marks.
    var displayedMarks:[Int:ReplayAction] {
        let legend = pairParent?.host.board.replayLegend ?? replayLegend
        return legend.hidden || review != nil || app.trial != nil || presentation != nil ? [:]:legend.marks.rows
    }

    func toggleReplayMarks() {
        setReplayMarks(replayLegend.marks,hidden:!replayLegend.hidden)
    }

    func setReplayMarks(_ marks:ReplayMarks,hidden:Bool = false) {
        replayLegend.marks = marks
        replayLegend.hidden = hidden
        needsDisplay = true
        guard let kanban else { return }
        kanban.needsDisplay = true
        for pane in kanban.pair?.members ?? [] { pane.grid?.needsDisplay = true }
        for cards in kanban.pair?.members.compactMap(\.cards) ?? [kanban] {
            cards.canvas?.needsDisplay = true
            for list in cards.lists { list.needsDisplay = true }
        }
    }

    func drawReplayLegend(in frame:Rect) {
        replayLegend.draw(in:frame)
        hit("change/marks",replayLegend.toggle,"显示或隐藏变化标记，不改动计划")
        if !replayLegend.deletions.isEmpty {
            hit("change/removed",replayLegend.deletions,"查看已删除任务的原行号、编号和名称")
        }
    }

    func drawReplayRows(_ visible:Range<Int>,marks:[Int:ReplayAction]) {
        guard !marks.isEmpty else { return }
        clipped(Rect(x:0,y:body,width:bounds.width-12,height:bodyH)) {
            for row in visible {
                guard case .task(let i) = rows[row],let action = marks[plan.tasks[i].id] else { continue }
                let r = Rect(x:0,y:y(row),width:bounds.width-12,height:rowH)
                box(r,action.ink.withAlphaComponent(0.13))
                box(Rect(x:0,y:r.minY+1,width:4,height:r.height-2),action.ink,1.5)
            }
        }
    }
}
