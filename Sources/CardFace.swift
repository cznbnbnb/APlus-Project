import Cocoa

// Keep pointer targets and painted fields together. Drawing only visible cards also
// keeps large boards light — there is no view or tracking area for each task.
struct CardFace {
    static let height:CGFloat = 132
    let task:Task
    let card:Rect
    let field:ProjectColumn?
    let areas:[(key:String,rect:Rect)]

    init(_ task:Task,in card:Rect,field:ProjectColumn?) {
        self.task = task; self.card = card; self.field = field
        let compact = card.width < 255
        let x = card.minX+(compact ? 9:13), y = card.minY, end = card.maxX-(compact ? 9:13)
        let action = compact ? 44.0:56.0
        let progress:CGFloat = compact ? 39:47
        let date:CGFloat = task.due == nil ? (compact ? 48:69):(compact ? 54:78)
        let priority:CGFloat = compact ? 37:57
        let row = y+41
        var targets:[(String,Rect)] = [
            ("status",Rect(x:x-4,y:y+8,width:23,height:24)),
            ("title",Rect(x:x+20,y:y+8,width:end-x-44,height:24)),
            ("detail",Rect(x:end-23,y:y+8,width:26,height:24)),
            ("phase",Rect(x:x-3,y:row,width:end-date-priority-x-7,height:22)),
            ("priority",Rect(x:end-date-priority-5,y:row,width:priority,height:22)),
            ("due",Rect(x:end-date,y:row,width:date+2,height:22)),
            ("owner",Rect(x:x-3,y:card.maxY-35,width:end-x-action-progress-5,height:25)),
            ("progress",Rect(x:end-action-progress-4,y:card.maxY-35,width:progress,height:25)),
            ("action",Rect(x:end-action,y:card.maxY-35,width:action,height:25))
        ]
        let extra = field != nil && task.blocked == nil
        let w = end-x
        let detail = Rect(x:x-3,y:y+68,width:w+6,height:22)
        if let field,extra {
            let showNote = w>230 && !task.note.isEmpty
            let size = showNote ? min(146,w*0.5):detail.width
            targets.append((field.id,Rect(x:detail.minX,y:detail.minY,width:size,height:detail.height)))
            if showNote { targets.append(("note",Rect(x:x+size+5,y:detail.minY,width:w-size-4,height:detail.height))) }
        } else {
            targets.append((task.blocked == nil ? "note":"blocked",detail))
        }
        areas = targets
    }
    func hit(_ point:Point) -> (key:String,rect:Rect)? {
        areas.first { $0.rect.contains(point) }
    }
    func draw(in view:KanbanView,selected:Bool,hovered:String? = nil,highlighted:Bool = false,mark:ReplayAction? = nil,checks:ProgressChecks = ProgressChecks()) {
        let t = task, lane = t.kanbanLane, compact = card.width<255
        let plan = view.app.plan, today = view.board.today
        box(card,selected ? Ink.blue:Ink.rule,10)
        let edge:CGFloat = selected ? 1.5:1
        let inside = card.insetBy(dx:edge,dy:edge)
        box(inside,highlighted && mark == nil ? Ink.changed:Ink.paper,9)
        if let mark {
            box(inside,mark.ink.withAlphaComponent(0.13),9)
            box(Rect(x:inside.minX+1,y:inside.minY+8,width:4,height:inside.height-16),mark.ink,2)
        }
        for (key,r) in areas {
            let hot = key == hovered
            if hot { box(r,Ink.focus,5) }
            switch key {
            case "status" where checks.progressConflict != nil:
                icon("exclamationmark.triangle.fill",r.midX,r.midY,13,Ink.warn)
            case "status":
                let mark = lane == .done ? "checkmark.circle.fill":lane == .doing ? "circle.lefthalf.filled":"circle"
                let business = lane == .done ? nil:plan.fields?.business.first { $0.id == t.businessState }
                icon(mark,r.midX,r.midY,13,business?.ink ?? lane.color)
            case "title":
                label(t.title,r.insetBy(dx:3,dy:0),14,hot ? Ink.blue:Ink.text,.semibold)
            case "detail":
                icon("arrow.up.left.and.arrow.down.right",r.midX,r.midY,11.5,hot ? Ink.blue:Ink.faint)
            case "phase":
                let phase = view.cardPhase(t)
                let text = phase.isEmpty ? (compact ? "":"未设")+(plan.agile ? "迭代":"阶段"):phase
                let width = ceil((text as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:11.5,weight:.medium)]).width)+14
                let tag = Rect(x:r.minX,y:r.minY,width:min(r.width,width),height:r.height)
                if !phase.isEmpty && !hot { box(tag,Ink.stage,5) }
                label(text,tag.insetBy(dx:min(6,max(0,(r.width-24)/2)),dy:0),11.5,hot ? Ink.blue:Ink.sub,.medium,.center)
            case "priority":
                let flag = t.priority
                let color = flag=="高" ? Ink.warn:flag=="中" ? Ink.blue:Ink.sub
                if flag=="高" { box(r,Ink.sand,5) }
                if flag == nil && !compact {
                    label("优先级",r,11.5,hot ? Ink.blue:Ink.faint,.regular,.center)
                } else {
                    icon(flag == nil ? "flag":"flag.fill",r.midX-8,r.midY,10.5,color)
                    label(flag ?? "–",Rect(x:r.midX+1,y:r.minY,width:16,height:r.height),11.5,color,.medium,.center)
                }
            case "due":
                let color:NSColor, date:String
                if let d = t.due {
                    color = lane == .done ? Ink.sub:d<today ? Ink.risk:d==today ? Ink.blue:Ink.sub
                    date = d == today ? "今天":d == today+1 ? "明天":d.short
                } else {
                    color = hot ? Ink.blue:Ink.faint
                    date = compact ? "交期":"设交期"
                }
                let size = ceil((date as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:11.5)]).width)
                if size+18 < r.width { icon("calendar",r.maxX-size-14,r.midY,11,color) }
                label(date,r.insetBy(dx:3,dy:0),11.5,color,.medium,.right)
            case "note","blocked":
                let reason = t.blocked
                let business = lane != .done && t.businessState != nil ? plan.statusText(t):""
                let value = [business,reason.map { "受阻 · "+$0 } ?? t.note].filter { !$0.isEmpty }.joined(separator:"  ·  ")
                let color = reason != nil ? Ink.warn:hot ? Ink.blue:value.isEmpty ? Ink.faint:Ink.sub
                icon(reason != nil ? "exclamationmark.octagon":"note.text",r.minX+10,r.midY,11,color)
                label(value.isEmpty ? "添加备注":value,Rect(x:r.minX+23,y:r.minY,width:r.width-25,height:r.height),11.5,color)
            case "owner":
                let owner = t.owner
                let chip = Rect(x:r.minX+2,y:r.minY+1.5,width:22,height:22)
                let avatar = r.width>65
                if avatar {
                    box(chip,owner.isEmpty ? Ink.stage:Ink.focus,11)
                    if owner.isEmpty { icon("person",chip.midX,chip.midY,10.5,Ink.sub) }
                    else { label(String(owner.prefix(1)),chip,11,Ink.blue,.medium,.center) }
                }
                let width:CGFloat = avatar ? 29:2
                label(owner.isEmpty ? "未指派":owner,Rect(x:r.minX+width,y:r.minY,width:r.width-width-1,height:r.height),12,hot ? Ink.blue:Ink.sub)
            case "progress":
                label(t.progressText,r,11.5,lane.color,.medium,.center,digits:true)
            case "action" where (lane == .todo && checks.startBlocker != nil) || (lane == .doing && checks.finishBlocker != nil):
                box(r,hot ? Ink.primary:Ink.focus,6)
                label("看前置",r,11.5,hot ? .white:Ink.blue,.medium,.center)
            case "action":
                if hot { box(r,lane == .doing ? Ink.done:Ink.primary,6) }
                else { box(r,lane == .doing ? Ink.mint:lane == .todo ? Ink.focus:Ink.stage,6) }
                label(lane == .todo ? "开始":lane == .doing ? "完成":"重开",r,11.5,hot ? .white:lane == .doing ? Ink.done:lane == .todo ? Ink.blue:Ink.sub,.medium,.center)
            default:
                if let field {
                    let ids = t.values?[field.id] ?? [], text = field.display(ids)
                    let color = field.options.first { $0.id == ids.first }?.ink ?? Ink.sub
                    label(field.name+" · "+(text.isEmpty ? "未填写":text),r.insetBy(dx:3,dy:0),11.5,hot ? Ink.blue:color,.medium)
                }
            }
        }
    }
}
