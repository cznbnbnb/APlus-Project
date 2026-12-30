import Foundation

extension Revision {
    var author:String {
        if source.hasPrefix("AI · ") { return "AI" }
        if source.hasPrefix("CLI · ") { return "命令行" }
        return source == "文件" ? "外部文件":source
    }
}

// The lower boundary is a snapshot. Its own edit is excluded, exactly like
// comparing V3 with V7 in History. Persist version numbers, not rounded dates.
struct ReplayTimeline {
    let versions:[Revision]  // oldest first
    let previous:Int?
    let current:Int?

    func interval(from start:Int,to end:Int,onlyAI:Bool,name:String = "自选区间") -> ReplayNotice? {
        guard start<end,let last = versions.last(where:{
            $0.number>start && $0.number<=end && (!onlyAI || $0.source.hasPrefix("AI · "))
        }) else { return nil }
        return ReplayNotice(first:start+1,last:end,seen:2,source:last.source,scope:onlyAI ? .ai:.all,rangeName:name)
    }
    var betweenVisits:ReplayNotice? {
        guard let previous,let current else { return nil }
        return interval(from:previous,to:current,onlyAI:true,name:"上次至本次打开")
    }
    var live:ReplayNotice? {
        guard let current,let end = versions.last else { return nil }
        return interval(from:current,to:end.number,onlyAI:true,name:"本次打开后")
    }
    // When entering from a notification the range must contain that event.
    // The ordinary replay entry always prefers the two foreground visits.
    func automatic(_ requested:ReplayNotice? = nil) -> ReplayNotice? {
        guard let requested else { return betweenVisits ?? live }
        if requested.actor != "AI" || requested.seen == 2 { return requested }
        let recent = requested.last > (current ?? requested.last)
        return (recent ? live:betweenVisits) ??
            interval(from:requested.first-1,to:requested.last,onlyAI:true,name:"最近 AI 更新") ?? requested
    }
    func index(at time:Date) -> Int {
        // The picker displays seconds. Include all commits within the selected
        // second; the version menus can distinguish even simultaneous saves.
        let limit = floor(time.timeIntervalSince1970)+1
        return versions.lastIndex { $0.created.timeIntervalSince1970 < limit } ?? 0
    }
}

// Read the same revisions as the player. Merely inspecting a report never
// advances the user's last visit or marks their notification as read.
func replayCommand(_ file:URL,args:[String]) throws {
    let options = try arguments(args,flags:["ai"])
    let library = try Library()
    if let raw = options["mark-read"] {
        try checkKeys(options,["mark-read","dry-run"])
        let version = try integer(raw,"版本号")
        guard let event = try library.replayNotice(file,at:version) else { throw Issue("这个版本没有回放通知。") }
        let dry = options["dry-run"] != nil
        if !dry && event.unread { try library.readReplay(file,through:version) }
        printJSON(["ok":true,"scope":"local","version":version,"changed":event.unread,"dryRun":dry,"saved":!dry && event.unread])
        return
    }
    try checkKeys(options,["from","to","ai","summary"])
    let timeline = try library.replayTimeline(file)
    let latest = try library.replayNotice(file)
    var result:SheetJSON = ["ok":true,"file":file.path,"unread":latest?.unread==true,"count":0,"steps":[]]
    result["notificationVersion"] = latest?.last
    let notice:ReplayNotice?
    if let raw = options["from"] {
        let start = try integer(raw,"起始版本号")
        let end = try options["to"].map { try integer($0,"结束版本号") } ?? timeline.versions.last?.number ?? 0
        try require(start>0 && start<end && end<=(timeline.versions.last?.number ?? 0),"请指定历史中从早到晚的两个版本号。")
        notice = timeline.interval(from:start,to:end,onlyAI:options["ai"] != nil)
    } else {
        try require(options["to"]==nil && options["ai"]==nil,"使用 --to 或 --ai 时请指定 --from 起始版本号。")
        notice = timeline.automatic(latest)
    }
    if let notice,notice.first>1 {
        let report = try ReplayReport(file:file,notice:notice,library:library)
        let rows = zip(report.versions,report.steps).map { version,items -> SheetJSON in
            var row = version.revision.object
            row["actor"] = version.revision.author
            row["count"] = items.count
            if options["summary"]==nil {
                row["changes"] = items.map { item -> SheetJSON in
                    var change:SheetJSON = ["name":item.name,"action":item.action.rawValue,"summary":item.brief]
                    change["id"] = item.id
                    change["fields"] = (item.dates+item.fields).filter(\.changed).map {
                        ["field":$0.name,"before":$0.before,"after":$0.after]
                    }
                    return change
                }
            }
            return row
        }
        result["from"] = notice.first-1; result["to"] = notice.last
        result["count"] = rows.count; result["steps"] = rows
    }
    printJSON(result)
}
