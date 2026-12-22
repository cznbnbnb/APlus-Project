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
        query["file"] = file.path
        let data = try desktopResponse(query)
        return try JSONSerialization.jsonObject(with:data) as! SheetJSON
    }
    try save("手动")
    let first = try request("load")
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
    let rows = automatic["items"] as! [SheetJSON]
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
}
