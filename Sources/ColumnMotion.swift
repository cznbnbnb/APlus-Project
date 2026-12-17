import Cocoa

// A drag only previews a boundary. Update the layout once, on mouse-up.
final class ColumnMotion {
    let column:Column
    let origin:Point
    let originalScroll:CGFloat
    var timer:Timer?
    var moving:Bool { timer != nil }
    init(_ column:Column,at point:Point,scroll:CGFloat) {
        self.column = column; origin = point; originalScroll = scroll
    }
    deinit { timer?.invalidate() }
}

extension Board {
    var movingHeader:Bool {
        if case .header = drag { return true }
        return false
    }
    var defaultOrder:[Column] { Column.allCases.filter { columns.contains($0) } }

    // Keep width, active cell, selected rows and the other view independent of column order.
    func setColumns(_ order:[Column],show:Column? = nil,previousX:CGFloat? = nil) {
        guard order != columns else { return }
        if order.count == columns.count && app.trial == nil && localLayout == nil {
            app.past.append(Planner.EditState(plan:plan,position:nil,columnView:prefs.view,columnOffset:previousX ?? scrollX))
            if app.past.count > 80 { app.past.removeFirst() }
            app.future.removeAll()
        }
        prefs.columns = order
        if !order.contains(column) { column = .title }
        if let show { revealColumn(show) }
        else if selected != nil { revealColumn(column) }
        needsLayout = true; clamp(); saveLayout(); app.rememberSession()
    }

    func beginMovingColumn(_ motion:ColumnMotion) {
        guard !motion.moving,abs(dragPoint.x-motion.origin.x) >= 4 else { return }
        NSCursor.closedHand.set()
        let timer = Timer(timeInterval:1/30,repeats:true) { [weak self] timer in
            guard let self,self.movingHeader else { timer.invalidate(); return }
            let p = self.dragPoint
            guard self.columnSlot(at:p) != nil,self.maxX > 0 else { return }
            let edge = min(34,self.fieldWidth/3)
            let delta = max(0,p.x-self.tableWidth+edge)-max(0,self.frozen+edge-max(p.x,self.frozen))
            let x = min(self.maxX,max(0,self.scrollX+round(delta*0.42)))
            if x != self.scrollX { self.scrollX = x; self.clamp() }
        }
        motion.timer = timer
        RunLoop.main.add(timer,forMode:.common)
    }

    // Hit-test against the original columns. A drop at a neighbour's centre
    // crosses it in the direction of travel, even for columns of unequal width.
    func columnSlot(at p:Point) -> Int? {
        guard case .header(let motion) = drag,motion.moving,p.x >= 0,p.x <= tableWidth,
              p.y >= top-14,p.y < body+rowH*1.5 else { return nil }
        if p.x <= width(.id) { return 1 }
        if pinsTitle && p.x < frozen { return p.x <= colX(.title)+width(.title)/2 ? 1:2 }
        for index in scrollingColumns.indices {
            let c = columns[index], mid = colX(c)+width(c)/2
            if p.x < mid || (p.x == mid && p.x < motion.origin.x) { return index }
        }
        return columns.count
    }

    func dropColumn(_ motion:ColumnMotion,at p:Point) {
        let slot = columnSlot(at:p)
        motion.timer?.invalidate(); drag = nil
        if !motion.moving,controlAt(motion.origin)?.0 == "toggleCompleted",controlAt(p)?.0 == "toggleCompleted" {
            app.command("toggleCompleted"); return
        }
        guard let slot,let start = columns.firstIndex(of:motion.column),slot != start,slot != start+1 else {
            scrollX = motion.originalScroll; clamp(); return
        }
        var order = columns
        order.remove(at:start)
        order.insert(motion.column,at:slot > start ? slot-1:slot)
        setColumns(order,show:motion.column,previousX:motion.originalScroll)
    }

    func drawColumnMotion(_ motion:ColumnMotion) {
        let c = motion.column, left = isFrozen(c) ? width(.id):frozen
        let band = Rect(x:colX(c),y:top,width:width(c),height:body+bodyH-top)
            .intersection(Rect(x:left,y:top,width:tableWidth-left,height:body+bodyH-top))
        if !band.isEmpty { box(band,Ink.blue.withAlphaComponent(0.09)) }
        let slot = columnSlot(at:dragPoint)
        if let slot {
            let next = slot == columns.count ? colX(columns.last!)+width(columns.last!):colX(columns[slot])
            let x = min(tableWidth-2,slot == 1 ? width(.id):max(frozen,next))
            box(Rect(x:x-1.5,y:top+3,width:3,height:body+bodyH-top-3),Ink.blue,1.5)
            box(Rect(x:x-4,y:top+1,width:8,height:8),Ink.blue,4)
        }
        let w = CGFloat(c.label.count*13+36)
        let chip = Rect(x:max(4,min(tableWidth-w-4,dragPoint.x-w/2)),y:top-31,width:w,height:26)
        box(chip,slot == nil ? Ink.sub:Ink.primary,7)
        icon(slot == nil ? "xmark":"arrow.left.and.right",chip.minX+14,chip.midY,11,.white)
        label(c.label,Rect(x:chip.minX+26,y:chip.minY,width:w-28,height:26),12,.white,.medium)
    }
}
