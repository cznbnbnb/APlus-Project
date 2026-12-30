import Cocoa

final class ActionButton:NSButton {
    enum Style { case primary, quiet, selected, outline }
    var style:Style { didSet { needsDisplay = true } }
    var symbol:String { didSet { needsDisplay = true } }
    var alignmentLeft = false
    var workspaceTool = false
    var hovered = false
    var countText:String? { didSet { needsDisplay = true } }
    var area:NSTrackingArea?
    var actionHandler:()->Void
    init(_ name:String,_ symbol:String = "",_ style:Style = .quiet,_ handler:@escaping ()->Void) {
        self.symbol = symbol; self.style = style; actionHandler = handler
        super.init(frame:.zero)
        title = name; isBordered = false; target = self; action = #selector(pressed)
        setAccessibilityLabel(name)
        focusRingType = .exterior
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc func pressed() { actionHandler() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        area = NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.inVisibleRect,.activeInKeyWindow],owner:self)
        addTrackingArea(area!)
    }
    override func mouseEntered(with event:NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event:NSEvent) { hovered = false; needsDisplay = true }
    override func draw(_ dirtyRect:NSRect) {
        let r = bounds, over = hovered || isHighlighted
        if workspaceTool {
            Self.drawWorkspaceTool(r,title,symbol,style:style,enabled:isEnabled,over:over)
            return
        }
        let fg:NSColor = !isEnabled ? Ink.disabled : (style == .primary ? .white : (style == .selected || over ? Ink.blue : Ink.text))
        switch style {
        case .primary: box(r,over ? NSColor(0x224EBF) : Ink.primary,8)
        case .selected: box(r,Ink.focus,8)
        case .outline: box(r,Ink.split,8); box(r.insetBy(dx:1,dy:1),over ? Ink.focus : Ink.paper,7)
        case .quiet: if over { box(r,Ink.stage,7) }
        }
        let font = NSFont.systemFont(ofSize:13,weight:.medium)
        let w = ceil((title as NSString).size(withAttributes:[.font:font]).width)
        let padding:CGFloat = symbol.isEmpty ? 0 : 25
        let x = alignmentLeft ? 13 : (r.width-w-padding)/2
        if !symbol.isEmpty {
            let c = symbol == "star.fill" ? Ink.orange : (symbol == "star" && !over ? Ink.line : fg)
            icon(symbol,title.isEmpty ? r.midX : x+8,r.midY,14,c)
        }
        if let countText {
            label(countText,Rect(x:r.width-48,y:0,width:34,height:r.height),12,style == .selected ? Ink.blue : Ink.sub,.medium,.right,digits:true)
        }
        label(title,Rect(x:x+padding,y:0,width:max(w+2,r.width-x-padding-5),height:r.height),13,fg,.medium)
    }
}

enum HomeItem {
    case group(String)
    case file(ProjectEntry)
}
final class ProjectTable:NSTableView {
    weak var home:HomeView?
    override func selectAll(_ sender:Any?) {
        guard allowsMultipleSelection,let home else { return }
        selectRowIndexes(home.fileRows,byExtendingSelection:false)
    }
    override func keyDown(with event:NSEvent) {
        switch event.keyCode {
        case 36,76: home?.openSelection()
        case 51,117:
            if !event.isARepeat { home?.removeSelection() }
        case 53: deselectAll(nil)
        default: super.keyDown(with:event)
        }
    }
    override func menu(for event:NSEvent) -> NSMenu? {
        let i = row(at:convert(event.locationInWindow,from:nil))
        guard let home,home.items.indices.contains(i),case .file(let entry) = home.items[i] else { return nil }
        window?.makeFirstResponder(self)
        if !isRowSelected(i) { selectRowIndexes(IndexSet(integer:i),byExtendingSelection:false) }
        return home.contextMenu(entry)
    }
}
private final class ProjectRow:NSTableCellView {
    override var isFlipped:Bool { true }
    var item:HomeItem!
    weak var home:HomeView?
    let pin = ActionButton("") {}
    let version = ActionButton("","clock.arrow.circlepath") {}
    override init(frame:NSRect) {
        super.init(frame:frame)
        addSubview(pin); addSubview(version)
        pin.actionHandler = { [weak self] in
            if let self,case .file(let project) = self.item { self.home?.perform("pin",project) }
        }
        version.actionHandler = { [weak self] in
            if let self,case .file(let project) = self.item { self.home?.perform("history",project) }
        }
        version.toolTip = "版本历史"; version.setAccessibilityLabel("版本历史")
    }
    required init?(coder:NSCoder) { fatalError() }
    func configure(_ item:HomeItem,_ parent:HomeView) {
        self.item = item; home = parent
        switch item {
        case .group(let title):
            pin.isHidden = true; version.isHidden = true; toolTip = nil
            setAccessibilityLabel(title)
        case .file(let p):
            pin.isHidden = false; version.isHidden = false
            pin.symbol = p.pinned ? "star.fill" : "star"
            pin.toolTip = p.pinned ? "取消星标" : "添加星标"
            pin.setAccessibilityLabel(pin.toolTip!)
            toolTip = p.file.path; setAccessibilityLabel("\(p.name)，\(p.count) 项任务，交付 \(p.end)")
        }
        needsDisplay = true
    }
    override func layout() {
        super.layout()
        version.frame = Rect(x:bounds.width-68,y:bounds.midY-15,width:30,height:30)
        pin.frame = Rect(x:bounds.width-34,y:bounds.midY-15,width:30,height:30)
    }
    override func draw(_ dirtyRect:Rect) {
        let w = bounds.width, h = bounds.height
        switch item! {
        case .group(let title):
            label(title,Rect(x:8,y:6,width:w-15,height:h-6),12,Ink.sub,.semibold)
        case .file(let p):
            let x = w < 690 ? w-185 : w-476
            if let table = home?.table,table.isRowSelected(table.row(for:self)) {
                box(bounds.insetBy(dx:0,dy:2),Ink.focus,7)
            }
            box(Rect(x:8,y:h/2-16,width:32,height:32),p.draft ? Ink.sand : Ink.focus,8)
            icon(p.draft ? "square.and.pencil" : "chart.bar.xaxis",24,h/2,15,p.draft ? Ink.warn : Ink.blue)
            if p.unreadChange { box(Rect(x:33,y:h/2-17,width:9,height:9),Ink.amber,4.5) }
            label(p.name,Rect(x:51,y:h/2-19,width:x-62,height:21),13.5,p.exists ? Ink.text : Ink.faint,.semibold)
            let detail = p.exists ? (p.draft ? "本地草稿 · 自动保存" : p.file.deletingPathExtension().lastPathComponent) : "文件已移动或删除 · 可从历史找回"
            label((p.unreadChange ? "有更新可回放  ·  ":"")+detail,Rect(x:51,y:h/2+2,width:x-62,height:18),11.5,p.unreadChange ? Ink.amberText : (p.exists ? Ink.sub : Ink.warn))
            if w<690 {
                label(p.end,Rect(x:x,y:0,width:95,height:h),12,Ink.text,.regular,.left,digits:true)
                box(Rect(x:8,y:h-1,width:w-16,height:1),Ink.grid)
                return
            }
            let parent = p.draft ? "草稿箱" : p.file.deletingLastPathComponent().lastPathComponent
            label(parent,Rect(x:x,y:0,width:109,height:h),12.5,Ink.sub)
            label("\(p.count)",Rect(x:x+116,y:0,width:51,height:h),12.5,Ink.sub,.regular,.center,digits:true)
            label(p.end,Rect(x:x+185,y:0,width:95,height:h),12.5,Ink.text,.regular,.left,digits:true)
            let format = DateFormatter()
            format.dateFormat = Calendar.current.isDateInToday(p.modified) ? "HH:mm" : "MM/dd HH:mm"
            label(format.string(from:p.modified),Rect(x:x+294,y:0,width:99,height:h),12,Ink.sub,.regular,.left,digits:true)
            box(Rect(x:8,y:h-1,width:w-16,height:1),Ink.grid)
        }
    }
}

final class HomeView:ProjectView,NSTableViewDelegate,NSTableViewDataSource,NSSearchFieldDelegate {
    let table = ProjectTable()
    let scroll = NSScrollView()
    let search = NSSearchField()
    let appearancePicker = NSPopUpButton()
    let resume = NSButton(checkboxWithTitle:"启动时继续上次工作",target:nil,action:nil)
    var section = 0
    var projects = [ProjectEntry]()
    var items = [HomeItem]()
    private(set) var fileRows = IndexSet()
    var selectedProjects:[ProjectEntry] {
        table.selectedRowIndexes.compactMap { row in
            if case .file(let entry) = items[row] { return entry }
            return nil
        }
    }
    private var list:ProjectList? {
        switch section {
        case 0: return .recent
        case 1: return .starred
        case 3: return .collection
        default: return nil
        }
    }
    private var removed:(list:ProjectList,entries:[ProjectEntry])?
    let selectButton = ActionButton("全选") {}
    let removeButton = ActionButton("从最近项目移除","minus.circle",.selected) {}
    let undoButton = ActionButton("撤销","arrow.uturn.backward",.selected) {}
    let names = ["最近项目","星标","草稿箱","导入合集"]
    var nav = [ActionButton]()
    var actions = [ActionButton]()
    let sample = ActionButton("打开示例计划","chart.bar.xaxis",.outline) {}
    let recent = ActionButton("继续编辑","arrow.turn.down.left",.selected) {}
    let feedback = ActionButton("问题反馈","bubble.left") {}
    let guide = ActionButton("使用帮助","questionmark.circle") {}
    let account = ActionButton("飞书账号","person.crop.circle") {}
    let update = ActionButton("检查更新","arrow.triangle.2.circlepath") {}
    let rail:CGFloat = 202
    private var stamp:Date?
    private var syncMessage:String?
    func syncNotice(_ text:String) {
        syncMessage = text; needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline:.now()+5) { [weak self] in
            if self?.syncMessage == text { self?.syncMessage = nil; self?.needsDisplay = true }
        }
    }

    override init(_ app:Planner,frame:Rect) {
        super.init(app,frame:frame)
        for (action,title,symbol) in [("new","新建计划","plus"),("open","打开项目","folder"),("import","导入计划","square.and.arrow.down")] {
            let button = ActionButton(title,symbol,action == "new" ? .primary : .outline) { [weak app] in app?.command(action) }
            if action == "new" { button.toolTip = "选择瀑布计划或敏捷看板  ⌘N" }
            actions.append(button); addSubview(button)
        }
        for (i,symbol) in ["clock","star","square.and.pencil","square.stack.3d.up"].enumerated() {
            let button = ActionButton(names[i],symbol) { [weak self] in
                guard let self else { return }
                section = i; search.stringValue = ""; removed = nil; filter(); window?.makeFirstResponder(table)
            }
            button.alignmentLeft = true; nav.append(button); addSubview(button)
        }
        resume.state = app.preferences.bool(forKey:"resumeLast") ? .on : .off
        resume.font = .systemFont(ofSize:12)
        resume.target = self; resume.action = #selector(changeStartup)
        appearancePicker.addItems(withTitles:["跟随系统","浅色","深色"])
        appearancePicker.setAccessibilityLabel("外观")
        appearancePicker.selectItem(at:app.theme)
        appearancePicker.target = self; appearancePicker.action = #selector(changeAppearance)
        sample.actionHandler = { [weak app] in app?.command("sample") }
        recent.actionHandler = { [weak self] in self?.openSelection() }
        feedback.actionHandler = { [weak app] in app?.command("feedback") }
        feedback.toolTip = "打开飞书问卷，可免登录填写"
        guide.actionHandler = { [weak app] in app?.command("help") }
        guide.alignmentLeft = true
        account.actionHandler = { [weak app] in app?.command("feishuAccount") }
        account.alignmentLeft = true
        account.toolTip = "登录或退出飞书账号"
        update.actionHandler = { [weak app] in app?.command("softwareUpdate") }
        selectButton.actionHandler = { [weak self] in
            guard let self else { return }
            window?.makeFirstResponder(table)
            if table.selectedRowIndexes == fileRows { table.deselectAll(nil) } else { table.selectAll(nil) }
        }
        removeButton.actionHandler = { [weak self] in self?.removeSelection() }
        undoButton.actionHandler = { [weak self] in self?.undoRemoval() }
        undoButton.toolTip = "撤销上一次列表移除  ⌘Z"
        search.placeholderString = "搜索项目名称或路径"
        search.sendsSearchStringImmediately = true
        search.delegate = self; search.target = self; search.action = #selector(filter)
        search.setAccessibilityLabel("搜索最近项目")
        for view in [resume,appearancePicker,sample,recent,guide,account,feedback,update,search,selectButton,removeButton,undoButton] { addSubview(view) }
        table.home = self
        let col = NSTableColumn(identifier:NSUserInterfaceItemIdentifier("project"))
        col.resizingMask = .autoresizingMask; table.addTableColumn(col)
        table.headerView = nil; table.style = .plain
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.intercellSpacing = .zero; table.backgroundColor = Ink.paper
        table.delegate = self; table.dataSource = self
        table.target = self; table.doubleAction = #selector(openSelection)
        table.allowsEmptySelection = true
        table.selectionHighlightStyle = .none
        table.setAccessibilityLabel("项目列表")
        scroll.documentView = table; scroll.drawsBackground = false; scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true; addSubview(scroll)
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc func changeStartup() {
        app.preferences.set(resume.state == .on,forKey:"resumeLast")
        for p in app.projectWindows { p.home?.resume.state = resume.state }
    }
    @objc func changeAppearance() { app.setTheme(appearancePicker.indexOfSelectedItem) }
    func reloadIfChanged() {
        let index = Library.root.appendingPathComponent("library.sqlite3")
        if let date = try? index.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
           date != stamp { reload(selecting:Set(selectedProjects.map(\.file))) }
    }
    func reload(selecting files:Set<URL>? = nil) {
        do {
            projects = try Library().projects()
            if files == nil { removed = nil }
            stamp = try Library.root.appendingPathComponent("library.sqlite3").resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
            rebuild(selecting:files)
        } catch { app.problem(error) }
    }
    @objc func filter() { rebuild(selecting:nil) }
    private func rebuild(selecting files:Set<URL>?) {
        let q = search.stringValue.clean
        let groups = [projects.filter(\.recent),projects.filter(\.pinned),projects.filter(\.draft),projects.filter { !$0.collection.isEmpty }]
        nav[3].isHidden = section != 3 && groups[3].isEmpty
        var matches = groups[section].filter { p in
            q.isEmpty || (p.name+" "+p.file.path+" "+p.collection).localizedCaseInsensitiveContains(q)
        }
        if section==3 {
            matches.sort { $0.collection == $1.collection ? $0.file.lastPathComponent.localizedStandardCompare($1.file.lastPathComponent) == .orderedAscending : $0.collection<$1.collection }
        }
        search.setAccessibilityLabel("搜索"+names[section])
        recent.title = section==3 ? "打开计划":"继续编辑"
        recent.setAccessibilityLabel(recent.title)
        table.deselectAll(nil)
        table.allowsMultipleSelection = list != nil
        items = []; fileRows = []
        var selection = IndexSet()
        var last = ""
        for entry in matches {
            let group = section==3 ? entry.collection : (!entry.recent ? "其他项目":(Calendar.current.isDateInToday(entry.opened) ? "今天" : (Calendar.current.isDateInYesterday(entry.opened) ? "昨天" : "更早")))
            if group != last { items.append(.group(group)); last = group }
            fileRows.insert(items.count)
            if files?.contains(entry.file) ?? selection.isEmpty { selection.insert(items.count) }
            items.append(.file(entry))
        }
        for (i,b) in nav.enumerated() {
            b.style = section == i ? .selected : .quiet
            b.countText = String(groups[i].count)
        }
        table.reloadData()
        table.selectRowIndexes(selection,byExtendingSelection:false)
        if files == nil && !items.isEmpty { table.scrollRowToVisible(0) }
        scroll.isHidden = items.isEmpty
        sample.isHidden = !projects.isEmpty || removed != nil
        updateSelection()
    }
    func numberOfRows(in tableView:NSTableView) -> Int { items.count }
    func tableViewSelectionDidChange(_ notification:Notification) {
        updateSelection()
    }
    private func updateSelection() {
        let all = table.selectedRowIndexes == fileRows
        selectButton.title = all ? "取消全选":"全选"
        selectButton.setAccessibilityLabel(selectButton.title)
        selectButton.toolTip = all ? "取消选择  Esc":"全选当前列表  ⌘A"
        removeButton.title = list?.rawValue ?? ""
        removeButton.setAccessibilityLabel(removeButton.title)
        removeButton.toolTip = removeButton.title+"，保留文件和版本历史  ⌫"
        undoButton.isHidden = removed == nil
        selectButton.isHidden = list == nil || fileRows.count<2
        removeButton.isHidden = list == nil || table.numberOfSelectedRows==0
        needsLayout = true; needsDisplay = true
        table.enumerateAvailableRowViews { view,_ in (view.view(atColumn:0) as? NSView)?.needsDisplay = true }
    }
    func tableView(_ tableView:NSTableView,selectionIndexesForProposedSelection proposedSelectionIndexes:IndexSet) -> IndexSet {
        proposedSelectionIndexes.intersection(fileRows)
    }
    func tableView(_ tableView:NSTableView,heightOfRow row:Int) -> CGFloat {
        if case .group = items[row] { return 34 }; return 57
    }
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("projectRow")
        let cell = tableView.makeView(withIdentifier:id,owner:self) as? ProjectRow ?? ProjectRow(frame:.zero)
        cell.identifier = id
        cell.configure(items[row],self)
        return cell
    }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy selector:Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) { openSelection(); return true }
        if selector == #selector(NSResponder.moveDown(_:)) {
            window?.makeFirstResponder(table); return true
        }
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            search.stringValue = ""; filter(); window?.makeFirstResponder(table); return true
        }
        return false
    }
    @objc func openSelection() {
        let entries = selectedProjects
        if entries.isEmpty && projects.isEmpty && removed == nil { app.command("new") }
        for entry in entries { perform("open",entry) }
    }
    func removeSelection() {
        guard let list else { return }
        remove(selectedProjects,from:list)
    }
    private func remove(_ entries:[ProjectEntry],from list:ProjectList) {
        guard !entries.isEmpty else { return }
        do {
            try Library().changeMembership(list,entries:entries,restore:false)
            removed = (list,entries)
            reload(selecting:[])
            window?.makeFirstResponder(table)
        } catch { app.problem(error) }
    }
    func undoRemoval() {
        guard let removed else { return }
        do {
            try Library().changeMembership(removed.list,entries:removed.entries,restore:true)
            self.removed = nil
            reload(selecting:Set(removed.entries.map(\.file)))
            if let first = table.selectedRowIndexes.first { table.scrollRowToVisible(first) }
            window?.makeFirstResponder(table)
        } catch { app.problem(error) }
    }
    func contextMenu(_ entry:ProjectEntry) -> NSMenu {
        let menu = NSMenu()
        if table.numberOfSelectedRows>1,let list {
            menu.addItem(Choice("在标签页中打开所选项目") { [weak self] in self?.openSelection() })
            menu.addItem(.separator())
            menu.addItem(Choice("\(list.rawValue)（\(table.numberOfSelectedRows) 项）") { [weak self] in self?.removeSelection() })
            menu.addItem(Choice("取消选择") { [weak self] in self?.table.deselectAll(nil) })
            return menu
        }
        func action(_ key:String,_ title:String) -> Choice {
            Choice(title) { [weak self] in self?.perform(key,entry) }
        }
        menu.addItem(action("open",entry.exists ? "打开项目":"查找可恢复版本"))
        if entry.exists { menu.addItem(action("openSeparate","在独立窗口打开")) }
        menu.addItem(action("pin",entry.pinned ? "取消星标":"添加星标"))
        menu.addItem(action("history","查看或恢复历史版本"))
        if entry.exists {
            let files = NSMenu()
            files.addItem(action("copy","复制为新草稿"))
            files.addItem(action("rename","重命名"))
            files.addItem(action("reveal","在 Finder 中显示"))
            let item = NSMenuItem(title:"文件管理",action:nil,keyEquivalent:"")
            item.submenu = files; menu.addItem(item)
        }
        if section==3 || section==0 || section==2 && entry.exists { menu.addItem(.separator()) }
        if section==3 { menu.addItem(action("uncollect","移出合集并保留文件")) }
        if section==0 { menu.addItem(action("hide","从最近项目移除")) }
        if section==2 && entry.exists { menu.addItem(action("trash","将草稿移到废纸篓")) }
        return menu
    }
    func perform(_ action:String,_ entry:ProjectEntry) {
        let file = entry.file
        if action=="hide" { remove([entry],from:.recent); return }
        if action=="uncollect" { remove([entry],from:.collection); return }
        if action=="pin" && section==1 { remove([entry],from:.starred); return }
        if action=="rename" || action=="trash",let open = app.projectWindows.first(where:{ $0.url == file }) {
            open.focusProject()
            open.board.flash(action=="rename" ? "请先关闭这份计划再重命名":"请先关闭这份草稿再移到废纸篓")
            return
        }
        do {
            let library = try Library()
            switch action {
            case "open":
                if FileManager.default.fileExists(atPath:file.path) { app.openProjectWindow(file) }
                else { app.historyDialog(file) }
                return
            case "openSeparate":
                let target = app.openProjectWindow(file)
                if target.url == file { target.command("splitTab") }
                return
            case "history": app.historyDialog(file); return
            case "pin": try library.setPin(!entry.pinned,for:file); reload(selecting:[file]); return
            case "reveal": NSWorkspace.shared.activateFileViewerSelecting([file]); return
            case "trash":
                guard app.alert("将「\(entry.name)」移到废纸篓？","仍可从 Finder 的废纸篓找回草稿文件。",buttons:["取消","移到废纸篓"]) == 1 else { return }
                try FileManager.default.trashItem(at:file,resultingItemURL:nil)
                try library.hideTrashedDraft(file)
            case "copy","rename":
                let data = try Data(contentsOf:file)
                var p = try readPlan(data)
                if action == "copy" {
                    p.name = String(p.name.prefix(194))+" 副本"
                    let copy = Library.draftFile()
                    try library.save(p,end:Schedule(p).end,to:copy,source:"手动",summary:"复制自 "+entry.name)
                    app.openProjectWindow(copy)
                    return
                }
                let form = Form("重命名",192)
                defer { form.dispose() }
                let input = form.input(entry.draft ? "草稿名称" : "项目与文件名称",p.name,23,19,484)
                var edition = p.edition ?? DeliveryEdition()
                let suffix = form.check("文件名附版本号",20,80,174,edition.enabled)
                suffix.isHidden = entry.draft
                guard form.run() else { return }
                p.name = input.stringValue.clean
                try require(!p.name.contains("/") && !p.name.contains(":"),"请移除名称中的斜杠或冒号。")
                if edition.enabled != (suffix.state == .on) { edition.enabled.toggle(); p.edition = edition; p.enableFlexibleDates(); p.version = 5 }
                let target = entry.draft ? file : file.deletingLastPathComponent().appendingPathComponent(edition.name(p.name)).appendingPathExtension(file.pathExtension)
                let moving = target != file
                if moving { try require(try Data(contentsOf:file) == data,"原项目已修改，请重试。") }
                try library.save(p,end:Schedule(p).end,to:target,expected:moving ? nil : data,source:"手动",summary:moving ? file.lastPathComponent+" → "+target.lastPathComponent:"重命名项目为 "+p.name,forceVersion:true,movingFrom:moving ? file : nil)
                if moving {
                    try FileManager.default.removeItem(at:file)
                    if app.preferences.string(forKey:"lastFile") == file.path { app.preferences.set(target.path,forKey:"lastFile") }
                }
            default: return
            }
            reload()
        } catch { app.problem(error) }
    }
    func refreshUpdate() {
        let service = app.coordinator.softwareUpdate
        let compact = bounds.height < 556
        update.title = service.title
        update.toolTip = service.hint
        update.setAccessibilityLabel(service.hint)
        update.isEnabled = service.enabled
        update.alignmentLeft = !compact
        update.style = .quiet
        switch service.stage {
        case .idle: update.symbol = "arrow.triangle.2.circlepath"
        case .checking: update.symbol = "xmark.circle"
        case .current: update.symbol = "checkmark.circle"
        case .available:
            update.symbol = "arrow.down.circle"
            update.style = .selected
            if compact { update.title = "下载新版" }
        case .downloading:
            update.symbol = "xmark.circle"
            update.style = .selected
        case .ready:
            update.symbol = "arrow.clockwise"
            update.style = .primary
        case .preparing,.installing: update.symbol = "hourglass"
        }
    }
    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        for (i,button) in actions.enumerated() { button.frame = Rect(x:17,y:74+CGFloat(i)*44,width:rail-34,height:35) }
        for (i,button) in nav.enumerated() { button.frame = Rect(x:17,y:232+CGFloat(i)*(h<520 ? 34:39),width:rail-34,height:34) }
        let compactRail = h<556, grouped = h<594
        let separate = h >= 632
        feedback.isHidden = grouped
        feedback.alignmentLeft = separate
        feedback.frame = Rect(x:separate ? 17:rail/2+2,y:h-165,width:separate ? rail-34:rail/2-16,height:32)
        account.title = compactRail ? "":"飞书账号"
        account.alignmentLeft = !compactRail
        account.frame = Rect(x:17,y:compactRail ? h-128:(grouped ? h-165:(separate ? h-239:h-202)),width:compactRail ? 30:(grouped ? 106:rail-34),height:32)
        guide.title = grouped ? "":"使用帮助"
        guide.toolTip = "使用帮助"
        guide.alignmentLeft = separate
        guide.frame = Rect(x:compactRail ? 50:(grouped ? rail-57:17),y:compactRail ? h-128:(separate ? h-202:h-165),width:compactRail ? 30:(grouped ? 40:(separate ? rail-34:rail/2-18)),height:32)
        update.frame = Rect(x:compactRail ? 83:17,y:h-128,width:compactRail ? rail-100:rail-34,height:32)
        refreshUpdate()
        resume.frame = Rect(x:20,y:h-80,width:rail-24,height:24)
        appearancePicker.frame = Rect(x:68,y:h-48,width:rail-82,height:27)
        search.frame = Rect(x:w-263,y:24,width:231,height:28)
        recent.frame = Rect(x:w-388,y:22,width:109,height:32)
        recent.isHidden = w<825 || table.numberOfSelectedRows != 1
        scroll.frame = Rect(x:rail+24,y:112,width:w-rail-50,height:max(0,h-156))
        table.tableColumns.first?.width = scroll.contentSize.width
        sample.frame = Rect(x:rail+(w-rail)/2-79,y:min(h-80,h*0.5+94),width:158,height:35)
        var edge = w-27
        let compact = w<720 && !undoButton.isHidden
        undoButton.symbol = compact ? "":"arrow.uturn.backward"
        removeButton.symbol = compact ? "":"minus.circle"
        let removeWidth:CGFloat = list == .recent ? 133:105
        let controls:[(ActionButton,CGFloat)] = [(removeButton,removeWidth-(compact ? 25:0)),(selectButton,71),(undoButton,compact ? 50:78)]
        for (button,width) in controls where !button.isHidden {
            button.frame = Rect(x:edge-width,y:h-37,width:width,height:30)
            edge -= width+5
        }
    }
    override func draw(_ dirtyRect:Rect) {
        let w = bounds.width,h = bounds.height
        box(bounds,Ink.paper); box(Rect(x:0,y:0,width:rail,height:h),Ink.rail)
        box(Rect(x:rail-1,y:0,width:1,height:h),Ink.rule)
        logo(Rect(x:23,y:20,width:31,height:31))
        label("APlus Project",Rect(x:64,y:14,width:rail-72,height:25),17,Ink.text,.semibold)
        label("版本 \(appVersion)",Rect(x:65,y:37,width:100,height:17),11,Ink.sub,.medium)
        line(20,215,rail-20,215,Ink.rule)
        line(20,h-88,rail-20,h-88,Ink.rule)
        label("外观",Rect(x:24,y:h-49,width:42,height:25),12,Ink.sub)
        let titleEnd = (recent.isHidden ? search.frame : recent.frame).minX-12
        label(names[section],Rect(x:rail+30,y:18,width:titleEnd-rail-30,height:39),21,Ink.text,.semibold)
        if !items.isEmpty {
            let x = scroll.frame.minX+scroll.contentSize.width-476
            let headers = scroll.contentSize.width<690 ? [("项目名称",rail+32),("预计交付",x+291)]:[("项目名称",rail+32),("文件位置",x),("任务数",x+123),("预计交付",x+185),("最近修改",x+294)]
            for (i,(name,pos)) in headers.enumerated() {
                let next = i+1 < headers.count ? headers[i+1].1 : w-32
                label(name,Rect(x:pos,y:77,width:next-pos-6,height:29),12,Ink.sub,.medium)
            }
            line(rail+32,111,w-32,111,Ink.rule)
        } else {
            let center = rail+(w-rail)/2
            let cy = min(h-80,h*0.5+94)
            if projects.isEmpty && removed == nil {
                let r = Rect(x:center-133,y:cy-227,width:266,height:124)
                box(r,Ink.rule,12); box(r.insetBy(dx:1,dy:1),Ink.head,11)
                label("任务计划",Rect(x:r.minX+16,y:r.minY+4,width:100,height:26),11,Ink.sub,.semibold)
                for i in 0..<4 {
                    let y = r.minY+33+CGFloat(i)*22
                    box(Rect(x:r.minX+12,y:y,width:r.width-24,height:1),Ink.rule)
                    box(Rect(x:r.minX+16,y:y+9,width:[56,36,44,49][i],height:4),Ink.split,2)
                    if i == 3 { diamond(r.maxX-30,y+11,5.5,Ink.orange) }
                    else { box(Rect(x:r.minX+94+CGFloat(i)*44,y:y+7,width:[43,68,53][i],height:8),[Ink.done,Ink.blue,Ink.bar][i],3) }
                }
                label("从第一份计划开始",Rect(x:rail,y:cy-85,width:w-rail,height:31),18,Ink.text,.semibold,.center)
                label("新建空白计划，或将 Excel、CSV 和 Project XML 拖到这里",Rect(x:rail,y:cy-52,width:w-rail,height:24),13,Ink.sub,.regular,.center)
            } else {
                let title = search.stringValue.isEmpty ? ["打开项目后可在这里继续编辑","点击项目旁的星标，即可在这里快速找到它","录入第一项任务后，草稿会自动出现在这里","尚未添加项目"][section] : "没有匹配的项目"
                label(title,Rect(x:rail,y:h/2,width:w-rail,height:34),14,Ink.sub,.medium,.center)
            }
        }
        if !items.isEmpty || removed != nil || syncMessage != nil || app.syncingFeishu {
            let left = rail+32
            let right = [undoButton,selectButton,removeButton].first(where:{ !$0.isHidden })?.frame.minX ?? w-24
            let width = right-left-6
            let n = table.numberOfSelectedRows
            let text:String
            if let notice = syncMessage ?? app.coordinator.feishuActivity { text = notice }
            else if n>1 {
                text = "已选 \(n) / \(fileRows.count)" + (width>315 ? "     ↩ 分页打开    ⌫ 移除    Esc 取消":"")
            } else if let removed,n==0 {
                text = "已移除 \(removed.entries.count) 项" + (width>275 ? "     文件与历史已保留    ⌘Z 撤销":"")
            } else {
                let tip = list == nil ? "双击或回车打开，右键管理草稿":"⌘ 点选    ⇧ 连选    ⌘A 全选"
                text = "\(fileRows.count) 个项目" + (width>269 ? "     "+tip:"")
            }
            line(left,h-44,w-30,h-44,Ink.rule)
            label(text,Rect(x:left,y:h-36,width:width,height:28),12,n>1 ? Ink.blue:Ink.sub,.medium)
        }
    }
}
