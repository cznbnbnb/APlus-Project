import Foundation

// GitHub also hosts source-only releases. Select a complete pair for this platform,
// and construct the URL ourselves so metadata cannot redirect to another repository.
struct SoftwareUpdate:Encodable {
    static let repository = "cznbnbnb/APlus-Project"
    static let index = "https://api.github.com/repos/\(repository)/releases?per_page=30"
    enum Platform:String {
        case appleSilicon = "macOS-arm64", intel = "macOS-x86_64", windows = "win-x64"
    }
    let version:String
    let feed:String?
    let message:String

    static func select(_ data:Data,current:String,platform:Platform) throws -> SoftwareUpdate {
        struct Release:Decodable {
            struct Asset:Decodable { let name,state:String; let size:Int }
            let tag_name:String
            let draft,prerelease:Bool
            let assets:[Asset]
        }
        func numbers(_ version:String) -> [Int]? {
            let parts = version.split(separator:".",omittingEmptySubsequences:false).compactMap { Int($0) }
            guard parts.count == 3,parts.allSatisfy({ $0 >= 0 }),
                  parts.map(String.init).joined(separator:".") == version else { return nil }
            return parts
        }
        guard let installed = numbers(current) else { throw Issue("无法识别本机版本，请使用正式安装包。") }
        let releases = try JSONDecoder().decode([Release].self,from:data)
        var best = installed, newer = false, feed:String?
        for release in releases where !release.draft && !release.prerelease && release.tag_name.hasPrefix("v") {
            let version = String(release.tag_name.dropFirst())
            guard let candidate = numbers(version), best.lexicographicallyPrecedes(candidate) else { continue }
            newer = true
            let name = "APlus-Project-\(version)-\(platform.rawValue)"
            let archive = platform == .windows ? name+".msi" : "APlus-Project-\(version)-app-\(platform.rawValue).zip"
            let files = Set(release.assets.filter { $0.state == "uploaded" && $0.size > 0 }.map(\.name))
            guard files.contains(archive),files.contains(name+".xml") else { continue }
            best = candidate
            feed = "https://github.com/\(repository)/releases/download/v\(version)/\(name).xml"
        }
        let message = newer ? "新版尚未提供适用于此电脑的完整更新包。" : "当前已是最新版本。"
        return SoftwareUpdate(version:best.map(String.init).joined(separator:"."),feed:feed,message:feed == nil ? message:"")
    }
}
