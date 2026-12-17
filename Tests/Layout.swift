import Cocoa

// Check siblings in the same coordinate space. AppKit draws rounded bezels inside these hit areas.
func checkLayout(_ view:NSView,_ name:String) {
    view.layoutSubtreeIfNeeded()
    let items = view.subviews.filter { !$0.isHidden && (view is Form || $0 is NSControl || $0 is NSScrollView || $0 is MonthGrid) }
    func title(_ item:NSView) -> String {
        if let button = item as? NSButton { return button.title }
        if let field = item as? NSTextField { return String(field.stringValue.prefix(16)) }
        return String(describing:type(of:item))
    }
    for (i,item) in items.enumerated() {
        let rect = item.frame
        precondition(view.bounds.contains(rect),"\(name) outside: \(title(item)) \(rect)")
        if let button = item as? NSButton,button.isBordered,!(button is NSPopUpButton) {
            precondition(button.fittingSize.width<=rect.width+1,"\(name) clipped button: \(button.title)")
        }
        for other in items.dropFirst(i+1) {
            precondition(!rect.intersects(other.frame),"\(name) overlap: \(title(item)) and \(title(other))")
            if let a = item as? NSButton,let b = other as? NSButton,a.isBordered,b.isBordered,abs(rect.midY-b.frame.midY)<4 {
                let gap = max(b.frame.minX-rect.maxX,rect.minX-b.frame.maxX)
                precondition(gap>=5,"\(name) adjacent buttons: \(a.title) and \(b.title)")
            }
        }
        if let grid = item as? DataGrid, !grid.values.isEmpty {
            for column in grid.table.tableColumns {
                let cell = grid.tableView(grid.table,viewFor:column,row:0) as! NSTableCellView
                precondition(cell.bounds.contains(cell.textField!.frame),"\(name) row overflow: \(column.title)")
            }
        }
    }
}
