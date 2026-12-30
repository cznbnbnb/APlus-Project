import Cocoa

struct ActionResult {
    let key:String
    let title:String
    var path:String
    var alternatePaths = [String]()
    let shortcut:String
    let reason:String?
    let checked:Bool

    // Words people use when they don't yet know the menu title.
    static let aliases = [
        "softwareUpdate":"检查更新 软件升级 下载更新 安装更新 重启 OTA GitHub 更新日志",
        "help":"入门 教程 帮助 说明 快捷键 使用提示","feedback":"反馈 建议 问题 问卷 bug 提交记录",
        "splitTab":"拆分 分离 拖出 独立 标签 页签 并排", "joinTabs":"合并 拖回 标签 页签 窗口",
        "new":"新建 文档 瀑布 敏捷 看板 迭代 Kanban Agile", "newTab":"新建 标签 页签", "newWindow":"独立 窗口 并排",
        "chart":"表格加甘特图 瀑布视图 组合 分栏 左右 排期", "timelineOnly":"纯甘特图 仅看时间轴",
        "combine":"更多视图 组合视图 新建组合 顶栏 固定 收起 隐藏 排序 拼接 分栏 双栏 左右 上下 分屏 并排 自由组合",
        "kanban":"敏捷 看板 筛选 排序 优先级 分列 负责人 未指派",
        "cardFree":"自由板 卡片 堆叠 叠放 便签","cardList":"任务清单 待办","cardCalendar":"交期日历 目标日",
        "agentTools":"AI 助手 skill 技能 命令行 CLI Agent 工具",
        "overlaps":"冲突 重叠 资源 负荷 负责人 人员 忙闲 撞期",
        "inspectDates":"补班 节假日 日期来源 手动 自动",
        "calendar":"放假 周末 工作日 休息日 节假日 调休",
        "newPhase":"新建阶段 创建阶段 添加阶段 第一项任务", "nest":"任务分组 编入阶段 批量分组",
        "task/indent":"缩进 降级 子任务", "task/outdent":"取消缩进 升级 父任务",
        "toggleCompleted":"隐藏完成 显示完成 已完成任务",
        "deadline":"倒推 截止日期 交期", "compress":"压缩 缩短 赶工 提前",
        "scheduleOptions":"截止日期 目标日 承诺日期 缓冲 约束 待排",
        "history":"版本历史 还原 回退", "cellHistory":"修改记录 单元格历史",
        "projectReplay":"AI 回放 查看修改 选择区间 查看历史 时间范围 版本之间",
        "impact":"预演 变更 影响分析 延期", "execution":"偏差 进度 延期",
        "critical":"关键线路 关键任务 关键路径", "unlocks":"阻塞 后续任务",
        "highlightToday":"今日高亮 今天 近日 临近任务 聚焦 琥珀色 黄色 序号 渐变",
        "chain":"串行 连接 前置 依赖", "allPred":"前驱 上游 依赖",
        "feishu":"云同步 多维表格 Lark", "feishuPeople":"飞书 重名 人员 部门 选人 改选 匹配", "feishuAccount":"账号 登录 退出",
        "import":"打开 Excel xlsx csv xml", "merge":"更新 Excel 增量导入",
        "copyImage":"截图 图片 分享", "brief":"汇报 报告",
        "captionPicker":"自选标注 责任人 进度 状态 标签 显示内容",
        "caption/default":"甘特图工期 显示工期 恢复默认标注",
        "caption/both":"甘特图日期 任务名称 时间范围 起止日期 标签",
        "caption/none":"隐藏标注 隐藏名称 隐藏日期", "baseline":"对照 原计划 比较"
    ]
}

extension Planner {
    func actionIndex() -> [ActionResult] {
        var results = [ActionResult](), index = [String:Int]()
        func collect(_ menu:NSMenu,_ path:[String]) {
            for item in menu.items {
                if let submenu = item.submenu { collect(submenu,path+[item.title]); continue }
                guard let choice = item as? Choice,let key = choice.identifier?.rawValue,key != "findAction" else { continue }
                let location = path.joined(separator:"  ›  ")
                if let i = index[key] {
                    results[i].alternatePaths.append(location)
                    continue
                }
                index[key] = results.count
                let reason = configure(choice,key:key)
                var shortcut = ""
                if !item.keyEquivalent.isEmpty {
                    let mask = item.keyEquivalentModifierMask
                    if mask.contains(.control) { shortcut += "⌃" }
                    if mask.contains(.option) { shortcut += "⌥" }
                    if mask.contains(.shift) { shortcut += "⇧" }
                    if mask.contains(.command) { shortcut += "⌘" }
                    shortcut += ["\r":"↩","\t":"Tab","\u{19}":"Tab","\u{8}":"⌫","=":"+","-":"−"][item.keyEquivalent] ?? item.keyEquivalent.uppercased()
                }
                let parts = item.title.components(separatedBy:"    ")
                results.append(ActionResult(key:key,title:parts[0],path:location,
                                            shortcut:parts.count>1 ? parts[1]:shortcut,reason:reason,checked:item.state == .on))
            }
        }
        // Use the actual menus, including custom statuses and the active column.
        if let root = NSApp.mainMenu {
            for entry in root.items {
                if let menu = entry.submenu { collect(menu,[entry.title]) }
            }
        }
        collect(actionMenu("statuses"),["筛选","按任务状态筛选"])
        if board.selected != nil { collect(actionMenu("context"),["任务右键"]) }
        return results
    }
    func findAction() {
        let finder = ActionFinder(actionIndex())
        defer { finder.form.dispose() }
        if finder.form.run(),let choice = finder.current,choice.reason == nil {
            if !showingHome { window.makeFirstResponder(board) }
            command(choice.key)
        }
    }
}

final class ActionFinder:NSObject,NSSearchFieldDelegate,NSTableViewDelegate,NSTableViewDataSource {
    let form = Form("查找功能",476,width:578,accept:"执行")
    let search = NSSearchField(frame:Rect(x:18,y:15,width:542,height:32))
    let table = NSTableView()
    let status:NSTextField
    let all:[ActionResult]
    var matches = [ActionResult]()
    var current:ActionResult? { matches.indices.contains(table.selectedRow) ? matches[table.selectedRow]:nil }

    init(_ actions:[ActionResult]) {
        all = actions
        status = form.caption("",20,438,340,hint:true)
        super.init()
        search.controlSize = .large
        search.placeholderString = "搜索功能，如「倒排」「责任人冲突」「甘特图日期」"
        search.setAccessibilityLabel("查找功能")
        search.delegate = self
        search.target = self; search.action = #selector(changed)
        search.sendsSearchStringImmediately = true
        form.addSubview(search); form.first = search
        let scroll = NSScrollView(frame:Rect(x:0,y:60,width:578,height:355))
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        table.style = .plain; table.headerView = nil; table.rowHeight = 50
        table.intercellSpacing = .zero; table.backgroundColor = Ink.paper
        let column = NSTableColumn(identifier:NSUserInterfaceItemIdentifier("action"))
        column.width = 558; column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.target = self; table.doubleAction = #selector(choose)
        table.delegate = self; table.dataSource = self
        table.setAccessibilityLabel("功能和菜单位置")
        scroll.documentView = table; form.addSubview(scroll)
        changed()
    }
    @objc func changed() {
        let query = search.stringValue.clean.lowercased()
        let words = query.split(whereSeparator:\.isWhitespace)
        if words.isEmpty { matches = all }
        else {
            matches = all.compactMap { item -> (ActionResult,Int)? in
                let title = item.title.lowercased()
                let keywords = (ActionResult.aliases[item.key] ?? "").lowercased()
                let text = title+" "+keywords+" "+item.shortcut.lowercased()
                let paths = [item.path]+item.alternatePaths
                let location = paths.first { path in
                    words.allSatisfy { (path.lowercased()+" "+title).contains($0) }
                }
                guard location != nil || words.allSatisfy({ (text+" "+paths.joined(separator:" ").lowercased()).contains($0) }) else { return nil }
                let priority = title == query ? 0 : (title.contains(query) ? 1 : (location != nil ? 2:3))
                var matched = item
                if let location { matched.path = location }
                return (matched,priority)
            }.sorted { $0.1<$1.1 }.map(\.0)
        }
        table.reloadData()
        if matches.isEmpty { table.deselectAll(nil) }
        else {
            table.selectRowIndexes(IndexSet(integer:0),byExtendingSelection:false)
            table.scrollRowToVisible(0)
        }
        updateStatus()
    }
    func updateStatus() {
        form.ok.isEnabled = current != nil && current?.reason == nil
        status.stringValue = current?.reason ?? (matches.isEmpty ? "没有匹配的功能，试试更短的词":"\(matches.count) 项功能    ↑ ↓ 选择    ↩ 执行    Esc 关闭")
        status.textColor = current?.reason == nil ? Ink.sub:Ink.warn
    }
    func tableViewSelectionDidChange(_ notification:Notification) { updateStatus() }
    func numberOfRows(in tableView:NSTableView) -> Int { matches.count }
    func tableView(_ tableView:NSTableView,viewFor column:NSTableColumn?,row:Int) -> NSView? {
        let item = matches[row]
        let cell = NSTableCellView(frame:Rect(x:0,y:0,width:column!.width,height:50))
        let title = NSTextField(labelWithString:item.title)
        title.font = .systemFont(ofSize:13,weight:.medium)
        title.textColor = item.reason == nil ? .labelColor:.secondaryLabelColor
        title.frame = Rect(x:34,y:25,width:427,height:18)
        cell.textField = title; cell.addSubview(title)
        let path = NSTextField(labelWithString:item.path+(item.reason.map { "   ·   "+$0 } ?? ""))
        path.frame = Rect(x:34,y:6,width:504,height:17)
        path.textColor = .secondaryLabelColor; path.font = .systemFont(ofSize:11.5)
        cell.addSubview(path)
        if item.checked {
            let tick = NSImageView(frame:Rect(x:11,y:24,width:17,height:17))
            tick.image = NSImage(systemSymbolName:"checkmark",accessibilityDescription:"已启用"); cell.addSubview(tick)
        }
        let key = NSTextField(labelWithString:item.shortcut)
        key.textColor = .secondaryLabelColor; key.font = .systemFont(ofSize:13)
        key.alignment = .right; key.frame = Rect(x:464,y:16,width:75,height:18)
        cell.addSubview(key)
        return cell
    }
    @objc func choose() { if form.ok.isEnabled { NSApp.stopModal(withCode:.OK) } }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy action:Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        switch action {
        case #selector(NSResponder.moveDown(_:)),#selector(NSResponder.moveUp(_:)):
            if !matches.isEmpty {
                let next = table.selectedRow+(action == #selector(NSResponder.moveDown(_:)) ? 1:-1)
                let i = min(matches.count-1,max(0,next))
                table.selectRowIndexes(IndexSet(integer:i),byExtendingSelection:false); table.scrollRowToVisible(i)
            }
        case #selector(NSResponder.insertNewline(_:)): choose()
        case #selector(NSResponder.cancelOperation(_:)): NSApp.stopModal(withCode:.cancel)
        default: return false
        }
        return true
    }
}
