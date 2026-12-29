import Cocoa

extension NSPasteboard.PasteboardType {
    static let taskCells = NSPasteboard.PasteboardType("local.aplus.project.task-cells")
    static let taskGroup = NSPasteboard.PasteboardType("local.aplus.project.task-group")
}

extension Board:NSDraggingSource {
    func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .copy:[]
    }
    func dragGroup(_ group:Group?,event:NSEvent) {
        let ids = group.map { Set(plan.tasks[$0.range].map(\.id)) } ?? selection
        guard !ids.isEmpty else { return }
        do {
            let package = try TaskPackage(schedule.outline,ids:ids,name:group?.name ?? chosen?.title ?? plan.name,template:false,fields:plan.fields)
            let item = NSPasteboardItem()
            item.setData(try encoder.encode(package),forType:.taskGroup)
            let source = NSDraggingItem(pasteboardWriter:item), p = at(event)
            let size = NSSize(width:184,height:33)
            let image = renderedImage(size) {
                let rect = Rect(origin:.zero,size:size)
                box(rect,Ink.primary,11)
                icon("plus.circle.fill",16,16,14,.white)
                label("\(package.name)  ·  \(package.tasks.count) 项",Rect(x:30,y:0,width:146,height:33),12,.white,.medium)
            }
            source.setDraggingFrame(Rect(x:p.x-17,y:p.y-17,width:size.width,height:size.height),contents:image)
            stopReorder(restoreScroll:true); spliceRoute = nil
            beginDraggingSession(with:[source],event:event,source:self)
        } catch { app.problem(error) }
    }
    func copyGroup(exact:Bool = false) {
        do {
            let ids = kanban.map { Set($0.selectedIDs) } ?? selection
            let package = try TaskPackage(schedule.outline,ids:ids,name:chosen?.title ?? plan.name,template:false,exact:exact,fields:plan.fields)
            let data = try encoder.encode(package), pb = cellPasteboard
            pb.clearContents(); pb.setData(data,forType:.taskGroup)
            pb.setString(package.tasks.map(\.title).joined(separator:"\n"),forType:.string)
            flash("已复制 \(package.tasks.count) 项，切到目标项目按 ⌘V")
        } catch { app.problem(error) }
    }
    func duplicateBelow() {
        guard let t = chosen,let i = numbers.index[t.id] else { return }
        do {
            var package = try TaskPackage(numbers,ids:selection,name:t.title,template:false,exact:true,fields:plan.fields)
            for j in package.tasks.indices {
                package.tasks[j].progress = 0; package.tasks[j].actual = nil
                package.tasks[j].asOf = nil; package.tasks[j].remaining = nil
                package.tasks[j].blocked = nil; package.tasks[j].state = nil; package.tasks[j].businessState = nil
            }
            if !package.outside.isEmpty, app.alert("副本将解除组外前置关系",package.outside.joined(separator:"\n"),buttons:["取消","继续复制"]) != 1 { return }
            var next = plan
            let last = selection.compactMap { numbers.index[$0] }.max() ?? i
            let ids = try package.insert(into:&next,at:numbers.beside(last,after:true))
            try app.apply(next,summary:"在下方复制任务")
            revealTask(ids[0]); select(ids[0]); beginEdit()
        } catch { app.problem(error) }
    }
    func receiveGroup(_ data:Data,at row:Int? = nil,template:Bool = false) {
        guard finishEdit() else { return }
        do {
            let package = try JSONDecoder().decode(TaskPackage.self,from:data)
            try require(!package.tasks.isEmpty,"任务组为空。")
            let slot:TaskSlot
            if let row,rows.indices.contains(row) {
                switch rows[row] {
                case .task(let i):
                    var anchor = i
                    while let id = plan.tasks[anchor].parentId { anchor = schedule.outline.index[id]! }
                    slot = schedule.outline.beside(anchor)
                case .group(let g):
                    slot = TaskSlot(index:g.range.lowerBound,parentId:nil,phase:g.name)
                }
            } else if row == nil,let id = selected,let i = schedule.outline.index[id] {
                slot = schedule.outline.beside(i,after:true)
            } else { slot = TaskSlot(index:plan.tasks.count,parentId:nil,phase:plan.tasks.last?.phase ?? "") }
            var copy = plan
            let ids = try package.insert(into:&copy,at:slot,preservePhases:!template)
            _ = try Schedule(copy)
            if !package.outside.isEmpty {
                let f = Form("原项目的外部依赖",398,width:651,accept:"只复制内部依赖")
                defer { f.dispose() }
                f.caption("以下 \(package.outside.count) 个关系指向组外，复制后请在目标计划重新连接。",22,18,610)
                let grid = DataGrid(f,Rect(x:20,y:51,width:611,height:283),label:"外部依赖")
                grid.display([("原任务 ← 原前置（固定 ID）",588)],package.outside.map { [$0] })
                guard f.run() else { return }
            }
            try app.apply(copy,source:template ? "本地模板":"复制任务组",summary:"插入 \(package.name) · \(ids.count) 项")
            if let kanban {
                let visible = Set(kanban.actionIDs)
                let inserted = ids.filter(visible.contains)
                if let first = inserted.first {
                    kanban.focus(first)
                    selection = Set(inserted)
                } else { select(nil,reveal:false) }
                let hidden = ids.count-inserted.count
                flash("已插入 \(ids.count) 项并重建内部依赖"+(hidden>0 ? " · \(hidden) 项不在当前范围内":"")+" · ⌘Z 撤销")
                return
            }
            if !browsing { clearFilter() }
            revealTask(ids[0]); select(ids[0]); select(ids.last,.title,extend:true)
            flash("已插入 \(ids.count) 项并重建内部依赖，⌘Z 撤销")
        } catch { app.problem(error) }
    }
}

extension Planner {
    var templates:[String:Data] { preferences.dictionary(forKey:"taskTemplates") as? [String:Data] ?? [:] }
    var layouts:[String:Data] { preferences.dictionary(forKey:"namedLayouts") as? [String:Data] ?? [:] }
    func savePreset(layout:Bool) {
        if !layout && board.selection.isEmpty { board.flash("请先选中任务组"); return }
        let f = Form(layout ? "保存本机列布局":"另存为本机模板",178,accept:"保存")
        defer { f.dispose() }
        let title = f.input("名称",layout ? board.localLayout ?? "":board.chosen?.title ?? "",23,16,483,placeholder:layout ? "排期、周会、交付":"例如 试产复检")
        f.caption(layout ? "本机所有项目均可切换，切换不会改写项目文件。":"保留层级、工期与内部关系。清空人名、进度、实际和绝对日期。",22,78,490,hint:true)
        while f.run() {
            do {
                let name = title.stringValue.clean
                try require(!name.isEmpty && name.count<=80,"名称长度为 1 至 80 个字符。")
                var records = layout ? layouts:templates
                if records[name] != nil && alert("替换本机的「\(name)」？",buttons:["保留原项","替换"]) != 1 { continue }
                if layout { records[name] = try encoder.encode(board.prefs) }
                else { records[name] = try encoder.encode(TaskPackage(schedule.outline,ids:board.selection,name:name,template:true,fields:plan.fields)) }
                preferences.set(records,forKey:layout ? "namedLayouts":"taskTemplates")
                if layout { board.localLayout = name }
                board.flash("已在本机保存「\(name)」")
                return
            } catch { problem(error) }
        }
    }
    func chooseLayout(_ name:String?) {
        do {
            let next:PlanLayout
            if let name,let data = layouts[name] { next = try JSONDecoder().decode(PlanLayout.self,from:data) }
            else { next = plan.layout ?? PlanLayout() }
            try next.validate()
            board.localLayout = name; board.prefs = next
            if !board.columns.contains(board.column) { board.column = .title }
            board.scrollX = 0; board.zoom = nil; board.zeroDay = nil; board.fitOrigin = nil; board.alignmentOrigin = nil
            board.needsLayout = true; board.clamp()
            board.flash(name.map { "本机布局 · "+$0 } ?? "已恢复项目自带布局")
        } catch { problem(error) }
    }
    func presetMenu(layout:Bool) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(menuItem(layout ? "saveLayout":"saveTemplate",title:layout ? "保存当前列布局":"将选区存成模板"))
        if layout { menu.addItem(menuItem("fileLayout",title:"使用项目自带布局",checked:board.localLayout == nil)) }
        let records = layout ? layouts:templates
        if !records.isEmpty { menu.addItem(.separator()) }
        let remove = NSMenu()
        for name in records.keys.sorted() {
            menu.addItem(Choice(name,check:layout && name == board.localLayout) { [weak self] in
                guard let self else { return }
                if layout { self.chooseLayout(name) }
                else if let data = self.templates[name] { self.board.receiveGroup(data,template:true) }
            })
            remove.addItem(Choice(name) { [weak self] in
                guard let self,self.alert("移除本机的「\(name)」？","已应用的项目不受影响。",buttons:["取消","移除"]) == 1 else { return }
                var remaining = layout ? self.layouts:self.templates
                remaining[name] = nil
                self.preferences.set(remaining,forKey:layout ? "namedLayouts":"taskTemplates")
                if layout,self.board.localLayout == name { self.chooseLayout(nil) }
            })
        }
        if !records.isEmpty {
            menu.addItem(.separator())
            let item = NSMenuItem(title:layout ? "移除布局":"移除模板",action:nil,keyEquivalent:"")
            item.submenu = remove; menu.addItem(item)
        }
        return menu
    }
}
