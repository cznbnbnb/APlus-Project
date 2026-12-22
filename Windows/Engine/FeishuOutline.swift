import Foundation

extension Plan {
    var hasOwners:Bool { tasks.contains { !$0.owner.clean.isEmpty } }
    var prefersBase:Bool { hasTaskHierarchy || hasOwners || fields != nil }
    var hasTaskHierarchy:Bool { tasks.contains { $0.parentId != nil || !$0.phases.isEmpty } }
}

// Phases are virtual rows in APlus. Publish them as records too so the same branches
// open and close in Feishu, without changing task numbering or the feedback format.
struct FeishuOutline {
    static let order = "显示顺序", path = "上级路径", parent = "父记录"
    static let names = FeishuTable.headers + [order,path,parent]
    static let pending = "待匹配姓名", legacyPeople = "责任人（多人）"
    var statusOptions = [String]()
    var extraFields = [SheetJSON]()
    var extraKinds = [String:String]()
    var fields:[SheetJSON] {
        let columns = [1,0,2,4,5,3,7,8,6,10,9,11,12,13,17,19,14,15,16,18]
        var fields = columns.compactMap { j -> SheetJSON? in
            guard lines.contains(where:{ !$0.cells[j].clean.isEmpty }) else { return nil }
            var field:SheetJSON = ["name":Self.names[j],"type":"text"]
            if j==2 {
                field["type"] = "user"
                field["multiple"] = true
            } else if j==8 {
                field["type"] = "select"; field["multiple"] = false
                field["options"] = statusOptions.map { ["name":$0] }
            } else if FeishuTable.dates.contains(j) {
                field["type"] = "datetime"
                field["style"] = ["format":"yyyy-MM-dd"]
            } else if j==7 {
                field["type"] = "number"
                field["style"] = ["type":"progress","percentage":true,"color":"Blue"] as SheetJSON
            } else if FeishuTable.integers.contains(j) || j==18 {
                field["type"] = "number"
                field["style"] = ["type":"plain","precision":0] as SheetJSON
            }
            return field
        }
        if lines.contains(where:{ !$0.pending.isEmpty }) { fields.append(["name":Self.pending,"type":"text"]) }
        return fields+extraFields
    }

    struct Line:Equatable {
        var people = [String]()
        var pending = ""
        var extras = [String:[String]]()
        var cells:[String] // unindented title, original task fields, order, path, logical parent key
        var key:String { cells[15] }
        var phase:Bool { key.hasPrefix("g:") }
        var parent:String { cells[20] }

        // Partial updates leave unrelated fields (including user-added columns) alone.
        func changes(from old:Line?,personField:String = "责任人",statusField:String = "状态",kinds:[String:String] = [:]) -> SheetJSON {
            var values = SheetJSON()
            if (old?.people ?? []) != people {
                values[personField] = people.map { ["id":$0] }
            }
            if (old?.pending ?? "") != pending {
                values[FeishuOutline.pending] = pending.isEmpty ? NSNull():pending as Any
            }
            for j in 0..<20 where j != 2 && (old?.cells[j] ?? "") != cells[j] {
                let name = j==8 ? statusField:FeishuOutline.names[j], text = cells[j]
                if text.isEmpty { values[name] = NSNull() }
                else if FeishuTable.integers.contains(j) || j==18 { values[name] = Int(text)! }
                else if j==7 { values[name] = Double(text.dropLast())!/100 }
                else if j==8 { values[name] = [text] }
                else if FeishuTable.dates.contains(j) { values[name] = text+" 00:00" }
                else { values[name] = text }
            }
            for (key,kind) in kinds where old?.extras[key] != extras[key] {
                if let items = extras[key] {
                    if kind == "text" { values[key] = items.first }
                    else { values[key] = items }
                } else { values[key] = NSNull() }
            }
            return values
        }
    }

    var lines:[Line]
    var tasks:[[String]] {
        var records = [FeishuTable.headers]
        for line in lines where !line.phase {
            var row = Array(line.cells.prefix(FeishuTable.headers.count))
            let depth = Int(row[14]) ?? 1
            row[1] = String(repeating:"　",count:min(8,max(1,depth)-1))+row[1]
            records.append(row)
        }
        return records
    }
    func extrasDigest() throws -> Data {
        try FeishuTable.fingerprint(lines.map { line in
            [line.key]+line.extras.keys.sorted().flatMap { key in [key]+line.extras[key]! }
        })
    }
    func hierarchyDigest() throws -> Data {
        try FeishuTable.fingerprint(lines.map { line in
            line.phase ? line.cells : [line.key,line.cells[18],line.cells[19],line.parent]
        })
    }

    init(lines:[Line]) { self.lines = lines }

    init(_ plan:Plan,_ schedule:Schedule,members:[String:FeishuMembers] = [:]) {
        let table = FeishuTable(schedule)
        var ancestors = [(key:String,name:String)]()
        lines = []
        for row in grouped(plan,schedule) {
            var cells:[String]
            var extra = [String:[String]]()
            let depth:Int
            switch row {
            case .group(let group):
                depth = group.key.depth
                let id = "g:\(group.key.first):\(depth)"
                let children = plan.tasks[group.range]
                let status = children.allSatisfy { $0.progress == 100 } ? "已完成":(children.allSatisfy { $0.status == "未开始" } ? "未开始":"进行中")
                let stage = children.isEmpty ? "":(plan.fields?.statesByName[status] ?? status)
                cells = ["",group.name,"",group.pending ? "":String(group.workdays),
                         group.pending ? "":group.span.start.description,group.pending ? "":group.span.end.description,
                         "","\(group.progress)%",stage,"","","","","",String(depth+1),id,"","阶段"]
            case .task(let i):
                let task = plan.tasks[i]
                depth = task.phases.count+schedule.outline.depth[i]
                cells = table.rows[i]
                cells[1] = task.title; cells[8] = plan.statusText(task)
                for field in plan.fields?.columns ?? [] {
                    if let ids = task.values?[field.id],!ids.isEmpty {
                        let values = ids.map { field.display([$0]) }.filter { !$0.clean.isEmpty }
                        if !values.isEmpty { extra[field.name] = values.sorted() }
                    }
                }
                if plan.fields?.showLate == true,let days = plan.late(task,schedule) { extra["延期提示"] = ["已延期 \(days) 天"] }
            }
            ancestors.removeLast(ancestors.count-depth)
            // Feishu can display a root and four child levels. Deeper descendants
            // share the last visible parent. Keep their exact APlus IDs and ancestry.
            let parent = depth==0 ? "" : ancestors[min(depth,4)-1].key
            let path = depth>4 ? ancestors.map(\.name).joined(separator:" › ") : ""
            cells += [String(lines.count+1),path,parent]
            let entry = members[cells[15]]
            lines.append(Line(people:entry?.ids ?? [],pending:entry?.pending ?? "",extras:extra,cells:cells))
            ancestors.append((cells[15],cells[1]))
        }
        let states = ProjectFields.states.map { plan.fields?.statesByName[$0] ?? $0 }
        var seen = Set<String>()
        statusOptions = (states+(plan.fields?.business.map(\.name) ?? [])+lines.map { $0.cells[8] }).filter { !$0.isEmpty && seen.insert($0).inserted }
        var columns = plan.fields?.columns ?? []
        if plan.fields?.showLate == true { columns.append(ProjectColumn(id:"late",name:"延期提示",kind:.text)) }
        for field in columns where lines.contains(where:{ $0.extras[field.name] != nil }) {
            extraKinds[field.name] = field.kind.rawValue
            var descriptor:SheetJSON = ["name":field.name,"type":"text"]
            if field.kind != .text {
                descriptor["type"] = "select"; descriptor["multiple"] = field.kind == .multiple
                descriptor["options"] = field.options.map { ["name":$0.name] }
            }
            extraFields.append(descriptor)
        }
    }
}
