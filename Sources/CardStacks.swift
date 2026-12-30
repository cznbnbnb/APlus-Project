import Cocoa

extension CardCanvas {
    func itemID(_ anchor:Int) -> Int { groups[anchor] != nil && !expanded.contains(anchor) ? front[anchor] ?? anchor:anchor }
    func partial(_ anchor:Int) -> Bool {
        guard let group = groups[anchor] else { return false }
        return totals[anchor] != group.count
    }
    func partialHint(_ anchor:Int) -> String {
        stacksWithPhases.contains(anchor) ? "原叠放已保留。阶段恢复为任务后可调整整叠。":"清除筛选后可调整整叠。"
    }
    func stackTools(_ id:Int,_ r:Rect) -> [(String,String,Rect)] {
        guard let root = stackRoot[id],let ids = groups[root] else { return [] }
        let y = r.maxY+14, total = totals[root] ?? ids.count
        let filtered = partial(root)
        let count = stacksWithPhases.contains(root) ? "有卡片已转为阶段" : (filtered ? "显示 \(ids.count) / 共 \(total) 张":"\(total) 张")
        var controls = [(String,String,Rect)]()
        if expanded.contains(root) {
            if !filtered {
                controls.append(("take","取出这张",Rect(x:r.minX,y:y,width:76,height:27)))
            }
            guard id==root else { return controls }
            controls.append(("collapse",count+" · 收起",Rect(x:r.minX+(filtered ? 0:82),y:y,width:filtered ? 170:92,height:27)))
            if !filtered {
                controls.append(("split","拆开整叠",Rect(x:r.minX+180,y:y,width:90,height:27)))
            }
            return controls
        }
        let i = (ids.firstIndex(of:itemID(id)) ?? 0)+1
        if ids.count>1 {
            let title = filtered ? count:"\(i) / \(total) 张 · 展开"
            controls.append(("prev","‹",Rect(x:r.minX,y:y,width:25,height:27)))
            controls.append(("expand",title,Rect(x:r.minX+28,y:y,width:122,height:27)))
            controls.append(("next","›",Rect(x:r.minX+153,y:y,width:25,height:27)))
        } else {
            controls.append(("filtered",count,Rect(x:r.minX,y:y,width:178,height:27)))
        }
        let risk = ids.reduce(0) { $0 + (atRisk($1) ? 1:0) }
        if risk>0 { controls.append(("risk","风险 \(risk)",Rect(x:r.minX+183,y:y,width:87,height:27))) }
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
                    CardFace(roll.before,in:r.offsetBy(dx:0,dy:-y),field:host.cardField).draw(in:host,selected:false)
                    CardFace(roll.after,in:r.offsetBy(dx:0,dy:roll.direction*r.height-y),field:host.cardField).draw(in:host,selected:selected)
                }
            } else {
                CardFace(task,in:r,field:host.cardField).draw(in:host,selected:selected,hovered:hover?.id == task.id ? hover?.key:nil,highlighted:changed,
                                                            mark:board.displayedMarks[task.id],checks:board.progressChecks(task))
            }
            if groups[id] != nil && !expanded.contains(id) {
                if !partial(id) {
                    box(Rect(x:r.minX+3,y:r.midY-16,width:4,height:32),Ink.faint,2)
                }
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
        if let anchor=stackPreview,let r=locations[anchor] {
            let n = (groups[anchor]?.count ?? 1)+1
            let text = groups[anchor] == nil ? "松手叠放 \(n) 张":"松手加入，共 \(n) 张"
            box(r,Ink.blue.withAlphaComponent(0.17),10)
            let badge = Rect(x:r.minX+12,y:r.midY-26,width:r.width-24,height:52)
            box(badge,Ink.primary,9)
            label(text,Rect(x:badge.minX,y:badge.minY+4,width:badge.width,height:22),13,.white,.semibold,.center)
            if let target = host.task(itemID(anchor)) {
                label("与 #\(target.id) "+target.title,Rect(x:badge.minX+9,y:badge.midY,width:badge.width-18,height:21),11.5,.white,.regular,.center)
            }
        }
    }
    func turn(_ key:String,_ anchor:Int,from progress:CGFloat = 0) {
        if key=="take",let root=stackRoot[anchor],expanded.contains(root) {
            separate(anchor,from:root)
            return
        }
        guard let ids = groups[anchor],let r = locations[anchor] else { return }
        let current = itemID(anchor)
        guard let i = ids.firstIndex(of:current),let before = host.task(current) else { return }
        switch key {
        case "split":
            let chosen = board.selected.flatMap { ids.contains($0) ? $0:nil } ?? current
            separate(chosen,from:anchor,whole:true)
            return
        case "filtered":
            board.flash(partialHint(anchor))
            return
        case "expand","collapse":
            if key=="expand" { expanded.insert(anchor) } else { expanded.remove(anchor) }
            // The control belongs to the anchor, but the face may be another
            // member. Select the actual face before rebuilding the layout.
            let selected = board.selected.flatMap { ids.contains($0) ? $0:nil }
            let previous = front[anchor].flatMap { ids.contains($0) ? $0:nil }
            let face = key=="collapse" ? selected ?? previous ?? anchor:current
            front[anchor] = face
            host.focus(face,reveal:false)
            refresh()
            if key == "expand" {
                board.flash(partial(anchor) ? partialHint(anchor):"拖一张卡到空白处可单独取出。点「拆开整叠」可全部分开。")
            } else { board.flash("") }
            return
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
    func trackManualSelection(_ id:Int) {
        guard mode=="free" else { return }
        if board.selection != manualSelection { manualSelection.removeAll() }
        if board.selection.contains(id) { manualSelection.remove(id) }
        else { manualSelection.insert(id) }
    }
    var canStackSelection:Bool {
        manualSelection.count>=2 && manualSelection==board.selection &&
            !space.stacks.contains { !manualSelection.isDisjoint(with:$0.ids) }
    }
    @discardableResult
    func applyLayout(_ action:CardLayout.Operation,ids:[Int],to target:Int? = nil,
                     at point:CardWorkspace.Position? = nil,summary:String) -> Bool {
        do {
            let layout = CardLayout(host.app.plan,columns:freeColumns)
            let next = try layout.applying(action,ids:ids,visible:Set(currentIDs),to:target,point:point)
            guard next != layout.workspace else {
                board.flash("位置没有变化。")
                return false
            }
            return host.changeSpace(summary) { $0 = next }
        } catch { board.flash(error.localizedDescription); return false }
    }
    func stackSelection() {
        guard canStackSelection else { board.flash("按住 ⌘ 点选要叠放的卡片。"); return }
        let ids = host.selectedIDs
        guard ids.count==manualSelection.count else { return }
        let lead = board.anchor.flatMap { ids.contains($0) ? $0:nil } ?? ids[0]
        let order = [lead]+ids.filter { $0 != lead }
        if applyLayout(.stack,ids:order,summary:"已叠放 \(ids.count) 张，点张数展开") {
            expanded.remove(lead); front[lead] = lead
            host.focus(lead)
            refresh()
        }
    }
    func separate(_ id:Int,from anchor:Int,whole:Bool = false,at point:CardWorkspace.Position? = nil) {
        guard let ids = groups[anchor],ids.contains(id) else { return }
        if applyLayout(whole ? .split:.take,ids:[id],at:point,summary:whole ? "已拆开整叠":"已取出卡片") {
            expanded.remove(anchor); front[anchor] = nil
            refresh(); host.focus(id)
        }
    }
    func stackCommands(_ menu:NSMenu) {
        let selected = board.selected
        if canStackSelection {
            menu.addItem(Choice("叠放这 \(manualSelection.count) 张") { self.stackSelection() })
        } else if let selected,let anchor = groups.first(where:{ $0.value.contains(selected) })?.key,let ids = groups[anchor] {
            if ids.count>1 {
                for (op,title) in expanded.contains(anchor) ? [("collapse","收起卡片")]:[("prev","上一张"),("next","下一张"),("expand","展开卡片")] {
                    menu.addItem(Choice(title) { self.turn(op,anchor) })
                }
            }
            if partial(anchor) {
                menu.addItem(NSMenuItem(title:partialHint(anchor),action:nil,keyEquivalent:""))
            } else {
                menu.addItem(Choice("取出这张") { self.separate(selected,from:anchor) })
                menu.addItem(Choice("拆开整叠 · \(ids.count) 张") { self.separate(selected,from:anchor,whole:true) })
            }
        } else {
            menu.addItem(NSMenuItem(title:"拖到另一张卡中央停一下，或按住 ⌘ 点选",action:nil,keyEquivalent:""))
        }
        if groups.values.contains(where:{ $0.count>1 }) {
            menu.addItem(.separator())
            menu.addItem(Choice("展开全部叠放") { self.expanded = Set(self.groups.filter { $0.value.count>1 }.keys); self.refresh() })
            menu.addItem(Choice("收起全部叠放") { self.expanded.removeAll(); self.refresh() })
        }
    }
    func arrange(byRisk:Bool = false) {
        var ids = currentIDs
        if byRisk { ids = ids.filter(atRisk) + ids.filter { !atRisk($0) } }
        if applyLayout(.arrange,ids:ids,summary:byRisk ? "风险项已排在前面":"已整理自由板") { scroll(.zero) }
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
