import Cocoa

// One sample is one point of the *rendered* row. The mask and the moving
// particle use the same offset, so ink changes hands at its original pixel.
// The full-resolution source is never resampled once the stroke has settled.
final class RowInk {
    private struct Grain {
        let x,y,offset,weight,seed,flight,lift,drift:CGFloat
        let source:(UInt8,UInt8,UInt8)
        let color:Int
    }
    private let image:CGImage
    private let width,height:Int
    private let blue,amber:[CGColor]
    private var offsets:[Float]
    private var grains = [Grain]()

    init?(image:CGImage,size:NSSize,id:Int,dark:Bool,transparent:Bool = false) {
        self.image = image
        width = Int(ceil(size.width)); height = Int(ceil(size.height))
        guard let sample = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
                                     space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let rgba = sample.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
        sample.interpolationQuality = .high
        sample.draw(image,in:Rect(x:0,y:0,width:width,height:height))
        let cool = dark ? [0x54B5FF,0x7ADDFF,0xE4F9FF,0xA9E7FF] : [0x1346C0,0x0262DE,0x0598EB,0x1677EA]
        let warm = dark ? [0xFF9050,0xFFAF52,0xFFD478,0xFFF2AE] : [0xA34019,0xD96222,0xED9129,0xFFBB39]
        blue = cool.map { NSColor($0).cgColor }
        amber = warm.map { NSColor($0).cgColor }
        offsets = [Float](repeating:0,count:width*height)
        var random = Motion.Seed(bits:UInt64(truncatingIfNeeded:id) &* 7901 &+ 23)
        func luma(_ k:Int) -> Int {
            if transparent { return Int(rgba[k*4+3]) }
            return (Int(rgba[k*4])+2*Int(rgba[k*4+1])+Int(rgba[k*4+2]))/4
        }
        let ripple = (0..<height).map { y in (sin(CGFloat(y)*0.57)*0.075,cos(CGFloat(y)*0.57)*0.075) }
        for x in 0..<width {
            let angle = CGFloat(x)*0.14
            let dx = sin(angle),dy = cos(angle)
            for y in 0..<height {
                let k = y*width+x
                let flow = ripple[y].0*dy+ripple[y].1*dx
                let offset = (random.next()-0.5)*0.53+flow
                offsets[k] = Float(offset)
                // A flat background, grid rule or solid Gantt fill has no
                // stroke to shed. Test local contrast on both axes.
                guard y>1,y<height-2,x>0,x<width-1 else { continue }
                let v = luma(k)
                let across = max(abs(v-luma(k-1)),abs(v-luma(k+1)))
                let along = max(abs(v-luma(k-2*width)),abs(v-luma(k+2*width)))
                let contrast = max(across,along)
                if min(across,along)<7 || contrast<32 { continue }
                let ink = transparent || dark ? v>92 : v<198
                if !ink && !(v>220 && Int(rgba[4*(k-width)+2])-Int(rgba[4*(k-width)])>60) { continue }
                let seed = random.next(), direction:CGFloat = random.next()<0.61 ? -1:1
                let weight = min(1,CGFloat(contrast)/112)
                let flight = 1.03+0.8*random.next()
                let lift = (0.26+random.next()*0.98)*direction
                let drift = 0.08+0.48*random.next()
                let source = (rgba[4*k],rgba[4*k+1],rgba[4*k+2])
                grains.append(Grain(x:CGFloat(x)+0.5,y:CGFloat(y)+0.5,offset:offset,weight:weight,seed:seed,
                                    flight:flight,lift:lift,drift:drift,source:source,color:Int(random.next()*4)))
            }
        }
    }

    // Gantt labels move independently of the grid. Isolate the text at its
    // current location so its bar and any links underneath stay intact.
    static func caption(_ rect:Rect,id:Int,phase:CGFloat,draw:()->Void) {
        let c = NSGraphicsContext.current!.cgContext
        let scale = min(2.5,max(1,abs(c.convertToDeviceSpace(CGSize(width:1,height:0)).width)))
        let width = Int(ceil(rect.width*scale)),height = Int(ceil(rect.height*scale))
        guard let bitmap = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                                     space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        else { draw(); return }
        bitmap.translateBy(x:0,y:CGFloat(height))
        bitmap.scaleBy(x:scale,y:-scale)
        bitmap.translateBy(x:-rect.minX,y:-rect.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:bitmap,flipped:true)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        let dark = NSAppearance.currentDrawing().bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        guard let image = bitmap.makeImage(),
              let ink = RowInk(image:image,size:rect.size,id:id,dark:dark,transparent:true) else { draw(); return }
        let span = min(32,rect.width*0.34)
        let forming = phase>=0.5
        let front = forming ? Motion.mix(rect.minX-2.1*span,rect.maxX+0.56*span,2*phase-1)
                            : Motion.mix(rect.minX-0.56*span,rect.maxX+2.1*span,2*phase)
        ink.paint(rect,front:front,span:span,forming:forming,region:rect.minX..<rect.maxX,density:0.65)
    }

    // 'row' is always the uncut row. A cell edit clips it in the caller.
    func paint(_ row:Rect,front:CGFloat,span:CGFloat,forming:Bool,region:Range<CGFloat>,density:CGFloat = 1) {
        let c = NSGraphicsContext.current!.cgContext
        c.saveGState(); defer { c.restoreGState() }
        c.clip(to:Rect(x:region.lowerBound,y:row.minY,width:region.upperBound-region.lowerBound,height:row.height))
        let scatter:CGFloat = forming ? 0.70:1
        let leading = front+span*0.54, trailing = front-span*0.54
        let hidden = forming ? leading<=region.lowerBound : trailing>=region.upperBound
        if !hidden {
            let full = forming ? trailing>=region.upperBound : leading<=region.lowerBound
            c.saveGState()
            c.translateBy(x:row.minX,y:row.maxY); c.scaleBy(x:1,y:-1)
            let bounds = Rect(origin:.zero,size:row.size)
            if full { c.draw(image,in:bounds) }
            else {
                let left = max(0,Int(floor(trailing-row.minX)))
                let right = min(width,Int(ceil(leading-row.minX)))
                // A mask for the entire strip makes every distant column pay for
                // blending. Split at device pixels and soften only the moving band.
                let scale = CGFloat(image.width)/row.width
                let lo = round(CGFloat(left)*scale)/scale,hi = round(CGFloat(right)*scale)/scale
                let band = Rect(x:lo,y:0,width:hi-lo,height:row.height)
                c.saveGState()
                c.clip(to:forming ? Rect(x:0,y:0,width:lo,height:row.height)
                                  : Rect(x:hi,y:0,width:row.width-hi,height:row.height))
                c.draw(image,in:bounds)
                c.restoreGState()
                if let mask = CGContext(data:nil,width:right-left,height:height,bitsPerComponent:8,bytesPerRow:right-left,
                                          space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue),
                   let alpha = mask.data?.assumingMemoryBound(to:UInt8.self) {
                    for y in 0..<height {
                        let line = alpha+y*(right-left)
                        for x in left..<right {
                            let phase = (front-row.minX-CGFloat(x)-0.5)/span-CGFloat(offsets[y*width+x])*scatter
                            let value = UInt8(255*Motion.ease(phase,-0.18,0.18))
                            line[x-left] = forming ? value:255-value
                        }
                    }
                    if let texture = mask.makeImage() {
                        c.clip(to:band,mask:texture)
                        c.draw(image,in:bounds)
                    }
                }
            }
            c.restoreGState()
        }
        let colors = forming ? blue:amber
        for grain in grains {
            let origin = row.minX+grain.x
            if origin<region.lowerBound || origin>=region.upperBound || grain.seed>density { continue }
            let phase = (front-origin)/span-grain.offset*scatter
            let distance = (forming ? -phase:phase)+0.18
            let flight = forming ? grain.flight*0.78:grain.flight
            if distance<=0 || distance>=flight { continue }
            let age = distance/flight, arch = sin(.pi*age)
            let energy = Motion.ease(distance,0,0.36)*(1-Motion.ease(age,0.43,1))
            // Blue grains gather close to their stroke. Only outgoing amber
            // fragments have enough momentum to bounce off the cell wall.
            let travel = forming ? Motion.ease(age):age*(2-age)
            let lift = forming ? grain.lift*0.65*travel : grain.lift*age+0.58*age*age
            let rawY = grain.y+row.height*lift
            let wall = min(row.height-0.8,max(0.8,rawY))
            let y = row.minY+wall-(rawY-wall)*0.40
            let vx = min(96,span)*(forming ? -(0.07+grain.drift*0.63):grain.drift)
            let sway = forming ? 0.085*arch:0.24
            let x = origin+vx*travel+row.height*sway*arch*sin(grain.seed*19+age*5)
            let spread = forming ? 0.44+grain.seed*grain.seed*0.42 : 0.13+grain.seed*grain.seed*0.74
            let d = 0.66+0.43*grain.weight+arch*spread
            let heat = Motion.ease(age,0.045,0.29)
            let dot = Rect(x:x-d/2,y:y-d/2,width:d,height:d)
            if heat<1 {
                c.setAlpha(energy*(1-heat))
                let (r,g,b) = grain.source
                c.setFillColor(red:CGFloat(r)/255,green:CGFloat(g)/255,blue:CGFloat(b)/255,alpha:1)
                c.fill(dot)
            }
            c.setFillColor(colors[grain.color])
            c.setAlpha(energy*heat*(forming ? 0.81+0.19*grain.weight:0.55+0.44*grain.weight))
            if !forming && grain.seed>0.88 {
                let tail = vx*arch*0.035
                c.fillEllipse(in:Rect(x:x-d/2-abs(tail)/2,y:y-d/2,width:d+abs(tail),height:d))
                let glint = energy*Motion.pulse((age-0.37)/0.114)
                if grain.seed>0.96 && glint>0.02 {
                    c.setAlpha(0.19*glint)
                    c.fillEllipse(in:dot.insetBy(dx:-2.4,dy:-2.4))
                    c.setAlpha(0.96*glint)
                    c.setFillColor(colors[2])
                    c.fill(Rect(x:x-3.4*glint,y:y-0.32,width:6.8*glint,height:0.64))
                }
            } else { c.fillEllipse(in:dot) }
        }
    }
}
