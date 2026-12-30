import Foundation

func check(_ ok:Bool, _ message:String = #function, line:Int = #line) {
    if !ok { fatalError("line \(line) \(message)") }
}
func rejects(_ action:() throws -> Void,line:Int = #line) {
    do { try action(); fatalError("should fail at \(line)") }
    catch { check(!error.localizedDescription.isEmpty) }
}
do {
    func release(_ tag:String,_ files:[String],draft:Bool=false,preview:Bool=false) -> SheetJSON {
        ["tag_name":tag,"name":"APlus Project "+tag+" · 测试内容","draft":draft,"prerelease":preview,
         "assets":files.map { ["name":$0,"state":"uploaded","size":1024] as SheetJSON }]
    }
    let mac = ["APlus-Project-2.14.0-app-macOS-arm64.zip","APlus-Project-2.14.0-macOS-arm64.xml"]
    let win = ["APlus-Project-2.13.10-win-x64.msi","APlus-Project-2.13.10-win-x64.xml"]
    let index = try JSONSerialization.data(withJSONObject:[
        release("v2.15.0",["APlus-Project-Source.zip"]),release("v2.13.10",win),
        release("v2.14.0",mac),release("v2.14.1",mac),release("v3.0.0-beta",[]),
        release("v2.16.0",["APlus-Project-2.16.0-win-x64.msi"])])
    let result = try SoftwareUpdate.select(index,current:"2.13.9",platform:.appleSilicon)
    check(!result.upToDate && result.summary == "测试内容")
    check(try SoftwareUpdate.select(index,current:"2.16.0",platform:.appleSilicon).upToDate)
    check(try !SoftwareUpdate.select(index,current:"2.14.0",platform:.appleSilicon).upToDate)
    var entry = release("v2.14.0",mac)
    entry["body"] = "## 本版更新\r\n- **快速上手**\r\n- 反馈入口\r\n\r\n## 首次安装\r\n仅安装说明"
    let notes = try JSONSerialization.data(withJSONObject:[release("v2.15.0",[]),entry,release("v2.13.9",[])])
    let offered = try SoftwareUpdate.select(notes,current:"2.13.9",platform:.appleSilicon)
    check(offered.version == "2.14.0" && offered.summary == "• 快速上手\n• 反馈入口")
    let current = try SoftwareUpdate.select(notes,current:"2.14.0",platform:.windows)
    check(current.feed == nil && current.summary == offered.summary)
    check(result.version == "2.14.0" && result.feed == "https://github.com/cznbnbnb/APlus-Project/releases/download/v2.14.0/APlus-Project-2.14.0-macOS-arm64.xml")
    check(try SoftwareUpdate.select(index,current:"2.13.9",platform:.windows).version == "2.13.10")
    check(try SoftwareUpdate.select(index,current:"2.13.9",platform:.intel).feed == nil)
    check(try SoftwareUpdate.select(index,current:"2.14.0",platform:.appleSilicon).message.contains("尚未"))
    let skipped = try JSONSerialization.data(withJSONObject:[
        release("v2.14.0",mac,draft:true),release("v2.14.0",mac,preview:true),release("v2.13.10",win)])
    check(try SoftwareUpdate.select(skipped,current:"2.13.10",platform:.appleSilicon).message.contains("最新"))
    check(try SoftwareUpdate.select(skipped,current:"2.13.11",platform:.windows).feed == nil)
    rejects { _ = try SoftwareUpdate.select(Data("{}".utf8),current:"2.13.10",platform:.windows) }
    let source = try desktop(["action":"softwareUpdate"])
    check(source["index"] as? String == SoftwareUpdate.index)
    #if os(Windows)
    let reply = try desktop(["action":"softwareUpdate","releases":"[]"])
    check((reply["update"] as? SheetJSON)?["version"] as? String == appVersion)
    #endif
    print("应用更新 · 正式版、数字版号、分平台包与清单、草稿、预发布和防降级通过")
}
try testReplayBridge()
try testLocalTools()
try testCardRules()
try testCardStackRules()
try testPhaseOperations()
try testPhaseBridge()
try testProgressGuards()
try testFeishu()
try testFeishuBase()
let start = try Day("2026-12-07")
let calendar = WorkCalendar(preset:"none",holidays:[start+2],workdays:[start+5])
check(try calendar.resolveDate("+2天",from:start) == start+3)
check(try calendar.resolveDate("下周三",from:start,today:start) == start+9)
check(QuickEntry("联调 3天 @小陈")?.fields == ["title":"联调","duration":"3","owner":"小陈"])
check(QuickEntry("三期 3 天线") == nil)
let origin = TaskSlot(index:0,parentId:nil,phase:"一期")
var plan = Plan(name:"一期",start:start,calendar:calendar)
check(try Schedule(plan).latest(start,milestone:nil,calendar:calendar).isEmpty)
let ids = try plan.insertOutline("装配\n  外壳\n  硬件\n    验证\n交付",at:origin)
check(ids == [1,2,3,4,5])
check(plan.tasks.map(\.parentId) == [nil,1,1,3,nil])
rejects { try plan.chain([1,2,5]) }
rejects { try plan.adjustDurations([1,2,3],by:2) }
check(plan.tasks.allSatisfy { $0.duration == 1 && $0.links.isEmpty })
// Start with the original tasks, then give them children. The hidden inputs
// survive as-is, even when a dependency used to refer to a current parent.
let hierarchy = plan.tasks.map(\.parentId)
for i in plan.tasks.indices { plan.tasks[i].parentId = nil }
try plan.chain([2,5,1])
try plan.chain([1,2,5])
try plan.splice(3,from:2,to:5)
try plan.adjustDurations([1,2,3],by:2)
try plan.change("update",id:3,fields:["owner":"陈嘉","remaining":"4","asof":(start+10).description])
try plan.change("update",id:1,fields:["actual":(start+1).description])
for i in plan.tasks.indices { plan.tasks[i].parentId = hierarchy[i] }
let schedule = try Schedule(plan)
check(schedule.outline.ownerSuggestions("cj",excluding:[]) == ["陈嘉"])
check(schedule.outline.predecessorSuggestions("硬",excluding:[1]) == [3])
var names = plan.tasks
names[0].owner = "林然，陈嘉、陈杰"
names[1].owner = "陈杰"
names[2].title = "3D 打印"
let people = try TaskOutline(names)
check(people.ownerSuggestions("cj",excluding:[]) == ["陈嘉","陈杰"])
check(people.ownerSuggestions("cj",excluding:["陈嘉"]) == ["陈杰"])
check(people.ownerSuggestions("chenjie",excluding:[]) == ["陈杰"])
check(people.predecessorSuggestions("3D",excluding:[1,2]) == [3])
check(people.predecessorSuggestions("3D",excluding:[3]).isEmpty)
check(schedule.outline.cycle(adding:try Link.parse("5"),to:1) == [1,2,3,5,1])
check(schedule.relatives(of:2) == [1,2,3,5])
// The original remaining estimate and actual date are stored for dissolution.
check(schedule.forecast[3] == nil && schedule.forecast[1] == nil)
check(schedule.dates[3] == schedule.dates[4])
let restored = try plan.dissolvingPhase(first:1,depth:nil,schedule:schedule)
let originals = try restored.dissolvingPhase(first:3,depth:nil,schedule:Schedule(restored))
let independent = try Schedule(originals)
check(independent.forecast[3] == start+15 && independent.forecast[1] == start+1)
check(plan.tasks[4].pred == "3FS")
rejects { try plan.adjustDurations([2],by:-4) }
rejects { try plan.change("update",id:1,fields:["progress":"50"]); _ = try Schedule(plan) }
plan.tasks[0].progress = 100
let pkg = try TaskPackage(schedule.outline,ids:[3,5],name:"试产",template:true)
check(pkg.tasks.map(\.id) == [3,4,5] && pkg.outside.count == 1)
check(pkg.tasks.allSatisfy { $0.owner.isEmpty && $0.remaining == nil && $0.actual == nil && $0.start == nil })
var copy = Plan(name:"二期",start:start,nextId:10)
check(try pkg.insert(into:&copy,at:origin) == [10,11,12])
check(copy.tasks[1].parentId == 10 && copy.tasks[2].pred == "10FS")
check(try Schedule(copy).dates.count == 3)

var seed:UInt64 = 482026
func random(_ upper:Int) -> Int {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return Int(seed >> 32)%upper
}
// Compare the linear graph walk with independent one-task trials over mixed DAGs.
let trials = Int(ProcessInfo.processInfo.environment["TRIALS"] ?? "200")!
var reductions = 0
for run in 0..<trials {
    var p = Plan(name:"随机",start:start,calendar:calendar)
    for i in 1...(random(14)+2) {
        let edges = (1..<i).filter { _ in random(i)<2 }.map { Link(id:$0,type:Relation.allCases[random(4)],lag:random(9)-4) }
        p.tasks.append(Task(id:i,title:"任务\(i)",duration:random(7),start:random(6)==0 ? start+random(12):nil,links:edges,progress:random(7)==0 ? 100:0))
        p.nextId += 1
    }
    let s = try Schedule(p)
    let latest = try s.latest(s.end,milestone:nil,calendar:calendar)
    for r in latest {
        check(r.margin == s.slack[r.task.id])
        check(r.latest.start == (try calendar.shift(s.dates[r.task.id]!.start,by:r.margin)))
        _ = s.waitDetails(for:r.task.id,calendar:calendar)
    }
    var exact = [Int]()
    for i in p.tasks.indices where p.tasks[i].duration>1 && p.tasks[i].progress<100 {
        var trial = p
        trial.tasks[i].duration -= 1
        if try Schedule(trial).end < s.end { exact.append(p.tasks[i].id) }
        reductions += 1
    }
    let guess = s.compressionCandidates().map(\.id)
    if guess != exact {
        print("Mismatch",run,exact,guess)
        for t in p.tasks { print(t.id,t.duration,t.pred,t.start?.description ?? "-",s.positions[t.id]!,t.progress) }
        exit(1)
    }
}
for _ in 0..<250 {
    var p = Plan(name:"多人重叠",start:start,calendar:calendar)
    for i in 1...(random(32)+2) {
        p.tasks.append(Task(id:i,title:"项目\(i)",owner:["林","陈","林、陈","王",""][random(5)],duration:random(8),start:start+random(28)))
        p.nextId += 1
    }
    let s = try Schedule(p)
    let ranges = s.overlapSpans()
    var expected = [Int:Set<Int>]()
    for overlap in s.conflicts() {
        for id in overlap.ids {
            expected[id,default:[]].formUnion(overlap.span.start.n...overlap.span.end.n)
        }
    }
    for id in s.order {
        let actual = Set((ranges[id] ?? []).flatMap { $0.start.n...$0.end.n }.filter { calendar.works(Day(n:$0)) })
        let reference = Set((expected[id] ?? []).filter { calendar.works(Day(n:$0)) })
        check(actual == reference,"overlap \(id)")
    }
}
print("Verified 250 randomized staffing calendars against per-person reports.")
print("Verified \(trials) schedules, \(reductions) single-task reductions, outline, copying, estimates and completion dates.")
