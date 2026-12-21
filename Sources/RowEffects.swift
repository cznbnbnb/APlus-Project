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
        return ease(p,0,0.185)
    }

    // Keep a narrow pool of light with the forming strokes, even through an
    // empty cell. Only actual lettering and bar edges contribute grains.
    static func form(_ row:Rect,_ p:CGFloat,featured:Bool,paint:(CGFloat,CGFloat)->Void) {
        let span = min(124,row.width*0.085)
        let t = unit(p,0.105,0.94)
        guard t>0 else { return }
        let front = mix(row.minX-1.5*span,row.maxX+0.56*span,0.80*t+0.20*ease(t))
        clipped(row) {
            let c = NSGraphicsContext.current!.cgContext
            c.saveGState()
            paint(front,span)
            c.restoreGState()
            guard featured else { return }
            let tint = Ink.pair(0x0868F2,0x54C4FF)
            let clear = tint.withAlphaComponent(0)
            let light = Rect(x:front-span*0.31,y:row.minY,width:span*1.14,height:row.height)
            NSGradient(colors:[clear,tint.withAlphaComponent(0.16),clear])?.draw(in:light,angle:0)
            let edge = NSGradient(colors:[clear,tint.withAlphaComponent(0.94),clear])
            for y in [row.minY+0.5,row.maxY-2] {
                edge?.draw(in:Rect(x:light.minX,y:y,width:light.width,height:1.25),angle:0)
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
