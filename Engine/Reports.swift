import Foundation

extension Schedule {
    func weekText(owner:String,on day:Day,calendar:WorkCalendar) throws -> String {
        let a = day.monday, b = a+6
        let review = try readiness(on:day,calendar:calendar)
        var lines = ["\(owner) · \(a.short) 至 \(b.short)"]
        for t in outline.tasks where t.owner.parts.contains(owner) && t.progress<100 {
            let range = dates[t.id]!
            let finish = forecast[t.id] ?? range.end
            guard range.start<=b else { continue }
            let status = finish<a ? "逾期":t.status
            let details = (review.blocked[t.id] ?? review.verify[t.id] ?? []).filter { !$0.hasPrefix("排定 ") && $0 != "非工作日" }
            lines.append("□ \(t.title)  ·  \(finish.short)  ·  \(status) \(t.progress)%" + (details.isEmpty ? "":"  ·  "+details.joined(separator:"，")))
        }
        if lines.count == 1 { lines.append("本周没有未完待办") }
        return lines.joined(separator:"\n")
    }
}

