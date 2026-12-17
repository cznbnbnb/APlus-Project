import Foundation

// A template stores column headings and their neighbours, never task values.
struct MappingTemplate:Codable {
    let name:String
    let labels:[String]
    let keys:[String]
    static var file:URL { Library.root.appendingPathComponent("import-columns.json") }
    static func all() throws -> [Self] {
        guard FileManager.default.fileExists(atPath:file.path) else { return [] }
        return try JSONDecoder().decode([Self].self,from:Data(contentsOf:file))
    }
}
extension ImportSheet {
    var signature:[String] { keys.indices.map { ImportSheet.normalized(heading($0)) } }
    func saveTemplate(_ name:String) throws {
        try require(header != nil && !name.clean.isEmpty && name.count<=80 && keys.contains("title"),"请确认表头和任务名称列，并填写模板名称。")
        var templates = try MappingTemplate.all().filter { $0.name != name.clean }
        templates.append(MappingTemplate(name:name.clean,labels:signature,keys:keys))
        try FileManager.default.createDirectory(at:Library.root,withIntermediateDirectories:true)
        try encoder.encode(templates).write(to:MappingTemplate.file,options:.atomic)
    }
    mutating func useTemplate(_ list:[MappingTemplate],named:String? = nil) throws {
        guard !list.isEmpty || named != nil else { return }
        if header == nil {
            // A manually mapped sheet can have no known column names at all.
            for line in lines.prefix(40) {
                let row = line.cells.map(ImportSheet.normalized).sorted()
                if list.contains(where:{ (named == nil || $0.name == named) && $0.labels.sorted() == row }) {
                    try detectHeader(line.number)
                    break
                }
            }
        }
        let labels = signature
        guard let candidate = list.reversed().first(where:{ t in
            if let named { return t.name == named }
            return header != nil && t.labels.sorted()==labels.sorted()
        }) else {
            if let named { throw Issue("未找到本机导入模板「\(named)」。") }
            return
        }
        var mapped = keys, hits = 0
        for j in labels.indices {
            let options = candidate.labels.indices.filter { candidate.labels[$0]==labels[j] }
            let nearest = options.filter { i in
                (j>0 && i>0 && labels[j-1]==candidate.labels[i-1]) ||
                (j+1<labels.count && i+1<candidate.labels.count && labels[j+1]==candidate.labels[i+1])
            }
            let match = options.count==1 ? options:nearest
            if match.count==1 { mapped[j] = candidate.keys[match[0]]; hits += 1 }
            else if options.count>1 { suggestions[j] = "模板有重名列，请手动复核" }
        }
        try require(hits>0 && mapped.contains("title"),"所选模板与此表头不匹配。")
        keys = mapped; template = candidate.name
        detectRange()
    }
}
