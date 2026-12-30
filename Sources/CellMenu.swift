import Cocoa

private final class CellContent:NSView {
    weak var menuController:CellMenu?
    override var isFlipped:Bool { true }
    override var acceptsFirstResponder:Bool { true }
    override func keyDown(with event:NSEvent) {
        guard let panel = menuController else { return }
        if event.keyCode==53 { panel.close(); return }
        if panel.column == .status {
            switch event.keyCode {
            case 125,126: panel.highlight(panel.index+(event.keyCode==125 ? 1:-1))
            case 36,76: panel.commitStatus(panel.index,step:event.modifierFlags.contains(.shift) ? -1:1)
            case 48:
                panel.close()
                panel.board.step(row:0,col:event.modifierFlags.contains(.shift) ? -1:1,wrap:true)
            default: super.keyDown(with:event)
            }
        } else { super.keyDown(with:event) }
    }
}

extension Board {
    func openCell(_ column:Column) {
        guard let task = chosen,let row = indices[task.id],review==nil,presentation==nil else { return }
        if childSummaries[task.id] != nil { flash("阶段随子任务自动汇总，右键可管理阶段"); return }
        if column == .status,selection.contains(where:schedule.isPhase) {
            flash("选区包含阶段，请只选择要修改状态的任务。")
            return
        }
        cellMenu?.close()
        let panel = CellMenu(self,task,column)
        cellMenu = panel
        revealColumn(column); clamp()
        let left:CGFloat = isFrozen(column) ? 0:frozen
        let r = timelineOnly ? timelineEditFrame(row):cell(column,row).intersection(Rect(x:left,y:body,width:tableWidth-left,height:bodyH))
        panel.show(r)
        needsDisplay = true
    }
}

final class CellMenu:NSViewController, NSPopoverDelegate, NSTextFieldDelegate {
    unowned let board:Board
    let task:Task
    let column:Column
    let popup = NSPopover()
    var values:[String] {
        ProjectFields.states.map { board.plan.fields?.statesByName[$0] ?? $0 } +
        (board.plan.fields?.business.filter { $0.disabled != true }.map(\.name) ?? [])
    }
    var statusList:NSScrollView?
    var index = 0
    var buttons = [NSButton]()
    var owners = [NSButton]()
    let input = NSTextField(), asof = NSTextField()
    let note = NSTextView()
    let message = NSTextField(labelWithString:"")
    let accept = NSButton()
    private var initial:NSView?
    init(_ board:Board,_ task:Task,_ column:Column) {
        self.board = board; self.task = task; self.column = column
        super.init(nibName:nil,bundle:nil)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func loadView() {
        let width:CGFloat = column == .status ? 222:(column == .note ? 405:336)
        let h:CGFloat
        switch column {
        case .status: h = (board.selection.count>1 ? 142:184)+CGFloat(min(values.count,8)-3)*33
        case .owner: h = 318
        case .note: h = 226
        case .remaining: h = 172
        default: h = 146
        }
        let root = CellContent(frame:Rect(x:0,y:0,width:width,height:h))
        root.menuController = self; view = root
        let caption = NSTextField(labelWithString:board.selection.count>1 ? "更新 \(board.selection.count) 项任务":task.title)
        caption.font = .systemFont(ofSize:12,weight:.medium)
        caption.textColor = Ink.sub; caption.frame = Rect(x:14,y:12,width:width-28,height:20)
        caption.lineBreakMode = .byTruncatingTail; caption.toolTip = task.title
        root.addSubview(caption)
        if column == .status {
            let viewport = NSScrollView(frame:Rect(x:0,y:35,width:width,height:CGFloat(min(values.count,8))*33))
            viewport.hasVerticalScroller = values.count>8; viewport.drawsBackground = false
            let list = CellContent(frame:Rect(x:0,y:0,width:width,height:CGFloat(values.count)*33))
            viewport.documentView = list; root.addSubview(viewport); statusList = viewport
            for (i,label) in values.enumerated() {
                let b = NSButton(title:label,target:self,action:#selector(selectStatus(_:)))
                b.tag = i; b.isBordered = false; b.alignment = .left
                b.frame = Rect(x:10,y:CGFloat(i)*33,width:width-20,height:29)
                b.font = .systemFont(ofSize:13,weight:.medium)
                b.wantsLayer = true; b.layer?.cornerRadius = 6
                b.toolTip = label; list.addSubview(b); buttons.append(b)
            }
            highlight(values.firstIndex(of:board.plan.statusText(task)) ?? 0)
            if board.selection.count==1 {
                let flag = NSButton(title:task.blocked == nil ? "标记受阻":"解除受阻",target:self,action:#selector(block))
                flag.frame = Rect(x:8,y:h-45,width:width-16,height:30); flag.bezelStyle = .rounded
                flag.contentTintColor = Ink.warn; flag.toolTip = task.blocked
                flag.isEnabled = task.progress<100
                root.addSubview(flag)
            }
            return
        }
        accept.title = "应用"; accept.target = self; accept.action = #selector(confirm)
        accept.keyEquivalent = "\r"; accept.bezelStyle = .rounded
        accept.frame = Rect(x:width-12-90,y:h-44,width:90,height:32)
        let cancel = NSButton(title:"取消",target:self,action:#selector(close))
        cancel.frame = Rect(x:accept.frame.minX-8-72,y:h-44,width:72,height:32)
        cancel.keyEquivalent = "\u{1b}"; root.addSubview(cancel)
        root.addSubview(accept)
        switch column {
        case .owner:
            let scroll = NSScrollView(frame:Rect(x:13,y:39,width:width-26,height:157))
            scroll.hasVerticalScroller = true; scroll.drawsBackground = false
            let current = task.owner.parts
            var seen = Set<String>()
            let names = (current+board.plan.tasks.reversed().flatMap { $0.owner.parts }).filter { seen.insert($0).inserted }
            let list = CellContent(frame:Rect(x:0,y:0,width:scroll.contentSize.width-15,height:max(155,CGFloat(names.count)*26)))
            for (i,name) in names.enumerated() {
                let check = NSButton(checkboxWithTitle:name,target:nil,action:nil)
                check.lineBreakMode = .byTruncatingTail; check.toolTip = name
                check.state = current.contains(name) ? .on:.off
                check.frame = Rect(x:3,y:CGFloat(i)*26,width:list.bounds.width-10,height:24)
                owners.append(check); list.addSubview(check)
            }
            scroll.documentView = list; root.addSubview(scroll)
            input.frame = Rect(x:14,y:201,width:width-28,height:25)
            input.placeholderString = "添加姓名，可用顿号分隔"; root.addSubview(input)
            let extra = NSButton(title:"本周待办与负荷",target:self,action:#selector(ownerActions))
            extra.frame = Rect(x:10,y:232,width:155,height:31); extra.bezelStyle = .rounded; extra.isEnabled = !current.isEmpty
            root.addSubview(extra)
            initial = names.isEmpty ? input:owners.first
        case .note:
            let scroll = NSScrollView(frame:Rect(x:14,y:38,width:width-28,height:132))
            scroll.borderType = .bezelBorder; scroll.hasVerticalScroller = true
            note.frame = Rect(origin:.zero,size:scroll.contentSize)
            note.isRichText = false; note.isVerticallyResizable = true; note.isHorizontallyResizable = false
            note.autoresizingMask = [.width]; note.textContainer?.widthTracksTextView = true
            note.allowsUndo = true; note.textContainerInset = NSSize(width:6,height:6)
            note.font = .systemFont(ofSize:13); note.string = task.note
            scroll.documentView = note; root.addSubview(scroll); initial = note
            message.stringValue = "↩ 换行    ⌘↩ 保存"
            message.frame = Rect(x:16,y:h-36,width:178,height:20)
            message.font = .systemFont(ofSize:11.5); message.textColor = Ink.sub; root.addSubview(message)
            accept.keyEquivalentModifierMask = .command
        case .remaining:
            for (i,field) in [input,asof].enumerated() {
                let x:CGFloat = i==0 ? 14:149
                let fieldWidth:CGFloat = i==0 ? 120:172
                let title = NSTextField(labelWithString:i==0 ? "剩余工期":"统计日（含当日）")
                title.frame = Rect(x:x,y:36,width:fieldWidth,height:20); title.font = .systemFont(ofSize:12); root.addSubview(title)
                field.frame = Rect(x:x,y:57,width:fieldWidth,height:25)
                field.delegate = self; root.addSubview(field)
            }
            input.placeholderString = "清空可移除"; input.stringValue = task.remaining.map(String.init) ?? ""
            asof.stringValue = (task.asOf ?? .today).description
            message.frame = Rect(x:14,y:95,width:width-28,height:20)
            message.font = .systemFont(ofSize:12,weight:.medium); root.addSubview(message)
            initial = input; update()
        case .id:
            let hint = NSTextField(labelWithString:"移至指定行前 · 固定 ID #\(task.id) 不变")
            hint.frame = Rect(x:14,y:36,width:width-28,height:20)
            hint.font = .systemFont(ofSize:12); root.addSubview(hint)
            input.frame = Rect(x:14,y:60,width:width-28,height:25)
            input.placeholderString = "输入目标行号，随子任务一起移动"
            root.addSubview(input); initial = input
        default: break
        }
    }
    func show(_ rect:Rect) {
        popup.contentViewController = self; popup.delegate = self; popup.animates = false; popup.behavior = .transient
        popup.show(relativeTo:rect,of:board,preferredEdge:.maxY)
        view.window?.makeFirstResponder(initial ?? view)
    }
    func highlight(_ proposed:Int) {
        index = (proposed+values.count)%values.count
        buttons[index].scrollToVisible(buttons[index].bounds)
        for (i,b) in buttons.enumerated() {
            b.title = (board.plan.statusText(task)==values[i] ? "   ✓    ":"        ")+values[i]+(i==1 && (task.progress==0 || task.progress==100) ? "    ·  可待估":"")
            b.contentTintColor = i==index ? Ink.blue:Ink.text
            b.layer?.backgroundColor = (i==index ? Ink.focus:NSColor.clear).cgColor
        }
    }
    @objc func selectStatus(_ sender:NSButton) { commitStatus(sender.tag,step:0) }
    func commitStatus(_ position:Int,step:Int) {
        close()
        if position != 2,board.selectedTasks.contains(where:{ $0.progress == 100 }) {
            if position >= 3 { board.flash("请先重开已完成的任务，再设置业务状态"); return }
            guard board.app.alert("重新打开已完成的任务？","将清除实际完工日，保留历史记录。",buttons:["重新打开","取消"]) == 0 else { return }
            do {
                var next = board.plan
                for task in board.selectedTasks {
                    let label = values[position]
                    var fields = ["status":board.plan.fields?.statusKey(forLabel:label) ?? label]
                    if task.progress == 100 { fields["actual"] = "auto" }
                    try next.change("update",id:task.id,fields:fields,deferProgress:true)
                }
                try next.validateProgress(from:board.plan)
                try board.app.apply(next)
            } catch { board.app.problem(error) }
            return
        }
        do {
            if try board.fill(.status,values:[values[position]]),step != 0 && board.selection.count==1 && board.selected==task.id {
                board.step(row:step,col:0)
            }
        } catch { board.app.problem(error) }
    }
    @objc func block() {
        close()
        var reason = ""
        if task.blocked == nil {
            let f = Form("标记受阻",152,width:412,accept:"标记")
            defer { f.dispose() }
            let field = f.input("受阻原因 · 保留原进度 "+task.progressText,"",22,21,368,placeholder:"例如 等待来料")
            guard f.run() else { return }
            reason = field.stringValue.clean.isEmpty ? "受阻":field.stringValue.clean
        }
        board.app.change("update",id:task.id,fields:["blocked":reason])
    }
    @objc func ownerActions() {
        close()
        guard let i = board.indices[task.id] else { return }
        let r = board.cell(.owner,i)
        board.app.ownerMenu(task,at:Point(x:r.minX,y:r.maxY))
    }
    func controlTextDidChange(_ obj:Notification) { update() }
    var remainingFields:Fields {
        input.stringValue.clean.isEmpty ? ["remaining":""]:["remaining":input.stringValue,"asof":asof.stringValue]
    }
    func update() {
        board.updatePreview(task.id,fields:remainingFields)
        if let revised = board.projectedSchedule,let current = board.schedule.dates[task.id] {
            let forecast = revised.forecast[task.id] ?? current.end
            message.stringValue = "计划 \(current.end.short)   ·   预计 \(forecast.short)   ·   交付 \(revised.forecastEnd.short)"
            message.textColor = Ink.blue; accept.isEnabled = true
        } else {
            message.stringValue = board.previewText; message.textColor = Ink.risk; accept.isEnabled = false
        }
        message.toolTip = message.stringValue
    }
    @objc func confirm() {
        let fields:Fields
        switch column {
        case .note: fields = ["note":note.string]
        case .remaining: fields = remainingFields
        case .owner:
            var seen = Set<String>()
            let names = (owners.filter { $0.state == .on }.map(\.title)+input.stringValue.parts).filter { seen.insert($0).inserted }
            fields = ["owner":names.joined(separator:"、")]
        case .id:
            guard let n = Int(input.stringValue.clean),n>0,n<=board.plan.tasks.count+1 else {
                board.app.problem(Issue("请输入有效的目标行号。")); return
            }
            let before = n>board.plan.tasks.count ? [:]:["before":String(board.plan.tasks[n-1].id)]
            close()
            do {
                var copy = board.plan
                _ = try copy.moveTasks([task.id],fields:before)
                try board.app.apply(copy)
                board.revealTask(task.id); board.select(task.id,.id)
            } catch { board.app.problem(error) }
            return
        default: return
        }
        close()
        board.app.change("update",id:task.id,fields:fields)
    }
    @objc func close() { popup.close() }
    func popoverDidClose(_ notification:Notification) {
        popup.contentViewController = nil; board.cellMenu = nil
        board.clearPreview()
        if board.editor==nil { board.window?.makeFirstResponder(board) }
    }
}
