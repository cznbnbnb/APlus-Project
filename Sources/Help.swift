import Cocoa

struct HelpGuide:Decodable {
    struct Topic:Decodable {
        let title,symbol,question,tip:String
        let demo:Bool?
        let steps:[String]
    }
    let feedbackURL:URL
    let topics:[Topic]

    func feedback() {
        if !NSWorkspace.shared.open(feedbackURL) {
            let alert = NSAlert()
            alert.messageText = "无法打开浏览器，请复制问卷地址"
            alert.informativeText = feedbackURL.absoluteString
            alert.addButton(withTitle:"复制地址")
            alert.addButton(withTitle:"取消")
            if alert.runModal() == .alertFirstButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(feedbackURL.absoluteString,forType:.string)
            }
        }
    }

    static func load() throws -> HelpGuide {
        let path = Bundle.main.url(forResource:"Help",withExtension:"json") ?? fileURL("Shared/Help.json")
        let guide = try JSONDecoder().decode(HelpGuide.self,from:Data(contentsOf:path))
        guard guide.feedbackURL.scheme == "https",guide.feedbackURL.host == "sharetronic.feishu.cn",
              guide.feedbackURL.path.hasPrefix("/share/base/") else { throw Issue("反馈问卷地址无效。") }
        return guide
    }
}

final class HelpPanel {
    let form = Form("使用帮助",470,width:740,accept:"完成")
    let search = NSSearchField(frame:Rect(x:17,y:21,width:176,height:27))
    let guide:HelpGuide
    var buttons = [ActionButton]()
    var detail = [NSView]()
    var showReplay = false
    init(_ guide:HelpGuide) {
        self.guide = guide
        form.cancel.isHidden = true
        form.ok.keyEquivalent = "\u{1b}"
        form.first = search
        search.placeholderString = "搜索帮助"
        search.sendsSearchStringImmediately = true
        search.delegate = form
        form.addSubview(search)
        form.textChanged = { [weak self] in self?.filter() }
        form.onChange(search) { [weak self] in self?.filter() }
        for (i,topic) in guide.topics.enumerated() {
            let button = ActionButton(topic.title,topic.symbol) { [weak self] in self?.select(i) }
            button.alignmentLeft = true
            buttons.append(button)
            form.addSubview(button)
        }
        let line = NSBox(frame:Rect(x:208,y:19,width:1,height:374))
        line.boxType = .separator
        form.addSubview(line)
        let bottom = NSBox(frame:Rect(x:18,y:406,width:704,height:1))
        bottom.boxType = .separator
        form.addSubview(bottom)
        form.caption("APlus Project  \(appVersion)    ·    macOS",22,432,214,hint:true)
        let feedback = ActionButton("问题反馈","bubble.left",.selected) { guide.feedback() }
        feedback.frame = Rect(x:503,y:424,width:114,height:32)
        feedback.toolTip = "在浏览器中打开飞书问卷。可免登录填写，登录后可查看自己的提交记录。"
        form.addSubview(feedback)
        filter()
    }
    func filter() {
        let query = search.stringValue.clean
        var row = 0
        for (topic,button) in zip(guide.topics,buttons) {
            let words = [topic.title,topic.question,topic.tip]+topic.steps
            button.isHidden = !query.isEmpty && !words.contains { $0.localizedCaseInsensitiveContains(query) }
            if !button.isHidden {
                let step = min(37,floor(338/CGFloat(guide.topics.count)))
                button.frame = Rect(x:16,y:60+CGFloat(row)*step,width:178,height:step-2)
                row += 1
            }
        }
        select(buttons.firstIndex { !$0.isHidden })
    }
    func select(_ index:Int?) {
        for view in detail { view.removeFromSuperview() }
        detail.removeAll()
        for (i,button) in buttons.enumerated() { button.style = i == index ? .selected:.quiet }
        let topic = index.map { guide.topics[$0] }
        let heading = form.caption(topic?.question ?? "没找到相关帮助",233,20,topic?.demo == true ? 365:480)
        heading.font = .systemFont(ofSize:19,weight:.semibold)
        heading.frame.size.height = 30
        detail.append(heading)
        guard let topic else {
            detail.append(form.caption("试试「导入」「工期」或「撤销」，也可以点下方的「问题反馈」。",233,74,480))
            return
        }
        var y:CGFloat = 72
        if topic.demo == true {
            let demo = HelpTimeline(frame:Rect(x:233,y:62,width:476,height:157))
            let restart = ActionButton("再看一次","arrow.clockwise") { demo.play() }
            restart.frame = Rect(x:606,y:18,width:104,height:32)
            restart.isHidden = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let replay = ActionButton("体验 AI 回放","play.circle",.outline) { [weak self] in
                self?.showReplay = true
                NSApp.stopModal(withCode:.OK)
            }
            replay.frame = Rect(x:356,y:424,width:132,height:32)
            for view in [demo,restart,replay] { form.addSubview(view); detail.append(view) }
            demo.play()
            y = 236
        }
        for (i,step) in topic.steps.enumerated() {
            let number = form.caption("\(i+1)",233,y,24)
            number.alignment = .center
            number.textColor = Ink.blue
            number.font = .systemFont(ofSize:13,weight:.semibold)
            number.wantsLayer = true
            number.layer?.cornerRadius = 10
            number.layer?.backgroundColor = Ink.focus.cgColor
            let text = NSTextField(wrappingLabelWithString:step)
            text.textColor = Ink.text
            text.font = .systemFont(ofSize:13.5)
            text.preferredMaxLayoutWidth = 443
            let height = text.fittingSize.height
            text.frame = Rect(x:266,y:y,width:443,height:height)
            form.addSubview(text)
            detail.append(contentsOf:[number,text])
            y += max(20,height)+18
        }
        let tip = NSTextField(wrappingLabelWithString:topic.tip)
        tip.textColor = Ink.sub
        tip.font = .systemFont(ofSize:12.5,weight:.medium)
        tip.preferredMaxLayoutWidth = 476
        tip.frame = Rect(x:233,y:350,width:476,height:tip.fittingSize.height)
        form.addSubview(tip)
        detail.append(tip)
    }
}

// A single short pass, drawn in points. No player, network, or project access.
final class HelpTimeline:NSView {
    override var isFlipped:Bool { true }
    private var timer:Timer?
    private var seconds:Double = 4
    override func viewDidMoveToWindow() {
        if window == nil { timer?.invalidate() }
    }
    func play() {
        timer?.invalidate()
        setAccessibilityElement(true)
        setAccessibilityLabel("试排示例。样机制作从四天缩短到两天，联调跟着提前，交付从第七个工作日提前到第五个工作日。")
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        seconds = reduce ? 4:0
        needsDisplay = true
        if reduce { return }
        let start = ProcessInfo.processInfo.systemUptime
        let clock = Timer(timeInterval:1.0/30,repeats:true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.seconds = ProcessInfo.processInfo.systemUptime-start
            self.needsDisplay = true
            if self.seconds >= 4 { timer.invalidate() }
        }
        timer = clock
        RunLoop.main.add(clock,forMode:.common)
    }
    override func draw(_ dirtyRect:Rect) {
        func move(_ start:Double) -> CGFloat {
            let t = min(1,max(0,(seconds-start)/0.95))
            return t*t*(3-2*t)
        }
        let first = move(1.1), second = move(1.85), third = move(2.6)
        box(bounds,Ink.rule,10)
        box(bounds.insetBy(dx:1,dy:1),Ink.paper,9)
        box(Rect(x:8,y:8,width:460,height:31),Ink.focus,6)
        icon("sparkles",25,24,14,Ink.blue)
        let prompt = "把样机制作从 4 天改成 2 天，先试排，看看能提前多久。"
        let letters = min(prompt.count,Int(seconds*30))
        label(String(prompt.prefix(letters)),Rect(x:42,y:8,width:415,height:31),12.5,Ink.blue,.medium)
        let x:CGFloat = 108, day:CGFloat = 49
        for i in 0..<7 {
            let left = x+day*CGFloat(i)
            label("第 \(i+1) 天",Rect(x:left,y:43,width:day,height:20),10.5,Ink.sub,.regular,.center)
            line(left,65,left,144,Ink.grid)
        }
        for (i,name) in ["样机制作","联调测试","交付"].enumerated() {
            label(name,Rect(x:16,y:64+CGFloat(i)*28,width:86,height:24),12.5,Ink.text,.medium)
        }
        box(Rect(x:x+2,y:69,width:4*day-4,height:14),Ink.rule,4)
        box(Rect(x:x+2,y:69,width:(4-2*first)*day-4,height:14),Ink.primary,4)
        box(Rect(x:x+4*day+2,y:97,width:2*day-4,height:14),Ink.rule,4)
        box(Rect(x:x+(4-2*second)*day+2,y:97,width:2*day-4,height:14),Ink.done,4)
        diamond(x+6.5*day,132,8,Ink.split)
        let target = x+(6.5-2*third)*day
        diamond(target,132,8,Ink.blue)
        if third >= 1 { label("提前 2 天",Rect(x:target+15,y:120,width:75,height:24),12,Ink.done,.semibold) }
    }
}
