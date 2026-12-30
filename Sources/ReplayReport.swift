import Cocoa

private final class ReplayTable:NSTableView {
    override func keyDown(with event:NSEvent) {
        switch event.keyCode {
        case 36,49,53,76: nextResponder?.keyDown(with:event)
        default: super.keyDown(with:event)
        }
    }
}

final class ReplayReportView:NSView,NSWindowDelegate,NSTableViewDelegate,NSTableViewDataSource,NSSearchFieldDelegate {
    let report:ReplayReport
    private(set) var replacement:ReplayReport?
    private let library:Library
    private var viewport:ReplayViewport
    private let path:[ReplayItem]
    private let stamp:String
    private let scheduleSummary:String
    private let shiftCount:Int
    private let playAll = NSButton(),back = NSButton(),done = NSButton(),range = NSButton()
    private let cause = NSButton(),restart = NSButton(),playOne = NSButton()
    private let pages:NSSegmentedControl
    private let list = NSScrollView(),table = ReplayTable()
    private let detail = NSScrollView(),comparison = ReplayComparison()
    private let search = NSSearchField()
    private let divider = ReplayDivider()
    private var listRatio:CGFloat?
    private let horizontal = PlanScroller("回放表格"),chart = PlanScroller("回放时间轴")
    private let vertical = PlanScroller("回放任务",vertical:true)
    private let groups = NSPopUpButton(frame:.zero,pullsDown:true)
    private let play = NSButton(),next = NSButton(),prior = NSButton()
    private let speed = NSPopUpButton()
    private let slider = NSSlider(value:0,minValue:0,maxValue:1,target:nil,action:nil)
    private var items = [(entry:ReplayItem,step:Int?)]()
    private(set) var player:ReplayPlayer?
    let legend = ReplayLegend()
    private var showingCurrentMarks = false
    private(set) var completedMarks:ReplayMarks?
    private var sequence = [Int]()
    private var index = 0
    private var chosen:Int?
    private var touring = false
    private var listWidth:CGFloat {
        let proposed = listRatio.map { bounds.width*$0 } ?? min(600,bounds.width*0.415)
        return round(max(290,min(proposed,bounds.width-396)))
    }
    private var current:(entry:ReplayItem,step:Int?)? {
        items.indices.contains(table.selectedRow) ? items[table.selectedRow]:nil
    }
    private var onScreen:[NSView] { [pages,list,playAll,cause,playOne,detail,search,range] }
    private var transport:[NSView] { [back,play,speed,prior,next,slider,groups,restart,horizontal,chart,vertical] }
    private let reportTop:CGFloat = 181
    private var gridRect:Rect { Rect(x:0,y:96,width:bounds.width,height:bounds.height-194) }
    override var isFlipped:Bool { true }
    override var isOpaque:Bool { true }
    override var acceptsFirstResponder:Bool { true }

    init(_ report:ReplayReport,library:Library,viewport initial:ReplayViewport,frame:Rect,demo:Bool = false) {
        self.report = report; self.library = library
        var view = initial
        // Keep the user's other columns accessible after the dates, even for
        // a table-only project. This viewport is never saved in the document.
        let first:[Column] = [.id,.title,.start,.end,.duration]
        let rest = view.prefs.columns.filter { !first.contains($0) }
        view.inspecting = true; view.scale = 1; view.left = 0; view.chart = 0
        view.zoom = nil; view.prefs.scale = .fit; view.prefs.view = .gantt
        view.prefs.columns = first+rest
        view.prefs.widths.merge(["id":53,"start":96,"end":96,"duration":59]) { _,new in new }
        viewport = view
        path = report.milestonePath
        let date = DateFormatter()
        date.dateFormat = "M 月 d 日  HH:mm"
        stamp = date.string(from:report.versions.last!.revision.created)
        let changes = report.changes
        let shifts = changes.filter(\.rescheduled)
        shiftCount = shifts.count
        let late = shifts.filter { $0.direction>0 }.count,early = shifts.filter { $0.direction<0 }.count
        let pending = shifts.count-late-early
        let parts = [(late,"推迟"),(early,"提前"),(pending,"待排变化")].compactMap { n,title in n>0 ? "\(title) \(n) 项":nil }
        scheduleSummary = parts.isEmpty ? "已有任务起止日未变":parts.joined(separator:"  ·  ")
        let stones = changes.filter(\.milestone).count
        let timed = changes.filter(\.timeChange).count
        pages = NSSegmentedControl(labels:["全部 \(changes.count)","时间 \(timed)","里程碑 \(stones)","按步骤 \(report.versions.count)"],
                                   trackingMode:.selectOne,target:nil,action:nil)
        super.init(frame:frame)
        autoresizingMask = [.width,.height]
        pages.target = self; pages.action = #selector(rebuild)
        pages.selectedSegment = changes.isEmpty ? 3:0
        pages.setEnabled(timed>0,forSegment:1); pages.setEnabled(stones>0,forSegment:2)
        pages.setToolTip("只看起止日期、工期、目标日等时间变化",forSegment:1)
        pages.setToolTip("按每次保存展开，包括后来撤销的变化",forSegment:3)
        search.placeholderString = "查找任务或字段"; search.delegate = self
        search.setAccessibilityLabel("在回放报告中查找")
        for control in onScreen+transport+[done,divider] { addSubview(control) }
        for (button,title,symbol,selector) in [
            (playAll,"完整回放","play.fill",#selector(all)),(back,"返回报告","chevron.left",#selector(overView)),
            (range,"选区间","calendar",#selector(chooseRange)),
            (done,demo ? "退出演示":"返回最新","",#selector(close)),(prior,"","backward.end.fill",#selector(previousStep)),
            (cause,path.count>1 ? "追溯改期":"回看节点","play.circle",#selector(showCause)),
            (restart,"","arrow.counterclockwise",#selector(fromStart)),
            (playOne,"回放此项","play.fill",#selector(showRow)),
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
        range.toolTip = "按版本或时间回放 · 可以只看 AI 的修改"
        playOne.toolTip = "双击列表中的一项或按回车回放"
        restart.setAccessibilityLabel("从头播放"); restart.toolTip = "从头播放"
        cause.toolTip = path.map(\.name).joined(separator:" → ")
        speed.addItems(withTitles:["0.25×","0.5×","1×","1.5×","2×"]); speed.selectItem(at:2)
        speed.target = self; speed.action = #selector(rateChanged); speed.setAccessibilityLabel("播放速度")
        slider.isContinuous = true; slider.target = self; slider.action = #selector(scrub)
        slider.setAccessibilityLabel("回放进度")
        groups.target = self; groups.action = #selector(region); groups.setAccessibilityLabel("切换回放任务")
        let column = NSTableColumn(identifier:.init("changes"))
        column.resizingMask = .autoresizingMask; column.width = listWidth
        table.addTableColumn(column); table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.intercellSpacing = .zero; table.headerView = nil; table.style = .plain
        table.rowHeight = 56; table.dataSource = self; table.delegate = self
        table.backgroundColor = Ink.paper; table.target = self; table.doubleAction = #selector(showRow)
        table.setAccessibilityLabel("变化列表，单击比较，双击回放")
        list.documentView = table; detail.documentView = comparison
        for scroll in [list,detail] {
            scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
            scroll.drawsBackground = false
        }
        divider.setAccessibilityElement(true)
        divider.setAccessibilityRole(.splitter)
        divider.setAccessibilityLabel("分隔条，左右拖动调整宽度，双击还原")
        divider.toolTip = "左右拖动调整宽度，双击还原"
        divider.move = { [weak self] value in self?.divide(value) }
        horizontal.onScroll = { [weak self] value in self?.pan(table:value) }
        chart.onScroll = { [weak self] value in self?.pan(chart:value) }
        vertical.onScroll = { [weak self] value in self?.pan(vertical:value) }
        overView()
        rebuild()
    }
    required init?(coder:NSCoder) { fatalError() }

    func numberOfRows(in tableView:NSTableView) -> Int { items.count }
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int) -> NSView? {
        guard let column = tableColumn else { return nil }
        let view = (tableView.makeView(withIdentifier:column.identifier,owner:self) as? ReplayRowView) ?? ReplayRowView()
        let item = items[row]
        view.identifier = column.identifier; view.change = item.entry
        view.step = item.step.map {
            let revision = report.versions[$0].revision
            return "V\(revision.number)  \(revision.author)   ·   "
        } ?? ""
        view.toolTip = item.entry.name+"\n"+item.entry.context+" · "+item.entry.brief
        view.setAccessibilityLabel(view.step+item.entry.action.rawValue+item.entry.name+"，"+item.entry.brief)
        view.needsDisplay = true
        return view
    }
    func tableViewSelectionDidChange(_ notification:Notification) {
        guard let selected = current else { playOne.isEnabled = false; return }
        let version = selected.step.map { report.versions[$0].revision.number }
        let chain = version == nil && path.contains(where:{ $0.id == selected.entry.id }) ? path:[]
        var history = [(Revision,ReplayItem)]()
        if version == nil && report.versions.count>1 {
            for (i,step) in report.steps.enumerated() {
                if let item = step.first(where:{ $0.id == selected.entry.id }) {
                    history.append((report.versions[i].revision,item))
                }
            }
        }
        comparison.show(selected.entry,from:(version ?? report.versions[0].revision.number)-1,
                        to:version ?? report.versions.last!.revision.number,width:detail.contentSize.width,
                        chain:chain,history:history)
        detail.contentView.scroll(to:.zero)
        detail.reflectScrolledClipView(detail.contentView)
        playOne.isEnabled = true
        needsDisplay = true
    }
    func controlTextDidChange(_ obj:Notification) { rebuild() }

    @objc private func rebuild() {
        let query = search.stringValue.clean
        let page = pages.selectedSegment
        let pick = current?.entry.id
        items.removeAll(keepingCapacity:true)
        if page == 3 || report.interleaved {
            for (i,batch) in report.steps.enumerated() {
                for change in batch where page == 0 || page == 3 || (page == 1 ? change.timeChange:change.milestone) {
                    items.append((change,i))
                }
            }
        } else {
            for change in report.net.items where page == 0 || (page == 1 ? change.timeChange:change.milestone) {
                items.append((change,nil))
            }
        }
        if page != 3 {
            // Put the most informative item on screen without moving the user's
            // selection when they come back from playback.
            items.sort { a,b in
                func priority(_ item:ReplayItem) -> Int {
                    if item.rescheduled { return item.milestone ? 0:1 }
                    return item.timeChange ? 2:item.milestone ? 3:4
                }
                return priority(a.entry)<priority(b.entry)
            }
        }
        if !query.isEmpty {
            items.removeAll { row in
                let item = row.entry
                if item.name.localizedCaseInsensitiveContains(query) || item.context.localizedCaseInsensitiveContains(query) ||
                    item.brief.localizedCaseInsensitiveContains(query) || item.action.rawValue.contains(query) { return false }
                return !(item.fields+item.dates).contains { field in
                    field.name.contains(query) || field.before.localizedCaseInsensitiveContains(query) || field.after.localizedCaseInsensitiveContains(query)
                }
            }
        }
        table.deselectAll(nil)
        table.reloadData(); table.sizeLastColumnToFit()
        if !items.isEmpty {
            let row = page == 3 ? 0:items.firstIndex(where:{ pick != nil && $0.entry.id == pick }) ?? 0
            table.selectRowIndexes(IndexSet(integer:row),byExtendingSelection:false)
            table.scrollRowToVisible(row)
        }
        list.isHidden = items.isEmpty; detail.isHidden = items.isEmpty
        divider.isHidden = items.isEmpty; playOne.isHidden = items.isEmpty
        needsDisplay = true
    }
    @objc func overView() {
        player?.pause(); player = nil
        for v in transport { v.isHidden = true }
        for v in onScreen { v.isHidden = false }
        cause.isHidden = path.isEmpty
        list.isHidden = items.isEmpty; detail.isHidden = items.isEmpty
        divider.isHidden = items.isEmpty; playOne.isHidden = items.isEmpty
        needsDisplay = true; needsLayout = true
        window?.makeFirstResponder(self)
    }
    @objc private func close() {
        player?.pause()
        NSApp.stopModal()
    }
    func windowShouldClose(_ sender:NSWindow) -> Bool { close(); return false }
    func windowDidResignKey(_ notification:Notification) { player?.pause(); updateControls() }

    @objc func all() {
        touring = true
        sequence = Array(report.versions.indices); chosen = nil
        show(0)
    }
    @objc private func chooseRange() {
        do {
            guard let selected = try library.replayTimeline(report.file).choose(report.notice) else { return }
            replacement = try ReplayReport(file:report.file,notice:selected,library:library)
            close()
        } catch { NSAlert(error:error).runModal() }
    }
    @objc private func fromStart() { show(0) }
    @objc func showCause() {
        touring = false
        let ids = Set(path.compactMap(\.id))
        sequence = report.steps.indices.filter { i in report.steps[i].contains { $0.id.map(ids.contains) == true } }
        chosen = path.last?.id
        if !sequence.isEmpty { show(0) }
    }
    @objc private func showRow() {
        guard let change = current else { return }
        touring = false
        chosen = change.entry.id
        if let step = change.step { sequence = [step] }
        else { sequence = report.steps.indices.filter { i in report.steps[i].contains { $0.id==chosen } } }
        if !sequence.isEmpty { show(0) }
    }
    private var position:(number:Int,count:Int,unit:String) {
        if sequence.count == 1,let scene = player?.scene {
            if scene.pageCount>1 { return (scene.page,scene.pageCount,"屏") }
            let items = scene.transition.items
            let id = scene.subject?.id
            let n = items.firstIndex { $0.id == id } ?? 0
            return (n,max(1,items.count),"项")
        }
        return (index,sequence.count,"步")
    }
    private func jump(_ distance:Int) {
        let spot = position
        let target = spot.number+distance
        guard (0..<spot.count).contains(target) else { return }
        if sequence.count == 1,let scene = player?.scene,scene.pageCount>1 {
            playPage(target)
        } else if sequence.count == 1 {
            chosen = player?.scene.transition.items[target].id
            show(index,target:chosen)
        } else { show(target) }
    }
    @objc private func previousStep() { jump(-1) }
    @objc private func nextStep() { jump(1) }
    @objc private func toggle() {
        guard let player else { return }
        if player.running { player.pause(); updateControls() }
        else if player.progress>=1 && player.scene.page+1==player.scene.pageCount && index==sequence.count-1 { show(0) }
        else { player.start(in:self) }
    }
    @objc private func rateChanged() {
        player?.rate = [0.25,0.5,1,1.5,2][speed.indexOfSelectedItem]
    }
    @objc private func scrub() {
        let position = slider.doubleValue*Double(sequence.count)
        let i = min(sequence.count-1,Int(position))
        if i != index { show(i,autoplay:false) }
        guard let player else { return }
        let local = (position-Double(i))*Double(player.scene.pageCount)
        let page = min(player.scene.pageCount-1,Int(local))
        if page != player.scene.page {
            player.scene.switchPage(to:page)
            updateGroups()
        }
        player.seek(local-Double(page))
    }
    @objc private func region() {
        guard let scene = player?.scene else { return }
        let i = groups.indexOfSelectedItem-2
        let choices = scene.transition.items
        let target = choices.indices.contains(i) ? choices[i].id:nil
        if sequence.count==1 { chosen = target }
        show(index,target:target)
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
            var prior = ReplayMarks()
            if i>0 {
                if let previous = player?.scene,i==index+1 && sequence[i]==sequence[index]+1 {
                    prior = previous.marks
                } else {
                    prior.record(sequence.prefix(i).flatMap { report.steps[$0] },in:transition.before)
                }
            }
            let scene = ReplayScene(transition,viewport:view,size:gridRect.size,selected:pick,touring:touring && pick == nil,previousMarks:prior)
            scene.marksHidden = legend.hidden
            showingCurrentMarks = false
            legend.marks = prior
            let p = ReplayPlayer(scene)
            player = p; index = i
            for v in onScreen { v.isHidden = true }
            for v in transport { v.isHidden = false }
            divider.isHidden = !scene.new.gantt
            rateChanged(); updateGroups()
            p.refresh = { [weak self] in self?.updateControls() }
            p.finished = { [weak self] in
                guard let self,let scene = self.player?.scene else { return }
                if scene.page+1 < scene.pageCount { self.playPage(scene.page+1) }
                else if self.index+1 < self.sequence.count { self.show(self.index+1) }
                else { self.updateControls() }
            }
            if autoplay { p.start(in:self); window?.makeFirstResponder(self) }
            else { updateControls() }
            needsLayout = true
        } catch {
            overView()
            NSAlert(error:error).runModal()
        }
    }

    private func playPage(_ page:Int) {
        guard let player else { return }
        player.scene.switchPage(to:page)
        updateGroups()
        player.seek(0)
        player.start(in:self)
    }

    private func updateGroups() {
        guard let scene = player?.scene else { return }
        let changes = scene.transition.items
        groups.isHidden = changes.count < 2
        groups.removeAllItems()
        groups.addItem(withTitle:"切换任务 (\(changes.count))")
        groups.addItem(withTitle:"自动定位")
        let focus = scene.subject?.id
        for item in changes {
            let row = item.row.map { "第 \($0) 行   " } ?? ""
            groups.menu?.addItem(withTitle:row+item.name,action:nil,keyEquivalent:"")
            groups.lastItem?.toolTip = item.brief
            if item.id == focus { groups.lastItem?.state = .on }
        }
        let unit = position.unit
        prior.setAccessibilityLabel("上一"+unit); next.setAccessibilityLabel("下一"+unit)
        prior.toolTip = "上一\(unit)  ←"; next.toolTip = "下一\(unit)  →"
    }
    private func updateControls() {
        guard let player else { return }
        let scene = player.scene
        let fraction = (Double(scene.page)+player.progress)/Double(scene.pageCount)
        slider.doubleValue = (Double(index)+fraction)/Double(sequence.count)
        let end = fraction>=1 && index==sequence.count-1
        let changed = scene.reduced || scene.page>0 || player.time>=scene.begin+scene.action
        if changed != showingCurrentMarks {
            showingCurrentMarks = changed
            legend.marks = changed ? scene.marks:scene.previousMarks
        }
        if end && sequence.last == report.steps.indices.last { completedMarks = scene.marks }
        let title = player.running ? "暂停" : end ? "重新播放":"继续"
        if play.toolTip != title {
            play.toolTip = title; play.setAccessibilityLabel(title)
            play.image = NSImage(systemSymbolName:player.running ? "pause.fill" : end ? "arrow.counterclockwise":"play.fill",
                                 accessibilityDescription:title)
        }
        let at = position
        if prior.isEnabled != (at.number>0) { prior.isEnabled = at.number>0 }
        if next.isEnabled != (at.number+1<at.count) { next.isEnabled = at.number+1<at.count }
        updateScrollers()
        needsDisplay = true
    }

    private func updateScrollers() {
        guard let scene = player?.scene else { return }
        let board = scene.new
        horizontal.update(board.scrollX,board.fieldWidth,board.maxX)
        chart.update(board.chartScroll,board.chartWidth,scene.maxChart)
        vertical.update(scene.cameraY,board.bodyH,scene.foldY == nil ? scene.maxY:0)
    }
    private func divide(_ x:CGFloat?) {
        if let player {
            player.pause()
            let w = gridRect.width
            viewport.dividerRatio = x.map { min(w-200,max(300,$0))/w }
            player.scene.divide(viewport.dividerRatio)
            updateControls()
        } else {
            listRatio = x.map { $0/bounds.width }
        }
        needsLayout = true; needsDisplay = true
        layoutSubtreeIfNeeded()
    }
    private func pan(table:CGFloat? = nil,chart:CGFloat? = nil,vertical:CGFloat? = nil) {
        guard let player else { return }
        player.pause()
        player.scene.pan(table:table,chart:chart,vertical:vertical)
        viewport.left = player.scene.viewport.left
        updateControls()
    }
    private func zoom(_ factor:CGFloat?,at anchor:CGFloat? = nil) {
        guard let player else { return }
        player.pause()
        let scene = player.scene,board = scene.new
        let fit = min(scene.old.fitUnit,board.fitUnit)
        let unit = factor.map { min(96,max(fit,board.unit*$0)) }
        viewport.zoom = unit
        var x = board.split+board.chartWidth/2
        if let id = scene.subject?.id,let span = board.schedule.dates[id] {
            x = min(board.split+board.chartWidth,max(board.split,(board.x(span.start)+board.x(span.end+1))/2))
        }
        scene.magnify(unit,at:anchor ?? x)
        updateControls()
    }

    override func layout() {
        super.layout()
        let w = bounds.width,h = bounds.height
        done.frame = Rect(x:w-116,y:12,width:98,height:32)
        if let player {
            let scene = player.scene
            if scene.size != gridRect.size {
                let fraction = player.progress,resume = player.running
                scene.resize(gridRect.size)
                updateGroups()
                player.seek(fraction)
                if resume { player.start(in:self) }
            }
            back.frame = Rect(x:13,y:12,width:116,height:32)
            groups.frame = Rect(x:w-283,y:13,width:156,height:31)
            restart.frame = Rect(x:15,y:h-43,width:43,height:32)
            prior.frame = Rect(x:65,y:h-43,width:45,height:32)
            play.frame = Rect(x:117,y:h-43,width:52,height:32)
            next.frame = Rect(x:176,y:h-43,width:45,height:32)
            speed.frame = Rect(x:w-103,y:h-42,width:84,height:30)
            slider.frame = Rect(x:237,y:h-39,width:max(70,w-463),height:24)
            let board = scene.new
            divider.frame = Rect(x:board.split-7,y:gridRect.minY,width:14,height:gridRect.height)
            horizontal.frame = Rect(x:board.frozen,y:gridRect.maxY,width:board.fieldWidth,height:12)
            chart.frame = Rect(x:board.split,y:gridRect.maxY,width:board.chartWidth,height:12)
            vertical.frame = Rect(x:w-12,y:gridRect.minY+board.body-board.top,width:12,height:board.bodyH)
            updateScrollers()
        } else {
            playAll.frame = Rect(x:w-238,y:12,width:112,height:32)
            range.frame = Rect(x:w-348,y:12,width:100,height:32)
            cause.frame = Rect(x:w-131,y:77,width:113,height:32)
            pages.frame = Rect(x:16,y:141,width:min(416,w-244),height:30)
            search.frame = Rect(x:w-216,y:143,width:198,height:26)
            let left = listWidth
            divider.frame = Rect(x:left-7,y:reportTop,width:14,height:h-reportTop)
            list.frame = Rect(x:0,y:reportTop,width:left,height:h-reportTop)
            table.sizeLastColumnToFit()
            playOne.frame = Rect(x:w-132,y:reportTop+7,width:113,height:32)
            detail.frame = Rect(x:left+1,y:reportTop+45,width:w-left-1,height:h-reportTop-45)
            comparison.arrange(detail.contentSize.width)
        }
        window?.invalidateCursorRects(for:divider)
    }

    override func draw(_ dirtyRect:Rect) {
        let w = bounds.width,h = bounds.height
        box(bounds,Ink.paper)
        if let player {
            let scene = player.scene,step = report.versions[sequence[index]].revision
            let width = w-(groups.isHidden ? 263:432)
            label(scene.title,Rect(x:141,y:4,width:width,height:26),15,Ink.text,.semibold)
            let context = scene.framing.featured.count>1 ? "同批修改，点击分区查看":scene.subject?.context ?? scene.transition.summary
            let page = scene.pageCount>1 ? "  ·  第 \(scene.page+1) / \(scene.pageCount) 屏":""
            label("\(step.author)   ·   V\(step.number-1) → V\(step.number)"+page+"   ·   "+context,
                  Rect(x:141,y:28,width:width,height:20),11.5,Ink.sub)
            box(Rect(x:0,y:55,width:w,height:40),Ink.head)
            drawTiming(scene,width:w)
            box(Rect(x:0,y:95,width:w,height:1),Ink.rule)
            player.draw(in:gridRect)
            let key = Rect(x:0,y:h-86,width:w,height:32)
            box(key,Ink.head)
            if legend.marks.isEmpty {
                label("播放后会保留变化标记",key.insetBy(dx:18,dy:0),11.5,Ink.sub)
            } else { legend.draw(in:key.insetBy(dx:18,dy:0)) }
            box(Rect(x:0,y:h-54,width:w,height:1),Ink.rule)
            let at = position
            label("第 \(at.number+1) / \(at.count) \(at.unit)",Rect(x:w-222,y:h-41,width:108,height:28),12,Ink.sub,.medium,.center,digits:true)
            return
        }
        let net = report.net
        let title = report.actor+" 回放"
        let metaX:CGFloat = report.actor == "AI" ? 135:155
        box(Rect(x:20,y:13,width:30,height:30),Ink.focus,8)
        icon("waveform",35,28,15,Ink.blue)
        label(title,Rect(x:60,y:11,width:metaX-61,height:33),16,Ink.text,.semibold)
        let period = report.notice.rangeName
        let info = [period,"V\(report.notice.first-1) → V\(report.notice.last)",w>940 || period.isEmpty ? stamp:"","只读"]
        label(info.filter { !$0.isEmpty }.joined(separator:"   ·   "),Rect(x:metaX,y:12,width:w-metaX-356,height:32),12,Ink.sub)
        box(Rect(x:16,y:56,width:w-32,height:75),Ink.head,9)
        let one = min(337,round(w*0.305)),two = one+min(297,round(w*0.277))
        for x in [one,two] { box(Rect(x:x,y:73,width:1,height:41),Ink.rule) }
        let tone:NSColor = net.impact.beforeEnd == nil || net.impact.awaitingDates || net.new.tasks.isEmpty ? Ink.blue :
            net.impact.days>0 ? Ink.risk:net.impact.days<0 ? Ink.done:Ink.blue
        if report.interleaved {
            let omitted = report.notice.last-report.notice.first+1-report.versions.count
            icon("square.stack",39,81,14,Ink.blue)
            label("\(report.versions.count) 次独立修改",Rect(x:55,y:67,width:one-61,height:26),14.5,Ink.blue,.semibold)
            label("已排除其他 \(omitted) 个版本",Rect(x:30,y:93,width:one-34,height:24),12.5,Ink.sub,.medium)
        } else {
            icon("calendar",39,81,14,tone)
            label(net.deliveryTitle,Rect(x:55,y:67,width:one-61,height:26),14.5,tone,.semibold)
            label(net.deliveryDates,Rect(x:30,y:93,width:one-34,height:24),12.5,Ink.sub,.medium,.left,digits:true)
        }
        icon("clock.arrow.circlepath",one+23,81,14,Ink.sub)
        label(shiftCount>0 ? "\(shiftCount) 项排期变化":"排期未变",
              Rect(x:one+39,y:67,width:two-one-42,height:26),14,Ink.text,.semibold)
        label(scheduleSummary,Rect(x:one+15,y:93,width:two-one-24,height:24),12,Ink.sub)
        if let stone = path.last {
            let end = w-139
            diamond(two+22,80,5,Ink.amber)
            label(stone.name,Rect(x:two+35,y:67,width:end-two-35,height:26),13.5,Ink.text,.semibold)
            let detail = stone.rescheduled ? stone.shift:stone.action.rawValue+"里程碑  ·  "+stone.brief
            label(detail,Rect(x:two+15,y:93,width:end-two-15,height:24),12,stone.rescheduled ? stone.accent:Ink.sub,.medium)
        } else {
            icon("flag",two+23,81,13,Ink.sub)
            label("里程碑未变",Rect(x:two+40,y:67,width:w-two-65,height:26),14,Ink.text,.semibold)
            label("本次没有调整里程碑",Rect(x:two+15,y:93,width:w-two-39,height:24),12,Ink.sub)
        }
        if w>895 && !report.interleaved {
            label(net.summary,Rect(x:pages.frame.maxX+16,y:141,width:search.frame.minX-pages.frame.maxX-27,height:30),12,Ink.sub)
        }
        box(Rect(x:0,y:reportTop-1,width:w,height:1),Ink.rule)
        if let selected = current {
            let entry = selected.entry
            let left = listWidth+(w-listWidth<505 ? 12:20)
            let short = w-listWidth<550
            var context = entry.context
            if short && entry.rescheduled { context = entry.row.map { "第 \($0) 行" } ?? context }
            let title = context+"   ·   "+(entry.rescheduled ? entry.shift:entry.action.rawValue)
            label(title,Rect(x:left,y:reportTop+7,width:playOne.frame.minX-left-5,height:32),12,
                  entry.rescheduled ? entry.accent:Ink.sub,.medium)
        } else {
            let message = !search.stringValue.clean.isEmpty ? "没有匹配的变化，试试任务名、日期或字段名":
                "两个版本内容相同，切到「按步骤」查看中间的变化"
            label(message,Rect(x:22,y:reportTop+40,width:w-44,height:42),14,Ink.sub,.medium,.center)
        }
    }

    private func drawTiming(_ scene:ReplayScene,width:CGFloat) {
        let net = scene.transition
        if scene.framing.featured.count>1 || scene.subject == nil {
            label(net.delivery,Rect(x:20,y:55,width:width/2-28,height:40),13,Ink.blue,.medium)
            label(net.summary,Rect(x:width/2,y:55,width:width/2-20,height:40),12,Ink.sub,.medium,.right)
            return
        }
        let item = scene.subject!
        var parts = [(String,String)]()
        var emphasis = item.shift
        if item.rescheduled {
            for field in item.dates { parts.append((field.name,field.comparison)) }
        } else {
            if !item.dates.isEmpty {
                let prefix = item.action == .remove ? "原排期":item.action == .add ? "排期":"排期不变"
                let dates = item.dates.map { item.action == .remove ? $0.before:$0.after }
                parts.append((prefix,dates.first == dates.last ? dates[0]:dates.joined(separator:" 至 ")))
            }
            if let field = item.fields.first,["目标日","工期","最早开始","实际完工","进度","行序"].contains(field.name) {
                parts.append((field.name,field.comparison))
            } else if item.action != .add && item.action != .remove {
                emphasis = item.brief
            }
        }
        let reserve:CGFloat = emphasis.isEmpty ? 0:min(244,width*0.219)
        let col = min(370,(width-26-reserve)/CGFloat(max(1,parts.count)))
        for (i,part) in parts.prefix(2).enumerated() {
            let x = 20+CGFloat(i)*col
            let space:CGFloat = part.0.count>2 ? 62:36
            label(part.0,Rect(x:x,y:55,width:space,height:40),12,Ink.sub,.medium)
            label(part.1,Rect(x:x+space,y:55,width:col-space-4,height:40),12.5,Ink.text,.medium,.left,digits:true)
        }
        label(emphasis,Rect(x:width-reserve-15,y:55,width:reserve,height:40),12.5,item.accent,.semibold,.right)
    }
    override func mouseDown(with event:NSEvent) {
        let point = convert(event.locationInWindow,from:nil)
        if let player,!legend.marks.isEmpty {
            if legend.toggle.contains(point) {
                legend.hidden.toggle()
                player.scene.marksHidden = legend.hidden
                needsDisplay = true
                return
            }
            if legend.deletions.contains(point) {
                player.pause(); updateControls()
                legend.showRemoved(in:self)
                return
            }
        }
        if gridRect.contains(point),let p = player {
            p.pause(); updateControls()
            let scene = p.scene,board = scene.new
            let y = point.y-gridRect.minY
            let right = board.split+board.chartWidth
            let left = right-(board.chartWidth<270 ? 74:90)
            if y<20,point.x>=left,point.x<right {
                zoom(point.x<left+24 ? 1/1.4:point.x>right-24 ? 1.4:nil)
            } else if let cut = scene.foldY,scene.framing.featured.count==2,p.time>=scene.begin {
                let local = y-(board.body-board.top)
                if local>=0 && (local<cut || local>cut+26) {
                    let slot = scene.framing.featured[local<cut ? 0:1]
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
    override func scrollWheel(with event:NSEvent) {
        let point = convert(event.locationInWindow,from:nil)
        guard gridRect.contains(point),let scene = player?.scene else { super.scrollWheel(with:event); return }
        let board = scene.new
        let multiplier = event.hasPreciseScrollingDeltas ? 1:board.rowH
        let dx = event.scrollingDeltaX*multiplier,dy = event.scrollingDeltaY*multiplier
        if dx == 0 && dy == 0 { return }
        if event.modifierFlags.contains(.option),point.x>board.split {
            zoom(pow(1.012,max(-40,min(40,dy))),at:point.x)
        } else if event.modifierFlags.contains(.shift) || abs(dx)>abs(dy) {
            let delta = abs(dx)>abs(dy) ? dx:dy
            if point.x<board.split { pan(table:board.scrollX-delta) }
            else { pan(chart:board.chartScroll-delta) }
        } else { pan(vertical:scene.cameraY-dy) }
    }
    override func keyDown(with event:NSEvent) {
        let flags = event.modifierFlags
        if flags.contains(.command) && event.keyCode == 3 && player==nil {
            window?.makeFirstResponder(search); return
        }
        if flags.contains([.option,.command]),player != nil {
            switch event.keyCode {
            case 24,69: zoom(1.4); return
            case 27,78: zoom(1/1.4); return
            case 29,82: zoom(nil); return
            default: break
            }
        }
        switch event.keyCode {
        case 53: if player == nil { close() } else { overView() }
        case 49: if player == nil { all() } else { toggle() }
        case 123 where player != nil: previousStep()
        case 124 where player != nil: nextStep()
        case 125,126:
            let delta = event.keyCode==125 ? 1 : -1
            if let scene = player?.scene { pan(vertical:scene.cameraY+CGFloat(delta)*scene.new.rowH) }
            else if !items.isEmpty {
                let row = min(items.count-1,max(0,table.selectedRow+delta))
                table.selectRowIndexes(IndexSet(integer:row),byExtendingSelection:false)
                table.scrollRowToVisible(row)
            }
        case 36,76: if player == nil { showRow() } else { toggle() }
        default: super.keyDown(with:event)
        }
    }
}

extension Planner {
    func replayReport(_ file:URL,_ requested:ReplayNotice? = nil) {
        do {
            let library = try Library()
            var notice:ReplayNotice
            if let requested,requested.actor != "AI" || requested.seen == 2 {
                // History explicitly asks for a single version, even for AI saves.
                notice = requested
            } else {
                let timeline = try library.replayTimeline(file)
                if let defined = timeline.automatic(requested) { notice = defined }
                else {
                    guard let picked = try timeline.choose(nil) else { return }
                    notice = picked
                }
                if let latest = try library.replayNotice(file),latest.unread,
                   latest.last >= notice.first,latest.last <= notice.last,
                   notice.scope != .ai || latest.actor == "AI" {
                    notice.seen = 0
                }
            }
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
        let panel = NSPanel(contentRect:rect,styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        #if APLUS_BACKGROUND_TESTS
        panel.prepareForBackgroundTest()
        #endif
        panel.isReleasedWhenClosed = false; panel.worksWhenModal = true
        panel.title = "回放报告 · "+report.net.new.name
        panel.minSize = NSSize(width:min(rect.width,760),height:min(rect.height,495))
        panel.setFrameOrigin(Point(x:visible.midX-panel.frame.width/2,y:visible.midY-panel.frame.height/2))
        if !demo && notice.unread {
            try library.readReplay(file,through:report.versions.last!.revision.number)
            if current { board.setNotice(try library.replayNotice(file)) }
        }
        var next:ReplayReport? = report
        while let selected = next {
            let view = ReplayReportView(selected,library:library,viewport:viewport,
                                        frame:Rect(origin:.zero,size:panel.contentRect(forFrameRect:panel.frame).size),demo:demo)
            panel.contentView = view; panel.delegate = view
            panel.makeFirstResponder(view)
            if demo && selected.notice == report.notice { view.all() }
            NSApp.runModal(for:panel)
            view.player?.pause()
            if current && !demo,let played = view.completedMarks,selected.net.new == plan {
                board.setReplayMarks(played,hidden:view.legend.hidden)
            }
            next = view.replacement
        }
        panel.orderOut(nil); panel.delegate = nil; panel.contentView = nil
        if !demo && showingHome { home?.reload() }
    }
}
