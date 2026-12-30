import Cocoa
import CoreImage

// Exercise the modal device flow and its private process environment with a local, offline fixture.
func testFeishuFlow() throws {
    let directory = Library.root.appendingPathComponent("Test login")
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    let script = directory.appendingPathComponent("test-helper")
    let contents = #"""
    #!/bin/sh
    set -eu
    test "$HOME" = "$LARKSUITE_CLI_CONFIG_DIR"
    test -z "${LARKSUITE_CLI_PROFILE:-}"
    test "$PATH" = "/usr/bin:/bin:/usr/sbin:/sbin"
    case "$1 $2" in
    'config init')
        test "$3" = '--new'
        printf 'QR\n  https://open.feishu.cn/page/cli?user_' >&2
        printf 'code=EXAMPLE&from=cli\n\n' >&2
        sleep 0.15
        echo '{}' > config.json ;;
    'auth login')
        test "$3" = '--scope'
        people=""
        if test -f people; then people=" contact:user:search"; fi
        test "$4" = "sheets:spreadsheet.meta:read sheets:spreadsheet:read sheets:spreadsheet:write_only sheets:spreadsheet:create wiki:node:read base:app:read base:app:create base:table:read base:table:create base:table:update base:table:delete base:field:read base:field:create base:field:update base:view:read base:view:write_only base:record:read base:record:create base:record:update base:record:delete$people"
        test "$5" = '--json'
        echo '{"event":"device_authorization","verification_uri_complete":"https://accounts.feishu.cn/oauth/device?user_code=EXAMPLE","user_code":"EXAMPLE"}'
        if test -f cancel; then exec sleep 12; fi
        sleep 0.15
        if test -f expired; then exit 1; fi
        if test -f partial; then
            echo '{"event":"authorization_complete","missing":["sheets:spreadsheet:write_only"]}'
            exit 1
        fi
        if test -f denied; then
            echo '{"event":"authorization_failed","error":"Authorization denied by user"}'
            exit 1
        fi
        touch signed
        echo '{"ok":true}' ;;
    'auth status')
        if test -f signed; then
          echo '{"identities":{"user":{"userName":"测试用户","openId":"example","available":true}}}'
        else
          echo '{"identities":{"bot":{"available":true},"user":{"available":false}}}'
        fi ;;
    'contact +search-user')
        echo '{"ok":true,"data":{"queries":[{"query":"李华","has_more":false}],"users":[{"matched_query":"李华","localized_name":"李华","open_id":"ou_hardware","department":"硬件部"},{"matched_query":"李华","localized_name":"李华","open_id":"ou_quality","department":"质量部"}]}}' ;;
    'auth logout')
        test "$3" = '--json'
        unlink signed
        echo '{"ok":true,"loggedOut":true}' ;;
    'sheets spreadsheets')
        test "$3" = 'get'
        test "$6" = '--as'
        test "$7" = 'user'
        if test "$5" = 'Live'; then
            echo '{"ok":true,"data":{"spreadsheet":{"token":"Live"}}}'
        else
            echo '{"ok":false,"error":{"type":"api","subtype":"unknown","code":1310249}}' >&2
            exit 1
        fi ;;
    'sheets +workbook-create')
        cat > received
        echo '{"ok":true,"data":{"url":"https://example.feishu.cn/sheets/Live"}}' ;;
    'sheets +workbook-info')
        if test -f missingTab; then
            echo '{"ok":true,"data":{"sheets":[{"sheet_id":"other","title":"项目计划","row_count":200,"column_count":20}]}}'
        elif test -f rebuilt; then
            echo '{"ok":true,"data":{"sheets":[{"sheet_id":"new","title":"APlus · 样机","row_count":200,"column_count":20}]}}'
        else
            echo '{"ok":true,"data":{"sheets":[{"sheet_id":"old","title":"项目计划","row_count":200,"column_count":20}]}}'
        fi ;;
    'sheets +table-put')
        cat > rebuilt
        unlink missingTab
        echo '{"ok":true,"data":{}}' ;;
    'sheets +cells-get')
        if test -f incomplete; then echo '{"ok":true,"data":{"has_more":true}}'; else cat grid; fi ;;
    'sheets +table-get')
        echo '{"ok":true,"data":{"sheets":[{"range":"A1:J3"}]}}' ;;
    'base +base-create')
        test ! -e created
        touch created
        echo '{"ok":true,"data":{"base":{"base_token":"Base123","url":"https://example.feishu.cn/base/Base123"},"table":{"id":"tblTest"}}}' ;;
    'base +base-get')
        test "$4" = Base123
        echo '{"ok":true,"data":{"base":{"base_token":"Base123"}}}' ;;
    'base +table-list')
        test "$4" = Base123
        echo '{"ok":true,"data":{"tables":[{"name":"样机一","id":"tbl1","records_count":51},{"name":"样机二","id":"tbl2","records_count":0}],"total":2}}' ;;
    'base +table-get') cat schema ;;
    'base +field-create')
        test -s payload.json
        echo '{"ok":true,"data":{"field":{"id":"fldParent"}}}' ;;
    'base +view-set-sort') echo '{"ok":true,"data":{}}' ;;
    'api PATCH')
        cat > view
        grep -q hierarchy_config view
        echo '{"ok":true,"data":{}}' ;;
    'api GET')
        test -e view
        echo '{"ok":true,"data":{"view":{"view_id":"vewGrid","view_type":"grid","property":{"hierarchy_config":{"field_id":"fldParent"}}}}}' ;;
    'base +record-batch-create')
        grep -q create_records payload.json
        echo '{"ok":true,"data":{"record_id_list":["rec1","rec2","rec3"]}}' ;;
    'base +record-batch-update')
        grep -q "rec1" payload.json
        # Batch payloads run in a temporary directory, separate from mock cloud state.
        if test -e "$HOME/assigned"; then
            grep -q "ou_quality" payload.json
            cp payload.json "$HOME/verified"
            mv "$HOME/assigned" "$HOME/records"
        fi
        echo '{"ok":true,"data":{}}' ;;
    'base +view-get-visible-fields') echo '{"ok":true,"data":{"visible_fields":["任务名称","责任人","待匹配姓名"]}}' ;;
    'base +record-list') cat records ;;
    'drive +delete')
        test "$4" = Live && test "$6" = sheet && test "$7" = --yes
        if test -e deny; then
            echo '{"ok":false,"error":{"type":"authorization","subtype":"missing_scope"}}' >&2
            exit 1
        fi
        touch removed
        echo '{"ok":true,"data":{"deleted":true}}' ;;
    *) exit 5 ;;
    esac
    """#
    try contents.write(to:script,atomically:true,encoding:.utf8)
    try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:script.path)
    let client = FeishuClient(executable:script,home:directory.appendingPathComponent("isolated"))
    precondition(!client.configured)
    let other = FeishuClient(executable:script,home:directory.appendingPathComponent("other"))
    let missing = try client.account()
    precondition(missing == nil)
    for invalid in ["http://open.feishu.cn/page/cli?user_code=x","https://open.feishu.cn.fake.net/page/cli?user_code=x",
                    "https://user@open.feishu.cn/page/cli?user_code=x","https://open.feishu.cn/document"] {
        precondition(FeishuLogin.verification(invalid,registration:true)==nil)
    }
    let timeout = Timer(timeInterval:8,repeats:false) { _ in fatalError("Feishu login timed out") }
    RunLoop.main.add(timeout,forMode:.modalPanel)
    defer { timeout.invalidate() }
    for registration in [true,false] {
        let login = FeishuLogin(registration:registration,firstTime:true)
        login.form.panel.alphaValue = 0
        let ok = try login.run(client)
        precondition(ok && client.configured && !other.configured && login.link != nil)
        let qr = CIImage(data:login.qr.image!.tiffRepresentation!)!
        let detector = CIDetector(ofType:CIDetectorTypeQRCode,context:nil,options:[CIDetectorAccuracy:CIDetectorAccuracyHigh])!
        let decoded = detector.features(in:qr).first as? CIQRCodeFeature
        precondition(decoded?.messageString==login.link?.absoluteString)
    }
    let contact = client.home.appendingPathComponent("people")
    try Data().write(to:contact)
    let authorization = FeishuLogin(registration:false,firstTime:false)
    authorization.form.panel.alphaValue = 0
    let granted = try authorization.run(client,people:true)
    precondition(granted)
    try FileManager.default.removeItem(at:contact)
    let signed = try client.account()
    precondition(signed?.name=="测试用户" && signed?.ready==true)
    do {
        try FeishuSync(call:client.call).checkBook("https://example.feishu.cn/sheets/Test")
        fatalError("missing workbook was accepted")
    } catch FeishuFailure.missingBook {}
    try client.logout()
    let after = try client.account()
    precondition(after==nil && client.configured)
    let cancelled = FeishuLogin(registration:false,firstTime:false)
    cancelled.form.panel.alphaValue = 0
    try Data().write(to:client.home.appendingPathComponent("cancel"))
    let cancel = Timer(timeInterval:0.3,repeats:false) { _ in NSApp.stopModal(withCode:.cancel) }
    RunLoop.main.add(cancel,forMode:.modalPanel)
    let finished = try cancelled.run(client)
    precondition(!finished && cancelled.link != nil)
    try FileManager.default.removeItem(at:client.home.appendingPathComponent("cancel"))
    for (mode,text) in [("expired","二维码过期"),("partial","部分权限"),("denied","授权已取消")] {
        let flag = client.home.appendingPathComponent(mode)
        try Data().write(to:flag)
        let login = FeishuLogin(registration:false,firstTime:false)
        login.form.panel.alphaValue = 0
        do {
            _ = try login.run(client)
            fatalError("unexpected approval \(mode)")
        } catch let error as Issue { precondition(error.localizedDescription.contains(text),error.localizedDescription) }
        try FileManager.default.removeItem(at:flag)
    }
    print("Feishu: isolated login, decodable QR codes, identity, logout, cancellation, expiry, denial, partial permissions OK")
    timeout.invalidate()
    try testFeishuRecovery(FeishuClient(executable:script,home:directory.appendingPathComponent("recovery")))
}

// Simulate a 2.4 binding to a file in the trash whose old tabs still appear available.
private func testFeishuRecovery(_ client:FeishuClient) throws {
    let plan = Plan(name:"样机",start:try Day("2026-12-14"),nextId:3,tasks:[
        Task(id:1,title:"备料",progress:100), Task(id:2,title:"联调")])
    let p = Planner()
    p.feishu = client
    let frame = Rect(x:0,y:0,width:980,height:646)
    let window = NSWindow(contentRect:frame,styleMask:[.titled,.resizable,.closable],backing:.buffered,defer:false)
    let board = Board(p,frame:frame)
    p.board = board; p.window = window; window.contentView = board; p.ready = true
    window.alphaValue = 0; window.orderBack(nil)
    defer { window.orderOut(nil) }
    try p.usePlan(plan,sample:true)
    try p.autosave(source:"测试",summary:"飞书恢复")
    let file = p.url!, library = try Library()
    let original = try Data(contentsOf:file)
    let rows = [FeishuTable.headers]+FeishuTable(p.schedule).rows
    let old = FeishuBinding(book:"https://example.feishu.cn/sheets/Trashed",sheetID:"old",name:"项目计划",
                            count:2,digest:try FeishuTable.fingerprint(rows),synced:Date())
    try library.bindFeishu(old,for:file)
    board.toggleCompleted()
    precondition(board.indices[1]==nil && board.indices[2] != nil)
    var steps = [String]()
    let answers = Timer(timeInterval:0.05,repeats:true) { _ in
        guard let modal = NSApp.modalWindow else { return }
        modal.alphaValue = 0
        if modal.title=="登录飞书" { return }
        if steps.isEmpty {
            let labels = modal.contentView?.subviews.compactMap { ($0 as? NSTextField)?.stringValue } ?? []
            fatalError("Unexpected modal \(modal.title) \(labels)")
        }
        let step = steps.removeFirst()
        if let f = modal.contentView as? Form {
            checkLayout(f,modal.title)
            if step=="取消" { NSApp.stopModal(withCode:.cancel); return }
            if step=="整本链接" {
                let field = f.subviews.compactMap { $0 as? NSTextField }.first { $0.isEditable }!
                field.stringValue = "https://example.feishu.cn/base/Base123"
                f.textChanged?()
                precondition(f.ok.title=="选择数据表" && f.ok.isEnabled)
                f.actions[f.ok]!()
                return
            }
            if step=="选表后取消" {
                let list = f.subviews.compactMap { ($0 as? NSScrollView)?.documentView as? NSTableView }.first!
                precondition(list.numberOfRows==2 && list.selectedRow == -1 && !f.ok.isEnabled)
                list.selectRowIndexes(IndexSet(integer:1),byExtendingSelection:false)
                precondition(f.ok.isEnabled)
                NSApp.stopModal(withCode:.cancel)
                return
            }
            if step=="选质量部" {
                let list = f.subviews.compactMap { ($0 as? NSScrollView)?.documentView as? NSTableView }.first!
                precondition(list.numberOfRows==2 && list.selectedRow == -1 && !f.ok.isEnabled)
                let cell = list.view(atColumn:0,row:1,makeIfNecessary:true) as! FeishuPersonCell
                precondition(cell.person.department == "质量部")
                list.selectRowIndexes(IndexSet(integer:1),byExtendingSelection:false)
                precondition(f.ok.isEnabled)
                f.actions[f.ok]!()
                return
            }
            guard let button = f.subviews.compactMap({ $0 as? NSButton }).first(where:{ $0.title==step && !$0.isHidden }) else {
                fatalError("Missing \(step) in \(modal.title)")
            }
            precondition(button.isEnabled)
            f.actions[button]!()
        } else {
            precondition(["确定","替换","取消替换","稍后","完成"].contains(step),"Unexpected alert, expected \(step)")
            NSApp.stopModal(withCode:step=="替换" ? .alertSecondButtonReturn:.alertFirstButtonReturn)
        }
    }
    RunLoop.main.add(answers,forMode:.modalPanel)
    defer { answers.invalidate() }
    func run(_ key:String,_ expected:[String]) {
        steps = expected
        p.command(key)
        let until = Date(timeIntervalSinceNow:8)
        while p.syncingFeishu && Date()<until { RunLoop.current.run(until:Date(timeIntervalSinceNow:0.03)) }
        precondition(steps.isEmpty && !p.syncingFeishu && !p.modal,"Pending \(steps)")
    }
    run("feishu",["登录飞书","取消"])
    let cancelBinding = try library.feishu(for:file)
    let received = client.home.appendingPathComponent("received")
    precondition(cancelBinding==old && !FileManager.default.fileExists(atPath:received.path))
    let projected = FeishuTable(p.schedule).usedColumns
    precondition(projected.count==10)
    let section:SheetJSON = ["cells":rows.map { row in projected.map { ["value":row[$0]] } },"actual_range":"A1:J3",
                             "row_indices":[1,2,3],"col_indices":Array(FeishuTable.letters.prefix(10)),"truncated":false]
    let response:SheetJSON = ["ok":true,"data":["has_more":false,"ranges":[section]] as SheetJSON]
    try JSONSerialization.data(withJSONObject:response).write(to:client.home.appendingPathComponent("grid"))
    let incomplete = client.home.appendingPathComponent("incomplete")
    try Data().write(to:incomplete)
    run("feishu",["新建云表并同步","确定"])
    let unchanged = try library.feishu(for:file)
    precondition(unchanged==old)
    try FileManager.default.removeItem(at:incomplete)
    run("feishu",["新建云表并同步"])
    var fresh = try library.feishu(for:file)!
    precondition(fresh.book.hasSuffix("/Live") && fresh.accountDigest != nil && fresh.count==2)
    steps = ["整本链接","选表后取消"]
    try p.setupFeishu(client.account()!,existing:true)
    let waitingForPicker = Date(timeIntervalSinceNow:6)
    while p.syncingFeishu && Date()<waitingForPicker { RunLoop.main.run(until:Date(timeIntervalSinceNow:0.02)) }
    let beforeSelection = try library.feishu(for:file)
    precondition(steps.isEmpty && !p.syncingFeishu && beforeSelection==fresh)
    print("Feishu chooser: native paste of root Base URL, no default, select a table, cancel and keep prior binding OK")
    let sent = try JSONSerialization.jsonObject(with:Data(contentsOf:received)) as! SheetJSON
    let payload = (sent["sheets"] as! [SheetJSON])[0]
    precondition((payload["data"] as! [[Any]]).count==2)
    run("feishu",[])
    precondition(board.notification.contains("最新"))
    fresh.accountDigest = nil
    try library.bindFeishu(fresh,for:file)
    run("feishu",["同步到原表"])
    try Data().write(to:client.home.appendingPathComponent("missingTab"))
    run("feishu",["在原文件重建工作表"])
    let restored = try library.feishu(for:file)!
    precondition(restored.sheetID=="new" && restored.book==fresh.book)
    run("feishu",[])
    run("feishuAccount",["退出登录","确定"])
    let retained = try library.feishu(for:file)!, account = try client.account()
    let contents = try Data(contentsOf:file)
    precondition(account==nil && retained.sheetID=="new" && original==contents)
    run("feishu",["取消"])
    precondition(board.hideCompleted && p.plan==plan)
    print("Feishu: first login to trash recovery, cancellation, failed verification, rebuild, reuse, tab replacement and local preservation OK")

    // A previously flat plan gained a phase. Exercise the real app actions and
    // persistent binding with a denied cleanup, then retry on the same Base.
    let home = client.home
    try Data().write(to:home.appendingPathComponent("signed"))
    try FileManager.default.removeItem(at:home.appendingPathComponent("rebuilt"))
    var previous = fresh
    previous.accountDigest = try client.account()!.digest
    try library.bindFeishu(previous,for:file)
    var tree = plan
    tree.tasks[0].phase = "试制"
    tree.tasks[1].phase = "试制"
    try p.apply(tree)
    let localVersion = try Data(contentsOf:file)
    let lines = FeishuOutline(tree,p.schedule).lines
    let fields = FeishuOutline.names.map { ["name":$0,"id":$0=="父记录" ? "fldParent":"fld"+$0] }
    let schema:SheetJSON = ["table":["name":"项目计划","id":"tblTest"],"fields":fields,"views":[["id":"vewGrid","type":"grid"]]]
    let records:[[Any]] = lines.map { line in
        let data = line.changes(from:nil)
        return FeishuOutline.names.map { name -> Any in
            if name=="父记录",!line.parent.isEmpty { return [["id":"rec1"]] }
            return data[name] ?? NSNull()
        }
    }
    let content:SheetJSON = ["record_id_list":["rec1","rec2","rec3"],"fields":FeishuOutline.names,"data":records,"has_more":false]
    for (name,data) in [("schema",schema),("records",content)] {
        let response:SheetJSON = ["ok":true,"data":data]
        try JSONSerialization.data(withJSONObject:response).write(to:home.appendingPathComponent(name))
    }
    run("feishu",["取消替换"])
    let cancelled = try library.feishu(for:file)
    precondition(cancelled==previous && !FileManager.default.fileExists(atPath:home.appendingPathComponent("created").path))
    let denied = home.appendingPathComponent("deny")
    try Data().write(to:denied)
    run("feishu",["替换","稍后"])
    let pending = try library.feishu(for:file)!
    precondition(pending.isBase && pending.pendingRemoval?.sheetID=="old" && pending.count==2)
    precondition(!FileManager.default.fileExists(atPath:home.appendingPathComponent("removed").path))
    try FileManager.default.removeItem(at:denied)
    run("feishu",[])
    let replaced = try library.feishu(for:file)!
    precondition(replaced.isBase && replaced.pendingRemoval==nil && replaced.book==pending.book)
    precondition(FileManager.default.fileExists(atPath:home.appendingPathComponent("removed").path))
    run("feishu",[])
    let finalVersion = try Data(contentsOf:file)
    precondition(board.notification.contains("最新") && finalVersion==localVersion && p.plan==tree)
    print("Feishu Base: native cancel, verified binding before cleanup, denied permission, retry and no-op OK")

    // Before the auth response can run on the main thread, change the document.
    // The mock only knows the earlier hierarchy, so publishing the edit would fail.
    p.command("feishu")
    precondition(p.syncingFeishu && !p.modal && window.attachedSheet == nil && p.allowSwitch())
    p.command("feishu")
    precondition(board.notification.contains("后台"))
    p.command("table")
    precondition(!board.gantt)
    board.select(2,.title)
    board.beginEdit()
    board.editor?.stringValue = "同步期间继续输入"
    board.editor?.currentEditor()?.string = "同步期间继续输入"
    precondition(board.finishEdit() && p.plan.tasks[1].title=="同步期间继续输入")
    let until = Date(timeIntervalSinceNow:6)
    while p.syncingFeishu && Date()<until { RunLoop.main.run(until:Date(timeIntervalSinceNow:0.02)) }
    let snap = try library.feishu(for:file)!
    precondition(!p.syncingFeishu && snap.sourceDigest==replaced.sourceDigest && snap.synced>replaced.synced)
    precondition(board.notification.contains("后续修改") && !p.dirty)
    let after = try readPlan(Data(contentsOf:file))
    precondition(after==p.plan && after.tasks[1].title=="同步期间继续输入")
    // Save the draft to another path while in flight, then edit a second project.
    try p.apply(tree)
    p.command("feishu")
    let promoted = Library.root.appendingPathComponent("promoted.aproj")
    try p.saveDocument(to:promoted,copy:false)
    try p.usePlan(plan,sample:true)
    try p.autosave(source:"测试",summary:"另一个计划")
    let other = p.url!
    let end = Date(timeIntervalSinceNow:6)
    while p.syncingFeishu && Date()<end { RunLoop.main.run(until:Date(timeIntervalSinceNow:0.02)) }
    let stayed = try library.feishu(for:promoted), otherLink = try library.feishu(for:other)
    precondition(!p.syncingFeishu && stayed!.synced>snap.synced && otherLink==nil && p.plan==plan)
    print("Feishu snapshot: nonmodal auth / sync, concurrent edits, duplicate click, draft promotion and switch isolated OK")

    var owners = plan
    owners.tasks[0].owner = "李华"; owners.tasks[1].owner = "李华"
    try p.apply(owners)
    let saved = try Data(contentsOf:other)
    // Replay a previously uploaded pending assignment, then the verified people column.
    let pendingOwner = FeishuMembers(text:"李华",ids:[],pending:"李华")
    let beforeOwners = ["1":pendingOwner,"2":pendingOwner]
    let published = FeishuOutline(owners,p.schedule,members:beforeOwners)
    let columns = published.fields.compactMap { $0["name"] as? String }
    let metadata:SheetJSON = ["table":["name":"项目计划","id":"tblTest"],"fields":columns.map { ["name":$0,"id":"fld"+$0] },
                              "views":[["id":"vewGrid","type":"grid"]]]
    try JSONSerialization.data(withJSONObject:["ok":true,"data":metadata]).write(to:home.appendingPathComponent("schema"))
    for state in ["records","assigned"] {
        let person = FeishuMembers(text:"李华",ids:["ou_quality"],pending:"")
        let outline = state == "records" ? published:FeishuOutline(owners,p.schedule,members:["1":person,"2":person])
        let data:[[Any]] = outline.lines.map { line in
            let row = line.changes(from:nil)
            return columns.map { row[$0] ?? NSNull() }
        }
        let sheet:SheetJSON = ["record_id_list":["rec1","rec2"],"fields":columns,"data":data,"has_more":false]
        try JSONSerialization.data(withJSONObject:["ok":true,"data":sheet]).write(to:home.appendingPathComponent(state))
    }
    var linked = stayed!
    linked.digest = try FeishuTable.fingerprint(published.tasks)
    linked.hierarchyDigest = try published.hierarchyDigest()
    linked.extraDigest = try published.extrasDigest()
    linked.syncedFields = columns
    linked.localTitle = nil; linked.members = beforeOwners
    try library.bindFeishu(linked,for:other)
    run("feishu",["取消"])
    let preserved = try library.feishu(for:other)
    precondition(preserved==linked && board.notification.contains("已取消"))
    run("feishuPeople",["选质量部"])
    let selected = try library.feishu(for:other)
    precondition(selected?.peopleChoices?["李华"]?.id=="ou_quality" && selected?.peopleNeedSync==true)
    run("feishuPeople",["忘记选择"])
    let cleared = try library.feishu(for:other)
    precondition(cleared?.peopleChoices==nil && cleared?.members==beforeOwners)
    run("feishu",["选质量部"])
    let confirmed = try library.feishu(for:other)
    precondition(confirmed?.peopleChoices?["李华"]?.id=="ou_quality" && confirmed?.peopleNeedSync != true)
    precondition(confirmed?.members?["1"]?.ids==["ou_quality"] && confirmed?.members?["2"]?.pending=="")
    let peoplePayload = try Data(contentsOf:home.appendingPathComponent("verified"))
    let batch = try JSONSerialization.jsonObject(with:peoplePayload) as! SheetJSON
    let writes = batch["update_records"] as! [String:SheetJSON]
    precondition(Set(writes.keys)==["rec1","rec2"])
    for record in writes.values {
        precondition(record["责任人"] as? [[String:String]]==[["id":"ou_quality"]])
        precondition(record["待匹配姓名"] is NSNull && record.count==2)
    }
    run("feishu",[])
    precondition(board.notification.contains("最新"))
    let checkedBytes = try Data(contentsOf:other)
    precondition(saved==checkedBytes)
    print("Feishu 2.13.2 · actual sync opens chooser, cancellation, local choice / forget, verified selection and silent reuse OK")
}
