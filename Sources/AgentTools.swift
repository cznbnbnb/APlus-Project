import Foundation

// A local, searchable bridge from menu labels and everyday requests to CLI
// examples. Keep each direction discoverable on its own.
let agentActions = [
    "查找项目，包括从最近项目移除的计划":"projects --query 名称",
    "查看最近项目":"recent","只看星标项目":"recent --starred","查看草稿箱":"drafts",
    "添加星标，打开星标，收藏项目，标星":"star FILE --dry-run","取消星标，关闭星标，移除星标，去掉星标，取消收藏，取消标星":"unstar FILE --dry-run",
    "从最近项目移除，保留文件":"recent --remove FILE --dry-run","恢复到最近项目":"recent --add FILE --dry-run",
    "查询导入合集":"collections","加入合集":"collect 合集名 FILE --dry-run","移出合集":"uncollect FILE --dry-run",
    "打开项目":"open FILE","复制为新草稿，另存副本":"copy FILE --dry-run","新建瀑布或敏捷项目":"create - --dry-run",
    "查看本机偏好设置":"settings","设置外观，切换深色主题":"settings --appearance dark --dry-run",
    "切换浅色主题":"settings --appearance light --dry-run","外观跟随系统":"settings --appearance system --dry-run",
    "关闭启动时继续上次工作":"settings --resume off --dry-run","开启启动时继续上次工作":"settings --resume on --dry-run",
    "关闭停顿时的使用技巧提示":"settings --tips off --dry-run","打开使用技巧提示":"settings --tips on --dry-run",
    "更多视图，查看顶栏顺序和组合":"views","创建组合视图":"views create 看板 甘特图 --name 周会 --pin --dry-run",
    "编辑组合视图的名称、方向或比例":"views edit 周会 --axis 上下 --ratio 0.4 --dry-run",
    "交换组合视图的两边":"views swap 周会 --dry-run","移除组合视图，保留任务":"views remove 周会 --dry-run",
    "显示视图，固定视图，调整顶栏顺序，固定到顶栏":"views pin 甘特图 --after 瀑布 --dry-run","隐藏视图，从顶栏收起":"views hide 日历 --dry-run",
    "恢复默认顶栏":"views reset --dry-run","查找行号和固定任务编号":"locate FILE --row 6",
    "查看工作台共享视图、便签、堆叠和位置":"workspace FILE --include-notes",
    "筛选、分组和排序卡片":"workspace FILE --query -","更新共享视图、自由板、堆叠和便签":"workspace FILE --set - --if-match REVISION --dry-run",
    "查看个人视图":"workspace FILE --personal","保存个人视图":"workspace FILE --personal --put-view - --dry-run",
    "删除个人视图":"workspace FILE --personal --remove-view 名称 --dry-run","保存共享筛选视图":"workspace FILE --put-view - --dry-run",
    "移除共享视图":"workspace FILE --remove-view 名称 --dry-run",
    "推荐任务负责人":"workspace FILE --owners ID","拖动卡片到已完成，修改进度":"update FILE ID --status 已完成 --if-match REVISION --dry-run",
    "批量修改项目和任务":"batch FILE - --if-match REVISION --dry-run","复制任务与子树":"duplicate FILE ID --dry-run",
    "查看本机任务模板":"templates","保存任务模板":"templates save FILE 模板名 --ids 1,2 --dry-run",
    "插入任务模板":"template FILE 模板名 --dry-run","移除模板":"templates remove 模板名 --dry-run",
    "查看本机列布局":"templates --kind layout","查看导入映射规则":"templates --kind import",
    "保存列布局模板":"templates save FILE 模板名 --kind layout --dry-run",
    "应用列布局模板":"template FILE 模板名 --kind layout --dry-run",
    "移除列布局模板":"templates remove 模板名 --kind layout --dry-run",
    "移除导入映射规则":"templates remove 模板名 --kind import --dry-run",
    "查看列、行距和甘特图标注":"layout FILE","查看工作日历":"calendar FILE","管理字段和状态":"fields FILE",
    "显示关键路径":"layout FILE --critical on --dry-run","隐藏关键路径":"layout FILE --critical off --dry-run",
    "显示依赖连线":"layout FILE --links on --dry-run","隐藏依赖连线":"layout FILE --links off --dry-run",
    "隐藏甘特图标注":"layout FILE --captions none --dry-run","恢复默认标注":"layout FILE --captions default --dry-run",
    "恢复默认布局":"layout FILE --reset --dry-run",
    "关键路径与总时差":"critical FILE","倒排、执行、风险、冲突和可开工任务":"insights FILE",
    "前置关系和等待原因":"insights FILE --task ID","预演排期变更，试排":"impact FILE - --summary",
    "设定计划基线":"baseline FILE --set 基线名 --dry-run","清除计划基线":"baseline FILE --clear --dry-run",
    "显示基线":"layout FILE --baseline on --dry-run","隐藏基线":"layout FILE --baseline off --dry-run",
    "查看计划基线":"baseline FILE","查看历史版本":"history FILE","对比历史版本":"diff FILE VERSION",
    "恢复历史版本为副本":"restore FILE VERSION --output 副本.aproj --dry-run",
    "查看单元格历史":"history FILE --id ID --field owner","恢复单元格":"restore FILE VERSION --id ID --field owner --if-match REVISION --dry-run",
    "追溯交期变化":"history FILE --delivery","汇总周会变化":"history FILE --since VERSION",
    "仅查看 AI 修改":"replay FILE --from VERSION --ai --summary",
    "查看 AI 回放记录":"replay FILE --summary","将回放标为已读":"replay FILE --mark-read VERSION --dry-run",
    "创建空白敏捷项目":"init FILE --project-type agile --dry-run","创建样例计划":"demo FILE --dry-run",
    "修改项目名称、开始日期":"project FILE --name 新名称 --if-match REVISION --dry-run",
    "核对计划和当前版本":"check FILE","搜索任务列表":"list FILE --query 名称","查看任务详情":"get FILE ID",
    "分配负责人，指派任务":"update FILE ID --owner 姓名 --dry-run",
    "更改目标交期":"update FILE ID --due 日期 --dry-run","清除目标交期":"update FILE ID --due auto --dry-run",
    "标记受阻":"update FILE ID --blocked 原因 --dry-run","解除受阻":"update FILE ID --blocked off --dry-run",
    "新增任务":"add FILE --title 标题 --dry-run","新增阶段和第一项任务":"add FILE --phase 阶段名称 --title 首项任务 --dry-run",
    "上方插入任务":"insert FILE --before ID --title 标题 --dry-run",
    "移除或删除任务":"delete FILE ID --if-match REVISION --dry-run","移动、缩进和调整任务层级":"move FILE ID --direction indent --dry-run",
    "移动具名阶段，整体平移排期":"move-phase FILE ID --depth 0 --start 日期 --dry-run",
    "移动母任务阶段的子任务排期":"move-phase FILE ID --start 日期 --dry-run",
    "解散具名阶段，保留下级和任务":"dissolve-phase FILE ID --depth 0 --dry-run",
    "解散母任务阶段，提升直接子任务":"dissolve-phase FILE ID --dry-run",
    "粘贴大纲":"outline FILE - --dry-run","串联任务":"chain FILE 1,2 --dry-run",
    "插入前置关系中间":"splice FILE 2 --from 1 --to 3 --dry-run","批量调整工期":"adjust FILE 1,2 --by +2 --dry-run",
    "获取指定范围的 AI 上下文":"context FILE --ids 2,3 --columns duration,pred",
    "审阅 AI 建议":"review FILE - --ids 2,3 --if-match REVISION","导入表格":"import SOURCE.xlsx FILE --dry-run",
    "回填 Excel":"merge FILE SOURCE.xlsx --dry-run","导出 Excel":"export FILE OUTPUT.xlsx","导出 PDF":"export FILE OUTPUT.pdf",
    "搜索命令和功能":"capabilities --query 关键词",
    "查看同步状态":"sync FILE --status","查看飞书多维表格中的数据表":"sync --tables URL","重新绑定飞书":"sync FILE --reconnect URL --dry-run",
    "追加本项目到指定飞书数据表":"sync FILE --append-to TABLE_URL --dry-run",
    "同步到飞书":"sync FILE --dry-run","解除飞书绑定，保留本地和云表":"sync FILE --unbind --dry-run",
    "查看 AI 工具安装情况":"agent status"
]

// The index and the CLI help travel with the app, even without an installed skill.
let agentCapabilities:SheetJSON = [
    "ok":true,"version":appVersion,"format":"json","idField":"id","rowField":"row",
    "projectTypes":ProjectKind.allCases.map(\.rawValue),
    "commands":[
        "projects":["create","projects","recent","star","unstar","drafts","collect","uncollect","collections","init","demo","list","get","check","locate"],
        "local":["views","settings","templates"],
        "tasks":["add","insert","update","delete","duplicate","template","move","move-phase","dissolve-phase","outline","chain","splice","adjust","batch"],
        "schedule":["project","calendar","fields","layout","workspace","impact","insights","critical","baseline"],
        "versions":["history","diff","restore","replay"],
        "review":["context","review"],
        "files":["open","copy","import","merge","export"],
        "cloud":["sync"],"integration":["agent","capabilities"]
    ],
    "actions":agentActions,
    "localViews":["defaultOrder":LocalViews.defaults,"parts":ViewPair.Part.allCases.map(\.rawValue),
                  "waterfall":"chart","gantt":"timeline","scope":"local","axis":["horizontal","vertical"]] as SheetJSON,
    "examples":[
        "projects --query 名称","star FILE --dry-run","unstar FILE --dry-run","recent --remove FILE --dry-run","recent --add FILE --dry-run",
        "uncollect FILE --dry-run","views pin 甘特图 --after 瀑布","views create 清单 日历 --pin --dry-run","settings --resume off --dry-run",
        "duplicate FILE ID --if-match REVISION --dry-run","history FILE --id ID --field owner","replay FILE --from 1 --ai",
        "create - --dry-run --summary","init FILE --project-type agile","locate FILE --row 6","fields FILE","list FILE --critical","insights FILE --task ID",
        "impact FILE - --summary","batch FILE - --if-match REVISION --dry-run",
        "move-phase FILE ID --depth 0 --start 2027-01-11 --if-match REVISION --dry-run",
        "dissolve-phase FILE ID --if-match REVISION --dry-run",
        "merge FILE 回填.xlsx --if-match REVISION --dry-run",
        "update FILE ID --priority 高 --due 2027-01-15 --if-match REVISION --dry-run",
        "workspace FILE --owners ID","workspace FILE --query -","workspace FILE --set - --if-match REVISION --dry-run",
        "context FILE --ids 2,3 --columns priority,due,blocked",
        "review FILE - --ids 2,3 --columns priority,due,blocked --if-match REVISION",
        "review FILE - --ids 2,3 --columns start,duration --groups 1 --if-match REVISION",
        "layout FILE --captions title,duration,owner","layout FILE --captions default","history FILE","diff FILE VERSION",
        "sync --status","sync --tables URL","sync FILE --dry-run","sync FILE --if-match REVISION"
    ],
    "captions":["fields":GanttField.allCases.map(\.rawValue),"default":["title","duration"],"presets":["default","both","none"]],
    "workspace":["modes":["board","list","calendar","free"],"sections":["views","positions","stacks","notes"],
                 "groups":["status","owner","phase","priority","field-<single>"],"priorities":["高","中","低"],
                 "filters":["open","unowned","nodate","high","blocked","late","risk"],
                 "operators":["eq","no","has","blank","filled","lt","gt","today","soon","late"],
                 "personalFlag":"--personal","putFlag":"--put-view","removeFlag":"--remove-view","scope":"shared","notesFlag":"--include-notes","writeFlag":"--set"] as SheetJSON,
    "merge":["selectionFlag":"--use","cellFormat":"id.field","linkedIndexBase":0,
             "warningBlocksApply":true,"defaultSkipConflicts":true] as SheetJSON,
    "progressRules":["integerPercent":true,"unestimated":"待估","checkFinalState":true,
                     "nonnegativeLag":["FS":"finishToStart","SS":"startToStart","FF":"finishToFinish","SF":"startToFinish"],
                     "negativeLagAllowsOverlap":true] as SheetJSON,
    "proposal":["columns":ProposalScope.fields,"defaultColumn":"duration","applyFlag":"--apply",
                "groupsFlag":"--groups","groupIndexBase":1,"startModes":["pending","auto"],
                "revisionFlag":"--if-match","clearWithEmpty":["priority","due","blocked"]] as SheetJSON,
    "insights":["ready","blocked","verify","overlap","unlocks","latest","compression","chain","wait","progressChecks"],
    "sync":["provider":"feishu","targets":["base","sheets"],"status":"sync FILE --status",
            "tables":"sync --tables URL",
            "appendToTable":"sync FILE --append-to TABLE_URL --dry-run",
            "preview":"sync FILE --dry-run","publish":"sync FILE --if-match REVISION",
            "reconnect":"sync FILE --reconnect URL --if-match REVISION",
            "unbindLocal":"sync FILE --unbind --dry-run",
            "requiresAuthorization":true,"usesAppAccount":true,"usesRememberedPeople":true,"resultURL":"url"] as SheetJSON,
    "replay":["agentPrefix":"--agent","agentEnvironment":"APLUS_PROJECT_AGENT=1","scope":"local","unit":"revision"],
    "help":["--help","create --help","sync --help","views --help","capabilities --query 星标"]
]

#if os(macOS)
import Cocoa

struct AgentTools {
    let installed:Bool
    let message:String
    let skill:URL
    let cli:URL
    init(install:Bool) throws {
        let root = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Agent")
        let script = root.appendingPathComponent("install-agent.sh")
        let home = URL(fileURLWithPath:ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory())
        skill = home.appendingPathComponent(".agents/skills/aplus-project/SKILL.md")
        cli = home.appendingPathComponent(".local/bin/aplus-project")
        guard FileManager.default.fileExists(atPath:script.path) else { throw Issue("请从完整的 APlus Project.app 使用本机 Agent 安装工具。") }
        let job = Process(), output = Pipe()
        job.executableURL = URL(fileURLWithPath:"/bin/bash")
        job.arguments = [script.path]+(install ? []:["--check"])
        job.standardOutput = output; job.standardError = output
        job.standardInput = FileHandle.nullDevice
        var environment = ["HOME":home.path,"PATH":"/usr/bin:/bin:/usr/sbin:/sbin","LANG":"zh_CN.UTF-8"]
        environment["APLUS_PROJECT_HOME"] = ProcessInfo.processInfo.environment["APLUS_PROJECT_HOME"]
        job.environment = environment
        try job.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        job.waitUntilExit()
        installed = job.terminationStatus==0
        message = String(decoding:data,as:UTF8.self).clean
        if install && !installed { throw Issue(message,code:"agent_install_failed") }
    }
}

extension Planner {
    func showAgentTools() {
        do {
            let tools = try AgentTools(install:false)
            if tools.installed {
                let text = "已安装命令行和 APlus Project 技能。新开一个 Agent 对话即可创建计划、倒排、对比版本或同步飞书。"
                if alert("本机 Agent 工具已就绪",text,buttons:["完成","复制 CLI 路径"]) == 1 { command("cli") }
                return
            }
            let detail = """
            App 已内置 CLI 和技能。安装后，支持本机工具的 Agent 可直接创建、分析、排版和同步计划。

            将在当前用户的 ~/.local/bin 和 ~/.agents/skills 安装工具，已有的自定义文件会保留。飞书同步使用这台 Mac 上的应用登录。
            """
            let choice = alert("在这台 Mac 启用 Agent",detail,buttons:["安装到本机","取消","复制 CLI 路径"])
            if choice==2 { command("cli"); return }
            guard choice==0 else { return }
            _ = try AgentTools(install:true)
            _ = alert("Agent 工具已安装","新开一个对话，试试「用 APlus Project 创建下周的试产计划」。需要同步时，先在应用内登录飞书。")
        } catch { problem(error) }
    }
}
#endif
