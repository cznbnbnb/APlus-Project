import Foundation
#if os(Windows)
import APlusNative
#else
import SQLite3
import CryptoKit
#endif

// The previous file suffix is accepted on input only.
let legacyExtension = "planline"

struct Workspace: Codable, Equatable {
    var selected:Int?
    var selection:Set<Int>
    var column:Column
    var collapsed:Set<GroupKey>
    var query:String
    var filter:String
    var scrollX:CGFloat
    var scrollY:CGFloat
    var chartScroll:CGFloat
    var folded:Set<Int>?
    var zoom:CGFloat?
    var pageZoom:CGFloat?
    var trackingColumn:Column?
    var hideCompleted:Bool?
    var replayMarks:ReplayMarks.Snapshot?
}

enum ProjectList:String {
    case recent = "从最近项目移除"
    case starred = "取消星标"
    case collection = "移出合集"
}

struct ProjectEntry {
    let file:URL
    let name:String
    let count:Int
    let end:String
    let opened:Date
    let modified:Date
    let pinned:Bool
    let exists:Bool
    let collection:String
    var unreadChange = false
    var recent:Bool { opened.timeIntervalSince1970>0 }
    var draft:Bool { Library.isDraft(file) }
    var object:[String:Any] {
        let iso = ISO8601DateFormatter()
        var data:[String:Any] = ["file":file.path,"name":name,"count":count,"end":end,"starred":pinned,"recent":recent,"draft":draft,
                                "exists":exists,"modified":iso.string(from:modified)]
#if os(Windows)
        data["file"] = file.path.replacingOccurrences(of:"/",with:"\\")
        data["unreadChange"] = unreadChange
#endif
        data["opened"] = recent ? iso.string(from:opened) as Any:NSNull()
        if !collection.isEmpty { data["collection"] = collection }
        return data
    }
}

struct Revision {
    let number:Int
    let created:Date
    let source:String
    let summary:String
    var object:[String:Any] {
        ["version":number,"created":ISO8601DateFormatter().string(from:created),"source":source,"summary":summary]
    }
}

private func text(_ s:OpaquePointer,_ col:Int32) -> String {
    String(cString:sqlite3_column_text(s,col))
}
private func blob(_ s:OpaquePointer,_ col:Int32) -> Data {
    Data(bytes:sqlite3_column_blob(s,col),count:Int(sqlite3_column_bytes(s,col)))
}

// The local index, cloud bindings and compressed snapshots live here. A project, including
// its baseline, is always an independent, human-readable .aproj document.
final class Library {
    static var agentCommand = false
    static let root:URL = {
        if let override = ProcessInfo.processInfo.environment["APLUS_PROJECT_HOME"], !override.isEmpty { return fileURL(override) }
#if os(Windows)
        return URL(fileURLWithPath:ProcessInfo.processInfo.environment["LOCALAPPDATA"] ?? NSHomeDirectory(),isDirectory:true)
            .appendingPathComponent("APlus Project",isDirectory:true)
#else
        return FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("APlus Project",isDirectory:true)
#endif
    }()
    static let drafts = root.appendingPathComponent("Drafts",isDirectory:true)
    static func draftFile() -> URL { drafts.appendingPathComponent(UUID().uuidString+".aproj") }
    static func isDraft(_ file:URL) -> Bool { file.deletingLastPathComponent().path == drafts.path }
    private let db:OpaquePointer
    private var failure:Issue { Issue("本地项目库操作失败。"+String(cString:sqlite3_errmsg(db))) }

    init(at folder:URL = Library.root) throws {
        try FileManager.default.createDirectory(at:folder.appendingPathComponent("Drafts"),withIntermediateDirectories:true)
        var con:OpaquePointer?
        let code = sqlite3_open(folder.appendingPathComponent("library.sqlite3").path,&con)
        guard code == SQLITE_OK, let con else {
            if let con { sqlite3_close(con) }
            throw Issue("无法打开本地项目库。请检查 \(Self.root.path) 是否可写。")
        }
        db = con
        sqlite3_busy_timeout(db,3000)
        try execute("""
            CREATE TABLE IF NOT EXISTS projects (
              id INTEGER PRIMARY KEY, path TEXT UNIQUE NOT NULL, name TEXT NOT NULL, tasks INTEGER NOT NULL,
              finish TEXT NOT NULL, opened REAL NOT NULL, modified REAL NOT NULL, pinned INTEGER NOT NULL DEFAULT 0,
              hidden INTEGER NOT NULL DEFAULT 0, workspace BLOB
            )
            """)
        try execute("CREATE TABLE IF NOT EXISTS collections (project INTEGER PRIMARY KEY, label TEXT NOT NULL)")
        try execute("CREATE TABLE IF NOT EXISTS feishu (project INTEGER PRIMARY KEY, binding BLOB NOT NULL)")
        try execute("""
            CREATE TABLE IF NOT EXISTS revisions (
              project INTEGER NOT NULL, number INTEGER NOT NULL, created REAL NOT NULL,
              source TEXT NOT NULL, summary TEXT NOT NULL, digest BLOB NOT NULL, snapshot BLOB NOT NULL,
              PRIMARY KEY(project,number)
            )
            """)
        // Reuse revision snapshots. Only the local grouping, read state and explicit
        // move targets are extra. Opening an old library never marks old edits unread.
        try execute("""
            CREATE TABLE IF NOT EXISTS replay_events (
              project INTEGER NOT NULL, number INTEGER NOT NULL, first INTEGER NOT NULL,
              seen INTEGER NOT NULL DEFAULT 0, moved BLOB, PRIMARY KEY(project,number)
            )
            """)
        try execute("""
            CREATE TABLE IF NOT EXISTS replay_visits (
              project INTEGER PRIMARY KEY, previous INTEGER, current INTEGER NOT NULL
            )
            """)
    }
    deinit { sqlite3_close(db) }

    // Import a copy on first launch. Drafts use new paths, while explicit user files stay in place.
    static func migrate(from previous:URL,to destination:URL,preferences:UserDefaults,settings:[String:Any]) throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath:destination.path),fm.fileExists(atPath:previous.path) else { return }
        let stage = destination.deletingLastPathComponent().appendingPathComponent(".APlusUpgrade-"+UUID().uuidString)
        try fm.copyItem(at:previous,to:stage)
        let oldDrafts = previous.appendingPathComponent("Drafts",isDirectory:true)
        let pending = stage.appendingPathComponent("Drafts",isDirectory:true)
        let final = destination.appendingPathComponent("Drafts",isDirectory:true)
        func mapped(_ file:URL) -> URL {
            guard file.deletingLastPathComponent().path == oldDrafts.path else { return file }
            return final.appendingPathComponent(file.deletingPathExtension().lastPathComponent).appendingPathExtension("aproj")
        }
        do {
            let copy = try Library(at:stage)
            try copy.transaction {
                for url in try fm.contentsOfDirectory(at:pending,includingPropertiesForKeys:nil) where url.pathExtension == legacyExtension {
                    let old = oldDrafts.appendingPathComponent(url.lastPathComponent)
                    try fm.moveItem(at:url,to:pending.appendingPathComponent(mapped(old).lastPathComponent))
                }
                let paths = try copy.rows("SELECT path FROM projects") { URL(fileURLWithPath:text($0,0)) }
                for file in paths where file.deletingLastPathComponent().path == oldDrafts.path {
                    try copy.execute("UPDATE projects SET path=? WHERE path=?",[mapped(file).path,file.path])
                }
            }
            let session = stage.appendingPathComponent("recovery.json")
            if fm.fileExists(atPath:session.path) {
                let bytes = try Data(contentsOf:session)
                if var state = try? JSONDecoder().decode(Recovery.self,from:bytes) {
                    state.file = state.file.map(mapped)
                    try encoder.encode(state).write(to:session,options:.atomic)
                }
            }
            try fm.moveItem(at:stage,to:destination)
        } catch {
            if fm.fileExists(atPath:stage.path) { try fm.removeItem(at:stage) }
            throw error
        }
        for key in ["theme","defaultLayout","resumeLast","migratedRecent"] {
            if let value = settings[key] { preferences.set(value,forKey:key) }
        }
        if let file = settings["lastFile"] as? String { preferences.set(mapped(fileURL(file)).path,forKey:"lastFile") }
    }

#if os(Windows)
    // Only read a user-selected backup. Every imported document gets a new local
    // identity. Never copy the Feishu sign-in profile or write into the backup.
    func importBackup(_ backup:URL) throws -> (Int,Int) {
        try require(backup.lastPathComponent.lowercased()=="library.sqlite3" && backup.deletingLastPathComponent().standardizedFileURL != Self.root.standardizedFileURL,
                    "请选择其他设备的 library.sqlite3 备份。")
        var source:OpaquePointer?
        let code = sqlite3_open_v2(backup.path,&source,SQLITE_OPEN_READONLY,nil)
        defer {if let source {sqlite3_close(source)}}
        guard code==SQLITE_OK,let source else {throw Issue("无法读取备份库。")}
        var files=[URL](), n=0
        func scan(_ sql:String,_ visit:(OpaquePointer)throws->Void) throws {
            var cursor:OpaquePointer?
            guard sqlite3_prepare_v2(source,sql,-1,&cursor,nil)==SQLITE_OK,let cursor else {throw Issue("备份库结构不兼容。")}
            defer {sqlite3_finalize(cursor)}
            while true {
                let state=sqlite3_step(cursor)
                if state==SQLITE_DONE {break}
                guard state==SQLITE_ROW else {throw Issue("备份库读取失败。")}
                try visit(cursor)
            }
        }
        try scan("BEGIN") {_ in}
        do {
            try transaction {
                try scan("SELECT id,path,pinned,opened,COALESCE((SELECT label FROM collections WHERE project=id),'') FROM projects WHERE hidden=0") { row in
                    let oldID=sqlite3_column_int64(row,0), oldPath=text(row,1)
                    let dest=Self.draftFile()
                    var latest:Data?, records=[(Int,Double,String,String,Data,Data)]()
                    try scan("SELECT number,created,source,summary,digest,snapshot FROM revisions WHERE project=\(oldID) ORDER BY number") { s in
                        let data=blob(s,5), hash=blob(s,4)
                        let raw=try lzfse(data,encode:false)
                        try require(Data(SHA256.hash(data:raw))==hash,"备份历史校验失败，已取消导入。")
                        _=try readPlan(raw)
                        records.append((Int(sqlite3_column_int64(s,0)),sqlite3_column_double(s,1),text(s,2),text(s,3),hash,data))
                        latest=raw
                    }
                    if let name=oldPath.split(separator:"/").last,oldPath.contains("/Drafts/"),name.hasSuffix(".aproj"),!name.contains("\\"),!name.contains(":") {
                        let location=backup.deletingLastPathComponent().appendingPathComponent("Drafts").appendingPathComponent(String(name))
                        if FileManager.default.fileExists(atPath:location.path) {latest=try Data(contentsOf:location)}
                    }
                    guard let data=latest else {return}
                    let (p,s)=try readScheduledPlan(data)
                    try data.write(to:dest,options:.withoutOverwriting);files.append(dest)
                    try execute("INSERT INTO projects(path,name,tasks,finish,opened,modified,pinned) VALUES(?,?,?,?,?,?,?)",
                        [dest.path,p.name,p.tasks.count,s.end.description,sqlite3_column_double(row,3),Date().timeIntervalSince1970,Int(sqlite3_column_int(row,2))])
                    let id=try projectID(for:dest)
                    for (num,date,origin,summary,hash,compressed) in records {
                        try execute("INSERT INTO revisions VALUES(?,?,?,?,?,?,?)",[id,num,date,origin,summary,hash,compressed]);n+=1
                    }
                    if !text(row,4).isEmpty {try execute("INSERT INTO collections VALUES(?,?)",[id,text(row,4)])}
                    try scan("SELECT binding FROM feishu WHERE project=\(oldID)") { s in
                        var binding=try JSONDecoder().decode(FeishuBinding.self,from:blob(s,0))
                        _=try FeishuBinding.bookURL(binding.book,base:binding.isBase)
                        binding.pendingRemoval=nil
                        try bindFeishu(binding,for:dest)
                    }
                }
            }
        } catch {
            for f in files {try? FileManager.default.removeItem(at:f)}
            throw error
        }
        return (files.count,n)
    }
#endif

    private func rows<T>(_ sql:String,_ args:[Any] = [],_ read:(OpaquePointer)throws->T) throws -> [T] {
        var statement:OpaquePointer?
        guard sqlite3_prepare_v2(db,sql,-1,&statement,nil) == SQLITE_OK, let statement else { throw failure }
        defer { sqlite3_finalize(statement) }
        let copy = unsafeBitCast(-1,to:sqlite3_destructor_type.self)
        for (index,value) in args.enumerated() {
            let slot = Int32(index+1), code:Int32
            switch value {
            case let data as Data:
                code = data.withUnsafeBytes { sqlite3_bind_blob(statement,slot,$0.baseAddress,Int32($0.count),copy) }
            case let str as String: code = sqlite3_bind_text(statement,slot,str,-1,copy)
            case let number as Int: code = sqlite3_bind_int64(statement,slot,Int64(number))
            case let real as Double: code = sqlite3_bind_double(statement,slot,real)
            default: preconditionFailure("Unsupported SQLite binding")
            }
            if code != SQLITE_OK { throw failure }
        }
        var result = [T]()
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: result.append(try read(statement))
            case SQLITE_DONE: return result
            default: throw failure
            }
        }
    }
    private func execute(_ sql:String,_ args:[Any] = []) throws {
        _ = try rows(sql,args) { _ in () }
    }
    private func transaction(_ body:() throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try body()
            try execute("COMMIT")
        } catch {
            try execute("ROLLBACK")
            throw error
        }
    }

    func projects(includeUnlisted:Bool = false) throws -> [ProjectEntry] {
        try rows("""
            SELECT path,name,tasks,finish,opened,modified,pinned,COALESCE(label,''),
              (SELECT seen=0 FROM replay_events WHERE project=projects.id ORDER BY number DESC LIMIT 1)
            FROM projects
            LEFT JOIN collections ON project=id
            WHERE hidden=0 AND (opened>0 OR pinned=1 OR label IS NOT NULL OR instr(path,?)=1 OR ?=1)
            ORDER BY opened DESC,id DESC
            """,[Self.drafts.path+"/",includeUnlisted ? 1:0]) { row in
            let path = text(row,0)
            return ProjectEntry(file:URL(fileURLWithPath:path),name:text(row,1),count:Int(sqlite3_column_int64(row,2)),
                                end:text(row,3),opened:Date(timeIntervalSince1970:sqlite3_column_double(row,4)),
                                modified:Date(timeIntervalSince1970:sqlite3_column_double(row,5)),
                                pinned:sqlite3_column_int(row,6) != 0,exists:FileManager.default.fileExists(atPath:path),
                                collection:text(row,7),unreadChange:sqlite3_column_int(row,8) != 0)
        }
    }
    func setPin(_ value:Bool,for url:URL) throws {
        try execute("UPDATE projects SET pinned=? WHERE path=?",[value ? 1 : 0,url.path])
    }
    func hideTrashedDraft(_ url:URL) throws {
        try execute("UPDATE projects SET opened=0,hidden=1 WHERE path=?",[url.path])
    }

    // List membership is independent of the document, its workspace and its revisions.
    func changeMembership(_ list:ProjectList,entries:[ProjectEntry],restore:Bool,register:[ProjectEntry] = []) throws {
        try transaction {
            for entry in register {
                try execute("""
                    INSERT INTO projects(path,name,tasks,finish,opened,modified) VALUES(?,?,?,?,0,?)
                    ON CONFLICT(path) DO UPDATE SET hidden=0
                    """,[entry.file.path,entry.name,entry.count,entry.end,entry.modified.timeIntervalSince1970])
            }
            for entry in entries {
                let path = entry.file.path
                switch list {
                case .recent:
                    if restore {
                        try execute("UPDATE projects SET opened=? WHERE path=? AND opened=0",[entry.recent ? entry.opened.timeIntervalSince1970:Date().timeIntervalSince1970,path])
                    } else {
                        try execute("UPDATE projects SET opened=0 WHERE path=?",[path])
                    }
                case .starred: try setPin(restore,for:entry.file)
                case .collection:
                    if restore {
                        try execute("INSERT OR IGNORE INTO collections(project,label) SELECT id,? FROM projects WHERE path=?",[entry.collection,path])
                    } else {
                        try execute("DELETE FROM collections WHERE project=(SELECT id FROM projects WHERE path=?)",[path])
                    }
                }
            }
        }
    }

    // Register a batch without overwriting any document or pushing unopened
    // projects to the top of Recents. Snapshot and membership commit together.
    func collect(_ files:[URL],label:String,dry:Bool) throws -> Int {
        try require(!label.isEmpty && label.count<=80 && !files.isEmpty,"请指定合集名称和要加入的 .aproj 文件。")
        let documents = try files.map { file in
            try require(file.pathExtension.lowercased()=="aproj" && !Self.isDraft(file),"请选择正式的 .aproj 文件。")
            let data = try Data(contentsOf:file), (plan,schedule) = try readScheduledPlan(data)
            let modified = try file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate ?? Date()
            return (file,data,plan,schedule.end,modified)
        }
        if !dry {
            try transaction {
                for (file,data,plan,end,modified) in documents {
                    try record(plan,end:end,file:file,bytes:data,previous:nil,source:"导入合集",summary:label,
                               forceVersion:false,modified:modified,collection:label)
                }
            }
        }
        return documents.reduce(0) { $0+$1.2.tasks.count }
    }
    func workspace(for url:URL) throws -> Workspace? {
        try rows("SELECT workspace FROM projects WHERE path=? AND workspace IS NOT NULL",[url.path]) {
            var scene = try JSONDecoder().decode(Workspace.self,from:blob($0,0))
            if let c = scene.trackingColumn { scene.column = c; scene.trackingColumn = nil }
            return scene
        }.first
    }
    func store(_ scene:Workspace,for url:URL) throws {
        var stored = scene
        if scene.column == .actual || scene.column == .remaining {
            stored.trackingColumn = scene.column; stored.column = .title
        }
        try execute("UPDATE projects SET workspace=? WHERE path=?",[try encoder.encode(stored),url.path])
    }
    // The link follows a draft when it is saved. It never travels in an exported project.
    func projectID(for url:URL) throws -> Int {
        guard let id = try rows("SELECT id FROM projects WHERE path=?",[url.path],{ Int(sqlite3_column_int64($0,0)) }).first else {
            throw Issue("请先保存本地计划。")
        }
        return id
    }
    func projectFile(_ id:Int) throws -> URL {
        guard let path = try rows("SELECT path FROM projects WHERE id=?",[id],{ text($0,0) }).first else {
            throw Issue("本机项目已被移除，未绑定飞书表格。")
        }
        return URL(fileURLWithPath:path)
    }
    func feishu(for url:URL) throws -> FeishuBinding? {
        try rows("SELECT binding FROM feishu JOIN projects ON projects.id=feishu.project WHERE path=?",[url.path]) {
            try JSONDecoder().decode(FeishuBinding.self,from:blob($0,0))
        }.first
    }
    func bindFeishu(_ binding:FeishuBinding?,for url:URL) throws {
        if let binding {
            try execute("INSERT OR REPLACE INTO feishu(project,binding) SELECT id,? FROM projects WHERE path=?",
                        [try encoder.encode(binding),url.path])
            try require(sqlite3_changes(db)==1,"请先保存本地计划，再绑定飞书表格。")
        } else {
            try execute("DELETE FROM feishu WHERE project=(SELECT id FROM projects WHERE path=?)",[url.path])
        }
    }
    func revisions(_ url:URL) throws -> [Revision] {
        try rows("""
            SELECT number,created,source,summary FROM revisions
            WHERE project=(SELECT id FROM projects WHERE path=?) ORDER BY number DESC
            """,[url.path]) { row in
            Revision(number:Int(sqlite3_column_int64(row,0)),created:Date(timeIntervalSince1970:sqlite3_column_double(row,1)),
                     source:text(row,2),summary:text(row,3))
        }
    }
    func replayNotice(_ file:URL,at revision:Int? = nil) throws -> ReplayNotice? {
        var args:[Any] = [file.path]
        if let revision { args.append(revision) }
        let clause = revision == nil ? "" : " AND e.number=?"
        return try rows("""
            SELECT e.first,e.number,e.seen,r.source FROM replay_events e
            JOIN revisions r USING(project,number)
            WHERE e.project=(SELECT id FROM projects WHERE path=?)\(clause)
            ORDER BY e.number DESC LIMIT 1
            """,args) { row in
            ReplayNotice(first:Int(sqlite3_column_int64(row,0)),last:Int(sqlite3_column_int64(row,1)),
                         seen:Int(sqlite3_column_int(row,2)),source:text(row,3))
        }.first
    }
    func readReplay(_ file:URL,through number:Int) throws {
        try execute("UPDATE replay_events SET seen=1 WHERE project=(SELECT id FROM projects WHERE path=?) AND number=? AND seen=0",
                    [file.path,number])
    }
    // Only a real foreground visit advances this cursor. A file watcher, a CLI
    // save or opening the report can update the library without advancing it.
    func visit(_ file:URL,displaying bytes:Data) throws {
        try execute("""
            INSERT INTO replay_visits(project,current)
            SELECT project,number FROM revisions
            WHERE project=(SELECT id FROM projects WHERE path=?) AND digest=?
            ORDER BY number DESC LIMIT 1
            ON CONFLICT(project) DO UPDATE SET previous=current,current=excluded.current
            """,[file.path,Data(SHA256.hash(data:bytes))])
    }
    func replayTimeline(_ file:URL) throws -> ReplayTimeline {
        let visits = try rows("""
            SELECT previous,current FROM replay_visits WHERE project=(SELECT id FROM projects WHERE path=?)
            """,[file.path]) { row in
            (sqlite3_column_type(row,0) == SQLITE_NULL ? nil:Int(sqlite3_column_int64(row,0)),Int(sqlite3_column_int64(row,1)))
        }.first
        return ReplayTimeline(versions:try revisions(file).reversed(),previous:visits?.0,current:visits?.1)
    }
    func replayVersions(_ file:URL,from first:Int,through last:Int,scope:ReplayScope = .events) throws -> [ReplayVersion] {
        let clause:String
        var args:[Any] = [file.path,first,last]
        switch scope {
        case .events: clause = "AND (e.number IS NOT NULL OR r.number=?)"; args.append(last)
        case .ai: clause = "AND r.source GLOB 'AI · *'"
        case .all: clause = ""
        }
        return try rows("""
            SELECT r.number,r.created,r.source,r.summary,e.moved FROM revisions r
            LEFT JOIN replay_events e USING(project,number)
            WHERE r.project=(SELECT id FROM projects WHERE path=?) AND r.number BETWEEN ? AND ?
            \(clause) ORDER BY r.number
            """,args) { row in
            let revision = Revision(number:Int(sqlite3_column_int64(row,0)),created:Date(timeIntervalSince1970:sqlite3_column_double(row,1)),
                                    source:text(row,2),summary:text(row,3))
            let moved = sqlite3_column_type(row,4) == SQLITE_NULL ? nil : try JSONDecoder().decode(Set<Int>.self,from:blob(row,4))
            return ReplayVersion(revision:revision,moved:moved)
        }
    }
    func syncVersions(of project:Int,from source:Data,before snapshot:Data) throws -> [Int] {
        // Include the last receipt so a changed hierarchy can be checked by
        // task ID. Never use an older rollback or edits made during publication.
        try rows("""
            SELECT number FROM revisions WHERE project=?
            AND number>=(SELECT MAX(number) FROM revisions WHERE project=? AND digest=?)
            AND number<(SELECT MAX(number) FROM revisions WHERE project=? AND digest=?)
            ORDER BY number DESC
            """,[project,project,source,project,snapshot]) { Int(sqlite3_column_int64($0,0)) }
    }
    func exportBase(_ digest:Data,file:URL,current:Plan,bytes:Data?) throws -> Plan {
        if Data(SHA256.hash(data:try bytes ?? current.fileData())) == digest { return current }
        let number = try rows("""
            SELECT number FROM revisions WHERE project=(SELECT id FROM projects WHERE path=?) AND digest=?
            ORDER BY number DESC LIMIT 1
            """,[file.path,digest]) { Int(sqlite3_column_int64($0,0)) }.first
        guard let number else { throw Issue("本机没有这份表格的导出版本，无法核对同一项目。请回到原计划，或另行导入。") }
        return try version(number,of:file)
    }
    func version(_ number:Int,of url:URL) throws -> Plan {
        try scheduledVersion(number,of:url).plan
    }
    func scheduledVersion(_ number:Int,of url:URL) throws -> (plan:Plan,schedule:Schedule) {
        let payload = try rows("""
            SELECT snapshot FROM revisions WHERE project=(SELECT id FROM projects WHERE path=?) AND number=?
            """,[url.path,number]) { blob($0,0) }.first
        guard let payload else { throw Issue("本机未找到版本 V\(number)。") }
#if os(Windows)
        return try readScheduledPlan(lzfse(payload,encode:false))
#else
        return try readScheduledPlan((payload as NSData).decompressed(using:.lzfse) as Data)
#endif
    }

    // Called inside one database transaction. Capture the preimage as well when
    // upgrading a 1.x file or editing a file changed outside APlus Project.
    private func record(_ plan:Plan,end:Day,file:URL,bytes:Data,previous:Data?,source:String,
                        summary:String,forceVersion:Bool,modified:Date,collection:String? = nil,moved:Set<Int>? = nil) throws {
        let now = Date().timeIntervalSince1970
        let pending = !plan.tasks.isEmpty && plan.tasks.allSatisfy { $0.unscheduled == true || !$0.links.isEmpty }
        try execute("""
            INSERT INTO projects(path,name,tasks,finish,opened,modified) VALUES(?,?,?,?,?,?)
            ON CONFLICT(path) DO UPDATE SET name=excluded.name,tasks=excluded.tasks,finish=excluded.finish,
              opened=CASE WHEN excluded.opened=0 THEN projects.opened ELSE excluded.opened END,modified=excluded.modified,hidden=0
            """,[file.path,plan.name,plan.tasks.count,pending ? "日期待排":end.description,collection == nil ? now:0,modified.timeIntervalSince1970])
        let project = try rows("SELECT id FROM projects WHERE path=?",[file.path]) { Int(sqlite3_column_int64($0,0)) }[0]
        if let collection {
            try execute("INSERT OR REPLACE INTO collections(project,label) VALUES(?,?)",[project,collection])
        }
        let last = try rows("SELECT number,digest FROM revisions WHERE project=? ORDER BY number DESC LIMIT 1",[project]) {
            (Int(sqlite3_column_int64($0,0)),blob($0,1))
        }.first
        var number = last?.0 ?? 0, digest = last?.1
        func append(_ data:Data,source:String,summary:String,force:Bool = false,targets:Set<Int>? = nil) throws {
            let hash = Data(SHA256.hash(data:data))
            if !force && digest == hash { return }
            let changed = digest != nil && digest != hash
            digest = hash; number += 1
            let cli = source.hasPrefix("CLI · ")
            let origin = cli && Self.agentCommand ? "AI · "+source.dropFirst(6) : source
#if os(Windows)
            let snapshot = try lzfse(data,encode:true)
#else
            let snapshot = try (data as NSData).compressed(using:.lzfse) as Data
#endif
            try execute("INSERT INTO revisions VALUES(?,?,?,?,?,?,?)",
                        [project,number,now,origin,summary,hash,snapshot])
            guard changed else { return }
            if cli || source == "文件" || source.hasPrefix("AI · ") {
                let lastUnread = try rows("SELECT first,seen FROM replay_events WHERE project=? ORDER BY number DESC LIMIT 1",[project]) {
                    sqlite3_column_int($0,1) == 0 ? Int(sqlite3_column_int64($0,0)) : number
                }.first
                try execute("INSERT INTO replay_events(project,number,first) VALUES(?,?,?)",[project,number,lastUnread ?? number])
                if let targets {
                    try execute("UPDATE replay_events SET moved=? WHERE project=? AND number=?",[try encoder.encode(targets),project,number])
                }
            } else if summary != "调整排版" {
                try execute("UPDATE replay_events SET seen=2 WHERE project=? AND number=(SELECT max(number) FROM replay_events WHERE project=?)",
                            [project,project])
            }
        }
        if let previous, previous != bytes {
            try append(previous,source:"文件",summary:number == 0 ? "初始计划" : "外部修改")
        }
        try append(bytes,source:source,summary:summary,force:forceVersion,targets:moved)
    }

    @discardableResult
    func opened(_ plan:Plan,end:Day,file:URL,bytes:Data) throws -> Bool {
        let modified = try file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate ?? Date()
        var current = false
        try transaction {
            // A second CLI commit may have completed while the UI scheduled the
            // first one. Never append that earlier snapshot as a new file edit.
            guard try Data(contentsOf:file)==bytes else { return }
            current = true
            try record(plan,end:end,file:file,bytes:bytes,previous:nil,source:"文件",
                       summary:"从磁盘打开",forceVersion:false,modified:modified)
        }
        return current
    }

    @discardableResult
    func save(_ plan:Plan,end:Day,to file:URL,expected:Data? = nil,replace:Bool = false,
              source:String,summary:String,forceVersion:Bool = false,movingFrom:URL? = nil,moved:Set<Int>? = nil) throws -> Data {
        let bytes = try plan.fileData()
        try withWriteAccess(to:file,expected:expected,replace:replace) {
            var previous = expected
            if replace && expected == nil && FileManager.default.fileExists(atPath:file.path) {
                let existing = try Data(contentsOf:file)
                if (try? readPlan(existing)) != nil { previous = existing }
            }
            try transaction {
                if let movingFrom {
                    try require(movingFrom != file,"请选择新的位置。")
                    let indexed = try rows("SELECT id FROM projects WHERE path=?",[file.path]) { _ in true }
                    try require(previous == nil && indexed.isEmpty,"该位置已有项目或历史记录。请换一个文件名，以便保留两份计划的版本。")
                    try execute("UPDATE projects SET path=? WHERE path=?",[file.path,movingFrom.path])
                }
                let modified = expected == bytes ? try file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate : nil
                try record(plan,end:end,file:file,bytes:bytes,previous:previous,source:source,
                           summary:summary,forceVersion:forceVersion,modified:modified ?? Date(),moved:moved)
                if expected != bytes { try bytes.write(to:file,options:.atomic) }
            }
        }
        return bytes
    }
    func snapshot(_ plan:Plan,end:Day,file:URL,bytes:Data,name:String,source:String) throws {
        try require(!name.clean.isEmpty && name.count <= 120,"版本名称需为 1 至 120 个字符。")
        try withWriteAccess(to:file,expected:bytes,replace:false) {
            try transaction {
                let modified = try file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate ?? Date()
                try record(plan,end:end,file:file,bytes:bytes,previous:nil,source:source,summary:name,
                           forceVersion:true,modified:modified)
            }
        }
    }
}
