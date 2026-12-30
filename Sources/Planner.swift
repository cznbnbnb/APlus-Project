import Cocoa
import UniformTypeIdentifiers

class ProjectView:NSView {
    unowned let app:Planner
    override var isFlipped:Bool { true }
    override var isOpaque:Bool { true }
    init(_ app:Planner,frame:Rect) {
        self.app = app
        super.init(frame:frame)
        autoresizingMask = [.width,.height]
        registerForDraggedTypes([.fileURL,.taskGroup])
    }
    required init?(coder:NSCoder) { fatalError() }

    func droppedFiles(_ items:[NSPasteboardItem]?) -> [URL] {
        (items ?? []).compactMap { item in
            guard let path = item.string(forType:.fileURL),let file = URL(string:path),file.isFileURL,
                  ["aproj",legacyExtension,"json","xlsx","csv","tsv","txt","xml","xls","mpp"].contains(file.pathExtension.lowercased()) else { return nil }
            return file.resolvingSymlinksInPath()
        }
    }
    override func draggingEntered(_ sender:NSDraggingInfo) -> NSDragOperation {
        if let b = self as? Board,b.presentation != nil || b.review != nil { return [] }
        if self is Board,sender.draggingPasteboard.types?.contains(.taskGroup) == true {
            return (sender.draggingSource as? Board) === self ? []:.copy
        }
        return droppedFiles(sender.draggingPasteboard.pasteboardItems).isEmpty ? [] : .copy
    }
    override func performDragOperation(_ sender:NSDraggingInfo) -> Bool {
        if let board = self as? Board,let data = sender.draggingPasteboard.data(forType:.taskGroup) {
            guard (sender.draggingSource as? Board) !== board else { return false }
            let row = board.rowAt(convert(sender.draggingLocation,from:nil).y)
            DispatchQueue.main.async { [weak board] in
                board?.window?.makeKeyAndOrderFront(nil)
                board?.receiveGroup(data,at:row)
            }
            return true
        }
        let files = droppedFiles(sender.draggingPasteboard.pasteboardItems)
        guard !files.isEmpty else { return false }
        DispatchQueue.main.async { [weak app] in
            guard let app,app.ready else { return }
            for file in files { app.openProjectWindow(file) }
        }
        return true
    }
}

final class Choice: NSMenuItem, NSMenuItemValidation {
    var availability:((Choice)->String?)?
    func validateMenuItem(_ menuItem:NSMenuItem) -> Bool {
        guard let availability else { return true }
        toolTip = availability(self)
        return toolTip == nil
    }
    let callback: ()->Void
    init(_ title:String,_ shortcut:String = "",_ modifiers:NSEvent.ModifierFlags = [.command],check:Bool = false,action:@escaping ()->Void) {
        callback = action
        super.init(title:title,action:#selector(run),keyEquivalent:shortcut)
        target = self
        keyEquivalentModifierMask = modifiers
        state = check ? .on : .off
    }
    required init(coder:NSCoder) { fatalError() }
    @objc func run() { callback() }
}

final class Planner: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var plan:Plan, schedule:Schedule
    var url:URL? {
        didSet {
            if oldValue != url { watchDocument() }
        }
    }
    var original:Data?, dirty = false
    var demo:Plan?
    struct EditState {
        var plan:Plan
        var position:Workspace?
        var columnView:PlanLayout.View?
        var columnOffset:CGFloat = 0
        var cardOrder:[Int]?
    }
    var past = [EditState](), future = [EditState]()
    var trial:Trial?
    var board:Board!
    var home:HomeView!
    var lastRecovery:Recovery?
    let preferences:UserDefaults = ProcessInfo.processInfo.environment["APLUS_PROJECT_HOME"] == nil
        ? .standard : UserDefaults(suiteName:"local.aplus.project.test.\(ProcessInfo.processInfo.processIdentifier)")!
    var cachedViews:LocalViews?
    var viewsModified:Date?
    var settingsModified:Date?
    lazy var highlightToday = !preferences.bool(forKey:"highlightToday.off")
    var window:NSWindow!
    private var pending = [URL]()
    var recoveryLocation = Recovery.location
    weak var owner:Planner?
    var otherWindows = [Planner]()
    weak var lastActive:Planner?
    var foregroundFile:URL?
    private var openingSession = false
    var coordinator:Planner { owner ?? self }
    var projectWindows:[Planner] { ([coordinator]+coordinator.otherWindows).filter(\.ready) }
    private var observedModification:Date?
    private var watch:Timer?
    private var documentWatch:DispatchSourceFileSystemObject?
    private var refreshScheduled = false
    var modal = false
    var syncClock:Timer?
    lazy var softwareUpdate = MacSoftwareUpdate(self)
    var feishuActivity:String? {
        didSet {
            for p in projectWindows { p.board?.needsDisplay = true; p.home?.needsDisplay = true }
            syncClock?.invalidate(); syncClock = nil
            if feishuActivity != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                syncClock = Timer.scheduledTimer(withTimeInterval:1/24,repeats:true) { [weak self] _ in
                    for p in self?.projectWindows ?? [] where !p.showingHome && p.window.isVisible { p.board.setNeedsDisplay(Rect(x:0,y:0,width:p.board.bounds.width,height:p.board.top)) }
                }
            }
        }
    }
    var syncingFeishu:Bool { coordinator.feishuActivity != nil }
    var feishu = FeishuClient()
    var ready = false
    var defaultLayout:PlanLayout? {
        guard let bytes = preferences.data(forKey:"defaultLayout") else { return nil }
        do {
            var value = try JSONDecoder().decode(PlanLayout.self,from:bytes)
            try value.validate()
            // Label choices belong to the current document. Start new plans with a clean chart.
            value.visibleCaptions = GanttField.standard
            return value
        } catch {
            NSLog("APlus Project 无法加载上次排版，使用默认设置。%@",error.localizedDescription)
            return nil
        }
    }
    override init() {
        let start = Plan.sample()
        plan = start
        demo = start
        schedule = try! Schedule(start)
        super.init()
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        // AppKit briefly selects each restored project while rebuilding the tab strip.
        openingSession = true
        defer {
            openingSession = false
            for page in projectWindows where page.window.isKeyWindow { page.recordForeground() }
        }
        #if APLUS_BACKGROUND_TESTS
        NSApp.setActivationPolicy(.accessory)
        #else
        NSApp.setActivationPolicy(.regular)
        #endif
        if !refreshPersonalSettings() { setTheme(theme,save:false) }
        plan.layout = defaultLayout
        setupMenu()
        createWindow()
        // Snapshot previous recovery files before opening any new tab writes its own.
        var records = [URL]()
        do {
            let folder = Library.root.appendingPathComponent("Windows")
            if FileManager.default.fileExists(atPath:folder.path) {
                records = try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil).filter { $0.pathExtension == "json" }
            }
        } catch { problem(error) }
        if FileManager.default.fileExists(atPath:recoveryLocation.path) { records.insert(recoveryLocation,at:0) }
        if !records.isEmpty {
            showHome()
            for record in records {
                let tab = spawnWindow(recovery:record,in:projectTabGroup)
                tab.startSession()
                if tab.showingHome { tab.window.close() }
            }
        } else if pending.isEmpty { startSession() }
        else { showHome() }
        for file in pending { activePlanner.openProjectWindow(file) }
        pending.removeAll()
        if preferences === UserDefaults.standard { softwareUpdate.startAutomaticChecks() }
    }
    private func createWindow(in group:NSWindowTabGroup? = nil) {
        let available = NSScreen.main?.visibleFrame.size ?? NSSize(width:1440,height:900)
        let frame = Rect(x:0,y:0,width:min(1590,available.width - 36),height:min(932,available.height - 64))
        let page = ProjectWindow(contentRect:frame,styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        window = page
        #if APLUS_BACKGROUND_TESTS
        window.prepareForBackgroundTest()
        #endif
        window.tabbingIdentifier = "local.aplus.project"
        window.title = "APlus Project"
        window.titleVisibility = .hidden
        window.toolbarStyle = .unifiedCompact
        window.toolbar = NSToolbar(identifier:"ProjectTabs")
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = Ink.tabRail
        let tabs = NSTitlebarAccessoryViewController()
        tabs.layoutAttribute = .leading
        page.strip.frame = Rect(x:0,y:0,width:frame.width-112,height:40)
        tabs.view = page.strip
        window.addTitlebarAccessoryViewController(tabs)
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width:620,height:500)
        board = Board(self,frame:frame)
        window.contentView = board
        window.delegate = self
        if let group {
            group.addWindow(window)
        } else {
            // Keep explicit new windows separate even when macOS prefers tabs.
            window.tabbingMode = .disallowed
            window.center()
            if owner == nil && preferences === UserDefaults.standard { window.setFrameAutosaveName("APlusProjectMain") }
            if owner != nil,let existing = coordinator.activePlanner.window {
                window.setFrame(existing.frame,display:false)
                _ = window.cascadeTopLeft(from:Point(x:existing.frame.minX,y:existing.frame.maxY))
            }
        }
        focusProject()
        window.tabbingMode = .automatic
        if window.tabGroup?.isTabBarVisible == false { window.toggleTabBar(nil) }
        window.makeFirstResponder(board)
        if preferences === UserDefaults.standard { NSApp.activate(ignoringOtherApps:true) }
        ready = true
        watch = Timer.scheduledTimer(withTimeInterval:1.2,repeats:true) { [weak self] _ in
            guard let self,self.trial == nil,self.board.review == nil,self.board.presentation == nil,!self.modal,NSApp.modalWindow == nil else { return }
            if self.isFrontTab { self.coordinator.refreshPersonalSettings(); self.reloadViewsIfChanged() }
            if self.showingHome { if self.isFrontTab { self.home.reloadIfChanged() }; return }
            if self.isFrontTab { self.recordForeground(); self.rememberSession() }
            guard let url = self.url,!self.dirty,self.board.editor == nil,self.board.datePicker == nil,self.board.drag == nil,
                  let stamp = try? url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
                  self.observedModification != stamp else { return }
            if self.canRefresh {
                if self.documentWatch == nil { self.watchDocument() }
                self.observedModification = stamp
                self.refreshExternal()
            }
        }
    }
    @discardableResult
    func spawnWindow(recovery:URL? = nil,in group:NSWindowTabGroup? = nil) -> Planner {
        let child = Planner()
        child.owner = coordinator
        child.recoveryLocation = recovery ?? Library.root.appendingPathComponent("Windows").appendingPathComponent(UUID().uuidString+".json")
        coordinator.otherWindows.append(child)
        child.createWindow(in:group)
        if recovery == nil && group == nil { child.showHome() }
        return child
    }
    func applicationDockMenu(_ sender:NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(Choice("新建窗口") { [weak self] in self?.spawnWindow() })
        menu.addItem(Choice("新建项目标签页") { [weak self] in self?.activePlanner.command("new") })
        return menu
    }
    func application(_ sender:NSApplication,openFile filename:String) -> Bool {
        let file = fileURL(filename)
        if window == nil { pending.append(file) }
        else { activePlanner.openProjectWindow(file) }
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        defer { softwareUpdate.restoreInstallIfCancelled() }
        if syncingFeishu {
            _ = alert("飞书仍在后台同步","可以继续编辑或切换项目。请等同步结束后再退出应用。")
            return .terminateCancel
        }
        for p in projectWindows where !p.allowSwitch() { return .terminateCancel }
        guard askBeforeCloudClose(projectWindows,quitting:true) else { return .terminateCancel }
        let files = projectWindows.compactMap { $0.url?.path }
        preferences.set(files,forKey:"openFiles")
        saveTabGroups()
        if files.isEmpty { preferences.removeObject(forKey:"lastFile") }
        for p in projectWindows { p.finishSession() }
        return softwareUpdate.leavingApplication()
    }
    func windowShouldClose(_ sender:NSWindow) -> Bool {
        if projectWindows.count>1 { return allowSwitch() && askBeforeCloudClose([self]) }
        if showingHome { return true }
        if allowSwitch() && askBeforeCloudClose([self]) { showHome() }
        return false
    }
    func windowDidResignKey(_ notification:Notification) {
        board?.kanban?.canvas?.manualSelection.removeAll()
        board?.kanban?.canvas?.stopGesture()
        board?.stopReplay()
        board?.dismissMarker()
        board?.releaseSpace()
        board.pendingLink?.cancel()
        // A release in another window may never reach this board.
        if board.drag != nil || board.panOrigin != nil { board.cancelOperation(nil) }
        if ready { rememberSession() }
    }
    func windowDidMiniaturize(_ notification:Notification) {
        if coordinator.foregroundFile == url { coordinator.foregroundFile = nil }
    }
    func windowWillClose(_ notification:Notification) {
        if coordinator.foregroundFile == url { coordinator.foregroundFile = nil }
        board?.stopReplay()
        watch?.invalidate(); documentWatch?.cancel(); ready = false
        finishSession()
        // AppKit can lay out a closing tab again during its animation. Detach the
        // views before releasing the Planner they reference without retaining.
        window.contentView = nil
        window.delegate = nil
        owner?.otherWindows.removeAll { $0 === self }
    }
    // Watching the parent directory can prompt for access to all of Documents.
    // Watch only the open project and reattach after an atomic save replaces it.
    private func watchDocument() {
        documentWatch?.cancel(); documentWatch = nil
        observedModification = nil
        guard let url else { return }
        let fd = Darwin.open(url.path,O_EVTONLY)
        guard fd >= 0 else { return }
        let replaced:DispatchSource.FileSystemEvent = [.delete,.rename,.revoke]
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,eventMask:replaced.union(.write),queue:.main)
        source.setCancelHandler { Darwin.close(fd) }
        source.setEventHandler { [weak self] in
            guard let self,let event = self.documentWatch?.data else { return }
            if !event.isDisjoint(with:replaced) { self.watchDocument() }
            self.scheduleRefresh()
        }
        documentWatch = source
        source.resume()
    }
    deinit { documentWatch?.cancel() }
    func scheduleRefresh() {
        guard !refreshScheduled,url != nil else { return }
        refreshScheduled = true
        let animate = board.followingAllowed
        DispatchQueue.main.asyncAfter(deadline:.now()+0.075) { [weak self] in
            guard let self else { return }
            self.refreshScheduled = false
            if self.ready { self.refreshExternal(animate:animate) }
        }
    }
    func applicationDidResignActive(_ notification:Notification) { foregroundFile = nil }
    func applicationDidBecomeActive(_ notification:Notification) {
        for p in projectWindows where p.isFrontTab {
            p.board.today = .today
            if p.showingHome { p.home.reloadIfChanged() } else { p.refreshExternal(animate:false) }
            p.recordForeground()
        }
    }
    func recordForeground() {
        guard ready,NSApp.isActive,window.isKeyWindow,!modal,!coordinator.openingSession else { return }
        guard !showingHome,let url,let original else { coordinator.foregroundFile = nil; return }
        guard coordinator.foregroundFile != url else { return }
        do {
            try Library().visit(url,displaying:original)
            coordinator.foregroundFile = url
        } catch { board.flash("无法记录回放起点 · "+error.localizedDescription) }
    }
    var canRefresh:Bool {
        ready && !showingHome && trial == nil && board.review == nil && board.presentation == nil &&
        !dirty && board.relationPlan == nil && !modal && NSApp.modalWindow == nil && board.editor == nil && board.draftBase == nil &&
        board.datePicker == nil && board.cellMenu == nil && board.drag == nil && board.reorder == nil && !board.movingHeader &&
        board.kanban?.isEditingCard != true
    }
    private func displayUpdate(_ new:Plan,_ updated:Schedule) {
        let layout = new.layout ?? PlanLayout()
        if board.localLayout == nil && new.layout != plan.layout && board.prefs != layout {
            board.prefs = layout
            if !board.columns.contains(board.column) { board.column = .title }
            board.needsLayout = true
        }
        plan = new; schedule = updated
        if draft { updateTitle() }
        board.refresh()
    }
    func refreshExternal(animate:Bool = true) {
        guard canRefresh,let url,let bytes = try? Data(contentsOf:url),bytes != original else { return }
        do {
            let (new,updated) = try readScheduledPlan(bytes)
            let library = try Library()
            guard try library.opened(new,end:updated.end,file:url,bytes:bytes) else { scheduleRefresh(); return }
            let notice = try library.replayNotice(url)
            let prior = board.replayNotice?.last
            let incoming = notice?.unread == true && notice?.last != prior
            let canPlay = incoming && animate && board.followingAllowed
            let showCards = incoming && animate && board.kanban != nil
            let priorFrames = showCards ? board.kanban!.visibleCardFrames():[:]
            let latest = try notice.flatMap { note in
                incoming && (note.first == note.last || prior == note.last-1)
                    ? try library.replayVersions(url,from:note.last,through:note.last).first : nil
            }
            let transition = incoming ? try ReplayTransition(plan,new,before:schedule,after:updated,moved:latest?.moved) : nil
            var previous = plan
            previous.layout = new.layout
            if previous != new { past.removeAll(); future.removeAll() }
            let nearby = board.selected.flatMap { schedule.outline.index[$0] }
            original = bytes
            board.endFeedback()
            displayUpdate(new,updated)
            board.setNotice(notice)
            if board.selected == nil,let nearby { board.selectNeighbor(at:nearby) }
            if let transition {
                let priorMarks = board.replayLegend.hidden ? ReplayMarks():board.replayLegend.marks
                var marks = priorMarks
                marks.record(transition.items,in:updated)
                board.setReplayMarks(marks)
                if showCards,let cards = board.kanban {
                    cards.showChanges(transition.items,from:priorFrames,source:(notice?.actor ?? "外部")+" 已保存")
                } else if canPlay { board.follow(transition,previousMarks:priorMarks) }
                else { board.stopReplay() }
            } else { board.stopReplay() }
        } catch { board.flash("已保留当前计划 · "+error.localizedDescription) }
    }
    func alert(_ message:String, _ detail:String = "", buttons:[String] = ["好"]) -> Int {
        let a = NSAlert()
        a.messageText = message; a.informativeText = detail
        for b in buttons { a.addButton(withTitle:b) }
        #if APLUS_BACKGROUND_TESTS
        a.window.prepareForBackgroundTest()
        #endif
        let wasModal = modal; modal = true; defer { modal = wasModal }
        return a.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }
    func problem(_ error:Error) { _ = alert("操作未完成",error.localizedDescription) }
    func allowSwitch() -> Bool {
        guard ready && !showingHome else { return true }
        board.datePicker?.close()
        board.presentation?.finish()
        if board.review != nil {
            guard alert("退出建议预览？","尚未采用的建议不会写入文件。",buttons:["继续预览","放弃建议"]) == 1 else { return false }
            board.finishReview(adopt:false)
        }
        guard board.resolveRelations(),resolveTrial(), board.finishEdit() else { return false }
        if let draft = board.cardDraft {
            let title = String(draft.title.prefix(60))
            guard alert("还有一张卡片未添加","「\(title)」只保留在当前标签页。",buttons:["继续编辑","放弃这张草稿并关闭"]) == 1 else {
                if board.kanban == nil { board.switchView(board.cardView.mode) }
                board.kanban?.edit()
                return false
            }
        }
        if dirty {
            switch alert("仍有未保存的修改","上一次写入没有成功，可另存为副本。",
                         buttons:["另存为","取消","放弃未保存的修改"]) {
            case 0: if !save(as:true) { return false }
            case 2: break
            default: return false
            }
        }
        if let url {
            var scene = board.savedWorkspace
            let key = board.replayLegend
            if let original,!key.marks.isEmpty {
                scene.replayMarks = .init(revision:original.projectRevision,marks:key.marks,hidden:key.hidden)
            }
            do { try Library().store(scene,for:url) }
            catch { problem(error); return false }
        }
        return true
    }
    func usePlan(_ new:Plan, file:URL? = nil, bytes:Data? = nil, sample:Bool = false) throws {
        let checked = try Schedule(new)
        var scene:Workspace?
        var replay:ReplayNotice?
        if let file, let bytes {
            let library = try Library()
            try library.opened(new,end:checked.end,file:file,bytes:bytes)
            scene = try library.workspace(for:file)
            replay = try library.replayNotice(file)
        }
        plan = new; schedule = checked; url = file; original = bytes
        if file == nil && new.layout == nil { plan.layout = defaultLayout }
        dirty = false
        demo = sample ? plan : nil; past = []; future = []
        if showingHome {
            board.frame = window.contentView!.bounds
            window.contentView = board
        }
        board.refresh(reset:true)
        if let scene {
            board.restore(scene)
            if let stored = scene.replayMarks,stored.revision == bytes?.projectRevision {
                board.setReplayMarks(stored.marks,hidden:stored.hidden)
            }
        }
        board.setNotice(replay)
        board.revealDependencies()
        window.makeFirstResponder(board)
        updateFile()
        rememberSession()
    }
    func updateFile() {
        guard window != nil else { return }
        recordForeground()
        observedModification = nil
        window.representedURL = draft ? nil : url
        updateTitle()
        window.isDocumentEdited = dirty
        if let url {
            if !draft && preferences === UserDefaults.standard { NSDocumentController.shared.noteNewRecentDocumentURL(url) }
            preferences.set(url.path,forKey:"lastFile")
        }
        board.needsDisplay = true
    }
    @discardableResult
    func openProjectWindow(_ input:URL) -> Planner {
        let file = input.standardizedFileURL.resolvingSymlinksInPath()
        if let found = projectWindows.first(where:{ $0.url == file }) {
            found.focusProject()
            return found
        }
        if ["xlsx","csv","tsv","txt","xml","xls","mpp"].contains(file.pathExtension.lowercased()) {
            importFile(file)
            return self
        }
        do {
            let data = try Data(contentsOf:file)
            return try openPlan(readPlan(data),file:file,bytes:data)
        } catch {
            if let versions = try? Library().revisions(file), !versions.isEmpty {
                if alert("无法打开「\(file.lastPathComponent)」",error.localizedDescription+"\n本机保留了 \(versions.count) 个版本，可以另存为副本。",
                         buttons:["查看版本历史","取消"]) == 0 { historyDialog(file) }
            } else { problem(error) }
            return self
        }
    }
    func openFile() {
        modal = true; defer { modal = false }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["aproj",legacyExtension].compactMap { UTType(filenameExtension:$0) } + [.json] + importTypes
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for file in panel.urls { openProjectWindow(file) }
    }
    func outputURL(_ ext:String) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension:ext) ?? .data]
        panel.nameFieldStringValue = (plan.edition ?? DeliveryEdition()).name(plan.name).replacingOccurrences(of:"/",with:"-") + "." + ext
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url?.resolvingSymlinksInPath() : nil
    }
    func autosave(source:String,summary:String,force:Bool = false) throws {
        guard trial == nil, url != nil || dirty || !plan.tasks.isEmpty else { return }
        let file = url ?? Library.draftFile()
        let library = try Library()
        do {
            original = try library.save(plan,end:schedule.end,to:file,expected:original,source:source,
                                        summary:summary,forceVersion:force)
        } catch let failure as Issue where failure.code == "stale_project" {
            guard let original,let bytes = try? Data(contentsOf:file),original != bytes else { throw failure }
            let base = try readPlan(original), disk = try readPlan(bytes)
            let merged:Plan, computed:Schedule
            do {
                var changes = try ConcurrentPlan(base:base,local:plan,disk:disk)
                if !changes.conflicts.isEmpty {
                    var detail = changes.conflicts.prefix(3).joined(separator:"\n\n")
                    if changes.conflicts.count>3 { detail += "\n共 \(changes.conflicts.count) 处冲突。" }
                    detail += "\n\n其余修改会自动合并。另存草稿可单独保留当前窗口的版本。"
                    switch alert("同一处内容被同时修改",detail,buttons:["保留我的修改","使用文件修改","另存草稿"]) {
                    case 0: break
                    case 1: changes = try ConcurrentPlan(base:base,local:plan,disk:disk,preferLocal:false)
                    default: throw Issue("已选择分开保存两个版本。")
                    }
                }
                merged = changes.plan
                computed = try Schedule(merged)
            } catch {
                // An edit/delete conflict or incompatible outlines have no safe merged order.
                let copy = Library.draftFile()
                self.original = try library.save(plan,end:schedule.end,to:copy,source:source,summary:"并发修改 · 保留本地版本")
                url = copy; demo = nil; dirty = false
                if !board.personalViews.isEmpty { board.storePersonalViews() }
                updateFile(); rememberSession()
                _ = alert("你的修改已另存为草稿",error.localizedDescription+"\n当前窗口正在编辑草稿。原文件保留了外部修改。")
                return
            }
            // The user may have spent time choosing a value. Compare again under
            // the normal file lock, never overwrite a newer version blindly.
            self.original = try library.save(merged,end:computed.end,to:file,expected:bytes,source:source,
                                             summary:"合并外部修改 · "+summary,forceVersion:force)
            var previous = disk
            previous.layout = merged.layout
            past = previous == merged ? []:[EditState(plan:previous)]
            future.removeAll()
            displayUpdate(merged,computed)
            board.flash("已合并文件更新 · 你的修改已保存")
        }
        let changedFile = url != file
        url = file; dirty = false; demo = nil
        if changedFile && !board.personalViews.isEmpty { board.storePersonalViews() }
        if board.replayNotice != nil {
            board.setNotice(try library.replayNotice(file))
            if board.replayNotice == nil { board.priorChangeView = nil; board.replayPaused = false }
        }
        if changedFile || draft { updateFile() }
        else { window?.isDocumentEdited = false }
        rememberSession()
    }
    @discardableResult
    func save(as saveAs:Bool) -> Bool {
        guard board.kanban?.finishQuick(saving:true) != false else { return false }
        guard trial == nil else { board.flash("试排不会自动保存，请点底部「采用试排」"); return false }
        modal = true; defer { modal = false }
        let choose = saveAs || url == nil || draft
        guard let file = choose ? outputURL("aproj") : url else { return false }
        do {
            try saveDocument(to:file,copy:saveAs)
            board.flash(board.cardDraft == nil ? "项目已保存":"项目已保存 · 还有一张卡片未添加，可在卡片页继续草稿。")
            return true
        } catch { problem(error); return false }
    }
    func saveDocument(to file:URL,copy:Bool) throws {
        try require(trial == nil,"请先完成试排。")
        try require(!projectWindows.contains { $0 !== self && $0.url == file },"该文件已打开，请换一个文件名。")
        if file == url {
            try autosave(source:"手动",summary:"保存项目")
            return
        }
        let library = try Library()
        let from = !copy && draft && file != url ? url : nil
        if let from { try require(try Data(contentsOf:from) == original,"草稿已被修改，请重新打开或另存为副本。") }
        let bytes = try library.save(plan,end:schedule.end,to:file,expected:file == url ? original : nil,
                                     replace:true,source:"手动",summary:copy ? "另存为副本" : "保存项目",movingFrom:from)
        original = bytes; url = file; dirty = false; demo = nil
        if !board.personalViews.isEmpty { board.storePersonalViews() }
        board.setNotice(try library.replayNotice(file))
        updateFile()
        try library.store(board.workspace,for:file)
        rememberSession()
        if let from { try FileManager.default.removeItem(at:from) }
    }
    func issueEdition() {
        guard trial == nil,board.finishEdit() else { return }
        var next = plan
        let old = next.edition?.number ?? (draft || url == nil ? 0:1)
        let edition = DeliveryEdition(enabled:true,number:old+1)
        let name = edition.name(next.name).replacingOccurrences(of:"/",with:"-")
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension:"aproj") ?? .data]
        panel.nameFieldStringValue = name+".aproj"
        panel.message = "保留当前文件，输出新交付版。后续编辑仍在当前计划中。"
        guard panel.runModal() == .OK,let target = panel.url?.resolvingSymlinksInPath() else { return }
        do {
            try require(target != url,"交付版请使用新的文件名。")
            next.edition = edition; next.enableFlexibleDates(); next.version = 5
            try Library().save(next,end:schedule.end,to:target,replace:true,source:"手动",summary:"交付 "+target.lastPathComponent)
            try apply(next,summary:"交付 "+target.lastPathComponent,force:true)
            board.flash("已交付 "+target.lastPathComponent)
        } catch { problem(error) }
    }
    func export(_ format:String) {
        modal = true; defer { modal = false }
        guard let out = outputURL(format) else { return }
        do {
            try require(out != url, "请选择不同的导出文件。")
            try saveFile(exportData(plan,format:format,source:trial == nil && !dirty ? original:nil),to:out,replace:true)
            board.flash("已导出 " + out.lastPathComponent)
        } catch { problem(error) }
    }
    func apply(_ next:Plan, remember:Bool = true,source:String = "手动",summary:String? = nil,force:Bool = false) throws {
        board.stopReplay()
        if plan == next && !force { return }
        var new = next
        if url == nil, demo == nil, plan.name == "未命名计划",new.name == plan.name,let first = new.tasks.first {
            new.name = String(first.title.prefix(90))
        }
        let validated = try Schedule(new)
        if remember { try validated.validatePhaseEdit(from:schedule) }
        let impact = try Impact(plan,new,after:validated,before:schedule)
        if remember {
            let structural = impact.orderChanged || zip(plan.tasks,new.tasks).contains { $0.parentId != $1.parentId || $0.phase != $1.phase }
            past.append(EditState(plan:plan,position:structural ? board.workspace : nil))
            if past.count > 80 { past.removeFirst() }
            future.removeAll()
        }
        if board.kanban == nil,!board.browsing,remember,let id = board.selected,impact.updated.contains(id) { board.retained = id }
        let oldRows = board.indices
        let layoutChanged = new.layout != plan.layout
        if trial == nil && !board.replayLegend.marks.isEmpty && (!impact.added.isEmpty || !impact.removed.isEmpty) {
            board.replayLegend.marks.record([],in:validated)
        }
        plan = new; schedule = validated; dirty = trial == nil
        if layoutChanged && trial == nil && board.localLayout == nil && board.prefs != (plan.layout ?? PlanLayout()) {
            board.prefs = plan.layout ?? PlanLayout(); board.needsLayout = true
            if !board.columns.contains(board.column) { board.column = .title }
        }
        board.refresh()
        if remember && trial == nil {
            if let view = board.kanban { view.markChanges(Set(impact.added+impact.updated)) }
            else { board.showFeedback(impact,previous:oldRows) }
        }
        do {
            try autosave(source:source,summary:summary ?? impact.summary,force:force)
        } catch {
            window?.isDocumentEdited = true
            rememberSession()
            problem(error)
        }
    }
    @discardableResult
    func change(_ op:String,id:Int? = nil,fields:Fields,cardPosition:CardWorkspace.Position? = nil) -> Bool {
        do {
            guard let proposal = try resolveEdits([PlanEdit(op:op,id:id,fields:fields)]) else { return false }
            var p = proposal.plan
            if let cardPosition,op == "add" {
                var space = p.cardWorkspace ?? CardWorkspace()
                space.positions[String(p.nextId-1)] = cardPosition
                try p.setCardWorkspace(space)
            }
            if fields["end"] != nil, fields["start"] == nil, let id,
               let start = p.tasks[try p.index(id)].start, start != plan.tasks[try plan.index(id)].start {
                board.flash("保留开始日 \(start)，清空开始日可恢复自动排期")
            }
            try apply(p)
            let target = (op=="add" || op=="insert") ? plan.nextId-1:proposal.ids.first
            if board.kanban == nil,let target, op != "delete", let i = schedule.outline.index[target], !board.hiddenCompleted.contains(i) {
                board.revealTask(target)
                board.select(target,op == "update" ? board.column : .title)
                if let raw = fields["start"], let requested = try? Day(raw), let span = schedule.dates[target], requested != span.start {
                    board.flash("受前置或工作日历限制，实际开始日为 \(span.start)")
                }
            }
            return true
        } catch { problem(error); return false }
    }
    func undo(_ forward:Bool) {
        refreshExternal()
        guard var next = forward ? future.last : past.last else { return }
        let targetPlan = next.plan
        var previous = EditState(plan:plan,position:next.position == nil ? nil : board.workspace,
                                 columnView:next.columnView,columnOffset:board.scrollX)
        do {
            if let order = next.cardOrder {
                previous.cardOrder = board.cardView.query.order
                board.cardView.query.order = order
                board.kanban?.reload()
                board.flash(forward ? "已重做卡片排序":"已撤销卡片排序")
            } else if let view = next.columnView {
                let old = next.plan.layout ?? PlanLayout()
                if board.localLayout != nil { chooseLayout(nil) }
                // Show/hide is a view preference. Undo a move without resurrecting hidden fields.
                let original = view == .gantt ? old.ganttColumns:old.tableColumns
                let visible = view == .gantt ? board.prefs.ganttColumns:board.prefs.tableColumns
                let order = original.filter(visible.contains) + visible.filter { !original.contains($0) }
                if view == .gantt { board.prefs.ganttColumns = order }
                else { board.prefs.tableColumns = order }
                if view == board.prefs.view {
                    board.scrollX = next.columnOffset
                    if !board.columns.contains(board.column) { board.column = .title }
                }
                board.needsLayout = true; board.clamp(); board.saveLayout(); rememberSession()
            } else {
                if next.plan.fields == plan.fields { next.plan.layout = plan.layout }
                try apply(next.plan,remember:false,source:forward ? "重做" : "撤销")
            }
            guard (forward ? future.last?.plan : past.last?.plan) == targetPlan else { return }
            if forward { future.removeLast(); past.append(previous) }
            else { past.removeLast(); future.append(previous) }
            board.kanban?.updateHistoryButtons()
            if var position = next.position {
                position.hideCompleted = board.hideCompleted ? true:nil
                board.restore(position)
                rememberSession()
            }
        } catch { problem(error) }
    }
    func deletionImpact(_ ids:Set<Int>) -> String {
        let successors = Set(ids.flatMap { schedule.successors[$0] ?? [] }).subtracting(ids)
        guard !successors.isEmpty else { return "可按 ⌘Z 整批撤销。" }
        var after = plan
        after.deleteTasks(ids)
        let projected = try? Schedule(after)
        var lines = ["仅解除以下任务的依赖，保留任务本身"]
        for (i,t) in plan.tasks.enumerated() where successors.contains(t.id) {
            let kind = t.links.filter { ids.contains($0.id) }.map { $0.type.rawValue }.joined(separator:"、")
            let scope = t.phase.isEmpty ? "" : " · "+t.phase
            var label = "「\(t.title)」\(scope) · 第 \(i+1) 行 · \(kind)"
            if let projected,let old = schedule.dates[t.id],let new = projected.dates[t.id],old != new {
                label += " · \(old.end.short) → \(new.end.short)"
            }
            lines.append(label)
        }
        if let projected {
            let impact = try? Impact(plan,after,after:projected,before:schedule)
            lines.append(impact?.summary ?? "将重新排期")
        }
        return lines.joined(separator:"\n")
    }
    func confirmRemoval(_ title:String,_ detail:String,_ accept:String)->Bool {
        let lines = detail.components(separatedBy:"\n")
        if lines.count<=5 { return alert(title,detail,buttons:["取消",accept]) == 1 }
        let form = Form(title,385,width:718,accept:accept)
        defer { form.dispose() }
        form.caption("解除以下 \(lines.count-2) 项任务的依赖，任务本身将保留",20,16,661)
        let grid = DataGrid(form,Rect(x:20,y:49,width:676,height:241),label:"依赖影响")
        grid.display([("任务名称、阶段、关系和预计完工变化",650)],lines.dropFirst().dropLast().map { [$0] })
        form.caption(lines.last!,20,305,663)
        form.ok.keyEquivalent = ""
        return form.run()
    }
    func remove() {
        if let edge = board.pickedLine {
            guard let i = schedule.outline.index[edge.target],let j = plan.tasks[i].links.firstIndex(of:edge.link) else {
                board.pickedLine = nil; board.flash("依赖已变化，请重新选择"); return
            }
            var next = plan
            next.tasks[i].links.remove(at:j)
            let description = "解除 "+board.taskLabel(edge.link.id)+" → "+board.taskLabel(edge.target)+" · "+edge.link.type.rawValue
            do {
                try apply(next,summary:description)
                board.pickedLine = nil; board.hoveredRoute = nil
                board.flash("已解除依赖 · ⌘Z 撤销")
            } catch { problem(error) }
            return
        }
        let idsToDelete = board.kanban.map { Set($0.selectedIDs) } ?? board.selection
        if board.kanban != nil && idsToDelete.isEmpty { return }
        if idsToDelete.count > 1 {
            let ids = idsToDelete
            let detail = deletionImpact(ids)
            guard confirmRemoval("删除选中的 \(ids.count) 项任务？",detail,"删除") else { return }
            var draft = plan
            draft.deleteTasks(ids)
            do { try apply(draft) } catch { problem(error) }
            return
        }
        guard let t = board.chosen,board.kanban == nil || idsToDelete.contains(t.id) else { return }
        let ids = schedule.successors[t.id] ?? []
        if !ids.isEmpty {
            let detail = deletionImpact([t.id])
            if !confirmRemoval("删除「\(t.title)」？",detail,"删除并解除依赖") { return }
        }
        let index = try? plan.index(t.id)
        if change("delete",id:t.id,fields:["detach":"true"]), let i = index, !plan.tasks.isEmpty {
            board.selectNeighbor(at:i)
        }
    }
    func setupMenu() {
        let root = NSMenu()
        func menu(_ name:String,_ commands:String = "") -> NSMenu {
            let m = commands.isEmpty ? NSMenu():actionMenu(commands)
            m.title = name
            let item = NSMenuItem(title:name,action:nil,keyEquivalent:"")
            item.submenu = m; root.addItem(item); return m
        }
        let main = menu("APlus Project")
        main.addItem(withTitle:"关于 APlus Project",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        main.addItem(menuItem("softwareUpdate",title:"检查更新…"))
        main.addItem(.separator())
        main.addItem(menuItem("feishuAccount",title:"飞书账号"))
        main.addItem(.separator())
        main.addItem(withTitle:"隐藏 APlus Project",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        main.addItem(withTitle:"退出 APlus Project",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let file = menu("文件","file")
        file.addItem(.separator())
        file.addItem(withTitle:"关闭当前标签页",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit = menu("编辑")
        edit.addItem(menuItem("undo",title:"撤销",shortcut:"z"))
        edit.addItem(menuItem("redo",title:"重做",shortcut:"z",mods:[.command,.shift]))
        edit.addItem(.separator())
        edit.addItem(withTitle:"剪切",action:#selector(NSText.cut(_:)),keyEquivalent:"x")
        edit.addItem(withTitle:"复制",action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        edit.addItem(withTitle:"粘贴",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        edit.addItem(withTitle:"全选",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        edit.addItem(menuItem("fillDown",title:"向下填充所选列",shortcut:"d"))
        edit.addItem(menuItem("cellHistory",title:"查看和还原单元格历史",shortcut:"y",mods:[.command,.option]))
        edit.addItem(.separator())
        edit.addItem(menuItem("search",title:"搜索任务",shortcut:"f"))
        edit.addItem(menuItem("findAction",title:"查找功能",shortcut:"k"))
        _ = menu("任务","task")
        _ = menu("分析","analysis")
        _ = menu("显示","view")
        _ = menu("AI 协作","ai")
        let windows = menu("窗口")
        windows.addItem(menuItem("newTab",title:"新建标签页",shortcut:"t"))
        windows.addItem(menuItem("newWindow",title:"新建独立窗口"))
        // AppKit adds its own tab commands when these selectors are missing.
        func tabItem(_ action:Selector,_ key:String,_ title:String,_ shortcut:String = "",_ mods:NSEvent.ModifierFlags = []) {
            let item = menuItem(key,title:title,shortcut:shortcut,mods:mods)
            item.action = action
            item.target = nil
            windows.addItem(item)
        }
        tabItem(#selector(NSWindow.selectPreviousTab(_:)),"previousTab","上一个标签页","\u{19}",[.shift,.control])
        tabItem(#selector(NSWindow.selectNextTab(_:)),"nextTab","下一个标签页","\t",[.control])
        windows.addItem(.separator())
        tabItem(#selector(NSWindow.moveTabToNewWindow(_:)),"splitTab","将标签页移到独立窗口")
        tabItem(#selector(NSWindow.mergeAllWindows(_:)),"joinTabs","合并所有项目窗口")
        windows.addItem(.separator())
        windows.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:"缩放",action:#selector(NSWindow.performZoom(_:)),keyEquivalent:"")
        windows.addItem(.separator())
        windows.addItem(withTitle:"前置全部窗口",action:#selector(NSApplication.arrangeInFront(_:)),keyEquivalent:"")
        NSApp.windowsMenu = windows
        let help = menu("帮助")
        help.addItem(menuItem("findAction",title:"查找功能",shortcut:"k"))
        help.addItem(menuItem("tips",title:"停顿时显示使用技巧"))
        help.addItem(menuItem("help",title:"使用帮助",shortcut:"/"))
        help.addItem(menuItem("feedback",title:"问题反馈…"))
        help.addItem(menuItem("replayExample",title:"体验 AI 回放"))
        help.addItem(menuItem("cli",title:"复制 CLI 路径"))
        NSApp.mainMenu = root
    }
}
