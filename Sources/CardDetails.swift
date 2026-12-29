import Cocoa

extension KanbanView {
    func editDetails(_ task:Task?,in lane:KanbanLane = .todo,prefill:Fields = [:],position:CardWorkspace.Position? = nil) {
        let usesDraft = quickPanel?.usesDraft == true
        closeQuick(); activePopover?.close()
        let current = prefill["status"] ?? task?.cardStatus ?? lane.rawValue
        let states = app.plan.cardColumns("status").filter {
            ($0.enabled || $0.key == current) && (task?.progress != 100 || KanbanLane(rawValue:$0.key) != nil)
        }
        let column = cardField?.kind == .single ? cardField:nil
        let height:CGFloat = column == nil ? 456:515
        let f = Form(task.map { "卡片详情 · #\($0.id)" } ?? "新增卡片",height,width:508,accept:task == nil ? "添加":"保存")
        defer { f.dispose() }
        let title = f.input("任务名称",prefill["title"] ?? task?.title ?? "",22,14,464,placeholder:"例如，确认样机试用反馈")
        let owner = f.input("负责人",prefill["owner"] ?? task?.owner ?? "",22,72,224,placeholder:"用顿号分隔多人")
        let phase = f.input(fieldName("phase"),prefill["phase"] ?? task?.phase ?? "",261,72,225,placeholder:"可稍后安排")
        phase.isEnabled = task?.parentId == nil
        phase.toolTip = phase.isEnabled ? nil:"子任务沿用父任务的迭代或阶段"
        f.caption("状态",22,130,215)
        let status = f.pick(states.map(\.title),19,149,231)
        status.selectItem(at:states.firstIndex { $0.key == current } ?? 0)
        let baseProgress = task.map { $0.unknownProgress ? "":String($0.progress) } ?? (lane == .done ? "100":lane == .doing ? "":"0")
        let progress = f.input("进度 (%)",prefill["progress"] ?? baseProgress,261,130,88,placeholder:"待估")
        f.caption("优先级",365,130,116)
        let priorities = app.plan.cardColumns("priority")
        let priority = f.pick(priorities.map(\.title),362,149,128)
        priority.selectItem(at:priorities.firstIndex { $0.key == (prefill["priority"] ?? task?.priority ?? "") }!)
        let due = f.input("目标交期 · 不改排期",prefill["due"] ?? task?.due?.description ?? "",22,188,224,placeholder:"YYYY-MM-DD")
        let blocked = f.input("受阻原因",prefill["blocked"] ?? task?.blocked ?? "",261,188,225,placeholder:"清空解除受阻")
        var custom:NSPopUpButton?, options = [CardColumn]()
        if let column {
            let value = prefill[column.id] ?? task?.values?[column.id]?.first ?? ""
            options = app.plan.cardColumns(column.id).filter { $0.enabled || $0.key == value }
            f.caption(column.name,22,246,454)
            custom = f.pick(options.map(\.title),19,265,471)
            custom?.selectItem(at:options.firstIndex { $0.key == value } ?? options.count-1)
        }
        f.caption("备注",22,height-210,457)
        let sc = NSScrollView(frame:Rect(x:22,y:height-189,width:464,height:103))
        sc.hasVerticalScroller = true; sc.borderType = .bezelBorder
        let note = NSTextView(frame:Rect(origin:.zero,size:sc.contentSize))
        note.isRichText = false; note.isVerticallyResizable = true; note.isHorizontallyResizable = false
        note.autoresizingMask = [.width]; note.textContainer?.widthTracksTextView = true
        note.font = .systemFont(ofSize:13); note.string = prefill["note"] ?? task?.note ?? ""
        note.allowsUndo = true; sc.documentView = note; f.addSubview(sc)
        let hint = f.caption("",22,height-79,464,hint:true)
        let closing = { states[status.indexOfSelectedItem].key == KanbanLane.done.rawValue }
        var deleting = false
        if task != nil {
            f.button("删除卡片",18,height-46,94) {
                deleting = true
                NSApp.stopModal(withCode:.cancel)
            }.contentTintColor = Ink.risk
        }
        var previousProgress = baseProgress
        let checks = task.map(board.progressChecks)
        f.textChanged = { [weak f] in
            let raw = progress.cardProgressInput
            let amount = Int(raw)
            let valid = progress.stringValue.clean.isEmpty || (0...100).contains(amount ?? -1)
            if progress.stringValue != previousProgress,valid {
                previousProgress = progress.stringValue
                let name = (amount == 100 ? KanbanLane.done:amount == 0 ? .todo:.doing).rawValue
                let builtin = KanbanLane(rawValue:states[status.indexOfSelectedItem].key) != nil
                if (amount == 100 || builtin),let i = states.firstIndex(where:{ $0.key == name }) { status.selectItem(at:i) }
            }
            let validDay = due.stringValue.clean.isEmpty || (try? Day(due.stringValue)) != nil
            let blocker = task.flatMap { self.constraint($0,status:states[status.indexOfSelectedItem].key,progress:amount) }
            blocked.isEnabled = !closing()
            if !valid { hint.stringValue = "进度填写 0 到 100 的整数，或留空表示待估。" }
            else if !validDay { hint.stringValue = "交期请填完整日期，例如 \(Day.today)。" }
            else if let blocker { hint.stringValue = blocker.reason }
            else if closing() && !blocked.stringValue.clean.isEmpty { hint.stringValue = "保存后会解除受阻。" }
            else if !closing(),let d = task?.actual { hint.stringValue = "重开时需要确认清除实际完工日 \(d)。" }
            else if let info = checks?.progressConflict ?? checks?.progressTimingNote { hint.stringValue = info }
            else { hint.stringValue = "" }
            hint.toolTip = hint.stringValue
            hint.textColor = valid && validDay && blocker == nil ? Ink.warn:Ink.risk
            f?.ok.isEnabled = valid && validDay && blocker == nil && !title.stringValue.clean.isEmpty
        }
        f.onChange(status) { [weak f] in
            let choice = states[status.indexOfSelectedItem].key
            if let lane = KanbanLane(rawValue:choice) {
                switch lane {
                case .done: progress.stringValue = "100"
                case .todo: progress.stringValue = "0"
                case .doing:
                    if !((1...99).contains(progress.integerValue)) { progress.stringValue = "" }
                }
            } else if progress.integerValue == 100 { progress.stringValue = "" }
            previousProgress = progress.stringValue
            f?.textChanged?()
        }
        for field in [title,owner,phase,progress,due,blocked] {
            f.onChange(field) { [weak f] in f?.ok.performClick(nil) }
        }
        f.textChanged?()
        while f.run() {
            var edits = prefill
            let selectedStatus = states[status.indexOfSelectedItem].key
            let selectedPriority = priorities[priority.indexOfSelectedItem].key
            edits["title"] = title.stringValue.clean
            edits["owner"] = owner.stringValue
            edits["phase"] = phase.stringValue
            edits["note"] = note.string
            edits["due"] = due.stringValue.clean
            edits["blocked"] = closing() ? "":blocked.stringValue
            edits["priority"] = selectedPriority
            if let custom,let column { edits[column.id] = options[custom.indexOfSelectedItem].key }
            if selectedStatus != task?.cardStatus { edits["status"] = selectedStatus }
            let value = progress.cardProgressInput
            edits["progress"] = nil
            if value != baseProgress {
                edits["progress"] = value.isEmpty ? "0":value
                if value.isEmpty && selectedStatus == KanbanLane.doing.rawValue { edits["status"] = selectedStatus }
            }
            if commit(task,to:task?.kanbanLane ?? lane,fields:edits,position:position) {
                if usesDraft { cardDraft = nil }
                break
            }
        }
        window?.makeFirstResponder(board)
        if deleting,let task {
            board.select(task.id,reveal:false)
            app.remove()
        }
    }
}
