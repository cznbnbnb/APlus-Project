import Foundation
import APlusNative
apInit()
var args = Array(CommandLine.arguments.dropFirst())
let tagged = args.first == "--agent"
if tagged { args.removeFirst(); if args.isEmpty { args = ["--help"] } }
Library.agentCommand = tagged || ProcessInfo.processInfo.environment["APLUS_PROJECT_AGENT"] == "1"
func failure(_ error:Error)->[String:Any] {
    var reply:[String:Any] = ["ok":false,"error":(error as? Issue)?.message ?? error.localizedDescription,"saved":false]
    if let code = (error as? Issue)?.code { reply["code"]=code }
    return reply
}
if args.first == "--desktop" {
    while let line = readLine() {
        do {
            guard let req = try JSONSerialization.jsonObject(with:Data(line.utf8)) as? SheetJSON else {throw Issue("请求格式错误。")}
            FileHandle.standardOutput.write(try desktopResponse(req))
        } catch { printJSON(failure(error)) }
    }
} else {
    do { try cli(args) }
    catch { printJSON(failure(error),error:true); exit(1) }
}
