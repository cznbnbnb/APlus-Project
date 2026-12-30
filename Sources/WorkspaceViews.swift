import Cocoa

// Card views use NSButtons. The schedule draws directly into its canvas.
// Keep their label, icon and selection geometry independent of the current view.
extension ActionButton {
    static func drawWorkspaceTool(_ r:Rect,_ title:String,_ symbol:String,style:Style,enabled:Bool,over:Bool,caret:Bool = false) {
        let primary = style == .primary && enabled
        let active = style == .selected
        let color:NSColor = !enabled ? Ink.disabled:primary ? .white:active ? Ink.blue:Ink.text
        if primary { box(r,over ? NSColor(0x224EBF):Ink.primary,7) }
        else if active || over && enabled { box(r,active ? Ink.focus:Ink.stage,7) }
        if symbol.isEmpty {
            label(title,r,13,color,.medium,.center)
        } else if title.isEmpty {
            icon(symbol,primary ? r.minX+15:r.midX,r.midY,14,color)
        } else {
            let width = ceil((title as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:13,weight:.medium)]).width)
            let left = primary ? r.minX+9:round(r.midX-(width+22)/2)
            icon(symbol,left+7,r.midY,14,color)
            label(title,Rect(x:left+22,y:r.minY,width:width+2,height:r.height),13,color,.medium)
        }
        if caret { icon("chevron.down",r.maxX-12,r.midY,9,color) }
    }
}

extension Board {
    static let workModes:[(key:String,command:String,name:String,symbol:String)] = [
        ("list","cardList","清单","checklist"),("board","kanban","看板","rectangle.split.3x1"),
        ("table","table","表格","tablecells"),("free","cardFree","自由板","square.on.square"),
        ("chart","chart","瀑布","rectangle.split.2x1"),("calendar","cardCalendar","日历","calendar")
    ]
    static let waterfallHint = "瀑布 · 左侧任务表，右侧甘特图"
    static let pairHint = "组合视图 · 新建、切换或管理两块视图"
    var currentView:String {
        if kanban?.pair != nil { return "pair" }
        return kanban?.mode ?? (gantt ? (timelineOnly ? "timeline":"chart"):"table")
    }
    var otherView:String {
        if kanban?.pair != nil { return pairedOrigin }
        if backToPair != nil { return "pair" }
        return kanban == nil ? cardView.mode:(visitedSchedule && !gantt ? "table":timelineOnly ? "timeline":"chart")
    }

    func clearScheduleScope() {
        guard scheduleScope != nil else { return }
        scheduleScope = nil
        retained = nil; hideCompleted = false
        clearFilter()
    }

    // A view switch belongs to this tab. It never saves a layout, changes the
    // project kind or puts a document edit in the undo stack.
    func switchView(_ mode:String) {
        guard mode != currentView else { window?.makeFirstResponder(self); return }
        if mode == "pair" {
            if let backToPair { openPair(backToPair) }
            return
        }
        let toCards = mode != "table" && mode != "chart" && mode != "timeline"
        if toCards && app.trial != nil { flash("先采用或取消试排，再切换到卡片。"); return }
        guard kanban?.finishQuick() != false else { return }
        if let kanban,let pair = kanban.pair {
            backToPair = pair.choice
            kanban.detachPair()
        } else { backToPair = nil }
        if toCards,let kanban { kanban.changeMode(mode); return }
        let ids = selection, lead = selected, start = anchor
        if kanban == nil {
            gridOrigins[currentView] = (scrollX,scrollY,chartScroll,zoom)
        }
        if toCards {
            if case .cards = lens {
                let filtered = !query.isEmpty || !filter.isEmpty || hideCompleted
                if filtered { scheduleScope = Set(indices.keys) }
                closeLens()
                selection = ids; selected = lead; anchor = start
            } else {
                scheduleScope = !browsing || hideCompleted ? Set(indices.keys):nil
            }
            cardView.mode = mode
            showKanban(true)
            return
        }

        // A secondary table search can narrow a card filter all the way to
        // zero. Keep that range even after removing the original card search.
        let snapshot = kanban.flatMap { view -> Set<Int>? in
            if view.hasCardQuery { return Set(view.resultIDs) }
            if let scheduleScope,scheduleScope != Set(indices.keys) { return Set(view.resultIDs) }
            return nil
        }
        if kanban != nil {
            showKanban(false)
            if snapshot == nil && browsing { expandSelection(ids) }
        }
        let next:PlanLayout.View = mode == "table" ? .table:.gantt
        timelineOnly = mode == "timeline"
        if prefs.view != next || !visitedSchedule {
            zeroDay = nil; alignmentOrigin = nil; fitOrigin = nil
        }
        prefs.view = next
        if !columns.contains(column) { column = .title }
        axisFocused = false; pickedLine = nil
        if let snapshot { showLens(.cards(snapshot)) }
        selection = ids; selected = lead; anchor = start
        if let origin = gridOrigins[mode] {
            scrollX = origin.x; scrollY = origin.y; chartScroll = origin.pan; zoom = origin.zoom
        } else { scrollX = 0 }
        refreshDisclosure(hold:false)
        controls.removeAll()
        window?.makeFirstResponder(self)
        needsLayout = true; needsDisplay = true
    }

    func crossViewButton(at x:CGFloat) {
        let other = Self.workModes.first { $0.key == otherView }?.name ?? (otherView=="pair" ? "组合":"甘特图")
        let verb = (otherView == "pair" || kanban?.pair != nil || (kanban == nil ? visitedCards:visitedSchedule)) ? "回到":"去"
        let name = verb+other
        button("workspaceToggle",Rect(x:x,y:13,width:98,height:31),"arrow.left.arrow.right",name,name+" · 保留当前项目和筛选",
               active:true,disabled:app.trial != nil || review != nil || presentation != nil)
    }

    // Same target rectangles in the two native toolbar renderers, even when
    // narrow windows switch to icons or omit the mode icons beside the text.
    func viewStrip(_ place:(String,String,String,String,Rect)->Void) -> CGFloat {
        let w = bounds.width
        let labelOnly = w >= 1000 && w < 1490
        let symbols = w < 1000
        let gap:CGFloat = w < 590 ? 1:3
        let width:CGFloat = w<590 ? 26:symbols ? 30:labelOnly ? 50:76
        let choose:CGFloat = w<590 ? 26:symbols ? 30:labelOnly ? 48:69
        let left = w-(w<590 ? 8:16)-CGFloat(Self.workModes.count)*(width+gap)-choose
        var x = left
        for item in Self.workModes {
            let r = Rect(x:x,y:65,width:width,height:31)
            place(item.key,item.command,symbols ? "":item.name,labelOnly ? "":item.symbol,r)
            x += width+gap
        }
        place("combine","combine",symbols ? "":"组合",symbols ? "square.grid.2x2":"",Rect(x:x,y:65,width:choose,height:31))
        return left
    }

    @discardableResult
    func editingStrip(_ place:(String,String,String,Rect)->Void) -> CGFloat {
        let w = bounds.width, cards = kanban != nil
        var x:CGFloat = w<540 ? 6:w<890 ? 9:16
        let gap:CGFloat = w<540 ? 2:3
        func add(_ key:String,_ title:String,_ symbol:String,_ size:CGFloat) {
            place(key,title,symbol,Rect(x:x,y:65,width:size,height:31))
            x += size+gap
        }
        let compact = w<720
        let wide = w>=890
        let cardAction = cardDraft == nil ? (wide ? "新增卡片":"新增"):(wide ? "继续草稿":"草稿")
        let insert = cards ? cardAction:(selected == nil ? (wide ? "新增任务":"新增"):(wide ? "上方插入":"上插"))
        add(cards ? "add":"insertHere",compact ? "":insert,"plus",compact ? 50:wide ? 104:84)
        let iconWidth:CGFloat = w<540 ? 25:compact ? 28:33
        add("undo","","arrow.uturn.backward",iconWidth)
        add("redo","","arrow.uturn.forward",iconWidth)
        let filtered = kanban?.hasConditions ?? !browsing
        add(cards ? "filters":"filter",wide ? (filtered ? "已筛选":"筛选"):"","line.3.horizontal.decrease.circle",wide ? 84:iconWidth)
        add("ai","AI",wide ? "sparkles":"",wide ? 55:w<540 ? 30:36)
        return x
    }

    func scheduleTools() {
        let edge = viewStrip { mode,key,name,symbol,r in
            let hint = mode=="chart" ? Self.waterfallHint:Self.workModes.first { $0.key==mode }?.name ?? Self.pairHint
            let locked = app.trial != nil && key != "table" && key != "chart"
            button(key,r,symbol,name,hint,active:mode==currentView || mode=="combine" && timelineOnly,disabled:locked,workspace:true)
        }-8
        let line = pickedLine != nil
        let full = edge >= 972
        var x = editingStrip { key,title,symbol,rect in
            let hints = ["insertHere":"原位新增  ⌘↩","undo":"撤销  ⌘Z","redo":"重做  ⇧⌘Z",
                         "filter":filter.isEmpty ? "按状态筛选":"当前筛选 · "+filter,"ai":"AI 协作与建议预览"]
            let disabled = key=="undo" && app.past.isEmpty || key=="redo" && app.future.isEmpty
            button(key,rect,symbol,title,hints[key]!,primary:key=="insertHere",active:key=="filter" && !browsing,
                   caret:key=="insertHere",disabled:disabled,workspace:true)
        }
        var end = edge
        if gantt {
            if edge >= 570 {
                end -= 34
                button("links",Rect(x:end,y:65,width:32,height:30),"link","","显示依赖线",active:showLinks)
            }
            if edge >= 390 {
                let width:CGFloat = edge>=640 ? 101:72
                end -= width+4
                button("scale",Rect(x:end,y:65,width:width,height:30),"",edge<640 ? "刻度":zeroDay != nil ? "里程碑对齐":zoom == nil ? scale.label:"自由缩放","时间刻度  ⌥ 滚轮",caret:true,border:true)
            }
            let width:CGFloat = edge>=1100 ? 148:edge>=565 ? 82:edge-x>=62 ? 58:31
            end -= width+4
            captionButton(at:end,width:width)
            if edge >= 452 {
                let width:CGFloat = edge >= 755 ? 65:33
                end -= width+3
                button("today",Rect(x:end,y:65,width:width,height:30),"scope",width>40 ? "今天":"","定位到今天")
            }
            if edge >= 315 {
                let width:CGFloat = edge>=1090 || edge>=765 && !full ? 102:33
                end -= width+2
                button("critical",Rect(x:end,y:65,width:width,height:30),"point.3.connected.trianglepath.dotted",width>40 ? "关键路径":"","显示关键路径  ⌘3",active:highlightCritical)
            }
        }
        func tool(_ key:String,_ symbol:String,_ name:String,_ hint:String,_ width:CGFloat = 33,active:Bool = false,disabled:Bool = false,caret:Bool = false) {
            guard x+width<=end else { return }
            button(key,Rect(x:x,y:65,width:width,height:30),symbol,name,hint,active:active,caret:caret,disabled:disabled)
            x += width+3
        }
        // Base the shared controls on window width. Extra room in the table
        // can reveal more actions at the end without moving the common ones.
        func insertBelow() {
            tool("after","rectangle.stack.badge.plus","下插","在所选任务下方插入  ⇧⌘I",70,disabled:selected==nil)
        }
        func remove() {
            tool("delete","trash","",line ? "只解除选中依赖  ⌫":"删除选中任务  ⌘⌫",disabled:selected==nil && !line)
        }
        if full { insertBelow() }
        else { tool("columns","tablecells","","显示列与行距") }
        let detail = line ? "依赖":selection.count>1 ? "批量":"详情"
        let named = bounds.width>=1200
        tool("edit","slider.horizontal.3",named ? detail:"",line ? "编辑依赖  ↩":"编辑所选任务  空格",named ? 68:33,active:selection.count>1,disabled:selected==nil && !line)
        if full {
            remove()
            tool("columns","tablecells","列","显示列与行距",72,caret:true)
        }
        if end-x>=69 {
            tool("task/outdent","decrease.indent","","升为同级任务  ⌥←",disabled:selected==nil || !browsing)
            tool("task/indent","increase.indent","","移为上一项的子任务  ⌥→",disabled:selected==nil || !browsing)
        }
        if !full && end-x>=106 { insertBelow(); remove() }
        box(Rect(x:0,y:top-1,width:bounds.width,height:1),Ink.rule)
    }
}
