import Foundation

func workspaceAction(_ action:String,_ req:SheetJSON,_ plan:inout Plan,_ body:inout SheetJSON) throws ->SheetJSON? {
    func decoded<T:Decodable>(_ key:String) throws ->T {
        guard let data=req[key] as? SheetJSON else {throw Issue("缺少设置。")}
        return try JSONDecoder().decode(T.self,from:JSONSerialization.data(withJSONObject:data))
    }
    switch action {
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
        let pack:TaskPackage=try decoded("package")
        let slot=try plan.insertionSlot(req["at"] as? Fields ?? [:])
        body["ids"]=try pack.insert(into:&plan,at:slot,preservePhases:req["keep"] as? Bool == true)
    case "splice":
        if let id=req["id"] as? Int,let a=req["from"] as? Int,let b=req["to"] as? Int {try plan.splice(id,from:a,to:b)}
    default:break
    }
    return nil
}

func workspaceHistory(_ action:String,_ req:SheetJSON,_ file:URL,_ lib:Library) throws ->SheetJSON? {
    func row(_ item:ReplayItem) -> SheetJSON {
        var v:SheetJSON=["name":item.name,"detail":item.detail,"action":item.action.rawValue,"milestone":item.milestone,"location":item.location]
        v["id"]=item.id;v["row"]=item.row;v["oldRow"]=item.oldRow;v["newRow"]=item.newRow
        return v
    }
    func delta(_ t:ReplayTransition) ->SheetJSON {
        ["ok":true,"summary":t.summary,"delivery":t.delivery,"items":t.items.map(row)]
    }
    let n=req["number"] as? Int
    switch action {
    case "seen":
        if let n {try lib.readReplay(file,through:n)}
        return ["ok":true]
    case "compare":
        guard let a=req["old"] as? Int,let b=n,a<b else {throw Issue("请选两个不同的历史版本。")}
        let old=try lib.scheduledVersion(a,of:file),new=try lib.scheduledVersion(b,of:file)
        return delta(try ReplayTransition(old.plan,new.plan,before:old.schedule,after:new.schedule))
    case "replay":
        let notice:ReplayNotice
        if let n {
            notice=ReplayNotice(first:n,last:n,seen:1,source:"历史")
        } else if let entry=try lib.replayNotice(file) {notice=entry}
        else {throw Issue("暂无外部修改记录。")}
        let report=try ReplayReport(file:file,notice:notice,library:lib)
        var result=delta(report.net)
        result["actor"]=report.actor;result["last"]=notice.last
        result["path"]=report.milestonePath.map(row)
        result["steps"]=zip(report.versions,report.steps).map { (version,items) ->SheetJSON in
            var data=version.revision.object;data["items"]=items.map(row);return data
        }
        return result
    default:return nil
    }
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
