import Cocoa

// Use a field editor, as on the waterfall sheet. Both ⌘V and Paste from the
// menu arrive here, with the raw line breaks and tabs still intact.
final class CardEntryCell:NSTextFieldCell {
    private let editor = CardEntryEditor()
    override func fieldEditor(for controlView:NSView) -> NSTextView? {
        editor.isFieldEditor = true
        editor.panel = controlView.superview as? CardQuickPanel
        return editor
    }
}

private final class CardEntryEditor:NSTextView {
    weak var panel:CardQuickPanel?
    override func readSelection(from pasteboard:NSPasteboard,type:NSPasteboard.PasteboardType) -> Bool {
        if let panel,let raw = pasteboard.string(forType:.string),
           raw.contains("\t") || raw.clean.contains(where:\.isNewline) {
            let host = panel.host
            var ids = [Int]()
            if let task = panel.task {
                ids = host.board.selection.contains(task.id) ? host.selectedIDs:[task.id]
            }
            host.pasteCards(raw,ids:ids,field:panel.key)
            return true
        }
        return super.readSelection(from:pasteboard,type:type)
    }
}

// Keep the sample above its menu when macOS reserves space for a scrollbar.
private final class CardPasteColumns:NSView {
    override var isFlipped:Bool { true }
}

extension KanbanView {
    func pasteCards(_ raw:String,ids:[Int],field:String = "title") {
        activePopover?.close()
        guard !raw.clean.isEmpty else { board.flash("请先复制任务名称或表格内容。"); return }
        let mapping:CardPasteMapping
        do { mapping = try app.plan.cardPasteMapping(raw,preferred:field) }
        catch { board.flash(error.localizedDescription); return }
        // Freeze the visible order before displaying the preview. A pasted
        // change can immediately move a task to another group or hide it.
        let targets = ids.isEmpty ? selectedIDs:ids
        let draft = quickPanel.flatMap { $0.task == nil ? $0:nil }
        var defaults = draft?.prefill ?? [:]
        if let draft,defaults["status"] == nil,draft.lane != .todo { defaults["status"] = draft.lane.rawValue }
        let w:CGFloat = 728
        let h = min(550,max(362,CGFloat(mapping.count)*43+262))
        let f = Form("批量粘贴 · 预览",h,width:w,accept:"确认粘贴")
        defer { f.dispose() }
        let mode = NSSegmentedControl(labels:["新增卡片","更新选中 \(targets.count) 项"],trackingMode:.selectOne,target:nil,action:nil)
        mode.frame = Rect(x:18,y:13,width:243,height:27)
        mode.selectedSegment = ids.isEmpty ? 0:1
        mode.setEnabled(!targets.isEmpty,forSegment:1)
        mode.setAccessibilityLabel("粘贴方式")
        f.addSubview(mode)
        let header = f.check("首行是表头",281,15,116,mapping.header)
        let count = f.caption("",405,17,w-427,hint:true)
        count.alignment = .right
        let columns = NSScrollView(frame:Rect(x:17,y:47,width:w-34,height:72))
        columns.drawsBackground = false; columns.hasHorizontalScroller = true
        columns.autohidesScrollers = true; columns.scrollerStyle = .overlay
        let step:CGFloat = mapping.columns.count < 4 ? 198:173
        let strip = CardPasteColumns(frame:Rect(x:0,y:0,width:step*CGFloat(mapping.columns.count),height:56))
        columns.documentView = strip; f.addSubview(columns)
        if strip.frame.width > columns.frame.width {
            count.frame.size.width -= 90
            for (i,symbol) in ["chevron.left","chevron.right"].enumerated() {
                let move = ActionButton("",symbol,.selected) {
                    let x = strip.visibleRect.minX + (i == 0 ? -step:step)
                    strip.scroll(Point(x:max(0,min(x,strip.bounds.width-columns.bounds.width)),y:0))
                }
                move.setAccessibilityLabel(i == 0 ? "查看左侧列":"查看右侧列")
                move.frame = Rect(x:w-96+38*CGFloat(i),y:13,width:32,height:26)
                f.addSubview(move)
            }
        }
        var picks = [NSPopUpButton]()
        for (i,key) in mapping.columns.enumerated() {
            let x = CGFloat(i)*step
            let sample = mapping.samples[i]
            let text = NSTextField(labelWithString:"第 \(i+1) 列  ·  "+(sample.isEmpty ? "空白":sample))
            text.font = .systemFont(ofSize:12,weight:.medium)
            text.lineBreakMode = .byTruncatingTail; text.toolTip = sample
            text.frame = Rect(x:x+5,y:3,width:step-11,height:20); strip.addSubview(text)
            let pick = NSPopUpButton(frame:Rect(x:x,y:25,width:step-5,height:28),pullsDown:false)
            pick.setAccessibilityLabel("第 \(i+1) 列粘贴到")
            for option in mapping.options {
                pick.menu?.addItem(NSMenuItem(title:option.title,action:nil,keyEquivalent:""))
            }
            pick.selectItem(at:mapping.options.firstIndex { $0.key == key }!)
            strip.addSubview(pick); picks.append(pick)
        }
        let scope = f.caption("",22,123,w-44,hint:true)
        let grid = DataGrid(f,Rect(x:20,y:145,width:w-40,height:h-236),label:"即将写入的卡片",height:43)
        let message = f.caption("",21,h-84,w-42)
        message.maximumNumberOfLines = 2; message.lineBreakMode = .byWordWrapping; message.frame.size.height = 36
        let undo = f.caption("确认后可按 ⌘Z 一次撤销。",22,h-39,w-260,hint:true)
        let reopen = f.check("",21,h-42,w-248,false)
        reopen.contentTintColor = Ink.warn
        var preview:CardPastePreview?
        grid.onSelect = { [weak grid] i in
            guard let values = grid?.values[i] else { return }
            message.stringValue = values[0]+"  "+values[2]
            message.toolTip = message.stringValue
        }
        func showPreview() {
            let adding = mode.selectedSegment == 0
            let fields = picks.map { mapping.options[$0.indexOfSelectedItem].key }
            let withHeader = header.state == .on
            let ignored = fields.filter(\.isEmpty).count
            let rows = mapping.count-(withHeader ? 1:0)
            count.stringValue = "\(rows) 行 · \(fields.count) 列"+(ignored == 0 ? "":" · 忽略 \(ignored) 列")
            scope.stringValue = adding ? "每行新增一张卡片，请将至少一列设为任务名称。":
                rows == 1 && targets.count>1 ? "将这一行填入所有选中卡片，空白单元格保留原值。":
                "按选中卡片当前的排序逐行更新，空白单元格保留原值。"
            reopen.state = .off; reopen.isHidden = true; undo.isHidden = false
            f.ok.title = adding ? "确认新增":"确认更新"
            let headings:[(String,CGFloat)] = [("编号",78),("任务名称",210),("将写入的内容",380)]
            do {
                let result = try app.plan.cardPaste(raw,ids:adding ? []:targets,columns:fields,header:withHeader,
                                                    defaults:adding ? defaults:[:])
                preview = result
                let lines = result.rows.map { row -> [String] in
                    ["#\(row.id)",adding ? row.title:task(row.id)?.title ?? row.title,row.detail]
                }
                grid.display(headings,lines)
                message.stringValue = result.summary
                message.textColor = Ink.blue
                if !result.reopen.isEmpty {
                    let list = result.reopen.map { "#\($0)" }
                    let short = list.prefix(3).joined(separator:"、")+(list.count > 3 ? "…":"")
                    reopen.title = "确认重开 \(result.reopen.count) 项并清除实际完工日（\(short)）"
                    reopen.toolTip = list.joined(separator:"、"); reopen.isHidden = false; undo.isHidden = true
                }
                f.ok.isEnabled = result.reopen.isEmpty
            } catch {
                preview = nil
                grid.display(headings,[])
                message.stringValue = error.localizedDescription
                message.textColor = Ink.risk; f.ok.isEnabled = false
            }
            message.toolTip = message.stringValue
        }
        for pick in picks { f.onChange(pick,showPreview) }
        f.onChange(mode,showPreview); f.onChange(header,showPreview)
        f.onChange(reopen) { f.ok.isEnabled = reopen.state == .on }
        showPreview()
        guard f.run(),let preview,preview.reopen.isEmpty || reopen.state == .on else { return }
        do {
            // The preview already resolved status aliases and confirmed any actual dates to clear.
            let result = preview.proposed
            var next = result.plan
            if mode.selectedSegment == 0,let origin = draft?.position {
                var workspace = next.cardWorkspace ?? CardWorkspace()
                for (i,id) in result.ids.enumerated() {
                    workspace.positions[String(id)] = .init(x:origin.x,y:origin.y+i*191)
                }
                try next.setCardWorkspace(workspace)
            }
            try app.apply(next,source:"粘贴",summary:preview.summary)
            closeQuick()
            if mode.selectedSegment == 0 && draft?.usesDraft == true { cardDraft = nil }
            let visible = Set(actionIDs)
            let changed = result.ids.filter(visible.contains)
            if let first = changed.first {
                focus(first)
                board.selection = Set(changed)
                board.kanban?.pair?.syncSelection(from:board)
            } else { board.select(nil,reveal:false) }
            let hidden = result.ids.count-changed.count
            board.flash(preview.summary+(hidden>0 ? " · \(hidden) 项不符合当前筛选":"")+" · ⌘Z 整批撤销")
        } catch { app.problem(error) }
    }
}
