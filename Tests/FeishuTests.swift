import Foundation

// In-memory equivalent of the user-scoped Sheets shortcuts. Never contacts a real workbook.
private final class TestSheets {
    var name = ""
    var hidden = false
    var grid = [[SheetJSON]]()
    var calls = [String]()
    var truncated = false
    var formula = false
    var staleWrite = false
    var wrongID = false
    var inaccessible:FeishuFailure?
    var book = "https://example.feishu.cn/sheets/Test123"
    var target = "linked"
    func column(_ index:Int) -> Int { grid[0].firstIndex { $0["value"] as? String==FeishuTable.headers[index] }! }
    var writes:Int { calls.filter { $0=="+cells-set" }.count }

    func call(_ args:[String],_ input:Data?) throws -> SheetJSON {
        func arg(_ flag:String) -> String { args[args.firstIndex(of:flag)!+1] }
        let action = args[0]
        calls.append(action)
        switch action {
        case "+workbook-create","+table-put":
            let bundle = try JSONSerialization.jsonObject(with:input!) as! SheetJSON
            let item = (bundle["sheets"] as! [SheetJSON])[0]
            let heading = item["columns"] as! [String]
            let types = item["dtypes"] as! [String:String]
            check(heading==FeishuTable.headers.filter(heading.contains) && item["allow_overwrite"] as? Bool == false)
            check(types["开始日期"]=="date" && types["进度"]=="float64" && types["固定ID"]=="object")
            name = item["name"] as! String
            let styles = try JSONSerialization.jsonObject(with:Data(arg("--styles").utf8)) as! SheetJSON
            let style = (styles["styles"] as! [SheetJSON])[0]
            check(style["name"] as? String==name && style["freeze"] as? [String:Int]==["rows":1,"cols":2])
            grid = [heading.map { ["value":$0] }]
            for row in item["data"] as! [[Any]] {
                grid.append(try row.enumerated().map { j,v -> SheetJSON in
                    if v is NSNull { return [:] }
                    if types[heading[j]]=="date" { return ["value":try Day(v as! String).n+25569] }
                    return ["value":v]
                })
            }
            return ["url":book]
        case "wiki":
            check(args == ["wiki","spaces","get_node","--token","Node"])
            return ["node":["obj_type":"sheet","obj_token":"Test123"]]
        case "spreadsheets":
            check(args[1]=="get" && arg("--spreadsheet-token")==String(book.split(separator:"/").last!))
            if let inaccessible { throw inaccessible }
            return ["spreadsheet":["token":arg("--spreadsheet-token")]]
        case "+workbook-info":
            var sheets:[SheetJSON] = [["sheet_id":"original","sheet_name":"APlus · 研发","row_count":50,"column_count":20,"is_hidden":false]]
            if !name.isEmpty {
                sheets.append(["sheet_id":wrongID ? "replacement":target,"title":name,"resource_type":"sheet",
                               "row_count":max(200,grid.count),"column_count":20,"is_hidden":hidden])
            }
            return ["sheets":sheets]
        case "+cells-get":
            check(arg("--sheet-id")==target && arg("--include").contains("formula"))
            let range = arg("--range")
            let numbers = range.split(separator:":").map { Int($0.dropFirst())! }
            let indices = Array(numbers[0]...numbers[1])
            let count = FeishuTable.letters.firstIndex(of:String(range.split(separator:":")[1].prefix(1)))!+1
            var cells = indices.map { number -> [SheetJSON] in
                var row = number<=grid.count ? grid[number-1]:[]
                if row.count<count { row += Array(repeating:SheetJSON(),count:count-row.count) }
                return Array(row.prefix(count))
            }
            if formula { cells[0][1]["formula"] = "=A1" }
            return ["has_more":false,"ranges":[["cells":cells,"row_indices":indices,"col_indices":Array(FeishuTable.letters.prefix(count)),
                                                "actual_range":range,"truncated":truncated]]]
        case "+cells-set":
            check(arg("--sheet-id")==target)
            if !staleWrite {
                let offset = Int(arg("--range").dropFirst())!-1
                let left = FeishuTable.letters.firstIndex(of:String(arg("--range").prefix(1)))!
                let cells = try JSONSerialization.jsonObject(with:input!) as! [[SheetJSON]]
                for (i,row) in cells.enumerated() {
                    if grid.count<=i+offset { grid.append([]) }
                    if grid[i+offset].count<left+row.count { grid[i+offset] += Array(repeating:[:],count:left+row.count-grid[i+offset].count) }
                    for (k,cell) in row.enumerated() { grid[i+offset][left+k] = ["value":cell["value"]!] }
                }
            }
            return [:]
        default: fatalError("Unexpected action \(action)")
        }
    }
}

func testFeishu() throws {
    let book = "https://example.feishu.cn/sheets/Test123"
    check(try FeishuBinding.bookURL(book+"?sheet=original#x")==book)
    check(try FeishuBinding.bookURL(" https://team.larksuite.com/wiki/ABC?from=s ")=="https://team.larksuite.com/wiki/ABC")
    for invalid in ["file:///tmp","https://example.com/sheets/ABC","https://feishu.cn.fake.com/sheets/ABC",
                    "https://team.feishu.cn/base/ABC","https://me@feishu.cn/sheets/ABC","https://team.feishu.cn/sheets/"] {
        rejects { _ = try FeishuBinding.bookURL(invalid) }
    }
    let cases:[(String,String,Int,FeishuFailure)] = [
        ("authentication","token_expired",0,.signedOut),("authorization","missing_scope",0,.scope),
        ("api","unknown",1310249,.missingBook),("api","server_error",90214,.missingBook),("api","",90304,.missingBook),("api","not_found",0,.missingBook),
        ("api","not_found",90215,.missingSheet),("network","timeout",0,.network),
        ("api","not_found",1254040,.missingBook),("api","not_found",1254041,.missingSheet),
        ("api","not_found",1254042,.unavailable),("api","unknown",1254302,.access),
        ("authorization","permission_denied",90213,.access),("api","rate_limit",90217,.unavailable)]
    for (type,reason,code,expected) in cases {
        let json:SheetJSON = ["ok":false,"error":["type":type,"subtype":reason,"code":code,
                                               "message":"request failed","hint":"auth login --scope sheets"] as SheetJSON]
        let result = try Data("warning\n".utf8)+JSONSerialization.data(withJSONObject:json,options:[.prettyPrinted])
        check(FeishuFailure.response(result)==expected)
    }
    check(FeishuFailure.response(Data("unknown error".utf8)) == .unavailable)
    let day = try Day("2026-12-14")
    var plan = Plan(version:4,name:"研发",start:day,nextId:45,tasks:[
        Task(id:42,title:"试制",owner:"林",progress:100,note:"=1+2"),
        Task(id:9,title:"标定",links:[Link(id:42,type:.FS,lag:2)],progress:29,parentId:42,due:day+4),
        Task(id:44,title:"放行",duration:0,unscheduled:true)])
    let remote = TestSheets(), engine = FeishuSync(call:remote.call)
    func sync(_ destination:FeishuSync.Destination) throws -> (binding:FeishuBinding,written:Bool) {
        try engine.sendSheet(Schedule(plan),title:plan.name,to:destination)
    }
    var binding = try sync(.newSheet(book+"?sheet=original")).binding
    check(binding.count==3 && binding.name=="APlus · 研发 2" && binding.link?.absoluteString==book+"?sheet=linked")
    check(remote.calls==["spreadsheets","+workbook-info","+table-put","+workbook-info","+cells-get"])
    check(!binding.syncedFields!.contains("阶段") && !binding.syncedFields!.contains("实际完工"))
    check(remote.grid[1][remote.column(10)]["value"] as? String=="=1+2" && remote.grid[1][7]["value"] as? Double==0.29)
    check(remote.grid[1][remote.column(17)]["value"] as? String=="阶段" && remote.grid[1][8]["value"] as? String=="进行中")
    check(remote.grid[2][1]["value"] as? String=="　标定" && remote.grid[2][6]["value"] as? String=="1FS+2")
    check(remote.grid[2][remote.column(16)]["value"] as? String=="42" && remote.grid[3][4].isEmpty)
    let beforeConfirmation = remote.calls.count
    do {
        _ = try engine.sendSheet(Schedule(plan),title:plan.name,to:.update(binding),from:Data([1]))
        fatalError("A previous account must be confirmed")
    } catch FeishuFailure.confirmAccount {
        check(remote.calls.dropFirst(beforeConfirmation)==["spreadsheets","+workbook-info"])
    }
    remote.name = "新的名称"
    let unchanged = try sync(.update(binding))
    check(!unchanged.written && unchanged.binding.name=="新的名称" && remote.writes==0)
    plan.tasks[1].owner = "陈"
    plan.tasks[1].progress = 76; plan.tasks[1].due = nil
    let updated = try sync(.update(unchanged.binding))
    check(updated.written && remote.writes==1 && remote.grid[2][2]["value"] as? String=="陈")
    check(remote.grid[1][7]["value"] as? Double==0.76 && plan.tasks[0].progress==100)
    binding = updated.binding
    remote.grid[2][2]["value"] = "他人修改"
    rejects { _ = try sync(.update(binding)) }
    remote.grid[2][2]["value"] = "陈"
    remote.truncated = true
    rejects { _ = try sync(.update(binding)) }
    remote.truncated = false; remote.formula = true
    rejects { _ = try sync(.update(binding)) }
    remote.formula = false
    let writes = remote.writes
    for failure in [FeishuFailure.hiddenSheet,.missingSheet,.missingBook,.access,.network,.signedOut] {
        remote.hidden = failure == .hiddenSheet
        remote.wrongID = failure == .missingSheet
        remote.inaccessible = (remote.hidden || remote.wrongID) ? nil:failure
        do {
            _ = try sync(.update(binding))
            fatalError("Should pause on \(failure)")
        } catch let error as FeishuFailure { check(error==failure) }
        check(remote.writes==writes && remote.calls.last==(remote.inaccessible==nil ? "+workbook-info":"spreadsheets"))
    }
    remote.inaccessible = nil
    try engine.checkBook("https://example.feishu.cn/wiki/Node")
    check(remote.calls.suffix(2)==["wiki","spreadsheets"])
    remote.name = binding.name
    remote.target = "newTab"
    let rebuilt = try sync(.newSheet(binding.book))
    check(rebuilt.written && rebuilt.binding.book==binding.book && rebuilt.binding.sheetID=="newTab")
    binding = rebuilt.binding
    check(try !sync(.update(binding)).written)
    remote.book = "https://example.feishu.cn/sheets/Recreated"
    let created = try sync(.newBook)
    check(created.written && created.binding.book != binding.book)
    binding = created.binding
    check(try !sync(.update(binding)).written)
    plan.tasks.removeLast()
    remote.staleWrite = true
    rejects { _ = try sync(.update(binding)) }
    check(remote.writes==2)
    remote.staleWrite = false
    binding = try sync(.update(binding)).binding
    check(binding.count==2 && remote.grid[3].allSatisfy { $0["value"] as? String=="" })
    plan.tasks.append(Task(id:44,title:"验收"))
    remote.grid[3][1]["value"] = "占用扩展行"
    rejects { _ = try sync(.update(binding)) }
    check(remote.writes==3)
    remote.grid[3][1]["value"] = ""
    binding = try sync(.update(binding)).binding
    check(binding.count==3 && remote.writes==4)

    // One colleague completes a task and edits its description. Local reordering must not redirect changes.
    let base = plan
    let baseRows = [FeishuTable.headers]+FeishuTable(try Schedule(base)).rows
    var edits = baseRows
    edits[2][2] = "顾"; edits[2][7] = "100%"; edits[2][10] = "已验证"; edits[3][8] = "进行中"
    var local = base
    try local.move(Schedule(local).outline.block([44]),to:TaskSlot(index:0,parentId:nil,phase:""))
    local.tasks[1].note = "本地改动"
    let feedback = try FeishuFeedback(edits,binding:binding,base:base,current:local)
    check(feedback.plan.tasks[2].owner=="顾" && feedback.plan.tasks[2].note=="已验证")
    check(feedback.plan.tasks[2].progress==100 && feedback.plan.tasks[2].status=="已完成")
    check(feedback.plan.tasks[0].status=="进行中" && feedback.plan.tasks[1].note=="本地改动")
    check(local.tasks[2].owner=="陈" && local.tasks[2].progress==76)
    var both = local
    both.tasks[2].owner = "林"
    rejects { _ = try FeishuFeedback(edits,binding:binding,base:base,current:both) }
    both = local; both.tasks[2].progress = 87
    rejects { _ = try FeishuFeedback(edits,binding:binding,base:base,current:both) }
    for column in [0,1,3,4,5,6,9,11,12,13,14,15,16,17] {
        var unexpected = edits; unexpected[2][column] = "变更结构"
        rejects { _ = try FeishuFeedback(unexpected,binding:binding,base:base,current:local) }
    }
    var invalid = edits; invalid[2][7] = "108%"
    rejects { _ = try FeishuFeedback(invalid,binding:binding,base:base,current:local) }
    for (i,j) in [(2,2),(2,7),(2,10),(3,8)] { remote.grid[i][remote.column(j)]["value"] = edits[i][j] }
    do {
        _ = try sync(.update(binding))
        fatalError("Cloud changes were not caught")
    } catch let conflict as FeishuConflict { check(conflict.remote==edits) }
    remote.grid[2][remote.column(10)]["value"] = "再次改变"
    rejects { _ = try sync(.update(feedback.reviewed)) }
    remote.grid[2][remote.column(10)]["value"] = edits[2][10]
    plan = feedback.plan
    binding = try sync(.update(feedback.reviewed)).binding
    check(remote.grid[3][2]["value"] as? String=="顾" && remote.grid[3][8]["value"] as? String=="已完成")
    check(remote.grid[2][remote.column(10)]["value"] as? String=="本地改动")

    let folder = Library.root.appendingPathComponent("BindingTest")
    let library = try Library(at:folder), draft = folder.appendingPathComponent("Drafts/demo.aproj")
    let saved = folder.appendingPathComponent("demo.aproj"), copy = folder.appendingPathComponent("copy.aproj")
    let end = try Schedule(plan).end
    let bytes = try library.save(plan,end:end,to:draft,source:"测试",summary:"草稿")
    binding.accountDigest = Data([5,4,3,2,1])
    try library.bindFeishu(binding,for:draft)
    remote.inaccessible = .missingBook
    let beforeTrash = remote.calls.count
    rejects { _ = try sync(.update(binding)) }
    rejects { _ = try sync(.newSheet(binding.book)) }
    check(remote.calls.dropFirst(beforeTrash)==["spreadsheets","spreadsheets"])
    remote.inaccessible = nil
    check(try library.feishu(for:draft)==binding)
    check(try Data(contentsOf:draft)==bytes && !String(decoding:bytes,as:UTF8.self).contains("feishu.cn"))
    _ = try library.save(plan,end:end,to:saved,source:"测试",summary:"保存",movingFrom:draft)
    _ = try library.save(plan,end:end,to:copy,source:"测试",summary:"另存")
    check(try library.feishu(for:saved)==binding && library.feishu(for:copy)==nil)
    try library.bindFeishu(nil,for:saved)
    check(try library.feishu(for:saved)==nil && Data(contentsOf:saved)==bytes)
    binding.accountDigest = nil
    let oldWrites = remote.writes
    plan.tasks = (1...630).map { Task(id:$0,title:"计划\($0)") }
    plan.nextId = 631
    binding = try sync(.newBook).binding
    check(binding.count==630 && remote.calls.suffix(5)==["+workbook-create","+workbook-info","+cells-get","+cells-get","+cells-get"])
    plan.tasks[0].owner = "甲"; plan.tasks[629].owner = "乙"
    let priorWidth = remote.grid[0].count
    remote.grid[0].append(["value":"同事的说明"])
    rejects { _ = try sync(.update(binding)) }
    check(remote.grid[0].last!["value"] as? String=="同事的说明")
    remote.grid[0].removeLast()
    let long = try sync(.update(binding))
    check(remote.column(2)==priorWidth && remote.grid[0].count==priorWidth+1)
    check(long.written && remote.writes>oldWrites && remote.grid[630][remote.column(2)]["value"] as? String=="乙")
    plan.tasks.removeAll()
    check(try sync(.update(long.binding)).binding.count==0)
    print("Feishu: typed data, binding isolation, renamed tabs, no-op, conflicts, shrink, expansion and read-back OK")
}
