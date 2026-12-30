import Foundation

func workspaceAction(_ action:String,_ req:SheetJSON,_ plan:inout Plan,_ body:inout SheetJSON) throws ->SheetJSON? {
    func decoded<T:Decodable>(_ key:String) throws ->T {
        guard let data=req[key] as? SheetJSON else {throw Issue("缺少设置。")}
        return try JSONDecoder().decode(T.self,from:JSONSerialization.data(withJSONObject:data))
    }
    switch action {
    case "cardPasteMapping","cardPaste":
        guard let text = req["text"] as? String else { throw Issue("请先复制要粘贴的内容。") }
        if action == "cardPasteMapping" {
            let mapping = try plan.cardPasteMapping(text,preferred:req["preferred"] as? String ?? "title")
            var reply = try object(mapping) as! SheetJSON
            reply["ok"] = true
            return reply
        }
        let preview = try plan.cardPaste(text,ids:req["ids"] as? [Int] ?? [],columns:req["columns"] as? [String],
                                         header:req["header"] as? Bool,defaults:req["defaults"] as? Fields ?? [:])
        let edits = preview.edits.map { edit -> SheetJSON in
            var row:SheetJSON = ["op":edit.op,"fields":edit.fields]
            row["id"] = edit.id
            return row
        }
        return ["ok":true,"edits":edits,"rows":try object(preview.rows),"summary":preview.summary,"reopen":preview.reopen]
    case "cardChoices","cardMove":
        let id=req["id"] as? Int ?? 0
        let task:Task? = id == 0 ? nil:try plan.tasks[plan.index(id)]
        if action == "cardChoices" {
            return ["ok":true,"owners":try object(plan.cardOwners(for:task)),"phases":plan.cardPhases(for:task)]
        }
        guard let group=req["group"] as? String,let to=req["to"] as? String else { throw Issue("请指定分列字段和目标列。") }
        let changes=try plan.cardMove(task,group:group,from:req["from"] as? String ?? "",to:to)
        return ["ok":true,"fields":changes]
    case "cardBoard":
        let view:CardQuery = req["view"] == nil ? CardQuery():try decoded("view")
        try view.validate()
        let board=plan.cardBoard(view)
        return ["ok":true,"ids":board.ids,"columns":try object(board.columns)]
    case "cardColumns":
        return ["ok":true,"columns":try object(plan.cardColumns(req["group"] as? String ?? "status"))]
    case "cardLayout":
        guard let columns = req["columns"] as? Int,(1...20000).contains(columns) else { throw Issue("自由板列数无效。") }
        let layout = CardLayout(plan,columns:columns)
        if let action = req["operation"] as? String {
            guard let op = CardLayout.Operation(rawValue:action),let ids = req["ids"] as? [Int],
                  let visible = req["visible"] as? [Int] else { throw Issue("请指定自由板操作及可见范围。") }
            let point:CardWorkspace.Position? = req["point"] == nil ? nil:try decoded("point")
            let edited = try layout.applying(op,ids:ids,visible:Set(visible),to:req["target"] as? Int,point:point)
            return ["ok":true,"workspace":try object(edited)]
        }
        var changes = [String:CardWorkspace.Position]()
        let grid = CardLayout.Placement(columns)
        for (i,t) in plan.tasks.enumerated() where layout.points[t.id] != grid.tile(i) {
            changes[String(t.id)] = layout.points[t.id]
        }
        return ["ok":true,"points":try object(changes)]
    case "cardWorkspace":
        try plan.setCardWorkspace(decoded("workspace"))
    case "localLayout":
        // Only return display settings. Never cache a modified project under its document token.
        plan.layout = try decoded("layout")
        for fields in req["changes"] as? [Fields] ?? [] {
            try plan.change("layout",fields:fields)
        }
        try plan.layout?.validate()
        var reply:SheetJSON = ["ok":true]
        try plan.reportLayout(in:&reply)
        return reply
    case "phaseGroup":
        let outline=try TaskOutline(plan.tasks)
        let block=outline.block(Set(req["ids"] as? [Int] ?? []),bridging:req["hideDone"] as? Bool == true ? outline.completedBranches:[])
        try require(!block.roots.isEmpty && block.roots.allSatisfy {plan.tasks[$0].parentId == nil},"请选择顶层任务来调整阶段，子任务随父任务一起移动。")
        let name=(req["name"] as? String)?.clean
        for i in block.indices {
            var path=plan.tasks[i].phases
            if let name {path.append(name)} else if !path.isEmpty {path.removeLast()}
            plan.tasks[i].phase=path.joined(separator:" / ")
        }
    case "sharePreview":
        let clean=plan.externalCopy
        return try present(clean,Schedule(clean))
    case "analysis":
        let schedule=try Schedule(plan)
        switch req["report"] as? String {
        case "week":
            let owner=req["owner"] as? String ?? ""
            return ["ok":true,"text":try schedule.weekText(owner:owner,on:.today,calendar:plan.calendar)]
        case "baseline":
            guard let base=plan.baseline else {throw Issue("请先设置基线。")}
            return ["ok":true,"rows":base.variances(plan,schedule).map(\.object),"days":schedule.end-base.end]
        case "compression":
            let earlier=schedule.workdays.last(where:{$0<schedule.end}) ?? schedule.end
            let rows=try schedule.compressionCandidates().map { t -> SheetJSON in
                var end=earlier
                if schedule.mixed,let index=schedule.outline.index[t.id] {
                    var copy=plan
                    copy.tasks[index].duration -= 1
                    end=try Schedule(copy).end
                }
                return ["id":t.id,"duration":t.duration-1,"end":end.description]
            }
            return ["ok":true,"rows":rows]
        case "sources":
            let rows=plan.tasks.map { t -> SheetJSON in
                let old=t.legacyStart ?? (plan.version<4 && (t.start ?? plan.start)<plan.start ? t.start:nil)
                let waits=t.links.filter{$0.lag>0}.map { link -> SheetJSON in
                    ["id":link.id,"key":"\(link.id)\(link.type)","type":String(describing:link.type),
                     "lag":link.lag,"buffer":link.bufferUntil != nil]
                }
                var row:SheetJSON=["id":t.id,"fixed":t.fixed != nil,"linked":!t.links.isEmpty,"waits":waits]
                row["earliest"]=t.start?.description
                row["legacy"]=old?.description
                return row
            }
            return ["ok":true,"rows":rows]
        default:throw Issue("未知的分析项目。")
        }
    case "aiContext","aiPreview":
        let schedule=try Schedule(plan)
        let scope=try ProposalScope(ids:Set(req["ids"] as? [Int] ?? []),
            columns:Set(req["columns"] as? [String] ?? []),allowInsert:req["insert"] as? Bool ?? false,outline:schedule.outline)
        if action=="aiContext" {return ["ok":true,"context":try scope.context(plan,schedule)]}
        guard let raw=req["json"] as? String else {throw Issue("请提供 JSON 建议。")}
        let proposal=try Proposal(data:Data(raw.utf8),plan:plan,scope:scope)
        let selected=Set(req["groups"] as? [Int] ?? Array(proposal.groups.indices))
        let candidate=try proposal.evaluate(selected)
        let result=try Schedule(candidate)
        let transition=try ReplayTransition(plan,candidate,before:schedule,after:result)
        let impact=transition.impact
        body["groups"]=proposal.groups.enumerated().map { i,g -> SheetJSON in
            ["index":i,"name":g.name,"operations":g.operations.count]
        }
        body["impact"]=try impact.object()
        body["changes"]=impact.changes.map(\.object)
        body["marks"]=transition.items.map(replayMark)
        try renderPayload(candidate,result,&body)
        return body
    case "schema":
        try plan.configureFields(decoded("fields"))
        if let key=req["show"] as? String,let col=Column(rawValue:key) {
            var layout=plan.layout ?? PlanLayout()
            if !layout.tableColumns.contains(col) {layout.tableColumns.append(col)}
            if !layout.ganttColumns.contains(col) {layout.ganttColumns.append(col)}
            plan.layout=layout
        }
    case "edition":
        plan.enableFlexibleDates(); plan.version=5
        plan.edition=try decoded("edition")
    case "package":
        let pack=try TaskPackage(TaskOutline(plan.tasks),ids:Set(req["ids"] as? [Int] ?? []),name:req["name"] as? String ?? "任务组",template:req["template"] as? Bool == true,exact:req["exact"] as? Bool == true,fields:plan.fields)
        return ["ok":true,"package":try object(pack)]
    case "reuse":
        var pack:TaskPackage=try decoded("package")
        if req["template"] as? Bool==true {pack.prepareTemplate()}
        let slot=try plan.insertionSlot(req["at"] as? Fields ?? [:])
        body["ids"]=try pack.insert(into:&plan,at:slot,preservePhases:req["keep"] as? Bool == true)
    case "splice":
        if let id=req["id"] as? Int,let a=req["from"] as? Int,let b=req["to"] as? Int {try plan.splice(id,from:a,to:b)}
    default:break
    }
    return nil
}

// One short-lived process per publish. UI answers stay on the private stdin pipe.
func desktopCloud(_ args:[String]) throws {
    guard args.count>1 else {throw Issue("缺少项目。")}
    let client=FeishuClient()
    var sync=FeishuSync(call:client.call)
    func answer(_ message:SheetJSON)-> SheetJSON? {
        printJSON(message)
        guard let line=readLine(),let obj=try? JSONSerialization.jsonObject(with:Data(line.utf8)) as? SheetJSON,obj["ok"] as? Bool == true else{return nil}
        return obj
    }
    sync.progress={printJSON(["step":$0])}
    sync.confirmTable={title,detail in answer(["ask":"table","title":title,"detail":detail]) != nil}
    sync.confirmPendingOwners={
        guard let choice=answer(["ask":"contacts"]) else {
            throw Issue("已取消同步，云表未改动。",code:"feishu_cancelled")
        }
        return choice["pending"] as? Bool == true
    }
    sync.confirmTitle={a,b in answer(["ask":"title","old":a,"new":b]) != nil}
    sync.inspectPeople={ members in
        let rows=members.filter{!$0.value.pending.isEmpty}.map { key,value in
            "#"+key+"   "+value.pending+"   "+(value.reasons?.values.joined(separator:" · ") ?? "")
        }
        return rows.isEmpty || answer(["ask":"confirm","rows":rows]) != nil
    }
    sync.choosePeople={groups in
        let payload:[SheetJSON]=groups.map { g in
            var v:SheetJSON=["name":g.name,"expired":g.expired,"incomplete":g.incomplete]
            v["saved"]=try? g.saved.map(object)
            v["candidates"]=g.candidates.map { ["id":$0.id,"name":$0.name,"department":$0.department,"detail":$0.detail] }
            v["tasks"]=g.tasks.map { ["key":$0.key,"row":$0.row,"title":$0.title] as SheetJSON }
            return v
        }
        guard let selected=answer(["ask":"people","groups":payload])?["choices"] as? SheetJSON else{return nil}
        return try? JSONDecoder().decode(FeishuPeopleChoices.self,from:JSONSerialization.data(withJSONObject:selected))
    }
    do {
        if args[0]=="people" {
            let file=fileURL(args[1]),bytes=try Data(contentsOf:file)
            let (p,s)=try readScheduledPlan(bytes)
            let snapshot=try FeishuSnapshot(file:file,plan:p,schedule:s,bytes:bytes,library:Library())
            guard let user=try client.account(),user.ready,snapshot.binding?.accountDigest==user.digest else{throw FeishuFailure.confirmAccount}
            printJSON(["ok":true,"message":try snapshot.reviewPeople(using:sync)] as SheetJSON)
        } else {
            printJSON(try syncCommand(Array(args.dropFirst()),account:client.account,using:sync,feedbackDigest:args[0]))
        }
    } catch let failure as FeishuFailure {throw failure.commandIssue}
}

func exampleReplay(_ dir:URL) throws ->SheetJSON {
    let db=try Library(at:dir)
    let sample=try db.replayExample(at:dir)
    var data=try workspaceHistory("replay",[:],sample.file,db)!
    var frames=[SheetJSON]()
    for i in 1...sample.notice.last {
        let (plan,s)=try db.scheduledVersion(i,of:sample.file)
        frames.append(try present(plan,s))
    }
    data["frames"]=frames
    return data
}
