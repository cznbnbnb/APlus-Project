import Foundation

func testCardRules() throws {
    let today = try Day("2026-12-23")
    var p = Plan.agileSample()
    let initial = p.cardBoard(CardQuery())
    check(initial.columns.map(\.ids) == [[1,2,3],[4,5],[6,7]])
    do {
        var phases = p
        try phases.setCardWorkspace(CardWorkspace(positions:["1":.init(x:31,y:48)],stacks:[.init(ids:[1,3])]))
        let original = phases
        phases.tasks[1].parentId = 1
        phases.tasks[2].parentId = 2
        phases.tasks[4].parentId = 4
        let board = phases.cardBoard(CardQuery())
        check(board.ids == [3,5,6,7] && board.columns.map(\.ids) == [[3],[5],[6,7]])
        check(phases.cardBoard(CardQuery(text:"首轮佩戴")).ids == [3])
        check(phases.cardBoard(CardQuery(text:"充电盒开合",group:"phase")).ids == [3])
        check(phases.cardBoard(CardQuery(text:"第二轮试用",group:"owner")).ids == [3])
        check(phases.cardBoard(CardQuery(text:"耳后",rules:[CardRule(key:"progress",op:"gt",value:"50")])).ids == [5])
        check(phases.cardBoard(CardQuery(text:"#1")).ids.isEmpty)
        let loaded = try readPlan(phases.fileData())
        check(loaded == phases && loaded.cardWorkspace == original.cardWorkspace)
        let layout = CardLayout(loaded,columns:3)
        rejects { _ = try layout.applying(.split,ids:[3],visible:Set(board.ids)) }
        for id in [2,1,4] {
            phases = try phases.dissolvingPhase(first:id,depth:nil,schedule:Schedule(phases))
        }
        check(phases == original && phases.cardBoard(CardQuery()) == initial)
    }
    check(p.cardOwners(for:p.tasks[2]).prefix(2).map(\.name) == ["林然","周航"])
    check(Plan.blank(.agile,name:"空白").cardOwners(for:nil).isEmpty)
    p.tasks[0].owner = "林然，周航；林然"
    p.tasks[4].owner = "许明、陈嘉"
    let candidates = p.cardOwners(for:p.tasks[2])
    check(candidates.map(\.name).prefix(2) == ["周航","林然"])
    check(candidates[0].related == 2 && candidates[0].open == 2 && candidates[0].reason.contains("同迭代"))
    check(candidates[1].related == 1 && candidates[1].open == 1)
    check(candidates[1].initials == "lr" && candidates[1].pinyin == "linran")
    let assigned = p.cardOwners(for:p.tasks[0])
    check(assigned.filter(\.selected).map(\.name) == ["林然","周航"] && assigned[0].related == 0)
    check(p.cardPhases(for:p.tasks[1]) == ["第二轮试用","第一轮试用"])
    let byOwner = p.cardBoard(CardQuery(group:"owner"))
    check(byOwner.ids == initial.ids)
    check(byOwner.columns.first { $0.key == "林然" }?.ids == [1,6])
    check(byOwner.columns.first { $0.key == "周航" }?.ids == [1,2])
    check(byOwner.columns.first { $0.key.isEmpty }?.ids == [3])
    check(try p.cardMove(p.tasks[0],group:"owner",from:"林然",to:"陈嘉") == ["owner":"陈嘉、周航"])
    check(try p.cardMove(p.tasks[0],group:"owner",from:"林然",to:"") == ["owner":"周航"])
    check(try p.cardMove(p.tasks[0],group:"owner",from:"周航",to:"林然") == ["owner":"林然"])
    check(try p.cardMove(nil,group:"owner",from:"",to:"周航") == ["owner":"周航"])
    rejects { _ = try p.cardMove(p.tasks[0],group:"owner",from:"不在本列",to:"新成员") }
    var child = p.tasks[1]
    child.parentId = p.tasks[0].id
    rejects { _ = try p.cardMove(child,group:"phase",from:child.phase,to:"下一轮") }

    let before = try Schedule(p)
    try p.change("update",id:1,fields:["priority":"高","due":(today+1).description])
    try p.change("update",id:2,fields:["priority":"高","due":today.description])
    try p.change("update",id:3,fields:["priority":"中","due":(today+8).description])
    try p.change("update",id:4,fields:["blocked":"等到样","priority":"低"])
    try p.change("update",id:5,fields:["due":(today-1).description])
    try p.change("update",id:6,fields:["due":(today-3).description])
    let after = try Schedule(p)
    check(before.dates == after.dates && before.pending == after.pending)
    check(p.cardBoard(CardQuery(filters:["open","risk"]),today:today).ids == [4,5])
    check(p.cardBoard(CardQuery(filters:["late"]),today:today).ids == [5])
    check(p.cardBoard(CardQuery(filters:["open","nodate"]),today:today).ids == [4])
    check(p.cardBoard(CardQuery(filters:["high","unowned"])).ids.isEmpty)
    check(p.cardBoard(CardQuery(rules:[CardRule(key:"due",op:"soon")]),today:today).ids == [1,2])
    check(p.cardBoard(CardQuery(rules:[CardRule(key:"due",op:"today")]),today:today).ids == [2])
    check(p.cardBoard(CardQuery(rules:[CardRule(key:"owner",value:"林然")])).ids == [1,6])
    check(p.cardBoard(CardQuery(rules:[CardRule(key:"id",value:"#3")])).ids == [3])
    check(p.cardBoard(CardQuery(rules:[CardRule(key:"priority",op:"lt",value:"中")])).ids == [4])
    check(p.cardBoard(CardQuery(rules:[CardRule(key:"priority",op:"gt",value:"中优先级")])).ids == [1,2])
    check(p.cardBoard(CardQuery(rules:[CardRule(key:"progress",op:"gt",value:"9%")])).ids == [5,6,7])
    let any = CardQuery(filters:["open"],rules:[CardRule(key:"owner",op:"blank"),CardRule(key:"due",op:"late")],any:true)
    check(p.cardBoard(any,today:today).ids == [3,5])
    let sorted = CardQuery(group:"priority",sort:[CardSort(key:"priority"),CardSort(key:"due")],order:[7,3,5])
    check(p.cardBoard(sorted).ids == [2,1,3,4,6,5,7])
    check(p.cardBoard(CardQuery(sort:[CardSort(key:"due",descending:true)],order:[7,4])).ids == [3,1,2,5,6,7,4])
    check(p.cardBoard(CardQuery(text:"#3")).ids == [3])
    check(p.cardBoard(CardQuery(text:"第二轮试用",group:"phase",order:[2])).ids == [2,1,3])
    check(p.tasks.map(\.id) == initial.ids)
    rejects { try CardQuery(order:[1,2,1]).validate() }
    rejects { try CardQuery(group:"title").validate() }
    rejects { try CardQuery(filters:["unknown"]).validate() }
    rejects { try CardQuery(sort:[CardSort(key:"due"),CardSort(key:"due")]).validate() }

    let key = "field-trial"
    let column = ProjectColumn(id:key,name:"样件状态",kind:.single,options:[
        FieldOption(id:"new",name:"在途"),FieldOption(id:"arrived",name:"到样"),
        FieldOption(id:"off",name:"旧流程",disabled:true)])
    try p.configureFields(ProjectFields(business:[FieldOption(id:"review",name:"待评审")],columns:[column]))
    try p.change("update",id:4,fields:p.cardMove(p.tasks[3],group:key,from:"",to:"arrived"))
    check(p.tasks[3].kanbanLane == .doing && p.tasks[3].blocked == "等到样")
    let custom = p.cardBoard(CardQuery(text:"到样",group:key))
    check(custom.ids == [4] && custom.columns.map(\.ids) == [[],[4],[],[]] && !custom.columns[2].enabled)
    check(p.cardBoard(CardQuery(rules:[CardRule(key:key,value:"到样")])).ids == [4])
    rejects { _ = try p.cardMove(p.tasks[3],group:key,from:"arrived",to:"off") }
    try p.change("update",id:5,fields:p.cardMove(p.tasks[4],group:"status",from:"进行中",to:"review"))
    check(p.tasks[4].progress == 65 && p.tasks[4].cardStatus == "review")
    check(p.cardBoard(CardQuery()).columns.map(\.ids) == [[1,2,3],[4],[5],[6,7]])
    check(p.cardBoard(CardQuery(rules:[CardRule(key:"status",value:"待评审")])).ids == [5])
    check(p.cardBoard(CardQuery(rules:[CardRule(key:"status",value:"待办")])).ids == [1,2,3])
    rejects { _ = try p.cardMove(p.tasks[5],group:"status",from:"已完成",to:"review") }

    let saved = CardWorkspace(views:[CardPreset(name:"本轮样件",query:sorted,field:key,limit:4)],
                              positions:["3":.init(x:52,y:70)],stacks:[.init(ids:[3,5])],
                              notes:[.init(text:"仅在项目内讨论",x:10,y:30)])
    try p.setCardWorkspace(saved)
    let file = try p.fileData()
    let restored = try readPlan(file)
    check(restored == p && restored.cardWorkspace == saved && restored.tasks[0].priority == "高")
    check(restored.externalCopy.cardWorkspace == nil && restored.externalCopy.tasks[0].owner.isEmpty)
    var deleted = restored
    deleted.deleteTasks([3])
    check(deleted.cardWorkspace?.positions.isEmpty == true && deleted.cardWorkspace?.stacks.isEmpty == true)
    check(deleted.cardWorkspace?.views.first?.query.order == [7,5])
    rejects { try CardWorkspace(stacks:[.init(ids:[1,2]),.init(ids:[2,3])]).validate() }
    rejects { try CardWorkspace(positions:["2":.init(x:-1,y:1)]).validate() }

    // Round-trip real desktop payloads with an isolated in-memory document
    // token. Opening the picker or sorting a board must never edit that token.
    func request(_ action:String,_ args:SheetJSON) throws -> SheetJSON {
        var query = args
        query["action"] = action
        return try JSONSerialization.jsonObject(with:desktopResponse(query)) as! SheetJSON
    }
    let reply = try request("preview",["plan":object(restored)])
    let token = reply["token"] as! String
    let rows = reply["tasks"] as! [SheetJSON]
    check(rows[0]["priority"] as? String == "高" && rows[4]["cardStatus"] as? String == "review")
    let choices = try request("cardChoices",["token":token,"id":3])
    check((choices["owners"] as! [SheetJSON]).map { $0["name"] as! String } == candidates.map(\.name))
    check(choices["token"] == nil && choices["tasks"] == nil)
    let view:SheetJSON = ["group":"owner","rules":[["key":"status","value":"待办"]],"sort":[["key":"due"]]]
    let board = try request("cardBoard",["token":token,"view":view])
    check(board["ids"] as? [Int] == [2,1,3] && board["plan"] == nil)
    check((board["columns"] as! [SheetJSON]).first { $0["key"] as? String == "周航" }?["ids"] as? [Int] == [2,1])
    let move = try request("cardMove",["token":token,"group":"owner","id":1,"from":"周航","to":"陈嘉"])
    check(move["fields"] as? Fields == ["owner":"林然、陈嘉"])
    let cleared = try request("cardWorkspace",["token":token,"workspace":object(CardWorkspace())])
    check((cleared["plan"] as! SheetJSON)["cardWorkspace"] == nil)
    let reset = try request("cardWorkspace",["token":cleared["token"]!,"workspace":object(saved)])
    check(try readPlan(JSONSerialization.data(withJSONObject:reset["plan"]!)) == p)
    let share = try request("sharePreview",["token":token])
    let external = try readPlan(JSONSerialization.data(withJSONObject:share["plan"]!))
    check(external == restored.externalCopy && external.cardWorkspace == nil)
    check(external.tasks.allSatisfy { $0.priority == nil && $0.owner.isEmpty && $0.note.isEmpty && $0.blocked == nil })
    check((share["tasks"] as! [SheetJSON]).allSatisfy { $0["priority"] == nil && $0["blocked"] == nil })
    check(cachedPlan(token) == p)
    print("工作台 · 负责人推荐、多人移列、筛选排序、业务字段、交期、叠放、共享视图及桌面协议通过")
    try testCardProposals(restored)
    try testCardPaste(restored)
    try testCardCompatibility(restored)
}

private func testCardCompatibility(_ plan:Plan) throws {
    let start = try Day("2026-12-14")
    var legacy = Plan(name:"旧瀑布",start:start,nextId:2,tasks:[Task(id:1,title:"核对",start:start-7)])
    let before = try Schedule(legacy)
    try legacy.change("update",id:1,fields:["due":"2026-12-29","priority":"高"])
    check(legacy.version == 4 && legacy.tasks[0].legacyStart == start-7)
    check(try Schedule(legacy).dates == before.dates)
    check(try readPlan(legacy.fileData()) == legacy)
    var first = Plan(name:"未设交期",start:start,nextId:2,tasks:[Task(id:1,title:"复测")])
    try first.change("update",id:1,fields:["priority":"中"])
    try first.setCardWorkspace(CardWorkspace(positions:["1":.init(x:10,y:20)]))
    check(first.version == 1 && !first.agile)
    check(try readPlan(first.fileData()) == first)
    let sheet = try ImportSheet.delimited("任务名称\t负责人\n新增\t方舟",name:"追加",separator:"\t")
    let append = try ImportPreview(sheet,appending:plan).plan
    check(append.cardWorkspace == plan.cardWorkspace && append.tasks.prefix(plan.tasks.count).elementsEqual(plan.tasks))

    // Both authors provisionally add #8. The local block is renumbered to
    // #9 and #10, including references in positions, stacks and manual order.
    var mine = plan, other = plan
    try mine.change("add",fields:["title":"本地一"])
    try mine.change("add",fields:["title":"本地二"])
    try other.change("add",fields:["title":"对方"])
    mine.cardWorkspace!.positions["8"] = .init(x:100,y:20)
    mine.cardWorkspace!.positions["9"] = .init(x:200,y:20)
    mine.cardWorkspace!.stacks.append(.init(ids:[8,9]))
    mine.cardWorkspace!.views[0].query.order.append(contentsOf:[8,9])
    other.cardWorkspace!.positions["8"] = .init(x:300,y:20)
    other.cardWorkspace!.notes.append(.init(text:"追加说明",x:12,y:34))
    let merged = try ConcurrentPlan(base:plan,local:mine,disk:other)
    let workspace = merged.plan.cardWorkspace!
    check(merged.conflicts.isEmpty && merged.plan.tasks.suffix(3).map(\.id) == [8,9,10])
    check(["8","9","10"].map { workspace.positions[$0]?.x } == [300,100,200])
    check(workspace.stacks.last?.ids == [9,10] && workspace.views[0].query.order.suffix(2) == [9,10])
    check(workspace.notes == other.cardWorkspace?.notes)
    check(try readPlan(merged.plan.fileData()) == merged.plan)
    mine = plan; other = plan
    mine.cardWorkspace!.positions["3"] = .init(x:100,y:40)
    try mine.change("update",id:1,fields:["priority":"低"])
    other.deleteTasks([3])
    try other.change("update",id:1,fields:["owner":"方舟"])
    let reconciled = try ConcurrentPlan(base:plan,local:mine,disk:other)
    check(reconciled.conflicts.isEmpty && reconciled.plan.cardWorkspace == other.cardWorkspace)
    check(reconciled.plan.tasks[0].priority == "低" && reconciled.plan.tasks[0].owner == "方舟")
    try other.change("update",id:1,fields:["priority":"中"])
    let conflict = try ConcurrentPlan(base:plan,local:mine,disk:other,preferLocal:false)
    check(conflict.conflicts.first?.contains("优先级") == true && conflict.plan.tasks[0].priority == "中")

    // Feed a synthetic remote edit through the existing feedback protocol.
    var rows = FeishuOutline(plan,try Schedule(plan)).tasks
    let binding = FeishuBinding(book:"https://example.feishu.cn/sheets/Test",sheetID:"test",name:"测试",
        count:plan.tasks.count,digest:try FeishuTable.fingerprint(rows),synced:Date(),accountDigest:Data([1]))
    rows[1][2] = "方舟"
    let feedback = try FeishuFeedback(rows,binding:binding,base:plan,current:plan).plan
    check(feedback.tasks[0].owner == "方舟" && feedback.tasks[0].priority == plan.tasks[0].priority)
    check(feedback.cardWorkspace == plan.cardWorkspace)
    print("工作台 · 旧瀑布交期迁移、并发新增改号、删除清理、导入与飞书回填通过")
}

private func testCardPaste(_ plan:Plan) throws {
    let plain = "准备样件\r\n安排评审\r\n"
    let mapping = try plan.cardPasteMapping(plain)
    check(!mapping.header && mapping.columns == ["title"] && mapping.count == 2)
    check(try plan.cardPasteMapping(plain,preferred:"phase").columns == ["phase"])
    let names = try plan.cardPaste(plain,defaults:["phase":"第三轮"])
    let added = try plan.applying(names.edits).plan
    check(added.tasks.suffix(2).map(\.title) == ["准备样件","安排评审"])
    check(added.tasks.suffix(2).allSatisfy { $0.phase == "第三轮" && $0.unscheduled == true })
    check(names.rows.map(\.id) == [8,9] && added.cardWorkspace == plan.cardWorkspace)
    let text = "任务名称\t负责人\t进度\t优先级\t交期\t样件状态\t备注\t来源\n" +
        "复测\t周航、林然\t42%\t高\t2027/1/6\t到样\t\"单元格内\n换行\"\t来源一\n" +
        "评审\t陈嘉\t\t中\t2027-01-09\t在途\t待确认\t来源二"
    let auto = try plan.cardPasteMapping(text)
    check(auto.header && auto.count == 3)
    check(auto.columns == ["title","owner","progress","priority","due","field-trial","note",""])
    let preview = try plan.cardPaste(text,defaults:["status":"未开始","phase":"第三轮"])
    let written = try plan.applying(preview.edits).plan
    let a = written.tasks[7], b = written.tasks[8]
    check(a.owner == "周航、林然" && a.progress == 42 && a.status == "进行中")
    check(a.note == "单元格内\n换行" && a.due?.description == "2027-01-06")
    check(a.values?["field-trial"] == ["arrived"] && a.priority == "高" && a.unscheduled == true)
    check(b.status == "未开始" && b.phase == "第三轮" && preview.rows[0].detail.contains("到样"))
    let status = try plan.cardPaste("任务描述\t进度\n复核\t进行中")
    check(status.edits.first?.fields["status"] == "进行中")
    let dates = try plan.cardPaste("负责人\t优先级\t目标交期\n林然、周航\t低\t2027-01-08\n许明\t高\t2027-01-05",ids:[3,2])
    check(dates.edits.map(\.id)==[3,2] && dates.edits.map { $0.fields["due"] }==["2027-01-08","2027-01-05"])
    check(dates.proposed.plan.tasks[2].due?.description=="2027-01-08" && dates.proposed.plan.tasks[2].unscheduled == true)
    let sorted = try plan.cardPaste("A\t忽略\nB\t忽略",ids:[3,1],columns:["owner",""],header:false)
    check(sorted.rows.map(\.id) == [3,1] && sorted.rows[0].detail.contains("→ A"))
    let changes = try plan.applying(sorted.edits).plan
    check(changes.tasks[0].owner == "B" && changes.tasks[2].owner == "A")
    check(try plan.cardPaste("高",ids:[4,3],columns:["priority"]).rows.map(\.id) == [4,3])
    let blanks = try plan.cardPaste("A\n\nB\n",ids:[3,2,1],columns:["owner"])
    check(blanks.edits.map(\.id) == [3,1])
    let last = try plan.cardPaste("\nC\n",ids:[3,1],columns:["owner"])
    check(last.edits.map(\.id) == [1])
    rejects { _ = try plan.cardPaste("A\nB",ids:[1,2,3]) }
    rejects { _ = try plan.cardPaste("A\tB",ids:[1],columns:["title","title"]) }
    rejects { _ = try plan.cardPaste("A\nB",ids:[2,2]) }
    rejects { _ = try plan.cardPaste("A\tB",columns:["","owner"]) }
    rejects { _ = try plan.cardPaste("标题\t交期\n复核\t2027/1/2\n评审\t2027/2/30") }
    rejects { _ = try plan.cardPaste("标题\t状态\t进度\n冲突\t未开始\t70%") }
    rejects { _ = try plan.cardPaste("低\n异常",ids:[1,2],columns:["priority"]) }
    var finished = plan
    try finished.change("update",id:6,fields:["actual":"2026-12-21"])
    let reopening = try finished.cardPaste("进行中",ids:[6],columns:["status"])
    check(reopening.reopen == [6] && reopening.edits[0].fields["actual"] == "auto")
    check(reopening.rows[0].detail.contains("2026-12-21 → 清空"))
    check(finished.tasks[5].actual?.description == "2026-12-21")
    let untouched = try finished.cardPaste("新负责人",ids:[6],columns:["owner"])
    check(untouched.reopen.isEmpty && untouched.edits[0].fields["actual"] == nil)
    let token = rememberTextEdit(plan,try Schedule(plan).end)
    let src:SheetJSON = ["action":"cardPasteMapping","token":token,"text":text]
    let response = try JSONSerialization.jsonObject(with:desktopResponse(src)) as! SheetJSON
    check(response["columns"] as? [String] == auto.columns)
    let req:SheetJSON = ["action":"cardPaste","token":token,"text":"高","ids":[4,3],"columns":["priority"],"header":false]
    let reply = try JSONSerialization.jsonObject(with:desktopResponse(req)) as! SheetJSON
    check((reply["edits"] as! [SheetJSON]).compactMap { $0["id"] as? Int } == [4,3])
    check(reply["plan"] == nil && cachedPlan(token) == plan)
    print("工作台 · 多行粘贴、表头、选中顺序、空行定位、预览、重开确认与整批拒绝通过")
}

private func testCardProposals(_ plan:Plan) throws {
    let previous = try Schedule(plan)
    let inputs = plan.tasks[3].inputs
    check(Set(inputs.keys) == Set(ProposalScope.fields))
    for key in ProposalScope.fields {
        let scope = try ProposalScope(ids:[4],columns:[key],allowInsert:false,outline:previous.outline)
        let context = try scope.context(plan,previous)
        check(JSONSerialization.isValidJSONObject(context))
        let row = (context["tasks"] as! [SheetJSON]).first!
        check(row["priority"] as? String == "低" && row["blocked"] as? String == "等到样" && row["note"] == nil)
    }
    func suggestion(_ raw:String,_ keys:Set<String>,insert:Bool = false) throws -> Proposal {
        let scope = try ProposalScope(ids:[4],columns:keys,allowInsert:insert,outline:previous.outline)
        return try Proposal(data:Data(raw.utf8),plan:plan,scope:scope)
    }
    let finish = #"[{"op":"update","id":4,"progress":100}]"#
    rejects { _ = try suggestion(finish,["progress"]).evaluate([0]) }
    rejects { _ = try suggestion(#"[{"op":"update","id":4,"actual":"2026-12-30"}]"#,["actual","progress"]).evaluate([0]) }
    rejects { _ = try suggestion(#"[{"op":"update","id":4,"status":"待办"}]"#,["status"]) }
    rejects { _ = try suggestion(#"[{"op":"update","id":5,"priority":"中"}]"#,["priority"]) }
    rejects { _ = try suggestion(#"[{"op":"update","id":4,"priority":"急"}]"#,["priority"]).evaluate([0]) }
    rejects { _ = try suggestion(#"[{"op":"update","id":4,"due":"2026-02-30"}]"#,["due"]).evaluate([0]) }
    let completed = try suggestion(finish,["progress","blocked"]).evaluate([0])
    check(completed.tasks[3].progress == 100 && completed.tasks[3].blocked == nil)
    let finishReplay = try ReplayTransition(plan,completed)
    check(finishReplay.items.first?.fields.contains { $0.name == "受阻" && $0.before == "等到样" && $0.after.isEmpty } == true)
    let legacy = try suggestion(#"[{"op":"update","id":4,"duration":"2"}]"#,["duration"]).evaluate([0])
    check(legacy.tasks[3].duration == 2 && legacy.tasks[3].blocked == "等到样")

    let raw = #"""
    {"groups":[{"name":"安排试用","operations":[{"op":"update","id":4,"priority":"高","due":"2026-12-30","blocked":""}]},
               {"name":"增加复测","operations":[{"op":"insert","after":4,"title":"补测","priority":"中","due":"2026-12-31","blocked":"等样件"}]}]}
    """#
    let keys:Set<String> = ["title","priority","due","blocked"]
    rejects { _ = try suggestion(raw,keys.subtracting(["due"]),insert:true) }
    let proposal = try suggestion(raw,keys,insert:true)
    check(try proposal.evaluate([]) == plan)
    let revised = try proposal.evaluate([0]), current = try Schedule(revised)
    check(current.dates == previous.dates && current.pending == previous.pending)
    check(revised.tasks[3].priority == "高" && revised.tasks[3].blocked == nil && revised.tasks[3].due?.description == "2026-12-30")
    let changed:Set<String> = ["受阻","优先级","目标日"]
    check(try Set(revised.meetingSummary(since:plan).map { $0[0] }) == changed)
    let both = try proposal.evaluate([0,1])
    let impact = try Impact(plan,both,after:Schedule(both),before:previous)
    let replay = try ReplayTransition(plan,both)
    for id in [4,plan.nextId] {
        check(changed.isSubset(of:impact.changes.filter { $0.id == id }.map(\.field)))
        check(changed.isSubset(of:replay.items.first { $0.id == id }!.fields.map(\.name)))
    }
    let clear = try suggestion(#"[{"op":"update","id":4,"priority":"","blocked":"","due":""}]"#,keys).evaluate([0])
    check(clear.tasks[3].priority == nil && clear.tasks[3].blocked == nil && clear.tasks[3].due == nil)

    var args:SheetJSON = ["action":"aiPreview","plan":try object(plan),"ids":[4],"columns":["progress"],"json":finish]
    rejects { _ = try desktopResponse(args) }
    args["columns"] = ["progress","blocked"]
    let result = try JSONSerialization.jsonObject(with:desktopResponse(args)) as! SheetJSON
    check((result["marks"] as! [SheetJSON]).contains { $0["id"] as? Int == 4 && $0["swatch"] as? String == "done" })
    check((result["changes"] as! [SheetJSON]).contains { $0["field"] as? String == "受阻" && $0["after"] as? String == "" })
    let root = Library.root.appendingPathComponent(UUID().uuidString)
    let file = root.appendingPathComponent("工作台.aproj")
    defer { try? FileManager.default.removeItem(at:root) }
    let library = try Library(at:root)
    let data = try library.save(plan,end:previous.end,to:file,source:"测试",summary:"初始工作台")
    try library.save(revised,end:current.end,to:file,expected:data,source:"CLI · review",summary:"安排试用",forceVersion:true)
    check(try readPlan(Data(contentsOf:file)) == revised)
    check(try library.version(1,of:file) == plan)
    check(try library.version(2,of:file) == revised)
    print("工作台 · AI 分组授权、自动清空受阻预览、新增卡片、回放与文件历史通过")
}
