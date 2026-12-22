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
