import Cocoa
import QuartzCore

// Motion is read-only. The project is already committed when these outlines move.
// The real controls stay in place and always receive pointer and keyboard events.
private final class CardOutline:NSView {
    override func hitTest(_ point:NSPoint) -> NSView? { nil }
}

extension KanbanView {
    func visibleCardFrames() -> [Int:Rect] {
        layoutSubtreeIfNeeded()
        var frames = [Int:Rect]()
        func remember(_ id:Int,_ r:Rect,_ view:NSView) {
            let visible = r.intersection(view.visibleRect)
            if !visible.isEmpty && frames[id] == nil { frames[id] = convert(visible,from:view) }
        }
        if let pair {
            for pane in pair.members {
                if let cards = pane.cards {
                    for (id,rect) in cards.visibleCardFrames() where frames[id]==nil { remember(id,rect,cards) }
                }
            }
            return frames
        }
        for list in lists {
            let visible = list.visibleRect, step = KanbanCards.step
            let start = max(0,Int(visible.minY/step))
            for i in start..<max(start,min(list.tasks.count,Int(visible.maxY/step)+1)) {
                remember(list.tasks[i].id,list.rect(i),list)
            }
        }
        guard let canvas else { return frames }
        let visible = canvas.visibleRect
        switch mode {
        case "free":
            for id in canvas.tileIDs {
                if let r = canvas.locations[id],r.intersects(visible) { remember(canvas.itemID(id),r,canvas) }
            }
        case "calendar":
            for item in canvas.calendarItems where item.rect.intersects(visible) { remember(item.id,item.rect,canvas) }
        default:
            let start = max(0,Int((visible.minY-33)/canvas.rowH))
            let end = min(resultIDs.count,Int((visible.maxY-33)/canvas.rowH)+1)
            for i in start..<max(start,end) { remember(resultIDs[i],canvas.rowRect(i),canvas) }
        }
        return frames
    }

    func showChanges(_ changes:[ReplayItem],from prior:[Int:Rect],source:String) {
        let ids = Set(changes.compactMap(\.id))
        markChanges(ids)
        guard let first = changes.first else { return }
        let visible = ids.intersection(resultIDs).count
        let brief = changes.count==1 ? first.name+" · "+first.brief:"共 \(changes.count) 项变化，当前视图可见 \(visible) 项"
        board.flash(source+" · "+brief+(ids.count>visible ? " · 可在「AI」回看":""))
        guard app.isFrontTab,!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              window?.isVisible == true,!board.replayPaused else { return }
        let current = visibleCardFrames()
        // Limit simultaneous animations in dense lists. All changes still get a
        // static highlight and remain available in history.
        let targets = ids.intersection(current.keys).sorted().prefix(8)
        for id in targets {
            let end = current[id]!
            let start = prior[id] ?? end.insetBy(dx:4,dy:3)
            let ring = CardOutline(frame:start)
            ring.wantsLayer = true
            let ink = board.displayedMarks[id]?.ink ?? Ink.blue
            ring.layer?.borderColor = ink.cgColor
            ring.layer?.borderWidth = 2
            ring.layer?.cornerRadius = end.height>60 ? 10:5
            ring.layer?.backgroundColor = ink.withAlphaComponent(0.07).cgColor
            addSubview(ring)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.33
                context.timingFunction = CAMediaTimingFunction(name:.easeOut)
                ring.animator().frame = end
            } completionHandler: {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.35
                    ring.animator().alphaValue = 0
                } completionHandler: { ring.removeFromSuperview() }
            }
        }
    }
}
