import Foundation

// The simulated server uses record IDs unrelated to local task IDs and sends records
// and fields in reversed order. No test opens the user's Feishu config.
private final class TestBase {
    var names = [String]()
    var fieldIDs = [String:String]()
    func rename(_ key:String,_ name:String) {
        names[names.firstIndex(of:key)!] = name
        fieldIDs[name] = fieldIDs.removeValue(forKey:key) ?? "fld"+key
        schema[name] = schema.removeValue(forKey:key)
        schema[name]?["name"] = name
        for record in order { rows[record]![name] = rows[record]!.removeValue(forKey:key) }
    }
    var schema = [String:SheetJSON]()
    var losePeople = false
    var denyContact = false
    var sameNameDirectory:[SheetJSON]?
    var rows = [String:SheetJSON]()
    var order = [String]()
    var calls = [String]()
    var serial = 0
    var view = "vewTest"
    var property = SheetJSON()
    var loseLinks = false
    var loseView = false
    var partial = false
    var oldFile = true
    var sharedBook = false
    var title = ""
    var directory:[SheetJSON]?
    var extraCell = false
    var source = [[String]]()
    var writes = 0
    var removed = false
    var cleanupFailure = false
    var sheetDry = false
    let base = "https://example.feishu.cn/base/Base123"

    func call(_ args:[String],_ data:Data?) throws -> SheetJSON {
        func arg(_ name:String) -> String { args[args.firstIndex(of:name)!+1] }
        let action = ["base","api","drive","contact"].contains(args[0]) ? args[1]:args[0]
        calls.append(action)
        let body = try data.map { try JSONSerialization.jsonObject(with:$0) as! SheetJSON }
        let table = ["id":"tblTest","name":"项目计划"]
        switch action {
        case "+search-user":
            if denyContact { throw FeishuFailure.scope }
            let keys = arg("--queries").parts
            check(keys.count<=20 && !keys.isEmpty)
            var users = [SheetJSON]()
            for key in keys where key != "未找到" {
                if let sameNameDirectory,key == "李华" {
                    users += sameNameDirectory
                    continue
                }
                let values = ["林":"ou_A","张":"ou_B","alice@example.com":"ou_C"]
                let id = values[key] ?? "ou_U\(keys.firstIndex(of:key)!)"
                users.append(["open_id":id,"localized_name":key.contains("@") ? "Alice":key,"enterprise_email":key.contains("@") ? key:"",
                              "matched_query":key,"is_activated":true])
                if key=="同名" { users.append(["open_id":"ou_other","localized_name":key,"matched_query":key]) }
            }
            return ["users":users,"queries":keys.map { ["query":$0,"has_more":$0=="未翻完"] as SheetJSON }]
        case "+base-create","+table-create":
            title = arg("--name")
            check(names.isEmpty && data==nil)
            let schema = try JSONSerialization.jsonObject(with:Data(arg("--fields").utf8)) as! [SheetJSON]
            names = schema.map { $0["name"] as! String }
            check(names.first=="任务名称" && Set(names).count==names.count)
            for field in schema { self.schema[field["name"] as! String] = field }
            check(schema.first { $0["name"] as? String=="开始日期" }?["type"] as? String=="datetime")
            check(schema.first { $0["name"] as? String=="进度" }?["type"] as? String=="number")
            if action=="+table-create" { check(arg("--name")=="APlus · 样机 2") }
            return ["table":table,"base":["url":base,"base_token":"Base123"]]
        case "+base-get":
            check(arg("--base-token")=="Base123")
            return ["base":["base_token":"Base123","name":title]]
        case "PUT":
            check(args[2].hasSuffix("/apps/Base123"))
            title = body!["name"] as! String
            return [:]
        case "+table-list":
            if let directory { return ["tables":directory,"total":directory.count] }
            let candidates = names.isEmpty ? [["name":"APlus · 样机","id":"tblTaken"]]:[table]
            return ["tables":candidates,"total":candidates.count]
        case "+table-get":
            if args[0]=="+table-get" {
                return ["sheets":[["range":"A1:"+(extraCell ? "S":"R")+String(source.count)]]]
            }
            check(arg("--table-id")=="tblTest")
            return ["table":table,"fields":names.map { name -> SheetJSON in
                        var field = schema[name] ?? ["name":name,"type":"text"]
                        field["id"] = fieldIDs[name] ?? "fld"+name
                        return field
                    },
                    "views":view.isEmpty ? []:[["type":"grid","name":"层级计划","id":view]]]
        case "+field-create":
            let name = body!["name"] as! String
            if name=="父记录" { check(body?["link_table"] as? String=="tblTest" && body?["bidirectional"] as? Bool==false) }
            check(!names.contains(name))
            names.append(name)
            schema[name] = body
            return ["field":["id":"fld"+name]]
        case "+view-get-visible-fields":
            let hidden = property["hidden_fields"] as? [String] ?? []
            return ["visible_fields":names.filter { !hidden.contains("fld"+$0) }]
        case "+view-set-visible-fields":
            check(body?["visible_fields"] is [String])
            return [:]
        case "+view-create":
            view = "vewRepaired"
            return ["views":[["id":view]]]
        case "+view-set-sort":
            check(arg("--view-id")==view && arg("--json").contains("显示顺序"))
            return [:]
        case "PATCH":
            check(args[2].hasSuffix("/Base123/tables/tblTest/views/"+view))
            if !loseView { property = body!["property"] as! SheetJSON }
            return [:]
        case "GET":
            check(args[2].hasSuffix("/views/"+view))
            return ["view":["view_type":"grid","view_id":view,"property":property] as SheetJSON]
        case "+record-batch-create":
            writes += 1
            let records = body!["create_records"] as! [SheetJSON]
            check(records.count<=200)
            let ids = records.map { row -> String in
                serial += 1
                let key = "rec\(1000+serial)"
                order.append(key)
                rows[key] = row
                return key
            }
            return ["record_id_list":ids]
        case "+record-batch-update":
            writes += 1
            let updates = body!["update_records"] as! [String:SheetJSON]
            check(updates.count<=200)
            for (id,row) in updates {
                if let link = (row["父记录"] ?? row["APlus · 父记录"]) as? [[String:String]] {
                    check(rows[link[0]["id"]!] != nil)
                    if loseLinks { continue }
                }
                rows[id]!.merge(row) { _,value in value }
            }
            return [:]
        case "+record-delete":
            check(args.contains("--yes"))
            writes += 1
            for id in body!["record_id_list"] as! [String] {
                rows[id] = nil
                order.removeAll { $0==id }
            }
            return [:]
        case "+record-list":
            let offset = Int(arg("--offset"))!
            let ids = Array(order.reversed().dropFirst(offset).prefix(Int(arg("--limit"))!))
            let columns = Array(names.reversed())
            let values = ids.map { key -> [Any] in
                columns.map { name -> Any in
                    if ["开始日期","结束日期","目标日","实际完工"].contains(name),let date = rows[key]?[name] as? String {
                        return date+":00"
                    }
                    if name.hasPrefix("责任人"),let users = rows[key]?[name] as? [[String:String]] {
                        return losePeople ? []:Array(users.reversed())
                    }
                    // Base returns a list even for one option, independently of input encoding.
                    if schema[name]?["type"] as? String == "select" {
                        if let label = rows[key]?[name] as? String { return [label] }
                        if let items = rows[key]?[name] as? [String] { return Array(items.reversed()) }
                    }
                    return rows[key]?[name] ?? NSNull()
                }
            }
            return ["fields":columns,"data":values,"record_id_list":partial ? Array(ids.dropLast()):ids,
                    "has_more":offset+values.count<order.count]
        case "wiki": return ["node":["obj_type":"bitable","obj_token":"Base123"]]
        case "spreadsheets":
            if !oldFile { throw FeishuFailure.missingBook }
            return ["spreadsheet":["token":"Old"]]
        case "+workbook-info":
            var tabs = [[String:Any]]()
            if !removed { tabs.append(["sheet_id":"old","title":"项目计划","row_count":200,"column_count":20]) }
            if sharedBook { tabs.append(["sheet_id":"another","title":"其他资料"]) }
            return ["sheets":tabs]
        case "+cells-get":
            check(arg("--sheet-id")=="old")
            let section:SheetJSON = ["cells":source.map { $0.map { ["value":$0] } },"actual_range":arg("--range"),
                                     "row_indices":Array(1...source.count),"col_indices":FeishuTable.letters,"truncated":false]
            return ["has_more":false,"ranges":[section]]
        case "+delete":
            check(!sharedBook && arg("--type")=="sheet" && arg("--file-token")=="Old" && args.contains("--yes"))
            if cleanupFailure { throw FeishuFailure.scope }
            removed = true
            oldFile = false
            return ["deleted":true]
        case "+sheet-delete":
            check(sharedBook && arg("--sheet-id")=="old")
            if args.contains("--dry-run") { sheetDry = true; return [:] }
            check(sheetDry && args.contains("--yes"))
            removed = true
            return [:]
        default: fatalError("Unexpected command \(action)")
        }
    }
}


// Feed the real app's command lines and payloads through the signed helper's
// argument parser. No credentials, live URLs or network access are needed.
func testFeishuBaseCommands(_ plan:Plan,helper:URL) throws {
    let home = Library.root.appendingPathComponent("Feishu mock")
    try FileManager.default.createDirectory(at:home,withIntermediateDirectories:true)
    let config = #"{"apps":[{"appId":"cli_aplus_test","appSecret":"offline-placeholder","brand":"feishu","users":[{"userOpenId":"ou_aplus_test","userName":"Test"}]}]}"#
    try Data(config.utf8).write(to:home.appendingPathComponent("config.json"))
    let client = FeishuClient(executable:helper,home:home)
    let server = TestBase()
    let schedule = try Schedule(plan)
    server.source = [FeishuTable.headers]+FeishuTable(schedule).rows
    let account = Data([20])
    let old = FeishuBinding(book:"https://example.feishu.cn/sheets/Old",sheetID:"old",name:"项目计划",
                            count:plan.tasks.count,digest:try FeishuTable.fingerprint(server.source),synced:Date(),accountDigest:account)
    var commands = Set<String>()
    let engine = FeishuSync { args,input in
        let command = args.prefix(2).joined(separator:" ")
        if commands.insert(command).inserted {
            let flags = args.contains("--dry-run") ? args:args+["--dry-run"]
            let result:SheetJSON
            do { result = try client.call(flags,input) }
            catch { throw Issue("预演失败 \(command) · \(error.localizedDescription)") }
            guard let requests = result["api"] as? [SheetJSON],!requests.isEmpty else {
                throw Issue("没有收到 \(command) 的预演回执")
            }
            if args.first=="api",args[1]=="PATCH" {
                let properties = (requests[0]["body"] as? SheetJSON)?["property"] as? SheetJSON
                check((properties?["hierarchy_config"] as? SheetJSON)?["field_id"] as? String=="fld父记录")
            }
            if args.first=="base",let input {
                let source = try JSONSerialization.jsonObject(with:input) as! NSDictionary
                check(requests.first?["body"] as? NSDictionary==source,command)
            }
        }
        return try server.call(args,input)
    }
    let result = try engine.send(plan,schedule:schedule,to:.update(old),from:account)
    check(result.binding.count==plan.tasks.count && !server.removed)
    check(try !engine.send(plan,schedule:schedule,to:.update(result.binding),from:account).written)
    try engine.removeOriginal(result.binding.pendingRemoval!)
    check(server.removed)
    var fewer = plan
    fewer.tasks.removeLast()
    _ = try engine.send(fewer,schedule:Schedule(fewer),to:.update(result.binding),from:account)
    let files = try FileManager.default.contentsOfDirectory(atPath:home.path)
    check(!files.contains { $0.hasSuffix(".json") && $0 != "config.json" })
    print("Feishu offline: \(commands.count) command shapes validated with the signed CLI, \(server.source.count-1) tasks, \(server.serial) records, original removed only on simulated server")
}

func testFeishuBase() throws {
    let acct = Data([21])
    let start = try Day("2026-12-14")
    let phase = "样机／开发"
    var plan = Plan(version:4,name:"样机",start:start,nextId:90,tasks:[
        Task(id:81,title:"总装",phase:phase,owner:"林",progress:100),
        Task(id:42,title:"打样",phase:phase,progress:30,parentId:81,due:start+3),
        Task(id:9,title:"回板",phase:phase,note:"=1+2",parentId:42),
        Task(id:7,title:"抽检",phase:phase,parentId:9),
        Task(id:86,title:"交付",phase:"交付",duration:0,unscheduled:true)])
    let original = plan

    // Simulate a real team file: many data tables, several with similar names,
    // and employee-maintained rows with attachments, formulas and no APlus ID.
    do {
        let mock = TestBase(), person = FeishuAccount(name:"测试",digest:acct,ready:true)
        mock.directory = (1...14).map { ["id":"tbl\($0)","name":"计划 \($0)","records_count":$0] as SheetJSON }
        mock.directory!.append(["table_id":"tblTest","name":"项目计划","records_count":218])
        let link = mock.base+"?table=tblTest"
        let db = try Library(), file = Library.root.appendingPathComponent("在已有表同步.aproj")
        let first = try db.save(plan,end:Schedule(plan).end,to:file,source:"测试",summary:"准备")
        var sync = FeishuSync(call:mock.call)
        func cli(_ args:String...) throws -> SheetJSON {
            try syncCommand(args,account:{ person },using:sync)
        }
        let result = try cli("--tables",mock.base)
        let items = result["tables"] as! [SheetJSON]
        check(items.count==15 && result["selectedID"]==nil && items.last!["url"] as? String==link)
        check(items.last!["count"] as? Int==218 && mock.calls==["+base-get","+table-list"])
        check(try cli("--tables",link+"&view=old")["selectedID"] as? String=="tblTest")
        check(try sync.tableDirectory("https://example.feishu.cn/wiki/Team").tables.last?.url=="https://example.feishu.cn/wiki/Team?table=tblTest")
        rejects { _ = try cli("--tables",link+"&table=tbl2") }
        rejects { _ = try cli("--tables",mock.base+"?table=gone") }
        rejects { _ = try cli("--tables",mock.base,"--new") }
        rejects { _ = try cli(file.path,"--append-to",mock.base) }
        rejects { _ = try cli(file.path,"--reconnect",mock.base) }
        rejects { _ = try cli(file.path,"--to",link,"--append-to",link) }
        let calls = mock.calls
        check(try cli(file.path,"--append-to",link,"--dry-run")["action"] as? String=="append_table")
        check(mock.calls==calls && mock.writes==0 && !mock.calls.contains("+table-create"))
        mock.names = ["任务描述","预计完成日期","任务执行人","附件","进展","父记录","公式","开始日期","最新进展记录"]
        for (name,kind) in zip(mock.names,["text","datetime","user","attachment","select","text","formula","datetime","text"]) {
            mock.schema[name] = ["name":name,"type":kind,"multiple":kind=="user"]
        }
        for n in 1...218 {
            let id = "other\(n)"
            mock.order.append(id)
            mock.rows[id] = ["任务描述":n==1 ? "总装":"原计划\(n)","进展":"进行中","附件":[["name":"原资料"]],"公式":n,"父记录":"旧值"]
        }
        let untouched = try JSONSerialization.data(withJSONObject:mock.rows,options:.sortedKeys)
        var confirmations = 0
        sync.confirmTable = { title,detail in
            check(title.contains("项目计划") && detail.contains("任务名称 → 任务描述") && detail.contains("补充") && detail.contains("下次点同步"))
            check(detail.contains("保留原「进展」列，任务状态写入「APlus · 状态」"))
            confirmations+=1;return false
        }
        rejects { _ = try cli(file.path,"--append-to",link) }
        check(confirmations==1 && mock.names.count==9 && mock.writes==0)
        check(try db.feishu(for:file)==nil)
        sync.confirmTable = { _,_ in confirmations+=1;return true }
        let published = try cli(file.path,"--append-to",link,"--if-match",first.projectRevision)
        let binding = try db.feishu(for:file)!
        check(binding.tableRecords?.count==8 && binding.sheetID=="tblTest" && mock.order.count==226)
        check(published["written"] as? Bool==true && confirmations==2 && binding.ownBook==false)
        let other = Library.root.appendingPathComponent("相同模板的另一个项目.aproj")
        var sibling = plan; sibling.name = "另一项目"
        _ = try db.save(sibling,end:Schedule(sibling).end,to:other,source:"测试",summary:"来自同一模板")
        rejects { _ = try cli(other.path,"--append-to",link) }
        check(try db.feishu(for:other)==nil && mock.order.count==226)
        sibling.tasks[1].due = nil
        _ = try db.save(sibling,end:Schedule(sibling).end,to:other,expected:Data(contentsOf:other),source:"测试",summary:"目标日清空")
        rejects { _ = try cli(other.path,"--reconnect",link) }
        check(try db.feishu(for:other)==nil)
        sibling.tasks = plan.tasks
        sibling.tasks[2].note = ""
        _ = try db.save(sibling,end:Schedule(sibling).end,to:other,expected:Data(contentsOf:other),source:"测试",summary:"清空备注")
        rejects { _ = try cli(other.path,"--reconnect",link) }
        check(try db.feishu(for:other)==nil)
        let main = binding.tableRecords!["81"]!, second = binding.tableRecords!["9"]!
        check(mock.rows[main]?["任务描述"] as? String=="总装" && mock.rows[second]?["最新进展记录"] as? String=="=1+2")
        let written = mock.writes
        mock.schema["APlus · 状态"]?["multiple"] = nil
        mock.rows["other1"]!["APlus · 父记录"] = [SheetJSON]()
        sibling.tasks = plan.tasks
        _ = try db.save(sibling,end:Schedule(sibling).end,to:other,expected:Data(contentsOf:other),source:"测试",summary:"恢复备注")
        check(try cli(other.path,"--reconnect",link)["written"] as? Bool==false)
        try db.bindFeishu(nil,for:other)
        mock.rows["other1"]!["APlus · 父记录"] = nil
        check(try cli(file.path)["written"] as? Bool==false && mock.writes==written)
        check(try cli(file.path,"--append-to",link)["written"] as? Bool==false && mock.writes==written)
        check(try cli(file.path,"--reconnect",link)["written"] as? Bool==false && mock.writes==written)
        mock.rename(FeishuBase.marker,"团队编号")
        rejects { _ = try cli(other.path,"--append-to",link) }
        let wiki = "https://example.feishu.cn/wiki/Team?table=tblTest"
        check(try cli(file.path,"--append-to",wiki)["written"] as? Bool==false)
        check(try cli(file.path,"--reconnect",link)["written"] as? Bool==false)
        check(mock.writes==written && mock.order.count==226 && !mock.names.contains(FeishuBase.marker))
        mock.rename("团队编号",FeishuBase.marker)
        mock.rename("任务描述","工作内容")
        var edited = plan
        edited.tasks[0].title = "仅更改本计划"
        _ = try db.save(edited,end:Schedule(edited).end,to:file,expected:first,source:"测试",summary:"改名")
        rejects { _ = try cli(file.path,"--reconnect",wiki) }
        check(mock.writes==written)
        check(try cli(file.path,"--append-to",wiki)["written"] as? Bool==true)
        check(try cli(file.path)["written"] as? Bool==false)
        check(mock.writes==written+1 && mock.order.count==226 && mock.rows[main]?["工作内容"] as? String=="仅更改本计划")
        check(confirmations==2)
        check(try db.feishu(for:file)?.tableRecords==binding.tableRecords)
        mock.rename("工作内容","任务描述")
        let otherRows = mock.rows.filter { $0.key.hasPrefix("other") }
        check(try JSONSerialization.data(withJSONObject:otherRows,options:.sortedKeys)==untouched)
        check(!mock.calls.contains { ["+table-create","+table-update","+base-create","+view-create","+view-set-sort","PATCH","PUT","+record-delete"].contains($0) })
        mock.rows[main]![FeishuBase.marker] = NSNull()
        rejects { _ = try cli(file.path) }
        for id in binding.tableRecords!.values { mock.rows[id]![FeishuBase.marker] = NSNull() }
        rejects { _ = try cli(file.path,"--append-to",wiki) }
        rejects { _ = try cli(file.path,"--reconnect",link) }
        check(mock.writes==written+1 && mock.order.count==226)
        check(try db.feishu(for:file)?.tableRecords==binding.tableRecords)
        for (key,id) in binding.tableRecords! { mock.rows[id]![FeishuBase.marker] = key }
        // A network failure leaves just the parent link of the newly created row
        // unwritten. Retrying must not duplicate that row or claim an unrelated row.
        let prior = try Data(contentsOf:file)
        try edited.change("add",fields:["title":"新增确认","parent":"81"])
        _ = try db.save(edited,end:Schedule(edited).end,to:file,expected:prior,source:"测试",summary:"加子任务")
        mock.loseLinks = true
        rejects { _ = try cli(file.path) }
        check(mock.order.count==227)
        mock.loseLinks = false
        check(try cli(file.path)["written"] as? Bool==true && mock.order.count==227)
        check(try cli(file.path)["written"] as? Bool==false && mock.order.count==227)
        print("Base selection: 15 tables, explicit URL, wiki, cancel, 218 unmanaged records, 8 managed, no duplicate, stable IDs and missing marker OK")
    }

    // A previous client updated the cloud but did not persist its receipt.
    // A match must include the entire saved intermediate version, not just IDs.
    do {
        let db = try Library(),mock = TestBase(),engine = FeishuSync(call:mock.call)
        let file = Library.root.appendingPathComponent("断点续传.aproj")
        var sample = original, bytes:Data?
        func checkpoint() throws -> FeishuSnapshot {
            let schedule = try Schedule(sample)
            bytes = try db.save(sample,end:schedule.end,to:file,expected:bytes,source:"测试",summary:"同步")
            return try FeishuSnapshot(file:file,plan:sample,schedule:schedule,bytes:bytes!,library:db)
        }
        let first = try checkpoint().publish(to:.newBook,from:acct,using:engine)
        sample.tasks.append(Task(id:90,title:"新增检查项",owner:"张",note:"等待回板")); sample.nextId += 1
        let second = try checkpoint()
        _ = try engine.send(sample,schedule:second.schedule,to:.update(first.binding),from:acct)
        sample.tasks[3].progress = 50
        let third = try checkpoint()
        let writes = mock.writes
        mock.rows["rec1005"]?["任务描述"] = "同事在飞书里改过"
        rejects { _ = try third.publish(to:.update(first.binding),from:acct,using:engine) }
        check(mock.writes==writes)
        mock.rows["rec1005"]?["任务描述"] = "=1+2"
        let restored = try third.publish(to:.update(first.binding),from:acct,using:engine)
        check(restored.written && restored.binding.count==6 && mock.rows["rec1005"]?["状态"] as? [String]==["进行中"])
        check(mock.rows["rec1005"]?["进度"] as? Double==0.5 && sample.tasks[2].progress==0)
        let verified = try FeishuSnapshot(file:file,plan:sample,schedule:third.schedule,bytes:bytes!,library:db)
        check(try !verified.publish(to:.update(restored.binding),from:acct,using:engine).written)
    }

    // Interrupted update on a legacy binding: the records arrived, their links
    // did not, and more work was saved locally before the next sync.
    do {
        let db = try Library(), mock = TestBase(), engine = FeishuSync(call:mock.call)
        let file = Library.root.appendingPathComponent("原表重试.aproj")
        var sample = Plan(name:"原表重试",start:start,nextId:87,tasks:(1...86).map { i in
            Task(id:i,title:"检查 \(i)",phase:"阶段 \((i-1)*10/86)",owner:"林")
        })
        var bytes:Data?
        func save() throws -> FeishuSnapshot {
            let schedule = try Schedule(sample)
            bytes = try db.save(sample,end:schedule.end,to:file,expected:bytes,source:"测试",summary:"修改任务")
            return try FeishuSnapshot(file:file,plan:sample,schedule:schedule,bytes:bytes!,library:db)
        }
        var old = try save().publish(to:.newBook,from:acct,using:engine).binding
        old.fieldIDs = nil
        try db.bindFeishu(old,for:file)
        sample.tasks += (87...92).map { i in Task(id:i,title:"补充 \(i)",phase:"补充 \((i-87)/3)",owner:"张") }
        sample.nextId = 93
        let middle = try save()
        mock.loseLinks = true
        rejects { _ = try middle.publish(to:.update(old),from:acct,using:engine) }
        check(try db.feishu(for:file)==old)
        mock.loseLinks = false
        let ids = mock.order
        let inserted = ids.first { mock.rows[$0]?["固定ID"] as? String=="92" }!
        check(ids.count==104 && mock.rows[inserted]?["父记录"]==nil)
        for index in [0,1,2,3,10,11,12] { sample.tasks[index].progress = 100 }
        sample.tasks[0].owner = "张"
        let latest = try save()
        let writes = mock.writes
        mock.rows[inserted]?["责任人"] = [["id":"ou_unexpected"]]
        rejects { _ = try latest.publish(to:.update(old),from:acct,using:engine) }
        check(try mock.writes==writes && db.feishu(for:file)==old)
        mock.rows[inserted]?["责任人"] = [["id":"ou_B"]]
        let result = try latest.publish(to:.update(old),from:acct,using:engine)
        check(result.written && result.binding.link==old.link && result.binding.count==92)
        check(mock.order==ids && mock.rows[inserted]?["父记录"] != nil)
        check(mock.rows.values.filter { $0["进度"] as? Double==1 && $0["序号"] != nil }.count==7)
        let now = try FeishuSnapshot(file:file,plan:sample,schedule:latest.schedule,bytes:bytes!,library:db)
        check(try !now.publish(to:.update(result.binding),from:acct,using:engine).written)

        // Alter both order columns, one parent and a derived stage total.
        // The CLI must recover the same base even with a newer local edit.
        mock.rows[inserted]?["序号"] = 1
        mock.rows[inserted]?["显示顺序"] = NSNull()
        mock.rows[inserted]?["父记录"] = NSNull()
        mock.rows[ids[0]]?["进度"] = 0.01
        sample.tasks[91].progress = 80
        _ = try save()
        let actor = FeishuAccount(name:"离线测试",digest:acct,ready:true)
        let recovered = try syncCommand([file.path],account:{ actor },using:engine)
        check(recovered["written"] as? Bool==true && recovered["url"] as? String==old.link?.absoluteString)
        check(mock.rows[inserted]?["序号"] as? Int==92 && mock.rows[inserted]?["进度"] as? Double==0.8)
        check(mock.rows[inserted]?["显示顺序"] as? Int==104 && mock.order==ids)
        check(mock.calls.filter { $0=="+base-create" }.count==1 && !mock.calls.contains("+record-delete"))
        print("2.13.11 · 86→92 tasks, 12 phases, interrupted hierarchy, people, CLI recovery and stable record IDs OK")
    }

    // Exercise the same command boundary used by agents, including reentry from a second publisher.
    do {
        let db = try Library(), mock = TestBase()
        let file = Library.root.appendingPathComponent("Agent 同步.aproj")
        let first = try db.save(plan,end:Schedule(plan).end,to:file,source:"测试",summary:"准备项目")
        let actor = FeishuAccount(name:"离线测试",digest:acct,ready:true)
        var logins = 0
        func run(_ options:String...) throws -> SheetJSON {
            try syncCommand([file.path]+options,account:{ logins+=1; return actor },using:FeishuSync(call:mock.call))
        }
        let preview = try run("--dry-run")
        check(logins==0 && mock.calls.isEmpty && preview["action"] as? String=="new_book")
        check(preview["type"] as? String=="base" && preview["recordCount"] as? Int==8)
        check(preview["revision"] as? String==first.projectRevision)
        check((preview["fields"] as! [String]).contains("父记录"))
        check(try db.feishu(for:file)==nil)
        rejects { _ = try run("--if-match","old") }
        check(logins==0 && mock.calls.isEmpty)
        let publishing = FeishuSync { args,bytes in
            if args.contains("+base-create") {
                do { _ = try run(); fatalError("concurrent publication") }
                catch let issue as Issue { check(issue.code=="feishu_busy") }
                var edited = original
                edited.tasks[0].title = "同步中修改"
                _ = try db.save(edited,end:Schedule(edited).end,to:file,expected:first,source:"测试",summary:"后台编辑")
            }
            return try mock.call(args,bytes)
        }
        let created = try syncCommand([file.path,"--if-match",first.projectRevision],account:{ actor },using:publishing)
        check(created["synced"] as? Bool==true && created["localChanged"] as? Bool==true)
        check(created["url"] as? String==mock.base+"?table=tblTest&view=vewTest")
        check(mock.rows["rec1003"]?["任务名称"] as? String=="总装")
        let status = try run("--status")
        check(status["bound"] as? Bool==true && status["lastRevision"] as? String==first.projectRevision)
        check(status["localChanged"] as? Bool==true && status["accountMatches"] as? Bool==true)
        let changed = try run()
        check(changed["written"] as? Bool==true && mock.rows["rec1003"]?["任务名称"] as? String=="同步中修改")
        let writes = mock.writes
        check(try run()["written"] as? Bool==false && mock.writes==writes)
        check(mock.calls.filter { $0=="+base-create" }.count==1)
        let existing = mock.base+"?table=tblTest&view=vewTest"
        let callsBeforeUnbind = mock.calls.count, loginBeforeUnbind = logins
        let originalBytes = try Data(contentsOf:file)
        rejects { _ = try run("--unbind","--new") }
        rejects { _ = try run("--unbind","--if-match","old") }
        check(try run("--unbind","--dry-run")["bound"] as? Bool==true)
        check(try db.feishu(for:file) != nil)
        check(try run("--unbind","--if-match",originalBytes.projectRevision)["saved"] as? Bool==true)
        check(try run("--unbind")["changed"] as? Bool==false)
        check(try db.feishu(for:file)==nil)
        check(try Data(contentsOf:file)==originalBytes)
        check(mock.calls.count==callsBeforeUnbind && logins==loginBeforeUnbind)
        let beforeReconnect = mock.calls.count
        let dry = try run("--dry-run","--reconnect",existing)
        check(dry["action"] as? String=="reconnect" && mock.calls.count==beforeReconnect)
        rejects { _ = try run("--new","--reconnect",existing) }
        rejects { _ = try run("--to",existing,"--reconnect",existing) }
        rejects { _ = try run("--reconnect",mock.base+"?table=missing") }
        check(try db.feishu(for:file)==nil)
        let restored = try run("--reconnect",existing)
        check(restored["written"] as? Bool==false && restored["boundURL"] as? String==existing)
        check(try db.feishu(for:file)?.ownBook==true)
        check(try run()["written"] as? Bool==false)
        let restoredLink = try db.feishu(for:file)
        let previousView = mock.property
        mock.property = [:]
        rejects { _ = try run("--reconnect",mock.base) }
        mock.property = previousView
        mock.rows["rec1003"]?["任务名称"] = "云端修改"
        rejects { _ = try run("--reconnect",existing) }
        check(try db.feishu(for:file)==restoredLink)
        let readOnly:Set<String> = ["+base-get","+table-list","+table-get","+record-list","+search-user","GET"]
        check(mock.calls.dropFirst(beforeReconnect).allSatisfy(readOnly.contains))
        print("2.13.1 · verified reconnect without cloud writes, divergent records and missing view keep original binding OK")
        rejects { _ = try run() }
        check(mock.writes==writes)
        let wrong = FeishuAccount(name:"其他账号",digest:Data([8]),ready:true)
        rejects { _ = try syncCommand([file.path],account:{ wrong },using:FeishuSync(call:mock.call)) }
        let other = TestBase()
        let result = try syncCommand([file.path,"--to",other.base+"?table=existing"],account:{ actor },using:FeishuSync(call:other.call))
        check(result["action"] as? String=="new_table" && other.calls.contains("+table-create"))
        check(mock.rows["rec1003"]?["任务名称"] as? String=="云端修改")
        var empty = original; empty.tasks = []
        _ = try db.save(empty,end:empty.start,to:file,expected:Data(contentsOf:file),source:"测试",summary:"空计划")
        check(try run("--dry-run")["requiredFlags"] as? [String]==["--allow-empty"])
        rejects { _ = try run() }
        check(try syncCommand([file.path,"--allow-empty"],account:{ actor },using:FeishuSync(call:other.call))["synced"] as? Bool==true)
        check(other.rows.isEmpty)
        let upgrade = TestBase()
        _ = try db.save(original,end:Schedule(original).end,to:file,expected:Data(contentsOf:file),source:"测试",summary:"升级绑定")
        upgrade.source = [FeishuTable.headers]+FeishuTable(try Schedule(original)).rows
        let legacy = FeishuBinding(book:"https://example.feishu.cn/sheets/Old",sheetID:"old",name:"项目计划",
                                    count:plan.tasks.count,digest:try FeishuTable.fingerprint(upgrade.source),synced:Date(),accountDigest:acct)
        try db.bindFeishu(legacy,for:file)
        check(try run("--dry-run")["requiredFlags"] as? [String]==["--replace-sheet"])
        rejects { _ = try run() }
        let receipt = try syncCommand([file.path,"--replace-sheet"],account:{ actor },using:FeishuSync(call:upgrade.call))
        check(receipt["synced"] as? Bool==true && receipt["pendingRemoval"] as? Bool==false && upgrade.removed)
        check(try db.feishu(for:file)?.pendingRemoval==nil)
        print("2.8: CLI publish, binding, stale revision, live editing, reentry, conflict, rebind and explicit migration OK")
    }
    if let binary = ProcessInfo.processInfo.environment["APLUS_PROJECT_BIN"] {
#if os(Windows)
        let helper = URL(fileURLWithPath:binary).deletingLastPathComponent().appendingPathComponent("lark-cli.exe")
#else
        let helper = URL(fileURLWithPath:binary).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Helpers/lark-cli")
#endif
        if FileManager.default.isExecutableFile(atPath:helper.path) { try testFeishuBaseCommands(plan,helper:helper) }
    }
    // Earlier bindings didn't retain field IDs. Two titles deliberately
    // overlap: mapping the note first by its old name would overwrite the title.
    do {
        let server = TestBase()
        let engine = FeishuSync(call:server.call)
        var sample = original
        sample.version = 5
        sample.tasks[3].parentId = 42
        sample.tasks[4].unscheduled = nil
        sample.tasks[4].progress = 100
        sample.tasks[4].actual = start
        sample.fields = ProjectFields(names:["title":"任务描述","note":"最新进展记录","owner":"任务执行人",
                                             "status":"进展","end":"预计完成日期","actual":"实际完成日期"])
        let initial = try engine.send(sample,schedule:Schedule(sample),to:.newBook,from:acct)
        var before = initial.binding
        check(before.fieldIDs?["任务名称"]=="fld任务名称")
        before.fieldIDs = nil
        for (from,to) in [("任务描述","最新进展记录"),("任务名称","任务描述"),("责任人","任务执行人"),
                          ("状态","进展"),("结束日期","预计完成日期"),("实际完工","实际完成日期")] {
            server.rename(from,to)
        }
        func publish(_ saved:FeishuBinding) throws -> FeishuBinding {
            try engine.send(sample,schedule:Schedule(sample),to:.update(saved),from:acct).binding
        }
        let n = server.writes
        var saved = try publish(before)
        check(server.writes==n && saved.fieldIDs==initial.binding.fieldIDs)
        // Older migrations kept both the retired text column and the active
        // single-select in the receipt. Only the renamed single-select remains.
        var migrated = before
        migrated.statusColumn = "状态（单选）"
        migrated.syncedFields?.append("状态（单选）")
        let names = server.names, records = server.order
        let matched = try publish(migrated)
        check(server.writes==n && matched.link==before.link && matched.statusColumn=="状态（单选）")
        check(matched.fieldIDs?["状态（单选）"]=="fld状态" && matched.syncedFields?.contains("状态")==false)
        sample.tasks[2].progress = 20
        let updated = try publish(migrated)
        check(server.rows["rec1005"]?["进展"] as? [String]==["进行中"])
        check(server.rows["rec1005"]?["进度"] as? Double==0.2)
        check(server.names==names && server.order==records && updated.link==before.link)
        let writesAfterUpdate = server.writes
        check(try publish(updated).fieldIDs==matched.fieldIDs && server.writes==writesAfterUpdate)
        server.schema["进展"]?["multiple"] = true
        rejects { _ = try publish(migrated) }
        server.schema["进展"]?["multiple"] = false
        server.rows["rec1005"]?["进展"] = ["受阻"]
        rejects { _ = try publish(updated) }
        server.rows["rec1005"]?["进展"] = ["进行中"]
        server.rename("进展","现场状态")
        do {
            _ = try publish(migrated)
            check(false,"an unknown single-select must not be guessed")
        } catch let conflict as FeishuConflict {
            check(conflict.detail.contains("进展") && conflict.detail.contains("未改动云表"))
        }
        check(try publish(updated).fieldIDs==matched.fieldIDs)
        server.rename("现场状态","进展")
        server.fieldIDs["进展"] = "fldReplacement"
        rejects { _ = try publish(updated) }
        server.fieldIDs["进展"] = "fld状态"
        check(server.writes==writesAfterUpdate && server.names==names)
        sample.tasks[2].progress = 0
        _ = try publish(updated)
        print("Feishu Base · migrated status alias, progress, lost backup, repeat sync and column conflicts OK")
        sample.tasks[2].title = "更新板卡"
        sample.tasks[2].note = "仅修改备注的内容"
        sample.tasks[2].owner = "张"
        sample.tasks[2].duration += 2
        sample.tasks[2].progress = 10
        saved = try publish(saved)
        check(server.rows["rec1005"]?["任务描述"] as? String=="更新板卡")
        check(server.rows["rec1005"]?["最新进展记录"] as? String=="仅修改备注的内容")
        check(server.rows["rec1005"]?["进展"] as? [String]==["进行中"])
        check(server.rows["rec1005"]?["任务执行人"] as? [[String:String]]==[["id":"ou_B"]])
        check(!server.names.contains("任务名称") && !server.names.contains("状态"))
        server.rename("任务描述","检查事项")
        server.rename("最新进展记录","现场记录")
        sample.tasks.append(Task(id:90,title:"新增检查项",note:"记录样品")); sample.nextId += 1
        saved = try publish(saved)
        check(server.rows["rec1009"]?["检查事项"] as? String=="新增检查项")
        check(server.rows["rec1009"]?["现场记录"] as? String=="记录样品")
        let writes = server.writes
        server.fieldIDs["检查事项"] = "fldDifferent"
        rejects { _ = try publish(saved) }
        server.fieldIDs["检查事项"] = "fld任务名称"
        server.rows["rec1005"]!["现场记录"] = "其他成员编辑"
        rejects { _ = try publish(saved) }
        rejects { _ = try publish(before) }
        check(server.writes==writes)
        print("Feishu Base · overlapping project aliases, stable field IDs, insert, rename, removed IDs and changed remote cells OK")
    }
    let remote = TestBase()
    func send(_ dest:FeishuSync.Destination,_ client:TestBase = remote) throws -> (binding:FeishuBinding,written:Bool) {
        try FeishuSync(call:client.call).send(plan,schedule:Schedule(plan),to:dest,from:acct)
    }
    check(try FeishuBinding.bookURL(remote.base+"?table=tblTest&view=vew",base:true)==remote.base)
    rejects { _ = try FeishuBinding.bookURL("https://evilfeishu.cn/base/ID",base:true) }
    rejects { _ = try FeishuBinding.bookURL("https://example.feishu.cn/sheets/ID",base:true) }
    let expected = [FeishuTable.headers]+FeishuTable(try Schedule(plan)).rows
    let local = FeishuOutline(plan,try Schedule(plan))
    check(plan.hasTaskHierarchy && local.lines.count==8 && local.tasks==expected)
    check(local.lines.map(\.parent)==["","g:81:0","g:81:1","81","42","42","","g:86:0"])
    check(local.lines[5].cells[19]=="样机 › 开发 › 总装 › 打样 › 回板")
    check(local.lines[5].cells[16]=="9" && local.lines[4].cells[1]=="回板")
    var binding = try send(.newBook).binding
    check(binding.isBase && binding.count==5 && remote.rows.count==8)
    check(remote.schema["责任人"]?["type"] as? String=="user" && remote.schema["责任人"]?["multiple"] as? Bool==true)
    check(!remote.names.contains("受阻原因") && !remote.names.contains("实际完工") && !remote.names.contains("前置任务"))
    check(remote.names.contains("上级路径") && remote.names.contains("目标日"))
    check(binding.link?.absoluteString==remote.base+"?table=tblTest&view=vewTest")
    check(try JSONDecoder().decode(FeishuBinding.self,from:JSONEncoder().encode(binding))==binding)
    check(try binding.digest==FeishuTable.fingerprint(expected))
    check((remote.property["hierarchy_config"] as? [String:String])?["field_id"]=="fld父记录")
    let unchanged = remote.writes
    check(try !send(.update(binding)).written && remote.writes==unchanged)
    plan.tasks[2].owner = "张"
    plan.tasks[2].parentId = 81
    binding = try send(.update(binding)).binding
    check(remote.rows["rec1005"]?["责任人"] as? [[String:String]]==[["id":"ou_B"]])
    check((remote.rows["rec1005"]?["父记录"] as? [[String:String]])==[["id":"rec1003"]])
    check(remote.serial==8 && remote.writes==unchanged+1)
    let base = plan
    remote.rows["rec1004"]!["进度"] = 0.66
    remote.rows["rec1004"]!["序号"] = 5
    remote.rows["rec1004"]!["大纲级别"] = 1
    remote.rows["rec1004"]!["显示顺序"] = 8
    remote.rows["rec1004"]!["父记录"] = NSNull()
    do {
        _ = try send(.update(binding))
        fatalError("must review remote progress")
    } catch let conflict as FeishuConflict {
        let feedback = try FeishuFeedback(conflict.remote!,binding:binding,base:base,current:plan)
        check(feedback.plan.tasks[1].progress==66)
        plan = feedback.plan
        binding = try send(.update(feedback.reviewed)).binding
    }
    let prior = remote.rows["rec1004"]!["父记录"] as! [[String:String]]
    let writesBeforeRepair = remote.writes
    remote.rows["rec1001"]!["任务描述"] = "阶段上的手写备注"
    rejects { _ = try send(.update(binding)) }
    remote.rows["rec1001"]!["任务描述"] = NSNull()
    remote.rows["rec1005"]!["固定ID"] = "42"
    rejects { _ = try send(.update(binding)) }
    remote.rows["rec1005"]!["固定ID"] = "9"
    check(remote.writes==writesBeforeRepair)
    remote.rows["rec1004"]!["父记录"] = NSNull()
    remote.rows["rec1001"]!["进度"] = 0.42
    remote.rows["rec1005"]!["显示顺序"] = 1
    let repaired = try send(.update(binding))
    check(repaired.written && repaired.binding.link==binding.link && remote.serial==8)
    check(remote.rows["rec1004"]!["父记录"] as? [[String:String]]==prior)
    check(remote.rows["rec1005"]!["显示顺序"] as? Int==5)
    check(try !send(.update(repaired.binding)).written)
    binding = repaired.binding
    remote.property = [:]
    check(try send(.update(binding)).written && !remote.property.isEmpty)
    remote.view = ""
    binding = try send(.update(binding)).binding
    check(binding.viewID=="vewRepaired" && remote.serial==8)
    remote.partial = true
    rejects { _ = try send(.update(binding)) }
    remote.partial = false
    remote.names.append("协作备注")
    remote.rows["rec1006"]!["协作备注"] = "保留"
    plan.tasks.remove(at:3)
    rejects { _ = try send(.update(binding)) }
    remote.rows["rec1006"]!["协作备注"] = nil
    binding = try send(.update(binding)).binding
    check(remote.rows.count==7 && remote.rows["rec1006"]==nil)
    plan.tasks = [Task(id:81,title:"总装")]
    binding = try send(.update(binding)).binding
    check(!plan.hasTaskHierarchy && remote.rows.count==1 && remote.rows["rec1003"]?["父记录"] is NSNull)
    plan.tasks = []
    binding = try send(.update(binding)).binding
    check(binding.count==0 && remote.rows.isEmpty && binding.isBase)

    plan = original
    do {
        let company = TestBase()
        var custom = original
        var schema = ProjectFields()
        schema.statesByName["进行中"] = "closed"
        schema.columns = [
            ProjectColumn(id:"field-kind",name:"验证项目",kind:.multiple,options:[FieldOption(id:"one",name:"防水"),FieldOption(id:"two",name:"防尘")]),
            ProjectColumn(id:"field-level",name:"优先级",kind:.single,options:[FieldOption(id:"high",name:"高"),FieldOption(id:"low",name:"低")])
        ]
        try custom.configureFields(schema)
        try custom.change("update",id:custom.tasks[0].id,fields:["field-kind":"防水,防尘","field-level":"高","owner":"林"])
        let engine = FeishuSync(call:company.call)
        let first = try engine.send(custom,schedule:Schedule(custom),to:.newBook,from:acct).binding
        check(company.schema["状态"]?["type"] as? String=="select" && company.schema["状态"]?["multiple"] as? Bool==false)
        check(company.schema["验证项目"]?["multiple"] as? Bool==true)
        check(company.rows.values.allSatisfy { row in
            guard let status = row["状态"] as? [String],status.count == 1 else { return false }
            return ["未开始","closed","已完成"].contains(status[0])
        })
        check(company.rows["rec1003"]?["优先级"] as? [String] == ["高"])
        check(try !engine.send(custom,schedule:Schedule(custom),to:.update(first),from:acct).written)
        let writesBefore = company.writes
        company.rows["rec1003"]?["状态"] = ["已完成","未开始"]
        rejects { _ = try engine.send(custom,schedule:Schedule(custom),to:.update(first),from:acct) }
        company.rows["rec1003"]?["状态"] = ["未开始"]
        company.rows["rec1003"]?["优先级"] = ["高","低"]
        rejects { _ = try engine.send(custom,schedule:Schedule(custom),to:.update(first),from:acct) }
        company.rows["rec1003"]?["优先级"] = ["高"]
        company.schema["状态"]?["multiple"] = true
        rejects { _ = try engine.send(custom,schedule:Schedule(custom),to:.update(first),from:acct) }
        company.schema["状态"]?["multiple"] = false
        check(company.writes == writesBefore)
        try custom.change("update",id:custom.tasks[0].id,fields:["field-level":"低"])
        try custom.change("update",id:custom.tasks[3].id,fields:["progress":"45"])
        custom.name = "新交付版"
        custom.tasks[0].owner = "未找到"
        let second = try engine.send(custom,schedule:Schedule(custom),to:.update(first),from:acct).binding
        check(company.title == custom.name)
        check(company.rows["rec1003"]?["优先级"] as? [String] == ["低"])
        check(company.rows["rec1003"]?["状态"] as? [String] == ["closed"])
        let member = second.members![String(custom.tasks[0].id)]!
        check(member.ids == ["ou_A"] && member.pending=="未找到" && member.reasons?["未找到"] != nil)
        check(FeishuSync.sortEmpty(["任务名称","责任人","人工列","状态","进度"],managed:["任务名称","责任人","状态","进度"],empty:["责任人"]) == ["任务名称","状态","人工列","进度","责任人"])
        var review = FeishuSync(call:company.call)
        review.inspectPeople = { _ in false }
        let writes = company.writes
        rejects { _ = try review.send(custom,schedule:Schedule(custom),to:.update(second),from:acct) }
        check(company.writes == writes)
        print("2.13 · status options, multi-choice, title verification, retained people and stable visible order OK")
    }
    do {
        let mock = TestBase(), db = try Library()
        let file = Library.root.appendingPathComponent("同名核对.aproj")
        let account = FeishuAccount(name:"离线测试",digest:acct,ready:true)
        var batch = Plan(name:"同名核对",start:start,nextId:120,tasks:(1...11).map { index in
            Task(id:100+index,title:"验证 \(index)",owner:index <= 6 ? "林、李华":"李华")
        })
        let originalBytes = try db.save(batch,end:Schedule(batch).end,to:file,source:"测试",summary:"同名多人")
        let one:SheetJSON = ["localized_name":"李华","matched_query":"李华","open_id":"ou_one","department":"研发中心 / 硬件部","enterprise_email":"first@example.com","chat_recency_hint":"最近联系过"]
        let two:SheetJSON = ["localized_name":"李华","matched_query":"李华","open_id":"ou_two","department":"制造中心 / 质量部"]
        let inactive:SheetJSON = ["localized_name":"李华","matched_query":"李华","open_id":"ou_inactive","is_activated":false]
        let similar:SheetJSON = ["localized_name":"李华华","matched_query":"李华","open_id":"ou_not_exact"]
        mock.sameNameDirectory = [one,two,inactive,similar,one]
        var engine = FeishuSync(call:mock.call)
        func run(_ options:String...) throws -> SheetJSON {
            try syncCommand([file.path]+options,account:{ account },using:engine)
        }
        engine.choosePeople = { _ in nil }
        rejects { _ = try run() }
        check(mock.names.isEmpty && mock.writes==0)
        check(try db.feishu(for:file)==nil)
        engine.choosePeople = nil
        // Older versions and unattended CLI runs leave ambiguous names pending.
        check(try (run()["pendingOwnerIDs"] as? [Int])?.count==11)
        let pending = try db.feishu(for:file)
        check(pending?.peopleChoices==nil)
        let before = mock.writes
        engine.choosePeople = { _ in [:] }
        check(try run()["written"] as? Bool==false && mock.writes==before)
        var prompts = 0
        engine.choosePeople = { groups in
            prompts += 1
            check(groups.count==1 && groups[0].tasks.count==11)
            let match = groups[0]
            check(match.candidates.count==2 && match.name=="李华")
            check(match.tasks[1].key=="102" && match.tasks[1].row==2)
            check(match.candidates.first?.department=="研发中心 / 硬件部" && match.candidates.last?.department=="制造中心 / 质量部")
            check(match.candidates.first?.detail.contains("最近联系过")==true)
            return ["李华":FeishuPersonChoice(id:"ou_two",exceptions:["102":"ou_one"])]
        }
        let chose = try run()
        check(chose["written"] as? Bool==true && (chose["pendingOwnerIDs"] as? [Int])?.isEmpty==true)
        check(prompts==1 && mock.rows["rec1001"]?["待匹配姓名"] is NSNull)
        let bound = try db.feishu(for:file)!
        check(bound.members?["101"]?.ids==["ou_A","ou_two"])
        check(bound.members?["102"]?.ids==["ou_A","ou_one"])
        check(bound.members?["111"]?.ids==["ou_two"])
        let local = String(decoding:try JSONEncoder().encode(bound),as:UTF8.self)
        check(!local.contains("first@example.com") && !local.contains("硬件部") && !local.contains("最近联系过"))
        check(try Data(contentsOf:file)==originalBytes)
        mock.sameNameDirectory = [two,one]
        engine.choosePeople = { _ in fatalError("must not prompt again for remembered people") }
        check(try run()["written"] as? Bool==false)
        check(try run("--status")["rememberedPeopleCount"] as? Int==1)
        batch.tasks.swapAt(0,1)
        batch.tasks.append(Task(id:119,title:"新建任务",owner:"李华"))
        let after = try db.save(batch,end:Schedule(batch).end,to:file,expected:originalBytes,source:"测试",summary:"重新排序")
        engine.choosePeople = nil
        check(try run()["written"] as? Bool==true)
        let fromCLI = try db.feishu(for:file)!
        check(fromCLI.members?["102"]?.ids==["ou_A","ou_one"])
        check(fromCLI.members?["119"]?.ids==["ou_two"])
        let beforeReview = mock.writes
        var review = try FeishuSnapshot(file:file,plan:batch,schedule:Schedule(batch),bytes:after,library:db)
        engine.choosePeople = { _ in nil }
        rejects { _ = try review.reviewPeople(using:engine) }
        check(try db.feishu(for:file)==fromCLI)
        engine.choosePeople = { groups in
            check(groups.first?.saved?.id=="ou_two")
            return ["李华":FeishuPersonChoice(id:"ou_one")]
        }
        _ = try review.reviewPeople(using:engine)
        check(mock.writes==beforeReview)
        check(try run("--status")["peopleChanged"] as? Bool==true)
        check(try run("--status")["localChanged"] as? Bool==true)
        engine.choosePeople = nil
        check(try run()["written"] as? Bool==true)
        check(try db.feishu(for:file)?.members?["101"]?.ids==["ou_A","ou_one"])
        check(try run("--status")["peopleChanged"] as? Bool==false)
        // If a remembered account disappears the remaining namesake must not be substituted.
        mock.sameNameDirectory = [two]
        let now = try db.feishu(for:file)!
        let lost = try engine.resolveMembers(batch.tasks,previous:now.members!,saved:now.peopleChoices!)
        check(lost.groups.first?.expired==true && lost.members["119"]?.pending=="李华")
        check(lost.members["119"]?.ids==["ou_one"] && lost.members["101"]?.ids==["ou_A","ou_one"])
        mock.sameNameDirectory = [two,one]
        review = try FeishuSnapshot(file:file,plan:batch,schedule:Schedule(batch),bytes:after,library:db)
        engine.choosePeople = { _ in [:] }
        _ = try review.reviewPeople(using:engine)
        check(try db.feishu(for:file)?.peopleChoices==nil)
        engine.choosePeople = { groups in check(groups.count==1); return nil }
        rejects { _ = try run() }
        check(try Data(contentsOf:file)==after)
        let another = FeishuAccount(name:"另一账号",digest:Data([19]),ready:true)
        rejects { _ = try syncCommand([file.path],account:{ another },using:engine) }
        var mixed = FeishuSync(call:mock.call)
        mixed.choosePeople = { groups in
            check(groups.count==1 && groups[0].name=="李华" && groups[0].tasks.count==2)
            return ["李华":FeishuPersonChoice(id:"ou_two")]
        }
        let initial = ["8":FeishuMembers(text:"李华",ids:["ou_one"],pending:"")]
        let tasks = [Task(id:8,title:"先前唯一",owner:"李华"),Task(id:9,title:"多人",owner:"李华、林、未找到")]
        let chosen = try mixed.resolveMembers(tasks,previous:initial)
        check(chosen.members["8"]?.ids==["ou_two"])
        check(chosen.members["9"]?.ids==["ou_A","ou_two"] && chosen.members["9"]?.pending=="未找到")
        mixed.choosePeople = { _ in ["李华":FeishuPersonChoice(id:"ou_one")] }
        let revised = try mixed.resolveMembers(tasks,previous:chosen.members,saved:chosen.choices,review:true)
        check(revised.members["9"]?.ids==["ou_A","ou_one"] && revised.members["9"]?.pending=="未找到")
        print("2.13.2 · 11 tasks, 6 multiple owners, one prompt, per-task exceptions, CLI reuse, stable IDs, review, cancel and missing user OK")
    }
    let personnel = TestBase()
    plan = Plan(name:"人员测试",start:start,nextId:3,tasks:[
        Task(id:1,title:"装配",owner:"张、林，张；alice@example.com"),
        Task(id:2,title:"测试",owner:"同名、未找到、未翻完、ou_B")])
    var people = try send(.newBook,personnel).binding
    check(people.isBase && !personnel.names.contains("上级路径") && !personnel.names.contains("目标日"))
    check(!personnel.names.contains("父记录"))
    check(personnel.rows["rec1001"]?["责任人"] as? [[String:String]]==[["id":"ou_A"],["id":"ou_B"],["id":"ou_C"]])
    check(personnel.rows["rec1002"]?["责任人"] as? [[String:String]]==[["id":"ou_B"]])
    check(personnel.rows["rec1002"]?["待匹配姓名"] as? String=="同名、未找到、未翻完")
    check(try !send(.update(people),personnel).written)
    plan.tasks[0].note = "新增描述"
    plan.tasks[0].due = start+2
    plan.tasks[1].owner = ""
    plan.tasks[1].parentId = 1
    plan.version = 2
    people = try send(.update(people),personnel).binding
    check(personnel.names.contains("任务描述") && personnel.names.contains("目标日"))
    check(personnel.names.contains("父记录") && (personnel.property["hierarchy_config"] as? [String:String])?["field_id"]=="fld父记录")
    check(personnel.rows["rec1002"]?["待匹配姓名"] is NSNull && (personnel.rows["rec1002"]?["责任人"] as? [SheetJSON])?.isEmpty==true)
    check(try !send(.update(people),personnel).written)
    personnel.rows["rec1001"]!["责任人"] = [["id":"ou_reviewer","name":"新同事"]]
    do {
        _ = try send(.update(people),personnel)
        fatalError("must review changed person")
    } catch let conflict as FeishuConflict {
        let feedback = try FeishuFeedback(conflict.remote!,binding:people,base:plan,current:plan)
        check(feedback.plan.tasks[0].owner=="新同事 <ou_reviewer>")
        plan = feedback.plan
        people = try send(.update(feedback.reviewed),personnel).binding
        check(try !send(.update(people),personnel).written)
    }
    plan = original
    let dropped = TestBase()
    dropped.losePeople = true
    do {
        _ = try send(.newBook,dropped)
        fatalError("missing people must fail verification")
    } catch let issue as Issue {
        check(issue.code == "feishu_verify_failed" && issue.message.contains("重新关联"))
    }
    dropped.losePeople = false
    check(try !send(.reconnect(dropped.base),dropped).written)
    check(dropped.calls.filter { $0=="+base-create" }.count==1)
    let refused = TestBase()
    refused.denyContact = true
    rejects { _ = try send(.newBook,refused) }
    check(refused.names.isEmpty && refused.writes==0)
    do {
        check(FeishuClient.loginScopes(people:false)==FeishuClient.scopes)
        check(FeishuClient.loginScopes(people:true)==FeishuClient.scopes+" contact:user:search")
        var guarded = FeishuSync(call:refused.call)
        var prompts = 0
        guarded.confirmPendingOwners = { prompts += 1; return true }
        guarded.inspectPeople = { _ in false }
        rejects { _ = try guarded.send(plan,schedule:Schedule(plan),to:.newBook,from:acct) }
        check(prompts==1 && refused.writes==0 && refused.names.isEmpty)
        guarded.inspectPeople = { $0["81"]?.pending=="林" }
        let pending = try guarded.send(plan,schedule:Schedule(plan),to:.newBook,from:acct).binding
        check(pending.members?["81"]?.ids==[] && pending.members?["81"]?.pending=="林")
        let writes = refused.writes
        rejects { _ = try guarded.send(plan,schedule:Schedule(plan),to:.reconnect(refused.base),from:acct) }
        rejects { _ = try guarded.resolveMembers(plan.tasks,previous:[:],review:true) }
        check(prompts==2 && writes==refused.writes)
        let prior = ["81":FeishuMembers(text:"原有人员",ids:["ou_old"],pending:"")]
        let retained = try guarded.resolveMembers(plan.tasks,previous:prior)
        check(retained.members["81"]?.ids==["ou_old"] && retained.members["81"]?.pending=="林")
        refused.denyContact = false
        guarded.inspectPeople = { $0["81"]?.pending=="" }
        let linked = try guarded.send(plan,schedule:Schedule(plan),to:.update(pending),from:acct).binding
        check(linked.members?["81"]?.ids==["ou_A"] && linked.members?["81"]?.pending=="")
        let noNetwork = FeishuSync(call:{_,_ in throw FeishuFailure.network})
        do { _ = try noNetwork.resolveMembers(plan.tasks,previous:[:]); fatalError("network must stop") }
        catch let issue as Issue { check(issue.code=="feishu_people_lookup") }
        let denied = FeishuSync(call:{_,_ in ["queries":[["error":["subtype":"missing_scope"]]],"users":[]] })
        do { _ = try denied.resolveMembers(plan.tasks,previous:[:]); fatalError("permission must stop") }
        catch let issue as Issue { check(issue.code=="feishu_people_scope") }
        print("Feishu permission refusal, cancel, opt-in pending owners, reconnect, existing IDs and reauthorization OK")
    }
    // Simulate a verified 2.6 Base with a text owner column. Keep its data
    // intact while the new people column takes over the visible view.
    let legacy = TestBase()
    var upgraded = try send(.newBook,legacy).binding
    upgraded.members = nil; upgraded.syncedFields = nil
    legacy.names = FeishuOutline.names
    legacy.schema["责任人"] = ["type":"text","name":"责任人"]
    upgraded.statusColumn = nil
    legacy.schema["状态"] = ["type":"text","name":"状态"]
    for key in legacy.order {
        let labels = legacy.rows[key]?["状态"] as? [String]
        legacy.rows[key]?["状态"] = labels?.first
    }
    legacy.rows["rec1003"]!["责任人"] = "林"
    legacy.property["hidden_fields"] = ["fldCustom"]
    upgraded = try send(.update(upgraded),legacy).binding
    check(legacy.rows["rec1003"]?["责任人"] as? String=="林")
    check(legacy.rows["rec1003"]?["状态"] as? String=="未开始")
    check(legacy.rows["rec1003"]?["状态（单选）"] as? [String]==["未开始"])
    check(upgraded.statusColumn=="状态（单选）")
    check(legacy.rows["rec1003"]?["责任人（多人）"] as? [[String:String]]==[["id":"ou_A"]])
    check(legacy.property["hidden_fields"] as? [String]==["fldCustom","fld责任人"])
    check(try !send(.update(upgraded),legacy).written)
    legacy.rename("状态（单选）","阶段进展")
    let renamed = try send(.update(upgraded),legacy)
    check(!renamed.written && legacy.rows["rec1003"]?["状态"] as? String=="未开始")
    legacy.names.removeAll { $0=="状态" }
    let withoutBackup = try send(.update(renamed.binding),legacy)
    check(!withoutBackup.written && withoutBackup.binding.fieldIDs?["状态"]==nil)
    check(withoutBackup.binding.fieldIDs?["状态（单选）"]=="fld状态（单选）")
    print("Feishu Base: sparse fields, late columns, multi-person IDs, ambiguity, missing permission, read-back and 2.6 text migration OK")
    let other = TestBase()
    let linked = try send(.newSheet("https://example.feishu.cn/wiki/Example"),other).binding
    check(linked.link?.absoluteString=="https://example.feishu.cn/wiki/Example?table=tblTest&view=vewTest")
    check(try !send(.update(linked),other).written)
    let old = FeishuBinding(book:"https://example.feishu.cn/sheets/Old",sheetID:"old",name:"项目计划",
                            count:plan.tasks.count,digest:try FeishuTable.fingerprint(expected),synced:Date(),accountDigest:acct)
    for shared in [false,true] {
        let server = TestBase()
        server.source = expected
        server.sharedBook = shared
        let sync = FeishuSync(call:server.call)
        let receipt = try send(.update(old),server)
        check(receipt.binding.isBase && !server.removed && server.rows.count==8)
        let target = receipt.binding.pendingRemoval!
        check(target.wholeFile != shared)
        server.source[1][2] = "有新反馈"
        rejects { try sync.removeOriginal(target) }
        check(!server.removed)
        server.source = expected
        server.extraCell = true
        rejects { try sync.removeOriginal(target) }
        check(!server.removed)
        server.extraCell = false
        if !shared {
            server.cleanupFailure = true
            rejects { try sync.removeOriginal(target) }
            server.cleanupFailure = false
            let retry = try send(.update(receipt.binding),server)
            check(!retry.written && retry.binding.pendingRemoval==target && server.serial==8)
        }
        try sync.removeOriginal(target)
        check(server.removed && server.oldFile==shared)
    }
    for failure in ["view","link","extra","edit","account","missing"] {
        let server = TestBase()
        server.source = expected
        var target = old
        if failure=="view" { server.loseView = true }
        if failure=="link" { server.loseLinks = true }
        if failure=="extra" { server.extraCell = true }
        if failure=="edit" { server.source[2][2] = "他人改动" }
        if failure=="account" { target.accountDigest = nil }
        if failure=="missing" { server.oldFile = false }
        rejects { _ = try send(.update(target),server) }
        check(!server.removed)
        if !["link","view"].contains(failure) { check(server.names.isEmpty) }
    }
    plan.tasks = [Task(id:1,title:"研发",phase:"试制")]
    for i in 2...418 { plan.tasks.append(Task(id:i,title:"子任务 \(i)",phase:"试制",parentId:1)) }
    plan.nextId = 419
    let many = TestBase()
    let large = try send(.newBook,many).binding
    check(large.count==418 && many.rows.count==419)
    check(many.calls.filter { $0=="+record-batch-create" }.count==3)
    check(many.calls.filter { $0=="+record-batch-update" }.count==3)
    check((many.rows["rec1419"]?["父记录"] as? [[String:String]])==[["id":"rec1002"]])
    check(try !send(.update(large),many).written)
    check(try !send(.reconnect(many.base),many).written)
    print("Feishu Base: phases, deep parents, stable IDs, feedback, account checks, view repair, 419 records, safe replacement and cleanup OK")
}
