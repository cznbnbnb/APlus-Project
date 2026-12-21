import Cocoa

func testConcurrentEditing() throws {
    let host = Planner()
    let p = host.spawnWindow()
    p.window.alphaValue = 0
    defer { p.window.orderOut(nil); p.finishSession() }
    try p.usePlan(Plan.sample(),sample:true)
    try p.autosave(source:"测试",summary:"并发编辑")
    let file = p.url!, board = p.board!
    func cli(_ id:Int,_ field:String,_ value:String) throws {
        let process = Process()
        process.executableURL = fileURL(ProcessInfo.processInfo.environment["APLUS_PROJECT_BIN"] ?? "aplus-project")
        process.arguments = ["--agent","update",file.path,String(id),"--"+field,value]
        process.standardOutput = FileHandle.nullDevice
        try process.run(); process.waitUntilExit()
        precondition(process.terminationStatus==0)
    }
    func enter(_ id:Int,_ value:String) {
        board.select(id,.title); board.beginEdit()
        board.editor?.stringValue = value
        board.editor?.currentEditor()?.string = value
    }
    func wait(_ ready:()->Bool) {
        let until = Date(timeIntervalSinceNow:2.5)
        while !ready() && Date()<until { RunLoop.main.run(until:Date(timeIntervalSinceNow:0.01)) }
        precondition(ready())
    }
    board.select(5,.owner)
    let t = Date()
    for i in 1...3 {
        try cli(1,"owner","AI-\(i)")
        wait { p.plan.tasks[0].owner=="AI-\(i)" }
        precondition(board.selected==5 && board.column == .owner)
    }
    let notice = board.replayNotice!
    let report = try ReplayReport(file:file,notice:notice,library:Library())
    precondition(notice.actor=="AI" && report.steps.count==3 && report.net.items.count==1)
    print("Live: 3 CLI commits in",Date().timeIntervalSince(t),"s, active cell retained")
    let old = p.plan.tasks[1].title
    enter(2,"我的改动")
    try cli(2,"owner","同任务其他列")
    p.refreshExternal()
    precondition(board.editor != nil && p.plan.tasks[1].title==old)
    precondition(board.finishEdit() && !p.dirty && !p.window.isDocumentEdited)
    let merged = try readPlan(Data(contentsOf:file))
    precondition(p.plan==merged && merged.tasks[1].owner=="同任务其他列" && merged.tasks[1].title=="我的改动")
    precondition(board.replayNotice==nil)
    p.undo(false)
    precondition(p.plan.tasks[1].owner=="同任务其他列" && p.plan.tasks[1].title==old)
    p.undo(true)
    precondition(p.plan==merged)
    enter(3,"放弃输入")
    try cli(1,"owner","取消编辑后刷新")
    board.finishEdit(cancel:true)
    wait { p.plan.tasks[0].owner=="取消编辑后刷新" }
    let alerts = Timer(timeInterval:0.03,repeats:true) { _ in
        guard let alert = NSApp.modalWindow else { return }
        alert.alphaValue = 0
        let text = alert.contentView!.subviews.compactMap { ($0 as? NSTextField)?.stringValue }.joined()
        precondition(text.contains("同一处") && text.contains("文件名称") && text.contains("本地名称"))
        NSApp.stopModal(withCode:.alertSecondButtonReturn)
    }
    RunLoop.main.add(alerts,forMode:.modalPanel)
    enter(3,"本地名称")
    try cli(1,"owner","其他更改")
    try cli(3,"title","文件名称")
    precondition(board.finishEdit())
    alerts.invalidate()
    precondition(!p.dirty && p.past.isEmpty && p.plan.tasks[2].title=="文件名称" && p.plan.tasks[0].owner=="其他更改")
    let firstNew = p.plan.nextId
    board.select(3,.title)
    p.command("insert")
    board.editor?.stringValue = "本地插入"
    board.editor?.currentEditor()?.string = "本地插入"
    let add = Process()
    add.executableURL = fileURL(ProcessInfo.processInfo.environment["APLUS_PROJECT_BIN"] ?? "aplus-project")
    add.arguments = ["add",file.path,"--title","AI追加"]
    add.standardOutput = FileHandle.nullDevice
    try add.run(); add.waitUntilExit()
    precondition(add.terminationStatus==0 && board.finishEdit())
    let both = try readPlan(Data(contentsOf:file))
    precondition(p.url==file && both==p.plan && both.tasks.count==merged.tasks.count+2)
    precondition(both.tasks[2].title=="本地插入" && board.selected==firstNew+1 && both.tasks.last?.id==firstNew)
    p.undo(false)
    precondition(p.plan.tasks.last?.title=="AI追加" && !p.plan.tasks.contains { $0.title=="本地插入" })
    var local = merged, disk = merged
    local.tasks[0].owner = "修改另一行"
    disk.tasks.removeLast()
    let combined = try ConcurrentPlan(base:merged,local:local,disk:disk)
    precondition(combined.conflicts.isEmpty && combined.plan.tasks.count==disk.tasks.count && combined.plan.tasks[0].owner=="修改另一行")
    local.tasks[local.tasks.count-1].owner = "被删除的行"
    do {
        _ = try ConcurrentPlan(base:merged,local:local,disk:disk)
        preconditionFailure("deleted edit should be protected")
    } catch let issue as Issue { precondition(issue.message.contains("移除")) }
    print("Live: same-row merge, manual conflict, cancel, undo/redo, delete/edit protection OK")
}
