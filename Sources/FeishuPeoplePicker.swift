import Cocoa

// The table provides keyboard navigation and VoiceOver selection. All identity
// information comes from the app's own signed-in directory, never from task notes.
final class FeishuPersonCell:NSTableCellView {
    var person:FeishuCandidate!
    override var isFlipped:Bool { true }

    override func draw(_ dirtyRect:NSRect) {
        let selected = (superview as? NSTableRowView)?.isSelected == true
        box(bounds,selected ? Ink.focus:Ink.paper)
        let avatar = Rect(x:14,y:14,width:38,height:38)
        box(avatar,selected ? Ink.primary:Ink.stage,19)
        label(String(person.name.suffix(2)),avatar,12,selected ? .white:Ink.blue,.semibold,.center)
        let nameWidth = min(136,ceil((person.name as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:14,weight:.semibold)]).width)+3)
        label(person.name,Rect(x:65,y:10,width:nameWidth,height:23),14,Ink.text,.semibold)
        let x = 75+nameWidth
        label(person.department.isEmpty ? "部门未公开":person.department,
              Rect(x:x,y:10,width:bounds.width-x-52,height:23),13,selected ? Ink.blue:Ink.text,.medium)
        label(person.detail,Rect(x:65,y:34,width:bounds.width-117,height:20),12,Ink.sub)
        if selected {
            box(Rect(x:bounds.maxX-34,y:24,width:18,height:18),Ink.blue,9)
            icon("checkmark",bounds.maxX-25,33,11,Ink.paper)
        } else { icon("circle",bounds.maxX-25,33,17,Ink.line) }
        line(65,bounds.maxY-0.5,bounds.maxX-15,bounds.maxY-0.5,Ink.grid)
    }
}

final class FeishuPeoplePicker:NSObject,NSTableViewDataSource,NSTableViewDelegate {
    let form:Form
    let table = NSTableView()
    let scope:NSPopUpButton
    let match:FeishuNameMatch
    private let summary:NSTextField
    private var reset:NSButton!
    private var selecting = false
    private(set) var choice:FeishuPersonChoice?

    init(_ match:FeishuNameMatch,project:String,review:Bool = false,step:Int = 1,count:Int = 1) {
        self.match = match
        choice = match.expired ? nil:match.saved
        let h = CGFloat(min(5,match.candidates.count))*66+2
        let title = review ? "管理同名责任人":"选择飞书责任人"
        let accept = step < count ? "下一位":(review ? "保存选择":"确认并同步")
        let f = Form(title+(count > 1 ? "   \(step) / \(count)":""),h+189,width:622,accept:accept)
        form = f
        let heading = f.caption("为「\(match.name)」选择飞书账号",21,14,337)
        heading.font = .systemFont(ofSize:16,weight:.semibold)
        heading.toolTip = heading.stringValue
        let context = f.caption(project,22,39,334,hint:true)
        context.toolTip = project
        scope = f.pick([],361,21,243)
        scope.setAccessibilityLabel("指定责任人的任务范围")
        scope.addItem(withTitle:"全部 \(match.tasks.count) 项任务")
        if match.tasks.count>1 {
            scope.menu?.addItem(.separator())
            for row in match.tasks {
                let text = "\(row.row)  \(row.title)"
                scope.addItem(withTitle:text)
                scope.lastItem?.toolTip = text
            }
        }
        let scroll = NSScrollView(frame:Rect(x:20,y:74,width:582,height:h))
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.backgroundColor = Ink.paper
        scroll.documentView = table
        table.headerView = nil
        table.style = .plain
        table.rowHeight = 66; table.intercellSpacing = .zero
        table.backgroundColor = Ink.paper
        table.selectionHighlightStyle = .none
        table.allowsMultipleSelection = false
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        let column = NSTableColumn(identifier:NSUserInterfaceItemIdentifier("person"))
        column.resizingMask = .autoresizingMask
        column.width = scroll.contentSize.width
        table.addTableColumn(column)
        table.setAccessibilityLabel("飞书候选人，\(match.name)，共 \(match.candidates.count) 位")
        f.addSubview(scroll)
        summary = f.caption("",22,h+83,578)
        let note = f.caption("",22,h+106,578,hint:true)
        note.stringValue = review ? "保存在本机，限当前项目和飞书账号。下次同步时更新云表。":
            "同步成功后本项目会记住选择。右键云朵可改选，暂不指定会保留原人员和待匹配姓名。"
        super.init()
        reset = f.button("跟随默认",133,h+143,100) { [weak self] in
            guard let self,let key = self.taskKey else { return }
            self.choice?.exceptions[key] = nil
            self.displayScope()
        }
        f.button(review && match.saved != nil ? "忘记选择":"暂不指定",18,h+143,105) { [weak self] in
            self?.choice = nil
            NSApp.stopModal(withCode:.OK)
        }
        f.onChange(scope) { [weak self] in self?.displayScope() }
        f.first = table
        table.dataSource = self; table.delegate = self
        table.reloadData()
        displayScope()
    }

    private var taskKey:String? {
        let index = scope.indexOfSelectedItem-2
        return match.tasks.indices.contains(index) ? match.tasks[index].key:nil
    }

    private func displayScope() {
        selecting = true
        let id = taskKey.flatMap { choice?.person(for:$0) } ?? choice?.id
        if let row = match.candidates.firstIndex(where:{ $0.id==id }) {
            table.selectRowIndexes(IndexSet(integer:row),byExtendingSelection:false)
            table.scrollRowToVisible(row)
        } else { table.deselectAll(nil) }
        selecting = false
        updateSummary()
    }

    private func updateSummary() {
        form.ok.isEnabled = choice != nil
        scope.isEnabled = choice != nil && match.tasks.count>1
        reset.isHidden = taskKey == nil
        reset.isEnabled = taskKey.map { choice?.exceptions[$0] != nil } ?? false
        for (i,task) in match.tasks.enumerated() where match.tasks.count>1 {
            let item = scope.item(at:i+2)
            item?.image = choice?.exceptions[task.key] == nil ? nil:NSImage(systemSymbolName:"person.crop.circle.badge.checkmark",accessibilityDescription:"单独指定")
        }
        let exceptions = match.tasks.filter { choice?.exceptions[$0.key] != nil }.count
        summary.textColor = Ink.sub
        if match.expired && choice == nil {
            summary.stringValue = "原先选定的账号已不可见，请重新确认人员。"
            summary.textColor = Ink.warn
        } else if let key = taskKey,let task = match.tasks.first(where:{ $0.key==key }) {
            summary.stringValue = (reset.isEnabled ? "已单独指定":"跟随默认")+"  ·  "+task.title
        } else if exceptions>0 {
            summary.stringValue = "\(match.tasks.count-exceptions) 项跟随默认，\(exceptions) 项单独指定。右上角可逐项查看。"
        } else if match.tasks.count == 1 {
            summary.stringValue = "对应任务  ·  "+match.tasks[0].title
        } else {
            summary.stringValue = "选一次即可应用到 \(match.tasks.count) 项任务。如有例外，可在右上角选择单项。"
        }
        if match.incomplete { summary.stringValue = "飞书仅返回部分候选。"+summary.stringValue }
        summary.toolTip = summary.stringValue
        table.enumerateAvailableRowViews { view,_ in (view.view(atColumn:0) as? NSView)?.needsDisplay = true }
    }

    func numberOfRows(in tableView:NSTableView) -> Int { match.candidates.count }
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int)->NSView? {
        let person = match.candidates[row]
        let cell = FeishuPersonCell()
        cell.person = person
        cell.toolTip = [person.name,person.department,person.detail].filter { !$0.isEmpty }.joined(separator:"\n")
        cell.setAccessibilityLabel(cell.toolTip)
        cell.setAccessibilityElement(true)
        cell.setAccessibilityRole(.staticText)
        return cell
    }
    func tableViewSelectionDidChange(_ notification:Notification) {
        guard !selecting else { return }
        let row = table.selectedRow
        guard match.candidates.indices.contains(row) else { displayScope(); return }
        let id = match.candidates[row].id
        if let key = taskKey,let current = choice {
            choice?.exceptions[key] = id == current.id ? nil:id
        } else {
            choice = FeishuPersonChoice(id:id,exceptions:choice?.exceptions.filter { $0.value != id } ?? [:])
        }
        updateSummary()
    }

    static func choose(_ groups:[FeishuNameMatch],project:String,review:Bool) -> FeishuPeopleChoices? {
        var result = FeishuPeopleChoices()
        for (index,group) in groups.enumerated() {
            let picker = FeishuPeoplePicker(group,project:project,review:review,step:index+1,count:groups.count)
            defer { picker.form.dispose() }
            guard picker.form.run() else { return nil }
            result[group.name] = picker.choice
        }
        return result
    }
}
