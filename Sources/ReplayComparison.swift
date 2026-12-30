import Cocoa

extension ReplayAction {
    var ink:NSColor {
        switch self {
        case .add: return Ink.blue
        case .remove: return Ink.amber
        case .finish: return Ink.done
        case .move: return Ink.replayMove
        case .edit: return Ink.replayEdit
        case .project: return Ink.sub
        case .cascade: return Ink.replayCascade
        }
    }
    var textInk:NSColor { self == .remove ? Ink.amberText:ink }
}

extension ReplayItem {
    var accent:NSColor {
        if direction != 0 { return direction > 0 ? Ink.risk:Ink.done }
        return rescheduled ? Ink.blue:action.ink
    }
    var context:String {
        let type = milestone ? "里程碑  ·  ":""
        return type+location
    }
}

// A row is a short index into the comparison, never a preview of a whole note.
final class ReplayRowView:NSTableCellView {
    var change:ReplayItem!
    var step = ""
    override var isFlipped:Bool { true }
    override var backgroundStyle:NSView.BackgroundStyle { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect:NSRect) {
        let item = change!, mid = bounds.midY,w = bounds.width
        let active = (superview as? NSTableRowView)?.isSelected ?? (backgroundStyle == .emphasized)
        box(bounds,active ? Ink.focus:Ink.paper)
        if active { box(Rect(x:0,y:mid-16,width:3,height:32),Ink.blue,1.5) }
        let pill = Rect(x:14,y:mid-10,width:41,height:20)
        let color = item.action.ink
        box(pill,color.withAlphaComponent(0.1),6)
        label(item.action.rawValue,pill,11.5,item.action.textInk,.medium,.center)
        let left:CGFloat = 66
        let titleX = left+(item.milestone ? 15:0)
        if item.milestone { diamond(left+5,mid-10,4.5,Ink.amber) }
        label(item.name,Rect(x:titleX,y:mid-22,width:w-titleX-21,height:23),13,Ink.text,.semibold)
        label(step+item.brief,Rect(x:left,y:mid+1,width:w-left-22,height:20),11.8,
              item.rescheduled ? item.accent:Ink.sub,item.rescheduled ? .medium:.regular)
        box(Rect(x:14,y:bounds.maxY-1,width:w-28,height:1),Ink.grid)
    }
}

// Text is selectable and measured at the actual pane width. The two values
// always share a row, including when one wraps over multiple paragraphs.
final class ReplayComparison:NSView {
    private let heading = NSTextField(wrappingLabelWithString:"")
    private var cells = [(field:ReplayField,left:NSTextField,right:NSTextField)]()
    private var change:ReplayItem?
    private var header:CGFloat = 0
    private var lines = [Rect]()
    private var trace = [(title:NSTextField,value:NSTextField,active:Bool)]()
    private var traceTitle = ""
    private var traceY:CGFloat = 0
    private var versions = ("","")
    private var labelWidth:CGFloat { bounds.width < 505 ? 70:92 }
    private var inset:CGFloat { bounds.width < 505 ? 12:20 }
    private var columnWidth:CGFloat { floor((bounds.width-inset*2-labelWidth)/2) }
    override var isFlipped:Bool { true }

    func show(_ item:ReplayItem,from:Int,to:Int,width:CGFloat,chain:[ReplayItem],history:[(Revision,ReplayItem)]) {
        change = item
        versions = ("修改前  ·  V\(from)","修改后  ·  V\(to)")
        heading.stringValue = item.name
        heading.font = .systemFont(ofSize:16,weight:.semibold)
        heading.textColor = Ink.text
        heading.isSelectable = true
        heading.lineBreakMode = .byCharWrapping
        if heading.superview == nil { addSubview(heading) }
        cells.forEach { $0.left.removeFromSuperview(); $0.right.removeFromSuperview() }
        cells.removeAll(keepingCapacity:true)
        trace.forEach { $0.title.removeFromSuperview(); $0.value.removeFromSuperview() }
        trace.removeAll(keepingCapacity:true)
        func step(_ title:String,_ text:String,_ active:Bool) {
            let name = NSTextField(wrappingLabelWithString:title),value = NSTextField(wrappingLabelWithString:text)
            name.font = .systemFont(ofSize:13,weight:.medium)
            name.textColor = active ? Ink.blue:Ink.text
            value.font = .monospacedDigitSystemFont(ofSize:12,weight:.regular)
            value.textColor = Ink.sub
            for field in [name,value] {
                field.lineBreakMode = .byCharWrapping; field.isSelectable = true; addSubview(field)
            }
            trace.append((name,value,active))
        }
        if history.count > 1 {
            traceTitle = "这项任务的修改过程"
            for (version,entry) in history {
                let date = entry.dates.last(where:\.changed)
                let detail = date.map { $0.name+"  "+$0.comparison } ?? entry.brief
                step("V\(version.number)  ·  \(version.author)  ·  "+entry.action.rawValue,detail,false)
            }
        } else if chain.count > 1 {
            traceTitle = "排期联动"
            for entry in chain {
                let field = entry.fields.first { ["工期","最早开始","前置"].contains($0.name) }
                    ?? entry.dates.last(where:\.changed)
                let detail = field.map { $0.name+"  "+$0.comparison } ?? entry.brief
                step(entry.name,detail,entry.id == item.id)
            }
        }
        for field in item.dates+item.fields {
            let left = NSTextField(wrappingLabelWithString:"")
            let right = NSTextField(wrappingLabelWithString:"")
            for (cell,value) in [(left,field.before),(right,field.after)] {
                let current = cell === right
                let date = ["开始","结束","里程碑日","目标日","最早开始","实际完工"].contains(field.name)
                let primary = current && field.changed && !value.isEmpty
                let color:NSColor = value.isEmpty ? Ink.faint:primary ? (date && item.dates.contains(where:{ $0.name==field.name }) ? item.accent:Ink.text):Ink.sub
                let style = NSMutableParagraphStyle()
                style.lineSpacing = 3
                style.lineBreakMode = .byCharWrapping
                let font:NSFont = date ? .monospacedDigitSystemFont(ofSize:12.5,weight:primary ? .semibold:.regular)
                                       : .systemFont(ofSize:13,weight:primary && value.count<35 ? .medium:.regular)
                let text = NSMutableAttributedString(string:value.isEmpty ? "—":value,attributes:[
                    .foregroundColor:color,.font:font,.paragraphStyle:style
                ])
                // Emphasize the changed passage rather than painting a whole paragraph.
                if field.changed && !field.before.isEmpty && !field.after.isEmpty &&
                    (field.name == "描述" || field.name == "名称") {
                    let start = zip(field.before,field.after).prefix(while:==).count
                    let tail = zip(field.before.dropFirst(start).reversed(),field.after.dropFirst(start).reversed()).prefix(while:==).count
                    if start+tail>0 && start+tail<value.count {
                        let range = value.index(value.startIndex,offsetBy:start)..<value.index(value.endIndex,offsetBy:-tail)
                        text.addAttribute(.backgroundColor,value:current ? Ink.mint:Ink.sand,range:NSRange(range,in:value))
                    }
                }
                cell.attributedStringValue = text
                cell.isSelectable = true
                cell.lineBreakMode = .byCharWrapping
                cell.setAccessibilityLabel((current ? "修改后":"修改前")+field.name)
                addSubview(cell)
            }
            cells.append((field,left,right))
        }
        arrange(width,force:true)
    }

    func arrange(_ width:CGFloat,force:Bool = false) {
        guard width>0,force || width != frame.width else { return }
        frame.size.width = width
        let x = inset+labelWidth, w = max(60,columnWidth-16)
        func place(_ field:NSTextField,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat) -> CGFloat {
            let size = NSSize(width:w,height:CGFloat.greatestFiniteMagnitude)
            let h = ceil(field.cell!.cellSize(forBounds:Rect(origin:.zero,size:size)).height)+2
            field.frame = Rect(x:x,y:y,width:w,height:h)
            return h
        }
        header = 5+place(heading,inset-2,5,width-2*inset)+13
        var y = header+32
        lines.removeAll(keepingCapacity:true)
        for cell in cells {
            let before = place(cell.left,x+8,y+10,w)
            let after = place(cell.right,x+columnWidth+8,y+10,w)
            let label = (cell.field.name as NSString).boundingRect(with:NSSize(width:labelWidth-8,height:10000),
                options:.usesLineFragmentOrigin,attributes:[.font:NSFont.systemFont(ofSize:12,weight:.medium)])
            let h = max(38,ceil(label.height)+21,20+max(before,after))
            lines.append(Rect(x:inset,y:y,width:width-2*inset,height:h))
            y += h
        }
        if !trace.isEmpty {
            traceY = y+20; y = traceY+32
            for row in trace {
                let left = inset+24,space = width-left-inset-2
                y += place(row.title,left,y,space)+1
                y += place(row.value,left,y,space)+14
            }
        }
        frame.size.height = y+16
        needsDisplay = true
    }

    override func draw(_ dirtyRect:Rect) {
        guard let change else { return }
        let x = inset+labelWidth,w = columnWidth
        box(Rect(x:inset,y:header,width:bounds.width-2*inset,height:32),Ink.stage,6)
        for (value,left,color) in [("对比项",inset+6,Ink.sub),(versions.0,x+10,Ink.sub),(versions.1,x+w+10,Ink.blue)] {
            label(value,Rect(x:left,y:header,width:left<x ? labelWidth-8:w-14,height:32),12,color,.semibold)
        }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byCharWrapping
        for (index,r) in lines.enumerated() where r.intersects(dirtyRect) {
            let field = cells[index].field
            if field.changed && index<change.dates.count {
                let accent = change.action == .remove ? Ink.risk:change.accent
                let origin = change.action == .remove ? x:x+w
                box(Rect(x:origin+2,y:r.minY+3,width:w-4,height:r.height-6),accent.withAlphaComponent(0.08),5)
            }
            (field.name as NSString).draw(in:Rect(x:r.minX+6,y:r.minY+11,width:labelWidth-8,height:r.height-12),
                withAttributes:[.font:NSFont.systemFont(ofSize:12,weight:.medium),.foregroundColor:Ink.sub,.paragraphStyle:style])
            box(Rect(x:r.minX,y:r.maxY-1,width:r.width,height:1),Ink.grid)
        }
        if let first = trace.first,let last = trace.last {
            label(traceTitle,Rect(x:inset,y:traceY,width:bounds.width-2*inset,height:21),13,Ink.text,.semibold)
            let x = inset+7,y = first.title.frame.minY+8
            box(Rect(x:x,y:y,width:1,height:last.title.frame.minY+8-y),Ink.rule)
            for node in trace {
                let top = node.title.frame.minY+8
                let r = Rect(x:x-4,y:top-4,width:9,height:9)
                box(r,node.active ? Ink.blue:Ink.line,4.5)
                if !node.active { box(r.insetBy(dx:2,dy:2),Ink.paper,2.5) }
            }
        }
    }
}

// A real hit area spanning the whole pane, independent of the thin painted rule.
final class ReplayDivider:NSView {
    var move:((CGFloat?)->Void)?
    private var grab:CGFloat?
    override var isFlipped:Bool { true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.resizeLeftRight) }
    override func mouseDown(with event:NSEvent) {
        if event.clickCount == 2 { move?(nil); return }
        grab = convert(event.locationInWindow,from:nil).x-bounds.midX
        move?(frame.midX)
        needsDisplay = true
    }
    override func mouseDragged(with event:NSEvent) {
        guard let grab,let superview else { return }
        move?(superview.convert(event.locationInWindow,from:nil).x-grab)
    }
    override func mouseUp(with event:NSEvent) { grab = nil; needsDisplay = true }
    override func accessibilityPerformIncrement() -> Bool { move?(frame.midX+32); return true }
    override func accessibilityPerformDecrement() -> Bool { move?(frame.midX-32); return true }
    override func draw(_ dirtyRect:Rect) {
        let x = bounds.midX
        box(Rect(x:x-1,y:0,width:grab == nil ? 1:2,height:bounds.height),grab == nil ? Ink.split:Ink.blue)
        box(Rect(x:x-4,y:10,width:8,height:23),grab == nil ? Ink.line:Ink.blue,4)
        for i in 0..<3 { box(Rect(x:x-1,y:16+CGFloat(i*5),width:2,height:2),Ink.paper,1) }
    }
}
