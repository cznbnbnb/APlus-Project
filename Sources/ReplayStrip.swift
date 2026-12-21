import Cocoa

// Keep just the visible rows and a small margin. Text, icons and cell dividers
// travel together at the display's pixel density; the live document is never cached.
final class ReplayStrip {
    let first:Int
    let end:Int
    let scale:CGFloat
    let dark:Bool
    let chart:CGFloat
    let hasLinks:Bool
    let image:CGImage
    let rect:Rect
    private var ink = [Int:RowInk]()

    init?(_ board:Board,visible:Range<Int>,scale:CGFloat,dark:Bool) {
        let h = board.rowH
        first = max(0,visible.lowerBound-6)
        end = visible.upperBound+6
        self.scale = scale; self.dark = dark; chart = board.chartScroll
        let width = Int(ceil(board.bounds.width*scale))
        let height = Int(ceil((board.body-board.top+CGFloat(end-first)*h)*scale))
        guard let c = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        rect = Rect(x:0,y:board.top,width:CGFloat(width)/scale,height:CGFloat(height)/scale)
        let oldSize = board.bounds.size, scroll = board.scrollY, motion = board.motionGrid
        defer {
            board.motionGrid = motion; board.scrollY = scroll
            board.setBoundsSize(oldSize)
        }
        board.motionGrid = MotionGrid(board.startAxis)
        // Edges span rows. Reserve their label space but don't cut them into
        // row snapshots, or an opening row will tear a passing line in two.
        board.motionGrid?.caching = true
        board.setBoundsSize(NSSize(width:oldSize.width,height:rect.maxY+board.foot+12))
        board.scrollY = CGFloat(first)*h
        let start = min(first,board.rows.count),stop = min(end,board.rows.count)
        c.translateBy(x:0,y:CGFloat(height)); c.scaleBy(x:scale,y:-scale); c.translateBy(x:0,y:-board.top)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:c,flipped:true)
        box(rect,Ink.paper)
        board.routes.removeAll(keepingCapacity:true)
        board.drawGrid(start..<stop)
        hasLinks = !board.routes.isEmpty
        board.routes.removeAll(keepingCapacity:true)
        NSGraphicsContext.restoreGraphicsState()
        guard let result = c.makeImage() else { return nil }
        image = result
    }

    func paint(_ board:Board,area:Rect,range:Range<Int>,liveChart:Bool) {
        let c = NSGraphicsContext.current!.cgContext
        let width = liveChart ? board.tableWidth : rect.width
        let h = board.rowH
        func band(_ start:CGFloat,_ stop:CGFloat,_ delta:CGFloat) {
            if stop<=area.minY || start>=area.maxY || start>=stop { return }
            c.saveGState()
            let y = round(start*scale)/scale, high = round(stop*scale)/scale
            c.clip(to:Rect(x:0,y:y,width:width,height:high-y))
            c.translateBy(x:0,y:rect.maxY+round(delta*scale)/scale)
            c.scaleBy(x:1,y:-1)
            c.interpolationQuality = .none
            c.draw(image,in:Rect(origin:.zero,size:rect.size))
            c.restoreGState()
        }
        if area.minY<board.body { band(board.top,board.body,0) }
        c.saveGState(); defer { c.restoreGState() }
        c.clip(to:Rect(x:0,y:board.body,width:width,height:board.bodyH))
        let anchor = CGFloat(first)*h-board.scrollY
        guard let motion = board.motionGrid,!motion.positions.isEmpty else {
            band(board.body,area.maxY,anchor)
            return
        }
        var start = board.body+CGFloat(range.lowerBound)*h-board.scrollY
        var delta = anchor
        for i in range {
            let natural = board.body+CGFloat(i-first)*h
            let current = board.y(i)
            let shift = current-natural
            if motion.concealed.contains(i) {
                band(start,natural+delta,delta)
                start = .infinity
            } else if abs(shift-delta)>0.01 || !start.isFinite {
                band(start,natural+delta,delta)
                start = current; delta = shift
            }
        }
        band(start,board.body+CGFloat(range.upperBound-first)*h+delta,delta)
        if range.upperBound == board.rows.count {
            let y = board.y(range.upperBound)
            band(y,area.maxY,y-board.body-CGFloat(range.upperBound-first)*h)
        }
    }

    // A strip owns its samples, including their exact theme, zoom and scroll.
    // Reuse them across edits to several columns and across seeks.
    func lettering(_ row:Int,board:Board,id:Int) -> RowInk? {
        if let sample = ink[row] { return sample }
        guard row>=first,row<end else { return nil }
        let y = board.body-board.top+CGFloat(row-first)*board.rowH
        let top = round(y*scale),bottom = round((y+board.rowH)*scale)
        let area = Rect(x:0,y:top,width:rect.width*scale,height:bottom-top)
        guard let source = image.cropping(to:area) else { return nil }
        ink[row] = RowInk(image:source,size:NSSize(width:rect.width,height:board.rowH),id:id,dark:dark)
        return ink[row]
    }

    func cell(_ r:Rect,row:Int,board:Board,offset:CGFloat,alpha:CGFloat) {
        let c = NSGraphicsContext.current!.cgContext
        c.saveGState(); defer { c.restoreGState() }
        let shift = r.minY-board.body-CGFloat(row-first)*board.rowH+offset
        c.clip(to:r.intersection(r.offsetBy(dx:0,dy:offset)))
        c.setAlpha(alpha)
        c.translateBy(x:0,y:rect.maxY+round(shift*scale)/scale)
        c.scaleBy(x:1,y:-1)
        c.draw(image,in:Rect(origin:.zero,size:rect.size))
    }
}
