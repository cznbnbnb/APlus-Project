import Cocoa

// Row IDs and column keys are captured from the visible table. Folding or
// filtering never turns a pasted row into a write to a hidden child.
final class PasteBlock:NSObject,NSTableViewDataSource,NSTableViewDelegate,NSTextFieldDelegate {
    unowned let board:Board
    let ids:[Int]
    let columns:[Column]
    var values:[[String]]
    let table = NSTableView()
    var messages = [Int:String]()
    var edits = [PlanEdit]()
    var result:NSTextField?
    weak var ok:NSButton?

    init(_ board:Board,_ cells:[[String]]) throws {
        guard let selected = board.selected,let row = board.indices[selected],let width = cells.map(\.count).max(),width>0 else {
            throw Issue("请先点选粘贴的起始格。")
        }
        let start = board.columns.firstIndex(of:board.column) ?? 1
        let columns = board.columns.dropFirst(max(1,start)).prefix(width)
        try require(columns.count==width,"右侧可见列不足。请先显示所需列，或用 ⌥⌘V 导入新任务。")
        let ids = board.rows.enumerated().compactMap { i,item -> Int? in
            guard case .task(let j) = item,!board.schedule.outline.hasChildren(j) else { return nil }
            let id = board.plan.tasks[j].id
            if board.selection.count>1 { return board.selection.contains(id) ? id:nil }
            return i>=row ? id:nil
        }
        try require(cells.count<=ids.count,"只剩 \(ids.count) 个可见任务，粘贴需要 \(cells.count) 行。可先增加任务或用 ⌥⌘V 导入。")
        self.ids = Array(ids.prefix(cells.count))
        self.columns = Array(columns)
        self.board = board
        values = cells
        super.init()
    }
    func validate() {
        let previous = Set(messages.keys)
        edits = []; messages = [:]
        var draft = board.plan, questions = 0, reopens = 0
        for (i,row) in values.enumerated() {
            let id = ids[i], t = board.plan.tasks[board.numbers.index[id]!]
            var fields = Fields(), current = 0
            do {
                for (j,value) in row.enumerated() {
                    current = j
                    let column = columns[j]
                    let raw = value.clean
                    switch column {
                    case .progress where raw == "待估":
                        fields["status"] = "进行中"; fields["progress"] = "0"
                    case .progress: fields[column.key] = String(try importedNumber(raw,progress:true))
                    case .duration: fields[column.key] = String(try importedNumber(raw,progress:false))
                    case .start,.end,.actual:
                        if raw.isEmpty && column == .end { continue }
                        if columns.count == 1 { fields = try board.pastedFields(raw,into:column,task:t,batch:ids.count>1) }
                        else { fields[column.key] = board.inputValue(raw,id:id,column:column) }
                    case .pred:
                        _ = try board.numbers.resolve(raw)
                        fields[column.key] = raw
                    case .note: fields[column.key] = value
                    case .status:
                        if !raw.isEmpty { fields[column.key] = board.plan.fields?.statusKey(forLabel:raw) ?? raw }
                    default: fields[column.key] = raw
                    }
                }
                if let raw = fields["end"],fields["duration"] != nil {
                    let begin = try fields["start"].map(Day.init) ?? board.schedule.dates[id]!.start
                    let finish = try Day(raw)
                    let expected = try t.calendar(board.plan.calendar).shift(begin,by:max(0,Int(fields["duration"]!)!-1))
                    try require(expected==finish,"工期与结束日期不符，按日历应为 \(expected)。可清空结束格。")
                    fields["end"] = nil
                }
                let proposed = PlanEdit(op:"update",id:id,fields:fields)
                if t.actual != nil && fields["actual"] == nil && (fields["progress"].map { $0 != "100" } == true || fields["status"].map { $0 != "已完成" } == true) {
                    fields["actual"] = "auto"; reopens += 1
                }
                try draft.change("update",id:id,fields:fields,references:board.numbers,deferProgress:true,choose:{ _ in
                    questions += 1; return "task"
                })
                edits.append(proposed)
            } catch {
                let reason = error.localizedDescription
                if let j = columns.firstIndex(where:{ reason.contains($0.label) && $0 != .id && $0 != .title }) { current = j }
                messages[i*columns.count+current] = "第 \(board.numbers.row(id)) 行 · "+reason
            }
        }
        var hint = "确认后整批写入，⌘Z 撤销。"
        if messages.isEmpty {
            do {
                try draft.validateProgress(from:board.plan)
                let after = try Schedule(draft)
                let delta = try Impact(board.plan,draft,after:after,before:board.schedule,direct:Set(ids))
                hint = "联动 \(delta.followers) 项    ·    \(delta.delivery)    ·    ⌘Z 整批撤销"
                if questions>0 { hint = "\(questions) 个休息日，确认后选择补班或顺延。  "+hint }
                if reopens>0 { hint = "\(reopens) 项涉及实际完工日，需确认重开。  "+hint }
            } catch { messages[columns.firstIndex(of:.pred) ?? 0] = error.localizedDescription }
        }
        if let key = messages.keys.min() { hint = messages[key]! }
        ok?.isEnabled = messages.isEmpty
        result?.stringValue = hint; result?.toolTip = hint; result?.textColor = messages.isEmpty ? Ink.blue:Ink.risk
        for key in previous.union(messages.keys) {
            let cell = table.view(atColumn:key%columns.count+1,row:key/columns.count,makeIfNecessary:false) as? NSTextField
            cell?.textColor = messages[key] == nil ? Ink.text:Ink.risk
            cell?.toolTip = messages[key]
        }
    }
    func numberOfRows(in tableView:NSTableView) -> Int { ids.count }
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int) -> NSView? {
        guard let column = tableColumn,let index = Int(column.identifier.rawValue) else { return nil }
        if index==0 {
            let id = ids[row]
            let label = NSTextField(labelWithString:board.taskLabel(id))
            label.font = .systemFont(ofSize:12,weight:.medium); label.lineBreakMode = .byTruncatingTail
            return label
        }
        let j = index-1
        if j>=values[row].count { return NSTextField(labelWithString:"保留") }
        let field = NSTextField()
        field.stringValue = values[row][j]; field.usesSingleLineMode = true
        field.isBezeled = false; field.drawsBackground = false
        field.font = .systemFont(ofSize:12)
        field.tag = row*columns.count+j; field.delegate = self
        field.textColor = messages[field.tag]==nil ? Ink.text:Ink.risk
        field.toolTip = messages[field.tag]
        return field
    }
    func controlTextDidChange(_ obj:Notification) {
        guard let field = obj.object as? NSTextField,(field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
        values[field.tag/columns.count][field.tag%columns.count] = field.stringValue
        validate()
    }
    func run() throws {
        let w = min(990,max(594,CGFloat(columns.count)*160+250))
        let f = Form("粘贴到可见任务",423,width:w,accept:"确认粘贴")
        defer { f.dispose() }
        f.caption("\(ids.count) 行 × \(columns.count) 列    ·    隐藏行列保持不变。点预览中的值即可修改。",22,17,w-44)
        let scroll = NSScrollView(frame:Rect(x:20,y:47,width:w-40,height:272))
        scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true
        scroll.borderType = .bezelBorder
        table.dataSource = self; table.delegate = self; table.rowHeight = 26
        table.usesAlternatingRowBackgroundColors = true; table.allowsColumnReordering = false
        table.style = .plain
        for (i,name) in (["原任务"]+columns.map(\.label)).enumerated() {
            let col = NSTableColumn(identifier:NSUserInterfaceItemIdentifier(String(i)))
            col.title = name; col.width = i==0 ? 173:max(118,(w-260)/CGFloat(columns.count))
            table.addTableColumn(col)
        }
        scroll.documentView = table; f.addSubview(scroll)
        result = f.caption("",22,337,w-44)
        ok = f.ok; validate()
        if let first = messages.keys.min() {
            table.scrollColumnToVisible(first%columns.count+1); table.scrollRowToVisible(first/columns.count)
        }
        guard f.run(),messages.isEmpty,let next = try board.app.resolveEdits(edits) else { return }
        try board.app.apply(next.plan,summary:"粘贴到 \(ids.count) 项可见任务")
        board.flash("已更新 \(ids.count) 行，⌘Z 整批撤销")
    }
}
