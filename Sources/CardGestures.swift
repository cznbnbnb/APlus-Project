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
                    if groups[id] != nil && !expanded.contains(id) && (point.x<r.minX+11 || point.y<r.minY+8) {
                        return (id,nil,"handle",r)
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
            if let warning = board.progressChecks(t).progressConflict { toolTip = warning }
            else if mode=="free",let anchor = hit?.id,groups[anchor] != nil,!expanded.contains(anchor) {
                toolTip = partial(anchor) ? partialHint(anchor):"点张数展开，上下滑动翻看。拖动左侧手柄移动整叠，点风险数定位。"
            } else {
                let name = t.parentId == nil ? t.title:host.cardPhase(t)+" / "+t.title
                toolTip = name+(mode=="calendar" ? " · 单击修改交期，双击查看详情":" · 单击改一项，双击看详情")
            }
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
            } else { manualSelection.removeAll(); board.select(nil,reveal:false); needsDisplay = true }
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
        if let anchor = item.id,mode != "free" || locations[anchor]?.contains(p)==true {
            let id = itemID(anchor)
            if !event.modifierFlags.intersection([.shift,.command]).isEmpty {
                host.toggleSelection(id); return
            }
            host.focus(id,reveal:false)
            if mode=="free" {
                manualSelection = [id]
                if let i = tileIDs.firstIndex(of:anchor) { tileIDs.append(tileIDs.remove(at:i)) }
            }
        } else if item.note != nil {
            manualSelection.removeAll()
            board.select(nil,reveal:false)
        }
        press = (p,item.id,item.note,item.key,item.rect,event.clickCount)
        needsDisplay = true
    }
    func stackTarget(_ p:Point,excluding source:Int) -> Int? {
        guard stackRoot[source]==nil,!noteLocations.values.contains(where:{ $0.contains(p) }) else { return nil }
        for id in tileIDs.reversed() where id != source {
            guard let r = locations[id],r.contains(p) else { continue }
            if let anchor = stackRoot[id],partial(anchor) || expanded.contains(anchor) { return nil }
            return r.insetBy(dx:r.width*0.21,dy:r.height*0.21).contains(p) ? id:nil
        }
        return nil
    }
    private func hoverStack(_ p:Point,source:Int) {
        let target = stackTarget(p,excluding:source)
        if let hover = stackHover,hover.target==target,hypot(p.x-hover.point.x,p.y-hover.point.y)<=9 { return }
        stackTimer?.invalidate(); stackTimer = nil
        stackPreview = nil; stackHover = nil
        guard let target else { return }
        stackHover = (target,p)
        let timer = Timer(timeInterval:0.5,repeats:false) { [weak self] _ in
            guard let self,self.press?.id==source,self.stackHover?.target==target else { return }
            self.stackPreview = target
            self.needsDisplay = true
        }
        stackTimer = timer; RunLoop.main.add(timer,forMode:.common)
    }
    override func mouseDragged(with event:NSEvent) {
        guard let press,mode != "list" else { return }
        let p = convert(event.locationInWindow,from:nil)
        let dx = p.x-press.point.x,dy = p.y-press.point.y
        guard abs(dx)+abs(dy)>5 || dragPoint != nil else { return }
        dragPoint = p
        if mode=="free" {
            if let id = press.id,let ids = groups[id],!expanded.contains(id),let r = locations[id],
               ids.count>1,r.contains(press.point),press.key != "handle",abs(dx)<abs(dy)*0.35,
               let i = ids.firstIndex(of:itemID(id)),let before = host.task(ids[i]) {
                let dir = dy<0 ? 1:-1
                translation = .zero
                if let after = host.task(ids[(i+ids.count+dir)%ids.count]),
                   !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    rolling = (id,before,after,CGFloat(dir),min(1,abs(dy)/r.height))
                }
            } else if let origin = press.id.flatMap({ locations[$0] }) ?? press.note.flatMap({ noteLocations[$0] }) {
                rolling = nil
                if let id=press.id {
                    guard origin.contains(press.point) else { return }
                    if let root=stackRoot[id],partial(root) { return }
                    hoverStack(p,source:id)
                }
                translation = NSSize(width:max(-origin.minX,dx),height:max(-origin.minY,dy))
            }
        }
        needsDisplay = true
    }
    override func mouseUp(with event:NSEvent) {
        guard let down = press else { return }
        defer { if window != nil { host.refreshDay() } }
        let p = convert(event.locationInWindow,from:nil)
        let moved = dragPoint != nil, offset = translation, progress = rolling?.percent ?? 0
        let preview = stackPreview, hover = stackHover
        stopGesture()
        if moved {
            if mode=="calendar",let id = down.id,let i = calendar.firstIndex(where:{ $0.rect.contains(p) }),i<=14,
               let task = host.task(id),task.due != calendar[i].day {
                if host.commit(task,to:task.kanbanLane,fields:["due":calendar[i].day?.description ?? "auto"]),currentIDs.contains(id) {
                    board.flash("已调整目标交期，甘特排期不变。⌘Z 撤销")
                }
            } else if mode=="free", let r = down.id.flatMap({ locations[$0] }) ?? down.note.flatMap({ noteLocations[$0] }) {
                let dy = p.y-down.point.y
                if let anchor = down.id,let ids = groups[anchor],ids.count>1,!expanded.contains(anchor),r.contains(down.point),
                   abs(p.x-down.point.x)<abs(dy)*0.35 && down.key != "handle" {
                    if abs(dy)>27 { turn(dy<0 ? "next":"prev",anchor,from:progress) }
                    return
                }
                if let id=down.id,let root=stackRoot[id],partial(root) {
                    board.flash(partialHint(root))
                    return
                }
                guard offset != .zero else { return }
                let x = Int(round(r.minX+offset.width)),y = Int(round(r.minY+offset.height))
                if let id=down.id {
                    if let target=preview,let hover,hypot(hover.point.x-p.x,hover.point.y-p.y)<=9,
                       stackTarget(p,excluding:id)==target {
                        let count = (groups[target]?.count ?? 1)+1
                        if applyLayout(.stack,ids:[id],to:target,summary:"已叠放 \(count) 张，点张数展开") {
                            expanded.remove(target); front[target] = id
                            refresh(); host.focus(id)
                        }
                    } else if let root=stackRoot[id],expanded.contains(root) {
                        guard !locations.contains(where:{ $0.key != id && $0.value.contains(p) }),
                              !noteLocations.values.contains(where:{ $0.contains(p) }) else {
                            board.flash("拖到空白处松手，即可取出这张卡。")
                            return
                        }
                        separate(id,from:root,at:.init(x:x,y:y))
                    } else {
                        applyLayout(.move,ids:[id],at:.init(x:x,y:y),summary:groups[id]==nil ? "已移动卡片":"已移动整叠")
                    }
                } else if let note=down.note {
                    host.changeSpace("已移动便签") { doc in
                        if let index=doc.notes.firstIndex(where:{ $0.id==note }) {
                            doc.notes[index].x = x; doc.notes[index].y = y
                        }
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
        if ["expand","collapse","prev","next","risk","split","take","filtered"].contains(down.key) { turn(down.key,anchor); return }
        if !["card","handle"].contains(down.key) || down.clicks>1 {
            host.activate(task,field:down.key,from:self,rect:down.rect,double:down.clicks>1)
        }
    }
    override func scrollWheel(with event:NSEvent) {
        if mode=="free",
           let id = target(convert(event.locationInWindow,from:nil))?.id, (groups[id]?.count ?? 0)>1,!expanded.contains(id),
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
        stackTimer?.invalidate(); stackTimer = nil; stackHover = nil; stackPreview = nil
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
            if let root = stackRoot[task.id] {
                if partial(root) {
                    menu.addItem(NSMenuItem(title:partialHint(root),action:nil,keyEquivalent:""))
                } else {
                    menu.addItem(Choice("取出这张") { self.separate(task.id,from:root) })
                    menu.addItem(Choice("拆开整叠") { self.separate(task.id,from:root,whole:true) })
                }
            } else if canStackSelection && manualSelection.contains(task.id) {
                menu.addItem(Choice("叠放这 \(manualSelection.count) 张") { self.stackSelection() })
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
                if let anchor,(canvas.groups[anchor]?.count ?? 0)>1,!event.modifierFlags.contains(.option) {
                    canvas.turn(direction>0 ? "next":"prev",anchor); return true
                }
                if event.modifierFlags.contains(.option), let r = canvas.locations[anchor ?? task.id] {
                    let d = event.modifierFlags.contains(.shift) ? 40:10
                    let x = max(0,Int(r.minX)+(code==123 || code==124 ? d*direction:0))
                    let y = max(0,Int(r.minY)+(code==125 || code==126 ? d*direction:0))
                    if let root=canvas.stackRoot[task.id],canvas.expanded.contains(root) {
                        board.flash("请拖到空白处取出这张卡，或先收起再移动整叠。")
                    } else {
                        canvas.applyLayout(.move,ids:[anchor ?? task.id],at:.init(x:x,y:y),summary:"已调整卡片位置")
                    }
                    return true
                }
            }
            let ids = actionIDs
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
