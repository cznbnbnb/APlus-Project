import Foundation

struct Issue: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

// Use the production selector for both platforms, including the same-version case.
let catalog = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let log = try String(contentsOfFile:"CHANGELOG.md", encoding:.utf8)
let versions = log.components(separatedBy:"\n## ").dropFirst().prefix(2).map { String($0.prefix { $0 != " " }) }
let latest = versions[0], previous = versions[1]
let requested = Array(CommandLine.arguments.dropFirst(2))
for name in requested.isEmpty ? ["macOS-arm64", "win-x64"] : requested {
    guard let platform = SoftwareUpdate.Platform(rawValue:name) else { throw Issue("无法识别平台 " + name) }
    let available = try SoftwareUpdate.select(catalog, current:previous, platform:platform)
    let current = try SoftwareUpdate.select(catalog, current:latest, platform:platform)
    let base = "https://github.com/\(SoftwareUpdate.repository)/releases/download/v\(latest)"
    let feed = "\(base)/APlus-Project-\(latest)-\(platform.rawValue).xml"
    guard available.version == latest, available.feed == feed, !available.upToDate,
          !SoftwareUpdate.bundledNotes.isEmpty, available.summary == SoftwareUpdate.bundledNotes,
          current.feed == nil, current.upToDate, current.summary == available.summary else {
        throw Issue("公开更新检查失败 \(platform.rawValue) · \(available) · \(current)")
    }
    print("\(platform.rawValue): \(previous) → \(latest), release notes and current version OK")
}
