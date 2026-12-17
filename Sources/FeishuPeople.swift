import Foundation

// The cloud stores open IDs. Only the local binding remembers how the user
// wrote them, so read-back can compare 李华、王明 and a reordered ID list.
struct FeishuMembers:Codable,Equatable {
    let text:String
    let ids:[String]
    let pending:String
}

extension FeishuSync {
    func resolveMembers(_ tasks:[Task],previous:[String:FeishuMembers]) throws -> [String:FeishuMembers] {
        var result = [String:FeishuMembers](), parts = [String:[String]]()
        var queries = Set<String>(), matches = [String:String]()
        for task in tasks where !task.owner.clean.isEmpty {
            let key = String(task.id)
            if let verified = previous[key],verified.text == task.owner,verified.pending.isEmpty {
                result[key] = verified
                continue
            }
            let names = task.owner.replacingOccurrences(of:"/",with:"、").replacingOccurrences(of:"／",with:"、").parts
            parts[key] = names.isEmpty ? [task.owner]:names
            for name in names {
                var value = name
                if name.hasSuffix(">"),let start = name.range(of:"<ou_",options:.backwards) {
                    value = String(name[start.upperBound...].dropLast())
                    value = "ou_"+value
                }
                if value.hasPrefix("ou_"),value.count>3,value.dropFirst(3).allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0=="_") }) {
                    matches[name] = value
                } else if name.unicodeScalars.count<=50 { queries.insert(name) }
            }
        }
        let sorted = queries.sorted()
        for start in stride(from:0,to:sorted.count,by:20) {
            let batch = sorted[start..<min(start+20,sorted.count)]
            let response = try call(["contact","+search-user","--queries",batch.joined(separator:","),"--lang","zh_cn"],nil)
            guard let reports = response["queries"] as? [SheetJSON],let users = response["users"] as? [SheetJSON] else {
                throw Issue("未能完整查询飞书人员，本次未写入。请检查通讯录搜索授权。")
            }
            for name in batch {
                guard let report = reports.first(where:{ $0["query"] as? String==name }),
                      report["error"] == nil || report["error"] is NSNull else {
                    throw Issue("飞书未能完成责任人查询，请稍后再同步。")
                }
                guard report["has_more"] as? Bool != true else { continue }
                let ids = Set(users.compactMap { person -> String? in
                    guard person["matched_query"] as? String==name,let id = person["open_id"] as? String,
                          id.hasPrefix("ou_"),person["is_activated"] as? Bool != false else { return nil }
                    let aliases = ["localized_name","email","enterprise_email"].compactMap { person[$0] as? String }
                    return aliases.contains(where:{ $0.clean.caseInsensitiveCompare(name) == .orderedSame }) ? id:nil
                })
                if ids.count==1 { matches[name] = ids.first }
            }
        }
        for task in tasks {
            let key = String(task.id)
            guard let names = parts[key] else { continue }
            let ids = Set(names.compactMap { matches[$0] }).sorted()
            let pending = names.filter { matches[$0]==nil }.joined(separator:"、")
            result[key] = FeishuMembers(text:task.owner,ids:ids,pending:pending)
        }
        return result
    }
}
