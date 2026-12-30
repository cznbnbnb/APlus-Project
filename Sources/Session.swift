import Foundation

struct CellBuffer:Codable,Equatable {
    let id:Int
    let column:Column
    let text:String
    let insertAt:Int?
    let phase:String
    var parentId:Int?
    var rowReferences:Bool?
}
struct Recovery:Codable,Equatable {
    var file:URL?
    var name:String
    var untitled:Plan?
    var workspace:Workspace
    var cell:CellBuffer?
    static let location = Library.root.appendingPathComponent("recovery.json")
}

#if os(macOS)
import Cocoa

extension Board {
    var workspace:Workspace {
        if let review { return review.workspace }
        return Workspace(selected:selected,selection:selection,column:column,collapsed:collapsed,query:query,filter:filter,
                  scrollX:scrollX,scrollY:scrollY,chartScroll:chartScroll,folded:folded,zoom:zoom,pageZoom:pageZoom == 1 ? nil:pageZoom,
                  hideCompleted:hideCompleted ? true:nil)
    }
    // A temporary card range is not a saved table filter. The selection
    // belongs to the current task, even when the range was opened on another.
    var savedWorkspace:Workspace {
        guard var scene = lensOrigin else { return alignmentOrigin ?? workspace }
        if case .cards = lens {
            scene.selected = selected; scene.selection = selection; scene.column = column
        }
        return scene
    }
    func restore(_ scene:Workspace) {
        pageZoom = min(maxPageZoom,max(0.7,scene.pageZoom ?? 1))
        collapsed = scene.collapsed; folded = scene.folded ?? []
        hideCompleted = scene.hideCompleted == true
        filter = scene.filter; query = scene.query
        if filter == "未完成" { filter = ""; hideCompleted = true }
        if query.isEmpty { search?.removeFromSuperview(); search = nil }
        if !query.isEmpty && kanban == nil {
            find()
            search?.stringValue = query
        }
        selected = scene.selected; selection = scene.selection; anchor = selected
        column = columns.contains(scene.column) ? scene.column : .title
        scrollX = scene.scrollX; scrollY = scene.scrollY; chartScroll = scene.chartScroll; zoom = scene.zoom
        refresh(revealing:scene.selection)
        window?.makeFirstResponder(self)
    }
}

extension Planner {
    var showingHome:Bool { window?.contentView is HomeView }
    var draft:Bool { url.map(Library.isDraft) ?? false }
    var theme:Int { preferences.integer(forKey:"theme") }
    func updateSettings(_ changes:Fields) {
        do {
            _ = try PersonalSettings.update(changes)
            coordinator.refreshPersonalSettings(force:true)
        } catch { problem(error) }
    }
    @discardableResult
    func refreshPersonalSettings(force:Bool = false) -> Bool {
        let stamp = (try? FileManager.default.attributesOfItem(atPath:PersonalSettings.file.path)[.modificationDate]) as? Date
        guard force || stamp != settingsModified else { return false }
        settingsModified = stamp
        do {
            let settings = try PersonalSettings.load()
            let index = PersonalSettings.Appearance.allCases.firstIndex(of:settings.appearance)!
            preferences.set(settings.resume,forKey:"resumeLast")
            preferences.set(!settings.tips,forKey:"tips.off")
            setTheme(index,save:false)
            for page in projectWindows {
                page.home?.resume.state = settings.resume ? .on:.off
                page.board?.idleLater()
            }
            return true
        } catch {
            board?.flash("无法读取本机偏好 · "+error.localizedDescription)
            return false
        }
    }
    func setTheme(_ index:Int,save:Bool = true) {
        let choices:[NSAppearance.Name?] = [nil,.aqua,.darkAqua]
        let mode = choices.indices.contains(index) ? index : 0
        if save {
            updateSettings(["appearance":PersonalSettings.Appearance.allCases[mode].rawValue])
            return
        }
        preferences.set(mode,forKey:"theme")
        NSApp.appearance = choices[mode].flatMap { NSAppearance(named:$0) }
        window?.contentView?.needsDisplay = true
        home?.appearancePicker.selectItem(at:mode)
        for p in projectWindows where p !== self {
            p.home?.appearancePicker.selectItem(at:mode)
            p.window.contentView?.needsDisplay = true
        }
    }
    func showHome() {
        guard let window else { return }
        if window.isKeyWindow { coordinator.foregroundFile = nil }
        board?.stopReplay(); board?.replayNotice = nil
        finishSession()
        window.title = "APlus Project"; window.representedURL = nil; window.isDocumentEdited = false
        setTab("最近项目",kind:.home,help:"最近项目、星标和草稿")
        url = nil; original = nil; past = []; future = []; dirty = false; demo = nil
        if home == nil { home = HomeView(self,frame:window.contentView!.frame) }
        home.frame = window.contentView!.frame
        window.contentView = home
        home.search.stringValue = ""
        home.section = 0
        home.reload()
        window.makeFirstResponder(home.table)
    }
    func rememberSession() {
        guard ready, trial == nil, !showingHome, let board, board.review == nil, board.presentation == nil, board.reorder == nil, !board.movingHeader else { return }
        var cell:CellBuffer?
        if let input = board.editor, let id = board.editingID,let task = board.chosen {
            let text = input.currentEditor()?.string ?? input.stringValue
            let index = board.draftBase == nil ? nil : plan.tasks.firstIndex { $0.id == id }
            let old = index == nil ? board.editingColumn.value(task,schedule.dates[id]!,in:board.numbers,editing:true) : ""
            if text != old {
                cell = CellBuffer(id:id,column:board.editingColumn,text:text,insertAt:index,phase:task.phase,parentId:task.parentId,rowReferences:true)
            }
        }
        guard url != nil || cell != nil || dirty else {
            if lastRecovery != nil { finishSession() }
            return
        }
        let recovery = Recovery(file:url,name:plan.name,untitled:url == nil || dirty ? board.draftBase ?? plan : nil,
                                workspace:board.draftOrigin ?? board.savedWorkspace,cell:cell)
        if recovery == lastRecovery { return }
        do {
            try FileManager.default.createDirectory(at:recoveryLocation.deletingLastPathComponent(),withIntermediateDirectories:true)
            try encoder.encode(recovery).write(to:recoveryLocation,options:.atomic)
            lastRecovery = recovery
        } catch { board.flash("无法更新恢复记录 · "+error.localizedDescription) }
    }
    func finishSession() {
        guard lastRecovery != nil else { return }
        do {
            if FileManager.default.fileExists(atPath:recoveryLocation.path) { try FileManager.default.removeItem(at:recoveryLocation) }
            lastRecovery = nil
        } catch { problem(error) }
    }
    func recover(_ recovery:Recovery) throws {
        if let plan = recovery.untitled {
            try usePlan(plan)
            if !plan.tasks.isEmpty || recovery.file != nil {
                dirty = true
                try autosave(source:"恢复",summary:"恢复未保存的计划")
            }
        } else if let file = recovery.file {
            if let data = try? Data(contentsOf:file), let saved = try? readPlan(data) {
                try usePlan(saved,file:file,bytes:data)
            } else {
                let library = try Library()
                guard let last = try library.revisions(file).first else {
                    throw Issue("找不到原计划或历史记录。未提交的内容为「\(recovery.cell?.text ?? "")」。")
                }
                let saved = try library.version(last.number,of:file)
                let draft = Library.draftFile()
                let bytes = try library.save(saved,end:Schedule(saved).end,to:draft,source:"恢复",summary:"从 V\(last.number) 找回")
                try usePlan(saved,file:draft,bytes:bytes)
                _ = alert("原文件无法读取","已用最后一次保存的版本创建本地草稿。原文件未改动。")
            }
        }
        board.restore(recovery.workspace)
        if let input = recovery.cell {
            board.showKanban(false)
            if let position = input.insertAt {
                var copy = plan
                var fields = ["title":"新任务","phase":input.phase]
                if plan.tasks.indices.contains(position), plan.tasks[position].parentId == input.parentId {
                    fields["before"] = String(plan.tasks[position].id)
                } else if let parent = input.parentId { fields["parent"] = String(parent) }
                let id = try copy.change("add",fields:fields)!
                let provisional = try Schedule(copy)
                board.draftOrigin = board.workspace
                board.draftBase = plan; board.draftSchedule = schedule; plan = copy; schedule = provisional
                board.clearFilter(); board.revealTask(id); board.select(id)
            } else if let _ = schedule.dates[input.id] {
                board.revealTask(input.id)
                board.select(input.id,input.column)
            } else {
                _ = alert("原任务已移除，上次未提交的内容如下",input.text)
                return
            }
            let oldPred = input.column == .pred && input.rowReferences != true
            board.beginEdit(oldPred ? input.text.parts.map { "#"+$0 }.joined(separator:", ") : input.text)
        }
        board.flash("已恢复上次的编辑现场")
        rememberSession()
    }
    func startSession() {
        do {
            if owner != nil {
                let recovery = try JSONDecoder().decode(Recovery.self,from:Data(contentsOf:recoveryLocation))
                lastRecovery = recovery
                let pendingInput = recovery.cell != nil || recovery.untitled != nil
                let detail = pendingInput ? "选择「不恢复」会放弃未提交的内容。已保存的任务不受影响。" : "已保存的任务仍在项目中。"
                if alert("上次未正常退出","可以继续编辑「\(recovery.name)」。"+detail,
                         buttons:["恢复编辑","不恢复"]) == 0 { try recover(recovery) }
                else { showHome() }
                return
            }
            let library = try Library()
            if !preferences.bool(forKey:"migratedRecent") {
                let previous = preferences.string(forKey:"lastFile").map(fileURL)
                var files = [URL]()
                if ProcessInfo.processInfo.environment["APLUS_PROJECT_HOME"] == nil {
                    files = NSDocumentController.shared.recentDocumentURLs.reversed().filter { ["aproj",legacyExtension].contains($0.pathExtension) }
                }
                if let previous { files.append(previous) }
                for file in files where FileManager.default.fileExists(atPath:file.path) {
                    do {
                        let data = try Data(contentsOf:file), old = try readPlan(data)
                        try library.opened(old,end:Schedule(old).end,file:file,bytes:data)
                    } catch { NSLog("APlus Project 无法迁移最近项目 %@ · %@",file.lastPathComponent,error.localizedDescription) }
                }
                preferences.set(true,forKey:"migratedRecent")
            }
            if preferences.bool(forKey:"resumeLast") {
                if restoreTabGroups() { return }
                let paths = preferences.stringArray(forKey:"openFiles") ?? [preferences.string(forKey:"lastFile")].compactMap { $0 }
                let files = paths.filter { FileManager.default.fileExists(atPath:$0) }.map(fileURL)
                if !files.isEmpty {
                    showHome()
                    for file in files { openProjectWindow(file) }
                    return
                }
            }
            showHome()
        } catch {
            if lastRecovery != nil {
                let retained = Library.root.appendingPathComponent("未恢复的编辑-\(UUID().uuidString).json")
                let detail = error.localizedDescription
                do {
                    try FileManager.default.moveItem(at:recoveryLocation,to:retained)
                    _ = alert("无法自动恢复编辑",detail+"\n原恢复记录已保留在 "+retained.path)
                } catch { problem(error) }
                lastRecovery = nil
            } else { problem(error) }
            showHome()
        }
    }
}
#endif
