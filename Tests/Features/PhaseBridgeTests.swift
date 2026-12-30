import Foundation

// Use the JSON that the Windows editor sends and receives. Every preview in one
// gesture starts with the same document token, including the last mouse-up.
func testPhaseBridge() throws {
    let day = try Day("2026-12-07"), path = "试产 / 校准"
    let plan = Plan(version:4,name:"阶段拖动",start:day,calendar:WorkCalendar(preset:"none"),nextId:6,tasks:[
        Task(id:1,title:"产品交付",phase:path,owner:"原负责人",progress:49,note:"原备注"),
        Task(id:2,title:"样机验证",phase:path,parentId:1),
        Task(id:3,title:"功能测试",phase:path,duration:3,parentId:2),
        Task(id:4,title:"资料准备",phase:path,duration:2,start:day+3,parentId:1),
        Task(id:5,title:"外部条件",duration:3)
    ])
    func send(_ request:SheetJSON) throws -> SheetJSON {
        let result = try JSONSerialization.jsonObject(with:desktopResponse(request)) as! SheetJSON
        check(result["ok"] as? Bool == true && result["expired"] == nil)
        return result
    }
    func phase(_ depth:Int?,_ date:Day? = nil) -> SheetJSON {
        var fields = Fields()
        if let depth { fields["depth"] = String(depth) }
        if let date { fields["start"] = date.description }
        return ["op":date == nil ? "dissolve-phase":"move-phase","id":1,"fields":fields]
    }
    let file = Library.root.appendingPathComponent("阶段拖动-\(UUID().uuidString).aproj")
    let original = try plan.fileData()
    try original.write(to:file)
    var state = try send(["action":"load","file":file.path])
    let header = (state["tasks"] as! [SheetJSON])[0]
    let parent = header["phaseSummary"] as! SheetJSON
    let named = header["groupSummaries"] as! [String:SheetJSON]
    check(header["duration"] as? Int == 1 && header["progress"] as? Int == 49)
    for summary in [parent,named["0"]!,named["1"]!] {
        check(summary["count"] as? Int == 2 && summary["progress"] as? Int == 0)
        check(summary["start"] as? String == "2026-12-07" && summary["end"] as? String == "2026-12-11")
        check(summary["duration"] as? Int == 5)
    }
    check(try send(["action":"cardBoard","token":state["token"]!])["ids"] as? [Int] == [3,4,5])
    let groups:[SheetJSON] = [0,1].map { ["first":1,"group":"1-\($0)","depth":$0] }
    func preview(_ edit:SheetJSON) throws -> SheetJSON {
        try send(["action":"dragPreview","token":state["token"]!,"nonwork":"next","edits":[edit],
                  "visible":[3,4,5],"groups":groups,"parents":[1,2]])
    }
    func save(_ edit:SheetJSON) throws -> SheetJSON {
        try send(["action":"save","token":state["token"]!,"revision":state["revision"]!,
                  "file":file.path,"edits":[edit],"summary":"阶段操作"])
    }
    func undo() throws {
        state = try send(["action":"save","file":file.path,"revision":state["revision"]!,
                          "plan":try object(plan),"summary":"撤销"])
        check(try readPlan(Data(contentsOf:file)) == plan)
    }
    for delta in [1,3,5,4,0,3] {
        let response = try preview(phase(nil,day+delta))
        let dates = response["tasks"] as! [SheetJSON]
        let expected = try plan.calendar.shift(day+delta,by:0)
        check(dates.map { $0["id"] as! Int } == [3,4,5])
        check(dates[0]["start"] as? String == expected.description && dates[0]["duration"] as? Int == 3)
        check(dates[1]["start"] as? String == (try plan.calendar.shift(expected,by:3)).description)
        check(dates[2]["start"] as? String == day.description)
        let groups = response["groups"] as! [SheetJSON]
        let parents = response["parents"] as! [SheetJSON]
        check(groups.count == 2 && parents.count == 2)
        for summary in groups + parents.map({ $0["phaseSummary"] as! SheetJSON }) {
            check(summary["start"] as? String == expected.description)
        }
    }
    for depth in [0,1] {
        let previewed = try preview(phase(depth,day+3))
        let groups = previewed["groups"] as! [SheetJSON]
        check(groups[depth]["end"] as? String == "2026-12-16" && groups[depth]["duration"] as? Int == 5)
    }
    let leaf = try preview(["op":"update","id":3,"fields":["end":"2026-12-15"],"holdStart":"2026-12-07"])
    let projected = (leaf["parents"] as! [SheetJSON]).map { $0["phaseSummary"] as! SheetJSON }
    for summary in projected + (leaf["groups"] as! [SheetJSON]) {
        check(summary["end"] as? String == "2026-12-15" && summary["duration"] as? Int == 7)
    }
    check(try save(phase(nil,day-1))["unchanged"] as? Bool == true)
    check(try Data(contentsOf:file) == original)
    state = try save(phase(nil,day+3))
    let moved = try readPlan(Data(contentsOf:file))
    check(moved.tasks.prefix(2) == plan.tasks.prefix(2))
    check(moved.tasks[2].start == day+3 && moved.tasks[3].start == day+8)
    try undo()
    state = try save(phase(nil))
    let restored = try readPlan(Data(contentsOf:file))
    check(restored.tasks[0] == plan.tasks[0] && restored.tasks.map(\.parentId) == [nil,nil,2,nil,nil])
    try undo()
    state = try save(phase(1))
    let single = try readPlan(Data(contentsOf:file))
    check(single.tasks.map(\.phase) == ["试产","试产","试产","试产",""])
    check(single.tasks.map(\.parentId) == plan.tasks.map(\.parentId))
    try undo()
    state = try save(["op":"update","id":3,"fields":["pred":"5FS"]])
    let blocked = try Data(contentsOf:file)
    do {
        _ = try preview(phase(nil,day+2))
        check(false,"移动受前置限制的阶段必须失败")
    } catch let error as Issue {
        check(error.message.contains("前置") && error.message.contains("#5"))
    }
    check(try Data(contentsOf:file) == blocked)
    try undo()
    let linkEdits:[SheetJSON] = [(2,"4FS"),(3,"1FS"),(5,"1FS")].map { ["op":"update","id":$0.0,"fields":["pred":$0.1]] }
    let linked = try send(["action":"preview","token":state["token"]!,"edits":linkEdits])
    let linkedRows = linked["tasks"] as! [SheetJSON]
    check(linkedRows[1]["rowPred"] as? String == "4FS" && linkedRows[2]["rowPred"] as? String == "1FS")
    check(linkedRows[2]["start"] as? String == day.description && linkedRows[4]["start"] as? String == "2026-12-14")
    let movedLinks = try send(["action":"dragPreview","token":linked["token"]!,"edits":[phase(nil,day+3)],
                               "nonwork":"next","visible":[3,4,5],"groups":groups,"parents":[1,2]])
    check((movedLinks["tasks"] as! [SheetJSON])[2]["start"] as? String == "2026-12-17")
    let pending:[SheetJSON] = [3,4].map { ["op":"update","id":$0,"fields":["start":"pending"]] }
    let pendingState = try send(["action":"preview","token":state["token"]!,"edits":pending])
    let row = (pendingState["tasks"] as! [SheetJSON])[0]
    let summary = row["phaseSummary"] as! SheetJSON
    check(summary["count"] as? Int == 2 && summary["start"] == nil && summary["duration"] == nil)
    print("Windows 阶段协议 · 连续拖动、工作日对齐、子任务投影、前置限制、解散和撤销通过")
}
