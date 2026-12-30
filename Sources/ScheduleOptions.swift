import Cocoa

extension Planner {
    func inspectDates() {
        let f = Form("排期来源",495,width:913,accept:"查看与调整",dismiss:"关闭")
        let table = DataGrid(f,Rect(x:19,y:87,width:875,height:343),label:"排期来源")
        defer { table.onOpen = nil; table.onSelect = nil; f.dispose() }
        let filter = f.pick(["全部任务","手填日期","前置计算","单次补班","连续计时","待排与待确认","原表日期","旧版受限日期"],18,14,183)
        f.caption("选择任务后可预览取消例外、采用旧日期或恢复自动排期。",216,20,650,hint:true)
        let info = f.caption("",23,55,852)
        var shown = [Int]()
        func refresh() {
            shown = []
            var rows = [[String]]()
            for (i,t) in plan.tasks.enumerated() where !schedule.outline.hasChildren(i) {
                let old = t.legacyStart ?? (plan.version<4 && (t.start ?? plan.start)<plan.start ? t.start:nil)
                let kind = [true,t.start != nil,!t.links.isEmpty,t.extraDays != nil,t.continuous==true,schedule.pending.contains(t.id),t.fixed != nil,old != nil]
                if !kind[filter.indexOfSelectedItem] { continue }
                let span = schedule.dates[t.id]!
                let method = schedule.pendingLabel(t.id) ?? (t.fixed != nil ? "原表":(t.start != nil ? "手填":(t.links.isEmpty ? "默认日":"前置")))
                let range = schedule.pending.contains(t.id) ? "—":"\(span.start.short) – \(span.end.short)"
                let exceptions = (t.extraDays ?? []).map(\.description).joined(separator:"、")
                rows.append(["\(i+1)",t.title,method,range,t.start?.description ?? "",schedule.outline.predecessors(t),
                             t.continuous==true ? "自然日":exceptions,t.due?.description ?? "",old?.description ?? ""])
                shown.append(t.id)
            }
            info.stringValue = "\(shown.count) 项    ·    默认日 \(plan.start)    ·    " + (schedule.allPending ? "日期待排":"实际起点 \(schedule.projectStart)    ·    交付 \(schedule.end)")
            table.display([("序号",50),("任务",177),("来源",82),("起止",110),("最早日",98),("前置任务",118),("任务日历",112),("承诺日",98),("原受限日",102)],rows)
            f.ok.isEnabled = !shown.isEmpty
            if !shown.isEmpty {
                let index = shown.firstIndex(of:board.selected ?? -1) ?? 0
                table.table.selectRowIndexes(IndexSet(integer:index),byExtendingSelection:false)
                table.table.scrollRowToVisible(index)
            }
        }
        table.onOpen = { _ in NSApp.stopModal(withCode:.OK) }
        f.onChange(filter,refresh)
        refresh()
        if f.run(),shown.indices.contains(table.table.selectedRow) {
            let id = shown[table.table.selectedRow]
            board.revealTask(id); board.select(id,.start)
            scheduleOptions()
        }
    }

    func scheduleOptions() {
        guard let t = board.chosen,board.selection.count==1 else { board.flash("请选择一项任务"); return }
        let f = Form("排期与承诺",486,width:622,accept:"应用修改")
        defer { f.dispose() }
        let title = f.caption(board.taskLabel(t.id),23,16,575)
        title.font = .systemFont(ofSize:14,weight:.semibold)
        let old = t.legacyStart ?? (plan.version<4 && (t.start ?? plan.start)<plan.start ? t.start:nil)
        var modes = ["保留现有排期","恢复自动排期","暂不排日期"]
        if let old { modes.append("采用旧输入 \(old)") }
        f.caption("日期来源",23,54,150)
        let mode = f.pick(modes,19,75,195)
        let due = f.input("承诺日（可选）",t.due?.description ?? "",225,54,158,placeholder:"YYYY-MM-DD")
        let continuous = f.check("连续自然日，周末照算",409,73,204,t.continuous==true)
        let blocked = f.input("受阻原因（清空即解除）",t.blocked ?? "",23,115,574,placeholder:"保留已填进度和计划日期")
        blocked.isEnabled = t.progress<100
        let extra = f.input("仅本任务补班",t.extraDays?.map(\.description).joined(separator:"、") ?? "",23,176,410,placeholder:"多个日期可用顿号分隔")
        let remove = f.pick(["取消某天补班"]+(t.extraDays ?? []).map(\.description),442,195,158)
        remove.isEnabled = t.extraDays != nil
        let waits = t.links.filter { $0.lag>0 }
        f.caption("正间隔",23,242,86)
        let interval = f.pick(waits.map { "\(schedule.outline.row($0.id))\($0.type)+\($0.lag)  ·  "+plan.tasks[schedule.outline.index[$0.id]!].title },19,263,298)
        var flex = Set(waits.filter { $0.bufferUntil != nil }.map { "\($0.id)\($0.type)" })
        let buffer = f.check("上游延误时可消耗这段缓冲",332,263,272,false)
        func chooseLink() {
            guard waits.indices.contains(interval.indexOfSelectedItem) else { interval.isEnabled = false; buffer.isEnabled = false; return }
            let link = waits[interval.indexOfSelectedItem]
            buffer.state = flex.contains("\(link.id)\(link.type)") ? .on:.off
        }
        chooseLink()
        let original = f.caption("",23,303,574,hint:true)
        if let src = t.source {
            original.stringValue = "原表   "+[src.number,src.duration,src.start,src.end,src.pred,src.status,src.progress,src.parent,src.actual,src.due].compactMap { $0 }.joined(separator:"   ·   ")
        } else { original.stringValue = "静置、固化等必要等待请保留固定间隔。只对勾选的连接消耗缓冲。" }
        original.toolTip = original.stringValue
        let info = f.caption("",23,348,574)
        let affected = f.caption("",23,376,574,hint:true)
        var pending:Fields?
        func refresh() {
            do {
                var changes = Fields()
                if mode.indexOfSelectedItem==1 { changes["start"] = "auto" }
                if mode.indexOfSelectedItem==2 { changes["start"] = "pending" }
                if mode.indexOfSelectedItem==3 { changes["start"] = old?.description }
                if due.stringValue.clean != (t.due?.description ?? "") { changes["due"] = due.stringValue.clean }
                if blocked.stringValue.clean != (t.blocked ?? "") { changes["blocked"] = blocked.stringValue.clean }
                if (continuous.state == .on) != (t.continuous==true) { changes["continuous"] = continuous.state == .on ? "on":"off" }
                if extra.stringValue.parts != (t.extraDays ?? []).map(\.description) { changes["extra-days"] = extra.stringValue.clean }
                if flex != Set(waits.filter { $0.bufferUntil != nil }.map { "\($0.id)\($0.type)" }) { changes["buffer"] = flex.sorted().joined(separator:",") }
                let result = try plan.applying([PlanEdit(op:"update",id:t.id,fields:changes)])
                let after = try Schedule(result.plan)
                try after.validatePhaseEdit(from:schedule)
                let delta = try Impact(plan,result.plan,after:after,before:schedule)
                let span = after.dates[t.id]!
                let estimate = after.forecast[t.id] ?? span.end
                let deadline = result.plan.tasks[after.outline.index[t.id]!].due
                let late = deadline.map { max(0,estimate-$0) } ?? 0
                let change = after.pendingLabel(t.id) ?? "\(span.start) 至 \(span.end)"+(late>0 ? "   ·   晚 \(late) 天":"")
                info.stringValue = change+"    ·    "+delta.delivery
                let links = delta.shifted.filter { !$0.direct }
                affected.stringValue = result.requests.isEmpty ? "联动 \(links.count) 项    "+links.prefix(4).map { $0.title+" "+$0.after.end.short }.joined(separator:"、"):"休息日，确认后再选择补班或顺延。"
                info.textColor = late>0 ? Ink.warn:Ink.blue
                pending = changes; f.ok.isEnabled = result.plan != plan
            } catch {
                pending = nil; f.ok.isEnabled = false
                info.stringValue = error.localizedDescription; info.textColor = Ink.risk
                affected.stringValue = ""
            }
            info.toolTip = info.stringValue; affected.toolTip = affected.stringValue
        }
        f.onChange(interval,chooseLink)
        f.onChange(buffer) {
            let link = waits[interval.indexOfSelectedItem], key = "\(link.id)\(link.type)"
            if buffer.state == .on { flex.insert(key) } else { flex.remove(key) }
            refresh()
        }
        f.onChange(remove) {
            let day = remove.titleOfSelectedItem
            extra.stringValue = extra.stringValue.parts.filter { $0 != day }.joined(separator:"、")
            remove.selectItem(at:0); refresh()
        }
        f.onChange(mode,refresh); f.onChange(continuous,refresh)
        f.textChanged = refresh; refresh()
        if f.run(),let pending { change("update",id:t.id,fields:pending) }
    }
}
