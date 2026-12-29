import Cocoa

extension CardCanvas {
    func itemID(_ anchor:Int) -> Int { groups[anchor] != nil && !expanded.contains(anchor) ? front[anchor] ?? anchor:anchor }
    func stackTools(_ id:Int,_ r:Rect) -> [(String,String,Rect)] {
        guard let ids = groups[id] else { return [] }
        let y = r.maxY+14
        if expanded.contains(id) {
            return [("collapse","收起 \(ids.count) 项",Rect(x:r.minX,y:y,width:92,height:27)),("split","拆开",Rect(x:r.minX+98,y:y,width:56,height:27))]
        }
        let index = (ids.firstIndex(of:itemID(id)) ?? 0)+1
        var controls:[(String,String,Rect)] = [
            ("prev","‹",Rect(x:r.minX,y:y,width:26,height:27)),
            ("next","\(index)/\(ids.count)  ›",Rect(x:r.minX+28,y:y,width:65,height:27)),
            ("expand","展开",Rect(x:r.maxX-51,y:y,width:51,height:27))
        ]
        let risk = ids.reduce(0) { $0 + (atRisk($1) ? 1:0) }
        if risk>0 { controls.append(("risk","\(risk) 项风险",Rect(x:r.minX+101,y:y,width:107,height:27))) }
        return controls
    }
    func atRisk(_ id:Int) -> Bool {
        guard let t = host.task(id) else { return false }
        return t.blocked != nil || t.progress<100 && (t.due ?? board.today)<board.today
    }
    func drawFree(_ dirty:Rect) {
        box(dirty,Ink.head)
        let clip = dirty.intersection(visibleRect)
        guard !clip.isEmpty else { return }
        for x in stride(from:floor(clip.minX/20)*20,through:clip.maxX,by:20) {
            for y in stride(from:floor(clip.minY/20)*20,through:clip.maxY,by:20) {
                box(Rect(x:x,y:y,width:1.4,height:1.4),Ink.split)
            }
        }
        if tileIDs.isEmpty && noteLocations.isEmpty {
            label(host.hasConditions ? "没有匹配的任务。可清除筛选后再试。":"双击空白处添加任务，或用便签记下想法。",clip,14,Ink.sub,.medium,.center)
        }
        for id in tileIDs {
            guard var r = locations[id] else { continue }
            if press?.id==id { r = r.offsetBy(dx:translation.width,dy:translation.height) }
            guard r.insetBy(dx:-4,dy:-42).intersects(clip),let task = host.task(itemID(id)) else { continue }
            if let ids = groups[id], !expanded.contains(id) {
                for j in stride(from:min(ids.count-1,2),through:1,by:-1) {
                    let edge = r.insetBy(dx:CGFloat(j)*8,dy:0).offsetBy(dx:0,dy:CGFloat(j)*5)
                    box(edge,Ink.blue.withAlphaComponent(0.28),11)
                    box(edge.insetBy(dx:1,dy:1),j==1 ? Ink.paper:Ink.focus,10)
                }
            }
            let selected = board.selection.contains(task.id)
            let changed = host.highlighted.contains(task.id)
            if let roll = rolling,roll.id==id {
                clipped(r) {
                    let y = roll.direction*roll.percent*r.height
                    CardFace(roll.before,in:r.offsetBy(dx:0,dy:-y),field:host.cardField).draw(plan:board.plan,today:board.today,selected:false)
                    CardFace(roll.after,in:r.offsetBy(dx:0,dy:roll.direction*r.height-y),field:host.cardField).draw(plan:board.plan,today:board.today,selected:selected)
                }
            } else {
                CardFace(task,in:r,field:host.cardField).draw(plan:board.plan,today:board.today,selected:selected,hovered:hover?.id == task.id ? hover?.key:nil,highlighted:changed)
            }
            if groups[id] != nil && !expanded.contains(id) {
                box(Rect(x:r.midX-14,y:r.minY+3,width:28,height:3),Ink.split,1.5)
            }
            for (key,title,rect) in stackTools(id,r) {
                let tint = key=="risk" ? Ink.risk:Ink.blue
                box(rect,key=="risk" ? tint.withAlphaComponent(0.1):Ink.focus,7)
                label(title,rect,key=="prev" ? 19:12,tint,.medium,.center)
            }
        }
        for note in space.notes {
            guard var r = noteLocations[note.id] else { continue }
            if press?.note==note.id { r = r.offsetBy(dx:translation.width,dy:translation.height) }
            guard r.intersects(clip) else { continue }
            box(r,Ink.orange.withAlphaComponent(0.4),9)
            box(r.insetBy(dx:1,dy:1),Ink.sand,8)
            icon("note.text",r.minX+20,r.minY+19,13,Ink.warn)
            label("便签",Rect(x:r.minX+34,y:r.minY+7,width:140,height:23),12,Ink.warn,.medium)
            icon("ellipsis",r.maxX-19,r.minY+18,14,Ink.sub)
            let textArea = Rect(x:r.minX+13,y:r.minY+36,width:r.width-26,height:r.height-45)
            (note.text as NSString).draw(with:textArea,options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine],attributes:[.font:NSFont.systemFont(ofSize:14),.foregroundColor:Ink.text])
        }
    }
    func turn(_ key:String,_ anchor:Int,from progress:CGFloat = 0) {
        guard let ids = groups[anchor],let r = locations[anchor] else { return }
        let current = itemID(anchor)
        guard let i = ids.firstIndex(of:current),let before = host.task(current) else { return }
        switch key {
        case "split":
            host.changeSpace("已拆开卡片") { space in space.stacks.removeAll { $0.ids.contains(anchor) } }
            expanded.remove(anchor); front[anchor] = nil; return
        case "expand","collapse":
            if key=="expand" { expanded.insert(anchor) } else { expanded.remove(anchor) }
            refresh(); return
        default: break
        }
        let dir = key=="prev" ? -1:1
        let target = key=="risk" ? (1...ids.count).map { ids[(i+$0)%ids.count] }.first(where:atRisk) ?? current:ids[(i+ids.count+dir)%ids.count]
        animation?.invalidate(); rolling = nil
        front[anchor] = target
        host.focus(target,reveal:false)
        guard target != current,let after = host.task(target),!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        rolling = (anchor,before,after,CGFloat(dir),progress)
        let start = ProcessInfo.processInfo.systemUptime
        let tick = Timer(timeInterval:1/60,repeats:true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let t = min(1,(ProcessInfo.processInfo.systemUptime-start)/0.19)
            self.rolling?.percent = 1-(1-progress)*pow(1-t,3)
            if t>=1 { self.rolling = nil; timer.invalidate() }
            self.setNeedsDisplay(r)
        }
        animation = tick; RunLoop.main.add(tick,forMode:.common)
    }
    func stackSelection() {
        let ids = host.selectedIDs
        guard ids.count>=2 else { board.flash("按住 ⌘ 或 ⇧ 点选至少两张卡片。"); return }
        let picked = Set(ids)
        guard !space.stacks.contains(where:{ !picked.isDisjoint(with:$0.ids) }) else {
            board.flash("选中的卡片已有叠放。可先拆开，再选择新的组合。"); return
        }
        // Anchor at the first selected card. The original position of each
        // member stays available when the group is expanded or split.
        let lead = board.anchor.flatMap { ids.contains($0) ? $0:nil } ?? ids[0]
        let order = [lead]+ids.filter { $0 != lead }
        host.changeSpace("已叠放 \(ids.count) 项") { doc in doc.stacks.append(CardWorkspace.Stack(ids:order)) }
        host.focus(lead)
    }
    func stackCommands(_ menu:NSMenu) {
        if let selected = board.selected,let group = space.stacks.first(where:{ $0.ids.contains(selected) }) {
            if let anchor = groups.first(where:{ $0.value.contains(selected) })?.key {
                for (op,title) in expanded.contains(anchor) ? [("collapse","收起卡片")]:[("prev","上一张"),("next","下一张"),("expand","展开卡片")] {
                    menu.addItem(Choice(title) { self.turn(op,anchor) })
                }
            }
            menu.addItem(Choice("取出当前卡片") {
                self.host.changeSpace("取出当前卡片") { doc in
                    guard let i = doc.stacks.firstIndex(of:group) else { return }
                    doc.stacks[i].ids.removeAll { $0==selected }
                    if doc.stacks[i].ids.count<2 { doc.stacks.remove(at:i) }
                }
            })
            menu.addItem(Choice("拆开整叠 \(group.ids.count) 项") {
                self.host.changeSpace("已拆开卡片") { doc in doc.stacks.removeAll { $0==group } }
            })
        } else {
            menu.addItem(NSMenuItem(title:"按住 ⌘ 或 ⇧ 点选多张卡片后叠放",action:nil,keyEquivalent:""))
            if currentIDs.count>1 {
                menu.addItem(Choice("叠放可见的 \(currentIDs.count) 项") {
                    self.board.selection = Set(self.currentIDs)
                    self.stackSelection()
                })
            }
        }
        if !space.stacks.isEmpty {
            menu.addItem(.separator())
            menu.addItem(Choice("展开全部叠放") { self.expanded = Set(self.groups.keys); self.refresh() })
            menu.addItem(Choice("收起全部叠放") { self.expanded.removeAll(); self.refresh() })
        }
    }
    func arrange(byRisk:Bool = false) {
        let count = max(1,Int((max(600,canvasSize.width)-16)/290))
        var ids = currentIDs
        if byRisk { ids = ids.filter(atRisk) + ids.filter { !atRisk($0) } }
        host.changeSpace(byRisk ? "风险项已排在前面":"已整理自由板") { workspace in
            for (i,id) in ids.enumerated() { workspace.positions[String(id)] = .init(x:14+i%count*290,y:14+i/count*191) }
        }
        scroll(.zero)
    }
    func editNote(_ note:CardWorkspace.Note?) {
        let anchor = note.flatMap { noteLocations[$0.id] }
        let button = host.tools["note"]!.isHidden ? host.tools["more"]!:host.tools["note"]!
        let at = anchor ?? button.bounds
        let view:NSView = anchor == nil ? button:self
        let area = visibleRect
        host.prompt(view,title:note == nil ? "添加便签":"编辑便签",value:note?.text ?? "",hint:"最多 500 字，保存在项目中，不计入任务。",multiline:true,at:at) { [weak self] value in
            guard let self else { return nil }
            if value.isEmpty || value.count>500 { return "请填写 1 至 500 个字符。" }
            self.host.changeSpace(note == nil ? "已添加便签":"已修改便签") { doc in
                if let note,let i = doc.notes.firstIndex(where:{ $0.id==note.id }) { doc.notes[i].text = value }
                else {
                    let offset = 18*(doc.notes.count%5)
                    doc.notes.append(.init(text:value,x:max(0,Int(area.maxX)-260-offset),y:max(0,Int(area.minY)+29+offset)))
                }
            }
            return nil
        }
    }
}
