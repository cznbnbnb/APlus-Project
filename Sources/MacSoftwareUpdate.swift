import Cocoa
#if canImport(Sparkle)
import Sparkle
#endif

// One state and one Sparkle session for all windows. The catalogue check never
// starts a download. Sparkle receives the install reply only after the next click.
final class MacSoftwareUpdate:NSObject {
    enum Stage:Equatable { case idle, checking, current, available, downloading(Int?), preparing, ready, installing }
    private weak var owner:Planner?
    private var task:URLSessionDataTask?
    private var cancelDownload:(()->Void)?
    private var install:(()->Void)?
    private var discard:(()->Void)?
    private var waitingToQuit = false
    private(set) var release:SoftwareUpdate?
    private(set) var stage:Stage = .idle {
        didSet {
            if stage != oldValue {
                for page in owner?.projectWindows ?? [] { page.home?.refreshUpdate() }
            }
        }
    }
    #if canImport(Sparkle)
    private var updater:SPUUpdater?
    private var expected:UInt64 = 0, received:UInt64 = 0
    #endif

    init(_ owner:Planner) { self.owner = owner }

    var title:String {
        switch stage {
        case .idle: return "检查更新"
        case .checking: return "正在检查…"
        case .current: return "已是最新版"
        case .available: return "下载新版 "+(release?.version ?? "")
        case .downloading(let percent): return percent.map { "下载中 \($0)%" } ?? "正在下载…"
        case .preparing: return "正在准备…"
        case .ready: return "安装并重启"
        case .installing: return "正在重启…"
        }
    }
    var menuTitle:String {
        switch stage {
        case .idle,.current: return "检查更新…"
        case .checking: return "取消检查更新"
        case .downloading: return "取消下载更新"
        default: return title
        }
    }
    var enabled:Bool { stage != .preparing && stage != .installing }
    var notes:String {
        release?.summary ?? (release?.feed == nil ? SoftwareUpdate.bundledNotes : "此版本未提供更新说明。")
    }
    var hint:String {
        let action:String
        switch stage {
        case .available: action = "点击查看更新内容，再决定是否下载"
        case .ready: action = "安装并重新打开 APlus Project"
        case .checking,.downloading: action = menuTitle
        default: action = "点击检查更新"
        }
        let preview = String(notes.prefix(380)) + (notes.count > 380 ? "…":"")
        return "APlus Project \(release?.version ?? appVersion)  ·  \(action)\n\(preview)"
    }

    func notesPanel(_ result:SoftwareUpdate) -> Form {
        let available = result.feed != nil
        let form = Form("更新日志",334,width:500,accept:available ? "下载新版":"完成",dismiss:"稍后")
        form.cancel.isHidden = !available
        let heading = form.caption(available ? "发现新版本 \(result.version)":result.message,24,19,452)
        heading.font = .systemFont(ofSize:18,weight:.semibold)
        heading.frame.size.height = 27
        form.caption("APlus Project \(result.version) 的更新内容",24,56,450,hint:true).textColor = Ink.blue
        let scroll = NSScrollView(frame:Rect(x:24,y:83,width:452,height:181))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        let content = NSTextView(frame:Rect(origin:.zero,size:scroll.contentSize))
        content.textContainer?.lineFragmentPadding = 0
        content.isEditable = false
        content.drawsBackground = false
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = 9
        style.lineSpacing = 3
        content.textStorage?.setAttributedString(NSAttributedString(string:notes,attributes:[
            .foregroundColor:Ink.text,.font:NSFont.systemFont(ofSize:13.5),.paragraphStyle:style]))
        scroll.documentView = content
        form.addSubview(scroll)
        form.caption("当前版本  \(appVersion)",24,295,212,hint:true)
        return form
    }

    private func review(from planner:Planner) {
        guard let release else { return }
        let panel = notesPanel(release)
        defer { panel.dispose() }
        if panel.run(),release.feed != nil { download(from:planner) }
    }

    func startAutomaticChecks() {
        #if canImport(Sparkle)
        check()
        Timer.scheduledTimer(withTimeInterval:6*3600,repeats:true) { [weak self] _ in self?.check() }
        #endif
    }

    func perform(from planner:Planner) {
        switch stage {
        case .idle,.current: check(from:planner)
        case .checking: task?.cancel()
        case .available: review(from:planner)
        case .downloading: cancelDownload?()
        case .ready:
            guard let install else { return }
            stage = .installing
            self.install = nil
            discard = nil
            install()
        case .preparing,.installing: break
        }
    }

    func download(from planner:Planner) {
        #if canImport(Sparkle)
        do {
            if updater == nil {
                let service = SPUUpdater(hostBundle:.main,applicationBundle:.main,userDriver:self,delegate:self)
                try service.start()
                updater = service
            }
            stage = .downloading(nil)
            updater?.checkForUpdates()
        } catch { _ = planner.alert("无法开始下载",error.localizedDescription) }
        #else
        _ = planner.alert("测试程序未打包 Sparkle，请在完整应用中下载。")
        #endif
    }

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

    func check(from planner:Planner? = nil, session:URLSession = .shared) {
        guard stage == .idle || stage == .current || stage == .available else { return }
        stage = .checking
        let sheet = planner?.showingHome == false ? progress():nil
        var request = URLRequest(url:URL(string:SoftwareUpdate.index)!,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20)
        request.setValue("APlus-Project/"+appVersion,forHTTPHeaderField:"User-Agent")
        task = session.dataTask(with:request) { [weak self,weak planner] data,response,error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let sheet,let parent = sheet.window.sheetParent { parent.endSheet(sheet.window,returnCode:.OK) }
                self.task = nil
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
                    self.present(result,from:planner)
                    if let planner { self.review(from:planner) }
                } catch {
                    self.stage = self.release?.feed == nil ? .idle:.available
                    if (error as? URLError)?.code != .cancelled { _ = planner?.alert("未能检查更新",error.localizedDescription) }
                }
            }
        }
        if let sheet, let window = planner?.window {
            sheet.beginSheetModal(for:window) { [weak task] result in
                if result != .OK { task?.cancel() }
            }
        }
        task?.resume()
    }

    func present(_ result:SoftwareUpdate,from planner:Planner? = nil) {
        self.release = result
        if result.feed != nil {
            self.stage = .available
        } else if let planner,planner.showingHome,result.upToDate {
            self.stage = .current
            DispatchQueue.main.asyncAfter(deadline:.now()+3) { [weak self] in
                if self?.stage == .current { self?.stage = .idle }
            }
        } else {
            self.stage = .idle
        }
    }

    func waitForInstall(install:@escaping ()->Void,discard:@escaping ()->Void) {
        self.install = install
        self.discard = discard
        stage = .ready
    }

    func restoreInstallIfCancelled() {
        if stage == .installing,install != nil { stage = .ready }
    }
    // Sparkle dispatches the cancellation reply asynchronously. Exiting before it
    // has been handled makes an ordinary quit install the already staged update.
    func leavingApplication() -> NSApplication.TerminateReply {
        install = nil
        if stage == .preparing || discard != nil {
            waitingToQuit = true
            discard?()
            discard = nil
            return .terminateLater
        }
        return .terminateNow
    }
}

#if canImport(Sparkle)
extension MacSoftwareUpdate:SPUUpdaterDelegate,SPUUserDriver {
    func feedURLString(for updater:SPUUpdater) -> String? { release?.feed }
    func show(_ request:SPUUpdatePermissionRequest,reply:@escaping (SUUpdatePermissionResponse)->Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks:false,sendSystemProfile:false))
    }
    func showUserInitiatedUpdateCheck(cancellation:@escaping ()->Void) { cancelDownload = cancellation }
    func showUpdateFound(with item:SUAppcastItem,state:SPUUserUpdateState,reply:@escaping (SPUUserUpdateChoice)->Void) {
        guard item.displayVersionString == release?.version else {
            reply(.dismiss)
            _ = owner?.alert("更新版本不匹配","请重新检查更新。")
            return
        }
        reply(.install)
    }
    // The signed feed carries inline notes. There is no external notes page.
    func showUpdateReleaseNotes(with downloadData:SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error:Error) {}
    func showUpdateNotFoundWithError(_ error:Error,acknowledgement:@escaping ()->Void) {
        release = nil
        acknowledgement()
        _ = owner?.alert("未找到可安装的新版",error.localizedDescription)
    }
    func showUpdaterError(_ error:Error,acknowledgement:@escaping ()->Void) {
        release = nil
        acknowledgement()
        _ = owner?.alert("更新未完成",error.localizedDescription)
    }
    func showDownloadInitiated(cancellation:@escaping ()->Void) {
        cancelDownload = cancellation
        received = 0; expected = 0
        stage = .downloading(nil)
    }
    func showDownloadDidReceiveExpectedContentLength(_ length:UInt64) { expected = length }
    func showDownloadDidReceiveData(ofLength length:UInt64) {
        received += length
        if expected > 0 { stage = .downloading(min(100,Int(100*received/expected))) }
    }
    func showDownloadDidStartExtractingUpdate() {
        cancelDownload = nil
        stage = .preparing
    }
    func showExtractionReceivedProgress(_ progress:Double) {}
    func showReady(toInstallAndRelaunch reply:@escaping (SPUUserUpdateChoice)->Void) {
        if waitingToQuit { reply(.skip); return }
        waitForInstall(install:{ reply(.install) },discard:{ reply(.skip) })
    }
    func showInstallingUpdate(withApplicationTerminated terminated:Bool,retryTerminatingApplication:@escaping ()->Void) {
        if !terminated { install = retryTerminatingApplication }
    }
    func showUpdateInstalledAndRelaunched(_ relaunched:Bool,acknowledgement:@escaping ()->Void) { acknowledgement() }
    func dismissUpdateInstallation() {
        cancelDownload = nil; install = nil; discard = nil
        stage = release?.feed == nil ? .idle:.available
        if waitingToQuit {
            waitingToQuit = false
            NSApp.reply(toApplicationShouldTerminate:true)
        }
    }
}
#endif
