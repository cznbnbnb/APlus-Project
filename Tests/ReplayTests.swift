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
    // Render solid black in place of the real glyphs to measure the exposed,
    // moving and unrevealed regions without depending on installed fonts.
    precondition(abs(Motion.birth*1.15-1.56)<0.001)
    for width in [720,1280,2240] {
        let row = Rect(x:0,y:0,width:width,height:28)
        let context = CGContext(data:nil,width:width,height:28,bitsPerComponent:8,bytesPerRow:width*4,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:true)
        var previous = 0
        var halfway = Data()
        for i in 0...20 {
            box(row,.white)
            Motion.wave(row,CGFloat(i)/20,seams:[],phase:0) { box(row,.black) }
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
        box(row,.white)
        Motion.wave(row,0.5,seams:[],phase:0) { box(row,.black) }
        precondition(Data(bytes:context.data!,count:width*28*4)==halfway)
        NSGraphicsContext.restoreGraphicsState()
    }
    let afterRestart = try Library(at:folder)
    let pending = try afterRestart.replayNotice(file)
    let recent = try afterRestart.projects()
    precondition(pending==report.notice && recent.count==1 && recent[0].unreadChange)
    let viewport = ReplayViewport(nil,layout:nil)
    let frame = Rect(x:0,y:0,width:1120,height:655)
    let reportView = ReplayReportView(report,library:library,viewport:viewport,frame:frame)
    let panel = NSPanel(contentRect:frame,styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
    panel.contentView = reportView
    panel.setContentSize(NSSize(width:760,height:495))
    checkLayout(reportView,"回放报告")
    panel.setContentSize(frame.size)
    reportView.showCause()
    precondition(reportView.player?.scene.subject?.id==48)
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
    _ = renderedImage(frame.size) { opposite.draw(at:opposite.begin+0.67,in:frame) }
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
    print("Replay · isolated 240-row example, revision groups, net vs steps, scrub, read state, far jump, split and queued live edits OK")
}
