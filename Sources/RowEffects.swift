import Cocoa

// Motion is a function of elapsed time. Seeking, pausing and slow motion all use the
// same geometry and the same particles, including on a second play-through.
enum Motion {
    static func unit(_ value:CGFloat,_ low:CGFloat = 0,_ high:CGFloat = 1) -> CGFloat {
        min(1,max(0,(value-low)/(high-low)))
    }
    static func ease(_ value:CGFloat,_ low:CGFloat = 0,_ high:CGFloat = 1) -> CGFloat {
        let t = unit(value,low,high)
        return t*t*(3-2*t)
    }
    static func mix(_ a:CGFloat,_ b:CGFloat,_ t:CGFloat) -> CGFloat { a+(b-a)*t }
    static func pulse(_ value:CGFloat) -> CGFloat { exp(-value*value) }
    static let birth:CGFloat = 1.56
    static let death:CGFloat = 1.68

    struct Seed {
        var bits:UInt64
        mutating func next() -> CGFloat {
            bits = bits &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat(bits >> 40)/16777216
        }
    }
    static let spray:[(CGFloat,CGFloat,CGFloat)] = {
        var seed = Seed(bits:2869)
        return (0..<104).map { _ in (seed.next(),seed.next(),seed.next()) }
    }()

    static func height(_ p:CGFloat,deleting:Bool) -> CGFloat {
        if deleting {
            let close = ease(p,0.74,0.992)
            let pinch = 0.09*sin(.pi*unit(p,0.058,0.29))-0.12*sin(.pi*unit(p,0.33,0.78))
            return (1-close)*(1-pinch)
        }
        let stretch = 0.35+0.065*sin(.pi*unit(p,0.139,0.376))
        return ease(p,0,0.225)*(1+stretch*(1-ease(p,0.73,0.985)))-0.024*sin(.pi*unit(p,0.852,1))
    }

    static func edge(_ r:Rect,_ x:CGFloat,_ p:CGFloat,reverse:Bool = false,fray:Bool = false) -> CGPath {
        let path = CGMutablePath()
        for i in 0...36 {
            let t = CGFloat(i)/36
            let ripple = 0.109*sin(t*2 * .pi+p*24)+0.029*sin(t*4 * .pi+p*24)
            let crest = r.height*(0.26*sin(.pi*(t-0.11))+ripple)
            let point = Point(x:x+crest+(fray ? 2.4*sin(t*113+11*p):0),y:r.minY+t*r.height)
            if i == 0 { path.move(to:point) } else { path.addLine(to:point) }
        }
        let end = reverse ? r.maxX+2*r.height : r.minX-2*r.height
        path.addLine(to:Point(x:end,y:r.maxY)); path.addLine(to:Point(x:end,y:r.minY))
        path.closeSubpath()
        return path
    }

    // One surface spans the frozen cells, scrolling columns and chart. Its tail
    // reveals the actual rendered task so the final frame has no text handoff.
    static func wave(_ r:Rect,_ p:CGFloat,seams:[CGFloat],phase:CGFloat) {
        guard r.height>0.35,p<1 else { return }
        let c = NSGraphicsContext.current!.cgContext
        c.saveGState(); defer { c.restoreGState() }
        c.clip(to:r)
        let h = r.height, w = r.width, band = min(w*0.24,h*3.7)
        let arrival = unit(p,0.115,0.617), departure = unit(p,0.675,0.977)
        let front = r.minX+mix(-1.5*h,w+1.5*h,0.46*arrival+0.54*ease(arrival))
        let tail = r.minX+mix(-1.5*h,w+1.5*h,0.41*departure+0.59*ease(departure))
        let power = ease(p,0.04,0.15)*(1-ease(p,0.927,1))
        box(r,Ink.focus.withAlphaComponent(1-ease(p,0.635,0.91)))
        let tall = r.insetBy(dx:0,dy:-3)
        let reveal = edge(tall,tail,1.6-p,reverse:true)
        if departure>0 {
            c.addPath(reveal); c.setLineWidth(4); c.setStrokeColor(NSColor(0x9BE6FC,0.56).cgColor); c.strokePath()
            c.addPath(reveal); c.setLineWidth(1.7); c.setStrokeColor(NSColor(0xFFFADE,0.94).cgColor); c.strokePath()
        }
        c.addPath(reveal); c.clip()
        box(r,Ink.focus)
        if power<0.001 { return }
        let wall = Rect(x:front-band*0.5,y:r.minY,width:band*1.52,height:h)
        c.setAlpha(power)
        NSGradient(starting:Ink.bar.withAlphaComponent(0.65),ending:Ink.bar.withAlphaComponent(0))?.draw(in:wall,angle:0)
        c.addPath(edge(tall,front,p)); c.clip()
        NSGradient(starting:Ink.pair(0x97D4FF,0x588FE0),ending:Ink.pair(0x397FE8,0x2354AD))?.draw(in:r,angle:90)
        let first = max(r.minX,tail-1.5*h),last = min(front+1.6*h,r.maxX)
        if last<=first { return }
        let time = p*2 * CGFloat.pi
        let domain = min(1140,max(440,w))
        var points = [(x:CGFloat,water:CGFloat,gold:CGFloat,radius:CGFloat,tide:CGFloat,glass:CGFloat)]()
        for x in stride(from:first,through:last+3,by:3) {
            let n = (x-r.minX)/domain
            let a = n * .pi*3.7-1.34*time+phase
            let b = n * .pi*5.6-1.86*time+phase*0.62
            let d = n * .pi*2.6+0.62*time+phase*0.9
            let foam = pulse((front-x-h*0.76)/(h*1.38))
            let water = 0.56+0.22*sin(a+0.2)+0.11*sin(b-1.26)+0.055*cos(d*1.93)-0.37*foam
            let gold = 0.55+0.22*sin(a-1.45)-0.095*sin(d+1.4)+0.105*cos(b-1.3)-0.23*foam
            let width = 0.235+0.065*sin(d-0.67*time)+0.085*cos(b*0.7+0.5)
            let radius = min(0.28,width)*(0.64+0.36*ease(front-x,0,band*0.7))
            let tide = 0.7+0.15*cos(b)-0.19*sin(a*1.06)+0.066*sin(d*2.2)-0.26*foam
            let glass = 0.49+0.28*sin(d-2.75*time)+0.08*sin(b+0.2)-0.36*foam
            points.append((x,water,gold,radius,tide,glass))
        }
        typealias Surface = (CGFloat,CGFloat,CGFloat,CGFloat,CGFloat,CGFloat)
        func ribbon(_ upper:(Surface)->CGFloat,_ lower:(Surface)->CGFloat,_ color:Int,_ alpha:CGFloat,_ highlight:Int? = nil) {
            let path = CGMutablePath()
            path.move(to:Point(x:first,y:r.minY+h*upper(points[0])))
            for v in points { path.addLine(to:Point(x:v.x,y:r.minY+h*upper(v))) }
            if let rim = highlight {
                c.addPath(path); c.setLineWidth(1.25)
                c.setStrokeColor(NSColor(rim,0.88).cgColor); c.strokePath()
            }
            for v in points.reversed() { path.addLine(to:Point(x:v.x,y:r.minY+h*lower(v))) }
            path.closeSubpath(); c.addPath(path); c.setFillColor(NSColor(color,alpha).cgColor); c.fillPath()
        }
        ribbon({$0.5-0.23},{$0.5+0.10},0xB6F1FF,0.4,0xDBF8FF)
        ribbon({$0.1},{_ in 1.2},0x77D9FF,0.85,0xD4F4FF)
        ribbon({$0.2-$0.3},{$0.2+$0.3*0.58},0xFFE18A,0.99,0xFFFAE0)
        ribbon({$0.4},{_ in 1.2},0x1559CC,0.63,0xDBF8FF)
        ribbon({$0.1+0.21},{$0.1+0.38},0x9DE8FF,0.28)
        ribbon({$0.2-$0.3+0.02},{$0.2-$0.3+0.06},0xFFF5C1,0.9)
        NSGradient(starting:NSColor(0xB5EFFF,0),ending:NSColor(0xE2F9FF,0.92))?.draw(
            in:Rect(x:front-band*0.67,y:r.minY,width:band*0.67+h*0.45,height:h),angle:0)
        for (u,v,z) in spray {
            let x = front-(u+0.06)*band*1.1+sin(v*12+time*2)*7
            let y = r.minY+h*(0.07+0.75*v+0.16*sin(u*7-time*2))
            c.setFillColor(NSColor(v>0.8 ? 0xFFF1A5:0xF5FDFF,(1-u)*(0.4+z*0.6)).cgColor)
            c.fillEllipse(in:Rect(x:x,y:y,width:0.9+z*z*3.6,height:0.75+z))
        }
        for x in seams {
            let pressure = pulse((front-x)/min(74,w*0.16))
            let flex = pressure*5*sin(p*5+x*0.1)
            c.move(to:Point(x:x,y:r.minY))
            c.addCurve(to:Point(x:x,y:r.maxY),control1:Point(x:x+flex,y:r.minY+h*0.32),control2:Point(x:x-flex,y:r.minY+h*0.72))
            c.setLineWidth(0.8); c.setStrokeColor(NSColor(0xF4FBFF,0.17+pressure*0.44).cgColor); c.strokePath()
            if pressure>0.09 {
                let tip = 1+pressure*4
                c.setFillColor(NSColor(0xFFF3BC,pressure).cgColor)
                c.fill(Rect(x:x-tip,y:r.minY,width:2*tip,height:1.6))
                c.fill(Rect(x:x-tip,y:r.maxY-1.6,width:2*tip,height:1.6))
            }
        }
    }
}

// The old row is sampled in memory, including custom columns, text, numbers and
// real Gantt geometry. No screen capture permission or recording is involved.
final class RowDissolve {
    private struct Grain {
        let x,y,start,life,speed,gravity,wall,hit,rebound,dx,phase,size:CGFloat
        let ember:Bool
        let color:Int
    }
    private let image:CGImage
    private var grains = [Grain]()
    private let palette:[CGColor]
    init?(size:NSSize,scale:CGFloat,id:Int,dark:Bool,seams:[CGFloat],density:CGFloat,draw:()->Void) {
        let pixels = max(1,Int(ceil(scale))),w = Int(ceil(size.width)),h = Int(ceil(size.height))
        guard w>0,h>0,let bitmap = CGContext(data:nil,width:w*pixels,height:h*pixels,bitsPerComponent:8,bytesPerRow:4*w*pixels,
                                         space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        bitmap.translateBy(x:0,y:CGFloat(h*pixels)); bitmap.scaleBy(x:CGFloat(pixels),y:-CGFloat(pixels))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:bitmap,flipped:true)
        box(Rect(origin:.zero,size:size),Ink.paper)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        guard let picture = bitmap.makeImage(),let bytes = bitmap.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
        image = picture
        let shades = dark ? [0xFF8845,0xFFAE48,0xFFCE70,0xFFEDAA] : [0xC85621,0xE5771F,0xF9A834,0xFFCC55]
        palette = shades.map { NSColor($0).cgColor }
        let edges = Set(seams.map { Int($0.rounded()) })
        var seed = Motion.Seed(bits:UInt64(truncatingIfNeeded:id) &* 7901 &+ 23)
        for x in 0..<w {
            for j in 0..<h {
                let base = (j*pixels*bitmap.bytesPerRow+x*pixels*4)
                let red = Int(bytes[base]),green = Int(bytes[base+1]),blue = Int(bytes[base+2])
                let luma = (red+green*2+blue)/4
                let ink = (dark ? luma>105 : luma<194) || (blue-red>48)
                let edge = j==0 || j==h-1 || edges.contains(x)
                let rate:CGFloat = ink ? 0.92 : (edge ? 0.38:0.058)
                if seed.next()>rate*density { continue }
                let r = seed.next(),s = seed.next(),z = seed.next(),a = seed.next(),glow = seed.next()
                let ember = glow>0.94 || edge && glow>0.7
                let start = 0.10+0.52*CGFloat(x)/size.width+(r-0.5)*0.025+0.008*sin(CGFloat(j)*0.46+CGFloat(x)*0.02)
                let life = 0.12+0.16*(0.4*s+0.6*a)+(ember ? 0.17 : (edge ? 0.018:0))
                let y = (CGFloat(j)+0.5)/CGFloat(h)
                let speed = (0.5+1.4*r)*(z>0.48 ? -1:1)
                let gravity = 0.85+s*0.74
                let top = speed<0 && speed*speed>=2*gravity*y
                let wall:CGFloat = top ? 0:1
                let hit = (-speed+(top ? -1:1)*sqrt(speed*speed+2*gravity*(wall-y)))/gravity
                let rebound = -(speed+hit*gravity)*(0.36+0.32*a)
                let dx = (0.15+z)*(0.14+0.9*s)*(ember ? 0.046:0.108)*size.width
                grains.append(Grain(x:CGFloat(x),y:y,start:start,life:life,speed:speed,gravity:gravity,wall:wall,
                                    hit:hit,rebound:rebound,dx:dx,phase:r,size:ink ? 1:1.26,ember:ember,color:Int(glow*4)))
            }
        }
    }

    func paint(_ r:Rect,_ p:CGFloat) {
        guard r.height>0.4 else { return }
        let c = NSGraphicsContext.current!.cgContext
        c.saveGState(); defer { c.restoreGState() }
        c.clip(to:r)
        let front = r.minX+(p-0.101)*r.width/0.52
        let band = min(185,r.width*0.19),power = Motion.ease(p,0,0.10)*(1-Motion.ease(p,0.69,0.95))
        box(r,Ink.paper); box(r,Ink.pair(0xFFF0E3,0x503428).withAlphaComponent(0.56*power))
        if front<r.maxX+r.height {
            c.saveGState(); c.addPath(Motion.edge(r.insetBy(dx:0,dy:-2),front,p,reverse:true,fray:true)); c.clip()
            c.translateBy(x:r.minX,y:r.maxY); c.scaleBy(x:1,y:-1)
            c.draw(image,in:Rect(origin:.zero,size:r.size))
            c.restoreGState()
        }
        c.saveGState()
        c.setAlpha(power)
        let hot = Rect(x:front-band*1.4,y:r.minY,width:band*1.4,height:r.height)
        NSGradient(starting:NSColor(0xFFAD43,0),ending:NSColor(0xFFAD43,0.42))?.draw(in:hot,angle:0)
        let glint = Rect(x:front-23,y:r.minY,width:58,height:r.height)
        NSGradient(colors:[NSColor(0xFFD971,0),NSColor(0xFFDA74,0.66),NSColor(0xFFBC51,0)])?.draw(in:glint,angle:0)
        for edge in [r.minY,r.maxY-1.3] {
            NSGradient(starting:NSColor(0xFF932D,0),ending:NSColor(0xFFBD57,0.9))?.draw(
                in:Rect(x:hot.minX,y:edge,width:hot.width,height:1.3),angle:0)
        }
        c.restoreGState()
        for d in grains where p>=d.start && p<=d.start+d.life {
            let age = (p-d.start)/d.life
            let air = sin(.pi*age), bounce = age-d.hit
            var height = bounce>0 ? d.wall+bounce*d.rebound+0.5*d.gravity*bounce*bounce : d.y+d.speed*age+0.5*d.gravity*age*age
            if height>1 { height = 1-(height-1)*0.45 }
            if height<0 { height = -height*0.5 }
            let sway = 0.38*r.height*air*cos(d.phase*13+age*5)
            let x = r.minX+d.x+d.dx*(1-pow(1-age,2.1))+sway
            let y = r.minY+max(0.3,min(r.height-0.7,height*r.height))
            let glow = bounce>0 ? Motion.pulse(bounce/0.065):0
            let alpha = 1-Motion.ease(age,d.ember ? 0.59:0.26,1)
            c.setAlpha(alpha*(0.57+0.43*d.phase))
            c.setFillColor(palette[glow>0.62 ? 3:d.color])
            if glow>0.08 && d.ember {
                c.fill(Rect(x:x-4*glow,y:d.wall>0 ? r.maxY-1.5:r.minY,width:8*glow,height:1.45))
            }
            let w = d.size+(d.ember ? 2.46:0.7)*air+glow
            let h = 0.8+d.phase*0.58+0.37*glow
            if d.ember && air>0.14 {
                let rise = (d.phase-0.5)*w*air*0.9
                c.move(to:Point(x:x,y:y)); c.addLine(to:Point(x:x+w,y:y+rise))
                c.addLine(to:Point(x:x+w-0.7,y:y+rise+h)); c.addLine(to:Point(x:x-0.7,y:y+h))
                c.closePath(); c.fillPath()
            } else { c.fill(Rect(x:x,y:y,width:w,height:h)) }
        }
    }
}

extension Motion {
    static func completion(_ rect:Rect,_ p:CGFloat) {
        guard p>0,p<1 else { return }
        let context = NSGraphicsContext.current!.cgContext
        context.saveGState(); defer { context.restoreGState() }
        context.clip(to:rect)
        let end = rect.minX+rect.width*ease(p,0,0.8)
        let wash = Ink.done.withAlphaComponent(0.21*(1-ease(p,0.56,1)))
        NSGradient(starting:Ink.done.withAlphaComponent(0),ending:wash)?.draw(
            in:Rect(x:rect.minX,y:rect.minY,width:max(1,end-rect.minX),height:rect.height),angle:0)
        let colors = [0x49C3A6,0x70DCCB,0xFFCF61,0x99C2FF,0xCEACFF,0xFFAB91].map { NSColor($0).cgColor }
        for (index,v) in spray.enumerated() {
            let t = unit(p-v.0*0.44,0,0.5)
            if t<=0 || t>=1 { continue }
            let x = rect.minX+v.0*rect.width+15*t
            let y = rect.midY+(v.1-0.53)*rect.height*1.15*sin(.pi*t)+3*t*t
            context.setAlpha(sin(.pi*t)*0.93)
            context.setFillColor(colors[index%colors.count])
            let width = 1.2+2.8*v.2
            context.fillEllipse(in:Rect(x:x,y:y,width:width,height:1.9))
        }
        if p>0.44 {
            context.setAlpha(ease(p,0.44,0.63)*(1-ease(p,0.85,1)))
            icon("checkmark.circle.fill",rect.minX+19,rect.midY,15,Ink.done)
        }
    }
}
