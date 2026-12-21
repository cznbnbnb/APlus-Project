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
    static let birth:CGFloat = 1.56/1.15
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
        let stretch = 0.22+0.08*sin(.pi*unit(p,0.12,0.355))
        return ease(p,0,0.18)*(1+stretch*(1-ease(p,0.71,0.96)))-0.018*sin(.pi*unit(p,0.865,1))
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

    // Keep the wave and the reveal on the same clock. The rear edge uncovers
    // each pixel of the real row once, with no second sweep or full-width fill.
    static func wave(_ r:Rect,_ p:CGFloat,seams:[CGFloat],phase:CGFloat,showRow:()->Void) {
        guard r.height>0.35 else { return }
        let c = NSGraphicsContext.current!.cgContext
        c.saveGState(); defer { c.restoreGState() }
        c.clip(to:r)
        let h = r.height,band = min(184,r.width/8)
        let t = unit(p,0.066,0.932)
        let front = mix(r.minX-0.11*band,r.maxX+1.15*band,0.71*t+0.29*ease(t))
        let back = front-band
        let reveal = back+0.19*band
        if reveal > r.minX-h {
            c.saveGState()
            c.addPath(edge(r.insetBy(dx:0,dy:-1),reveal,p))
            c.clip()
            showRow()
            c.restoreGState()
        }
        guard front>r.minX-band*0.1,back<r.maxX+band*0.2 else { return }

        // A pair of interlaced, tapered ribbons. Their shape is local to the
        // moving crest, so a wide display never stretches them across the plan.
        let time = t*CGFloat.pi*2+phase
        let glow = ease(p,0.06,0.17)*(1-ease(p,0.82,0.96))
        let area = Rect(x:back,y:r.minY,width:band,height:h)
        let light = Ink.pair(0x76CFFF,0x4C99EF)
        NSGradient(colors:[light.withAlphaComponent(0),light.withAlphaComponent(0.22*glow),
                           light.withAlphaComponent(0)])?.draw(in:area.insetBy(dx:-band*0.11,dy:0),angle:0)
        let crest = 0.71+0.055*sin(time*1.4)
        var points = [(x:CGFloat,blue:CGFloat,gold:CGFloat,depth:CGFloat)]()
        for i in 0...64 {
            let u = CGFloat(i)/64
            let lift = pulse((u-crest)/0.177)
            let flow = sin(u*6.6-time*0.81)
            let curl = 0.55+0.12*flow+0.08*sin(u*10+time*1.3)-0.26*lift
            let gold = 0.52+0.22*sin(u*7.8-time*0.94+0.85)-0.08*lift
            let envelope = sin(.pi*u)
            let depth = (0.30+0.13*lift+0.08*u)*envelope
            points.append((back+band*u,curl,gold,depth))
        }
        typealias Sample = (x:CGFloat,blue:CGFloat,gold:CGFloat,depth:CGFloat)
        func ribbon(_ top:(Sample)->CGFloat,_ bottom:(Sample)->CGFloat,_ tint:NSColor,_ rim:NSColor? = nil) {
            let path = CGMutablePath()
            path.move(to:Point(x:back,y:r.minY+h*top(points[0])))
            for v in points { path.addLine(to:Point(x:v.x,y:r.minY+h*top(v))) }
            if let rim {
                c.addPath(path); c.setLineWidth(1.1); c.setStrokeColor(rim.cgColor); c.strokePath()
            }
            for v in points.reversed() { path.addLine(to:Point(x:v.x,y:r.minY+h*bottom(v))) }
            path.closeSubpath(); c.addPath(path); c.setFillColor(tint.cgColor); c.fillPath()
        }
        ribbon({$0.blue-$0.depth},{$0.blue+$0.depth*1.17},NSColor(0x8FDDFF,0.83),NSColor(0xB3EAFF))
        ribbon({$0.blue-$0.depth*0.44},{$0.blue+$0.depth*1.12},NSColor(0x3388EA,0.9),NSColor(0xD9FBFF))
        ribbon({$0.gold-$0.depth*0.46},{$0.gold+$0.depth*0.33},NSColor(0xFFDA72),NSColor(0xFFF7C2))
        ribbon({$0.blue+$0.depth*0.48},{$0.blue+$0.depth},NSColor(0x2463D6,0.72),NSColor(0xB9F0FF,0.86))
        ribbon({$0.gold-$0.depth*0.32},{$0.gold-$0.depth*0.17},NSColor(0xFFF6BD,0.94))

        // Small droplets lift from the leading edge. The trailing grains slow and
        // settle beside the newly exposed letters, then leave the text clear.
        let ice = Ink.pair(0x358BE2,0x88DFFF).cgColor
        let honey = Ink.pair(0xEBA628,0xFFE498).cgColor
        let white = NSColor(0xF5FDFF).cgColor
        for (i,seed) in spray.enumerated() {
            let (u,v,z) = seed
            let tail = i%3 != 0
            let age = (u+t*(tail ? 6.5:4.5)).truncatingRemainder(dividingBy:1)
            let arc = sin(.pi*age)
            let x = tail ? reveal+band*(0.20-0.39*age-0.07*z)
                         : front+band*(0.24*age-0.18+0.075*z)
            if x<r.minX || x>r.maxX { continue }
            let origin = tail ? 0.5:0.43+0.10*sin(time*1.6)
            let y = r.minY+h*(origin+(v-0.5)*(0.41+0.62*arc)-0.11*arc+0.07*sin(time+u*19))
            let d = (0.8+z*z*2.35)*(0.52+0.48*arc)
            let bright = tail ? age<0.36:age<0.42
            c.setFillColor(bright ? white:(i%4==0 ? honey:ice))
            c.setAlpha(glow*arc*(0.60+0.39*z))
            c.fillEllipse(in:Rect(x:x-d/2,y:y-d/2,width:d*(1.3-0.4*age),height:d))
        }
        for x in seams where abs(x-front+band*0.28)<band*0.24 {
            let contact = pulse((front-x-band*0.28)/(band*0.13))
            c.setAlpha(glow*contact)
            c.setFillColor(honey)
            for y in [r.minY,r.maxY-1.3] {
                c.fill(Rect(x:x-contact*3.2,y:y,width:contact*6.4,height:1.3))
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
