import Cocoa

extension KanbanView {
    static let quickFilters = [("open","未完成"),("unowned","未指派"),("nodate","未设交期"),
                               ("high","高优先级"),("risk","有风险"),("blocked","受阻"),("late","已逾期")]
    var hasCriteria:Bool { board.scheduleScope != nil || !query.filters.isEmpty || !query.rules.isEmpty || !query.sort.isEmpty || !query.order.isEmpty }
    var contentTop:CGFloat { paneMode != nil ? 4:hasCriteria ? 125:99 }

    func ruleText(_ rule:CardRule) -> String {
        var op = CardCondition.operations.first { $0.0==rule.op }?.1 ?? ""
        if rule.key=="priority" { op = ["lt":"低于","gt":"高于"][rule.op] ?? op }
        let value = conditionValue(rule)
        return fieldName(rule.key)+" "+op+(value.isEmpty ? "":" "+value)
    }

    func conditionValue(_ rule:CardRule) -> String {
        if ["eq","no"].contains(rule.op),!rule.value.isEmpty,rule.key=="status" || rule.key.hasPrefix("field-") {
            return app.plan.cardColumns(rule.key).first { $0.key==rule.value }?.title ?? rule.value
        }
        return rule.value
    }

    // Keep applied conditions visible, even when they hide the last matching card.
    // Reuse only enough controls to fill a single line at the current window width.
    func layoutCriteria() {
        var x:CGFloat = 16
        var count = 0
        let width = bounds.width - 16
        let total = query.rules.count+query.filters.count+query.sort.count+(query.order.isEmpty || !query.sort.isEmpty ? 0:1)
        func item(_ name:String,_ symbol:String,_ action:@escaping (KanbanView,NSView)->Void) {
            let button:ActionButton
            if count == chips.count {
                button = ActionButton("","",.selected) {}
                chips.append(button); addSubview(button,positioned:.below,relativeTo:tools["more"])
            } else { button = chips[count] }
            let text = name.count>19 ? String(name.prefix(18))+"…":name
            let size = ceil((text as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:13,weight:.medium)]).width)
            let w:CGFloat = text.isEmpty ? 25:size+(symbol.isEmpty ? 15:38)
            if button.title != text { button.title = text }
            if button.symbol != symbol { button.symbol = symbol }
            button.setAccessibilityLabel(name.isEmpty ? "移除条件":name)
            button.toolTip = name.isEmpty ? "移除这一项":name
            button.actionHandler = { [weak self,weak button] in
                guard let self,let button else { return }
                self.closeQuick()
                action(self,button)
            }
            button.isHidden = false
            button.frame = Rect(x:x,y:91,width:w,height:25)
            x += w+2; count += 1
        }
        var added = 0
        func fits(_ label:String) -> Bool {
            let allowance:CGFloat = added+1==total ? 0:81
            let text = label.count>19 ? String(label.prefix(18))+"…":label
            let measured = ceil((text as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:13,weight:.medium)]).width)
            return x+measured+48+allowance <= width
        }
        if let scope = board.scheduleScope {
            item("表格范围 \(scope.count) 项","") { view,_ in view.app.command("workspaceToggle") }
            item("","xmark") { view,_ in view.board.clearScheduleScope(); view.searchChanged() }
            x += 4
        }
        if total>0 {
            if query.rules.count>1 {
                item(query.any ? "任一条件":"全部条件","") { view,_ in
                    view.query.any.toggle(); view.searchChanged()
                }
                x += 4
            }
            for (i,rule) in query.rules.enumerated() {
                let text = ruleText(rule)
                guard fits(text) else { break }
                item(text,"") { view,button in view.rulePicker(button,editing:i) }
                item("","xmark") { view,_ in view.query.rules.remove(at:i); view.searchChanged() }
                x += 4; added += 1
            }
            for (i,key) in query.filters.enumerated() {
                let text = Self.quickFilters.first { $0.0==key }?.1 ?? key
                guard fits(text) else { break }
                item(text,"") { view,_ in view.performTool("filters") }
                item("","xmark") { view,_ in view.query.filters.remove(at:i); view.searchChanged() }
                x += 4; added += 1
            }
            for (i,sort) in query.sort.enumerated() {
                let text = "\(i+1)  "+fieldName(sort.key)+(sort.descending ? " ↓":" ↑")
                guard fits(text) else { break }
                item(text,"") { view,_ in view.query.sort[i].descending.toggle(); view.reload() }
                item("","xmark") { view,_ in view.query.sort.remove(at:i); view.reload() }
                x += 4; added += 1
            }
            if !query.order.isEmpty && query.sort.isEmpty && fits("手动顺序") {
                item("手动顺序","") { view,_ in view.performTool("sort") }
                item("","xmark") { view,_ in view.query.order.removeAll(); view.reload() }
                added += 1
            }
            if total>added {
                item("+\(total-added) 项","") { view,button in
                    let menu = NSMenu()
                    menu.addItem(Choice("修改筛选…") { view.performTool("filters") })
                    menu.addItem(Choice("修改排序…") { view.performTool("sort") })
                    menu.popUp(positioning:nil,at:Point(x:0,y:button.bounds.height),in:button)
                }
            }
        }
        for button in chips.dropFirst(count) { button.isHidden = true }
    }
}
