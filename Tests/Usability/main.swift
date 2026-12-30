import Cocoa

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.appearance = NSAppearance(named:.aqua)
let controller = Planner()
let start = try Day("2026-12-14")
let frame = Rect(x:0,y:0,width:1420,height:855)
// A background test runner cannot become key without taking focus from the user.
final class UsabilityWindow:NSWindow {
    var simulatedKey:Bool?
    override var isKeyWindow:Bool { simulatedKey ?? super.isKeyWindow }
}
let window = UsabilityWindow(contentRect:frame,styleMask:[.titled,.resizable,.closable],backing:.buffered,defer:false)
let b = Board(controller,frame:frame)
controller.board = b; controller.window = window
window.contentView = b; controller.ready = true
controller.setupMenu()
// NSWindow routes scroll-wheel events only while ordered on screen.
#if APLUS_BACKGROUND_TESTS
window.prepareForBackgroundTest()
#else
window.alphaValue = 0
#endif
window.orderBack(nil)
window.makeFirstResponder(b)
func display(_ plan:Plan,playIntro:Bool = false) throws {
    try controller.usePlan(plan,sample:true)
    if !playIntro { b.endFeedback() } // Static snapshots use the settled editor.
    b.layoutSubtreeIfNeeded()
    window.makeFirstResponder(b)
}
func snap(_ name:String) throws {
    let temporary = fileURL(".work/native-tests")
    try FileManager.default.createDirectory(at:temporary,withIntermediateDirectories:true)
    b.layoutSubtreeIfNeeded()
    let image = renderedImage(b.bounds.size) { b.draw(b.bounds) }
    try png(image).write(to:temporary.appendingPathComponent(name+".png"))
}
func mouse(_ type:NSEvent.EventType,_ p:Point,_ n:Int = 1,_ mods:NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.mouseEvent(with:type,location:b.convert(p,to:nil),modifierFlags:mods,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:n,pressure:1)!
}
func click(_ p:Point,_ n:Int = 1,_ mods:NSEvent.ModifierFlags = []) {
    b.mouseDown(with:mouse(.leftMouseDown,p,n,mods))
    b.mouseUp(with:mouse(.leftMouseUp,p,n,mods))
}
func key(_ k:UInt16,_ c:String,_ mods:NSEvent.ModifierFlags = []) {
    let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:mods,timestamp:0,windowNumber:window.windowNumber,context:nil,characters:c,charactersIgnoringModifiers:c,isARepeat:false,keyCode:k)!
    b.keyDown(with:event)
}
func wheel(_ p:Point,_ amount:Int32,_ mods:CGEventFlags = [],units:CGScrollEventUnit = .line,
           on target:Board = b,configure:((CGEvent)->Void)? = nil) {
    let e = CGEvent(scrollWheelEvent2Source:nil,units:units,wheelCount:2,wheel1:amount,wheel2:0,wheel3:0)!
    let location = target.convert(p,to:nil)
    e.location = CGPoint(x:location.x,y:NSScreen.screens[0].frame.height-location.y)
    e.flags = mods
    configure?(e)
    let event = NSEvent(cgEvent:e)!
    precondition(abs(target.at(event).y-p.y)<1.1,"\(target.at(event)) vs \(p)")
    target.window!.sendEvent(event)
}
func midpoint(_ r:Rect) -> Point { Point(x:r.midX,y:r.midY) }
let sample = Plan.sample(at:start)
try display(sample)
try snap("axis23")

do {
    func keys(_ menu:NSMenu) -> [String] {
        var ids = [String]()
        for item in menu.items where !item.isSeparatorItem {
            precondition(!item.title.contains("…") && !item.title.hasSuffix("..."),item.title)
            if let sub = item.submenu { ids += keys(sub) }
            else if let id = item.identifier?.rawValue { ids.append(id) }
        }
        return ids
    }
    let analysis = controller.actionMenu("analysis")
    let all = keys(analysis)
    precondition(analysis.items.filter { $0.submenu != nil }.count==6)
    precondition(Set(["inspectDates","compress","deadline","impact","deliveryHistory","overlaps","execution","align","overview","history","baseline","showBaseline","clearBaseline","work","unlocks","setBaseline"]).isSubset(of:Set(all)))
    precondition(Set(all)==Set(keys(app.mainMenu!.item(withTitle:"分析")!.submenu!)))
    b.select(1,.start)
    let dates = keys(controller.actionMenu("context"))
    precondition(dates.contains("openCalendar") && dates.contains("copyCell") && dates.contains("pasteCell"))
    let chart = keys(controller.actionMenu("chartContext"))
    precondition(!chart.contains("pasteCell") && chart.contains("caption/both") && chart.contains("fitSelected"))
    precondition(!keys(controller.actionMenu("chartHeader")).contains("resetOrder"))
    precondition(keys(controller.actionMenu("columns")).contains("col/owner"))
    b.select(3,.start,extend:true)
    let multiple = controller.actionMenu("context")
    multiple.update()
    precondition(multiple.items.contains { $0.title=="批量编辑 3 项任务" },multiple.items.map(\.title).description)
    precondition(!keys(multiple).contains("openCalendar") && keys(multiple).contains("fillDown"))
    b.select(nil)
    let actions = controller.actionIndex()
    precondition(actions.count>85 && Set(actions.map(\.key)).count==actions.count)
    precondition(actions.first { $0.key=="agentTools" }?.path.contains("AI 协作")==true)
    let finder = ActionFinder(actions)
    func search(_ text:String) {
        finder.search.stringValue = text; finder.changed()
    }
    for query in ["新增阶段","新建阶段","创建阶段","添加阶段"] {
        search(query)
        precondition(finder.current?.key=="newPhase" && finder.form.ok.isEnabled)
    }
    search("撞期")
    precondition(finder.current?.key=="overlaps" && finder.current!.path.contains("分析") && finder.form.ok.isEnabled)
    search("缩进 子任务")
    precondition(finder.current?.key=="task/indent" && !finder.form.ok.isEnabled)
    search("不存在的指令")
    precondition(finder.matches.isEmpty && !finder.form.ok.isEnabled)
    search("甘特图日期")
    precondition(finder.current?.key=="caption/both" && finder.current?.checked==false)
    search("甘特图工期")
    precondition(finder.current?.key=="caption/default" && finder.current?.checked==true)
    search("自选标注")
    precondition(finder.current?.key=="captionPicker")
    search("分析 版本")
    precondition(finder.matches.contains { $0.key=="history" && $0.path.hasPrefix("分析") })
    search("分析")
    precondition(finder.matches.count>7)
    let textView = NSTextView()
    precondition(finder.control(finder.search,textView:textView,doCommandBy:#selector(NSResponder.moveDown(_:))) && finder.table.selectedRow==1)
    checkLayout(finder.form,"2.8 action search")
    let rep = finder.form.bitmapImageRepForCachingDisplay(in:finder.form.bounds)!
    finder.form.cacheDisplay(in:finder.form.bounds,to:rep)
    try rep.representation(using:.png,properties:[:])!.write(to:fileURL(".work/native-tests/find-action28.png"))
    finder.form.dispose()

    precondition(b.captionMode == [.title,.duration])
    try snap("gantt-captions281")
    precondition(b.chartLabels.count==sample.tasks.count && b.chartDetails.count==sample.tasks.count)
    for t in sample.tasks {
        let label = b.chartLabels[t.id]!,date = b.chartDetails[t.id]!
        let width = (t.title as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:11.5,weight:.medium)]).width
        precondition(label.width>=width && !label.intersects(date))
        precondition(b.onCaption(t.id,midpoint(label)) && b.onCaption(t.id,midpoint(date)))
        precondition(b.marker(at:midpoint(date))?.title==t.title)
    }
    let last = sample.tasks.last!
    click(midpoint(b.chartDetails[last.id]!))
    precondition(b.selected==last.id && b.drag==nil)
    let saved = controller.plan
    let anchor = b.controls.first { $0.0 == "captionPicker" }!.1
    click(midpoint(anchor))
    let picker = b.labelPicker!
    precondition(picker.popup.isShown && picker.toggles.count == 6)
    checkLayout(picker.view,"Gantt label picker")
    precondition(picker.preview.stringValue == last.title+"   里程碑")
    let image = picker.view.bitmapImageRepForCachingDisplay(in:picker.view.bounds)!
    picker.view.cacheDisplay(in:picker.view.bounds,to:image)
    try image.representation(using:.png,properties:[:])!.write(to:fileURL(".work/native-tests/gantt-picker281.png"))
    picker.toggles[.owner]!.performClick(nil)
    precondition(b.captionMode == [.title,.duration,.owner] && picker.preview.stringValue.contains(last.owner))
    precondition(b.prefs.visibleCaptions == GanttField.standard && controller.plan == saved)
    picker.clear()
    _ = renderedImage(NSSize(width:1,height:1)) { b.draw(b.bounds) }
    precondition(b.chartLabels.isEmpty && b.chartDetails.isEmpty)
    picker.close()
    precondition(b.labelPicker == nil && b.captionMode == GanttField.standard && controller.plan == saved)
    b.select(5)
    controller.command("captionPicker")
    let fields = b.labelPicker!
    for f in [GanttField.owner,.progress,.status,.dates] { fields.toggles[f]!.performClick(nil) }
    precondition(fields.preview.stringValue.contains("5 天") && fields.preview.stringValue.contains("许明  ·  80%  ·  进行中"))
    precondition(fields.preview.stringValue.contains(b.schedule.dates[5]!.ganttDates))
    fields.commit()
    let updated = try readPlan(controller.plan.fileData())
    precondition(updated.layout?.captionFields == GanttField.allCases && updated.tasks == saved.tasks)
    try snap("gantt-custom281")
    controller.command("captionPicker")
    b.labelPicker!.restore()
    b.labelPicker!.commit()
    precondition(b.prefs.visibleCaptions == [.title,.duration] && b.prefs.captionFields == nil)
    for mode in GanttCaption.allCases {
        controller.command("caption/"+mode.rawValue)
        _ = renderedImage(NSSize(width:1,height:1)) { b.draw(b.bounds) }
        precondition(b.chartLabels.isEmpty == (mode == .none || mode == .dates))
        precondition(b.chartDetails.isEmpty == (mode == .none || mode == .title))
        let decoded = try readPlan(controller.plan.fileData())
        precondition(decoded.layout?.captions==mode)
        precondition(decoded.layout?.visibleCaptions == mode.fields)
    }
    controller.command("caption/default")
    precondition(b.prefs.captions == nil && b.prefs.visibleCaptions == GanttField.standard)
    var mixed = Plan(name:"甘特图标注验证",start:start)
    for fields in [
        ["title":"校准","duration":"1"],
        ["title":"固件验证和设备回归测试","duration":"15","progress":"45"],
        ["title":"确认交付","duration":"0","pred":"2FF"],
        ["title":"调试并验收第一批整机外观、镜头、包装和各附件的颜色一致性，记录复检结果再移交质量团队（包含返工复验、批次追溯与最终签收）","duration":"2","start":"2026-12-22"],
        ["title":"跨年交接","duration":"5","start":"2026-12-30"]
    ] { try mixed.change("add",fields:fields) }
    try display(mixed)
    precondition(b.schedule.dates[1]!.ganttDates=="12/14" && b.schedule.dates[5]!.ganttDates.contains("2027/"))
    let cross = mixed.tasks[4], span = b.schedule.dates[5]!
    precondition(span.end-span.start>4 && cross.ganttCaption(b.captionMode,dates:span.ganttDates)=="跨年交接   5 天")
    precondition(cross.ganttCaption([.owner],dates:span.ganttDates).isEmpty)
    precondition(cross.ganttCaption([.dates],dates:"待排") == "待排")
    precondition(cross.ganttDetails([.duration,.owner,.progress],dates:"待排") == ["5 天","0%"])
    for width in [1420,1110,820,620] {
        window.setContentSize(NSSize(width:width,height:620))
        for density in Density.allCases {
            b.prefs.density = density
            b.layoutSubtreeIfNeeded()
            _ = renderedImage(NSSize(width:1,height:1)) { b.draw(b.bounds) }
            for t in mixed.tasks {
                let r = b.barRect(t,b.indices[t.id]!)
                for frame in [b.chartLabels[t.id],b.chartDetails[t.id]].compactMap({ $0 }) {
                    precondition(frame.minX>b.split && frame.maxX<b.split+b.chartWidth)
                    for end in [true,false] { precondition(!frame.insetBy(dx:-4,dy:0).contains(b.linkHandle(r,end:end))) }
                }
            }
        }
    }
    window.setContentSize(NSSize(width:990,height:550))
    b.prefs.density = .compact
    try snap("gantt-narrow28")
    let point = midpoint(b.chartLabels[4]!)
    b.markerPoint = point; b.markerPopup = b.marker(at:point)
    precondition(b.markerPopup?.title==mixed.tasks[3].title && b.markerPopup?.detail.contains("2026-12-22")==true)
    try snap("gantt-long28")
    b.dismissMarker()
    window.setContentSize(frame.size)
    try display(sample)
    var dark:NSImage!
    NSAppearance(named:.darkAqua)!.performAsCurrentDrawingAppearance { dark = renderedImage(b.bounds.size) { b.draw(b.bounds) } }
    try png(dark).write(to:fileURL(".work/native-tests/gantt-dark28.png"))
    print("2.8.1: nested menus, finder, default work duration, six label fields, preview, cancel, reset, legacy modes and narrow widths OK")
}
do {
    // The sample's two predecessors of row 11 arrive together on a compressed timeline.
    b.select(nil)
    try snap("gantt-links281")
    let incoming = b.routes.filter { $0.target == 11 }
    precondition(incoming.map(\.link.id) == [10,9] && incoming.last!.critical && !incoming.first!.critical)
    let driver = incoming.last!, ordinary = incoming.first!
    precondition(driver.points.count == 3 && driver.points.last!.y < b.barRect(sample.tasks[10],b.indices[11]!).minY)
    let crossing = Point(x:driver.points[1].x,y:b.barRect(sample.tasks[9],b.indices[10]!).midY)
    precondition(b.chartDetails[10] != nil && !b.onCaption(10,crossing) && b.route(at:crossing)?.link.id == 9)
    // The incoming FF now continues into this FS along one shared straight stem.
    precondition(driver.contains(driver.points[1],within:0.3))
    precondition(b.routes.first(where:{ $0.target == 9 })!.points[1].x == driver.points[1].x)
    precondition(ordinary.points.last!.x < b.barRect(sample.tasks[10],b.indices[11]!).minX)
    for type in Relation.allCases {
        let link = Link(id:1,type:type,lag:0)
        let source = Rect(x:50,y:60,width:40,height:11)
        for y:CGFloat in [14,106] {
            let target = Rect(x:type == .SF ? 8:92,y:y,width:40,height:11)
            let route = DependencyRoute(link:link,target:2,from:source,to:target,height:23)
            precondition(route.points.first!.x == (type == .FS || type == .FF ? source.maxX:source.minX))
            precondition(!route.contains(route.points[1],within:0.3),"unshared elbow should stay rounded")
            let tip = route.points.last!
            precondition(type == .SF || type == .FF ? tip.x>target.midX:tip.x<target.midX)
            precondition(route.contains(tip,within:0.5))
            if type == .FS || type == .SF {
                let between = Rect(x:target.minX,y:source.minY+(y-source.minY)/2,width:40,height:11)
                let bypass = DependencyRoute(link:link,target:2,from:source,to:target,height:23,bars:[3:between])
                precondition(route.points.count==3 && bypass.points.count==6)
                precondition(!between.contains(Point(x:bypass.points[3].x,y:between.midY)))
            } else {
                let barrier = Rect(x:25,y:(source.midY+y)/2,width:126,height:10)
                let bypass = DependencyRoute(link:link,target:2,from:source,to:target,height:23,bars:[3:barrier])
                let elbow = bypass.points[1].x
                precondition(type == .FF ? elbow>barrier.maxX:elbow<barrier.minX)
            }
        }
    }
    // A milestone, the material deadline and production share the same finish column.
    for unit:CGFloat in [0.25,1,2,3,4,8,12,18,23,32,44] {
        b.zoom = unit
        b.chartScroll = 0
        b.chartScroll = b.x(b.schedule.dates[14]!.end)-b.split-b.chartWidth/2
        b.clamp()
        _ = renderedImage(NSSize(width:1,height:1)) { b.draw(b.bounds) }
        let group = b.routes.filter { (14...16).contains($0.target) }
        precondition(group.count == 4 && Set(group.map { $0.points[1].x }).count == 1,"split stem at \(unit)")
        let arrivals = group.filter { $0.target==16 }
        precondition(arrivals[0].points.last == arrivals[1].points.last)
        let stem = group.first { $0.target == 15 }!
        let junction = Point(x:stem.points[1].x,y:(stem.points[1].y+stem.points[2].y)/2)
        let front = b.route(at:junction)!
        let choices = b.sharedRoutes(front,at:junction)
        precondition(Set(choices.map(\.target)) == [15,16] && choices.allSatisfy { $0.link.id == 14 })
        let menu = b.dependencyMenu(front,at:junction)
        precondition(menu.items.count == 2 && menu.items.allSatisfy { $0.submenu?.item(withTitle:"解除依赖") != nil })
        precondition(!b.onCaption(14,stem.points[1]) && !b.onCaption(15,stem.points[2]))
        if unit == 12 { try snap("gantt-shared291") }
    }
    b.chartScroll = 0
    b.zoom = 44
    b.chartScroll = b.x(b.schedule.dates[11]!.start)-b.split-b.chartWidth/2
    b.clamp()
    try snap("gantt-critical281")
    let joined = b.routes.filter { $0.target == 11 }
    precondition(joined.first!.points.last == joined.last!.points.last && joined.last!.critical)
    let shared = joined.last!.points.last!
    let sharedPoint = Point(x:shared.x-6,y:shared.y)
    precondition(b.route(at:sharedPoint)?.link.id == 9)
    precondition(b.sharedRoutes(joined.last!,at:sharedPoint).count == 1)
    let turn = b.routes.first { $0.target==9 }!.points[2]
    precondition(!b.onCaption(9,turn))

    var overlap = Plan(name:"合流检查",start:start)
    try overlap.change("add",fields:["title":"关键备料","duration":"3"])
    try overlap.change("add",fields:["title":"运输准备","duration":"1"])
    try overlap.change("add",fields:["title":"装配确认","duration":"2","pred":"1FS+2,2FS"])
    try display(overlap,playIntro:true)
    // The shared segment has no ink until both bars have appeared. Observe
    // the actual opening clock, then sample the settled colours below.
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        _ = renderedImage(b.bounds.size) { b.draw(b.bounds) }
        let intro = b.feedback!.flow!
        precondition(b.routes.count==2 && b.routes.allSatisfy { intro.stroke(for:$0)!.line.isEmpty })
        let limit = Date(timeIntervalSinceNow:2)
        var moving = false
        while let flow = b.feedback?.flow,Date()<limit {
            if flow.progress>0 && flow.progress<0.8 {
                moving = b.routes.allSatisfy { flow.stroke(for:$0)?.tip != nil }
            }
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.02))
        }
        precondition(moving && b.feedback==nil && b.feedbackClock==nil)
    }
    b.select(2)
    for density in Density.allCases {
        b.prefs.density = density
        for order in [false,true] {
            controller.plan.tasks[2].links.reverse()
            _ = renderedImage(NSSize(width:1,height:1)) { b.draw(b.bounds) }
            let branch = b.routes.first!, trunk = b.routes.last!
            precondition(branch.link.id == 2 && trunk.link.id == 1 && branch.related && !trunk.related)
            precondition(branch.points[1].x == trunk.points[1].x && branch.points.last == trunk.points.last)
            let common = Point(x:branch.points[1].x,y:(branch.points[1].y+branch.points[2].y)/2)
            let free = Point(x:(branch.points[0].x+branch.points[1].x)/2,y:branch.points[0].y)
            precondition(b.route(at:free)?.link.id == 2)
            b.hoveredRoute = order ? branch:nil
            let patch = renderedImage(NSSize(width:8,height:8)) {
                let shift = NSAffineTransform()
                shift.translateX(by:4-common.x,yBy:4-common.y)
                shift.concat()
                b.draw(b.bounds)
            }
            let bitmap = NSBitmapImageRep(data:patch.tiffRepresentation!)!
            let color = bitmap.colorAt(x:bitmap.pixelsWide/2,y:bitmap.pixelsHigh/2)!.usingColorSpace(.sRGB)!
            precondition(color.redComponent-color.blueComponent>0.15,"ordinary link covers the critical path")
            precondition(b.route(at:common)?.link.id == 1 && b.route(at:common)?.critical == true)
            b.hoveredRoute = b.route(at:common)
            let hint = b.marker(at:common)
            precondition(hint?.title.contains("关键路径") == true && hint?.detail.contains("关键备料") == true)
            b.hoveredRoute = nil
        }
    }
    // Sample the unshared part of the ordinary branch, as painted on screen.
    // Selecting the other predecessor used to halve the opacity of this line.
    let plain = b.routes.first!, key = b.routes.last!
    let probe = Point(x:(plain.points[0].x+plain.points[1].x)/2,y:plain.points[0].y)
    func luminance(_ color:NSColor) -> CGFloat {
        let c = color.usingColorSpace(.sRGB)!
        func linear(_ x:CGFloat) -> CGFloat { x<=0.04045 ? x/12.92:pow((x+0.055)/1.055,2.4) }
        return 0.2126*linear(c.redComponent)+0.7152*linear(c.greenComponent)+0.0722*linear(c.blueComponent)
    }
    func branchLuminance(scale:CGFloat = 1) -> CGFloat {
        // Use a known color space instead of the current display's ICC profile.
        let pixel = CGContext(data:nil,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
                              space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext:pixel,flipped:true)
        pixel.translateBy(x:0.5-probe.x*scale,y:0.5+probe.y*scale)
        pixel.scaleBy(x:scale,y:-scale)
        b.draw(b.bounds)
        let rgb = pixel.data!.assumingMemoryBound(to:UInt8.self)
        return luminance(NSColor(srgbRed:CGFloat(rgb[0])/255,green:CGFloat(rgb[1])/255,blue:CGFloat(rgb[2])/255,alpha:1))
    }
    for mode in [NSAppearance.Name.aqua,.darkAqua] {
        NSAppearance(named:mode)!.performAsCurrentDrawingAppearance {
            b.select(nil)
            let idle = branchLuminance()
            for background in [Ink.paper,Ink.off,Ink.stage,Ink.focus] {
                let base = luminance(background)
                precondition((max(base,idle)+0.05)/(min(base,idle)+0.05)>=3,"faint ordinary link in \(mode)")
            }
            // Minimum page zoom on 1× and 2× displays.
            for scale:CGFloat in [0.7,1.4] {
                precondition(abs(branchLuminance(scale:scale)-idle)<0.01)
                precondition(abs(b.routes[0].weight*scale-1.25*max(1,scale))<0.001)
            }
            b.select(1)
            precondition(abs(branchLuminance()-idle)<0.01)
            b.select(nil)
            b.hoveredRoute = key
            precondition(abs(branchLuminance()-idle)<0.01)
            b.hoveredRoute = nil
        }
    }
    print("2.9.2: ordinary links retain contrast in light and dark mode during selection and hover OK")
    b.prefs.critical = false
    _ = renderedImage(NSSize(width:1,height:1)) { b.draw(b.bounds) }
    precondition(!b.routes.contains(where:\.critical))
    try display(sample)
    print("2.8.1: shared stem stays red and clickable in both link orders, all densities, active and hovered links OK")
}
do {
    let day = try Day("2027-01-01")
    b.today = day
    var p = Plan(name:"跨年排期",start:day-5,calendar:WorkCalendar(preset:"none",weekend:[]))
    for delta in -4...4 {
        p.tasks.append(Task(id:p.nextId,title:"任务 \(p.nextId)",start:day+delta))
        p.nextId += 1
    }
    p.tasks += [
        Task(id:10,title:"跨过今天",duration:10,start:day-5,progress:25),
        Task(id:11,title:"首发",duration:0,start:day),
        Task(id:12,title:"完成",start:day,progress:100),
        Task(id:13,title:"未定",unscheduled:true),
        Task(id:14,title:"等前置",links:[Link(id:13,type:.FS,lag:0)]),
        Task(id:15,title:"有阻碍",duration:3,start:day-2,blocked:"等确认")
    ]
    p.nextId = 16
    try display(p)
    precondition(b.highlightToday && controller.actionIndex().first { $0.key=="highlightToday" }?.checked==true)
    let saved = controller.plan
    let focus = p.tasks.map(b.todayFocus)
    precondition(focus.map { $0?.offset } == [nil,-3,-2,-1,0,1,2,3,nil,0,0,nil,nil,nil,0])
    precondition(focus[9]!.label.contains("包含今天") && focus[14]!.label.contains("今天结束"))
    precondition(focus[3]!.label.contains("昨天") && focus[5]!.label.contains("明天"))
    let weekend = try Day("2027-01-03")
    let span = Span(start:day,end:day+3)
    precondition(TodayFocus(span,today:weekend)?.offset==0 && TodayFocus(span,today:weekend+1)?.offset==0)
    precondition(TodayFocus(span,today:day-1)?.offset==1 && TodayFocus(span,today:day+4)?.offset == -1)
    let dateBadge = Point(x:b.x(day)+b.unit/2,y:b.top+29)
    precondition(b.marker(at:dateBadge)?.title.contains(day.description)==true)
    let cell = b.cell(.id,b.indices[5]!)
    precondition(b.marker(at:midpoint(cell))?.detail.contains("前后 3 天")==true)
    precondition(b.marker(at:Point(x:8,y:cell.midY))?.title=="移动任务")
    precondition(b.marker(at:midpoint(b.cell(.id,b.indices[12]!)))==nil)
    // Sample the fill clear of the digits, keeping the actual table/selection drawing in the test.
    for theme in [NSAppearance.Name.aqua,.darkAqua] {
        NSAppearance(named:theme)!.performAsCurrentDrawingAppearance {
            let image = renderedImage(NSSize(width:60,height:b.rowH*9)) {
                NSGraphicsContext.current!.cgContext.translateBy(x:0,y:-b.body)
                b.draw(b.bounds)
            }
            let bits = NSBitmapImageRep(data:image.tiffRepresentation!)!
            func warmth(_ row:Int) -> CGFloat {
                let x = Int((cell.midX-3)*CGFloat(bits.pixelsWide)/60)
                let y = Int((CGFloat(row)+0.5)*CGFloat(bits.pixelsHigh)/9)
                let c = bits.colorAt(x:x,y:y)!.usingColorSpace(.sRGB)!
                return c.redComponent-c.blueComponent
            }
            for step in 1...4 {
                precondition(warmth(4-step)<warmth(5-step) && warmth(4+step)<warmth(3+step))
            }
        }
    }
    b.select(5)
    let before = b.workspace
    let other = Planner()
    other.owner = controller
    other.board = Board(other,frame:frame)
    other.ready = true
    controller.otherWindows.append(other)
    controller.command("highlightToday")
    precondition(!b.highlightToday && !other.board.highlightToday && !Planner().highlightToday)
    precondition(p.tasks.allSatisfy { b.todayFocus($0)==nil } && b.marker(at:midpoint(cell))==nil)
    other.command("highlightToday")
    controller.otherWindows.removeLast()
    precondition(b.highlightToday && Planner().highlightToday && controller.plan==saved && b.workspace==before)
    b.prefs.view = .table
    precondition(b.marker(at:midpoint(cell))?.title=="安排在今天")
    b.today = day+1
    precondition(b.todayFocus(p.tasks[4])?.offset == -1 && b.todayFocus(p.tasks[5])?.offset==0)
    b.today = .today-1
    NotificationCenter.default.post(name:.NSCalendarDayChanged,object:nil)
    precondition(b.today == .today && controller.plan==saved)
    try display(sample)
    print("2.8.2: today, calendar offsets, light/dark emphasis, completed/pending tasks, tooltips, rollover and shared local toggle OK")
}
let header = Point(x:b.split+170,y:b.top+29)
let body = Point(x:header.x,y:b.body+30)
b.select(3,.owner)
b.prefs.scale = .day; b.clamp()
wheel(header,-2)
precondition(b.chartScroll>0 && b.scrollY==0)
let offset = b.chartScroll
wheel(body,-1,.maskShift)
precondition(b.chartScroll>offset)
let position = (body.x-b.axisX)/b.unit, unit = b.unit
wheel(body,1,.maskAlternate)
precondition(b.pageZoom==1 && b.unit>unit && abs((body.x-b.axisX)/b.unit-position)<0.001 && b.selected==3)
let enlarged = b.unit
let timeline = b.zoom
let originalHeight = b.convert(b.cell(.title,b.indices[3]!),to:nil).height
let tablePoint = Point(x:102,y:body.y)
wheel(tablePoint,1,.maskCommand)
let newHeight = b.convert(b.cell(.title,b.indices[3]!),to:nil).height
precondition(b.pageZoom>1 && newHeight>originalHeight && b.unit==enlarged && b.zoom==timeline && b.selected==3)
wheel(Point(x:b.split+120,y:b.body+28),-1,.maskCommand)
precondition(abs(b.pageZoom-1)<0.001 && b.unit==enlarged)
wheel(tablePoint,1,.maskAlternate)
precondition(b.unit>enlarged && b.pageZoom==1)
wheel(tablePoint,-1,.maskAlternate)
precondition(abs(b.unit-enlarged)<0.001 && b.pageZoom==1)
let homePosition = b.workspace
b.prefs.view = .table; b.clamp()
wheel(tablePoint,1,.maskCommand)
precondition(b.pageZoom>1 && !b.gantt && b.zoom==homePosition.zoom)
key(24,"=",.command)
precondition(abs(b.pageZoom-1.2)<0.001)
key(27,"-",.command)
precondition(abs(b.pageZoom-1.1)<0.001)
try snap("table-zoom231")
let reset = b.controls.first { $0.0=="key/pageReset" }!.1
click(midpoint(reset))
precondition(b.pageZoom==1 && !b.gantt && b.selected==3 && b.column == .owner)
b.prefs.view = .gantt; b.restore(homePosition)
b.select(3,.title); b.beginEdit("正在编辑")
let active = b.editor!
let liveText = active.currentEditor()?.string ?? active.stringValue
wheel(midpoint(active.frame),-32,.maskCommand,units:.pixel)
precondition(b.pageZoom<1 && b.editor===active && (active.currentEditor()?.string ?? active.stringValue)==liveText)
controller.command("pageReset")
precondition(b.pageZoom==1 && b.editor===active && b.selected==3)
b.finishEdit(cancel:true)
b.restore(homePosition)
try snap("axis-after-zoom231")
click(header)
precondition(b.axisFocused)
let scroll = b.chartScroll
key(124,"\u{f703}")
precondition(abs(b.chartScroll-scroll-b.unit)<0.01)
key(124,"\u{f703}",.shift)
precondition(abs(b.chartScroll-scroll-8*b.unit)<0.01)
key(53,"\u{1b}")
precondition(!b.axisFocused && b.selected==3 && b.column == .owner)
key(24,"=",[.option,.command])
precondition(b.unit>enlarged && b.pageZoom==1)
key(27,"-",[.option,.command])
precondition(abs(b.unit-enlarged)<0.001)
let initialScroll = b.chartScroll
let other = Point(x:header.x-62,y:header.y)
func middle(_ type:CGEventType,_ p:Point) -> NSEvent {
    let screen = Point(x:p.x,y:NSScreen.screens[0].frame.height-b.convert(p,to:nil).y)
    return NSEvent(cgEvent:CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:screen,mouseButton:.center)!)!
}
b.otherMouseDown(with:middle(.otherMouseDown,header))
b.otherMouseDragged(with:middle(.otherMouseDragged,other))
b.otherMouseUp(with:middle(.otherMouseUp,other))
precondition(b.panOrigin == nil && abs(b.chartScroll-initialScroll-62)<0.001 && sample==controller.plan)
controller.command("fit")
wheel(header,-2)
precondition(b.chartScroll==0 && b.chartHorizontal.isHidden && b.notification.contains("全程"))
// Fit to window must not silently undo a page zoom or change the date granularity.
let fitted = b.unit
wheel(Point(x:b.split+160,y:b.body+70),1,.maskCommand)
precondition(abs(b.unit-fitted)<0.00001 && b.maxChart>0 && b.pageZoom>1)
let pageScene = b.workspace
let roundTrip = try JSONDecoder().decode(Workspace.self,from:encoder.encode(pageScene))
controller.command("pageReset")
precondition(b.pageZoom==1 && b.zoom==nil && b.maxChart==0)
b.restore(roundTrip)
precondition(b.pageZoom>1 && abs(b.unit-fitted)<0.00001)
let keyboard = { (key:String,code:UInt16,mods:NSEvent.ModifierFlags) -> Bool in
    let e = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:mods,timestamp:0,windowNumber:window.windowNumber,context:nil,characters:key,charactersIgnoringModifiers:key,isARepeat:false,keyCode:code)!
    let menu = app.mainMenu!.item(withTitle:"显示")!.submenu!
    return menu.performKeyEquivalent(with:e)
}
precondition(keyboard("0",29,.command) && b.pageZoom==1 && b.zoom==nil)
precondition(keyboard("=",24,[.option,.command]) && b.pageZoom==1 && b.unit>fitted)
precondition(keyboard("0",29,[.option,.command]) && b.pageZoom==1 && b.zoom==nil)
// AppKit may constrain the requested window width to the desktop's available space.
for _ in 0..<14 { wheel(tablePoint,1,.maskCommand) }
precondition(b.pageZoom==2 && b.bounds.width==b.frame.width/2 && b.bounds.height==b.frame.height/2 && b.notification.contains("200%"))
window.setContentSize(NSSize(width:620,height:500))
b.layoutSubtreeIfNeeded()
precondition(b.pageZoom<=b.maxPageZoom && b.bounds.width>=410 && b.fieldWidth>70 && b.chartWidth>=130)
wheel(tablePoint,1,.maskCommand)
precondition(b.notification.contains("拉大窗口") && b.pageZoom==b.maxPageZoom)
try snap("narrow-zoom231")
for _ in 0..<12 { wheel(tablePoint,-1,.maskCommand) }
precondition(b.pageZoom==0.7 && b.notification.contains("70%"))
wheel(tablePoint,1,.maskCommand)
precondition(b.pageZoom>0.7)
window.setContentSize(frame.size)
controller.command("pageReset")
controller.command("fit")
precondition(b.pageZoom==1 && b.bounds.size==b.frame.size && b.zoom==nil)
do {
    try display(sample)
    b.select(3)
    let resign = Notification(name:NSWindow.didResignKeyNotification,object:window)
    let cell = midpoint(b.cell(.title,b.indices[3]!))
    let chart = Point(x:b.split+62,y:cell.y)
    let original = b.workspace
    // A different window gets mouse-up after the user switches away mid-click or mid-drag.
    for p in [cell,Point(x:b.split,y:cell.y),header,midpoint(b.barRect(b.chosen!,b.indices[3]!))] {
        b.mouseDown(with:mouse(.leftMouseDown,p))
        precondition(b.drag != nil)
        controller.windowDidResignKey(resign)
        precondition(b.drag==nil && b.reorder==nil)
        wheel(p,1,.maskCommand)
        precondition(abs(b.pageZoom-1.1)<0.00001)
        controller.command("pageReset")
    }
    b.otherMouseDown(with:middle(.otherMouseDown,chart))
    precondition(b.panOrigin != nil)
    controller.windowDidResignKey(resign)
    precondition(b.panOrigin==nil && b.workspace==original)
    wheel(chart,-1,.maskCommand)
    precondition(abs(b.pageZoom-0.9)<0.00001 && b.plan==sample)
    controller.command("pageReset")
    b.select(3,.duration)
    let r = b.cell(.duration,b.indices[3]!)
    b.mouseDown(with:mouse(.leftMouseDown,Point(x:r.maxX-6,y:r.minY+5)))
    let repeatTimer = b.repeatStep!
    controller.windowDidResignKey(resign)
    precondition(!repeatTimer.isValid && b.proposed==nil && b.plan==sample)
    b.select(3)
    // A single point, a fractional line and a horizontal-only wheel must all register.
    wheel(cell,0,.maskCommand) { $0.setIntegerValueField(.scrollWheelEventPointDeltaAxis1,value:3) }
    precondition(abs(b.pageZoom-1.1)<0.00001)
    wheel(cell,0,.maskCommand) { $0.setIntegerValueField(.scrollWheelEventDeltaAxis2,value:-1) }
    precondition(abs(b.pageZoom-1)<0.00001)
    wheel(cell,0,.maskCommand,units:.pixel) { $0.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1,value:0.125) }
    precondition(abs(b.pageZoom-1.01)<0.00001)
    wheel(cell,-1,.maskCommand,units:.pixel)
    precondition(abs(b.pageZoom-1)<0.00001)
    wheel(cell,1,.maskCommand,units:.pixel) { $0.setIntegerValueField(.scrollWheelEventScrollPhase,value:1) }
    precondition(abs(b.pageZoom-1.003125)<0.00001)
    wheel(cell,0,.maskCommand,units:.pixel) { $0.setIntegerValueField(.scrollWheelEventScrollPhase,value:4) }
    controller.command("pageReset")
    let other = Planner()
    other.owner = controller
    controller.otherWindows.append(other)
    other.window = NSWindow(contentRect:frame,styleMask:[.titled,.resizable],backing:.buffered,defer:false)
    other.window.isReleasedWhenClosed = false
    other.window.delegate = other
    other.board = Board(other,frame:frame)
    other.window.contentView = other.board
    #if APLUS_BACKGROUND_TESTS
    other.window.prepareForBackgroundTest()
    #else
    other.window.alphaValue = 0
    #endif
    other.window.orderBack(nil)
    try other.usePlan(sample,sample:true)
    for _ in 0..<25 {
        wheel(cell,3,.maskCommand)
        wheel(cell,-1,.maskCommand,on:other.board)
        precondition(abs(b.pageZoom-1.1)<0.00001 && abs(other.board.pageZoom-0.9)<0.00001)
        wheel(Point(x:b.split+20,y:cell.y),-1,.maskCommand)
        wheel(cell,1,.maskCommand,on:other.board)
    }
    precondition(b.pageZoom==1 && other.board.pageZoom==1 && b.workspace==original)
    other.window.close()
    precondition(!controller.otherWindows.contains { $0 === other })
    b.present()
    let overlay = b.presentation!
    overlay.mouseDown(with:mouse(.leftMouseDown,chart))
    overlay.mouseDragged(with:mouse(.leftMouseDragged,Point(x:chart.x+5,y:chart.y+8)))
    let ink = overlay.strokes[0].points, originalAxis = b.axisX
    wheel(chart,1,.maskCommand)
    precondition(b.pageZoom>1 && overlay.frame==b.bounds && overlay.strokes[0].column==nil)
    precondition(overlay.strokes[0].points==ink && abs(ink[0].x+originalAxis-chart.x)<0.01)
    overlay.finish()
    precondition(b.workspace==original && b.plan==sample)
    controller.command("insertHere")
    let draft = b.editor!
    let editor = draft.currentEditor() as! NSTextView
    editor.string = "连续录入测试"
    wheel(midpoint(draft.frame),1,.maskCommand)
    wheel(midpoint(draft.frame),0,units:.pixel) { $0.setIntegerValueField(.scrollWheelEventScrollPhase,value:4) }
    precondition(b.editor===draft && editor.string=="连续录入测试" && b.pageZoom>1)
    let ratio = b.pageZoom, unit = b.unit
    precondition(b.control(draft,textView:editor,doCommandBy:#selector(NSResponder.insertNewline(_:))))
    precondition(b.pageZoom==ratio && b.unit==unit && b.draftBase != nil && b.editor !== draft)
    wheel(cell,1,.maskAlternate)
    let newUnit = b.unit
    b.finishEdit(cancel:true)
    precondition(b.pageZoom==ratio && newUnit>unit && b.unit==newUnit && b.plan.tasks.count==sample.tasks.count+1)
    try display(sample)
    print("2.8.3: interrupted drags, precision wheels, windows, presentation, end events and draft zoom OK")
}
// At four points per day each weekly date spans the following weekend.
b.zoom = 4
try snap("axis-week-labels23")
func weekHeading() throws -> Data {
    let size = NSSize(width:b.chartWidth,height:b.body-b.top)
    return try png(renderedImage(size) {
        NSGraphicsContext.current!.cgContext.translateBy(x:-b.split,y:-b.top)
        b.timeline(0..<0)
    })
}
let weekendHeading = try weekHeading()
controller.plan.calendar = WorkCalendar(preset:"none",weekend:[])
let allWeekdays = try weekHeading()
precondition(weekendHeading==allWeekdays,"Weekend shading obscured a weekly label")
controller.plan.calendar = sample.calendar
b.zoom = nil
// Reproduce the four-button date row and test its shorter and longer variants.
do {
    var plan = Plan(name:String(repeating:"研发项目计划",count:16),start:start)
    for fields in [["title":"初步设计","owner":"张一、张二、张三、张四、张五、张六"],
                   ["title":"任务名称示例","duration":"3","pred":"1","start":"2026-12-16"],
                   ["title":"里程碑","duration":"0","pred":"2","start":"2026-12-21"],
                   ["title":"完成任务","actual":"2026-12-15"]] {
        try plan.change("add",fields:fields)
    }
    try display(plan)
    b.select(2)
    for (i,c,n) in [(1,Column.start,4),(1,.end,3),(2,.end,4),(3,.actual,3),(0,.actual,2),(0,.start,3)] {
        let date = TaskDate(board:b,task:plan.tasks[i],column:c)
        _ = date.view
        let buttons = date.view.subviews.compactMap { $0 as? NSButton }.filter { !($0 is NSPopUpButton) }
        precondition(buttons.count==n && date.accept.keyEquivalent=="\r")
        for day in [start+3,start+5] {
            date.grid.navigate(day)
            checkLayout(date.view,"\(c.rawValue) \(day)")
            for button in buttons {
                let p = midpoint(button.frame)
                precondition(date.view.hitTest(p) === button)
            }
        }
        if c != .actual { precondition(date.accept.title=="选择安排") }
        b.clearPreview()
    }
    for c in [Column.owner,.note,.remaining,.id,.status] {
        let menu = CellMenu(b,plan.tasks[1],c)
        checkLayout(menu.view,c.rawValue)
    }
    b.select(3,.status,extend:true)
    let multiple = CellMenu(b,plan.tasks[1],.status)
    checkLayout(multiple.view,"multiple status")
    b.select(2)
    func checkControls() {
        b.layoutSubtreeIfNeeded()
        _ = renderedImage(NSSize(width:1,height:1)) { b.draw(b.bounds) }
        var controls = b.controls
        for view in b.subviews where !view.isHidden && !view.frame.isEmpty {
            controls.append((String(describing:type(of:view)),view.frame,""))
        }
        for (i,a) in controls.enumerated() {
            precondition(b.bounds.contains(a.1),"Outside board: \(a.0) at \(b.bounds)")
            for other in controls.dropFirst(i+1) {
                precondition(!a.1.intersects(other.1),"\(a.0) covers \(other.0) at \(b.bounds)")
            }
        }
        precondition(controls.contains { $0.0=="captionPicker" } == b.gantt)
        for key in ["insertHere","addMore","feishu","toggleCompleted"] + (b.gantt ? ["captionPicker"]:[]) {
            let rect = controls.first { $0.0==key }!.1
            precondition(b.controlAt(midpoint(rect))?.0==key)
        }
    }
    for mode in [false,true] {
        if mode { b.find() }
        for width in [410,449,450,515,619,620,660,661,749,750,825,1079,1080,1081,1099,1100,1141,1142,1149,1150,1237,1238,1319,1320,1440,2641] {
            window.setContentSize(NSSize(width:width,height:550))
            for view in [PlanLayout.View.table,.gantt] {
                b.prefs.view = view; b.needsLayout = true
                checkControls()
            }
        }
    }
    b.clearFilter()
    window.setContentSize(NSSize(width:820,height:640))
    b.resizePage(to:2)
    b.zoom = 14
    b.chartScroll = 0
    checkControls()
    let actualX = b.x(start+1)+b.unit/2
    precondition(!b.chartLabels[4]!.insetBy(dx:-4,dy:0).contains(Point(x:actualX,y:b.chartLabels[4]!.midY)))
    controller.beginTrial()
    b.flash("临时提示不会挡住采用试排")
    checkControls()
    precondition(!b.onDivider(Point(x:b.split,y:b.body+b.bodyH+25)))
    precondition(b.controls.first { $0.0=="footerInfo" }!.1.minY >= b.bounds.height-b.foot)
    b.select(2,.owner)
    b.beginEdit("张")
    for i in 0..<6 {
        _ = renderedImage(NSSize(width:1,height:1)) { b.draw(b.bounds) }
        let area = Rect(x:0,y:b.body,width:b.bounds.width-12,height:b.bodyH)
        precondition(b.hints.count==6 && b.hintIndex==i && !b.hintFrames[i].isEmpty)
        for rect in b.hintFrames where !rect.isEmpty {
            precondition(area.contains(rect) && !rect.intersects(b.editor!.frame))
        }
        if i<5 { wheel(midpoint(b.hintFrames[i]),-1) }
    }
    let last = b.hints[5].fields["owner"]!
    click(midpoint(b.hintFrames[5]))
    precondition(b.plan.tasks[1].owner==last)
    _ = controller.endTrial(adopt:false)
    precondition(controller.plan==plan)
    window.setContentSize(frame.size)
    try display(sample)
    print("2.3.3: date actions, cell editors, 104 toolbar layouts, trial, suggestions and Gantt labels OK")
}

do {
    let tasks = [Task(id:1,title:"项目"),
                 Task(id:2,title:"资料归档",progress:100),
                 Task(id:3,title:"设计"),
                 Task(id:4,title:"通过评审",progress:100),
                 Task(id:5,title:"评审记录",progress:100,parentId:4),
                 Task(id:6,title:"打样",links:[Link(id:4,type:.FS,lag:0)]),
                 Task(id:7,title:"验收",progress:100),
                 Task(id:8,title:"交付")]
    let full = Plan(version:2,name:"隐藏与层级",start:start,nextId:9,tasks:tasks)
    try display(full)
    try snap("completed-visible")
    let toggle = b.controls.first { $0.0=="toggleCompleted" }!.1
    click(midpoint(toggle))
    precondition(keyboard("4",21,.command) && !b.hideCompleted)
    precondition(keyboard("4",21,.command))
    precondition(b.hideCompleted && b.browsing && b.plan==full && controller.past.isEmpty)
    precondition(Set(b.indices.keys)==[1,3,6,8] && b.hiddenCompleted.count==4)
    b.select(3); b.select(6,.title,extend:true)
    precondition(b.selection==[3,6])
    try snap("completed-focus")
    b.adjust(.indent)
    precondition(b.plan.tasks.map(\.id)==[1,3,4,5,6,2,7,8])
    precondition(b.plan.tasks.map(\.parentId)==[nil,1,1,4,1,nil,nil,nil])
    precondition(b.selection==[3,6] && b.schedule.outline.predecessors(b.plan.tasks[4])=="3FS")
    let nested = b.plan
    b.folded.insert(1); b.refreshDisclosure()
    precondition(Set(b.indices.keys)==[1,8])
    b.folded.removeAll(); b.refreshDisclosure()
    b.select(3); b.select(6,.title,extend:true)
    b.adjust(.outdent)
    precondition(b.plan.tasks.map(\.id)==[1,3,4,5,6,2,7,8] && b.plan.tasks.map(\.parentId)==[nil,nil,nil,4,nil,nil,nil,nil])
    controller.undo(false)
    precondition(b.plan==nested && b.hideCompleted && b.selection==[3,6])
    controller.command("toggleCompleted")
    controller.undo(false)
    precondition(b.plan==full && !b.hideCompleted && b.indices.count==8)
    controller.command("toggleCompleted")
    controller.undo(true)
    precondition(b.plan==nested && b.hideCompleted)
    controller.undo(false)
    b.select(3); b.select(6,.title,extend:true)
    b.startReorder(.zero)
    precondition(b.reorder!.block.indices==IndexSet(integersIn:2..<6))
    precondition(b.reorder!.block.hiddenCount==2 && b.reorder!.block.moveCount.contains("含 2 项已隐藏"))
    b.stopReorder()
    b.adjust(.down)
    precondition(b.plan.tasks.map(\.id)==[1,2,7,8,3,4,5,6] && b.plan.tasks.last?.links.first?.id==4)
    controller.undo(false)
    b.select(3); b.select(6,.owner,extend:true)
    try b.fill(.owner,values:["验证"])
    precondition(b.plan.tasks.filter { $0.owner=="验证" }.map(\.id)==[3,6])
    b.select(3,.progress)
    controller.command("done")
    precondition(b.hideCompleted && b.selected==6 && b.indices[3]==nil)
    controller.undo(false)
    b.select(6)
    controller.command("insertHere")
    precondition(b.editingID==9 && b.plan.tasks[5].id==9 && b.hideCompleted)
    b.finishEdit(cancel:true)
    let file = controller.url!, library = try Library()
    try library.store(b.workspace,for:file)
    let scene = try library.workspace(for:file)!
    precondition(scene.hideCompleted==true)
    b.jumpToTask(4)
    precondition(b.selected==4 && !b.hideCompleted)
    b.cancelOperation(nil)
    precondition(b.hideCompleted && b.selected==6)
    var branch = full
    branch.tasks[4].progress = 0
    try display(branch)
    b.toggleCompleted()
    precondition(b.indices[4] != nil && b.indices[5] != nil)
    b.select(5)
    controller.command("done")
    precondition(b.selected==6 && b.indices[4]==nil && b.indices[5]==nil)
    b.selectAll(nil)
    controller.command("done")
    precondition(b.rows.isEmpty && b.selection.isEmpty && b.hideCompleted)
    try snap("completed-all")
    click(midpoint(b.controls.first { $0.0=="showCompleted" }!.1))
    precondition(!b.hideCompleted && b.indices.count==8)
    try display(full)
    b.toggleCompleted()
    b.select(1)
    controller.remove()
    precondition(b.hideCompleted && b.selected==3 && b.selection==[3])
    controller.undo(false)
    b.select(3)
    b.folded = [4]; b.refreshDisclosure()
    controller.command("filter/已完成")
    precondition(!b.hideCompleted && Set(b.indices.keys)==[2,4,5,7])
    precondition(b.filterHits == [2,5,7] && b.folded == [4])
    b.selectAll(nil)
    precondition(b.selection == [2,5,7] && b.selectedTasks.map(\.id) == [2,5,7])
    b.select(2); b.select(7,.owner,extend:true)
    precondition(b.selection == [2,5,7])
    try b.fill(.owner,values:["仅匹配任务"])
    precondition(b.plan.tasks.filter { $0.owner=="仅匹配任务" }.map(\.id) == [2,5,7])
    controller.undo(false)
    b.clearFilter()
    precondition(b.folded == [4] && b.indices[5] == nil && b.plan == full)
    b.query = "评审记录"; b.refresh()
    precondition(Set(b.indices.keys) == [4,5] && b.filterHits == [5])
    b.selectFirstMatch()
    precondition(b.selected == 5)
    b.query = "#4"; b.refresh(); b.selectFirstMatch()
    precondition(b.selected == 4 && b.filterHits == [4])
    b.clearFilter()
    b.folded.removeAll(); b.refreshDisclosure()
    controller.command("filter/已完成")
    controller.command("toggleCompleted")
    precondition(b.hideCompleted && b.browsing)
    var mixed = full
    mixed.tasks[3].phase = "独立阶段"; mixed.tasks[4].phase = "独立阶段"
    let outline = try TaskOutline(mixed.tasks)
    precondition(outline.block([3,6],bridging:outline.completedBranches).roots==[2,5])
    precondition(outline.block([1,6],bridging:outline.completedBranches).roots==[0,5])
    mixed.tasks[0].phase = "首段"; mixed.tasks[1].phase = "首段"
    mixed.tasks[2].phase = "首段"
    mixed.tasks[5].phase = "后段"; mixed.tasks[6].phase = "后段"; mixed.tasks[7].phase = "后段"
    try display(mixed)
    guard case .group(let phase) = b.rows[0] else { fatalError() }
    b.toggleCompleted()
    guard case .group(let visible) = b.rows[0] else { fatalError() }
    precondition(visible.progress==33 && visible.span==phase.span && visible.count==3 && b.rows.count==6)
    b.collapsed.insert(visible.key); b.refreshDisclosure()
    guard case .group(let next) = b.rows[1] else { fatalError("fold skipped the next phase") }
    precondition(next.name=="后段" && Set(b.indices.keys)==[6,8])
    b.toggleCompleted()
    precondition(!b.hideCompleted && b.collapsed.contains(visible.key) && b.indices[4] != nil && b.indices[2]==nil)
    try display(sample)
    print("2.4: completed branches, structural moves, undo, filters, automatic focus, insertion and workspace OK")
}

window.orderOut(nil)
print("2.3.1: page vs timeline wheel, table and chart, native editor and weekly dates OK")
print("43–48: header wheel, Shift, pointer zoom, arrow focus, keyboard zoom, middle drag and fit OK")

for size in [74,5000,20000] {
    let parent = size == 74 ? 60:1
    let items = (1...size).map { i in
        Task(id:i,title:"任务 \(i)",phase:"阶段",owner:"测试",parentId:i>parent+1 ? parent+1:(i>parent ? parent:nil))
    }
    let large = Plan(version:2,name:"快速折叠",start:start,nextId:size+1,tasks:items)
    try display(large)
    if size == 74 { b.scrollY = b.maxY; b.clamp() }
    let i = b.indices[parent]!, y = b.y(i), point = midpoint(b.disclosure(parent-1,i))
    let conflict = b.conflictSpans
    for n in 1...12 {
        click(point,n)
        precondition(b.indices.count == (n%2==1 ? parent:size))
        precondition(b.y(b.indices[parent]!)==y && b.editor==nil)
    }
    b.folded.insert(parent+1); b.refreshDisclosure()
    click(point); click(point,2)
    precondition(b.folded == [parent+1] && b.indices.count == parent+1)
    precondition(b.conflictSpans == conflict && controller.plan == large)
    var mixed = large
    for j in stride(from:parent+1,to:size,by:2) { mixed.tasks[j].progress = 100 }
    try display(mixed)
    let focus = size-3
    b.select(focus)
    let startTime = ProcessInfo.processInfo.systemUptime
    b.toggleCompleted()
    let duration = ProcessInfo.processInfo.systemUptime-startTime
    precondition(b.indices.count + b.hiddenCompleted.count == size && !b.hiddenCompleted.isEmpty)
    precondition(b.selected==focus || b.selected==focus+1)
    b.select(parent); b.layoutSubtreeIfNeeded()
    _ = renderedImage(NSSize(width:1,height:1)) { b.draw(b.bounds) }
    let root = b.indices[parent]!
    for n in 1...6 {
        click(midpoint(b.disclosure(parent-1,root)),n)
        precondition(b.indices.count == (n%2==1 ? parent:size-b.hiddenCompleted.count),"Hidden rows fold size \(size) step \(n): \(b.indices.count) rows, scroll \(b.scrollY), root \(b.y(root))")
    }
    b.toggleCompleted()
    precondition(b.indices.count==size && b.plan==mixed && b.conflictSpans==conflict)
    print("Completed visibility \(size) tasks: \(Int(duration*1000)) ms")
}
print("49–50: stable disclosure at end, inner folds, repeated native clicks to 20,000 rows OK")

func panel(_ title:String,accept:Bool = false,check:@escaping (Form)->Void) {
    let timer = Timer(timeInterval:0.14,repeats:false) { _ in
        guard let form = NSApp.modalWindow?.contentView as? Form else { preconditionFailure("Missing panel: "+title) }
        precondition(form.panel.title.contains(title),form.panel.title)
        #if APLUS_BACKGROUND_TESTS
        precondition(form.panel.alphaValue == 0 && form.panel.ignoresMouseEvents)
        #endif
        check(form)
        checkLayout(form,title)
        precondition(!accept || form.ok.isEnabled)
        NSApp.stopModal(withCode:accept ? .OK:.cancel)
    }
    RunLoop.main.add(timer,forMode:.modalPanel)
}
func alert(_ button:Int) {
    let timer = Timer(timeInterval:0.13,repeats:false) { _ in
        precondition(NSApp.modalWindow != nil && !(NSApp.modalWindow!.contentView is Form))
        NSApp.stopModal(withCode:NSApplication.ModalResponse(rawValue:NSApplication.ModalResponse.alertFirstButtonReturn.rawValue+button))
    }
    RunLoop.main.add(timer,forMode:.modalPanel)
}
func target(_ id:Int,_ column:Column) -> Point { midpoint(b.cell(column,b.indices[id]!)) }
func footer(_ command:String) throws {
    try snap("before-"+command)
    guard let area = b.controls.first(where:{ $0.0=="key/"+command })?.1 else { preconditionFailure("Missing footer "+command) }
    click(midpoint(area))
}
try display(sample)
try snap("feishu-toolbar")
panel("飞书账号") { f in precondition(f.ok.title=="登录飞书") }
click(midpoint(b.controls.first { $0.0=="feishu" }!.1))
precondition(!controller.syncingFeishu && controller.url==nil && b.plan==sample)
var schedulePlan = Plan(name:"样机试排",start:start)
for fields in [["title":"备料"],["title":"装配","duration":"2","pred":"1"],["title":"联调","duration":"2","pred":"2"],
               ["title":"验收","pred":"3"],["title":"包装","duration":"3"]] {
    try schedulePlan.change("add",fields:fields)
}
try display(schedulePlan)
window.orderBack(nil)
#if APLUS_BACKGROUND_TESTS
window.simulatedKey = true
#else
window.makeKey()
#endif
window.makeFirstResponder(b)
b.select(1,.start)
b.beginEdit("2026-12-11")
precondition(b.finishEdit())
precondition(b.schedule.projectStart==start-3 && b.schedule.end==start+4 && b.schedule.dates[5]?.start==start)
controller.undo(false); precondition(b.plan==schedulePlan)
b.select(5,.start)
b.openDate()
let rest = b.datePicker!
rest.grid.navigate(start+5)
precondition(rest.accept.isEnabled && rest.accept.title.contains("选择"))
panel("休息日安排",accept:true) { form in
    let options = form.subviews.compactMap { $0 as? NSButton }.filter { $0.title.contains("补班") || $0.title.contains("工作") }
    precondition(options.count==3 && options[0].state == .on)
    let details = form.subviews.compactMap { $0 as? NSTextField }.map(\.stringValue)
    precondition(details.contains { $0.contains("联动") && $0.contains("验收") })
}
rest.apply()
precondition(b.plan.tasks[4].extraDays==[start+5] && b.schedule.dates[4]?.end==start+7)
precondition(controller.past.count==1)
controller.undo(false)
precondition(b.plan==schedulePlan)
panel("休息日安排",accept:true) { form in
    let choice = form.subviews.compactMap { $0 as? NSButton }.first { $0.title.contains("全项目") }!
    form.clicked(choice)
}
precondition(controller.change("update",id:5,fields:["start":(start+5).description]))
precondition(b.plan.calendar.works(start+5) && b.schedule.dates[4]?.start==start+5)
controller.undo(false)
panel("休息日安排") { _ in }
precondition(!controller.change("update",id:5,fields:["start":(start+6).description]))
precondition(b.plan==schedulePlan)
alert(1)
precondition(controller.change("update",id:2,fields:["start":start.description]))
precondition(b.plan.tasks[1].pred=="1FS-1" && b.schedule.dates[2]?.start==start)
controller.undo(false)
precondition(controller.change("update",id:5,fields:["actual":(start+5).description]))
precondition(b.plan.tasks[4].progress==100 && !b.plan.calendar.works(start+5))
alert(1)
precondition(!controller.change("update",id:5,fields:["status":"进行中"]))
precondition(b.plan.tasks[4].actual==start+5)
alert(0)
precondition(controller.change("update",id:5,fields:["status":"进行中"]))
precondition(b.plan.tasks[4].unknownProgress && b.plan.tasks[4].actual==nil)
print("01–06, 09: earlier task, rest-day scope, forecast impact, cancellation, undo, one link and reopen OK")

var tablePlan = schedulePlan
var layout = PlanLayout()
layout.view = .table
layout.columns = [.id,.title,.owner,.duration,.start,.end,.progress,.status,.phase,.remaining,.note]
tablePlan.layout = layout
tablePlan.tasks[0].owner = "陈"; tablePlan.tasks[1].owner = "李"
tablePlan.tasks[0].phase = "研发"
tablePlan.tasks[1].progress = 42
do {
    // Drag physical header positions through the same event path as a mouse.
    func header(_ c:Column) -> Point { Point(x:b.colX(c)+b.width(c)/2,y:(b.top+b.body)/2) }
    func move(_ c:Column,to point:Point) {
        let from = header(c)
        b.mouseDown(with:mouse(.leftMouseDown,from))
        b.mouseDragged(with:mouse(.leftMouseDragged,point))
        b.mouseUp(with:mouse(.leftMouseUp,point))
    }
    try display(tablePlan)
    let file = Library.draftFile()
    try controller.saveDocument(to:file,copy:false)
    b.select(1,.end); b.select(2,.end,extend:true)
    try snap("column-initial251")
    click(header(.owner)); click(header(.id))
    precondition(b.selection == [1,2] && b.column == .end && controller.past.isEmpty)
    let from = header(.end), before = header(.owner)
    b.mouseDown(with:mouse(.leftMouseDown,from))
    b.mouseDragged(with:mouse(.leftMouseDragged,before))
    precondition(b.columnSlot(at:before)==2 && b.columns==layout.columns && controller.past.isEmpty)
    try snap("column-moving251")
    b.mouseUp(with:mouse(.leftMouseUp,before))
    precondition(b.columns[2] == .end && b.colAt(header(.end).x) == .end && b.selection==[1,2] && b.column == .end)
    precondition(b.plan.tasks==tablePlan.tasks && b.prefs.ganttColumns==layout.ganttColumns && controller.past.count==1)
    controller.command("undo"); precondition(b.columns==layout.columns)
    controller.command("redo"); precondition(b.columns[2] == .end)
    try snap("column-end-first251")
    move(.title,to:header(.start))
    precondition(!b.pinsTitle && b.frozen==b.width(.id) && b.columns[5] == .title && !b.hideCompleted)
    try snap("column-title251")
    let persisted = try readPlan(Data(contentsOf:file))
    precondition(persisted==controller.plan && persisted.layout!.tableColumns==b.columns)
    let legacy = try JSONDecoder().decode(Plan.self,from:Data(contentsOf:file))
    precondition(legacy.layout!.tableColumns.starts(with:[.id,.title]))
    let afterMove = b.prefs
    click(target(2,.title),2)
    precondition(b.editor!.frame.minX>=b.colX(.title) && b.editor!.frame.maxX<=b.colX(.title)+b.width(.title))
    b.finishEdit(cancel:true)
    click(target(2,.start)); key(124,"\u{f703}")
    precondition(b.column == .title && b.datePicker==nil)
    click(target(1,.end))
    let block = try PasteBlock(b,[["2026/12/17","林"]])
    block.validate()
    precondition(block.columns==[.end,.owner] && block.messages.isEmpty)
    let rightEdge = Point(x:b.colX(.owner)+b.width(.owner),y:b.top+12)
    let stretch = Point(x:rightEdge.x+24,y:rightEdge.y)
    b.mouseDown(with:mouse(.leftMouseDown,rightEdge))
    b.mouseDragged(with:mouse(.leftMouseDragged,stretch))
    b.mouseUp(with:mouse(.leftMouseUp,stretch))
    precondition(b.width(.owner)==Column.owner.width+24 && b.columns==afterMove.columns)
    click(stretch,2)
    precondition(b.prefs==afterMove)
    controller.command("chart")
    precondition(b.pinsTitle && b.columns==layout.ganttColumns)
    controller.command("table")
    precondition(b.prefs==afterMove && b.colAt(header(.start).x) == .start)
    move(.title,to:header(.id))
    precondition(b.pinsTitle && b.colX(.title)==b.width(.id))
    controller.command("resetOrder")
    let normal = Column.allCases.filter(layout.columns.contains)
    precondition(b.columns==normal && b.prefs.view == .table)
    controller.command("leftColumn/start")
    precondition(b.columns[3] == .start)
    controller.command("rightColumn/start")
    precondition(b.columns==normal)
    controller.command("col/actual")
    precondition(b.columns.last == .actual)
    controller.command("chart")
    window.setContentSize(NSSize(width:720,height:510))
    b.layoutSubtreeIfNeeded()
    b.select(2,.owner)
    try snap("column-narrow251")
    let edge = Point(x:b.tableWidth-8,y:b.top+15)
    precondition(b.maxX>40 && b.scrollX==0 && b.colAt(header(.owner).x) == .owner)
    b.mouseDown(with:mouse(.leftMouseDown,header(.owner)))
    b.mouseDragged(with:mouse(.leftMouseDragged,edge))
    guard case .header(let firstDrag) = b.drag else { preconditionFailure("missing drag") }
    for _ in 0..<8 { firstDrag.timer!.fire() }
    precondition(b.scrollX>0 && b.columns==layout.ganttColumns)
    key(53,"\u{1b}")
    b.mouseUp(with:mouse(.leftMouseUp,edge))
    precondition(!firstDrag.timer!.isValid && b.drag==nil && b.scrollX==0 && b.columns==layout.ganttColumns)
    move(.owner,to:Point(x:b.split+45,y:b.top+15))
    precondition(b.columns==layout.ganttColumns && b.scrollX==0)
    b.mouseDown(with:mouse(.leftMouseDown,header(.owner)))
    b.mouseDragged(with:mouse(.leftMouseDragged,edge))
    guard case .header(let secondDrag) = b.drag else { preconditionFailure("missing auto-scroll") }
    for _ in 0..<60 { secondDrag.timer!.fire() }
    precondition(b.scrollX==b.maxX && b.columnSlot(at:edge)==b.columns.count)
    try snap("column-drag-edge251")
    b.mouseUp(with:mouse(.leftMouseUp,edge))
    precondition(!secondDrag.timer!.isValid && b.columns.last == .owner && b.colAt(header(.owner).x) == .owner)
    precondition(b.prefs.tableColumns.last == .actual && b.plan.tasks == tablePlan.tasks && b.selected==2 && b.column == .owner)
    controller.command("undo"); precondition(b.scrollX==0 && b.columns==layout.ganttColumns)
    controller.command("redo"); precondition(b.scrollX==b.maxX && b.columns.last == .owner)
    try snap("column-edge251")
    move(.owner,to:header(.id))
    precondition(b.columns[1] == .owner && b.scrollX==0 && !b.pinsTitle)
    try snap("column-scroll-title251")
    b.scrollX = b.maxX; b.clamp()
    try snap("column-scroll-hidden251")
    precondition(b.colAt(17) == .id && b.controlAt(Point(x:26,y:b.top+19))==nil)
    let toggle = b.controls.first { $0.0=="toggleCompleted" }!.1
    precondition(toggle.width==26 && toggle.minX>b.frozen && toggle.maxX<b.colX(.title)+b.width(.title))
    b.scrollX = 0; b.clamp()
    let clippedEnd = b.cell(.end,b.indices[2]!)
    precondition(clippedEnd.maxX>b.tableWidth && clippedEnd.minX<b.tableWidth)
    let partial = Point(x:clippedEnd.minX+4,y:clippedEnd.midY)
    click(partial)
    precondition(b.column == .end && b.datePicker==nil && b.cell(.end,b.indices[2]!).maxX<=b.tableWidth)
    click(partial,2)
    precondition(b.datePicker?.column == .end); b.datePicker?.close()
    b.select(2,.title); b.beginEdit()
    precondition(b.editor!.frame.minX>=b.frozen && b.editor!.frame.maxX<=b.tableWidth)
    b.finishEdit(cancel:true)
    window.setContentSize(frame.size)
    let saved = try Data(contentsOf:file), restored = try readPlan(saved)
    try controller.usePlan(restored,file:file,bytes:saved)
    precondition(b.columns[1] == .owner && b.prefs.tableColumns.last == .actual && b.plan.tasks==tablePlan.tasks)
    print("2.5.1: column drag, preview, pinned title, independent views, saved order, visible paste order, auto-scroll, Esc, resize, reset, undo and redo OK")
}

// Use the app's Edit menu selectors with a process-private clipboard.
do {
    let pb = NSPasteboard.withUniqueName()
    b.cellPasteboard = pb
    defer { b.cellPasteboard = .general; pb.releaseGlobally() }
    func put(_ value:String) { pb.clearContents(); pb.setString(value,forType:.string) }
    func editKey(_ key:String) {
        let item = app.mainMenu!.item(withTitle:"编辑")!.submenu!.items.first { $0.keyEquivalent == key }!
        precondition(window.firstResponder === b && item.keyEquivalentModifierMask.contains(.command))
        precondition(b.tryToPerform(item.action!,with:item))
    }
    var source = tablePlan
    source.version = 3
    source.layout!.columns.insert(.actual,at:6)
    source.tasks[0].note = "工装清单\n  复核\t数量"
    source.tasks[0].actual = start+1; source.tasks[0].progress = 100
    try display(source)
    for c in [Column.start,.end,.actual] {
        let p = target(1,c)
        click(p)
        precondition(b.column == c && b.selected==1 && b.editor==nil && b.datePicker==nil && b.cellMenu==nil)
        editKey("c")
        precondition(pb.string(forType:.string) == (c == .actual ? start+1:start).description)
        editKey("v")
        precondition(b.plan==source && controller.past.isEmpty)
        click(p,2)
        precondition(b.datePicker?.column == c && b.editor==nil)
        b.datePicker!.close()
        key(36,"\r")
        precondition(b.datePicker?.column == c)
        b.datePicker!.close()
    }
    click(target(5,.start)); try snap("date-selected251")
    precondition(["key/open","key/copyCell","key/pasteCell"].allSatisfy { name in b.controls.contains { $0.0==name } })
    editKey("v")
    precondition(b.plan.tasks[4].start==start+1 && b.selected==5 && b.column == .start)
    controller.undo(false); precondition(b.plan==source)
    click(target(5,.end)); editKey("c")
    precondition(pb.string(forType:.string)=="2026-12-16")
    click(target(1,.end)); editKey("v")
    precondition(b.plan.tasks[0].duration==3 && b.selected==1 && b.column == .end)
    controller.undo(false); precondition(b.plan==source)
    click(target(2,.start)); put("2026/12/17\r\n"); editKey("v")
    precondition(b.plan.tasks[1].pred=="1FS+2" && b.plan.tasks[1].start==nil && b.schedule.dates[2]?.start==start+3)
    controller.undo(false); precondition(b.plan==source)
    put("+2天"); try footer("pasteCell")
    precondition(b.plan.tasks[1].pred=="1FS+2")
    controller.undo(false)
    click(target(5,.actual)); put("12/18"); editKey("v")
    precondition(b.plan.tasks[4].actual==start+4 && b.plan.tasks[4].progress==100)
    controller.undo(false)
    click(target(5,.start)); put("2026-12-19")
    panel("休息日安排") { _ in }
    editKey("v")
    precondition(b.plan==source && b.datePicker==nil)
    put("2026-02-31"); alert(0); editKey("v")
    precondition(b.plan==source && b.column == .start && b.selected==5)
    key(120,"\u{f707}")
    precondition(b.editor != nil && b.editingColumn == .start && b.datePicker==nil)
    b.finishEdit(cancel:true)
    click(target(5,.duration),2)
    let field = b.editor!.currentEditor() as! NSTextView
    precondition(b.control(b.editor!,textView:field,doCommandBy:#selector(NSResponder.insertTab(_:))))
    precondition(b.editor==nil && b.datePicker==nil && b.column == .start)
    key(48,"\t")
    precondition(b.column == .end && b.datePicker==nil && b.editor==nil)
    click(target(1,.note)); editKey("c")
    click(target(3,.note)); editKey("v")
    precondition(b.plan.tasks[2].note==source.tasks[0].note && b.plan.tasks.count==5)
    controller.undo(false)
    click(target(1,.actual)); click(target(2,.actual),1,.shift); editKey("c")
    precondition(pb.string(forType:.string)=="2026-12-15\n")
    click(target(3,.actual)); click(target(4,.actual),1,.shift)
    alert(0); editKey("v")
    precondition(b.plan==source && controller.past.isEmpty,"未完成装配时，整批实际完工日都应保留")
    source.tasks[1].progress = 100
    try display(source)
    click(target(3,.actual)); click(target(4,.actual),1,.shift); editKey("v")
    precondition(b.plan.tasks[2].actual==start+1 && b.plan.tasks[3].actual==nil && b.selection==[3,4])
    controller.undo(false); precondition(b.plan==source)
    click(target(5,.start)); click(target(1,.start),1,.command)
    put("2026-12-16"); editKey("v")
    precondition(b.plan.tasks[0].start==start+2 && b.plan.tasks[4].start==start+2 && b.plan.tasks[1].start==nil)
    controller.undo(false); precondition(b.plan==source)
    click(target(2,.start))
    click(target(1,.start)); click(target(2,.start),1,.shift)
    put("2026-12-16\r\n2026-12-17\r\n"); editKey("v")
    precondition(b.schedule.dates[1]?.start==start+2 && b.schedule.dates[2]?.start==start+3)
    precondition(b.plan.tasks[1].pred=="1FS" && controller.past.count==1)
    controller.undo(false); precondition(b.plan==source)
    click(target(2,.start))
    let dateBlock = try PasteBlock(b,[["2026/12/17"]])
    dateBlock.validate()
    precondition(dateBlock.messages.isEmpty && dateBlock.edits[0].fields["pred"]=="1FS+2")
    print("2.5.1: single, double, Return, Tab, F2, menu copy/paste, date offsets, links, blank cells, multiline notes, weekend and invalid input OK")
}

try display(tablePlan)
click(target(1,.status))
precondition(b.cellMenu==nil && b.editor==nil && b.column == .status)
click(target(1,.status),2)
precondition(b.cellMenu?.buttons.count==3)
b.cellMenu?.commitStatus(1,step:1)
precondition(b.selected==2 && b.column == .status && b.plan.tasks[0].unknownProgress)
key(36,"\r")
precondition(b.cellMenu?.index==1)
b.cellMenu?.commitStatus(1,step:0)
precondition(b.plan.tasks[1].progress==42)
precondition(controller.change("update",id:1,fields:["progress":"100"]))
b.select(2,.progress)
key(124,"\u{f703}")
precondition(b.column == .status && b.selected==2)
key(36,"\r")
let menu = b.cellMenu!
menu.highlight(2)
menu.commitStatus(menu.index,step:-1)
precondition(b.plan.tasks[1].progress==100 && b.selected==1 && b.column == .status)
controller.undo(false); precondition(b.plan.tasks[1].progress==42)
b.select(1,.status); b.select(3,.status,extend:true)
let beforeStatus = b.plan
click(Point(x:b.cell(.status,b.indices[2]!).maxX-8,y:target(2,.status).y))
precondition(b.selection.count==3)
alert(0)
b.cellMenu!.commitStatus(2,step:0)
precondition(b.plan.tasks.prefix(3).allSatisfy { $0.progress==100 })
controller.undo(false)
precondition(b.plan==beforeStatus)
controller.command("filter/未完成")
b.select(2,.status)
click(target(2,.status),2)
b.cellMenu!.commitStatus(2,step:0)
precondition(b.retained==2 && b.indices[2] != nil)
try snap("retained23")
key(125,"\u{f701}")
precondition(b.selected==3 && b.indices[2]==nil && b.retained==nil && b.filter=="未完成")
b.clearFilter()
controller.undo(false)
let ownerCell = b.cell(.owner,b.indices[1]!)
click(Point(x:ownerCell.maxX-8,y:ownerCell.midY))
let ownerMenu = b.cellMenu!
ownerMenu.owners.first(where:{ $0.title=="李" })!.state = .on
ownerMenu.confirm()
precondition(b.plan.tasks[0].owner.parts==["陈","李"])
click(target(1,.owner)); precondition(b.editor == nil && b.cellMenu == nil && b.column == .owner)
click(target(1,.owner),2); precondition(b.editor != nil)
b.finishEdit(cancel:true)
click(target(2,.phase)); precondition(b.editor == nil && b.cellMenu == nil && b.column == .phase)
b.beginEdit("研")
precondition(b.hints.count==2 && b.hints[0].fields["phase"]=="研发" && b.hints[1].text.contains("新建"))
b.finishEdit(cancel:true)
click(target(2,.remaining))
precondition(b.editor == nil && b.cellMenu == nil && b.column == .remaining)
click(target(2,.remaining),2)
let estimate = b.cellMenu!, original = b.schedule.dates
estimate.input.stringValue = "3"; estimate.asof.stringValue = (start+4).description
estimate.update(); precondition(estimate.accept.isEnabled && estimate.message.stringValue.contains("预计"))
estimate.confirm()
precondition(b.schedule.dates==original && b.schedule.forecast[2]==start+8)
let notePosition = b.scrollY
click(target(3,.note))
precondition(b.editor == nil && b.cellMenu == nil && b.column == .note)
click(target(3,.note),2)
b.cellMenu!.note.string = "第一行\n第二行"
b.cellMenu!.confirm()
precondition(b.plan.tasks[2].note=="第一行\n第二行" && b.scrollY==notePosition)
click(target(1,.id),2)
precondition(b.cellMenu?.column == .id)
b.cellMenu?.input.stringValue = "4"
b.cellMenu?.confirm()
precondition(b.plan.tasks.map(\.id) == [2,3,1,4,5] && b.plan.tasks[0].pred=="1FS")
controller.undo(false)
b.select(5,.end); b.openDate()
let finish = b.datePicker!
finish.mode.selectItem(at:1)
finish.grid.navigate(start+4); finish.apply()
precondition(b.schedule.dates[5]?.end==start+4 && b.plan.tasks[4].duration==3)
print("07–09, 13–18, 20–21: dropdown, percentage, multi, filter, owner, phase, remaining, note, row move and finish OK")


var outline = Plan(version:2,name:"折叠粘贴",start:start,nextId:6,tasks:[
    Task(id:1,title:"总装",owner:"林"),Task(id:2,title:"隐藏",owner:"陈",parentId:1),
    Task(id:3,title:"包装",owner:"李"),Task(id:4,title:"测试",owner:"陈"),Task(id:5,title:"入库")])
var pasteLayout = PlanLayout()
pasteLayout.columns = [.id,.title,.owner,.progress,.status,.start,.end]
outline.layout = pasteLayout
try display(outline)
b.folded = [1]; b.refreshDisclosure(); b.select(1,.owner)
let region = try PasteBlock(b,[["王","42%","进行中"],["何","42%","已完成"]])
region.validate()
precondition(region.ids==[3,4] && region.messages.count==1 && b.plan==outline)
panel("粘贴到可见任务",accept:true) { form in
    precondition(!form.ok.isEnabled)
    precondition(region.table.numberOfRows==2 && region.table.numberOfColumns==4)
    let cell = region.table.view(atColumn:2,row:1,makeIfNecessary:true) as! NSTextField
    precondition(cell.stringValue == "42%")
    form.panel.makeFirstResponder(cell)
    let editor = cell.currentEditor() as! NSTextView
    editor.selectAll(nil)
    editor.insertText("100%", replacementRange:editor.selectedRange())
    precondition(form.ok.isEnabled && region.messages.isEmpty && region.values[1][1]=="100%" && b.plan==outline)
}
try region.run()
precondition(b.plan.tasks[2].progress==42 && b.plan.tasks[3].progress==100 && b.plan.tasks.prefix(2)==outline.tasks.prefix(2))
controller.undo(false); precondition(b.plan==outline)
print("19: rectangular paste validates a conflicting cell, skips summary and folded child, confirms and undoes once")

b.select(1,.title)
try footer("open")
precondition(b.editor != nil && b.editingID==1)
try footer("cancel")
precondition(b.editor==nil)
b.select(nil)
try footer("insertHere")
precondition(b.draftBase != nil)
try footer("cancel")
precondition(b.plan==outline)
b.select(3,.owner)
b.notification = ""
b.observeAction("edit",keyboard:false)
b.observeAction("edit",keyboard:false)
b.seenTips = []
controller.preferences.set(0,forKey:"learned.edit")
b.nextTip()
precondition(b.tip?.key=="edit")
try snap("tips23")
try footer("learned")
precondition(controller.preferences.integer(forKey:"learned.edit")==2)
b.seenTips = []
b.nextTip()
precondition(b.tip?.key != "edit")
b.runFooter("key/tips")
precondition(!b.tipsEnabled && b.tip==nil)
b.runFooter("key/tips")
b.beginEdit()
b.nextTip()
precondition(b.tip==nil)
b.finishEdit(cancel:true)
let priorPosition = b.workspace
panel("任务详情") { _ in }
try footer("edit")
precondition(b.workspace==priorPosition)
print("10–12, 22: footer commands, contextual shortcuts, learn/dismiss tips, suppress while editing OK")

var pendingPlan = schedulePlan
try pendingPlan.change("update",id:1,fields:["start":"pending"])
try pendingPlan.change("update",id:5,fields:["due":(start+1).description,"blocked":"等料","progress":"42","extra-days":(start+5).description])
try display(pendingPlan)
try snap("pending23")
precondition(b.schedule.pending==[1,2,3,4] && b.schedule.end==start+2)
precondition(b.routes.isEmpty && b.chartLabels[1]==nil && b.chartLabels[4]==nil)
precondition(b.marker(at:target(1,.start))?.title=="待排")
precondition(b.marker(at:target(2,.start))?.title=="待确认")
controller.command("filter/受阻")
precondition(b.indices.keys.sorted()==[5])
b.clearFilter(); b.select(5)
panel("排期来源") { f in
    let filter = f.subviews.compactMap { $0 as? NSPopUpButton }.first!
    filter.selectItem(at:3); f.clicked(filter)
    precondition(f.subviews.compactMap { $0 as? DataGrid }.first?.values.count==1)
}
controller.command("inspectDates")
panel("排期与承诺",accept:true) { f in
    let menu = f.subviews.compactMap { $0 as? NSPopUpButton }[1]
    menu.selectItem(at:1); f.clicked(menu)
    precondition(f.ok.isEnabled)
}
controller.command("scheduleOptions")
precondition(b.plan.tasks[4].extraDays==nil && b.plan.tasks[4].progress==42)
controller.undo(false)
precondition(b.plan==pendingPlan)
print("23–28: pending bars and followers, due, blocked filter, exception review and undo OK")

var markers = Plan.sample(at:start)
markers.tasks[1].start = start
markers.tasks[0].owner = "林然"
markers.tasks[2].owner = "林然"
markers.tasks[0].duration = 5
markers.tasks[2].links = []
try display(markers)
b.select(2,.start)
b.tip = nil
try snap("symbols23")
precondition(b.legendHelp.count==4)
for (zone,help) in b.legendHelp { precondition(b.marker(at:midpoint(zone))?.title==help.title) }
let firstCell = b.cell(.start,b.indices[2]!)
let blue = Point(x:firstCell.minX+5,y:firstCell.midY)
let mileIndex = b.indices[4]!
let gold = Point(x:b.colX(.title)+b.titleInset(3)+4,y:b.y(mileIndex)+b.rowH/2)
precondition(b.marker(at:blue)?.title.contains("最早开始")==true)
precondition(b.marker(at:gold)?.title=="里程碑")
let orange = b.cell(.owner,b.indices[1]!)
precondition(b.marker(at:Point(x:orange.maxX-18,y:orange.midY))?.title.contains("重叠")==true)
let diamond = midpoint(b.barRect(markers.tasks[3],mileIndex))
precondition(b.marker(at:diamond)?.title.contains("里程碑")==true)
// Background AppKit may coalesce a scheduled tooltip timer past its nominal delay.
func waitForMarker() {
    precondition(b.markerPopup == nil && b.markerTimer?.isValid == true)
    let deadline = ProcessInfo.processInfo.systemUptime+1.5
    while b.markerPopup == nil && ProcessInfo.processInfo.systemUptime<deadline {
        RunLoop.main.run(until:Date().addingTimeInterval(0.02))
    }
}
window.simulatedKey = false
b.mouseMoved(with:mouse(.mouseMoved,blue))
b.markerTimer?.fire()
precondition(b.markerPopup==nil)
b.dismissMarker()
window.simulatedKey = true; window.makeFirstResponder(b)
b.mouseMoved(with:mouse(.mouseMoved,blue))
waitForMarker()
precondition(b.markerPopup?.title.contains("最早开始")==true && b.markerPopup?.detail.contains("恢复自动")==true)
try snap("earliest-tooltip23")
b.mouseMoved(with:mouse(.mouseMoved,Point(x:blue.x+5,y:blue.y)))
precondition(b.markerPopup?.title.contains("最早开始")==true)
b.mouseMoved(with:mouse(.mouseMoved,gold))
precondition(b.markerPopup==nil)
waitForMarker()
try snap("milestone-tooltip23")
precondition(b.markerPopup?.title=="里程碑")
b.mouseMoved(with:mouse(.mouseMoved,Point(x:30,y:b.top)))
precondition(b.markerPopup==nil)
b.beginEdit()
precondition(b.marker(at:blue)==nil)
b.finishEdit(cancel:true)
window.simulatedKey = nil
print("51: delayed blue-dot and milestone tooltips, chart diamond, conflict, dismissal and edit suppression OK")


let catalog = try Library()
let collectionFile = Library.root.appendingPathComponent("装配计划.aproj")
let pendingFile = Library.root.appendingPathComponent("验证计划.aproj")
let firstBytes = try markers.fileData()
try firstBytes.write(to:collectionFile)
try pendingPlan.fileData().write(to:pendingFile)
let total = try catalog.collect([collectionFile,pendingFile],label:"样本计划",dry:false)
precondition(total==markers.tasks.count+pendingPlan.tasks.count)
controller.showHome()
let libraryHome = controller.home!
precondition(!libraryHome.nav[3].isHidden && libraryHome.nav[3].countText=="2")
libraryHome.nav[3].actionHandler()
precondition(libraryHome.items.count==3)
let entry = libraryHome.projects.first { $0.file==collectionFile }!
precondition(!entry.recent && entry.collection=="样本计划")
libraryHome.search.stringValue = "装配计划"
libraryHome.filter()
precondition(libraryHome.items.count==2)
libraryHome.perform("pin",entry)
precondition(libraryHome.nav[1].countText=="1")
libraryHome.openSelection()
precondition(controller.url==collectionFile && controller.plan==markers)
controller.showHome()
let opened = libraryHome.projects.first { $0.file==collectionFile }!
precondition(opened.recent && opened.pinned && opened.collection=="样本计划")
libraryHome.perform("hide",opened)
libraryHome.nav[3].actionHandler()
precondition(libraryHome.items.count==3)
libraryHome.perform("uncollect",opened)
let afterCollect = try Data(contentsOf:collectionFile)
precondition(libraryHome.items.count==2 && firstBytes==afterCollect)
// A menu selection, keyboard deletion and the footer must all change just the current list.
do {
    let h = libraryHome,t = h.table
    let files = ["设计","采购","试产","交付"].map { Library.root.appendingPathComponent("并行验证-"+$0+".aproj") }
    let draft = Library.draftFile()
    let all = files+[draft]
    var bytes = [URL:Data]()
    for (i,file) in all.enumerated() {
        var plan = sample
        plan.name = file==draft ? "并行验证 · 草稿":"并行验证 · "+file.deletingPathExtension().lastPathComponent.components(separatedBy:"-").last!
        bytes[file] = try catalog.save(plan,end:Schedule(plan).end,to:file,source:"测试",summary:"项目列表验证")
        if i<2 { try catalog.setPin(true,for:file) }
    }
    _ = try catalog.collect(Array(files.prefix(2)),label:"并行验证 · A",dry:false)
    _ = try catalog.collect(Array(files.suffix(2)),label:"并行验证 · B",dry:false)
    h.reload()
    func show(_ section:Int) {
        h.nav[section].actionHandler()
        h.search.stringValue = "并行验证"
        h.filter()
        h.layoutSubtreeIfNeeded()
        window.makeFirstResponder(t)
    }
    func photo(_ name:String) throws {
        checkLayout(h,name)
        let rep = h.bitmapImageRepForCachingDisplay(in:h.bounds)!
        h.cacheDisplay(in:h.bounds,to:rep)
        try rep.representation(using:.png,properties:[:])!.write(to:fileURL(".work/native-tests/"+name+".png"))
    }
    func tableEvent(_ i:Int,_ type:NSEvent.EventType,_ flags:NSEvent.ModifierFlags = []) -> NSEvent {
        let point = Point(x:90,y:t.rect(ofRow:i).midY)
        return NSEvent.mouseEvent(with:type,location:t.convert(point,to:nil),modifierFlags:flags,
              timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
              context:nil,eventNumber:3,clickCount:1,pressure:1)!
    }
    func pick(_ i:Int,_ flags:NSEvent.ModifierFlags = []) {
        let down = tableEvent(i,.leftMouseDown,flags)
        NSApp.postEvent(tableEvent(i,.leftMouseUp,flags),atStart:true)
        t.mouseDown(with:down)
    }
    window.orderBack(nil)
    window.simulatedKey = true
    show(0)
    let original = h.projects.filter { all.contains($0.file) }.map(\.file)
    let visible = Array(h.fileRows)
    precondition(visible.count==5 && t.allowsMultipleSelection)
    pick(visible[0])
    pick(visible[2],.command)
    precondition(t.selectedRowIndexes==IndexSet([visible[0],visible[2]]))
    let menu = t.menu(for:tableEvent(visible[0],.rightMouseDown))!
    precondition(t.numberOfSelectedRows==2 && menu.items[0].title.contains("标签页"))
    let removeSelected = menu.items.first { $0.title.contains("2 项") } as! Choice
    try photo("home-multi231")
    removeSelected.run()
    precondition(h.fileRows.count==3 && h.selectedProjects.isEmpty && !h.undoButton.isHidden)
    controller.command("undo")
    precondition(t.numberOfSelectedRows==2 && h.fileRows.count==5 && h.undoButton.isHidden)
    _ = t.menu(for:tableEvent(visible[3],.rightMouseDown))
    precondition(t.selectedRowIndexes==IndexSet(integer:visible[3]))
    pick(visible[1]); pick(visible[4],.shift)
    precondition(t.selectedRowIndexes==IndexSet(visible[1...4]))
    precondition(t.tryToPerform(#selector(NSText.selectAll(_:)),with:nil))
    precondition(Set(h.selectedProjects.map(\.file))==Set(all))
    let delete = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,characters:"\u{7f}",charactersIgnoringModifiers:"\u{7f}",isARepeat:false,keyCode:51)!
    t.keyDown(with:delete)
    precondition(h.fileRows.isEmpty && !h.undoButton.isHidden && h.projects.contains { $0.file==draft && $0.draft && !$0.recent })
    precondition(h.projects.filter { files.contains($0.file) && !$0.recent && !$0.collection.isEmpty }.count==4)
    precondition(h.projects.filter { files.contains($0.file) && $0.pinned }.count==2)
    try photo("home-removed231")
    h.undoButton.actionHandler()
    precondition(h.projects.filter { all.contains($0.file) }.map(\.file)==original)
    show(1)
    h.selectButton.actionHandler()
    precondition(t.numberOfSelectedRows==2)
    h.removeButton.actionHandler()
    precondition(h.fileRows.isEmpty && !h.projects.contains { all.contains($0.file) && $0.pinned })
    h.undoRemoval()
    precondition(h.fileRows.count==2)
    show(2)
    precondition(!t.allowsMultipleSelection && h.removeButton.isHidden && h.fileRows.count==1)
    t.keyDown(with:delete)
    precondition(h.fileRows.count==1)
    show(3)
    precondition(h.items.count==6 && h.fileRows.count==4)
    pick(h.fileRows.first!); pick(h.fileRows.last!,.shift)
    precondition(t.selectedRowIndexes==h.fileRows)
    h.selectButton.actionHandler()
    precondition(t.numberOfSelectedRows==0)
    t.selectAll(nil)
    h.removeButton.actionHandler()
    precondition(h.fileRows.isEmpty && h.projects.filter { all.contains($0.file) && $0.recent }.count==5)
    controller.command("undo")
    precondition(t.selectedRowIndexes==h.fileRows && h.fileRows.count==4)
    precondition(h.projects.filter { all.contains($0.file) && $0.collection.hasSuffix("B") }.count==2)
    for file in all {
        let after = try Data(contentsOf:file), revisions = try catalog.revisions(file)
        precondition(bytes[file]==after && revisions.count==1)
    }
    show(0)
    pick(visible[2]); controller.command("delete")
    precondition(h.fileRows.count==4)
    t.selectAll(nil)
    window.setContentSize(NSSize(width:620,height:500))
    try photo("home-compact231")
    h.undoRemoval()
    window.setContentSize(frame.size)
    print("2.3.1: Command/Shift, filtered selection, right click, Delete, undo, retaining drafts, bytes and history OK")
}
// A new CLI draft must appear in the already open home view, with one initial revision.
do {
    let h = libraryHome
    h.nav[2].actionHandler()
    h.search.stringValue = "样机联调验证"
    h.filter()
    precondition(h.fileRows.isEmpty)
    let input = Library.root.appendingPathComponent("新建计划.json")
    let spec = """
    {"name":"样机联调验证","start":"2026-12-14","layout":{"critical":true},"tasks":[
        {"title":"样机准备","phase":"研发","children":[
            {"title":"硬件打样","duration":3,"owner":"硬件"},
            {"title":"固件开发","duration":2,"owner":"固件","pred":{"硬件打样":"SS"}}]},
        {"title":"整机联调","phase":"验证","duration":2,"owner":"测试","pred":["硬件打样","固件开发"]},
        {"title":"验收通过","phase":"验证","duration":0,"pred":{"整机联调":"FF"}}]}
    """
    try Data(spec.utf8).write(to:input)
    try createCommand([input.path,"--summary"])
    h.reloadIfChanged()
    precondition(h.fileRows.count==1)
    h.table.selectRowIndexes(h.fileRows,byExtendingSelection:false)
    let entry = h.selectedProjects[0]
    precondition(entry.draft && entry.recent)
    h.openSelection()
    precondition(controller.url==entry.file && controller.draft && controller.plan.tasks.count==5)
    precondition(b.schedule.outline.depth==[0,1,1,0,0] && b.schedule.end.description=="2026-12-18")
    precondition(controller.plan.tasks[3].pred=="2FS, 3FS" && controller.plan.tasks[4].duration==0)
    let revisions = try catalog.revisions(entry.file)
    precondition(revisions.count==1)
    try snap("agent-create232")
    print("2.3.2: CLI draft appeared in Home and opened with hierarchy, dates and one revision OK")
}
window.orderOut(nil)
controller.preferences.removePersistentDomain(forName:"local.aplus.project.test.\(ProcessInfo.processInfo.processIdentifier)")
print("52: searchable collections, star, recents, opening, removal and unchanged document OK")

