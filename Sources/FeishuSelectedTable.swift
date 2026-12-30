import Foundation

extension FeishuBase {
    // Ordinary records have no value in this column. Never identify an old
    // task by its title, its position, or another team's serial number.
    static let marker = "APlus · 固定ID"

    mutating func publishSelection(_ title:String,fields:[SheetJSON],columns:inout [String:String],
                                    outline:FeishuOutline,hierarchy:Bool,old:FeishuBinding?,
                                    members:[String:FeishuMembers],kinds:[String:String],restore:Bool,
                                    sync:FeishuSync) throws -> (ids:[String:String],written:Bool) {
        sharedTable = true
        let byName = Dictionary(uniqueKeysWithValues:fields.map { ($0["name"] as! String,$0) })
        let byID = Dictionary(uniqueKeysWithValues:columns.map { ($1,$0) })
        let saved = old?.fieldIDs ?? [:]
        if old == nil,byName[Self.marker] == nil,byName["固定ID"] != nil,byName[FeishuOutline.order] != nil {
            throw Issue("「\(title)」已有 APlus 项目。请选择「重新关联」核对已有任务，避免重复追加。")
        }
        for (name,field) in byName where ["formula","lookup","created_time","modified_time","auto_number"].contains(field["type"] as? String ?? "") {
            calculatedFields.insert(name)
        }
        // A saved field can be blank throughout the new snapshot. Retain its
        // stable ID so that the write can clear its old value.
        columns = [:]
        for (key,id) in saved {
            guard let name = byID[id] else {
                throw FeishuConflict(detail:"所选表的同步列「\(key)」已移除，请先在飞书恢复原列。")
            }
            aliases[key] = name
            columns[key] = id
        }
        var expected = outline.fields
        if hierarchy {
            expected.append(["name":FeishuOutline.parent,"type":"link","link_table":table,"bidirectional":false])
        }
        let candidates = [
            "任务名称":["任务名称","任务描述","标题","任务名"],
            "任务描述":["任务描述","最新进展记录","备注"],
            "责任人":["责任人","任务执行人","负责人"],
            "开始日期":["开始日期"],"结束日期":["结束日期","预计完成日期"],"实际完工":["实际完工","实际完成日期"]
        ]
        var occupied = Set(aliases.values)
        var additions = [(key:String,field:SheetJSON)]()
        var used = [String]()
        for var field in expected {
            let key = field["name"] as! String
            let dedicated = "APlus · "+key
            let names = aliases[key].map { [$0] } ?? ([dedicated]+(candidates[key] ?? []))
            if let name = names.first(where:{ name in
                guard let existing = byName[name],!occupied.contains(name) || aliases[key]==name,
                      existing["type"] as? String == field["type"] as? String else { return false }
                if let multiple = field["multiple"] as? Bool,(existing["multiple"] as? Bool ?? false) != multiple { return false }
                if key==FeishuOutline.parent,let target = existing["link_table"] as? String,target != table { return false }
                return true
            }) {
                aliases[key] = name
                columns[key] = (byName[name]!["id"] ?? byName[name]!["field_id"]) as? String
                occupied.insert(name)
                used.append(key==name ? name:"\(key) → \(name)")
            } else {
                guard saved[key] == nil,byName[dedicated] == nil,!occupied.contains(dedicated) else {
                    throw FeishuConflict(detail:"所选表的「\(aliases[key] ?? dedicated)」类型或用途不匹配，请先核对列设置。")
                }
                field["name"] = dedicated
                additions.append((key,field))
                aliases[key] = dedicated
                occupied.insert(dedicated)
            }
        }
        var before = Contents(outline:FeishuOutline(lines:[]),ids:[:],extended:[])
        if columns["固定ID"] != nil || byName.keys.contains(where:{ $0.hasPrefix("APlus · ") }) {
            let known = old?.members?.merging(members) { saved,_ in saved } ?? members
            // Reconnecting on a second computer has no saved column IDs.
            // A column that is blank throughout the local plan is absent
            // from outline.fields. Check it only on marked project rows.
            var omitted = Set<String>()
            if restore && old == nil {
                for (key,names) in candidates where aliases[key] == nil {
                    let type = key=="责任人" ? "user":(key=="任务描述" || key=="任务名称" ? "text":"datetime")
                    for name in names where !occupied.contains(name) && byName[name]?["type"] as? String==type {
                        omitted.insert(name)
                    }
                }
            }
            before = try read(required:Set(columns.keys),personField:"责任人",members:known,kinds:kinds,unmappedAliases:old == nil ? omitted:nil)
        }
        if let old,let recorded = old.tableRecords {
            if before.ids != recorded {
                // A create batch must finish before the parent links can be written.
                // Resume only when every prior ID still points to the same record and
                // the complete new snapshot is already there, except for absent links.
                let recoverable = !restore && recorded.allSatisfy { before.ids[$0.key]==$0.value }
                    && before.outline.lines.count==outline.lines.count
                    && zip(before.outline.lines,outline.lines).allSatisfy { actual,expected in
                        var row = actual
                        if row.parent.isEmpty { row.cells[20] = expected.parent }
                        return row==expected
                    }
                guard recoverable else {
                    throw FeishuConflict(detail:"所选表的项目记录有增删或编号变化，已暂停同步，未修改其他记录。")
                }
            }
            if !restore { try sync.verifyPrevious(before.outline,against:outline,old:old,members:members) }
        }
        if old==nil,!restore,!before.ids.isEmpty {
            throw Issue("「\(title)」已有 APlus 记录。确认这些记录属于本项目后，请用「重新关联」核对，或选择另一张表。")
        }
        if restore {
            guard additions.isEmpty,before.outline.lines==outline.lines,!before.ids.isEmpty else {
                throw Issue("「\(title)」已有不同的项目记录，或与本地内容不一致。未覆盖、未追加，原绑定已保留。")
            }
            return (before.ids,false)
        }
        if before.outline.lines == outline.lines && additions.isEmpty { return (before.ids,false) }
        let removed = Set(before.ids.keys).subtracting(outline.lines.map(\.key))
        guard removed.isDisjoint(with:before.extended) else {
            throw FeishuConflict(detail:"要删除的项目记录还有附件或其他手填内容，请先核对。")
        }
        if (old == nil || !additions.isEmpty || !removed.isEmpty),let confirm = sync.confirmTable {
            let add = outline.lines.filter { before.ids[$0.key] == nil }.count
            var detail = "本项目共 \(outline.lines.count) 条记录，本次新增 \(add) 条。保留表内其他记录、附件、公式和视图。"
            if old == nil { detail += "\n下次点同步，将直接在这张表里更新本项目的记录。" }
            if old == nil,let status = aliases["状态"],let original = ["进展","状态"].first(where:{ byName[$0] != nil && $0 != status }) {
                detail += "\n保留原「\(original)」列，任务状态写入「\(status)」。"
            }
            if !removed.isEmpty { detail += "\n将移除本项目的 \(removed.count) 条旧记录。" }
            if old == nil,!used.isEmpty { detail += "\n\n使用已有列　"+used.joined(separator:"、") }
            if !additions.isEmpty { detail += "\n\n将补充 \(additions.count) 列（以 APlus · 开头）　"+additions.map(\.key).joined(separator:"、") }
            guard confirm("同步到「\(title)」？",detail) else { throw Issue("已取消同步，云表未改动。",code:"feishu_cancelled") }
        }
        sync.progress?("正在更新所选数据表")
        for item in additions {
            let added = try call(command("+field-create"),JSONSerialization.data(withJSONObject:item.field))
            guard let result = added["field"] as? SheetJSON,let id = (result["id"] ?? result["field_id"]) as? String,
                  !id.isEmpty else { throw FeishuFailure.unavailable }
            columns[item.key] = id
        }
        let ids = try write(outline,over:before,personField:"责任人",kinds:kinds)
        sync.progress?("读回确认")
        let after = try read(required:Set(columns.keys),personField:"责任人",members:members,kinds:kinds)
        guard after.ids==ids,after.outline.lines==outline.lines else {
            throw Issue("已写入「\(title)」，但回读核对不一致。请先检查该表，避免重复追加。",code:"feishu_verify_failed")
        }
        return (after.ids,true)
    }
}
