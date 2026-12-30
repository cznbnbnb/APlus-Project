import Cocoa

extension Planner {
    func interactiveSync(_ client:FeishuClient,_ snapshot:FeishuSnapshot)->FeishuSync {
        var sync = FeishuSync(call:client.call)
        sync.progress = { [weak self] stage in
            DispatchQueue.main.async { self?.coordinator.feishuActivity = "飞书同步 · "+stage }
        }
        var reviewed = Set<String>()
        sync.choosePeople = { groups in
            let answer = DispatchQueue.main.sync {
                FeishuPeoplePicker.choose(groups,project:snapshot.plan.name,review:false)
            }
            if answer != nil { reviewed = Set(groups.map(\.name)) }
            return answer
        }
        sync.inspectPeople = { members in
            let old = snapshot.binding?.members ?? [:]
            let rows = snapshot.plan.tasks.compactMap { task -> [String]? in
                let key = String(task.id)
                let before = old[key]?.ids ?? [], now = members[key]?.ids ?? []
                let pending = members[key]?.pending ?? ""
                var removed = Set(before).subtracting(now)
                for (name,id) in old[key]?.picked ?? [:] where members[key]?.picked?[name] != nil {
                    removed.remove(id)
                }
                guard pending.parts.contains(where:{ !reviewed.contains($0) }) || !removed.isEmpty else { return nil }
                let reasons = members[key]?.reasons?.sorted { $0.key<$1.key }.map { $0.key+" · "+$0.value }.joined(separator:"，") ?? ""
                return [task.title,old[key]?.text ?? "",task.owner,"\(now.count) 人 · 移除 \(removed.count)",reasons]
            }
            if rows.isEmpty { return true }
            return DispatchQueue.main.sync {
                let f = Form("同步前核对责任人",384,width:825,accept:"确认并同步")
                defer { f.dispose() }
                f.caption("未匹配时保留原有人员，并写入「待匹配姓名」。可返回检查姓名或稍后再匹配。",20,17,776,hint:true)
                let grid = DataGrid(f,Rect(x:20,y:52,width:785,height:268),label:"人员差异")
                grid.display([("任务",153),("上次填写",115),("本次填写",125),("同步后",111),("待处理原因",256)],rows)
                return f.run()
            }
        }
        sync.confirmTable = { [self] heading,detail in
            DispatchQueue.main.sync {
                alert(heading,detail,buttons:["取消","确认同步"]) == 1
            }
        }
        sync.confirmTitle = { [self] current,desired in
            DispatchQueue.main.sync {
                alert("云端和本地都已改名","云端  "+current+"\n本地  "+desired,buttons:["保留云端名称","使用本地名称"]) == 1
            }
        }
        return sync
    }

    func askBeforeCloudClose(_ windows:[Planner],quitting:Bool = false)->Bool {
        do {
            var queue = [(Planner,FeishuSnapshot,String)]()
            for p in windows where !p.showingHome && !p.dirty {
                guard let file = p.url,let bytes = p.original else { continue }
                let library = try Library()
                guard let binding = try library.feishu(for:file) else { continue }
                let snapshot = try FeishuSnapshot(file:file,plan:p.plan,schedule:p.schedule,bytes:bytes,library:library)
                let key = "skipCloseSync-\(snapshot.project)"
                if preferences.bool(forKey:key) { continue }
                if binding.peopleNeedSync != true,binding.sourceDigest?.map({ String(format:"%02x",$0) }).joined() == bytes.projectRevision,
                   binding.localTitle==nil || binding.localTitle==snapshot.title { continue }
                queue.append((p,snapshot,key))
            }
            guard !queue.isEmpty else { return true }
            let alert = NSAlert()
            alert.messageText = "有 \(queue.count) 份本地计划尚未同步飞书"
            alert.informativeText = queue.map { $0.1.title }.joined(separator:"\n")+"\n本地修改已保存。"
            alert.addButton(withTitle:"同步后关闭")
            alert.addButton(withTitle:"仅本地保存并关闭")
            alert.addButton(withTitle:"取消")
            alert.showsSuppressionButton = queue.count==1
            alert.suppressionButton?.title = "此项目以后仅本地保存，不再提醒"
            #if APLUS_BACKGROUND_TESTS
            alert.window.prepareForBackgroundTest()
            #endif
            switch alert.runModal() {
            case .alertSecondButtonReturn:
                if queue.count==1 && alert.suppressionButton?.state == .on { preferences.set(true,forKey:queue[0].2) }
                return true
            case .alertFirstButtonReturn: break
            default:return false
            }
            guard !syncingFeishu else { _ = self.alert("飞书仍在同步","请等待当前快照完成，稍后关闭。"); return false }
            for (p,snapshot,_) in queue {
                guard let binding = snapshot.binding else { return false }
                if snapshot.plan.tasks.isEmpty && binding.count>0 || binding.pendingRemoval != nil || !binding.isBase && snapshot.plan.prefersBase {
                    _ = self.alert("请先在项目中确认同步范围",snapshot.title+" · 云表可能需要清空或迁移。")
                    p.focusProject(); return false
                }
            }
            let batch = queue
            feishuWork("正在同步后关闭",{ [self] client in
                guard let account = try client.account(),account.ready else { throw FeishuFailure.signedOut }
                for (_,snapshot,_) in batch {
                    guard let old = snapshot.binding else { continue }
                    let result = try snapshot.publish(to:.update(old),from:account.digest,using:interactiveSync(client,snapshot))
                    if let message = result.binding.syncWarnings?.first { throw Issue(message) }
                }
            }) { [self] result in
                do {
                    try result.get()
                    for (p,snapshot,_) in batch {
                        guard p.ready,p.original == snapshot.bytes,!p.dirty,p.board.editor == nil,let file = p.url,
                              try Data(contentsOf:file)==snapshot.bytes else {
                            _ = self.alert("同步时出现了新修改","已保留窗口。请检查后再关闭。"); return
                        }
                    }
                    // Leave the sync callback's main-queue block before AppKit waits
                    // for an in-progress update to acknowledge cancellation.
                    if quitting { RunLoop.main.perform { NSApp.terminate(nil) } }
                    else { self.window.performClose(nil) }
                } catch let issue as Issue where issue.code == "feishu_cancelled" {
                    self.board.flash("已取消同步，窗口已保留")
                } catch { problem(error) }
            }
            return false
        } catch { problem(error); return false }
    }
}
