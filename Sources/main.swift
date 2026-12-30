import Cocoa

var args = Array(CommandLine.arguments.dropFirst())
let tagged = args.first == "--agent"
if tagged { args.removeFirst(); if args.isEmpty { args = ["--help"] } }
Library.agentCommand = tagged || ProcessInfo.processInfo.environment["APLUS_PROJECT_AGENT"] == "1"
let gui = args.isEmpty || args[0].hasPrefix("-psn_") || args[0] == "--gui" || args[0].hasPrefix("-NS")
let previewCreation = args.first == "create" && !Set(args).isDisjoint(with:["--help","-h","--example","--dry-run"])
let inspectOnly = ["agent","capabilities"].contains(args.first ?? "") ||
    (args.first == "sync" && !Set(args).isDisjoint(with:["--status","--tables","--dry-run","-h","--help"]))
if ProcessInfo.processInfo.environment["APLUS_PROJECT_HOME"] == nil, !previewCreation,!inspectOnly,
   !["--version","--help","-h","help"].contains(args.first ?? "") {
    do {
        let previous = Library.root.deletingLastPathComponent().appendingPathComponent("Planline",isDirectory:true)
        if !FileManager.default.fileExists(atPath:Library.root.path),FileManager.default.fileExists(atPath:previous.path) {
            try Library.migrate(from:previous,to:Library.root,preferences:.standard,
                                settings:UserDefaults.standard.persistentDomain(forName:"local.planline.mac") ?? [:])
        }
    } catch {
        let message = "无法迁移本机项目库，原项目未改动。"+error.localizedDescription
        if gui {
            NSApplication.shared.setActivationPolicy(.regular)
            let alert = NSAlert(); alert.messageText = message; alert.runModal()
        } else { printJSON(["ok":false,"error":message],error:true) }
        exit(1)
    }
}
if gui {
    let application = NSApplication.shared
    let delegate = Planner()
    application.delegate = delegate
    withExtendedLifetime(delegate) { application.run() }
} else {
    signal(SIGPIPE, SIG_IGN)
    do { try cli(args) }
    catch let issue as Issue {
        var response:[String:Any] = ["ok":false,"error":issue.message]
        if let code = issue.code { response["code"] = code; response["saved"] = false }
        printJSON(response,error:true); exit(1)
    }
    catch { printJSON(["ok":false,"error":error.localizedDescription],error:true); exit(1) }
}
