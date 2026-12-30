import Cocoa

extension Planner {
    // The menu bar belongs to the application. Titles, checks and execution belong to the active window.
    var activePlanner:Planner {
        for candidate in [NSApp.keyWindow?.delegate as? Planner,NSApp.mainWindow?.delegate as? Planner,coordinator.lastActive] {
            guard let candidate,candidate.ready,candidate.coordinator === coordinator else { continue }
            return candidate.projectTabGroup?.selectedWindow?.delegate as? Planner ?? candidate
        }
        return projectWindows.first(where:\.isFrontTab) ?? self
    }
    func menuItem(_ key:String,title:String,shortcut:String = "",mods:NSEvent.ModifierFlags = [.command],checked:Bool = false) -> Choice {
        let item = Choice(title,shortcut,mods,check:checked) { [weak self] in
            guard let active = self?.activePlanner else { return }
            if NSApp.currentEvent?.type == .keyDown { active.board?.observeAction(key,keyboard:true) }
            active.command(key)
        }
        item.identifier = NSUserInterfaceItemIdentifier(key)
        item.availability = { [weak self] choice in self?.activePlanner.configure(choice,key:key) }
        return item
    }

    // Use the same restriction for the menu bar, action finder and direct keyboard commands.
    func phaseRestriction(_ key:String) -> String? {
        switch key {
        case "done","auto","durationDelta","chain","scheduleOptions","allPred","openCalendar": break
        case "cellHistory","editCell","fillDown":
            if board.column == .title || board.column == .id { return nil }
        default: return nil
        }
        guard board.selection.contains(where:schedule.isPhase) else { return nil }
        if board.selection.count > 1 { return "选区包含阶段，请只选择要操作的任务。" }
        if key == "done" { return "阶段进度由子任务汇总，请标记具体任务。" }
        return "请在子任务上操作。移动整个阶段可拖动阶段条。"
    }

    // The finder shows the same explanation as a disabled menu item.
    func configure(_ item:Choice,key:String) -> String? {
        if ["help","aiHelp","feedback"].contains(key) { return nil }
        if key == "softwareUpdate" {
            let update = coordinator.softwareUpdate
            item.title = update.menuTitle
            return update.enabled ? nil:update.title
        }
        guard let b = board else { return nil }
        let count = b.kanban?.selectedIDs.count ?? b.selection.count
        let lineAction = !showingHome && b.pickedLine != nil && (key=="edit" || key=="delete")
        func check(_ on:Bool) { item.state = on ? .on:.off }
        switch key {
        case "search": item.title = showingHome ? "搜索项目":"搜索任务"
        case "edit" where lineAction: item.title = "编辑选中依赖"
        case "delete" where lineAction: item.title = "解除选中依赖"
        case "edit" where count==1 && b.chosen.map({ schedule.isPhase($0.id) }) == true: item.title = "重命名阶段"
        case "edit": item.title = count>1 ? "批量编辑 \(count) 项任务":"编辑任务详情"
        case "done": item.title = count>1 ? "将 \(count) 项标为已完成":"标为已完成"
        case "delete": item.title = showingHome ? "从列表移除项目":(count>1 ? "删除 \(count) 项任务":"删除任务")
        case "trial": item.title = trial == nil ? "开始试排":"结束试排"
        case "setBaseline": item.title = plan.baseline == nil ? "将当前计划设为基线":"用当前计划更新基线"
        case "fitSelected": item.title = b.fitOrigin == nil ? "缩放到所选任务":"恢复原时间轴"
        case "collapse": item.title = b.collapsed.isEmpty && b.folded.isEmpty ? "折叠全部层级":"展开全部层级"
        case "toggleCompleted": item.title = b.hideCompleted ? "显示已完成任务":"隐藏已完成任务"
        case "present": item.title = b.presentation == nil ? "进入只读演示与圈画":"结束只读演示"
        case "toggleChildren": item.title = b.selected.map(b.folded.contains) == true ? "展开子任务":"收起子任务"
        case "showLate": check(plan.fields?.showLate == true)
        case "critical": check(b.highlightCritical)
        case "highlightToday": check(b.highlightToday)
        case "links": check(b.showLinks)
        case "chart": check(b.currentView=="chart")
        case "timelineOnly": check(b.currentView=="timeline")
        case "combine": check(b.kanban?.pair != nil)
        case "table": check(b.kanban == nil && !b.gantt)
        case "kanban","cardList","cardFree","cardCalendar":
            if trial != nil { return "请先结束试排" }
            check(b.kanban?.pair == nil && b.kanban?.mode == (["cardList":"list","cardFree":"free","cardCalendar":"calendar"][key] ?? "board"))
        case "tips": check(b.tipsEnabled)
        case "showBaseline": check(plan.baseline != nil && b.prefs.showBaseline == true)
        case "reviewOnly": check(b.review?.changesOnly == true)
        default:
            if key.hasPrefix("col/") && !item.title.hasPrefix("隐藏") { check(b.columns.contains { "col/"+$0.key == key }) }
            if key.hasPrefix("theme/") { check(key == "theme/\(theme)") }
            if key.hasPrefix("density/") { check(key == "density/"+b.prefs.density.rawValue) }
            if key.hasPrefix("scale/") { check(b.zoom == nil && b.zeroDay == nil && key == "scale/"+b.scale.rawValue) }
            if key.hasPrefix("caption/") {
                let fields = key == "caption/default" ? GanttField.standard:GanttCaption(rawValue:String(key.dropFirst(8)))?.fields
                check(fields == b.captionMode)
            }
            if key.hasPrefix("filter/") { check(b.lens == nil && key == "filter/"+b.filter) }
        }
        if ["new","newWindow","open","home","newTab","sample","splitTab","joinTabs","nextTab","previousTab"].contains(key) {
            if ["splitTab","nextTab","previousTab"].contains(key), (projectTabGroup?.windows.count ?? 0)<2 { return "当前窗口只有一个标签页" }
            if key == "joinTabs",!projectWindows.contains(where:{ $0.projectTabGroup !== projectTabGroup }) { return "所有标签页已在同一窗口" }
            return nil
        }
        if showingHome {
            if ["import","paste","undo","search","replayExample","cli","feishuAccount","delete","tips","findAction","agentTools"].contains(key) || key.hasPrefix("theme/") { return nil }
            return "先打开一个项目"
        }
        if b.review != nil && !key.hasPrefix("review") && !["pageIn","pageOut","pageReset"].contains(key) { return "先采用或取消 AI 建议" }
        if b.presentation != nil && !["present","undo","pageIn","pageOut","pageReset"].contains(key) { return "先结束只读演示" }
        if key.hasPrefix("review") && b.review == nil { return "先预览一组 AI 建议" }
        if b.kanban != nil {
            if key == "fillDown" { return "先在表格或瀑布中选中要填充的列" }
            if key == "insert" || key == "after" { return "卡片请用「新增卡片」，在表格中可按行插入" }
            if key == "edit" && count > 1 { item.title = "批量修改 \(count) 项…" }
        }
        if lineAction { return nil }
        if let reason = phaseRestriction(key) { return reason }
        switch key {
        case "insert","after","edit","delete","done","auto","copyGroup","saveTemplate","durationDelta","nest","outdent","copyImage","locate","copyCell","pasteCell":
            if count == 0 { return "先选择任务" }
        case "allPred","child","scheduleOptions","cellHistory","copyID","waitReason","toggleChildren","openCalendar":
            if count != 1 { return "先选择一项任务" }
            if key == "allPred" && b.chosen?.links.isEmpty != false { return "所选任务没有前置任务" }
        case "chain","fillDown":
            if count < 2 { return "先选择至少两项任务" }
            if key == "fillDown" && b.column == .id { return "序号由系统自动排列" }
        case "task/indent","task/outdent","task/up","task/down":
            if !b.browsing { return "先清除搜索与筛选" }
            if count == 0 { return "先选择任务" }
        case "clearBaseline","baseline":
            if plan.baseline == nil { return "先将当前计划设为基线" }
        case "fitSelected":
            if b.fitOrigin == nil && b.selection.subtracting(schedule.pending).isEmpty { return "先选择已排期的任务" }
        case "captionPicker": if !b.gantt { return "切换到瀑布或甘特图后自定义标注" }
        case "impact": if plan.tasks.isEmpty { return "先添加任务" }
        default: break
        }
        return nil
    }

    // Every surface uses these same branches. Keep frequently used actions one click away.
    func actionMenu(_ name:String,point:Point? = nil,in pane:Board? = nil) -> NSMenu {
        let menu = NSMenu()
        let opt:NSEvent.ModifierFlags = [.command,.option], shift:NSEvent.ModifierFlags = [.command,.shift]
        func add(_ key:String,_ title:String,_ shortcut:String = "",_ mods:NSEvent.ModifierFlags = [.command]) {
            menu.addItem(menuItem(key,title:title,shortcut:shortcut,mods:mods))
        }
        func group(_ name:String,_ title:String,_ icon:String) {
            let item = NSMenuItem(title:title,action:nil,keyEquivalent:"")
            item.submenu = actionMenu(name,point:point)
            item.image = NSImage(systemSymbolName:icon,accessibilityDescription:nil)
            menu.addItem(item)
        }
        func divider() { menu.addItem(.separator()) }
        func finder() { divider(); add("findAction","查找功能","k") }
        switch name {
        case "file","project":
            if name == "project" {
                add("settings","项目名称与开始日",","); add("calendar","项目工作日历"); divider()
            }
            add("new","新建项目","n"); add("open","打开项目","o"); add("newWindow","新建独立窗口","n",shift)
            add("home","返回最近项目","0",shift); group("importMenu","导入与回填","square.and.arrow.down")
            divider(); add("save","保存","s"); add("saveAs","另存为新项目","s",shift); add("issueEdition","保存新交付版")
            group("versions","版本与变更","clock.arrow.circlepath")
            group("feishuOptions","飞书多维表格","icloud.and.arrow.up")
            group("formats","导出与分享","square.and.arrow.up")
            if name == "file" { divider(); add("settings","项目名称与开始日",","); add("calendar","项目工作日历") }
            else { group("guides","帮助与技巧","questionmark.circle"); finder() }
        case "guides":
            add("help","使用帮助","/"); add("feedback","问题反馈…"); add("replayExample","体验 AI 回放"); add("tips","停顿时显示使用技巧"); add("cli","复制 CLI 路径")
        case "importMenu":
            add("import","从文件导入计划","i",opt); add("paste","从剪贴板导入任务","v",opt)
            add("merge","将 Excel 修改回填到当前计划"); divider(); add("sample","打开示例计划")
        case "versions":
            add("projectReplay","AI 回放与区间选择")
            add("history","查看或恢复历史版本","y",shift); add("snapshot","命名当前版本")
            add("cellHistory","查看和还原单元格历史","y",opt)
            divider(); add("deliveryHistory","追溯交付日期变更"); add("meeting","汇总周会变化")
        case "analysis":
            add("critical","突出关键路径","3")
            divider()
            group("scheduleAnalysis","排期与试排","calendar.badge.clock")
            group("delivery","交付与工期","flag")
            group("executionMenu","执行与人员负荷","person.2")
            group("milestones","里程碑与多项目","diamond")
            divider()
            group("baselines","计划基线","square.stack.3d.down.right")
            group("versions","版本与变更","clock.arrow.circlepath")
            finder()
        case "scheduleAnalysis","dependencies":
            add("scheduleOptions","设置任务排期与承诺日")
            add("inspectDates","查看排期来源与补班")
            add("waitReason","查看任务等待原因")
            if name == "dependencies" {
                add("auto","恢复自动排期"); add("durationDelta","按工作日增减工期")
                divider(); add("allPred","查看并定位前置任务")
                add("chain","按行序串联任务（FS）","l",shift)
            }
            divider(); add("impact","预演修改对工期的影响"); add("trial","开始试排","r",opt)
        case "delivery":
            add("deadline","从目标交付日倒排"); add("compress","查找能提前交付的任务")
            add("execution","对比计划、预计与实际完工"); add("deliveryHistory","追溯交付日期变更")
        case "executionMenu":
            add("work","查看今天可开工的任务与阻碍"); add("unlocks","按可解锁的后续任务数排序")
            add("overlaps","查看责任人时间冲突"); add("execution","对比计划、预计与实际完工")
        case "milestones":
            add("overview","汇总多项目里程碑"); add("align","按里程碑对齐两个窗口")
            add("brief","导出单页里程碑简报")
        case "baselines":
            add("setBaseline","将当前计划设为基线"); add("showBaseline","在甘特图叠加基线","b")
            add("baseline","对比当前计划与基线","b",shift); divider(); add("clearBaseline","清除当前基线")
        case "task":
            add("edit","编辑任务详情","e"); add("insertHere","在当前位置插入任务","\r")
            group("insertions","新增与插入","plus.rectangle")
            group("structure","层级与顺序","list.bullet.indent")
            group("dependencies","排期与依赖","calendar")
            add("duplicateBelow","在下方复制一份")
            group("copyMenu","复制与模板","doc.on.doc")
            divider(); add("done","标为已完成"); add("delete","删除任务","\u{8}")
        case "addMore","insertions":
            add("insert","在上方插入任务","i"); add("after","在下方插入任务","i",shift); add("child","添加子任务")
            add("add","在末尾新增任务"); divider(); add("newPhase","新增阶段"); add("milestone","新增里程碑","m",shift); add("addDetail","新增并填写任务详情")
            if name == "addMore" {
                divider(); add("paste","粘贴多行任务","v",opt); add("outline","粘贴缩进清单")
                group("templates","任务组模板","square.stack"); group("importMenu","导入与回填","square.and.arrow.down")
            } else { add("outline","粘贴缩进清单") }
        case "structure":
            add("task/indent","降为子任务    ⌥→"); add("task/outdent","提升一级    ⌥←")
            add("task/up","同级上移    ⌥↑"); add("task/down","同级下移    ⌥↓")
            divider(); add("nest","将所选任务编入新阶段","]"); add("outdent","移出一级阶段","[")
            add("collapse","折叠全部层级")
        case "copyMenu":
            add("copyGroup","复制任务组","c",shift); add("copyImage","复制选区与甘特图","c",opt)
            add("copyID","复制固定任务 ID"); divider()
            add("saveTemplate","将所选任务保存为模板"); add("templates","管理和插入任务组模板")
        case "searchMenu":
            add("search","搜索任务","f"); add("findAction","查找功能","k")
        case "phase":
            guard let point else { break }
            let board = pane ?? self.board!
            let row = board.rowAt(point.y)
            guard let target = board.phaseAt(row) else { break }
            let entry = board.rows[row]
            if board.browsing {
                let closed = target.depth.map { board.collapsed.contains(GroupKey(first:target.first,depth:$0)) } ?? board.folded.contains(target.first)
                menu.addItem(Choice(closed ? "展开此阶段":"收起此阶段") { [weak board] in
                    guard let board else { return }
                    if case .group(let phase) = entry {
                        if !board.collapsed.insert(phase.key).inserted { board.collapsed.remove(phase.key) }
                        board.refreshDisclosure()
                    } else { board.toggleChildren(target.first) }
                })
            } else { add("clear","回到完整计划") }
            menu.addItem(Choice("重命名此阶段") { [weak board] in
                guard let board else { return }
                if case .group(let phase) = entry { board.app.renameGroup(phase) }
                else {
                    board.select(target.first,.title)
                    board.beginEdit()
                }
            })
            menu.addItem(Choice("在此阶段新增任务") { [weak board] in
                guard let board else { return }
                let tasks = board.plan.tasks
                var fields:Fields = [:]
                if let depth = target.depth {
                    fields["phase"] = tasks[target.range.lowerBound].phases.prefix(depth+1).joined(separator:" / ")
                    if target.range.upperBound<tasks.count { fields["before"] = String(tasks[target.range.upperBound].id) }
                } else { fields["parent"] = String(target.first) }
                if let pair = board.pairParent {
                    pair.host.quickAdd(in:.todo,from:board,rect:Rect(origin:point,size:CGSize(width:2,height:2)),prefill:fields)
                } else {
                    fields["title"] = "新任务"
                    board.app.startDraft(fields)
                }
            })
            let dissolve = Choice("解散阶段") { [weak board] in board?.dissolvePhase(target) }
            dissolve.toolTip = target.depth == nil ? "恢复原任务并将直接子任务提升一级，保留所有任务":"移除这一层阶段，保留任务和下级阶段"
            menu.addItem(dissolve)
            if board.pairParent == nil {
                divider()
                if target.depth == nil {
                    group("structure","层级与顺序","list.bullet.indent")
                    group("copyMenu","复制与模板","doc.on.doc")
                }
                add("newPhase","新增阶段")
                add("collapse","折叠全部层级")
                if board.gantt { group("captions","甘特图标注","textformat") }
                finder()
            }
        case "context","chartContext":
            let column = board.column, multi = board.selection.count>1
            if name == "context" && column != .id {
                if !multi || column == .status {
                    if column.isDate { add("openCalendar","打开「\(plan.columnName(column))」日历") }
                    else { add("editCell","编辑「\(plan.columnName(column))」") }
                }
                add("copyCell","复制「\(plan.columnName(column))」","c"); add("pasteCell","粘贴到「\(plan.columnName(column))」","v")
                if multi { add("fillDown","用首行向下填充「\(plan.columnName(column))」","d") }
                else { add("cellHistory","查看和还原「\(plan.columnName(column))」历史","y",opt) }
                divider()
            }
            add("edit","编辑任务详情","e")
            if multi { add("chain","按行序串联任务（FS）","l",shift); add("durationDelta","按工作日增减工期") }
            else {
                if board.chosen?.links.isEmpty == false { add("allPred","查看并定位前置任务") }
                if let id = board.selected,let k = schedule.outline.index[id],board.hasVisibleChildren(k),board.browsing {
                    add("toggleChildren","收起子任务")
                }
            }
            add("done","标为已完成")
            if name == "chartContext" {
                add("fitSelected","缩放到所选任务","9",opt)
                group("captions","甘特图标注","textformat")
            }
            if !board.browsing { add("clear","回到完整计划") }
            if board.returnPosition != nil { add("backLink","返回原任务    Esc") }
            divider()
            group("insertions","新增与插入","plus.rectangle")
            group("structure","层级与顺序","list.bullet.indent")
            group("dependencies","排期与依赖","calendar")
            group("selectionChart","甘特图与定位","chart.bar.xaxis")
            group("copyMenu","复制与模板","doc.on.doc")
            group("aiInput","AI 协作","sparkles")
            finder(); add("delete","删除任务","\u{8}")
        case "ai","aiInput":
            if name == "ai" { add("aiHelp","AI 协作入门"); divider() }
            add("aiContext","复制选区和可修改范围给 AI")
            add("aiClipboard","预览剪贴板中的 AI 建议")
            add("aiFile","从 JSON 文件预览 AI 建议")
            if name == "ai" {
                divider(); group("aiReview","审阅与采用建议","checklist")
                divider(); add("agentTools","安装或检查本机 Agent 工具"); add("cli","复制内置 CLI 路径")
            }
        case "aiReview":
            add("reviewGroups","选择建议组"); add("reviewOnly","只看有变化的任务")
            add("reviewAdopt","采用所选建议"); add("reviewCancel","取消预览")
        case "feishuOptions":
            add("feishu","同步当前计划到飞书","s",opt); add("feishuOpen","打开已绑定的多维表格")
            add("feishuPeople","管理同名责任人")
            add("feishuManage","管理飞书绑定")
            if let url,let id = try? Library().projectID(for:url),preferences.bool(forKey:"skipCloseSync-\(id)") {
                add("restoreCloseSync","恢复关闭前的同步提醒")
            }
            divider(); add("feishuAccount","飞书登录与退出")
        case "export","formats":
            add("xlsx","导出 Excel 工作簿"); add("pdf","导出 PDF 计划与甘特图","p")
            add("brief","导出单页里程碑简报"); add("external","预览对外导出内容"); divider()
            add("copyImage","复制选区与甘特图","c",opt); add("present","进入只读演示与圈画","p",opt)
            if name == "export" { group("feishuOptions","飞书多维表格","icloud.and.arrow.up") }
        case "view":
            add("chart","瀑布","1"); add("table","表格","2"); add("timelineOnly","甘特图"); add("combine","更多视图"); add("kanban","看板"); add("cardList","任务清单"); add("cardFree","自由板"); add("cardCalendar","交期日历"); add("critical","突出关键路径","3")
            add("highlightToday","突出今天和近期任务")
            add("toggleCompleted","隐藏已完成任务","4")
            divider()
            group("captions","甘特图标注","textformat")
            group("timeline","时间轴与定位","calendar")
            group("tableStyle","列与行距","tablecells")
            group("filters","筛选任务","line.3.horizontal.decrease.circle")
            group("page","整体缩放","plus.magnifyingglass")
            group("appearance","外观","circle.lefthalf.filled")
            divider(); add("present","进入只读演示与圈画","p",opt)
        case "page":
            add("pageIn","整体放大","="); add("pageOut","整体缩小","-"); add("pageReset","恢复 100%","0")
        case "appearance":
            for (i,title) in ["跟随系统","浅色","深色"].enumerated() { add("theme/\(i)",title) }
        case "lateMenu":
            add("showLate","显示已延期"); add("filter/已延期","只看已延期任务")
        case "tableStyle","columns":
            if name == "columns",let p = point,let c = board.colAt(p.x) {
                add("alias/"+c.key,"重命名列「\(plan.columnName(c))」")
                if c == .status {
                    add("options/status","编辑状态选项"); add("showLate","显示已延期"); add("filter/已延期","只看已延期任务")
                }
                if case .custom = c { add("options/"+c.key,"管理列选项") }
                divider()
            }
            add("newField","添加自定义列")
            if name == "columns",let p = point,p.x < board.tableWidth,let c = board.colAt(p.x),c != .id {
                if let i = board.columns.firstIndex(of:c) {
                    if i>1 { add("leftColumn/"+c.key,"将「\(plan.columnName(c))」左移一列") }
                    if i+1<board.columns.count { add("rightColumn/"+c.key,"将「\(plan.columnName(c))」右移一列") }
                    if board.prefs.widths[c.key] != nil { add("resetWidth/"+c.key,"恢复「\(plan.columnName(c))」默认宽度") }
                    if c != .title { add("col/"+c.key,"隐藏「\(plan.columnName(c))」列") }
                    if !menu.items.isEmpty { divider() }
                }
            }
            group("fields","显示或隐藏列","tablecells")
            group("density","行距","arrow.up.and.down")
            if name == "columns" { group("layouts","本机列布局","rectangle.3.group") }
            else { add("layouts","管理本机列布局"); add("compact","切换行距") }
            add("collapse","折叠全部层级")
            divider(); add("resetOrder","恢复默认列序"); add("reset","恢复默认排版")
        case "fields":
            for c in Column.allCases where c != .title && c != .id { add("col/"+c.key,plan.columnName(c)) }
            for field in plan.fields?.columns ?? [] { add("col/"+field.id,field.name) }
        case "density":
            for d in Density.allCases { add("density/"+d.rawValue,"\(d.label)   \(Int(d.height))") }
        case "templates","layouts": return presetMenu(layout:name == "layouts")
        case "filters","filter":
            add("toggleCompleted","隐藏已完成任务","4")
            add("readyToday","只看今天可开工的任务")
            if name == "filter" { group("statuses","按任务状态筛选","circle.dotted") }
            else { add("filter","按任务状态筛选") }
            add("work","查看待核实任务与阻碍"); divider(); add("clear","清除搜索与筛选")
        case "statuses":
            add("filter/","全部状态")
            let basic = ["未开始","进行中","已完成","受阻","待排","待确认"]
            for s in basic+Set(plan.tasks.map(\.status)).subtracting(basic).filter({ !$0.isEmpty }).sorted() { add("filter/"+s,plan.fields?.statesByName[s] ?? s) }
            for opt in plan.fields?.business ?? [] { add("filter/"+opt.name,opt.name) }
            add("filter/已延期","已延期")
        case "selectionChart":
            add("locate","在甘特图定位任务"); add("fitSelected","缩放到所选任务","9",opt)
            add("highlightToday","突出今天和近期任务")
            add("links","显示依赖线"); add("critical","突出关键路径","3"); add("showBaseline","在甘特图叠加基线","b")
            group("captions","甘特图标注","textformat")
        case "timeline","chartHeader","scale":
            if name != "timeline" { group("captions","甘特图标注","textformat"); divider() }
            for s in Scale.allCases { add("scale/"+s.rawValue,s == .fit ? s.label:"按"+s.label+"显示") }
            divider(); add("fitSelected","缩放到所选任务","9",opt); add("fit","显示全部日期","0",opt)
            if name != "scale" {
                add("zoomIn","放大时间轴","=",opt); add("zoomOut","缩小时间轴","-",opt)
                divider(); add("today","定位今天","t",opt); add("locate","定位所选任务"); add("axisFocus","聚焦时间轴","g",opt)
                add("highlightToday","突出今天和近期任务")
                add("links","显示依赖线"); add("showBaseline","在甘特图叠加基线","b")
            }
        case "captions":
            add("captionPicker","自定义甘特图标注")
            divider()
            add("caption/default","任务名称和工期（默认）")
            for mode in GanttCaption.allCases { add("caption/"+mode.rawValue,mode.title) }
        default: break
        }
        return menu
    }
}
