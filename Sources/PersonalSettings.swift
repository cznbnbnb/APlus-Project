import Foundation

// Only these three end-user preferences are CLI settings. Credentials, paths,
// session state and accessibility choices stay in their original stores.
struct PersonalSettings:Codable,Equatable {
    enum Appearance:String,Codable,CaseIterable { case system,light,dark }
    var appearance:Appearance
    var resume:Bool
    var tips:Bool
    static let file = Library.root.appendingPathComponent("personal.json")
    static func load() throws -> Self {
        if FileManager.default.fileExists(atPath:file.path) {
            return try JSONDecoder().decode(Self.self,from:Data(contentsOf:file))
        }
#if os(macOS)
        let defaults = ProcessInfo.processInfo.environment["APLUS_PROJECT_HOME"] == nil ?
            UserDefaults(suiteName:"local.aplus.project"):UserDefaults(suiteName:"local.aplus.project.test.\(ProcessInfo.processInfo.processIdentifier)")
        let theme = defaults?.integer(forKey:"theme") ?? 0
        return Self(appearance:theme==2 ? .dark:theme==1 ? .light:.system,
                    resume:defaults?.bool(forKey:"resumeLast")==true,tips:defaults?.bool(forKey:"tips.off") != true)
#else
        let prefs = Library.root.appendingPathComponent("Windows/preferences.json")
        var prior = SheetJSON()
        if FileManager.default.fileExists(atPath:prefs.path) {
            prior = try JSONSerialization.jsonObject(with:Data(contentsOf:prefs)) as? SheetJSON ?? [:]
        }
        let legacy = (prior["dark"] as? Bool).map { $0 ? Appearance.dark:.light } ?? .system
        return Self(appearance:Appearance(rawValue:prior["appearance"] as? String ?? "") ?? legacy,
                    resume:prior["resume"] as? Bool==true,tips:prior["noTips"] as? Bool != true)
#endif
    }
    static func update(_ fields:Fields) throws -> SheetJSON {
        try checkKeys(fields,["appearance","resume","tips","dry-run"])
        let previous = try load(), dry = fields["dry-run"] != nil
        var next = previous
        if let value = fields["appearance"] {
            guard let mode = Appearance(rawValue:value) else { throw Issue("外观可选 system、light 或 dark。") }
            next.appearance = mode
        }
        for key in ["resume","tips"] {
            if let value = fields[key] {
                try require(value=="on" || value=="off","--\(key) 请指定 on 或 off。")
                if key=="resume" { next.resume = value=="on" } else { next.tips = value=="on" }
            }
        }
        let changed = next != previous
        if changed && !dry {
            try FileManager.default.createDirectory(at:Library.root,withIntermediateDirectories:true)
            try encoder.encode(next).write(to:file,options:.atomic)
        }
        return ["ok":true,"scope":"local","dryRun":dry,"changed":changed,"saved":changed && !dry,
                "appearance":next.appearance.rawValue,"resume":next.resume,"tips":next.tips]
    }
}
