import Foundation
import APlusNative

let appVersion = "2.16.1"

let appFolder = URL(fileURLWithPath:CommandLine.arguments[0]).standardizedFileURL.deletingLastPathComponent()
enum SHA256 {
    static func hash(data:Data) -> [UInt8] {
        var bytes = [UInt8](repeating:0,count:32)
        data.withUnsafeBytes { apHash($0.bindMemory(to:UInt8.self).baseAddress,$0.count,&bytes) }
        return bytes
    }
}
func acquireLock(_ name:String,wait:Bool = true) -> UnsafeMutableRawPointer? {
    apLock("Local\\APlus-" + Data(name.utf8).projectRevision,wait ? 1:0)
}
func releaseLock(_ mutex:UnsafeMutableRawPointer) { apUnlock(mutex) }
func lzfse(_ input:Data,encode:Bool) throws -> Data {
    var capacity = max(1024, input.count * (encode ? 1:3) + 64)
    while capacity <= 536870912 {
        var dest = Data(count:capacity)
        let count = dest.withUnsafeMutableBytes { buf in
            input.withUnsafeBytes { src in
                let target = buf.bindMemory(to:UInt8.self).baseAddress, source = src.bindMemory(to:UInt8.self).baseAddress
                return encode ? lzfse_encode_buffer(target,capacity,source,src.count,nil)
                    : lzfse_decode_buffer(target,capacity,source,src.count,nil)
            }
        }
        if count>0 && count<capacity {return dest.prefix(count)}
        if !encode && count==0 {break}
        capacity *= 2
    }
    throw Issue("无法读取或保存压缩的历史版本。")
}
func windowsText(_ data:Data)->String? {
    var out = [UInt16](repeating:0,count:data.count)
    let n=data.withUnsafeBytes { apGB($0.bindMemory(to:UInt8.self).baseAddress,Int32(data.count),&out) }
    return n==0 ? nil:String(decoding:out.prefix(Int(n)),as:UTF16.self)
}
func windowsTool(_ args:[String],wait:Bool = true) throws {
    let job = Process()
    job.executableURL = appFolder.appendingPathComponent("APlus Project.exe")
    job.arguments = args
    job.standardInput = FileHandle.nullDevice
    job.standardOutput = FileHandle.nullDevice
    job.standardError = FileHandle.nullDevice
    try job.run()
    if wait {
        job.waitUntilExit()
        try require(job.terminationStatus == 0,"文件转换失败。请检查源文件格式和目标目录。")
    }
}
func windowsPDF(_ plan:Plan,_ s:Schedule,brief:[Int]? = nil) throws ->Data {
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:temp)}
    let source = temp.appendingPathComponent("source.json"), output = temp.appendingPathComponent("out.pdf")
    var data = try present(plan,s)
    if let brief {data["brief"]=brief}
    try JSONSerialization.data(withJSONObject:data).write(to:source)
    try windowsTool(["--pdf",source.path,output.path])
    return try Data(contentsOf:output)
}
struct AgentTools {
    let installed:Bool
    let message:String
    let skill:URL
    let cli:URL
    init(install:Bool) throws {
        let fm = FileManager.default
        let home = URL(fileURLWithPath:ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory())
        skill = home.appendingPathComponent(".agents/skills/aplus-project/SKILL.md")
        cli = home.appendingPathComponent(".local/bin/aplus-project.cmd")
        let source = appFolder.appendingPathComponent("Skills/aplus-project/SKILL.md")
        let script = Data(("@echo off\r\n@rem APlus Windows launcher\r\n@setlocal\r\n@for /f \"tokens=2 delims=:\" %%a in ('chcp') do @set APLUS_CP=%%a\r\n@chcp 65001 >nul\r\n@\""+appFolder.appendingPathComponent("aplus-project.exe").path.replacingOccurrences(of:"%",with:"%%")+"\" %*\r\n@set APLUS_RESULT=%errorlevel%\r\n@chcp %APLUS_CP% >nul\r\n@exit /b %APLUS_RESULT%\r\n").utf8)
        let content = try Data(contentsOf:source)
        let agent = skill.deletingLastPathComponent().appendingPathComponent("agents/openai.yaml")
        let metadata = try Data(contentsOf:source.deletingLastPathComponent().appendingPathComponent("agents/openai.yaml"))
        if install {
            // Only upgrade unmodified Windows skills from earlier builds. Preserve user edits.
            let stockWindowsSkills:Set<String> = [
                "be0c386dcb7f729e80ebfd009a6f3870951fd7945677b0e77f60054818be78ad",
                "cfda915ba6e48203949a510348c8e4167727076f56cc0713960979fcd633ce75",
                "b05d8175570c04a6aefced9b80185cb658f60bdbf3180b0ad17f1085ed68645d",
                "d50d2e0a650c660bdd929c861132574505d044da6301e1868b3bdca59ebe62d7",
                "12d51b0a553a4335243405c008909f1b689a42e05e0bdf84161afd0cd4ceb48b"
            ]
            if let old = try? Data(contentsOf:skill),old != content,!stockWindowsSkills.contains(old.projectRevision) {throw Issue("本地技能已有自定义内容，未覆盖。",code:"agent_install_failed")}
            if let old = try? String(contentsOf:cli,encoding:.utf8),!old.hasPrefix("@echo off\r\n@rem APlus Windows launcher\r\n"){throw Issue("已有同名启动脚本，未覆盖。",code:"agent_install_failed")}
            for (file,bytes) in [(skill,content),(cli,script),(agent,metadata)] where (try? Data(contentsOf:file)) != bytes {
                if file==agent && fm.fileExists(atPath:agent.path) {continue}
                try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
                try bytes.write(to:file,options:.atomic)
            }
        }
        installed = (try? Data(contentsOf:cli))==script && (try? Data(contentsOf:skill))==content
        message = installed ? "本机命令和技能已就绪。":"可安装本机命令与 Agent 技能。"
    }
}
