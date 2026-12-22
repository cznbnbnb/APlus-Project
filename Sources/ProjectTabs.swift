import Cocoa

extension NSWindowTabGroup {
    func placeProjectTab(_ page:NSWindow,at index:Int) {
        if let old = windows.firstIndex(of:page) {
            if old == index { return }
            // Reinserting in-place can leave a duplicate system tab item on detach and rejoin.
            removeWindow(page)
        }
        insertWindow(page,at:index)
    }
}

// A tab keeps its Planner and its view hierarchy when AppKit moves it between windows.
final class ProjectWindow:NSWindow {
    let strip = ProjectTabStrip()
    var tabKind = ProjectTabKind.draft
    private var groupObserver:NSKeyValueObservation?

    // Keep native window groups, shortcuts and session handling. Only replace their second row.
    override func addTitlebarAccessoryViewController(_ controller:NSTitlebarAccessoryViewController) {
        let nativeTabs = controller.layoutAttribute == .bottom
        if nativeTabs {
            controller.isHidden = true
            controller.view.setAccessibilityChildren([])
        }
        super.addTitlebarAccessoryViewController(controller)
        if nativeTabs {
            groupObserver = tabGroup?.observe(\.windows,options:[.initial,.new]) { [weak self] _,_ in
                self?.strip.needsLayout = true
            }
        }
    }

    override func newWindowForTab(_ sender:Any?) {
        (delegate as? Planner)?.command("new")
    }

    override func mergeAllWindows(_ sender:Any?) {
        super.mergeAllWindows(sender)
        guard let group = tabGroup, let current = delegate as? Planner else { return }
        let homes = group.windows.compactMap { $0.delegate as? Planner }.filter(\.showingHome)
        if let keep = current.showingHome ? current : homes.first {
            for page in homes where page !== keep { page.window.close() }
            group.placeProjectTab(keep.window,at:0)
        }
        current.focusProject()
    }
}

private struct TabSession:Codable {
    let files:[String]
    let homeIndex:Int?
    let selected:String?
}

extension Planner {
    var projectTabGroup:NSWindowTabGroup? { (window as? ProjectWindow)?.tabGroup }

    // AppKit reports even the tabs behind the selected one as visible.
    var isFrontTab:Bool {
        window.isVisible && (projectTabGroup?.selectedWindow ?? window) === window
    }

    func windowDidResize(_ notification:Notification) {
        guard let page = window as? ProjectWindow else { return }
        page.strip.setFrameSize(NSSize(width:page.frame.width-112,height:page.strip.frame.height))
    }

    func windowDidBecomeKey(_ notification:Notification) {
        coordinator.lastActive = self
        (window as? ProjectWindow)?.strip.needsLayout = true
        guard ready else { return }
        board.today = .today
        if showingHome { home.reloadIfChanged() }
        else { refreshExternal(animate:false) }
        recordForeground()
    }

    func setTab(_ title:String,kind:ProjectTabKind,help:String) {
        let tab = window.tab
        let page = window as? ProjectWindow
        if tab.title == title && tab.toolTip == help && page?.tabKind == kind { return }
        tab.title = title
        tab.toolTip = help
        page?.tabKind = kind
        for case let sibling as ProjectWindow in projectTabGroup?.windows ?? [] { sibling.strip.needsLayout = true }
    }

    func updateTitle() {
        var name = draft ? plan.name+" · 草稿" : (url?.deletingPathExtension().lastPathComponent ?? plan.name)
        if url == nil && name == "未命名计划" {
            let names = Set(projectWindows.filter { $0 !== self }.map { $0.window.title })
            var number = 2
            while names.contains(name) { name = plan.name+" \(number)"; number += 1 }
        }
        window.title = name
        if let url,!draft { setTab(name,kind:.plan,help:url.path) }
        else { setTab(draft ? plan.name:name,kind:.draft,help:draft ? plan.name+" · 本地草稿" : name+" · 未保存") }
    }

    func focusProject() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        coordinator.lastActive = self
        window.makeKeyAndOrderFront(nil)
    }

    func saveTabGroups() {
        let front = activePlanner
        var groups = [TabSession]()
        // One selected window per group. Save the front group last so it regains focus.
        for tab in projectWindows {
            guard let group = tab.projectTabGroup, group.selectedWindow === tab.window else { continue }
            let pages = group.windows.compactMap { $0.delegate as? Planner }.filter { $0.showingHome || $0.url != nil }
            let files = pages.compactMap { $0.url?.path }
            guard !files.isEmpty else { continue }
            let state = TabSession(files:files,homeIndex:pages.firstIndex(where:\.showingHome),selected:tab.url?.path)
            if tab === front { groups.append(state) } else { groups.insert(state,at:0) }
        }
        preferences.set(try? JSONEncoder().encode(groups),forKey:"openTabGroups")
    }

    func restoreTabGroups() -> Bool {
        guard projectTabGroup != nil, let data = preferences.data(forKey:"openTabGroups"),
              let groups = try? JSONDecoder().decode([TabSession].self,from:data) else { return false }
        var restored = false
        for group in groups {
            let paths = group.files.filter { FileManager.default.fileExists(atPath:$0) }
            guard !paths.isEmpty else { continue }
            let host = restored ? spawnWindow() : self
            if !restored { showHome() }
            restored = true
            var selected:Planner?
            for path in paths {
                let page = host.openProjectWindow(fileURL(path))
                if path == group.selected { selected = page }
            }
            if let tabs = host.projectTabGroup,tabs.windows.count > 1 {
                if let index = group.homeIndex {
                    tabs.placeProjectTab(host.window,at:min(index,tabs.windows.count-1))
                    if group.selected == nil { selected = host }
                } else { host.window.close() }
            }
            selected?.focusProject()
        }
        return restored
    }

    func showRecentTab(_ group:NSWindowTabGroup) {
        if let existing = group.windows.compactMap({ $0.delegate as? Planner }).first(where:\.showingHome) {
            existing.focusProject()
        } else {
            let recent = spawnWindow(in:group)
            recent.showHome()
            group.placeProjectTab(recent.window,at:0)
            recent.focusProject()
        }
    }

    @discardableResult
    func openPlan(_ plan:Plan,file:URL? = nil,bytes:Data? = nil,sample:Bool = false) throws -> Planner {
        let target:Planner
        if let group = projectTabGroup { target = spawnWindow(in:group) }
        else if file != nil && !showingHome {
            target = projectWindows.first(where:\.showingHome) ?? spawnWindow()
        } else { target = self }
        do {
            try target.usePlan(plan,file:file,bytes:bytes,sample:sample)
            return target
        } catch {
            // A failed open must not leave a tab containing the placeholder plan.
            if target !== self && !target.showingHome { target.window.close() }
            throw error
        }
    }
}
