import Cocoa

#if APLUS_BACKGROUND_TESTS
// AppKit still routes events and renders snapshots for ordered, transparent windows.
extension NSWindow {
    func prepareForBackgroundTest() {
        alphaValue = 0
        ignoresMouseEvents = true
        animationBehavior = .none
        hasShadow = false
    }
}
#endif

final class Form: NSView, NSWindowDelegate, NSSearchFieldDelegate {
    let panel:NSPanel
    var first:NSView?
    var actions = [NSControl:()->Void]()
    var ok:NSButton!
    var cancel:NSButton!
    var textChanged:(()->Void)?
    func controlTextDidChange(_ obj:Notification) { textChanged?() }
    override var isFlipped:Bool { true }
    init(_ title:String,_ height:CGFloat,width:CGFloat = 530,accept:String = "确定",dismiss:String = "取消") {
        let rect = Rect(x:0,y:0,width:width,height:height)
        panel = NSPanel(contentRect:rect,styleMask:[.titled,.closable],backing:.buffered,defer:false)
        #if APLUS_BACKGROUND_TESTS
        panel.prepareForBackgroundTest()
        #endif
        super.init(frame:rect)
        panel.contentView = self; panel.delegate = self; panel.title = title
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = Ink.head
        let acceptWidth:CGFloat = max(88,CGFloat(accept.count)*14+32)
        ok = button(accept,width-18-acceptWidth,height-46,acceptWidth) { NSApp.stopModal(withCode:.OK) }
        ok.keyEquivalent = "\r"
        cancel = button(dismiss,ok.frame.minX-8-88,height-46,88) { NSApp.stopModal(withCode:.cancel) }
        cancel.keyEquivalent = "\u{1b}"
    }
    required init?(coder:NSCoder) { fatalError() }
    func windowShouldClose(_ sender:NSWindow) -> Bool { NSApp.stopModal(withCode:.cancel); return false }
    func run() -> Bool {
        panel.center()
        if let first { panel.initialFirstResponder = first; panel.makeFirstResponder(first) }
        let result = NSApp.runModal(for:panel)
        panel.orderOut(nil)
        return result == .OK
    }
    func dispose() { panel.delegate = nil; panel.contentView = nil; actions = [:]; textChanged = nil }
    @discardableResult
    func caption(_ title:String,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat, hint:Bool = false) -> NSTextField {
        let field = NSTextField(labelWithString:title)
        field.font = .systemFont(ofSize:hint ? 11.5 : 12.5,weight:hint ? .regular : .medium)
        field.textColor = hint ? Ink.sub : Ink.text
        field.frame = Rect(x:x,y:y,width:w,height:20)
        field.lineBreakMode = .byTruncatingTail
        addSubview(field); return field
    }
    @discardableResult
    func input(_ title:String,_ value:String,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,placeholder:String = "") -> NSTextField {
        caption(title,x,y,w)
        let field = NSTextField(string:value)
        field.placeholderString = placeholder
        field.frame = Rect(x:x,y:y+21,width:w,height:25)
        field.usesSingleLineMode = true
        field.delegate = self
        field.font = .systemFont(ofSize:13)
        field.setAccessibilityLabel(title)
        addSubview(field)
        if first == nil { first = field }
        return field
    }
    @discardableResult
    func button(_ title:String,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ block:@escaping ()->Void) -> NSButton {
        let b = NSButton(title:title,target:self,action:#selector(clicked(_:)))
        b.frame = Rect(x:x,y:y,width:w,height:32)
        b.bezelStyle = .rounded; actions[b] = block; addSubview(b)
        return b
    }
    @objc func clicked(_ button:NSControl) { actions[button]?() }
    func onChange(_ control:NSControl, _ action:@escaping ()->Void) {
        actions[control] = action
        control.target = self; control.action = #selector(clicked(_:))
    }
    func check(_ text:String,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ on:Bool) -> NSButton {
        let b = NSButton(checkboxWithTitle:text,target:nil,action:nil)
        b.frame = Rect(x:x,y:y,width:w,height:24)
        b.state = on ? .on : .off; addSubview(b); return b
    }
    func pick(_ items:[String],_ x:CGFloat,_ y:CGFloat,_ w:CGFloat) -> NSPopUpButton {
        let popup = NSPopUpButton(frame:Rect(x:x,y:y,width:w,height:28),pullsDown:false)
        popup.addItems(withTitles:items); addSubview(popup)
        return popup
    }
    func date(_ d:Day,_ x:CGFloat,_ y:CGFloat) -> NSDatePicker {
        let picker = NSDatePicker(frame:Rect(x:x,y:y,width:168,height:27))
        picker.datePickerElements = [.yearMonthDay]
        picker.datePickerStyle = .textFieldAndStepper
        picker.calendar = Calendar(identifier:.gregorian)
        picker.locale = Locale(identifier:"zh_CN")
        picker.dateValue = d.localDate
        picker.isBordered = true
        picker.drawsBackground = true
        addSubview(picker)
        return picker
    }
}

extension Planner {
    func bulkDialog(_ typed:String? = nil) {
        let form = Form("批量编辑 \(board.selection.count) 项任务",203)
        defer { form.dispose() }
        let columns:[Column] = [.owner,.phase,.progress,.duration,.start,.end,.pred,.note,.title,.status]
        form.caption("修改字段",23,17,140)
        let field = form.pick(columns.map(\.label),20,37,148)
        field.selectItem(at:columns.firstIndex(of:board.column) ?? 0)
        let value = form.input("统一填入",typed ?? "",180,17,327)
        let explanation = form.caption("",23,86,486,hint:true)
        func updateHint() {
            let column = columns[field.indexOfSelectedItem]
            explanation.textColor = Ink.sub
            if column == .pred {
                do {
                    let refs = try schedule.outline.resolve(value.stringValue)
                    explanation.stringValue = refs.isEmpty ? "前置按序号输入，例如 2FS, 4SS+1。也可使用固定 ID，例如 #19FF。" : schedule.outline.names(refs)
                } catch { explanation.stringValue = error.localizedDescription; explanation.textColor = Ink.risk }
            } else if column == .status {
                explanation.stringValue = "填写未开始、进行中或已完成，更新前会列出影响。"
            } else if column == .phase {
                explanation.stringValue = "子任务跟随父任务的阶段。单独调整时，请先将它升至顶层。"
            } else { explanation.stringValue = "日期使用 YYYY-MM-DD，进度填 0 至 100，工期按工作日计算。" }
            explanation.toolTip = explanation.stringValue
        }
        form.onChange(field,updateHint)
        form.textChanged = updateHint
        updateHint()
        form.caption("留空可清除责任人、阶段、开始限制、前置或描述。可按 ⌘Z 整批撤销。",23,111,486,hint:true)
        while form.run() {
            do {
                try board.fill(columns[field.indexOfSelectedItem],values:[value.stringValue])
                return
            } catch { problem(error) }
        }
    }
    func projectDialog() {
        let form = Form("项目设置",374)
        defer { form.dispose() }
        let name = form.input("项目名称",plan.name,23,21,484,placeholder:"例如 试产交付计划")
        form.caption("默认开始日",23,86,180)
        let start = form.date(plan.start,23,109)
        form.caption(schedule.allPending ? "日期待排，确定首项日期后显示实际起点。":"项目实际起点 \(schedule.projectStart)，跟随最早任务。",210,113,296,hint:true)
        let shift = form.input("整份平移（工作日）","",23,156,169,placeholder:"例如 +3 或 -2")
        form.caption("默认日用于自动起排，平移会同步移动手填日期。",203,183,309,hint:true)
        let initial = plan.edition ?? DeliveryEdition()
        let suffix = form.check("文件名附版本号",21,233,166,initial.enabled)
        let number = form.input("交付版号",String(initial.number),193,213,80)
        let preview = form.caption("",23,278,480,hint:true)
        func update() {
            start.isEnabled = shift.stringValue.clean.isEmpty
            number.isEnabled = suffix.state == .on
            let edition = DeliveryEdition(enabled:number.isEnabled,number:number.integerValue)
            preview.stringValue = "保存为  "+edition.name(name.stringValue.clean)+".aproj    ·    已有文件不会自动改名"
        }
        form.textChanged = update; form.onChange(suffix,update); update()
        while form.run() {
            do {
                let d = Day(local:start.dateValue)
                var p = plan
                let fields = shift.stringValue.clean.isEmpty ? ["start":d.description]:["shift":shift.stringValue.clean]
                let value = suffix.state == .on ? try integer(number.stringValue,"交付版号"):initial.number
                try require((1...999999).contains(value),"交付版号范围为 1 到 999999。")
                let edition = DeliveryEdition(enabled:suffix.state == .on,number:value)
                if edition != initial { p.edition = edition; p.enableFlexibleDates(); p.version = 5 }
                try p.change("project",fields:fields.merging(["name":name.stringValue]) { $1 })
                try apply(p)
                return
            } catch { problem(error) }
        }
    }
    func taskDialog(_ task:Task?,milestone:Bool = false) {
        if let task,schedule.isPhase(task.id) {
            board.select(task.id,.title)
            board.beginEdit()
            return
        }
        let f = Form(task == nil ? (milestone ? "新增里程碑" : "新增任务") : "任务详情   第 \(schedule.outline.row(task!.id)) 行 · 固定 ID #\(task!.id)",577)
        defer { f.dispose() }
        let title = f.input("任务名称",task?.title ?? "",23,16,484)
        let owner = f.input("责任人",task?.owner ?? "",23,77,186)
        let phase = f.input("阶段",task?.phase ?? plan.tasks.last?.phase ?? "",224,77,283,placeholder:"用 / 分级，例如 硬件 / 结构")
        if let parent = task?.parentId {
            let row = schedule.outline.row(parent)
            phase.isEnabled = false
            phase.toolTip = "随第 \(row) 行「\(plan.tasks[row-1].title)」调整阶段"
        }
        let start = f.input("最早开始日",task?.start?.description ?? "",23,137,185,placeholder:"留空自动排期")
        let duration = f.input("工期（0 为里程碑）",String(task?.duration ?? (milestone ? 0 : 1)),224,137,157)
        let progress = f.input("进度（%）",String(task?.progress ?? 0),396,137,111)
        let pred = f.input("前置任务（按序号，# 后可填固定 ID）",task.map(schedule.outline.predecessors) ?? "",23,199,484,placeholder:"例如 2FS, 4SS+1")
        let candidates = plan.tasks.filter { $0.id != task?.id }
        let pick = f.pick(["选择前置任务"] + candidates.map { "\(schedule.outline.row($0.id))   \($0.title)" },20,252,189)
        let type = f.pick(Relation.allCases.map { $0.rawValue + "  " + $0.label },215,252,177)
        let hint = f.caption("",23,289,485,hint:true)
        func showLinks() {
            do {
                let links = try schedule.outline.resolve(pred.stringValue)
                hint.stringValue = links.isEmpty ? "支持多个前置，+1 表示延后一个工作日，-1 表示提前一个工作日。" : schedule.outline.names(links)
                hint.textColor = Ink.sub
            } catch { hint.stringValue = error.localizedDescription; hint.textColor = Ink.risk }
            hint.toolTip = hint.stringValue
        }
        f.textChanged = showLinks
        showLinks()
        f.button("加入前置",400,250,112) { [self] in
            guard pick.indexOfSelectedItem > 0 else { return }
            let id = candidates[pick.indexOfSelectedItem - 1].id
            let number = schedule.outline.row(id)
            let dep = "\(number)" + Relation.allCases[type.indexOfSelectedItem].rawValue
            var deps = pred.stringValue.parts
            deps.removeAll { value in
                let fixed = value.first == "#"
                let digits = value.dropFirst(fixed ? 1 : 0).prefix(while: { $0.isNumber })
                return Int(digits) == (fixed ? id : number)
            }
            pred.stringValue = (deps + [dep]).joined(separator:", ")
            f.textChanged?()
        }
        f.caption("任务描述",23,322,475)
        let sc = NSScrollView(frame:Rect(x:23,y:345,width:484,height:73))
        sc.hasVerticalScroller = true; sc.borderType = .bezelBorder
        let note = NSTextView(frame:Rect(x:0,y:0,width:sc.contentSize.width,height:sc.contentSize.height))
        note.isRichText = false; note.isVerticallyResizable = true; note.isHorizontallyResizable = false
        note.autoresizingMask = [.width]; note.textContainer?.widthTracksTextView = true
        note.font = .systemFont(ofSize:13); note.string = task?.note ?? ""
        note.allowsUndo = true; sc.documentView = note; f.addSubview(sc)
        let remaining = f.input("还需工作日",task?.remaining.map(String.init) ?? "",23,425,126,placeholder:"可选")
        let asOf = f.input("统计日（含当日）",(task?.asOf ?? .today).description,161,425,155)
        let actual = f.input("实际完工日",task?.actual?.description ?? "",330,425,177,placeholder:"填入即标记完成")
        let scheduleHint = f.caption("",23,481,484,hint:true)
        func inputFields() -> Fields {
            var fields = ["title":title.stringValue,"owner":owner.stringValue,"phase":phase.stringValue,"start":start.stringValue,
                          "duration":duration.stringValue,"progress":progress.stringValue,"pred":pred.stringValue,"note":note.string,
                          "actual":actual.stringValue]
            if !actual.stringValue.clean.isEmpty {
                if let task,actual.stringValue == task.actual?.description,progress.stringValue != String(task.progress) {
                    fields["actual"] = nil // resolveEdits confirms clearing the date on reopen
                } else { fields["progress"] = "100" }
            }
            if fields["progress"]?.replacingOccurrences(of:"%",with:"").clean != "100" {
                fields["remaining"] = remaining.stringValue
                if !remaining.stringValue.clean.isEmpty { fields["asof"] = asOf.stringValue }
            }
            if let task {
                if progress.stringValue==String(task.progress),actual.stringValue==(task.actual?.description ?? "") { fields["progress"] = nil; fields["actual"] = nil }
                if start.stringValue==(task.start?.description ?? "") { fields["start"] = nil }
                if duration.stringValue==String(task.duration) { fields["duration"] = nil }
                if pred.stringValue==schedule.outline.predecessors(task) { fields["pred"] = nil }
            }
            return fields
        }
        func previewExecution() {
            guard task != nil || !title.stringValue.clean.isEmpty else {
                scheduleHint.stringValue = "填写剩余工期后按工作日推算完工日，实际完工日单独保留。"; return
            }
            do {
                var copy = plan
                let id = try copy.change(task == nil ? "add":"update",id:task?.id,fields:inputFields(),references:schedule.outline)!
                let after = try Schedule(copy), expected = after.dates[id]!.end
                if let pending = after.pendingLabel(id) {
                    scheduleHint.stringValue = pending+" · 日期确定后再显示完工预测。"
                    return
                }
                let predicted = after.forecast[id] ?? expected, difference = predicted-expected
                let delta = difference == 0 ? "如期":(difference>0 ? "晚":"早")+"\(abs(difference)) 天"
                let affected = plan.tasks.filter { item in
                    guard item.id != id else { return false }
                    return (after.forecast[item.id] ?? after.dates[item.id]!.end) != (schedule.forecast[item.id] ?? schedule.dates[item.id]!.end)
                }.count
                scheduleHint.stringValue = "计划 \(expected.short)  ·  \(actual.stringValue.isEmpty ? "预计":"实际") \(predicted.short) \(delta)  ·  联动 \(affected) 项  ·  预计交付 \(after.forecastEnd)"
                scheduleHint.textColor = difference>0 ? Ink.warn:Ink.sub
            } catch {
                scheduleHint.stringValue = error.localizedDescription; scheduleHint.textColor = Ink.risk
            }
            scheduleHint.toolTip = scheduleHint.stringValue
        }
        previewExecution()
        f.textChanged = { showLinks(); previewExecution() }
        while f.run() {
            if change(task == nil ? "add" : "update",id:task?.id,fields:inputFields()) { return }
        }
    }
    func calendarDialog() {
        let calendar = plan.calendar
        let f = Form("项目工作日历",547,width:830,accept:"应用日历")
        defer { f.dispose() }
        let china = f.check("中国大陆法定假期与调休（2026、2027）",21,13,315,calendar.preset == "CN")
        let weekdays = [1,2,3,4,5,6,0]
        let checks = weekdays.enumerated().map { i,n in
            f.check(["一","二","三","四","五","六","日"][i],397+CGFloat(i)*58,13,52,calendar.weekend.contains(n))
        }
        f.caption("周休",348,15,46,hint:true)
        let grid = MonthGrid(Rect(x:20,y:96,width:426,height:365),day:board.chosen.flatMap { schedule.dates[$0.id]?.start } ?? plan.start,calendar:calendar)
        grid.brush = 1; f.addSubview(grid)
        let mode = NSSegmentedControl(labels:["设为工作日","设为休息日","还原默认"],trackingMode:.selectOne,target:nil,action:nil)
        mode.frame = Rect(x:18,y:52,width:430,height:32); mode.selectedSegment = 1
        f.addSubview(mode)
        f.onChange(mode) { grid.brush = mode.selectedSegment }
        f.caption("点击单日或拖过连续多日。还原只移除自定义例外。",23,467,430,hint:true)
        let impact = f.caption("",467,57,343)
        let note = f.caption("",467,82,340,hint:true)
        let list = DataGrid(f,Rect(x:465,y:113,width:344,height:348),label:"日历调整影响")
        let detail = f.caption("",467,467,343,hint:true)
        f.caption("自定义设置优先，预设年份以外按每周规则计算。",23,506,485,hint:true)
        var next:Plan?
        func preview() {
            var copy = plan
            grid.calendar.preset = china.state == .on ? "CN":"none"
            grid.calendar.weekend = zip(weekdays,checks).compactMap { $0.1.state == .on ? $0.0:nil }.sorted()
            grid.needsDisplay = true
            copy.calendar = grid.calendar
            detail.stringValue = "自定义补班 \(copy.calendar.workdays.count) 天    ·    休息 \(copy.calendar.holidays.count) 天"
            do {
                let updated = try Schedule(copy)
                let delta = try Impact(plan,copy,after:updated,before:schedule)
                impact.stringValue = "\(delta.shifted.count) 项日期变化    ·    交付 \(updated.end)"
                impact.textColor = delta.days>0 ? Ink.warn:Ink.text
                note.stringValue = delta.delivery
                list.display([("任务",137),("原结束",93),("新结束",93)],delta.shifted.map { [$0.title,$0.before.end.description,$0.after.end.description] })
                list.toolTip = delta.shifted.map { "\($0.title)  \($0.before.start) 至 \($0.before.end) → \($0.after.start) 至 \($0.after.end)" }.joined(separator:"\n")
                f.ok.isEnabled = copy.calendar != calendar
                next = copy
            } catch {
                next = nil; f.ok.isEnabled = false
                impact.stringValue = error.localizedDescription; impact.textColor = Ink.risk; note.stringValue = ""
                list.display([],[])
            }
        }
        grid.change = preview
        defer { grid.change = nil }
        for check in checks+[china] { f.onChange(check,preview) }
        preview()
        if f.run(),let next { do { try apply(next) } catch { problem(error) } }
    }
    func newPhase() {
        let form = Form("新增阶段",213,width:412,accept:"创建阶段")
        defer { form.dispose() }
        let phase = form.input("阶段名称","",22,16,368,placeholder:"例如 样机验证")
        let first = form.input("第一项任务","",22,73,368,placeholder:"例如 确认测试清单")
        form.caption("在计划末尾创建。阶段自动汇总组内任务，不占任务编号。",22,131,368,hint:true)
        form.textChanged = {
            form.ok.isEnabled = phase.stringValue.contains { !$0.isWhitespace && $0 != "/" && $0 != "／" } && !first.stringValue.clean.isEmpty
        }
        form.textChanged?()
        guard form.run() else { return }
        let name = phase.stringValue.clean
        if change("add",fields:["title":first.stringValue.clean,"phase":name]) {
            board.flash("已新增阶段「\(name)」。可继续添加任务，或把任务拖入阶段。")
        }
    }
    func changeLevel(nest:Bool) {
        guard !board.selection.isEmpty else { board.flash("请先选择任务"); return }
        let block = schedule.outline.block(board.selection,bridging:board.hiddenCompleted)
        guard block.roots.allSatisfy({ plan.tasks[$0].parentId == nil }) else {
            board.flash("请选择顶层任务来调整阶段，子任务随父任务一起移动")
            return
        }
        var name = ""
        if nest {
            let form = Form("将 \(block.indices.count) 项任务编入新阶段",148,accept:"编入")
            defer { form.dispose() }
            let field = form.input("阶段名称","",23,18,484,placeholder:"已有阶段会保留，新阶段建在其下")
            guard form.run(),!field.stringValue.clean.isEmpty else { return }
            name = field.stringValue.clean
        }
        var copy = plan
        for i in block.indices {
            var path = copy.tasks[i].phases
            if nest { path.append(name) } else if !path.isEmpty { path.removeLast() }
            copy.tasks[i].phase = path.joined(separator:" / ")
        }
        do { try apply(copy) } catch { problem(error) }
    }
    func renameGroup(_ g:Group) {
        let f = Form("编辑阶段",146)
        defer { f.dispose() }
        let name = f.input("阶段名称（留空取消此级，斜杠分隔子阶段）",g.name,23,19,484)
        if f.run() {
            if name.stringValue.clean.trimmingCharacters(in:CharacterSet(charactersIn:"/／ ")).isEmpty {
                let target = PhaseSelection(first:g.key.first,depth:g.key.depth,name:g.name,range:g.range,span:g.summary.span)
                board.dissolvePhase(target)
                return
            }
            var copy = plan
            for i in g.range {
                var path = copy.tasks[i].phases
                path[g.key.depth] = name.stringValue.clean
                copy.tasks[i].phase = path.filter { !$0.isEmpty }.joined(separator:" / ")
            }
            do { try apply(copy) } catch { problem(error) }
        }
    }
}
