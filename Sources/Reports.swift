import Foundation

extension Schedule {
    func weekText(owner:String,on day:Day,calendar:WorkCalendar) throws -> String {
        let a = day.monday, b = a+6
        let review = try readiness(on:day,calendar:calendar)
        var lines = ["\(owner) · \(a.short) 至 \(b.short)"]
        for t in outline.tasks where !isPhase(t.id) && t.owner.parts.contains(owner) && t.progress<100 {
            let range = dates[t.id]!
            let finish = forecast[t.id] ?? range.end
            guard range.start<=b else { continue }
            let status = finish<a ? "逾期":t.status
            let details = (review.blocked[t.id] ?? review.verify[t.id] ?? []).filter { !$0.hasPrefix("排定 ") && $0 != "非工作日" }
            lines.append("□ \(t.title)  ·  \(finish.short)  ·  \(status) \(t.progress)%" + (details.isEmpty ? "":"  ·  "+details.joined(separator:"，")))
        }
        if lines.count == 1 { lines.append("本周没有未完待办") }
        return lines.joined(separator:"\n")
    }
}

#if os(macOS)
import Cocoa

extension Planner {
    func deadlineDialog() {
        guard !plan.tasks.isEmpty else { board.flash("请先增加任务"); return }
        let form = Form("从目标交付日倒排",509,width:824,accept:"定位任务",dismiss:"关闭")
        defer { form.dispose() }
        let gates = plan.tasks.filter(schedule.isScheduledMilestone)
        let pick = form.pick(["项目交付"]+gates.map { board.taskLabel($0.id) },20,18,300)
        let date = form.date(schedule.end,335,18)
        let info = form.caption("",23,55,776)
        let grid = DataGrid(form,Rect(x:20,y:90,width:784,height:342),label:"倒排结果")
        var rows = [DeadlineRow]()
        func refresh() {
            do {
                let target = Day(local:date.dateValue)
                let id = pick.indexOfSelectedItem == 0 ? nil:gates[pick.indexOfSelectedItem-1].id
                rows = try schedule.latest(target,milestone:id,calendar:plan.calendar)
                let short = max(0,-(rows.map(\.margin).min() ?? 0))
                let date = try plan.calendar.shift(target,by:0,backward:true)
                info.stringValue = "交付工作日 \(date)   ·   " + (short>0 ? "当前条件下还差 \(short) 个工作日，见负余量":"现有排期可满足目标") + "   ·   只读试算"
                info.textColor = short>0 ? Ink.warn:Ink.sub
                grid.display([("任务",202),("计划开始",98),("最晚开工",99),("最晚完成",100),("余量",67),("限制条件",191)],rows.map { r in
                    let t = r.task, causes = schedule.driving[t.id] ?? []
                    let reason = causes.isEmpty ? (t.start.map { "最早 \($0)" } ?? "项目起点"):causes.map { board.taskLabel($0) }.joined(separator:"，")
                    return [board.taskLabel(t.id),schedule.dates[t.id]!.start.description,r.latest.start.description,r.latest.end.description,"\(r.margin) 天",reason]
                })
            } catch {
                rows = []; grid.display([],[])
                info.stringValue = error.localizedDescription; info.textColor = Ink.risk
            }
            form.ok.isEnabled = false
        }
        form.onChange(pick) {
            let i = pick.indexOfSelectedItem
            date.dateValue = (i == 0 ? self.schedule.end:self.schedule.dates[gates[i-1].id]!.end).localDate
            refresh()
        }
        form.onChange(date,refresh)
        grid.onSelect = { _ in form.ok.isEnabled = true }
        grid.onOpen = { _ in NSApp.stopModal(withCode:.OK) }
        form.caption("余量以项目工作日计算，负数表示需要提前。",22,466,445,hint:true)
        refresh()
        if form.run(),rows.indices.contains(grid.table.selectedRow) { board.jumpToTask(rows[grid.table.selectedRow].task.id) }
    }

    func compressionDialog() {
        let candidates = schedule.compressionCandidates()
        guard !candidates.isEmpty else {
            _ = alert("单项缩短一天无法让项目提前交付","可能存在多条并列路径、已完成任务或固定开始日。可在「试排」中同时调整多项。")
            return
        }
        let f = Form("缩短一天就能提前交付",430,width:678,accept:"在表中查看",dismiss:"关闭")
        defer { f.dispose() }
        let earlier = schedule.workdays.last(where:{ $0<schedule.end }) ?? schedule.end
        f.caption("任意一项缩短一个工作日，交付 \(schedule.end) → \(earlier)。各项效果不可叠加。",22,18,632)
        let grid = DataGrid(f,Rect(x:20,y:55,width:638,height:307),label:"赶工候选")
        grid.display([("可单独调整的任务",235),("责任人",100),("原工期",80),("试算工期",80),("交付日",122)],candidates.map { t in
            [board.taskLabel(t.id),t.owner,"\(t.duration) 天","\(t.duration-1) 天",earlier.description]
        })
        grid.onOpen = { _ in NSApp.stopModal(withCode:.OK) }
        if f.run() {
            if candidates.indices.contains(grid.table.selectedRow) { board.jumpToTask(candidates[grid.table.selectedRow].id) }
            else { board.showLens(.tasks("赶工候选",Set(candidates.map(\.id)))) }
        }
    }

    func workDialog(_ unlock:Bool) {
        let f = Form("开工检查与后续解锁",498,width:775,accept:"在表中查看",dismiss:"关闭")
        defer { f.dispose() }
        let pick = f.pick(["今天可开工","待核实","仍在等待","完成后可开工的任务数"],20,18,219)
        if unlock { pick.selectItem(at:3) }
        let date = f.date(.today,256,18)
        let info = f.caption("",23,54,728,hint:true)
        let grid = DataGrid(f,Rect(x:20,y:85,width:735,height:296),label:"开工条件")
        let detail = f.caption("",22,393,731)
        f.caption("按统计日核实前置，FS 最早在下一工作日接续。",22,456,455,hint:true)
        var ids = [Int](), report = WorkReview()
        func refresh() {
            let mode = pick.indexOfSelectedItem, day = Day(local:date.dateValue)
            do {
                report = try schedule.readiness(on:day,calendar:plan.calendar)
                switch mode {
                case 0: ids = report.ready
                case 1: ids = plan.tasks.compactMap { report.verify[$0.id] == nil ? nil:$0.id }
                case 2: ids = plan.tasks.compactMap { report.blocked[$0.id] == nil ? nil:$0.id }
                default:
                    ids = report.unlocks.keys.sorted { a,b in
                        let x = report.unlocks[a]!.count,y = report.unlocks[b]!.count
                        return x == y ? schedule.outline.row(a)<schedule.outline.row(b):x>y
                    }
                }
                info.stringValue = "\(day)   ·   \(plan.calendar.works(day) ? "工作日":"休息日")    可开工 \(report.ready.count) 项    待核实 \(report.verify.count) 项    等待 \(report.blocked.count) 项"
                grid.display([("任务",232),("责任人",90),("计划开工",102),(mode == 3 ? "可解锁（点选看名单）":"条件",283)],ids.map { id in
                    let t = plan.tasks[schedule.outline.index[id]!]
                    let reason = mode == 3 ? "\(report.unlocks[id]!.count) 项":(report.verify[id] ?? report.blocked[id] ?? ["具备开工条件"]).joined(separator:"，")
                    return [board.taskLabel(id),t.owner,schedule.pendingLabel(id) ?? schedule.dates[id]!.start.description,reason]
                })
                detail.stringValue = ids.isEmpty ? "此分类暂无任务":(mode == 3 ? "选择一行查看后续任务":"双击任务定位到原计划")
                f.ok.isEnabled = !ids.isEmpty
            } catch { info.stringValue = error.localizedDescription; f.ok.isEnabled = false }
        }
        grid.onSelect = { [weak self] i in
            guard ids.indices.contains(i),let self else { return }
            let id = ids[i]
            if pick.indexOfSelectedItem == 3 {
                detail.stringValue = "可开工    "+(report.unlocks[id] ?? []).map { self.board.taskLabel($0) }.joined(separator:"、")
            } else { detail.stringValue = (report.verify[id] ?? report.blocked[id] ?? ["具备开工条件"]).joined(separator:"，") }
            detail.toolTip = detail.stringValue
        }
        grid.onOpen = { _ in NSApp.stopModal(withCode:.OK) }
        f.onChange(pick,refresh); f.onChange(date,refresh); refresh()
        if f.run() {
            if ids.indices.contains(grid.table.selectedRow) {
                let id = ids[grid.table.selectedRow]
                if pick.indexOfSelectedItem == 3, let unlocked = report.unlocks[id] {
                    board.showLens(.tasks(board.taskLabel(id)+" 完成后",Set(unlocked)))
                } else { board.jumpToTask(id) }
            } else { board.showLens(.tasks(pick.titleOfSelectedItem ?? "可开工",Set(ids))) }
        }
        grid.onSelect = nil
    }
    func overlapDialog(_ owner:String? = nil) {
        let entries = schedule.conflicts(owner:owner)
        if entries.isEmpty { board.flash("没有同一责任人的工作日重叠"); return }
        let f = Form("工作日重叠",428,width:754,accept:"查看相关任务",dismiss:"关闭")
        defer { f.dispose() }
        f.caption("橙线只标记重叠的工作日。可并行的工作无需改期。",22,16,706)
        let grid = DataGrid(f,Rect(x:20,y:50,width:714,height:312),label:"同一责任人的重叠日期")
        grid.display([("责任人",96),("开始",102),("结束",102),("工作日",68),("同时排定的任务",319)],entries.map { c in
            [c.owner,c.span.start.description,c.span.end.description,"\(c.count) 天",c.ids.map { board.taskLabel($0) }.joined(separator:"、")]
        })
        grid.onOpen = { _ in NSApp.stopModal(withCode:.OK) }
        if f.run() {
            let chosen = entries.indices.contains(grid.table.selectedRow) ? [entries[grid.table.selectedRow]]:entries
            board.showLens(.tasks("工作日重叠",Set(chosen.flatMap(\.ids))))
        }
    }
    func ownerMenu(_ task:Task,at point:Point) {
        let menu = NSMenu()
        let people = task.owner.parts
        for name in people {
            let commands:NSMenu
            if people.count>1 {
                commands = NSMenu()
                let group = NSMenuItem(title:name,action:nil,keyEquivalent:"")
                group.submenu = commands; menu.addItem(group)
            } else { commands = menu }
            commands.addItem(Choice("复制 \(name) 本周待办") { [weak self] in
                guard let self else { return }
                do {
                    let text = try self.schedule.weekText(owner:name,on:.today,calendar:self.plan.calendar)
                    let pb = NSPasteboard.general
                    pb.clearContents(); pb.setString(text,forType:.string)
                    self.board.flash("已复制 \(name) 本周待办")
                } catch { self.problem(error) }
            })
            commands.addItem(Choice("查看 \(name) 的重叠日期") { [weak self] in self?.overlapDialog(name) })
        }
        if !people.isEmpty { menu.addItem(.separator()) }
        menu.addItem(Choice("编辑责任人") { [weak self] in self?.board.beginEdit() })
        menu.popUp(positioning:nil,at:point,in:board)
    }
    func executionDialog() {
        let f = Form("计划、预计与实际",465,width:833,accept:"定位任务",dismiss:"关闭")
        defer { f.dispose() }
        let delivery = schedule.allPending ? "交付日期待排":"计划交付 \(schedule.end)    ·    预计交付 \(schedule.forecastEnd)"
        f.caption(delivery+"    ·    偏差按自然日计，统计日计入剩余工期。",23,17,786)
        let grid = DataGrid(f,Rect(x:20,y:52,width:793,height:340),label:"完工偏差与后续影响")
        let rows = plan.tasks.filter { !schedule.isPhase($0.id) && (schedule.forecast[$0.id] != nil || $0.actual != nil || $0.remaining != nil) }
        grid.display([("任务",200),("统计日",97),("还需",57),("计划",96),("预计",96),("实际完工",99),("偏差",63),("来源",65)],rows.map { t in
            let current = schedule.forecast[t.id], original = schedule.dates[t.id]!.end
            let delta = current.map { $0-original }
            let slip = delta.map { ($0>0 ? "+":"")+String($0)+" 天" } ?? "—"
            let source = t.actual != nil ? "实际":(t.remaining != nil ? "估算":"联动")
            return [board.taskLabel(t.id),t.asOf?.description ?? "—",t.remaining.map { "\($0) 天" } ?? "—",
                    schedule.pendingLabel(t.id) ?? original.description,t.actual == nil ? current?.description ?? "—":"—",
                    t.actual?.description ?? "—",slip,source]
        })
        f.caption("可在任务详情中填入剩余工期、统计日或实际完工日。",22,425,500,hint:true)
        f.ok.isEnabled = false
        grid.onSelect = { _ in f.ok.isEnabled = true }
        grid.onOpen = { _ in NSApp.stopModal(withCode:.OK) }
        if f.run(),rows.indices.contains(grid.table.selectedRow) { board.jumpToTask(rows[grid.table.selectedRow].id) }
    }
}
#endif
