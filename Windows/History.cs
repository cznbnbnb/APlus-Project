using Microsoft.Win32;
namespace APlus;

sealed partial class Editor
{
    internal static string DeliveryName(O plan){
        var edition=plan.Obj("edition");
        return (edition.B("enabled")?System.Text.RegularExpressions.Regex.Replace(plan.S("name"),@"\s+V\d+$","",System.Text.RegularExpressions.RegexOptions.IgnoreCase):plan.S("name"))+(edition.B("enabled")?$" V{edition.I("number"):00}":"");
    }
    internal O Edition(int number)=>Transform("edition",new O{["edition"]=new O{["enabled"]=true,["number"]=number}});
    void IssueEdition()
    {
        if(Trial||ReadOnlyMode||!Commit())return;
        int number=Plan.Obj("edition").I("number",Draft || FilePath==""?0:1)+1;
        var edition=Edition(number);
        var f=new SaveFileDialog{Title="另存交付版，继续编辑当前计划",Filter="APlus Project|*.aproj",DefaultExt=".aproj",
            FileName=string.Join("-",DeliveryName(edition.Obj("plan")).Split(Path.GetInvalidFileNameChars()))+".aproj"};
        if(f.ShowDialog()!=true)return;
        if(FilePath.Equals(f.FileName,StringComparison.OrdinalIgnoreCase)||Application.Current.Windows.OfType<Shell>().SelectMany(w=>w.Docs).Any(d=>d.FilePath.Equals(f.FileName,StringComparison.OrdinalIgnoreCase)))throw new IOException("请为交付版选择新的文件名。");
        Engine.Send("save",new O{["file"]=f.FileName,["plan"]=edition.Obj("plan").Copy(),["replace"]=File.Exists(f.FileName),["summary"]=$"交付版 V{number:00}"});
        Adopt(edition,$"已交付 V{number:00}   ·   {Path.GetFileName(f.FileName)}");
    }
    internal static O Version(string file,int n)=>Engine.Send("version",new O{["file"]=file,["number"]=n});
    public void History()
    {
        if(!Commit())return;
        if(FilePath==""){Alert("首次编辑后自动记录版本。");return;}
        HistoryFor(FilePath,this);
    }
    internal static void HistoryFor(string file,Editor? current)
    {
        var versions=Engine.Send("history",new O{["file"]=file}).List("versions").OrderByDescending(v=>v.I("version")).ToArray();
        if(versions.Length==0){Alert("本机还没有该项目的版本。");return;}
        var w=PanelWindow("版本历史    ·    "+Path.GetFileName(file),1080,680,out var root);
        var line=root.Add(new WrapPanel(),Dock.Top);line.Add(Btn("交付日变化",()=>DeliveryChanges(file)));
        line.Add(Text("版本  ",12,Sub));
        var keyword=line.Add(Input("",195));keyword.ToolTip="版本号、名称、时间、来源";
        line.Add(Text("    内容  ",12,Sub));
        var content=line.Add(Input("",195));content.ToolTip="任务、内容、字段、#ID";
        line.Add(Text("    Ctrl 选两版对比    ",12,Sub));
        var actions=root.Add(new WrapPanel(),Dock.Bottom);
        var list=root.Add(Results(),Dock.Left);list.Width=320;list.SelectionMode=SelectionMode.Extended;
        var details=root.Add(new DockPanel{Margin=new(14,8,0,8)});
        var heading=details.Add(Text("",13,Ink,true),Dock.Top);heading.TextWrapping=TextWrapping.Wrap;
        var diff=details.Add(Results(),Dock.Bottom);diff.Height=165;
        var chart=details.Add(new ReviewTimeline());
        int chosen=0;
        var searchIndex=new Dictionary<int,(string name,string text,HashSet<int> ids)>();
        int generation=0;
        int[] Numbers()=>list.SelectedItems.Cast<ListBoxItem>().Select(it=>(int)it.Tag).Order().ToArray();
        async void Reload(){
            int run=++generation;
            list.Items.Clear();chosen=0;chart.Clear();diff.Items.Clear();heading.Text="正在查找…";
            var title=keyword.Text.Trim();var term=content.Text.Trim();
            try{
                foreach(var v in versions){
                    int n=v.I("version");
                    if(!searchIndex.TryGetValue(n,out var index)){
                        index=await System.Threading.Tasks.Task.Run(()=>{
                            var frame=Engine.Send("historyIndex",new O{["file"]=file,["number"]=n});
                            return (frame.S("name"),frame.S("text"),frame.Arr("ids").Select(t=>(int)t!).ToHashSet());
                        });
                        if(generation!=run)return;
                        searchIndex[n]=index;
                    }
                    string text=$"历史 {n}   {index.name}\n{DateTime.Parse(v.S("created")):yyyy-MM-dd HH:mm}   {v.S("source")}\n{v.S("summary")}";
                    if(!text.Contains(title,StringComparison.OrdinalIgnoreCase)&&!($"V{n}").Equals(title,StringComparison.OrdinalIgnoreCase))continue;
                    if(term.StartsWith('#')&&int.TryParse(term[1..],out int id)){
                        if(!index.ids.Contains(id))continue;
                        text+="\n固定 ID #"+id;
                    }else if(term!=""&&!index.text.Contains(term,StringComparison.OrdinalIgnoreCase)&&!text.Contains(term,StringComparison.OrdinalIgnoreCase))continue;
                    list.Items.Add(new ListBoxItem{Content=Text(text,12,Ink),ToolTip=text,Padding=new(7,8,7,8),Tag=n});
                    if(list.Items.Count==1)list.SelectedIndex=0;
                }
                if(list.Items.Count==0)heading.Text="未找到版本";
            }catch(Exception ex){heading.Text=ex.Message;}
        }
        void Compare(){
            var ns=Numbers();chosen=ns.LastOrDefault();diff.Items.Clear();chart.Clear();
            if(ns.Length==0){heading.Text="未找到版本";return;}
            if(ns.Length>2){heading.Text="请选择一个或两个版本";return;}
            int first=ns.Length==2?ns[0]:chosen==versions[0].I("version")?Math.Max(1,chosen-1):chosen;
            int last=ns.Length==2?chosen:versions[0].I("version");
            var after=Version(file,last);
            if(first==last){heading.Text=$"V{last}   {DeliveryName(after.Obj("plan"))}    {after.S("start")} – {after.S("end")}";chart.Pair(after,after,[],true);return;}
            var before=Version(file,first);
            var delta=Engine.Send("compare",new O{["file"]=file,["old"]=first,["number"]=last});
            heading.Text=$"历史 {first} 空心 · {DeliveryName(before.Obj("plan"))}   →   历史 {last} 实心 · {DeliveryName(after.Obj("plan"))}     {delta.S("summary")}\n{delta.S("delivery")}";
            var changes=delta.List("items").ToArray();
            foreach(var row in changes)diff.Items.Add(DetailItem(row));
            chart.Pair(before,after,changes,true);
        }
        list.SelectionChanged+=(_,_)=>Run(Compare);
        diff.SelectionChanged+=(_,_)=>{if(diff.SelectedItem is ListBoxItem {Tag:int id})chart.FocusId(id);};
        var delay=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(300)};
        delay.Tick+=(_,_)=>{delay.Stop();Run(Reload);};
        keyword.TextChanged+=(_,_)=>{delay.Stop();delay.Start();};
        content.TextChanged+=(_,_)=>{delay.Stop();delay.Start();};
        w.Closed+=(_,_)=>{generation++;delay.Stop();};
        bool One(){if(Numbers().Length==1)return true;Alert("请只选择一个版本。");return false;}
        var replay=actions.Add(Btn("回放所选",()=>{
            var selected=Numbers();
            if(selected.Length==2)ReplayWindow(file,selected[1],selected[0]);
            else if(chosen>1)ReplayWindow(file,chosen);
            else Alert("首个版本没有上一版。");
        },"\uE768",2,"选一个版本看本次修改，选两个版本看区间内的全部修改"));
        line.Add(Btn("自选回放区间",()=>ReplayWindow(file,pick:true)));
        actions.Add(Btn("另存副本",()=>{
            if(!One())return;
            var f=new SaveFileDialog{Filter="APlus Project|*.aproj",FileName=Path.GetFileNameWithoutExtension(file)+$" V{chosen}.aproj"};
            if(f.ShowDialog()!=true)return;
            if(File.Exists(f.FileName)||f.FileName.Equals(file,StringComparison.OrdinalIgnoreCase))throw new IOException("请选择新文件名。");
            Engine.Send("save",new O{["file"]=f.FileName,["plan"]=Version(file,chosen).Obj("plan").Copy(),["summary"]="从历史恢复副本"});
        }));
        if(current!=null && !current.ReadOnlyMode&&!current.Trial)actions.Add(Btn("恢复为新版本",()=>{
            if(!One()||!Confirm($"将 V{chosen} 恢复为新版本？原有历史会保留。"))return;
            var plan=Version(file,chosen).Obj("plan").Copy();plan["nextId"]=Math.Max(plan.I("nextId"),current.Plan.I("nextId"));
            current.Record(current.Execute(new O{["plan"]=plan},"恢复版本 "+chosen),"已恢复");w.Close();
        },"",1));
        list.SelectionChanged+=(_,_)=>{
            int count=Numbers().Length;
            foreach(UIElement b in actions.Children)b.IsEnabled=count==1 || (b==replay && count==2);
        };
        foreach(UIElement b in actions.Children)b.IsEnabled=false;
        root.AddHandler(Keyboard.KeyDownEvent,new KeyEventHandler((_,e)=>{if(e.Key==Key.Escape)w.Close();}));
        line.Add(Btn("关闭",w.Close));w.Loaded+=(_,_)=>Reload();w.ShowDialog();
    }
    sealed record DeliveryRow(int 编号,string 类型,string 任务,string 字段,string 原值,string 新值);
    static void DeliveryChanges(string file){
        if(file==""){Alert("保存计划后可以查看交付日变化。");return;}
        var history=Engine.Send("history",new O{["file"]=file}).List("versions").OrderBy(v=>v.I("version")).ToArray();
        var w=PanelWindow("交付日变化",1020,660,out var root);
        var events=root.Add(Results(),Dock.Top);events.Height=158;
        var changes=root.Add(Table(),Dock.Bottom);changes.Height=148;
        var chart=root.Add(new ReviewTimeline());
        events.SelectionChanged+=(_,_)=>Run(()=>{
            if(events.SelectedItem is not ListBoxItem {Tag:ValueTuple<int,int> pair})return;
            var a=Version(file,pair.Item1);var b=Version(file,pair.Item2);
            var diff=Engine.Send("compare",new O{["file"]=file,["old"]=pair.Item1,["number"]=pair.Item2}).List("items").ToArray();
            var rows=new List<DeliveryRow>();
            foreach(var item in diff){
                foreach(var field in item.List("dates").Concat(item.List("fields")).Where(v=>v.B("changed")))
                    rows.Add(new(item.I("id"),item.S("action"),item.S("name"),field.S("name"),field.S("before"),field.S("after")));
            }
            changes.ItemsSource=rows;
            chart.Pair(a,b,diff,true);
        });
        changes.SelectionChanged+=(_,_)=>{if(changes.SelectedItem is DeliveryRow r)chart.FocusId(r.编号);};
        w.Loaded+=async(_,_)=>{
            try{
                int prev=0;DateTime? end=null;
                foreach(var v in history){
                    int n=v.I("version");var d=await System.Threading.Tasks.Task.Run(()=>Version(file,n).Day("end"));
                    if(!w.IsVisible)return;
                    if(end is {} old&&old!=d){
                        int days=(d-old).Days;
                        events.Items.Insert(0,new ListBoxItem{Tag=(prev,n),Padding=new(6),Content=$"历史 {n}    {v.S("created")}   {v.S("source")}   {old.Iso()} → {d.Iso()}   {(days>0?"推迟":"提前")} {Math.Abs(days)} 天    {v.S("summary")}"});
                    }
                    end=d;prev=n;
                }
                if(events.Items.Count>0)events.SelectedIndex=0;else events.Items.Add("暂无交付日期变化");
            }catch(Exception ex){events.Items.Add(ex.Message);}
        };
        w.ShowDialog();
    }
}
