import Foundation

struct CellBuffer:Codable,Equatable {
    let id:Int
    let column:Column
    let text:String
    let insertAt:Int?
    let phase:String
    var parentId:Int?
    var rowReferences:Bool?
}
struct Recovery:Codable,Equatable {
    var file:URL?
    var name:String
    var untitled:Plan?
    var workspace:Workspace
    var cell:CellBuffer?
    static let location = Library.root.appendingPathComponent("recovery.json")
}

