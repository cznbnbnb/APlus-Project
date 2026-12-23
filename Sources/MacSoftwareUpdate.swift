import Cocoa
#if canImport(Sparkle)
import Sparkle
#endif

final class MacSoftwareUpdate:NSObject {
    private(set) var checking = false
    #if canImport(Sparkle)
    private var feed:String?
    private var controller:SPUStandardUpdaterController?
    #endif

    func progress() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "正在检查更新…"
        alert.informativeText = "APlus Project \(appVersion)  ·  GitHub Releases"
        let bar = NSProgressIndicator(frame:NSRect(x:0,y:0,width:300,height:12))
        bar.style = .bar
        bar.startAnimation(nil)
        alert.accessoryView = bar
        alert.addButton(withTitle:"取消").keyEquivalent = "\u{1b}"
        return alert
    }

    func check(from planner:Planner) {
        guard !checking else { return }
        #if canImport(Sparkle)
        if let controller,controller.updater.sessionInProgress {
            controller.checkForUpdates(nil)
            return
        }
        #endif
        checking = true
        let sheet = progress(), window = planner.window!
        var request = URLRequest(url:URL(string:SoftwareUpdate.index)!,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20)
        request.setValue("APlus-Project/"+appVersion,forHTTPHeaderField:"User-Agent")
        let task = URLSession.shared.dataTask(with:request) { data,response,error in
            DispatchQueue.main.async {
                guard window.attachedSheet === sheet.window else { return }
                window.endSheet(sheet.window,returnCode:.OK)
                do {
                    if let error { throw error }
                    guard let data,let http = response as? HTTPURLResponse,http.statusCode == 200 else {
                        throw Issue("无法读取 GitHub 发布列表，请稍后再试。")
                    }
                    #if arch(arm64)
                    let platform = SoftwareUpdate.Platform.appleSilicon
                    #else
                    let platform = SoftwareUpdate.Platform.intel
                    #endif
                    let result = try SoftwareUpdate.select(data,current:appVersion,platform:platform)
                    guard let feed = result.feed else {
                        _ = planner.alert(result.message,"APlus Project "+appVersion)
                        return
                    }
                    #if canImport(Sparkle)
                    self.feed = feed
                    if self.controller == nil {
                        let controller = SPUStandardUpdaterController(startingUpdater:false,updaterDelegate:self,userDriverDelegate:nil)
                        try controller.updater.start()
                        self.controller = controller
                    }
                    self.controller?.checkForUpdates(nil)
                    #else
                    throw Issue("测试程序未打包 Sparkle，请在完整应用中检查更新。")
                    #endif
                } catch {
                    _ = planner.alert("未能检查更新",error.localizedDescription)
                }
            }
        }
        sheet.beginSheetModal(for:window) { result in
            self.checking = false
            if result != .OK { task.cancel() }
        }
        task.resume()
    }
}

#if canImport(Sparkle)
extension MacSoftwareUpdate:SPUUpdaterDelegate {
    func feedURLString(for updater:SPUUpdater) -> String? { feed }
}
#endif
