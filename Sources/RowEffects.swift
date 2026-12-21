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
    static let death:CGFloat = 1.68/1.15
    static let dustEnd:CGFloat = 0.74
    static let closeStart:CGFloat = 0.77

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
            return 1-ease(p,closeStart,1)
        }
        let stretch = 0.22+0.08*sin(.pi*unit(p,0.12,0.355))
        return ease(p,0,0.18)*(1+stretch*(1-ease(p,0.71,0.96)))-0.018*sin(.pi*unit(p,0.865,1))
    }

    // The moving edge and the grain clock share a coordinate. Individual
    // strokes settle in the wake of the wave, never under a second hard clip.
    static func wave(_ r:Rect,_ p:CGFloat,seams:[CGFloat],phase:CGFloat,crestVisible:Bool = true,showRow:(CGFloat,CGFloat)->Void) {
        guard r.height>0.35 else { return }
        let c = NSGraphicsContext.current!.cgContext
        c.saveGState(); defer { c.restoreGState() }
        c.clip(to:r)
        let h = r.height,band = min(184,r.width/8)
        let t = unit(p,0.066,0.932)
        let front = mix(r.minX-0.11*band,r.maxX+1.78*band,0.71*t+0.29*ease(t))
        let back = front-band
        let reveal = back-0.33*band
        if front>r.minX {
            c.saveGState()
            showRow(reveal,0.76*band)
            c.restoreGState()
        }
        guard crestVisible,front>r.minX-band*0.1,back<r.maxX+band*0.2 else { return }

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

        // Keep the wake clear for the real letter particles.
        let ice = Ink.pair(0x358BE2,0x88DFFF).cgColor
        let honey = Ink.pair(0xEBA628,0xFFE498).cgColor
        let white = NSColor(0xF5FDFF).cgColor
        for (i,seed) in spray.prefix(36).enumerated() {
            let (u,v,z) = seed
            let age = (u+t*4.5).truncatingRemainder(dividingBy:1)
            let arc = sin(.pi*age)
            let x = front+band*(0.24*age-0.18+0.075*z)
            if x<r.minX || x>r.maxX { continue }
            let origin = 0.43+0.10*sin(time*1.6)
            let y = r.minY+h*(origin+(v-0.5)*(0.41+0.62*arc)-0.11*arc+0.07*sin(time+u*19))
            let d = (0.8+z*z*2.35)*(0.52+0.48*arc)
            c.setFillColor(age<0.42 ? white:(i%4==0 ? honey:ice))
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
