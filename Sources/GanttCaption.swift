import Cocoa

extension Board {
    var captionMode:Set<GanttField> {
        labelPicker?.selection ?? prefs.visibleCaptions
    }
}

extension Span {
    var ganttDates:String {
        if start == end { return start.short }
        if start.components.year != end.components.year {
            return start.description.replacingOccurrences(of:"-",with:"/")+"–"+end.description.replacingOccurrences(of:"-",with:"/")
        }
        return start.short+"–"+end.short
    }
}

extension Task {
    var ganttTitle:String {
        title.replacingOccurrences(of:"\n",with:" ").replacingOccurrences(of:"\r",with:" ")
    }
    func ganttDetails(_ fields:Set<GanttField>,dates:@autoclosure () -> String) -> [String] {
        var result = [String]()
        if fields.contains(.duration) { result.append(duration == 0 ? "里程碑":"\(duration) 天") }
        if fields.contains(.dates) { result.append(dates()) }
        if fields.contains(.owner) && !owner.isEmpty { result.append(owner.replacingOccurrences(of:"\n",with:" ")) }
        if fields.contains(.progress) { result.append(progressText) }
        if fields.contains(.status) { result.append(blocked == nil ? status:"受阻") }
        return result
    }
    func ganttCaption(_ fields:Set<GanttField>,dates:String) -> String {
        let details = ganttDetails(fields,dates:dates).joined(separator:"  ·  ")
        guard fields.contains(.title) else { return details }
        return details.isEmpty ? ganttTitle:ganttTitle+"   "+details
    }
}

extension Board {
    func onCaption(_ id:Int,_ point:Point) -> Bool {
        chartLabels[id]?.contains(point) == true || chartDetails[id]?.contains(point) == true
    }

    func captionDetails(_ task:Task,mode:Set<GanttField>) -> [String] {
        var parts = task.ganttDetails(mode,dates:displayedSchedule.dates[task.id]!.ganttDates)
        if mode.contains(.status),task.blocked == nil,!parts.isEmpty { parts[parts.count-1] = plan.statusText(task) }
        return parts
    }

    func drawBarName(_ task:Task,in bar:Rect,mode:Set<GanttField>,reserved:ClosedRange<CGFloat>?,crossings:[CGFloat]) {
        let left = split+4, right = split+chartWidth-4
        guard !mode.isEmpty,bar.maxX>split,bar.minX<split+chartWidth else { return }
        let span = displayedSchedule.dates[task.id]!
        let old = motionGrid?.oldCaptions[task.id]
        let phase = Motion.unit((motionGrid?.time ?? 1)-(motionGrid?.delay[task.id] ?? 0),0.09,0.75)
        let name = (phase<0.5 ? old?.title:nil) ?? (mode.contains(.title) ? task.ganttTitle : "")
        var parts = (phase<0.5 ? old?.details:nil) ?? captionDetails(task,mode:mode)
        var detail = parts.joined(separator:"  ·  ")
        guard !name.isEmpty || !detail.isEmpty else { return }
        let nameFont = NSFont.systemFont(ofSize:11.5,weight:.medium)
        var detailFont = NSFont.monospacedDigitSystemFont(ofSize:10.5,weight:.regular)
        let nw = name.isEmpty ? 0:ceil((name as NSString).size(withAttributes:[.font:nameFont]).width)+1
        var dw = detail.isEmpty ? 0:ceil((detail as NSString).size(withAttributes:[.font:detailFont]).width)+1
        var gap:CGFloat = nw>0 && dw>0 ? 7:0

        // Markers split usable space. Keep the two hit areas separate when the detail sits across the bar.
        // A crossing inside this task's bar is already covered by its fill.
        var markers = crossings.filter { $0 < bar.minX || $0 > bar.maxX }
        markers += [task.due,displayedSchedule.forecast[task.id]].compactMap { $0 }.map { x($0)+unit/2 }
        if selected == task.id && task.duration>0 && task.actual == nil {
            markers.append(progressHandle(bar,task.progress).x)
        }
        markers.sort()
        var slots = [Rect]()
        func reserve(_ low:CGFloat,_ high:CGFloat) {
            let first = slots.count
            var a = ceil(max(left,low))
            let b = floor(min(right,high))
            for mark in markers where mark+6>a && mark-6<b {
                let end = floor(mark-6)
                if end>a { slots.append(Rect(x:a,y:bar.midY-8,width:end-a,height:16)) }
                a = ceil(mark+6)
            }
            if b>a { slots.append(Rect(x:a,y:bar.midY-8,width:b-a,height:16)) }
            if high<=bar.minX { slots[first...].reverse() }
        }
        var insideEdge = bar.maxX
        if task.duration>0 {
            // Decide inside/outside using the matching endpoint, not the
            // in-flight width. Otherwise a half-written label jumps slots.
            if old != nil,let prior = motionGrid?.earlier[task.id] {
                let target = phase<0.5 ? prior:span
                insideEdge = bar.minX+max(3,x(target.end+1)-x(target.start)-2*min(2,unit*0.1))
            }
            reserve(bar.minX+7,insideEdge-7)
        }
        let after = (reserved?.upperBound ?? bar.maxX)+5
        var before = (reserved?.lowerBound ?? bar.minX)-5
        // Leave the first half of a delayed FS link clickable, with room for the label beside the bar.
        let margin = linkHandle(bar,end:true).x-bar.maxX+5
        let waits = task.links.lazy.filter { $0.type == .FS && $0.lag>0 }
        if let last = waits.compactMap({ self.displayedSchedule.dates[$0.id]?.end }).max() {
            let start = max(left,x(last+1))
            if start<bar.minX {
                reserve((start+bar.minX)/2,min(before,bar.minX-margin))
                before = min(before,start-5)
            }
        }
        if after<=bar.maxX+26 { reserve(max(after,bar.maxX+margin),right) }
        if before>=bar.minX-26 { reserve(left,min(before,bar.minX-margin)) }
        func placed(_ slot:Rect,_ w:CGFloat) -> Rect {
            let width = min(w,slot.width)
            return Rect(x:slot.maxX<=bar.minX ? slot.maxX-width:slot.minX,y:slot.minY,width:width,height:slot.height)
        }
        // Try the nearby slots with a short range before looking beyond a connector.
        if mode.contains(.dates) && parts.count == 1 && span.start != span.end,let widest = slots.max(by:{ $0.width<$1.width }),widest.width<nw+gap+dw {
            let a = span.start.components, b = span.end.components
            let compact:String
            if a.year != b.year {
                compact = String(format:"%02d/%d/%d–%02d/%d/%d",a.year!%100,a.month!,a.day!,b.year!%100,b.month!,b.day!)
            } else if a.month == b.month {
                compact = "\(a.month!)/\(a.day!)–\(b.day!)"
            } else { compact = "\(a.month!)/\(a.day!)–\(b.month!)/\(b.day!)" }
            let compactFont = NSFont.systemFont(ofSize:10)
            let width = ceil((compact as NSString).size(withAttributes:[.font:compactFont]).width)+1
            if width<dw && (nw+gap+width<=widest.width || !slots.contains(where:{ $0 != widest && $0.width>=dw })) {
                detail = compact; dw = width; detailFont = compactFont
                if nw+gap+dw>widest.width && nw+4+dw<=widest.width { gap = 4 }
            }
        }
        let near = slots
        if after>bar.maxX+26 { reserve(after,right) }
        if before<bar.minX-26 { reserve(left,before) }
        guard let widest = slots.max(by:{ $0.width<$1.width }) else { return }
        // In tight spaces keep the title and the first complete details before shortening a title.
        while parts.count>1 && nw+gap+dw>widest.width &&
              !slots.contains(where:{ s in s.width>=nw && slots.contains { $0 != s && $0.width>=dw } }) {
            parts.removeLast()
            detail = parts.joined(separator:"  ·  ")
            dw = ceil((detail as NSString).size(withAttributes:[.font:detailFont]).width)+1
        }
        let total = nw+gap+dw
        var titleFrame = Rect.zero, detailFrame = Rect.zero
        if nw>0 && dw>0 && near.count<slots.count && !near.contains(where:{ $0.width>=total }),
           let nameSlot = near.first(where:{ s in s.width>=nw && slots.contains { $0 != s && $0.width>=dw } }),
           let detailSlot = slots.first(where:{ $0 != nameSlot && $0.width>=dw }) {
            titleFrame = placed(nameSlot,nw); detailFrame = placed(detailSlot,dw)
        } else if let slot = slots.first(where:{ $0.width>=total }) {
            let block = placed(slot,total)
            titleFrame = Rect(x:block.minX,y:block.minY,width:nw,height:16)
            detailFrame = Rect(x:block.maxX-dw,y:block.minY,width:dw,height:16)
        } else if nw>0 && dw>0 {
            let separate = slots.filter { $0.width>=dw }
            if let nameSlot = slots.first(where:{ s in s.width>=nw && separate.contains(where:{ $0 != s }) }),
               let detailSlot = separate.first(where:{ $0 != nameSlot }) {
                titleFrame = placed(nameSlot,nw); detailFrame = placed(detailSlot,dw)
            } else if let other = separate.first(where:{ $0 != widest }) {
                titleFrame = placed(widest,nw); detailFrame = placed(other,dw)
            } else if widest.width>=dw,let nameSlot = slots.filter({ $0 != widest }).max(by:{ $0.width<$1.width }),
                      nameSlot.width>=26 && nameSlot.width>widest.width-dw-gap {
                titleFrame = placed(nameSlot,nw); detailFrame = placed(widest,dw)
            } else if widest.width>=dw+gap+26 {
                titleFrame = Rect(x:widest.minX,y:widest.minY,width:widest.width-dw-gap,height:16)
                detailFrame = Rect(x:widest.maxX-dw,y:widest.minY,width:dw,height:16)
            } else {
                titleFrame = placed(widest,nw)
            }
        } else if nw>0 { titleFrame = placed(widest,nw) }
        else if mode.contains(.owner) && detail == task.owner { detailFrame = placed(widest,dw) }

        func paint(_ text:String,_ rect:Rect,_ font:NSFont,_ color:NSColor,changing:Bool) {
            let inside = rect.minX>=bar.minX && rect.maxX<=insideEdge
            let height = ceil((text as NSString).size(withAttributes:[.font:font]).height)
            let origin = Point(x:rect.minX,y:round(rect.midY-height/2))
            if !inside {
                let background = selection.contains(task.id) ? Ink.focus:Ink.paper
                let opacity = changing ? Motion.ease(abs(phase-0.5),0,0.20):1
                box(rect.insetBy(dx:-2,dy:0),background.withAlphaComponent(0.95*opacity),3)
            }
            func letters() {
                (text as NSString).draw(at:origin,withAttributes:[.font:font,.foregroundColor:inside ? Ink.text:color])
                let progress = motionGrid?.progress[task.id] ?? CGFloat(task.progress)
                if inside && progress>0 {
                    let filled = Rect(x:bar.minX,y:rect.minY,width:bar.width*progress/100,height:rect.height)
                    clipped(filled) {
                        (text as NSString).draw(at:origin,withAttributes:[.font:font,.foregroundColor:NSColor.white])
                    }
                }
            }
            clipped(rect) {
                if changing,phase>0,phase<1 {
                    RowInk.caption(rect,id:task.id,phase:phase,draw:letters)
                } else { letters() }
            }
        }
        func fitted(_ text:String,_ width:CGFloat,_ font:NSFont) -> String {
            // Never leave half a Han character or a cut emoji at the viewport edge.
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:[.font:font]))
            let end = CTLineGetStringIndexForPosition(line,Point(x:width,y:0))
            guard end>0 else { return "" }
            let source = text as NSString
            let range = source.rangeOfComposedCharacterSequences(for:NSRange(location:0,length:end))
            var visible = source.substring(with:range)
            while !visible.isEmpty && (visible as NSString).size(withAttributes:[.font:font]).width>width {
                visible.removeLast()
            }
            return visible
        }
        if titleFrame.width>0 {
            let visible = titleFrame.width<nw ? fitted(name,titleFrame.width,nameFont):name
            if !visible.isEmpty {
                chartLabels[task.id] = titleFrame
                let relocating = old != nil && motionGrid?.earlier[task.id] != nil
                paint(visible,titleFrame,nameFont,Ink.text,changing:old?.title != nil || relocating)
            }
        }
        if detailFrame.width>0 {
            let visible = detailFrame.width<dw ? fitted(detail,detailFrame.width,detailFont):detail
            if !visible.isEmpty {
                chartDetails[task.id] = detailFrame
                paint(visible,detailFrame,detailFont,Ink.sub,changing:old != nil)
            }
        }
    }
}
