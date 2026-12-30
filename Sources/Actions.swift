import Cocoa

extension Planner {
    func popup(_ name:String,point:Point? = nil,in pane:Board? = nil) {
        let board = pane ?? self.board!
        let menu = actionMenu(name,point:point,in:pane)
        guard !menu.items.isEmpty else { return }
        board.menuOpen = true
        board.dismissMarker()
        defer { board.menuOpen = false; board.idleLater() }
        let anchor = ["templates":"addMore","layouts":"columns"][name] ?? name
        let r = board.controls.last { $0.0 == anchor }?.1 ?? .zero
        menu.popUp(positioning:nil,at:point ?? Point(x:r.minX,y:r.maxY+3),in:board)
        board.hover = ""; board.needsDisplay = true
    }
    func startDraft(_ fields:Fields) {
        do {
            guard let proposal = try resolveEdits([PlanEdit(op:"add",fields:fields)]) else { return }
            let draft = proposal.plan, id = proposal.ids[0]
            let provisional = try Schedule(draft)
            board.draftOrigin = board.workspace
            board.draftBase = plan; board.draftSchedule = schedule; plan = draft; schedule = provisional
            board.clearFilter(); board.revealTask(id)
            board.select(id); board.beginEdit("")
        } catch { problem(error) }
    }
    func command(_ key:String) {
        guard ready else { return }
        if key == "softwareUpdate" { coordinator.softwareUpdate.perform(from:self); return }
        if key == "help" || key == "aiHelp" || key == "feedback" {
            do {
                let guide = try HelpGuide.load()
                if key == "feedback" { guide.feedback(); return }
                let panel = HelpPanel(guide)
                defer { panel.form.dispose() }
                if key == "aiHelp" { panel.select(guide.topics.firstIndex { $0.demo == true }) }
                _ = panel.form.run()
                if panel.showReplay { replayExample() }
            } catch { problem(error) }
            return
        }
        if board.replay != nil { board.takeControl() }
        if !showingHome,board.relationPlan != nil,!board.resolveRelations() { return }
        // Switching tabs must not commit an editor or end a trial in the previous tab.
        switch key {
        case "newWindow": spawnWindow(); return
        case "replayExample": replayExample(); return
        case "open": openFile(); return
        case "home":
            if let group = projectTabGroup { showRecentTab(group) }
            else if allowSwitch() { showHome() }
            return
        case "splitTab":
            if (projectTabGroup?.windows.count ?? 0) > 1 { window.moveTabToNewWindow(nil) }
            return
        case "joinTabs": window.mergeAllWindows(nil); return
        case "previousTab","nextTab":
            guard let tabs = projectTabGroup?.windows,tabs.count > 1,let index = tabs.firstIndex(of:window) else { return }
            let destination = (index + (key == "nextTab" ? 1 : tabs.count-1)) % tabs.count
            (tabs[destination].delegate as? Planner)?.focusProject()
            return
        case "new","sample","newTab":
            if key != "sample" {
                guard NSApp.modalWindow == nil,let choice = ProjectPicker().run() else { return }
                if case .blank(let kind) = choice { newProject(kind); return }
            }
            guard projectTabGroup != nil || allowSwitch() else { return }
            do { try openPlan(key == "sample" ? Plan.sample():Plan.agileSample(),sample:true) }
            catch { problem(error) }
            return
        default: break
        }
        if syncingFeishu,["feishu","feishuManage","feishuPeople","feishuAccount"].contains(key) {
            if showingHome { home.syncNotice("飞书正在后台处理，请稍后再试") }
            else { board.flash("飞书正在后台处理 · 结束后可再次同步") }
            return
        }
        if !showingHome,NSApp.modalWindow == nil {
            switch key {
            case "pageIn": board.resizePage(to:board.pageZoom+0.1); return
            case "pageOut": board.resizePage(to:board.pageZoom-0.1); return
            case "pageReset": board.resizePage(to:1); return
            default: break
            }
        }
        if let review = board.review {
            switch key {
            case "reviewCancel": board.finishReview(adopt:false)
            case "reviewAdopt": if !review.cells.isEmpty { board.finishReview(adopt:true) }
            case "reviewOnly": review.changesOnly.toggle(); board.refreshReview()
            case "reviewGroups": board.reviewGroups()
            default: board.flash("请先采用或取消建议预览")
            }
            return
        }
        if let overlay = board.presentation {
            if key == "present" { overlay.finish() }
            if key == "undo" { _ = overlay.strokes.popLast(); overlay.needsDisplay = true }
            return
        }
        if key == "tips" { board.runFooter("key/tips"); return }
        if key == "highlightToday" {
            coordinator.highlightToday.toggle()
            preferences.set(!coordinator.highlightToday,forKey:"highlightToday.off")
            for p in projectWindows {
                p.board.dismissMarker()
                p.board.needsDisplay = true
            }
            return
        }
        if key == "appearance" { popup(key); return }
        if key == "toggleTheme" {
            setTheme(window.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? 1:2)
            return
        }
        if key.hasPrefix("theme/"),let index = Int(key.dropFirst(6)) { setTheme(index); return }
        board.datePicker?.close(); board.cellMenu?.close()
        board.labelPicker?.popup.close()
        board.pendingLink?.cancel()
        if board.reorder != nil || board.movingHeader { board.cancelOperation(nil); return }
        if ["undo","redo"].contains(key), let field = NSApp.keyWindow?.firstResponder as? NSTextView,
           !(field is DraftEditor && field.string.isEmpty && field.undoManager?.canUndo != true) {
            if key == "undo" { field.undoManager?.undo() } else { field.undoManager?.redo() }
            return
        }
        if key == "save" || key == "saveAs",board.kanban?.finishQuick(saving:true) == false { return }
        guard NSApp.modalWindow == nil, board.finishEdit() else { return }
        if key == "feishuAccount" { feishuAccount(); return }
        if key == "agentTools" { showAgentTools(); return }
        if key == "findAction" { findAction(); return }
        if showingHome {
            if key == "undo" { home.undoRemoval(); return }
            if key == "delete",window.firstResponder === home.table { home.removeSelection(); return }
            if key == "search" { window.makeFirstResponder(home.search); return }
            if !["import","paste","cli"].contains(key) { return }
        }
        if let reason = phaseRestriction(key) { board.flash(reason); return }
        let axisCommand = ["fitSelected","zoomIn","zoomOut","axisFocus","fit","locate","today","links"].contains(key) || key.hasPrefix("scale/")
        let timeline = axisCommand ? board.kanban?.pair?.members.first { $0.grid?.gantt == true }?.grid:nil
        let b = timeline ?? board!
        if key == "combine" { b.choosePair(); return }
        if key.hasPrefix("pair/"),let item = b.shelf.pinned.first(where:{$0.key==key}) { b.shelf.open(item); return }
        if key == "workspaceToggle" {
            b.switchView(b.otherView)
            return
        }
        if let mode = Board.workModes.first(where:{ $0.command == key }) {
            b.switchView(mode.key)
            return
        }
        if let kanban = b.kanban {
            switch key {
            case "trial": beginTrial(); return
            case "newPhase": newPhase(); return
            case "add","addBottom","insertHere": kanban.edit(); return
            case "fillDown": b.flash("先在表格或瀑布中选中要填充的列。"); return
            case "insert","after": b.flash("请点「新增卡片」，或切到表格按行插入。"); return
            case "addDetail": kanban.editDetails(nil); return
            case "pasteCell": b.paste(nil); return
            case "paste": b.paste("append"); return
            case "edit","editCell":
                let ids = kanban.selectedIDs
                if ids.count > 1 { kanban.batchMenu(ids,button:kanban.tools["more"]!) }
                else if let t = kanban.selectedCard { kanban.edit(t) }
                return
            case "search": kanban.closeQuick(); window.makeFirstResponder(kanban.search); return
            case "aiContext","aiClipboard","aiFile":
                let ids = b.selection.isEmpty ? kanban.actionIDs:kanban.selectedIDs
                guard !ids.isEmpty else { b.flash("当前没有可授权的任务，可先清除筛选。"); return }
                proposalDialog(key,cardIDs:ids); return
            case "delete":
                guard kanban.quickPanel == nil,kanban.search.currentEditor() == nil,kanban.selectedCard != nil else { return }
            case "done","auto","copyCell","copyGroup","saveTemplate":
                guard !kanban.selectedIDs.isEmpty else { b.flash("先选中要操作的卡片。"); return }
            case "undo","redo","project","settings","history","snapshot","save","saveAs","issueEdition",
                 "feishu","feishuPeople","feishuManage","calendar","export","pdf","xlsx","analysis","cli": break
            default:
                if kanban.pair != nil { b.switchView("chart") }
                else { b.showKanban(false) }
            }
        }
        if trial != nil && ["history","snapshot","import","paste"].contains(key) {
            guard resolveTrial() else { return }
        }
        let previousLayout = b.prefs
        if key == "captionPicker" {
            guard b.gantt,let anchor = b.controls.first(where:{ $0.0 == key })?.1 else { return }
            let picker = GanttLabelPicker(b)
            b.labelPicker = picker
            picker.show(anchor)
            return
        }
        if key.hasPrefix("trail/"),let id = Int(key.dropFirst(6)) { b.jumpToTask(id); return }
        if key.hasPrefix("task/"),let direction = TaskDirection(rawValue:String(key.dropFirst(5))) {
            b.adjust(direction)
            return
        }
        switch key {
        case "aiContext","aiClipboard","aiFile": proposalDialog(key)
        case "restoreCloseSync":
            do {
                guard let url else { return }
                let id = try Library().projectID(for:url)
                preferences.removeObject(forKey:"skipCloseSync-\(id)")
                b.flash("本项目有未同步修改时，关闭前将再次提醒")
            } catch { problem(error) }
        case "feishuPeople": manageFeishuPeople()
        case "feishuOpen":
            do {
                guard let url,let link = try Library().feishu(for:url)?.link else { b.flash("当前计划尚未绑定飞书表格"); return }
                NSWorkspace.shared.open(link)
            } catch { problem(error) }
        case "feishu","feishuManage": feishuAction(manage:key=="feishuManage")
        case "brief": brief()
        case "copyImage": b.copySelectionImage()
        case "external": externalExport()
        case "present": b.present()
        case "duplicateBelow": b.duplicateBelow()
        case "copyGroup": b.copyGroup()
        case "saveTemplate": savePreset(layout:false)
        case "saveLayout": savePreset(layout:true)
        case "fileLayout": chooseLayout(nil); return
        case "copyID":
            if let id = b.selected {
                let pb = NSPasteboard.general
                pb.clearContents(); pb.setString("#"+String(id),forType:.string)
                b.flash("已复制固定 ID #"+String(id))
            }
        case "trial": if trial == nil { beginTrial() } else { _ = resolveTrial() }; return
        case "adoptTrial": endTrial(adopt:true); return
        case "discardTrial": endTrial(adopt:false); return
        case "backLink": b.cancelOperation(nil)
        case "settings": projectDialog()
        case "inspectDates": inspectDates()
        case "scheduleOptions": scheduleOptions()
        case "import": importFile(); return
        case "merge": mergeExcel(); return
        case "projectReplay":
            if let url { b.stopReplay(); replayReport(url) }
            else { b.flash("保存项目后可查看回放") }
            return
        case "history":
            if let url { historyDialog(url) }
            else { b.flash("首次录入或保存后可查看历史") }
            return
        case "snapshot": markVersion()
        case "deliveryHistory": deliveryHistory()
        case "cellHistory": cellHistory()
        case "meeting": meetingDialog()
        case "baseline": baselineDialog()
        case "setBaseline": setBaseline()
        case "showBaseline":
            if plan.baseline == nil { setBaseline() }
            else { b.prefs.showBaseline = b.prefs.showBaseline != true }
        case "clearBaseline":
            if plan.baseline != nil && alert("清除当前基线？","可以从早先的版本找回。",buttons:["取消","清除"]) == 1 {
                var copy = plan; copy.baseline = nil; copy.layout?.showBaseline = false
                do { try apply(copy) } catch { problem(error) }
            }
        case "critical": b.prefs.critical = !b.highlightCritical
        case "toggleCompleted","showCompleted": b.toggleCompleted(); return
        case "impact": impactDialog()
        case "align": alignMilestones(); return
        case "overview": milestoneOverview(); return
        case "deadline": deadlineDialog()
        case "compress": compressionDialog()
        case "readyToday":
            do {
                let report = try schedule.readiness(on:.today,calendar:plan.calendar)
                b.showLens(.tasks("今天可开工   ·   待核实 \(report.verify.count) 项",Set(report.ready)))
            } catch { problem(error) }
        case "work","unlocks": workDialog(key == "unlocks")
        case "overlaps": overlapDialog()
        case "execution": executionDialog()
        case "durationDelta": durationDialog()
        case "chain": chainSelection()
        case "outline":
            if let text = NSPasteboard.general.string(forType:.string) { b.pasteOutline(text) }
            else { b.flash("请先复制一份缩进清单") }
        case "newPhase": newPhase()
        case "nest","outdent": changeLevel(nest:key == "nest")
        case "save","saveAs": save(as:key == "saveAs")
        case "issueEdition": issueEdition()
        case "xlsx","pdf": export(key)
        case "calendar": calendarDialog()
        case "undo","redo": undo(key == "redo")
        case "search":
            if b.finder == nil { b.finder = TaskFinder(b) }
            b.finder?.show()
        case "project","addMore","filter","columns","export","scale","analysis","templates","layouts","ai": popup(key)
        case "insertHere": command(b.selected == nil ? "add":"insert"); return
        case "add","addBottom","insert","after","child":
            var f:Fields = ["title":"新任务"]
            if key == "child" {
                guard let id = b.selected,b.selection.count == 1 else { b.flash("请选择一个父任务"); return }
                f["parent"] = String(id)
            } else if ["insert","after"].contains(key) {
                let roots = schedule.outline.block(b.selection).roots
                guard let i = key == "insert" ? roots.first : roots.last else { b.flash("请先选择一项任务"); return }
                f[key == "insert" ? "before" : "after"] = String(plan.tasks[i].id)
            } else if let last = plan.tasks.last { f["phase"] = last.phase }
            startDraft(f)
        case "edit","milestone","addDetail":
            if key == "edit",let edge = b.pickedLine { b.editRoute(edge); return }
            if key == "edit" && b.chosen == nil { return }
            if key == "edit" && b.selection.count > 1 { bulkDialog(); return }
            taskDialog(key == "edit" ? b.chosen : nil,milestone:key == "milestone")
        case "delete": remove()
        case "editCell":
            if b.column.isDate { b.openDate() }
            else if b.column == .owner { b.openCell(.owner) }
            else { b.beginEdit() }
        case "waitReason": if let id = b.selected { waitDialog(id) }
        case "toggleChildren":
            if let id = b.selected { b.toggleChildren(id) }
        case "copyCell": b.copy(nil)
        case "pasteCell": b.paste(nil)
        case "openCalendar": b.openDate()
        case "paste": b.paste("append")
        case "done","auto","fillDown":
            do {
                if key == "fillDown" {
                    guard b.selection.count > 1, let first = b.selectedTasks.first else {
                        b.flash("按住 ⇧ 选中多行后，再按 ⌘D 向下填充"); return
                    }
                    try b.fill(b.column,values:[b.cellText(first,b.column)],skipFirst:true)
                } else if key == "done" { try b.fill(.progress,values:["100"]) }
                else { try b.fill(.start,values:["auto"]) }
            } catch { problem(error) }
        case "compact":
            switch b.prefs.density {
            case .compact: b.prefs.density = .standard
            case .standard: b.prefs.density = .relaxed
            case .relaxed: b.prefs.density = .compact
            }
        case "links": b.prefs.links.toggle(); b.pickedLine = nil
        case "exitLens": b.closeLens()
        case "allPred": b.showAllPredecessors()
        case "fitSelected": b.fitSelected()
        case "zoomIn","zoomOut": b.zoomTimeline(inward:key=="zoomIn")
        case "axisFocus":
            if !b.gantt { command("chart") }
            b.axisFocused = true; b.hidePredecessors(); window.makeFirstResponder(b)
        case "fit":
            b.zeroDay = nil; b.fitOrigin = nil
            if let origin = b.alignmentOrigin {
                b.alignmentOrigin = nil; b.needsLayout = true; b.restore(origin); return
            }
            b.zoom = nil; b.prefs.scale = .fit; b.chartScroll = 0; b.needsLayout = true; b.clamp()
        case "locate","today":
            let date = key == "today" ? Day.today : b.selected.flatMap { schedule.dates[$0]?.start } ?? plan.start
            if !b.gantt { command("chart") }
            if date < schedule.projectStart-1 || date > schedule.end+2 { b.flash("日期 \(date) 在计划范围外") }
            b.chartScroll = CGFloat(date-b.startAxis)*b.unit+b.chartInset-b.chartWidth/2; b.clamp()
        case "resetOrder": b.setColumns(b.defaultOrder,show:.title); return
        case "reset":
            b.zoom = nil; b.fitOrigin = nil; b.zeroDay = nil; b.alignmentOrigin = nil; b.prefs = PlanLayout()
            b.scrollX = 0; b.chartScroll = 0; b.needsLayout = true
        case "clear":
            let ids = b.selection, chosen = b.selected
            b.clearFilter()
            for id in ids where b.indices[id] == nil { b.revealTask(id) }
            if let chosen { b.select(chosen,b.column); b.selection = ids }
        case "collapse":
            if !b.browsing { b.clearFilter() }
            if b.collapsed.isEmpty && b.folded.isEmpty {
                for case .group(let g) in b.rows { b.collapsed.insert(g.key) }
                for i in plan.tasks.indices where schedule.outline.hasChildren(i) { b.folded.insert(plan.tasks[i].id) }
            } else { b.collapsed.removeAll(); b.folded.removeAll() }
            b.refreshDisclosure(hold:false)
        case "cli":
            let path = Bundle.main.executableURL?.path ?? CommandLine.arguments[0]
            let pb = NSPasteboard.general; pb.clearContents()
            pb.setString("'" + path.replacingOccurrences(of:"'",with:"'\\''") + "'",forType:.string)
            if showingHome { home.syncNotice("已复制 CLI 路径，粘贴到终端后加 --help") }
            else { b.flash("已复制 CLI 路径，粘贴到终端后加 --help") }
        default:
            if key == "caption/default" { b.prefs.visibleCaptions = GanttField.standard }
            else if key.hasPrefix("caption/"),let mode = GanttCaption(rawValue:String(key.dropFirst(8))) {
                b.prefs.visibleCaptions = mode.fields
            }
            if key == "showLate" || key == "newField" || key.hasPrefix("alias/") || key.hasPrefix("options/") {
                editFields(key); return
            }
            if key.hasPrefix("filter/") {
                if b.lens != nil { b.closeLens() }
                b.retained = nil; b.filter = String(key.dropFirst(7))
                if b.filter == "已完成" { b.hideCompleted = false }
                b.scrollY = 0; b.refresh()
            }
            if key.hasPrefix("scale/"), let scale = Scale(rawValue:String(key.dropFirst(6))) {
                let mid = (b.chartScroll-b.chartInset + b.chartWidth/2)/b.unit
                b.zoom = nil; b.fitOrigin = nil; b.zeroDay = nil; b.alignmentOrigin = nil; b.prefs.scale = scale; b.chartScroll = mid*b.unit+b.chartInset-b.chartWidth/2
            }
            if key.hasPrefix("density/"),let density = Density(rawValue:String(key.dropFirst(8))) {
                b.prefs.density = density
            }
            if key.hasPrefix("col/"),let c = Column(rawValue:String(key.dropFirst(4))),c != .id,c != .title {
                if b.columns.contains(c) { b.setColumns(b.columns.filter { $0 != c }) }
                else { b.setColumns(b.columns+[c],show:c) }
                return
            }
            if key.hasPrefix("resetWidth/") { b.prefs.widths[String(key.dropFirst(11))] = nil }
            if key.hasPrefix("leftColumn/") || key.hasPrefix("rightColumn/"),
               let c = Column(rawValue:String(key.split(separator:"/").last!)),let i = b.columns.firstIndex(of:c),i>0 {
                let j = i+(key.hasPrefix("left") ? -1:1)
                guard j>0,j<b.columns.count else { return }
                var order = b.columns
                order.swapAt(i,j)
                b.setColumns(order,show:c)
                return
            }
        }
        if previousLayout != b.prefs {
            if !b.columns.contains(b.column) { b.column = .title }
            b.clamp()
            b.saveLayout()
            if key == "links" { b.revealDependencies() }
        }
        b.needsDisplay = true
    }
}
