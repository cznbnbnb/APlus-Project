import Cocoa
import CoreImage.CIFilterBuiltins

// The device flow stays in one child process. Only its browser link reaches the view.
final class FeishuLogin {
    let registration:Bool
    let form = Form("登录飞书",336,width:556,accept:"在浏览器打开")
    let qr = NSImageView(frame:Rect(x:22,y:63,width:214,height:214))
    let spinner = NSProgressIndicator(frame:Rect(x:113,y:154,width:32,height:32))
    let status:NSTextField
    private(set) var link:URL?
    private var failure:Issue?

    init(registration:Bool,firstTime:Bool) {
        self.registration = registration
        let step = firstTime ? (registration ? "1 / 2   ":"2 / 2   "):""
        let heading = form.caption(step+(registration ? "确认飞书接入":"授权 APlus Project 使用飞书表格"),22,22,510)
        heading.font = .systemFont(ofSize:16,weight:.semibold)
        spinner.style = .spinning
        form.addSubview(spinner)
        qr.isHidden = true
        qr.imageScaling = .scaleNone
        qr.setAccessibilityLabel("使用飞书扫码，也可点下方按钮打开授权页")
        form.addSubview(qr)
        let prompt = form.caption(firstTime && !registration ? "请再次用飞书扫一扫":"用飞书扫一扫",258,83,278)
        prompt.font = .systemFont(ofSize:15,weight:.semibold)
        form.caption("或在浏览器打开，在飞书页面确认。",258,111,278)
        form.caption(registration ? "首次连接需在组织内开通飞书应用。":"用于读写多维表格和电子表格",258,148,278,hint:true)
        form.caption(registration ? "如需审批，请按飞书页面提示操作。":"解析知识库链接，按需搜索责任人。",258,169,278,hint:true)
        form.caption(registration ? "完成后将显示下一步授权码。":"登录本身不会上传项目。",258,190,278,hint:true)
        form.caption("授权页可能显示「飞书 CLI」。",22,296,255,hint:true)
        status = form.caption("正在获取二维码…",258,234,278)
        status.textColor = Ink.blue
        form.ok.isEnabled = false
        form.onChange(form.ok) { [weak self] in
            if let url = self?.link { NSWorkspace.shared.open(url) }
        }
    }

    static func verification(_ line:String,registration:Bool) -> (URL,String)? {
        let address:String, code:String
        if registration {
            address = line.clean
            code = ""
        } else {
            guard let event = try? JSONSerialization.jsonObject(with:Data(line.utf8)) as? SheetJSON,
                  event["event"] as? String=="device_authorization",
                  let complete = event["verification_uri_complete"] as? String else { return nil }
            address = complete
            code = event["user_code"] as? String ?? ""
        }
        guard let url = URL(string:address),url.scheme=="https",url.user==nil,url.password==nil,url.port==nil,
              let host = url.host?.lowercased(),["feishu.cn","larksuite.com"].contains(where:{ host==$0 || host.hasSuffix("."+$0) }),
              !registration || (url.path=="/page/cli" && url.query?.contains("user_code=")==true) else { return nil }
        return (url,code)
    }

    func display(_ url:URL,code:String) {
        link = url
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        form.ok.isEnabled = true
        status.stringValue = code.isEmpty ? "等待飞书确认…":"验证码  \(code)"
        let generator = CIFilter.qrCodeGenerator()
        generator.message = Data(url.absoluteString.utf8)
        generator.correctionLevel = "M"
        guard let output = generator.outputImage,let cg = CIContext().createCGImage(output,from:output.extent) else {
            status.stringValue = "请在浏览器打开授权页"
            return
        }
        let side = qr.frame.width, modules = output.extent.width
        let size = modules*floor(side/(modules+8))
        let offset = floor((side-size)/2)
        qr.image = NSImage(size:qr.frame.size,flipped:false) { r in
            box(r,.white,10)
            let ctx = NSGraphicsContext.current!.cgContext
            ctx.interpolationQuality = .none
            ctx.draw(cg,in:Rect(x:offset,y:offset,width:size,height:size))
            return true
        }
        qr.isHidden = false
    }

    func run(_ client:FeishuClient,cleanup:Bool = false,people:Bool = false) throws -> Bool {
        defer { form.dispose() }
        let args = registration ? ["config","init","--new","--brand","feishu","--lang","zh"]:
            ["auth","login","--scope",FeishuClient.scopes+(people ? " contact:user:search":"")+(cleanup ? " space:document:delete drive:drive.metadata:readonly":""),"--json"]
        let job = try client.process(args), pipe = Pipe()
        // Registration prints the link on stderr. Login emits a JSON event on stdout.
        if registration {
            job.standardOutput = FileHandle.nullDevice; job.standardError = pipe
        } else {
            job.standardOutput = pipe; job.standardError = FileHandle.nullDevice
        }
        try job.run()
        spinner.startAnimation(nil)
        let registration = self.registration
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            var buffer = Data(), received = false, feedback:String?
            while true {
                let chunk = pipe.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                if registration && received { continue }
                buffer.append(chunk)
                while let end = buffer.firstIndex(of:10) {
                    let line = String(decoding:buffer[..<end],as:UTF8.self)
                    buffer.removeSubrange(...end)
                    if received {
                        if registration { break }
                        guard let event = try? JSONSerialization.jsonObject(with:Data(line.utf8)) as? SheetJSON else { continue }
                        if event["event"] as? String == "authorization_complete",let missing = event["missing"] as? [String],!missing.isEmpty {
                            feedback = "已登录，但部分权限未获批准。请重新授权或联系组织管理员。"
                        } else if event["event"] as? String == "authorization_failed" {
                            let reason = (event["error"] as? String ?? "").lowercased()
                            if reason.contains("denied") || reason.contains("拒绝") { feedback = "飞书授权已取消，未上传项目。" }
                        }
                    } else if let (url,code) = Self.verification(line,registration:registration) {
                        received = true
                        RunLoop.main.perform(inModes:[.modalPanel,.default]) { [weak self] in
                            guard let self, NSApp.modalWindow === self.form.panel else { return }
                            self.display(url,code:code)
                        }
                    }
                }
            }
            job.waitUntilExit()
            let success = job.terminationStatus == 0 && received
            let reason = feedback ?? (received ? "飞书尚未确认，可能已取消或二维码过期。请重新获取二维码。":
                (registration ? "未取得接入二维码。请检查网络和组织的应用开通权限。":"未取得授权二维码。请检查网络和组织的飞书应用权限。"))
            RunLoop.main.perform(inModes:[.modalPanel,.default]) { [weak self] in
                guard let self,NSApp.modalWindow === self.form.panel else { return }
                if !success { self.failure = Issue(reason) }
                NSApp.stopModal(withCode:success ? .OK:.cancel)
            }
        }
        let accepted = form.run()
        if job.isRunning { job.terminate() }
        if let failure { throw failure }
        return accepted
    }
}
