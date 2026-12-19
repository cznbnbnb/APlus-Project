import Cocoa

struct FeishuSetup {
    let form:Form
    let mode = NSSegmentedControl(labels:["新建云表","新增工作表","重新关联"],trackingMode:.selectOne,target:nil,action:nil)
    let link = NSTextField(string:"")

    init(count:Int,account:String,existing:Bool = false,book:String = "",base:Bool = false) {
        form = Form(base ? "绑定飞书多维表格":"绑定飞书电子表格",306,width:556,accept:"绑定并同步")
        if base {
            mode.setLabel("新建多维表格",forSegment:0)
            mode.setLabel("新增数据表",forSegment:1)
        }
        let heading = form.caption("后台同步当前版本  ·  \(account)",22,18,512)
        heading.toolTip = heading.stringValue
        heading.font = .systemFont(ofSize:15,weight:.semibold)
        form.caption("共 \(count) 项任务，含隐藏任务。整列为空的字段会跳过。",22,45,512,hint:true)
        mode.frame = Rect(x:19,y:77,width:518,height:30)
        mode.segmentDistribution = .fillEqually
        mode.selectedSegment = existing || !book.isEmpty ? 1:0
        form.addSubview(mode)
        let caption = form.caption(base ? "飞书多维表格或知识库链接":"飞书电子表格或知识库表格链接",22,121,512)
        link.stringValue = book
        link.frame = Rect(x:22,y:153,width:512,height:26)
        link.placeholderString = base ? "粘贴 /base/ 或 /wiki/ 完整链接":"请粘贴完整链接"
        link.usesSingleLineMode = true
        link.delegate = form
        link.setAccessibilityLabel("飞书表格链接")
        form.addSubview(link)
        let target = form.caption(base ? "支持多人责任人、折叠阶段及子任务":"将在我的云空间新建同名表格",22,122,512)
        let tab = form.caption(base ? "在我的云空间新建同名多维表格，不主动分享。":"写入「项目计划」工作表，不主动分享。",22,158,512,hint:true)
        let note = form.caption("",22,203,512,hint:true)
        form.caption("支持回填责任人、进度、状态和描述。云端有改动时，先核对再合并。",22,226,512,hint:true)
        let field = link, control = mode, panel = form
        let change = {
            let new = control.selectedSegment == 0
            target.isHidden = !new; tab.isHidden = !new
            caption.isHidden = new; field.isHidden = new
            let reconnect = control.selectedSegment == 2
            caption.stringValue = reconnect ? "粘贴已同步的多维表格链接":(base ? "飞书多维表格或知识库链接":"飞书电子表格或知识库表格链接")
            field.placeholderString = reconnect || base ? "粘贴 /base/ 或 /wiki/ 完整链接":"请粘贴完整链接"
            panel.ok.title = reconnect ? "核对并关联":"绑定并同步"
            note.stringValue = reconnect ? "只核对已有记录。内容一致才恢复绑定，不会写入云表。":
                (new ? "同步期间可继续编辑。后续修改请再次点云朵同步。":"将新增专用数据表，原文件的协作者可能看到计划。")
            panel.first = new ? control:field
            panel.ok.isEnabled = new || !field.stringValue.clean.isEmpty
        }
        form.onChange(mode) {
            change()
            panel.panel.makeFirstResponder(panel.first)
        }
        form.textChanged = change
        change()
    }
}

final class FeishuAccountPanel {
    let form:Form
    private(set) var signOut = false

    init(account:FeishuAccount?,configured:Bool,renew:Bool,cleanup:Bool = false) {
        let loggedIn = account?.ready == true && !renew
        form = Form("飞书账号",222,width:494,accept:loggedIn ? "完成":"登录飞书",dismiss:"取消")
        let heading = account.map { (loggedIn ? "已登录  ·  ":"请重新授权  ·  ")+$0.name } ?? "登录飞书，同步项目计划"
        let label = form.caption(heading,22,19,450)
        label.font = .systemFont(ofSize:16,weight:.semibold)
        label.toolTip = heading
        if loggedIn {
            form.caption("点项目工具栏的云朵同步，右键云朵可重建或更换表格。",22,60,452)
            form.caption("退出后，所有窗口暂停飞书同步，项目和绑定都会保留。",22,91,452,hint:true)
            form.caption("此操作只退出 APlus Project 中的飞书账号。",22,114,452,hint:true)
            form.cancel.isHidden = true
        } else {
            form.caption(configured ? "用飞书扫码或在浏览器授权，完成后会自动返回。":"首次登录有两步，先确认应用接入，再授权表格。",22,59,452)
            form.caption(cleanup ? "替换原表需要移除旧工作表或将原文件移入回收站。":"用于读写表格、解析知识库链接，按需搜索责任人。",22,89,452,hint:true)
            form.caption("登录信息留在此 Mac。只有确认同步后才会上传计划。",22,114,452,hint:true)
        }
        if account != nil {
            form.button("退出登录",18,176,112) { [weak self] in
                self?.signOut = true
                NSApp.stopModal(withCode:.OK)
            }
        }
    }
}

final class FeishuBindingPanel {
    enum Choice { case original, rebuild, newBook, other, unlink }
    let form:Form
    private(set) var choice:Choice?

    init(_ binding:FeishuBinding,count:Int,account:String? = nil,failure:FeishuFailure? = nil,migrate:Bool = false) {
        let verify = failure == .confirmAccount
        let rebuild = failure == .missingSheet
        let heading = verify ? "确认同步目标":(failure == nil ? "管理飞书绑定":"飞书同步已暂停")
        form = Form(heading,299,width:556,accept:"关闭")
        form.cancel.isHidden = true
        form.ok.keyEquivalent = "\u{1b}"
        let title = form.caption(failure?.localizedDescription ?? "已绑定「\(binding.name)」",22,19,512)
        title.font = .systemFont(ofSize:15,weight:.semibold)
        title.toolTip = title.stringValue
        let when = DateFormatter.localizedString(from:binding.synced,dateStyle:.short,timeStyle:.short)
        let kind = binding.isBase ? "多维表格":"工作表"
        let detail = form.caption((account.map { $0+"   ·   " } ?? "")+kind+"「\(binding.name)」   ·   上次核对 \(when)",22,48,510,hint:true)
        detail.toolTip = detail.stringValue
        var status = "本地共 \(count) 项任务。核对成功后才更新绑定。"
        if migrate { status += " 同步时直接替换为可折叠的多维表格。" }
        if binding.pendingRemoval != nil { status = "已绑定多维表格，原表待移除。请再次同步。" }
        if let count = binding.members?.values.filter({ !$0.pending.isEmpty }).count,count>0 {
            status = "\(count) 项责任人待匹配。同名人员可在同步时直接选择。"
        }
        if binding.peopleNeedSync == true { status = "已调整同名责任人，下次同步时更新云表。" }
        form.caption(status,22,79,512)
        func option(_ text:String,_ x:CGFloat,_ y:CGFloat,_ value:Choice) {
            let button = form.button(text,x,y,250) { [weak self] in
                self?.choice = value
                NSApp.stopModal(withCode:.OK)
            }
            button.isEnabled = count>0 || value == .original
            if value == .rebuild || (value == .newBook && failure == .missingBook) || (value == .original && verify) {
                button.contentTintColor = Ink.blue
            }
        }
        form.button("打开原表",18,119,250) {
            if let link = binding.link { NSWorkspace.shared.open(link) }
        }
        if rebuild {
            option(migrate ? "新建多维表格并同步":(binding.isBase ? "在原文件重建数据表":"在原文件重建工作表"),286,119,.rebuild)
        } else {
            option(migrate ? "替换为多维表格":(verify || failure == nil ? "同步到原表":"重试同步原表"),286,119,.original)
        }
        option(failure == .missingBook ? "新建云表并同步":"新建云表",18,162,.newBook)
        option("绑定其他表格",286,162,.other)
        var tip = "原表已移到回收站？可新建云表，或先在飞书恢复原文件。"
        if rebuild { tip = migrate ? "原工作表已移除，将在云空间新建多维表格。":"重建会上传完整计划，原文件的协作者可能看到内容。" }
        if migrate && failure == nil { tip = "新表使用新链接。原文件中的其他工作表不受影响。" }
        if verify { tip = "请先核对账号和目标文件，确认后才会读写工作表内容。" }
        if failure == .access { tip = "可先向表格所有者申请编辑权限，再重试原表。" }
        if failure == .missingBook { tip = "可先在飞书恢复原表，或直接将全部任务和描述同步到新云表。" }
        if failure == .missingBook && binding.isBase { tip = "已有同步过的新表？点「绑定其他表格」再选「重新关联」，避免重复建表。" }
        form.caption(tip,22,209,512,hint:true)
        form.button("解除绑定",18,253,116) { [weak self] in
            self?.choice = .unlink
            NSApp.stopModal(withCode:.OK)
        }
    }
}
