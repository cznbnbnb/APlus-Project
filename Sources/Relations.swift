import Cocoa

extension Board {
    func indexLinks(_ source:Plan) {
        crossLinks.removeAll(keepingCapacity:true)
        for (i,row) in rows.enumerated() {
            guard case let .task(k) = row else { continue }
            for dep in source.tasks[k].links {
                if let from = indices[dep.id],from != i { crossLinks.append((from,i)) }
            }
        }
    }
    func stageRelations(_ next:Plan) throws {
        if next == plan { discardRelations(); return }
        let revised = try Schedule(next)
        try revised.validatePhaseEdit(from:schedule)
        let delta = try Impact(plan,next,after:revised,before:schedule)
        relationPlan = next; indexLinks(next)
        projectedSchedule = revised
        projected = Dictionary(uniqueKeysWithValues:delta.shifted.map { ($0.id,$0.after) })
        projectedGroups = [:]
        for case .group(let group) in grouped(next,revised,collapsed:collapsed,folded:folded,query:query,status:filter) {
            projectedGroups[group.key] = group
        }
        previewText = "依赖预演 · 直接修改 \(delta.updated.count) 项 · 连带 \(delta.followers) 项 · \(delta.delivery)    Esc 放弃"
        needsDisplay = true
    }
    func discardRelations() {
        relationPlan = nil; indexLinks(plan); clearPreview(); app.scheduleRefresh()
    }
    func resolveRelations(apply:Bool = false) -> Bool {
        guard let next = relationPlan else { return true }
        if !apply {
            let result = app.alert("应用依赖预演？",previewText,buttons:["应用","放弃预演","继续编辑"])
            if result == 1 { discardRelations(); return true }
            if result != 0 { return false }
        }
        do {
            let anchor = selected
            relationPlan = nil
            try app.apply(next,summary:"批量编辑依赖")
            discardRelations()
            showPredecessors = anchor != nil && selected == anchor
            return true
        } catch { relationPlan = next; app.problem(error); return false }
    }
    func addRelation(_ outgoing:Bool,anchor:Int) {
        let form = Form(outgoing ? "添加后置任务":"添加前置任务",377,width:585,accept:"设置关系")
        defer { form.dispose() }
        let text = form.input("按名称、阶段、行号或 #ID 选任务","",22,14,540)
        let grid = DataGrid(form,Rect(x:22,y:78,width:540,height:233),label:"候选任务")
        var ids = [Int]()
        func update() {
            let q = text.stringValue.clean
            if q.isEmpty { ids = plan.tasks.map(\.id).filter { $0 != anchor } }
            else if let id = try? numbers.resolve(q).first?.id,id != anchor { ids = [id] }
            else { ids = numbers.predecessorSuggestions(q,excluding:[anchor]) }
            ids.removeAll { id in
                let source = numbers.index[outgoing ? anchor:id]!, target = numbers.index[outgoing ? id:anchor]!
                return numbers.hasChildren(target) || (source < target && target < numbers.end[source])
            }
            grid.display([("行号",48),("任务名称",255),("阶段",150),("固定 ID",80)],ids.map {
                let i = numbers.row($0)-1,t = plan.tasks[i]
                return ["\(i+1)",t.title,t.phase,"#\($0)"]
            })
            if !ids.isEmpty { grid.table.selectRowIndexes([0],byExtendingSelection:false) }
            form.ok.isEnabled = !ids.isEmpty
        }
        form.textChanged = update; update()
        grid.onOpen = { _ in NSApp.stopModal(withCode:.OK) }
        if form.run(),ids.indices.contains(grid.table.selectedRow) {
            let id = ids[grid.table.selectedRow]
            editLink(Link(id:outgoing ? anchor:id,type:.FS,lag:0),target:outgoing ? id:anchor,adding:true)
        }
    }
    func drawPredecessors(_ task:Task,row:Int,area:Rect) {
        relationActions.removeAll()
        func action(_ r:Rect,_ title:String,_ block:@escaping ()->Void) {
            let key = "relation/\(relationActions.count)"
            relationActions[key] = block; hit(key,r,title)
        }
        let anchor = task.id, top = y(row)
        if top < body || top+rowH > area.maxY {
            let r = Rect(x:12,y:top<body ? body+4:area.maxY-rowH-4,width:min(450,area.width-24),height:rowH)
            box(r,Ink.sand,6); label("  \(top<body ? "↑":"↓")  回到依赖 · \(task.title)",r,12,Ink.warn,.medium)
            action(r,task.title) { [weak self] in
                guard let b = self,let i = b.indices[anchor] else { return }
                b.scrollY += b.y(i) - b.body - b.bodyH/2; b.clamp()
            }
            return
        }
        let source = relationPlan ?? plan, graph = displayedSchedule
        let inputs = graph.timingTask(source.tasks[numbers.index[anchor]!]).links.sorted { numbers.row($0.id)<numbers.row($1.id) }.map { ($0,anchor) }
        var outputs = [(Link,Int)]()
        for id in Set(graph.successors[anchor] ?? []).sorted(by:{ numbers.row($0)<numbers.row($1) }) {
            for edge in graph.timingTask(source.tasks[numbers.index[id]!]).links where edge.id == anchor { outputs.append((edge,id)) }
        }
        let above = max(0,Int((top-body)/rowH)),below = max(0,Int((area.maxY-top-rowH)/rowH))
        var upper = top,lower = top+rowH
        let order = above == 0 ? [1,0] : [0,1]
        for side in order {
            let out = side==1, edges = out ? outputs:inputs
            let up = out ? below == 0:above > 0
            let room = up ? Int((upper-body)/rowH):Int((area.maxY-lower)/rowH)
            let reserve = (above == 0 || below == 0) && side == order.first ? 1:0
            let count = min(4,max(edges.count,1),room-reserve)
            if count <= 0 { continue }
            let start = up ? upper-CGFloat(count)*rowH:lower
            if up { upper = start } else { lower += CGFloat(count)*rowH }
            let pages = max(1,(edges.count+count-1)/count)
            let page = min(relationPage[side],pages-1)
            let ink = out ? Ink.blue:Ink.warn
            let tag = out ? "后置":"前置"
            for i in 0..<count {
                let n = page*count+i
                let r = Rect(x:0,y:start+CGFloat(i)*rowH,width:area.width,height:rowH)
                box(r,out ? Ink.focus:Ink.sand)
                box(Rect(x:0,y:r.minY,width:3,height:rowH),ink)
                box(Rect(x:3,y:r.maxY-1,width:r.width-3,height:1),ink.withAlphaComponent(0.19))
                func rect(_ x:CGFloat,_ width:CGFloat)->Rect { Rect(x:x,y:r.minY,width:width,height:r.height) }
                label(tag,rect(10,34),11,ink,.semibold)
                let right = r.width-13
                var end = right
                func button(_ title:String,_ width:CGFloat,_ block:@escaping ()->Void) {
                    end -= width
                    let frame = rect(end,width).insetBy(dx:2,dy:2)
                    box(frame,Ink.paper.withAlphaComponent(0.82),4)
                    label(title,frame,11,ink,.medium,.center)
                    action(frame,title,block)
                }
                if n < edges.count {
                    let (edge,target) = edges[n], id = out ? target:edge.id
                    let t = source.tasks[numbers.index[id]!],span = graph.dates[id]!
                    let relation = Link(id:numbers.row(id),type:edge.type,lag:edge.lag,sameTime:edge.sameTime).description
                    let date = graph.pendingLabel(id) ?? "\(span.start.short) – \(span.end.short)"
                    let role = graph.driving[target]?.contains(edge.id) == true ? "决定开始":""
                    let info = "\(tag) \(relation) · \(t.title) · \(date) · ID #\(id) · \(role)"
                    action(r,info+" · 编辑关系") { [weak self] in self?.editLink(edge,target:target) }
                    button("↗",32) { [weak self] in
                        guard let self, self.resolveRelations() else { return }
                        self.hidePredecessors(); self.jumpToTask(id)
                    }
                }
                if i == 0 {
                    if out || !graph.isPhase(anchor) {
                        button("＋"+tag,57) { [weak self] in self?.addRelation(out,anchor:anchor) }
                    }
                    if pages>1 {
                        button("\(page+1)/\(pages) ›",60) { [weak self] in self?.relationPage[side] = (page+1)%pages; self?.needsDisplay = true }
                    }
                    if relationPlan != nil && !out {
                        button("应用",48) { [weak self] in _ = self?.resolveRelations(apply:true) }
                        button("放弃",48) { [weak self] in self?.discardRelations() }
                    }
                }
                guard n < edges.count else {
                    label(edges.isEmpty ? "还没有"+tag+"任务":"",rect(56,end-62),11,Ink.sub); continue
                }
                let (edge,target) = edges[n],id = out ? target:edge.id
                let t = source.tasks[numbers.index[id]!],span = graph.dates[id]!
                let value = edge.description.dropFirst(String(edge.id).count)
                label("\(numbers.row(id))",rect(45,42),11.5,ink,.medium,.center)
                label(String(value)+(edge.bufferUntil == nil ? "":" 缓冲"),rect(94,95),11.5,ink,.semibold)
                if end>510 {
                    end -= 190
                    label(graph.pendingLabel(id) ?? "\(span.start.short) – \(span.end.short)",rect(end,106),11,Ink.sub,.regular,.center)
                    if graph.driving[target]?.contains(edge.id) == true { label("决定开始",rect(end+110,76),11,ink) }
                }
                label(t.title,rect(192,max(1,end-198)),12,Ink.text,.medium)
            }
        }
    }
}
