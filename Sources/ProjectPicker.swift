import Cocoa

final class ProjectPicker {
    enum Selection { case blank(ProjectKind), sample }
    let form = Form("新建项目",302,width:600)
    private var selected:Selection?

    init() {
        form.ok.keyEquivalent = ""
        form.ok.isHidden = true
        form.cancel.frame.origin.x = 492
        form.caption("选择一种开始方式",24,18,500).font = .systemFont(ofSize:16,weight:.semibold)
        form.caption("两种项目都能切换视图，也能自由组合。",24,262,310,hint:true)
        let sample = ActionButton("试用示例看板","play.circle") { [weak self] in
            self?.selected = .sample
            NSApp.stopModal(withCode:.OK)
        }
        sample.frame = Rect(x:346,y:256,width:136,height:32)
        sample.toolTip = "打开七张示例卡片，试试拖动和编辑"
        form.addSubview(sample)
        for (index,kind) in ProjectKind.allCases.enumerated() {
            let button = ProjectChoice(kind)
            button.frame = Rect(x:22+CGFloat(index)*286,y:54,width:270,height:188)
            button.target = self
            button.action = #selector(choose(_:))
            form.addSubview(button)
            if kind == .waterfall {
                button.keyEquivalent = "\r"
                form.first = button
                form.panel.defaultButtonCell = button.cell as? NSButtonCell
            }
        }
    }
    @objc func choose(_ sender:ProjectChoice) {
        selected = .blank(sender.kind)
        NSApp.stopModal(withCode:.OK)
    }
    func run() -> Selection? {
        defer { form.dispose() }
        return form.run() ? selected:nil
    }
}

final class ProjectChoice:NSButton {
    let kind:ProjectKind
    private var over = false
    override var isFlipped:Bool { true }
    init(_ kind:ProjectKind) {
        self.kind = kind
        super.init(frame:.zero)
        isBordered = false
        title = kind == .waterfall ? "瀑布计划":"敏捷看板"
        toolTip = kind == .waterfall ? "左侧填任务，右侧拖动甘特条调整日期":"先记下待办，拖动卡片更新进展"
        setAccessibilityLabel(title)
        setAccessibilityHelp(toolTip)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self))
    }
    required init?(coder:NSCoder) { fatalError() }
    override var acceptsFirstResponder:Bool { true }
    override func keyDown(with event:NSEvent) {
        if [36,76].contains(event.keyCode) { performClick(nil) }
        else { super.keyDown(with:event) }
    }
    override func mouseEntered(with event:NSEvent) { over = true; needsDisplay = true }
    override func mouseExited(with event:NSEvent) { over = false; needsDisplay = true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.pointingHand) }
    override func draw(_ dirtyRect:Rect) {
        let waterfall = kind == .waterfall
        let accent = waterfall ? Ink.blue:Ink.done
        let hot = over || isHighlighted
        box(bounds,hot ? accent:Ink.rule,12)
        box(bounds.insetBy(dx:hot ? 2:1,dy:hot ? 2:1),Ink.paper,11)
        box(Rect(x:12,y:12,width:246,height:91),waterfall ? Ink.focus:Ink.mint,8)
        if waterfall {
            box(Rect(x:21,y:22,width:73,height:71),Ink.paper,4)
            for i in 0..<3 {
                let y = CGFloat(32+i*23)
                box(Rect(x:29,y:y,width:7,height:6),i==0 ? Ink.done:Ink.split,2)
                box(Rect(x:43,y:y+1,width:CGFloat(42-i*6),height:4),Ink.sub.withAlphaComponent(0.7),2)
            }
            for x in stride(from:102,through:243,by:28) {
                line(CGFloat(x),24,CGFloat(x),91,accent.withAlphaComponent(0.14))
            }
            for (i,x) in [109,151,193].enumerated() {
                let y = CGFloat(29+i*23), start = CGFloat(x), length:CGFloat = i == 2 ? 47:36
                box(Rect(x:start,y:y,width:length,height:11),i == 1 ? Ink.bar:accent,4)
                if i<2 { stroke([Point(x:start+length,y:y+5),Point(x:start+length+11,y:y+5),Point(x:start+length+11,y:y+20)],Ink.blue,1.4) }
            }
        } else {
            for (i,color) in [Ink.sub,Ink.blue,Ink.done].enumerated() {
                let x = CGFloat(26+75*i)
                box(Rect(x:x,y:23,width:32,height:5),color,2.5)
                for j in 0..<(i == 1 ? 1:2) {
                    let y = CGFloat(34+29*j)
                    box(Rect(x:x,y:y,width:67,height:24),Ink.paper,4)
                    box(Rect(x:x+6,y:y+6,width:CGFloat(42-j*12),height:3),Ink.line,1.5)
                    box(Rect(x:x+6,y:y+14,width:17,height:4),color,2)
                }
            }
        }
        label(title,Rect(x:18,y:113,width:170,height:24),16,Ink.text,.semibold)
        icon("arrow.right",239,125,14,accent)
        label(waterfall ? "适合有明确交期的项目":"适合需求常变的小步迭代",Rect(x:18,y:140,width:244,height:19),12.5,Ink.text)
        label(toolTip!,Rect(x:18,y:160,width:244,height:18),11.5,Ink.sub)
    }
}

extension Planner {
    func newProject(_ kind:ProjectKind) {
        guard projectTabGroup != nil || allowSwitch() else { return }
        do {
            let page = try openPlan(.blank(kind,name:"未命名计划"))
            if kind == .waterfall { page.command("add") }
        } catch { problem(error) }
    }
}
