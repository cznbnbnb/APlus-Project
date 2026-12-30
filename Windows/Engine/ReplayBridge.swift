import Foundation

func replayMark(_ item:ReplayItem) -> SheetJSON {
    var data:SheetJSON = ["name":item.name,"action":item.action.rawValue,"swatch":item.action.swatch]
    data["id"] = item.id
    data["markOrder"] = ReplayAction.displayOrder.firstIndex(of:item.action)
    data["oldRow"] = item.oldRow
    return data
}

// The WPF transport only serializes the common replay model. The chart never
// reads the current plan when it is displaying a historical step.
func workspaceHistory(_ action:String,_ req:SheetJSON,_ file:URL,_ lib:Library) throws -> SheetJSON? {
    func field(_ value:ReplayField) -> SheetJSON {
        ["name":value.name,"before":value.before,"after":value.after,"changed":value.changed]
    }
    func row(_ item:ReplayItem) -> SheetJSON {
        var data = replayMark(item)
        data["detail"] = item.brief
        data["milestone"] = item.milestone
        data["location"] = item.location
        data["timeChange"] = item.timeChange
        data["direction"] = item.direction
        data["dates"] = item.dates.map(field)
        data["fields"] = item.fields.map(field)
        data["row"] = item.row
        data["newRow"] = item.newRow
        return data
    }
    func delta(_ t:ReplayTransition) -> SheetJSON {
        ["ok":true,"summary":t.summary,"delivery":t.delivery,"items":t.items.map(row)]
    }
    let n = req["number"] as? Int
    switch action {
    case "visit":
        let bytes = try Data(contentsOf:file)
        guard req["revision"] as? String == bytes.projectRevision else { return ["ok":true,"recorded":false] }
        try lib.visit(file,displaying:bytes)
        return ["ok":true,"recorded":true]
    case "seen":
        if let n { try lib.readReplay(file,through:n) }
        return ["ok":true]
    case "compare":
        guard let a = req["old"] as? Int,let b = n,a<b else { throw Issue("请选两个不同的历史版本。") }
        let old = try lib.scheduledVersion(a,of:file),new = try lib.scheduledVersion(b,of:file)
        return delta(try ReplayTransition(old.plan,new.plan,before:old.schedule,after:new.schedule))
    case "replayTimeline":
        let timeline = try lib.replayTimeline(file)
        var data:SheetJSON = ["ok":true,"versions":timeline.versions.map { entry -> SheetJSON in
            var record = entry.object
            record["author"] = entry.author
            return record
        }]
        data["previous"] = timeline.previous
        data["current"] = timeline.current
        if let automatic = timeline.automatic() {
            data["from"] = automatic.first-1
            data["to"] = automatic.last
        }
        return data
    case "replay":
        let notice:ReplayNotice
        if let from = req["from"] as? Int,let to = req["to"] as? Int {
            let timeline = try lib.replayTimeline(file)
            let ai = req["onlyAI"] as? Bool ?? true
            try require(from >= 1 && from < to && to <= (timeline.versions.last?.number ?? 0),"请选择从旧到新的两个不同版本。")
            guard let selected = timeline.interval(from:from,to:to,onlyAI:ai) else {
                throw Issue("区间内没有 AI 修改。请改选全部来源或调整区间。")
            }
            notice = selected
        } else if let n {
            notice = ReplayNotice(first:n,last:n,seen:2,source:"历史",scope:.all,rangeName:"单次修改")
        } else if req["event"] as? Bool == true,let event = try lib.replayNotice(file) {
            // The editor already has the earlier marks. Don't load all unread
            // snapshots again for each incoming change on a card workspace.
            if let since = req["since"] as? Int,since>=event.first,since<event.last {
                notice = ReplayNotice(first:since+1,last:event.last,seen:event.seen,source:event.source)
            } else { notice = event }
        } else {
            let timeline = try lib.replayTimeline(file)
            let event = try lib.replayNotice(file)
            let announced = req["announced"] as? Bool == true ? event:nil
            guard let entry = timeline.automatic(announced) ?? (timeline.previous == nil ? event:nil) else {
                return ["ok":true,"chooseRange":true]
            }
            notice = entry
        }
        let report = try ReplayReport(file:file,notice:notice,library:lib)
        var result:SheetJSON = ["ok":true,"actor":report.actor,"first":notice.first,"last":notice.last,
            "range":notice.rangeName,"onlyAI":notice.scope == .ai,"interleaved":report.interleaved,
            "path":report.milestonePath.map(row)]
        if report.interleaved {
            result["summary"] = "\(report.versions.count) 次 AI 修改 · 已跳过其他来源"
            result["delivery"] = "逐次对比各次修改前后"
        } else {
            result["summary"] = report.net.summary
            result["delivery"] = report.net.delivery
        }
        result["items"] = report.changes.map(row)
        result["steps"] = zip(report.versions,report.steps).map { (version,items) -> SheetJSON in
            var data = version.revision.object
            data["items"] = items.map(row)
            data["author"] = version.revision.author
            return data
        }
        return result
    default:return nil
    }
}
