import Cocoa

extension KanbanView {
    func popupMenu(_ key:String,from anchor:String) {
        let menu = NSMenu()
        let button = tools[anchor]!
        func entry(_ title:String,_ checked:Bool = false,_ action:@escaping ()->Void) {
            menu.addItem(Choice(title,check:checked,action:action))
        }
        func section(_ title:String) {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            menu.addItem(NSMenuItem(title:title,action:nil,keyEquivalent:""))
        }
        switch key {
        case "more","modes":
            section("切换布局")
            for item in Board.workModes { entry(item.name,item.key==board.currentView) { self.app.command(item.command) } }
            entry("更多视图",pair != nil) { self.board.choosePair() }
            if key=="modes" { break }
            for id in ["views","filters","sort","group","display","ai","clear"] where tools[id]!.isHidden {
                if id=="group" && !(pair?.contains(.board) ?? (mode=="board")) || id=="clear" && !hasConditions { continue }
                entry(tools[id]!.toolTip ?? id) { self.performTool(id) }
            }
            if mode=="free",pair == nil {
                section("自由板")
                for (id,name) in [("stack","管理叠放"),("note","添加便签"),("arrange","整齐排列")] {
                    entry(name) { self.performTool(id) }
                }
                entry("优先摆放风险项") { self.canvas?.arrange(byRisk:true) }
            }
            section("当前可操作 · \(actionIDs.count) 项")
            if !actionIDs.isEmpty {
                entry("全选当前任务") { self.board.selectAll(nil) }
                entry("复制当前任务清单") { self.copyVisible() }
            }
            if !selectedIDs.isEmpty {
                let ids = selectedIDs
                entry("粘贴到所选 \(ids.count) 项…") {
                    self.pasteCards(self.board.cellPasteboard.string(forType:.string) ?? "",ids:ids)
                }
                entry("批量修改 \(ids.count) 项…") { self.batchMenu(ids,button:button) }
                entry("取消选中") {
                    self.board.select(nil,reveal:false)
                    self.lists.forEach { $0.needsDisplay = true }
                    self.canvas?.needsDisplay = true
                }
            }
            entry("粘贴表格或多行任务…") { self.board.paste("append") }
            entry("批量添加任务…") { self.captureTitles(button) }
            entry("新增并填写详情…") { self.editDetails(nil) }
        case "views":
            board.loadPersonalViews()
            section("常用")
            for (name,filters,group) in [("全部任务",[],"status"),("按负责人看",[],"owner"),
                                        ("未完成",["open"],"status"),("未指派",["unowned"],"status"),("有风险",["risk"],"status")] {
                let preset = CardPreset(name:name,mode:group=="owner" ? "board":mode,query:CardQuery(group:group,filters:filters))
                entry(name,board.cardView==preset) { self.reloadView(preset) }
            }
            for shared in [false,true] {
                let items = shared ? app.plan.cardWorkspace?.views ?? []:board.personalViews
                if !items.isEmpty {
                    section(shared ? "随本项目共享":"我的视图")
                    for item in items { entry(item.name,board.cardView==item) { self.reloadView(item) } }
                }
            }
            menu.addItem(.separator())
            entry("另存为个人视图…") { self.savePreset(false,button) }
            entry("随项目保存视图…") { self.savePreset(true,button) }
            let remove = NSMenu()
            for shared in [false,true] {
                let items = shared ? app.plan.cardWorkspace?.views ?? []:board.personalViews
                for item in items {
                    remove.addItem(Choice((shared ? "共享 · ":"个人 · ")+item.name) {
                        if shared {
                            self.changeSpace("移除共享视图") { $0.views.removeAll { $0.name==item.name } }
                        } else {
                            guard self.board.loadPersonalViews() else { return }
                            self.board.storePersonalViews(self.board.personalViews.filter { $0.name != item.name })
                        }
                    })
                }
            }
            if !remove.items.isEmpty { menu.addItem(withTitle:"移除视图",action:nil,keyEquivalent:"").submenu = remove }
        case "group":
            section("按哪一列摆放卡片")
            for id in groupKeys {
                entry(fieldName(id),query.group==id) {
                    self.rememberScroll()
                    self.query.group = id
                    if id.hasPrefix("field-") { self.board.cardView.field = id }
                    self.reload(resetColumns:true)
                }
            }
            menu.addItem(.separator())
            entry("新建单选列并分组…") { self.createColumn(button) }
            entry("编辑状态和颜色…") { self.app.editFields("options/status") }
        case "filters":
            section("同时满足 · 可多选")
            for (id,name) in Self.quickFilters {
                entry(name,query.filters.contains(id)) {
                    if self.query.filters.contains(id) { self.query.filters.removeAll { $0 == id } }
                    else { self.query.filters.append(id) }
                    self.searchChanged()
                }
            }
            if !query.rules.isEmpty {
                section(query.any ? "满足任一条件 · 点选修改":"满足全部条件 · 点选修改")
                for (i,rule) in query.rules.enumerated() {
                    entry(String(ruleText(rule).prefix(46)),true) { self.rulePicker(button,editing:i) }
                }
                if query.rules.count>1 { entry(query.any ? "改为满足全部条件":"改为满足任一条件") { self.query.any.toggle(); self.searchChanged() } }
            }
            menu.addItem(.separator())
            entry("添加筛选条件…") { self.rulePicker(button) }
            if hasConditions { entry("清除筛选和搜索") { self.performTool("clear") } }
        case "sort":
            if !query.sort.isEmpty {
                section("按以下顺序排列 · 点选移除")
                for (i,sort) in query.sort.enumerated() {
                    entry("\(i+1)　"+fieldName(sort.key)+(sort.descending ? " ↓":" ↑"),true) {
                        self.query.sort.remove(at:i); self.reload()
                    }
                }
            }
            section("添加或修改排序")
            for field in filterKeys {
                let name = fieldName(field)
                let sub = NSMenu()
                for down in [false,true] {
                    let titles = ["priority":["高 → 低","低 → 高"],"due":["最近交付在前","最晚交付在前"]][field] ?? ["升序","降序"]
                    let sort = CardSort(key:field,descending:down)
                    sub.addItem(Choice(titles[down ? 1:0],check:query.sort.contains(sort)) {
                        if let i = self.query.sort.firstIndex(where:{ $0.key==field }) { self.query.sort[i] = sort }
                        else { self.query.sort.append(sort) }
                        self.reload()
                    })
                }
                menu.addItem(withTitle:name,action:nil,keyEquivalent:"").submenu = sub
            }
            menu.addItem(.separator())
            entry("手动顺序",query.sort.isEmpty) { self.query.sort = []; self.reload() }
            if !query.order.isEmpty { entry("恢复项目原顺序") { self.query.order = []; self.query.sort = []; self.reload() } }
        case "display":
            section("卡片附加信息")
            entry("备注",board.cardView.field.isEmpty) { self.board.cardView.field = ""; self.reload() }
            for col in app.plan.fields?.columns ?? [] where col.kind == .single {
                entry(col.name,board.cardView.field==col.id) { self.board.cardView.field = col.id; self.reload() }
            }
            entry("新建单选列并分组…") { self.createColumn(button) }
            if let field = cardField { entry("管理「\(field.name)」选项…") { self.app.editFields("options/"+field.id) } }
            menu.addItem(.separator())
            entry("设置进行中上限…") {
                self.prompt(button,title:"进行中上限",value:String(self.board.cardView.limit),hint:"按全项目提醒，填 0 关闭") { text in
                    guard let n = Int(text),(0...20000).contains(n) else { return "请填 0 至 20000 的整数。" }
                    self.board.cardView.limit = n; self.reload(); return nil
                }
            }
            entry("编辑状态和颜色…") { self.app.editFields("options/status") }
        case "stack":
            canvas?.stackCommands(menu)
        case "ai":
            let ids = board.selection.isEmpty ? actionIDs:selectedIDs
            section(board.selection.isEmpty ? "当前视图 · \(ids.count) 项":"选中范围内 · \(ids.count) 项")
            if !ids.isEmpty {
                for (action,title) in [("aiContext","复制所选范围给 AI…"),("aiClipboard","预览剪贴板中的建议…"),("aiFile","从文件预览建议…")] {
                    entry(title) {
                        self.app.proposalDialog(action,cardIDs:ids)
                    }
                }
            } else { entry("清除筛选再选择") { self.performTool("clear") } }
            menu.addItem(.separator())
            entry("回看项目修改…") { self.app.command("projectReplay") }
            entry("设置 AI 助手…") { self.app.command("agentTools") }
        default: break
        }
        showMenu(menu,from:button)
    }
    func showMenu(_ menu:NSMenu,from button:NSView,at point:Point? = nil) {
        #if APLUS_BACKGROUND_TESTS
        if window?.ignoresMouseEvents == true { inspectMenu?(menu); return }
        #endif
        menu.popUp(positioning:nil,at:point ?? Point(x:0,y:button.isFlipped ? button.bounds.height:0),in:button)
    }
    func createColumn(_ button:NSView) {
        let box = CardCondition()
        box.newColumn = true
        box.confirm = { [weak self,weak box] name in
            guard let self,let box else { return nil }
            let choices = box.options.stringValue.parts
            guard !name.isEmpty,!choices.isEmpty else { return "请填写列名和至少一个选项。" }
            var next = self.app.plan, schema = next.fields ?? ProjectFields()
            let field = ProjectColumn(name:name,kind:.single,options:choices.enumerated().map { FieldOption(name:$0.element,color:$0.offset%6) })
            schema.columns.append(field)
            var layout = self.board.prefs
            layout.tableColumns.append(.custom(field.id)); layout.ganttColumns.append(.custom(field.id))
            next.layout = layout
            do {
                try next.configureFields(schema)
                try self.app.apply(next)
                self.board.cardView.field = field.id; self.query.group = field.id
                if self.mode == "board" { self.reload(resetColumns:true) } else { self.changeMode("board") }
                self.board.flash("按「\(field.name)」分列。跨列拖动只改这一项。")
                return nil
            } catch { return error.localizedDescription }
        }
        box.show(self,from:button,title:"新建单选列并分组",hint:"选项请用逗号或顿号分隔。",accept:"创建")
    }
    func savePreset(_ shared:Bool,_ button:NSView) {
        let tip = shared ? "含搜索与筛选，项目接收人也能看见":"保留在这台电脑上，不写入项目"
        prompt(button,title:shared ? "随项目保存视图":"保存个人视图",value:"",hint:tip) { name in
            guard !name.isEmpty && name.count<=80 else { return "请填写 1 至 80 个字符的名称。" }
            var preset = self.board.cardView; preset.name = name
            if !shared && !self.board.loadPersonalViews() { return "个人视图无法读取，请稍后重试。" }
            let current = shared ? self.app.plan.cardWorkspace?.views ?? []:self.board.personalViews
            if current.contains(where:{ $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return "已有同名视图，请换个名称。" }
            if shared {
                guard self.changeSpace("保存共享视图",{ $0.views.append(preset) }) else { return "共享视图未保存。" }
            } else {
                guard self.board.storePersonalViews(current+[preset]) else { return "个人视图未保存，请稍后重试。" }
                self.board.flash(self.app.url == nil ? "已保留在本标签，项目保存后会记在本机。":"已保存为个人视图。")
            }
            self.board.cardView.name = name; self.needsLayout = true
            return nil
        }
    }
    @discardableResult func changeSpace(_ summary:String,_ edit:(inout CardWorkspace)->Void) -> Bool {
        var plan = app.plan, space = app.plan.cardWorkspace ?? CardWorkspace()
        edit(&space)
        do {
            try plan.setCardWorkspace(space)
            try app.apply(plan,summary:summary)
            board.flash(summary+"　⌘Z 撤销")
            return true
        } catch { board.flash(error.localizedDescription); return false }
    }
    func copyVisible() {
        let text = ["编号\t任务\t负责人\t状态\t优先级\t交期"]+actionIDs.compactMap { id -> String? in
            guard let task = task(id) else { return nil }
            return [String(id),task.title,task.owner,app.plan.statusText(task),task.priority ?? "",task.due?.description ?? ""]
                .map { $0.replacingOccurrences(of:"\t",with:" ").replacingOccurrences(of:"\n",with:" ") }.joined(separator:"\t")
        }
        let pb = board.cellPasteboard
        pb.clearContents(); pb.setString(text.joined(separator:"\n"),forType:.string)
        board.flash("已复制当前视图的 \(actionIDs.count) 项，含负责人。")
    }
}
