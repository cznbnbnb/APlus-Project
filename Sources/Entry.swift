import Cocoa

struct EntryHint {
    var text:String
    var fields:Fields
    var cursor:Int?
}

extension Board {
    func updateEntry(_ text:String,id:Int) {
        hints = []; hintIndex = 0; hintFrames = []
        guard let i = schedule.outline.index[id] else { return }
        let task = plan.tasks[i], span = schedule.dates[id]!
        let c = editingColumn, value = inputValue(text,id:id,column:c)
        var fields = [c.key:value]
        if [.start,.end].contains(c),let day = try? Day(value) {
            if !task.calendar(plan.calendar).works(day) {
                clearPreview()
                previewText = String(describing:day)+"  ·  "+plan.calendar.reason(day)+"，确认后可选补班或顺延"
                return
            }
            fields = dateFields(task,c,day)
        }
        if [.duration,.start,.end,.pred,.remaining,.actual].contains(c) { updatePreview(id,fields:fields) }
        switch c {
        case .title:
            if !schedule.isPhase(id),let quick = QuickEntry(text) {
                hints.append(EntryHint(text:quick.hint+"    ·    ↩ 原文",fields:quick.fields))
            }
        case .phase:
            let names = Set(plan.tasks.map(\.phase).filter { !$0.isEmpty })
            for name in names.sorted().filter({ text.clean.isEmpty || $0.localizedCaseInsensitiveContains(text.clean) }).prefix(5) {
                hints.append(EntryHint(text:name,fields:["phase":name]))
            }
            if !text.clean.isEmpty && !names.contains(text.clean) {
                hints.append(EntryHint(text:"＋ 新建阶段  "+text.clean,fields:["phase":text.clean]))
            }
            previewText = "↑ ↓ 选择已有阶段    ·    Tab 采用    ·    ↩ 按输入内容填写"
        case .owner,.pred:
            let separators = CharacterSet(charactersIn:",，;；、")
            let view = editor?.currentEditor() as? NSTextView
            let offset = c == .pred && view?.string == text ? view?.selectedRange().location ?? text.utf16.count:text.utf16.count
            let caret = String.Index(utf16Offset:min(offset,text.utf16.count),in:text)
            let start = text[..<caret].rangeOfCharacter(from:separators,options:.backwards)?.upperBound ?? text.startIndex
            let end = text[caret...].rangeOfCharacter(from:separators)?.lowerBound ?? text.endIndex
            let suffix = String(text[end...])
            let fragment = String(text[start..<end]).clean
            if fragment.isEmpty { break }
            let prefix = String(text[..<start])
            if c == .owner {
                for name in numbers.ownerSuggestions(fragment,excluding:Set(prefix.parts)).prefix(6) {
                    hints.append(EntryHint(text:name,fields:["owner":prefix+name]))
                }
                break
            }
            if fragment.first == "#" || (try? Link.parse(fragment)) != nil { break }
            var used = Set((prefix+suffix).parts.compactMap { try? numbers.resolve($0).first?.id })
            used.insert(id)
            for match in numbers.predecessorSuggestions(fragment,excluding:used) {
                let t = numbers.tasks[numbers.index[match]!], when = schedule.dates[match]!
                let name = "\(numbers.row(match)) · #\(match) · \(t.title)   \(t.phase)   \(when.start.short) – \(when.end.short)"
                let value = prefix+"#\(match)FS"
                hints.append(EntryHint(text:name,fields:["pred":value+suffix],cursor:value.utf16.count))
            }
            if !hints.isEmpty { previewText = "↑ ↓ 选择    ·    回车提交    ·    Tab 选入，逗号继续添加" }
        case .start,.end,.actual:
            if value != text && (try? Day(value)) != nil {
                let date = c == .end ? span.end : (c == .actual ? task.actual ?? span.end:span.start)
                hints.append(EntryHint(text:"\(date)    →    \(value)",fields:fields))
            }
        default: break
        }
        needsDisplay = true
    }
    func drawEntryHints() {
        hintFrames = []
        guard let editor,!hints.isEmpty else { return }
        let frame = editor.frame
        let width = min(bounds.width-40,editingColumn == .pred ? 487:346)
        let below = body+bodyH-frame.maxY, above = frame.minY-body
        let down = below >= CGFloat(hints.count)*27+12 || below >= above
        let room = (down ? below:above)-12
        let count = min(8,hints.count,Int(room/23))
        guard count > 0 else { return }
        let line = min(27,floor(room/CGFloat(count)))
        let first = min(max(0,hintIndex-count/2),hints.count-count)
        let height = CGFloat(count)*line+8
        let x = min(bounds.width-18-width,frame.minX)
        let y = down ? frame.maxY+4:frame.minY-height-4
        let panel = Rect(x:x,y:y,width:width,height:height)
        box(panel.offsetBy(dx:0,dy:2).insetBy(dx:-2,dy:-2),NSColor.black.withAlphaComponent(0.1),9)
        box(panel,Ink.rule,8); box(panel.insetBy(dx:1,dy:1),editingColumn == .pred ? Ink.sand:Ink.paper,7)
        // Keep the hit-test indices aligned with the full list, including scrolled-off entries.
        hintFrames = Array(repeating:.zero,count:hints.count)
        let narrow = count < hints.count
        let trailing:CGFloat = narrow ? 99:53
        for index in first..<(first+count) {
            let rect = Rect(x:x+4,y:y+4+CGFloat(index-first)*line,width:width-8,height:line)
            hintFrames[index] = rect
            if index == hintIndex {
                box(rect,Ink.focus,5)
                let tip = narrow ? "↑↓ \(index+1)/\(hints.count)   Tab ↹":"Tab ↹"
                label(tip,Rect(x:rect.maxX-trailing,y:rect.minY,width:trailing-7,height:line),11,Ink.blue,.medium,.right)
            }
            label(hints[index].text,Rect(x:rect.minX+7,y:rect.minY,width:rect.width-trailing-9,height:line),12,Ink.text)
        }
    }
    func acceptHint(_ index:Int) {
        guard hints.indices.contains(index),let id = editingID else { return }
        let hint = hints[index]
        if editingColumn == .pred,let v = hint.fields["pred"],let editor {
            if let view = editor.currentEditor() as? NSTextView {
                view.insertText(v,replacementRange:NSRange(location:0,length:view.string.utf16.count))
                let caret = NSRange(location:hint.cursor ?? v.utf16.count,length:0)
                view.setSelectedRange(caret); view.scrollRangeToVisible(caret)
            } else { editor.stringValue = v }
            updateEntry(v,id:id)
            app.rememberSession()
        } else if finishEdit(accepting:hint.fields),selected == id {
            step(row:0,col:1)
        }
    }
    func pasteOutline(_ text:String) {
        let view = workspace, root = draftBase ?? plan
        let provisional = plan, calculated = schedule, origin = draftOrigin
        let slot:TaskSlot
        if let draftBase,let i = schedule.outline.index[draftBase.nextId] {
            slot = TaskSlot(index:i,parentId:plan.tasks[i].parentId,phase:plan.tasks[i].phase)
        } else if let id = selected,let i = schedule.outline.index[id] {
            slot = schedule.outline.beside(i,after:true)
        } else { slot = TaskSlot(index:root.tasks.count,parentId:nil,phase:root.tasks.last?.phase ?? "") }
        do {
            var copy = root
            let ids = try copy.insertOutline(text,at:slot)
            let result = try Schedule(copy)
            let form = Form("从缩进清单插入任务",435,width:596,accept:"插入 \(ids.count) 项")
            defer { form.dispose() }
            form.caption("插入到第 \(slot.index+1) 行   ·   \(slot.phase.isEmpty ? "未分阶段":slot.phase)    ·    一次撤销整组",22,16,552)
            let grid = DataGrid(form,Rect(x:20,y:50,width:556,height:323),label:"任务层级预览")
            grid.display([("序号",59),("任务与层级",465)],ids.map { id in
                let i = result.outline.index[id]!, depth = result.outline.depth[i]
                return [String(i+1),String(repeating:"　",count:min(18,depth))+(depth>0 ? "↳ ":"")+copy.tasks[i].title]
            })
            let pending = draftBase != nil
            if pending { finishEdit(cancel:true) }
            guard form.run() else {
                if pending {
                    draftBase = root; draftSchedule = app.schedule; draftOrigin = origin
                    app.plan = provisional; app.schedule = calculated
                    restore(view); beginEdit("")
                }
                return
            }
            try app.apply(copy,source:"粘贴",summary:"粘贴缩进清单 · \(ids.count) 项")
            if !browsing { clearFilter() }
            revealTask(ids[0]); select(ids[0]); select(ids.last,.title,extend:true)
            flash("已插入 \(ids.count) 项，⌘Z 撤销整组")
        } catch { app.problem(error) }
    }
}

extension Planner {
    func durationDialog() {
        guard !board.selection.isEmpty else { board.flash("请先选择任务"); return }
        let f = Form("工期一起增减",195,width:484,accept:"应用")
        defer { f.dispose() }
        let input = f.input("工作日增减量","+1",23,18,185,placeholder:"例如 +2 或 -1")
        f.caption("保留各项原有的工期差别",226,43,235,hint:true)
        let info = f.caption("",23,86,439)
        var proposed:Plan?
        func preview() {
            do {
                let delta = try integer(input.stringValue,"增减天数")
                var copy = plan
                try copy.adjustDurations(board.selection,by:delta)
                let result = try Schedule(copy)
                info.stringValue = "共 \(board.selection.count) 项    ·    交付日 \(schedule.end) → \(result.end)"
                info.textColor = Ink.sub; f.ok.isEnabled = true; proposed = copy
            } catch {
                info.stringValue = error.localizedDescription; info.textColor = Ink.risk
                info.toolTip = info.stringValue; f.ok.isEnabled = false; proposed = nil
            }
        }
        f.textChanged = preview
        preview()
        if f.run(),let proposed {
            do { try apply(proposed) } catch { problem(error) }
        }
    }
    func chainSelection() {
        do {
            var copy = plan
            try copy.chain(board.selection)
            if copy == plan { board.flash("选区已按行序串联"); return }
            do {
                try apply(copy,summary:"按行序串联 \(board.selection.count) 项")
            } catch {
                let outline = try TaskOutline(copy.tasks)
                for i in copy.tasks.indices where copy.tasks[i].links != plan.tasks[i].links {
                    let t = copy.tasks[i]
                    let cycle = outline.cycle(adding:t.links,to:t.id)
                    if !cycle.isEmpty { board.describeCycle(cycle,adding:t.links,in:outline); return }
                }
                throw error
            }
            board.flash("已建立 FS 关系，原有前置保留")
        } catch { problem(error) }
    }
    func waitDialog(_ id:Int) {
        let f = Form("等待原因",391,width:682,accept:"关闭")
        defer { f.dispose() }
        f.cancel.isHidden = true
        f.caption(board.taskLabel(id)+"    ·    同一天的多重限制只计一次",22,17,638)
        let grid = DataGrid(f,Rect(x:20,y:53,width:642,height:272),label:"等待原因")
        grid.display([("从",103),("到",103),("排期条件",408)],schedule.waitDetails(for:id,calendar:plan.calendar))
        _ = f.run()
    }
}


extension Board {
    func changeDuration() {
        guard case let .stepper(id,amount,rect) = drag,rect.contains(dragPoint),let task = chosen else { return }
        let duration = (proposed?.duration ?? task.duration)+amount
        guard (0...10000).contains(duration) else { return }
        if task.remaining != nil && duration == 0 {
            repeatStep?.invalidate(); repeatStep = nil
            flash("请先清除剩余工期，再转为里程碑")
            return
        }
        updatePreview(id,fields:["duration":String(duration)])
        if duration == 0 { previewText = "转为里程碑    ·    "+previewText }
    }
}
