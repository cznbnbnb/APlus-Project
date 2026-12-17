import Cocoa

extension Planner {
    // Return a complete value copy so the date, exceptions and every follower
    // go into history in the same undo step. Cancelling never touches the plan.
    func resolveEdits(_ changes:[PlanEdit],bulk:Bool = false) throws -> ProposedEdit? {
        var edits = changes, reopen = [String]()
        for i in edits.indices {
            let fields = edits[i].fields
            guard let id = edits[i].id,let j = schedule.outline.index[id],let actual = plan.tasks[j].actual,
                  fields["actual"] == nil,
                  (fields["progress"].map { !$0.hasPrefix("100") } ?? false) ||
                  (fields["status"].map { !["已完成","完成","done","completed","受阻"].contains($0.lowercased()) } ?? false) else { continue }
            reopen.append("第 \(j+1) 行  \(plan.tasks[j].title)   \(actual)")
            edits[i].fields["actual"] = "auto"
        }
        if !reopen.isEmpty || bulk {
            var message = edits.prefix(8).compactMap { edit -> String? in
                guard let id = edit.id,let i = schedule.outline.index[id] else { return nil }
                let t = plan.tasks[i]
                return "第 \(i+1) 行  \(t.title)    \(t.status) → \(edit.fields["status"] ?? edit.fields["progress"] ?? "")"
            }.joined(separator:"\n")
            if edits.count>8 { message += "\n另 \(edits.count-8) 项" }
            if !reopen.isEmpty { message += "\n\n重开会清除以下实际完工日\n"+reopen.joined(separator:"\n") }
            let title = bulk ? "更新 \(edits.count) 项任务？":"重开任务并清除实际完工日？"
            guard alert(title,message,buttons:[reopen.isEmpty ? "批量更新":"清除日期并更新","取消"])==0 else { return nil }
        }
        var proposal = try plan.applying(edits,references:schedule.outline)
        if !proposal.requests.isEmpty {
            let options = try plan.previewNonwork(edits,references:schedule.outline)
            let f = Form("休息日安排",342,width:684,accept:"应用选择")
            defer { f.dispose() }
            let dates = Set(proposal.requests.map(\.day)).sorted()
            let heading = dates.prefix(3).map { $0.description+" · "+plan.calendar.reason($0) }.joined(separator:"    ")
            f.caption(heading+(dates.count>3 ? "  等 \(dates.count) 天":""),23,18,634)
            var index = options.firstIndex { $0.proposal != nil && $0.policy != "project" } ?? -1
            var buttons = [NSButton]()
            for (i,option) in options.enumerated() {
                let y = CGFloat(i)*72+53
                let choice = NSButton(radioButtonWithTitle:option.title,target:nil,action:nil)
                choice.frame = Rect(x:23,y:y,width:614,height:23); choice.isEnabled = option.proposal != nil
                choice.state = i==index ? .on:.off
                buttons.append(choice); f.addSubview(choice)
                let detail = f.caption(option.detail,44,y+23,610,hint:true)
                detail.lineBreakMode = .byWordWrapping; detail.maximumNumberOfLines = 2
                detail.frame.size.height = 35; detail.toolTip = option.detail
                if option.proposal == nil { detail.textColor = Ink.risk }
                f.onChange(choice) {
                    index = i; f.ok.isEnabled = true
                    for (j,b) in buttons.enumerated() { b.state = j==i ? .on:.off }
                }
            }
            f.caption("仅修改这次选中的日期。⌘Z 可同时撤销改期和补班。",22,302,440,hint:true)
            f.ok.isEnabled = index>=0
            guard f.run(),options.indices.contains(index),let selected = options[index].proposal else { return nil }
            proposal = selected
        }
        if edits.count==1,let first = edits.first,let id = proposal.ids.first,let raw = first.fields["start"],
           let requested = try? Day(raw),let j = try? proposal.plan.index(id) {
            let after = try Schedule(proposal.plan)
            let t = proposal.plan.tasks[j], cal = t.calendar(proposal.plan.calendar)
            if cal.works(requested),!after.pending.contains(id),let span = after.dates[id],span.start>requested {
                let blockers = try t.links.filter { edge in
                    try edge.earliest(after:after.dates[edge.id]!,offset:max(0,t.duration-1),calendar:cal)>requested
                }
                let labels = blockers.map { "第 \(after.outline.row($0.id)) 行  \(after.outline.tasks[after.outline.index[$0.id]!].title) · \($0.type)" }
                if blockers.count==1,let edge = blockers.first {
                    var adjusted = proposal.plan
                    try adjusted.change("update",id:id,fields:["start":raw,"adjust-link":"\(edge.id)\(edge.type)"])
                    let alternative = try Schedule(adjusted)
                    if alternative.dates[id]?.start == requested {
                        let new = adjusted.tasks[j].links.first { $0.id==edge.id && $0.type==edge.type }!
                        let name = Link(id:after.outline.row(new.id),type:new.type,lag:new.lag,sameTime:new.sameTime).description
                        let decision = alert("最早可安排在 \(span.start)",labels.joined(separator:"\n")+"\n调整为 \(name) 可在 \(requested) 开始。其他连接保留。",buttons:["用最早日期","改为 \(name)","取消"])
                        if decision==1 { return ProposedEdit(plan:adjusted,ids:proposal.ids,moved:proposal.moved,requests:[]) }
                        if decision != 0 { return nil }
                        return proposal
                    }
                }
                guard alert("最早可安排在 \(span.start)",labels.joined(separator:"\n")+"\n多条约束同时生效，可在日期格逐条调整。",buttons:["用最早日期","取消"])==0 else { return nil }
            }
        }
        return proposal
    }
}
