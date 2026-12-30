import Cocoa

extension Planner {
    private func captureFeishu() throws -> FeishuSnapshot {
        if url == nil || dirty { try autosave(source:"手动",summary:"同步前保存本地计划") }
        guard let file = url,let bytes = original else { throw Issue("请先保存本地计划。") }
        try require(try Data(contentsOf:file)==bytes,"本地文件已有更新，等窗口刷新后再点同步。")
        return try FeishuSnapshot(file:file,plan:plan,schedule:schedule,bytes:bytes,library:Library())
    }
    private func reportFeishu(_ message:String,_ snapshot:FeishuSnapshot,file:URL?) {
        let target = projectWindows.first { $0.url == file && file != nil } ?? projectWindows.first { $0.window.isKeyWindow } ?? projectWindows.first
        guard let target else { return }
        let here = file != nil && target.url == file
        let text = here ? message:"「\(snapshot.plan.name.prefix(20))」"+message
        if target.showingHome { target.home.syncNotice(text) }
        else { target.board.flash(text) }
    }
    func feishuWork<T>(_ message:String,_ operation:@escaping (FeishuClient) throws -> T,
                       then:@escaping (Result<T,Error>)->Void) {
        coordinator.feishuActivity = message
        let client = feishu
        DispatchQueue.global(qos:.utility).async {
            let result = Result { try operation(client) }
            DispatchQueue.main.async { [self] in
                coordinator.feishuActivity = nil
                then(result)
            }
        }
    }

    func feishuAccount(renew:Bool = false,cleanup:Bool = false,then:((FeishuAccount) throws -> Void)? = nil) {
        guard !syncingFeishu else {
            _ = alert("另一个窗口正在使用飞书","请等本次操作完成后再试。")
            return
        }
        let origin = url
        func present(_ account:FeishuAccount?) throws {
            if let account,account.ready,!renew,let then { try then(account); return }
            guard ready,origin == url,showingHome || canRefresh else {
                board.flash("飞书需要确认账号，请稍后再点同步")
                return
            }
            let panel = FeishuAccountPanel(account:account,configured:feishu.configured,renew:renew,cleanup:cleanup)
            defer { panel.form.dispose() }
            guard panel.form.run() else { return }
            if panel.signOut {
                feishuWork("正在退出飞书…",{ try $0.logout() }) { [self] result in
                    switch result {
                    case .success: _ = alert("已退出飞书","本地计划、绑定关系和云端表格均已保留。")
                    case .failure(let error): problem(error)
                    }
                }
                return
            }
            if account?.ready == true && !renew { return }
            let first = !feishu.configured
            while true {
                do {
                    if !feishu.configured {
                        guard try FeishuLogin(registration:true,firstTime:true).run(feishu) else { return }
                        try require(feishu.configured,"接入未完成，请确认组织是否已批准飞书应用。")
                    }
                    guard try FeishuLogin(registration:false,firstTime:first).run(feishu,cleanup:cleanup,people:!showingHome && plan.hasOwners && !cleanup) else { return }
                    break
                } catch {
                    guard alert("飞书接入提示",error.localizedDescription,buttons:["取消","重试"])==1 else { return }
                }
            }
            feishuWork("正在核对飞书账号…",{ try $0.account() }) { [self] result in
                do {
                    guard let user = try result.get(),user.ready else { throw FeishuFailure.signedOut }
                    if let then { try then(user) }
                    else { _ = alert("已登录飞书 · \(user.name)","打开项目后点击云朵，即可选择要同步的表格。") }
                } catch { problem(error) }
            }
        }
        if !feishu.configured {
            do { try present(nil) } catch { problem(error) }
            return
        }
        feishuWork("正在检查飞书登录状态…",{ try $0.account() }) { [self] result in
            do { try present(result.get()) } catch { problem(error) }
        }
    }

    func manageFeishuPeople() {
        guard trial==nil else { board.flash("请先结束试排，再核对飞书责任人"); return }
        do {
            let snapshot = try captureFeishu()
            guard snapshot.binding?.isBase == true else {
                board.flash("首次同步时会自动列出同名责任人")
                return
            }
            guard snapshot.plan.hasOwners else { board.flash("当前项目还没有填写责任人"); return }
            feishuAccount { [self] account in
                guard snapshot.binding?.accountDigest == account.digest else {
                    throw Issue("请使用上次同步本项目的飞书账号管理同名责任人。")
                }
                feishuWork("正在核对同名责任人",{ client in
                    var sync = FeishuSync(call:client.call)
                    sync.choosePeople = { groups in
                        DispatchQueue.main.sync {
                            FeishuPeoplePicker.choose(groups,project:snapshot.plan.name,review:true)
                        }
                    }
                    return try snapshot.reviewPeople(using:sync)
                }) { [self] result in
                    do {
                        let notice = try result.get()
                        reportFeishu(notice,snapshot,file:try Library().projectFile(snapshot.project))
                    } catch let issue as Issue where issue.code == "feishu_cancelled" {
                        board.flash("已取消，保留原来的选择")
                    } catch { problem(error) }
                }
            }
        } catch { problem(error) }
    }

    func feishuAction(manage:Bool) {
        guard trial==nil else { board.flash("请先结束试排，再同步到飞书"); return }
        do {
            let library = try Library(), current = try url.flatMap { try library.feishu(for:$0) }
            // Keep unlink and recovery accessible even when the old file or account is unavailable.
            if let current,manage { manageFeishu(current); return }
            if current == nil && plan.tasks.isEmpty { board.flash("请先添加任务，再绑定飞书表格"); return }
            // Freeze an existing binding before even the asynchronous account check.
            // For a first binding, listing a file must not publish the plan.
            let origin = url, initial = plan
            let snapshot = try current.map { _ in try captureFeishu() }
            feishuAccount { [self] user in
                if let current,let snapshot { try startFeishu(.update(current),user:user,snapshot:snapshot) }
                else if canRefresh,url == origin,plan == initial { try setupFeishu(user) }
                else { board.flash("项目已变化，请重新选择要绑定的计划") }
            }
        } catch { problem(error) }
    }

    func manageFeishu(_ binding:FeishuBinding,user:FeishuAccount? = nil,failure:FeishuFailure? = nil) {
        let migrate = plan.prefersBase && !binding.isBase
        let panel = FeishuBindingPanel(binding,count:plan.tasks.count,account:user?.name,failure:failure,migrate:migrate)
        defer { panel.form.dispose() }
        guard panel.form.run(),let choice = panel.choice else { return }
        if choice == .unlink {
            guard let url,alert("解除这份计划的飞书绑定？","本地计划和云表都将保留。",buttons:["取消","解除绑定"])==1 else { return }
            do {
                try Library().bindFeishu(nil,for:url)
                board.flash("已解除绑定，原云表已保留")
            } catch { problem(error) }
            return
        }
        let origin = url, initial = plan
        func resume(_ account:FeishuAccount) throws {
            guard canRefresh,url == origin,plan == initial else {
                board.flash("项目已变化，请重新选择同步目标")
                return
            }
            switch choice {
            case .original:
                var target = binding
                if user != nil,target.accountDigest != account.digest {
                    target.accountDigest = account.digest
                    target.peopleChoices = nil
                    target.peopleNeedSync = true
                }
                try startFeishu(.update(target),user:account)
            case .rebuild: try startFeishu(migrate ? .newBook:.newSheet(binding.book),user:account)
            case .newBook:
                if failure == .missingBook { try startFeishu(.newBook,user:account) }
                else { try setupFeishu(account) }
            case .other: try setupFeishu(account,existing:true)
            case .unlink: return
            }
        }
        if let user {
            do { try resume(user) } catch { problem(error) }
        } else { feishuAccount(then:resume) }
    }

    func setupFeishu(_ user:FeishuAccount,existing:Bool = false,book:String = "",reconnect:Bool = false) throws {
        try require(!plan.tasks.isEmpty,"请先添加任务，再绑定飞书表格。")
        let base = plan.prefersBase || book.contains("/base/")
        let setup = FeishuSetup(count:plan.tasks.count,account:user.name,existing:existing,book:book,base:base)
        if reconnect { setup.mode.selectedSegment = 2; setup.form.textChanged?() }
        defer { setup.form.dispose() }
        while setup.form.run() {
            if setup.mode.selectedSegment==0 { try startFeishu(.newBook,user:user); return }
            let raw = setup.link.stringValue.clean, restore = setup.mode.selectedSegment == 2
            let url:String
            let list = base || restore || raw.contains("/base/")
            do { url = try FeishuBinding.bookURL(raw,base:list) }
            catch { problem(error); continue }
            if list || url.contains("/wiki/") {
                chooseFeishuTable(raw,user:user,restore:restore,allowSheet:!list)
            } else { try startFeishu(.newSheet(url),user:user) }
            return
        }
    }

    func chooseFeishuTable(_ raw:String,user:FeishuAccount,restore:Bool,allowSheet:Bool = false) {
        let origin = url, initial = plan
        feishuWork("正在读取数据表列表…",{ client in
            try FeishuSync(call:client.call).tableDirectory(raw)
        }) { [self] result in
            guard canRefresh,!showingHome,url==origin,plan==initial else {
                board.flash("项目已变化，请重新选择同步目标"); return
            }
            do {
                let directory = try result.get()
                let picker = FeishuTablePicker(directory,restore:restore)
                defer { picker.form.dispose() }
                guard picker.form.run() else { return }
                if picker.createNew {
                    guard alert("新增专用数据表？","将在「\(directory.name)」内新建数据表并同步 \(plan.tasks.count) 项任务，已有表保持不变。",
                                buttons:["取消","新建并同步"]) == 1 else { return }
                    try startFeishu(.newSheet(directory.book),user:user,preferBase:true)
                } else if let target = picker.selected {
                    if !restore,let binding = try url.flatMap({ try Library().feishu(for:$0) }),
                       binding.isBase,binding.book==directory.book,binding.sheetID==target.id {
                        try startFeishu(.update(binding),user:user)
                    } else {
                        try startFeishu(restore ? .reconnect(target.url):.appendTable(target.url),user:user)
                    }
                }
            } catch let issue as Issue where allowSheet && issue.code=="feishu_wiki_sheet" {
                guard alert("这是飞书电子表格","将在文件内新增工作表，已有工作表保持不变。",buttons:["取消","新建并同步"]) == 1 else { return }
                do { try startFeishu(.newSheet(raw),user:user) } catch { problem(error) }
            } catch {
                if alert("暂时无法选择数据表",error.localizedDescription,buttons:["取消","修改链接"])==1 {
                    do { try setupFeishu(user,existing:true,book:raw,reconnect:restore) } catch { problem(error) }
                }
            }
        }
    }

    func finishReplacement(_ binding:FeishuBinding,snapshot:FeishuSnapshot) {
        guard let old = binding.pendingRemoval else { return }
        feishuWork("多维表格已核对，正在移除原表…",{
            try FeishuSync(call:$0.call).removeOriginal(old)
        }) { [self] result in
            do {
                let library = try Library(), file = try library.projectFile(snapshot.project)
                try result.get()
                var verified = binding
                verified.pendingRemoval = nil
                try library.bindFeishu(verified,for:file)
                reportFeishu("已替换为多维表格 · 右键云朵打开",snapshot,file:file)
            } catch {
                let failure = error as? FeishuFailure
                guard canRefresh,original == snapshot.bytes,(try? Library().projectFile(snapshot.project)) == url else {
                    reportFeishu("新表已绑定，原表待处理 · 请重新点同步",snapshot,file:nil)
                    return
                }
                if failure == .scope || failure == .signedOut {
                    if alert("已绑定新表，移除原表需要授权","授权后只处理原同步表，不会再创建新表。",buttons:["稍后","继续授权"])==1 {
                        feishuAccount(renew:true,cleanup:true) { [self] account in
                            try require(account.digest==binding.accountDigest,"请使用本次同步的飞书账号移除原表。")
                            finishReplacement(binding,snapshot:snapshot)
                        }
                    }
                } else {
                    _ = alert("已绑定新表，原表移除待确认",error.localizedDescription+"\n再次同步会沿用当前多维表格。")
                }
            }
        }
    }

    func startFeishu(_ destination:FeishuSync.Destination,user:FeishuAccount,confirmed:Bool = false,preferBase:Bool = false,
                     snapshot selected:FeishuSnapshot? = nil) throws {
        let snapshot = try selected ?? captureFeishu()
        let document = snapshot.plan, bytes = snapshot.bytes
        func canDiscuss() -> Bool {
            guard canRefresh,original == bytes,let url,(try? Library().projectID(for:url)) == snapshot.project,
                  (try? Data(contentsOf:url)) == bytes else {
                reportFeishu("同步需要确认 · 请回原项目重新点同步",snapshot,file:nil)
                return false
            }
            return true
        }
        if case .update(let old) = destination,!old.isBase,document.prefersBase,
           old.accountDigest==user.digest,!confirmed {
            let detail = "将用「\(document.name)」的 \(document.tasks.count) 项任务建立可折叠的多维表格。核对后，独立原表移入回收站，合用文件只移除「\(old.name)」工作表。新链接需重新分享。"
            guard canDiscuss(),alert("替换飞书原表？",detail,buttons:["取消","替换并同步"])==1 else { return }
        }
        if case .update(let current) = destination,document.tasks.isEmpty,current.count>0 {
            guard canDiscuss(),alert("同步空计划？","将移除专用表中的 \(current.count) 行任务。",buttons:["取消","同步空计划"]) == 1 else { return }
        }
        let reconnecting:Bool
        if case .reconnect = destination { reconnecting = true } else { reconnecting = false }
        let message = reconnecting ? "正在核对已有多维表格":"后台同步「\(document.name.prefix(18))」· \(document.tasks.count) 项"
        reportFeishu(reconnecting ? "正在核对 · 不会写入云表":"正在后台同步 · 可继续编辑",snapshot,file:try Library().projectFile(snapshot.project))
        feishuWork(message,{ [self] client in
            try snapshot.publish(to:destination,from:user.digest,using:interactiveSync(client,snapshot),preferBase:preferBase)
        }) { [self] result in
            do {
                let receipt = try result.get()
                let binding = receipt.binding, file = receipt.file
                if binding.pendingRemoval != nil {
                    finishReplacement(binding,snapshot:snapshot)
                } else {
                    let changed = (try? Data(contentsOf:file)) != bytes
                    let status:String
                    let pending = binding.members?.values.filter { !$0.pending.isEmpty }.count ?? 0
                    if reconnecting { status = "已重新关联 · 云表未改动"+(changed ? " · 后续修改待同步":"") }
                    else if pending>0 { status = "已同步快照 · \(pending) 项责任人待匹配"+(changed ? " · 后续修改待同步":"") }
                    else if changed { status = "已同步点击时的版本 · 后续修改待同步" }
                    else if case .update = destination { status = (receipt.written ? "已同步到飞书":"飞书内容已是最新")+" · \(binding.count) 项任务" }
                    else { status = "已绑定「\(binding.name)」· 右键云朵打开" }
                    let revision = String(bytes.projectRevision.prefix(7))
                    reportFeishu(binding.syncWarnings?.first ?? status+" · "+revision,snapshot,file:file)
                }
            } catch let failure as FeishuFailure {
                if failure == .network {
                    reportFeishu("飞书连接失败 · 请检查网络后重试",snapshot,file:try? Library().projectFile(snapshot.project))
                    return
                }
                guard canDiscuss() else { return }
                if failure == .signedOut || failure == .scope {
                    let detail = failure == .scope && document.hasOwners ? "同步多人责任人还需要搜索飞书人员。请重新登录并确认授权。":failure.localizedDescription
                    guard alert("需要飞书授权",detail,buttons:["取消","重新登录"])==1 else { return }
                    feishuAccount(renew:true) { [self] account in
                        guard canDiscuss() else { return }
                        if case .update(let old) = destination { manageFeishu(old,user:account) }
                        else if case .reconnect(let book) = destination { try setupFeishu(account,book:book,reconnect:true) }
                        else if case .appendTable(let book) = destination { try setupFeishu(account,book:book) }
                        else if case .newSheet(let book) = destination { try setupFeishu(account,book:book) }
                        else { try setupFeishu(account) }
                    }
                } else if case .update(let old) = destination, failure != .network && failure != .component && failure != .configuration {
                    manageFeishu(old,user:user,failure:failure)
                } else if case .newSheet(let book) = destination,[.missingBook,.access].contains(failure) {
                    if alert("无法绑定这份表格",failure.localizedDescription,buttons:["取消","重新选择"])==1 {
                        do { try setupFeishu(user,book:book) } catch { problem(error) }
                    }
                } else { problem(failure) }
            } catch let issue as Issue where issue.code == "feishu_cancelled" {
                reportFeishu("已取消同步，云表未改动",snapshot,file:try? Library().projectFile(snapshot.project))
            } catch let conflict as FeishuConflict {
                guard canDiscuss(),let file = url else { return }
                guard case .update(let old) = destination else { problem(conflict); return }
                var detail = conflict.detail
                if let remote = conflict.remote,let source = old.sourceDigest {
                    do {
                        let base = try Library().exportBase(source,file:file,current:plan,bytes:bytes)
                        let feedback = try FeishuFeedback(remote,binding:old,base:base,current:plan)
                        let preview = feedback.preview()
                        defer { preview.dispose() }
                        guard preview.run(),canDiscuss() else { return }
                        try apply(feedback.plan,source:"飞书",summary:"回填飞书反馈 \(feedback.differences.count) 格")
                        guard !dirty else { return }
                        try startFeishu(.update(feedback.reviewed),user:user,confirmed:true)
                        return
                    } catch { detail = error.localizedDescription }
                }
                let choice = alert("飞书同步已暂停",detail,buttons:["取消","打开原表","更换目标"])
                if choice==1,let link = old.link { NSWorkspace.shared.open(link) }
                if choice==2 {
                    do { try setupFeishu(user,book:plan.prefersBase && !old.isBase ? "":old.book) } catch { problem(error) }
                }
            } catch {
                if canDiscuss() { problem(error) }
            }
        }
    }
}
