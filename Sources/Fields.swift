import Foundation
#if os(macOS)
import Cocoa
#endif

struct DeliveryEdition:Codable,Equatable {
    var enabled = true
    var number = 1
#if os(Windows)
    func name(_ title:String) -> String { enabled ? title.replacingOccurrences(of:#"(?i)\s+V\d+$"#,with:"",options:.regularExpression)+String(format:" V%02d",number):title }
#else
    func name(_ title:String) -> String { enabled ? title+String(format:" V%02d",number):title }
#endif
}

struct FieldOption:Codable,Equatable {
    var id = UUID().uuidString
    var name:String
    var color:Int?
    var disabled:Bool?
#if os(macOS)
    var ink:NSColor {
        let colors = [Ink.blue,Ink.done,Ink.warn,Ink.risk,NSColor.systemPurple,Ink.sub]
        return colors[color ?? 0]
    }
#endif
}
struct ProjectColumn:Codable,Equatable {
    enum Kind:String, Codable { case text,single,multiple }
    var id = "field-"+UUID().uuidString.lowercased()
    var name:String
    var kind:Kind
    var options = [FieldOption]()
    func display(_ values:[String])->String {
        values.map { id in options.first { $0.id==id }?.name ?? id }.joined(separator:"、")
    }
}
struct ProjectFields:Codable,Equatable {
    static let states = ["未开始","进行中","已完成"]
    var names = Fields()
    var statesByName = Fields()
    var business = [FieldOption]()
    var columns = [ProjectColumn]()
    var showLate = false
    // A copied display label is translated once at the text boundary.
    // Commands and drags already carry stable keys, which always take priority.
    func statusKey(forLabel label:String) -> String {
        if let state = Self.states.first(where:{ (statesByName[$0] ?? $0) == label }) { return state }
        return business.first { $0.name == label }?.id ?? label
    }
    func edit(_ task:inout Task,_ fields:Fields,importing:Bool = false) throws {
        var f = fields
        if let state = f["status"]?.clean {
            let stable = Self.states.contains(state) || state == "受阻" || business.contains { $0.id == state }
            let key = !importing && stable ? state:statusKey(forLabel:state)
            if !Self.states.contains(key),let option = business.first(where:{ $0.id == key }) {
                try require(importing || option.disabled != true || task.businessState == option.id,"业务状态已停用。")
                try require(task.progress != 100,"请先重开已完成的任务，再设置业务状态。")
                task.businessState = option.id; f["status"] = nil
            } else {
                if key != "已完成" && key != "受阻" { task.businessState = nil }
                f["status"] = key
            }
        }
        try task.track(f,importing:importing)
        for field in columns {
            guard let raw = fields[field.id] else { continue }
            var values = [String]()
            if field.kind == .text { if !raw.isEmpty { values = [raw] } }
            else {
                for name in raw.parts {
                    guard let option = field.options.first(where:{ $0.id == name || $0.name == name }),
                          importing || option.disabled != true || task.values?[field.id]?.contains(option.id) == true else {
                        throw Issue("「\(field.name)」没有可选项「\(name)」。")
                    }
                    if !values.contains(option.id) { values.append(option.id) }
                }
                try require(field.kind == .multiple || values.count<=1,"「\(field.name)」只能选择一项。")
            }
            var dict = task.values ?? [:]
            dict[field.id] = values.isEmpty ? nil:values
            task.values = dict.isEmpty ? nil:dict
        }
    }
}
extension Plan {
    func columnName(_ column:Column)->String {
        if case .custom(let key) = column { return fields?.columns.first { $0.id==key }?.name ?? column.label }
        return fields?.names[column.key] ?? column.label
    }
    func statusText(_ t:Task)->String {
        if t.progress<100,let id = t.businessState,let option = fields?.business.first(where:{ $0.id == id }) { return option.name }
        return fields?.statesByName[t.status] ?? t.status
    }
    func late(_ task:Task,_ schedule:Schedule,today:Day = .today)->Int? {
        guard task.progress<100,let date = task.due ?? (schedule.pending.contains(task.id) ? nil:schedule.dates[task.id]?.end),date<today else { return nil }
        return today-date
    }
    mutating func configureFields(_ schema:ProjectFields,importing:Bool = false) throws {
        // Older files can contain labels that shadow a built-in key. Leave
        // them readable and editable, but don't create any new collisions.
        let reserved = Set(ProjectFields.states+["受阻"])
        for (key,label) in schema.statesByName where !importing && key != label && reserved.contains(label) {
            try require(fields?.statesByName[key] == label,"「\(label)」是内置状态，请换一个显示名。")
        }
        for option in schema.business where !importing {
            let old = fields?.business.first { $0.id == option.id }
            try require(!reserved.contains(option.id) || old != nil,"业务状态的编号与内置状态「\(option.id)」重复。")
            try require(!reserved.contains(option.name) || old?.name == option.name,"「\(option.name)」是内置状态，请给业务状态换一个名称。")
        }
        if let fields {
            for old in fields.columns {
                if let next = schema.columns.first(where:{ $0.id==old.id }) {
                    try require(next.kind == old.kind,"请新建列以更换类型，旧值保留在原列。")
                }
            }
        }
        fields = schema
        enableFlexibleDates(); version = 5
        try validateFields()
    }
    func validateFields() throws {
        guard let fields else { return }
        try require(version==5,"项目自定义字段需要第 5 版文件格式。")
        let builtin = Set(Column.allCases.map(\.key))
        try require(Set(fields.names.keys).isSubset(of:builtin) && Set(fields.statesByName.keys).isSubset(of:ProjectFields.states),"找不到内置字段或状态。")
        func distinct(_ labels:[String]) throws {
            var seen = Set<String>()
            for label in labels {
                try require(!label.clean.isEmpty && label == label.clean && seen.insert(label.lowercased()).inserted,"名称不能为空或重复 · \(label)")
            }
        }
        try distinct(Column.allCases.map(columnName)+fields.columns.map(\.name))
        try distinct(ProjectFields.states.map { fields.statesByName[$0] ?? $0 }+fields.business.map(\.name)+["受阻","已延期","待排","待确认"])
        try distinct(fields.columns.map(\.id))
        func validate(_ options:[FieldOption]) throws {
            try distinct(options.map(\.name)); try distinct(options.map(\.id))
            for option in options {
                try require((0...5).contains(option.color ?? 0) && option.name.parts == [option.name] && option.id.parts == [option.id],"选项名称或编号不可包含分隔符，颜色可选 0 到 5。")
            }
        }
        try validate(fields.business)
        var keys = Set<String>()
        for column in fields.columns {
            try require(Column(rawValue:column.id) == .custom(column.id),"自定义列编号应使用 field- 前缀。")
            keys.insert(column.id)
            try validate(column.options)
            try require(column.kind != .text || column.options.isEmpty,"文本列不需要选择项。")
        }
        if let layout {
            for col in layout.tableColumns+layout.ganttColumns where !builtin.contains(col.key) {
                try require(keys.contains(col.key),"请先隐藏列再移除其定义。")
            }
        }
        for task in tasks {
            if let id = task.businessState { try require(fields.business.contains { $0.id==id },"「\(task.title)」使用了该状态，请先替换或停用。") }
            for (id,items) in task.values ?? [:] {
                guard let col = fields.columns.first(where:{ $0.id==id }) else { throw Issue("「\(task.title)」使用了该列，请保留定义。") }
                try require(col.kind == .multiple || items.count<=1,"「\(col.name)」仅允许一个值。")
                if col.kind != .text {
                    try require(Set(items).isSubset(of:col.options.map(\.id)),"「\(task.title)」仍使用此选项，请先替换或停用。")
                }
            }
        }
    }
}
