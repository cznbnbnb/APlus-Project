import Cocoa

struct CellDelta {
    var original:String
    var latest:String
    var direct:Bool
}

final class ProposalReview {
    let proposal:Proposal
    let previous:Schedule
    let workspace:Workspace
    let originalLens:PlanLens?
    let originalAnchor:Int?
    let layout:PlanLayout
    let pair:ViewPair?
    let timelineOnly:Bool
    let cardFrames:[Int:Rect]
    var selected = Set<Int>()
    var plan:Plan
    var schedule:Schedule
    var cells = [CellKey:CellDelta]()
    // These three columns exist only for the duration of a preview. Real
    // project fields always use the field- prefix. Never store a preview layout.
    static let cardColumns:[Column] = [.custom("priority"),.custom("due"),.custom("blocked")]
    static let cardNames = ["priority":"优先级","due":"目标交期","blocked":"受阻原因"]
    var changesOnly = false
    var summary = ""

    init(_ proposal:Proposal,board:Board) throws {
        self.proposal = proposal; previous = board.schedule; workspace = board.workspace; layout = board.prefs
        pair = board.kanban?.pair?.choice
        timelineOnly = board.timelineOnly
        originalLens = board.lens
        originalAnchor = board.anchor
        cardFrames = board.kanban?.visibleCardFrames() ?? [:]
        plan = proposal.base; schedule = board.schedule
        try setGroups(Set(proposal.groups.indices))
    }
    func setGroups(_ groups:Set<Int>) throws {
        let copy = try proposal.evaluate(groups)
        let revised = try Schedule(copy)
        var diffs = [CellKey:CellDelta]()
        let columns = Column.allCases+Self.cardColumns
        for t in copy.tasks {
            let old = previous.outline.index[t.id].map { previous.outline.tasks[$0] }
            let original = old?.inputs ?? [:], current = t.inputs
            let span = revised.dates[t.id]!
            for col in columns where col != .id {
                var a = original[col.key] ?? "", b = current[col.key] ?? ""
                var direct = true
                switch col {
                case .status:
                    a = old.map(proposal.base.statusText) ?? ""; b = copy.statusText(t); direct = false
                case .start,.end:
                    direct = col == .start && (a != b || old?.fixed != t.fixed)
                    let oldSpan = previous.dates[t.id]
                    let before = col == .start ? oldSpan?.start:oldSpan?.end
                    let after = col == .start ? span.start:span.end
                    if direct {
                        let labels = ["pending":"待排","auto":"自动"]
                        a = old?.fixed.map { "原表 \($0.start)" } ?? labels[a] ?? a
                        b = t.fixed.map { "原表 \($0.start)" } ?? labels[b] ?? b
                    } else {
                        a = previous.pendingLabel(t.id) ?? before?.description ?? ""
                        b = revised.pendingLabel(t.id) ?? after.description
                    }
                case .remaining:
                    if let date = old?.asOf { a += " · "+date.description }
                    if let date = t.asOf { b += " · "+date.description }
                case .pred:
                    if a != b {
                        a = old.map { previous.outline.predecessors($0) } ?? ""
                        b = revised.outline.predecessors(t)
                        if a == b { a = original["pred"] ?? ""; b = t.pred }
                    }
                default: break
                }
                if a != b { diffs[CellKey(id:t.id,column:col)] = CellDelta(original:a,latest:b,direct:direct) }
            }
        }
        selected = groups; plan = copy; schedule = revised; cells = diffs
        let direct = diffs.values.filter(\.direct).count
        let start = previous.allPending ? "待排":previous.end.description
        let end = revised.allPending ? "待排":revised.end.description
        let delivery = start == end ? (revised.allPending ? "交付待排":"交付日不变"):"交付 \(start) → \(end)"
        summary = "直接 \(direct) 格   ·   联动 \(diffs.count-direct) 格   ·   "+delivery
    }
}

extension Board {
    func refreshReview() {
        guard let review else { return }
        let changed = Set(review.cells.keys.map(\.column))
        let ids = Set(review.cells.keys.map(\.id))
        prefs = review.layout
        let extra = ProposalReview.cardColumns.filter(changed.contains)
        if !extra.isEmpty,let i = prefs.columns.firstIndex(of:.title) {
            prefs.columns.insert(contentsOf:extra,at:i+1)
        }
        prefs.columns += Column.allCases.filter { changed.contains($0) && !review.layout.columns.contains($0) }
        for c in changed where c != .title { prefs.widths[c.key] = max(c.width,104) }
        collapsed = []; folded = []; filter = ""; query = ""; search?.removeFromSuperview(); search = nil
        lens = review.changesOnly ? .tasks("建议变化",ids):nil
        needsLayout = true; refresh()
        if let task = plan.tasks.first(where:{ ids.contains($0.id) }) {
            let changed = columns.first(where:{ review.cells[CellKey(id:task.id,column:$0)]?.direct == true }) ?? .title
            select(task.id,changed)
        }
    }
    func showReview(_ proposal:Proposal) throws {
        guard finishEdit(),review == nil else { return }
        let preview = try ProposalReview(proposal,board:self)
        returnToCards = kanban != nil
        review = preview
        timelineOnly = false
        if returnToCards { showKanban(false) }
        notification = ""
        refreshReview()
    }
    func reviewGroups() {
        guard let review else { return }
        let menu = NSMenu()
        for (i,group) in review.proposal.groups.enumerated() {
            let title = "\(i+1)    "+group.name+"   ·   \(group.operations.count) 项"
            menu.addItem(Choice(title,check:review.selected.contains(i)) { [weak self] in
                guard let self else { return }
                var groups = review.selected
                if !groups.insert(i).inserted { groups.remove(i) }
                do { try review.setGroups(groups); self.refreshReview() }
                catch { self.app.problem(error) }
            })
        }
        let r = controls.first(where:{ $0.0 == "reviewGroups" })?.1 ?? .zero
        menu.popUp(positioning:nil,at:Point(x:r.minX,y:r.minY),in:self)
    }
    func finishReview(adopt:Bool) {
        guard let review else { return }
        self.review = nil; lens = review.originalLens; prefs = review.layout; timelineOnly = review.timelineOnly
        needsLayout = true; restore(review.workspace)
        if let id = review.originalAnchor,selection.contains(id) { anchor = id }
        var changes = [ReplayItem]()
        if adopt && !review.cells.isEmpty {
            do {
                changes = try ReplayTransition(app.plan,review.plan,before:app.schedule,after:review.schedule).items
                try app.apply(review.plan,source:"建议采纳",summary:"采纳 \(review.selected.count) 组建议 · "+review.summary,force:true)
                if !app.dirty,app.trial == nil,app.plan == review.plan {
                    var marks = ReplayMarks()
                    marks.record(changes,in:app.schedule)
                    setReplayMarks(marks)
                    flash("已采用所选建议，⌘Z 可整组撤销")
                }
            } catch { changes = []; app.problem(error) }
        } else { flash("已退出预览，计划未改动") }
        if returnToCards {
            returnToCards = false
            // A row can be folded in the schedule and still be visible on a card.
            // Restore the card selection before its own layout narrows it to visible faces.
            selection = review.workspace.selection; selected = review.workspace.selected
            anchor = review.originalAnchor
            showKanban(true)
            if let pair = review.pair { openPair(pair,restoring:true) }
            if !changes.isEmpty && !app.dirty { kanban?.showChanges(changes,from:review.cardFrames,source:"已采用 · ⌘Z 撤销") }
        }
    }
    func drawReview(_ review:ProposalReview) {
        let w = bounds.width, y = body+bodyH+12
        box(Rect(x:0,y:y,width:w,height:38),Ink.focus)
        let narrow = w < 516
        button("reviewGroups",Rect(x:12,y:y+4,width:narrow ? 122:156,height:30),"square.stack.3d.up","建议组 \(review.selected.count)/\(review.proposal.groups.count)","单击选择要应用的组",active:true,caret:true)
        button("reviewOnly",Rect(x:narrow ? 135:170,y:y+4,width:narrow ? 36:115,height:30),review.changesOnly ? "checkmark.square":"square",narrow ? "":"只看变化","只看变化，保持原顺序",active:review.changesOnly)
        if w >= 724 {
            label("蓝色为直接建议，橙色为排期联动",Rect(x:295,y:y,width:w-535,height:38),12,Ink.sub)
        }
        button("reviewCancel",Rect(x:w-220,y:y+5,width:93,height:28),"","取消预览","Esc")
        button("reviewAdopt",Rect(x:w-126,y:y+5,width:112,height:28),"checkmark","采用所选","确认后才写入计划",primary:true,disabled:review.cells.isEmpty)
    }
    func drawDelta(_ delta:CellDelta,in rect:Rect) {
        let color = delta.direct ? Ink.blue:Ink.warn
        box(rect.insetBy(dx:1,dy:1),delta.direct ? Ink.focus:Ink.sand)
        box(Rect(x:rect.minX+1,y:rect.minY+1,width:2,height:rect.height-2),color)
        let top = Rect(x:rect.minX+7,y:rect.minY+1,width:rect.width-12,height:rect.height/2-1)
        label(delta.original.isEmpty ? "空白":delta.original,top,10.5,Ink.faint)
        label("→ "+(delta.latest.isEmpty ? "清空":delta.latest),top.offsetBy(dx:0,dy:rect.height/2-1),11.5,color,.semibold)
    }
}

extension Planner {
    func proposalDialog(_ action:String,cardIDs:[Int]? = nil) {
        let ids = cardIDs.map { Set($0) } ?? board.selection
        guard !ids.isEmpty else { board.flash("先选中授权 AI 修改的任务"); return }
        guard !ids.contains(where:schedule.isPhase) else { board.flash("阶段由子任务汇总，请选中要交给 AI 修改的子任务。"); return }
        let copying = action == "aiContext"
        let f = Form(copying ? "复制选区给 AI":"核对 AI 建议的范围",399,width:615,accept:copying ? "复制上下文":"在原表预览")
        defer { f.dispose() }
        let fields = ProposalScope.fields
        let previous = board.scope.flatMap { $0.ids == ids ? $0:nil }
        let columns = previous?.columns ?? (board.kanban == nil ? ["duration"]:["priority"])
        let targets = cardIDs?.compactMap { board.kanban?.task($0) } ?? board.selectedTasks
        let list = targets.map { "#\($0.id) \($0.title)" }.joined(separator:"、")
        let tasks = f.caption("允许修改 \(ids.count) 项    ·    "+list,22,20,571)
        tasks.toolTip = list
        f.caption("允许直接改写的字段",23,57,525)
        let controls = fields.enumerated().map { i,key in
            let label = key=="start" ? "最早开始日":(ProposalReview.cardNames[key] ?? Column(rawValue:key)?.label ?? "统计日")
            return f.check(label,22+CGFloat(i%3)*186,87+CGFloat(i/3)*32,173,columns.contains(key))
        }
        let insert = f.check("允许在授权行旁或下方插入任务（需要任务名称）",22,250,568,previous?.allowInsert ?? false)
        f.caption(copying ? "仅复制选区、父级、必要的前置和日历。默认排除备注，不联网。":"联动排期会单独标明。越界的直接改动会被拒绝。",22,291,565,hint:true)
        f.caption("固定 ID 引用    ·    JSON groups / operations 或批量操作数组",22,313,557,hint:true)
        if f.run() {
            do {
                let allowed = Set(fields.indices.filter { controls[$0].state == .on }.map { fields[$0] })
                let scope = try ProposalScope(ids:ids,columns:allowed,allowInsert:insert.state == .on,outline:schedule.outline)
                board.scope = scope
                if copying {
                    let data = try JSONSerialization.data(withJSONObject:scope.context(plan,schedule),options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])
                    let pb = NSPasteboard.general
                    pb.clearContents(); pb.setString(String(decoding:data,as:UTF8.self),forType:.string)
                    board.flash("已复制授权范围和必要依赖，未包含任务备注")
                } else {
                    let data:Data
                    if action == "aiFile" {
                        let chooser = NSOpenPanel()
                        chooser.allowedContentTypes = [.json,.plainText]
                        guard chooser.runModal() == .OK,let url = chooser.url else { return }
                        data = try Data(contentsOf:url)
                    } else {
                        guard let raw = NSPasteboard.general.string(forType:.string) else { throw Issue("请先复制 JSON 建议。") }
                        let text = raw.clean
                        if text.hasPrefix("“") { throw Issue("请直接复制 JSON 数组或对象。") }
                        let body = text.hasPrefix("```") ? text.components(separatedBy:.newlines).dropFirst().dropLast().joined(separator:"\n"):text
                        data = Data(body.utf8)
                    }
                    try board.showReview(Proposal(data:data,plan:plan,scope:scope))
                }
            } catch { problem(error) }
        }
    }
}
