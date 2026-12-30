import Foundation
#if os(macOS)
import Cocoa
import PDFKit
#endif

extension Plan {
    var externalCopy:Plan {
        var copy = self
        copy.baseline = nil
        copy.cardWorkspace = nil
        for i in copy.tasks.indices {
            copy.tasks[i].owner = ""
            copy.tasks[i].note = ""
            copy.tasks[i].source = nil; copy.tasks[i].blocked = nil; copy.tasks[i].priority = nil
        }
        return copy
    }
    static let briefCapacity = 17
    func briefPDF(_ ids:Set<Int>? = nil) throws -> Data {
        let s = try Schedule(self)
        let chosen = tasks.filter { t in !s.isPhase(t.id) && !s.pending.contains(t.id) && (ids?.contains(t.id) ?? (t.duration == 0)) }
            .sorted { s.dates[$0.id]!.end < s.dates[$1.id]!.end }
        try require(!chosen.isEmpty && chosen.count<=Self.briefCapacity,"单页简报请选择 1 至 \(Self.briefCapacity) 个重要节点。")
        if let ids { try require(chosen.count==ids.count,"选择中含无效的固定 ID。") }
#if os(Windows)
        return try windowsPDF(self,s,brief:chosen.map(\.id))
#else
        var page = Rect(x:0,y:0,width:842,height:595)
        let bytes = NSMutableData()
        guard let sink = CGDataConsumer(data:bytes),
              let ctx = CGContext(consumer:sink,mediaBox:&page,[kCGPDFContextTitle:name+" · 里程碑",kCGPDFContextCreator:"APlus Project"] as CFDictionary)
        else { throw Issue("无法创建简报。") }
        ctx.beginPDFPage(nil)
        ctx.translateBy(x:0,y:page.height); ctx.scaleBy(x:1,y:-1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:ctx,flipped:true)
        NSAppearance(named:.aqua)!.performAsCurrentDrawingAppearance {
            box(page,.white)
            label("APlus Project    /    里程碑简报",Rect(x:35,y:20,width:440,height:22),12,Ink.blue,.semibold)
            label(name,Rect(x:35,y:42,width:514,height:39),23,Ink.text,.semibold)
            label("计划交付    \(s.end)",Rect(x:556,y:28,width:246,height:24),15,Ink.text,.semibold,.right,digits:true)
            label("预计交付    \(s.forecastEnd)",Rect(x:556,y:53,width:246,height:21),12,s.forecastEnd>s.end ? Ink.warn:Ink.sub,.medium,.right,digits:true)
            let widths:[CGFloat] = [165,241,110,127,127]
            let step = min(42,floor(417/CGFloat(chosen.count)))
            func row(_ values:[String],_ y:CGFloat,_ h:CGFloat,header:Bool = false,risk:Bool = false) {
                var xx:CGFloat = 35
                for (i,w) in widths.enumerated() {
                    let area = Rect(x:xx+9,y:y,width:w-18,height:h)
                    let col = header ? Ink.sub:(i == 4 && risk ? Ink.risk:(i==0 ? Ink.sub:Ink.text))
                    label(values[i],area,header ? 10.5:11.5,col,i==1 || header ? .semibold:.regular,i<2 ? .left:.center,digits:i>=2)
                    xx += w
                }
            }
            box(Rect(x:35,y:93,width:770,height:29),Ink.focus,5)
            row(["阶段","重要节点","计划完成","预计 / 实际","日期偏差"],93,29,header:true)
            for (i,t) in chosen.enumerated() {
                let y = 122+CGFloat(i)*step
                let planned = s.dates[t.id]!.end, estimate = s.forecast[t.id] ?? planned
                let baselineEnd = baseline?.dates[t.id]?.end
                let delta = estimate-(baselineEnd ?? planned)
                let state = t.actual != nil ? "实 ":(s.forecast[t.id] != nil ? "预 ":"")
                let text = delta==0 ? "如期":(delta>0 ? "晚 ":"早 ")+"\(abs(delta)) 天"
                row([t.phase.isEmpty ? "—":t.phase,t.title,planned.description,state+estimate.description,text],y,step,risk:delta>0)
                line(35,y+step,805,y+step,Ink.rule,0.65)
            }
            let basis = baseline == nil ? "偏差相对计划日":"偏差相对基线，未设基线的节点按计划日"
            label("\(basis)    ·    按自然日计",Rect(x:35,y:556,width:600,height:19),10,Ink.sub)
            label("\(chosen.count) 个节点    /    1 页",Rect(x:636,y:556,width:166,height:19),10,Ink.sub,.medium,.right)
        }
        NSGraphicsContext.restoreGraphicsState(); ctx.endPDFPage(); ctx.closePDF()
        return bytes as Data
#endif
    }
}

#if os(macOS)
extension Board {
    func selectionPNG() throws -> Data {
        let tasks = selectedTasks
        guard !tasks.isEmpty else { throw Issue("请先选择任务。") }
        let spans = tasks.compactMap { schedule.pending.contains($0.id) ? nil:schedule.dates[$0.id] }
        let a = spans.map(\.start).min() ?? plan.start, b = spans.map(\.end).max() ?? a
        var groups = 0, phase = ""
        for t in tasks where t.phase != phase { phase = t.phase; if !phase.isEmpty { groups += 1 } }
        let step:CGFloat = 31, bottom = 87+CGFloat(tasks.count+groups)*step
        try require(bottom<=8100,"选区图片过长，请分段复制或导出 PDF。")
        let size = NSSize(width:1116,height:bottom+18)
        let left:CGFloat = 524, width:CGFloat = 566
        let unit = width/CGFloat(b-a+1)
        func x(_ d:Day) -> CGFloat { left+CGFloat(d-a)*unit }
        let image = NSAppearance(named:.aqua)!
        var result:NSImage!
        image.performAsCurrentDrawingAppearance {
            result = renderedImage(size) {
                box(Rect(origin:.zero,size:size),.white)
                label(plan.name,Rect(x:22,y:11,width:544,height:30),18,Ink.text,.semibold)
                label((spans.isEmpty ? "日期待排":"\(a) 至 \(b)")+"    ·    \(tasks.count) 项",Rect(x:597,y:12,width:494,height:27),13,Ink.sub,.medium,.right,digits:true)
                box(Rect(x:19,y:52,width:1078,height:35),Ink.focus,6)
                for (title,pos) in [("序号",26),("任务",80),("责任人",292),("起止日期",389)] {
                    label(title,Rect(x:CGFloat(pos),y:52,width:118,height:35),12,Ink.sub,.semibold)
                }
                let n = spans.isEmpty ? 0:b-a+1
                for i in stride(from:0,to:n,by:max(1,Int(ceil(65/unit)))) {
                    let xx = x(a+i)
                    line(xx,87,xx,bottom,Ink.rule)
                    if xx+42<=1098 { label((a+i).short,Rect(x:xx+2,y:52,width:49,height:35),11.5,Ink.sub,.medium,.left,digits:true) }
                }
                var y:CGFloat = 87
                phase = ""
                for t in tasks {
                    if t.phase != phase {
                        phase = t.phase
                        if !phase.isEmpty {
                            box(Rect(x:19,y:y,width:1078,height:step),Ink.stage)
                            label(phase,Rect(x:29,y:y,width:475,height:step),13,Ink.text,.semibold)
                            y += step
                        }
                    }
                    let span = schedule.dates[t.id]!
                    label(String(numbers.row(t.id)),Rect(x:26,y:y,width:48,height:step),12,Ink.faint,.regular,.left,digits:true)
                    label(t.title,Rect(x:80,y:y,width:205,height:step),13,Ink.text,.medium)
                    label(t.owner,Rect(x:292,y:y,width:90,height:step),12,Ink.sub)
                    if let status = schedule.pendingLabel(t.id) {
                        label(status,Rect(x:389,y:y,width:127,height:step),12,Ink.warn)
                        y += step
                        continue
                    }
                    label("\(span.start.short) – \(span.end.short)",Rect(x:389,y:y,width:127,height:step),12,Ink.sub,.regular,.left,digits:true)
                    let w = max(3,x(span.end+1)-x(span.start))
                    if t.duration == 0 { diamond(x(span.start)+unit/2,y+step/2,7,Ink.orange) }
                    else {
                        let r = Rect(x:x(span.start),y:y+9,width:w,height:13)
                        box(r,Ink.mutedBar,4)
                        if t.progress>0 {
                            box(Rect(x:r.minX,y:r.minY,width:w*CGFloat(t.progress)/100,height:13),t.progress==100 ? Ink.done:Ink.primary,4)
                        }
                    }
                    y += step
                    line(19,y,1097,y,Ink.rule)
                }
            }
        }
        return try png(result)
    }
    func copySelectionImage() {
        do {
            let data = try selectionPNG()
            let pb = NSPasteboard.general
            pb.clearContents(); pb.setData(data,forType:.png)
            flash("已复制 \(selection.count) 项和甘特图")
        } catch { app.problem(error) }
    }
}

extension Planner {
    func brief() {
        var nodes = plan.tasks.filter(schedule.isScheduledMilestone)
        let fallback = nodes.isEmpty
        if fallback { nodes = plan.tasks.filter { !schedule.isPhase($0.id) && !schedule.pending.contains($0.id) } }
        guard !nodes.isEmpty else { board.flash("先录入计划或里程碑"); return }
        var ids = Set(nodes.map(\.id))
        if ids.count>Plan.briefCapacity || fallback {
            let f = Form("选择单页简报节点",460,width:686,accept:"继续")
            defer { f.dispose() }
            f.caption((fallback ? "没有里程碑，可选择重要任务。":"节点较多。")+"  按 ⌘ 多选，单页最多 \(Plan.briefCapacity) 项。",23,19,636)
            let grid = DataGrid(f,Rect(x:20,y:55,width:645,height:338),label:"简报节点")
            grid.display([("阶段",182),("重要节点",325),("交付日期",114)],nodes.map { [$0.phase,$0.title,schedule.dates[$0.id]!.end.description] })
            grid.table.allowsMultipleSelection = true
            let label = f.caption("",23,419,346,hint:true)
            func count() {
                let n = grid.table.selectedRowIndexes.count
                f.ok.isEnabled = (1...Plan.briefCapacity).contains(n)
                label.stringValue = "已选 \(n) / \(Plan.briefCapacity)"
                label.textColor = n>Plan.briefCapacity ? Ink.risk:Ink.sub
            }
            grid.onSelect = { _ in count() }; defer { grid.onSelect = nil }
            grid.table.selectRowIndexes(IndexSet(nodes.indices.filter { board.selection.contains(nodes[$0].id) }),byExtendingSelection:false)
            count()
            guard f.run() else { return }
            ids = Set(grid.table.selectedRowIndexes.map { nodes[$0].id })
        }
        do {
            let bytes = try plan.briefPDF(ids)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.pdf]
            panel.nameFieldStringValue = plan.name.replacingOccurrences(of:"/",with:"-")+" · 里程碑.pdf"
            guard panel.runModal() == .OK,let file = panel.url else { return }
            try saveFile(bytes,to:file,replace:true)
            board.flash("已导出单页里程碑简报")
        } catch { problem(error) }
    }
    func externalExport() {
        let plan = self.plan.externalCopy
        let f = Form("对外导出预览",556,width:905,accept:"导出")
        defer { f.dispose() }
        let pick = f.pick(["PDF 计划与甘特图","Excel 工作簿"],18,15,213)
        f.caption("已移除责任人、备注及基线。请核对项目名、任务名和阶段中的文字。",244,18,645,hint:true)
        let rect = Rect(x:18,y:56,width:869,height:432)
        let pdf = PDFView(frame:rect)
        pdf.displayMode = .singlePageContinuous
        pdf.autoScales = true; f.addSubview(pdf)
        let grid = DataGrid(f,rect,label:"对外 Excel 内容")
        let execution = plan.version>=3
        var cols:[(String,CGFloat)] = [("序号",45),("任务名称",211),("工期",53),("开始",93),("结束",93),("前置",110),("进度",52),("状态",64),("阶段",118)]
        if execution { cols += [("实际完工",100),("剩余工期",71),("统计日",99)] }
        grid.display(cols,plan.tasks.map { t in
            if let phase = schedule.childPhases[t.id] {
                var fields = [String(schedule.outline.row(t.id)),t.title,phase.duration.map(String.init) ?? "",
                              phase.start?.description ?? "待排",phase.end?.description ?? "—","","\(phase.progress)%","阶段",t.phase]
                if execution { fields += ["","",""] }
                return fields
            }
            let s = schedule.dates[t.id]!
            var fields = [String(schedule.outline.row(t.id)),t.title,String(t.duration),schedule.pendingLabel(t.id) ?? s.start.description,schedule.pending.contains(t.id) ? "—":s.end.description,
                          schedule.outline.predecessors(t),t.progressText,t.status,t.phase]
            if execution { fields += [t.actual?.description ?? "",t.remaining.map(String.init) ?? "",t.asOf?.description ?? ""] }
            return fields
        })
        var data:Data?
        func show() {
            grid.isHidden = pick.indexOfSelectedItem == 0; pdf.isHidden = !grid.isHidden
            if !pdf.isHidden && data == nil {
                do {
                    let bytes = try exportData(plan,format:"pdf",external:true)
                    pdf.document = PDFDocument(data:bytes); data = bytes
                    pdf.autoScales = true
                } catch { problem(error) }
            }
            f.ok.isEnabled = !grid.isHidden || data != nil
        }
        f.caption("只生成本地文件。Excel 保留固定编号、任务层级与项目日历。",22,515,572,hint:true)
        f.onChange(pick,show); show()
        guard f.run() else { return }
        do {
            let format = pick.indexOfSelectedItem == 0 ? "pdf":"xlsx"
            let bytes = try format == "pdf" ? data!:exportData(plan,format:format,external:true)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.init(filenameExtension:format) ?? .data]
            panel.nameFieldStringValue = plan.name.replacingOccurrences(of:"/",with:"-")+" · 对外."+format
            guard panel.runModal() == .OK,let url = panel.url else { return }
            try require(url.resolvingSymlinksInPath() != self.url,"请另选输出文件。")
            try saveFile(bytes,to:url,replace:true)
            board.flash("已生成对外文件，原计划未改动")
        } catch { problem(error) }
    }
}
#endif
