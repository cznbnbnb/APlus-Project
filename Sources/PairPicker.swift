import Cocoa

// Layouts are personal. Neither changing the split nor choosing a different
// combination changes a plan, its file version or its undo history.
struct ViewPair:Codable,Equatable {
    enum Part:String,Codable,CaseIterable {
        case list, board, table, free, timeline, calendar
        var name:String {
            switch self {
            case .list: return "清单"
            case .board: return "看板"
            case .table: return "表格"
            case .free: return "自由板"
            case .timeline: return "甘特图"
            case .calendar: return "日历"
            }
        }
    }
    var id = UUID()
    var first:Part
    var second:Part
    var stacked = false
    var ratio = 0.5
    var name = ""
    var title:String { name.isEmpty ? first.name+" + "+second.name:name }
    var description:String { first.name+" + "+second.name+(stacked ? " · 上下":" · 左右") }
    mutating func swap() {
        (first,second) = (second,first)
        ratio = 1-ratio
    }
}

extension Board {
    var savedPairs:[ViewPair] {
        guard let data = app.preferences.data(forKey:"workspace.pairs") else { return [] }
        do {
            return try JSONDecoder().decode([ViewPair].self,from:data)
        } catch {
            flash("本机组合视图无法读取。")
            return []
        }
    }
    @discardableResult
    func keepPair(_ choice:ViewPair,remove:Bool = false) -> Bool {
        var saved = savedPairs
        if let i = saved.firstIndex(where:{$0.id == choice.id}) {
            if remove { saved.remove(at:i) } else { saved[i] = choice }
        } else if !remove { saved.append(choice) }
        do { app.preferences.set(try encoder.encode(saved),forKey:"workspace.pairs") }
        catch { app.problem(error); return false }
        return true
    }

    func openPair(_ choice:ViewPair,restoring:Bool = false) {
        guard app.trial == nil,review == nil,presentation == nil,replay == nil else {
            flash("先结束试排、预览、演示或回放，再打开组合。"); return
        }
        guard finishEdit(),kanban?.finishQuick() != false else { return }
        if !restoring,kanban?.pair == nil { pairedOrigin = currentView }
        if kanban == nil { switchView(cardView.mode) }
        guard let view = kanban else { return }
        backToPair = nil
        view.rememberScroll()
        view.canvas?.stopGesture()
        view.pair?.removeFromSuperview()
        view.pair = PairedWorkspace(view,choice)
        view.addSubview(view.pair!,positioned:.below,relativeTo:view.search)
        view.reload()
        window?.makeFirstResponder(self)
    }

    func pairMenu() -> NSMenu {
        let menu = NSMenu()
        let current = kanban?.pair
        let saved = savedPairs
        func add(_ name:String,_ checked:Bool = false,_ run:@escaping ()->Void) {
            menu.addItem(Choice(name,check:checked,action:run))
        }
        add("新建组合…") { [weak self] in self?.editPair() }
        menu.addItem(.separator())
        add("瀑布    表格 + 甘特图",currentView=="chart") { [weak self] in self?.switchView("chart") }
        for pair in saved {
            let label = pair.name.isEmpty ? pair.description:pair.title+"    "+pair.description
            add(label,current?.choice.id == pair.id) { [weak self] in self?.openPair(pair) }
        }
        if let current {
            let choice = current.choice
            menu.addItem(.separator())
            add("编辑当前组合…") { [weak self] in self?.editPair(choice) }
            add("交换两边") { [weak current] in current?.swapSides() }
            add(choice.stacked ? "改为左右排列":"改为上下排列") { [weak current] in current?.rotate() }
            add("恢复等分") { [weak current] in current?.resize(0.5) }
            let item = NSMenuItem(title:"移除当前组合",action:nil,keyEquivalent:"")
            item.submenu = NSMenu()
            item.submenu!.addItem(Choice("移除「"+choice.title+"」，保留全部任务") { [weak self] in
                guard let self, self.kanban?.finishQuick() != false, self.keepPair(choice,remove:true) else { return }
                self.switchView(self.pairedOrigin)
                self.backToPair = nil
                self.flash("已移除组合，项目任务未变。")
            })
            menu.addItem(item)
        }
        menu.addItem(.separator())
        add("仅看甘特图",currentView=="timeline") { [weak self] in self?.switchView("timeline") }
        return menu
    }

    var pairAnchor:Rect {
        if let k = kanban,let button = k.tools["combine"] { return button.convert(button.bounds,to:self) }
        return controls.first { $0.0=="combine" }?.1 ?? Rect(x:bounds.width-64,y:65,width:48,height:31)
    }
    func choosePair() {
        guard app.trial == nil,review == nil,presentation == nil else {
            flash("请先结束试排、预览或演示"); return
        }
        guard finishEdit(),kanban?.finishQuick() != false else { return }
        let menu = pairMenu()
        #if APLUS_BACKGROUND_TESTS
        if window?.ignoresMouseEvents == true { kanban?.inspectMenu?(menu); return }
        #endif
        let anchor = pairAnchor
        menu.popUp(positioning:nil,at:Point(x:anchor.minX,y:anchor.maxY+3),in:self)
    }
    func editPair(_ original:ViewPair? = nil) {
        let seed = ViewPair.Part(rawValue:currentView) ?? kanban?.pair?.choice.first ?? .table
        let choice = original ?? ViewPair(first:seed,second:currentView == "chart" ? .timeline:seed == .calendar ? .board:.calendar)
        let picker = PairPicker(self,choice,editing:original != nil)
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = false
        pop.contentViewController = picker
        comboPicker?.close()
        comboPicker = pop
        #if APLUS_BACKGROUND_TESTS
        if window?.ignoresMouseEvents == true { return }
        #endif
        pop.show(relativeTo:pairAnchor,of:self,preferredEdge:.maxY)
    }
}

final class PairPicker:NSViewController {
    weak var board:Board?
    var choice:ViewPair
    let name = NSTextField()
    let first = NSPopUpButton(), second = NSPopUpButton()
    let axis = NSSegmentedControl(labels:["左右","上下"],trackingMode:.selectOne,target:nil,action:nil)
    let left = NSTextField(labelWithString:""), right = NSTextField(labelWithString:"")
    let hint = NSTextField(labelWithString:"")
    let swapButton = ActionButton("","arrow.left.arrow.right") {}
    init(_ board:Board,_ choice:ViewPair,editing:Bool) {
        self.board = board; self.choice = choice
        super.init(nibName:nil,bundle:nil)
        view = NSView(frame:Rect(x:0,y:0,width:340,height:253))
        let title = NSTextField(labelWithString:editing ? "编辑组合":"新建组合")
        title.font = .systemFont(ofSize:15,weight:.semibold)
        title.frame = Rect(x:17,y:211,width:132,height:24); view.addSubview(title)
        axis.frame = Rect(x:192,y:207,width:134,height:29)
        axis.setAccessibilityLabel("排列方向")
        axis.target = self; axis.action = #selector(update(_:)); view.addSubview(axis)
        for (i,button) in [first,second].enumerated() {
            button.addItems(withTitles:ViewPair.Part.allCases.map(\.name))
            button.frame = Rect(x:i==0 ? 13:189,y:149,width:138,height:30)
            button.target = self; button.action = #selector(update(_:)); view.addSubview(button)
        }
        swapButton.frame = Rect(x:153,y:150,width:34,height:28)
        swapButton.toolTip = "交换两边"; swapButton.setAccessibilityLabel("交换两边")
        swapButton.target = self; swapButton.action = #selector(update(_:)); view.addSubview(swapButton)
        left.frame = Rect(x:17,y:179,width:126,height:18); right.frame = Rect(x:193,y:179,width:126,height:18)
        for label in [left,right] { label.font = .systemFont(ofSize:12); label.textColor = Ink.sub; view.addSubview(label) }
        let caption = NSTextField(labelWithString:"组合名称（选填）")
        caption.font = .systemFont(ofSize:12); caption.textColor = Ink.sub
        caption.frame = Rect(x:17,y:117,width:288,height:19); view.addSubview(caption)
        name.frame = Rect(x:17,y:86,width:306,height:28); name.stringValue = choice.name
        name.setAccessibilityLabel("组合名称"); name.target = self; name.action = #selector(save); view.addSubview(name)
        hint.frame = Rect(x:17,y:57,width:306,height:20)
        hint.font = .systemFont(ofSize:11.5); view.addSubview(hint)
        let cancel = NSButton(title:"取消",target:self,action:#selector(close))
        cancel.keyEquivalent = "\u{1b}"; cancel.frame = Rect(x:128,y:11,width:76,height:33); view.addSubview(cancel)
        let ok = NSButton(title:editing ? "保存更改":"保存并打开",target:self,action:#selector(save))
        ok.keyEquivalent = "\r"; ok.frame = Rect(x:212,y:11,width:115,height:33); view.addSubview(ok)
        refresh()
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc func update(_ sender:NSControl) {
        if sender === swapButton { choice.swap() }
        else if sender === axis { choice.stacked = axis.selectedSegment==1 }
        else if sender === first {
            let part = ViewPair.Part.allCases[first.indexOfSelectedItem]
            if part == choice.second { choice.second = choice.first }
            choice.first = part
        } else {
            let part = ViewPair.Part.allCases[second.indexOfSelectedItem]
            if part == choice.first { choice.first = choice.second }
            choice.second = part
        }
        refresh()
    }
    func refresh() {
        axis.selectedSegment = choice.stacked ? 1:0
        first.selectItem(withTitle:choice.first.name); second.selectItem(withTitle:choice.second.name)
        left.stringValue = choice.stacked ? "上方":"左侧"
        right.stringValue = choice.stacked ? "下方":"右侧"
        first.setAccessibilityLabel(left.stringValue+"视图"); second.setAccessibilityLabel(right.stringValue+"视图")
        swapButton.symbol = choice.stacked ? "arrow.up.arrow.down":"arrow.left.arrow.right"
        name.placeholderString = choice.first.name+" + "+choice.second.name
        hint.textColor = Ink.sub
        hint.stringValue = "共用同一批任务。组合保存在这台电脑上。"
    }
    @objc func close() { board?.comboPicker?.close() }
    @objc func save() {
        guard let board else { return }
        choice.name = name.stringValue.clean
        if choice.title.count>22 || choice.title.contains("\n") {
            hint.textColor = Ink.risk; hint.stringValue = "名称请用一行，最多 22 个字。"; return
        }
        if choice.title=="瀑布" || board.savedPairs.contains(where:{$0.id != choice.id && $0.title==choice.title}) {
            hint.textColor = Ink.risk; hint.stringValue = "已有同名组合，请换一个名称。"; return
        }
        guard board.keepPair(choice) else { return }
        close()
        board.openPair(choice)
    }
}
