import Foundation

// Feishu Base v3 provides record matrices and stable record IDs. The hierarchy property
// is currently exposed only by the v1 view endpoint, on the same Base/table/view IDs.
struct FeishuBase {
    let call:([String],Data?) throws -> SheetJSON
    let token:String
    let table:String

    func command(_ name:String) -> [String] {
        ["base",name,"--base-token",token,"--table-id",table]
    }

    struct Contents {
        var outline:FeishuOutline
        var ids:[String:String]
        var extended:Set<String>
    }

    func read(required:Set<String>,personField:String,members:[String:FeishuMembers]?) throws -> Contents {
        var lines = [FeishuOutline.Line](), ids = [String:String](), keys = [String:String]()
        var extended = Set<String>()
        var names = FeishuOutline.names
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
            guard let fields = page["fields"] as? [String],Set(fields).count==fields.count,required.isSubset(of:Set(fields)) else {
                throw FeishuConflict(detail:"多维表格的同步字段已被改名或移除。请恢复字段后再同步。")
            }
            let columns = names.map { required.contains($0) ? fields.firstIndex(of:$0):nil }
            let unmatched = required.contains(FeishuOutline.pending) ? fields.firstIndex(of:FeishuOutline.pending):nil
            let extra = fields.indices.filter { !required.contains(fields[$0]) }
            for (recordID,values) in zip(recordIDs,rows) {
                guard !recordID.isEmpty,values.count==fields.count else { throw FeishuFailure.unavailable }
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
                let line = FeishuOutline.Line(people:people,pending:pending,cells:cells)
                guard !line.key.isEmpty,ids[line.key]==nil,keys[recordID]==nil,let order = Int(cells[18]),order>0 else {
                    throw FeishuConflict(detail:"多维表格中有新增记录、重复任务或缺失编号，已暂停同步。")
                }
                if extra.contains(where:{ !(values[$0] is NSNull) }) { extended.insert(line.key) }
                lines.append(line)
                ids[line.key] = recordID
                keys[recordID] = line.key
            }
            if !more { break }
            offset += rows.count
        }
        lines.sort { Int($0.cells[18])! < Int($1.cells[18])! }
        for i in lines.indices where !lines[i].parent.isEmpty {
            guard let parent = keys[lines[i].parent] else { throw FeishuConflict(detail:"飞书父记录指向了计划之外的任务。") }
            lines[i].cells[20] = parent
        }
        return Contents(outline:FeishuOutline(lines:lines),ids:ids,extended:extended)
    }

    func write(_ outline:FeishuOutline,over previous:Contents,personField:String) throws {
        var ids = previous.ids
        let old = Dictionary(uniqueKeysWithValues:previous.outline.lines.map { ($0.key,$0) })
        let removed = Set(ids.keys).subtracting(outline.lines.map(\.key))
        guard removed.isDisjoint(with:previous.extended) else {
            throw FeishuConflict(detail:"待移除的记录含有飞书新增字段的数据，请先核对这些记录。")
        }
        let added = outline.lines.filter { ids[$0.key]==nil }
        for first in stride(from:0,to:added.count,by:200) {
            let block = added[first..<min(first+200,added.count)]
            let values = block.map { $0.changes(from:nil,personField:personField) }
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
            var fields = prior == nil ? SheetJSON() : line.changes(from:prior,personField:personField)
            if (prior?.parent ?? "") != line.parent {
                if line.parent.isEmpty { fields[FeishuOutline.parent] = NSNull() }
                else { fields[FeishuOutline.parent] = [["id":ids[line.parent]!]] }
            }
            if !fields.isEmpty { updates[ids[line.key]!] = fields }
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
    }
}

extension FeishuSync {
    func send(_ plan:Plan,schedule:Schedule,to destination:Destination,from account:Data,preferBase:Bool = false) throws -> (binding:FeishuBinding,written:Bool) {
        var old:FeishuBinding?, existing:String?
        switch destination {
        case .update(let binding): old = binding
        case .newSheet(let url): existing = url
        case .newBook: break
        }
        guard preferBase || plan.prefersBase || old?.isBase==true || existing?.contains("/base/")==true else {
            return try sendSheet(schedule,title:plan.name,to:destination,from:account)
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
        let members = try resolveMembers(plan.tasks,previous:old?.members ?? [:])
        let outline = FeishuOutline(plan,schedule,members:members)
        let fieldsToPublish = outline.fields
        let schema = String(decoding:try JSONSerialization.data(withJSONObject:fieldsToPublish),as:UTF8.self)
        let book:String, token:String, tableID:String
        if let url = updating ? old?.book:existing {
            book = try FeishuBinding.bookURL(url,base:true)
            let id = String(book.split(separator:"/").last!)
            if book.contains("/wiki/") {
                let result = try call(["wiki","spaces","get_node","--token",id],nil)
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
            if let old,updating { tableID = old.sheetID }
            else {
                let tables = try call(["base","+table-list","--base-token",token],nil)
                guard let items = tables["tables"] as? [SheetJSON] else { throw FeishuFailure.unavailable }
                let used = Set(items.compactMap { $0["name"] as? String })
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
            let result = try call(["base","+base-create","--name",plan.name,"--time-zone","Asia/Shanghai",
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
        let cloud = FeishuBase(call:call,token:token,table:tableID)
        let info = try call(cloud.command("+table-get"),nil)
        guard let table = info["table"] as? SheetJSON,(table["id"] ?? table["table_id"]) as? String==tableID,
              let title = table["name"] as? String,let views = info["views"] as? [SheetJSON],
              let fields = info["fields"] as? [SheetJSON] else { throw FeishuFailure.unavailable }
        var columns = [String:String]()
        for field in fields {
            guard let name = field["name"] as? String,let id = (field["id"] ?? field["field_id"]) as? String else {
                throw FeishuFailure.unavailable
            }
            columns[name] = id
        }
        let legacyOwners = updating && (old?.members == nil || columns[FeishuOutline.legacyPeople] != nil ||
            fields.contains { $0["name"] as? String=="责任人" && $0["type"] as? String=="text" })
        let personField = legacyOwners ? FeishuOutline.legacyPeople:"责任人"
        var managed = Set<String>()
        var previous = FeishuBase.Contents(outline:FeishuOutline(lines:[]),ids:[:],extended:[])
        if updating,let old {
            // A 2.6 binding always published the full text-based schema. Check that
            // version before adding any missing columns or migrating people.
            managed = Set(old.syncedFields ?? FeishuOutline.names)
            guard managed.isSubset(of:Set(columns.keys)) else {
                throw FeishuConflict(detail:"多维表格的同步字段已被改名或移除。请先检查原表。")
            }
            if let field = fields.first(where:{ $0["name"] as? String==personField }),
               let kind = field["type"] as? String,kind != "user" || field["multiple"] as? Bool == false {
                throw FeishuConflict(detail:"请将「\(personField)」设为允许多选的人员字段。")
            }
            previous = try cloud.read(required:managed,personField:personField,members:old.members)
            if previous.outline.lines != outline.lines {
                guard try previous.outline.hierarchyDigest()==old.hierarchyDigest else {
                    throw FeishuConflict(detail:"飞书中的阶段、父子关系或任务顺序已有改动。未覆盖云端结构。")
                }
                let tasks = previous.outline.tasks
                guard try FeishuTable.fingerprint(tasks)==old.digest else {
                    throw FeishuConflict(detail:"云端任务有改动，请核对后合并。",remote:tasks)
                }
            }
        }
        let originalFields = managed
        var addedField = false
        for var field in fieldsToPublish {
            guard var name = field["name"] as? String else { throw FeishuFailure.unavailable }
            if name=="责任人" { name = personField; field["name"] = name }
            if managed.contains(name) { continue }
            if updating {
                guard columns[name]==nil else {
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
            guard !updating || columns[parent]==nil else {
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
        func hierarchyEnabled() throws -> Bool {
            guard let parentID else { return true }
            let result = try call(["api","GET",endpoint],nil)
            guard let view = result["view"] as? SheetJSON,view["view_id"] as? String==viewID,
                  view["view_type"] as? String=="grid" else { throw FeishuFailure.unavailable }
            let properties = view["property"] as? SheetJSON
            return (properties?["hierarchy_config"] as? SheetJSON)?["field_id"] as? String==parentID
        }
        let changed = previous.outline.lines != outline.lines || addedField
        let migrateOwners = legacyOwners && old?.members == nil
        let repair = setup || migrateOwners ? true : try !hierarchyEnabled()
        if repair {
            var properties = SheetJSON()
            if let parentID { properties["hierarchy_config"] = ["field_id":parentID] }
            var body = SheetJSON()
            if setup {
                _ = try call(cloud.command("+view-set-sort")+["--view-id",viewID,"--json",
                    #"{"sort_config":[{"field":"显示顺序","desc":false}]}"#],nil)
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
            try require(try hierarchyEnabled(),"未能启用飞书层级视图，原表未移除。")
        }
        if changed {
            try cloud.write(outline,over:previous,personField:personField)
            let verified = try cloud.read(required:managed,personField:personField,members:members)
            try require(verified.outline.lines==outline.lines,"多维表格回读的任务或父子关系与本地不一致，未记录为同步成功。")
            try require(try hierarchyEnabled(),"飞书未保留层级视图，请检查多维表格。")
        }
        let binding = FeishuBinding(book:book,sheetID:tableID,name:title,count:plan.tasks.count,
                                    digest:try FeishuTable.fingerprint(outline.tasks),synced:Date(),accountDigest:account,
                                    viewID:viewID,hierarchyDigest:try outline.hierarchyDigest(),pendingRemoval:retirement,
                                    syncedFields:managed.sorted(),members:members)
        return (binding,changed || repair)
    }
}
