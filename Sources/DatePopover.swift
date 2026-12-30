import Cocoa

extension Task {
    // Only a single FS without a manual floor has an unambiguous default.
    var defaultDateMode:Int { start == nil && links.count == 1 && links[0].type == .FS ? 1:0 }
}

extension Board {
    func dateFields(_ task:Task,_ column:Column,_ date:Day,mode:Int? = nil) -> Fields {
        if column == .actual { return ["actual":date.description] }
        if column == .end && task.duration>0 {
            return mode==1 ? ["end":date.description,"end-mode":"move"]:["end":date.description]
        }
        let choice = mode ?? task.defaultDateMode
        if choice<=0 || task.unscheduled==true { return ["start":date.description] }
        let edge = task.links[choice-1]
        let cal = task.calendar(plan.calendar)
        guard cal.works(date) else {
            return ["start":date.description,"adjust-link":"\(edge.id)\(edge.type)"]
        }
        var zero = edge; zero.lag = 0; zero.bufferUntil = nil
        guard let span = schedule.dates[edge.id],!schedule.pending.contains(edge.id),
              let base = try? zero.earliest(after:span,offset:max(0,task.duration-1),calendar:cal) else { return ["start":date.description] }
        let lag = date>=base ? cal.count(from:base+1,to:date) : -cal.count(from:date+1,to:base)
        if mode==nil && lag<0 { return ["start":date.description] }
        var changed = task
        changed.links[choice-1].lag = lag
        var fields = ["pred":numbers.predecessors(changed)]
        if date<plan.start || (task.start ?? date)>date { fields["start"] = date.description }
        return fields
    }

    func openDate() {
        guard let task = chosen,let index = indices[task.id],selection.count == 1,review == nil,
              column.isDate else { beginEdit(); return }
        if childSummaries[task.id] != nil,column == .start || column == .end { app.taskDialog(task); return }
        datePicker?.popover.close()
        let picker = TaskDate(board:self,task:task,column:column)
        datePicker = picker
        let anchor:Column = columns.contains(column) ? column:.title
        revealColumn(anchor); clamp()
        let left:CGFloat = isFrozen(anchor) ? 0:frozen
        let rect = timelineOnly ? timelineEditFrame(index):cell(anchor,index).intersection(Rect(x:left,y:body,width:tableWidth-left,height:bodyH))
        picker.show(rect)
    }

    func confirmInterval(_ task:Task,_ fields:Fields) -> Bool {
        guard let raw = fields["pred"],let links = try? numbers.resolve(raw),
              let edge = links.first(where:{ edge in edge.lag < 0 && task.links.contains { $0.id == edge.id && $0.type == edge.type && $0 != edge } }) else { return true }
        let relation = Link(id:numbers.row(edge.id),type:edge.type,lag:edge.lag)
        return app.alert("允许提前 \(abs(edge.lag)) 个工作日？","前置关系将改为 \(relation)。这两项工作可能重叠。",buttons:["应用调整","取消"]) == 0
    }
}

final class TaskDate:NSViewController, NSPopoverDelegate {
    unowned let board:Board
    let task:Task
    let column:Column
    let grid:MonthGrid
    let popover = NSPopover()
    let mode = NSPopUpButton()
    let heading = NSTextField(labelWithString:"")
    let message = NSTextField(labelWithString:"")
    let impact = NSTextField(labelWithString:"")
    let accept = NSButton()
    var proposal:Fields?
    init(board:Board,task:Task,column:Column) {
        self.board = board; self.task = task; self.column = column
        let span = board.schedule.dates[task.id]!
        let date = column == .actual ? (task.actual ?? span.end) : (column == .end ? span.end:span.start)
        grid = MonthGrid(Rect(x:8,y:102,width:336,height:281),day:date,calendar:task.calendar(board.plan.calendar))
        super.init(nibName:nil,bundle:nil)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func loadView() {
        view = NSView(frame:Rect(x:0,y:0,width:352,height:427))
        view.addSubview(grid)
        heading.stringValue = "\(column.label)  ·  "+task.title
        heading.frame = Rect(x:16,y:392,width:318,height:21)
        heading.font = .systemFont(ofSize:13,weight:.semibold)
        heading.toolTip = heading.stringValue
        if column == .start || column == .end && task.duration == 0 {
            heading.frame.size.width = 152
            mode.frame = Rect(x:170,y:388,width:169,height:29)
            mode.addItem(withTitle:"最早开始日")
            for link in task.links {
                mode.addItem(withTitle:"随前置  \(board.numbers.row(link.id))\(link.type.rawValue) 调整")
            }
            mode.selectItem(at:task.defaultDateMode); mode.target = self; mode.action = #selector(preview)
            view.addSubview(mode)
        } else if column == .end {
            heading.frame.size.width = 152
            mode.frame = Rect(x:170,y:388,width:169,height:29)
            mode.addItems(withTitles:["改工期","整体移动"])
            mode.target = self; mode.action = #selector(preview); view.addSubview(mode)
        }
        message.frame = Rect(x:16,y:73,width:321,height:21)
        impact.frame = Rect(x:16,y:49,width:321,height:21)
        for field in [heading,message,impact] {
            field.lineBreakMode = .byTruncatingTail; view.addSubview(field)
        }
        message.font = .systemFont(ofSize:12.5,weight:.medium)
        impact.font = .systemFont(ofSize:11.5); impact.textColor = .secondaryLabelColor
        // Keep the primary actions in place when the date or scheduling mode changes.
        let inset:CGFloat = 12, gap:CGFloat = 8
        var left = inset
        if column == .actual && task.actual != nil || (column == .start || column == .end && task.duration == 0) && (task.start != nil || task.unscheduled == true || task.fixed != nil) {
            let clear = NSButton(title:column == .actual ? "清除实际日期":"恢复自动",target:self,action:#selector(clearDate))
            clear.frame = Rect(x:left,y:10,width:column == .actual ? 116:88,height:32)
            view.addSubview(clear)
            left = clear.frame.maxX+gap
        }
        if column != .actual {
            let pending = NSButton(title:"待排",target:self,action:#selector(unschedule))
            pending.frame = Rect(x:left,y:10,width:56,height:32)
            view.addSubview(pending)
        }
        accept.frame = Rect(x:view.bounds.width-inset-96,y:10,width:96,height:32)
        let cancel = NSButton(title:"取消",target:self,action:#selector(close))
        cancel.frame = Rect(x:accept.frame.minX-gap-60,y:10,width:60,height:32)
        cancel.keyEquivalent = "\u{1b}"
        view.addSubview(cancel)
        accept.bezelStyle = .rounded; accept.keyEquivalent = "\r"; accept.target = self; accept.action = #selector(apply)
        view.addSubview(accept)
        grid.change = { [weak self] in self?.preview() }
        grid.done = { [weak self] in self?.apply() }
        grid.dismiss = { [weak self] in self?.close() }
    }
    func show(_ rect:Rect) {
        popover.contentViewController = self; popover.delegate = self
        popover.animates = false; popover.behavior = .transient
        popover.show(relativeTo:rect,of:board,preferredEdge:.maxY)
        grid.window?.makeFirstResponder(grid)
        preview()
    }
    @objc func preview() {
        let calendar = grid.calendar, day = grid.selected
        let selection = mode.indexOfSelectedItem
        board.clearPreview(); proposal = nil
        message.textColor = .labelColor; accept.title = "应用"; accept.isEnabled = false
        impact.stringValue = ""
        defer { message.toolTip = message.stringValue; impact.toolTip = impact.stringValue }
        if column != .actual && !calendar.works(day) {
            message.stringValue = "\(day)    ·    "+calendar.reason(day)
            message.textColor = Ink.warn
            let right = try? calendar.shift(day,by:0)
            impact.stringValue = "仅此任务补班、全项目补班或顺延至 "+(right?.description ?? "工作日")
            proposal = board.dateFields(task,column,day,mode:selection)
            accept.title = "选择安排"; accept.isEnabled = true
            return
        }
        let fields = board.dateFields(task,column,day,mode:selection)
        board.updatePreview(task.id,fields:fields)
        guard let updated = board.proposed,let after = board.projectedSchedule,let span = after.dates[task.id] else {
            message.stringValue = board.previewText; message.textColor = Ink.risk; return
        }
        if column != .actual,let pending = after.pendingLabel(task.id) {
            message.stringValue = pending+" · 请先为前置任务安排日期。"
            message.textColor = Ink.warn
            return
        }
        if column != .actual && (column == .start ? span.start:span.end) != day {
            let causes = (after.driving[task.id] ?? []).map { "第 \(after.outline.row($0)) 行" }
            let reason = causes.isEmpty ? "项目起点或最早日期":"前置 "+causes.joined(separator:"、")
            message.stringValue = "受\(reason)限制，最早 \(span.start)"
            if fields["start"] != nil { proposal = fields; accept.title = "查看方案"; accept.isEnabled = true }
            message.textColor = Ink.warn; impact.stringValue = "请调整目标日期或选择对应的前置关系"
            return
        }
        if column == .actual {
            message.stringValue = "实际完工 \(day)   ·   进度设为 100%"
            impact.stringValue = "原计划 \(span.end)   ·   预计交付 \(after.forecastEnd)"
        } else {
            if selection>0 && (column == .start || task.duration==0) {
                let link = updated.links[selection-1]
                let old = task.links[selection-1]
                let number = board.numbers.row(link.id)
                let change = "\(Link(id:number,type:old.type,lag:old.lag,sameTime:old.sameTime)) → \(Link(id:number,type:link.type,lag:link.lag,sameTime:link.sameTime))"
                message.stringValue = "\(day)    ·    \(change)"
                if link.lag<0 && link != old { message.textColor = Ink.warn; accept.title = "允许提前" }
            } else if column == .end && task.duration>0 {
                message.stringValue = selection==1 ? "整体移动至 \(span.start.short)–\(span.end.short)  ·  工期不变":"\(day)   ·   工期 \(updated.duration) 天" + (updated.start != task.start ? "   ·   固定最早日 \(span.start.short)":"")
            } else { message.stringValue = "最早 \(day)    ·    保留已有前置关系" }
            let followers = board.projected.keys.filter { $0 != task.id }.count
            impact.stringValue = "联动 \(followers) 项   ·   交付 \(board.schedule.end) → \(after.end)"
        }
        proposal = fields; accept.isEnabled = updated != task
    }
    @objc func unschedule() {
        close(); board.app.change("update",id:task.id,fields:["start":"pending"])
    }
    @objc func clearDate() {
        let fields = column == .actual ? ["actual":""]:["start":""]
        close()
        board.app.change("update",id:task.id,fields:fields)
    }
    @objc func apply() {
        guard let proposal,accept.isEnabled else { return }
        close()
        board.app.change("update",id:task.id,fields:proposal)
    }
    @objc func close() { popover.close() }
    func popoverDidClose(_ notification:Notification) {
        popover.contentViewController = nil
        board.clearPreview(); board.datePicker = nil
        if board.editor == nil { board.window?.makeFirstResponder(board) }
    }
}
