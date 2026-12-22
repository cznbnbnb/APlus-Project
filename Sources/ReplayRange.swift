import Cocoa

extension Revision {
    var author:String {
        if source.hasPrefix("AI · ") { return "AI" }
        if source.hasPrefix("CLI · ") { return "命令行" }
        return source == "文件" ? "外部文件":source
    }
}

// The lower boundary is a snapshot. Its own edit is excluded, exactly like
// comparing V3 with V7 in History. Persist version numbers, not rounded dates.
struct ReplayTimeline {
    let versions:[Revision]  // oldest first
    let previous:Int?
    let current:Int?

    func interval(from start:Int,to end:Int,onlyAI:Bool,name:String = "自选区间") -> ReplayNotice? {
        guard start<end,let last = versions.last(where:{
            $0.number>start && $0.number<=end && (!onlyAI || $0.source.hasPrefix("AI · "))
        }) else { return nil }
        return ReplayNotice(first:start+1,last:end,seen:2,source:last.source,scope:onlyAI ? .ai:.all,rangeName:name)
    }
    var betweenVisits:ReplayNotice? {
        guard let previous,let current else { return nil }
        return interval(from:previous,to:current,onlyAI:true,name:"上次至本次打开")
    }
    var live:ReplayNotice? {
        guard let current,let end = versions.last else { return nil }
        return interval(from:current,to:end.number,onlyAI:true,name:"本次打开后")
    }
    func index(at time:Date) -> Int {
        // The picker displays seconds. Include all commits within the selected
        // second; the version menus can distinguish even simultaneous saves.
        let limit = floor(time.timeIntervalSince1970)+1
        return versions.lastIndex { $0.created.timeIntervalSince1970 < limit } ?? 0
    }
    func choose(_ selection:ReplayNotice?) throws -> ReplayNotice? {
        guard let first = versions.first,let last = versions.last,last.number>first.number else {
            throw Issue("这份计划还没有两个可比较的版本。再次保存修改后即可回放。")
        }
        let f = Form("回放区间",294,width:595,accept:"查看报告")
        defer { f.dispose() }
        f.caption("快捷选择",20,19,74)
        let presets = NSSegmentedControl(labels:["上次至本次打开","本次打开后","全部历史"],trackingMode:.selectOne,target:nil,action:nil)
        presets.frame = Rect(x:105,y:14,width:375,height:30)
        presets.setEnabled(previous != nil,forSegment:0)
        presets.setEnabled(current != nil,forSegment:1)
        f.addSubview(presets)
        let labels = versions.map { "V\($0.number)   ·   \($0.source)   \($0.summary.prefix(32))" }
        var menus = [NSPopUpButton](),dates = [NSDatePicker]()
        for (i,label) in ["起始版本","结束版本"].enumerated() {
            let y = CGFloat(62+i*43)
            f.caption(label,20,y+3,78)
            let menu = f.pick(labels,105,y,232)
            menu.setAccessibilityLabel(label)
            let date = NSDatePicker(frame:Rect(x:350,y:y,width:225,height:28))
            date.datePickerStyle = .textFieldAndStepper
            date.datePickerElements = [.yearMonthDay,.hourMinuteSecond]
            date.locale = Locale(identifier:"zh_CN")
            date.datePickerMode = .single
            date.setAccessibilityLabel(i == 0 ? "开始时间":"结束时间")
            f.addSubview(date); menus.append(menu); dates.append(date)
        }
        let source = NSSegmentedControl(labels:["仅 AI 修改","全部来源"],trackingMode:.selectOne,target:nil,action:nil)
        source.frame = Rect(x:105,y:148,width:224,height:28)
        source.selectedSegment = selection?.scope == .all || selection?.scope == .events && selection?.actor != "AI" ? 1:0
        f.caption("包含内容",20,152,78)
        f.addSubview(source)
        let result = f.caption("",22,191,550)
        f.caption("以起始版本为底稿，回放之后的修改，包含结束版本。",22,213,550,hint:true)
        f.caption("只读回放，不改动当前计划",22,252,302,hint:true)
        var picked:ReplayNotice?
        func refresh() {
            let a = versions[menus[0].indexOfSelectedItem].number
            let b = versions[menus[1].indexOfSelectedItem].number
            let ai = source.selectedSegment == 0
            let n = presets.selectedSegment
            let title = n<0 ? "自选区间":presets.label(forSegment:n)!
            picked = interval(from:a,to:b,onlyAI:ai,name:title)
            f.ok.isEnabled = picked != nil
            result.textColor = picked == nil ? Ink.amber:Ink.blue
            if a>b { result.stringValue = "结束版本需要晚于起始版本" }
            else if a==b { result.stringValue = "这个区间没有新版本，可以改选更早的起点" }
            else if picked == nil { result.stringValue = "区间内没有 AI 修改，可切换到全部来源或扩大范围" }
            else {
                let count = versions.filter { $0.number>a && $0.number<=b && $0.source.hasPrefix("AI · ") }.count
                let other = b-a-count
                let skip = ai ? "已排除其他 \(other) 个版本":"其他版本 \(other) 个"
                result.stringValue = "V\(a) → V\(b)    ·    AI 修改 \(count) 次"+(other>0 ? "    ·    "+skip:"")
            }
        }
        func select(_ a:Int,_ b:Int) {
            for (i,number) in [a,b].enumerated() {
                let j = versions.firstIndex { $0.number==number }!
                menus[i].selectItem(at:j); dates[i].dateValue = versions[j].created
            }
            presets.selectedSegment = a == previous && b == current ? 0:a == current && b == last.number ? 1:
                a == first.number && b == last.number ? 2:-1
            refresh()
        }
        f.onChange(presets) {
            switch presets.selectedSegment {
            case 0: select(previous!,current!)
            case 1: select(current!,last.number)
            default: select(first.number,last.number)
            }
        }
        for i in menus.indices {
            f.onChange(menus[i]) {
                presets.selectedSegment = -1
                dates[i].dateValue = versions[menus[i].indexOfSelectedItem].created
                refresh()
            }
            f.onChange(dates[i]) {
                presets.selectedSegment = -1
                menus[i].selectItem(at:index(at:dates[i].dateValue))
                refresh()
            }
        }
        f.onChange(source,refresh)
        if let selection { select(selection.first-1,selection.last) }
        else if let previous,let current { select(previous,current) }
        else { select(first.number,last.number) }
        return f.run() ? picked:nil
    }
}
