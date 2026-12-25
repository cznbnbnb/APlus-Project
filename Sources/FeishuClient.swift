import Foundation
#if os(macOS)
import CryptoKit
#endif

enum FeishuFailure:LocalizedError {
    case confirmAccount, signedOut, scope, access, missingBook, missingSheet, hiddenSheet, network, unavailable, configuration, component

    var errorDescription:String? {
        switch self {
        case .confirmAccount: return "用当前账号继续同步这份计划？"
        case .signedOut: return "飞书登录已过期，请重新登录。"
        case .scope: return "飞书授权不完整，请在授权页确认表格权限。"
        case .access: return "当前账号无法访问或编辑原表，请确认协作权限。"
        case .missingBook: return "找不到原云表，文件可能已被删除或移入回收站。"
        case .missingSheet: return "原文件中的同步表已移除。同名的其他表会保留。"
        case .hiddenSheet: return "专用工作表已隐藏。可在飞书取消隐藏后再同步。"
        case .network: return "暂时无法连接飞书。请检查网络后重试。"
        case .unavailable: return "飞书未能确认操作。请先检查云表，避免重复创建。"
#if os(Windows)
        case .configuration: return "飞书接入信息不可用。请核对本机飞书配置或联系组织管理员。"
#else
        case .configuration: return "飞书接入信息不可用。请检查钥匙串访问权限或联系组织管理员。"
#endif
        case .component: return "应用内的飞书组件缺失，请重新安装完整的 APlus Project。"
        }
    }

    // The helper may prefix its JSON error with a warning. Never surface raw logs, URLs or tokens.
    static func response(_ bytes:Data) -> Self {
        guard let begin = bytes.firstIndex(of:123),let end = bytes.lastIndex(of:125),begin<end,
              let object = try? JSONSerialization.jsonObject(with:bytes[begin...end]) as? SheetJSON,
              let error = object["error"] as? SheetJSON else { return .unavailable }
        let type = error["type"] as? String ?? "", reason = error["subtype"] as? String ?? ""
        let code = error["code"] as? Int ?? 0
        let message = (error["message"] as? String ?? "").lowercased()
        if type=="network" || reason=="refresh_server_error" { return .network }
        if reason=="app_scope_not_applied", (error["missing_scopes"] as? [String])?.contains("contact:user:search") == true { return .scope }
        if type=="config" || ["app_unavailable","app_disabled","app_scope_not_applied"].contains(reason) { return .configuration }
        if type=="authentication" || reason=="user_unauthorized" { return .signedOut }
        if ["missing_scope","token_scope_insufficient"].contains(reason) { return .scope }
        if [90211,90215,1254041].contains(code) || ["sheetidnotfound","tableidnotfound","table not found","数据表不存在"].contains(where:message.contains) { return .missingSheet }
        if [1254042,1254044,1254045].contains(code) { return .unavailable }
        if type=="authorization" || [90213,90303,1061004,1254302].contains(code) || reason=="permission_denied"
            || message.contains("permission denied") || message.contains("forbidden") { return .access }
        if [1002,90214,90304,90305,131012,1061003,1061007,1310249,1254040].contains(code) || reason=="not_found"
            || ["spreadsheetnotfound","spreadsheet not found","document deleted","file deleted","is deleted","in trash","已删除","不存在"].contains(where:message.contains) {
            return .missingBook
        }
        return .unavailable
    }
}

struct FeishuAccount {
    let name:String
    let digest:Data
    let ready:Bool
}

// The embedded, publisher-signed executable has its own configuration AND credential storage.
// Never discover a helper through PATH or inherit a terminal profile, app secret or user token.
struct FeishuClient {
    let executable:URL
    let home:URL
    static let scopes = "sheets:spreadsheet.meta:read sheets:spreadsheet:read sheets:spreadsheet:write_only sheets:spreadsheet:create wiki:node:read base:app:read base:app:create base:table:read base:table:create base:table:update base:table:delete base:field:read base:field:create base:field:update base:view:read base:view:write_only base:record:read base:record:create base:record:update base:record:delete"
    static func loginScopes(people:Bool,cleanup:Bool=false) -> String {
        scopes + (people ? " contact:user:search":"") + (cleanup ? " space:document:delete drive:drive.metadata:readonly":"")
    }
#if os(Windows)
    static let bundled = appFolder.appendingPathComponent("lark-cli.exe")
#else
    static let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/lark-cli")
#endif
    init(executable:URL = FeishuClient.bundled,
         home:URL = Library.root.appendingPathComponent("Feishu",isDirectory:true)) {
        self.executable = executable
        self.home = home
    }
    var configured:Bool { FileManager.default.fileExists(atPath:home.appendingPathComponent("config.json").path) }

    func process(_ args:[String]) throws -> Process {
        guard FileManager.default.isExecutableFile(atPath:executable.path) else { throw FeishuFailure.component }
#if os(Windows)
        try FileManager.default.createDirectory(at:home,withIntermediateDirectories:true)
#else
        try FileManager.default.createDirectory(at:home,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
#endif
        let job = Process()
        job.executableURL = executable
        job.currentDirectoryURL = home
        var environment = ["HOME":home.path, "LANG":"zh_CN.UTF-8", "LARKSUITE_CLI_CONFIG_DIR":home.path,
                           "LARKSUITE_CLI_NO_UPDATE_NOTIFIER":"1", "LARKSUITE_CLI_NO_SKILLS_NOTIFIER":"1"]
#if os(Windows)
        environment["SystemRoot"] = ProcessInfo.processInfo.environment["SystemRoot"] ?? "C:\\Windows"
        for key in ["USERPROFILE","LOCALAPPDATA","APPDATA"] { environment[key] = home.path }
        environment["TEMP"] = NSTemporaryDirectory()
        environment["TMP"] = NSTemporaryDirectory()
#else
        environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
#endif
        job.environment = environment
        job.arguments = args
        job.standardInput = FileHandle.nullDevice
        return job
    }

    private func run(_ args:[String],_ input:Data? = nil,in directory:URL? = nil) throws -> SheetJSON {
        let job = try process(args), output = Pipe()
        if let directory { job.currentDirectoryURL = directory }
        job.standardOutput = output
#if os(Windows)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:temp)}
        let src = temp.appendingPathComponent("in"), dst = temp.appendingPathComponent("err")
        try (input ?? Data()).write(to:src); try Data().write(to:dst)
        let stdin = try FileHandle(forReadingFrom:src), stderr = try FileHandle(forUpdating:dst)
        defer {try? stdin.close(); try? stderr.close()}
#else
        // Anonymous files prevent pipe stalls on large plans. Never put task data in argv.
        guard let source = tmpfile() else { throw Issue("无法准备飞书同步数据。") }
        defer { fclose(source) }
        guard let error = tmpfile() else { throw Issue("无法读取飞书同步回执。") }
        defer { fclose(error) }
        let stdin = FileHandle(fileDescriptor:fileno(source),closeOnDealloc:false)
        let stderr = FileHandle(fileDescriptor:fileno(error),closeOnDealloc:false)
        if let input { try stdin.write(contentsOf:input); try stdin.seek(toOffset:0) }
#endif
        job.standardInput = stdin; job.standardError = stderr
        try job.run()
        let bytes = output.fileHandleForReading.readDataToEndOfFile()
        job.waitUntilExit()
        if job.terminationStatus != 0 {
            try stderr.seek(toOffset:0)
            let failure = FeishuFailure.response(stderr.readDataToEndOfFile())
            throw failure == .unavailable ? FeishuFailure.response(bytes):failure
        }
        guard let result = try? JSONSerialization.jsonObject(with:bytes) as? SheetJSON else { throw FeishuFailure.unavailable }
        if result["ok"] as? Bool == false { throw FeishuFailure.response(bytes) }
        return result
    }

    func account() throws -> FeishuAccount? {
        guard configured else { return nil }
        let status = try run(["auth","status","--json"])
        guard let identities = status["identities"] as? SheetJSON,let user = identities["user"] as? SheetJSON else {
            throw FeishuFailure.configuration
        }
        guard let id = user["openId"] as? String,!id.isEmpty else { return nil }
        let name = (user["userName"] as? String)?.clean ?? ""
        return FeishuAccount(name:name.isEmpty ? "飞书用户":name,digest:Data(SHA256.hash(data:Data(id.utf8))),
                             ready:user["available"] as? Bool == true)
    }

    func logout() throws {
        let receipt = try run(["auth","logout","--json"])
        guard receipt["ok"] as? Bool == true,try account()==nil else { throw Issue("尚未确认退出，请重新检查飞书账号。") }
    }

    func call(_ args:[String],_ input:Data? = nil) throws -> SheetJSON {
        var command = ["wiki","base","drive","api","contact"].contains(args[0]) ? args:["sheets"]+args
        // Base's batch commands accept @file, but unlike Sheets they don't accept stdin.
        // Keep task content out of process arguments and remove it on every exit path.
        var directory:URL?
        defer {
            if let directory {
                do { try FileManager.default.removeItem(at:directory) }
                catch { NSLog("未能清理飞书同步临时文件") }
            }
        }
        if command[0]=="base",let input {
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("aplus-"+UUID().uuidString)
#if os(Windows)
            try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:false)
#else
            try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
#endif
            directory = temp
            let file = temp.appendingPathComponent("payload.json")
            guard FileManager.default.createFile(atPath:file.path,contents:input,attributes:[.posixPermissions:0o600]) else {
                throw Issue("无法准备多维表格数据。")
            }
            command += ["--json","@"+file.lastPathComponent]
        }
        let result = try run(command+["--as","user","--format","json"],directory == nil ? input:nil,in:directory)
        guard result["ok"] as? Bool == true,let data = result["data"] as? SheetJSON,
              (data["ignored_fields"] as? [Any])?.isEmpty != false,
              data["partial_success"] as? Bool != true, data["status"] as? String != "partial_success" else {
            throw Issue("飞书未确认全部操作。请检查云表，本次未更新同步记录。")
        }
        return data
    }
}
