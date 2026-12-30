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
    public void Account() => FeishuSignIn.Show(Current?.Tasks.Any(t=>!string.IsNullOrWhiteSpace(t.S("owner")))==true);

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
        var before = Plan.Copy(); Take(Engine.Send("load", new O { ["file"] = FilePath })); undo.Push(before); redo.Clear();redoOrders.Clear(); Refresh(text);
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
        string revision=Revision;
        var preview = Engine.Cli("merge", FilePath, f.FileName, "--dry-run","--if-match",revision);
        if (preview.Arr("changes").Count == 0) { Alert("没有可回填的内容。"); return; }
        var selected=ChooseExcelEdits(preview);
        if(selected==null||selected.Length==0)return;
        List<string> command=["merge",FilePath,f.FileName,"--if-match",revision];
        if(!selected.SequenceEqual(preview.List("changes").Where(c=>!c.B("conflict")).Select(c=>c.S("id")+"."+c.S("field"))))
            command.AddRange(["--use",string.Join(",",selected)]);
        var result=Engine.Cli(command.ToArray());
        if(result.B("saved"))ReloadChanged($"已回填 Excel 的 {selected.Length} 格");
        else Status("所选内容与本机一致，未改动项目。");
    }
    internal int[]? BriefNodes()
    {
        var choices=Tasks.Where(t=>t["phaseSummary"]==null && t["end"]!=null).ToList();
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
            string detail;
            if(task["phaseSummary"] is O summary){
                string dates=summary["start"]==null?"待排":$"{summary.S("start")} – {summary.S("end")}    {summary.S("duration")} 天";
                detail=$"阶段    {dates}    {summary.I("progress")}%";
            }else{
                var custom=string.Join("    ",task.Obj("values").Select(p=>LabelFor(p.Key)+"  "+p.Value));
                detail=$"{task.S("start")} – {task.S("end")}    {Raw(task,"status")}    {custom}";
            }
            var sub=row.Add(Text(detail,12,Sub));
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
