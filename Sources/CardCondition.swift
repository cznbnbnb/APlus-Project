import Cocoa

// Short anchored prompts for a single setting. Task fields use CardQuickPanel.
final class CardCondition:NSViewController, NSPopoverDelegate {
    static let operations = [("eq","是"),("no","不是"),("has","包含"),("blank","为空"),("filled","不为空"),
                             ("lt","小于"),("gt","大于"),("today","今天"),("soon","未来 7 天"),("late","已逾期")]
    weak var host:KanbanView?
    let first = NSPopUpButton()
    let op = NSPopUpButton()
    let value = NSComboBox()
    let options = NSTextField()
    let text = NSTextView()
    let message = NSTextField(labelWithString:"")
    let pop = NSPopover()
    var fields = [String]()
    var operations = [(String,String)]()
    var confirm:(String)->String? = { _ in nil }
    var multiline = false
    var newColumn = false
    #if APLUS_BACKGROUND_TESTS
    override func viewWillAppear() {
        super.viewWillAppear()
        view.window?.prepareForBackgroundTest()
    }
    #endif
    func show(_ host:KanbanView,from anchor:NSView,title:String,initial:String = "",hint:String = "",accept:String = "保存",at rect:Rect? = nil) {
        self.host = host
        let rules = !fields.isEmpty
        let height:CGFloat = multiline ? 216:newColumn ? 172:rules ? 163:134
        let view = NSView(frame:Rect(x:0,y:0,width:322,height:height)); self.view = view
        let label = NSTextField(labelWithString:title)
        label.font = .systemFont(ofSize:14,weight:.semibold)
        label.frame = Rect(x:15,y:height-34,width:298,height:22)
        view.addSubview(label)
        if rules {
            first.addItems(withTitles:fields.map(host.fieldName))
            first.frame = Rect(x:12,y:height-65,width:162,height:26)
            op.frame = Rect(x:175,y:height-65,width:134,height:26)
            for b in [first,op] { view.addSubview(b); b.target = self; b.action = #selector(changed(_:)) }
            changed(first)
        }
        if multiline {
            let scroll = NSScrollView(frame:Rect(x:15,y:67,width:292,height:107))
            scroll.borderType = .bezelBorder; scroll.hasVerticalScroller = true
            text.isRichText = false; text.isVerticallyResizable = true; text.isHorizontallyResizable = false
            text.frame = Rect(origin:.zero,size:scroll.contentSize)
            text.textContainer?.widthTracksTextView = true; text.textContainerInset = NSSize(width:5,height:6)
            text.font = .systemFont(ofSize:13); text.string = initial; text.allowsUndo = true
            scroll.documentView = text; view.addSubview(scroll)
        } else {
            value.frame = Rect(x:13,y:newColumn ? 102:65,width:296,height:26)
            value.stringValue = initial
            if newColumn {
                value.placeholderString = "列名，例如「样件状态」"
                options.placeholderString = "例如 待发货、在途、已签收"
                options.setAccessibilityLabel("单选项，用逗号或顿号分隔")
                options.frame = Rect(x:15,y:66,width:292,height:25)
                options.target = self; options.action = #selector(apply)
                view.addSubview(options)
            }
            value.setAccessibilityLabel(title)
            value.isButtonBordered = rules; value.numberOfVisibleItems = 7
            value.completes = false; view.addSubview(value)
            value.target = self; value.action = newColumn ? #selector(editOptions):#selector(apply)
        }
        message.stringValue = hint
        message.textColor = Ink.sub; message.lineBreakMode = .byTruncatingTail
        message.frame = Rect(x:15,y:41,width:298,height:20); message.font = .systemFont(ofSize:11.5)
        view.addSubview(message)
        let save = ActionButton(accept,"",.primary) { [weak self] in self?.apply() }
        save.frame = Rect(x:231,y:8,width:77,height:28); save.keyEquivalent = "\r"
        let cancel = ActionButton("取消") { [weak self] in self?.pop.close() }
        cancel.frame = Rect(x:156,y:8,width:66,height:28); cancel.keyEquivalent = "\u{1b}"
        view.addSubview(save); view.addSubview(cancel)
        host.activePopover?.close(); host.activePopover = pop
        pop.contentViewController = self; pop.delegate = self
        pop.behavior = .transient; pop.animates = false
        pop.show(relativeTo:rect ?? anchor.bounds,of:anchor,preferredEdge:.maxY)
        view.window?.makeFirstResponder(multiline ? text:value)
    }
    @objc func editOptions() { view.window?.makeFirstResponder(options) }
    @objc func changed(_ sender:NSPopUpButton) {
        guard let host else { return }
        let key = fields[first.indexOfSelectedItem]
        if sender === first {
            operations = Self.operations.filter { pair in
                if ["today","soon","late"].contains(pair.0) { return key=="due" }
                if ["lt","gt"].contains(pair.0) { return ["due","id","progress","priority"].contains(key) }
                return true
            }
            let comparisons = ["lt":"低于","gt":"高于"]
            op.removeAllItems()
            op.addItems(withTitles:operations.map { key=="priority" ? comparisons[$0.0] ?? $0.1:$0.1 })
            value.stringValue = ""; value.removeAllItems()
            if host.groupKeys.contains(key) {
                let list = host.app.plan.cardColumns(key).filter { !$0.key.isEmpty }
                value.addItems(withObjectValues:list.map { key=="priority" ? $0.key:$0.title })
            }
            value.placeholderString = key=="due" ? "例如 2026-12-31":key=="progress" ? "百分比，如 60":"输入或选择条件"
        }
        value.isEnabled = ["eq","no","has","lt","gt"].contains(operations[op.indexOfSelectedItem].0)
    }
    @objc func apply() {
        let trimmed = (multiline ? text.string:value.stringValue).clean
        if let problem = confirm(trimmed) {
            message.textColor = Ink.risk; message.stringValue = problem; message.toolTip = problem
            return
        }
        pop.close()
    }
    func popoverDidClose(_ notification:Notification) {
        if host?.activePopover === pop { host?.activePopover = nil }
        host?.refreshDay()
        pop.contentViewController = nil
        confirm = { _ in nil }
    }
}

extension KanbanView {
    func prompt(_ button:NSView,title:String,value:String,hint:String,multiline:Bool = false,at rect:Rect? = nil,
                _ action:@escaping (String)->String?) {
        let box = CardCondition()
        box.confirm = action; box.multiline = multiline
        box.show(self,from:button,title:title,initial:value,hint:hint,at:rect)
    }
    func rulePicker(_ button:NSView,editing index:Int? = nil) {
        let picker = CardCondition()
        picker.fields = filterKeys
        picker.confirm = { [weak self, weak picker] text in
            guard let picker,let self else { return nil }
            let key = picker.fields[picker.first.indexOfSelectedItem]
            let op = picker.operations[picker.op.indexOfSelectedItem].0
            let usesText = picker.value.isEnabled
            if usesText && text.isEmpty { return "请填写条件，或选择「为空」。" }
            if usesText && key=="due" && op != "has",(try? Day(text)) == nil { return "请填写有效日期，如 2026-12-31。" }
            if usesText && ["id","progress"].contains(key) && op != "has" && Int(text.trimmingCharacters(in:CharacterSet(charactersIn:"%％"))) == nil { return "请填写整数。" }
            var value = usesText ? text:""
            if ["eq","no"].contains(op),key=="status" || key.hasPrefix("field-") {
                value = self.app.plan.cardColumns(key).first { $0.title==text }?.key ?? text
            }
            let rule = CardRule(key:key,op:op,value:value)
            if let index { self.query.rules[index] = rule }
            else if !self.query.rules.contains(rule) { self.query.rules.append(rule) }
            self.searchChanged()
            if self.resultIDs.isEmpty { self.board.flash("没有符合条件的任务。可点「筛选」移除条件。") }
            return nil
        }
        picker.show(self,from:button,title:index == nil ? "添加筛选条件":"修改筛选条件",hint:"可继续添加，组合时可选满足全部或任一。",accept:index == nil ? "添加":"保存")
        if let index {
            let rule = query.rules[index]
            if let i = picker.fields.firstIndex(of:rule.key) {
                picker.first.selectItem(at:i); picker.changed(picker.first)
                if let op = picker.operations.firstIndex(where:{ $0.0==rule.op }) {
                    picker.op.selectItem(at:op); picker.changed(picker.op)
                }
                picker.value.stringValue = conditionValue(rule)
            }
        }
    }
    func captureTitles(_ anchor:NSView) {
        prompt(anchor,title:"批量添加任务",value:"",hint:"一行一项，一次撤销整批。",multiline:true) { text in
            let titles = text.components(separatedBy:.newlines).map(\.clean).filter { !$0.isEmpty }
            if titles.isEmpty { return "请至少填写一项任务。" }
            do {
                let edits = titles.map { PlanEdit(op:"add",fields:["title":$0]) }
                let changes = try self.app.plan.applying(edits)
                try self.app.apply(changes.plan,summary:"批量添加 \(edits.count) 项")
                if let id = changes.ids.first(where:self.resultIDs.contains) { self.focus(id) }
                self.board.flash("已添加 \(edits.count) 项　⌘Z 撤销")
                return nil
            } catch { return error.localizedDescription }
        }
    }
    func batchMenu(_ ids:[Int],button:NSView) {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title:"仅修改选中的 \(ids.count) 项",action:nil,keyEquivalent:""))
        for lane in KanbanLane.allCases {
            menu.addItem(Choice("改为"+lane.title) {
                let edits = ids.map { PlanEdit(op:"update",id:$0,fields:["status":lane.rawValue]) }
                do {
                    guard let proposal = try self.app.resolveEdits(edits,bulk:true) else { return }
                    try self.app.apply(proposal.plan,summary:"批量修改状态")
                    self.board.flash("已修改 \(ids.count) 项　⌘Z 撤销")
                } catch { self.board.flash(error.localizedDescription) }
            })
        }
        for key in ["owner","priority","due","phase"] {
            let title = key=="owner" ? "添加负责人":fieldName(key)
            menu.addItem(Choice(title+"…") { self.batchField(key,title:title,ids:ids,button:button) })
        }
        showMenu(menu,from:button)
    }
    func batchField(_ key:String,title:String,ids:[Int],button:NSView) {
        let hint = key=="owner" ? "保留原有成员，多人用顿号分隔":key=="priority" ? "高、中、低，留空清除":
            key=="due" ? "日期格式 2026-12-31，留空清除":"请选齐阶段下的所有子任务，留空清除"
        prompt(button,title:"\(title) · 选中 \(ids.count) 项",value:"",hint:hint) { text in
            if key == "owner" && text.parts.isEmpty { return "请填写姓名。" }
            let selected = Set(ids)
            var edits = [PlanEdit]()
            let schedule = self.app.schedule
            for (i,task) in self.app.plan.tasks.enumerated() {
                if key == "phase",task.parentId != nil { continue }
                if key == "phase",let phase = schedule.childPhases[task.id] {
                    // Only the leaves are cards. A complete selection can update
                    // their root once, even when the cards are sorted or filtered.
                    let members = self.app.plan.tasks[i+1..<schedule.outline.end[i]]
                    let count = members.reduce(0) { $0 + (selected.contains($1.id) ? 1:0) }
                    if count == 0 { continue }
                    guard count == phase.count else { return "请选齐「\(task.title)」下的所有子任务。" }
                } else if !selected.contains(task.id) { continue }
                var value = text
                if key == "owner" {
                    var names = task.owner.parts
                    for name in text.parts where !names.contains(name) { names.append(name) }
                    value = names.joined(separator:"、")
                }
                edits.append(PlanEdit(op:"update",id:task.id,fields:[key:value]))
            }
            do {
                let plan = self.app.plan
                let next = try plan.applying(edits,references:self.app.schedule.outline).plan
                let count = zip(plan.tasks,next.tasks).reduce(0) { $0 + ($1.0 == $1.1 ? 0:1) }
                try self.app.apply(next,summary:"批量\(title)")
                self.board.flash("已修改 \(count) 项　⌘Z 撤销")
                return nil
            } catch { return error.localizedDescription }
        }
    }
}
