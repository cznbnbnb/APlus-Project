import Foundation
#if os(macOS)
import CryptoKit
#endif

func object<T:Encodable>(_ value:T) throws ->Any {
    try JSONSerialization.jsonObject(with:JSONEncoder().encode(value))
}
func present(_ plan:Plan,_ s:Schedule) throws -> SheetJSON {
    let phases = namedPhases(plan,s)
    let rows = try plan.tasks.map { task -> SheetJSON in
        var row = taskJSON(task,s)
        if let summary = s.childPhases[task.id],summary.start != nil { row["childSchedule"] = summary.object }
        if let groups = phases[task.id] { row["groupSummaries"] = try object(groups) }
        return row
    }
    var reply:SheetJSON = ["ok":true,"plan":try object(plan),"tasks":rows,
        "start":s.projectStart.description,"end":s.end.description,"workdays":s.workCount,"forecastEnd":s.forecastEnd.description,
        "style":try object(plan.layout ?? PlanLayout()),
        "holidays":WorkCalendar.cnHolidays.map(\.description),"workdates":WorkCalendar.cnWorkdays.map(\.description)]
    try plan.reportLayout(in:&reply)
    return reply
}
// The pointer can be released before the asynchronous preview arrives. Recheck the
// opposite grip on the actual schedule, including the user's calendar choice and merges.
private func checkChartGrip(_ req:SheetJSON,_ schedule:Schedule) throws {
    guard let edits=req["edits"] as? [SheetJSON],edits.count==1,let edit=edits.first,
          let id=edit["id"] as? Int,let span=schedule.dates[id] else {return}
    let start=edit["holdStart"] as? String,end=edit["holdEnd"] as? String
    if (start != nil && start != span.start.description) || (end != nil && end != span.end.description) {
        throw Issue("排期约束会移动另一端，请先调整前置关系或拖动中间平移")
    }
}
func desktop(_ req:SheetJSON) throws ->SheetJSON {
    let action = req["action"] as? String ?? "load"
    if action=="preferences" { return try PersonalSettings.update(req["settings"] as? Fields ?? [:]) }
    if action=="presets",let kind=LocalPresets(rawValue:req["kind"] as? String ?? "") {
        var presets=try kind.load()
        if let name = req["name"] as? String {
            if let record = req["value"] as? SheetJSON {
                try require(!name.clean.isEmpty && name.count<=80,"名称长度为 1 至 80 个字符。")
                presets[name] = try JSONSerialization.data(withJSONObject:record)
            } else if req["remove"] as? Bool==true { presets[name] = nil }
            else { throw Issue("缺少模板内容。") }
            try kind.save(presets)
            return ["ok":true]
        }
        return ["ok":true,"items":try presets.mapValues { try JSONSerialization.jsonObject(with:$0) }]
    }
    if action=="localViews" {
        if let payload = req["views"] {
            let views = try JSONDecoder().decode(LocalViews.self,from:JSONSerialization.data(withJSONObject:payload))
            try views.save()
            return ["ok":true]
        }
        return ["ok":true,"views":try object(LocalViews.load())]
    }
    if action=="feishuScopes" {
        return ["ok":true,"scopes":FeishuClient.loginScopes(people:req["people"] as? Bool == true)]
    }
    if action == "softwareUpdate" {
        guard let releases = req["releases"] as? String else {
            return ["ok":true,"index":SoftwareUpdate.index,"current":appVersion,"notes":SoftwareUpdate.bundledNotes]
        }
        let result = try SoftwareUpdate.select(Data(releases.utf8),current:appVersion,platform:.windows)
        return ["ok":true,"update":try object(result)]
    }
    let path = (req["file"] as? String ?? "").clean
    let file = path.isEmpty ? nil : fileURL(path)
    let library = try Library()
    let existing=cachedPlan(req["token"] as? String)
    if req["token"] != nil && existing==nil {return ["ok":true,"expired":true]}
    func decode(_ key:String) throws -> Plan {
        if let existing,req[key]==nil {return existing}
        guard let value = req[key] as? SheetJSON else {throw Issue("缺少计划。")}
        return try readPlan(JSONSerialization.data(withJSONObject:value))
    }
    if action=="personalCardViews",let file {
        let personal = PersonalCardViews(project:file)
        if let input = req["views"] as? [SheetJSON] {
            let views = try JSONDecoder().decode([CardPreset].self,from:JSONSerialization.data(withJSONObject:input))
            try CardWorkspace(views:views).validate()
            try personal.save(views)
            return ["ok":true]
        }
        return ["ok":true,"views":try object(personal.load())]
    }
    if action=="importSheet",let file {
        let book=try ImportBook(file,scoreSheets:false)
        guard let name=req["sheet"] as? String,let i=book.sheets.firstIndex(of:name) else {throw Issue("工作表不存在。")}
        var sheet=try book.read(i)
        if let header=req["header"] as? Int {try sheet.detectHeader(header)}
        if let template=req["template"] as? String {try sheet.useTemplate(MappingTemplate.all(),named:template)}
        let examples=sheet.lines.dropFirst((sheet.header ?? -1)+1).prefix(3)
        return ["ok":true,"keys":sheet.keys,"headings":sheet.keys.indices.map{sheet.heading($0)},
                "header":sheet.header.map{sheet.lines[$0].number} ?? 0,"examples":examples.map(\.cells)]
    }
    if action=="historyIndex",let file,let number=req["number"] as? Int {
        let p=try library.version(number,of:file)
        return ["ok":true,"name":p.edition?.name(p.name) ?? p.name,"ids":p.tasks.map(\.id),
                "text":String(decoding:try JSONEncoder().encode(p),as:UTF8.self)]
    }
    if action=="replayDemo" {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:dir)}
        return try exampleReplay(dir)
    }
    if action == "home" {
        return ["ok":true,"projects":try library.projects().map(\.object),"root":Library.root.path]
    }
    if action=="membership",let raw=req["items"] as? [SheetJSON] {
        let section=req["section"] as? Int ?? 0
        let group:ProjectList = section==1 ? .starred:section==3 ? .collection:.recent
        let selected=raw.compactMap { value -> ProjectEntry? in
            guard let path=value["file"] as? String else {return nil}
            let date=(value["opened"] as? String).flatMap {ISO8601DateFormatter().date(from:$0)} ?? Date()
            return ProjectEntry(file:fileURL(path),name:"",count:0,end:"",opened:date,modified:date,pinned:false,exists:true,collection:value["collection"] as? String ?? "")
        }
        try library.changeMembership(group,entries:selected,restore:req["restore"] as? Bool == true)
        return ["ok":true]
    }
#if os(Windows)
    if action=="backup",let file {
        let (count,versions)=try library.importBackup(file)
        return ["ok":true,"count":count,"versions":versions]
    }
#endif
    if action == "logout" {try FeishuClient().logout();return ["ok":true]}
    if let file {
        if let data=try workspaceHistory(action,req,file,library) {return data}
        switch action {
        case "trashed":
            try require(Library.isDraft(file) && !FileManager.default.fileExists(atPath:file.path),"草稿仍在原处。")
            try library.hideTrashedDraft(file);return ["ok":true]
        case "star":try library.setPin(req["value"] as? Bool ?? true,for:file);return ["ok":true]
        case "forget":
            let items = try library.projects().filter{$0.file.path==file.path}
            try library.changeMembership(.recent,entries:items,restore:false);return ["ok":true]
        case "cellHistory":
            guard let id=req["id"] as? Int,let col=Column(rawValue:req["field"] as? String ?? "") else {throw Issue("请先选中一个单元格。")}
            let records=try library.cellRecords(CellKey(id:id,column:col),file:file)
            let info=records.map { row -> SheetJSON in
                var obj=row.version.object;obj["value"]=row.value;return obj
            }
            return ["ok":true,"versions":info]
        case "history":return ["ok":true,"versions":try library.revisions(file).map(\.object)]
        case "snapshot":
            let bytes=try Data(contentsOf:file),p=try readPlan(bytes)
            if let revision = req["revision"] as? String, revision != bytes.projectRevision {throw Issue.staleProject}
            try library.snapshot(p,end:Schedule(p).end,file:file,bytes:bytes,name:req["name"] as? String ?? "",source:req["meeting"] as? Bool == true ? "周会":"Windows")
            return ["ok":true]
        case "unbind":try library.bindFeishu(nil,for:file);return ["ok":true]
        default:break
        }
    }
    var plan:Plan
    var body = SheetJSON()
    var bytes:Data?
    if action == "load" || action == "inspectFile",let file {
        let buffer=try Data(contentsOf:file)
        plan=try readPlan(buffer)
        bytes=buffer
    } else if action=="version",let file,let number=req["number"] as? Int {
        plan=try library.version(number,of:file)
    } else if action=="demo" {
        plan=try ProjectKind.requested(req["projectType"]) == .agile ? Plan.agileSample():Plan.sample()
    } else if action=="new" {
        plan=try Plan.blank(ProjectKind.requested(req["projectType"]),name:"未命名项目")
        plan.enableFlexibleDates();plan.version=5;plan.edition=DeliveryEdition()
    } else { plan=try decode("plan") }
    if let extra=try workspaceAction(action,req,&plan,&body) {return extra}
    if action=="restoreCell",let file,let num=req["number"] as? Int,let id=req["id"] as? Int,let col=Column(rawValue:req["field"] as? String ?? "") {
        let old=try library.version(num,of:file)
        let choices=try plan.restoreOptions(CellKey(id:id,column:col),from:old)
        if let choice=req["index"] as? Int,choices.indices.contains(choice) {
            let source=choices[choice], before=plan
            plan=try plan.restoring(source,from:old)
            let delta=try Impact(before,plan,after:Schedule(plan),before:Schedule(before),direct:[source.id])
            body["changes"]=delta.changes.map(\.object)
            body["directId"]=source.id
        } else {return ["ok":true,"choices":choices.map{"#\($0.id)  "+$0.column.label}]}
    }
    if action=="weekly",let file,let num=req["number"] as? Int {
        return ["ok":true,"rows":try plan.meetingSummary(since:library.version(num,of:file))]
    }
    if action=="taskTool",let ids=req["ids"] as? [Int] {
        switch req["command"] as? String {
        case "chain":try plan.chain(Set(ids))
        case "adjust":try plan.adjustDurations(Set(ids),by:req["by"] as? Int ?? 0)
        case "duplicate":
            var package=try TaskPackage(TaskOutline(plan.tasks),ids:Set(ids),name:"复制任务",template:false,fields:plan.fields)
            package.resetExecution()
            body["detached"]=package.outside
            let slot=try plan.insertionSlot(["after":String(ids.last ?? 0)])
            body["ids"]=try package.insert(into:&plan,at:slot)
        default:throw Issue("未识别的任务操作。")
        }
    }
    let beforeEdit = plan
    if let edits = req["edits"] as? [SheetJSON] {
        let operations = try edits.map { item -> PlanEdit in
            guard let op=item["op"] as? String else {throw Issue("缺少操作。")}
            var fields=item["fields"] as? Fields ?? [:]
            if op=="add",let text=fields["title"],let fast=QuickEntry(text),item["quick"] as? Bool==true {
                fields.merge(fast.fields){_,value in value}
            }
            if op=="update",let id=item["id"] as? Int {
                for key in ["start","end","actual","due"] {
                    if let value=fields[key],!value.isEmpty,!["auto","pending"].contains(value),(try? Day(value))==nil {
                        let s=try Schedule(plan)
                        fields[key]=try plan.calendar.resolveDate(value,from:(key=="end" ? s.dates[id]?.end:s.dates[id]?.start) ?? plan.start).description
                    }
                }
            }
            // As in the Mac bar editor, FF/SF must be evaluated with the new duration.
            // Leave rest days to the existing calendar-choice flow.
            if let end=item["holdEnd"] as? String,let start=fields["start"],
               let a=try? Day(start),let b=try? Day(end),a<=b,
               let id=item["id"] as? Int,let task=plan.tasks.first(where:{$0.id==id}) {
                let cal=task.calendar(plan.calendar)
                if cal.works(a) {
                    fields["end"]=nil
                    fields["duration"]=String(cal.count(from:a,to:b))
                }
            }
            return PlanEdit(op:op,id:item["id"] as? Int,fields:fields,moving:item["ids"] as? [Int])
        }
        let policy=req["nonwork"] as? String
        let update=try plan.applying(operations,references:TaskOutline(plan.tasks),nonwork:policy)
        if action=="save",operations.count==1,operations[0].op=="move-phase",update.plan==plan {
            return ["ok":true,"unchanged":true]
        }
        if !update.requests.isEmpty && policy == nil {
            return ["ok":false,"code":"nonwork","dates":update.requests.map(\.object),"error":"所选日期为休息日"]
        }
        // Keep drag frames out of the document token cache. Only return visible spans.
        if action=="dragPreview" {
            let schedule=try Schedule(update.plan)
            try schedule.validatePhaseEdit(from:Schedule(beforeEdit))
            try checkChartGrip(req,schedule)
            let summaries = (req["parents"] as? [Int] ?? []).compactMap { id -> SheetJSON? in
                guard let summary = schedule.childPhases[id] else { return nil }
                var row:SheetJSON = ["id":id,"phaseSummary":summary.object]
                if summary.start != nil { row["childSchedule"] = summary.object }
                return row
            }
            let spans=(req["visible"] as? [Int] ?? []).compactMap { id -> SheetJSON? in
                guard let span=schedule.dates[id],!schedule.pending.contains(id),!schedule.isPhase(id),
                      let row=schedule.outline.index[id] else {return nil}
                return ["id":id,"start":span.start.description,"end":span.end.description,
                        "duration":update.plan.tasks[row].duration]
            }
            // A phase can contain folded or off-screen rows. Include those in the summary.
            let requested = req["groups"] as? [SheetJSON] ?? []
            let phases = requested.isEmpty ? [:] : namedPhases(update.plan,schedule)
            let groups = requested.compactMap { g -> SheetJSON? in
                guard let key=g["group"] as? String,let id=g["first"] as? Int else { return nil }
                let summary:Schedule.PhaseSummary
                if let depth=g["depth"] as? Int,let group=phases[id]?[depth] {
                    summary=group
                } else if let count=g["count"] as? Int,let start=schedule.outline.index[id],
                          count>0,count<=update.plan.tasks.count-start {
                    summary=schedule.phaseSummary(in:start..<(start+count))
                } else { return nil }
                var row = summary.object
                row["group"]=key
                row["days"]=summary.duration
                return row
            }
            return ["ok":true,"tasks":spans,"groups":groups,"parents":summaries,"nonwork":!update.requests.isEmpty]
        }
        if action=="impact" {
            let impact=try Impact(plan,update.plan,after:Schedule(update.plan),before:Schedule(plan),direct:Set(update.ids))
            body["impact"]=try impact.object()
            body["changes"]=impact.changes.map(\.object)
        }
        plan=update.plan
        body["ids"]=update.ids
    }
    if action=="insights" {
        var result:SheetJSON=["ok":true]
        let schedule=try Schedule(plan)
        try schedule.addInsights(&result,options:req["fields"] as? Fields ?? [:],calendar:plan.calendar)
        if let target=result["deadline"] as? String {
            result["targetWorkday"]=try plan.calendar.shift(Day(target),by:0,backward:true).description
        }
        return result
    }
    if action=="outline" {
        let slot=try plan.insertionSlot(req["fields"] as? Fields ?? [:])
        body["ids"]=try plan.insertOutline(req["text"] as? String ?? "",at:slot)
    }
    var computed:Schedule?
    var delta:(Int,Day)?
    if req["textDelta"] as? Bool == true,existing != nil,req["plan"]==nil,let token=req["token"] as? String,
       let end=cachedEnd(token),let edits=req["edits"] as? [SheetJSON],edits.count==1,
       let id=edits[0]["id"] as? Int,edits[0]["op"] as? String=="update",
       let fields=edits[0]["fields"] as? Fields,fields.count==1,let key=fields.keys.first,["owner","title","note"].contains(key),
       let row=plan.tasks.firstIndex(where:{$0.id==id}) {
        let task=plan.tasks[row]
        if !task.title.clean.isEmpty && task.title.count<=500 && task.owner.count<=200 && task.note.utf16.count<=32000 {
            delta=(row,end)
        }
    }

    if action=="save" {
        var dest=file ?? Library.draftFile()
        var expected:Data?
        if let revision=req["revision"] as? String,!revision.isEmpty {
            let disk=try? Data(contentsOf:dest)
            expected=disk
            if disk?.projectRevision != revision {
                if let disk,let other=try? readPlan(disk),
                   let merge=try? ConcurrentPlan(base:decode("base"),local:plan,disk:other,preferLocal:req["choice"] as? String != "disk") {
                if !merge.conflicts.isEmpty && req["choice"]==nil {
                    return ["ok":false,"code":"conflict","candidate":try object(plan),"error":merge.conflicts.joined(separator:"\n\n"),"revision":disk.projectRevision]
                }
                if let chosenRevision=req["chosenRevision"] as? String,chosenRevision != disk.projectRevision {throw Issue.staleProject}
                plan=merge.plan
                body["merged"]=true
                body["previous"]=try object(other)
                } else {
                    expected=nil; dest=Library.draftFile()
                    body["rescued"]=true
                }
            }
        }
        let moving=(req["moving"] as? String).map(fileURL)
        if let moving {try require(Library.isDraft(moving),"只能转换本机草稿。")}
        if let moving {
            guard let old = req["oldRevision"] as? String, (try? Data(contentsOf:moving))?.projectRevision == old else {throw Issue.staleProject}
        }
        let end:Day
        if let (_,known)=delta,body["merged"]==nil,body["rescued"]==nil {end=known}
        else {delta=nil;let schedule=try Schedule(plan);computed=schedule;end=schedule.end}
        if let computed {
            if req["edits"] != nil { try computed.validatePhaseEdit(from:Schedule(beforeEdit)) }
            try checkChartGrip(req,computed)
        }
        bytes=try library.save(plan,end:end,to:dest,expected:expected,replace:req["replace"] as? Bool == true,
            source:"Windows",summary:req["summary"] as? String ?? "编辑计划",movingFrom:moving)
        if let moving,let original=req["oldRevision"] as? String,let data=try? Data(contentsOf:moving),data.projectRevision==original {
            try? FileManager.default.removeItem(at:moving)
        }
        body["file"]=dest.path
        body["draft"]=Library.isDraft(dest)
    }
    if action=="save",let (i,end)=delta,let bytes {
        let t=plan.tasks[i]
        body["revision"]=bytes.projectRevision
        body["ok"]=true
        body["token"]=rememberTextEdit(plan,end)
        body["delta"]=["id":t.id,"title":t.title,"owner":t.owner,"note":t.note] as SheetJSON
        if let file {
            if let notice=try library.replayNotice(file),notice.seen<2 {
                body["notice"]=["first":notice.first,"last":notice.last,"seen":notice.seen,"actor":notice.actor] as SheetJSON
            }
            if try library.feishu(for:file) != nil {body["dirtyCloud"]=true}
        }
        return body
    }
    let s=try computed ?? Schedule(plan)
    if computed == nil && req["edits"] != nil { try s.validatePhaseEdit(from:Schedule(beforeEdit)) }
    if action=="preview" {try checkChartGrip(req,s)}
    if action=="load",let bytes,let file {
        try library.opened(plan,end:s.end,file:file,bytes:bytes)
        body["file"]=file.path
        body["draft"]=Library.isDraft(file)
    }
    if let bytes {body["revision"]=bytes.projectRevision}
    if let file,action=="load" || action=="save" {
        if let notice=try library.replayNotice(file),notice.seen<2 {
            body["notice"]=["first":notice.first,"last":notice.last,"seen":notice.seen,"actor":notice.actor] as SheetJSON
        }
        if let b=try library.feishu(for:file) {
            body["bound"]=true
            body["boundURL"]=b.link?.absoluteString
            body["dirtyCloud"]=b.sourceDigest != bytes.map { Data(SHA256.hash(data:$0)) } || b.peopleNeedSync==true || b.localTitle.map { $0 != (Library.isDraft(file) ? (plan.edition?.name(plan.name) ?? plan.name):file.deletingPathExtension().lastPathComponent) } == true
        }
    }
    try renderPayload(plan,s,&body)
    return body
}
