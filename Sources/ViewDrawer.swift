import Cocoa

// Both the toolbar and the drawer track the original press until release.
// Crossing a pane or leaving the drawer never starts a task drag.
final class ViewShortcutButton:ActionButton {
    weak var shelf:ViewShelf?
    var item:ViewShortcut
    let inDrawer:Bool
    init(_ owner:ViewShelf,_ item:ViewShortcut,inDrawer:Bool = false) {
        self.shelf = owner; self.item = item; self.inDrawer = inDrawer
        super.init(item.name,item.symbol,.quiet,{})
        actionHandler = { [weak self] in
            guard let self else { return }
            self.shelf?.open(self.item)
        }
        alignmentLeft = inDrawer
        toolTip = item.hint + (item.key=="combine" ? "":inDrawer ? " · 拖到顶栏显示，右键管理":" · 拖动排序，右键收起")
        setAccessibilityLabel(item.name)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func mouseDown(with event:NSEvent) {
        guard isEnabled,let shelf,shelf.board.finishEdit() else { return }
        if !inDrawer { window?.makeFirstResponder(shelf.board) }
        shelf.begin(item,event,inside:inDrawer)
    }
    override func mouseDragged(with event:NSEvent) {
        guard let shelf else { return }
        shelf.move(shelf.board.convert(event.locationInWindow,from:nil))
    }
    override func mouseUp(with event:NSEvent) {
        guard let shelf else { return }
        shelf.end(shelf.board.convert(event.locationInWindow,from:nil))
    }
    override func rightMouseDown(with event:NSEvent) {
        guard let shelf else { return }
        shelf.context(item,at:shelf.board.convert(event.locationInWindow,from:nil))
    }
}

final class ViewDropPreview:NSView {
    override var isFlipped:Bool { true }
    override func hitTest(_ point:NSPoint)->NSView? { nil }
    var target:ViewShelf.Target?
    var more = Rect.zero
    var point = Point.zero
    var name = ""
    override func draw(_ dirtyRect:Rect) {
        let text:String
        switch target {
        case .slot(_,let x):
            box(Rect(x:x-1.5,y:more.minY-1,width:3,height:more.height+2),Ink.blue,1.5)
            text = name
        case .folder:
            box(more,Ink.blue,7)
            icon("tray.and.arrow.down",more.midX,more.midY,17,.white)
            text = "松开收进更多视图"
        case nil: text = "松开取消"
        }
        let width = min(176,CGFloat(text.count*13+30))
        let rect = Rect(x:max(5,min(bounds.width-width-5,point.x-width/2)),y:max(5,min(bounds.height-32,point.y+15)),width:width,height:27)
        box(rect,target == nil ? Ink.sub:Ink.blue,7)
        label(text,rect.insetBy(dx:6,dy:0),12,.white,.medium,.center)
    }
}

final class ViewDrawer:NSView {
    private final class Rows:NSView { override var isFlipped:Bool { true } }
    unowned let shelf:ViewShelf
    let list = NSScrollView()
    private let rows = Rows()
    private let add = ActionButton("新建组合","plus",.selected) {}
    private let restore = ActionButton("恢复默认顶栏","arrow.counterclockwise") {}
    private(set) var entries = [ViewShortcutButton]()
    private var cursor = -1
    private var visibleCount = -1
    override var isFlipped:Bool { true }
    override var acceptsFirstResponder:Bool { true }
    init(_ shelf:ViewShelf) {
        self.shelf = shelf
        super.init(frame:.zero)
        setAccessibilityLabel("更多视图")
        wantsLayer = true
        layer?.shadowOpacity = 0.16; layer?.shadowRadius = 13
        layer?.shadowOffset = NSSize(width:0,height:-3)
        list.drawsBackground = false; list.hasVerticalScroller = true
        list.scrollerStyle = .overlay; list.autohidesScrollers = true
        list.documentView = rows
        add.actionHandler = { [weak self] in self?.shelf.board.editPair() }
        restore.toolTip = "恢复七个默认入口，保留所有自建组合"
        restore.actionHandler = { [weak self] in self?.shelf.reset() }
        for view in [list,add,restore] { addSubview(view) }
    }
    required init?(coder:NSCoder) { fatalError() }
    func position() {
        if visibleCount != shelf.slots.count-1 { populate(); return }
        let area = shelf.board.bounds
        let h = min(max(96,area.height-113),min(510,rows.frame.height+99))
        frame = Rect(x:max(6,shelf.board.pairAnchor.maxX-318),y:101,width:318,height:h)
        add.frame = Rect(x:199,y:10,width:106,height:29)
        restore.frame = Rect(x:12,y:h-41,width:118,height:30)
        list.frame = Rect(x:7,y:47,width:304,height:max(1,h-95))
        needsDisplay = true
    }
    func populate() {
        let scroll = list.contentView.bounds.origin
        rows.subviews.forEach { $0.removeFromSuperview() }
        entries.removeAll()
        cursor = -1
        let pinned = shelf.pinned
        let all = Board.workModes+shelf.board.savedPairs.map(ViewShortcut.init)
        let keys = Set(pinned.map(\.key))
        let visible = shelf.slots.count-1
        visibleCount = visible
        var y:CGFloat = 0
        func group(_ title:String,_ items:[ViewShortcut],fixed:Bool) {
            guard !items.isEmpty else { return }
            let section = NSTextField(labelWithString:title)
            section.textColor = Ink.sub; section.font = .systemFont(ofSize:11.5,weight:.medium)
            section.frame = Rect(x:10,y:y+6,width:273,height:18)
            rows.addSubview(section); y += 27
            for item in items {
                let row = ViewShortcutButton(shelf,item,inDrawer:true)
                row.frame = Rect(x:2,y:y,width:224,height:33)
                if item.name.count>13 { row.title = String(item.name.prefix(12))+"…" }
                if item.key==shelf.board.activeShortcut {
                    row.style = .selected; row.symbol = "checkmark"
                    row.setAccessibilityLabel(item.name+"，当前视图")
                }
                entries.append(row); rows.addSubview(row)
                let action = ActionButton("","ellipsis") { [weak self,weak row] in
                    guard let self,let row else { return }
                    self.shelf.context(item,at:self.shelf.board.convert(Point(x:230,y:row.frame.maxY),from:self.rows))
                }
                action.toolTip = "管理「"+item.name+"」"
                action.frame = Rect(x:229,y:y+2,width:29,height:29)
                action.setAccessibilityLabel(action.toolTip)
                rows.addSubview(action)
                let pin = ActionButton("",fixed ? "pin.fill":"pin") { [weak self] in self?.shelf.toggle(item) }
                pin.toolTip = (fixed ? "从顶栏收起":"在顶栏显示")+"「"+item.name+"」"
                pin.setAccessibilityLabel(pin.toolTip)
                pin.frame = Rect(x:262,y:y+2,width:29,height:29)
                rows.addSubview(pin)
                y += 35
            }
        }
        group("未固定",all.filter { !keys.contains($0.key) },fixed:false)
        group("窗口较窄，拉宽后显示",Array(pinned.dropFirst(visible)),fixed:true)
        group("已在顶栏",Array(pinned.prefix(visible)),fixed:true)
        restore.isEnabled = pinned.map(\.key) != ViewShelf.defaults
        rows.frame = Rect(x:0,y:0,width:301,height:y)
        position()
        list.contentView.scroll(to:Point(x:0,y:min(scroll.y,max(0,y-list.bounds.height))))
        list.reflectScrolledClipView(list.contentView)
    }
    override func keyDown(with event:NSEvent) {
        switch event.keyCode {
        case 53: shelf.close()
        case 125,126:
            if cursor>=0 { entries[cursor].isHighlighted = false }
            if cursor<0 { cursor = event.keyCode==125 ? 0:entries.count-1 }
            else { cursor = (cursor + (event.keyCode==125 ? 1:-1) + entries.count)%entries.count }
            let row = entries[cursor]
            row.isHighlighted = true; rows.scrollToVisible(row.frame)
        case 36,76: if cursor>=0 { entries[cursor].pressed() }
        case 49: if cursor>=0 { shelf.toggle(entries[cursor].item) }
        default: super.keyDown(with:event)
        }
    }
    override func draw(_ dirtyRect:Rect) {
        box(bounds,Ink.split,12); box(bounds.insetBy(dx:1,dy:1),Ink.paper,11)
        label("更多视图",Rect(x:17,y:8,width:158,height:33),15,Ink.text,.semibold)
        for y in [CGFloat(45),bounds.height-47] {
            box(Rect(x:1,y:y,width:bounds.width-2,height:1),Ink.rule)
        }
        label("拖到顶栏显示，拖回可收起",Rect(x:132,y:bounds.height-42,width:170,height:32),11.5,Ink.sub,.regular,.right)
    }
}
