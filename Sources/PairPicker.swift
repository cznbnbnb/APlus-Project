import Cocoa

extension Board {
    var savedPairs:[ViewPair] { app.viewSettings.pairs }
    @discardableResult
    func keepPair(_ choice:ViewPair,remove:Bool = false) -> Bool {
        var next = app.viewSettings
        next.keep(choice,remove:remove)
        return app.saveViews(next)
    }

    func openPair(_ choice:ViewPair,restoring:Bool = false) {
        guard app.trial == nil,review == nil,presentation == nil,replay == nil else {
            flash("先结束试排、预览、演示或回放，再打开组合。"); return
        }
        guard finishEdit(),kanban?.finishQuick() != false else { return }
        shelf.close()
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

    var pairAnchor:Rect { shelf.slots.last!.rect }
    func choosePair() {
        guard app.trial == nil,review == nil,presentation == nil else {
            flash("请先结束试排、预览或演示"); return
        }
        guard finishEdit(),kanban?.finishQuick() != false else { return }
        if shelf.drawer != nil { shelf.close() } else { shelf.show() }
    }
    func editPair(_ original:ViewPair? = nil) {
        shelf.close()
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
        if LocalViews.reserved(choice.title) {
            hint.textColor = Ink.risk; hint.stringValue = "不能与内置视图同名或以 --、pair/ 开头。"; return
        }
        if board.savedPairs.contains(where:{$0.id != choice.id && $0.title==choice.title}) {
            hint.textColor = Ink.risk; hint.stringValue = "已有同名组合，请换一个名称。"; return
        }
        guard board.keepPair(choice) else { return }
        close()
        board.openPair(choice)
    }
}
