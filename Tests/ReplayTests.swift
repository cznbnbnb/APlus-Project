import Cocoa

func testReplay() throws {
    let folder = Library.root.appendingPathComponent("replay")
    let library = try Library(at:folder)
    let report = try library.replayExample(at:folder)
    let file = report.file
    let original = try Data(contentsOf:file)
    precondition(report.milestonePath.compactMap(\.id)==[46,47,48])
    precondition(report.notice.unread && report.actor=="AI")
    precondition(report.notice.first==2 && report.notice.last==8)
    precondition(report.steps.count==7 && report.steps.flatMap { $0 }.count==11)
    precondition(report.net.items.count==7 && report.net.items.filter(\.milestone).count==1)
    precondition(report.net.items.filter { $0.action == .move }.map(\.id)==[40])
    precondition(!report.net.items.contains { $0.id==242 || $0.id==243 })
    precondition(report.steps[5].compactMap(\.newRow)==[2,222])
    precondition(report.steps[6].compactMap(\.oldRow)==[2,222])
    let latestMarks = report.steps.flatMap { $0 }
    var marks = ReplayMarks()
    marks.record(latestMarks,in:report.net.after)
    precondition(marks.rows[241] == .add && marks.rows[38] == .finish && marks.rows[40] == .move)
    precondition(marks.rows[46] == .edit && marks.rows[47] == .cascade && marks.rows[48] == .cascade)
    precondition(marks.removed.map(\.id) == [242,7,243] && marks.counts[.remove] == 3)
    precondition(marks.removed[1].title == "原第 8 行 · 旧版调焦治具复测")
    precondition(marks.rows[242] == nil && marks.rows[243] == nil && marks.rows[7] == nil)
    let restored = try library.transition(report.versions[5],of:file)
    marks.record(restored.items,in:restored.after)
    precondition(marks.removed.map(\.id) == [7] && marks.rows[242] == .add)
    precondition(Set(ReplayAction.displayOrder.map(\.swatch)).count == 7)
    // Render solid black in place of the real glyphs to measure the exposed,
    // moving and unrevealed regions without depending on installed fonts.
    precondition(abs(Motion.birth*1.15-1.56)<0.001)
    precondition(abs(Motion.death*1.15-1.68)<0.001)
    precondition(Motion.dustEnd<Motion.closeStart)
    precondition(Motion.height(Motion.closeStart,deleting:true)==1)
    // A single opening, with no overshoot while the lettering settles.
    var lastHeight:CGFloat = 0
    for i in 0...100 {
        let height = Motion.height(CGFloat(i)/100,deleting:false)
        precondition(height>=lastHeight && height<=1)
        if i>=20 { precondition(height==1) }
        lastHeight = height
    }
    for width in [720,1280,2240] {
        let row = Rect(x:0,y:0,width:width,height:28)
        let context = CGContext(data:nil,width:width,height:28,bitsPerComponent:8,bytesPerRow:width*4,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:true)
        box(row,.black)
        let ink = RowInk(image:context.makeImage()!,size:row.size,id:11,dark:false)!
        // A short, legible wash bridges blank cells. It stays softer than
        // the edges and doesn't repeat on every row of a batch.
        box(row,.white)
        let empty = RowInk(image:context.makeImage()!,size:row.size,id:11,dark:false)!
        for featured in [false,true] {
            Motion.form(row,0.5,featured:featured) { front,span in
                empty.paint(row,front:front,span:span,forming:true,region:0..<row.width)
            }
            let paper = context.data!.assumingMemoryBound(to:UInt8.self)
            if !featured {
                precondition(UnsafeBufferPointer(start:paper,count:width*28*4).allSatisfy { $0==255 })
                continue
            }
            let center = paper+width*4*14
            let lit = (0..<width).filter { center[$0*4]<251 }
            precondition(lit.count>width/25 && lit.count<width/8)
            let peak = lit.map { Int(center[$0*4+2])-Int(center[$0*4]) }.max()!
            precondition((24...65).contains(peak))
            precondition(UnsafeBufferPointer(start:paper,count:width*4*2).contains { $0<130 })
        }
        func render(_ p:CGFloat) {
            box(row,.white)
            Motion.form(row,p,featured:true) { front,span in
                ink.paint(row,front:front,span:span,forming:true,region:0..<row.width)
            }
        }
        var previous = 0
        var halfway = Data()
        for i in 0...20 {
            render(CGFloat(i)/20)
            let pixels = context.data!.assumingMemoryBound(to:UInt8.self)
            let mid = pixels+width*4*14
            let written = (0..<width).prefix { mid[4*$0]<3 }.count
            let blank = (0..<width).reversed().prefix { mid[4*$0]>252 && mid[4*$0+1]>252 && mid[4*$0+2]>252 }.count
            precondition(written>=previous && width-written-blank<width/4)
            if i==10 {
                precondition(written>width/3 && blank>width/3)
                halfway = Data(bytes:pixels,count:width*28*4)
            }
            previous = written
        }
        precondition(previous==width)
        render(0.5)
        precondition(Data(bytes:context.data!,count:width*28*4)==halfway)
        NSGraphicsContext.restoreGraphicsState()
    }
    // Asymmetric strokes at known locations let us distinguish text grains
    // from a hard clip, a global fade or sparks over blank paper.
    do {
        let r = Rect(x:0,y:0,width:256,height:24)
        let c = CGContext(data:nil,width:256,height:24,bitsPerComponent:8,bytesPerRow:256*4,
                          space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x:0,y:24); c.scaleBy(x:1,y:-1)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext:c,flipped:true)
        box(r,.white)
        let blank = RowInk(image:c.makeImage()!,size:r.size,id:4,dark:false)!
        for x in [18,116,124,132,230] {
            box(Rect(x:x,y:4,width:2,height:15),.black)
            box(Rect(x:x,y:4,width:7,height:2),.black)
            box(Rect(x:x,y:11,width:6,height:2),.black)
        }
        let ink = RowInk(image:c.makeImage()!,size:r.size,id:4,dark:false)!
        let length = 256*24*4
        let originalInk = Data(bytes:c.data!,count:length)
        func frame(_ texture:RowInk,_ front:CGFloat,_ adding:Bool) -> Data {
            box(r,.white)
            texture.paint(r,front:front,span:28,forming:adding,region:0..<256)
            return Data(bytes:c.data!,count:length)
        }
        let paper = Data(repeating:255,count:length)
        for adding in [false,true] {
            precondition(frame(blank,128,adding)==paper)
            precondition(frame(ink,-60,adding)==(adding ? paper:originalInk))
            let partial = frame(ink,128,adding)
            precondition(partial[4*(5*256+19)]==(adding ? 0:255))
            precondition(partial[4*(5*256+231)]==(adding ? 255:0))
            var fragments = 0,porous = 0
            for k in stride(from:0,to:length,by:4) {
                let shift = Int(partial[k+2])-Int(partial[k])
                if adding ? shift>20:shift < -20 { fragments += 1 }
                if adding { precondition(shift >= -1) }
                if originalInk[k]==0 && partial[k]>0 && partial[k]<255 { porous += 1 }
            }
            precondition(fragments>5 && porous>5)
            precondition(frame(ink,316,adding)==(adding ? originalInk:paper))
            precondition(frame(ink,128,adding)==partial)
        }
    }
    let afterRestart = try Library(at:folder)
    let pending = try afterRestart.replayNotice(file)
    let recent = try afterRestart.projects()
    precondition(pending==report.notice && recent.count==1 && recent[0].unreadChange)
    let viewport = ReplayViewport(nil,layout:nil)
    let frame = Rect(x:0,y:0,width:1120,height:655)
    // New edges start only after the bar is visible. Rewinding uses the same
    // arc lengths and tips, even after visiting the fully painted frame.
    do {
        let add = try library.transition(report.versions[0],of:file)
        var view = viewport
        view.prefs.view = .gantt; view.prefs.links = true; view.prefs.critical = true
        let scene = ReplayScene(add,viewport:view,size:frame.size,reduced:false)
        let span = scene.grid.flow!.duration
        precondition(span==0.60 && scene.grid.flow?.beats.count==2)
        func snapshot(_ p:CGFloat) -> Data {
            let image = renderedImage(frame.size) {
                scene.draw(at:scene.begin+scene.action+p*span,in:frame)
            }
            return image.tiffRepresentation!
        }
        let before = snapshot(-0.1)
        let edges = scene.new.routes.filter { $0.target==241 }
        precondition(edges.count==2 && edges[0].link.type == .FF && !edges[0].critical)
        precondition(edges[1].link.type == .FS && edges[1].critical)
        precondition(edges.allSatisfy { scene.grid.flow!.stroke(for:$0)!.line.isEmpty })
        let midway = snapshot(0.44)
        precondition(edges.allSatisfy { scene.grid.flow!.stroke(for:$0)?.tip != nil })
        let complete = snapshot(1.1)
        precondition(edges.allSatisfy { scene.grid.flow!.stroke(for:$0)==nil })
        precondition(midway != before && midway != complete && snapshot(0.44)==midway)
        let reduced = ReplayScene(add,viewport:view,size:frame.size,reduced:true)
        precondition(reduced.grid.flow==nil)
        // A settled frame must be painted from IDs, even without a clock.
        for still in [scene,reduced] {
            func result(_ hidden:Bool) -> Data {
                still.marksHidden = hidden
                return renderedImage(frame.size) { still.draw(at:still.duration,in:frame) }.tiffRepresentation!
            }
            let colored = result(false)
            precondition(colored != result(true) && colored == result(false))
        }
        let editor = Planner()
        editor.plan = add.new; editor.schedule = add.after
        let board = Board(editor,frame:frame)
        editor.board = board; board.prefs = view.prefs
        board.showFeedback(add.impact,previous:scene.old.indices)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            precondition(board.feedback?.flow?.beats.count==2)
            board.feedback?.flow?.progress = 0.55
            _ = renderedImage(frame.size) { board.drawGrid(0..<15) }
            precondition(board.routes.filter { board.feedback?.flow?.stroke(for:$0)?.tip != nil }.count==2)
        }
        board.endFeedback()
        precondition(board.feedback==nil && board.feedbackClock==nil)
        board.setReplayMarks(scene.marks)
        board.stopReplay()
        precondition(board.replay == nil && board.displayedMarks[241] == .add)
        board.toggleReplayMarks()
        precondition(board.displayedMarks.isEmpty)
        board.toggleReplayMarks()
        precondition(board.displayedMarks[241] == .add && board.feedbackClock == nil)
        board.revealDependencies()
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let expected = add.new.tasks.flatMap(\.links).count
            precondition(board.feedback?.flow?.beats.count==expected)
            let clock = board.feedbackClock
            board.clamp()
            precondition(clock != nil && board.feedbackClock===clock)
            board.endFeedback()
        }
        board.prefs.links = false
        board.revealDependencies()
        precondition(board.feedback==nil)
        view.prefs.critical = false
        let blue = ReplayScene(add,viewport:view,size:frame.size,reduced:false)
        _ = renderedImage(frame.size) { blue.draw(at:blue.duration,in:frame) }
        precondition(blue.new.routes.filter { $0.target==241 && !$0.critical }.count==2)
        let change = try library.transition(report.versions[4],of:file)
        let shifted = ReplayScene(change,viewport:view,size:frame.size,reduced:false)
        let pulses = shifted.grid.flow!.beats.values
        precondition(pulses.count==2 && pulses.allSatisfy { !$0.growing } && Set(pulses.map(\.level))==[0,1])
        let drop = try library.transition(report.versions[6],of:file)
        let removing = ReplayScene(drop,viewport:view,size:frame.size,reduced:false)
        precondition(removing.old.motionGrid?.flow?.beats.count==2 && removing.grid.flow==nil)
        _ = renderedImage(frame.size) { removing.draw(at:removing.begin-0.145,in:frame) }
        precondition(abs(removing.old.motionGrid!.flow!.progress-0.5)<0.001)
        _ = renderedImage(frame.size) { removing.draw(at:removing.begin,in:frame) }
        precondition(removing.old.motionGrid?.flow?.progress==0)
        view.prefs.links = false
        precondition(ReplayScene(add,viewport:view,size:frame.size,reduced:false).grid.flow==nil)
        view.prefs.links = true; view.prefs.view = .table
        precondition(ReplayScene(add,viewport:view,size:frame.size,reduced:false).grid.flow==nil)
    }
    for relation in Relation.allCases {
        let from = Rect(x:90,y:8,width:50,height:12),to = Rect(x:240,y:4408,width:60,height:12)
        let edge = DependencyRoute(link:Link(id:2,type:relation,lag:0),target:222,from:from,to:to,height:20)
        let window = Rect(x:0,y:3500,width:500,height:120)
        let middle = DependencyStroke(edge,phase:0.405,growing:true,in:window)
        precondition(abs(middle.tip!.y-window.midY)<0.05 && middle.arrowScale==0)
        let almost = DependencyStroke(edge,phase:0.81,growing:true)
        precondition(almost.arrowScale==0 && almost.line.currentPoint==edge.points.last)
        let landing = DependencyStroke(edge,phase:0.9,growing:true)
        precondition(landing.arrowScale>0 && landing.arrowScale<1)
        let pulse = DependencyStroke(edge,phase:0.4,growing:false)
        precondition(pulse.line==edge.path && pulse.tip != nil)
    }
    let reportView = ReplayReportView(report,library:library,viewport:viewport,frame:frame)
    let panel = NSPanel(contentRect:frame,styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
    panel.contentView = reportView
    panel.setContentSize(NSSize(width:760,height:495))
    checkLayout(reportView,"回放报告")
    let divider = reportView.subviews.compactMap { $0 as? ReplayDivider }.first!
    func mouse(_ type:NSEvent.EventType,x:CGFloat,y:CGFloat? = nil,count:Int = 1) -> NSEvent {
        let pt = reportView.convert(Point(x:x,y:y ?? divider.frame.midY),to:nil)
        return NSEvent.mouseEvent(with:type,location:pt,modifierFlags:[],timestamp:0,windowNumber:panel.windowNumber,
                                  context:nil,eventNumber:1,clickCount:count,pressure:1)!
    }
    func dragDivider(by dx:CGFloat) {
        let x = divider.frame.midX+3
        precondition(reportView.hitTest(reportView.convert(Point(x:x,y:divider.frame.midY),to:reportView.superview)) === divider)
        divider.mouseDown(with:mouse(.leftMouseDown,x:x))
        divider.mouseDragged(with:mouse(.leftMouseDragged,x:x+dx))
        divider.mouseUp(with:mouse(.leftMouseUp,x:x+dx))
    }
    let listStart = divider.frame.midX
    dragDivider(by:30)
    precondition(divider.frame.midX==listStart+30)
    divider.mouseDown(with:mouse(.leftMouseDown,x:divider.frame.midX,count:2))
    precondition(divider.frame.midX==listStart)
    let filter = reportView.subviews.compactMap { $0 as? NSSegmentedControl }.first!
    let results = reportView.subviews.compactMap { ($0 as? NSScrollView)?.documentView as? NSTableView }.first!
    for (i,count) in [7,report.changes.filter(\.timeChange).count,1,11,7].enumerated() {
        filter.selectedSegment = i%4
        filter.sendAction(filter.action,to:filter.target)
        precondition(results.numberOfRows==count)
    }
    panel.setContentSize(frame.size)
    reportView.showCause()
    precondition(reportView.player?.scene.subject?.id==48)
    checkLayout(reportView,"回放时间栏")
    let player = reportView.player!,scene = player.scene
    let initial = scene.new.split
    precondition(scene.new.colX(.end)+scene.new.width(.end)<=initial)
    dragDivider(by:128)
    precondition(!player.running && scene.new.split==initial+128 && scene.old.split==scene.new.split)
    panel.setContentSize(NSSize(width:760,height:495))
    checkLayout(reportView,"最小回放窗口")
    divider.mouseDown(with:mouse(.leftMouseDown,x:divider.frame.midX,count:2))
    precondition(scene.new.split==398 && scene.new.colX(.end)+scene.new.width(.end)<=scene.new.split)
    scene.magnify(60,at:scene.new.split+110)
    scene.pan(table:100,chart:100,vertical:114)
    _ = renderedImage(scene.size) { player.draw(in:Rect(origin:.zero,size:scene.size)) }
    precondition(scene.cameraY == 114 && scene.old.chartScroll==scene.new.chartScroll && scene.new.scrollX>0)
    panel.setContentSize(frame.size)
    reportView.overView()
    reportView.all()
    checkLayout(reportView,"回放播放栏")
    for (n,version) in report.versions.enumerated() {
        let p = reportView.player!
        p.pause()
        let shot = p.scene
        precondition(shot.transition.items.map(\.id)==report.steps[n].map(\.id))
        let expected = try library.version(version.revision.number,of:file)
        precondition(shot.transition.new==expected)
        if !shot.reduced {
            if n==0 { precondition(shot.travel==0 && shot.targetScroll==0) }
            if n==2 { precondition(shot.targetScroll>0 && shot.begin>shot.travel && shot.travel>0) }
            if n>=5 { precondition(shot.framing.featured==[0,1]) }
        }
        for progress:CGFloat in [0.17,0.46,0.83] {
            p.seek((shot.begin+progress*shot.action)/shot.duration)
            precondition(!p.running)
            _ = renderedImage(shot.size) { p.draw(in:Rect(origin:.zero,size:shot.size)) }
            if n>=5 && !shot.reduced { precondition(shot.foldY != nil) }
        }
        p.advance(shot.duration)
    }
    precondition(reportView.player!.progress==1 && !reportView.player!.running)
    let key = reportView.legend
    precondition(key.marks.rows[241] == .add && key.marks.rows[46] == .edit)
    precondition(key.marks.removed.map(\.id)==[242,7,243])
    precondition(reportView.completedMarks?.counts == key.marks.counts)
    let removed = key.removalList().subviews.compactMap { ($0 as? NSScrollView)?.documentView as? NSTextView }.first!
    precondition(!removed.isEditable && removed.isSelectable && key.marks.removed.allSatisfy { removed.string.contains("#\($0.id)　\($0.name)") })
    for hidden in [true,false] {
        _ = renderedImage(reportView.bounds.size) { reportView.draw(reportView.bounds) }
        reportView.mouseDown(with:mouse(.leftMouseDown,x:key.toggle.midX,y:key.toggle.midY))
        precondition(key.hidden==hidden && reportView.player!.scene.marksHidden==hidden && key.marks.removed.count==3)
    }
    for width:CGFloat in [380,760,1280] {
        let r = Rect(x:0,y:0,width:width,height:32)
        _ = renderedImage(r.size) { key.draw(in:r) }
        precondition(r.contains(key.toggle) && r.contains(key.deletions) && !key.toggle.intersects(key.deletions))
    }
    let progress = reportView.subviews.compactMap { $0 as? NSSlider }.first!
    progress.doubleValue = 0
    progress.sendAction(progress.action,to:progress.target)
    precondition(key.marks.removed.isEmpty && key.marks.rows[46] == nil)
    progress.doubleValue = 1
    progress.sendAction(progress.action,to:progress.target)
    precondition(key.marks.rows[241] == .add && key.marks.removed.count == 3)
    precondition(!reportView.player!.running)
    reportView.overView()
    precondition(reportView.player==nil)
    panel.contentView = nil
    let dataAfterReplay = try Data(contentsOf:file)
    let history = try library.revisions(file)
    precondition(original==dataAfterReplay && history.count==8)
    try afterRestart.readReplay(file,through:8)
    let read = try library.replayNotice(file)
    let readRecent = try library.projects()
    precondition(read?.seen==1 && !readRecent[0].unreadChange)
    var latest = report.net.new
    latest.tasks[200].title = "长计划中的单点改名"
    let committed = try library.save(latest,end:Schedule(latest).end,to:file,expected:original,
                                     source:"CLI · update",summary:"改名")
    let external = try library.replayNotice(file)!
    precondition(external.unread && external.first==9 && external.actor=="命令行")
    let outOfOrder = try library.opened(report.net.new,end:report.net.after.end,file:file,bytes:original)
    let head = try library.revisions(file).first
    precondition(!outOfOrder && head?.number==9 && head?.source=="CLI · update")
    let pair = try ReplayReport(file:file,notice:external,library:library).net
    let far = ReplayScene(pair,viewport:viewport,size:frame.size,reduced:false)
    precondition(far.travel>0 && far.begin>far.travel && far.targetScroll>far.new.bodyH*3)
    _ = renderedImage(frame.size) { far.draw(at:far.travel*0.5,in:frame) }
    precondition(far.foldY != nil)
    _ = renderedImage(frame.size) { far.draw(at:far.begin,in:frame) }
    precondition(far.foldY==nil && far.cameraY==far.targetScroll)
    let still = ReplayScene(pair,viewport:viewport,size:frame.size,reduced:true)
    _ = renderedImage(frame.size) { still.draw(at:0,in:frame) }
    precondition(still.begin==0 && still.foldY==nil)
    latest.tasks[0].note = "主动保存"
    let manual = try library.save(latest,end:Schedule(latest).end,to:file,expected:committed,
                                   source:"手动",summary:"编辑备注")
    let dismissed = try library.replayNotice(file)
    precondition(dismissed?.seen==2)
    let persisted = try ReplayReport(file:file,notice:report.notice,library:library)
    precondition(persisted.steps.count==7 && persisted.net.new==report.net.new)
    let base = latest
    for n in [0,41,81,121,161,211] {
        for i in n..<n+8 { latest.tasks[i].owner="调整" }
    }
    let batch = try ReplayTransition(base,latest)
    let many = ReplayScene(batch,viewport:viewport,size:frame.size,reduced:false)
    precondition(batch.items.count==48 && many.framing.groups.count==6 && many.framing.featured==[1] && many.subject?.milestone==true)
    let only = ReplayScene(batch,viewport:viewport,size:frame.size,selected:216,reduced:false)
    precondition(only.subject?.id==216 && only.targetScroll>many.targetScroll)
    let fileBytes = try latest.fileData()
    try fileBytes.write(to:file,options:.atomic)
    try library.opened(latest,end:Schedule(latest).end,file:file,bytes:fileBytes)
    let edited = try library.replayNotice(file)!
    precondition(edited.actor=="外部" && edited.first==11 && edited.last==11 && manual != fileBytes)
    let bulk = try ReplayReport(file:file,notice:edited,library:library)
    let tour = ReplayReportView(bulk,library:library,viewport:viewport,frame:frame)
    tour.all()
    let moving = tour.player!,slider = tour.subviews.compactMap { $0 as? NSSlider }.first!
    precondition(moving.scene.pageCount==6)
    var visited = Set<Int>()
    for stop in 0..<6 {
        let shot = moving.scene
        precondition(shot.page==stop && shot.framing.featured==[stop])
        precondition(abs(slider.doubleValue-Double(stop)/6)<0.001)
        let region = shot.framing.groups[stop]
        visited.formUnion(region.changes.compactMap(\.id))
        precondition(CGFloat(region.lower)*shot.new.rowH>=shot.targetScroll &&
                     CGFloat(region.upper+1)*shot.new.rowH<=shot.targetScroll+shot.new.bodyH)
        moving.advance(shot.duration)
    }
    precondition(visited.count==48 && !moving.running && slider.doubleValue==1)
    slider.doubleValue = 0.75
    slider.sendAction(slider.action,to:slider.target)
    precondition(!moving.running && moving.scene.page==4 && abs(moving.progress-0.5)<0.001)
    tour.overView()
    let pendingPlayer = ReplayPlayer(far)
    pendingPlayer.enqueue(base,try Schedule(base))
    pendingPlayer.enqueue(latest,try Schedule(latest))
    pendingPlayer.advance(far.duration)
    precondition(pendingPlayer.scene.transition.new==latest && pendingPlayer.progress==0)
    let split = try library.transition(report.versions[6],of:file)
    let selected = ReplayScene(split,viewport:viewport,size:frame.size,selected:243,reduced:false)
    precondition(selected.framing.featured==[1] && selected.targetScroll>0)
    let two = ReplayScene(split,viewport:viewport,size:frame.size,reduced:false)
    _ = renderedImage(frame.size) { two.draw(at:two.begin+two.action*0.5,in:frame) }
    precondition(two.foldY != nil)
    two.resize(NSSize(width:730,height:144))
    precondition(two.framing.featured.count==1)
    var mixed = base
    mixed.tasks.remove(at:1)
    mixed.tasks.insert(Task(id:mixed.nextId,title:"同一批次新增"),at:221)
    mixed.nextId += 1
    let opposite = ReplayScene(try ReplayTransition(base,mixed),viewport:viewport,size:frame.size,reduced:false)
    precondition(opposite.framing.featured==[0,1] && opposite.transition.items.map(\.action)==[.remove,.add])
    precondition(opposite.action==Motion.death)
    _ = renderedImage(frame.size) { opposite.draw(at:opposite.begin+0.67,in:frame) }
    var replacement = base
    replacement.tasks[4] = Task(id:replacement.nextId,title:"原位替换")
    replacement.nextId += 1
    let staged = ReplayScene(try ReplayTransition(base,replacement),viewport:viewport,size:frame.size,reduced:false)
    precondition(staged.action==Motion.death+Motion.birth)
    let h = staged.new.rowH
    for (time,space) in [(Motion.death*Motion.closeStart,h),(Motion.death,0),(staged.action,h)] {
        _ = renderedImage(frame.size) { staged.draw(at:staged.begin+time,in:frame) }
        precondition(abs(staged.new.y(5)-staged.new.y(3)-h-space)<0.01)
    }
    var revise = base
    revise.tasks[4].title = "修订名称"
    revise.tasks[4].duration += 2
    let edit = ReplayScene(try ReplayTransition(base,revise),viewport:viewport,size:frame.size,reduced:false)
    if edit.new.gantt && edit.new.captionMode.contains(.title) {
        precondition(edit.grid.oldCaptions[base.tasks[4].id]?.title==base.tasks[4].ganttTitle)
    }
    for u:CGFloat in [0,0.22,0.5,0.68,1] {
        _ = renderedImage(frame.size) { edit.draw(at:edit.begin+u*edit.action,in:frame) }
    }
    var block = base
    let part = block.tasks[1...5]
    block.tasks.removeSubrange(1...5); block.tasks.insert(contentsOf:part,at:9)
    let group = ReplayScene(try ReplayTransition(base,block),viewport:viewport,size:frame.size,reduced:false)
    _ = renderedImage(frame.size) { group.draw(at:group.begin+group.action*0.42,in:frame) }
    let positions = part.map { group.new.y(group.new.indices[$0.id]!) }
    for i in 1..<positions.count { precondition(abs(positions[i]-positions[i-1]-group.new.rowH)<0.01) }
    block.tasks.removeFirst(35)
    let dense = ReplayScene(try ReplayTransition(base,block),viewport:viewport,size:frame.size,reduced:false)
    _ = renderedImage(frame.size) { dense.draw(at:dense.begin+0.625,in:frame) }
    for p:CGFloat in [0,0.1,0.55,0.9,1] {
        precondition(Motion.height(p,deleting:true)>=0 && Motion.height(p,deleting:false)>=0)
    }
    precondition(Motion.height(0,deleting:false)==0 && Motion.height(1,deleting:true)==0)
    let visitFile = folder.appendingPathComponent("interval.aproj")
    var demo = Plan.sample(), bytes:Data?
    func saveVisit(_ source:String) throws {
        bytes = try library.save(demo,end:Schedule(demo).end,to:visitFile,expected:bytes,source:source,summary:"区间")
    }
    try saveVisit("手动")
    try library.visit(visitFile,displaying:bytes!)
    demo.tasks[1].note = "第一次"
    try saveVisit("AI · update")
    try library.readReplay(visitFile,through:2)
    demo.tasks[0].owner = "手动换人"
    try saveVisit("手动")
    demo.tasks[1].note = "第二次"
    try saveVisit("AI · update")
    demo.tasks[2].note = "最后一次"
    try saveVisit("AI · update")
    let live = try library.replayTimeline(visitFile)
    precondition(live.betweenVisits==nil && live.live?.first==2 && live.live?.last==5)
    try afterRestart.visit(visitFile,displaying:bytes!)
    let timeline = try library.replayTimeline(visitFile)
    let interval = try ReplayReport(file:visitFile,notice:timeline.betweenVisits!,library:library)
    precondition(interval.interleaved && interval.versions.map(\.revision.number)==[2,4,5])
    precondition(interval.changes.count==3 && !interval.changes.contains { $0.id==demo.tasks[0].id })
    precondition(timeline.live==nil && timeline.interval(from:2,to:3,onlyAI:true)==nil)
    let selectedRange = try ReplayReport(file:visitFile,notice:timeline.interval(from:2,to:4,onlyAI:false)!,library:library)
    precondition(!selectedRange.interleaved && selectedRange.versions.map(\.revision.number)==[3,4])
    let selectedAI = try ReplayReport(file:visitFile,notice:timeline.interval(from:2,to:4,onlyAI:true)!,library:library)
    precondition(selectedAI.versions.count==1 && selectedAI.net.old.tasks[0].owner=="手动换人")
    precondition(timeline.index(at:timeline.versions.last!.created)==4)
    let unaltered = try Data(contentsOf:visitFile)
    precondition(unaltered==bytes)
    try library.visit(visitFile,displaying:bytes!)
    let unchanged = try afterRestart.replayTimeline(visitFile)
    precondition(unchanged.betweenVisits==nil && unchanged.previous==5)
    print("Replay · 240 rows, visits, AI-only ranges, manual edits, filters, divider drag, read-only scrub and live edits OK")
}
