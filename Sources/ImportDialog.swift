import Cocoa
import UniformTypeIdentifiers

extension Planner {
    var importTypes:[UTType] {
        ["xlsx","csv","tsv","xml"].compactMap { UTType(filenameExtension:$0) }
    }
    func importFile(_ file:URL? = nil) {
        let wasModal = modal; modal = true
        defer { modal = wasModal }
        let source:URL
        if let file { source = file }
        else {
            let panel = NSOpenPanel()
            panel.title = "导入 Excel、CSV、TSV 或 Project XML"
            panel.allowedContentTypes = importTypes
            guard panel.runModal() == .OK,let selected = panel.url else { return }
            source = selected
        }
        do {
            let book = try ImportBook(source)
            importDialog(book:book,allowAppend:file == nil)
        } catch { problem(error) }
    }

    func mapColumns(_ sheet:ImportSheet) -> ImportSheet {
        let f = Form("匹配导入列",510,width:922,accept:"更新预览")
        defer { f.dispose() }
        var current = sheet
        f.caption("表头行",22,22,54)
        let header = f.pick(["无表头"]+sheet.lines.prefix(40).map { "\($0.number)    "+$0.cells.prefix(5).joined(separator:"   ") },84,16,492)
        header.selectItem(at:(sheet.header ?? -1)+1)
        let save = f.input("保存为本机模板（可选）","",603,7,293,placeholder:"只记列名，不保存任务内容")
        let keys = Array(ImportSheet.fields.dropLast())
        let controls = keys.indices.map { i -> NSPopUpButton in
            let x:CGFloat = 20+CGFloat(i/8)*298, y:CGFloat = 74+CGFloat(i%8)*42
            f.caption(ImportSheet.labels[i],x,y+4,74)
            return f.pick([],x+80,y,211)
        }
        let hint = f.caption("",22,416,880,hint:true)
        func display() {
            let names = current.keys.indices.map { "\($0+1)   "+current.heading($0) }
            for (i,control) in controls.enumerated() {
                control.removeAllItems(); control.addItems(withTitles:["不导入"]+names)
                control.selectItem(at:(current.keys.firstIndex(of:keys[i]) ?? -1)+1)
            }
            hint.stringValue = current.suggestions.keys.sorted().map { current.heading($0)+" · "+current.suggestions[$0]! }.joined(separator:"    ")
            if hint.stringValue.isEmpty { hint.stringValue = "没有编号时按导入顺序编号。多列备注会合并到任务描述。本机模板按表头复用，列可换序。" }
            hint.toolTip = hint.stringValue
        }
        display()
        f.onChange(header) {
            let i = header.indexOfSelectedItem-1
            do { try current.detectHeader(i == -1 ? 0:sheet.lines[i].number); display() }
            catch { self.problem(error) }
        }
        while f.run() {
            let used = controls.map(\.indexOfSelectedItem).filter { $0>0 }
            if Set(used).count != used.count || controls[1].indexOfSelectedItem==0 {
                _ = alert("请匹配任务名称，且每列只能使用一次。")
                continue
            }
            var mapping = Array(repeating:"-",count:current.keys.count)
            for (i,control) in controls.enumerated() where control.indexOfSelectedItem>0 { mapping[control.indexOfSelectedItem-1] = keys[i] }
            if let j = current.keys.firstIndex(of:"note"),mapping[j]=="note" {
                for k in current.keys.indices where current.keys[k]=="note" && mapping[k]=="-" { mapping[k] = "note" }
            }
            for i in current.keys.indices where current.keys[i].hasPrefix("field-") && mapping[i]=="-" { mapping[i] = current.keys[i] }
            let remapped = current.keys.firstIndex(of:"title") != mapping.firstIndex(of:"title")
            current.keys = mapping; current.template = nil; current.suggestions = [:]
            if remapped || current.header==nil { current.detectRange() }
            if !save.stringValue.clean.isEmpty {
                do { try current.saveTemplate(save.stringValue); current.template = save.stringValue.clean }
                catch { problem(error); continue }
            }
            return current
        }
        return sheet
    }

    func importDialog(book:ImportBook? = nil,clipboard:ImportSheet? = nil,allowAppend:Bool = true) {
        let wasModal = modal; modal = true
        defer { modal = wasModal }
        let h = min(615,(NSScreen.main?.visibleFrame.height ?? 770)-60)
        let f = Form("导入预览",h,width:994,accept:"确认导入")
        let grid = DataGrid(f,Rect(x:20,y:202,width:954,height:h-302),label:"待导入任务",height:24)
        let track = ImportRange(frame:Rect(x:184,y:72,width:370,height:28))
        f.addSubview(track)
        defer { track.changed = nil; grid.onOpen = nil; f.dispose() }
        f.caption("工作表",23,10,275)
        f.caption("导入方式",315,10,154)
        f.caption("日期",494,10,180)
        f.caption("状态冲突",713,10,122)
        let names = book?.sheets ?? ["剪贴板"]
        let sheets = f.pick([],18,32,280)
        sheets.isEnabled = names.count>1
        var candidates = names.indices.filter { i in (book?.scores.isEmpty ?? true) || book!.scores[i]>0 }
        if candidates.isEmpty { candidates = Array(names.indices) }
        func sheetNames() {
            sheets.removeAllItems()
            for i in candidates { sheets.addItem(withTitle:(i == book?.recommended && names.count>1 ? "推荐 · ":"")+names[i]) }
            if candidates.count<names.count { sheets.addItem(withTitle:"显示全部 \(names.count) 张工作表") }
        }
        sheetNames()
        var chosen = book?.recommended ?? 0
        sheets.selectItem(at:candidates.firstIndex(of:chosen) ?? 0)
        let canAppend = allowAppend && !showingHome
        let target = f.pick(["新建本地草稿"]+(canAppend ? ["追加到当前计划"]:[]),310,32,166)
        target.isEnabled = canAppend
        if clipboard != nil && canAppend { target.selectItem(at:1) }
        let policy = f.pick(ImportDates.allCases.map(\.label),487,32,211)
        let conflict = f.pick(["先询问","以状态为准","以进度为准","以实际完工为准"],706,32,130)
        f.caption("原表范围",22,77,68)
        let from = NSTextField(), to = NSTextField()
        for (i,field) in [from,to].enumerated() {
            field.frame = Rect(x:i==0 ? 96:568,y:73,width:75,height:25)
            field.alignment = .center; field.setAccessibilityLabel(i==0 ? "起始行":"结束行"); f.addSubview(field)
        }
        let summary = f.caption("",658,77,314,hint:true)
        let fields = f.caption("",23,108,946,hint:true)
        let headline = f.caption("",23,172,946)
        headline.font = .systemFont(ofSize:12.5,weight:.medium)
        let status = f.caption("",23,h-90,800,hint:true)
        var input:ImportSheet?,preview:ImportPreview?, filter = 0, numbers = [Int]()
        let filters = (0..<6).map { i in f.button("",20+CGFloat(i)*160,130,154) {} }
        let details = f.button("查看提示",840,h-95,136) {
            guard let preview else { return }
            let dialog = Form("导入核对",437,width:795,accept:"完成",dismiss:"关闭")
            defer { dialog.dispose() }
            let warnings = DataGrid(dialog,Rect(x:20,y:18,width:755,height:361),label:"导入提示",height:46)
            warnings.display([("核对内容",738)],preview.warnings.map { [$0] })
            _ = dialog.run()
        }
        func show(_ mode:Int) {
            guard let result = preview,let sheet = input else { return }
            filter = mode
            for (i,button) in filters.enumerated() { button.contentTintColor = i==mode ? Ink.blue:Ink.text }
            numbers = []
            if mode==5 {
                let excluded = Set(result.skipped)
                let rows = sheet.lines.filter { excluded.contains($0.number) }
                numbers = rows.map(\.number)
                grid.display([("原行",70),("未纳入的原表内容 · 拖动范围或检查任务名称列",870)],rows.map { [String($0.number),$0.cells.joined(separator:"   ")] })
                return
            }
            let outline = result.schedule.outline
            var rows = [[String]]()
            for item in result.rows {
                let t = item.task, row = outline.row(t.id)
                let pending = result.schedule.pendingLabel(t.id)
                if mode==1 && t.parentId==nil || mode==2 && !item.changed || mode==3 && pending==nil || mode==4 && !item.reordered { continue }
                let title = String(repeating:"　",count:min(7,outline.depth[row-1]))+t.title
                let span = result.projection.dates[t.id]!
                let timed = item.rawDates.contains(":")
                let planned = pending ?? "\(span.start) → \(span.end)"
                let day = result.schedule.dates[t.id]!
                let used = pending ?? (t.fixed != nil ? "原表":"\(day.start.short)–\(day.end.short)")
                let source = item.rawDates.isEmpty ? "—":item.rawDates
                rows.append(["\(item.source) → \(row)","\(item.line)",title,(item.changed ? "△ ":"")+source,planned,used,
                             t.source?.duration ?? String(t.duration),t.owner,t.status,t.progressText,t.due?.description ?? "",item.sourcePred,outline.predecessors(t),t.phase,t.note])
                if timed { rows[rows.count-1][3] = rows.last![3].replacingOccurrences(of:" → ",with:" – ") }
                numbers.append(item.line)
            }
            grid.display([("原编号 → 序号",100),("原行",54),("任务名称",196),("原表日期",210),("按日试排",190),("采用",111),
                          ("工期",85),("责任人",100),("状态",96),("进度",58),("目标日",99),("原前置",130),("新前置",130),("阶段",115),("描述",275)],rows)
            if !rows.isEmpty { grid.table.scrollRowToVisible(0) }
        }
        grid.onOpen = { i in
            guard numbers.indices.contains(i),filter != 0 else { return }
            let original = numbers[i]
            show(0)
            if let j = numbers.firstIndex(of:original) {
                grid.table.selectRowIndexes(IndexSet(integer:j),byExtendingSelection:false)
                grid.table.scrollRowToVisible(j)
            }
        }
        for (i,button) in filters.enumerated() { f.onChange(button) { show(i) } }
        func refresh(load:Bool) {
            do {
                if load {
                    input = nil
                    input = try book?.read(chosen) ?? clipboard
                }
                guard let sheet = input else { return }
                track.maximum = max(1,sheet.lines.last?.number ?? 1)
                track.minimum = sheet.header.map { sheet.lines[$0].number+1 } ?? 1
                track.minimum = min(track.maximum,track.minimum)
                track.first = sheet.firstRow ?? track.minimum
                track.last = sheet.lastRow ?? track.maximum
                from.integerValue = track.first; to.integerValue = track.last; track.needsDisplay = true
                let ignored = sheet.keys.indices.filter { sheet.keys[$0]=="-" }
                fields.stringValue = (sheet.template.map { "模板「"+$0+"」    " } ?? "")+(ignored.isEmpty ? "列已匹配":"未匹配 \(ignored.count) 列    "+ignored.map { sheet.heading($0) }.joined(separator:"、"))+"     "+sheet.suggestions.values.joined(separator:"    ")
                fields.toolTip = fields.stringValue
                let result = try ImportPreview(sheet,appending:target.indexOfSelectedItem==1 ? plan:nil,
                    dates:ImportDates.allCases[policy.indexOfSelectedItem],resolve:[nil,"status","progress","actual"][conflict.indexOfSelectedItem])
                preview = result
                let late = result.projection.end
                summary.stringValue = result.schedule.allPending ? "日期待排":"交付 \(result.schedule.end)    ·    试排 \(late)"
                let counts = [result.rows.count,result.parents,result.differences.count,result.rows.filter { result.schedule.pending.contains($0.task.id) }.count,result.rows.filter(\.reordered).count,result.skipped.count]
                for (i,label) in ["任务","父子关系","日期差异","待排 / 待确认","顺序调整","未纳入"].enumerated() {
                    filters[i].title = "\(counts[i])  \(label)"; filters[i].isEnabled = counts[i]>0
                }
                headline.stringValue = "\(result.links) 条连接    ·    "+(result.differences.first.map { "原表第 \($0.line) 行起出现差异    ·    " } ?? "")+"双击筛选结果回到任务树"+(result.milestones>0 ? "    ·    同刻里程碑 \(result.milestones) 条":"")
                headline.textColor = Ink.text; headline.toolTip = nil
                show(load ? (counts[2]>0 ? 2:0):(counts[filter]>0 ? filter:0))
                status.stringValue = result.warnings.first.map { "\(result.warnings.count) 条提示 · "+$0 } ?? "校验通过，可以导入"
                status.toolTip = result.warnings.joined(separator:"\n")
                status.textColor = result.warnings.isEmpty ? Ink.done:Ink.warn
                details.isEnabled = !result.warnings.isEmpty; f.ok.isEnabled = true
            } catch {
                preview = nil; f.ok.isEnabled = false; details.isEnabled = false
                for button in filters { button.isEnabled = false; button.title = "—" }
                grid.display([],[]); summary.stringValue = ""
                headline.stringValue = error.localizedDescription; headline.toolTip = headline.stringValue
                headline.textColor = Ink.risk; status.textColor = Ink.warn
                status.stringValue = "请核对工作表、表头和范围。状态冲突可在上方选择采用哪一列。"
            }
        }
        track.changed = { first,last,final in
            from.integerValue = first; to.integerValue = last
            if final { input?.firstRow = first; input?.lastRow = last; refresh(load:false) }
        }
        for field in [from,to] {
            f.onChange(field) {
                let start = min(track.maximum,max(track.minimum,from.integerValue))
                input?.firstRow = start; input?.lastRow = min(track.maximum,max(start,to.integerValue))
                refresh(load:false)
            }
        }
        let mapping = f.button("匹配列",844,30,133) {
            guard let sheet = input else { return }
            input = self.mapColumns(sheet)
            refresh(load:false)
        }
        f.onChange(sheets) {
            let i = sheets.indexOfSelectedItem
            if i == candidates.count {
                candidates = Array(names.indices); sheetNames(); sheets.selectItem(at:chosen)
                sheets.performClick(nil); return
            }
            chosen = candidates[i]; refresh(load:true)
            mapping.isEnabled = input != nil && input?.lines.first?.number != 0
        }
        for pop in [target,policy,conflict] { f.onChange(pop) { refresh(load:false) } }
        refresh(load:true)
        mapping.isEnabled = input != nil && input?.lines.first?.number != 0
        guard f.run(),let preview else { return }
        do { try acceptImport(preview,append:target.indexOfSelectedItem==1,source:clipboard == nil ? "文件导入":"粘贴") }
        catch { problem(error) }
    }
    func acceptImport(_ preview:ImportPreview,append:Bool,source:String) throws {
        let summary = "\(source) \(preview.rows.count) 项 · \(preview.links) 条依赖"
        let target:Planner
        if append {
            target = self
            try apply(preview.plan,source:source,summary:summary)
        } else {
            guard projectTabGroup != nil || allowSwitch() else { return }
            var imported = preview.plan
            imported.layout = defaultLayout
            let file = Library.draftFile()
            let bytes = try Library().save(imported,end:preview.schedule.end,to:file,source:source,summary:summary)
            target = try openPlan(imported,file:file,bytes:bytes)
        }
        target.board.clearFilter(); target.board.collapsed.removeAll(); target.board.refresh()
        target.board.select(preview.rows.first?.task.id)
        if !target.dirty { target.board.flash(summary) }
    }
}

final class ImportRange:NSView {
    var minimum = 1, maximum = 1, first = 1, last = 1
    var changed:((Int,Int,Bool)->Void)?
    private var leading = false
    private func x(_ row:Int) -> CGFloat {
        8+CGFloat(row-minimum)/CGFloat(max(1,maximum-minimum))*(bounds.width-16)
    }
    override func draw(_ dirtyRect:Rect) {
        box(Rect(x:8,y:12,width:bounds.width-16,height:4),Ink.rule,2)
        box(Rect(x:x(first),y:12,width:x(last)-x(first),height:4),Ink.blue,2)
        for n in [first,last] {
            box(Rect(x:x(n)-6,y:5,width:12,height:18),Ink.blue,5)
            box(Rect(x:x(n)-1,y:10,width:2,height:8),Ink.paper,1)
        }
    }
    override func mouseDown(with event:NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        leading = abs(p.x-x(first)) < abs(p.x-x(last)) || first==last && p.x<=x(first)
        mouseDragged(with:event)
    }
    override func mouseDragged(with event:NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        let n = minimum+Int(((p.x-8)/(bounds.width-16)*CGFloat(maximum-minimum)).rounded())
        if leading { first = max(minimum,min(n,last)) } else { last = min(maximum,max(n,first)) }
        changed?(first,last,false); needsDisplay = true
    }
    override func mouseUp(with event:NSEvent) { changed?(first,last,true) }
}
