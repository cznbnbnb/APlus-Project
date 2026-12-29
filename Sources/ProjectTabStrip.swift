import Cocoa

enum ProjectTabKind { case home,draft,plan }

// AppKit still owns every document window. Each visible strip mirrors its group's order.
final class ProjectTabStrip:NSView {
    override var isFlipped:Bool { true }
    private var buttons = [ProjectTabButton]()
    private let add = NSButton()
    private let more = NSButton()
    fileprivate var insertion:Int? { didSet { needsDisplay = true } }

    override init(frame:Rect) {
        super.init(frame:frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.tabGroup)
        for (button,symbol,help) in [(add,"plus","新建瀑布计划或敏捷看板  ⌘T"),(more,"chevron.down","查看全部标签页")] {
            button.isBordered = false
            button.image = NSImage(systemSymbolName:symbol,accessibilityDescription:help)
            button.symbolConfiguration = .init(pointSize:button === add ? 14:11,weight:.medium)
            button.contentTintColor = Ink.text
            button.toolTip = help
            button.target = self
            button.action = #selector(tool(_:))
            addSubview(button)
        }
    }
    required init?(coder:NSCoder) { fatalError() }

    @objc private func tool(_ button:NSButton) {
        guard button === more else { window?.newWindowForTab(nil); return }
        let menu = NSMenu()
        for page in window?.tabGroup?.windows ?? [] {
            let item = menu.addItem(withTitle:page.tab.title,action:#selector(NSWindow.makeKeyAndOrderFront(_:)),keyEquivalent:"")
            item.target = page
            item.toolTip = page.tab.toolTip
            item.state = page === window ? .on:.off
        }
        menu.popUp(positioning:nil,at:Point(x:more.frame.minX,y:bounds.height),in:self)
    }

    override func layout() {
        super.layout()
        guard let window,let group = window.tabGroup else { return }
        let pages = group.windows.compactMap { $0 as? ProjectWindow }
        guard let active = pages.firstIndex(where:{ $0 === window }) else { return }
        // Keep short names compact. Show adjacent tabs around the selected one when space runs out.
        let available = bounds.width-58
        let minimum:CGFloat = 122  // Four full Chinese characters, icon, close button and padding.
        more.isHidden = CGFloat(pages.count)*minimum <= available
        let room = max(minimum,available-(more.isHidden ? 0:30))
        let count = min(pages.count,Int(room/minimum))
        let first = min(pages.count-count,max(0,active-count/2))
        let shown = pages[first..<(first+count)]
        let widths = shown.map { page in
            let width = (page.tab.title as NSString).size(withAttributes:[.font:ProjectTabButton.fontForTitle]).width
            return min(216,max(116,ceil(width)+70))
        }
        // Cap long tabs first so a large file name cannot squeeze its short neighbours.
        var left = room, cap:CGFloat = 216
        for (i,width) in widths.sorted().enumerated() {
            cap = floor(left/CGFloat(count-i))
            if width >= cap { break }
            left -= width
        }
        while buttons.count>count { buttons.removeLast().removeFromSuperview() }
        while buttons.count<count {
            let button = ProjectTabButton()
            buttons.append(button)
            addSubview(button)
        }
        var x:CGFloat = 10
        for (i,page) in shown.enumerated() {
            let button = buttons[i]
            button.frame = Rect(x:x,y:4,width:min(cap,widths[i]),height:bounds.height-4)
            button.page = page
            button.tag = first+i
            button.title = page.tab.title
            button.toolTip = page.tab.toolTip
            button.state = page === window ? .on:.off
            button.setAccessibilityValue(NSNumber(value:page === window))
            button.updateClose()
            x = button.frame.maxX
        }
        add.frame = Rect(x:x+9,y:round(bounds.height/2)-13,width:30,height:30)
        more.frame = add.frame.offsetBy(dx:30,dy:0)
        needsDisplay = true
    }

    override func draw(_ dirtyRect:Rect) {
        for (i,button) in buttons.enumerated() {
            let r = button.frame
            if button.state == .on {
                // Equal convex and concave corners join the active tab to the page with no seam.
                let path = CGMutablePath()
                let radius:CGFloat = 10
                path.move(to:Point(x:r.minX-radius,y:r.maxY))
                path.addArc(tangent1End:Point(x:r.minX,y:r.maxY),tangent2End:Point(x:r.minX,y:r.minY),radius:radius)
                path.addArc(tangent1End:Point(x:r.minX,y:r.minY),tangent2End:Point(x:r.maxX,y:r.minY),radius:radius)
                path.addArc(tangent1End:Point(x:r.maxX,y:r.minY),tangent2End:Point(x:r.maxX,y:r.maxY),radius:radius)
                path.addArc(tangent1End:Point(x:r.maxX,y:r.maxY),tangent2End:Point(x:r.maxX+radius,y:r.maxY),radius:radius)
                path.closeSubpath()
                let context = NSGraphicsContext.current!.cgContext
                button.surface.setFill(); context.addPath(path); context.fillPath()
            } else if i+1 == buttons.count || buttons[i+1].state == .off {
                box(Rect(x:r.maxX,y:r.midY-7,width:1,height:14),Ink.split,0.5)
            }
        }
        if let insertion,let last = buttons.last {
            let x = buttons.first(where:{ $0.tag == insertion })?.frame.minX ?? last.frame.maxX
            box(Rect(x:x-1,y:7,width:2,height:bounds.height-10),Ink.blue,1)
        }
    }

    fileprivate func slot(at screen:Point) -> Int? {
        guard let window,let last = buttons.last else { return nil }
        let p = convert(window.convertPoint(fromScreen:screen),from:nil)
        guard bounds.insetBy(dx:-20,dy:-10).contains(p) else { return nil }
        return buttons.first { p.x<$0.frame.midX }?.tag ?? last.tag+1
    }

    func move(_ page:ProjectWindow,to group:NSWindowTabGroup,at index:Int) {
        let old = group.windows.firstIndex(of:page)
        if old == nil,page.tabKind == .home,let home = group.windows.first(where:{ ($0 as? ProjectWindow)?.tabKind == .home }) {
            home.makeKeyAndOrderFront(nil)
            page.performClose(nil)
            return
        }
        let destination = (old ?? index)<index ? index-1:index
        group.placeProjectTab(page,at:destination)
        page.makeKeyAndOrderFront(nil)
    }
}

private final class ProjectTabButton:NSButton {
    static let fontForTitle = NSFont.systemFont(ofSize:13,weight:.medium)
    weak var page:ProjectWindow?
    private let close = NSButton()
    private var over = false
    var surface:NSColor { page?.tabKind == .home ? Ink.rail:Ink.paper }
    override var isFlipped:Bool { true }
    override var mouseDownCanMoveWindow:Bool { false }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }

    override init(frame:Rect) {
        super.init(frame:frame)
        isBordered = false
        target = self
        action = #selector(selectPage)
        setAccessibilityRole(.radioButton)
        setAccessibilitySubrole(.tabButtonSubrole)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.inVisibleRect,.activeAlways],owner:self))
        close.image = NSImage(systemSymbolName:"xmark",accessibilityDescription:"关闭标签页")
        close.isBordered = false
        close.symbolConfiguration = .init(pointSize:10,weight:.semibold)
        close.contentTintColor = Ink.sub
        close.action = #selector(NSWindow.performClose(_:))
        close.toolTip = "关闭标签页  ⌘W"
        addSubview(close)
    }
    required init?(coder:NSCoder) { fatalError() }

    @objc private func selectPage() { page?.makeKeyAndOrderFront(nil) }
    func updateClose() {
        close.target = page
        close.frame = Rect(x:bounds.width-29,y:bounds.midY-11,width:22,height:22)
        close.isHidden = state == .off && !over
        needsDisplay = true
    }
    override func mouseEntered(with event:NSEvent) { over = true; updateClose() }
    override func mouseExited(with event:NSEvent) { over = false; updateClose() }
    override func otherMouseUp(with event:NSEvent) { if event.buttonNumber == 2 { page?.performClose(nil) } }

    override func draw(_ dirtyRect:Rect) {
        guard let page else { return }
        let current = state == .on
        let bg = current ? surface:(over ? Ink.rail:Ink.tabRail)
        if over && !current { box(bounds.insetBy(dx:3,dy:3),bg,8) }
        let cy = bounds.midY
        let badge = Rect(x:12,y:cy-8,width:16,height:16)
        switch page.tabKind {
        case .home: icon("house.fill",badge.midX,cy,13,Ink.sub)
        case .draft:
            box(badge,Ink.orange,4)
            icon("pencil",badge.midX,cy,11,.white)
        case .plan:
            box(badge,Ink.primary,4)
            for i in 0..<3 { box(Rect(x:15+CGFloat(i)*1.5,y:cy-4+CGFloat(i)*3,width:7,height:2),.white,1) }
        }
        if (page.delegate as? Planner)?.board?.replayNotice?.unread == true {
            box(Rect(x:20,y:cy-11,width:11,height:11),bg,5.5)
            box(Rect(x:22,y:cy-9,width:7,height:7),Ink.amber,3.5)
        }
        let text = title as NSString
        let attr:[NSAttributedString.Key:Any] = [.font:Self.fontForTitle,.foregroundColor:current ? Ink.text:Ink.sub]
        let size = text.size(withAttributes:attr)
        let area = Rect(x:35,y:0,width:bounds.width-(close.isHidden ? 47:65),height:bounds.height)
        clipped(area) { text.draw(at:Point(x:area.minX,y:round(cy-size.height/2)),withAttributes:attr) }
        if size.width>area.width {
            NSGradient(starting:bg.withAlphaComponent(0),ending:bg)?.draw(in:Rect(x:area.maxX-15,y:0,width:15,height:area.height),angle:0)
        }
    }

    override func menu(for event:NSEvent) -> NSMenu? {
        guard let page else { return nil }
        let menu = NSMenu()
        menu.addItem(withTitle:"新建标签页",action:#selector(NSWindow.newWindowForTab(_:)),keyEquivalent:"").target = page
        if (page.tabGroup?.windows.count ?? 0)>1 {
            menu.addItem(withTitle:"移到独立窗口",action:#selector(NSWindow.moveTabToNewWindow(_:)),keyEquivalent:"").target = page
        }
        menu.addItem(withTitle:"合并所有窗口",action:#selector(NSWindow.mergeAllWindows(_:)),keyEquivalent:"").target = page
        menu.addItem(.separator())
        menu.addItem(withTitle:"关闭标签页",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"").target = page
        return menu
    }

    override func mouseDown(with event:NSEvent) {
        guard let window,let page else { return }
        let start = event.locationInWindow
        var preview:NSPanel?
        var destination:ProjectTabStrip?
        defer { preview?.orderOut(nil); destination?.insertion = nil }

        while let next = window.nextEvent(matching:[.leftMouseDragged,.leftMouseUp,.keyDown]) {
            if next.type == .keyDown {
                if next.keyCode == 53 { return }
                continue
            }
            let q = next.locationInWindow
            let point = window.convertPoint(toScreen:q)
            if preview == nil {
                if next.type == .leftMouseUp { selectPage(); return }
                if hypot(q.x-start.x,q.y-start.y)<4 { continue }
                let panel = NSPanel(contentRect:bounds,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.hasShadow = true
                panel.ignoresMouseEvents = true
                #if APLUS_BACKGROUND_TESTS
                panel.prepareForBackgroundTest()
                #endif
                panel.level = .floating
                panel.contentView = NSImageView(image:renderedImage(bounds.size) {
                    box(self.bounds,self.surface,9)
                    self.draw(self.bounds)
                })
                preview = panel
            }

            let target = NSApp.orderedWindows.first { $0 is ProjectWindow && $0.frame.contains(point) } as? ProjectWindow
            if destination !== target?.strip { destination?.insertion = nil; destination = target?.strip }
            destination?.insertion = destination?.slot(at:point)
            if next.type == .leftMouseUp {
                if let destination,let index = destination.insertion,let group = destination.window?.tabGroup {
                    destination.move(page,to:group,at:index)
                } else {
                    selectPage()
                    if (page.tabGroup?.windows.count ?? 0)>1 { page.moveTabToNewWindow(nil) }
                    if !page.styleMask.contains(.fullScreen) {
                        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? window.screen
                        let origin = Point(x:point.x-150,y:point.y+20-page.frame.height)
                        let position = page.constrainFrameRect(Rect(origin:origin,size:page.frame.size),to:screen)
                        page.setFrameOrigin(position.origin)
                    }
                }
                return
            }
            preview?.setFrameOrigin(Point(x:point.x-bounds.width/2,y:point.y-bounds.height/2-10))
            preview?.orderFront(nil)
        }
    }
}
