import Foundation

// Only the local binding keeps the original text and explicit choices. Department,
// work address and chat hints are for the picker and never enter the project file.
struct FeishuMembers:Codable,Equatable {
    let text:String
    let ids:[String]
    let pending:String
    var reasons:[String:String]?
    // Keep the selected ID per name so switching one name in a partially
    // matched multi-owner cell never leaves both namesakes in the cloud.
    var picked:[String:String]?
}

struct FeishuPersonChoice:Codable,Equatable {
    var id:String
    var exceptions:[String:String] = [:]

    func person(for task:String) -> String { exceptions[task] ?? id }
}
typealias FeishuPeopleChoices = [String:FeishuPersonChoice]

struct FeishuCandidate {
    let id:String
    let name:String
    let department:String
    let workEmail:String
    let hint:String
    let external:Bool

    var detail:String {
        let address = workEmail.isEmpty ? "账号尾号 "+id.suffix(6):workEmail
        return [external ? "外部联系人":"",address,hint].filter { !$0.isEmpty }.joined(separator:"  ·  ")
    }
}

struct FeishuNameMatch {
    struct Assignment {
        let key:String
        let row:Int
        let title:String
    }
    let name:String
    let candidates:[FeishuCandidate]
    let tasks:[Assignment]
    let saved:FeishuPersonChoice?
    let incomplete:Bool
    let expired:Bool
}

extension FeishuSync {
    func resolveMembers(_ tasks:[Task],previous:[String:FeishuMembers],saved:FeishuPeopleChoices = [:],
                        review:Bool = false,refresh:Bool = false) throws
        -> (members:[String:FeishuMembers],choices:FeishuPeopleChoices,groups:[FeishuNameMatch]) {
        var result = [String:FeishuMembers](), parts = [String:[String]]()
        var queries = Set<String>(), matches = [String:String]()
        var assignments = [String:[FeishuNameMatch.Assignment]]()
        var needsLookup = Set<String>()
        for task in tasks where !task.owner.clean.isEmpty {
            let key = String(task.id)
            let names = task.owner.replacingOccurrences(of:"/",with:"、").replacingOccurrences(of:"／",with:"、").parts
            parts[key] = names.isEmpty ? [task.owner]:names
            if !review,!refresh,let verified = previous[key],verified.text == task.owner,verified.pending.isEmpty,
               !names.contains(where:{ saved[$0] != nil }) {
                result[key] = verified
            } else {
                needsLookup.formUnion(names)
            }
        }
        // If a new task exposes a namesake, include existing assignments with
        // the same name in both the picker scope and this very first update.
        for (i,task) in tasks.enumerated() {
            let key = String(task.id)
            guard let names = parts[key],result[key] == nil || names.contains(where:needsLookup.contains) else { continue }
            result[key] = nil
            for name in Set(names) {
                assignments[name,default:[]].append(.init(key:key,row:i+1,title:task.title))
            }
            for name in names {
                var value = name
                if name.hasSuffix(">"),let start = name.range(of:"<ou_",options:.backwards) {
                    value = "ou_"+String(name[start.upperBound...].dropLast())
                }
                if value.hasPrefix("ou_"),value.count>3,value.dropFirst(3).allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0=="_") }) {
                    matches[name] = value
                } else if name.unicodeScalars.count<=50 { queries.insert(name) }
            }
        }
        var reasons = [String:String](), groups = [FeishuNameMatch]()
        var choices = saved, available = [String:Set<String>]()
        let sorted = queries.sorted()
        for start in stride(from:0,to:sorted.count,by:20) {
            let batch = sorted[start..<min(start+20,sorted.count)]
            let response:SheetJSON
            do {
                response = try call(["contact","+search-user","--queries",batch.joined(separator:","),"--lang","zh_cn","--page-size","30"],nil)
                // Some CLI versions return a permission error inside the query list.
                for report in response["queries"] as? [SheetJSON] ?? [] where report["error"] is SheetJSON {
                    let failure = FeishuFailure.response(try JSONSerialization.data(withJSONObject:report))
                    if [.scope,.access,.network,.signedOut].contains(failure) { throw failure }
                }
            } catch FeishuFailure.network {
                throw Issue("通讯录连接失败，请稍后重试。未改动云表。",code:"feishu_people_lookup")
            } catch let failure as FeishuFailure where failure == .scope || failure == .access {
                // Only an interactive publish may opt in. Never relax a read-only
                // comparison, a directory review, or the table's own permissions.
                guard !review,inspectPeople != nil,try confirmPendingOwners?() == true else {
                    throw Issue("需要飞书人员搜索权限，请在项目中补充授权。若组织未开放此权限，请联系管理员。",code:"feishu_people_scope")
                }
                for name in sorted[start...] { reasons[name] = "未授权搜索，保留待匹配姓名" }
                break
            }
            guard let reports = response["queries"] as? [SheetJSON],let users = response["users"] as? [SheetJSON] else {
                throw Issue("未能完整查询飞书人员，本次未写入。请检查通讯录搜索授权。\n"+batch.joined(separator:"、"))
            }
            for name in batch {
                guard let report = reports.first(where:{ $0["query"] as? String==name }),
                      report["error"] == nil || report["error"] is NSNull else {
                    reasons[name] = "查询不完整，请重试"; continue
                }
                var seen = Set<String>(), candidates = [FeishuCandidate]()
                for person in users where person["matched_query"] as? String == name {
                    guard let id = person["open_id"] as? String,id.hasPrefix("ou_"),id.count>3,
                          person["is_activated"] as? Bool != false else { continue }
                    let aliases = ["localized_name","email","enterprise_email"].compactMap { person[$0] as? String }
                    guard aliases.contains(where:{ $0.clean.caseInsensitiveCompare(name) == .orderedSame }),seen.insert(id).inserted else { continue }
                    let hint = (person["chat_recency_hint"] as? String)?.clean ?? ""
                    candidates.append(FeishuCandidate(id:id,name:(person["localized_name"] as? String)?.clean ?? name,
                        department:(person["department"] as? String)?.clean ?? "",
                        workEmail:(person["enterprise_email"] as? String)?.clean ?? "",
                        hint:hint.isEmpty && person["has_chatted"] as? Bool == true ? "曾联系过":hint,
                        external:person["is_cross_tenant"] as? Bool == true))
                }
                let more = report["has_more"] as? Bool == true
                let rows = assignments[name] ?? []
                let prior = saved[name]
                available[name] = seen
                // A missing saved ID must never turn into a new, now unique namesake.
                let expired = prior.map { pick in
                    !seen.contains(pick.id) || rows.contains { !seen.contains(pick.person(for:$0.key)) }
                } ?? false
                if prior != nil && !expired && !review { continue }
                if candidates.isEmpty {
                    reasons[name] = expired ? "原账号已不可见，已保留原人员":(more ? "候选过多，未找到完全匹配的姓名":"未搜到完全匹配的姓名或邮箱")
                } else if candidates.count == 1 && prior == nil && !more {
                    matches[name] = candidates[0].id
                } else {
                    groups.append(FeishuNameMatch(name:name,candidates:candidates,tasks:rows,saved:prior,incomplete:more,expired:expired))
                    reasons[name] = expired ? "原账号已不可见，请重新选择":"同名待选择，请在应用中核对责任人"
                }
            }
        }
        if !groups.isEmpty,let choosePeople {
            groups.sort { ($0.tasks.first?.row ?? 0) < ($1.tasks.first?.row ?? 0) }
            guard let selected = choosePeople(groups) else { throw Issue("已取消选择，云表未改动。",code:"feishu_cancelled") }
            for group in groups {
                if let pick = selected[group.name] { choices[group.name] = pick }
                else if review { choices[group.name] = nil }
            }
        }
        for task in tasks {
            let key = String(task.id)
            guard result[key] == nil,let names = parts[key] else { continue }
            var ids = Set<String>(), missing = [String](), details = [String:String](), picked = [String:String]()
            for name in names {
                if let explicit = matches[name] { ids.insert(explicit) }
                else if let id = choices[name]?.person(for:key),available[name]?.contains(id) == true {
                    ids.insert(id); picked[name] = id
                }
                else if details[name] == nil {
                    missing.append(name)
                    details[name] = reasons[name] ?? "姓名过长，请缩短后重试"
                }
            }
            if !missing.isEmpty,let prior = previous[key] {
                var retained = Set(prior.ids)
                for (name,id) in prior.picked ?? [:] {
                    if let replacement = picked[name],replacement != id { retained.remove(id) }
                    else if details[name] != nil { picked[name] = id }
                }
                ids.formUnion(retained)
            }
            result[key] = FeishuMembers(text:task.owner,ids:ids.sorted(),pending:missing.joined(separator:"、"),
                                        reasons:details.isEmpty ? nil:details,picked:picked.isEmpty ? nil:picked)
        }
        return (result,choices,groups)
    }
}
