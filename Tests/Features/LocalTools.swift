import Foundation

// The Windows desktop uses the same stores as the CLI. Exercise the desktop
// messages with JSON values, including a round trip through the shared readers.
func testLocalTools() throws {
    let pair = ViewPair(first:.board,second:.timeline,name:"周会")
    let pinned = [pair.shortcut,"chart","timeline"]
    let layout = LocalViews(pinned:pinned,pairs:[pair])
    _ = try desktop(["action":"localViews","views":try object(layout)])
    check(try LocalViews.load()==layout)
    let read = try desktop(["action":"localViews"])["views"] as? SheetJSON
    check(read?["pinned"] as? [String]==pinned)
    for keys in [["board","board"],["missing"],["pair/"+UUID().uuidString]] {
        rejects { _ = try desktop(["action":"localViews","views":["pinned":keys,"pairs":[]]]) }
    }
    check(try LocalViews.load()==layout)
    let file = Library.root.appendingPathComponent("周会.aproj")
    let view:SheetJSON = ["name":"待办","mode":"board","query":["filters":["open"]]]
    _ = try desktop(["action":"personalCardViews","file":file.path,"views":[view]])
    let local = PersonalCardViews(project:file)
    check(try local.load().map(\.name)==["待办"])
    check(!FileManager.default.fileExists(atPath:file.path))
    try local.save([])
    let cleared = try desktop(["action":"personalCardViews","file":file.path])
    check((cleared["views"] as? [SheetJSON])?.isEmpty==true)
    _ = try desktop(["action":"preferences","settings":["tips":"off"]])
    check(try !PersonalSettings.load().tips)
    _ = try PersonalSettings.update(["tips":"on"])
    check(try desktop(["action":"preferences"])["tips"] as? Bool==true)
    var plan = Plan(name:"例会",start:try Day("2026-12-01"))
    _ = try plan.insertOutline("议题",at:TaskSlot(index:0,parentId:nil,phase:"准备"))
    let package = try TaskPackage(TaskOutline(plan.tasks),ids:[1],name:"流程",template:true,fields:plan.fields)
    _ = try desktop(["action":"presets","kind":"task","name":"流程","value":try object(package)])
    let template = try JSONDecoder().decode(TaskPackage.self,from:LocalPresets.task.value("流程"))
    check(template.name=="流程")
    _ = try desktop(["action":"presets","kind":"task","name":"流程","remove":true])
    rejects { _ = try LocalPresets.task.value("流程") }
    let copied = try desktop(["action":"taskTool","command":"duplicate","plan":try object(plan),"ids":[1]])
    check(copied["ids"] as? [Int]==[2])
    print("桌面与 CLI · 顶栏、组合、个人筛选、偏好、模板和复制任务互通通过")
}
