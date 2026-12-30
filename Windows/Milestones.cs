using Microsoft.Win32;
namespace APlus;

sealed partial class Editor
{
    IEnumerable<O> Gates=>Tasks.Where(t=>t["phaseSummary"]==null&&t.I("duration")==0&&t["end"]!=null);
    static IEnumerable<Editor> OpenPlans=>Application.Current.Windows.OfType<Shell>().SelectMany(s=>s.Docs);
    internal void AlignWindows()
    {
        if(!Commit())return;
        var peers=OpenPlans.Where(p=>p!=this&&p.Gates.Any()).ToArray();
        var here=Gates.ToArray();
        if(here.Length==0||peers.Length==0){Alert("请打开两份各有已排期里程碑的项目，可在不同标签页。");return;}
        var w=Dialog("按里程碑对齐两个窗口",604);var panel=new StackPanel{Margin=new(18)};w.Content=panel;
        var left=Choices(here.Select(x=>RowName(x.I("id"))),Math.Max(0,Array.FindIndex(here,t=>t.I("id")==Selected)),385);
        Labeled(panel,"本项目参照点",left);
        var other=Choices(peers.Select((d,i)=>$"{i+1}    {d.Title}"),0,385);Labeled(panel,"对照项目",other);
        var right=Choices([],0,385);Labeled(panel,"对方参照点",right);
        O[] there=[];
        void Update(){
            var peer=peers[other.SelectedIndex];there=peer.Gates.ToArray();
            right.ItemsSource=there.Select(x=>peer.RowName(x.I("id"))).ToArray();right.SelectedIndex=0;
        }
        other.SelectionChanged+=(_,_)=>Update();Update();
        panel.Add(Text("两份计划以各自的里程碑为第 0 天。点「回到原位」恢复视图。",12,Sub)).Margin=new(4,10,0,10);
        var buttons=panel.Add(Row());buttons.HorizontalAlignment=HorizontalAlignment.Right;
        buttons.Add(Btn("取消",w.Close));buttons.Add(Btn("对齐",()=>w.DialogResult=true,"",1));
        if(w.ShowDialog()!=true||right.SelectedIndex<0)return;
        var target=peers[other.SelectedIndex];
        if(!target.Commit())return;
        if(target.Shell==Shell)Shell.Detach(target);else target.Shell.Select(target);
        AlignAt(here[left.SelectedIndex].I("id"));
        target.AlignAt(there[right.SelectedIndex].I("id"));
        if(!Checks.Running){target.Shell.Activate();Shell.Activate();}
    }
    internal void AlignAt(int id)
    {
        if(!Items.TryGetValue(id,out var milestone)||milestone["end"]==null)return;
        RememberPosition();ReportIds=null;Filter=Query="";HideDone=ShowSearch=false;
        Board.ZeroDay=milestone.Day("end");Board.TimeZoom=1;Board.Reveal(id);Refresh();
        SelectTask(id);Shell.UpdateLayout();Board.Ensure(id,"title");Board.CenterZero();
        Status("第 0 天 · "+RowName(id)+"    "+milestone.S("end"));
    }

    record ProjectLane(string Title,string File,Editor? Doc,O[] Nodes);
    internal void Overview()
    {
        if(!Commit())return;
        var w=PanelWindow("汇总多项目里程碑",1060,645,out var root);
        var toolbar=root.Add(new WrapPanel(),Dock.Top);
        var options=new WrapPanel();
        root.Add(new ScrollViewer{Content=options,MaxHeight=105,VerticalScrollBarVisibility=ScrollBarVisibility.Auto},Dock.Top);
        var timeline=new StackPanel();
        var scroll=new ScrollViewer{Content=timeline,HorizontalScrollBarVisibility=ScrollBarVisibility.Auto,VerticalScrollBarVisibility=ScrollBarVisibility.Auto};
        root.Add(scroll);
        var lanes=new List<(ProjectLane project,CheckBox enabled)>();
        var summary=Text("",13,Sub);
        void Add(ProjectLane p){
            if(p.File!=""&&lanes.Any(l=>l.project.Title==p.Title))p=p with{Title=p.Title+"  ·  "+Path.GetFileNameWithoutExtension(p.File)};
            var box=options.Add(new CheckBox{Content=$"{p.Title}  ·  {p.Nodes.Length} 个节点",ToolTip=p.File,
                IsChecked=true,Margin=new(8,8,16,7),Foreground=Ink});
            lanes.Add((p,box));box.Click+=(_,_)=>Draw();
        }
        void Jump(ProjectLane p,int id){
            w.Close();
            if(p.Doc is {} d){d.Shell.Select(d);if(!Checks.Running)d.Shell.Activate();d.NavigateTo(id);}
            else{Shell.Open(p.File);Shell.Current?.NavigateTo(id);}
        }
        void Draw(){
            timeline.Children.Clear();
            var picked=lanes.Where(i=>i.enabled.IsChecked==true).Select(i=>i.project).ToList();
            var dates=picked.SelectMany(p=>p.Nodes.Select(t=>t.Day("end"))).Order().ToArray();
            summary.Text=$"    {picked.Count} 个项目    ·    {dates.Length} 个节点    ·    点击节点回到任务";
            if(dates.Length==0){timeline.Add(Text("请选择含有已排期里程碑的项目",14,Sub));return;}
            var first=dates[0];int days=Math.Max(1,(dates[^1]-first).Days);
            double width=Math.Max(w.Width-260,Math.Min(4200,days*18));
            double X(DateTime date)=>16+width*(date-first).Days/days;
            var ruler=timeline.Add(new Canvas{Height=38,Width=width+199,Background=Rail});
            int ticks=Math.Min(days,(int)(width/110));
            for(int i=0;i<=ticks;i++){
                var d=first.AddDays((int)Math.Round(days*(double)i/ticks));
                var date=ruler.Add(Text(d.Iso(),12,Sub));Canvas.SetLeft(date,X(d));Canvas.SetTop(date,10);
            }
            foreach(var p in picked){
                var row=timeline.Add(new Canvas{Width=width+199,Background=Paper});
                var name=row.Add(Text(p.Title,14,Ink,true));Canvas.SetLeft(name,16);Canvas.SetTop(name,10);
                var track=row.Add(new Border{Width=width+158,Height=1,Background=Rule});Canvas.SetLeft(track,16);Canvas.SetTop(track,41);
                var ends=new List<double>();
                foreach(var t in p.Nodes.OrderBy(t=>t.Day("end"))){
                    double x=X(t.Day("end"));int level=ends.FindIndex(end=>end<x);
                    if(level<0){level=ends.Count;ends.Add(0);}
                    ends[level]=x+171;
                    var pin=row.Add(new Border{Background=Blue,Height=8,Width=8,CornerRadius=new(4)});
                    Canvas.SetTop(pin,37);Canvas.SetLeft(pin,x);
                    var button=row.Add(Btn(t.Day("end").ToString("M/d")+"  "+t.S("title"),()=>Jump(p,t.I("id")),"",2));
                    button.Width=165;button.ClipToBounds=true;button.ToolTip=t.S("end")+"  "+t.S("title");
                    Canvas.SetLeft(button,x);Canvas.SetTop(button,51+level*36);
                }
                row.Height=65+36*ends.Count;
            }
        }
        toolbar.Add(Btn("添加项目文件…",()=>{
            var picker=new OpenFileDialog{Multiselect=true,Filter="APlus Project|*.aproj"};
            if(picker.ShowDialog(w)!=true)return;
            foreach(var path in picker.FileNames){
                if(lanes.Any(l=>l.project.File.Equals(path,StringComparison.OrdinalIgnoreCase)))continue;
                var state=Engine.Send("inspectFile",new O{["file"]=path});
                Add(new ProjectLane(state.Obj("plan").S("name"),path,null,state.List("tasks").Where(t=>t["phaseSummary"]==null&&t.I("duration")==0&&t["end"]!=null).ToArray()));
            }
            Draw();
        },"",1));
        toolbar.Add(summary);
        foreach(var d in OpenPlans)Add(new ProjectLane(d.Title,d.FilePath,d,d.Gates.ToArray()));
        Draw();w.ShowDialog();
    }
}

sealed partial class Board
{
    internal DateTime? ZeroDay;
    internal double ZeroOffset=>ZeroDay is {} date?DateX(date)+dayWidth/2-(W+split)/2:0;
    internal void CenterZero(){MeasureChart();Pan+=ZeroOffset;MeasureChart();InvalidateVisual();}
    internal bool AxisFocused;
    internal bool PanKey(Key key,bool shift)
    {
        if(!AxisFocused)return false;
        double offset=shift?Math.Max(60,(W-split)*.75):Math.Max(15,dayWidth);
        switch(key){
            case Key.Left: Pan-=offset;break;
            case Key.Right: Pan+=offset;break;
            case Key.Up: Y-=shift?H*.75:rh;break;
            case Key.Down: Y+=shift?H*.75:rh;break;
            case Key.Escape: AxisFocused=false;doc.Status();break;
            default:return false;
        }
        MeasureChart();InvalidateVisual();return true;
    }
}
