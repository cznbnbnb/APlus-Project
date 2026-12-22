import Foundation

func exportData(_ original:Plan,format:String,external:Bool = false,source:Data? = nil) throws -> Data {
    let plan = external ? original.externalCopy:original
    let schedule = try Schedule(plan)
    switch format.lowercased() {
    case "xlsx": return try workbook(plan,schedule,external:external,source:source)
    case "pdf":
        return try windowsPDF(plan,schedule)
    default:throw Issue("选择 .xlsx 或 .pdf 文件。")
    }
}
