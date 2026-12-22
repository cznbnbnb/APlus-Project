extension FeishuSync {
    // Check both the exact published cells and the entire used range. A colleague's
    // notes in an extra column or an appended task must never be removed with the mirror.
    func verifyOriginal(_ old:ReplacedSheet) throws {
        let columns = try FeishuTable.columns(old.syncedFields)
        let rows = try read(old.book,old.sheetID,old.count,columns:columns)
        guard try FeishuTable.fingerprint(rows)==old.digest else {
            throw FeishuConflict(detail:"原电子表格有改动，核对后再替换。",remote:rows)
        }
        let result = try call(["+table-get","--url",old.book,"--sheet-id",old.sheetID,"--max-chars","20000000"],nil)
        guard let sheets = result["sheets"] as? [SheetJSON],sheets.count==1,
              result["truncated"] as? Bool != true,sheets[0]["truncated"] as? Bool != true,
              sheets[0]["range"] as? String=="A1:\(FeishuTable.letters[columns.count-1])\(old.count+1)" else {
            throw FeishuConflict(detail:"原工作表还有同步区外的内容或未能完整读取，已停止替换。")
        }
    }

    // The caller must save the new binding first. Cleanup is independently retryable.
    func removeOriginal(_ old:ReplacedSheet) throws {
        let book = try FeishuBinding.bookURL(old.book)
        let tabs:[Sheet]
        do {
            try checkBook(book)
            tabs = try sheets(book)
        } catch FeishuFailure.missingBook { return }
        guard let tab = tabs.first(where:{ $0.id==old.sheetID }) else { return }
        guard tab.grid,!tab.hidden,tab.title==old.name else {
            throw Issue("原工作表已被改名或隐藏，未移除。")
        }
        try verifyOriginal(old)
        if old.wholeFile && tabs.count==1 && !book.contains("/wiki/") {
            let token = String(book.split(separator:"/").last!)
            let receipt = try call(["drive","+delete","--file-token",token,"--type","sheet","--yes"],nil)
            try require(receipt["deleted"] as? Bool==true,"飞书尚未确认原电子表格已移入回收站。")
        } else {
            try require(tabs.count>1,"原文件只剩一个工作表。为保留原文件的其他内容，未删除文件。")
            let args = ["+sheet-delete","--url",book,"--sheet-id",old.sheetID]
            _ = try call(args+["--dry-run"],nil)
            _ = try call(args+["--yes"],nil)
            try require(try !sheets(book).contains(where:{ $0.id==old.sheetID }),"未能确认旧工作表已移除。")
        }
    }
}
