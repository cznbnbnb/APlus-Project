import Cocoa

extension KanbanView {
    func fieldName(_ key:String) -> String {
        let names = ["status":"状态","owner":"负责人","phase":app.plan.agile ? "迭代":"阶段",
                     "priority":"优先级","title":"任务名称","id":"编号","due":"交期","progress":"进度","blocked":"受阻原因","note":"备注"]
        return names[key] ?? app.plan.fields?.columns.first { $0.id == key }?.name ?? "已移除的字段"
    }
    var hasCardQuery:Bool { !query.text.isEmpty || !query.filters.isEmpty || !query.rules.isEmpty }
    var hasConditions:Bool { board.scheduleScope != nil || hasCardQuery }
    var groupKeys:[String] {
        ["status","owner","phase","priority"]+(app.plan.fields?.columns.filter { $0.kind == .single }.map(\.id) ?? [])
    }
    var filterKeys:[String] {
        ["title","owner","status","phase","priority","due","progress","blocked","note","id"]+(app.plan.fields?.columns.map(\.id) ?? [])
    }
    func layoutTools() {
        let w = bounds.width
        let narrow = w < 990
        var x:CGFloat = 16, y:CGFloat = 8
        var shown = Set<String>()
        func place(_ key:String,_ name:String,_ width:CGFloat,_ on:Bool = false) {
            let button = tools[key]!
            shown.insert(key)
            let frame = Rect(x:x,y:y,width:width,height:31)
            if button.frame != frame { button.frame = frame }
            if button.title != name { button.title = name }
            let style:ActionButton.Style = key=="add" ? .primary:on ? .selected:.quiet
            if button.style != style { button.style = style }
            x += width+4
        }
        func common(_ key:String,_ name:String,_ symbol:String,_ r:Rect,_ active:Bool) {
            x = r.minX
            let button = tools[key]!
            button.workspaceTool = true
            if button.symbol != symbol { button.symbol = symbol }
            place(key,name,r.width,active)
        }
        board.editingStrip { key,name,symbol,r in
            common(key,name,symbol,r,key=="filters" && hasConditions)
        }
        let end = w-16
        let slots = board.shelf.slots
        for key in tools.keys.filter({ $0.hasPrefix("pair/") && !slots.map(\.item.key).contains($0) }) {
            tools.removeValue(forKey:key)?.removeFromSuperview()
        }
        for slot in slots {
            let item = slot.item
            if item.pair != nil {
                if let button = tools[item.key] as? ViewShortcutButton {
                    button.item = item; button.toolTip = item.hint; button.setAccessibilityLabel(item.name)
                } else {
                    let button = ViewShortcutButton(board.shelf,item)
                    tools[item.key] = button; addSubview(button)
                }
            }
            common(item.key,slot.title,slot.symbol,slot.rect,item.key=="combine" ? board.shelf.moreSelected:item.key==board.activeShortcut)
        }
        y = 54; x = 16
        let width:CGFloat = max(68,min(250,w-(narrow ? (w<610 ? 262:432):712)))
        search.frame = Rect(x:x,y:y+2,width:width,height:26)
        x += width+8
        let group = String(fieldName(query.group).prefix(5))
        let named = board.cardView.name != "全部任务"
        let views = named ? String(board.cardView.name.prefix(6)):"视图"
        tools["views"]?.toolTip = named ? board.cardView.name+" · 切换或保存视图":"打开或保存视图"
        let items:[(String,String,Bool)] = [
            ("views",views,named),
            ("sort",query.sort.isEmpty ? "排序":"排序 \(query.sort.count)",!query.sort.isEmpty),
            ("group","按"+group,query.group != "status"),
            ("display","显示",!board.cardView.field.isEmpty || board.cardView.limit>0)]
        var area = end-34
        func right(_ key:String,_ text:String,_ size:CGFloat) {
            area -= size+3
            let start = x
            x = area
            place(key,text,size)
            x = start
        }
        if let pair {
            right("pairSettings",narrow ? "":String(pair.choice.title.prefix(9)),narrow ? 31:148)
            tools["pairSettings"]?.toolTip = pair.choice.description+" · 编辑组合"
        } else if mode == "calendar" || mode == "board" && pageSize < columns.count {
            right("next","",28)
            if mode=="calendar" { right("today","今天",44) }
            right("back","",28)
            tools["back"]?.isEnabled = mode=="calendar" || firstColumn>0
            tools["next"]?.isEnabled = mode=="calendar" || firstColumn+pageSize<columns.count
            tools["back"]?.toolTip = mode=="calendar" ? "上两周":"上一列"
            tools["next"]?.toolTip = mode=="calendar" ? "下两周":"下一列"
        } else if mode == "free" {
            for (key,text) in [("stack","叠放"),("note","便签"),("arrange","整理")] where area-x>119 {
                right(key,narrow ? "":text,narrow ? 31:71)
            }
        }
        let actions = items.filter { $0.0 != "group" || (pair?.contains(.board) ?? (mode=="board")) }
        for (i,action) in actions.enumerated() {
            let (key,caption,on) = action
            let full = CGFloat(40+14*caption.count)
            let remaining = actions.count-1-i+(hasConditions ? 1:0)
            if x+full+CGFloat(remaining)*35+4 <= area { place(key,caption,full,on) }
            else if x+35<area { place(key,"",31,on) }
        }
        if hasConditions && x+35<area { place("clear","",31) }
        x = end-31
        place("more","",31)
        for (key,b) in tools where b.isHidden == shown.contains(key) { b.isHidden = !b.isHidden }
    }
    func changeMode(_ next:String) {
        guard mode != next,finishQuick() else { return }
        rememberScroll()
        canvas?.stopGesture()
        board.cardView.mode = next
        if let canvasScroll { canvasScroll.removeFromSuperview(); self.canvasScroll = nil; canvas = nil }
        reload()
        window?.makeFirstResponder(board)
    }
    func reloadView(_ preset:CardPreset) {
        rememberScroll()
        board.clearScheduleScope()
        let old = mode
        board.cardView = preset
        search.stringValue = query.text
        if old != mode { canvasScroll?.removeFromSuperview(); canvasScroll = nil; canvas = nil }
        reload(resetColumns:true)
        board.flash("已切到「\(preset.name)」 · \(resultIDs.count) 项")
    }
    func performTool(_ key:String) {
        guard finishQuick() else { return }
        activePopover?.close()
        window?.makeFirstResponder(board)
        switch key {
        case "add": quickAdd(in:.todo,from:self,rect:tools["add"]!.frame)
        case "board","calendar","list","free": board.switchView(key)
        case "combine": board.choosePair()
        case "pairSettings": board.editPair(pair?.choice)
        case "undo","redo","table","chart": app.command(key)
        case "clear":
            board.clearScheduleScope()
            query.rules = []; query.filters = []; query.any = false
            search.stringValue = ""; searchChanged()
        case "back","next","today":
            if mode == "calendar" {
                let start = key=="today" ? Day.today.monday:week+(key=="next" ? 14:-14)
                guard (-25202...83992).contains(start.n) else { return }
                week = start; canvas?.refresh(); canvas?.scroll(.zero)
            } else {
                rememberScroll(); firstColumn += key=="next" ? 1:-1
                populate()
            }
        case "note": canvas?.editNote(nil)
        case "stack": popupMenu("stack",from:tools[key]!.isHidden ? "more":key)
        case "arrange": canvas?.arrange()
        default: popupMenu(key,from:tools[key]!.isHidden ? "more":key)
        }
    }
    var actionIDs:[Int] {
        if pair != nil { return resultIDs }
        if mode == "free" { return canvas?.visibleCardIDs ?? [] }
        if mode == "calendar" { return canvas?.calendarItems.map(\.id) ?? [] }
        return resultIDs
    }
    var selectedIDs:[Int] { board.selection.isEmpty ? []:actionIDs.filter(board.selection.contains) }
    func toggleSelection(_ id:Int) {
        if paneMode != nil { board.kanban?.pair?.activePane = superview as? WorkspaceMember }
        let lead = board.anchor
        canvas?.trackManualSelection(id)
        board.select(id,reveal:false,toggle:true)
        if let lead,board.selection.contains(lead) { board.anchor = lead }
        for list in lists { list.needsDisplay = true }
        canvas?.needsDisplay = true
        let count = selectedIDs.count
        let tip = canvas?.canStackSelection == true ? " · 点「叠放」合在一起":count > 1 ? " · 可在更多操作中批量调整":""
        board.flash(count == 0 ? "已取消选择":"已选 \(count) 项"+tip)
        window?.makeFirstResponder(board)
    }
    func addCard(in list:KanbanCards,from source:NSView,rect:Rect) {
        do {
            let fields = try app.plan.cardMove(nil,group:query.group,from:"",to:list.groupKey)
            quickAdd(in:KanbanLane(rawValue:fields["status"] ?? "") ?? .todo,from:source,rect:rect,prefill:fields)
        } catch { board.flash(error.localizedDescription) }
    }
    func drop(_ task:Task,from source:KanbanCards,at p:Point) {
        drag(nil,at:.zero)
        guard let i = lists.indices.first(where:{ columnFrame($0).contains(p) }) else { return }
        let list = lists[i]
        if source === list {
            let point = list.convert(p,from:self)
            guard point.y >= 0,let old = list.tasks.firstIndex(where:{ $0.id == task.id }) else { return }
            let insertion = list.insertionIndex(at:p)
            if insertion==old || insertion==old+1 { return }
            guard query.sort.isEmpty else { board.flash("正在自动排序。请先在「排序」中切换到手动顺序。"); return }
            // Keep a former card's place in manual order while it acts as a phase.
            let tasks = app.plan.tasks.map(\.id), known = Set(tasks), ordered = Set(query.order)
            let all = query.order.filter(known.contains)+tasks.filter { !ordered.contains($0) }
            var order = all.filter { $0 != task.id }
            let ahead = insertion < list.tasks.count
            let neighbor = list.tasks[ahead ? insertion:insertion-1].id
            guard let index = order.firstIndex(of:neighbor) else { return }
            order.insert(task.id,at:index+(ahead ? 0:1))
            guard order != all else { return }
            app.past.append(Planner.EditState(plan:app.plan,cardOrder:query.order))
            if app.past.count > 80 { app.past.removeFirst() }
            app.future.removeAll()
            query.order = order
            reload(); focus(task.id)
            board.flash("已调整卡片顺序 · 编号和排期不变 · ⌘Z 撤销")
        } else {
            do {
                let from = source.groupKey, to = list.groupKey, newName = columns[firstColumn+i].title
                let edits = try app.plan.cardMove(task,group:query.group,from:from,to:to)
                let lane = edits["status"].flatMap(KanbanLane.init(rawValue:)) ?? task.kanbanLane
                if commit(task,to:lane,fields:edits),resultIDs.contains(task.id) {
                    if query.group == "owner" && to.isEmpty {
                        board.flash("已移除 \(from)，其余负责人保留。")
                    } else if board.cardView.limit>0 && inProgress>board.cardView.limit && lane == .doing {
                        board.flash("已移入进行中。全项目 \(inProgress) 项，超过上限 \(board.cardView.limit) 项。")
                    } else if !newName.isEmpty { board.flash("已修改\(fieldName(query.group)) · \(newName)　⌘Z 撤销") }
                }
            } catch { board.flash(error.localizedDescription) }
        }
    }
}
