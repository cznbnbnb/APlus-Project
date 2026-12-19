import Foundation

// The cloud stores open IDs. Only the local binding remembers how the user
// wrote them, so read-back can compare 李华、王明 and a reordered ID list.
struct FeishuMembers:Codable,Equatable {
    let text:String
    let ids:[String]
    let pending:String
    var reasons:[String:String]?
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
        var reasons = [String:String]()
        let sorted = queries.sorted()
        for start in stride(from:0,to:sorted.count,by:20) {
            let batch = sorted[start..<min(start+20,sorted.count)]
            let response:SheetJSON
            do {
                response = try call(["contact","+search-user","--queries",batch.joined(separator:","),"--lang","zh_cn"],nil)
            } catch let failure as FeishuFailure where failure == .network || failure == .scope || failure == .access {
                let cause = failure == .network ? "通讯录连接失败，请稍后重试":"通讯录权限不足，请重新登录授权"
                let details = tasks.filter { t in parts[String(t.id)]?.contains(where:batch.contains)==true }.map { $0.title+" · "+$0.owner }
                throw Issue(cause+"。未改动云表。\n"+details.joined(separator:"\n"),code:"feishu_people_lookup")
            }
            guard let reports = response["queries"] as? [SheetJSON],let users = response["users"] as? [SheetJSON] else {
                throw Issue("未能完整查询飞书人员，本次未写入。请检查通讯录搜索授权。\n"+batch.joined(separator:"、"))
            }
            for name in batch {
                guard let report = reports.first(where:{ $0["query"] as? String==name }),
                      report["error"] == nil || report["error"] is NSNull else {
                    reasons[name] = "查询不完整，请重试"; continue
                }
                guard report["has_more"] as? Bool != true else { reasons[name] = "候选过多，请使用邮箱"; continue }
                let ids = Set(users.compactMap { person -> String? in
                    guard person["matched_query"] as? String==name,let id = person["open_id"] as? String,
                          id.hasPrefix("ou_"),person["is_activated"] as? Bool != false else { return nil }
                    let aliases = ["localized_name","email","enterprise_email"].compactMap { person[$0] as? String }
                    return aliases.contains(where:{ $0.clean.caseInsensitiveCompare(name) == .orderedSame }) ? id:nil
                })
                if ids.count==1 { matches[name] = ids.first }
                else { reasons[name] = ids.isEmpty ? "未搜到完全匹配的姓名或邮箱":"多人同名，请使用邮箱" }
            }
        }
        for task in tasks {
            let key = String(task.id)
            guard let names = parts[key] else { continue }
            var ids = Set(names.compactMap { matches[$0] })
            let missing = names.filter { matches[$0]==nil }
            let pending = missing.joined(separator:"、")
            var details = [String:String]()
            for name in missing { details[name] = reasons[name] ?? "姓名过长，请使用邮箱" }
            if !missing.isEmpty,let prior = previous[key] { ids.formUnion(prior.ids) }
            result[key] = FeishuMembers(text:task.owner,ids:ids.sorted(),pending:pending,reasons:details.isEmpty ? nil:details)
        }
        return result
    }
}
