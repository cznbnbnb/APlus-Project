import Cocoa
extension Planner {
    func editFields(_ action:String) {
        var next = plan, schema = plan.fields ?? ProjectFields()
        let key = String(action.split(separator:"/").last!)
        let index = schema.columns.firstIndex { $0.id==key }
        do {
            if action == "showLate" {
                schema.showLate.toggle()
                if schema.showLate {
                    var layout = board.prefs
                    if !layout.columns.contains(.status) { layout.columns.append(.status) }
                    layout.widths["status"] = max(layout.widths["status"] ?? 75,160)
                    next.layout = layout
                }
            } else if action == "newField" {
                let f = Form("添加自定义列",205,width:460,accept:"添加")
                defer { f.dispose() }
                let name = f.input("列名","",22,15,240)
                let type = f.pick(["文本","单选","多选"],275,34,160)
                let options = f.input("选项 · 用逗号分隔","",22,79,414)
                options.isEnabled = false
                f.onChange(type) { options.isEnabled = type.indexOfSelectedItem>0 }
                guard f.run() else { return }
                let kind = [ProjectColumn.Kind.text,.single,.multiple][type.indexOfSelectedItem]
                let field = ProjectColumn(name:name.stringValue.clean,kind:kind,options:kind == .text ? []:options.stringValue.parts.map { FieldOption(name:$0) })
                schema.columns.append(field)
                var layout = board.prefs
                layout.tableColumns.append(.custom(field.id)); layout.ganttColumns.append(.custom(field.id))
                next.layout = layout
            } else if action.hasPrefix("alias/"),let col = Column(rawValue:key) {
                let f = Form("重命名列",159,width:446,accept:"应用")
                defer { f.dispose() }
                let name = f.input(index == nil ? "原始含义 · "+col.label:"显示名称",plan.columnName(col),20,12,405)
                f.caption("只改本项目显示名称，不影响排期与字段标识。",22,70,405,hint:true)
                if index == nil { f.button("恢复默认",18,110,108) { name.stringValue = col.label } }
                guard f.run() else { return }
                let text = name.stringValue.clean
                if let index { schema.columns[index].name = text }
                else { schema.names[key] = text == col.label ? nil:text }
            } else if key=="status" || index != nil {
                if let index,schema.columns[index].kind == .text { editFields("alias/"+key); return }
                let status = key=="status"
                let f = Form(status ? "编辑状态选项":"管理选项",434,width:600,accept:"保存")
                defer { f.dispose() }
                let builtins = status ? ProjectFields.states:[]
                let labels = builtins.enumerated().map { i,name in
                    f.input(name,schema.statesByName[name] ?? name,20+CGFloat(i)*186,12,174)
                }
                f.caption(status ? "改名保留原逻辑。下方业务状态只做标记，不改变进度或排期。":"已使用的选项可停用，旧记录保留。",22,73,550,hint:true)
                let grid = DataGrid(f,Rect(x:20,y:104,width:558,height:169),label:"自定义选项")
                var options = index.map { schema.columns[$0].options } ?? schema.business
                let name = f.input("选项名称","",20,284,213)
                let colors = ["蓝色","绿色","橙色","红色","紫色","灰色"]
                let color = f.pick(colors,243,302,112)
                let disabled = f.check("停用",370,303,93,false)
                func reload(_ selected:Int = -1) {
                    let rows = options.map { option -> [String] in
                        let count = next.tasks.filter { t in status ? t.businessState==option.id:t.values?[key]?.contains(option.id)==true }.count
                        return [option.name,colors[option.color ?? 0],"\(count) 项",option.disabled == true ? "已停用":"可选"]
                    }
                    grid.display([("名称",218),("颜色",90),("使用情况",116),("状态",108)],rows)
                    if options.indices.contains(selected) { grid.table.selectRowIndexes([selected],byExtendingSelection:false) }
                    else { grid.table.deselectAll(nil) }
                }
                grid.onSelect = { i in
                    if options.indices.contains(i) {
                        name.stringValue = options[i].name; color.selectItem(at:options[i].color ?? 0)
                        disabled.state = options[i].disabled == true ? .on:.off
                    }
                }
                f.button("＋ 新增",17,341,90) {
                    if name.stringValue.clean.isEmpty { f.panel.makeFirstResponder(name); return }
                    options.append(FieldOption(name:name.stringValue.clean,color:color.indexOfSelectedItem))
                    reload(options.count-1)
                }
                f.button("更新选中项",464,300,116) {
                    let i = grid.table.selectedRow
                    guard options.indices.contains(i),!name.stringValue.clean.isEmpty else { return }
                    options[i].name = name.stringValue.clean; options[i].color = color.indexOfSelectedItem; options[i].disabled = disabled.state == .on
                    reload(i)
                }
                for (k,step) in [-1,1].enumerated() {
                    f.button(step<0 ? "上移":"下移",114+CGFloat(k)*76,341,78) {
                        let i = grid.table.selectedRow
                        guard options.indices.contains(i),options.indices.contains(i+step) else { return }
                        options.swapAt(i,i+step); reload(i+step)
                    }
                }
                f.button("移除或替换",269,341,117) {
                    let i = grid.table.selectedRow
                    guard options.indices.contains(i) else { return }
                    let old = options[i].id
                    let affected = next.tasks.indices.filter { status ? next.tasks[$0].businessState==old:next.tasks[$0].values?[key]?.contains(old)==true }
                    if !affected.isEmpty {
                        let choices = options.filter { $0.id != old && $0.disabled != true }
                        let replace = Form("有 \(affected.count) 项使用「\(options[i].name)」",143,width:408,accept:"确定")
                        defer { replace.dispose() }
                        let pick = replace.pick(["停用并保留旧值"]+choices.map { "替换为 "+$0.name },19,22,365)
                        guard replace.run() else { return }
                        if pick.indexOfSelectedItem == 0 { options[i].disabled = true; reload(i); return }
                        let id = choices[pick.indexOfSelectedItem-1].id
                        for j in affected {
                            if status { next.tasks[j].businessState = id }
                            else {
                                var values = next.tasks[j].values![key]!
                                values.removeAll { $0==old }
                                if !values.contains(id) { values.append(id) }
                                next.tasks[j].values?[key] = values
                            }
                        }
                    }
                    options.remove(at:i); reload()
                }
                reload()
                guard f.run() else { return }
                for (i,state) in builtins.enumerated() { schema.statesByName[state] = labels[i].stringValue.clean }
                if let index { schema.columns[index].options = options } else { schema.business = options }
            } else { return }
            try next.configureFields(schema)
            try apply(next)
            if action == "newField",let field = schema.columns.last { board.revealColumn(.custom(field.id)); board.clamp() }
            if action == "showLate",schema.showLate { board.revealColumn(.status); board.clamp() }
        } catch { problem(error) }
    }
}
extension Board {
    func editCustomCell(_ column:Column) {
        guard let t = chosen,let col = plan.fields?.columns.first(where:{ $0.id==column.key }) else { return }
        let f = Form(col.name,185,width:438,accept:"应用")
        defer { f.dispose() }
        let ids = t.values?[col.id] ?? []
        let options = col.options.filter { $0.disabled != true || ids.contains($0.id) }
        var value = ""
        if col.kind == .text {
            let field = f.input(t.title,ids.first ?? "",20,16,390)
            guard f.run() else { return }
            value = field.stringValue
        } else if col.kind == .single {
            f.caption(t.title,22,12,389)
            let choice = f.pick(["无"]+options.map(\.name),20,52,390)
            if let i = options.firstIndex(where:{ $0.id == ids.first }) { choice.selectItem(at:i+1) }
            guard f.run() else { return }
            if choice.indexOfSelectedItem>0 { value = options[choice.indexOfSelectedItem-1].id }
        } else {
            let grid = DataGrid(f,Rect(x:20,y:10,width:396,height:110),label:"多选")
            grid.table.allowsMultipleSelection = true
            grid.display([("多选 · 按住 ⌘ 点选多项",365)],options.map { [$0.name] })
            grid.table.selectRowIndexes(IndexSet(options.indices.filter { ids.contains(options[$0].id) }),byExtendingSelection:false)
            guard f.run() else { return }
            value = grid.table.selectedRowIndexes.map { options[$0].id }.joined(separator:",")
        }
        do { _ = try fill(column,values:[value]) } catch { app.problem(error) }
    }
}
