import Cocoa

// The sample uses an isolated library and the same snapshots, diff and player as
// a real project. No sample documents or revisions appear in the user's recents.
extension Library {
    func replayExample(at folder:URL) throws -> ReplayReport {
        let file = folder.appendingPathComponent("回放演示.aproj")
        let day = Day.today.monday
        var plan = Plan(name:"光学终端试制 · 演示项目",start:day,nextId:241)
        let modules = ["主摄镜头","双目模组","传感器","光学支架","控制板","供电板","信号线束","无线模块",
                       "散热组件","前壳","后盖","固定夹具","充电底座","主机","标定台","诊断工具",
                       "固件","应用端","数据接口","参数面板","采集链路","校准工具","工装","测试站"]
        let stages = ["需求确认","方案评审","参数复核","图纸发布","备料","首件检查","装配","性能验证","问题收敛","签样"]
        let owners = ["林然","周航","许明","陈嘉","秦越"]
        for i in 0..<240 {
            let title = modules[i/10]+" · "+stages[i%10]
            let start = day+(i%10+i/10%3)
            plan.tasks.append(Task(id:i+1,title:title,owner:owners[(i+i/10)%5],duration:2+i%3,
                                   start:start,progress:[100,60,35,0,0][i%5]))
        }
        plan.tasks[6].title = "旧版调焦治具复测"
        plan.tasks[37].title = "光学支架抗振验证"
        plan.tasks[45] = Task(id:46,title:"控制板齐套",owner:"林然",duration:3,start:day+10)
        plan.tasks[46] = Task(id:47,title:"整机联调",owner:"陈嘉",duration:3,links:try Link.parse("46FS"))
        plan.tasks[47] = Task(id:48,title:"首台样机交付",owner:"周航",duration:0,links:try Link.parse("47FF"))
        var data:Data?
        func save(_ description:String,moved:Set<Int>? = nil) throws {
            data = try self.save(plan,end:Schedule(plan).end,to:file,expected:data,
                                 source:data == nil ? "演示":"AI · 演示",summary:description,moved:moved)
        }
        try save("初始计划")
        plan.tasks.insert(Task(id:241,title:"主摄镜头 · 杂光抑制验证",owner:"陈嘉",duration:4,start:day+4),at:4)
        plan.nextId += 1
        try save("新增验证任务")
        plan.tasks.remove(at:7)
        try save("移除旧版测试")
        plan.tasks[37].progress = 100
        try save("完成抗振验证")
        let task = plan.tasks.remove(at:39)
        plan.tasks.insert(task,at:42)
        try save("调整签样顺序",moved:[task.id])
        plan.tasks[45].duration = 5
        try save("备料延长，联调与交付顺延")
        plan.tasks.insert(Task(id:242,title:"成像基准标定",owner:"许明",duration:3,start:day+1),at:1)
        plan.tasks.insert(Task(id:243,title:"工装基准校验",owner:"秦越",duration:3,start:day+5),at:221)
        plan.nextId += 2
        try save("两处同时新增")
        plan.tasks.remove(at:221); plan.tasks.remove(at:1)
        try save("两处同时移除")
        guard let notice = try replayNotice(file) else { throw Issue("无法读取演示计划。") }
        return try ReplayReport(file:file,notice:notice,library:self)
    }
}

extension Planner {
    func replayExample() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            let library = try Library(at:folder)
            defer {
                do { try FileManager.default.removeItem(at:folder) }
                catch { NSLog("清理回放演示失败 %@",error.localizedDescription) }
            }
            let report = try library.replayExample(at:folder)
            try presentReplay(report,library:library,demo:true)
        } catch { problem(error) }
    }
}
