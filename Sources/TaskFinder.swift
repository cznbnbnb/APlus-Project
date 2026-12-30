import Cocoa

final class TaskFinder:NSObject,NSSearchFieldDelegate,NSWindowDelegate {
    weak var board:Board?
    let panel = NSPanel(contentRect:Rect(x:0,y:0,width:460,height:450),styleMask:[.titled,.closable,.resizable,.utilityWindow],backing:.buffered,defer:false)
    let input = NSSearchField()
    let count = NSTextField(labelWithString:"")
    let grid:DataGrid
    var ids = [Int]()
    var origin:Workspace?
    var updating = false
    init(_ b:Board) {
        board = b
        #if APLUS_BACKGROUND_TESTS
        panel.prepareForBackgroundTest()
        #endif
        let view = panel.contentView!
        grid = DataGrid(view,Rect(x:12,y:12,width:436,height:360),label:"查找结果",height:30)
        super.init()
        panel.title = "查找任务"; panel.minSize = NSSize(width:350,height:240)
        panel.delegate = self; panel.isReleasedWhenClosed = false
        input.frame = Rect(x:12,y:410,width:436,height:26)
        input.placeholderString = "任务名、阶段、责任人、备注、行号或 #ID"
        input.sendsSearchStringImmediately = true; input.delegate = self
        input.autoresizingMask = [.width,.minYMargin]; view.addSubview(input)
        count.frame = Rect(x:16,y:380,width:126,height:22); count.autoresizingMask = [.minYMargin]; view.addSubview(count)
        for (i,entry) in [("↑",#selector(prior)),("↓",#selector(next)),("只看命中",#selector(filter))].enumerated() {
            let button = NSButton(title:entry.0,target:self,action:entry.1)
            button.frame = Rect(x:248+CGFloat(i)*52,y:376,width:i==2 ? 98:52,height:30)
            button.autoresizingMask = [.minYMargin,.minXMargin]; view.addSubview(button)
        }
        grid.autoresizingMask = [.width,.height]
        grid.onSelect = { [weak self] n in self?.go(n) }
        grid.onOpen = { [weak self] n in self?.go(n); self?.panel.close() }
    }
    func show() {
        guard let b = board,let window = b.window else { return }
        if !panel.isVisible {
            origin = b.workspace
            panel.setFrameTopLeftPoint(NSPoint(x:window.frame.maxX-panel.frame.width-16,y:window.frame.maxY-90))
            window.addChildWindow(panel,ordered:.above)
        }
        panel.makeKeyAndOrderFront(nil); panel.makeFirstResponder(input); input.selectText(nil)
        reload()
    }
    func windowWillClose(_ notification:Notification) {
        panel.parent?.removeChildWindow(panel); origin = nil
    }
    func reload() {
        guard let b = board,panel.isVisible,!updating else { return }
        updating = true
        ids = []
        let q = input.stringValue.clean
        var rows = [[String]]()
        for (i,t) in b.plan.tasks.enumerated() {
            let phase = b.schedule.isPhase(t.id)
            let fields = [("名称",t.title),("阶段",t.phase)] + (phase ? []:[("责任人",t.owner),("备注",t.note)])
            let match = fields.filter { $0.1.localizedCaseInsensitiveContains(q) }.map(\.0)
            guard q.isEmpty || !match.isEmpty || q == "\(i+1)" || q == "#\(t.id)" else { continue }
            ids.append(t.id)
            let span = b.schedule.dates[t.id]!
            rows.append(["\(i+1)",t.title,phase ? "":t.owner,t.phase,match.joined(separator:"、"),b.schedule.pendingLabel(t.id) ?? "\(span.start.short) – \(span.end.short)","#\(t.id)"])
        }
        grid.display([("行",41),("任务名称",165),("责任人",76),("阶段",93),("匹配",80),("日期",124),("ID",60)],rows)
        grid.table.deselectAll(nil)
        count.stringValue = ids.isEmpty ? "没有匹配任务":"共 \(ids.count) 项"
        updating = false
    }
    func go(_ n:Int) {
        guard !updating,let b = board,ids.indices.contains(n) else { return }
        let id = ids[n]
        guard b.resolveRelations(),b.finishEdit(),let n = ids.firstIndex(of:id),b.numbers.index[id] != nil else { return }
        updating = true; defer { updating = false }
        b.revealTask(id); b.select(id); b.needsDisplay = true
        count.stringValue = "\(n+1) / \(ids.count)"
        grid.table.selectRowIndexes([n],byExtendingSelection:false); grid.table.scrollRowToVisible(n)
    }
    @objc func next() { if !ids.isEmpty { go((grid.table.selectedRow+1)%ids.count) } }
    @objc func prior() { if !ids.isEmpty { go((max(0,grid.table.selectedRow)-1+ids.count)%ids.count) } }
    @objc func filter() {
        guard let b = board else { return }
        panel.close(); b.clearFilter(); b.find(); b.search?.stringValue = input.stringValue
        if let field = b.search { b.searchChanged(field) }
    }
    func controlTextDidChange(_ obj:Notification) {
        guard (input.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
        reload(); if !input.stringValue.isEmpty { go(0) }
    }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy command:Selector)->Bool {
        switch command {
        case #selector(NSResponder.cancelOperation(_:)):
            let scene = origin; panel.close(); if let scene { board?.restore(scene) }
        case #selector(NSResponder.moveUp(_:)): prior()
        case #selector(NSResponder.moveDown(_:)): next()
        case #selector(NSResponder.insertNewline(_:)):
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { prior() } else { next() }
        default: return false
        }
        return true
    }
}
