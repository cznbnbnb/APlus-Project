import Cocoa

extension CardCanvas {
    func target(_ point:Point) -> (id:Int?,note:String?,key:String,rect:Rect)? {
        switch mode {
        case "list":
            if point.y<33 {
                let header = Rect(x:0,y:0,width:bounds.width,height:33)
                if let cell = cells(header).first(where:{ $0.1.contains(point) }) { return (nil,nil,cell.0,cell.1) }
                return nil
            }
            let i = Int((point.y-33)/rowH), r = rowRect(i)
            if i==currentIDs.count { return (nil,nil,"add",r) }
            guard currentIDs.indices.contains(i),let cell = cells(r).first(where:{ $0.1.contains(point) }) else { return nil }
            let id = currentIDs[i]
            return (id,nil,cell.0=="note" && host.task(id)?.blocked != nil ? "blocked":cell.0,cell.1)
        case "calendar":
            if let hit = calendarItems.first(where:{ $0.rect.contains(point) }) { return (hit.id,nil,"due",hit.rect) }
            if let i = calendar.firstIndex(where:{ $0.rect.contains(point) }), i<=14 {
                let cell = calendar[i]
                return (nil,nil,"day",Rect(x:cell.rect.maxX-32,y:cell.rect.minY,width:32,height:32))
            }
        case "free":
            for note in space.notes.reversed() {
                if let r = noteLocations[note.id],r.contains(point) {
                    return (nil,note.id,point.x>r.maxX-34 && point.y<r.minY+34 ? "options":"sticky",r)
                }
            }
            for id in tileIDs.reversed() {
                guard let r = locations[id],r.insetBy(dx:0,dy:-42).contains(point) else { continue }
                if let control = stackTools(id,r).first(where:{ $0.2.contains(point) }) {
                    return (id,nil,control.0,control.2)
                }
                if r.contains(point),let task = host.task(itemID(id)) {
                    if groups[id] != nil && !expanded.contains(id) && point.y<r.minY+9 {
                        return (id,nil,"card",r)
                    }
                    let area = CardFace(task,in:r,field:host.cardField).hit(point)
                    return (id,nil,area?.key ?? "card",area?.rect ?? r)
                }
            }
        default:break
        }
        return nil
    }
    override func mouseMoved(with event:NSEvent) {
        guard press == nil else { return }
        let p = convert(event.locationInWindow,from:nil)
        let hit = target(p)
        let id = hit?.id.map(itemID)
        if mode=="list",p.y<33 {
            hover = nil
            toolTip = "点列标题排序，再点反向，第三次取消。按住 ⇧ 可添加排序。"
            needsDisplay = true
            return
        }
        if hover?.id == id && hover?.key == hit?.key { return }
        hover = id.map { ($0,hit!.key) }; needsDisplay = true
        if let id,let t = host.task(id) {
            if mode=="free",let anchor = hit?.id,groups[anchor] != nil,!expanded.contains(anchor) {
                toolTip = "上下滑动翻卡，拖动顶部横条移动整叠。点风险数定位。"
            } else { toolTip = mode=="calendar" ? t.title+" · 单击修改交期，双击查看详情":t.title+" · 单击改一项，双击看详情" }
        } else { toolTip = nil }
    }
    override func mouseExited(with event:NSEvent) { hover = nil; needsDisplay = true }
    override func mouseDown(with event:NSEvent) {
        stopGesture(); host.closeQuick()
        animation?.invalidate(); rolling = nil
        window?.makeFirstResponder(board)
        let p = convert(event.locationInWindow,from:nil)
        guard let item = target(p) else {
            if event.clickCount==2 && mode=="free" {
                let pos = CardWorkspace.Position(x:max(0,Int(p.x)),y:max(0,Int(p.y)))
                host.quickAdd(in:.todo,from:self,rect:Rect(x:p.x,y:p.y,width:1,height:1),position:pos)
            } else { board.select(nil,reveal:false); needsDisplay = true }
            return
        }
        if mode=="list",p.y<33 {
            let key = item.key
            if let i = host.query.sort.firstIndex(where:{ $0.key==key }) {
                if host.query.sort[i].descending { host.query.sort.remove(at:i) }
                else { host.query.sort[i].descending = true }
            } else {
                if !event.modifierFlags.contains(.shift) { host.query.sort = [] }
                host.query.sort.append(CardSort(key:key))
            }
            host.reload(); return
        }
        if let anchor = item.id {
            let id = itemID(anchor)
            if !event.modifierFlags.intersection([.shift,.command]).isEmpty {
                host.toggleSelection(id); return
            }
            board.select(id,reveal:false)
            if let i = tileIDs.firstIndex(of:anchor) { tileIDs.append(tileIDs.remove(at:i)) }
        }
        press = (p,item.id,item.note,item.key,item.rect,event.clickCount)
        needsDisplay = true
    }
    override func mouseDragged(with event:NSEvent) {
        guard let press,mode != "list" else { return }
        let p = convert(event.locationInWindow,from:nil)
        let dx = p.x-press.point.x,dy = p.y-press.point.y
        guard abs(dx)+abs(dy)>5 || dragPoint != nil else { return }
        dragPoint = p
        if mode=="free" {
            if let id = press.id,let ids = groups[id],!expanded.contains(id),let r = locations[id],
               r.contains(press.point),press.key != "card",abs(dx)<abs(dy)*0.35,
               let i = ids.firstIndex(of:itemID(id)),let before = host.task(ids[i]) {
                let dir = dy<0 ? 1:-1
                translation = .zero
                if let after = host.task(ids[(i+ids.count+dir)%ids.count]),
                   !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    rolling = (id,before,after,CGFloat(dir),min(1,abs(dy)/r.height))
                }
            } else if let origin = press.id.flatMap({ locations[$0] }) ?? press.note.flatMap({ noteLocations[$0] }) {
                rolling = nil
                translation = NSSize(width:max(-origin.minX,dx),height:max(-origin.minY,dy))
            }
        }
        needsDisplay = true
    }
    override func mouseUp(with event:NSEvent) {
        guard let down = press else { return }
        let p = convert(event.locationInWindow,from:nil)
        let moved = dragPoint != nil, offset = translation, progress = rolling?.percent ?? 0
        stopGesture()
        if moved {
            if mode=="calendar",let id = down.id,let i = calendar.firstIndex(where:{ $0.rect.contains(p) }),i<=14,
               let task = host.task(id),task.due != calendar[i].day {
                if host.commit(task,to:task.kanbanLane,fields:["due":calendar[i].day?.description ?? "auto"]),currentIDs.contains(id) {
                    board.flash("已调整目标交期，甘特排期不变。⌘Z 撤销")
                }
            } else if mode=="free", let r = down.id.flatMap({ locations[$0] }) ?? down.note.flatMap({ noteLocations[$0] }) {
                let dy = p.y-down.point.y
                if let anchor = down.id,groups[anchor] != nil,!expanded.contains(anchor),r.contains(down.point),
                   abs(p.x-down.point.x)<abs(dy)*0.35 && down.key != "card" {
                    if abs(dy)>27 { turn(dy<0 ? "next":"prev",anchor,from:progress) }
                    return
                }
                guard offset != .zero else { return }
                let x = Int(round(r.minX+offset.width)),y = Int(round(r.minY+offset.height))
                host.changeSpace("已调整自由板位置") { doc in
                    if let id = down.id { doc.positions[String(id)] = .init(x:x,y:y) }
                    if let note = down.note,let index = doc.notes.firstIndex(where:{ $0.id==note }) {
                        doc.notes[index].x = x; doc.notes[index].y = y
                    }
                }
            }
            return
        }
        if down.key=="day",let i = calendar.firstIndex(where:{ $0.rect.contains(p) }),i<=14 {
            if down.rect.contains(p) || down.clicks==2 {
                host.quickAdd(in:.todo,from:self,rect:down.rect,prefill:["due":calendar[i].day?.description ?? ""])
            }
            return
        }
        guard down.rect.contains(p) else { return }
        if down.key=="add" { host.quickAdd(in:.todo,from:self,rect:down.rect); return }
        if let note = space.notes.first(where:{ $0.id == down.note }) {
            if down.key=="options" {
                let menu = NSMenu()
                menu.addItem(Choice("编辑便签") { self.editNote(note) })
                menu.addItem(Choice("删除便签") { self.host.changeSpace("已删除便签") { $0.notes.removeAll { $0.id==note.id } } })
                menu.popUp(positioning:nil,at:p,in:self)
            } else { editNote(note) }
            return
        }
        guard let anchor = down.id,let task = host.task(itemID(anchor)) else { return }
        if ["expand","collapse","prev","next","risk","split"].contains(down.key) { turn(down.key,anchor); return }
        if down.key != "card" || down.clicks>1 {
            host.activate(task,field:down.key,from:self,rect:down.rect,double:down.clicks>1)
        }
    }
    override func scrollWheel(with event:NSEvent) {
        if mode=="free",
           let id = target(convert(event.locationInWindow,from:nil))?.id, groups[id] != nil,!expanded.contains(id),
           abs(event.scrollingDeltaY)>abs(event.scrollingDeltaX) {
            if event.momentumPhase.isEmpty,event.timestamp-lastWheel>0.38 && (abs(event.scrollingDeltaY)>1 || !event.hasPreciseScrollingDeltas) {
                lastWheel = event.timestamp; turn(event.scrollingDeltaY<0 ? "next":"prev",id)
            }
            return
        }
        super.scrollWheel(with:event)
    }
    func stopGesture() {
        if dragPoint != nil { rolling = nil }
        press = nil; translation = .zero; dragPoint = nil; needsDisplay = true
    }
    override func menu(for event:NSEvent) -> NSMenu? {
        guard let hit = target(convert(event.locationInWindow,from:nil)),let id = hit.id,let task = host.task(itemID(id)) else { return nil }
        let menu = NSMenu()
        menu.addItem(Choice("任务详情") { self.host.edit(task) })
        for key in ["owner","status","phase","due","priority","progress","note","blocked"] where key != "blocked" || task.progress < 100 {
            menu.addItem(Choice(host.fieldName(key)) { self.host.quickEdit(task,field:key,from:self,rect:hit.rect) })
        }
        if mode=="free" {
            menu.addItem(.separator())
            menu.addItem(Choice(board.selection.contains(task.id) ? "取消选中":"加入选择") { self.host.toggleSelection(task.id) })
            if groups[id] != nil || board.selection.count>1 {
                menu.addItem(Choice("叠放选项…") {
                    if !self.board.selection.contains(task.id) { self.host.focus(task.id) }
                    self.host.performTool("stack")
                })
            }
        }
        return menu
    }
}

extension KanbanView {
    func cancelAuxiliary() -> Bool {
        if let canvas,canvas.press != nil { canvas.stopGesture(); return true }
        if board.selection.count>1 {
            board.select(nil,reveal:false); lists.forEach { $0.needsDisplay = true }; canvas?.needsDisplay = true
            return true
        }
        return false
    }
    func auxiliaryKey(_ event:NSEvent) -> Bool {
        guard let canvas else { return false }
        let current = selectedCard, code = event.keyCode
        if [120,48].contains(code),let task = current {
            let field = code==120 ? "title":"owner"
            canvas.reveal(task.id)
            let target:Rect?
            switch mode {
            case "list":
                let i = resultIDs.firstIndex(of:task.id)!
                target = canvas.cells(canvas.rowRect(i)).first { $0.0==field }?.1
            case "calendar": target = canvas.calendarItems.first { $0.id==task.id }?.rect
            default:
                let id = canvas.groups.first { $0.value.contains(task.id) && !canvas.expanded.contains($0.key) }?.key ?? task.id
                target = canvas.locations[id].flatMap { CardFace(task,in:$0,field:cardField).areas.first { $0.key==field }?.rect }
            }
            if let target {
                canvas.scrollToVisible(target)
                quickEdit(task,field:field,from:canvas,rect:target)
            }
            return true
        }
        if [123,124,125,126].contains(code) {
            let direction = code==123 || code==126 ? -1:1
            if mode=="free",let task = current {
                let anchor = canvas.groups.first { $0.value.contains(task.id) && !canvas.expanded.contains($0.key) }?.key
                if let anchor,!event.modifierFlags.contains(.option) {
                    canvas.turn(direction>0 ? "next":"prev",anchor); return true
                }
                if event.modifierFlags.contains(.option), let r = canvas.locations[anchor ?? task.id] {
                    let d = event.modifierFlags.contains(.shift) ? 40:10
                    let x = max(0,Int(r.minX)+(code==123 || code==124 ? d*direction:0))
                    let y = max(0,Int(r.minY)+(code==125 || code==126 ? d*direction:0))
                    changeSpace("已调整卡片位置") { $0.positions[String(anchor ?? task.id)] = .init(x:x,y:y) }
                    return true
                }
            }
            let ids = mode=="calendar" ? canvas.calendarItems.map(\.id):resultIDs
            if !ids.isEmpty {
                let index = current.flatMap { ids.firstIndex(of:$0.id) }.map { $0+direction } ?? 0
                focus(ids[max(0,min(index,ids.count-1))])
            }
            return true
        }
        if [36,76,49].contains(code) {
            if !event.isARepeat { edit(event.modifierFlags.contains(.command) ? nil:current) }
            return true
        }
        if code==51 || code==117 {
            if current != nil && !event.isARepeat { app.remove() }
            return true
        }
        return false
    }
}
