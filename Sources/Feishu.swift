import Foundation
#if os(macOS)
import CryptoKit
#endif

// Binding metadata stays in the local library. No credentials are written into a plan.
struct FeishuBinding:Codable,Equatable {
    var book:String
    var sheetID:String
    var name:String
    var count:Int
    var digest:Data
    var synced:Date
    var sourceDigest:Data?
    var accountDigest:Data?
    var viewID:String?
    var hierarchyDigest:Data?
    var pendingRemoval:ReplacedSheet?
    var syncedFields:[String]?
    var fieldIDs:[String:String]?
    var members:[String:FeishuMembers]?
    var extraKinds:[String:String]?
    var extraDigest:Data?
    var statusColumn:String?
    var ownBook:Bool?
    var localTitle:String?
    var remoteTitle:String?
    var syncWarnings:[String]?
    var peopleChoices:FeishuPeopleChoices?
    var peopleNeedSync:Bool?
    // Only an explicitly selected, shared data table has unrelated native rows.
    // Keep the Feishu record ID for each imported APlus ID in the local library.
    var tableRecords:[String:String]?

    var isBase:Bool { viewID != nil }

    var link:URL? {
        guard var value = URLComponents(string:book) else { return nil }
        if let viewID {
            value.queryItems = [URLQueryItem(name:"table",value:sheetID),URLQueryItem(name:"view",value:viewID)]
        } else { value.queryItems = [URLQueryItem(name:"sheet",value:sheetID)] }
        return value.url
    }

    static func bookURL(_ input:String,base:Bool = false) throws -> String {
        let url = URLComponents(string:input.clean)
        let path = url?.path.split(separator:"/") ?? []
        guard let url, url.scheme?.lowercased()=="https", let host = url.host?.lowercased(),
              ["feishu.cn","larksuite.com"].contains(where:{ host==$0 || host.hasSuffix("."+$0) }),
              url.user == nil, url.password == nil, url.port == nil,
              path.count==2, [base ? "base":"sheets","wiki"].contains(path[0]),
              path[1].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            throw Issue(base ? "请粘贴飞书多维表格的完整链接，支持 /base/ 和知识库 /wiki/。":
                               "请粘贴飞书电子表格的完整链接，支持 /sheets/ 和知识库 /wiki/。")
        }
        return "https://\(host)/\(path[0])/\(path[1])"
    }
}

// This short-lived reference is saved only after the replacement has been read back.
// A failed cleanup can then be retried without publishing another copy.
struct ReplacedSheet:Codable,Equatable {
    let book:String
    let sheetID:String
    let name:String
    let count:Int
    let digest:Data
    let wholeFile:Bool
    var syncedFields:[String]?
}

typealias SheetJSON = [String:Any]

// The same representation drives the initial typed workbook, updates and read-back checks.
// It is always derived from the complete outline, never from the visible grid.
struct FeishuTable {
    static let headers = ["序号","任务名称","责任人","工期（天）","开始日期","结束日期","前置任务","进度","状态",
                          "阶段","任务描述","目标日","实际完工","受阻原因","大纲级别","固定ID","父任务ID","排期"]
    static let letters = "ABCDEFGHIJKLMNOPQR".map(String.init)
    static func fingerprint(_ rows:[[String]]) throws -> Data {
        Data(SHA256.hash(data:try JSONEncoder().encode(rows)))
    }
    static let dates:Set<Int> = [4,5,11,12]
    static let integers:Set<Int> = [0,3,14]
    let rows:[[String]]

    init(_ schedule:Schedule,legacyOutline:TaskOutline? = nil) {
        let outline = legacyOutline ?? schedule.outline
        rows = outline.tasks.enumerated().map { i,t in
            let pending = schedule.pendingLabel(t.id)
            let span = pending == nil ? schedule.dates[t.id] : nil
            let title = String(repeating:"　",count:min(8,outline.depth[i]))+t.title
            if let phase = schedule.childPhases[t.id] {
                // Retain the original fixed ID, team and comments so an
                // existing binding continues to refer to the same record.
                return [String(i+1),title,t.owner,phase.duration.map(String.init) ?? "",
                        phase.start?.description ?? "",phase.end?.description ?? "","","\(phase.progress)%",
                        outline.phaseStatus(t.id)!,t.phase,t.note,t.due?.description ?? "","","",
                        String(outline.depth[i]+1),String(t.id),t.parentId.map(String.init) ?? "","阶段"]
            }
            let mode = pending ?? (t.duration==0 ? "里程碑":(t.start != nil ? "指定最早开始":"自动"))
            return [String(i+1),title,t.owner,String(t.duration),span?.start.description ?? "",span?.end.description ?? "",
                    outline.predecessors(t),t.unknownProgress ? "":t.progressText,t.status,t.phase,t.note,
                    t.due?.description ?? "",t.actual?.description ?? "",t.blocked ?? "",String(outline.depth[i]+1),
                    String(t.id),t.parentId.map(String.init) ?? "",mode]
        }
    }

    var usedColumns:[Int] {
        Self.headers.indices.filter { j in rows.contains { !$0[j].isEmpty } }
    }
    static func columns(_ saved:[String]?) throws -> [Int] {
        guard let saved else { return Array(headers.indices) }
        let positions = saved.compactMap { headers.firstIndex(of:$0) }
        try require(!positions.isEmpty && Set(positions).count==saved.count,"本地保存的同步列不完整，请重新绑定云表。")
        return positions
    }
    func createPayload(_ name:String,columns:[Int]) throws -> (sheets:Data,styles:String) {
        var dtypes = [String:String]()
        for j in columns {
            let key = Self.headers[j]
            if Self.dates.contains(j) { dtypes[key] = "date" }
            else if Self.integers.contains(j) { dtypes[key] = "int64" }
            else { dtypes[key] = j==7 ? "float64":"object" }
        }
        let data = rows.map { row in
            columns.map { j -> Any in
                let value = row[j]
                if value.isEmpty { return NSNull() }
                if Self.integers.contains(j) { return Int(value)! }
                if j==7 { return Double(value.dropLast())!/100 }
                return value
            }
        }
        let sheet:SheetJSON = ["name":name,"allow_overwrite":false,"columns":columns.map { Self.headers[$0] },"data":data,
                                "dtypes":dtypes,"formats":columns.contains(7) ? ["进度":"0%"]:[:]]
        let widths = [60,295,110,94,118,118,155,75,94,165,310,118,118,200,86,85,96,125]
        let sizes:[SheetJSON] = zip(Self.letters,columns.map { widths[$0] }).map { ["range":"\($0):\($0)","size":$1] }
        let styles:SheetJSON = ["name":name,"col_sizes":sizes,"freeze":["rows":1,"cols":2],
            "row_sizes":[["range":"1:1","size":34]],
            "cell_styles":[["range":"A1:\(Self.letters[columns.count-1])1","font_weight":"bold","background_color":"#2859BE",
                            "font_color":"#FFFFFF","horizontal_alignment":"center","vertical_alignment":"middle"]]]
        let appearance = try JSONSerialization.data(withJSONObject:["styles":[styles]])
        return (try JSONSerialization.data(withJSONObject:["sheets":[sheet]]),String(decoding:appearance,as:UTF8.self))
    }

    // Explicit empty values remove stale cells only within the previously verified mirror.
    func cells(_ range:Range<Int>,columns:[Int]) throws -> Data {
        let cells = try range.map { i in
            try columns.map { j -> SheetJSON in
                let text = i < rows.count ? rows[i][j] : ""
                if text.isEmpty { return ["value":""] }
                if Self.dates.contains(j) {
                    return ["value":try Day(text).n+25569,"cell_styles":["number_format":"yyyy-mm-dd"]]
                }
                if j==7 { return ["value":Double(text.dropLast())!/100,"cell_styles":["number_format":"0%"]] }
                if Self.integers.contains(j) { return ["value":Int(text)!] }
                return ["value":text,"cell_styles":["number_format":"@"]]
            }
        }
        return try JSONSerialization.data(withJSONObject:cells)
    }
}

struct FeishuConflict:LocalizedError {
    let detail:String
    var remote:[[String]]?
    var errorDescription:String? { detail }
}

struct FeishuSync {
    let call:([String],Data?) throws -> SheetJSON
    var progress:((String)->Void)?
    var savedPeople:FeishuPeopleChoices = [:]
    var choosePeople:(([FeishuNameMatch])->FeishuPeopleChoices?)?
    var inspectPeople:(([String:FeishuMembers])->Bool)?
    var confirmPendingOwners:(() throws -> Bool)?
    var confirmTitle:((String,String)->Bool)?
    var confirmTable:((String,String)->Bool)?
    var fileTitle:String?
    var matchesHistory:(([String:FeishuOutline.Line],[String:FeishuMembers]) throws -> Bool)?

    struct Sheet {
        var id:String
        var title:String
        var hidden:Bool
        var rows:Int
        var cols:Int
        var grid:Bool
    }

    // The tab API still returns rows for files in the trash. Check file metadata before
    // reading or changing any existing workbook. Wiki links identify a node, not the file.
    func checkBook(_ book:String) throws {
        var token = String(book.split(separator:"/").last!)
        if book.contains("/wiki/") {
            let result = try call(["wiki","spaces","get_node","--token",token],nil)
            guard let node = result["node"] as? SheetJSON,node["obj_type"] as? String == "sheet",
                  let id = node["obj_token"] as? String,!id.isEmpty else {
                throw Issue("这个知识库链接没有指向电子表格，请重新选择。")
            }
            token = id
        }
        let data = try call(["spreadsheets","get","--spreadsheet-token",token],nil)
        guard let sheet = data["spreadsheet"] as? SheetJSON,sheet["token"] as? String == token else {
            throw FeishuFailure.unavailable
        }
    }

    func sheets(_ book:String) throws -> [Sheet] {
        let data = try call(["+workbook-info","--url",book],nil)
        guard let list = data["sheets"] as? [SheetJSON],!list.isEmpty else {
            throw FeishuFailure.unavailable
        }
        return try list.map { info in
            guard let id = info["sheet_id"] as? String, let name = (info["title"] ?? info["sheet_name"]) as? String else {
                throw Issue("飞书返回的工作表清单不完整，已停止同步。")
            }
            return Sheet(id:id,title:name,hidden:info["is_hidden"] as? Bool == true,
                         rows:info["row_count"] as? Int ?? 0,cols:info["column_count"] as? Int ?? 0,
                         grid:(info["resource_type"] as? String ?? "sheet")=="sheet")
        }
    }

    // Empty, clipped, or paginated results must not be mistaken for a clean sheet.
    func read(_ book:String,_ id:String,_ count:Int,columns:[Int],expandingFrom:Int? = nil) throws -> [[String]] {
        let letters = Array(FeishuTable.letters.prefix(columns.count))
        var values = [[String]]()
        for first in stride(from:1,through:count+1,by:300) {
            let last = min(first+299,count+1), range = "A\(first):\(letters.last!)\(last)"
            let result = try call(["+cells-get","--url",book,"--sheet-id",id,"--range",range,
                                   "--include","value,formula","--max-chars","10000000"],nil)
            guard result["has_more"] as? Bool == false,
                  let section = (result["ranges"] as? [SheetJSON])?.first,
                  section["truncated"] as? Bool == false,section["actual_range"] as? String == range,
                  section["row_indices"] as? [Int] == Array(first...last),
                  section["col_indices"] as? [String] == letters,
                  let cells = section["cells"] as? [[Any]],cells.count==last-first+1 else {
                throw Issue("未能完整读取飞书的 \(range) 区域。请检查表格后重试。")
            }
            for (offset,row) in cells.enumerated() {
                try require(row.count==columns.count,"飞书返回的列数不完整。")
                let line = try row.enumerated().map { k,raw -> String in
                    let j = columns[k]
                    if raw is NSNull { return "" }
                    guard let cell = raw as? SheetJSON, (cell["formula"] as? String ?? "").isEmpty else {
                        throw FeishuConflict(detail:"云表 \(letters[k])\(first+offset) 含公式或特殊内容。")
                    }
                    guard let value = cell["value"],!(value is NSNull) else {
                        if !cell.isEmpty { throw FeishuConflict(detail:"云表存在无法安全替换的内容。") }
                        return ""
                    }
                    let text:String
                    if let s = value as? String { text = s }
                    else if let n = value as? NSNumber { text = n.stringValue }
                    else { throw FeishuConflict(detail:"云表包含富文本或其他特殊内容。") }
                    guard first+offset>1,let n = Double(text),n.isFinite else { return text }
                    if FeishuTable.dates.contains(j),n.rounded()==n,(-100000...3000000).contains(n) {
                        return Day(n:Int(n)-25569).description
                    }
                    if j==7, (0...1).contains(n),abs(n*100-(n*100).rounded())<0.0000001 {
                        return "\(Int((n*100).rounded()))%"
                    }
                    if FeishuTable.integers.contains(j),let i = Int(exactly:n) { return String(i) }
                    return text
                }
                if let start = expandingFrom,line.dropFirst(start).contains(where:{ !$0.isEmpty }) {
                    throw FeishuConflict(detail:"新增列会占用云表中已有内容的区域，请先检查右侧列。")
                }
                if first+offset == 1 {
                    let existing = expandingFrom ?? columns.count
                    guard line.prefix(existing).elementsEqual(columns.prefix(existing).map { FeishuTable.headers[$0] }) else {
                        throw FeishuConflict(detail:"云端表头或列顺序有变化，未覆盖原表。")
                    }
                    values.append(FeishuTable.headers)
                } else {
                    var expanded = [String](repeating:"",count:FeishuTable.headers.count)
                    for (j,text) in zip(columns,line) { expanded[j] = text }
                    values.append(expanded)
                }
            }
        }
        return values
    }

    enum Destination {
        case newBook
        case newSheet(String)
        case appendTable(String)
        case reconnect(String)
        case update(FeishuBinding)
    }

    func sendSheet(_ schedule:Schedule,title:String,to destination:Destination,from account:Data? = nil) throws -> (binding:FeishuBinding,written:Bool) {
        let table = FeishuTable(schedule), count = table.rows.count
        let expected = [FeishuTable.headers]+table.rows
        var book:String, target:Sheet, footprint = count
        var columns = table.usedColumns
        switch destination {
        case .newBook, .newSheet:
            try require(count>0,"请先添加任务，再绑定飞书表格。")
            var name = "项目计划"
            if case .newSheet(let url) = destination {
                book = try FeishuBinding.bookURL(url)
                try checkBook(book)
                let tabs = try sheets(book)
                let used = Set(tabs.map { $0.title.lowercased() })
                let base = "APlus · "+String(title.components(separatedBy:CharacterSet(charactersIn:"[]:/\\?*\n\r")).joined(separator:" ").prefix(30))
                name = base
                var suffix = 2
                while used.contains(name.lowercased()) { name = base+" \(suffix)"; suffix += 1 }
                let payload = try table.createPayload(name,columns:columns)
                _ = try call(["+table-put","--url",book,"--sheets","-","--styles",payload.styles],payload.sheets)
            } else {
                let payload = try table.createPayload(name,columns:columns)
                let receipt = try call(["+workbook-create","--title",title,"--sheets","-","--styles",payload.styles],payload.sheets)
                let created = receipt["spreadsheet"] as? SheetJSON ?? receipt
                if let url = (created["url"] ?? created["spreadsheet_url"]) as? String {
                    book = try FeishuBinding.bookURL(url)
                } else if let token = (created["spreadsheet_token"] ?? created["token"]) as? String {
                    book = try FeishuBinding.bookURL("https://www.feishu.cn/sheets/"+token)
                } else { throw Issue("未收到新表链接。请先到飞书云空间查看，避免重复建表。") }
            }
            guard let found = try sheets(book).first(where:{ $0.title==name && $0.grid && !$0.hidden }) else {
                throw Issue("未确认新增的「\(name)」工作表。请在飞书检查，本机未绑定。")
            }
            target = found
        case .reconnect,.appendTable: throw Issue("选择已有数据表仅支持飞书多维表格。")
        case .update(var binding):
            book = try FeishuBinding.bookURL(binding.book)
            try checkBook(book)
            guard let found = try sheets(book).first(where:{ $0.id==binding.sheetID }) else {
                throw FeishuFailure.missingSheet
            }
            guard !found.hidden else { throw FeishuFailure.hiddenSheet }
            guard found.grid else { throw FeishuFailure.unavailable }
            // Inspect file and tab first, even when upgrading an old binding. Do not read cells
            // or write anything on behalf of a different account until the user confirms.
            guard account == binding.accountDigest else { throw FeishuFailure.confirmAccount }
            target = found
            footprint = max(binding.count,count)
            let prior = try FeishuTable.columns(binding.syncedFields)
            columns = prior+columns.filter { !prior.contains($0) }
            guard found.cols>=columns.count,found.rows>binding.count else {
                throw FeishuConflict(detail:"云表行数或列数已减少。")
            }
            let existing = try read(book,target.id,min(found.rows-1,footprint),columns:columns,expandingFrom:prior.count)
            let previous = Array(existing.prefix(binding.count+1))
            if existing.dropFirst(binding.count+1).contains(where:{ $0.contains(where:{ !$0.isEmpty }) }) {
                throw FeishuConflict(detail:"新增任务将占用云表中已经有数据的区域。")
            }
            let digest = try FeishuTable.fingerprint(previous)
            if previous==expected {
                binding.name = found.title; binding.synced = Date(); binding.digest = digest
                return (binding,false)
            }
            guard digest==binding.digest else {
                throw FeishuConflict(detail:"云表的同步区域自上次同步后有修改。",remote:previous)
            }
            if columns.count>prior.count {
                let labels = columns.dropFirst(prior.count).map { ["value":FeishuTable.headers[$0]] }
                _ = try call(["+cells-set","--url",book,"--sheet-id",target.id,
                              "--range",FeishuTable.letters[prior.count]+"1","--cells","-"],
                             JSONSerialization.data(withJSONObject:[labels]))
            }
            // Skip identical pages. Write by sheet ID so a renamed tab remains linked.
            for first in stride(from:0,to:footprint,by:300) {
                let block = first..<min(first+300,footprint)
                let changed = block.filter { i in
                    i>=binding.count || i>=count || previous[i+1] != table.rows[i]
                }
                guard let start = changed.first,let end = changed.last else { continue }
                _ = try call(["+cells-set","--url",book,"--sheet-id",target.id,
                              "--range","A\(start+2)","--cells","-"],try table.cells(start..<(end+1),columns:columns))
            }
        }
        let after = try read(book,target.id,footprint,columns:columns)
        guard after.prefix(count+1).elementsEqual(expected),
              after.dropFirst(count+1).allSatisfy({ $0.allSatisfy(\.isEmpty) }) else {
            throw Issue("「\(target.title)」写入后与本地计划不一致。请先查看云表，未记录为同步成功。")
        }
        return (FeishuBinding(book:book,sheetID:target.id,name:target.title,count:count,
                              digest:try FeishuTable.fingerprint(expected),synced:Date(),
                              syncedFields:columns.map { FeishuTable.headers[$0] }),true)
    }
}
