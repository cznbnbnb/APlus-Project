import Cocoa

final class GanttLabelPicker:NSViewController, NSPopoverDelegate {
    unowned let board:Board
    let popup = NSPopover()
    let preview = NSTextField(wrappingLabelWithString:"")
    let reset = NSButton(), hideAll = NSButton()
    var toggles = [GanttField:NSButton]()
    var selection:Set<GanttField>

    init(_ board:Board) {
        self.board = board
        selection = board.prefs.visibleCaptions
        super.init(nibName:nil,bundle:nil)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func loadView() {
        let root = NSView(frame:Rect(x:0,y:0,width:354,height:225))
        view = root
        let title = NSTextField(labelWithString:"甘特图标注")
        title.font = .systemFont(ofSize:14,weight:.semibold)
        title.frame = Rect(x:17,y:188,width:160,height:22)
        root.addSubview(title)
        reset.title = "恢复默认"; reset.isBordered = false
        reset.target = self; reset.action = #selector(restore)
        reset.contentTintColor = Ink.blue
        reset.frame = Rect(x:255,y:187,width:84,height:24)
        reset.toolTip = "只显示任务名称和工期"
        root.addSubview(reset)
        for (i,field) in GanttField.allCases.enumerated() {
            let button = NSButton(checkboxWithTitle:field.label,target:self,action:#selector(toggle(_:)))
            button.tag = i
            button.frame = Rect(x:17+CGFloat(i%3)*112,y:151-CGFloat(i/3)*30,width:100,height:24)
            root.addSubview(button)
            toggles[field] = button
        }
        let sample = NSBox(frame:Rect(x:16,y:57,width:322,height:54))
        sample.boxType = .custom; sample.borderWidth = 0; sample.cornerRadius = 7
        sample.fillColor = Ink.focus
        root.addSubview(sample)
        preview.frame = Rect(x:26,y:65,width:302,height:38)
        preview.font = .systemFont(ofSize:12.5,weight:.medium)
        preview.maximumNumberOfLines = 2
        preview.setAccessibilityLabel("当前标注预览")
        root.addSubview(preview)
        hideAll.title = "全部隐藏"; hideAll.isBordered = false
        hideAll.target = self; hideAll.action = #selector(clear)
        hideAll.frame = Rect(x:12,y:13,width:79,height:30)
        root.addSubview(hideAll)
        let cancel = NSButton(title:"取消",target:self,action:#selector(close))
        cancel.keyEquivalent = "\u{1b}"
        cancel.frame = Rect(x:162,y:11,width:82,height:32)
        root.addSubview(cancel)
        let apply = NSButton(title:"应用",target:self,action:#selector(commit))
        apply.keyEquivalent = "\r"
        apply.frame = Rect(x:252,y:11,width:88,height:32)
        root.addSubview(apply)
        refresh()
    }
    func show(_ rect:Rect) {
        board.dismissMarker()
        popup.contentViewController = self; popup.delegate = self
        popup.behavior = .transient; popup.animates = false
        popup.show(relativeTo:rect,of:board,preferredEdge:.maxY)
    }
    func refresh() {
        for (field,button) in toggles { button.state = selection.contains(field) ? .on:.off }
        reset.isEnabled = selection != GanttField.standard
        hideAll.isEnabled = !selection.isEmpty
        let text:String
        if selection.isEmpty { text = "只显示图形，悬停查看任务详情" }
        else if let task = board.chosen ?? board.plan.tasks.first {
            let dates = board.schedule.pendingLabel(task.id) ?? board.schedule.dates[task.id]!.ganttDates
            let value = task.ganttCaption(selection,dates:dates)
            text = value.isEmpty ? "这项任务暂未分配责任人":value
        } else {
            text = GanttField.allCases.filter(selection.contains).map(\.label).joined(separator:"  ·  ")
        }
        preview.stringValue = text; preview.toolTip = text
        let height = min(38,ceil(preview.sizeThatFits(NSSize(width:302,height:1000)).height))
        preview.frame = Rect(x:26,y:round(84-height/2),width:302,height:height)
        board.needsDisplay = true
    }
    @objc func toggle(_ sender:NSButton) {
        let field = GanttField.allCases[sender.tag]
        if sender.state == .on { selection.insert(field) } else { selection.remove(field) }
        refresh()
    }
    @objc func restore() { selection = GanttField.standard; refresh() }
    @objc func clear() { selection.removeAll(); refresh() }
    @objc func commit() {
        if selection != board.prefs.visibleCaptions {
            board.prefs.visibleCaptions = selection
            board.saveLayout()
        }
        close()
    }
    @objc func close() { popup.close() }
    func popoverDidClose(_ notification:Notification) {
        popup.contentViewController = nil
        board.labelPicker = nil
        board.needsDisplay = true
    }
}
