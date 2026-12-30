import Foundation

struct ProposalScope {
    static let fields = ["title","phase","owner","duration","start","pred","progress","actual","remaining","asof","note",
                         "priority","due","blocked"]
    let ids:Set<Int>
    let columns:Set<String>
    let allowInsert:Bool
    let phases:Set<Int>

    init(ids:Set<Int>,columns:Set<String>,allowInsert:Bool,outline:TaskOutline) throws {
        try require(!ids.isEmpty && ids.allSatisfy { outline.index[$0] != nil },"请指定存在的固定任务 ID。")
        phases = ids.filter { outline.hasChildren(outline.index[$0]!) }
        try require(allowInsert || phases.isEmpty,"阶段由子任务汇总，请选择要授权的子任务。")
        try require(!columns.isEmpty && columns.isSubset(of:Self.fields),"请选择建议可写的输入列。状态可通过进度调整。")
        try require(!allowInsert || columns.contains("title"),"允许插入任务时请勾选任务名称。")
        self.ids = ids; self.columns = columns; self.allowInsert = allowInsert
    }

    func context(_ p:Plan,_ s:Schedule) throws -> [String:Any] {
        var included = ids, pending = Array(ids)
        while let id = pending.popLast() {
            let t = p.tasks[s.outline.index[id]!]
            if let parent = t.parentId,included.insert(parent).inserted { pending.append(parent) }
            for link in t.links where included.insert(link.id).inserted { pending.append(link.id) }
        }
        let rows = p.tasks.filter { included.contains($0.id) }.map { task -> [String:Any] in
            var data = taskJSON(task,s)
            data["earliest"] = task.startInput
            data["note"] = nil; data["source"] = nil; data["successors"] = nil; data["rowPred"] = nil
            data["editable"] = ids.contains(task.id)
            return data
        }
        let sampleID = ids.min()!
        let sampleColumn = columns.sorted().first!
        let sampleValue = sampleColumn == "note" ? "请填写":p.tasks[s.outline.index[sampleID]!].inputs[sampleColumn]!
        let example = ["groups":[["name":"建议标题","operations":[["op":"update","id":String(sampleID),sampleColumn:sampleValue]]]]]
        var instructions = "仅返回 JSON，参考 example 结构，仅修改 scope 内的输入。实际完工和剩余工期需同步授权关联的进度或统计日。获准新增时指定 after、before 或 parent，按操作顺序从 nextId 分配固定 ID。"
        if !columns.isDisjoint(with:["start","duration","pred"]) {
            instructions += "建议的 start 对应任务的 earliest 输入，pending 表示待排，auto 表示自动排期。更改沿用原表的排期约束需同时授权 start。"
        }
        if !columns.isDisjoint(with:["priority","due","blocked"]) {
            instructions += "priority 选高、中、低，due 是目标日，不调整排期，blocked 填受阻原因。这三项都可用空字符串清除。"
        }
        if !columns.isDisjoint(with:["progress","actual"]) {
            instructions += "状态通过 progress 调整，待估保留正在进行但尚未估算的进度。进度达到 100% 或填写实际完工日会清除受阻原因，原任务受阻时需同时授权 blocked。"
        }
        return ["project":p.name,"start":s.projectStart.description,"delivery":s.allPending ? "待排":s.end.description,"today":Day.today.description,
                "calendar":try JSONSerialization.jsonObject(with:encoder.encode(p.calendar)),
                "conventions":"日期 YYYY-MM-DD，工期、滞后按项目工作日，FS 从下一工作日接续，0 天为里程碑。pred 只用固定 ID。start 表示最早开始限制。日历 0 为周日。",
                "scope":["ids":ids.sorted(),"columns":columns.sorted(),"allowInsert":allowInsert],
                "instructions":instructions,
                "example":example,
                "nextId":p.nextId,"tasks":rows]
    }
}

struct SuggestedGroup {
    struct Operation {
        let id:Int
        let sequence:Int
        let insert:Bool
        let fields:Fields
        var references:Set<Int>
    }
    var name:String
    var operations:[Operation]
}

struct Proposal {
    let base:Plan
    let scope:ProposalScope
    let groups:[SuggestedGroup]

    init(data:Data,plan:Plan,scope:ProposalScope) throws {
        self.scope = scope; base = plan
        let raw = try JSONSerialization.jsonObject(with:data)
        let items:[Any]
        if let object = raw as? [String:Any],let list = object["groups"] as? [Any] { items = list }
        else if let list = raw as? [[String:Any]],list.first?["op"] != nil {
            items = [["name":"本次建议","operations":list]]
        } else if let list = raw as? [Any] { items = list }
        else { throw Issue("建议需要 groups 列表或操作数组。") }
        try require(!items.isEmpty,"没有收到修改建议。")
        let placement:Set<String> = ["before","after","parent"]
        var parsed = [SuggestedGroup](), next = plan.nextId, sequence = 0
        var producers = [Int:Int]()
        for (index,item) in items.enumerated() {
            guard let group = item as? [String:Any],let entries = group["operations"] as? [[String:Any]],!entries.isEmpty else {
                throw Issue("第 \(index+1) 组缺少 operations 数组。")
            }
            let name = (group["name"] as? String)?.clean ?? "建议 \(index+1)"
            var edits = [SuggestedGroup.Operation]()
            for entry in entries {
                guard let op = entry["op"] as? String,["update","insert","add"].contains(op) else {
                    throw Issue("「\(name)」只能更新授权格子或按约定插入任务。")
                }
                var fields = Fields()
                for (key,value) in entry where key != "op" {
                    if let text = value as? String { fields[key] = text }
                    else if let number = value as? NSNumber,!isJSONBoolean(number) { fields[key] = number.stringValue }
                    else { throw Issue("「\(name)」的 \(key) 需要文本或数字。") }
                }
                let insert = op != "update", id:Int
                var references = Set<Int>()
                if insert {
                    try require(scope.allowInsert && fields["id"] == nil && next<Int.max-1,"「\(name)」不允许新增或分配固定 ID。")
                    let anchors = placement.intersection(fields.keys)
                    guard anchors.count==1,let key = anchors.first,let anchor = Int(fields[key]!),
                          scope.ids.contains(anchor) || producers[anchor] != nil else {
                        throw Issue("「\(name)」新增位置必须在授权任务旁或其下。")
                    }
                    references.insert(anchor)
                    id = next; next += 1; producers[id] = index
                } else {
                    id = try integer(fields.removeValue(forKey:"id") ?? "","固定 ID")
                    try require(scope.ids.contains(id) || producers[id] != nil,"「\(name)」试图修改未授权的任务 #\(id)。")
                    try require(!scope.phases.contains(id),"阶段 #\(id) 只能用作新增位置，请修改子任务。")
                    references.insert(id)
                }
                let keys = Set(fields.keys).subtracting(insert ? placement:[])
                try require(!keys.isEmpty,"「\(name)」没有输入值。")
                if let field = keys.subtracting(scope.columns).sorted().first {
                    throw Issue("「\(name)」试图修改未授权列 \(field)。")
                }
                if let pred = fields["pred"] { references.formUnion(try Link.parse(pred).map(\.id)) }
                edits.append(SuggestedGroup.Operation(id:id,sequence:sequence,insert:insert,fields:fields,references:references))
                sequence += 1
            }
            parsed.append(SuggestedGroup(name:name,operations:edits))
        }
        // Merge insertion proposals with every operation that depends on their
        // new fixed IDs. Toggling unrelated suggestions cannot retarget a link.
        var graph = Array(repeating:Set<Int>(),count:parsed.count)
        for (i,group) in parsed.enumerated() {
            for op in group.operations {
                for id in op.references {
                    if let other = producers[id],other != i { graph[i].insert(other); graph[other].insert(i) }
                }
            }
        }
        var visited = Set<Int>(), joined = [SuggestedGroup]()
        for i in parsed.indices where !visited.contains(i) {
            var queue = [i], component = [Int]()
            while let j = queue.popLast() {
                if visited.insert(j).inserted { component.append(j); queue += graph[j] }
            }
            component.sort()
            let names = component.map { parsed[$0].name }.joined(separator:" + ")
            joined.append(SuggestedGroup(name:names,operations:component.flatMap { parsed[$0].operations }))
        }
        groups = joined
    }

    func evaluate(_ selected:Set<Int>) throws -> Plan {
        var candidate = base
        let operations = groups.indices.filter { selected.contains($0) }.flatMap { groups[$0].operations }.sorted { $0.sequence<$1.sequence }
        // Rejoining suggestions must not reorder edits, even when an unrelated
        // group between them is turned off. Keep each allocated ID stable.
        for edit in operations {
            if edit.insert {
                candidate.nextId = edit.id
                try candidate.change("insert",fields:edit.fields,deferProgress:true)
            } else { try candidate.change("update",id:edit.id,fields:edit.fields,deferProgress:true) }
        }
        let result = try Schedule(candidate)
        try candidate.validateProgress(from:base)
        for before in base.tasks {
            let after = candidate.tasks[result.outline.index[before.id]!]
            if before == after { continue }
            try require(scope.ids.contains(before.id),"建议会连带改写未授权的任务 #\(before.id)。")
            if before.fixed != after.fixed && !scope.columns.contains("start") {
                throw Issue("修改 #\(before.id) 会解除原表日期约束。需要调整日期时，请同时授权最早开始日（start）。")
            }
            let old = before.inputs, new = after.inputs
            for key in old.keys where new[key] != old[key] && !scope.columns.contains(key) {
                if key == "blocked" {
                    throw Issue("完成 #\(before.id) 会清除受阻原因，请同时授权受阻原因（blocked）或调整建议。")
                }
                throw Issue("建议会改写未授权列 \(key)，请核对 #\(before.id) 的进度与约束。")
            }
        }
        for edit in operations where edit.insert {
            let t = candidate.tasks[result.outline.index[edit.id]!]
            let initial = Task(id:t.id,title:t.title,phase:t.phase,unscheduled:t.unscheduled).inputs
            for (key,value) in t.inputs where initial[key] != value {
                try require(scope.columns.contains(key),"新增任务需要授权列 \(key)。")
            }
        }
        return candidate
    }
}

func proposalCommand(_ cmd:String,file:URL,args:[String]) throws {
    let reviewing = cmd == "review"
    try require(!reviewing || !args.isEmpty,"请指定建议文件或 -。")
    let f = try arguments(Array(args.dropFirst(reviewing ? 1:0)),flags:["allow-insert","apply"])
    try checkKeys(f,["ids","columns","allow-insert","if-match"]+(reviewing ? ["groups","apply","dry-run"]:[]))
    let before = try Data(contentsOf:file), plan = try readPlan(before), schedule = try Schedule(plan)
    var revision = before.projectRevision
    if let expected = f["if-match"],expected != revision { throw Issue.staleProject }
    let ids = try Set((f["ids"] ?? "").parts.map { try integer($0,"授权的固定 ID") })
    let scope = try ProposalScope(ids:ids,columns:Set((f["columns"] ?? "duration").parts),allowInsert:f["allow-insert"] != nil,outline:schedule.outline)
    if !reviewing {
        printJSON(["ok":true,"revision":revision,"context":try scope.context(plan,schedule)])
        return
    }
    let bytes = args[0] == "-" ? FileHandle.standardInput.readDataToEndOfFile() : try Data(contentsOf:fileURL(args[0]))
    let proposal = try Proposal(data:bytes,plan:plan,scope:scope)
    let selected:Set<Int>
    if let groups = f["groups"] {
        selected = try Set(groups.parts.map { raw in
            let i = try integer(raw,"建议组编号")
            try require(i>0 && i<=proposal.groups.count,"找不到建议组 \(i)。")
            return i-1
        })
    } else { selected = Set(proposal.groups.indices) }
    let next = try proposal.evaluate(selected)
    let result = try Schedule(next), delta = try Impact(plan,next,after:result,before:schedule)
    let write = f["apply"] != nil && f["dry-run"] == nil && next != plan
    if write {
        revision = try Library().save(next,end:result.end,to:file,expected:before,source:"CLI · review",summary:delta.summary,forceVersion:true).projectRevision
    }
    let groups = proposal.groups.enumerated().map { i,g -> [String:Any] in
        ["index":i+1,"name":g.name,"selected":selected.contains(i),"operations":g.operations.count]
    }
    printJSON(["ok":true,"saved":write,"revision":revision,"groups":groups,"impact":try delta.object(),"changes":delta.changes.map(\.object)])
}
