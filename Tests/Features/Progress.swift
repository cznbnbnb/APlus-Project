import Foundation

func testProgressGuards() throws {
    let day = try Day("2026-12-14")
    let base = Plan(version:4,name:"依赖验收",start:day,nextId:3,tasks:[
        Task(id:1,title:"备料"),Task(id:2,title:"装配",links:try Link.parse("1"))
    ])
    func edit(_ id:Int,_ fields:Fields) -> PlanEdit { PlanEdit(op:"update",id:id,fields:fields) }
    let finish = ["progress":"100"], start = ["status":"进行中"], reset = ["progress":"0"]
    let schedule = try Schedule(base)
    check(schedule.progressBlocker(2,completing:false)?.contains("备料") == true)
    check(schedule.blockingPredecessor(2,completing:true) == 1)
    for fields in [start,finish,["progress":"1"],["progress":"待估"],["actual":day.description],
                   try base.cardMove(base.tasks[1],group:"status",from:"未开始",to:"已完成")] {
        var single = base
        rejects { try single.change("update",id:2,fields:fields) }
        check(single == base)
        rejects { _ = try base.applying([edit(1,["owner":"不应写入"]),edit(2,fields)]) }
        rejects { _ = try desktopResponse(["action":"preview","plan":try object(base),
                                            "edits":[["op":"update","id":2,"fields":fields] as SheetJSON]]) }
    }
    let rendered = try JSONSerialization.jsonObject(with:desktopResponse(["action":"preview","plan":try object(base)])) as! SheetJSON
    let row = (rendered["tasks"] as! [SheetJSON])[1]
    check(row["startBlockerId"] as? Int == 1 && row["finishBlockerId"] as? Int == 1)
    check(row["startBlockerIds"] as? [Int] == [1] && row["finishBlockerIds"] as? [Int] == [1])
    check(row["progressConflict"] == nil && row["progressTimingNote"] == nil)
    check(row["finishBlocker"] as? String == schedule.progressBlocker(2,completing:true))
    let done = try base.applying([edit(2,finish),edit(1,finish)]).plan
    for text in ["10%0","10%%","10％％"] {
        rejects { _ = try base.applying([edit(1,["progress":text])]) }
    }
    let unestimated = try base.applying([edit(1,start)]).plan
    rejects { _ = try unestimated.applying([edit(1,["progress":"待估","actual":day.description])]) }
    check(done.tasks.allSatisfy { $0.progress == 100 })
    check(try Schedule(done).dates == schedule.dates)
    rejects { _ = try done.applying([edit(1,reset)]) }
    check(try done.applying([edit(1,reset),edit(2,reset)]).plan == base)
    rejects { _ = try base.cardPaste("100%",ids:[2],columns:["progress"]) }
    check(try base.cardPaste("100%\n100%",ids:[2,1],columns:["progress"]).proposed.plan == done)
    var legacy = base
    legacy.tasks[1].progress = 40
    check(try readPlan(legacy.fileData()) == legacy)
    let oldConflict = try Schedule(legacy).progressChecks(2).progressConflict
    check(oldConflict?.contains("40%") == true && oldConflict?.contains("备料") == true)
    try legacy.change("update",id:2,fields:["owner":"林"])
    rejects { try legacy.change("update",id:2,fields:finish) }
    try legacy.change("update",id:2,fields:reset)
    check(legacy.tasks[1].owner == "林" && !legacy.tasks[1].hasStarted)

    for kind in Relation.allCases {
        var p = base
        p.tasks[1].links = [Link(id:1,type:kind,lag:1)]
        let mustStart = kind == .FS || kind == .SS
        let needsFinish = kind == .FS || kind == .FF
        check(try (Schedule(p).blockingPredecessor(2,completing:false) != nil) == mustStart)
        if mustStart { rejects { _ = try p.applying([edit(2,start)]) } }
        else { check(try p.applying([edit(2,start)]).plan.tasks[1].unknownProgress) }
        rejects { _ = try p.applying([edit(2,finish)]) }
        let active = try p.applying([edit(1,start)]).plan
        if needsFinish { rejects { _ = try active.applying([edit(2,finish)]) } }
        else { check(try active.applying([edit(2,finish)]).plan.tasks[1].progress == 100) }
        p.tasks[1].links[0].lag = -1
        check(try p.applying([edit(2,finish)]).plan.tasks[1].progress == 100)
    }
    var several = base
    several.tasks[1].duration = 0
    several.tasks[1].links = try Link.parse("1FS=,3SS")
    several.tasks.append(Task(id:3,title:"备机",blocked:"缺料")); several.nextId = 4
    check(try Schedule(several).blockingPredecessor(2,completing:false) == 1)
    let waiting = try Schedule(several).progressChecks(2)
    check(waiting.startBlockerIds == [1,3] && waiting.finishBlockerIds == [1,3])
    check(waiting.startBlocker?.contains("备料") == true && waiting.startBlocker?.contains("备机") == true)
    try several.change("update",id:1,fields:finish)
    check(try Schedule(several).blockingPredecessor(2,completing:true) == 3)
    rejects { _ = try several.applying([edit(2,finish)]) }
    let partial = try base.applying([edit(1,finish)]).plan
    rejects { _ = try ConcurrentPlan(base:partial,local:done,disk:base) }

    // An observed date before the calendar bound is a warning, never a reason
    // to throw away an actual finish or silently pick a date for the user.
    var lagged = partial
    lagged.tasks[1].links = try Link.parse("1FF+1")
    let missing = try Schedule(lagged).progressChecks(2)
    check(missing.finishBlocker == nil && missing.progressTimingNote?.contains("实际完工日") == true)
    let dated = try lagged.applying([edit(2,["actual":"2026-12-14"]),edit(1,["actual":"2026-12-14"])]).plan
    let early = try Schedule(dated).progressChecks(2)
    check(dated.tasks[1].actual == day && early.finishBlocker == nil)
    check(early.progressConflict?.contains("2026-12-14") == true && early.progressConflict?.contains("2026-12-15") == true)
    let desktop = try JSONSerialization.jsonObject(with:desktopResponse(["action":"preview","plan":try object(dated)])) as! SheetJSON
    check((desktop["tasks"] as! [SheetJSON])[1]["progressConflict"] as? String == early.progressConflict)
    lagged.tasks[1].links = try Link.parse("1SS-1")
    let lead = try Schedule(lagged).progressChecks(2)
    check(lead.startBlocker == nil && lead.progressConflict == nil)
    check(lead.progressTimingNote?.contains("允许提前") == true && lead.progressTimingNote?.contains("实际开始日") == true)
    let preview = try JSONSerialization.jsonObject(with:desktopResponse(["action":"preview","plan":try object(lagged)])) as! SheetJSON
    check((preview["tasks"] as! [SheetJSON])[1]["progressTimingNote"] as? String == lead.progressTimingNote)

    let grouped = #"{"groups":[{"operations":[{"op":"update","id":2,"progress":100}]},{"operations":[{"op":"update","id":1,"progress":100}]}]}"#
    let scope = try ProposalScope(ids:[1,2],columns:["progress"],allowInsert:false,outline:schedule.outline)
    let proposal = try Proposal(data:Data(grouped.utf8),plan:base,scope:scope)
    rejects { _ = try proposal.evaluate([0]) }
    check(try proposal.evaluate([1]) == partial)
    check(try proposal.evaluate([0,1]) == done)

    // A colleague may return changes in an order different from dependency order.
    var reversed = base
    reversed.tasks.reverse()
    var rows = FeishuOutline(reversed,try Schedule(reversed)).tasks
    let binding = FeishuBinding(book:"",sheetID:"",name:"模拟",count:2,digest:try FeishuTable.fingerprint(rows),synced:Date())
    rows[1][7] = "100%"
    rejects { _ = try FeishuFeedback(rows,binding:binding,base:reversed,current:reversed) }
    rows[2][7] = "100%"
    let feedback = try FeishuFeedback(rows,binding:binding,base:reversed,current:reversed)
    check(feedback.plan.tasks.allSatisfy { $0.progress == 100 })

    var fixed = Plan.agileSample()
    fixed.tasks[0].start = day
    fixed.tasks[0].unscheduled = nil
    fixed.tasks[0].fixed = Span(start:day,end:day+3)
    let old = try Schedule(fixed)
    for (id,key) in [(1,"duration"),(1,"pred"),(1,"start"),(3,"start"),(4,"progress")] {
        let allowed = try ProposalScope(ids:[id],columns:[key],allowInsert:false,outline:old.outline)
        let example = try allowed.context(fixed,old)["example"]!
        let sample = try Proposal(data:JSONSerialization.data(withJSONObject:example),plan:fixed,scope:allowed)
        check(try sample.evaluate([0]) == fixed)
    }
    let durationEdit = Data(#"[{"op":"update","id":1,"duration":"2"}]"#.utf8)
    let restricted = try ProposalScope(ids:[1],columns:["duration"],allowInsert:false,outline:old.outline)
    rejects { _ = try Proposal(data:durationEdit,plan:fixed,scope:restricted).evaluate([0]) }
    let released = try ProposalScope(ids:[1],columns:["duration","start"],allowInsert:false,outline:old.outline)
    check(try Proposal(data:durationEdit,plan:fixed,scope:released).evaluate([0]).tasks[0].fixed == nil)
    let pending = try ProposalScope(ids:[3],columns:["start"],allowInsert:false,outline:old.outline)
    let context = try pending.context(fixed,old)["tasks"] as! [SheetJSON]
    check(context.first { $0["id"] as? Int == 3 }?["earliest"] as? String == "pending")
    let automatic = try Proposal(data:Data(#"[{"op":"update","id":3,"start":"auto"}]"#.utf8),plan:fixed,scope:pending).evaluate([0])
    let changes = try Impact(fixed,automatic,after:Schedule(automatic),before:old).changes
    check(changes.contains { $0.id == 3 && $0.field == "排期方式" && $0.before == "待排" && $0.after == "自动" })

    let alias = ProjectFields(statesByName:["已完成":"已验收"],business:[FieldOption(id:"submitted",name:"已完成")])
    var project = Plan.agileSample()
    rejects { try project.configureFields(alias) }
    try project.configureFields(alias,importing:true)
    check(try readPlan(project.fileData()) == project)
    let card = project.tasks[4]
    let drag = try project.cardMove(card,group:"status",from:"进行中",to:"已完成")
    let accepted = try project.applying([edit(5,drag)]).plan.tasks[4]
    check(accepted.progress == 100 && accepted.businessState == nil)
    let submitted = try project.cardPaste("已完成",ids:[5],columns:["status"]).proposed.plan.tasks[4]
    check(submitted.progress == card.progress && submitted.businessState == "submitted")
    check(try project.cardPaste("已验收",ids:[5],columns:["status"]).proposed.plan.tasks[4] == accepted)
    project.tasks[4].blocked = "等复测"
    project.tasks[4].remaining = 2; project.tasks[4].asOf = day
    for text in ["99.5%","0.999","99.999999999%","进度\n99.5%"] {
        rejects { _ = try project.cardPaste(text,ids:[5],columns:["progress"]) }
    }
    check(try importedNumber("28.999999999999996%",progress:true) == 29)
    check(try importedNumber("0.42",progress:true) == 42)
    let final = try project.cardPaste("100%",ids:[5],columns:["progress"]).proposed.plan.tasks[4]
    check(final.progress == 100 && final.blocked == nil && final.remaining == nil && final.asOf == nil)
    print("执行约束 · 四类依赖、整批提交、旧文件、飞书回填、状态键、AI 原值回显与百分比输入通过")
}
