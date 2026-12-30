import Cocoa
import PDFKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.appearance = NSAppearance(named:.aqua)
let controller = Planner()
controller.plan = Plan.sample(at:try Day("2026-12-13"))
controller.demo = controller.plan
controller.schedule = try Schedule(controller.plan)
controller.setupMenu()
let frame = Rect(x:0,y:0,width:1420,height:855)
let window = NSWindow(contentRect:frame,styleMask:[.titled,.resizable,.closable],backing:.buffered,defer:false)
#if APLUS_BACKGROUND_TESTS
window.prepareForBackgroundTest()
#endif
let b = Board(controller,frame:frame)
controller.board = b; controller.window = window
window.contentView = b; controller.ready = true
let updateCommand = controller.actionIndex().first { $0.key == "softwareUpdate" }
precondition(updateCommand?.title == "检查更新…" && updateCommand?.reason == nil)
window.makeFirstResponder(b)
window.contentView?.layoutSubtreeIfNeeded()
let temporary = fileURL(".work/native-tests")
try FileManager.default.createDirectory(at:temporary,withIntermediateDirectories:true)
func snapshot(_ name:String) throws {
    b.layoutSubtreeIfNeeded()
    let image = renderedImage(b.bounds.size) { b.draw(b.bounds) }
    try png(image).write(to:temporary.appendingPathComponent(name+".png"))
}
func capture(_ view:NSView,_ name:String) throws {
    checkLayout(view,name)
    let r = view.bounds
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(r.width),pixelsHigh:Int(r.height),
                        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
                        bytesPerRow:0,bitsPerPixel:0)!
    bitmap.size = r.size
    view.cacheDisplay(in:r,to:bitmap)
    try bitmap.representation(using:.png,properties:[:])!.write(to:temporary.appendingPathComponent(name+".png"))
}
let initial = controller.plan
do {
    let account = FeishuAccount(name:"测试用户",digest:Data([1]),ready:true)
    let intro = FeishuAccountPanel(account:nil,configured:false,renew:false)
    defer { intro.form.dispose() }
    try capture(intro.form,"feishu-signin")
    let signed = FeishuAccountPanel(account:account,configured:true,renew:false)
    defer { signed.form.dispose() }
    try capture(signed.form,"feishu-signout")
    let renewal = FeishuAccountPanel(account:account,configured:true,renew:true)
    defer { renewal.form.dispose() }
    try capture(renewal.form,"feishu-expired")
    let login = FeishuLogin(registration:true,firstTime:true)
    defer { login.form.dispose() }
    try capture(login.form,"feishu-wait")
    login.display(URL(string:"https://open.feishu.cn/page/cli?user_code=EXAMPLE&from=cli")!,code:"")
    try capture(login.form,"feishu-qr")
    let authorize = FeishuLogin(registration:false,firstTime:true)
    defer { authorize.form.dispose() }
    authorize.form.panel.appearance = NSAppearance(named:.darkAqua)
    authorize.display(URL(string:"https://accounts.feishu.cn/oauth/device?user_code=EXAMPLE")!,code:"EXAMPLE")
    try capture(authorize.form,"feishu-authorize-dark")
    let setup = FeishuSetup(count:initial.tasks.count,account:account.name)
    defer { setup.form.dispose() }
    try capture(setup.form,"feishu-new")
    precondition(setup.link.isHidden && setup.form.ok.isEnabled)
    setup.mode.selectedSegment = 1
    setup.form.actions[setup.mode]?()
    precondition(!setup.link.isHidden && !setup.form.ok.isEnabled)
    setup.link.stringValue = "https://example.feishu.cn/sheets/Example"
    setup.form.textChanged?()
    try capture(setup.form,"feishu-bind")
    let hierarchy = FeishuSetup(count:25,account:account.name,base:true)
    defer { hierarchy.form.dispose() }
    try capture(hierarchy.form,"feishu-base")
    precondition(hierarchy.mode.label(forSegment:0)=="新建多维表格" && hierarchy.form.ok.isEnabled)
    hierarchy.mode.selectedSegment = 1
    hierarchy.form.actions[hierarchy.mode]?()
    precondition(!hierarchy.link.isHidden && !hierarchy.form.ok.isEnabled)
    hierarchy.form.panel.appearance = NSAppearance(named:.darkAqua)
    hierarchy.link.stringValue = "https://example.feishu.cn/base/Example"
    hierarchy.form.textChanged?()
    try capture(hierarchy.form,"feishu-base-bind")
    hierarchy.mode.selectedSegment = 2
    hierarchy.form.actions[hierarchy.mode]?()
    precondition(!hierarchy.link.isHidden && hierarchy.form.ok.title == "选择数据表" && hierarchy.form.ok.isEnabled)
    try capture(hierarchy.form,"feishu-reconnect")
    let choices = (1...15).map { FeishuTableDirectory.Item(id:"tbl\($0)",name:"计划 \($0)",url:"https://example.feishu.cn/base/Example?table=tbl\($0)",count:$0*2) }
    let picker = FeishuTablePicker(.init(book:"https://example.feishu.cn/base/Example",name:"演示项目",tables:choices,selectedID:nil),restore:false)
    defer { picker.form.dispose() }
    precondition(!picker.form.ok.isEnabled && picker.selected == nil && picker.table.numberOfRows==15)
    picker.search.stringValue = "15"; picker.form.textChanged?()
    precondition(picker.table.numberOfRows==1 && picker.selected == nil)
    picker.table.selectRowIndexes(IndexSet(integer:0),byExtendingSelection:false)
    precondition(picker.form.ok.isEnabled && picker.selected?.id=="tbl15")
    picker.search.stringValue = ""; picker.form.textChanged?()
    precondition(picker.table.selectedRow==14 && picker.selected?.url==choices[14].url)
    picker.search.stringValue = "不存在"; picker.form.textChanged?()
    precondition(picker.table.numberOfRows==0 && picker.selected==nil && !picker.form.ok.isEnabled)
    let scope = FeishuTablePicker(.init(book:"https://example.feishu.cn/base/Example",name:"演示项目",tables:choices,selectedID:"tbl12"),restore:true)
    defer { scope.form.dispose() }
    precondition(scope.selected?.id=="tbl12" && scope.form.ok.title=="核对并关联")
    let same = [
        FeishuCandidate(id:"ou_one",name:"李华",department:"研发中心 / 硬件部",workEmail:"li.hua@example.com",hint:"近期联系过",external:false),
        FeishuCandidate(id:"ou_two",name:"李华",department:"制造中心 / 质量部",workEmail:"li.hua2@example.com",hint:"",external:false)
    ]
    let affected = (1...11).map { FeishuNameMatch.Assignment(key:String(100+$0),row:$0,title:"设备联调 \($0)") }
    let group = FeishuNameMatch(name:"李华",candidates:same,tasks:affected,saved:nil,incomplete:false,expired:false)
    let pick = FeishuPeoplePicker(group,project:"样机计划")
    defer { pick.form.dispose() }
    precondition(!pick.form.ok.isEnabled && pick.table.selectedRow == -1 && !pick.scope.isEnabled)
    try capture(pick.form,"feishu-people")
    let cell = pick.table.view(atColumn:0,row:0,makeIfNecessary:true) as! FeishuPersonCell
    precondition(cell.toolTip!.contains("硬件部") && cell.bounds.width > 500 && cell.bounds.height == 66)
    pick.table.selectRowIndexes(IndexSet(integer:1),byExtendingSelection:false)
    precondition(pick.choice?.id == "ou_two" && pick.form.ok.isEnabled && pick.scope.isEnabled)
    pick.scope.selectItem(at:3)
    pick.form.actions[pick.scope]?()
    pick.table.selectRowIndexes(IndexSet(integer:0),byExtendingSelection:false)
    precondition(pick.choice?.exceptions == ["102":"ou_one"] && pick.choice?.person(for:"103") == "ou_two")
    try capture(pick.form,"feishu-people-exception")
    let clear = pick.form.subviews.compactMap { $0 as? NSButton }.first { $0.title == "跟随默认" }!
    pick.form.actions[clear]?()
    precondition(pick.choice?.exceptions.isEmpty == true && pick.table.selectedRow==1)
    let remembered = FeishuNameMatch(name:"李华",candidates:Array(same.reversed()),tasks:affected,saved:pick.choice,incomplete:false,expired:false)
    let manage = FeishuPeoplePicker(remembered,project:"样机计划",review:true)
    defer { manage.form.dispose() }
    manage.form.panel.appearance = NSAppearance(named:.darkAqua)
    precondition(manage.table.selectedRow == 0 && manage.choice?.id == "ou_two")
    try capture(manage.form,"feishu-people-dark")
    let expired = FeishuNameMatch(name:"李华",candidates:[same[0]],tasks:affected,saved:pick.choice,incomplete:false,expired:true)
    let recheck = FeishuPeoplePicker(expired,project:"样机计划")
    defer { recheck.form.dispose() }
    precondition(!recheck.form.ok.isEnabled && recheck.choice == nil)
    try capture(recheck.form,"feishu-people-expired")
    print("Feishu 2.13.2 · native candidates, no default, 11 tasks, exception, reset, reordered directory, expired choice OK")
    var feedback = [FeishuTable.headers]+FeishuTable(controller.schedule).rows
    let binding = FeishuBinding(book:setup.link.stringValue,sheetID:"example",name:"示例",count:initial.tasks.count,
                                digest:try FeishuTable.fingerprint(feedback),synced:Date())
    for (name,failure) in [("manage",nil),("book",FeishuFailure.missingBook),("tab",.missingSheet),("hidden",.hiddenSheet),("denied",.access),("unknown",.unavailable)] {
        let panel = FeishuBindingPanel(binding,count:initial.tasks.count,account:failure==nil ? nil:account.name,failure:failure)
        defer { panel.form.dispose() }
        try capture(panel.form,"feishu-"+name)
        let buttons = panel.form.subviews.compactMap { ($0 as? NSButton)?.title }
        precondition(buttons.contains("在原文件重建工作表") == (failure == .missingSheet))
    }
    let migration = FeishuBindingPanel(binding,count:25,account:account.name,migrate:true)
    defer { migration.form.dispose() }
    try capture(migration.form,"feishu-migrate")
    let verify = FeishuBindingPanel(binding,count:initial.tasks.count,account:account.name,failure:.confirmAccount)
    defer { verify.form.dispose() }
    try capture(verify.form,"feishu-verify")
    feedback[1][2] = "测试同事"
    let review = try FeishuFeedback(feedback,binding:binding,base:initial,current:initial).preview()
    defer { review.dispose() }
    try capture(review,"feishu-preview")
}
controller.showHome()
precondition(controller.showingHome && controller.home.items.isEmpty)
let sampleURL = fileURL("Examples/Trial.csv")
let one = NSPasteboardItem()
one.setString(sampleURL.absoluteString,forType:.fileURL)
precondition(controller.home.droppedFiles([one]) == [sampleURL] && b.droppedFiles([one]) == [sampleURL])
let droppedPlan = try ImportPreview(ImportBook(controller.home.droppedFiles([one])[0]).read(0))
precondition(droppedPlan.rows.count == 4)
let more = NSPasteboardItem()
more.setString(fileURL("Examples/Trial.xml").absoluteString,forType:.fileURL)
precondition(controller.home.droppedFiles([one,more]) == [sampleURL,fileURL("Examples/Trial.xml")])
try capture(controller.home,"empty")
for h:CGFloat in [500,519,520,547,548,555,556,593,594,600,631,632] {
    let compact = HomeView(controller,frame:Rect(x:0,y:0,width:620,height:h))
    compact.reload()
    compact.needsLayout = true
    checkLayout(compact,"home-\(h)")
}
do {
    let guide = try HelpGuide.load(), panel = HelpPanel(guide)
    defer { panel.form.dispose() }
    precondition(guide.topics.filter { $0.demo == true }.count == 1 && guide.feedbackURL.query == nil)
    precondition(controller.actionIndex().contains { $0.key == "aiHelp" && $0.reason == nil })
    precondition(controller.actionIndex().contains { $0.key == "feedback" && $0.reason == nil })
    for index in guide.topics.indices {
        panel.select(index)
        checkLayout(panel.form,"help-\(index)")
    }
    panel.search.stringValue = "查看提交记录"
    panel.filter()
    precondition(panel.buttons.filter { !$0.isHidden }.map(\.title) == ["更新与反馈"])
    panel.search.stringValue = "no-such-topic"
    panel.filter()
    precondition(panel.buttons.allSatisfy(\.isHidden))
    checkLayout(panel.form,"help-empty")
    print("使用帮助 · 引导、主题搜索、空结果与问卷入口通过")
}
do {
    let updater = controller.softwareUpdate, home = controller.home!
    let button = home.update
    let empty = try SoftwareUpdate.select(Data("[]".utf8),current:"2.13.15",platform:.appleSilicon)
    let offered = SoftwareUpdate(version:"2.13.16",feed:"https://example.invalid/test.xml",
                                 message:"",summary:"测试更新",upToDate:false)
    precondition(button.title == "检查更新" && updater.stage == .idle && button.toolTip!.contains("•"))
    updater.present(empty)
    precondition(updater.stage == .idle)
    updater.present(empty,from:controller)
    precondition(button.title == "已是最新版")
    updater.present(offered)
    let panel = updater.notesPanel(offered)
    checkLayout(panel,"update-notes")
    precondition(panel.ok.title == "下载新版" && panel.cancel.title == "稍后")
    panel.dispose()
    precondition(button.title == "下载新版 2.13.16" && button.style == .selected && button.toolTip!.contains("测试更新"))
    precondition(controller.actionIndex().first { $0.key == "softwareUpdate" }?.title == button.title)
    var installed = 0, discarded = 0
    updater.waitForInstall(install:{ installed += 1 },discard:{ discarded += 1 })
    precondition(installed == 0 && button.title == "安装并重启" && button.style == .primary)
    button.pressed()
    precondition(installed == 1 && !button.isEnabled && updater.stage == .installing)
    updater.waitForInstall(install:{ installed += 1 },discard:{ discarded += 1 })
    precondition(updater.leavingApplication() == .terminateLater)
    precondition(discarded == 1 && installed == 1)
    updater.present(empty)
    precondition(button.isEnabled && button.title == "检查更新")
    print("首页更新 · 后台静默、手动反馈、版本、菜单联动、等待安装和普通退出通过")
}
controller.newProject(.waterfall)
precondition(b.editor != nil && b.draftBase != nil && !controller.draft)
controller.command("home")
precondition(controller.showingHome && controller.home.items.isEmpty)
try controller.usePlan(initial,sample:true)
try snapshot("preview")
precondition(b.rows.count == 22 && b.indices.count == 18)
func mouse(_ type:NSEvent.EventType,_ point:Point,_ clicks:Int = 1,flags:NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.mouseEvent(with:type,location:b.convert(point,to:nil),modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:b.window!.windowNumber,context:nil,eventNumber:1,clickCount:clicks,pressure:1)!
}
func click(_ point:Point,_ count:Int = 1) {
    b.mouseDown(with:mouse(.leftMouseDown,point,count)); b.mouseUp(with:mouse(.leftMouseUp,point,count))
}
click(Point(x:69,y:75))
precondition(b.editor != nil)
b.finishEdit(cancel:true)
precondition(initial == controller.plan)
click(Point(x:105,y:b.y(1)+12),2)
precondition(b.editor != nil && b.selected == 1)
b.editor?.stringValue = "修改后的首项"
precondition(b.finishEdit() && controller.plan.tasks[0].title == "修改后的首项")
controller.command("insert")
precondition(b.editor != nil)
b.editor?.stringValue = "插入任务"
precondition(b.finishEdit())
precondition(controller.plan.tasks[0].title == "插入任务" && controller.plan.tasks[0].id == 19)
controller.command("undo")
precondition(controller.plan.tasks.count == 18)
controller.command("undo")
precondition(controller.plan == initial)
controller.command("redo")
precondition(controller.plan.tasks[0].title == "修改后的首项")
controller.command("undo")
click(Point(x:82,y:b.y(0)+9))
precondition(b.rows.count == 18)
click(Point(x:82,y:b.y(0)+9))
precondition(b.rows.count == 22)
let first = b.barRect(controller.plan.tasks[0],1)
let start = Point(x:first.midX,y:first.midY), end = Point(x:first.midX+b.unit*2,y:first.midY)
b.mouseDown(with:mouse(.leftMouseDown,start))
b.mouseDragged(with:mouse(.leftMouseDragged,end))
b.mouseUp(with:mouse(.leftMouseUp,end))
precondition(controller.plan.tasks[0].start == initial.start+2)
controller.command("undo")
precondition(controller.plan == initial)
b.select(3,.owner)
b.select(6,.owner,extend:true)
precondition(b.selection == [3,4,5,6])
b.select(4,.owner,toggle:true)
precondition(b.selection == [3,5,6])
try snapshot("batch")
controller.command("fillDown")
precondition(b.selectedTasks.allSatisfy { $0.owner == initial.tasks[2].owner })
controller.command("undo")
precondition(controller.plan == initial)
controller.command("filter/进行中")
precondition(b.indices.count == 4)
b.selectAll(nil)
precondition(b.selection == [5,6,7,10])
b.select(5,.progress)
for _ in 1...3 { b.step(row:1,col:0,extend:true) }
precondition(b.selection == [5,6,7,10])
do {
    try b.fill(.progress,values:["10","20","30","101"])
    preconditionFailure("Invalid progress accepted")
} catch let error as Issue { precondition(error.message.contains("进度")) }
precondition(controller.plan == initial)
try b.fill(.owner,values:["张","李","赵","王"])
precondition(b.selectedTasks.map(\.owner) == ["张","李","赵","王"])
precondition(controller.plan.tasks[7].owner == initial.tasks[7].owner)
controller.command("undo")
controller.command("clear")
precondition(controller.plan == initial)
controller.command("add")
for title in ["连续录入一","连续录入二"] {
    let field = b.editor!
    let editor = field.currentEditor() as! NSTextView
    editor.insertText(title,replacementRange:editor.selectedRange())
    _ = b.control(field,textView:editor,doCommandBy:#selector(NSResponder.insertNewline(_:)))
    precondition(b.editor != nil && b.draftBase?.tasks.last?.title == title)
}
b.finishEdit(cancel:true)
precondition(controller.plan.tasks.count == 20 && controller.plan.tasks.last?.title == "连续录入二")
precondition(controller.draft && !controller.dirty)
controller.command("undo")
controller.command("undo")
precondition(controller.plan == initial && !controller.dirty && !window.isDocumentEdited)
let ff = controller.plan.tasks[6]
let ffSpan = controller.schedule.dates[ff.id]!
let ffBar = b.barRect(ff,b.indices[ff.id]!)
let ffStart = Point(x:ffBar.maxX-1,y:ffBar.midY)
let ffEnd = Point(x:ffStart.x+b.unit*4,y:ffStart.y)
b.mouseDown(with:mouse(.leftMouseDown,ffStart))
b.mouseDragged(with:mouse(.leftMouseDragged,ffEnd))
b.mouseUp(with:mouse(.leftMouseUp,ffEnd))
precondition(controller.schedule.dates[ff.id]!.start == ffSpan.start)
precondition(controller.schedule.dates[ff.id]!.end > ffSpan.end)
controller.command("undo")
precondition(controller.plan == initial)
controller.command("table")
precondition(!b.gantt && b.columns.contains(.note))
try snapshot("table")
controller.command("chart")
precondition(b.gantt)
window.setContentSize(NSSize(width:1024,height:580))
b.scrollY = 105; b.clamp()
try snapshot("small")
window.setContentSize(frame.size)
b.scrollY = 0; b.clamp()
let file = temporary.appendingPathComponent("sync.aproj")
let bytes = try encoder.encode(initial)
try bytes.write(to:file)
controller.url = file; controller.original = bytes; controller.dirty = false
controller.demo = nil
b.select(1,.owner); b.beginEdit(); b.editor?.stringValue = "GUI"
precondition(b.finishEdit())
let fromGUI = try readPlan(Data(contentsOf:file))
precondition(fromGUI.tasks.first?.owner == "GUI")
let process = Process()
process.executableURL = fileURL(ProcessInfo.processInfo.environment["APLUS_PROJECT_BIN"] ?? "aplus-project")
process.arguments = ["update",file.path,"1","--owner","CLI"]
process.standardOutput = FileHandle.nullDevice
try process.run()
process.waitUntilExit()
precondition(process.terminationStatus == 0)
controller.refreshExternal()
precondition(controller.plan.tasks[0].owner == "CLI")
let cliTasks = controller.plan.tasks
precondition(controller.past.isEmpty)
precondition(controller.change("update",id:2,fields:["owner":"新责任人"]))
controller.command("col/note")
controller.command("density/standard")
let styled = try readPlan(Data(contentsOf:file))
precondition(styled.layout?.ganttColumns.contains(.note) == true && styled.layout?.density == .standard)
controller.command("table")
controller.command("col/owner")
controller.command("chart")
precondition(b.columns.contains(.owner) && b.columns.contains(.note))
let layoutProcess = Process()
layoutProcess.executableURL = fileURL(ProcessInfo.processInfo.environment["APLUS_PROJECT_BIN"] ?? "aplus-project")
layoutProcess.arguments = ["layout",file.path,"--widths","title=265","--scale","week","--density","relaxed","--links","off"]
layoutProcess.standardOutput = FileHandle.nullDevice
try layoutProcess.run()
layoutProcess.waitUntilExit()
precondition(layoutProcess.terminationStatus == 0)
controller.refreshExternal()
precondition(b.rowH == 36 && b.width(.title) == 265 && b.scale == .week && !b.showLinks)
controller.command("undo")
precondition(controller.plan.tasks == cliTasks && b.rowH == 36 && controller.plan.layout?.density == .relaxed)
let second = Planner()

second.plan = try readPlan(Data(contentsOf:file))
let reopened = Board(second,frame:frame)
precondition(reopened.prefs == b.prefs && !reopened.prefs.tableColumns.contains(.owner))
controller.command("reset")
do {
    try saveFile(bytes,to:file,expected:bytes)
    preconditionFailure("stale overwrite accepted")
} catch let error as Issue { precondition(error.message.contains("原文件")) }
controller.url = nil
controller.original = nil
b.select(2,.title)
b.beginEdit()
let textEditor = b.editor!.currentEditor() as! NSTextView
textEditor.insertText("整机标定",replacementRange:textEditor.selectedRange())
_ = b.control(b.editor!,textView:textEditor,doCommandBy:#selector(NSResponder.insertTab(_:)))
precondition(controller.plan.tasks[1].title == "整机标定")
precondition(b.editor != nil && b.editingColumn == .owner && b.selected == 2)
b.finishEdit(cancel:true)
let testForm = Form("编辑",220)
_ = testForm.input("标题","测试",23,20,300)
_ = testForm.pick(["测试1","测试2"],23,78,120)
_ = testForm.date(.today,200,78)
testForm.dispose()
var long = Plan(name:"跨年长计划",start:try Day("2026-12-01"))
for i in 1...108 { try long.change("add",fields:["title":"验证任务"+String(i),"duration":"3","pred":i>1 ? String(i-1) : ""]) }
let longDoc = PDFDocument(data:try exportData(long,format:"pdf"))!
precondition(longDoc.pageCount == 4 && longDoc.page(at:3)!.string!.contains("验证任务108"))
for i in long.tasks.indices { long.tasks[i].phase = i < 27 ? "前期验证" : "批量验证" }
let groupedDoc = PDFDocument(data:try exportData(long,format:"pdf"))!
precondition(!groupedDoc.page(at:0)!.string!.contains("批量验证"))
precondition(groupedDoc.page(at:1)!.string!.contains("批量验证"))
precondition(groupedDoc.page(at:2)!.string!.contains("批量验证（续）"))
precondition(groupedDoc.page(at:3)!.string!.contains("验证任务108"))
for i in long.tasks.indices { long.tasks[i].phase = i < 26 ? "初验" : "批量验证 / 二次验证" }
let nestedDoc = PDFDocument(data:try exportData(long,format:"pdf"))!
precondition(!nestedDoc.page(at:0)!.string!.contains("批量验证"))
precondition(nestedDoc.page(at:1)!.string!.contains("批量验证") && nestedDoc.page(at:1)!.string!.contains("验证任务27"))
precondition(nestedDoc.page(at:2)!.string!.contains("批量验证（续）") && nestedDoc.page(at:2)!.string!.contains("二次验证（续）"))
let pdf = PDFDocument(data:try exportData(initial,format:"pdf"))!
precondition(pdf.pageCount == 1 && pdf.string!.contains("头戴采集终端试产计划"))
print("Native OK: render, events, edit, insert, continuous entry, selection, bulk updates, undo, redo, collapse, drag, filter, layout, GUI ↔ CLI, conflict, forms, PDF pagination")

// Test real AppKit fields and table views in an isolated user-data directory.
let library = try Library()
controller.showHome()
let home = controller.home!
let initialCount = home.projects.count
controller.newProject(.waterfall)
b.editor!.stringValue = "第一条录入"
precondition(b.finishEdit() && controller.draft && controller.plan.name == "第一条录入")
let draft = controller.url!
precondition(FileManager.default.fileExists(atPath:draft.path))
precondition(controller.change("add",fields:["title":"第二条","pred":"1FS"]))
precondition(controller.change("update",id:1,fields:["phase":"设计 / 硬件"]))
precondition(controller.change("update",id:2,fields:["phase":"设计 / 软件"]))
precondition(b.rows.count == 5)
click(Point(x:115,y:b.y(1)+8))
precondition(b.rows.count == 4 && b.indices[1] == nil)
b.select(2,.owner)
precondition(!controller.windowShouldClose(window))
precondition(controller.showingHome && home.projects.count == initialCount+1)
let savedEntry = home.projects.first(where: { $0.file == draft })!
home.perform("pin",savedEntry)
home.section = 1; home.filter()
precondition(home.items.count == 2)
home.search.stringValue = "不存在的名字"; home.filter()
precondition(home.items.isEmpty)
home.search.stringValue = ""; home.filter()
home.openSelection()
precondition(controller.url == draft && b.selected == 2 && b.column == .owner)
precondition(b.rows.count == 4 && b.indices[1] == nil)
b.collapsed.removeAll()
b.refresh()
b.select(1,.duration); b.beginEdit()
let edit = b.editor!.currentEditor() as! NSTextView
edit.insertText("5",replacementRange:edit.selectedRange())
precondition(b.projected.count == 2 && b.previewText.contains("联动 1 项"))
let persisted = try readPlan(Data(contentsOf:draft))
precondition(persisted.tasks[0].duration == 1)
b.finishEdit(cancel:true)
precondition(b.projected.isEmpty && b.previewText.isEmpty)
let promoted = Library.root.appendingPathComponent("验证项目.aproj")
let oldHistory = try library.revisions(draft)
let occupied = Library.root.appendingPathComponent("已存在.aproj")
let existing = try library.save(initial,end:Schedule(initial).end,to:occupied,source:"手动",summary:"已存在")
do {
    try controller.saveDocument(to:occupied,copy:false)
    preconditionFailure("A draft cannot replace an indexed project and its history")
} catch let error as Issue { precondition(error.message.contains("历史")) }
let unchanged = try Data(contentsOf:occupied)
precondition(unchanged == existing && controller.url == draft)
try controller.saveDocument(to:promoted,copy:false)
precondition(controller.url == promoted && !controller.draft && !FileManager.default.fileExists(atPath:draft.path))
let movedHistory = try library.revisions(promoted)
precondition(oldHistory.count == movedHistory.count)
controller.command("home")
precondition(home.projects.first?.pinned == true)
controller.newProject(.waterfall)
let newEditor = b.editor!.currentEditor() as! NSTextView
newEditor.insertText("未完成输入",replacementRange:newEditor.selectedRange())
let pending = try JSONDecoder().decode(Recovery.self,from:Data(contentsOf:Recovery.location))
precondition(pending.cell?.text == "未完成输入" && pending.cell?.insertAt == 0)
b.finishEdit(cancel:true)
try controller.recover(pending)
precondition(b.editor?.stringValue == "未完成输入")
precondition(b.finishEdit() && controller.draft && controller.plan.tasks.count == 1)
controller.command("home")
precondition(!FileManager.default.fileExists(atPath:Recovery.location.path))
home.section = 2; home.filter()
precondition(home.projects.contains { $0.draft && $0.name == "未完成输入" })
let importBook = try ImportBook(fileURL("Examples/Headset.xlsx"))
let imported = try ImportPreview(importBook.read(0))
try controller.acceptImport(imported,append:false,source:"测试导入")
precondition(controller.draft && controller.plan.tasks[5].pred == "4FS")
var baseline = controller.plan
baseline.baseline = try Baseline(baseline,name:"评审稿")
try controller.apply(baseline)
precondition(b.highlightCritical)
controller.command("critical")
precondition(!b.highlightCritical)
controller.command("critical")
controller.command("showBaseline")
precondition(controller.change("update",id:6,fields:["duration":"10"]))
precondition(b.highlightCritical && b.baseline != nil)
b.select(6,.duration)
b.notification = ""
try capture(b,"baseline")
b.beginEdit("6")
precondition(b.projected.count == 11)
try capture(b,"impact")
b.finishEdit(cancel:true)
controller.setTheme(2)
try capture(b,"dark")
let fromDark = PDFDocument(data:try exportData(controller.plan,format:"pdf"))
precondition(fromDark?.pageCount == 1)
precondition(fromDark!.string!.contains("红色为关键路径") && fromDark!.string!.contains("灰线为基线"))
controller.command("home")
try capture(home,"home-dark")
controller.setTheme(1)
try capture(home,"home")
window.setContentSize(NSSize(width:1000,height:500))
try capture(home,"home-small")
window.setContentSize(frame.size)
home.openSelection()
precondition(!controller.showingHome && controller.draft)
let trialBook = try ImportBook(fileURL("Examples/Trial.xml"))
let appendPreview = try ImportPreview(trialBook.read(0),appending:controller.plan)
let trialCount = controller.plan.tasks.count
try controller.acceptImport(appendPreview,append:true,source:"追加测试")
precondition(controller.plan.tasks.count == trialCount+4 && controller.plan.tasks.last?.pred == "21FF")
controller.command("undo")
precondition(controller.plan.tasks.count == trialCount)
let resume = controller.url!
controller.preferences.set(true,forKey:"resumeLast")
controller.command("home")
controller.startSession()
precondition(controller.url == resume)
controller.preferences.set(false,forKey:"resumeLast")
controller.command("home")
controller.startSession()
precondition(controller.showingHome)
controller.openProjectWindow(resume)
precondition(controller.url == resume)
controller.command("search")
let searchPanel = b.finder!
searchPanel.input.stringValue = "外壳"; searchPanel.reload()
precondition(searchPanel.ids == [6]); searchPanel.go(0)
precondition(b.selected == 6 && b.query.isEmpty)
searchPanel.filter()
b.select(6,.title)
controller.command("home"); controller.openProjectWindow(resume)
precondition(b.query == "外壳" && b.selected == 6 && b.indices.count == 1)
b.clearFilter()
controller.command("scale/day")
b.chartScroll = 80; b.clamp()
let offset = b.chartScroll
controller.command("home"); controller.openProjectWindow(resume)
precondition(b.chartScroll == offset)
controller.command("fit")
print("Native 2.0 OK: home, empty draft, stars, filters, close, recovery, promotion, outline, live impact, baseline, dark mode, import, launch preferences, workspace")

func inspectPanel(_ name:String,accept:Bool = false, _ inspect:@escaping (Form)->Void) {
    let timer = Timer(timeInterval:0.12,repeats:false) { _ in
        guard let panel = app.modalWindow?.contentView as? Form else {
            preconditionFailure("Expected APlus Project dialog \(name)")
        }
        inspect(panel)
        try! capture(panel,name)
        NSApp.stopModal(withCode:accept ? .OK : .cancel)
    }
    RunLoop.main.add(timer,forMode:.modalPanel)
}
inspectPanel("history") { panel in
    let tables = panel.subviews.compactMap { $0 as? DataGrid }
    precondition(tables.count == 2 && tables[0].values.count >= 4)
    precondition(!tables[1].values.isEmpty)
    let added = tables[0].values.firstIndex { $0[0].contains("追加测试") }!
    tables[0].table.selectRowIndexes(IndexSet(integer:added),byExtendingSelection:false)
    precondition(panel.ok.isEnabled)
    let mode = panel.subviews.compactMap { $0 as? NSPopUpButton }.first!
    precondition(mode.indexOfSelectedItem == 1 && !tables[1].values.isEmpty)
    mode.selectItem(at:2); panel.clicked(mode)
    precondition(tables[1].values.count == 22)
    mode.selectItem(at:1); panel.clicked(mode)
    precondition(!tables[1].values.isEmpty)
    let graph = panel.subviews.compactMap { $0 as? NSButton }.first { $0.title == "甘特对比" }!
    graph.state = .on; panel.clicked(graph)
    precondition(tables[1].comparison != nil && tables[1].table.numberOfColumns == 5)
    graph.state = .off; panel.clicked(graph)
    precondition(tables[1].comparison == nil)
}
controller.command("history")
inspectPanel("import") { panel in
    let table = panel.subviews.compactMap { $0 as? DataGrid }.first!
    precondition(table.values.count == 4 && panel.ok.isEnabled)
    let select = panel.subviews.compactMap { $0 as? NSPopUpButton }[1]
    select.selectItem(at:1); panel.clicked(select)
    precondition(table.values[0][0] == "10 → 19")
}
controller.importDialog(book:trialBook)
inspectPanel("mapping") { panel in
    let entries = panel.subviews.compactMap { $0 as? NSPopUpButton }
    precondition(entries.count == ImportSheet.fields.count && entries[1].indexOfSelectedItem == 1 && entries[2].indexOfSelectedItem == 2)
}
_ = controller.mapColumns(try importBook.read(0))
inspectPanel("baseline-table") { panel in
    let table = panel.subviews.compactMap { $0 as? DataGrid }.first!
    precondition(table.values.count == 18 && table.values.last?.last == "+7 天")
}
controller.command("baseline")
b.select(6,.duration)
inspectPanel("simulation") { panel in
    let duration = panel.subviews.compactMap { $0 as? NSTextField }.first { $0.isEditable }!
    duration.stringValue = "6"
    panel.textChanged?()
    let table = panel.subviews.compactMap { $0 as? DataGrid }.first!
    precondition(table.values.count == 11 && panel.ok.isEnabled)
}
controller.command("impact")
precondition(controller.plan.tasks[5].duration == 10)
controller.command("home")
print("Native dialogs OK: version selector, comparisons, import preview, column matching, baseline variance and what-if preview")

let clipboard = try ImportSheet.delimited("任务名称\t责任人\t前置任务\n立项\t林然\t\n桌面验证\t陈嘉\t1",name:"周计划")
inspectPanel("clipboard",accept:true) { panel in
    let options = panel.subviews.compactMap { $0 as? NSPopUpButton }
    precondition(options[1].indexOfSelectedItem == 0 && !options[1].isEnabled)
    precondition(panel.ok.isEnabled)
}
controller.importDialog(clipboard:clipboard)
precondition(controller.draft && controller.plan.tasks.count == 2 && controller.plan.tasks.last?.pred == "1FS")
let newDraft = controller.url!
controller.command("home")
let entry = home.projects.first { $0.file == newDraft }!
inspectPanel("rename",accept:true) { panel in
    (panel.first as! NSTextField).stringValue = "验证周计划"
}
home.perform("rename",entry)
precondition(home.projects.first?.name == "验证周计划")
home.perform("copy",home.projects.first!)
precondition(controller.plan.name == "验证周计划 副本" && controller.url != newDraft)
controller.command("home")
let damaged = Data("damaged".utf8)
try damaged.write(to:newDraft)
inspectPanel("damaged") { panel in
    let tables = panel.subviews.compactMap { $0 as? DataGrid }
    precondition(tables[0].values.count == 2 && !panel.ok.isEnabled)
    precondition(panel.subviews.compactMap { $0 as? NSButton }.contains { $0.title.hasPrefix("另存为") && $0.isEnabled })
}
controller.historyDialog(newDraft)
let checked = try Data(contentsOf:newDraft)
precondition(checked == damaged)
try FileManager.default.removeItem(at:newDraft)
inspectPanel("removed") { panel in precondition(panel.ok.isEnabled) }
controller.historyDialog(newDraft)
controller.newProject(.waterfall)
b.finishEdit(cancel:true)
precondition(controller.change("project",fields:["name":"仅有名称的项目"]))
precondition(controller.draft && controller.plan.tasks.isEmpty)
controller.command("home")
precondition(home.projects.first?.name == "仅有名称的项目")
print("Native files OK: clipboard import, rename, duplicate, missing or damaged originals, existing-file protection")

func returnInDraft(_ text:String) {
    let field = b.editor!
    let input = field.currentEditor() as! NSTextView
    input.insertText(text,replacementRange:input.selectedRange())
    precondition(b.control(field,textView:input,doCommandBy:#selector(NSResponder.insertNewline(_:))))
}
for mode in ["insert","after","add"] {
    try controller.usePlan(initial,sample:true)
    if case let .group(g) = b.rows[0] { b.collapsed = [g.key]; b.refresh() }
    b.select(6)
    controller.command(mode)
    let index = mode == "insert" ? 5 : mode == "after" ? 6 : 18
    for j in 1...5 {
        returnInDraft("补充 \(j)")
        precondition(b.draftBase!.tasks[index+j-1].title == "补充 \(j)")
        precondition(b.editingID == 19+j && b.editor!.stringValue.isEmpty)
    }
    if mode == "after" { returnInDraft("   ") } else { b.finishEdit(cancel:true) }
    precondition(b.editor == nil && b.selected == 23 && controller.plan.nextId == 24 && b.collapsed.count == 1)
    precondition(controller.plan.tasks.filter { $0.id <= 18 } == initial.tasks)
    let reopened = controller.url!
    controller.command("home"); controller.openProjectWindow(reopened)
    precondition(controller.plan.tasks.count == 23 && b.selected == 23 && b.collapsed.count == 1)
}
try controller.usePlan(initial,sample:true)
b.select(6); controller.command("insert")
let pasteboard = NSPasteboard.withUniqueName()
pasteboard.setString("一\r\n二\r\n\n三\n四\n五\n六\n七\n八\n",forType:.string)
let draftInput = b.editor!.currentEditor() as! NSTextView
precondition(draftInput is DraftEditor && draftInput.readSelection(from:pasteboard))
pasteboard.releaseGlobally()
precondition(b.editor == nil && b.selection.count == 8 && controller.plan.tasks[12].title == "八")
precondition(controller.plan.tasks[13].id == 6 && controller.past.count == 1)
controller.command("undo"); precondition(controller.plan == initial)
controller.command("redo"); precondition(controller.plan.tasks.count == 26)
controller.command("undo")
b.layoutSubtreeIfNeeded()
let normalSplit = b.split
b.mouseDown(with:mouse(.leftMouseDown,Point(x:b.split,y:b.top+12)))
b.mouseDragged(with:mouse(.leftMouseDragged,Point(x:425,y:b.top+12)))
b.mouseUp(with:mouse(.leftMouseUp,Point(x:425,y:b.top+12)))
b.layoutSubtreeIfNeeded()
precondition(!b.horizontal.isHidden && b.horizontal.isEnabled && b.maxX>0)
let fixedTitle = b.colX(.title)
let hbar = b.horizontal
let knob = Point(x:hbar.frame.minX+hbar.thumb.midX,y:hbar.frame.midY)
precondition(b.hitTest(knob) === hbar || b.hitTest(Point(x:knob.x,y:b.bounds.height-knob.y)) === hbar)
hbar.mouseDown(with:mouse(.leftMouseDown,knob))
let tip = Point(x:hbar.frame.maxX-2,y:knob.y)
hbar.mouseDragged(with:mouse(.leftMouseDragged,tip))
hbar.mouseUp(with:mouse(.leftMouseUp,tip))
precondition(b.scrollX == b.maxX && b.colX(.title) == fixedTitle && b.chartScroll == 0)
precondition(b.colAt(fixedTitle+20) == .title && b.colAt(b.split-6) == b.columns.last)
try capture(b,"narrow-scrolled")
b.select(3,.owner); b.beginEdit()
precondition(b.editor!.frame.minX >= b.frozen && b.editor!.frame.maxX <= b.tableWidth)
b.finishEdit(cancel:true)
click(Point(x:b.split,y:128),2)
b.layoutSubtreeIfNeeded()
precondition(b.split == normalSplit && b.scrollX == 0 && b.horizontal.isHidden)
print("Native 2.1 input OK: repeated insert & append, no phantom row, undo paste, restoration, frozen columns, draggable thumb, divider reset")


let oldStore = Library.root.appendingPathComponent("v2"),newStore = Library.root.appendingPathComponent("v21")
let oldURL = oldStore.appendingPathComponent("Drafts/item."+legacyExtension)
let migratedURL = newStore.appendingPathComponent("Drafts/item.aproj")
let previousLibrary = try Library(at:oldStore)
let oldBytes = try previousLibrary.save(initial,end:Schedule(initial).end,to:oldURL,source:"旧版本",summary:"初稿")
try previousLibrary.store(b.workspace,for:oldURL)
try previousLibrary.setPin(true,for:oldURL)
try previousLibrary.snapshot(initial,end:Schedule(initial).end,file:oldURL,bytes:oldBytes,name:"定版",source:"测试")
let oldRecovery = Recovery(file:oldURL,name:initial.name,untitled:nil,workspace:b.workspace,cell:nil)
try encoder.encode(oldRecovery).write(to:oldStore.appendingPathComponent("recovery.json"))
try Library.migrate(from:oldStore,to:newStore,preferences:controller.preferences,settings:["lastFile":oldURL.path])
let migrated = try Library(at:newStore)
let recoveredEntry = try migrated.projects().first!
precondition(recoveredEntry.pinned && recoveredEntry.file == migratedURL && recoveredEntry.exists)
let restoredPlan = try migrated.version(2,of:migratedURL)
let originalBytes = try Data(contentsOf:oldURL)
let restoredScene = try migrated.workspace(for:migratedURL)
let restoredSession = try JSONDecoder().decode(Recovery.self,from:Data(contentsOf:newStore.appendingPathComponent("recovery.json")))
precondition(restoredSession.file == migratedURL && restoredScene == b.workspace)
precondition(restoredPlan == initial && originalBytes == oldBytes && controller.preferences.string(forKey:"lastFile") == migratedURL.path)
print("Upgrade OK: original untouched, draft, snapshot, workspace, pin, open file and recovery retained")


func spot(_ id:Int,_ x:CGFloat = 26,_ position:CGFloat = 0.5) -> Point {
    Point(x:x,y:b.y(b.indices[id]!)+b.rowH*position)
}
func startRowDrag(_ from:Point,to point:Point) {
    b.mouseDown(with:mouse(.leftMouseDown,Point(x:9,y:from.y)))
    b.mouseDragged(with:mouse(.leftMouseDragged,point))
}
func endRowDrag(_ p:Point) { b.mouseUp(with:mouse(.leftMouseUp,p)) }
func rowKey(_ code:UInt16) {
    let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.option],timestamp:0,
                                windowNumber:window.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code)!
    b.keyDown(with:event)
}
do {
    try controller.usePlan(initial,sample:true)
    let grip = spot(6,9), early = spot(6,26), right = spot(6,27), left = spot(6,-9)
    let start = b.titleInset(5)
    click(spot(6))
    b.mouseDown(with:mouse(.leftMouseDown,spot(7),flags:.shift))
    b.mouseUp(with:mouse(.leftMouseUp,spot(7),flags:.shift))
    precondition(b.selection == [6,7])
    startRowDrag(grip,to:early)
    precondition(b.reorder?.target == nil && b.titleInset(5) == start)
    endRowDrag(early)
    precondition(controller.url == nil && controller.past.isEmpty)
    startRowDrag(grip,to:right)
    let motion = b.reorder!
    precondition(motion.target?.parentId == 5 && motion.highlight == b.indices[5])
    precondition(motion.hint.contains(initial.tasks[4].title) && motion.hint.contains("转为阶段"))
    motion.progress = 0.5
    precondition(b.titleInset(5) == start+18 && b.titleInset(4) == start)
    motion.since -= 0.25
    b.updateReorder(right)
    precondition(b.titleInset(5) == start+16 && b.titleInset(6) == start+16)
    try capture(b,"drag-indent")
    b.cancelOperation(nil)
    endRowDrag(right)
    precondition(motion.timer?.isValid == false && b.reorder == nil && b.titleInset(5) == start)
    precondition(controller.plan == initial && controller.url == nil && controller.past.isEmpty)

    startRowDrag(grip,to:early)
    b.reorder!.reduced = true
    b.mouseDragged(with:mouse(.leftMouseDragged,right))
    precondition(b.titleInset(5) == start+16 && b.reorder!.progress == 1)
    endRowDrag(right)
    endRowDrag(right)
    let nested = controller.plan
    precondition(controller.past.count == 1 && b.reorder == nil && b.selection == [6,7])
    precondition(b.selectedTasks.allSatisfy { $0.parentId == 5 } && b.titleInset(5) == start+16)
    // Simulate screen positions in board coordinates without moving or showing the window.
    let display = b.bounds, edge = spot(6,0), back = spot(6,2)
    let block = b.schedule.outline.block(b.selection,bridging:b.hiddenCompleted)
    let flush = RowMotion(block,from:grip,scroll:b.scrollY,screens:[display])
    precondition(flush.outdentAtEdge(edge) && flush.outdentAtEdge(spot(6,1)) && !flush.outdentAtEdge(back))
    precondition(!RowMotion(block,from:spot(6,5),scroll:0,screens:[display]).outdentAtEdge(edge))
    precondition(RowMotion(block,from:spot(6,6),scroll:0,screens:[display]).outdentAtEdge(edge))
    let neighbour = display.offsetBy(dx:-display.width,dy:0)
    precondition(!RowMotion(block,from:grip,scroll:0,screens:[display,neighbour]).outdentAtEdge(edge))
    precondition(!RowMotion(block,from:grip,scroll:0,screens:[display.offsetBy(dx:-90,dy:0)]).outdentAtEdge(edge))
    b.mouseDown(with:mouse(.leftMouseDown,grip))
    b.reorder = flush
    b.mouseDragged(with:mouse(.leftMouseDragged,edge))
    precondition(flush.target != nil && flush.hint.contains("恢复为普通任务"))
    b.mouseDragged(with:mouse(.leftMouseDragged,back))
    precondition(flush.target == nil && flush.hint.contains("松开取消"))
    endRowDrag(back)
    precondition(controller.plan == nested && controller.past.count == 1 && b.reorder == nil)
    startRowDrag(grip,to:left)
    precondition(b.reorder?.hint.contains("恢复为普通任务") == true && b.inOutdentMargin(left,from:grip))
    b.mouseDragged(with:mouse(.leftMouseDragged,grip))
    precondition(b.reorder?.target == nil && b.titleInset(5) == start+16)
    endRowDrag(grip)
    precondition(controller.plan == nested && controller.past.count == 1)
    b.select(6)
    startRowDrag(grip,to:left)
    precondition(b.reorder?.hint.contains("移出") == true && b.reorder?.hint.contains("恢复") == false)
    b.cancelOperation(nil)
    b.select(7,.title,extend:true)
    startRowDrag(grip,to:left)
    b.reorder!.since -= 0.25
    b.updateReorder(left)
    precondition(b.titleInset(5) == start && b.titleInset(6) == start)
    try capture(b,"drag-outdent")
    endRowDrag(left)
    precondition(controller.past.count == 2 && b.reorder == nil && b.plan.tasks == initial.tasks)
    controller.command("undo")
    precondition(controller.plan == nested && b.titleInset(5) == start+16)
    controller.command("undo")
    precondition(controller.plan == initial)
    b.select(5)
    for x:CGFloat in [-9,27] {
        let point = spot(5,x)
        startRowDrag(spot(5),to:point)
        precondition(b.reorder?.target == nil && b.reorder?.hint.contains("无法") == true && b.titleInset(4) == start)
        endRowDrag(point)
    }
    startRowDrag(grip,to:right)
    b.mouseDragged(with:mouse(.leftMouseDragged,spot(8,27,0)))
    guard case .gap = b.reorder?.zone else { preconditionFailure("Vertical drag must take over from indent") }
    precondition(b.titleInset(5) == start && b.reorder?.crossedRow == true)
    b.cancelOperation(nil)
    precondition(controller.plan == initial && controller.past.isEmpty)
    print("Row grip: Shift selection, indent and outdent, screen edge and seam, preview, reduced motion, cancel, invalid target, undo and vertical handoff OK")
}
do {
    let empty = Plan.blank(.waterfall,name:"阶段交互",start:try Day("2026-12-14"))
    try controller.usePlan(empty,sample:true)
    try capture(b,"phase-empty")
    precondition(controller.actionMenu("addMore").items.contains { $0.identifier?.rawValue=="newPhase" })
    let button = b.controls.last { $0.0=="newPhase" }!.1
    precondition(!button.intersects(b.controls.last { $0.0=="addBottom" }!.1))
    inspectPanel("phase-create",accept:true) { panel in
        let inputs = panel.subviews.compactMap { $0 as? NSTextField }.filter(\.isEditable)
        precondition(inputs.count==2 && !panel.ok.isEnabled)
        inputs[0].stringValue = "样机验证";panel.textChanged?()
        precondition(!panel.ok.isEnabled)
        inputs[1].stringValue = "确认测试清单";panel.textChanged?()
        precondition(panel.ok.isEnabled)
    }
    click(Point(x:button.midX,y:button.midY))
    precondition(controller.plan.tasks.count==1 && b.rows.count==2 && b.chosen?.phase=="样机验证")
    precondition(b.chosen?.title=="确认测试清单" && b.selected==1)
    controller.command("undo")
    precondition(controller.plan == empty && b.rows.isEmpty)
    controller.command("redo")
    controller.command("addBottom");returnInDraft("记录测试结果");b.finishEdit(cancel:true)
    precondition(b.rows.count==3 && b.plan.tasks.map(\.phase)==["样机验证","样机验证"])
    let prior = controller.plan
    inspectPanel("phase-cancel") { _ in }
    controller.command("newPhase")
    precondition(controller.plan==prior)
    precondition(controller.change("add",fields:["title":"安排发货","phase":"交付"]))
    let withDelivery = controller.plan
    let header = controller.actionMenu("phase",point:Point(x:115,y:b.y(0)+b.rowH/2))
    let add = header.indexOfItem(withTitle:"在此阶段新增任务")
    precondition(add>=0)
    header.performActionForItem(at:add)
    precondition(b.editor != nil)
    returnInDraft("复核样机");b.finishEdit(cancel:true)
    precondition(controller.plan.tasks.map(\.phase)==["样机验证","样机验证","样机验证","交付"])
    precondition(controller.plan.tasks.map(\.title)==["确认测试清单","记录测试结果","复核样机","安排发货"])
    controller.command("undo")
    precondition(controller.plan==withDelivery)
    print("Phase: blank table, first task, undo, redo, continue, cancel and insert into an earlier phase OK")
}
try controller.usePlan(initial,sample:true)
app.appearance = NSAppearance(named:.aqua)
b.select(6); b.select(7,.title,extend:true)
let center8 = spot(8,123)
startRowDrag(spot(6),to:center8)
precondition(b.selection == [6,7] && b.reorder?.block.indices.count == 2 && b.reorder?.target == nil)
endRowDrag(center8) // a quick pass never creates a parent
precondition(controller.plan == initial && controller.past.isEmpty)
startRowDrag(spot(7),to:center8)
RunLoop.main.run(until:Date().addingTimeInterval(0.39))
precondition(b.reorder?.target?.parentId == 8 && controller.url == nil)
try capture(b,"drag-hover")
endRowDrag(center8)
let moved = controller.plan
precondition(moved.tasks.map(\.id) == [1,2,3,4,5,8,6,7,9,10,11,12,13,14,15,16,17,18])
precondition(moved.tasks[6].parentId == 8 && moved.tasks[7].parentId == 8 && controller.past.count == 1)
let childDates = [6,7].map { b.schedule.dates[$0]! }
precondition(b.childSummaries[8]?.start == childDates.map(\.start).min() && b.childSummaries[8]?.end == childDates.map(\.end).max())
precondition(moved.tasks[5] == initial.tasks[7])
let beforeGrouping = try Schedule(initial)
precondition(b.selection == [6,7] && (1...7).allSatisfy { controller.schedule.dates[$0] == beforeGrouping.dates[$0] })
precondition(b.schedule.dates[8] == b.childSummaries[8]?.span && b.schedule.dates[9]?.end == childDates.map(\.end).max())
precondition(b.schedule.end < beforeGrouping.end)
precondition(b.numbers.predecessors(moved.tasks[5]) == "5FS, 7FS, 8FS" && moved.tasks[5].pred == "5FS, 6FS, 7FS")
let moveFile = controller.url!
let moveHistory = try Library().revisions(moveFile)
precondition(moveHistory.count == 1 && moveHistory[0].summary.contains("2 项"))
b.notification = ""
try capture(b,"task-tree")
controller.command("undo")
precondition(controller.plan == initial && b.selection == [6,7])
precondition(b.childSummaries[8]==nil)
controller.command("redo")
precondition(controller.plan == moved && b.selection == [6,7])
precondition(b.childSummaries[8] != nil)
let parentCell = b.disclosure(5,b.indices[8]!)
click(Point(x:parentCell.midX,y:parentCell.midY))
precondition(b.folded.contains(8) && b.indices[6] == nil && b.numbers.row(9) == 9)
controller.command("home"); controller.openProjectWindow(moveFile)
precondition(b.folded.contains(8) && b.indices[6] == nil && controller.plan == moved)
precondition(b.childSummaries[8]?.end == childDates.map(\.end).max())
b.select(8)
let before5 = spot(5,100,0)
startRowDrag(spot(8),to:before5)
RunLoop.main.run(until:Date().addingTimeInterval(0.16))
precondition(b.reorder!.block.indices.count == 3 && b.reorder!.gap > 4)
try capture(b,"drag-gap")
endRowDrag(before5)
precondition(controller.plan.tasks[4...6].map(\.id) == [8,6,7] && b.folded.contains(8))
controller.command("undo")
precondition(b.folded.contains(8) && controller.plan == moved)
b.select(5)
let foldedCenter = spot(8,175)
startRowDrag(spot(5),to:foldedCenter)
RunLoop.main.run(until:Date().addingTimeInterval(0.37))
endRowDrag(foldedCenter)
precondition(b.folded.isEmpty && b.indices[6] != nil && b.chosen!.parentId == 8)
controller.command("undo")
precondition(b.folded.contains(8))
click(Point(x:parentCell.midX,y:parentCell.midY))
b.select(8);b.select(6,.title,toggle:true)
let childPoint = spot(7,145)
startRowDrag(spot(8),to:childPoint)
RunLoop.main.run(until:Date().addingTimeInterval(0.39))
precondition(b.reorder?.target == nil && b.reorder?.block.indices.count == 3)
endRowDrag(childPoint)
precondition(controller.plan == moved && controller.past.isEmpty)
// A phase does not expose its archived predecessor editor. Ordinary rows
// retain the fixed-ID/visible-row editor and navigation through the tree.
b.select(8,.pred); b.beginEdit()
precondition(b.editor == nil && !b.showPredecessors && b.cellText(b.chosen!, .pred).isEmpty)
b.select(11,.pred); b.beginEdit()
precondition(b.editor!.stringValue == "9FS, 10FS")
b.editor!.stringValue = "9FS, #10FS"
precondition(b.finishEdit() && controller.plan == moved)
let parsed = try b.numbers.resolve("7SS+1, #7FF-1")
precondition(parsed.map(\.description) == ["6SS+1","7FF-1"])
let col = b.cell(.pred,b.indices[11]!)
click(Point(x:col.minX+10,y:col.midY))
RunLoop.main.run(until:Date().addingTimeInterval(NSEvent.doubleClickInterval+0.1))
precondition(b.selected == 11 && b.returnPosition == nil && b.showPredecessors)
let optionPoint = Point(x:col.minX+10,y:col.midY)
b.mouseDown(with:mouse(.leftMouseDown,optionPoint,flags:.option))
b.mouseUp(with:mouse(.leftMouseUp,optionPoint,flags:.option))
RunLoop.main.run(until:Date().addingTimeInterval(NSEvent.doubleClickInterval+0.1))
precondition(b.selected == 9 && b.returnPosition != nil)
b.cancelOperation(nil)
precondition(b.selected == 11 && b.returnPosition == nil && b.column == .pred && !b.showPredecessors)
b.select(8); controller.command("child")
returnInDraft("装配核对");returnInDraft("接插件检查")
b.finishEdit(cancel:true)
precondition(controller.plan.tasks[8...9].allSatisfy { $0.parentId == 8 })
controller.command("undo"); controller.command("undo")
b.select(8); controller.command("after")
returnInDraft("同级复核"); b.finishEdit(cancel:true)
precondition(controller.plan.tasks[8].title == "同级复核" && controller.plan.tasks[8].parentId == nil)
controller.command("undo")
b.select(6);b.select(7,.title,extend:true)
let origin = spot(6,9)
startRowDrag(origin,to:Point(x:origin.x-25,y:origin.y))
endRowDrag(Point(x:origin.x-25,y:origin.y))
precondition(b.selectedTasks.allSatisfy { $0.parentId == nil })
precondition(b.childSummaries[8] == nil && b.plan.tasks[5] == initial.tasks[7])
precondition(!b.schedule.outline.hasChildren(5) && !b.folded.contains(8))
rowKey(124)
precondition(b.selectedTasks.allSatisfy { $0.parentId == 8 })
precondition(b.childSummaries[8] != nil && b.plan.tasks[5] == initial.tasks[7])
rowKey(123)
rowKey(126)
precondition(controller.plan.tasks[5...7].map(\.id) == [6,7,8])
rowKey(125)
precondition(controller.plan.tasks[5...7].map(\.id) == [8,6,7])
let x = spot(6,112)
startRowDrag(x,to:Point(x:146,y:x.y))
endRowDrag(Point(x:146,y:x.y))
precondition(b.selectedTasks.allSatisfy { $0.parentId == 8 })
do {
    // Use a short, linked original and longer children, like a newly outlined draft.
    let day = try Day("2026-12-07"), path = "试制 / 首轮"
    let stage = Plan(version:4,name:"阶段交互",start:day,calendar:WorkCalendar(preset:"none"),nextId:7,tasks:[
        Task(id:1,title:"准备"),
        Task(id:2,title:"组装",phase:path,owner:"原负责人",links:try Link.parse("1"),progress:100,note:"保留原始资料"),
        Task(id:3,title:"装配首件",phase:path,duration:2,start:day+2,progress:30,parentId:2),
        Task(id:4,title:"检查",phase:path,duration:2,links:try Link.parse("3FS"),parentId:2),
        Task(id:5,title:"确认时间",phase:path,parentId:2,unscheduled:true),
        Task(id:6,title:"准备交付",links:try Link.parse("4FS"))
    ])
    try controller.usePlan(stage,sample:true)
    b.endFeedback()
    let parent = b.indices[2]!, group = parent-1
    let first = Span(start:day+2,end:day+7)
    precondition(b.phaseAt(parent)?.span == first && b.phaseAt(group)?.span == first)
    precondition(b.childSummaries[2]?.count == 3 && b.childSummaries[2]?.progress == 10)
    b.select(2)
    try snapshot("phase-selected")
    let hiddenBar = b.barRect(stage.tasks[1],parent)
    precondition(b.handle(at:b.dateHandle(hiddenBar,end:false),task:stage.tasks[1],rect:hiddenBar) == nil)
    precondition(!b.routes.contains { $0.target == 2 || $0.link.id == 2 })
    precondition(b.cellText(stage.tasks[1],.duration)=="4 天" && b.cellText(stage.tasks[1],.progress)=="10%")
    precondition(b.cellText(stage.tasks[1],.owner)=="" && b.cellText(stage.tasks[1],.pred)=="")
    for col in [Column.duration,.progress,.owner,.start,.end,.pred] {
        b.select(2,col)
        controller.command("editCell")
        precondition(b.editor == nil && b.cellMenu == nil && b.datePicker == nil && controller.plan == stage)
    }
    // Commands and mixed selections must not edit the original task retained by a phase.
    let commands = controller.actionIndex()
    for key in ["done","auto","scheduleOptions","durationDelta","cellHistory","allPred"] {
        let reason = commands.first { $0.key == key }?.reason
        precondition(reason?.contains("阶段") == true,key)
        controller.command(key)
        precondition(b.notification == reason && controller.plan == stage && controller.past.isEmpty)
    }
    controller.command("edit")
    precondition(b.editingID == 2 && b.editingColumn == .title)
    b.updateEntry("试装 4天 @林",id:2)
    precondition(b.hints.isEmpty && b.finishEdit(cancel:true))
    b.select(3,.status,extend:true)
    precondition(b.selection == [3] && b.selected == 3)
    // A range skips headings. A command-click explicitly includes a heading
    // and must still protect the retained task from a bulk edit.
    b.select(2)
    b.select(3,.status,toggle:true)
    precondition(b.selection == [2,3])
    b.openCell(.status)
    precondition(b.cellMenu == nil && b.notification.contains("阶段"))
    for key in ["chain","fillDown","durationDelta"] {
        controller.command(key)
        precondition(b.notification.contains("阶段") && controller.plan == stage && controller.past.isEmpty)
    }
    b.select(2,.title)
    inspectPanel("phase-date-sources") { panel in
        let rows = panel.subviews.compactMap { $0 as? DataGrid }.first!.values
        precondition(rows.map { $0[0] } == ["1","3","4","5","6"])
    }
    controller.command("inspectDates")
    inspectPanel("phase-impact",accept:true) { panel in
        let task = panel.subviews.compactMap { $0 as? NSPopUpButton }.first!
        precondition(task.itemTitles.count == 5 && task.titleOfSelectedItem?.hasSuffix("装配首件") == true)
        task.selectItem(at:2); panel.clicked(task)
        let inputs = panel.subviews.compactMap { $0 as? NSTextField }.filter(\.isEditable)
        precondition(task.titleOfSelectedItem?.hasSuffix("检查") == true && inputs[2].stringValue == "3FS")
        inputs[0].stringValue = "3"; panel.textChanged?()
        precondition(panel.ok.isEnabled)
    }
    controller.command("impact")
    precondition(b.selected == 4 && b.plan.tasks[3].duration == 3 && b.plan.tasks[1] == stage.tasks[1])
    controller.command("undo"); b.endFeedback()
    precondition(controller.plan == stage && controller.past.isEmpty)
    b.select(2)
    func startSlide(_ start:Point,_ count:Int) -> Point {
        let target = Point(x:start.x+CGFloat(count)*b.unit,y:start.y)
        b.mouseDown(with:mouse(.leftMouseDown,start))
        b.mouseDragged(with:mouse(.leftMouseDragged,target))
        return target
    }
    func lastSlide(_ target:Point) {
        b.mouseUp(with:mouse(.leftMouseUp,target))
        b.endFeedback()
    }
    func dissolve(_ row:Int,chart:Bool) {
        let point = Point(x:chart ? b.split+45:120,y:b.y(row)+b.rowH/2)
        let menu = controller.actionMenu("phase",point:point)
        precondition(menu.item(withTitle:"删除任务") == nil)
        (menu.item(withTitle:"解散阶段") as! Choice).run()
        b.endFeedback()
    }

    // Resize a leaf. The phase must change before release, including every named ancestor.
    let child = b.barRect(stage.tasks[2],b.indices[3]!)
    let earlier = startSlide(b.dateHandle(child,end:false),-1)
    precondition(b.childSummaries[2]?.start == day+1 && b.projectedGroups[GroupKey(first:2,depth:0)]?.span.start == day+1)
    precondition(b.projectedSchedule?.dates[3]?.end==day+3 && controller.plan == stage)
    lastSlide(earlier)
    precondition(b.childSummaries[2]?.start==day+1 && controller.plan.tasks[2].duration==3 && controller.past.count==1)
    controller.command("undo"); b.endFeedback()
    let last = b.barRect(stage.tasks[3],b.indices[4]!)
    let later = startSlide(b.dateHandle(last,end:true),1)
    precondition(b.childSummaries[2]?.end==day+8 && b.projectedSchedule?.dates[6]?.start==day+9)
    lastSlide(later)
    precondition(b.childSummaries[2]?.end==day+8 && controller.plan.tasks[3].duration==3)
    controller.command("undo"); b.endFeedback()

    // Drag the phase's start, keeping child durations, the dependency gap and the unscheduled child.
    let track = b.phaseRect(first,parent)
    let move = startSlide(Point(x:track.minX,y:track.midY),1)
    guard case .phase = b.drag else { fatalError("phase grip must win over the old bar") }
    precondition(b.childSummaries[2]?.span == Span(start:day+3,end:day+8))
    precondition(b.projected[3]?.start==day+3 && b.projected[4]?.start==day+7 && b.projected[6]?.start==day+9)
    precondition(b.projected[2] == nil && b.projected[5] == nil && controller.plan == stage)
    precondition(b.traceSpan == b.childSummaries[2]?.span && b.traceSpan == b.displayedSchedule.dates[2] && b.traceSpan != b.schedule.dates[2])
    try snapshot("phase-moving")
    lastSlide(move)
    precondition(controller.plan.tasks[1] == stage.tasks[1] && controller.plan.tasks[4] == stage.tasks[4])
    precondition(controller.plan.tasks.map(\.duration)==stage.tasks.map(\.duration) && controller.plan.tasks[3].start == nil)
    precondition(controller.past.count==1 && b.childSummaries[2]?.span == Span(start:day+3,end:day+8))
    let saved = try readPlan(Data(contentsOf:controller.url!))
    precondition(saved == controller.plan)
    controller.command("undo"); b.endFeedback()
    precondition(controller.plan == stage && b.childSummaries[2]?.span == first)
    b.folded.insert(2); b.refreshDisclosure()
    let center = Point(x:track.midX,y:track.midY)
    let cancel = startSlide(center,1)
    precondition(b.indices[3] == nil && b.childSummaries[2]?.start==day+3)
    b.cancelOperation(nil)
    lastSlide(cancel)
    precondition(b.drag == nil && b.projected.isEmpty && controller.plan==stage && controller.past.isEmpty)
    lastSlide(startSlide(center,1))
    precondition(b.folded.contains(2) && b.childSummaries[2]?.start==day+3)
    controller.command("undo"); b.endFeedback()
    dissolve(parent,chart:true)
    precondition(b.childSummaries[2]==nil && b.indices[3] != nil && controller.plan.tasks[1] == stage.tasks[1])
    precondition(controller.plan.tasks.allSatisfy { $0.parentId == nil } && controller.plan.tasks[3].pred=="3FS")
    controller.command("undo"); b.endFeedback()
    precondition(controller.plan == stage && b.folded.contains(2))
    let key = GroupKey(first:2,depth:1)
    b.collapsed.insert(key); b.refreshDisclosure()
    let namedBar = b.phaseRect(first,group)
    lastSlide(startSlide(Point(x:namedBar.midX,y:namedBar.midY),1))
    precondition(b.phaseAt(group)?.span?.start == day+3 && b.indices[2]==nil)
    controller.command("undo"); b.endFeedback()
    dissolve(group,chart:false)
    precondition(controller.plan.tasks[1].phase=="试制" && b.indices[2] != nil && b.folded.contains(2))
    precondition(controller.plan.tasks[2].parentId==2 && controller.past.count==1)
    controller.command("undo"); b.endFeedback()
    precondition(controller.plan==stage && b.collapsed.contains(key))
    print("Phase gestures: child edges, one summary bar, folded group move, preview, Esc, dissolve both kinds, undo and reopen OK")
}
try controller.usePlan(initial,sample:true)
b.select(8); b.select(5,.title,toggle:true); b.select(2,.title,toggle:true)
let across = spot(10,154)
startRowDrag(spot(2),to:across)
RunLoop.main.run(until:Date().addingTimeInterval(0.39))
endRowDrag(across)
precondition(b.selectedTasks.map(\.id) == [2,5,8] && b.selectedTasks.allSatisfy { $0.parentId == 10 && $0.phase == "样机联调" })
precondition(controller.past.count == 1)
controller.command("undo")
precondition(b.selection == [2,5,8] && controller.plan == initial)
controller.command("filter/进行中")
b.select(5)
startRowDrag(spot(5),to:spot(6,120))
precondition(b.reorder == nil && b.drag == nil)
controller.command("clear")
precondition(b.selected == 5)
b.query = "6";b.refresh();precondition(Set(b.indices.keys) == [6])
b.query = "#12";b.refresh();precondition(Set(b.indices.keys) == [12])
b.clearFilter()
var stress = Plan(name:"长计划",start:initial.start)
for i in 1...1000 { try stress.change("add",fields:["title":"检查项 \(i)"]) }
try controller.usePlan(stress,sample:true)
b.select(1)
let edge = Point(x:135,y:b.body+b.bodyH-2)
startRowDrag(spot(1),to:edge)
precondition(b.reorder?.crossedRow == true)
// AppKit timers may be coalesced while the test window is in the background.
func waitForEdgeScroll() {
    let deadline = ProcessInfo.processInfo.systemUptime+1.5
    while b.scrollY<=30 && ProcessInfo.processInfo.systemUptime<deadline {
        RunLoop.main.run(until:Date().addingTimeInterval(0.02))
    }
    precondition(b.scrollY>30 && b.reorder != nil,"Dragging at the bottom should scroll the view")
}
waitForEdgeScroll()
precondition(controller.plan==stress && controller.url==nil)
b.cancelOperation(nil);endRowDrag(edge)
precondition(b.scrollY == 0 && controller.plan == stress && b.reorder == nil && controller.past.isEmpty)
let outside = Point(x:-18,y:b.body-30)
startRowDrag(spot(1),to:outside);endRowDrag(outside)
precondition(controller.plan == stress && controller.url == nil)
print("Native 2.1 outline OK: dwell, gap, folded descendants, undo/redo, persisted folding, row references and return, shortcuts, filtered selection, edge autoscroll and cancel")


// Exercise mouse routing in an ordered AppKit window without taking focus from the user.
final class RoutingPanel:NSPanel {
    #if APLUS_BACKGROUND_TESTS
    // Give AppKit the local key state it needs to accept the first drag.
    // The panel itself must never acquire the user's keyboard focus.
    override var isKeyWindow:Bool { isVisible }
    override var canBecomeKey:Bool { false }
    #endif
    func routeEvents(to board:Board) {
        orderBack(nil)
        #if !APLUS_BACKGROUND_TESTS
        makeKey()
        #endif
        makeFirstResponder(board)
    }
}
let routed = RoutingPanel(contentRect:Rect(x:0,y:0,width:1010,height:570),styleMask:[.nonactivatingPanel,.titled],backing:.buffered,defer:false)
#if APLUS_BACKGROUND_TESTS
routed.prepareForBackgroundTest()
#endif
window.contentView = nil
controller.window = routed
routed.contentView = b
routed.routeEvents(to:b)
routed.displayIfNeeded()
RunLoop.main.run(until:Date().addingTimeInterval(0.05))
precondition(routed.isVisible && routed.firstResponder === b && b.window === routed)
#if APLUS_BACKGROUND_TESTS
precondition(!routed.canBecomeKey && routed.ignoresMouseEvents && routed.alphaValue==0)
#else
precondition(routed.isKeyWindow)
#endif
func route(_ type:NSEvent.EventType,_ point:Point) {
    routed.sendEvent(mouse(type,point))
}
func slide(_ bar:PlanScroller,toEnd:Bool = true) {
    precondition(!bar.isHidden && bar.isEnabled)
    let grab = bar.convert(Point(x:bar.thumb.midX,y:bar.thumb.midY),to:b)
    let end = bar.vertical ? Point(x:grab.x,y:toEnd ? bar.frame.maxY-1 : bar.frame.minY+1)
                           : Point(x:toEnd ? bar.frame.maxX-1 : bar.frame.minX+1,y:grab.y)
    route(.leftMouseDown,grab)
    route(.leftMouseDragged,end)
    route(.leftMouseUp,end)
}
try controller.usePlan(long,sample:true)
let dividerGrab = Point(x:b.split,y:b.top+17),dividerEnd = Point(x:365,y:b.top+17)
route(.leftMouseDown,dividerGrab)
precondition(b.drag != nil,"Divider not grabbed in \(b.bounds) using \(dividerGrab), key=\(routed.isKeyWindow), gantt=\(b.gantt)")
route(.leftMouseDragged,dividerEnd)
route(.leftMouseUp,dividerEnd)
b.layoutSubtreeIfNeeded()
precondition(b.split < 380 && b.maxX > 150,"Divider \(b.split), overflow \(b.maxX)")
for density in Density.allCases {
    controller.command("density/"+density.rawValue)
    controller.command("scale/day")
    b.layoutSubtreeIfNeeded()
    for mode in [1,2] {
        controller.setTheme(mode)
        routed.displayIfNeeded()
        slide(b.horizontal)
        precondition(b.scrollX == b.maxX && b.colX(.title) == b.width(.id) && b.colAt(b.split-8) == .progress)
        slide(b.chartHorizontal)
        precondition(b.scrollX == b.maxX && b.chartScroll == b.maxChart && b.maxChart > 0)
        slide(b.vertical)
        precondition(b.scrollY == b.maxY && b.y(b.indices[108]!) < b.body+b.bodyH)
        if density == .compact && mode == 2 { try capture(b,"window-narrow-dark") }
        slide(b.vertical,toEnd:false);slide(b.chartHorizontal,toEnd:false);slide(b.horizontal,toEnd:false)
        precondition(b.scrollY == 0 && b.scrollX == 0 && b.chartScroll == 0)
    }
}
controller.setTheme(1)
try controller.usePlan(moved,sample:true)
b.select(8); b.select(6,.title,toggle:true)
controller.command("after")
precondition(b.editingID == 19 && controller.plan.tasks[8].id == 19 && controller.plan.tasks[8].parentId == nil)
let markedField = b.editor!, marked = markedField.currentEditor() as! NSTextView
marked.setMarkedText("拼音",selectedRange:NSRange(location:1,length:0),replacementRange:marked.selectedRange())
precondition(marked.hasMarkedText() && !b.control(markedField,textView:marked,doCommandBy:#selector(NSResponder.insertNewline(_:))))
precondition(b.editingID == 19 && controller.past.isEmpty)
marked.unmarkText()
b.finishEdit(cancel:true)
precondition(controller.plan == moved && b.selection == [8,6])
controller.command("insert")
returnInDraft("临时新增")
precondition(b.editor != nil && b.editor!.stringValue.isEmpty)
controller.command("undo")
precondition(controller.plan == moved && b.editor == nil && b.selection == [8,6])
b.select(6,.pred); b.select(7,.pred,extend:true)
inspectPanel("bulk-predecessors") { form in
    let fields = form.subviews.compactMap { $0 as? NSTextField }
    let value = fields.first { $0.isEditable }!
    value.stringValue = "6FS, 1SS+1"
    form.textChanged?()
    precondition(fields.contains { $0.stringValue.contains("6 · 首版样机装配") && $0.stringValue.contains("1 · 确认采集场景与指标") })
}
controller.command("edit")
b.select(6);controller.command("after")
precondition(controller.plan.tasks[7].parentId == 8 && b.editor!.frame.minX > b.colX(.title)+18)
let hardware = b.rows.compactMap { row -> Group? in
    guard case .group(let g) = row,g.name == "硬件与结构" else { return nil }
    return g
}.first!
precondition(hardware.count == 4 && hardware.workdays == 6 && hardware.progress == 48)
try capture(b,"insert-child")
b.finishEdit(cancel:true)
let treeDoc = PDFDocument(data:try exportData(moved,format:"pdf"))!
let treeText = treeDoc.string!.filter { !$0.isWhitespace }
precondition(treeText.contains("序号") && treeText.contains("APlusProject"))
precondition(treeText.contains("6首版样机装配6天2026-12-072026-12-1457%"))
precondition(treeText.contains("2026-12-146FF0%") && !treeText.contains("5FS,7FS,8FS"))
let dissolvedTree = try moved.dissolvingPhase(first:8,depth:nil,schedule:Schedule(moved))
let dissolvedDoc = PDFDocument(data:try exportData(dissolvedTree,format:"pdf"))!
let dissolvedText = dissolvedDoc.string!.filter { !$0.isWhitespace }
precondition(dissolvedText.contains("6首版样机装配周航2天") && dissolvedText.contains("5FS,7FS,8FS"))
try controller.usePlan(stress,sample:true)
try controller.saveDocument(to:Library.draftFile(),copy:false)
b.select(2);b.select(4,.title,toggle:true);controller.rememberSession()
let oldRecoveryBytes = try Data(contentsOf:Recovery.location)
let originFile = controller.url!, priorCount = try Library().revisions(originFile).count
let backAtOrigin = spot(2,128)
route(.leftMouseDown,spot(2,9))
route(.leftMouseDragged,spot(7,128))
route(.leftMouseDragged,backAtOrigin)
route(.leftMouseUp,backAtOrigin)
precondition(controller.plan == stress && controller.past.isEmpty)
let atEdge = Point(x:141,y:b.body+b.bodyH-4)
route(.leftMouseDown,spot(4,9))
route(.leftMouseDragged,atEdge)
waitForEdgeScroll()
controller.rememberSession()
let noChange = try Data(contentsOf:Recovery.location)
precondition(noChange == oldRecoveryBytes)
let firstVisible = b.rowAt(b.body)+1
let dock = spot(firstVisible+5,130,0)
route(.leftMouseDragged,dock)
route(.leftMouseUp,dock)
let afterCount = try Library().revisions(originFile).count
precondition(afterCount == priorCount+1 && b.selection == [2,4] && b.selectedTasks.map(\.id) == [2,4])
precondition(b.numbers.row(2) == firstVisible+3 && b.numbers.row(4) == firstVisible+4)
controller.command("undo")
precondition(b.scrollY == 0 && b.selection == [2,4] && controller.plan == stress)
controller.command("redo")
precondition(b.scrollY > 30 && b.selection == [2,4])
routed.orderOut(nil)
print("Native window OK: three densities, two themes, three scrollbars, IME, subtree insertion, PDF row references, 1,000-row move/undo, no intermediate writes")


// 2.2. A complete trial can be discarded without a byte or revision being written.
try controller.usePlan(initial,sample:true)
try controller.saveDocument(to:Library.draftFile(),copy:false)
let trialFile = controller.url!
let trialOriginal = try Data(contentsOf:trialFile)
let trialCountBefore = try Library().revisions(trialFile).count
b.select(5)
controller.command("trial")
precondition(controller.trial != nil)
precondition(controller.change("update",id:5,fields:["duration":"8"]))
precondition(controller.change("update",id:6,fields:["duration":"9"]))
controller.command("undo")
controller.command("redo")
controller.rememberSession()
let unchangedFile = try Data(contentsOf:trialFile)
let noTrialHistory = try Library().revisions(trialFile).count
precondition(unchangedFile == trialOriginal && trialCountBefore == noTrialHistory)
try capture(b,"trial")
precondition(controller.endTrial(adopt:false) && controller.plan == initial && b.selected == 5)
controller.beginTrial()
precondition(controller.change("update",id:5,fields:["duration":"8"]))
precondition(controller.change("update",id:6,fields:["duration":"9"]))
precondition(controller.endTrial(adopt:true))
let trialAfter = try Library().revisions(trialFile)
precondition(trialAfter.count == trialCountBefore+1 && trialAfter.first!.source == "采用试排")
controller.command("undo")
precondition(controller.plan == initial)
let zoomBefore = b.unit
let focusX = b.split+b.chartWidth * 0.4
let focusDate = b.axisDay(at:focusX)
b.magnify(at:focusX,by:0.8)
precondition(b.unit>zoomBefore && b.axisDay(at:focusX) == focusDate)
let fittedState = b.workspace
let previousZoom = b.zoom
b.fitSelected(); precondition(b.fitOrigin != nil)
b.fitSelected(); precondition(b.zoom == previousZoom && b.workspace == fittedState)
let day5 = b.schedule.dates[5]!.start
b.showLens(.dates(Span(start:day5,end:day5)))
precondition(b.indices[5] != nil && b.indices[6] != nil && b.indices[1] == nil)
b.cancelOperation(nil)
precondition(b.workspace == fittedState)
controller.command("fit")
b.select(2); controller.command("insertHere")
precondition(b.draftBase != nil && b.plan.tasks[1].id == 19)
b.editor!.stringValue = "联调 3天 @小陈"; b.updateEntry(b.editor!.stringValue,id:19)
precondition(b.hints.count == 1)
b.acceptHint(0)
precondition(b.plan.tasks[1].title == "联调" && b.plan.tasks[1].owner == "小陈" && b.plan.tasks[1].duration == 3)
controller.command("undo")
b.select(5,.pred); b.beginEdit("外壳")
precondition(b.hints.count == 1)
b.acceptHint(0)
precondition(b.editor?.stringValue == "#6FS")
b.finishEdit(cancel:true)
b.select(1,.pred); b.beginEdit("8")
precondition(!b.cycleEdges.isEmpty && !b.finishEdit() && b.editor != nil)
try capture(b,"cycle")
b.finishEdit(cancel:true)
precondition(b.cycleEdges.isEmpty)
for relation in Relation.allCases {
    b.beginEdit("8"+relation.rawValue)
    precondition(b.cycleEdges[1] == Link(id:8,type:relation,lag:0))
    precondition(b.cycleEdges.count == 5 && !b.finishEdit())
    b.finishEdit(cancel:true)
}
b.select(5,.owner); b.beginEdit("cj")
precondition(b.hints.contains { $0.fields["owner"] == "陈嘉" })
b.finishEdit(cancel:true)
b.select(5,.start); b.beginEdit("+2天")
precondition(!b.hints.isEmpty && b.projectedSchedule?.dates[5]?.start == day5+2)
b.finishEdit(cancel:true)
precondition(controller.plan == initial)
print("Native 2.2 trial, adoption, no intermediate writes, zoom, date lens, quick entry, pinyin, cycles and search OK")


let historyBefore = try Library().cellRecords(CellKey(id:6,column:.duration),file:trialFile)
precondition(historyBefore.count>=3)
let changes22 = try Library().deliveryRecords(trialFile)
precondition(changes22.contains { $0.version.source=="采用试排" && $0.after>$0.before })
precondition(controller.change("update",id:6,fields:["owner":"陆明"]))
b.select(6,.duration)
inspectPanel("cell-restore",accept:true) { panel in
    let grids = panel.subviews.compactMap { $0 as? DataGrid }
    let row = grids[0].values.firstIndex { $0.last == "9" }!
    grids[0].table.selectRowIndexes(IndexSet(integer:row),byExtendingSelection:false)
    precondition(!grids[1].values.isEmpty && panel.ok.isEnabled)
}
controller.command("cellHistory")
precondition(b.plan.tasks[5].owner=="陆明" && b.plan.tasks[5].duration == 9)
controller.command("undo")
precondition(b.plan.tasks[5].duration == 6 && b.plan.tasks[5].owner=="陆明")
controller.command("undo")
inspectPanel("delivery-history") { panel in
    let grids = panel.subviews.compactMap { $0 as? DataGrid }
    precondition(!grids[0].values.isEmpty && !grids[1].values.isEmpty)
}
controller.command("deliveryHistory")
inspectPanel("meeting",accept:true) { panel in
    precondition(panel.subviews.compactMap { $0 as? DataGrid }[0].values.isEmpty)
}
controller.command("meeting")
let checkpoint = try Library().revisions(trialFile).first
precondition(checkpoint?.source == "周会")
inspectPanel("deadline") { panel in
    precondition(panel.subviews.compactMap { $0 as? DataGrid }[0].values.count == 18)
}
controller.command("deadline")
inspectPanel("compression") { panel in
    precondition(!panel.subviews.compactMap { $0 as? DataGrid }[0].values.isEmpty)
}
controller.command("compress")
inspectPanel("work-today") { panel in
    let mode = panel.subviews.compactMap { $0 as? NSPopUpButton }[0]
    for i in 1...3 { mode.selectItem(at:i); panel.clicked(mode) }
}
controller.command("work")
inspectPanel("overlap") { panel in
    precondition(panel.subviews.compactMap { $0 as? DataGrid }[0].values.count>0)
}
controller.command("overlaps")
precondition(controller.change("update",id:5,fields:["remaining":"8","asof":"2026-12-10"]))
precondition(b.schedule.forecast[5] != nil && b.schedule.forecast[8] != nil && b.schedule.forecastEnd > b.schedule.end)
inspectPanel("forecast") { panel in
    precondition(panel.subviews.compactMap { $0 as? DataGrid }[0].values.count>1)
}
controller.command("execution")
controller.command("undo")
inspectPanel("paste-outline",accept:true) { panel in
    precondition(panel.subviews.compactMap { $0 as? DataGrid }[0].values.count==3)
}
b.select(5); b.pasteOutline("工艺\n  复检\n  放行")
precondition(b.plan.tasks[6].parentId==19 && b.plan.tasks[7].parentId==19)
controller.command("undo")
precondition(b.plan == initial)
print("Native 2.2 history, one-cell recovery, meeting checkpoint, deadline, compression, overlaps and forecast OK")


let windowCount22 = controller.projectWindows.count
let peer22 = controller.spawnWindow()
precondition(peer22.showingHome && controller.projectWindows.count==windowCount22+1)
precondition(controller.applicationDockMenu(app)?.items.first?.title=="新建窗口")
var nextProject = initial
nextProject.name = "第二个项目"; nextProject.start = initial.start+16
try peer22.usePlan(nextProject)
try peer22.saveDocument(to:Library.draftFile(),copy:false)
peer22.window.setContentSize(NSSize(width:700,height:620))
peer22.board.layoutSubtreeIfNeeded()
let secondFile = peer22.url!
precondition(peer22.recoveryLocation != controller.recoveryLocation)
let firstRecovery22 = try Data(contentsOf:controller.recoveryLocation)
let secondRecovery22 = try Data(contentsOf:peer22.recoveryLocation)
precondition(firstRecovery22 != secondRecovery22 && controller.openProjectWindow(secondFile) === peer22)
b.select(9); peer22.board.select(14)
inspectPanel("milestone-alignment",accept:true) { panel in
    let menus = panel.subviews.compactMap { $0 as? NSPopUpButton }
    precondition(menus[0].titleOfSelectedItem!.contains("样机点亮"))
    precondition(menus[2].titleOfSelectedItem!.contains("冻结试产版本"))
}
controller.command("align")
precondition(b.zeroDay==b.schedule.dates[9]?.end && peer22.board.zeroDay==peer22.schedule.dates[14]?.end)
precondition(peer22.plan==nextProject && controller.plan==initial)
try capture(peer22.board,"narrow")
let portfolio22 = MilestoneTimeline([MilestoneProject(controller.plan,controller.schedule,file:trialFile,window:controller),
    MilestoneProject(peer22.plan,peer22.schedule,file:secondFile,window:peer22)],width:885)
try capture(portfolio22,"portfolio")
precondition(portfolio22.bounds.height>130)
controller.command("fit");peer22.command("fit")
let sharedBefore22 = try Data(contentsOf:trialFile)
b.localLayout = "本机表格"
controller.command("table")
let beforeAlign22 = try Data(contentsOf:trialFile)
let originalView22 = b.workspace
let otherView22 = peer22.board.workspace
b.fitSelected()
precondition(b.gantt && b.fitOrigin != nil)
b.fitSelected()
precondition(!b.gantt && b.workspace == originalView22)
inspectPanel("alignment-from-table",accept:true) { _ in }
controller.command("align")
precondition(b.gantt && b.zeroDay != nil && b.prefs.view == .table)
controller.command("fit"); peer22.command("fit")
let afterAlign22 = try Data(contentsOf:trialFile)
precondition(!b.gantt && b.workspace == originalView22 && beforeAlign22==afterAlign22)
precondition(peer22.board.workspace==otherView22 && sharedBefore22==afterAlign22)
controller.chooseLayout(nil)
precondition(b.gantt && b.plan == initial)
let group22 = try TaskPackage(b.schedule.outline,ids:[1,2,3,4],name:"准备",template:false)
peer22.board.receiveGroup(try encoder.encode(group22),at:880)
precondition(peer22.plan.tasks.count==22 && peer22.plan.tasks.last!.pred=="20FF, 21FF")
precondition(controller.plan == initial && peer22.past.count == 1)
peer22.command("undo")
precondition(nextProject==peer22.plan)
var reportLayout22 = PlanLayout()
reportLayout22.columns = [.id,.title,.actual,.remaining,.progress]
let layoutBytes22 = try Data(contentsOf:secondFile)
peer22.preferences.set(["周会":try encoder.encode(reportLayout22)],forKey:"namedLayouts")
peer22.chooseLayout("周会")
peer22.command("density/relaxed")
let layoutAfter22 = try Data(contentsOf:secondFile)
precondition(layoutBytes22 == layoutAfter22 && peer22.board.prefs.density == .relaxed && peer22.plan.layout == nextProject.layout)
precondition(peer22.change("update",id:2,fields:["owner":"二号窗口"]))
precondition(peer22.board.columns == reportLayout22.columns && b.plan.tasks[1].owner != "二号窗口")
peer22.chooseLayout(nil)
precondition(peer22.board.prefs == (peer22.plan.layout ?? PlanLayout()))
peer22.window.performClose(nil)
precondition(!peer22.ready && controller.projectWindows.count == windowCount22)
precondition(!FileManager.default.fileExists(atPath:peer22.recoveryLocation.path))
print("Native 2.2 Dock, independent windows & recoveries, copying, milestone alignment, local layouts and overview OK")


var confidential = initial
confidential.tasks[0].owner = "测试私密姓名张明"
confidential.tasks[1].note = "不可导出的内部备注"
confidential.baseline = try Baseline(confidential,name:"内部专用基线")
let cleanExport = PDFDocument(data:try exportData(confidential,format:"pdf",external:true))!
let publicText = cleanExport.string!.filter { !$0.isWhitespace }
precondition(!publicText.contains("测试私密") && !publicText.contains("内部") && !publicText.contains("责任人"))
let page22 = PDFDocument(data:try confidential.briefPDF())!
precondition(page22.pageCount == 1 && page22.string!.filter { !$0.isWhitespace }.contains("首批交付"))
try confidential.briefPDF().write(to:temporary.appendingPathComponent("milestones.pdf"))
try controller.usePlan(confidential,sample:true)
b.select(1); b.select(5,.title,toggle:true); b.select(9,.title,toggle:true)
let picture22 = try b.selectionPNG()
let png22 = NSBitmapImageRep(data:picture22)!
precondition(png22.pixelsWide >= 1116 && png22.pixelsHigh >= 287)
try picture22.write(to:temporary.appendingPathComponent("handoff.png"))
let scene22 = b.workspace
controller.command("present")
precondition(b.presentation != nil)
b.presentation!.mouseDown(with:mouse(.leftMouseDown,Point(x:100,y:230)))
b.presentation!.mouseDragged(with:mouse(.leftMouseDragged,Point(x:166,y:214)))
precondition(b.presentation!.strokes.first?.points.count==2)
controller.command("insert")
precondition(b.draftBase == nil && b.plan == confidential)
controller.command("undo")
precondition(b.presentation!.strokes.isEmpty && controller.past.isEmpty)
controller.command("present")
precondition(b.presentation == nil && b.workspace == scene22 && controller.plan==confidential)
inspectPanel("external") { panel in
    let type = panel.subviews.compactMap { $0 as? NSPopUpButton }[0]
    type.selectItem(at:1); panel.clicked(type)
    let rows = panel.subviews.compactMap { $0 as? DataGrid }[0].values
    precondition(rows.count==18 && !rows.flatMap { $0 }.joined().contains("私密"))
}
controller.command("external")
print("Native 2.2 one-page briefing, redacted preview, PDF text, PNG selection, read-only presentation and exit OK")


try controller.usePlan(initial,sample:true)
try controller.saveDocument(to:Library.draftFile(),copy:false)
let fileAI = controller.url!, originalAI = controller.original!
let countAI = try Library().revisions(fileAI).count
b.select(5); b.select(6,.title,extend:true)
let scope22 = try ProposalScope(ids:b.selection,columns:["duration","title"],allowInsert:false,outline:b.numbers)
let changesAI = try JSONSerialization.data(withJSONObject:[
    ["name":"调整任务五","operations":[["op":"update","id":5,"duration":12]]],
    ["name":"修改标题","operations":[["op":"update","id":6,"title":"外壳新打样"]]]
])
let offer22 = try Proposal(data:changesAI,plan:b.plan,scope:scope22)
let priorWorkspace22 = b.workspace
try b.showReview(offer22)
precondition(b.review!.cells[CellKey(id:5,column:.duration)]?.direct == true)
precondition(b.review!.cells[CellKey(id:8,column:.end)]?.direct == false)
precondition(b.plan.tasks[4].duration==12 && controller.plan==initial)
controller.command("insert")
precondition(b.draftBase==nil && controller.past.isEmpty)
controller.command("reviewOnly")
precondition(b.indices[1]==nil && b.indices[5] != nil && b.indices[8] != nil)
b.notification = ""
try capture(b,"ai-review")
let noAI = try Data(contentsOf:fileAI)
precondition(noAI==originalAI)
controller.command("reviewCancel")
precondition(controller.plan==initial && priorWorkspace22==b.workspace)
precondition(b.replayLegend.marks.isEmpty)
try b.showReview(offer22)
try b.review!.setGroups([0]); b.refreshReview()
precondition(controller.plan==initial && b.plan.tasks[5].title==initial.tasks[5].title)
controller.command("reviewAdopt")
let afterAI = try Library().revisions(fileAI).count
precondition(afterAI == countAI+1 && controller.plan.tasks[4].duration==12 && controller.plan.tasks[5].title==initial.tasks[5].title)
precondition(b.displayedMarks[5] == .edit && b.displayedMarks[8] == .cascade && b.displayedMarks[6] != .edit)
controller.command("undo")
precondition(controller.plan==initial)
print("Native 2.2 AI review, computed vs direct cells, filter, cancellation, partial acceptance, single undo OK")


do {
    let fixture = Plan.sample(at:try Day("2026-12-14"))
    try controller.usePlan(fixture,sample:true)
    b.zoom = 44
    b.chartScroll = b.x(b.schedule.dates[11]!.start)-b.split-b.chartWidth/2
    b.clamp()
    try snapshot("gantt-join281")
    let driver = b.routes.first { $0.target == 11 && $0.critical }!
    let arrow = driver.points.last!
    let handle = Point(x:arrow.x-6,y:arrow.y)
    b.mouseMoved(with:mouse(.mouseMoved,handle))
    precondition(b.hoveredRoute == nil)
    var hit = arrow
    for (start,end) in zip(driver.points,driver.points.dropFirst()) {
        let middle = Point(x:(start.x+end.x)/2,y:(start.y+end.y)/2)
        b.mouseMoved(with:mouse(.mouseMoved,middle))
        if b.hoveredRoute?.same(as:driver)==true && b.sharedRoutes(driver,at:middle).count == 1 { hit = middle; break }
    }
    b.mouseMoved(with:mouse(.mouseMoved,hit))
    precondition(b.hoveredRoute?.link.id==9)
    click(hit)
    precondition(b.pickedLine?.same(as:driver)==true && controller.plan==fixture)
    var openedDriver = false
    inspectPanel("gantt-join-click281") { panel in
        openedDriver = panel.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("样机点亮") && $0.stringValue.contains("六目同步标定") }
    }
    click(hit,2)
    precondition(openedDriver && controller.plan==fixture)
    let multi = b.routes.first { $0.target == 8 && $0.link.id == 6 }!
    b.chooseLine(multi,point:multi.points[1],edit:false)
    b.refresh()
    precondition(b.pickedLine?.same(as:multi) == true)
    controller.command("delete")
    precondition(b.plan.tasks[7].links.map(\.id)==[5,7] && b.plan.tasks.count == fixture.tasks.count)
    controller.command("undo"); b.endFeedback()
    precondition(b.plan == fixture)
    print("2.8.1: handles win at the endpoint, single-click selects and double-click edits the critical relation OK")
}
var gestures22 = Plan(name:"交互验证",start:try Day("2026-12-14"),calendar:WorkCalendar(preset:"none"))
try gestures22.change("add",fields:["title":"装配","duration":"3","progress":"25","owner":"许明"])
try gestures22.change("add",fields:["title":"复检","duration":"2","owner":"许明"])
try gestures22.change("add",fields:["title":"入库","duration":"2","pred":"1FS+2"])
try gestures22.change("add",fields:["title":"交付","duration":"0","pred":"3FF"])
try controller.usePlan(gestures22,sample:true)
try controller.saveDocument(to:Library.draftFile(),copy:false)
routed.routeEvents(to:b)
b.layoutSubtreeIfNeeded()
func drag22(_ start:Point,_ end:Point) {
    b.mouseDown(with:mouse(.leftMouseDown,start))
    b.mouseDragged(with:mouse(.leftMouseDragged,end))
    b.mouseUp(with:mouse(.leftMouseUp,end))
}
func rect22(_ id:Int) -> Rect { b.barRect(b.plan.tasks[b.schedule.outline.index[id]!],b.indices[id]!) }
b.select(3)
let held22 = b.workspace
b.holdSpace()
RunLoop.main.run(until:Date().addingTimeInterval(0.33))
precondition(b.lit==[1,3,4])
try capture(b,"lit")
b.releaseSpace()
precondition(b.workspace==held22 && b.lit==nil)
let header22 = b.top+12
drag22(Point(x:b.x(gestures22.start)+1,y:header22),Point(x:b.x(gestures22.start+1)+3,y:header22))
precondition(Set(b.indices.keys)==[1,2])
b.cancelOperation(nil)
precondition(b.workspace==held22)
let newY = b.y(4)+b.rowH/2
drag22(Point(x:b.x(gestures22.start+1)+1,y:newY),Point(x:b.x(gestures22.start+4)+2,y:newY))
precondition(b.editor != nil && b.plan.tasks.last!.duration==4)
b.finishEdit(cancel:true)
precondition(controller.plan==gestures22 && controller.past.isEmpty)
b.select(1);try snapshot("gesture-bars")
let bar22 = rect22(1)
let progress22 = b.progressHandle(bar22,25)
drag22(progress22,Point(x:bar22.minX+bar22.width*0.75,y:progress22.y))
precondition(b.plan.tasks[0].progress==75 && b.plan.tasks[0].duration==3)
controller.command("undo")
do {
    b.endFeedback()
    let zoom = b.zoom
    for unit:CGFloat in [1,4,12,34] {
        b.zoom = unit; b.chartScroll = 0; b.clamp()
        let r = rect22(1)
        precondition(b.linkHandle(r,end:false).x-6 > b.split+4)
        for end in [false,true] {
            let grip = b.dateHandle(r,end:end), dot = b.linkHandle(r,end:end)
            guard case let .bar(1,_,part,_) = b.handle(at:grip,task:b.plan.tasks[0],rect:r),
                  case let .link(1,finish) = b.handle(at:dot,task:b.plan.tasks[0],rect:r) else { preconditionFailure() }
            precondition(part == (end ? .end:.start) && finish == end && abs(dot.x-grip.x)>11)
            precondition(b.marker(at:grip)?.title.hasPrefix(part.rawValue) == true)
            precondition(b.marker(at:dot)?.title.hasSuffix("连接点") == true)
        }
        precondition(b.handle(at:Point(x:r.midX,y:r.midY),task:b.plan.tasks[0],rect:r) == nil)
        let diamond = rect22(4)
        precondition(b.handle(at:Point(x:diamond.midX,y:diamond.midY),task:b.plan.tasks[3],rect:diamond) == nil)
    }
    b.zoom = zoom; b.clamp()
    for (id,action) in [(1,Board.BarAction.start),(1,.end),(1,.move),(3,.start)] {
        b.select(id); b.endFeedback()
        let r = rect22(id), before = b.schedule.dates[id]!
        let down = action == .move ? Point(x:r.midX,y:r.midY):b.dateHandle(r,end:action == .end)
        let up = Point(x:down.x+b.unit,y:down.y)
        b.mouseDown(with:mouse(.leftMouseDown,down))
        b.mouseDragged(with:mouse(.leftMouseDragged,up))
        let preview = b.projectedSchedule?.dates[id]
        b.mouseUp(with:mouse(.leftMouseUp,up))
        let after = b.schedule.dates[id]!
        precondition(after.start == before.start+(action == .end ? 0:1) && after.end == before.end+(action == .start ? 0:1))
        precondition(preview?.start == after.start && preview?.end == after.end)
        if id == 3 { precondition(b.plan.tasks[2].pred=="1FS+3" && b.plan.tasks[2].duration==1) }
        controller.command("undo")
        precondition(controller.plan == gestures22)
    }
    b.endFeedback(); b.select(1)
    let down = b.dateHandle(rect22(1),end:false)
    b.mouseDown(with:mouse(.leftMouseDown,down))
    b.mouseDragged(with:mouse(.leftMouseDragged,Point(x:down.x+b.unit,y:down.y)))
    b.cancelOperation(nil)
    b.mouseUp(with:mouse(.leftMouseUp,down))
    precondition(controller.plan == gestures22 && b.traceDay == nil && b.drag == nil && b.projectedSchedule == nil)
    for accept in [false,true] {
        b.select(3)
        let left = b.dateHandle(rect22(3),end:false)
        let end = b.schedule.dates[3]!.end
        inspectPanel("drag-start-sunday",accept:accept) { panel in
            precondition(panel.ok.isEnabled && panel.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("2026-12-20") })
        }
        drag22(left,Point(x:left.x-b.unit,y:left.y))
        if accept {
            precondition(b.plan.tasks[2].extraDays == [gestures22.start+6] && b.schedule.dates[3]?.start == gestures22.start+6)
            precondition(b.schedule.dates[3]?.end == end && b.plan.tasks[2].duration == 3)
            controller.command("undo"); b.endFeedback()
        }
        precondition(gestures22 == controller.plan)
    }
    b.select(1)
    print("2.13.9: distinct end grips and sockets, fixed opposite date, FS lag, weekend, move, undo and Esc OK")
}
for (a,bEnd,kind) in [(true,false,Relation.FS),(false,false,.SS),(true,true,.FF),(false,true,.SF)] {
    try snapshot("gesture-bars")
    let origin = b.linkHandle(rect22(1),end:a)
    let end = b.linkHandle(rect22(2),end:bEnd)
    drag22(origin,end)
    precondition(controller.plan.tasks[1].links == [Link(id:1,type:kind,lag:0)])
    controller.command("undo")
}
try snapshot("gesture-wait")
let wait22 = Point(x:b.x(gestures22.start+4)+b.unit/2,y:rect22(3).midY)
for id in [1,3] {
    let bar = rect22(id)
    let detail = b.chartDetails[id]!
    precondition(b.chartLabels[id]?.intersects(bar) == true)
    precondition(detail.maxX>=bar.minX-16 && detail.minX<=bar.maxX+16)
}
precondition(!b.onCaption(3,wait22))
inspectPanel("gap-cause") { panel in
    let rows = panel.subviews.compactMap { $0 as? DataGrid }[0].values
    precondition(rows.contains { $0.last!.contains("间隔") })
}
click(wait22)
precondition(b.traceDay==gestures22.start+4 && b.selected == 3)
b.mouseDown(with:mouse(.leftMouseDown,wait22,flags:.option))
b.mouseUp(with:mouse(.leftMouseUp,wait22,flags:.option))
RunLoop.main.run(until:Date().addingTimeInterval(0.37))
precondition(!b.showPredecessors && b.selected == 3)
let testRoute = b.routes.first(where:{ $0.target==3 })!
let p22 = testRoute.points
let spot22 = Point(x:p22[1].x,y:(p22[1].y+p22[2].y)/2)
precondition(!b.onCaption(1,spot22) && b.route(at:spot22)?.target == 3)
do {
    func press(_ code:UInt16,_ flags:NSEvent.ModifierFlags = []) {
        let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,
                                    windowNumber:routed.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code)!
        b.keyDown(with:event)
    }
    click(spot22); press(53)
    precondition(b.pickedLine == nil && controller.plan == gestures22)
    for (code,mods) in [(UInt16(51),NSEvent.ModifierFlags()),(117,[]),(51,.command),(0,[])] {
        b.select(1); b.select(3,.title,extend:true)
        click(spot22)
        precondition(b.pickedLine?.target == 3 && b.selected == nil && b.selection.isEmpty)
        if code == 0 {
            let menu = b.dependencyMenu(b.pickedLine!,at:spot22)
            (menu.item(withTitle:"解除依赖") as! Choice).run()
        } else { press(code,mods) }
        var expected = gestures22
        expected.tasks[2].links = []
        precondition(controller.plan == expected && b.pickedLine == nil && b.editor == nil && b.selected == nil)
        press(51)
        precondition(controller.plan == expected && b.editor == nil)
        controller.command("undo"); b.endFeedback()
        precondition(controller.plan == gestures22)
        try snapshot("dependency-undo")
    }
    print("2.13.9: Delete, forward Delete and context menu remove only the selected dependency OK")
}
inspectPanel("edit-link",accept:true) { panel in
    let field = panel.subviews.compactMap { $0 as? NSTextField }.first(where:{ $0.isEditable })!
    field.stringValue="0"; panel.textChanged?()
    precondition(panel.ok.isEnabled)
}
click(spot22)
precondition(b.pickedLine?.target == 3)
click(spot22,2)
precondition(b.plan.tasks[2].pred=="1FS" && !b.showPredecessors)
try snapshot("gesture-splice")
let zeroRoute22 = b.routes.first(where:{ $0.target==3 })!.points
let splice22 = Point(x:(zeroRoute22[1].x+zeroRoute22[2].x)/2,y:(zeroRoute22[1].y+zeroRoute22[2].y)/2)
drag22(Point(x:9,y:rect22(2).midY),splice22)
precondition(b.plan.tasks[1].pred=="1FS" && b.plan.tasks[2].pred=="2FS")
controller.command("undo")
controller.command("undo")
precondition(gestures22 == controller.plan)
b.select(1);b.magnify(at:b.split+1,by:1.4)
b.chartScroll=b.maxChart-30;b.clamp()
try snapshot("offscreen")
precondition(b.controls.contains { $0.0=="locate" })
let offscreen22 = b.controls.first(where:{ $0.0=="locate" })!.1
click(Point(x:offscreen22.midX,y:offscreen22.midY))
precondition(b.selected==1 && rect22(1).maxX>b.split)
routed.orderOut(nil)
print("Native 2.2 hold & release, date brush, draw-to-create, progress, FS/SS/FF/SF handles, gap, line edit, splice and offscreen OK")


routed.routeEvents(to:b)
b.zoom = nil; b.chartScroll = 0; b.clamp()
b.select(3,.start)
let dateCell22 = b.cell(.start,b.indices[3]!)
click(Point(x:dateCell22.midX,y:dateCell22.midY))
precondition(b.selected==3 && b.column == .start && b.datePicker==nil && b.editor==nil)
click(Point(x:dateCell22.midX,y:dateCell22.midY),2)
let calendar22 = b.datePicker!
precondition(calendar22.mode.indexOfSelectedItem == 1)
calendar22.grid.navigate(gestures22.start+5)
precondition(calendar22.accept.isEnabled && calendar22.accept.title.contains("选择") && calendar22.message.stringValue.contains("休息日"))
calendar22.grid.navigate(gestures22.start+8)
precondition(calendar22.proposal?["pred"] == "1FS+3")
try capture(calendar22.view,"monthly-date")
calendar22.apply()
precondition(b.datePicker == nil && b.plan.tasks[2].pred == "1FS+3" && b.plan.tasks[2].start == nil)
precondition(b.schedule.dates[3]!.start == gestures22.start+8)
controller.command("undo")
b.select(3,.start); b.openDate()
let fixed22 = b.datePicker!
fixed22.mode.selectItem(at:0); fixed22.grid.navigate(gestures22.start+8); fixed22.apply()
precondition(b.plan.tasks[2].pred == "1FS+2" && b.plan.tasks[2].start == gestures22.start+8)
controller.command("undo")
b.select(4,.end); b.openDate()
let milestone22 = b.datePicker!
milestone22.mode.selectItem(at:1); milestone22.grid.navigate(gestures22.start+9)
precondition(milestone22.proposal?["pred"] == "3FF+1")
milestone22.apply()
precondition(b.plan.tasks[3].duration==0 && b.schedule.dates[4]!.end==gestures22.start+9)
controller.command("undo")
b.select(3,.start); b.beginEdit("+2天")
precondition(b.finishEdit() && b.plan.tasks[2].pred == "1FS+4")
controller.command("undo")
b.select(1,.duration)
let daysRect22 = b.cell(.duration,b.indices[1]!)
let up22 = Point(x:daysRect22.maxX-7,y:daysRect22.midY-5)
let previousEdits22 = controller.past.count
b.mouseDown(with:mouse(.leftMouseDown,up22)); b.changeDuration(); b.changeDuration()
precondition(b.proposed?.duration==6 && b.plan.tasks[0].duration==3)
try snapshot("stepping")
b.mouseUp(with:mouse(.leftMouseUp,up22))
precondition(b.plan.tasks[0].duration==6 && b.repeatStep==nil && controller.past.count==previousEdits22+1)
controller.command("undo")
click(up22); precondition(b.plan.tasks[0].duration==4)
controller.command("undo")
b.mouseDown(with:mouse(.leftMouseDown,up22)); b.changeDuration(); b.cancelOperation(nil)
precondition(b.plan==gestures22 && b.repeatStep==nil)
inspectPanel("monthly-project") { panel in
    let grid = panel.subviews.compactMap { $0 as? MonthGrid }.first!
    grid.paint(gestures22.start); grid.paint(gestures22.start+2); grid.finishStroke()
    precondition(grid.calendar.holidays.count==3 && panel.ok.isEnabled)
    grid.brush = 0; grid.paint(gestures22.start+5); grid.finishStroke()
    precondition(grid.calendar.workdays.count==1 && grid.calendar.works(gestures22.start+5))
    grid.brush = 2; grid.paint(gestures22.start+1); grid.finishStroke()
    precondition(grid.calendar.holidays.count==2)
    grid.flipMonth(1); grid.flipMonth(-1)
    precondition(grid.calendar.workdays.count==1)
}
controller.command("calendar")
precondition(b.plan==gestures22)
print("Native 2.2 task and project calendars, FS/FF lag calculation, date entry, stepper, single undo and cancellation OK")
routed.orderOut(nil)


let restoreFirst22 = controller.url!
b.select(3,.pred)
let restoreSecond22 = controller.spawnWindow()
let secondWasHome = restoreSecond22.showingHome
precondition(secondWasHome && controller.openProjectWindow(secondFile) === restoreSecond22)
restoreSecond22.board.select(5,.duration)
restoreSecond22.window.setContentSize(NSSize(width:620,height:560))
restoreSecond22.board.layoutSubtreeIfNeeded()
try capture(restoreSecond22.board,"minimum")
precondition(restoreSecond22.board.maxX > 0)
let storedTheme22 = controller.theme
b.select(2); b.beginEdit("未提交内容")
let editField22 = b.editor!
controller.command("toggleTheme")
precondition(controller.theme != storedTheme22 && b.editor === editField22 && b.plan == gestures22)
controller.setTheme(storedTheme22); b.finishEdit(cancel:true)
b.select(3,.pred)
controller.preferences.set(true,forKey:"resumeLast")
precondition(controller.applicationShouldTerminate(app) == .terminateNow)
precondition(controller.preferences.stringArray(forKey:"openFiles")==[restoreFirst22.path,secondFile.path])
restoreSecond22.window.performClose(nil)
controller.showHome()
controller.startSession()
precondition(controller.url==restoreFirst22 && b.selected==3 && b.column == .pred && !b.showPredecessors)
let resumed22 = controller.projectWindows.first(where:{ $0.url == secondFile })!
precondition(resumed22.board.selected==5 && resumed22.board.column == .duration)
resumed22.window.performClose(nil)
precondition(controller.ready && controller.board.selected==3)
controller.preferences.set(false,forKey:"resumeLast")
print("Native 2.2 window reuse, close, multi-window resume, 620 pt width and theme with an active text editor OK")


var deep22 = Plan(name:"长表定位验证",start:try Day("2026-12-14"),calendar:WorkCalendar(preset:"none"))
for i in 1...135 {
    let t = Task(id:i,title:"第\(i)项排期",phase:"试产 / 样机",owner:i%2==0 ? "张晨":"林然",duration:i%4+1,
        start:deep22.start+i/3,links:i==125 ? try Link.parse("3SS+1, 1FS, 2FF, 7SS, 6SF"):[],parentId:(i>120 && i<130) ? 120:nil)
    deep22.tasks.append(t); deep22.nextId += 1
}
deep22.version = 2
try controller.usePlan(deep22,sample:true)
routed.routeEvents(to:b)
b.select(125,.pred)
let expected125 = b.workspace
let predFrame125 = b.cell(.pred,b.indices[125]!)
let predPoint125 = Point(x:predFrame125.midX,y:predFrame125.midY)
let titlePoint125 = Point(x:b.cell(.title,b.indices[125]!).midX,y:predFrame125.midY)
precondition(!b.showPredecessors)
click(titlePoint125)
RunLoop.main.run(until:Date().addingTimeInterval(0.40))
try snapshot("normal-selection-125")
precondition(b.selected==125 && b.column == .title && !b.showPredecessors)
precondition(!b.controls.contains { $0.0 == "dismissPred" })
b.select(125,.end)
b.step(row:0,col:1)
precondition(b.workspace==expected125 && !b.showPredecessors)
route(.leftMouseDown,predPoint125); route(.leftMouseUp,predPoint125)
precondition(b.showPredecessors && b.workspace==expected125)
try snapshot("predecessors-125")
let predBoxes22 = b.controls.filter { $0.0.hasPrefix("relation/") && $0.2.hasPrefix("前置 ") }
precondition(predBoxes22.count==4 && predBoxes22[0].2.hasPrefix("前置 1FS") && predBoxes22[2].2.hasPrefix("前置 3SS+1"))
precondition(predBoxes22.last!.1.maxY == b.y(b.indices[125]!))
precondition(b.controls.contains { $0.2.contains("/2 ›") })
let visible125 = b.y(b.indices[125]!)
let source22 = predBoxes22[2].1
precondition(b.controlAt(Point(x:100,y:source22.midY))!.0.hasPrefix("relation/"))
b.cancelOperation(nil)
precondition(!b.showPredecessors && b.workspace==expected125 && b.y(b.indices[125]!)==visible125)
precondition(b.controlAt(Point(x:100,y:source22.midY)) == nil)
click(predPoint125)
click(titlePoint125)
precondition(b.column == .title && !b.showPredecessors)
click(predPoint125); b.cancelOperation(nil)
precondition(!b.showPredecessors && b.workspace==expected125)
click(predPoint125); click(predPoint125,2)
precondition(b.editor != nil && !b.showPredecessors)
b.finishEdit(cancel:true)
click(Point(x:predPoint125.x,y:b.y(b.indices[124]!)+b.rowH/2))
precondition(b.selected==124 && b.column == .pred && b.showPredecessors)
b.mouseDown(with:mouse(.leftMouseDown,predPoint125,flags:.shift))
b.mouseUp(with:mouse(.leftMouseUp,predPoint125,flags:.shift))
precondition(b.selection==[124,125] && !b.showPredecessors)
click(predPoint125)
precondition(b.showPredecessors)
let scroll221 = CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:1,wheel1:-5,wheel2:0,wheel3:0)!
scroll221.flags = []
b.scrollWheel(with:NSEvent(cgEvent:scroll221)!)
RunLoop.main.run(until:Date().addingTimeInterval(0.40))
precondition(b.showPredecessors && b.selected==125)
b.cancelOperation(nil)
b.restore(expected125)
click(predPoint125)
precondition(b.showPredecessors)
slide(b.vertical)
precondition(!b.showPredecessors)
b.restore(expected125)
let chart125 = rect22(125)
click(Point(x:chart125.midX,y:chart125.midY))
RunLoop.main.run(until:Date().addingTimeInterval(0.39))
precondition(!b.showPredecessors && b.selected==125)
b.restore(expected125)
b.beginEdit("1,2,3")
let predInput22 = b.editor!.currentEditor() as! NSTextView
precondition(b.control(b.editor!,textView:predInput22,doCommandBy:#selector(NSResponder.insertNewline(_:))))
precondition(b.selected==125 && b.column == .pred && b.showPredecessors && b.y(b.indices[125]!)==visible125)
click(predPoint125)
precondition(b.showPredecessors)
try snapshot("predecessors-three")
precondition(b.controls.filter { $0.2.hasPrefix("前置 ") && $0.0.hasPrefix("relation/") }.count==3)
let jump22 = b.controls.filter { $0.0.hasPrefix("relation/") && $0.2=="↗" }[1].1
click(Point(x:jump22.midX,y:jump22.midY))
precondition(b.selected==2 && b.returnPosition==expected125)
b.cancelOperation(nil)
precondition(b.selected==125 && b.workspace==expected125 && !b.showPredecessors)
print("Native 2.2.1 only explicit predecessor clicks open the overlay, never selection, scroll, editing, Gantt, multi-select or return OK")
controller.command("undo")
precondition(controller.plan==deep22)
b.select(125,.title)
b.step(row:0,col:-1); precondition(b.selected==125 && b.column == .title)
b.beginEdit("键盘录入")
let titleInput22 = b.editor!.currentEditor() as! NSTextView
titleInput22.setSelectedRange(NSRange(location:titleInput22.string.utf16.count,length:0))
precondition(b.control(b.editor!,textView:titleInput22,doCommandBy:#selector(NSResponder.moveRight(_:))))
precondition(b.selected==125 && b.column == .owner && b.plan.tasks[124].title=="键盘录入")
controller.command("undo")
b.select(125,.title); b.scrollY = CGFloat(b.indices[125]!)*b.rowH; b.clamp()
try snapshot("trail-125")
precondition(b.controls.contains { $0.0=="trail/120" && $0.1.minY<b.body })
let lastWorkspace22 = b.workspace
b.showLens(.dates(Span(start:deep22.start,end:deep22.start+1)))
precondition(b.indices[125] == nil)
b.cancelOperation(nil)
precondition(b.workspace==lastWorkspace22)
print("Native 2.2 row 125 stays put, sorted overlays, one-click return, text edges, breadcrumbs and filtered restoration OK")
routed.orderOut(nil)


try controller.usePlan(gestures22,sample:true)
try controller.saveDocument(to:Library.draftFile(),copy:false)
let conferenceFile22 = controller.url!
let conferenceLibrary22 = try Library()
let conferenceBytes22 = try Data(contentsOf:conferenceFile22)
let conferenceVersions22 = try conferenceLibrary22.revisions(conferenceFile22)
b.select(2,.title)
controller.command("trial")
precondition(controller.change("update",id:1,fields:["duration":"5"]))
precondition(controller.change("update",id:3,fields:["pred":"1FS"]))
inspectPanel("trial-calendar",accept:true) { panel in
    let dates = panel.subviews.compactMap { $0 as? MonthGrid }.first!
    dates.brush = 0; dates.paint(gestures22.start+5); dates.finishStroke()
    precondition(panel.ok.isEnabled)
}
controller.command("calendar")
precondition(b.plan.calendar.works(gestures22.start+5))
precondition(b.schedule.dates[3]!.start==gestures22.start+5)
let intermediate22 = try Data(contentsOf:conferenceFile22)
precondition(intermediate22 == conferenceBytes22)
controller.command("adoptTrial")
let adoptedVersions22 = try conferenceLibrary22.revisions(conferenceFile22)
precondition(adoptedVersions22.count == conferenceVersions22.count+1 && adoptedVersions22.first?.source=="采用试排")
controller.command("undo")
precondition(b.plan==gestures22)
b.select(2)
controller.command("insertHere")
let pending22 = b.plan
let insertion22 = b.draftOrigin
inspectPanel("pending-outline") { _ in }
b.pasteOutline("A\n  B\n    C")
precondition(b.draftOrigin == insertion22 && b.plan==pending22 && b.editor != nil)
b.finishEdit(cancel:true)
precondition(b.plan==gestures22)
b.select(1);b.select(2,.title,extend:true)
inspectPanel("multi-duration",accept:true) { panel in
    precondition(panel.ok.isEnabled)
}
controller.command("durationDelta")
precondition(b.plan.tasks.map(\.duration) == [4,3,2,0])
controller.command("undo")
controller.command("chain")
precondition(b.plan.tasks[1].pred=="1FS")
controller.command("undo")
precondition(b.plan==gestures22)
print("Native 2.2 conference trial with calendar, adopting once, cancelling indented paste, duration adjustment and chaining OK")


b.select(1); b.select(4,.title,extend:true)
inspectPanel("template-save",accept:true) { form in
    let field = form.subviews.compactMap { $0 as? NSTextField }.first(where: { $0.isEditable })!
    field.stringValue = "样机复检"
}
controller.command("saveTemplate")
let storedTemplate22 = controller.templates["样机复检"]!
let groupTemplate22 = try JSONDecoder().decode(TaskPackage.self,from:storedTemplate22)
precondition(groupTemplate22.tasks.count==4 && groupTemplate22.tasks.allSatisfy { $0.owner.isEmpty && $0.progress==0 && $0.actual==nil && $0.start==nil })
b.receiveGroup(storedTemplate22,template:true)
precondition(b.plan.tasks.count==8 && b.plan.tasks[6].pred=="5FS+2" && b.plan.tasks[7].pred=="7FF")
controller.command("undo")
precondition(b.plan==gestures22)
let externalLinkGroup22 = try TaskPackage(b.schedule.outline,ids:[3,4],name:"仅入库",template:false)
let externalLinkData22 = try encoder.encode(externalLinkGroup22)
inspectPanel("outside-link") { panel in
    let rows = panel.subviews.compactMap { $0 as? DataGrid }[0].values
    precondition(rows.count==1 && rows[0][0].contains("装配"))
}
b.receiveGroup(externalLinkData22)
precondition(b.plan==gestures22)
inspectPanel("outside-link-accept",accept:true) { _ in }
b.receiveGroup(externalLinkData22)
precondition(b.plan.tasks.count==6 && b.plan.tasks[4].links.isEmpty && b.plan.tasks[5].pred=="5FF")
controller.command("undo")
let weekly22 = try b.schedule.weekText(owner:"许明",on:gestures22.start,calendar:gestures22.calendar)
precondition(weekly22.contains("装配") && weekly22.contains("复检") && !weekly22.contains("入库"))
print("Native 2.2 template save and reuse, external links review with cancellation, confirmation, weekly owner checklist OK")

let mergeSource22 = try Data(contentsOf:conferenceFile22)
var returned22 = gestures22
returned22.tasks[0].owner = "回填负责人"
returned22.tasks[1].title = "回填复检"
let workbook22 = temporary.appendingPathComponent("returned.xlsx")
try workbook(returned22,Schedule(returned22),source:mergeSource22).write(to:workbook22)
precondition(controller.change("update",id:1,fields:["owner":"现场负责人"]))
let local22 = controller.plan
let mergeBefore22 = try conferenceLibrary22.revisions(conferenceFile22).count
inspectPanel("excel-reconcile",accept:true) { panel in
    let grid = panel.subviews.compactMap { $0 as? DataGrid }[0]
    precondition(grid.values.count==2 && grid.values[0][0]=="—" && grid.values[0].last=="冲突")
    precondition(grid.values[1][0]=="✓" && panel.ok.isEnabled)
}
controller.mergeExcel(workbook22)
let merged22 = try conferenceLibrary22.revisions(conferenceFile22)
precondition(merged22.count == mergeBefore22+1 && merged22.first?.source=="Excel 回填")
precondition(b.plan.tasks[0].owner=="现场负责人" && b.plan.tasks[1].title=="回填复检")
controller.command("undo")
precondition(b.plan==local22)
inspectPanel("excel-choosing",accept:true) { panel in
    let grid = panel.subviews.compactMap { $0 as? DataGrid }[0]
    grid.onOpen?(0)
    precondition(grid.values[0][0]=="✓")
    grid.onOpen?(1)
    precondition(grid.values[1][0]=="—" && panel.ok.isEnabled)
}
controller.mergeExcel(workbook22)
precondition(b.plan.tasks[0].owner=="回填负责人" && b.plan.tasks[1].title=="复检")
controller.command("undo")
precondition(b.plan==local22)
print("Native 2.2 Excel per-cell conflict selection, clean-only default, source labels and one-step undo OK")


// Exercise the same file pair and group controls documented in the release.
let releasePlan = try readPlan(Data(contentsOf:fileURL("Examples/Review.aproj")))
try controller.usePlan(releasePlan,sample:true)
try controller.saveDocument(to:Library.draftFile(),copy:false)
let releaseBytes = try Data(contentsOf:controller.url!)
routed.setContentSize(NSSize(width:1420,height:855))
routed.routeEvents(to:b)
b.select(6); b.select(17,.title,toggle:true)
let releaseScope = try ProposalScope(ids:b.selection,columns:["duration"],allowInsert:false,outline:b.numbers)
let releaseSuggestions = try Proposal(data:Data(contentsOf:fileURL("Examples/Review-suggestions.json")),plan:b.plan,scope:releaseScope)
let releaseOrigin = b.workspace
try b.showReview(releaseSuggestions)
controller.command("reviewOnly")
let comparisons:[(Set<Int>,String)] = [([],"2027-01-06"),([0],"2026-12-30"),([1],"2027-01-07"),([0,1],"2026-12-31")]
for (groups,end) in comparisons {
    try b.review!.setGroups(groups); b.refreshReview()
    precondition(b.schedule.end.description==end && controller.schedule.end.description=="2027-01-06")
    precondition(b.review!.cells.isEmpty == groups.isEmpty)
}
b.notification = ""
try capture(b,"review-groups")
controller.command("reviewCancel")
precondition(b.workspace==releaseOrigin)
b.select(6,.duration)
controller.command("trial")
precondition(controller.change("update",id:6,fields:["duration":"6"]) && b.schedule.end.description=="2026-12-30")
b.notification = ""
try capture(b,"review-trial")
controller.command("discardTrial")
precondition(controller.trial==nil && b.schedule.end.description=="2027-01-06")
let releaseUnchanged = try Data(contentsOf:controller.url!)
precondition(releaseBytes==releaseUnchanged)
b.select(6); b.select(8,.title,toggle:true); b.select(9,.title,toggle:true)
try b.selectionPNG().write(to:temporary.appendingPathComponent("review-handoff.png"))
print("Native 2.2 shipped plan, all four suggestion combinations, trial, selection image and source preservation OK")

var completionPlan = gestures22
completionPlan.tasks[0].owner = "陈嘉、许明"
completionPlan.tasks[1].owner = "陈杰"
completionPlan.tasks[1].title = "3D 外壳复检"
try controller.usePlan(completionPlan,sample:true)
try controller.saveDocument(to:Library.draftFile(),copy:false)
b.select(3,.owner); b.beginEdit("陈杰，cj")
precondition(b.hints.count==1 && b.hints[0].fields["owner"]=="陈杰，陈嘉")
let nameEditor = b.editor!.currentEditor() as! NSTextView
precondition(b.control(b.editor!,textView:nameEditor,doCommandBy:#selector(NSResponder.insertTab(_:))))
precondition(b.plan.tasks[2].owner=="陈杰，陈嘉" && b.selected==3)
controller.command("undo")
b.select(3,.pred)
b.beginEdit("1FS+2,3D")
precondition(b.hints.count==1 && b.hints.first?.fields["pred"]=="1FS+2,#2FS")
let candidateEditor = b.editor!.currentEditor() as! NSTextView
precondition(b.control(b.editor!,textView:candidateEditor,doCommandBy:#selector(NSResponder.insertNewline(_:))))
precondition(b.editor==nil && b.plan.tasks[2].pred=="1FS+2, 2FS" && b.selected==3 && b.column == .pred && b.showPredecessors)
controller.command("undo")
precondition(controller.plan==completionPlan)
routed.orderOut(nil)
print("Native 2.2 individual owner completion, numeric task name, multiple predecessors and single Return OK")


var trackingPlan = gestures22
trackingPlan.layout = reportLayout22
try controller.usePlan(trackingPlan,sample:true)
try controller.saveDocument(to:Library.draftFile(),copy:false)
let trackingURL = controller.url!
let trackingData = try Data(contentsOf:trackingURL)
let decodedTracking = try readPlan(trackingData)
precondition(decodedTracking == trackingPlan && trackingPlan.version == 1)
b.select(2,.remaining)
let trackingScene = b.workspace
try conferenceLibrary22.store(trackingScene,for:trackingURL)
let loadedTrackingScene = try conferenceLibrary22.workspace(for:trackingURL)
precondition(loadedTrackingScene == trackingScene && loadedTrackingScene?.column == .remaining)
try controller.usePlan(decodedTracking,file:trackingURL,bytes:trackingData)
precondition(b.selected==2 && b.column == .remaining && b.prefs==reportLayout22)
print("Native 2.2 optional tracking columns and restored focus without changing legacy file version OK")

do {
    let day = try Day("2026-12-01")
    var p = Plan(name:"依赖和查找",start:day,nextId:131)
    for id in 1...130 {
        let t = Task(id:id,title:id == 2 ? "准备样机":"工序 \(id)",duration:1,start:day+id%20)
        p.tasks.append(t)
    }
    p.tasks[69].links = [Link(id:1,type:.FS,lag:1)]
    p.tasks[129].links = [Link(id:70,type:.SS,lag:3),Link(id:1,type:.FS,lag:2)]
    try controller.usePlan(p,sample:true)
    b.select(70,.pred)
    b.scrollY = 55*b.rowH; b.clamp()
    try snapshot("scroll-edges213")
    precondition(b.routes.contains { $0.target == 70 && $0.link.id == 1 })
    precondition(b.routes.contains { $0.target == 130 && $0.link.id == 1 })
    b.showPredecessors = true
    try snapshot("relations213")
    precondition(b.controls.contains { $0.2.hasPrefix("前置 1FS+1") })
    precondition(b.controls.contains { $0.2.hasPrefix("后置 130SS+3") })
    var revised = p
    revised.tasks[69].links[0].lag = 4
    revised.tasks[129].links[0].lag = 6
    try b.stageRelations(revised)
    precondition(b.plan == p && b.relationPlan == revised)
    precondition(b.resolveRelations(apply:true))
    precondition(b.plan == revised && b.showPredecessors && b.selected == 70)
    controller.command("undo")
    precondition(b.plan == p && b.selected == 70)
    b.hidePredecessors()
    let text = "1FS,准备,3SS+1"
    b.beginEdit(text)
    let field = b.editor!.currentEditor() as! NSTextView
    field.setSelectedRange(NSRange(location:6,length:0))
    b.updateEntry(text,id:70)
    precondition(b.hints.first?.fields["pred"] == "1FS,#2FS,3SS+1")
    b.acceptHint(0)
    precondition(field.string == "1FS,#2FS,3SS+1")
    b.finishEdit(cancel:true)
    b.beginEdit((1...30).map { "\($0)FS" }.joined(separator:","))
    precondition(b.editor!.frame.width>b.width(.pred))
    precondition(b.finishEdit() && controller.plan.tasks[69].links.count==30)
    b.hidePredecessors()
    let visible = b.indices[70]!
    b.chartScroll = 0; b.scrollY = b.rowH*56; b.zoom = 75; b.clamp()
    let origin = Point(x:b.split+180,y:b.y(visible)+5)
    let panStart = b.scrollY
    func middle(_ type:CGEventType,_ p:Point) -> NSEvent {
        let windowPoint = b.convert(p,to:nil)
        let screen = Point(x:windowPoint.x,y:NSScreen.screens[0].frame.height-windowPoint.y)
        return NSEvent(cgEvent:CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:screen,mouseButton:.center)!)!
    }
    b.otherMouseDown(with:middle(.otherMouseDown,origin))
    let dest = Point(x:origin.x-32,y:origin.y-44)
    b.otherMouseDragged(with:middle(.otherMouseDragged,dest))
    precondition(b.scrollY==panStart+44 && b.chartScroll>=31,"pan start \(panStart) -> \(b.scrollY), \(b.chartScroll), max \(b.maxY) \(b.maxChart), origin \(String(describing:b.panOrigin))")
    b.cancelOperation(nil)
    precondition(b.scrollY == panStart && b.chartScroll == 0)
    let option = FieldOption(id:"pause",name:"挂起")
    var schema = ProjectFields()
    schema.names["owner"] = "经办人"; schema.business = [option]
    schema.statesByName["进行中"] = "closed"
    schema.columns = [ProjectColumn(id:"field-test",name:"检查结果",kind:.single,options:[FieldOption(id:"pass",name:"通过")])]
    schema.showLate = true
    var configured = p
    try configured.configureFields(schema)
    let blocked = try Schedule(configured).blockingPredecessor(70,completing:false)
    precondition(blocked==1)
    try configured.change("update",id:1,fields:["progress":"100"])
    try configured.change("update",id:70,fields:["status":"closed","field-test":"通过","due":"2026-12-08"])
    precondition(configured.tasks[69].status=="进行中" && configured.columnName(.owner)=="经办人")
    let schedule = try Schedule(configured)
    precondition(configured.late(configured.tasks[69],schedule,today:day+7)==nil)
    precondition(configured.late(configured.tasks[69],schedule,today:day+8)==1)
    try configured.change("update",id:70,fields:["status":"挂起"])
    precondition(configured.statusText(configured.tasks[69])=="挂起" && configured.tasks[69].progress==0)
    var layout = PlanLayout()
    layout.ganttColumns += [.status,.custom("field-test")]; configured.layout = layout
    try controller.apply(configured)
    precondition(b.columns.contains(.custom("field-test")))
    controller.command("undo")
    precondition(!b.columns.contains(.custom("field-test")))
    print("2.13 · offscreen edges, two-way preview and undo, 30 inputs, middle completion, pan, columns and overdue OK")
}
try testReplay()
try testConcurrentEditing()
try testFeishuFlow()
controller.preferences.removePersistentDomain(forName:"local.aplus.project.test.\(ProcessInfo.processInfo.processIdentifier)")
