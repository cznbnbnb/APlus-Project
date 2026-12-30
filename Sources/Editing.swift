import Cocoa

// Keep paste local to the provisional title field, including the Edit menu and ⌘V.
final class DraftCell:NSTextFieldCell {
    private let input = DraftEditor()
    override func fieldEditor(for controlView:NSView) -> NSTextView? {
        input.board = controlView.superview as? Board
        input.isFieldEditor = true
        return input
    }
}
final class DraftEditor:NSTextView {
    weak var board:Board?
    override func readSelection(from pasteboard:NSPasteboard,type:NSPasteboard.PasteboardType) -> Bool {
        if let board,board.draftBase != nil,string.clean.isEmpty,
           let text = pasteboard.string(forType:.string),text.contains(where:\.isNewline) {
            if text.split(whereSeparator:\.isNewline).contains(where:{ $0.first?.isWhitespace == true }),
               !text.split(whereSeparator:\.isNewline).contains(where:{ $0.drop(while:\.isWhitespace).contains("\t") }) {
                board.pasteOutline(text); return true
            }
            if text.contains("\t") {
                board.flash("此处请粘贴一列任务名，多列数据请用 ⌥⌘V 导入")
                return false
            }
            let names = text.split(whereSeparator:\.isNewline).map { String($0).clean }.filter { !$0.isEmpty }
            return names.isEmpty || board.finishEdit(pasting:names)
        }
        return super.readSelection(from:pasteboard,type:type)
    }
}

extension Board {
    func positionSearch() {
        if bounds.width<620 {
            search?.frame = Rect(x:150,y:15,width:bounds.width-342,height:28)
            return
        }
        let compact = bounds.width<1080
        search?.frame = Rect(x:bounds.width - (compact ? 400:528),y:15,width:compact ? 132:193,height:28)
    }
    func find() {
        if search == nil {
            let field = NSSearchField()
            field.placeholderString = "任务、责任人、序号或 #ID"
            field.delegate = self
            field.sendsSearchStringImmediately = true
            field.target = self
            field.action = #selector(searchChanged(_:))
            addSubview(field)
            search = field; positionSearch(); needsDisplay = true
        }
        window?.makeFirstResponder(search)
        if let search { search.currentEditor()?.selectedRange = NSRange(location:0,length:search.stringValue.utf16.count) }
    }
    @objc func searchChanged(_ sender:NSSearchField) {
        retained = nil
        query = sender.stringValue.clean
        scrollY = 0; refresh()
    }
    func selectFirstMatch() {
        window?.makeFirstResponder(self)
        if let id = browsing ? indices.min(by:{ $0.value<$1.value })?.key:filterHits.first { select(id) }
    }
    func clearFilter() {
        lens = nil; lensOrigin = nil; previousLens = nil
        search?.removeFromSuperview(); search = nil
        filter = ""; query = ""; refresh()
    }
    // A timeline has no visible cells. Anchor the inline editor and its
    // popovers to the task's bar, including the empty row of a new task.
    func timelineEditFrame(_ row:Int) -> Rect {
        let w = min(390,max(1,chartWidth-20))
        var left:CGFloat = 10
        if let stage = phaseAt(row) {
            if let span = stage.span { left = max(left,min(chartWidth-w-10,phaseRect(span,row).minX)) }
        } else if case .task(let index) = rows[row],!schedule.pending.contains(plan.tasks[index].id) {
            let bar = barRect(plan.tasks[index],row)
            left = max(left,min(chartWidth-w-10,bar.minX))
        }
        return Rect(x:left,y:y(row),width:w,height:rowH)
    }
    func positionEditor() {
        guard let editor, let id = editingID, let i = indices[id] else { return }
        if timelineOnly {
            let anchor = timelineEditFrame(i)
            editor.frame = Rect(x:anchor.minX,y:anchor.midY-min(26,rowH)/2,width:anchor.width,height:min(26,rowH))
            return
        }
        let r = cell(editingColumn,i)
        if editingColumn == .pred {
            let width = min(bounds.width-32,max(r.width, min(740,bounds.width*0.66)))
            let height = min(rowH,26)
            editor.frame = Rect(x:max(12,min(bounds.width-20-width,r.minX)),y:r.midY-height/2,width:width,height:height)
            return
        }
        let minWidth:CGFloat = editingColumn.isDate ? 126 : 54
        let right = editingColumn == .title ? min(r.maxX,tableWidth) : tableWidth
        let left = editingColumn == .title ? min(right-minWidth,max(width(.id),r.minX+titleInset(schedule.outline.index[id]!)-4)) : frozen
        let w = min(right-left,max(r.width,minWidth))
        let height = min(26,rowH)
        editor.frame = Rect(x:max(left,min(r.minX,right-w)),y:r.midY-height/2,width:w,height:height)
    }
    func beginEdit(_ typed:String? = nil) {
        guard kanban == nil else { return }
        if replay != nil { takeControl() }
        guard review == nil, presentation == nil, editor == nil, let t = chosen, indices[t.id] != nil, let span = schedule.dates[t.id] else { return }
        if childSummaries[t.id] != nil,column != .id && column != .title {
            flash("阶段随子任务自动汇总，拖动阶段条可整组移动")
            return
        }
        if case .custom = column { editCustomCell(column); return }
        if column == .status { openCell(.status); return }
        if selection.count > 1 { app.bulkDialog(typed); return }
        if column == .id { column = .title }
        if typed == nil && [.note,.remaining].contains(column) { openCell(column); return }
        let c = column
        if c == .pred { hidePredecessors() }
        select(t.id,c)
        let field = NSTextField()
        if draftBase != nil { field.cell = DraftCell(textCell:"") }
        field.font = .systemFont(ofSize:12.5)
        field.isBezeled = true; field.bezelStyle = .squareBezel
        field.isEditable = true; field.isSelectable = true; field.usesSingleLineMode = true
        field.stringValue = typed ?? c.value(t,span,in:numbers,editing:true)
        if draftBase != nil { field.placeholderString = "输入任务名，↩ 继续" }
        if [.start,.end].contains(c),let pending = schedule.pendingLabel(t.id) {
            if typed == nil { field.stringValue = "" }
            field.placeholderString = pending
        } else if c == .start { field.placeholderString = "自动 · \(span.start.short)" }
        if c == .progress,t.unknownProgress,typed == nil { field.stringValue = ""; field.placeholderString = "待估" }
        if c == .pred { field.placeholderString = "输入名称、序号或 #ID，逗号分隔"; field.cell?.isScrollable = true }
        field.alignment = [.title,.note,.phase,.pred].contains(c) ? .left : .center
        field.lineBreakMode = .byClipping
        field.delegate = self
        editor = field; editingID = t.id; editingColumn = c
        addSubview(field); positionEditor()
        window?.makeFirstResponder(field)
        if typed == nil { field.currentEditor()?.selectedRange = NSRange(location:0,length:field.stringValue.utf16.count) }
        else { field.currentEditor()?.selectedRange = NSRange(location:field.stringValue.utf16.count,length:0) }
        needsDisplay = true
        if let typed {
            app.rememberSession()
            updateEntry(typed,id:t.id)
        }
    }
    func controlTextDidChange(_ notification:Notification) {
        if let input = notification.object as? NSTextField,input === editor,let id = editingID {
            app.rememberSession()
            if (input.currentEditor() as? NSTextView)?.hasMarkedText() != true { updateEntry(input.stringValue,id:id) }
        }
    }
    @discardableResult
    func finishEdit(cancel:Bool = false,pasting names:[String] = [],accepting fields:Fields? = nil) -> Bool {
        if let kanban,kanban.quickPanel != nil || kanban.pair != nil {
            if cancel {
                kanban.closeQuick()
                return kanban.pair?.finishEditing(cancel:true) ?? true
            } else if !kanban.finishQuick() { return false }
        }
        guard let field = editor, let id = editingID else { return true }
        defer { app.rememberSession(); app.scheduleRefresh() }
        let c = editingColumn
        defer {
            if c == .pred,!cancel,selected == id,column == .pred,editor == nil {
                showPredecessors = true; needsDisplay = true
            }
        }
        var text = field.currentEditor()?.string ?? field.stringValue
        var changes = fields
        if !cancel,[.start,.end].contains(c),let task = chosen,let day = try? Day(inputValue(text,id:id,column:c)),
           text != c.value(task,schedule.dates[id]!,in:numbers,editing:true) {
            changes = dateFields(task,c,day)
        }
        if !cancel,c == .pred,let links = try? numbers.resolve(text) {
            let cycle = numbers.cycle(adding:links,to:id)
            if !cycle.isEmpty {
                describeCycle(cycle,adding:links,in:numbers)
                window?.makeFirstResponder(field)
                return false
            }
        }
        clearPreview(); hints = []; hintFrames = []
        editor = nil; editingID = nil; field.delegate = nil
        field.removeFromSuperview()
        window?.makeFirstResponder(self)
        needsDisplay = true
        if let base = draftBase {
            let pending = plan, pendingSchedule = schedule, origin = draftOrigin
            draftBase = nil; draftOrigin = nil; app.plan = base; app.schedule = draftSchedule!; draftSchedule = nil
            if let origin { restore(origin) } else { refresh() }
            guard !cancel, !text.clean.isEmpty || !names.isEmpty else { return true }
            do {
                var draft = pending
                try draft.change("update",id:id,fields:fields ?? ["title":names.first ?? text])
                if names.count > 1 {
                    let index = try draft.index(id), seed = draft.tasks[index]
                    try require(names.count <= 20000-base.tasks.count && draft.nextId < Int.max-names.count,"粘贴后超出任务数量上限。")
                    let more = names.dropFirst().enumerated().map { offset,name -> Task in
                        var item = seed
                        item.id = draft.nextId+offset
                        item.title = name
                        return item
                    }
                    draft.tasks.insert(contentsOf:more,at:index+1)
                    draft.nextId += more.count
                }
                try app.apply(draft)
                if !query.isEmpty || !filter.isEmpty { clearFilter() }
                let savedID = plan.nextId-max(1,names.count)
                revealTask(savedID); select(savedID)
                if names.count > 1 {
                    let last = savedID+names.count-1
                    select(last,.title,extend:true)
                    flash("已就地插入 \(names.count) 项任务，可按 ⌘Z 整批撤销")
                }
                return true
            } catch {
                app.problem(error)
                draftBase = base; draftOrigin = origin; draftSchedule = app.schedule
                app.plan = pending; app.schedule = pendingSchedule
                clearFilter(); revealTask(id); select(id); beginEdit(text)
                return false
            }
        }
        if cancel { return true }
        guard let idx = try? plan.index(id), let span = schedule.dates[id] else { return false }
        if text.isEmpty,fields==nil,([.start,.end].contains(c) && schedule.pending.contains(id) || c == .progress && plan.tasks[idx].unknownProgress) { return true }
        let old = c.value(plan.tasks[idx],span,in:numbers,editing:true)
        if old == text && fields == nil && !(c == .progress && plan.tasks[idx].unknownProgress) && !([.start,.end].contains(c) && schedule.pending.contains(id)) { return true }
        text = inputValue(text,id:id,column:c)
        if c != .pred,let changes,!confirmInterval(plan.tasks[idx],changes) { return false }
        if app.change("update",id:id,fields:changes ?? [c.key:text]) { return true }
        select(id,c); beginEdit(text); return false
    }
    func controlTextDidEndEditing(_ obj:Notification) {
        if let field = obj.object as? NSTextField, field === editor { finishEdit() }
    }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy selector:Selector) -> Bool {
        if control === search {
            if selector == #selector(NSResponder.cancelOperation(_:)) {
                clearFilter(); window?.makeFirstResponder(self); return true
            }
            if selector == #selector(NSResponder.insertNewline(_:)) {
                selectFirstMatch()
                return true
            }
            return false
        }
        if textView.hasMarkedText() { return false }
        if selector == #selector(NSResponder.cancelOperation(_:)) { finishEdit(cancel:true); return true }
        let tab = selector == #selector(NSResponder.insertTab(_:)), back = selector == #selector(NSResponder.insertBacktab(_:))
        let enter = selector == #selector(NSResponder.insertNewline(_:))
        let down = selector == #selector(NSResponder.moveDown(_:)), up = selector == #selector(NSResponder.moveUp(_:))
        if hints.count>1 && (down || up) {
            hintIndex = (hintIndex+hints.count+(down ? 1:-1))%hints.count; needsDisplay = true; return true
        }
        if !hints.isEmpty && (tab || enter && editingColumn == .pred) {
            acceptHint(hintIndex)
            if enter { finishEdit() }
            return true
        }
        let left = selector == #selector(NSResponder.moveLeft(_:)) && textView.selectedRange().location == 0
        let right = selector == #selector(NSResponder.moveRight(_:)) && NSMaxRange(textView.selectedRange()) == textView.string.utf16.count
        if (right || left) && textView.selectedRange().length == 0 {
            if finishEdit() { step(row:0,col:right ? 1:-1) }
            return true
        }
        if tab || back || enter || down || up {
            let append = enter && draftBase != nil && !textView.string.clean.isEmpty
            let current = editingID
            let keep = enter && editingColumn == .pred
            let reverse = enter && NSApp.currentEvent?.modifierFlags.contains(.shift) == true
            if finishEdit() {
                if keep { return true }
                if append && !reverse { app.command("after") }
                else if selected == current {
                    if tab || back {
                        step(row:0,col:back ? -1 : 1,wrap:true)
                        if !column.opensPanel { beginEdit() }
                    }
                    else {
                        step(row:up || reverse ? -1 : 1,col:0)
                        if enter && selected != current && !column.opensPanel { beginEdit() }
                    }
                }
            }
            return true
        }
        return false
    }
    func step(row:Int,col:Int,extend:Bool = false,wrap:Bool = false) {
        let cells = columns.filter { $0 != .id }
        guard !cells.isEmpty else { return }
        var i = selected.flatMap { indices[$0] } ?? -1
        var j = (cells.firstIndex(of:column) ?? 0)+col
        var offset = row
        if !wrap && !cells.indices.contains(j) { return }
        if j < 0 { j = cells.count-1; offset = -1 }
        if j >= cells.count { j = 0; offset = 1 }
        if i < 0 { i = -1; offset = 1 }
        i += offset
        while rows.indices.contains(i) {
            if case .task(let idx) = rows[i],offset == 0 || (!extend && pairParent == nil) || !schedule.outline.hasChildren(idx) {
                select(plan.tasks[idx].id,cells[j],extend:extend); return
            }
            i += offset == 0 ? 1 : offset
        }
    }
    override func keyDown(with event:NSEvent) {
        if event.keyCode==53,shelf.press != nil || shelf.drawer != nil { shelf.close(); return }
        if let kanban { kanban.key(event); return }
        if replay != nil {
            takeControl()
            if event.keyCode == 53 { return }
        }
        pendingLink?.cancel(); dismissMarker(); idleLater()
        if relationPlan != nil {
            if event.keyCode == 53 { discardRelations() }
            else if [36,76].contains(event.keyCode) { _ = resolveRelations(apply:true) }
            else if !resolveRelations() { return } else { hidePredecessors() }
            if [53,36,76].contains(event.keyCode) { return }
        }
        if review != nil {
            if event.keyCode == 53 { finishReview(adopt:false) }
            else if (123...126).contains(event.keyCode) {
                step(row:event.keyCode==125 ? 1:(event.keyCode==126 ? -1:0),col:event.keyCode==124 ? 1:(event.keyCode==123 ? -1:0))
            }
            return
        }
        if drag != nil || panOrigin != nil {
            if event.keyCode == 53 { cancelOperation(nil) }
            return
        }
        if event.modifierFlags.contains(.command), let symbol = event.charactersIgnoringModifiers {
            let axis = event.modifierFlags.contains(.option)
            let action:String?
            switch symbol {
            case "+","=": action = axis ? "zoomIn":"pageIn"
            case "-": action = axis ? "zoomOut":"pageOut"
            case "0" where !event.modifierFlags.contains(.shift): action = axis ? "fit":"pageReset"
            case "9" where axis: action = "fitSelected"
            default: action = nil
            }
            if let action { observeAction(action,keyboard:true); app.command(action); return }
        }
        if axisFocused && gantt {
            if event.keyCode == 53 { axisFocused = false; needsDisplay = true; return }
            if [123,124].contains(event.keyCode) && event.modifierFlags.intersection([.option,.control,.command]).isEmpty {
                panTimeline((event.keyCode == 123 ? -unit:unit)*(event.modifierFlags.contains(.shift) ? 7:1))
                return
            }
            axisFocused = false
        }
        if event.modifierFlags.contains(.option),!event.modifierFlags.contains(.command) {
            switch event.keyCode {
            case 123: adjust(.outdent); return
            case 124: adjust(.indent); return
            case 125: adjust(.down); return
            case 126: adjust(.up); return
            default: break
            }
        }
        switch event.keyCode {
        case 123: step(row:0,col:-1)
        case 124: step(row:0,col:1)
        case 125: step(row:1,col:0,extend:event.modifierFlags.contains(.shift))
        case 126: step(row:-1,col:0,extend:event.modifierFlags.contains(.shift))
        case 48: step(row:0,col:event.modifierFlags.contains(.shift) ? -1 : 1,wrap:true)
        case 36,76:
            if let pickedLine { editRoute(pickedLine) }
            else if selected == nil { app.command("add") } else { openDate() }
        case 120: beginEdit() // F2 edits dates as text.
        case 49: if !event.isARepeat { observeAction("edit",keyboard:true); holdSpace() }
        case 51,117:
            if event.isARepeat { return }
            if pickedLine != nil || event.modifierFlags.contains(.command) { app.command("delete") }
            else { beginEdit("") }
        case 53: traceDay = nil; needsDisplay = true; cancelOperation(nil)
        default:
            if !event.modifierFlags.contains(.command), let text = event.characters, !text.isEmpty, selected != nil,
               !text.unicodeScalars.contains(where:{ CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .privateUse }) {
                beginEdit(text)
            } else { super.keyDown(with:event) }
        }
    }
    override func selectAll(_ sender:Any?) {
        if let kanban {
            let ids = kanban.actionIDs
            guard let first = ids.first else { return }
            kanban.canvas?.manualSelection.removeAll()
            select(first,reveal:false)
            selection = Set(ids)
            kanban.pair?.syncSelection(from:self)
            kanban.lists.forEach { $0.needsDisplay = true }
            kanban.canvas?.needsDisplay = true
            flash("已选 \(selection.count) 项，可批量调整或交给 AI。")
            return
        }
        let ids = visibleTaskIDs
        select(ids.first,column,reveal:false)
        selection = Set(ids)
        pairParent?.syncSelection(from:self)
        needsDisplay = true
    }
    func cellText(_ t:Task,_ c:Column) -> String {
        if c != .title && c != .id,let summary = childSummaries[t.id] { return summary.field(c) }
        if (c == .start || c == .end),let reason = schedule.pendingLabel(t.id) { return reason }
        if c == .progress && t.unknownProgress { return "待估" }
        if c == .status { return t.blocked == nil ? plan.statusText(t):"受阻" }
        if case .custom(let key) = c { return plan.fields?.columns.first { $0.id == key }?.display(t.values?[key] ?? []) ?? "" }
        return c.value(t,schedule.dates[t.id]!,in:numbers)
    }
    @objc func copy(_ sender:Any?) {
        guard !selection.isEmpty else { return }
        let values:[String]
        if let kanban {
            // Use the same task order as “粘贴到所选”, independent of the last table column.
            values = kanban.selectedIDs.compactMap { kanban.task($0)?.title }
            guard !values.isEmpty else { return }
        } else {
            if column == .id { copyGroup(exact:true); return }
            values = selectedTasks.map { cellText($0,column) }
        }
        cellPasteboard.clearContents()
        cellPasteboard.setString(values.joined(separator:"\n"),forType:.string)
        // Preserve blank last cells and newlines inside a single note between projects.
        cellPasteboard.setPropertyList(values,forType:.taskCells)
    }
    func pastedFields(_ value:String,into c:Column,task:Task,batch:Bool = false) throws -> Fields {
        try require(c == .title || !schedule.isPhase(task.id),"「\(task.title)」是阶段，请在子任务上修改\(c.label)。")
        let text = c == .note ? value:value.clean
        if c.isDate {
            if c != .actual && text == "待排" { return ["start":"pending"] }
            try require(text != "待确认","「待确认」由前置任务决定，请粘贴具体日期。")
            let input = inputValue(text,id:task.id,column:c)
            if let date = try? Day(input) {
                if input == cellText(task,c) { return [:] }
                // Multiple pasted rows can include the predecessor itself. Computing a lag
                // against its old dates would move the successor twice.
                return dateFields(task,c,date,mode:batch ? 0:nil)
            }
            return [c.key:input]
        }
        if c == .progress && text == "待估" { return ["status":"进行中","progress":"0"] }
        if c == .status && text == "受阻" && task.blocked != nil { return [:] }
        if c == .status,let schema = plan.fields { return ["status":schema.statusKey(forLabel:text)] }
        return [c.key:text]
    }
    @discardableResult
    func fill(_ target:Column,values:[String],skipFirst:Bool = false) throws -> Bool {
        let tasks = selectedTasks.dropFirst(skipFirst ? 1 : 0)
        try require(!tasks.isEmpty,"请先选择要修改的任务。")
        try require(target != .id,"请双击序号移动行。")
        try require(values.count == 1 || values.count == tasks.count,"选中了 \(tasks.count) 项，请粘贴一个值或 \(tasks.count) 行内容。")
        let edits = try tasks.enumerated().map { i,task in
            let value = values.count==1 ? values[0]:values[i]
            return PlanEdit(op:"update",id:task.id,fields:try pastedFields(value,into:target,task:task,batch:tasks.count>1))
        }
        guard let next = try app.resolveEdits(edits,bulk:target == .status && selection.count>1) else { return false }
        try app.apply(next.plan)
        if tasks.count>1 { flash("已更新 \(tasks.count) 项任务的\(target.label)，可按 ⌘Z 撤销") }
        return true
    }
    @objc func paste(_ sender:Any?) {
        guard review == nil && presentation == nil else { return }
        if !(sender is String),!app.showingHome,let data = cellPasteboard.data(forType:.taskGroup) {
            receiveGroup(data); return
        }
        if let kanban,!app.showingHome {
            guard let text = cellPasteboard.string(forType:.string),!text.clean.isEmpty else { flash("请先复制任务或表格。"); return }
            if !(sender is String),!text.contains("\t"),!text.clean.contains(where:\.isNewline) {
                kanban.quickAdd(in:.todo,from:kanban,rect:kanban.tools["add"]!.frame,prefill:["title":text.clean])
            } else { kanban.pasteCards(text,ids:[]) }
            return
        }
        guard let text = cellPasteboard.string(forType:.string) else {
            if app.showingHome { _ = app.alert("剪贴板里没有文本","请先从表格复制要导入的任务。") }
            else { flash("剪贴板里没有文本") }
            return
        }
        let importing = app.showingHome || sender is String
        let copied = importing ? nil:cellPasteboard.propertyList(forType:.taskCells) as? [String]
        if !importing,copied == nil,(selected == nil || column == .title),text.contains(where:\.isNewline),
           text.split(whereSeparator:\.isNewline).contains(where:{ $0.first?.isWhitespace == true }),
           !text.split(whereSeparator:\.isNewline).contains(where:{ $0.drop(while:\.isWhitespace).contains("\t") }) {
            pasteOutline(text); return
        }
        do {
            guard !importing,let task = chosen else {
                let sheet = try ImportSheet.delimited(text,name:"粘贴的计划",separator:sender is String ? nil : "\t")
                if importing || sheet.header != nil || sheet.lines.contains(where:{ $0.cells.count > 3 }) {
                    app.importDialog(clipboard:sheet)
                } else {
                    try app.acceptImport(ImportPreview(sheet,appending:plan),append:true,source:"粘贴")
                }
                return
            }
            let values:[String]
            if let copied,!copied.isEmpty {
                values = copied
            } else if text.contains("\t") || (selection.count==1 && column != .note && text.clean.contains(where:\.isNewline)) {
                let sheet = try ImportSheet.delimited(text,name:"粘贴的计划",separator:"\t")
                if sheet.header != nil { app.importDialog(clipboard:sheet) }
                else { try PasteBlock(self,sheet.lines.map(\.cells)).run() }
                return
            } else if selection.count>1 {
                var lines = text.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n").components(separatedBy:"\n")
                if lines.count > 1 && lines.last == "" { lines.removeLast() }
                values = lines
            } else { values = [text] }
            if selection.count>1 {
                try fill(column,values:values)
            } else if values.count>1 {
                try PasteBlock(self,values.map { [$0] }).run()
            } else if column != .id {
                let fields = try pastedFields(values[0],into:column,task:task)
                if !fields.isEmpty { app.change("update",id:task.id,fields:fields) }
            } else { flash("序号随行序更新，请选中需要粘贴的内容格") }
        } catch { app.problem(error) }
    }
}
