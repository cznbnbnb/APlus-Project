import Foundation

// The index and the CLI help travel with the app, even without an installed skill.
let agentCapabilities:SheetJSON = [
    "ok":true,"version":appVersion,"format":"json","idField":"id","rowField":"row",
    "projectTypes":ProjectKind.allCases.map(\.rawValue),
    "commands":[
        "projects":["create","recent","drafts","collect","collections","init","demo","list","get","check","locate"],
        "tasks":["add","insert","update","delete","move","outline","chain","splice","adjust","batch"],
        "schedule":["project","calendar","fields","layout","workspace","impact","insights","critical","baseline"],
        "versions":["history","diff","restore"],
        "review":["context","review"],
        "files":["import","merge","export"],
        "cloud":["sync"],"integration":["agent","capabilities"]
    ],
    "examples":[
        "create - --dry-run --summary","init FILE --project-type agile","locate FILE --row 6","fields FILE","list FILE --critical","insights FILE --task ID",
        "impact FILE - --summary","batch FILE - --if-match REVISION --dry-run",
        "merge FILE 回填.xlsx --if-match REVISION --dry-run",
        "update FILE ID --priority 高 --due 2027-01-15 --if-match REVISION --dry-run",
        "workspace FILE --owners ID","workspace FILE --query -","workspace FILE --set - --if-match REVISION --dry-run",
        "context FILE --ids 2,3 --columns priority,due,blocked",
        "review FILE - --ids 2,3 --columns priority,due,blocked --if-match REVISION",
        "review FILE - --ids 2,3 --columns start,duration --groups 1 --if-match REVISION",
        "layout FILE --captions title,duration,owner","layout FILE --captions default","history FILE","diff FILE VERSION",
        "sync --status","sync FILE --dry-run","sync FILE --if-match REVISION"
    ],
    "captions":["fields":GanttField.allCases.map(\.rawValue),"default":["title","duration"],"presets":["default","both","none"]],
    "workspace":["modes":["board","list","calendar","free"],"sections":["views","positions","stacks","notes"],
                 "groups":["status","owner","phase","priority","field-<single>"],"priorities":["高","中","低"],
                 "filters":["open","unowned","nodate","high","blocked","late","risk"],
                 "operators":["eq","no","has","blank","filled","lt","gt","today","soon","late"],
                 "scope":"shared","notesFlag":"--include-notes","writeFlag":"--set"] as SheetJSON,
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
            "preview":"sync FILE --dry-run","publish":"sync FILE --if-match REVISION",
            "reconnect":"sync FILE --reconnect URL --if-match REVISION",
            "requiresAuthorization":true,"usesAppAccount":true,"usesRememberedPeople":true,"resultURL":"url"] as SheetJSON,
    "replay":["agentPrefix":"--agent","agentEnvironment":"APLUS_PROJECT_AGENT=1","scope":"local","unit":"revision"],
    "help":["--help","create --help","sync --help"]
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
