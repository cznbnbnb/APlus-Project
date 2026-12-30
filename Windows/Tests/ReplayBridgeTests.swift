import Foundation

// This exercises the actual JSON boundary used by WPF on both hosts.
func testReplayBridge() throws {
    let root = Library.root.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:root) }
    let file = root.appendingPathComponent("回放区间.aproj")
    let lib = try Library()
    var plan = Plan.sample(), bytes:Data?
    func save(_ author:String) throws {
        bytes = try lib.save(plan,end:Schedule(plan).end,to:file,expected:bytes,source:author,summary:"区间")
    }
    func request(_ action:String,_ args:SheetJSON = [:]) throws -> SheetJSON {
        var query = args
        query["action"] = action
        query["file"] = query["file"] ?? file.path
        let data = try desktopResponse(query)
        return try JSONSerialization.jsonObject(with:data) as! SheetJSON
    }
    try save("手动")
    let first = try request("load")
    check(first["lanes"] == nil && (first["cardLanes"] as! [Fields]).count == 3)
    check((first["tasks"] as! [SheetJSON])[0]["lane"] as? String == plan.tasks[0].kanbanLane.rawValue)
    check(try request("visit",["revision":first["revision"]!])["recorded"] as? Bool == true)
    plan.tasks[1].note = "第一次 → 补充\n第二行"
    try save("AI · update")
    _ = try request("seen",["number":2])
    plan.tasks[0].owner = "本人修改"
    try save("手动")
    plan.tasks[1].note = "另一次"
    try save("AI · update")
    plan.tasks[2].duration += 1
    try save("AI · update")
    check(try request("visit",["revision":first["revision"]!])["recorded"] as? Bool == false)
    let loaded = try request("load")
    check(try request("replayTimeline")["current"] as? Int == 1)
    _ = try request("visit",["revision":loaded["revision"]!])
    let range = try request("replayTimeline")
    check(range["from"] as? Int == 1 && range["to"] as? Int == 5)
    let automatic = try request("replay")
    let steps = automatic["steps"] as! [SheetJSON]
    check(automatic["interleaved"] as? Bool == true)
    check(steps.map { $0["version"] as! Int } == [2,4,5])
    let incoming = try request("replay",["event":true,"since":4])
    check(incoming["first"] as? Int == 5 && (incoming["steps"] as! [SheetJSON]).count == 1)
    check(try request("replay",["event":true])["first"] as? Int == 4)
    let rows = automatic["items"] as! [SheetJSON]
    check(rows.first?["swatch"] as? String == "replayEdit")
    check(steps.allSatisfy { step in
        (step["items"] as! [SheetJSON]).allSatisfy { item in
            ReplayAction(rawValue:item["action"] as! String)?.swatch == item["swatch"] as? String
        }
    })
    check(!rows.contains { $0["id"] as? Int == plan.tasks[0].id && $0["detail"] as? String == "责任人  本人修改" })
    let note = (rows.first!["fields"] as! [SheetJSON]).first!
    check(note["after"] as? String == "第一次 → 补充\n第二行")
    check(rows.contains { $0["timeChange"] as? Bool == true })
    let all = try request("replay",["from":2,"to":4,"onlyAI":false])
    check((all["steps"] as! [SheetJSON]).map { $0["version"] as! Int } == [3,4])
    let onlyAI = try request("replay",["from":2,"to":4])
    check((onlyAI["steps"] as! [SheetJSON]).map { $0["version"] as! Int } == [4])
    rejects { _ = try request("replay",["from":2,"to":3]) }
    rejects { _ = try request("replay",["from":5,"to":2]) }
    check(try request("replay",["number":3])["first"] as? Int == 3)
    let unchanged = try request("replayTimeline")
    check(unchanged["current"] as? Int == 5 && unchanged["previous"] as? Int == 1)
    _ = try request("visit",["revision":loaded["revision"]!])
    check(try request("replay")["chooseRange"] as? Bool == true)
    check(try Data(contentsOf:file) == bytes)
    let demo = try request("replayDemo")
    check((demo["steps"] as! [SheetJSON]).count == 7 && (demo["frames"] as! [SheetJSON]).count == 8)
    print("WPF replay protocol · foreground visits, per-step authors, intervals, read-only playback and demo OK")

    let board = root.appendingPathComponent("试用反馈.aproj")
    let blank = try request("new")
    check(blank["lanes"] == nil && (blank["plan"] as! SheetJSON)["projectType"] == nil)
    rejects { _ = try request("new",["projectType":"unknown"]) }
    let agile = try request("new",["projectType":"agile"])
    let lanes = agile["lanes"] as! [Fields]
    check(lanes.map { $0["title"]! } == ["待办","进行中","已完成"])
    check(lanes.map { $0["status"]! } == ["未开始","进行中","已完成"])
    let example = try request("demo",["projectType":"agile"])
    check(example["lanes"] as? [Fields] == lanes && example["file"] == nil)
    check((example["tasks"] as! [SheetJSON]).map { $0["lane"] as! String } == ["未开始","未开始","未开始","进行中","进行中","已完成","已完成"])
    let edits:[SheetJSON] = lanes.map { ["op":"add","fields":["title":$0["title"]!,"status":$0["status"]!]] }
    let saved = try request("save",["file":board.path,"plan":agile["plan"]!,"edits":edits])
    let reopened = try request("load",["file":board.path])
    check(saved["revision"] as? String == reopened["revision"] as? String)
    check((reopened["plan"] as! SheetJSON)["projectType"] as? String == "agile")
    check(reopened["lanes"] as? [Fields] == lanes)
    let cards = reopened["tasks"] as! [SheetJSON]
    check(cards.map { $0["lane"] as! String } == ["未开始","进行中","已完成"])
    check(cards.allSatisfy { $0["scheduling"] as? String == "待排" && $0["start"] == nil && $0["end"] == nil })
    check(cards.map { $0["progress"] as? Int } == [0,nil,100])
    let move:SheetJSON = ["op":"update","id":3,"fields":["status":"进行中"]]
    let changed = try request("save",["file":board.path,"token":reopened["token"]!,"revision":reopened["revision"]!,"edits":[move]])
    let card = (changed["tasks"] as! [SheetJSON])[2]
    check(card["lane"] as? String == "进行中" && card["progress"] == nil)
    let written = try readPlan(Data(contentsOf:board))
    check(written.agile && written.tasks[2].kanbanLane == .doing && written.tasks[2].unscheduled == true)
    print("WPF project types · legacy plans, unscheduled cards, save, reopen and status edits OK")
}
