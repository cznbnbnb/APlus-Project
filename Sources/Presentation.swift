import Cocoa

// A separate responder keeps annotations out of the document and undo stack.
final class Presentation:NSView {
    unowned let board:Board
    let origin:Workspace
    // Store ink relative to the column or timeline it was drawn on. Zooming moves the split.
    var strokes = [(column:Column?,points:[Point])]()
    override var isFlipped:Bool { true }
    override var acceptsFirstResponder:Bool { true }
    init(_ board:Board) {
        self.board = board; origin = board.workspace
        super.init(frame:board.bounds)
        autoresizingMask = [.width,.height]
        board.hidePredecessors(); board.hoverRow = -1; board.hoveredRoute = nil
        board.notification = ""; board.clearPreview()
    }
    required init?(coder:NSCoder) { fatalError() }
    func finish() {
        board.presentation = nil
        removeFromSuperview()
        board.restore(origin)
        board.window?.makeFirstResponder(board)
    }
    var exitRect:Rect { Rect(x:bounds.width-121,y:32,width:102,height:34) }
    var clearRect:Rect { exitRect.offsetBy(dx:-113,dy:0) }
    override func draw(_ dirtyRect:Rect) {
        box(Rect(x:0,y:0,width:bounds.width,height:board.top-1),Ink.head)
        label(board.plan.name,Rect(x:23,y:18,width:bounds.width-293,height:34),20,Ink.text,.semibold)
        let scale = Int((board.pageZoom*100).rounded())
        let hint = bounds.width < 660 ? "只读演示  ·  \(scale)%" : "只读演示  ·  \(scale)%  ·  拖动画线  ·  ⌘Z 撤一笔  ·  Esc 退出"
        label(hint,Rect(x:23,y:55,width:bounds.width-280,height:23),12,Ink.sub)
        box(clearRect,Ink.stage,7); box(exitRect,Ink.primary,7)
        label("清空圈画",clearRect,13,Ink.text,.medium,.center)
        label("结束演示",exitRect,13,.white,.medium,.center)
        clipped(Rect(x:0,y:board.body,width:bounds.width,height:board.bodyH)) {
            for (column,marks) in strokes {
                let x = column.map(board.colX) ?? board.axisX
                let points = marks.map { Point(x:$0.x+x,y:$0.y-board.scrollY) }
                stroke(points,Ink.paper.withAlphaComponent(0.82),5.5)
                stroke(points,NSColor(0xE94630,0.92),3.1)
            }
        }
    }
    override func mouseDown(with event:NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        if let key = board.controlAt(p)?.0,key.hasPrefix("key/") { board.runFooter(key); return }
        if exitRect.contains(p) { finish(); return }
        if clearRect.contains(p) { strokes = []; needsDisplay = true; return }
        if board.inBody(p) {
            let column:Column? = board.gantt && p.x>=board.split ? nil : board.colAt(p.x) ?? .id
            let x = column.map(board.colX) ?? board.axisX
            strokes.append((column,[Point(x:p.x-x,y:p.y+board.scrollY)]))
            needsDisplay = true
        }
    }
    override func mouseDragged(with event:NSEvent) {
        guard !strokes.isEmpty else { return }
        let p = convert(event.locationInWindow,from:nil)
        let x = strokes.last!.column.map(board.colX) ?? board.axisX
        strokes[strokes.count-1].points.append(Point(x:p.x-x,y:p.y+board.scrollY))
        needsDisplay = true
    }
    override func scrollWheel(with event:NSEvent) {
        if event.modifierFlags.contains(.command) { board.scrollWheel(with:event); return }
        let dy = event.scrollingDeltaY*(event.hasPreciseScrollingDeltas ? 1/board.pageZoom:board.rowH)
        board.scrollY -= dy; board.clamp(); needsDisplay = true
    }
    override func magnify(with event:NSEvent) {}
    override func rightMouseDown(with event:NSEvent) {}
    override func keyDown(with event:NSEvent) {
        switch event.keyCode {
        case 53: finish()
        case 51,117: strokes = []; needsDisplay = true
        case 125,126:
            board.scrollY += event.keyCode == 125 ? board.rowH:-board.rowH
            board.clamp(); needsDisplay = true
        default: break
        }
    }
}

extension Board {
    func present() {
        guard presentation == nil,finishEdit() else { return }
        let overlay = Presentation(self)
        presentation = overlay; addSubview(overlay); window?.makeFirstResponder(overlay)
        needsDisplay = true
    }
}
