import Foundation


extension Plan {
    var externalCopy:Plan {
        var copy = self
        copy.baseline = nil
        for i in copy.tasks.indices {
            copy.tasks[i].owner = ""
            copy.tasks[i].note = ""
            copy.tasks[i].source = nil; copy.tasks[i].blocked = nil
        }
        return copy
    }
    static let briefCapacity = 17
    func briefPDF(_ ids:Set<Int>? = nil) throws -> Data {
        let s = try Schedule(self)
        let chosen = tasks.filter { t in !s.pending.contains(t.id) && (ids?.contains(t.id) ?? (t.duration == 0)) }
            .sorted { s.dates[$0.id]!.end < s.dates[$1.id]!.end }
        try require(!chosen.isEmpty && chosen.count<=Self.briefCapacity,"单页简报请选择 1 至 \(Self.briefCapacity) 个重要节点。")
        if let ids { try require(chosen.count==ids.count,"选择中含无效的固定 ID。") }
        return try windowsPDF(self,s,brief:chosen.map(\.id))
    }
}
