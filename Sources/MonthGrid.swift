import Cocoa

extension WorkCalendar {
    func reason(_ date:Day) -> String {
        if workdays.contains(date) { return "自定义补班" }
        if holidays.contains(date) { return "自定义休息日" }
        if preset == "CN" {
            if Self.cnWorkdays.contains(date) { return "法定调休补班" }
            if Self.cnHolidays.contains(date) { return "法定假期" }
        }
        return works(date) ? "工作日":"每周休息日"
    }
}

final class MonthGrid:NSView {
    override var isFlipped:Bool { true }
    override var acceptsFirstResponder:Bool { true }
    var calendar:WorkCalendar
    var selected:Day
    var month:Day
    var hovered:Day?
    var brush:Int?
    private var lastPaint:Day?
    var change:(()->Void)?
    var done:(()->Void)?
    var dismiss:(()->Void)?
    var showsToday = true
    var tracking:NSTrackingArea?
    let weekdays = ["一","二","三","四","五","六","日"]
    init(_ frame:Rect,day:Day,calendar:WorkCalendar) {
        selected = day; month = day-(day.components.day!-1); self.calendar = calendar
        super.init(frame:frame)
        setAccessibilityLabel("工作日月历")
    }
    required init?(coder:NSCoder) { fatalError() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.mouseMoved,.mouseEnteredAndExited,.inVisibleRect],owner:self)
        addTrackingArea(area); tracking = area
    }
    func navigate(_ day:Day) {
        guard (-25202...84005).contains(day.n) else { return }
        selected = day
        month = day-(day.components.day!-1)
        needsDisplay = true; change?()
    }
    func flipMonth(_ delta:Int) {
        let d = delta<0 ? month-1:month+32
        let first = d-(d.components.day!-1)
        guard (-25202...84005).contains(first.n) else { return }
        month = first; needsDisplay = true; change?()
    }
    var todayRect:Rect { Rect(x:bounds.width-145,y:5,width:56,height:29) }
    var previous:Rect { Rect(x:bounds.width-79,y:5,width:32,height:29) }
    var next:Rect { Rect(x:bounds.width-40,y:5,width:32,height:29) }
    func rect(_ i:Int) -> Rect {
        let w = (bounds.width-12)/7, h = (bounds.height-70)/6
        return Rect(x:6+CGFloat(i%7)*w,y:63+CGFloat(i/7)*h,width:w,height:h)
    }
    func day(at p:Point) -> Day? {
        guard let i = (0..<42).first(where:{ rect($0).contains(p) }) else { return nil }
        let date = month.monday+i
        return (-25202...84005).contains(date.n) ? date:nil
    }
    override func draw(_ dirtyRect:Rect) {
        box(bounds,Ink.paper,10)
        let c = month.components
        label("\(c.year!) 年 \(c.month!) 月",Rect(x:14,y:5,width:151,height:29),15,Ink.text,.semibold)
        for r in [previous,next] { box(r,Ink.stage,6) }
        if showsToday {
            box(todayRect,Ink.stage,6)
            label("今天",todayRect,12,Ink.blue,.medium,.center)
        }
        icon("chevron.left",previous.midX,previous.midY,12,Ink.sub)
        icon("chevron.right",next.midX,next.midY,12,Ink.sub)
        for i in 0..<7 {
            let p = rect(i)
            label(weekdays[i],Rect(x:p.minX,y:37,width:p.width,height:23),11,Ink.faint,.medium,.center)
        }
        let today = Day.today
        for i in 0..<42 {
            let d = month.monday+i, p = rect(i).insetBy(dx:2,dy:2)
            let work = calendar.works(d), current = d.components.month == c.month
            let on = selected == d && brush == nil
            let marked = calendar.workdays.contains(d) || calendar.holidays.contains(d)
            let special = marked || (calendar.preset=="CN" && (WorkCalendar.cnWorkdays.contains(d) || WorkCalendar.cnHolidays.contains(d)))
            if on { box(p,Ink.primary,7) }
            else if d==hovered { box(p,Ink.focus,7) }
            else if marked || special && work || !work { box(p,work ? Ink.mint:(special ? Ink.sand:Ink.head),7) }
            let color = on ? NSColor.white:(!current ? Ink.disabled:(work ? (special ? Ink.done:Ink.text):(special ? Ink.warn:Ink.faint)))
            let showBadge = special && p.width>32
            let number = showBadge ? p.offsetBy(dx:-3,dy:1):p
            label(String(d.components.day!),number,13,color,d == today || on ? .semibold:.regular,.center,digits:true)
            if showBadge {
                label(work ? "班":"休",Rect(x:p.maxX-14,y:p.minY+1,width:13,height:13),9,color,.semibold,.center)
            }
            if d == today { box(Rect(x:p.midX-2,y:p.maxY-5,width:4,height:4),on ? .white:Ink.blue,2) }
        }
    }
    func paint(_ date:Day) {
        guard let brush else { navigate(date); return }
        let origin = lastPaint ?? date
        if lastPaint == date { return }
        let span = min(date,origin)...max(date,origin)
        calendar.holidays.removeAll(where:span.contains)
        calendar.workdays.removeAll(where:span.contains)
        for n in span.lowerBound.n...span.upperBound.n {
            if brush == 0 { calendar.workdays.append(Day(n:n)) }
            if brush == 1 { calendar.holidays.append(Day(n:n)) }
        }
        calendar.workdays.sort(); calendar.holidays.sort()
        lastPaint = date; selected = date; needsDisplay = true
    }
    override func mouseDown(with event:NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        window?.makeFirstResponder(self)
        if previous.contains(p) { flipMonth(-1); return }
        if next.contains(p) { flipMonth(1); return }
        if showsToday && todayRect.contains(p) { navigate(.today); return }
        if let d = day(at:p) { paint(d) }
    }
    override func mouseDragged(with event:NSEvent) {
        guard brush != nil,let d = day(at:convert(event.locationInWindow,from:nil)) else { return }
        paint(d)
    }
    override func mouseUp(with event:NSEvent) { finishStroke() }
    func finishStroke() {
        guard lastPaint != nil else { return }
        lastPaint = nil; change?()
    }
    override func mouseMoved(with event:NSEvent) {
        hovered = day(at:convert(event.locationInWindow,from:nil)); needsDisplay = true
        toolTip = hovered.map { "\($0) · "+calendar.reason($0) }
    }
    override func mouseExited(with event:NSEvent) { hovered = nil; needsDisplay = true }
    override func keyDown(with event:NSEvent) {
        switch event.keyCode {
        case 123: navigate(selected-1)
        case 124: navigate(selected+1)
        case 125: navigate(selected+7)
        case 126: navigate(selected-7)
        case 116: flipMonth(-1)
        case 121: flipMonth(1)
        case 49: paint(selected); finishStroke()
        case 36,76: if let done { done() } else { super.keyDown(with:event) }
        case 53: if let dismiss { dismiss() } else { super.keyDown(with:event) }
        default: super.keyDown(with:event)
        }
    }
}
