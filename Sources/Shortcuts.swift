import Cocoa

struct ShortcutTip {
    let key:String
    let text:String
}

extension Board {
    var tipsEnabled:Bool { !app.preferences.bool(forKey:"tips.off") }
    var canTeach:Bool {
        tipsEnabled && editor==nil && draftBase==nil && drag==nil && panOrigin==nil && review==nil &&
        cellMenu==nil && datePicker==nil && presentation==nil && app.trial==nil && app.modal==false &&
        replay==nil && !showPredecessors && previewText.isEmpty && notification.isEmpty && lit==nil && search==nil &&
        NSApp.modalWindow==nil && !menuOpen && retained==nil && !axisFocused && pickedLine==nil
    }
    func idleLater() {
        idleTip?.invalidate(); idleTip = nil
        if tip != nil { tip = nil; needsDisplay = true }
        guard tipsEnabled,window != nil else { return }
        idleTip = Timer.scheduledTimer(withTimeInterval:7,repeats:false) { [weak self] _ in
            guard let self,self.window?.isKeyWindow==true,self.canTeach else { return }
            self.nextTip()
        }
    }
    func nextTip() {
        guard canTeach else { return }
        var choices = [ShortcutTip]()
        if selection.count>1 {
            choices.append(ShortcutTip(key:"fillDown",text:"⌘D 把选区首格向下填充"))
            choices.append(ShortcutTip(key:"copyGroup",text:"⇧⌘C 复制任务组，保留内部连接"))
        }
        if selected != nil {
            if let chosen,todayFocus(chosen) != nil {
                choices.append(ShortcutTip(key:"highlightToday",text:"悬停琥珀色序号，查看任务与今天的关系"))
            }
            choices.append(ShortcutTip(key:"edit",text:"轻按空格看详情，按住看上下游"))
            choices.append(ShortcutTip(key:"insertHere",text:"⌘↩ 在当前行上方插入"))
            if gantt { choices.append(ShortcutTip(key:"fitSelected",text:"⌥⌘9 放大选区，再按一次还原")) }
        } else { choices.append(ShortcutTip(key:"insertHere",text:"⌘↩ 新增，再按回车连续录入")) }
        choices.append(ShortcutTip(key:"pageIn",text:"⌘ 滚轮缩放整体，⌘0 恢复原大小"))
        if gantt {
            choices.append(ShortcutTip(key:"zoomIn",text:"⌥ 滚轮只缩放时间轴，指向日期试试"))
            choices.append(ShortcutTip(key:"axis",text:"在日期刻度上滚轮横移"))
            choices.append(ShortcutTip(key:"fit",text:"⌥⌘0 一键看完整时间轴"))
        }
        if completedCount>0 { choices.append(ShortcutTip(key:"toggleCompleted",text:"⌘4 隐藏或重新显示已完成任务")) }
        choices.append(ShortcutTip(key:"columns",text:"拖动列标题调换顺序，双击列边界恢复宽度"))
        choices.append(ShortcutTip(key:"findAction",text:"⌘K 查找功能，比如输入「倒排」或「负荷」"))
        choices.append(ShortcutTip(key:"search",text:"⌘F 输入行号或姓名快速查找"))
        choices.append(ShortcutTip(key:"trial",text:"⌥⌘R 先试排，再决定是否采用"))
        let prefs = app.preferences
        let unlearned = choices.filter { !seenTips.contains($0.key) && prefs.integer(forKey:"learned."+$0.key)<2 }
        tip = unlearned.max { prefs.integer(forKey:"mouse."+$0.key)<prefs.integer(forKey:"mouse."+$1.key) }
        needsDisplay = true
    }
    func observeAction(_ action:String,keyboard:Bool) {
        let key = ["zoomOut":"zoomIn","pageOut":"pageIn","insert":"insertHere","add":"insertHere"][action] ?? action
        guard ["edit","insertHere","pageIn","zoomIn","fit","fitSelected","axis","fillDown","search","trial","copyGroup","toggleCompleted","findAction"].contains(key) else { return }
        let name = (keyboard ? "learned.":"mouse.")+key
        let count = app.preferences.integer(forKey:name)
        if count < (keyboard ? 2:10) { app.preferences.set(count+1,forKey:name) }
        idleLater()
    }

    func runFooter(_ action:String) {
        let command = String(action.dropFirst("key/".count))
        switch command {
        case "learned":
            if let tip { app.preferences.set(2,forKey:"learned."+tip.key); idleLater() }
        case "tips": app.updateSettings(["tips":tipsEnabled ? "off":"on"])
        case "cancel":
            if editor != nil { finishEdit(cancel:true) }
            else if let cellMenu { cellMenu.close() }
            else if let datePicker { datePicker.close() }
            else if axisFocused { axisFocused = false; needsDisplay = true }
            else if relationPlan != nil { discardRelations() }
            else if showPredecessors { hidePredecessors() }
            else if lit != nil { releaseSpace() }
            else { cancelOperation(nil) }
        case "confirm","tab":
            if let editor,let view = editor.currentEditor() as? NSTextView {
                if view.hasMarkedText() { view.unmarkText(); return }
                let selector = command=="tab" ? #selector(NSResponder.insertTab(_:)):#selector(NSResponder.insertNewline(_:))
                _ = control(editor,textView:view,doCommandBy:selector)
            } else if let datePicker { datePicker.apply() }
            else if let cellMenu {
                if cellMenu.column == .status { cellMenu.commitStatus(cellMenu.index,step:1) }
                else { cellMenu.confirm() }
            }
        case "open":
            if let id = selected,childSummaries[id] != nil { column = .title; beginEdit() }
            else { openDate() }
        case "previousDay": panTimeline(-unit)
        case "nextWeek": panTimeline(7*unit)
        case "next": step(row:1,col:0)
        case "prev": step(row:-1,col:0)
        case "searchNext":
            selectFirstMatch()
        case "searchClose": clearFilter(); window?.makeFirstResponder(self)
        default: observeAction(command,keyboard:false); app.command(command)
        }
    }
    func footer() {
        legendHelp.removeAll(keepingCapacity:true)
        let f = bounds.height-foot, w = bounds.width
        let rect = Rect(x:0,y:f,width:w,height:foot)
        box(rect,Ink.head)
        box(Rect(x:0,y:f,width:w,height:1),Ink.rule)
        var text = "", color = Ink.sub
        var actions = [(String,String)]()
        if presentation != nil {
            text = "只读演示    ·    拖动画线"; actions = [("undo","⌘Z 撤一笔"),("present","Esc 退出")]
        } else if let review {
            text = "建议预览    ·    "+review.summary; color = Ink.blue
            actions = [("prev","↑ 上一项"),("next","↓ 下一项"),("reviewCancel","Esc 退出")]
        } else if drag != nil || panOrigin != nil {
            if case .header(let motion) = drag {
                text = motion.moving && columnSlot(at:dragPoint) == nil ? "松开取消移动":"移动「\(motion.column.label)」    ·    靠近边缘横滚，松开调整列序"
            } else {
                text = reorder.map { $0.block.moveCount+"    ·    "+$0.hint } ?? (previewText.isEmpty ? "拖动调整，松开完成":previewText)
            }
            color = Ink.blue; actions = [("cancel","Esc 取消")]
        } else if editor != nil {
            text = previewText.isEmpty ? (draftBase != nil ? "新增任务    ·    粘贴一列可批量加入":"第 \(selected.flatMap { numbers.index[$0] }.map { $0+1 } ?? 0) 行    ·    "+editingColumn.label):previewText
            color = previewText.isEmpty ? Ink.sub:Ink.warn
            actions = [("tab",hints.isEmpty ? "Tab 下一格":"Tab 采用"),("confirm",draftBase != nil ? "↩ 继续":"↩ 确认"),("cancel",draftBase != nil ? "Esc 结束":"Esc 取消")]
        } else if datePicker != nil || cellMenu != nil {
            text = previewText.isEmpty ? column.label+"    ·    "+(column == .note ? "回车换行":"确认前可取消"):previewText
            actions = [("confirm",column == .note ? "⌘↩ 保存":"↩ 确认"),("cancel","Esc 取消")]
        } else if let edge = pickedLine {
            text = "依赖 "+edge.link.type.rawValue+"    ·    "+taskLabel(edge.link.id)+" → "+taskLabel(edge.target)
            color = edge.critical ? Ink.risk:Ink.blue
            actions = [("edit","↩ 编辑依赖"),("delete","⌫ 解除依赖"),("cancel","Esc 取消")]
        } else if let lit {
            text = "依赖链    ·    \(lit.count) 项"; actions = [("cancel","松开空格返回")]
        } else if showPredecessors,let t = chosen {
            text = "第 \(numbers.row(t.id)) 行   ·   \(t.links.count) 条前置 · \(schedule.successors[t.id]?.count ?? 0) 条后置    ·    单击关系编辑"
            actions = [("allPred","查看全部"),("cancel","Esc 收起")]
        } else if axisFocused {
            text = "时间轴    ·    ← → 一天    ⇧← → 一周"; color = Ink.blue
            actions = [("previousDay","← 前一天"),("nextWeek","⇧→ 下一周"),("cancel","Esc 返回")]
        } else if !previewText.isEmpty {
            text = previewText; color = Ink.warn; actions = [("cancel","Esc 取消")]
        } else if app.trial != nil {
            text = "试排中    ·    采用后可整组撤销"
            actions = [("discardTrial","放弃试排"),("adoptTrial","采用试排"),("trial","⌥⌘R 结束")]
        } else if let search,window?.firstResponder === search.currentEditor(),search.currentEditor() != nil {
            text = "找到 \(browsing ? indices.count:filterHits.count) 项"
            actions = [("searchNext","↩ 查看"),("searchClose","Esc 清除")]
        } else if let retained,retained==selected {
            text = "本行已不符合筛选，离开后移出"; color = Ink.warn
            actions = [("next","↓ 下一项"),("undo","⌘Z 撤销"),("clear","清除筛选")]
        } else if let lens {
            text = "\(lens.title)    ·    \(filterHits.count) 项"; color = Ink.blue
            actions = [("exitLens","Esc 恢复原视图")]
            if selected != nil { actions.insert(("edit","空格 详情"),at:0) }
        } else if let previous = returnPosition {
            text = "已定位前置任务"
            actions = [("edit","空格 详情"),("backLink","Esc 返回第 \(previous.selected.flatMap { numbers.index[$0] }.map { $0+1 } ?? 0) 行")]
        } else if selection.count>1 {
            text = "选中 \(selection.count) 项    ·    "+column.label
            actions = [("edit","空格 批量编辑")]
            if column != .id { actions.append(("fillDown","⌘D 填充")) }
            actions.append(("cancel","Esc 取消"))
        } else if let t = chosen,let summary = childSummaries[t.id] {
            let dates = summary.span.map { "\($0.start) 至 \($0.end)" } ?? "日期待排"
            text = "阶段    ·    \(summary.count) 项任务    ·    \(dates)    ·    \(summary.progress)%"
            actions = [("open","↩ 更名"),("child","新增子任务")]
            if browsing { actions.append(("toggleChildren",folded.contains(t.id) ? "展开":"收起")) }
        } else if let t = chosen {
            let i = schedule.outline.row(t.id), slack = schedule.slack[t.id] ?? 0
            var detail = t.progress==100 ? "已完成":(slack==0 ? "关键任务":"余量 \(slack) 天")
            if let reason = schedule.pendingLabel(t.id) { detail = reason }
            else if let due = t.due,let span = schedule.dates[t.id] {
                let late = (schedule.forecast[t.id] ?? span.end)-due
                detail = "目标 \(due)"+(late>0 ? " · 晚 \(late) 天":"")
                if late>0 { color = Ink.risk }
            } else if let forecast = schedule.forecast[t.id] {
                detail = "\(t.actual == nil ? "预计":"实际") \(forecast)"
            } else if let baseline = baseline?.dates[t.id] { detail += "   基线 \(baseline.end.short)" }
            if let reason = t.blocked { detail = "受阻 · "+reason; color = Ink.risk }
            else if let late = schedule.pendingLabel(t.id) { detail = late; color = Ink.warn }
            else if slack==0 && highlightCritical && t.progress<100 { color = Ink.risk }
            text = "第 \(i) 行    ·    "+detail+"    ·    "+t.title
            if column.isDate {
                actions = [("copyCell","⌘C 复制"),("pasteCell","⌘V 粘贴"),("open","↩ 日历")]
            } else {
                actions = [("open",column == .status ? "↩ 选状态":"↩ 编辑"),("edit","空格 详情"),browsing ? ("insertHere","⌘↩ 上插"):("clear","清除筛选")]
            }
        } else {
            let count = plan.tasks.count - schedule.childPhases.count
            let visible = browsing && !hideCompleted ? count : indices.keys.reduce(0) { $0 + (schedule.isPhase($1) ? 0:1) }
            text = browsing ? "共 \(count) 项任务    ·    已完成 \(completedCount) 项":"显示 \(visible) / \(count) 项"
            if hideCompleted && browsing { text = "显示 \(visible) / \(count) 项任务    ·    已隐藏 \(completedCount) 项" }
            actions = [("insertHere","⌘↩ 新增"),("search","⌘F 查任务"),("findAction","⌘K 找功能")]
            if !browsing { actions.append(("clear","Esc 清除")) }
        }
        let font = NSFont.systemFont(ofSize:11.5,weight:.medium)
        var x = w-12
        if presentation == nil {
            let zoomBox = Rect(x:x-58,y:f+4,width:56,height:foot-8)
            if hover=="key/pageReset" || abs(pageZoom-1)>0.001 { box(zoomBox,Ink.focus,5) }
            label("\(Int((pageZoom*100).rounded()))%",zoomBox,11.5,Ink.blue,.medium,.center,digits:true)
            hit("key/pageReset",zoomBox,"点击恢复 100%  ⌘0\n⌘ 滚轮缩放整体，⌥ 滚轮只缩放时间轴")
            x -= 64
            box(Rect(x:x,y:f+8,width:1,height:foot-16),Ink.rule)
            x -= 5
        }
        if let notice = replayNotice, !replayPaused, replayLater || !notice.unread,
           editor == nil,review == nil,presentation == nil,app.trial == nil,cellMenu == nil,datePicker == nil,
           drag == nil,previewText.isEmpty {
            let width:CGFloat = notice.actor == "命令行" ? 108:88
            x -= width
            let pill = Rect(x:x,y:f+4,width:width-5,height:foot-8)
            box(pill,hover=="change/report" ? Ink.rule:Ink.focus,6)
            icon("play.circle.fill",x+14,pill.midY,12,notice.unread ? Ink.amber:Ink.blue)
            label(notice.actor+" 回放",Rect(x:x+24,y:f,width:width-30,height:foot),11.5,Ink.blue,.medium)
            hit("change/report",pill,"查看任务和里程碑变化，回放 V\(notice.first-1) 至 V\(notice.last)")
            if priorChangeView != nil && x>570 {
                x -= 78
                let back = Rect(x:x,y:f+4,width:72,height:foot-8)
                if hover=="change/origin" { box(back,Ink.focus,5) }
                label("回到原位",back,11.5,Ink.blue,.medium,.center)
                hit("change/origin",back,"回到跟随前的位置")
            }
        }
        // Reserve the status area for transient feedback without covering cells or scroll bars.
        let notification = drag == nil ? (app.coordinator.feishuActivity ?? self.notification):""
        if !replayLegend.marks.isEmpty,notification.isEmpty,editor == nil,review == nil,
           presentation == nil,app.trial == nil,cellMenu == nil,datePicker == nil,drag == nil,
           previewText.isEmpty,returnPosition == nil,lens == nil,search == nil {
            if !replayLegend.hidden {
                drawReplayLegend(in:Rect(x:14,y:f,width:x-20,height:foot))
                return
            }
            x -= 100
            drawReplayLegend(in:Rect(x:x,y:f,width:96,height:foot))
        }
        let noticeWidth = notification.isEmpty ? 0 : ceil((notification as NSString).size(withAttributes:[.font:font]).width)+20
        let reserved = notification.isEmpty ? 108 : max(108,noticeWidth+16)
        for (key,title) in actions.reversed() {
            let width = ceil((title as NSString).size(withAttributes:[.font:font]).width)+20
            if x-width<reserved && x<w-12 { break }
            x -= width
            let r = Rect(x:x,y:f+4,width:width-4,height:foot-8)
            if hover=="key/"+key { box(r,Ink.focus,5) }
            label(title,r,11.5,Ink.blue,.medium,.center)
            hit("key/"+key,r,title)
        }
        if !notification.isEmpty {
            let notice = Rect(x:8,y:f+3,width:min(x-16,noticeWidth),height:foot-6)
            box(notice,Ink.focus,6)
            label(notification,notice.insetBy(dx:9,dy:0),11.5,Ink.blue,.medium)
            hit("footerInfo",notice,notification)
            return
        }
        if let tip,canTeach,x>585 {
            seenTips.insert(tip.key)
            x -= 365
            let r = Rect(x:x,y:f+3,width:356,height:foot-6)
            box(r,Ink.focus,6); icon("lightbulb",x+13,r.midY,12,Ink.blue)
            label(tip.text,Rect(x:x+25,y:f,width:242,height:foot),11.5,Ink.sub)
            let learn = Rect(x:x+270,y:f+3,width:54,height:foot-6)
            label("学会了",learn,11.5,Ink.blue,.medium,.center)
            hit("key/learned",learn,"不再提示这一条")
            let close = Rect(x:x+326,y:f+3,width:26,height:foot-6)
            icon("xmark",close.midX,close.midY,10,Ink.sub); hit("key/tips",close,"关闭技巧，可在项目菜单恢复")
        } else if gantt && x>816 && editor==nil && previewText.isEmpty && app.trial==nil && review==nil && presentation==nil {
            x -= 313
            var xx = x
            for (name,c) in [(highlightCritical ? "关键路径":"已完成",highlightCritical ? Ink.risk:Ink.done),("计划",Ink.bar),("里程碑",Ink.orange),(baseline == nil ? "非工作日":"基线",baseline == nil ? Ink.offKey:Ink.line)] {
                if name=="里程碑" { diamond(xx+5,f+15,5,c) } else { box(Rect(x:xx,y:f+11,width:12,height:8),c,2) }
                label(name,Rect(x:xx+18,y:f,width:58,height:foot),11,Ink.sub)
                let detail:String
                switch name {
                case "关键路径": detail = "没有可用余量的任务，延误可能推迟交付。"
                case "里程碑": detail = "菱形表示工期为 0 的评审、验收或交付节点。"
                case "已完成": detail = "深绿色表示任务进度已达 100%。"
                case "基线": detail = "灰条表示上次保存基线时的计划日期。"
                case "非工作日": detail = "按项目日历跳过，也可为单项任务安排补班。"
                default: detail = "横条表示任务起止日期，深色部分表示进度。"
                }
                legendHelp.append((Rect(x:xx-3,y:f,width:72,height:foot), MarkerHelp(name,detail,c)))
                xx += 76
            }
        }
        let info = Rect(x:16,y:f,width:max(0,x-23),height:foot)
        label(text,info,11.5,color,.medium)
        if text.count>25 { hit("footerInfo",info,text) }
    }
}
