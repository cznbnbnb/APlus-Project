import Cocoa

extension Board {
    func updatePreview(_ id:Int,fields:Fields) {
        do {
            cycleEdges = [:]
            if let pred = fields["pred"] {
                let links = try numbers.resolve(pred)
                let cycle = numbers.cycle(adding:links,to:id)
                if !cycle.isEmpty { clearPreview(); describeCycle(cycle,adding:links,in:numbers); return }
            }
            var copy = plan
            try copy.change("update",id:id,fields:fields,references:numbers)
            let revised = try Schedule(copy)
            try revised.validatePhaseEdit(from:schedule)
            if case let .bar(_,_,part,_) = drag,let problem = barConstraint(part,id:id,result:revised) {
                clearPreview(); previewText = problem; return
            }
            let delta = try Impact(plan,copy,after:revised,before:schedule)
            projected = Dictionary(uniqueKeysWithValues:delta.shifted.map { ($0.id,$0.after) })
            proposed = copy.tasks[try copy.index(id)]
            projectedSchedule = revised
            projectedGroups = [:]
            for case .group(let group) in grouped(copy,revised,collapsed:collapsed,folded:folded,query:query,status:filter) {
                projectedGroups[group.key] = group
            }
            pairParent?.previewRows(from:self)
            let span = revised.dates[id]!
            let linked = fields["pred"] == nil ? "" : revised.outline.predecessors(proposed!)+"  "+revised.outline.names(proposed!.links)
            previewText = "第 \(numbers.row(id)) 行    "+(linked.isEmpty ? "" : "前置  \(linked)    ·    ")+"\(span.start) 至 \(span.end)    ·    联动 \(delta.followers) 项    ·    \(delta.delivery)    ·    Esc 取消"
            if fields["actual"] != nil || fields["remaining"] != nil,let date = revised.forecast[id] {
                let count = copy.tasks.filter { $0.id != id && !revised.isPhase($0.id) && (revised.forecast[$0.id] ?? revised.dates[$0.id]?.end) != (schedule.forecast[$0.id] ?? schedule.dates[$0.id]?.end) }.count
                previewText = "原计划 \(span.end)    ·    \(proposed?.actual == nil ? "预计":"实际")完工 \(date)    ·    影响后续 \(count) 项    ·    预计交付 \(revised.forecastEnd)"
            }
        } catch {
            clearPreview()
            previewText = "预演    "+error.localizedDescription
        }
        needsDisplay = true
    }
    func inputValue(_ text:String,id:Int,column:Column) -> String {
        guard [.start,.end,.actual].contains(column),let span = schedule.dates[id],!text.clean.isEmpty,text != "auto" else { return text }
        let ref = column == .start ? span.start : (column == .actual ? plan.tasks[schedule.outline.index[id]!].actual ?? span.end:span.end)
        let cal = plan.tasks[schedule.outline.index[id]!].calendar(plan.calendar)
        return (try? cal.resolveDate(text,from:ref))?.description ?? text
    }
    func proposedBar(_ id:Int,delta:Int,part:BarAction) -> Fields? {
        guard delta != 0,let span = schedule.dates[id] else { return nil }
        let task = plan.tasks[schedule.outline.index[id]!]
        switch part {
        case .move:
            return dateFields(task,.start,span.start+delta)
        case .start:
            let day = min(span.end,span.start+delta)
            guard day != span.start else { return nil }
            let cal = task.calendar(plan.calendar)
            var fields = dateFields(task,.start,day,mode:task.defaultDateMode)
            // FF and SF constraints depend on the new duration. On a rest day the
            // calendar choice must happen first, so use the two dates instead.
            if cal.works(day) { fields["duration"] = String(cal.count(from:day,to:span.end)) }
            else { fields["end"] = span.end.description }
            return fields
        case .end:
            let day = max(span.start,span.end+delta)
            return day == span.end ? nil:["end":day.description]
        }
    }
    func barConstraint(_ part:BarAction,id:Int,result:Schedule) -> String? {
        guard let before = schedule.dates[id],let after = result.dates[id] else { return nil }
        if part == .start && after.end != before.end || part == .end && after.start != before.start {
            return "排期约束会移动另一端，请先调整前置关系或拖动中间平移"
        }
        return nil
    }
    func clearPreview() {
        projected = [:]; previewText = ""; projectedGroups = [:]; cycleEdges = [:]
        proposed = nil; projectedSchedule = nil; needsDisplay = true
        pairParent?.previewRows(from:self)
    }
    override func cancelOperation(_ sender:Any?) {
        if shelf.press != nil || shelf.drawer != nil { shelf.close(); return }
        if let kanban { kanban.cancel(); return }
        if let panOrigin {
            chartScroll = panOrigin.scroll; scrollY = panOrigin.vertical; self.panOrigin = nil; NSCursor.arrow.set(); clamp()
        } else if drag != nil {
            if case .bar = drag { traceDay = nil; NSCursor.arrow.set() }
            if case .phase = drag { traceDay = nil; NSCursor.arrow.set() }
            stopReorder(restoreScroll:true); spliceRoute = nil; drawnSpan = nil; clearPreview()
        } else if pickedLine != nil { pickedLine = nil; needsDisplay = true }
        else if !cycleEdges.isEmpty { clearPreview() }
        else if relationPlan != nil { discardRelations() }
        else if showPredecessors { hidePredecessors() }
        else if let origin = priorChangeView { priorChangeView = nil; stopReplay(); endFeedback(); restore(origin) }
        else if let back = returnPosition {
            returnPosition = nil; restore(back)
        } else if lens != nil { closeLens() }
        else { clearFilter(); select(nil) }
    }
}

extension Planner {
    func impactDialog() {
        let rows = plan.tasks.indices.filter { !schedule.outline.hasChildren($0) }
        guard !rows.isEmpty else { board.flash("请先新增任务"); return }
        let height = min(535,(NSScreen.main?.visibleFrame.height ?? 760)-72)
        let f = Form("修改影响预演",height,width:920,accept:"应用修改")
        defer { f.dispose() }
        f.caption("试算任务",23,18,265)
        let task = f.pick(rows.map { "\($0+1)   \(plan.tasks[$0].title)" },20,38,258)
        let selected = board.selected.flatMap { schedule.outline.index[$0] } ?? 0
        task.selectItem(at:rows.firstIndex(where:{ $0 >= selected }) ?? 0)
        var index:Int { rows[task.indexOfSelectedItem] }
        let days = f.input("工期（天）","",294,18,99)
        let earliest = f.input("最早开始日","",410,18,159,placeholder:"自动排期")
        let pred = f.input("前置任务","",587,18,309,placeholder:"例如 2FS, 4SS+1")
        let info = f.caption("",23,85,864)
        info.font = .systemFont(ofSize:14,weight:.semibold)
        let details = f.caption("",23,113,866,hint:true)
        let grid = DataGrid(f,Rect(x:20,y:147,width:880,height:height-210),label:"受影响任务")
        f.caption("修改上方字段即可预演。只有点击「应用修改」才会写入计划。",22,height-40,560,hint:true)
        var pending:Plan?
        func preview() {
            let item = plan.tasks[index]
            do {
                var copy = plan
                try copy.change("update",id:item.id,fields:["duration":days.stringValue,"start":earliest.stringValue,"pred":pred.stringValue],references:schedule.outline)
                let after = try Schedule(copy)
                try after.validatePhaseEdit(from:schedule)
                let impact = try Impact(plan,copy,after:after,before:schedule)
                let shifts = impact.shifted.map { s in
                    [String(schedule.outline.row(s.id)),s.title,s.direct ? "直接修改" : "前置联动",s.before.start.description,
                     s.after.start.description,s.before.end.description,s.after.end.description,
                     (s.after.end>s.before.end ? "+" : "")+String(s.after.end-s.before.end)+" 天"]
                }
                let causes = after.driving[item.id] ?? []
                let reason = causes.isEmpty ? "受项目起点或开始日限制" : "由 "+causes.map { "第 \(schedule.outline.row($0)) 行" }.joined(separator:"、")+" 决定"
                info.stringValue = impact.delivery+"    ·    联动 \(impact.followers) 项"
                info.textColor = impact.days > 0 ? Ink.warn : Ink.text
                let linked = after.outline.names(copy.tasks[index].links)
                details.stringValue = "第 \(schedule.outline.row(item.id)) 行   \(reason)    ·    总时差 \(after.slack[item.id]!) 个工作日" + (linked.isEmpty ? "" : "    ·    前置  "+linked)
                details.toolTip = details.stringValue
                pending = copy
                grid.display([("序号",43),("任务名称",181),("变化来源",85),("原开始",101),("新开始",101),("原结束",101),("新结束",101),("结束偏差",83)],shifts)
                f.ok.isEnabled = copy != plan
            } catch {
                info.stringValue = error.localizedDescription
                info.textColor = Ink.risk; details.stringValue = ""
                grid.display([],[])
                pending = nil; f.ok.isEnabled = false
            }
        }
        func selectTask() {
            let item = plan.tasks[index]
            days.stringValue = String(item.duration)
            earliest.stringValue = item.start?.description ?? ""
            pred.stringValue = schedule.outline.predecessors(item)
            preview()
        }
        f.onChange(task,selectTask)
        f.textChanged = preview
        selectTask()
        if f.run(),let pending {
            do {
                try apply(pending)
                board.select(plan.tasks[index].id)
                if !dirty { board.flash(info.stringValue) }
            } catch { problem(error) }
        }
    }
}
