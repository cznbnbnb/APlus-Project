import Cocoa

extension NSColor {
    convenience init(_ hex:Int, _ alpha:CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 255)/255, green: CGFloat((hex >> 8) & 255)/255, blue: CGFloat(hex & 255)/255, alpha:alpha)
    }
}
enum Ink {
    static func pair(_ light:Int,_ dark:Int) -> NSColor {
        NSColor(name:nil) { appearance in
            NSColor(appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? dark : light)
        }
    }
    static let paper = pair(0xFFFFFF,0x1C1F24), rail = pair(0xF4F6FA,0x23262C)
    static let text = pair(0x1B293D,0xECF0F7), sub = pair(0x56667E,0xB6C0D1), faint = pair(0x77869D,0x93A2B9)
    static let rule = pair(0xE2E7EF,0x393F49), grid = pair(0xEBEFF5,0x303640), head = pair(0xF8F9FC,0x262B32)
    static let blue = pair(0x315FE4,0x8BB0FF), focus = pair(0xEBF2FF,0x283D5E), bar = pair(0x749BF9,0x648EEE)
    static let done = pair(0x0F937D,0x52C9AD), orange = pair(0xEB9425,0xFBB657), today = pair(0xE8554D,0xE06155)
    static let stage = pair(0xF2F5FA,0x2C3139), off = pair(0xF6F8FC,0x22272F), line = pair(0x8B9AB3,0x6B7B96)
    static let primary = pair(0x315FE4,0x345FCC), disabled = pair(0xC2CAD6,0x586478)
    static let warn = pair(0x995D12,0xFFC270), sand = pair(0xFFF3E1,0x453522), mint = pair(0xE4F7F2,0x1E3B37)
    static let risk = pair(0xC53E43,0xFF8484), changed = pair(0xFFF1DB,0x463B2C)
    static let mutedBar = pair(0xBED2FF,0x395484), summary = pair(0x394C6B,0xC8D5E8)
    static let connector = pair(0x427AC1,0x78B5F5), criticalLink = pair(0xD5575E,0xF48387)
    static let amber = pair(0xE49A17,0xF9B84D), amberText = pair(0x95540C,0xFFCB79)
    static let replayEdit = pair(0x7844C3,0xC8A5FF), replayMove = pair(0xBC4870,0xFF9AC0)
    static let replayCascade = pair(0x137894,0x75D2EC)
    static let replayDeletion = pair(0xFFF0AF,0x53461D)
    static let todayFill = pair(0xFFCA65,0xF4B74F), onToday = NSColor(0x513100)
    static let plannedBar = pair(0xB8D0FF,0x385788), nearBar = pair(0x87B3FF,0x416CA4)
    // Reuse a single horizontal fade at any row height.
    static let todayTint = NSImage(size:NSSize(width:325,height:2),flipped:false) { rect in
        NSGradient(starting:amber.withAlphaComponent(0.18),ending:amber.withAlphaComponent(0))?.draw(in:rect,angle:0)
        return true
    }
    static let tabRail = pair(0xE9EFF8,0x14171D)
    static let chartGrid = pair(0xE8EDF4,0x343A44)
    static let split = pair(0xCBD3E1,0x4B5568), offKey = pair(0xDFE5EF,0x3D4858)
}
typealias Rect = NSRect
typealias Point = NSPoint
func box(_ rect:Rect,_ color:NSColor,_ radius:CGFloat = 0) {
    // CGRect.width and height standardize negative dimensions, which can paint into a neighbor.
    guard rect.size.width > 0 && rect.size.height > 0 else { return }
    color.setFill()
    if radius > 0 { NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius).fill() } else { rect.fill() }
}
func stroke(_ points:[Point],_ color:NSColor,_ width:CGFloat = 1) {
    guard let first = points.first else { return }
    let p = NSBezierPath()
    p.move(to:first)
    for pt in points.dropFirst() { p.line(to:pt) }
    p.lineWidth = width; p.lineJoinStyle = .round; p.lineCapStyle = .round
    color.setStroke(); p.stroke()
}
func line(_ x:CGFloat,_ y:CGFloat,_ xx:CGFloat,_ yy:CGFloat,_ c:NSColor,_ w:CGFloat = 1) {
    stroke([Point(x:x,y:y),Point(x:xx,y:yy)],c,w)
}
func polygon(_ pts:[Point],_ c:NSColor) {
    guard let first = pts.first else { return }
    let path = NSBezierPath(); path.move(to:first)
    for pt in pts.dropFirst() { path.line(to:pt) }
    path.close(); c.setFill(); path.fill()
}
func diamond(_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:NSColor) {
    polygon([Point(x:x,y:y-size),Point(x:x+size,y:y),Point(x:x,y:y+size),Point(x:x-size,y:y)],color)
}
func clipped(_ rect:Rect,_ body:()->Void) {
    guard rect.size.width > 0 && rect.size.height > 0 else { return }
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect:rect).addClip()
    body()
    NSGraphicsContext.restoreGraphicsState()
}
func label(_ text:String,_ r:Rect,_ size:CGFloat = 12,_ color:NSColor = Ink.text,_ weight:NSFont.Weight = .regular,
           _ align:NSTextAlignment = .left, digits:Bool = false) {
    guard !text.isEmpty && r.size.width > 0 && r.size.height > 0 else { return }
    let font = digits ? NSFont.monospacedDigitSystemFont(ofSize:size,weight:weight) : NSFont.systemFont(ofSize:size, weight:weight)
    let para = NSMutableParagraphStyle()
    para.alignment = align; para.lineBreakMode = .byTruncatingTail
    let attr: [NSAttributedString.Key:Any] = [.font:font,.foregroundColor:color,.paragraphStyle:para]
    let value = text.replacingOccurrences(of:"\n",with:" ").replacingOccurrences(of:"\r",with:" ") as NSString
    let h = ceil(value.size(withAttributes:attr).height)
    value.draw(in:Rect(x:r.minX,y:round(r.midY-h/2),width:r.width,height:h+2),withAttributes:attr)
}
private var symbolCache = [String:NSImage]()
func icon(_ name:String, _ x:CGFloat,_ y:CGFloat,_ size:CGFloat = 14,_ color:NSColor = Ink.sub) {
    let key = "\(name)-\(size)-\(color)-\(NSAppearance.currentDrawing().name.rawValue)"
    if symbolCache[key] == nil, let source = NSImage(systemSymbolName:name,accessibilityDescription:nil) {
        let config = NSImage.SymbolConfiguration(pointSize:size,weight:.medium).applying(.init(paletteColors:[color]))
        symbolCache[key] = source.withSymbolConfiguration(config)
    }
    guard let image = symbolCache[key] else { return }
    let w = image.size.width, h = image.size.height
    image.draw(in:Rect(x:round(x-w/2),y:round(y-h/2),width:w,height:h),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
}
private let projectLogo = Bundle.main.url(forResource:"APlusLogo",withExtension:"svg").flatMap { NSImage(contentsOf:$0) }
func logo(_ r:Rect) {
    projectLogo?.draw(in:r,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
}
func renderedImage(_ size:NSSize,draw:()->Void) -> NSImage {
    let image = NSImage(size:size)
    image.lockFocusFlipped(true)
    draw()
    image.unlockFocus()
    return image
}
func png(_ image:NSImage) throws -> Data {
    guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data:tiff),
          let bytes = bitmap.representation(using:.png,properties:[:]) else { throw Issue("图像渲染失败。") }
    return bytes
}
