import Cocoa

// The board has two independent horizontal viewports and one shared vertical axis.
// Always leave a visible thumb when a viewport overflows, including in overlay mode.
final class PlanScroller:NSControl {
    let vertical:Bool
    var onScroll:((CGFloat)->Void)?
    private var grabbed:CGFloat?
    private var extent:CGFloat = 0
    private var viewport:CGFloat = 0
    private var offset:CGFloat = 0
    private var length:CGFloat { vertical ? bounds.height : bounds.width }
    private var size:CGFloat { min(length,max(28,round(length*viewport/(viewport+extent)))) }
    private var origin:CGFloat { extent > 0 ? round(offset/extent*(length-size)) : 0 }
    var thumb:Rect {
        let frame = vertical ? Rect(x:0,y:origin,width:bounds.width,height:size)
                             : Rect(x:origin,y:0,width:size,height:bounds.height)
        return frame.insetBy(dx:2,dy:2)
    }
    override var isFlipped:Bool { true }
    init(_ label:String,vertical:Bool = false) {
        self.vertical = vertical
        super.init(frame:.zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.scrollBar)
        setAccessibilityLabel(label)
        setAccessibilityOrientation(vertical ? .vertical : .horizontal)
    }
    required init?(coder:NSCoder) { fatalError() }
    func update(_ value:CGFloat,_ visible:CGFloat,_ overflow:CGFloat) {
        if value == offset && visible == viewport && overflow == extent && isHidden == (overflow < 1) { return }
        offset = value; viewport = visible; extent = overflow
        isHidden = extent < 1
        isEnabled = !isHidden
        setAccessibilityValue(NSNumber(value:Double(offset)))
        setAccessibilityMinValue(0)
        setAccessibilityMaxValue(NSNumber(value:Double(extent)))
        needsDisplay = true
    }
    override func draw(_ dirtyRect:Rect) {
        box(bounds,Ink.stage)
        box(thumb,grabbed == nil ? Ink.line : Ink.blue,4)
    }
    private func move(_ value:CGFloat) {
        if let onScroll { onScroll(min(extent,max(0,value))); return }
        guard let board = superview as? Board,board.finishEdit() else { return }
        if board.replay != nil { board.takeControl() }
        if vertical { board.scrollY = value }
        else if self === board.horizontal { board.scrollX = value }
        else { board.chartScroll = value+board.minChart }
        board.hidePredecessors()
        board.clamp()
    }
    override func mouseDown(with event:NSEvent) {
        (superview as? Board)?.hidePredecessors()
        let p = convert(event.locationInWindow,from:nil)
        let v = vertical ? p.y : p.x
        if v >= origin && v <= origin+size {
            grabbed = v-origin
            needsDisplay = true
        } else { move(offset + (v < origin ? -viewport : viewport)) }
    }
    override func mouseDragged(with event:NSEvent) {
        guard let grabbed, length > size else { return }
        let p = convert(event.locationInWindow,from:nil)
        move(((vertical ? p.y : p.x)-grabbed)*extent/(length-size))
    }
    override func mouseUp(with event:NSEvent) { grabbed = nil; needsDisplay = true }
    override func accessibilityPerformIncrement() -> Bool { move(offset+viewport); return true }
    override func accessibilityPerformDecrement() -> Bool { move(offset-viewport); return true }
}
