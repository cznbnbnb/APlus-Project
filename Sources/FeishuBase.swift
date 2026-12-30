import Foundation

// Feishu Base v3 provides record matrices and stable record IDs. The hierarchy property
// is currently exposed only by the v1 view endpoint, on the same Base/table/view IDs.
struct FeishuBase {
    let call:([String],Data?) throws -> SheetJSON
    let token:String
    let table:String

    // Keep the snapshot keys independent of editable Base headings. Apply the
    // translation exactly once in each direction, even for A → B and B → C.
    var aliases = [String:String]()
    var sharedTable = false
    var calculatedFields = Set<String>()

    mutating func match(_ fields:[SheetJSON],managed:inout Set<String>,saved:[String:String]?,status:String,plan:Plan) throws
        -> (fields:[SheetJSON],ids:[String:String]) {
        var byID = [String:String](),types = [String:String]()
        var names = [String]()
        for field in fields {
            guard let name = field["name"] as? String,let id = (field["id"] ?? field["field_id"]) as? String,
                  !id.isEmpty,!name.isEmpty,byID[id]==nil,types[name]==nil else { throw FeishuFailure.unavailable }
            names.append(name)
            byID[id] = name; types[name] = field["type"] as? String ?? ""
        }
        // After migration only the single-select is live. A retained text
        // backup may disappear, but it must never acquire the status alias.
        if status == FeishuOutline.migratedStatus,
           types["状态"] != "text" || saved?["状态"].map({ byID[$0] != "状态" }) == true {
            managed.remove("状态")
        }
        var missing = Set<String>()
        for key in managed {
            if let id = saved?[key] {
                guard let name = byID[id] else {
                    throw FeishuConflict(detail:"原同步列「\(key)」已移除。请在飞书恢复原列，新建的同名列不会自动接管。")
                }
                if name != key { aliases[key] = name }
            } else if types[key] == nil { missing.insert(key) }
        }
        // Earlier bindings kept only names. Use explicit project aliases, including
        // displaced names, and still require the original record and hierarchy checks.
        let columns:[Column] = [.id,.title,.owner,.duration,.start,.end,.pred,.progress,.status,.phase,.note]
        var local = [String:String]()
        for (key,column) in zip(FeishuTable.headers,columns) {
            local[column == .status ? status:key] = plan.fields?.names[column.key]
        }
        local["实际完工"] = plan.fields?.names[Column.actual.key]
        var unresolved = [String]()
        while let key = missing.popFirst() {
            guard let name = local[key],name != key,types[name] != nil else {
                unresolved.append(key); continue
            }
            aliases[key] = name
            if managed.contains(name) && aliases[name]==nil && saved?[name]==nil { missing.insert(name) }
        }
        if unresolved == [FeishuOutline.migratedStatus] {
            let name = local[status] ?? "状态"
            throw FeishuConflict(detail:"找不到项目「\(name)」对应的飞书单选列。请核对原表和项目里的列名，避免把状态写进其他列。本次未改动云表。")
        }
        if !unresolved.isEmpty {
            let names = unresolved.sorted().map { "「\($0)」" }.joined(separator:"、")
            throw FeishuConflict(detail:"找不到同步列\(names)。请恢复原列，或在项目中将对应列改为飞书里正在使用的名称。")
        }
        var reverse = [String:String]()
        for key in managed {
            let name = aliases[key] ?? key
            if let other = reverse[name] {
                throw FeishuConflict(detail:"「\(key)」和「\(other)」都指向「\(name)」。请先区分这两列。")
            }
            reverse[name] = key
        }
        for (key,name) in aliases {
            if types[key] != nil && reverse[key] == nil {
                throw FeishuConflict(detail:"「\(key)」已改名为「\(name)」，另有一列占用了原名。请先区分这两列。")
            }
            let kind:String
            if key=="责任人" || key==FeishuOutline.legacyPeople { kind = "user" }
            else if key==status { kind = "select" }
            else if key==FeishuOutline.parent { kind = "link" }
            else if let j = FeishuOutline.names.firstIndex(of:key) {
                kind = FeishuTable.dates.contains(j) ? "datetime":FeishuTable.integers.contains(j) || j==7 || j==18 ? "number":"text"
            } else { continue }
            if types[name] != kind {
                throw FeishuConflict(detail:"飞书列「\(name)」与项目的「\(key)」类型不同。请核对列类型，云表未改动。")
            }
        }
        var normalized = fields
        for (i,name) in names.enumerated() {
            if let key = reverse[name] { normalized[i]["name"] = key }
        }
        var ids = [String:String]()
        for (id,name) in byID { ids[reverse[name] ?? name] = id }
        return (normalized,ids)
    }

    func logicalNames(_ names:[String]) -> [String] {
        let reverse = Dictionary(uniqueKeysWithValues:aliases.map { ($1,$0) })
        // In a shared table an unrelated column may have the same spelling as
        // a logical key. Only mapped columns may supply project values.
        if sharedTable { return names.map { reverse[$0] ?? "\u{0}"+$0 } }
        return names.map { reverse[$0] ?? $0 }
    }
    private func remote(_ values:SheetJSON) -> SheetJSON {
        if aliases.isEmpty { return values }
        return Dictionary(uniqueKeysWithValues:values.map { (aliases[$0.key] ?? $0.key,$0.value) })
    }

    func command(_ name:String) -> [String] {
        ["base",name,"--base-token",token,"--table-id",table]
    }

    func hierarchyEnabled(viewID:String,parentID:String?) throws -> Bool {
        guard let parentID else { return true }
        let endpoint = "/open-apis/bitable/v1/apps/\(token)/tables/\(table)/views/\(viewID)"
        let result = try call(["api","GET",endpoint],nil)
        guard let view = result["view"] as? SheetJSON,view["view_id"] as? String==viewID,
              view["view_type"] as? String=="grid" else { throw FeishuFailure.unavailable }
        let properties = view["property"] as? SheetJSON
        return (properties?["hierarchy_config"] as? SheetJSON)?["field_id"] as? String==parentID
    }

    struct Contents {
        var outline:FeishuOutline
        var ids:[String:String]
        var extended:Set<String>
    }

    func read(required:Set<String>,personField:String,members:[String:FeishuMembers]?,status:String = "状态",
              kinds:[String:String] = [:],unmappedAliases:Set<String>? = nil) throws -> Contents {
        var lines = [FeishuOutline.Line](), ids = [String:String](), keys = [String:String]()
        var extended = Set<String>()
        var names = FeishuOutline.names
        names[8] = status
        if members != nil { names[2] = personField }
        var offset = 0
        while true {
            let page = try call(command("+record-list")+["--limit","200","--offset",String(offset)],nil)
            guard let recordIDs = page["record_id_list"] as? [String],let rows = page["data"] as? [[Any]],
                  recordIDs.count==rows.count else { throw FeishuFailure.unavailable }
            let more = (page["has_more"] as? Bool) ?? (rows.count==200)
            if rows.isEmpty {
                guard !more else { throw FeishuFailure.unavailable }
                break
            }
            guard let headers = page["fields"] as? [String] else { throw FeishuFailure.unavailable }
            let fields = logicalNames(headers)
            guard Set(fields).count==fields.count else { throw FeishuConflict(detail:"同步列名称重复，请检查飞书列名。") }
            let missing = required.subtracting(fields)
            if !missing.isEmpty {
                let names = missing.sorted().map { "「\(aliases[$0] ?? $0)」" }.joined(separator:"、")
                throw FeishuConflict(detail:"飞书没有返回\(names)。请核对这些列后重试。")
            }
            let columns = names.map { required.contains($0) ? fields.firstIndex(of:$0):nil }
            let unmatched = required.contains(FeishuOutline.pending) ? fields.firstIndex(of:FeishuOutline.pending):nil
            let extra = fields.indices.filter { !required.contains(fields[$0]) && !calculatedFields.contains(headers[$0]) }
            let generated = unmappedAliases == nil ? []:headers.indices.filter { headers[$0].hasPrefix("APlus · ") }
            let unclaimed = headers.indices.filter { !required.contains(fields[$0]) &&
                (generated.contains($0) || unmappedAliases?.contains(headers[$0]) == true) }
            for (recordID,values) in zip(recordIDs,rows) {
                guard !recordID.isEmpty,values.count==fields.count else { throw FeishuFailure.unavailable }
                func hasValue(_ index:Int) -> Bool {
                    let value = values[index]
                    return !(value is NSNull) && value as? String != "" && (value as? [Any])?.isEmpty != true
                }
                if sharedTable {
                    guard let key = columns[15],hasValue(key) else {
                        if generated.contains(where:hasValue) {
                            throw FeishuConflict(detail:"表内有 APlus 数据缺少固定编号，请恢复原编号列，避免重复追加。")
                        }
                        continue
                    }
                    if let index = unclaimed.first(where:hasValue) {
                        throw FeishuConflict(detail:"项目记录的「\(headers[index])」列有本地未包含的内容，请核对原计划和数据表。")
                    }
                }
                var cells = [String](repeating:"",count:columns.count)
                var people = [String](), labels = [String:String]()
                for (j,index) in columns.enumerated() {
                    guard let k = index else { continue }
                    let value = values[k]
                    if value is NSNull { continue }
                    if j==2,members != nil {
                        guard let list = value as? [SheetJSON] else {
                            throw FeishuConflict(detail:"请将「\(personField)」设为允许多选的人员字段。")
                        }
                        for user in list {
                            guard let id = user["id"] as? String,id.hasPrefix("ou_") else {
                                throw FeishuConflict(detail:"无法核对飞书责任人的身份，未覆盖人员信息。")
                            }
                            let title = (user["name"] as? String)?.clean ?? ""
                            labels[id] = title.isEmpty ? id:"\(title) <\(id)>"
                            people.append(id)
                        }
                        people.sort()
                    } else if j==8,let items = value as? [String] {
                        // Base returns even a single selection as a list. Older text columns return strings.
                        guard items.count<=1 else { throw FeishuConflict(detail:"「\(status)」含多个选项，请在飞书保留一个状态后重试。") }
                        cells[j] = items.first ?? ""
                    } else if j==20,let linked = value as? [SheetJSON] {
                        if linked.isEmpty { continue }
                        guard linked.count==1,let id = linked[0]["id"] as? String,!id.isEmpty else {
                            throw FeishuConflict(detail:"一项任务只能有一个父记录。请先检查飞书中的父子关系。")
                        }
                        cells[j] = id
                    } else if FeishuTable.dates.contains(j),let date = value as? String {
                        cells[j] = String(date.prefix(10))
                    } else if j==7,let number = value as? NSNumber {
                        let progress = number.doubleValue*100
                        guard (0...100).contains(progress),abs(progress-progress.rounded())<0.000001 else {
                            throw FeishuConflict(detail:"请在飞书填写 0% 到 100% 的整数进度。")
                        }
                        cells[j] = "\(Int(progress.rounded()))%"
                    } else if let number = value as? NSNumber,let int = Int(exactly:number.doubleValue),
                              FeishuTable.integers.contains(j) || j==18 {
                        cells[j] = String(int)
                    } else if let text = value as? String,j != 20 {
                        cells[j] = text
                    } else {
                        throw FeishuConflict(detail:"多维表格的「\(fields[k])」字段类型有变化，无法安全同步。")
                    }
                }
                var pending = ""
                if let unmatched,!(values[unmatched] is NSNull) {
                    guard let text = values[unmatched] as? String else { throw FeishuFailure.unavailable }
                    pending = text
                }
                if let members {
                    if let original = members[cells[15]],original.ids==people,original.pending==pending {
                        cells[2] = original.text
                    } else {
                        cells[2] = (people.compactMap { labels[$0] }+[pending]).filter { !$0.isEmpty }.joined(separator:"、")
                    }
                }
                var custom = [String:[String]]()
                for (name,kind) in kinds {
                    guard let k = fields.firstIndex(of:name),!(values[k] is NSNull) else { continue }
                    if let value = values[k] as? String { if !value.isEmpty { custom[name] = [value] } }
                    else if kind != "text",let items = values[k] as? [String] {
                        guard kind=="multiple" || items.count<=1 else { throw FeishuConflict(detail:"单选列「\(name)」含多个值，请先核对云表。") }
                        if !items.isEmpty { custom[name] = items.sorted() }
                    }
                    else { throw FeishuConflict(detail:"「\(name)」字段类型已改变，无法核对原值。") }
                }
                let line = FeishuOutline.Line(people:people,pending:pending,extras:custom,cells:cells)
                guard !line.key.isEmpty,ids[line.key]==nil,keys[recordID]==nil else {
                    throw FeishuConflict(detail:"多维表格中有新增记录、重复任务或缺失编号，已暂停同步。")
                }
                if line.phase {
                    // A generated summary has no assignees or free-form task
                    // data. Never discard cloud-only input while rebuilding it.
                    guard cells[17]=="阶段",people.isEmpty,pending.isEmpty,custom.isEmpty,
                          [0,2,6,10,11,12,13,16].allSatisfy({ cells[$0].isEmpty }) else {
                        throw FeishuConflict(detail:"飞书阶段「\(cells[1])」中有额外内容，请核对后再同步。")
                    }
                }
                if extra.contains(where:hasValue) { extended.insert(line.key) }
                lines.append(line)
                ids[line.key] = recordID
                keys[recordID] = line.key
            }
            if !more { break }
            offset += rows.count
        }
        lines.sort { (Int($0.cells[18]) ?? 0) < (Int($1.cells[18]) ?? 0) }
        for i in lines.indices where !lines[i].parent.isEmpty {
            guard let parent = keys[lines[i].parent] else { throw FeishuConflict(detail:"飞书父记录指向了计划之外的任务。") }
            lines[i].cells[20] = parent
        }
        return Contents(outline:FeishuOutline(lines:lines),ids:ids,extended:extended)
    }

    @discardableResult
    func write(_ outline:FeishuOutline,over previous:Contents,personField:String,statusField:String = "状态",kinds:[String:String] = [:]) throws -> [String:String] {
        var ids = previous.ids
        let old = Dictionary(uniqueKeysWithValues:previous.outline.lines.map { ($0.key,$0) })
        let removed = Set(ids.keys).subtracting(outline.lines.map(\.key))
        guard removed.isDisjoint(with:previous.extended) else {
            throw FeishuConflict(detail:"待移除的记录含有飞书新增字段的数据，请先核对这些记录。")
        }
        let added = outline.lines.filter { ids[$0.key]==nil }
        for first in stride(from:0,to:added.count,by:200) {
            let block = added[first..<min(first+200,added.count)]
            let values = block.map { remote($0.changes(from:nil,personField:personField,statusField:statusField,kinds:kinds)) }
            let response = try call(command("+record-batch-create"),
                                    JSONSerialization.data(withJSONObject:["create_records":values]))
            guard let created = response["record_id_list"] as? [String],created.count==block.count,
                  Set(created).count==block.count,!created.contains("") else { throw FeishuFailure.unavailable }
            for (line,id) in zip(block,created) { ids[line.key] = id }
        }
        // Resolve parent keys only after all creation batches have returned their record IDs.
        var updates = [String:SheetJSON]()
        for line in outline.lines {
            let prior = old[line.key]
            var fields = prior == nil ? SheetJSON() : line.changes(from:prior,personField:personField,statusField:statusField,kinds:kinds)
            if (prior?.parent ?? "") != line.parent {
                if line.parent.isEmpty { fields[FeishuOutline.parent] = NSNull() }
                else { fields[FeishuOutline.parent] = [["id":ids[line.parent]!]] }
            }
            if !fields.isEmpty { updates[ids[line.key]!] = remote(fields) }
            if updates.count==200 {
                _ = try call(command("+record-batch-update"),JSONSerialization.data(withJSONObject:["update_records":updates]))
                updates.removeAll(keepingCapacity:true)
            }
        }
        if !updates.isEmpty {
            _ = try call(command("+record-batch-update"),JSONSerialization.data(withJSONObject:["update_records":updates]))
        }
        let stale = removed.map { ids[$0]! }
        for first in stride(from:0,to:stale.count,by:200) {
            let block = Array(stale[first..<min(first+200,stale.count)])
            _ = try call(command("+record-delete")+["--yes"],JSONSerialization.data(withJSONObject:["record_id_list":block]))
        }
        for key in removed { ids.removeValue(forKey:key) }
        return ids
    }
}

struct FeishuTableDirectory:Encodable {
    struct Item:Encodable {
        let id:String, name:String, url:String
        let count:Int?
    }
    let book:String, name:String
    let tables:[Item]
    let selectedID:String?
}

extension FeishuSync {
    // A wiki URL must keep its original address in the local binding, but all
    // Base requests use the underlying app token.
    private func baseInfo(_ link:String) throws -> (book:String,token:String,name:String) {
        let book = try FeishuBinding.bookURL(link,base:true)
        let id = String(book.split(separator:"/").last!)
        let token:String
        if book.contains("/wiki/") {
            let result = try call(["wiki","spaces","get_node","--token",id],nil)
            if let node = result["node"] as? SheetJSON,node["obj_type"] as? String=="sheet" {
                throw Issue("这是普通电子表格。请选择飞书多维表格。",code:"feishu_wiki_sheet")
            }
            guard let node = result["node"] as? SheetJSON,node["obj_type"] as? String=="bitable",
                  let app = node["obj_token"] as? String,!app.isEmpty else {
                throw Issue("这个知识库链接没有指向多维表格，请重新选择。")
            }
            token = app
        } else { token = id }
        let result = try call(["base","+base-get","--base-token",token],nil)
        guard let base = result["base"] as? SheetJSON,(base["base_token"] ?? base["app_token"]) as? String==token else {
            throw FeishuFailure.unavailable
        }
        return (book,token,base["name"] as? String ?? "")
    }

    func tableDirectory(_ link:String) throws -> FeishuTableDirectory {
        try tableDirectory(baseInfo(link),link:link)
    }

    private func tableDirectory(_ folder:(book:String,token:String,name:String),link:String) throws -> FeishuTableDirectory {
        let result = try call(["base","+table-list","--base-token",folder.token],nil)
        guard let items = result["tables"] as? [SheetJSON],(result["total"] as? Int ?? items.count)==items.count else {
            throw Issue("没有读到完整的数据表列表，请稍后重试。")
        }
        var seen = Set<String>()
        var url = URLComponents(string:folder.book)!
        let tables = try items.map { item -> FeishuTableDirectory.Item in
            guard let id = (item["id"] ?? item["table_id"]) as? String,!id.isEmpty,seen.insert(id).inserted,
                  let name = item["name"] as? String,!name.clean.isEmpty else { throw FeishuFailure.unavailable }
            url.queryItems = [URLQueryItem(name:"table",value:id)]
            return .init(id:id,name:name,url:url.string!,count:item["records_count"] as? Int)
        }
        let query = URLComponents(string:link.clean)?.queryItems?.filter { $0.name=="table" } ?? []
        if !query.isEmpty {
            guard query.count==1,let id = query[0].value,seen.contains(id) else {
                throw Issue("链接指定的数据表不存在或无法访问，请检查权限或粘贴多维表格首页链接。",code:"feishu_table_missing")
            }
        }
        return FeishuTableDirectory(book:folder.book,name:folder.name,tables:tables,selectedID:query.first?.value)
    }

    static func sortEmpty(_ order:[String],managed:Set<String>,empty:Set<String>)->[String] {
        let movable = order.dropFirst().filter(managed.contains)
        let sorted = movable.filter { !empty.contains($0) }+movable.filter(empty.contains)
        var result = order, i = 0
        for j in result.indices.dropFirst() where managed.contains(order[j]) { result[j] = sorted[i]; i += 1 }
        return result
    }
    func verifyPrevious(_ remoteOutline:FeishuOutline,against outline:FeishuOutline,old:FeishuBinding,members:[String:FeishuMembers]) throws {
        if remoteOutline.lines != outline.lines {
            let tasks = remoteOutline.tasks
            let original = try FeishuTable.fingerprint(tasks)==old.digest
            // The old extras digest also encodes every phase and display
            // position, even for projects without a single custom field.
            let custom = try old.extraKinds?.isEmpty != false || old.extraDigest.map { try remoteOutline.extrasDigest() == $0 } ?? true
            if !original || !custom {
                // Recover an interrupted publish by stable task ID. Keep
                // the actual cloud lines intact as the delta for write().
                let remote = remoteOutline.taskContent
                if remote != outline.taskContent,try matchesHistory?(remote,members) != true {
                    guard remote.count==old.count else {
                        throw FeishuConflict(detail:"飞书有 \(remote.count) 项任务，上次确认了 \(old.count) 项。未能与本地版本核对，请检查原表中新增或移除的任务。")
                    }
                    guard custom else { throw FeishuConflict(detail:"云端自定义字段已有改动，请先核对后再同步。") }
                    throw FeishuConflict(detail:"云端任务有改动，请核对后合并。",remote:tasks)
                }
            }
        }
    }
    func send(_ plan:Plan,schedule:Schedule,to destination:Destination,from account:Data,preferBase:Bool = false,
              priorBinding:FeishuBinding? = nil) throws -> (binding:FeishuBinding,written:Bool) {
        var old:FeishuBinding?, existing:String?
        var reconnecting = false, appending = false, singleTable = false
        switch destination {
        case .update(let binding): old = binding
        case .newSheet(let url): existing = url
        case .appendTable(let url): existing = url; appending = true
        case .reconnect(let url): existing = url; reconnecting = true
        case .newBook: break
        }
        guard reconnecting || appending || preferBase || plan.prefersBase || old?.isBase==true || existing?.contains("/base/")==true else {
            return try sendSheet(schedule,title:plan.name,to:destination,from:account)
        }
        // Resolve identity before looking up people. The same table can be
        // reached through its wiki page and its direct Base URL.
        var selection:(book:String,token:String,name:String,id:String)?
        if let url = existing,reconnecting || appending {
            let folder = try baseInfo(url)
            let catalog = try tableDirectory(folder,link:url)
            singleTable = catalog.tables.count == 1
            guard let id = catalog.selectedID ?? (singleTable && reconnecting ? catalog.tables.first?.id:nil) else {
                throw Issue("请先选择一张数据表，或用 sync --tables 查看可选链接。",code:"feishu_table_required")
            }
            selection = (folder.book,folder.token,folder.name,id)
            if let priorBinding,priorBinding.isBase,priorBinding.sheetID==id {
                let same = priorBinding.book==folder.book ? true:try baseInfo(priorBinding.book).token==folder.token
                if same && (appending || priorBinding.tableRecords != nil) {
                    old = priorBinding
                    appending = false
                }
            }
        }
        let updating = old?.isBase==true
        var retirement = old?.pendingRemoval
        if let old {
            guard old.accountDigest==account else { throw FeishuFailure.confirmAccount }
            if !updating {
                let book = try FeishuBinding.bookURL(old.book)
                try checkBook(book)
                let tabs = try sheets(book)
                guard let tab = tabs.first(where:{ $0.id==old.sheetID }) else { throw FeishuFailure.missingSheet }
                guard !tab.hidden else { throw FeishuFailure.hiddenSheet }
                guard tab.grid else { throw FeishuFailure.unavailable }
                let target = ReplacedSheet(book:book,sheetID:old.sheetID,name:tab.title,count:old.count,digest:old.digest,
                                           wholeFile:tabs.count==1 && old.name=="项目计划" && !book.contains("/wiki/"),syncedFields:old.syncedFields)
                try verifyOriginal(target)
                retirement = target
            }
        }
        progress?("核对人员")
        var lookup = self
        if reconnecting { lookup.choosePeople = nil; lookup.confirmPendingOwners = nil }
        let resolved = try lookup.resolveMembers(plan.tasks,previous:old?.members ?? [:],
            saved:old?.peopleChoices ?? savedPeople,refresh:old?.peopleNeedSync == true)
        let members = resolved.members
        let outline = FeishuOutline(plan,schedule,members:members)
        if !reconnecting,let inspectPeople,!inspectPeople(members) { throw Issue("已取消同步，云表未改动。",code:"feishu_cancelled") }
        let reserved = Set(FeishuOutline.names+[FeishuOutline.pending,FeishuOutline.legacyPeople,FeishuOutline.migratedStatus])
        try require(reserved.isDisjoint(with:outline.extraKinds.keys) && outline.extraKinds.count == outline.extraFields.count,"自定义列与飞书内置列重名，请先调整列名。")
        let fieldsToPublish = outline.fields
        progress?(reconnecting || appending ? "核对所选数据表":"写入记录")
        let schema = String(decoding:try JSONSerialization.data(withJSONObject:fieldsToPublish),as:UTF8.self)
        let book:String, token:String, tableID:String
        let desired = fileTitle ?? plan.name
        var bookName:String?
        if let selection {
            book = selection.book
            token = selection.token
            bookName = selection.name
            tableID = selection.id
        } else if let url = updating ? old?.book:existing {
            let folder = try baseInfo(url)
            book = folder.book
            token = folder.token
            bookName = folder.name
            if let old,updating { tableID = old.sheetID }
            else {
                let used = Set(try tableDirectory(folder,link:book).tables.map(\.name))
                let stem = "APlus · "+String(plan.name.components(separatedBy:CharacterSet(charactersIn:"[]\n\r")).joined(separator:" ").prefix(64))
                var name = stem, n = 2
                while used.contains(name) { name = stem+" \(n)"; n += 1 }
                let created = try call(["base","+table-create","--base-token",token,"--name",name,"--fields",schema],nil)
                guard let table = created["table"] as? SheetJSON,let id = (table["id"] ?? table["table_id"]) as? String else {
                    throw FeishuFailure.unavailable
                }
                tableID = id
            }
        } else {
            try require(!plan.tasks.isEmpty,"请先添加任务，再同步多维表格。")
            let result = try call(["base","+base-create","--name",desired,"--time-zone","Asia/Shanghai",
                                   "--table-name","项目计划","--fields",schema],nil)
            guard let base = result["base"] as? SheetJSON,let app = (base["base_token"] ?? base["app_token"]) as? String,
                  let table = result["table"] as? SheetJSON,let id = (table["id"] ?? table["table_id"]) as? String else {
                throw Issue("未收到新建多维表格的完整回执。请先查看飞书云空间，避免重复创建。")
            }
            token = app
            tableID = id
            book = try FeishuBinding.bookURL(base["url"] as? String ?? "https://www.feishu.cn/base/"+app,base:true)
        }
        guard book.contains("/wiki/") || book.hasSuffix("/"+token) else { throw FeishuFailure.unavailable }
        var cloud = FeishuBase(call:call,token:token,table:tableID)
        let info = try call(cloud.command("+table-get"),nil)
        guard let table = info["table"] as? SheetJSON,(table["id"] ?? table["table_id"]) as? String==tableID,
              let title = table["name"] as? String,let views = info["views"] as? [SheetJSON],
              let schemaFields = info["fields"] as? [SheetJSON] else { throw FeishuFailure.unavailable }
        let previousStatus = old?.statusColumn ?? "状态"
        let scoped = appending || old?.tableRecords != nil ||
            (reconnecting && schemaFields.contains { $0["name"] as? String == FeishuBase.marker })
        var managed = updating && !scoped ? Set(old?.syncedFields ?? FeishuOutline.names):[]
        let matched = try cloud.match(schemaFields,managed:&managed,saved:scoped ? nil:old?.fieldIDs,status:previousStatus,plan:plan)
        let fields = matched.fields
        var columns = matched.ids
        let previousKinds = old?.extraKinds ?? [:]
        let kinds = previousKinds.merging(outline.extraKinds) { _,v in v }
        let migrateStatus = updating && previousStatus == "状态" && fields.contains { $0["name"] as? String=="状态" && $0["type"] as? String=="text" }
        let statusName = migrateStatus ? FeishuOutline.migratedStatus:previousStatus
        for field in fields where !scoped {
            guard let name = field["name"] as? String,let type = field["type"] as? String else { continue }
            if name == statusName {
                guard type == "select",field["multiple"] as? Bool != true else {
                    throw FeishuConflict(detail:"「\(name)」应为单选列。请先核对飞书字段类型，本次未覆盖云表。")
                }
            } else if let kind = previousKinds[name] {
                guard kind == "text" ? type == "text" : type == "select" && (field["multiple"] as? Bool ?? false) == (kind=="multiple") else {
                    throw FeishuConflict(detail:"飞书的「\(name)」与原绑定列类型不同，本次未覆盖云表。")
                }
            }
        }
        func verifiedBinding(viewID:String,managed:Set<String>,ownBook:Bool?) throws -> FeishuBinding {
            var binding = FeishuBinding(book:book,sheetID:tableID,name:title,count:plan.tasks.count,
                                        digest:try FeishuTable.fingerprint(outline.tasks),synced:Date(),accountDigest:account,
                                        viewID:viewID,hierarchyDigest:try outline.hierarchyDigest(),pendingRemoval:retirement,
                                        syncedFields:managed.sorted(),members:members)
            binding.fieldIDs = columns.filter { managed.contains($0.key) }
            binding.peopleChoices = resolved.choices.isEmpty ? nil:resolved.choices
            binding.extraKinds = kinds
            binding.extraDigest = try outline.extrasDigest()
            binding.statusColumn = statusName
            binding.ownBook = ownBook
            binding.localTitle = desired
            binding.remoteTitle = ownBook == true ? bookName ?? old?.remoteTitle ?? desired:title
            return binding
        }
        if scoped {
            guard let grid = views.first(where:{ $0["type"] as? String=="grid" }),
                  let view = (grid["id"] ?? grid["view_id"]) as? String else {
                throw Issue("所选数据表没有可打开的表格视图，请检查飞书权限。")
            }
            let receipt = try cloud.publishSelection(title,fields:fields,columns:&columns,outline:outline,
                hierarchy:plan.hasTaskHierarchy,old:old,members:members,kinds:kinds,restore:reconnecting,sync:self)
            var binding = try verifiedBinding(viewID:view,managed:Set(cloud.aliases.keys),ownBook:false)
            binding.tableRecords = receipt.ids
            return (binding,receipt.written)
        }
        // A previous creation can reach Feishu but fail its final read-back. Never repair,
        // rename or populate the supplied table while deciding whether it is that snapshot.
        if reconnecting {
            try require(!plan.tasks.isEmpty,"空计划不能重新关联。")
            var expected = fieldsToPublish
            if plan.hasTaskHierarchy { expected.append(["name":FeishuOutline.parent,"type":"link"]) }
            for field in expected {
                guard let name = field["name"] as? String,let type = field["type"] as? String,
                      let actual = fields.first(where:{ $0["name"] as? String==name }),
                      actual["type"] as? String == type,
                      (field["multiple"] as? Bool) == nil || (actual["multiple"] as? Bool) == (field["multiple"] as? Bool) else {
                    throw Issue("云表的「\(field["name"] as? String ?? "")」与计划不一致，未更改绑定。")
                }
                managed.insert(name)
            }
            guard let grid = views.first(where:{ $0["type"] as? String=="grid" && $0["name"] as? String=="层级计划" }),
                  let view = (grid["id"] ?? grid["view_id"]) as? String,
                  try cloud.hierarchyEnabled(viewID:view,parentID:plan.hasTaskHierarchy ? columns[FeishuOutline.parent]:nil) else {
                throw Issue("未找到匹配的层级计划视图，已保留原绑定。")
            }
            let remote = try cloud.read(required:managed,personField:"责任人",members:members,kinds:kinds)
            try require(remote.outline.lines == outline.lines,"云端任务、状态、人员或层级与本地不一致。未改动云表和原绑定。")
            let own = singleTable && title == "项目计划" && bookName == desired
            return (try verifiedBinding(viewID:view,managed:managed,ownBook:own),false)
        }
        let legacyOwners = updating && (old?.members == nil || columns[FeishuOutline.legacyPeople] != nil ||
            fields.contains { $0["name"] as? String=="责任人" && $0["type"] as? String=="text" })
        let personField = legacyOwners ? FeishuOutline.legacyPeople:"责任人"
        var previous = FeishuBase.Contents(outline:FeishuOutline(lines:[]),ids:[:],extended:[])
        if updating,let old {
            // A 2.6 binding always published the full text-based schema. Check that
            // version before adding any missing columns or migrating people.
            if let field = fields.first(where:{ $0["name"] as? String==personField }),
               let kind = field["type"] as? String,kind != "user" || field["multiple"] as? Bool == false {
                throw FeishuConflict(detail:"请将「\(personField)」设为允许多选的人员字段。")
            }
            // A newer publish may already be on the server. Resolve newly added
            // owners only if their complete ID set and pending names match.
            let known = old.members?.merging(members) { saved,_ in saved }
            previous = try cloud.read(required:managed,personField:personField,members:known,status:previousStatus,kinds:previousKinds)
            try verifyPrevious(previous.outline,against:outline,old:old,members:members)
        }
        let originalFields = managed
        var addedField = false
        for var field in fieldsToPublish {
            guard var name = field["name"] as? String else { throw FeishuFailure.unavailable }
            if name=="状态" { name = statusName; field["name"] = name }
            if name=="责任人" { name = personField; field["name"] = name }
            if managed.contains(name) { continue }
            if updating {
                guard columns[name]==nil && !cloud.aliases.values.contains(name) else {
                    throw FeishuConflict(detail:"飞书已有同名自建字段「\(name)」，请先在云表中改名。")
                }
                let added = try call(cloud.command("+field-create"),JSONSerialization.data(withJSONObject:field))
                guard let value = added["field"] as? SheetJSON,let id = (value["id"] ?? value["field_id"]) as? String else {
                    throw FeishuFailure.unavailable
                }
                columns[name] = id
                addedField = true
            }
            guard columns[name] != nil else { throw Issue("飞书未创建「\(name)」字段，请核对云表。") }
            managed.insert(name)
        }
        let parent = FeishuOutline.parent
        if plan.hasTaskHierarchy && !managed.contains(parent) {
            guard !updating || (columns[parent]==nil && !cloud.aliases.values.contains(parent)) else {
                throw FeishuConflict(detail:"飞书已有名为「父记录」的自建列，请先在云表中改名。")
            }
            let field:SheetJSON = ["type":"link","name":parent,"link_table":tableID,"bidirectional":false]
            let result = try call(cloud.command("+field-create"),JSONSerialization.data(withJSONObject:field))
            guard let added = result["field"] as? SheetJSON,let id = (added["id"] ?? added["field_id"]) as? String else {
                throw FeishuFailure.unavailable
            }
            columns[parent] = id
            managed.insert(parent)
            addedField = true
        }
        let parentID = managed.contains(parent) ? columns[parent]:nil
        let viewID:String
        var setup = !updating
        if let saved = old?.viewID,views.contains(where:{ ($0["id"] ?? $0["view_id"]) as? String==saved }) {
            viewID = saved
        } else if !updating,let grid = views.first(where:{ ($0["type"] as? String ?? "grid")=="grid" }),
                  let id = (grid["id"] ?? grid["view_id"]) as? String {
            viewID = id
        } else {
            let created = try call(cloud.command("+view-create")+["--json",#"{"name":"层级计划","type":"grid"}"#],nil)
            guard let view = (created["views"] as? [SheetJSON])?.first,let id = (view["id"] ?? view["view_id"]) as? String else {
                throw FeishuFailure.unavailable
            }
            viewID = id
            setup = true
        }
        let endpoint = "/open-apis/bitable/v1/apps/\(token)/tables/\(tableID)/views/\(viewID)"
        if migrateStatus {
            // Keep the old text column as a backup. Populate the new single-select by record ID.
            for i in previous.outline.lines.indices { previous.outline.lines[i].cells[8] = "" }
        }
        let changed = previous.outline.lines != outline.lines || addedField
        let migrateOwners = legacyOwners && old?.members == nil
        let repair = setup || migrateOwners ? true : try !cloud.hierarchyEnabled(viewID:viewID,parentID:parentID)
        if repair {
            var properties = SheetJSON()
            if let parentID { properties["hierarchy_config"] = ["field_id":parentID] }
            var body = SheetJSON()
            if setup {
                let order:SheetJSON = ["field":cloud.aliases[FeishuOutline.order] ?? FeishuOutline.order,"desc":false]
                let sort = try JSONSerialization.data(withJSONObject:["sort_config":[order]])
                _ = try call(cloud.command("+view-set-sort")+["--view-id",viewID,"--json",String(decoding:sort,as:UTF8.self)],nil)
                let hidden = ["阶段","大纲级别","固定ID","父任务ID",FeishuOutline.order,parent]+(legacyOwners ? ["责任人"]:[])
                properties["hidden_fields"] = hidden.compactMap { columns[$0] }
                body["view_name"] = "层级计划"
            } else if migrateOwners || addedField {
                let view = try call(["api","GET",endpoint],nil)["view"] as? SheetJSON
                guard let settings = view?["property"] as? SheetJSON else { throw FeishuFailure.unavailable }
                var hidden = settings["hidden_fields"] as? [String] ?? []
                for name in ["阶段","大纲级别","固定ID","父任务ID",FeishuOutline.order,parent]+(legacyOwners ? ["责任人"]:[]) {
                    if (name=="责任人" && migrateOwners || !originalFields.contains(name)),managed.contains(name),
                       let id = columns[name],!hidden.contains(id) { hidden.append(id) }
                }
                properties["hidden_fields"] = hidden
            }
            body["property"] = properties
            _ = try call(["api","PATCH",endpoint,"--data","-"],JSONSerialization.data(withJSONObject:body))
            try require(try cloud.hierarchyEnabled(viewID:viewID,parentID:parentID),"未能启用飞书层级视图，原表未移除。")
        }
        if changed {
            try cloud.write(outline,over:previous,personField:personField,statusField:statusName,kinds:kinds)
            progress?("读回确认")
            do {
                let verified = try cloud.read(required:managed,personField:personField,members:members,status:statusName,kinds:kinds)
                try require(verified.outline.lines==outline.lines,"多维表格回读的任务或父子关系与本地不一致，未记录为同步成功。")
                try require(try cloud.hierarchyEnabled(viewID:viewID,parentID:parentID),"飞书未保留层级视图，请检查多维表格。")
            } catch where !updating {
                throw Issue("已写入「\(title)」，但核对未通过。请先检查飞书中的表格，确认后选「重新关联」，避免重复新建。\n\(error.localizedDescription)",code:"feishu_verify_failed")
            }
        }
        var binding = try verifiedBinding(viewID:viewID,managed:managed,ownBook:updating ? old?.ownBook : (existing == nil))
        var warnings = [String]()
        if migrateStatus { warnings.append("已建立状态单选列，原文字列保留供核对。") }
        var titleChanged = false
        if updating,let prior = old?.localTitle,desired != prior {
            let own = binding.ownBook == true
            let goal = own ? desired:"APlus · "+String(desired.prefix(64))
            let remote = own ? bookName:title
            if remote == goal { binding.remoteTitle = goal }
            else if let remote,let known = old?.remoteTitle,remote == known || confirmTitle?(remote,goal) == true {
                do {
                    if own {
                        let path = "/open-apis/bitable/v1/apps/"+token
                        _ = try call(["api","PUT",path,"--data","-"],JSONSerialization.data(withJSONObject:["name":goal]))
                        let read = try call(["base","+base-get","--base-token",token],nil)
                        try require((read["base"] as? SheetJSON)?["name"] as? String == goal,"云端文件名尚未更新。")
                    } else {
                        _ = try call(cloud.command("+table-update")+["--name",goal],nil)
                        let read = try call(cloud.command("+table-get"),nil)
                        try require((read["table"] as? SheetJSON)?["name"] as? String == goal,"云端数据表名尚未更新。")
                        binding.name = goal
                    }
                    binding.remoteTitle = goal; titleChanged = true
                } catch {
                    warnings.append("内容已同步，标题待更新 · "+error.localizedDescription)
                    binding.localTitle = prior
                }
            } else if remote == nil || confirmTitle == nil {
                warnings.append("标题变化待核对。请在应用里确认云端名称。")
                binding.localTitle = prior; binding.remoteTitle = old?.remoteTitle
            }
        }
        if updating,changed {
            let filled = Set(fieldsToPublish.compactMap { entry -> String? in
                guard let name = entry["name"] as? String else { return nil }
                return name == "状态" ? statusName:(name=="责任人" ? personField:name)
            })
            let empty = managed.subtracting(filled).subtracting([parent,"任务名称","状态",FeishuOutline.legacyPeople])
            if !empty.isEmpty {
                do {
                    let args = ["--view-id",viewID]
                    let response = try call(cloud.command("+view-get-visible-fields")+args,nil)
                    if let order = (response["visible_fields"] as? [String]).map(cloud.logicalNames),Set(order).count==order.count,
                       order.allSatisfy({ columns[$0] != nil }),order.first == "任务名称" {
                        let result = Self.sortEmpty(order,managed:managed,empty:empty)
                        if order != result {
                            _ = try call(cloud.command("+view-set-visible-fields")+args,JSONSerialization.data(withJSONObject:["visible_fields":result.map { cloud.aliases[$0] ?? $0 }]))
                        }
                    } else { warnings.append("无法核对可见列顺序，保留飞书布局。") }
                } catch { warnings.append("任务已同步，列序未调整。"+error.localizedDescription) }
            }
        }
        binding.syncWarnings = warnings.isEmpty ? nil:warnings
        return (binding,changed || repair || titleChanged)
    }
}
