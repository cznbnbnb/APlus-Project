import Cocoa
import UniformTypeIdentifiers

// Draw both versions against one scale, even after resizing the comparison column.
private final class HistoryBar:NSTableCellView {
    var pair:(Span,Span,Day,Int)?
    override var isFlipped:Bool { true }
    override func draw(_ dirtyRect:NSRect) {
        guard let (before,after,start,length) = pair else { return }
        let unit = (bounds.width-16)/CGFloat(length)
        let color:NSColor = backgroundStyle == .emphasized ? .white:Ink.blue
        for (span,upper) in [(before,true),(after,false)] {
            let w = max(3,CGFloat(span.end-span.start+1)*unit)
            let left = min(bounds.width-8-w,8+CGFloat(span.start-start)*unit)
            let r = Rect(x:left,y:bounds.midY+(upper ? -8:2),width:w,height:6)
            let path = NSBezierPath(roundedRect:r,xRadius:2,yRadius:2)
            if upper { color.withAlphaComponent(0.75).setStroke(); path.stroke() }
            else { color.setFill(); path.fill() }
        }
    }
}

final class DataGrid:NSScrollView,NSTableViewDataSource,NSTableViewDelegate {
    let table = NSTableView()
    var values = [[String]]()
    var comparison:(rows:[Shift],start:Day,length:Int)?
    var onSelect:((Int)->Void)?
    var onOpen:((Int)->Void)?
    init(_ parent:NSView,_ rect:Rect,label:String,height:CGFloat = 26) {
        super.init(frame:rect)
        borderType = .bezelBorder
        hasVerticalScroller = true; hasHorizontalScroller = true; autohidesScrollers = true
        table.style = .plain
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = height
        table.intercellSpacing = .zero
        table.allowsColumnReordering = false
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.delegate = self; table.dataSource = self
        table.target = self; table.doubleAction = #selector(openRow)
        table.setAccessibilityLabel(label)
        documentView = table
        parent.addSubview(self)
    }
    required init?(coder:NSCoder) { fatalError() }
    func display(_ columns:[(String,CGFloat)],_ rows:[[String]]) {
        if table.tableColumns.map(\.title) == columns.map(\.0) {
            values = rows
            table.reloadData()
            return
        }
        values = []
        table.reloadData()
        for col in table.tableColumns { table.removeTableColumn(col) }
        for (i,entry) in columns.enumerated() {
            let col = NSTableColumn(identifier:NSUserInterfaceItemIdentifier(String(i)))
            col.title = entry.0; col.minWidth = min(entry.1,42)
            col.width = entry.1
            col.resizingMask = i == columns.count-1 ? [.userResizingMask,.autoresizingMask] : .userResizingMask
            table.addTableColumn(col)
        }
        values = rows
        table.reloadData()
        table.sizeLastColumnToFit()
        if !rows.isEmpty { table.scrollRowToVisible(0) }
    }
    func numberOfRows(in tableView:NSTableView) -> Int { values.count }
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int) -> NSView? {
        guard let column = tableColumn,let i = Int(column.identifier.rawValue) else { return nil }
        if i==4,let comparison {
            let key = NSUserInterfaceItemIdentifier("historySpan")
            let view = tableView.makeView(withIdentifier:key,owner:self) as? HistoryBar ?? HistoryBar()
            let pair = comparison.rows[row]
            view.identifier = key; view.pair = (pair.before,pair.after,comparison.start,comparison.length)
            view.toolTip = values[row][4]; view.setAccessibilityLabel(values[row][4])
            view.needsDisplay = true
            return view
        }
        let view:NSTableCellView
        if let reuse = tableView.makeView(withIdentifier:column.identifier,owner:self) as? NSTableCellView {
            view = reuse
        } else {
            let height = tableView.rowHeight
            let lines = height >= 54 ? 3 : (height > 40 ? 2:1)
            let textHeight:CGFloat = lines == 1 ? 18:CGFloat(lines)*16
            view = NSTableCellView(frame:Rect(x:0,y:0,width:column.width,height:height))
            view.identifier = column.identifier
            let field = NSTextField(labelWithString:"")
            field.frame = Rect(x:6,y:(height-textHeight)/2,width:column.width-12,height:textHeight)
            field.autoresizingMask = [.width]; field.font = .systemFont(ofSize:12)
            field.lineBreakMode = .byTruncatingTail; field.maximumNumberOfLines = lines
            field.usesSingleLineMode = lines == 1; view.addSubview(field); view.textField = field
        }
        let s = values[row][i]
        view.textField?.stringValue = s; view.toolTip = s
        if column.title.hasPrefix("旧版") { view.textField?.textColor = Ink.sub }
        else if column.title.hasPrefix("新版") { view.textField?.textColor = Ink.blue }
        else { view.textField?.textColor = .labelColor }
        return view
    }
    func tableViewSelectionDidChange(_ notification:Notification) {
        let row = table.selectedRow
        if values.indices.contains(row) { onSelect?(row) }
    }
    @objc func openRow() {
        let row = table.clickedRow
        if values.indices.contains(row) { onOpen?(row) }
    }
}

extension Planner {
    func markVersion() {
        guard let url,let original,!dirty else { board.flash("请先保存计划或录入任务"); return }
        let form = Form("命名当前版本",146,accept:"保存版本")
        defer { form.dispose() }
        let name = form.input("版本名称","",23,17,484,placeholder:"例如 评审确认稿")
        while form.run() {
            do {
                try Library().snapshot(plan,end:schedule.end,file:url,bytes:original,name:name.stringValue,source:"手动标记")
                board.flash("已保存版本「\(name.stringValue)」")
                return
            } catch { problem(error) }
        }
    }
    func historyDialog(_ file:URL) {
        let wasModal = modal; modal = true
        defer { modal = wasModal }
        do {
            let library = try Library()
            let all = try library.revisions(file)
            var revisions = all
            guard let latest = revisions.first else { throw Issue("这个项目还没有本地历史。") }
            let exists = FileManager.default.fileExists(atPath:file.path)
            let bytes = exists ? try? Data(contentsOf:file) : nil
            let disk = bytes.flatMap { try? readPlan($0) }
            let unreadable = exists && disk == nil
            let current = try disk ?? library.version(latest.number,of:file)
            let unsaved = !showingHome && url == file && dirty
            let height = min(580,(NSScreen.main?.visibleFrame.height ?? 770)-62)
            let f = Form("版本历史 · "+current.name,height,width:965,accept:"恢复为新版本",dismiss:"关闭")
            f.panel.styleMask.insert(.resizable)
            f.panel.collectionBehavior.insert(.fullScreenPrimary)
            f.panel.minSize = NSSize(width:965,height:min(510,height))
            let history = DataGrid(f,Rect(x:20,y:56,width:258,height:height-127),label:"版本列表",height:62)
            let data = DataGrid(f,Rect(x:297,y:114,width:648,height:height-185),label:"版本内容")
            defer { history.onSelect = nil; data.onOpen = nil; f.dispose() }
            let df = DateFormatter(); df.dateFormat = "yyyy/MM/dd  HH:mm:ss"
            func list() {
                let names = revisions.map { r in
                    ["V\(r.number)    \(r.source)\n\(df.string(from:r.created))\n\(r.summary)"]
                }
                history.display([("时间、来源与名称",252)],names)
            }
            list()
            let search = NSSearchField(frame:Rect(x:20,y:16,width:258,height:27))
            search.placeholderString = "文件名、版本、来源、时间"; search.delegate = f
            search.sendsSearchStringImmediately = true; f.addSubview(search)
            let heading = f.caption("",298,21,422)
            heading.font = .systemFont(ofSize:15,weight:.semibold)
            let delivery = f.caption("",298,55,645)
            let info = f.caption("",298,81,645,hint:true)
            let mode = f.pick(["本版相对上一版",disk == nil ? "对比最后保存的版本" : "对比当前计划","查看完整计划"],744,15,203)
            var manualMode = false
            var selected:Plan?, selectedNumber = latest.number
            let copy = f.button("另存为副本",17,height-46,128) { [weak self] in
                guard let self,let selected else { return }
                let panel = NSSavePanel()
                panel.allowedContentTypes = [UTType(filenameExtension:"aproj") ?? .data]
                panel.nameFieldStringValue = selected.name.replacingOccurrences(of:"/",with:"-")+"-V\(selectedNumber).aproj"
                if panel.runModal() == .OK,let target = panel.url {
                    do {
                        try require(target.resolvingSymlinksInPath() != file,"副本请使用不同的文件名。")
                        try library.save(selected,end:Schedule(selected).end,to:target,replace:true,source:"手动",summary:"来自 \(current.name) V\(selectedNumber)")
                        info.stringValue = "已保存副本 · "+target.lastPathComponent
                    } catch { self.problem(error) }
                }
            }
            var range:ReplayNotice?
            let replay = f.button("回放此版本",153,height-46,128) { [weak self] in
                if let range { self?.replayReport(file,range); return }
                guard let entry = all.first(where:{ $0.number==selectedNumber }) else { return }
                self?.replayReport(file,ReplayNotice(first:entry.number,last:entry.number,seen:2,source:entry.source))
            }
            replay.autoresizingMask = [.minYMargin]
            let hint = unreadable ? "原文件无法读取，请用「另存为副本」找回计划。" :
                       (unsaved ? "有未保存的修改，请先另存或取消修改。" : "恢复会新增版本，原记录仍可找回。")
            let old = f.pick(["所选版本"]+all.map { "V\($0.number)  \($0.source)" },297,48,137)
            let newer = f.pick(["当前"]+all.map { "V\($0.number)  \($0.source)" },448,48,133)
            let query = NSSearchField(frame:Rect(x:596,y:49,width:208,height:26))
            query.placeholderString = "任务名、#ID、字段、值"; query.delegate = f; query.sendsSearchStringImmediately = true
            f.addSubview(query)
            let graph = f.check("甘特对比",821,49,124,false)
            delivery.frame = Rect(x:295,y:81,width:220,height:20)
            info.frame = Rect(x:520,y:81,width:427,height:20)
            mode.addItem(withTitle:"任选两版")
            history.autoresizingMask = [.height]; data.autoresizingMask = [.height,.width]
            mode.autoresizingMask = [.minXMargin]; heading.autoresizingMask = [.width]
            f.ok.autoresizingMask = [.minYMargin,.minXMargin]; f.cancel.autoresizingMask = [.minYMargin,.minXMargin]
            copy.autoresizingMask = [.minYMargin]
            f.caption(hint,297,height-41,419,hint:true).autoresizingMask = [.minYMargin]
            var custom = false
            func render(_ row:Int) {
                data.comparison = nil
                let entry = revisions[row]
                range = nil
                replay.title = "回放此版本"
                replay.isEnabled = entry.number > 1
                if !manualMode { mode.selectItem(at:row == 0 ? 0 : 1) }
                do {
                    let value = try library.version(entry.number,of:file)
                    let spans = try Schedule(value)
                    selected = value; selectedNumber = entry.number
                    let same = value == disk
                    f.ok.isEnabled = !same && !unreadable && !unsaved; copy.isEnabled = true
                    heading.stringValue = "V\(entry.number)  \(same ? "· 与当前相同   " : "")\(entry.summary)"
                    heading.toolTip = heading.stringValue
                    delivery.textColor = Ink.text
                    info.toolTip = nil
                    custom = mode.indexOfSelectedItem == 3
                    old.isEnabled = custom; newer.isEnabled = custom
                    let originalIndex = all.firstIndex { $0.number == entry.number }!
                    if mode.indexOfSelectedItem == 2 || (originalIndex+1 == all.count && mode.indexOfSelectedItem == 0) {
                        delivery.stringValue = "共 \(value.tasks.count) 项任务 · \(value.start) 至 \(spans.end)"
                        info.stringValue = "版本内容 · 双击任务查看全部字段"
                        let rows = value.tasks.enumerated().map { i,t in
                            let title = String(repeating:"　",count:min(7,spans.outline.depth[i])) + t.title
                            return [String(i+1),title,t.owner,String(t.duration),spans.dates[t.id]!.start.description,spans.dates[t.id]!.end.description,spans.outline.predecessors(t)]
                        }
                        data.display([("序号",55),("任务",154),("责任人",64),("工期",43),("开始",96),("结束",96),("前置",141)],rows)
                        data.onOpen = { [weak self] i in
                            let t = value.tasks[i], span = spans.dates[t.id]!
                            _ = self?.alert("第 \(spans.outline.row(t.id)) 行 · #\(t.id)  "+t.title,
                                "阶段  \(t.phase)\n责任人  \(t.owner)\n工期  \(t.duration) 天\n开始  \(span.start)\n结束  \(span.end)\n最早开始日  \(t.start?.description ?? "自动")\n前置  \(spans.outline.predecessors(t))\n进度  \(t.progress)%\n\n\(t.note)")
                        }
                    } else {
                        let againstCurrent = mode.indexOfSelectedItem == 1
                        let left = custom ? (old.indexOfSelectedItem == 0 ? entry.number:all[old.indexOfSelectedItem-1].number):(againstCurrent ? entry.number:all[originalIndex+1].number)
                        let right:Int? = custom ? (newer.indexOfSelectedItem == 0 ? nil:all[newer.indexOfSelectedItem-1].number):(againstCurrent ? nil:entry.number)
                        let earlierNumber = min(left,right ?? left)
                        let laterNumber = right.map { max(left,$0) }
                        if custom {
                            let upper = laterNumber ?? latest.number
                            replay.title = "回放此区间"
                            replay.isEnabled = earlierNumber < upper && (right != nil || !unsaved)
                            range = ReplayNotice(first:earlierNumber+1,last:upper,seen:2,source:"历史",scope:.all,rangeName:"所选版本")
                        }
                        let from = try library.version(earlierNumber,of:file)
                        let to = try laterNumber.map { try library.version($0,of:file) } ?? current
                        let earlier = try Schedule(from), later = try Schedule(to)
                        let delta = try Impact(from,to,after:later,before:earlier)
                        let q = query.stringValue.clean
                        let changes = delta.changes.filter { c in
                            q.isEmpty || [c.title,c.field,c.before,c.after,c.id.map { "#\($0)" } ?? ""].contains { $0.localizedCaseInsensitiveContains(q) }
                        }
                        let a = "旧版 V\(earlierNumber) · "+from.name
                        let b = "新版 "+(laterNumber.map { "V\($0)" } ?? "当前")+" · "+to.name
                        delivery.stringValue = delta.delivery
                        delivery.textColor = delta.days > 0 ? Ink.warn : Ink.text
                        info.stringValue = changes.isEmpty ? (delta.changes.isEmpty ? "两版内容相同":"没有匹配的差异") : "\(a) → \(b)  ·  \(delta.summary)"
                        info.toolTip = info.stringValue
                        if graph.state == .on {
                            let baseline = min(earlier.projectStart,later.projectStart)
                            let duration = max(1,max(earlier.end,later.end)-baseline+1)
                            let entries = delta.shifted.filter { q.isEmpty || $0.title.localizedCaseInsensitiveContains(q) || "#\($0.id)" == q }
                            let lines = entries.map { shift -> [String] in
                                let before = "\(shift.before.start.short) – \(shift.before.end.short)"
                                let after = "\(shift.after.start.short) – \(shift.after.end.short)"
                                return [shift.title,shift.direct ? "直接":"联动",before,after,"旧版 \(shift.before.start) – \(shift.before.end) → 新版 \(shift.after.start) – \(shift.after.end)"]
                            }
                            data.comparison = (entries,baseline,duration)
                            data.display([("改期任务",138),("来源",53),(a,122),(b,122),("同一时间轴 · 旧 ↑ 新 ↓",183)],lines)
                            data.onOpen = nil; info.stringValue = "改期 \(entries.count) 项    ·    空心为旧版，实心为新版"
                            return
                        }
                        let order = later.outline
                        let rows = changes.map { c -> [String] in
                            let number = c.id.map { id in order.index[id].map { String($0+1) } ?? "#\(id)" } ?? "—"
                            if let id = c.id,c.field == "前置" {
                                let refs = [earlier.outline,order].map { outline -> String in
                                    let task = outline.tasks[outline.index[id]!]
                                    return task.links.map { link in
                                        let row = Link(id:outline.row(link.id),type:link.type,lag:link.lag)
                                        return "\(row) (#\(link.id))"
                                    }.joined(separator:", ")
                                }
                                return [number,c.title,c.field]+refs
                            }
                            return [number,c.title,c.field,c.before,c.after]
                        }
                        data.display([("序号",55),("任务",143),("字段",86),(a,181),(b,177)],rows)
                        data.onOpen = { [weak self] i in
                            let c = changes[i]
                            _ = self?.alert(c.title+" · "+c.field,"\(a)\n\(rows[i][3])\n\n\(b)\n\(rows[i][4])")
                        }
                    }
                } catch {
                    f.ok.isEnabled = false; copy.isEnabled = false; replay.isEnabled = false; selected = nil
                    info.stringValue = error.localizedDescription
                    data.display([],[])
                }
            }
            history.onSelect = render
            func redraw() { if revisions.indices.contains(history.table.selectedRow) { render(history.table.selectedRow) } }
            f.onChange(old,redraw); f.onChange(newer,redraw); f.onChange(graph,redraw)
            f.textChanged = {
                let q = search.stringValue.clean
                let filtered = all.filter { q.isEmpty || "V\($0.number) \($0.summary) \($0.source) \(df.string(from:$0.created))".localizedCaseInsensitiveContains(q) }
                if revisions.map(\.number) != filtered.map(\.number) {
                    revisions = filtered; list()
                    if revisions.isEmpty { f.ok.isEnabled = false; copy.isEnabled = false; replay.isEnabled = false; data.display([],[]); info.stringValue = "未找到版本"; return }
                    history.table.selectRowIndexes([0],byExtendingSelection:false)
                }
                redraw()
            }
            f.onChange(mode) {
                manualMode = true
                if history.table.selectedRow >= 0 { render(history.table.selectedRow) }
            }
            history.table.selectRowIndexes(IndexSet(integer:0),byExtendingSelection:false)
            f.first = history.table
            while f.run() {
                guard f.ok.isEnabled, var restored = selected else { return }
                restored.nextId = max(restored.nextId,current.nextId)
                let delta = try Impact(current,restored,after:Schedule(restored))
                if alert("恢复 V\(selectedNumber)？",delta.delivery+"\n"+delta.summary+"\n现有版本会保留。",buttons:["恢复","取消"]) != 0 { continue }
                if !showingHome && url == file {
                    try apply(restored,source:"恢复",summary:"恢复 V\(selectedNumber)",force:true)
                    if !dirty { board.flash("已恢复 V\(selectedNumber)，历史版本仍保留") }
                } else {
                    try library.save(restored,end:delta.afterEnd,to:file,expected:bytes,source:"恢复",summary:"恢复 V\(selectedNumber)",forceVersion:true)
                    openProjectWindow(file)
                }
                return
            }
            if showingHome { home.reloadIfChanged() }
        } catch { problem(error) }
    }

    func baselineDialog() {
        guard let base = plan.baseline else { setBaseline(); return }
        let height = min(540,(NSScreen.main?.visibleFrame.height ?? 770)-60)
        let form = Form("基线对比 · "+base.name,height,width:845,accept:"完成",dismiss:"关闭")
        defer { form.dispose() }
        let days = schedule.end-base.end
        let delta = days == 0 ? "交付未变" : (days > 0 ? "推迟 " : "提前 ")+String(abs(days))+" 个自然日"
        form.caption("基线交付 \(base.end)    ·    当前交付 \(schedule.end)    ·    "+delta,21,16,790)
        let grid = DataGrid(form,Rect(x:20,y:50,width:805,height:height-110),label:"基线与当前对比")
        let rows = base.variances(plan,schedule).map { v -> [String] in
            let impact = v.days.map { ($0 > 0 ? "+" : "") + String($0)+" 天" } ?? (v.planned == nil ? "新增" : "已删除")
            return [schedule.outline.index[v.id].map { String($0+1) } ?? "#\(v.id)",v.title,v.planned?.start.description ?? "—",v.planned?.end.description ?? "—",
                    v.current?.start.description ?? "—",v.current?.end.description ?? "—",impact]
        }
        grid.display([("序号",55),("任务名称",216),("基线开始",105),("基线结束",105),("当前开始",105),("当前结束",105),("完成偏差",95)],rows)
        let visible = form.check("甘特图叠加基线",20,height-43,190,board.prefs.showBaseline == true)
        if form.run() {
            board.prefs.showBaseline = visible.state == .on
            board.clamp(); board.saveLayout()
        }
    }
    func setBaseline() {
        guard !plan.tasks.isEmpty else { board.flash("请先新增任务"); return }
        let form = Form("将当前排期设为基线",160,accept:"设为基线")
        defer { form.dispose() }
        let name = form.input("基线名称","评审稿 "+Day.today.description,23,15,484)
        form.caption("保留任务的基准日期并在甘特图显示。旧基线可从历史版本找回。",23,78,484,hint:true)
        while form.run() {
            do {
                var copy = plan
                copy.baseline = try Baseline(plan,name:name.stringValue)
                var layout = board.prefs; layout.showBaseline = true; copy.layout = layout
                try apply(copy,summary:"设为基线 · "+name.stringValue)
                if !dirty { board.flash("已保存基线 · "+name.stringValue) }
                return
            } catch { problem(error) }
        }
    }
}
