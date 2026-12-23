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
        ImportPreview(Path.GetFullPath(source),append);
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
        if (!Commit())return;
        var source=State;var revision=Revision;
        var selected=brief?BriefNodes():null;
        if(brief&&selected==null||external&&!PreviewExternal())return;
        var f = new SaveFileDialog { DefaultExt = "." + ext, Filter = $"{ext.ToUpper()}|*.{ext}", FileName = string.Concat(Title.Split(Path.GetInvalidFileNameChars())) + (brief ? "-简报" : external ? "-对外" : "") };
        if (f.ShowDialog() != true) return;
        var temp = Path.Combine(Path.GetTempPath(), Guid.NewGuid() + ".aproj");
        try
        {
            if(source!=State||revision!=Revision)throw new IOException("计划已变化，请重新预览导出。");
            var path = FilePath; if (external || brief || Trial || FilePath == "" || !MatchesDisk()) { File.WriteAllText(temp, Plan.ToJsonString()); path = temp; }
            List<string> args = ["export", path, f.FileName, "--force"];
            if (selected!=null)args.AddRange(["--brief","--ids",string.Join(",",selected)]);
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
    internal int[]? BriefNodes()
    {
        var choices=Tasks.Where(t=>t["end"]!=null).ToList();
        if(choices.Count==0){Alert("请先录入有排期的任务或里程碑。");return null;}
        var w=PanelWindow("选择单页简报节点",710,548,out var root);
        var hint=root.Add(Text("",13,Sub),Dock.Top);
        var actions=root.Add(new WrapPanel(),Dock.Bottom);
        var list=root.Add(Results());list.SelectionMode=SelectionMode.Multiple;
        var rows=choices.Select(t=>new ListBoxItem{
            Content=$"{t.S("end")}     {(t.I("duration")==0?"◆":"  ")}   {RowName(t.I("id"))}",
            Tag=t.I("id"),Foreground=Ink,Padding=new(8,5,8,5)
        }).ToArray();
        list.ItemsSource=rows;
        void PickSet(IEnumerable<int> ids){
            var chosen=ids.ToHashSet();list.UnselectAll();
            foreach(var row in rows)if(chosen.Contains((int)row.Tag))list.SelectedItems.Add(row);
        }
        actions.Add(Btn("选中里程碑",()=>PickSet(Gates.Select(t=>t.I("id")))));
        actions.Add(Btn("使用原选区",()=>PickSet(SelectedIDs)));actions.Add(Btn("清空",list.UnselectAll));
        actions.Add(Btn("取消",w.Close));var ok=actions.Add(Btn("继续导出",()=>w.DialogResult=true,"",1));
        void Count(){
            int n=list.SelectedItems.Count;ok.IsEnabled=n is >=1 and <=17;
            hint.Text=$"已选 {n} / 17    ·    单击选择或取消，可选择普通任务，按结束日期排列";
            hint.Foreground=n>17?Risk:Sub;
        }
        list.SelectionChanged+=(_,_)=>Count();
        PickSet(SelectedIDs.Count!=0?SelectedIDs:Gates.Select(t=>t.I("id")));Count();
        return w.ShowDialog()==true?list.SelectedItems.Cast<ListBoxItem>().Select(i=>(int)i.Tag).ToArray():null;
    }
    internal bool PreviewExternal()
    {
        var doc=Transform("sharePreview",new O());
        var w=PanelWindow("对外导出预览",990,752,out var root);
        root.Add(Text("已移除责任人、描述、来源、受阻原因和基线。请核对名称与自定义字段。",13,Sub),Dock.Top);
        var controls=root.Add(new WrapPanel{Margin=new(0,10,0,0)},Dock.Bottom);
        var content=root.Add(new Grid());var page=content.Add(new Image{Stretch=Stretch.Uniform,Margin=new(0,10,0,0)});
        var list=content.Add(Results());list.Visibility=Visibility.Collapsed;
        foreach(var task in doc.List("tasks")){
            var row=new StackPanel{Margin=new(7,4,7,4)};
            row.Add(Text($"{task.I("row")}    {task.S("phase")}    {task.S("title")}",14,Ink,true));
            var custom=string.Join("    ",task.Obj("values").Select(p=>LabelFor(p.Key)+"  "+p.Value));
            var sub=row.Add(Text($"{task.S("start")} – {task.S("end")}    {Raw(task,"status")}    {custom}",12,Sub));
            sub.TextWrapping=TextWrapping.Wrap;sub.MaxWidth=760;list.Items.Add(row);
        }
        int index=0;
        var toggle=controls.Add(Choices(["PDF 排版","核对字段"],0,126));
        Action<int> move=null!;
        var prev=controls.Add(Btn("‹ 上一页",()=>move(index-1)));
        var num=controls.Add(Text("",12,Sub));
        var next=controls.Add(Btn("下一页 ›",()=>move(index+1)));
        void Draw(int i){
            var result=Report.Page(doc,i);index=i;page.Source=result.image;
            prev.IsEnabled=i>0;next.IsEnabled=i+1<result.count;num.Text=$"  {i+1} / {result.count}  ";
        }
        toggle.SelectionChanged+=(_,_)=>{
            list.Visibility=toggle.SelectedIndex==1?Visibility.Visible:Visibility.Collapsed;
            page.Visibility=prev.Visibility=next.Visibility=num.Visibility=toggle.SelectedIndex==0?Visibility.Visible:Visibility.Collapsed;
        };
        controls.Add(Btn("取消",w.Close));controls.Add(Btn("继续导出",()=>w.DialogResult=true,"",1));
        move=Draw;Draw(0);return w.ShowDialog()==true;
    }
}
