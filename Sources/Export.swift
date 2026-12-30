import Foundation
#if os(macOS)
import Cocoa
#endif

func exportData(_ original:Plan,format:String,external:Bool = false,source:Data? = nil) throws -> Data {
    let plan = external ? original.externalCopy:original
    let schedule = try Schedule(plan)
    switch format.lowercased() {
    case "xlsx": return try workbook(plan,schedule,external:external,source:source)
    case "pdf":
#if os(Windows)
        return try windowsPDF(plan,schedule)
#else
        var output:Result<Data,Error>!
        NSAppearance(named:.aqua)!.performAsCurrentDrawingAppearance {
            output = Result { try planPDF(plan,schedule,external:external) }
        }
        return try output.get()
#endif
    default: throw Issue("选择 .xlsx 或 .pdf 文件。")
    }
}

#if os(macOS)
private func planPDF(_ p:Plan,_ s:Schedule,external:Bool) throws -> Data {
    var pageBox = Rect(x:0,y:0,width:1191,height:842)
    let bytes = NSMutableData()
    guard let sink = CGDataConsumer(data:bytes),
          let ctx = CGContext(consumer:sink, mediaBox:&pageBox,[kCGPDFContextTitle:p.name,kCGPDFContextCreator:"APlus Project"] as CFDictionary)
    else { throw Issue("无法创建 PDF。") }
    let perPage = 29
    var pages = [[Row]()]
    var groups = [Group]()
    var continuations = [0]
    for row in grouped(p,s) {
        switch row {
        case .group(let group): groups.append(group)
        case .task(let i):
            // Keep each chain of headings with its first task and repeat only
            // the ancestors that still contain this task on the next page.
            groups.removeAll { !$0.range.contains(i) }
            let headings = groups.suffix(perPage-1)
            let fresh = headings.filter { $0.range.lowerBound == i }
            let room = s.outline.hasChildren(i) ? 2:1
            if !pages[pages.count-1].isEmpty && pages[pages.count-1].count + fresh.count + room > perPage {
                pages.append(headings.map(Row.group))
                continuations.append(headings.count-fresh.count)
            } else {
                pages[pages.count-1].append(contentsOf:fresh.map(Row.group))
            }
            pages[pages.count-1].append(row)
        }
    }
    let edge:CGFloat = 32, maxX = pageBox.width-edge, head:CGFloat = 95, rowH:CGFloat = 23
    let widths:[CGFloat] = external ? [43,249,0,51,83,83,110,56]:[43,183,66,51,83,83,110,56]
    let labels = Column.allCases.prefix(8).map(p.columnName)
    let split = widths.reduce(edge,+)
    let chartWidth = maxX-split
    let base = p.layout?.showBaseline == true ? p.baseline : nil
    let critical = p.layout?.critical != false
    let baselineDates = base?.dates.compactMap { s.isPhase($0.key) ? nil:$0.value } ?? []
    let firstDay = min(s.projectStart,baselineDates.map(\.start).min() ?? s.projectStart,s.firstDue ?? s.projectStart)-1
    let lastDay = max(s.end,baselineDates.map(\.end).max() ?? s.end,s.lastDue ?? s.end)
    let span = max(7,lastDay-firstDay+2)
    let unit = chartWidth/CGFloat(span)
    func x(_ d:Day) -> CGFloat { split+CGFloat(d-firstDay)*unit }
    func fields(_ values:[String],_ y:CGFloat,header:Bool = false,group:Bool = false,progress:Int = 0,milestone:Bool = false,depth:Int = 0) {
        var xx = edge
        for i in 0..<values.count {
            let w = widths[i], name = i == 1
            if w == 0 { continue }
            let rect = Rect(x:xx,y:y,width:w,height:header ? 32 : rowH)
            let level = CGFloat(min(7,depth))*8
            let indent:CGFloat = name ? (milestone ? 19 : 8)+level : 3
            let r = Rect(x:xx+indent,y:y,width:w-indent-3,height:rect.height)
            var col = name || group ? Ink.text : Ink.sub
            if i == 7 && !header && !group && progress > 0 { col = progress == 100 ? Ink.done : Ink.blue }
            if name && milestone { diamond(xx+9+level,rect.midY,4,Ink.orange) }
            label(values[i],r,header ? 10.5 : (name ? 10.5 : 9.5),col,(header || group) ? .semibold : .regular,name ? .left : .center,digits:!name)
            if !group { box(Rect(x:xx+w-0.5,y:y,width:0.5,height:rect.height),Ink.rule) }
            xx += w
        }
    }
    func phase(_ summary:Schedule.PhaseSummary,title:String,number:String,depth:Int,y:CGFloat) {
        box(Rect(x:edge,y:y,width:maxX-edge,height:rowH),Ink.stage)
        fields([number,title,"",summary.duration.map { "\($0) 天" } ?? "—",summary.start?.description ?? "待排",
                summary.end?.description ?? "—","","\(summary.progress)%"],y,group:true,depth:depth)
        box(Rect(x:edge,y:y,width:2.5,height:rowH),Ink.blue)
        guard let span = summary.span else { return }
        let left = min(maxX-4,x(span.start)), width = max(4,x(span.end+1)-left)
        let rect = Rect(x:left,y:y+(rowH-8)/2,width:width,height:8)
        box(rect,Ink.sub.withAlphaComponent(0.26),3)
        if summary.progress > 0 {
            box(Rect(x:left,y:rect.minY,width:width*CGFloat(summary.progress)/100,height:8),Ink.sub,3)
        }
    }
    for (page,section) in pages.enumerated() {
        ctx.beginPDFPage(nil)
        ctx.saveGState()
        ctx.translateBy(x:0,y:pageBox.height)
        ctx.scaleBy(x:1,y:-1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:ctx,flipped:true)
        box(pageBox,.white)
        logo(Rect(x:edge,y:31,width:35,height:35))
        label(p.name,Rect(x:edge+49,y:22,width:725,height:32),21,Ink.text,.semibold)
        label("\(s.timeRange)        \(s.workCount) 个工作日        共 \(p.tasks.count-s.childPhases.count) 项任务",Rect(x:edge+49,y:52,width:700,height:22),11,Ink.sub,.regular,.left,digits:true)
        var xx = maxX - 294
        for (text,c) in [("已完成",Ink.done),("进行中",Ink.blue),("未开始",Ink.bar),("里程碑",Ink.orange)] {
            if text == "里程碑" { diamond(xx+6,53,5,c) } else { box(Rect(x:xx,y:49,width:13,height:8),c,2) }
            label(text,Rect(x:xx+19,y:43,width:50,height:20),10,Ink.sub)
            xx += 75
        }
        let body = head+32, endY = body + CGFloat(section.count)*rowH
        box(Rect(x:edge,y:head,width:maxX-edge,height:32),NSColor(0xE7EEFC))
        fields(labels,head,header:true)
        clipped(Rect(x:split,y:head,width:chartWidth,height:max(32,endY-head))) {
            let showYear = span > 180 || (firstDay+1).components.year != lastDay.components.year
            let tickWidth:CGFloat = showYear ? 68 : 42
            let step = max(1,Int(ceil(tickWidth/unit)))
            var lastLabel:CGFloat = split-100
            for offset in stride(from:0,to:span,by:span <= 180 ? 1 : step) {
                let day = firstDay+offset
                let xx = x(day)
                if span <= 180 && !p.calendar.works(day) {
                    box(Rect(x:xx,y:body,width:unit,height:endY-body),Ink.off)
                }
                let tick = (span <= 64 ? day.weekday == 1 : (span <= 180 ? day.components.day == 1 || day.components.day == 15 : true))
                if (tick || (span < 14 && offset == 1)) && xx-lastLabel >= tickWidth && xx+tickWidth < maxX {
                    label(showYear ? day.description : day.short,Rect(x:xx+3,y:head,width:tickWidth-3,height:32),9.5,Ink.sub,.medium,digits:true)
                    lastLabel = xx
                    box(Rect(x:xx,y:body,width:0.55,height:endY-body),Ink.rule)
                } else if span <= 44 { box(Rect(x:xx,y:body,width:0.45,height:endY-body),Ink.grid) }
            }
        }
        for (i,row) in section.enumerated() {
            let y = body + CGFloat(i)*rowH
            switch row {
            case .group(let g):
                phase(g.summary,title:g.name + (i < continuations[page] ? "（续）" : ""),number:"",depth:g.key.depth,y:y)
            case .task(let k):
                let t = p.tasks[k], depth = t.phases.count+s.outline.depth[k]
                if let summary = s.childPhases[t.id] {
                    phase(summary,title:t.title,number:String(k+1),depth:depth,y:y)
                    break
                }
                let range = s.dates[t.id]!
                fields([String(k+1),t.title,t.owner,"\(t.duration) 天",s.pendingLabel(t.id) ?? range.start.description,s.pending.contains(t.id) ? "—":range.end.description,s.outline.predecessors(t),t.progressText],y,progress:t.progress,milestone:t.duration == 0,depth:depth)
                if let due = t.due { line(x(due)+unit/2,y+2,x(due)+unit/2,y+rowH-2,Ink.warn,1.5) }
                if s.pending.contains(t.id) { break }
                let onPath = critical && s.slack[t.id] == 0
                if let old = base?.dates[t.id] {
                    let left = min(maxX-2,x(old.start))
                    box(Rect(x:left,y:y+18,width:max(2,x(old.end+1)-left),height:2.3),Ink.line,1)
                }
                if t.duration == 0 { diamond(min(maxX-5,x(range.start)+unit/2),y+rowH/2,5,onPath ? Ink.risk : Ink.orange) }
                else {
                    let a = min(maxX-2,x(range.start)), w = max(2,x(range.end+1)-a)
                    let r = Rect(x:a,y:y+6,width:w,height:11)
                    let fill = t.progress == 100 ? Ink.done : (t.progress == 0 ? Ink.bar : Ink.mutedBar)
                    box(r,onPath ? Ink.risk.withAlphaComponent(t.progress == 100 ? 1 : 0.62) : fill,2.4)
                    if t.progress > 0 && t.progress < 100 {
                        box(Rect(x:a,y:r.minY,width:w*CGFloat(t.progress)/100,height:11),onPath ? Ink.risk : Ink.blue,2.4)
                    }
                }
            }
            box(Rect(x:edge,y:y+rowH-0.5,width:maxX-edge,height:0.5),Ink.rule)
        }
        box(Rect(x:split,y:head,width:0.8,height:max(32,endY-head)),Ink.rule)
        box(Rect(x:edge,y:body-0.6,width:maxX-edge,height:0.6),Ink.rule)
        box(Rect(x:edge,y:802,width:maxX-edge,height:0.5),Ink.rule)
        var footer = "APlus Project      \(p.calendar.preset == "CN" ? "中国大陆日历（2026、2027）" : "自定义工作日历")      工期按工作日计算"
        if critical { footer += "      红色为关键路径" }
        if let base { footer += "      灰线为基线「\(base.name)」" }
        label(footer,Rect(x:edge,y:806,width:900,height:21),9.5,Ink.sub,.regular,.left,digits:true)
        label("第 \(page+1) 页，共 \(pages.count) 页",Rect(x:maxX-190,y:806,width:190,height:21),10,Ink.sub,.medium,.right,digits:true)
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
        ctx.endPDFPage()
    }
    ctx.closePDF()
    return bytes as Data
}
#endif
