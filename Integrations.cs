using Microsoft.Win32;
namespace APlus;

sealed partial class Shell
{
    public void PasteImport()
    {
        if (!Clipboard.ContainsText()) return;
        string tmp = Path.Combine(Path.GetTempPath(), "剪贴板-" + Guid.NewGuid() + ".tsv");
        try { File.WriteAllText(tmp, Clipboard.GetText()); Import(tmp); } finally { File.Delete(tmp); }
    }
    public void Import(string? source = null, Editor? append = null)
    {
        if (source == null)
        {
            var f = new OpenFileDialog { Filter = "计划文件|*.xlsx;*.csv;*.tsv;*.txt;*.xml" };
            if (f.ShowDialog() != true) return; source = f.FileName;
        }
        if (append != null && !append.SavedForTools()) return;
        var book = Engine.Cli("import", source, "--sheets"); var sheet = book.S("recommended");
        if (book.Arr("sheets").Count > 1)
        {
            var sheets = book.Arr("sheets").Select(n => n!.ToString()).ToArray();
            int choice = Pick("选择工作表", sheets, "继续", "推荐工作表    " + sheet); if (choice < 0) return; sheet = sheets[choice];
        }
        var options = Form("导入计划", [("日期策略", "auto"), ("表头行号", ""), ("起始行", ""), ("终止行", ""), ("匹配列", ""), ("使用模板", ""), ("保存为模板", "")], "预览",
            Path.GetFileName(source) + "   /   " + sheet + "\n日期策略可填 auto 自动、keep 沿用原表日期、reflow 按依赖重排、source 使用原始开始日。留空自动识别列，手动匹配可填 title,owner,duration,start,end,pred。");
        if (options == null) return;
        List<string> args = ["import", source];
        if (append != null) args.AddRange([append.FilePath, "--append"]);
        args.AddRange(["--sheet", sheet, "--summary"]);
        string[] flags = ["dates", "header", "from-row", "to-row", "columns", "template", "save-template"];
        for (int j = 0; j < 6; j++) if (options[j] != "") args.AddRange(["--" + flags[j], options[j]]);
        var r = Engine.Cli([.. args, "--dry-run"]);
        if (!Confirm($"{r.S("name")}\n\n导入 {r.I("imported")} 项任务，{r.I("links")} 条依赖\n排期   {r.S("start")}   –   {r.S("end")}\n列    {string.Join("  ", r.Arr("columns").Select(n => n!.ToString()))}\n" + string.Join("\n", r.Arr("warnings").Select(n => n!.ToString())) + (append == null ? "\n导入为新草稿？" : "\n追加到当前计划？"))) return;
        if (options[6] != "") args.AddRange(["--save-template", options[6]]);
        if (append != null && !append.MatchesDisk()) throw new IOException("项目有外部更新，请重新预览。");
        var saved = Engine.Cli(args.ToArray()); if (append == null) Open(saved.S("file")); else append.ReloadChanged("已追加任务");
    }
    public void Migrate()
    {
        var choose = new OpenFileDialog { Title = "打开 Mac 项目库备份", Filter = "APlus 项目库|library.sqlite3" };
        if (choose.ShowDialog() != true) return;
        if (!Confirm("将从所选备份中还原为新的 Windows 草稿，包含可用的历史、星标和绑定。正式项目按最后一个本机版本还原。原库和已有项目保持不变。继续？")) return;
        var result = Engine.Send("backup", new O { ["file"] = choose.FileName });
        Alert($"已恢复 {result.I("count")} 个项目和 {result.I("versions")} 个历史版本。同步前请重新登录并核对绑定。");
        section = 2; Select(null);
    }
    public void Agent()
    {
        var r = Engine.Cli("agent", "status");
        int i = Pick("AI 协作与命令行", ["复制命令行程序路径", "安装本机命令与技能", "查看可用命令", "从剪贴板导入计划"], "执行", r.S("message") + "\n" + r.S("executable"));
        if (i == 0) Clipboard.SetText(r.S("executable"));
        if (i == 1) Alert(Engine.Cli("agent", "install").S("message") + "\n" + r.S("cli") + "\n" + r.S("skill"));
        if (i == 2) Info("可调用的命令", Pretty(Engine.Cli("capabilities")));
        if (i == 3) PasteImport();
    }
    public void Account()
    {
        O state;
        try { state = Engine.Cli("sync", "--status"); } catch (Exception ex) { state = new O { ["account"] = ex.Message }; }
        int i = Pick("飞书账号", ["登录或重新授权", "退出本机账号"], "继续", state.B("loggedIn") ? "已登录   " + state.S("account") : state.S("account", "尚未登录。仅在主动同步时上传项目。"));
        if (i == 1 && Confirm("退出当前设备的飞书账号？项目绑定将保留。")) { Engine.Send("logout"); Alert("已退出。"); }
        if (i == 0) Login();
    }
    async void Login()
    {
        var dir = Path.Combine(Home, "Feishu"); Directory.CreateDirectory(dir);
        try
        {
            bool setup = !File.Exists(Path.Combine(dir, "config.json"));
            foreach (bool register in setup ? new[] { true, false } : new[] { false })
            {
                string[] args = register ? ["config", "init", "--new", "--brand", "feishu", "--lang", "zh"] : ["auth", "login", "--scope", "sheets:spreadsheet.meta:read sheets:spreadsheet:read sheets:spreadsheet:write_only sheets:spreadsheet:create wiki:node:read base:app:read base:app:create base:table:read base:table:create base:table:update base:table:delete base:field:read base:field:create base:field:update base:view:read base:view:write_only base:record:read base:record:create base:record:update base:record:delete", "--json"];
                var options = Engine.Start("lark-cli.exe", args); options.WorkingDirectory = dir; options.Environment.Clear();
                options.Environment["SystemRoot"] = Environment.GetEnvironmentVariable("SystemRoot");
                foreach (string k in new[] { "HOME", "USERPROFILE", "LOCALAPPDATA", "APPDATA", "LARKSUITE_CLI_CONFIG_DIR" }) options.Environment[k] = dir;
                options.Environment["TEMP"] = options.Environment["TMP"] = Path.GetTempPath();
                options.Environment["LARKSUITE_CLI_NO_UPDATE_NOTIFIER"] = "1"; options.Environment["LARKSUITE_CLI_NO_SKILLS_NOTIFIER"] = "1";
                using var p = Process.Start(options)!; p.StandardInput.Close();
                var output = register ? p.StandardError : p.StandardOutput;
                var drain = (register ? p.StandardOutput : p.StandardError).ReadToEndAsync();
                var w = Dialog(register ? "确认飞书接入" : "登录飞书", 450);
                var txt = Text("正在等待飞书授权链接…", 14, Sub); txt.Margin = new(24); w.Content = txt;
                w.Closed += (_, _) => { if (!p.HasExited) p.Kill(); }; w.Show();
                try
                {
                    bool sent = false;
                    while (await output.ReadLineAsync() is string line)
                    {
                        string url = line.Trim();
                        if (!register) { try { var evt = JsonNode.Parse(line); if (evt.S("event") != "device_authorization") continue; url = evt.S("verification_uri_complete"); } catch { continue; } }
                        if (!sent && Uri.TryCreate(url, UriKind.Absolute, out var u) && u.Scheme == "https" && u.IsDefaultPort && u.UserInfo == "" &&
                            new[] { "feishu.cn", "larksuite.com" }.Any(host => u.Host == host || u.Host.EndsWith("." + host, StringComparison.OrdinalIgnoreCase)) &&
                            (!register || u.AbsolutePath == "/page/cli" && u.Query.Contains("user_code=")))
                        {
                            sent = true; txt.Text = "请在浏览器完成授权。关闭本窗口将取消登录。"; Launch(u.AbsoluteUri);
                        }
                    }
                    await p.WaitForExitAsync(); await drain;
                    if (p.ExitCode != 0 || !sent) throw new IOException("授权未完成，请重试。");
                }
                finally { w.Close(); }
            }
            var result = Engine.Cli("sync", "--status"); Alert(result.B("loggedIn") ? "已登录  " + result.S("account") : "未确认登录。");
        }
        catch (Exception ex) { Alert(ex.Message); }
    }
}
sealed partial class Editor
{
    public bool SavedForTools()
    {
        if (!Commit()) return false;
        if (Trial || ReadOnlyMode) { Alert("请先结束试排或演示。"); return false; }
        if (FilePath == "") { if (Tasks.Count == 0) { Alert("请先添加任务。"); return false; } SaveDraft(); }
        RefreshDisk(); return File.Exists(FilePath);
    }
    public bool MatchesDisk() => File.Exists(FilePath) && string.Equals(Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(File.ReadAllBytes(FilePath))), Revision, StringComparison.OrdinalIgnoreCase);
    public void ReloadChanged(string text)
    {
        var before = Plan.Copy(); Take(Engine.Send("load", new O { ["file"] = FilePath })); undo.Push(before); redo.Clear(); Refresh(text);
    }
    void Export(string ext, bool brief = false, bool external = false)
    {
        if (!Commit() || external && !PreviewExternal()) return;
        var f = new SaveFileDialog { DefaultExt = "." + ext, Filter = $"{ext.ToUpper()}|*.{ext}", FileName = string.Concat(Title.Split(Path.GetInvalidFileNameChars())) + (brief ? "-简报" : external ? "-对外" : "") };
        if (f.ShowDialog() != true) return;
        var temp = Path.Combine(Path.GetTempPath(), Guid.NewGuid() + ".aproj");
        try
        {
            var path = FilePath; if (Trial || FilePath == "" || !MatchesDisk()) { File.WriteAllText(temp, Plan.ToJsonString()); path = temp; }
            List<string> args = ["export", path, f.FileName, "--force"];
            if (brief) { args.Add("--brief"); if (SelectedIDs.Count > 1) args.AddRange(["--ids", string.Join(",", SelectedIDs)]); }
            if (external) args.Add("--external");
            Engine.Cli(args.ToArray()); Status("已导出  " + f.FileName);
        }
        finally { File.Delete(temp); }
    }
    void MergeExcel()
    {
        if (!SavedForTools()) return; var f = new OpenFileDialog { Filter = "原计划导出的工作簿|*.xlsx" }; if (f.ShowDialog() != true) return;
        var preview = Engine.Cli("merge", FilePath, f.FileName, "--dry-run");
        if (preview.Arr("changes").Count == 0) { Alert("没有可回填的内容。"); return; }
        Info("回填预览", Pretty(preview.Arr("changes")));
        if (!Confirm("回填无冲突的修改并保存一个新版本？")) return;
        Engine.Cli("merge", FilePath, f.FileName, "--if-match", Revision); ReloadChanged("已回填 Excel");
    }
    void Review()
    {
        if (!SavedForTools()) return; var f = new OpenFileDialog { Filter = "AI 修改建议|*.json" }; if (f.ShowDialog() != true) return;
        var a = Form("审阅范围", [("任务固定 ID", string.Join(",",SelectedIDs)),("允许修改列","duration"),("允许插入","否")],
            "预览","多个固定 ID 或列名用逗号分隔。预览时可单独勾选每一组建议。");
        if(a==null)return;
        string staged=Path.Combine(Path.GetTempPath(),Guid.NewGuid()+".json");
        string revision=Revision;
        try {
            File.Copy(f.FileName,staged);
            List<string> args=["review",FilePath,staged,"--ids",a[0],"--columns",a[1]];
            if(a[2]=="是")args.Add("--allow-insert");
            var all=Engine.Cli(args.ToArray());
            var w=PanelWindow("审阅修改建议",960,610,out var root);
            var header=root.Add(Text("",15,Ink,true),Dock.Top);
            var actions=root.Add(Row(),Dock.Bottom);
            var side=root.Add(new ScrollViewer{Width=265,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,Margin=new(0,10,10,10)},Dock.Left);
            var options=new StackPanel();side.Content=options;
            var details=root.Add(Results());
            var picks=new List<CheckBox>();
            string[]? prepared=null;
            var accept=Btn("应用勾选项",()=>{if(prepared!=null)w.DialogResult=true;},"",1);
            actions.Add(Btn("取消",w.Close));actions.Add(accept);
            void Show(O proposal,string[] cli){
                var impact=proposal.Obj("impact");var counts=impact.Obj("counts");
                header.Text=$"交付 {impact.S("beforeEnd")}  →  {impact.S("afterEnd")}     ·     修改 {counts.I("updated")} 项     联动 {counts.I("linked")} 项     新增 {counts.I("added")} 项";
                details.Items.Clear();
                foreach(var item in proposal.List("changes")){
                    var labels=new StackPanel{Margin=new(8,5,8,5)};
                    labels.Add(Text((item.I("id")>0?"#"+item.I("id")+"   ":"")+item.S("title")+"    ·    "+item.S("field"),13,Ink,true));
                    var value=labels.Add(Text(item.S("before")+"    →    "+item.S("after"),13,Sub));
                    value.TextWrapping=TextWrapping.Wrap;value.MaxWidth=500;
                    details.Items.Add(labels);
                }
                accept.IsEnabled=details.Items.Count>0;prepared=accept.IsEnabled?cli:null;
            }
            void Update(){
                prepared=null;accept.IsEnabled=false;details.Items.Clear();
                string ids=string.Join(",",picks.Where(b=>b.IsChecked==true).Select(b=>b.Tag));
                if(ids==""){header.Text="请选择要应用的建议组";return;}
                string[] partial=[..args,"--groups",ids];
                try{Show(Engine.Cli(partial),partial);}catch(Exception ex){header.Text="此组合暂时无法应用";details.Items.Add(ex.Message);}
            }
            foreach(var group in all.List("groups")){
                var name=Text($"{group.I("index")}    {group.S("name")}   ·   {group.I("operations")} 项",13,Ink);
                name.MaxWidth=203;name.TextWrapping=TextWrapping.Wrap;
                var check=options.Add(new CheckBox{Content=name,Tag=group.I("index"),IsChecked=true,Margin=new(4,10,6,10)});
                picks.Add(check);check.Click+=(_,_)=>Update();
            }
            Show(all,args.ToArray());
            if(w.ShowDialog()!=true||prepared==null)return;
            if(Revision!=revision || !MatchesDisk())throw new IOException("项目内容已有变化，请重新核对。");
            Engine.Cli([..prepared,"--apply"]);ReloadChanged("已应用勾选的建议");
        }finally{File.Delete(staged);}
    }

    bool PreviewExternal()
    {
        var w=PanelWindow("对外导出预览",800,540,out var root);
        root.Add(Text("移除责任人、描述、来源、受阻原因和基线。请检查保留的名称和自定义字段。",13,Sub),Dock.Top);
        var buttons=root.Add(Row(),Dock.Bottom);
        buttons.Add(Btn("取消",w.Close));buttons.Add(Btn("继续导出",()=>w.DialogResult=true,"",1));
        var list=root.Add(Results());
        foreach(var task in Tasks){
            var row=new StackPanel{Margin=new(7,4,7,4)};
            row.Add(Text($"{task.I("row")}    {task.S("phase")}    {task.S("title")}",14,Ink,true));
            var custom=string.Join("    ",task.Obj("displayValues").Where(p=>!string.IsNullOrEmpty(p.Value?.ToString())).Select(p=>LabelFor(p.Key)+"  "+p.Value));
            var sub=row.Add(Text($"{task.S("start")} – {task.S("end")}    {Raw(task,"status")}    {custom}",12,Sub));
            sub.TextWrapping=TextWrapping.Wrap;sub.MaxWidth=675;
            list.Items.Add(row);
        }
        return w.ShowDialog()==true;
    }
}
