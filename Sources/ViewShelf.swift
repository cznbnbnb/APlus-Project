import Cocoa

// Toolbar positions belong to this Mac, not to the project or its undo stack.
// A saved pair keeps the same ID when renamed, resized or edited.
struct ViewShortcut {
    let key:String
    let command:String
    let name:String
    let symbol:String
    var pair:ViewPair?
    init(_ key:String,_ command:String,_ name:String,_ symbol:String) {
        self.key = key; self.command = command; self.name = name; self.symbol = symbol
    }
    init(_ choice:ViewPair) {
        self.init(choice.shortcut,choice.shortcut,choice.title,"square.grid.2x2")
        pair = choice
    }
    var hint:String {
        if let pair { return pair.name.isEmpty ? pair.description:pair.name+" · "+pair.description }
        switch key {
        case "chart": return Board.waterfallHint
        case "timeline": return "甘特图 · 只看时间轴"
        case "combine": return Board.pairHint
        case "calendar": return "交期日历"
        default: return name
        }
    }
}

extension Planner {
    private var viewsStamp:Date? {
        (try? FileManager.default.attributesOfItem(atPath:LocalViews.file.path)[.modificationDate]) as? Date
    }
    var viewSettings:LocalViews {
        if let cachedViews { return cachedViews }
        viewsModified = viewsStamp
        do { cachedViews = try LocalViews.load() }
        catch {
            cachedViews = LocalViews()
            board?.flash("无法读取本机视图 · "+error.localizedDescription)
        }
        return cachedViews!
    }
    private func displayViews(_ next:LocalViews,refreshPair:Bool) {
        let old = cachedViews
        cachedViews = next
        viewsModified = viewsStamp
        board.shelf.invalidate()
        if let back = board.backToPair {
            board.backToPair = next.pairs.first { $0.id == back.id }
        }
        if refreshPair,let pair = board.kanban?.pair?.choice,old?.pairs.contains(where:{$0.id==pair.id}) == true {
            if let updated = next.pairs.first(where:{$0.id==pair.id}) {
                if updated != pair { board.openPair(updated,restoring:true) }
            } else {
                board.switchView(board.pairedOrigin)
                board.backToPair = nil
            }
        }
    }
    func reloadViewsIfChanged() {
        guard cachedViews != nil,viewsModified != viewsStamp,showingHome || (canRefresh && board.replay==nil && board.comboPicker?.isShown != true) else { return }
        do { displayViews(try LocalViews.load(),refreshPair:true) }
        catch {
            viewsModified = viewsStamp
            board.flash("无法读取本机视图 · "+error.localizedDescription)
        }
    }
    func saveViews(_ next:LocalViews) -> Bool {
        do {
            // Don't overwrite a CLI edit made since this menu was opened.
            if try LocalViews.load() != viewSettings {
                reloadViewsIfChanged()
                board.flash("顶栏刚刚有变化，请按新位置重试。")
                return false
            }
            try next.save()
        } catch { problem(error); return false }
        displayViews(next,refreshPair:false)
        for page in projectWindows where page !== self && (page.showingHome || page.canRefresh && page.board.replay==nil) {
            page.displayViews(next,refreshPair:true)
        }
        return true
    }
}

extension Board {
    var activeShortcut:String { kanban?.pair?.choice.shortcut ?? currentView }
}

final class ViewShelf {
    unowned let board:Board
    static let more = ViewShortcut("combine","combine","更多视图","square.grid.2x2")
    static let defaults = LocalViews.defaults
    init(_ board:Board) { self.board = board }
    private var cached:[ViewShortcut]?
    var pinned:[ViewShortcut] {
        if let cached { return cached }
        let state = board.app.viewSettings
        let available = Dictionary(uniqueKeysWithValues:(Board.workModes+state.pairs.map(ViewShortcut.init)).map { ($0.key,$0) })
        let entries = state.pinned.compactMap { available[$0] }
        cached = entries
        return entries
    }
    typealias Slot = (item:ViewShortcut,rect:Rect,title:String,symbol:String)
    var slots:[Slot] { slots(for:pinned) }
    func slots(for pinned:[ViewShortcut]) -> [Slot] {
        let w = board.bounds.width, gap:CGFloat = w < 590 ? 1:3
        let iconOnly = w < 1000
        let width:CGFloat = w<440 ? 24:w<590 ? 26:iconOnly ? 30:w<1490 ? 50:76
        let moreWidth:CGFloat = w<440 ? 24:w<590 ? 26:w<720 ? 30:86
        var x = w-(w<590 ? 8:16)-moreWidth
        let more = Rect(x:x,y:65,width:moreWidth,height:31)
        // Preserve room for editing, filters and AI. Overflow is temporary.
        let available = x-board.editingStrip { _,_,_,_ in }-8
        let keep = min(available,max(CGFloat(Board.workModes.count)*(width+gap),available-(w<890 ? 44:180)))
        var entries = [Slot]()
        var used:CGFloat = 0
        for item in pinned {
            let custom = item.pair != nil
            let size:CGFloat = custom ? (w<590 ? width:w<1000 ? 54:w<1490 ? 94:126):width
            if used+size+gap > keep { break }
            let text:String, icon:String
            if custom && w>=590 {
                let limit = Int((size-10)/13)
                text = item.name.count>limit ? String(item.name.prefix(max(1,limit-1)))+"…":item.name
                icon = ""
            } else {
                text = iconOnly ? "":item.name
                icon = iconOnly || w>=1490 ? item.symbol:""
            }
            entries.append((item,Rect(x:used,y:65,width:size,height:31),text,icon))
            used += size+gap
        }
        x -= used
        for i in entries.indices { entries[i].rect.origin.x += x }
        entries.append((Self.more,more,w<720 ? "":"更多视图",w<720 ? Self.more.symbol:""))
        return entries
    }
    var moreSelected:Bool {
        drawer != nil || !slots.contains { $0.item.key == board.activeShortcut }
    }
    func invalidate() {
        cached = nil
        board.needsDisplay = true
        board.kanban?.needsLayout = true
        if let drawer { drawer.populate() }
    }
    func save(_ keys:[String]) -> Bool {
        var next = board.app.viewSettings
        next.pinned = keys
        return board.app.saveViews(next)
    }
    func reset() {
        guard save(Self.defaults) else { return }
        board.flash("已恢复默认顶栏，保存的组合仍在「更多视图」里。")
    }
    func place(_ item:ViewShortcut,before index:Int?) {
        var keys = pinned.map(\.key)
        let old = keys.firstIndex(of:item.key)
        let count = slots.count-1
        if let old { keys.remove(at:old) }
        if let index {
            var target = index
            if let old,old<index { target -= 1 }
            keys.insert(item.key,at:max(0,min(target,keys.count)))
        }
        if keys==pinned.map(\.key) { return }
        guard save(keys) else { return }
        if index == nil {
            board.flash("「"+item.name+"」已收进「更多视图」，可随时拖回。")
        } else if count<slots.count || old == nil {
            board.flash("已将「"+item.name+"」放到顶栏。")
        }
    }
    func toggle(_ item:ViewShortcut) {
        if pinned.contains(where:{$0.key==item.key}) { place(item,before:nil) }
        else { place(item,before:0) }
    }
    func open(_ item:ViewShortcut) {
        if item.key=="combine" {
            if drawer != nil { close() } else { board.choosePair() }
            return
        }
        close()
        if let choice = item.pair { board.openPair(choice) }
        else { board.app.command(item.command) }
    }

    private(set) var drawer:ViewDrawer?
    private var monitor:Any?
    private var resign:NSObjectProtocol?
    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let resign { NotificationCenter.default.removeObserver(resign) }
    }
    func show() {
        guard drawer == nil else { return }
        let panel = ViewDrawer(self)
        drawer = panel
        board.addSubview(panel)
        panel.populate()
        board.window?.makeFirstResponder(panel)
        board.kanban?.needsLayout = true; board.needsDisplay = true
        monitor = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.keyDown]) { [weak self] event in
            guard let self,let panel = self.drawer else { return event }
            if event.window !== self.board.window { self.close() }
            else if event.type == .keyDown {
                if event.keyCode==53 { self.close(); return nil }
                if event.modifierFlags.contains(.command) { self.close() }
            } else {
                let p = self.board.convert(event.locationInWindow,from:nil)
                if !panel.frame.contains(p) && !self.slots.contains(where:{$0.rect.contains(p)}) { self.close() }
            }
            return event
        }
        resign = NotificationCenter.default.addObserver(forName:NSWindow.didResignKeyNotification,object:board.window,queue:nil) { [weak self] _ in self?.close() }
    }
    func close() {
        cancelDrag()
        guard let panel = drawer else { return }
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        if let resign { NotificationCenter.default.removeObserver(resign); self.resign = nil }
        if let view = board.window?.firstResponder as? NSView,view.isDescendant(of:panel) {
            board.window?.makeFirstResponder(board)
        }
        panel.removeFromSuperview()
        drawer = nil
        board.needsDisplay = true; board.kanban?.needsLayout = true
    }

    func menu(_ item:ViewShortcut) -> NSMenu {
        let menu = NSMenu()
        func add(_ label:String,_ action:@escaping ()->Void) { menu.addItem(Choice(label,action:action)) }
        if item.key != "combine" {
            add("打开「"+item.name+"」") { [weak self] in self?.open(item) }
            if let i = pinned.firstIndex(where:{$0.key==item.key}) {
                add("从顶栏收起") { [weak self] in self?.place(item,before:nil) }
                if i>0 { add("向左移") { [weak self] in self?.place(item,before:i-1) } }
                if i+1 < pinned.count { add("向右移") { [weak self] in self?.place(item,before:i+2) } }
                if i>0 { add("移到最前") { [weak self] in self?.place(item,before:0) } }
            } else {
                add("在顶栏显示") { [weak self] in self?.place(item,before:0) }
            }
        }
        if let choice = item.pair {
            menu.addItem(.separator())
            add("编辑组合…") { [weak self] in self?.close(); self?.board.editPair(choice) }
            if let pair = board.kanban?.pair,pair.choice.id==choice.id {
                add("交换两边") { [weak self,weak pair] in self?.close(); pair?.swapSides() }
                add(choice.stacked ? "改为左右排列":"改为上下排列") { [weak self,weak pair] in self?.close(); pair?.rotate() }
                add("恢复等分") { [weak self,weak pair] in self?.close(); pair?.resize(0.5) }
            }
            let remove = NSMenuItem(title:"移除组合",action:nil,keyEquivalent:"")
            remove.submenu = NSMenu()
            remove.submenu!.addItem(Choice("移除「"+choice.title+"」，保留全部任务") { [weak self] in
                guard let self, self.board.finishEdit(), self.board.keepPair(choice,remove:true) else { return }
                self.close()
                if self.board.kanban?.pair?.choice.id==choice.id { self.board.switchView(self.board.pairedOrigin) }
                if self.board.backToPair?.id==choice.id { self.board.backToPair = nil }
                self.board.flash("已移除组合，项目任务未变。")
            })
            menu.addItem(remove)
        }
        if item.key != "combine" { menu.addItem(.separator()) }
        add("新建组合…") { [weak self] in self?.close(); self?.board.editPair() }
        add("恢复默认顶栏") { [weak self] in self?.reset() }
        return menu
    }
    func context(_ item:ViewShortcut,at point:Point) {
        guard board.finishEdit() else { return }
        let menu = menu(item)
        #if APLUS_BACKGROUND_TESTS
        if board.window?.ignoresMouseEvents==true { board.kanban?.inspectMenu?(menu); return }
        #endif
        menu.popUp(positioning:nil,at:point,in:board)
    }

    private(set) var press:(item:ViewShortcut,point:Point,inside:Bool)?
    private var preview:ViewDropPreview?
    func begin(_ item:ViewShortcut,_ event:NSEvent,inside:Bool = false) {
        let p = board.convert(event.locationInWindow,from:nil)
        if event.modifierFlags.contains(.control) { context(item,at:p); return }
        cancelDrag()
        press = (item,p,inside)
    }
    func cancelDrag() {
        press = nil
        preview?.removeFromSuperview(); preview = nil
    }
    enum Target:Equatable { case slot(Int,CGFloat),folder }
    func target(_ p:Point,inside:Bool) -> Target? {
        let entries = slots, more = entries.last!.rect
        if inside && more.contains(p) { return .slot(0,entries[0].rect.minX-1.5) }
        if !inside && (more.insetBy(dx:-1,dy:-4).contains(p) || drawer?.frame.contains(p)==true) { return .folder }
        let left = entries[0].rect.minX
        guard p.y>=more.minY-8,p.y<=more.maxY+8,p.x>=left-38,p.x<more.minX else { return nil }
        var at = entries.dropLast().firstIndex(where:{$0.rect.midX>p.x}) ?? entries.count-1
        // A wide combination dropped at the end should stay on screen, even
        // when that requires moving the last narrower button into overflow.
        if inside,let item = press?.item,!entries.contains(where:{$0.item.key==item.key}) {
            var proposed = entries.dropLast().map(\.item)
            proposed.insert(item,at:at)
            while at>0 && slots(for:proposed).count-1<=at {
                proposed.swapAt(at,at-1)
                at -= 1
            }
        }
        return .slot(at,entries[at].rect.minX-1.5)
    }
    func move(_ p:Point) {
        guard let press,press.item.key != "combine",hypot(p.x-press.point.x,p.y-press.point.y)>=5 || preview != nil else { return }
        if preview == nil {
            let cue = ViewDropPreview(frame:board.bounds)
            cue.name = press.item.name
            board.addSubview(cue)
            preview = cue
        }
        preview?.point = p
        preview?.more = slots.last!.rect
        preview?.target = target(p,inside:press.inside)
        preview?.needsDisplay = true
    }
    func end(_ p:Point) {
        guard let press else { return }
        let dragged = preview != nil
        let destination = dragged ? target(p,inside:press.inside):nil
        cancelDrag()
        guard dragged else {
            if hypot(p.x-press.point.x,p.y-press.point.y)<5 { open(press.item) }
            return
        }
        guard let destination else { return }
        close()
        switch destination {
        case .folder: place(press.item,before:nil)
        case .slot(let at,_): place(press.item,before:at)
        }
    }
}
