import Cocoa

extension ReplayAction {
    var ink:NSColor {
        switch self {
        case .add: return Ink.blue
        case .remove: return Ink.amberText
        case .finish: return Ink.done
        case .move: return Ink.pair(0x7652C7,0xBDA3FA)
        case .edit,.project: return Ink.sub
        case .cascade: return Ink.pair(0x197C9B,0x79D1EB)
        }
    }
}

private final class ReplayRowView:NSTableCellView {
    var change:ReplayItem!
    var step:String = ""
    override var isFlipped:Bool { true }
    override func draw(_ dirtyRect:NSRect) {
        let color = change.action.ink
        let mid = bounds.midY,w = bounds.width
        if backgroundStyle == .emphasized { box(bounds,Ink.focus) }
        let pill = Rect(x:8,y:mid-11,width:45,height:22)
        box(pill,color.withAlphaComponent(0.11),7)
        label(change.action.rawValue,pill,11.5,color,.semibold,.center)
        let col = min(361,round(w*0.38))
        if change.milestone { diamond(74,mid-9,5,Ink.amber) }
        let nameX:CGFloat = change.milestone ? 85:68
        label(change.name,Rect(x:nameX,y:mid-21,width:col-nameX-8,height:22),13,Ink.text,.semibold)
        label(step+change.location,Rect(x:68,y:mid+1,width:col-76,height:20),11,Ink.sub,.regular)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let details = change.detail.replacingOccurrences(of:"\n",with:" ")
        let width = max(45,w-col-51)
        let font = NSFont.systemFont(ofSize:12)
        let attrs:[NSAttributedString.Key:Any] = [.font:font,.foregroundColor:Ink.sub,.paragraphStyle:style]
        let two = (details as NSString).size(withAttributes:attrs).width>width
        (details as NSString).draw(in:Rect(x:col,y:mid-(two ? 16:8),width:width,height:two ? 34:18),withAttributes:attrs)
        icon("play.circle",w-24,mid,17,Ink.blue)
        box(Rect(x:8,y:bounds.maxY-1,width:w-20,height:1),Ink.grid)
    }
}

final class ReplayReportView:NSView,NSWindowDelegate,NSTableViewDelegate,NSTableViewDataSource {
    let report:ReplayReport
    private let library:Library
    private let viewport:ReplayViewport
    private let path:[ReplayItem]
    private let stamp:String
    private let playAll = NSButton(),back = NSButton(),done = NSButton()
    private let cause = NSButton(),restart = NSButton()
    private let pages:NSSegmentedControl
    private let list = NSScrollView(),table = NSTableView()
    private let groups = NSPopUpButton()
    private let play = NSButton(),next = NSButton(),prior = NSButton()
    private let speed = NSPopUpButton()
    private let slider = NSSlider(value:0,minValue:0,maxValue:1,target:nil,action:nil)
    private var items = [(entry:ReplayItem,step:Int?)]()
    private(set) var player:ReplayPlayer?
    private var sequence = [Int]()
    private var index = 0
    private var chosen:Int?
    private var onScreen:[NSView] { [pages,list,playAll,cause] }
    private var transport:[NSView] { [back,play,speed,prior,next,slider,groups,restart] }
    private var gridRect:Rect { Rect(x:0,y:82,width:bounds.width,height:bounds.height-139) }
    override var isFlipped:Bool { true }
    override var isOpaque:Bool { true }
    override var acceptsFirstResponder:Bool { true }

    init(_ report:ReplayReport,library:Library,viewport:ReplayViewport,frame:Rect,demo:Bool = false) {
        self.report = report; self.library = library; self.viewport = viewport
        path = report.milestonePath
        let date = DateFormatter()
        date.dateFormat = "MM 月 dd 日  HH:mm"
        stamp = date.string(from:report.versions.last!.revision.created)
        let stones = report.net.items.filter(\.milestone).count
        pages = NSSegmentedControl(labels:["最终变化 \(report.net.items.count)","全部步骤 \(report.versions.count)","里程碑 \(stones)"],
                                   trackingMode:.selectOne,target:nil,action:nil)
        super.init(frame:frame)
        autoresizingMask = [.width,.height]
        pages.target = self; pages.action = #selector(rebuild); pages.selectedSegment = 0
        pages.setEnabled(stones>0,forSegment:2)
        for control in onScreen+transport+[done] { addSubview(control) }
        for (button,title,symbol,selector) in [
            (playAll,"完整回放","play.fill",#selector(all)),(back,"回放报告","chevron.left",#selector(overView)),
            (done,demo ? "退出演示":"返回最新","",#selector(close)),(prior,"","backward.end.fill",#selector(previousStep)),
            (cause,path.count>1 ? "看改期过程":"回看里程碑","play.circle",#selector(showCause)),
            (restart,"","arrow.counterclockwise",#selector(fromStart)),
            (play,"","play.fill",#selector(toggle)),(next,"","forward.end.fill",#selector(nextStep))
        ] {
            button.target = self; button.action = selector; button.title = title
            button.setButtonType(.momentaryPushIn); button.bezelStyle = .rounded
            if !symbol.isEmpty {
                button.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
                button.imagePosition = title.isEmpty ? .imageOnly:.imageLeading
                button.symbolConfiguration = .init(pointSize:11,weight:.semibold)
            }
        }
        playAll.bezelColor = Ink.primary; play.bezelColor = Ink.primary
        restart.setAccessibilityLabel("从头播放"); restart.toolTip = "从头播放"
        prior.setAccessibilityLabel("上一步"); next.setAccessibilityLabel("下一步")
        prior.toolTip = "上一步  ←"; next.toolTip = "下一步  →"
        cause.toolTip = path.map(\.name).joined(separator:" → ")
        speed.addItems(withTitles:["0.25×","0.5×","1×","1.5×","2×"]); speed.selectItem(at:2)
        speed.target = self; speed.action = #selector(rateChanged); speed.setAccessibilityLabel("播放速度")
        slider.isContinuous = true; slider.target = self; slider.action = #selector(scrub)
        slider.setAccessibilityLabel("回放进度")
        groups.target = self; groups.action = #selector(region); groups.setAccessibilityLabel("跳转到本次修改的位置")
        let column = NSTableColumn(identifier:.init("changes"))
        column.resizingMask = .autoresizingMask; column.width = frame.width-46
        table.addTableColumn(column); table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.intercellSpacing = .zero; table.headerView = nil; table.style = .plain
        table.rowHeight = 55; table.dataSource = self; table.delegate = self
        table.backgroundColor = Ink.paper; table.target = self; table.action = #selector(showRow)
        table.setAccessibilityLabel("回放变化列表，选中一项可单独回看")
        list.documentView = table; list.hasVerticalScroller = true; list.autohidesScrollers = true
        list.drawsBackground = false
        overView()
    }
    required init?(coder:NSCoder) { fatalError() }
    func numberOfRows(in tableView:NSTableView) -> Int { items.count }
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int) -> NSView? {
        guard let column = tableColumn else { return nil }
        let view = (tableView.makeView(withIdentifier:column.identifier,owner:self) as? ReplayRowView) ?? ReplayRowView()
        let item = items[row]
        view.identifier = column.identifier; view.change = item.entry
        view.step = item.step.map { "第 \($0+1) 步   ·   " } ?? ""
        view.toolTip = item.entry.name+"\n"+item.entry.location+"\n"+item.entry.detail
        view.setAccessibilityLabel(view.step+item.entry.action.rawValue+item.entry.name+"，"+item.entry.detail)
        view.needsDisplay = true
        return view
    }
    @objc private func rebuild() {
        items.removeAll(keepingCapacity:true)
        if pages.selectedSegment == 1 {
            for (i,batch) in report.steps.enumerated() {
                for change in batch { items.append((change,i)) }
            }
        } else {
            for change in report.net.items where pages.selectedSegment == 0 || change.milestone {
                items.append((change,nil))
            }
        }
        table.reloadData(); table.sizeLastColumnToFit()
        if !items.isEmpty { table.scrollRowToVisible(0) }
        list.isHidden = items.isEmpty
        needsDisplay = true
    }
    @objc func overView() {
        player?.pause(); player = nil
        for v in transport { v.isHidden = true }
        for v in onScreen { v.isHidden = false }
        cause.isHidden = path.isEmpty
        rebuild(); window?.makeFirstResponder(self)
    }
    @objc private func close() {
        player?.pause()
        NSApp.stopModal()
    }
    func windowShouldClose(_ sender:NSWindow) -> Bool { close(); return false }
    func windowDidResignKey(_ notification:Notification) { player?.pause(); updateControls() }
    @objc func all() {
        sequence = Array(report.versions.indices); chosen = nil
        show(0)
    }
    @objc private func fromStart() { show(0) }
    @objc func showCause() {
        let ids = Set(path.compactMap(\.id))
        sequence = report.steps.indices.filter { i in report.steps[i].contains { $0.id.map(ids.contains) == true } }
        chosen = path.last?.id
        if !sequence.isEmpty { show(0) }
    }
    @objc private func showRow() {
        let row = table.clickedRow>=0 ? table.clickedRow:table.selectedRow
        guard items.indices.contains(row) else { return }
        let change = items[row]
        chosen = change.entry.id
        if let step = change.step { sequence = [step] }
        else { sequence = report.steps.indices.filter { i in report.steps[i].contains { $0.id==chosen } } }
        if !sequence.isEmpty { show(0) }
    }
    @objc private func previousStep() { if index>0 { show(index-1) } }
    @objc private func nextStep() { if index+1<sequence.count { show(index+1) } }
    @objc private func toggle() {
        guard let player else { return }
        if player.running { player.pause(); updateControls() }
        else if player.progress>=1 && index==sequence.count-1 { show(0) }
        else { player.start() }
    }
    @objc private func rateChanged() {
        player?.rate = [0.25,0.5,1,1.5,2][speed.indexOfSelectedItem]
    }
    @objc private func scrub() {
        let position = slider.doubleValue*Double(sequence.count)
        let i = min(sequence.count-1,Int(position))
        if i != index { show(i,autoplay:false) }
        player?.seek(position-Double(i))
    }
    @objc private func region() {
        guard let player else { return }
        let all = player.scene.framing.groups
        let i = groups.indexOfSelectedItem-1
        show(index,target:all.indices.contains(i) ? all[i].focus.id : nil)
    }

private func show(_ i:Int,target:Int? = nil,autoplay:Bool = true) {
        player?.pause()
        do {
            let step = report.versions[sequence[i]]
            let transition = try report.versions.count == 1 ? report.net:library.transition(step,of:report.file)
            var view = viewport
            if let previous = player?.scene,i==index+1 && sequence[i]==sequence[index]+1 {
                view.scroll = previous.targetScroll; view.chart = previous.new.chartScroll
            }
            let pick = target ?? chosen.flatMap { id in transition.items.contains { $0.id==id } ? id:nil }
            let scene = ReplayScene(transition,viewport:view,size:gridRect.size,selected:pick)
            let p = ReplayPlayer(scene)
            player = p; index = i
            for v in onScreen { v.isHidden = true }
            for v in transport { v.isHidden = false }
            rateChanged(); updateGroups()
            p.refresh = { [weak self] in self?.updateControls() }
            p.finished = { [weak self] in
                guard let self else { return }
                if self.index+1 < self.sequence.count { self.show(self.index+1) }
                else { self.updateControls() }
            }
            if autoplay { p.start(); window?.makeFirstResponder(self) }
            else { updateControls() }
        } catch {
            overView()
            NSAlert(error:error).runModal()
        }
    }

    private func updateGroups() {
        guard let scene = player?.scene else { return }
        let parts = scene.framing.groups
        groups.isHidden = parts.count < 2
        groups.removeAllItems()
        groups.addItem(withTitle:"重点位置")
        for (i,part) in parts.enumerated() {
            groups.addItem(withTitle:"\(i+1)  ·  "+part.label+"  "+part.focus.name)
        }
        if let id = scene.selected,let n = parts.firstIndex(where:{ $0.changes.contains { $0.id==id } }) {
            groups.selectItem(at:n+1)
        }
    }
    private func updateControls() {
        guard let player else { return }
        slider.doubleValue = (Double(index)+player.progress)/Double(sequence.count)
        let end = player.progress>=1 && index==sequence.count-1
        let title = player.running ? "暂停" : end ? "重新播放":"继续"
        if play.toolTip != title {
            play.toolTip = title; play.setAccessibilityLabel(title)
            play.image = NSImage(systemSymbolName:player.running ? "pause.fill" : end ? "arrow.counterclockwise":"play.fill",
                                 accessibilityDescription:title)
        }
        prior.isEnabled = index>0; next.isEnabled = index+1<sequence.count
        needsDisplay = true
    }
    override func layout() {
        super.layout()
        let w = bounds.width,h = bounds.height
        done.frame = Rect(x:w-116,y:24,width:98,height:32)
        playAll.frame = Rect(x:w-234,y:24,width:112,height:32)
        cause.frame = Rect(x:w-162,y:108,width:128,height:32)
        pages.frame = Rect(x:18,y:165,width:359,height:30)
        list.frame = Rect(x:17,y:209,width:w-34,height:max(60,h-220))
        table.sizeLastColumnToFit()
        back.frame = Rect(x:13,y:24,width:118,height:32)
        groups.frame = Rect(x:w-313,y:25,width:184,height:31)
        restart.frame = Rect(x:15,y:h-44,width:43,height:32)
        prior.frame = Rect(x:65,y:h-44,width:45,height:32)
        play.frame = Rect(x:117,y:h-44,width:52,height:32)
        next.frame = Rect(x:176,y:h-44,width:45,height:32)
        speed.frame = Rect(x:w-103,y:h-43,width:84,height:30)
        slider.frame = Rect(x:237,y:h-40,width:max(70,w-463),height:24)
        if let scene = player?.scene,scene.size != gridRect.size {
            let fraction = player!.progress
            let resume = player!.running
            scene.resize(gridRect.size)
            updateGroups()
            player?.seek(fraction)
            if resume { player?.start() }
        }
    }
    override func draw(_ dirtyRect:Rect) {
        let w = bounds.width,h = bounds.height
        box(bounds,Ink.paper)
        box(Rect(x:0,y:81,width:w,height:1),Ink.rule)
        if let player {
            let step = report.versions[sequence[index]].revision
            let width = w-(groups.isHidden ? 278:469)
            let heading = player.scene.title
            label(heading,Rect(x:140,y:12,width:width,height:31),17,Ink.text,.semibold)
            let shot = player.scene
            var detail = shot.transition.summary
            if shot.framing.featured.count<=1,let item = shot.subject {
                detail = (item.row.map { "第 \($0) 行   ·   " } ?? "")+item.detail
                if shot.framing.groups.count>1 { detail = "共 \(shot.framing.groups.count) 处   ·   "+detail }
            }
            let subtitle = "只读回放   ·   V\(step.number-1) → V\(step.number)   ·   "+detail
            label(subtitle,Rect(x:140,y:44,width:width,height:22),12,Ink.sub)
            player.draw(in:gridRect)
            box(Rect(x:0,y:h-57,width:w,height:1),Ink.rule)
            label("第 \(index+1) / \(sequence.count) 步",Rect(x:w-222,y:h-42,width:108,height:28),12,Ink.sub,.medium,.center,digits:true)
            return
        }
        let net = report.net
        let heading = report.actor+" 回放  ·  "+net.new.name
        label(heading,Rect(x:24,y:11,width:w-270,height:33),19,Ink.text,.semibold)
        let meta = "V\(report.notice.first-1) → V\(report.notice.last)   ·   "+net.summary
        label(w>=1040 ? stamp+"   ·   "+meta:meta,Rect(x:24,y:44,width:w-270,height:21),12.5,Ink.sub)
        let hero = Rect(x:19,y:94,width:w-38,height:60)
        box(hero,Ink.head,10)
        let tone = net.impact.days > 0 ? Ink.warn:net.impact.days < 0 ? Ink.done:Ink.blue
        icon("calendar",41,hero.midY,15,tone)
        if let item = path.last {
            let anchor = min(385,w*0.38)
            let first = net.deliveryTitle, detail = net.deliveryDates
            label(first,Rect(x:58,y:detail.isEmpty ? 110:100,width:anchor-66,height:26),14,tone,.semibold)
            label(detail,Rect(x:58,y:125,width:anchor-66,height:21),12,Ink.sub,.medium,digits:true)
            box(Rect(x:anchor,y:106,width:1,height:36),Ink.rule)
            diamond(anchor+20,113,5,Ink.amber)
            let width = w-anchor-210
            label(item.name,Rect(x:anchor+34,y:100,width:width,height:25),14,Ink.text,.semibold)
            var impact = item.action.rawValue+"  ·  "+item.detail
            if path.count>1 {
                let origin = path[0]
                var start = origin.name
                if let id = origin.id,let i = net.before.outline.index[id],let j = net.after.outline.index[id] {
                    let delta = net.new.tasks[j].duration-net.old.tasks[i].duration
                    if delta != 0 { start += delta>0 ? " +\(delta) 天":" \(delta) 天" }
                }
                impact = ([start]+path.dropFirst().map(\.name)).joined(separator:"  →  ")
            }
            label(impact,Rect(x:anchor+34,y:124,width:width,height:22),12,Ink.sub)
        } else {
            label(net.delivery,Rect(x:58,y:94,width:w-95,height:60),13.5,tone,.semibold)
        }
        label("点击一项单独回看  ·  播放不会改动计划",Rect(x:391,y:166,width:w-417,height:27),12,Ink.sub,.regular,.right)
        box(Rect(x:21,y:204,width:w-42,height:1),Ink.rule)
        if items.isEmpty {
            label("两版内容一致，可切换到「全部步骤」查看中间变化",Rect(x:22,y:242,width:w-44,height:42),14,Ink.sub,.medium,.center)
        }
    }
    override func mouseDown(with event:NSEvent) {
        let point = convert(event.locationInWindow,from:nil)
        if gridRect.contains(point),let p = player {
            p.pause(); updateControls()
            let scene = p.scene
            if let cut = scene.foldY,scene.framing.featured.count==2,p.time>=scene.begin {
                let y = point.y-gridRect.minY-(scene.new.body-scene.new.top)
                if y>=0 && (y<cut || y>cut+26) {
                    let slot = scene.framing.featured[y<cut ? 0:1]
                    show(index,target:scene.framing.groups[slot].focus.id,autoplay:false)
                    if let next = player {
                        let t = next.scene.begin+max(0,p.time-scene.begin)
                        next.seek(t/next.scene.duration)
                    }
                }
            }
        }
        window?.makeFirstResponder(self)
    }
    override func keyDown(with event:NSEvent) {
        switch event.keyCode {
        case 53: if player == nil { close() } else { overView() }
        case 49: if player == nil { all() } else { toggle() }
        case 123 where player != nil: previousStep()
        case 124 where player != nil: nextStep()
        case 36: if player == nil { all() } else { toggle() }
        default: super.keyDown(with:event)
        }
    }
}

extension Planner {
    func replayReport(_ file:URL,_ notice:ReplayNotice) {
        do {
            let library = try Library()
            let report = try ReplayReport(file:file,notice:notice,library:library)
            try presentReplay(report,library:library,demo:false)
        } catch { problem(error) }
    }
    func presentReplay(_ report:ReplayReport,library:Library,demo:Bool) throws {
        let file = report.file,notice = report.notice
        let wasModal = modal
        modal = true
        defer {
            modal = wasModal
            if !wasModal && !showingHome { refreshExternal(animate:false) }
        }
        let current = !showingHome && url == file
        let viewport = ReplayViewport(current ? board:nil,layout:report.net.new.layout)
        let visible = window?.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
        let rect = Rect(x:0,y:0,width:min(1280,visible.width-48),height:min(808,visible.height-85))
        let view = ReplayReportView(report,library:library,viewport:viewport,frame:rect,demo:demo)
        let panel = NSPanel(contentRect:rect,styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        panel.isReleasedWhenClosed = false; panel.worksWhenModal = true
        panel.title = "回放报告 · "+report.net.new.name
        panel.minSize = NSSize(width:min(rect.width,760),height:min(rect.height,495))
        panel.contentView = view; panel.delegate = view
        panel.setFrameOrigin(Point(x:visible.midX-panel.frame.width/2,y:visible.midY-panel.frame.height/2))
        panel.makeFirstResponder(view)
        if !demo && notice.unread {
            try library.readReplay(file,through:notice.last)
            if current { board.setNotice(try library.replayNotice(file)) }
        }
        if demo { view.all() }
        NSApp.runModal(for:panel)
        view.player?.pause()
        panel.orderOut(nil); panel.delegate = nil; panel.contentView = nil
        if !demo && showingHome { home?.reload() }
    }
}
