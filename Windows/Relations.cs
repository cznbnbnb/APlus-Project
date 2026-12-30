using System.Windows.Controls.Primitives;
namespace APlus;

sealed partial class Editor
{
    // A stage can gate outside work. Its own stored input, and a child referring
    // back to its own stage, remain in the file for a later dissolve.
    internal bool ActiveDependency(int from,int to)
    {
        if(from==to||Items[to]["phaseSummary"]!=null)return false;
        if(Items[from]["phaseSummary"]==null)return true;
        for(int parent=Items[to].I("parentId");parent!=0;parent=Items[parent].I("parentId"))
            if(parent==from)return false;
        return true;
    }
    Popup? suggestions;
    void CloseSuggest(){if(suggestions!=null)suggestions.IsOpen=false;suggestions=null;}
    void SuggestLinks(TextBox box,int id)
    {
        var list=Results();list.Margin=new();list.MaxHeight=218;list.Width=Math.Min(500,box.Width);
        var popup=new Popup{PlacementTarget=box,Placement=PlacementMode.Bottom,Child=list,StaysOpen=true,AllowsTransparency=true};
        suggestions=popup;bool updating=false;
        (int,int) Fragment(){
            int a=box.CaretIndex,b=a;
            while(a>0 && !",，、;；".Contains(box.Text[a-1]))a--;
            while(b<box.Text.Length && !",，、;；".Contains(box.Text[b]))b++;
            return(a,b);
        }
        void FilterList(){
            if(updating||suggestions!=popup||!box.IsLoaded)return;
            var (a,b)=Fragment();string t=box.Text[a..b].Trim();list.Items.Clear();
            if(t.Length>0)foreach(var item in Tasks.Where(x=>(id==0||ActiveDependency(x.I("id"),id)) && (x.S("title").Contains(t,StringComparison.OrdinalIgnoreCase)||t=="#"+x.I("id"))).Take(20))
                list.Items.Add(new ListBoxItem{Tag=item.S("row")+"FS",Content=$"{item.I("row")}    {item.S("title")}     #{item.I("id")}    {item.S("phase")}",Padding=new(8,5,8,5)});
            popup.IsOpen=list.Items.Count>0;list.SelectedIndex=0;
        }
        void Choose(){
            if(list.SelectedItem is not ListBoxItem {Tag:string value})return;
            var (a,b)=Fragment();updating=true;box.Text=box.Text[..a]+value+box.Text[b..];box.CaretIndex=a+value.Length;
            popup.IsOpen=false;box.Focus();updating=false;
        }
        box.TextChanged+=(_,_)=>FilterList();box.SelectionChanged+=(_,_)=>FilterList();
        list.PreviewMouseDown+=(_,e)=>{if(ItemsControl.ContainerFromElement(list,e.OriginalSource as DependencyObject) is ListBoxItem item){e.Handled=true;list.SelectedItem=item;Choose();}};
        box.PreviewKeyDown+=(_,e)=>{
            if(!popup.IsOpen)return;
            if(e.Key==Key.Escape)popup.IsOpen=false;
            else if(e.Key is Key.Down or Key.Up){list.SelectedIndex=Math.Clamp(list.SelectedIndex+(e.Key==Key.Down?1:-1),0,list.Items.Count-1);list.ScrollIntoView(list.SelectedItem);}
            else if(e.Key is Key.Enter or Key.Tab)Choose();
            else return;e.Handled=true;
        };
        box.Unloaded+=(_,_)=>popup.IsOpen=false;
    }
    int relationId;
    internal void ToggleRelations(int id)
    {
        relationId=relationId==id?0:id;Chrome();Board.Ensure(id,"pred");
    }
    readonly List<(DockPanel bar,bool after)> relationBands=[];
    internal void PlaceBands(){
        if(relationBands.Count==0)return;
        var cell=Board.Cell(relationId,"pred");
        foreach(var (band,after) in relationBands){
            band.Width=Math.Max(1,Board.ActualWidth);
            double y=after?cell.Bottom:cell.Top-34;
            if(cell.Top<80)y=cell.Bottom+(after?34:0);
            if(cell.Bottom+38>Board.ActualHeight)y=cell.Top-(after?34:68);
            band.Visibility=cell.Top>=Board.ActualHeight||!Board.IsVisibleRow(relationId)||Typing?Visibility.Collapsed:Visibility.Visible;
            Canvas.SetTop(band,Math.Max(0,y));
        }
    }
    void RelationRows()
    {
        foreach(var (band,_) in relationBands)overlay.Children.Remove(band);relationBands.Clear();
        if(relationId==0||!Items.TryGetValue(relationId,out var center)||center["phaseSummary"]!=null)return;
        var links=Plan.List("tasks").First(t=>t.I("id")==relationId).List("links").ToArray();
        void Side(bool outgoing,IEnumerable<int> ids){
            var list=ids.Distinct().Where(i=>outgoing?ActiveDependency(relationId,i):ActiveDependency(i,relationId)).ToArray();
            var band=new DockPanel{Background=outgoing?Light:Sand,Height=34};
            var head=band.Add(Text("",12,outgoing?Blue:Warn,true));head.Width=132;
            var strip=Row();int page=0;int count=Math.Max(1,(list.Length+1)/2);
            band.Add(Btn("关闭",()=>ToggleRelations(relationId)),Dock.Right);
            band.Add(Btn("编辑关系",()=>RelationsPanel(relationId)),Dock.Right);
            band.Add(Btn("下一页",()=>{page=(page+1)%count;Draw();}),Dock.Right);
            band.Add(Btn("上一页",()=>{page=(page+count-1)%count;Draw();}),Dock.Right);
            band.Add(strip);
            void Draw(){
                strip.Children.Clear();head.Text=$"  {(outgoing?"后置":"前置")} {list.Length} 项 · {page+1}/{count}";
                foreach(int other in list.Skip(page*2).Take(2)){
                    var t=Items[other];var target=outgoing?t:center;
                    string edge=string.Join("、",Parts(target.S("rowPred")).Where(x=>System.Text.RegularExpressions.Regex.Match(x,@"^\d+").Value==(outgoing?center:t).S("row")));
                    strip.Add(Btn($"{t.S("row")}  {edge}  {t.S("title")}",()=>RelationsPanel(relationId,other),"",0,t.S("title")+"  "+edge)).MaxWidth=169;
                    strip.Add(Btn("↗",()=>{relationId=0;NavigateTo(other);},"",0,"定位源任务"));
                }
                if(strip.Children.Count==0)strip.Add(Text("暂无关系",12,Sub));
            }
            Draw();overlay.Children.Add(band);relationBands.Add((band,outgoing));
        }
        Side(false,links.Select(o=>o.I("id")));Side(true,center.Arr("successors").Select(n=>n!.GetValue<int>()));PlaceBands();
    }
    internal void NavigateTo(int id)
    {
        if(!Items.ContainsKey(id))return;
        if(ShowingKanban){
            if(cardVisible.Contains(id)){RevealCard(id);return;}
            SwitchView(ScheduleView);
            if(ShowingKanban)return;
            LeaveCardScope();
        }
        restorePosition??=CaptureView();Board.Reveal(id);Board.Recalc();if(!Board.VisibleIds().Contains(id)){ReportIds=null;Filter=Query="";HideDone=ShowSearch=false;}
        Refresh();SelectTask(id);Board.Ensure(id,"title");
        var span=DisplayFields(Items[id],"start");
        if(span["start"]!=null)Board.Locate(span.Day("start"));
    }
    internal void RelationsPanel(int id,int focus=0,string preferred="")
    {
        if(!Commit()||ReadOnlyMode||!Items.TryGetValue(id,out var item)||PhaseLocked(id))return;
        var w=PanelWindow($"依赖关系   ·   {item.S("row")}  {item.S("title")}",790,535,out var panel);
        Place(w,id,"pred");
        var line=panel.Add(Row(),Dock.Bottom);
        var hint=panel.Add(Text("编辑类型及间隔，例如 FS、SS+2、FF-1、SF。应用后可一次撤销。",12,Sub),Dock.Top);
        var stack=new StackPanel();panel.Add(new ScrollViewer{Content=stack,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,Margin=new(0,12,0,12)});
        var staged=new Dictionary<int,string>();bool applied=false;
        string Pred(int key)=>staged.GetValueOrDefault(key,Items[key].S("rowPred"));
        O[] Edits()=>staged.Where(p=>p.Value!=Items[p.Key].S("rowPred")).Select(p=>Edit("update",p.Key,"pred",p.Value)).ToArray();
        O Preview()=>Transform("preview",new O{["edits"]=new A(Edits().Select(o=>(JsonNode)o).ToArray())});
        void Stage(int target,int from,int index,string? relation){
            var entries=Parts(Pred(target)).ToList();
            if(index>=0)entries.RemoveAt(index);
            if(relation!=null)entries.Insert(index>=0?index:entries.Count,Items[from].S("row")+relation.ToUpperInvariant());
            string? prior=staged.GetValueOrDefault(target);
            staged[target]=string.Join(", ",entries);
            try{
                var next=Preview();
                hint.Text=$"预演交付   {State.S("end")} → {next.S("end")}      {Edits().Length} 行有修改";
                Render();
            }catch{if(prior==null)staged.Remove(target);else staged[target]=prior;throw;}
        }
        void Add(bool after){
            var candidates=Tasks.Where(t=>after?ActiveDependency(id,t.I("id")):ActiveDependency(t.I("id"),id)).ToArray();
            int n=Pick(after?"添加后置任务":"添加前置任务",candidates.Select(t=>$"{t.S("row")}    {t.S("title")}    #{t.I("id")}    {t.S("phase")}"));
            if(n<0)return;
            var value=Ask("关系类型与间隔","FS、SS、FF 或 SF，可加减天数","FS");if(string.IsNullOrWhiteSpace(value))return;
            int other=candidates[n].I("id");Stage(after?other:id,after?id:other,-1,value.Trim());
        }
        void Render(){
            stack.Children.Clear();
            foreach(bool after in new[]{false,true}){
                var header=stack.Add(new DockPanel{Background=after?Light:Sand,Margin=new(0,4,0,5)});
                header.Add(Btn(after?"＋ 后置任务":"＋ 前置任务",()=>Add(after)),Dock.Left);
                header.Add(Text(after?"后续工作":"上游条件",12,after?Blue:Warn));
                foreach(var target in after?Tasks.Where(t=>t.I("id")!=id):new[]{item}){
                    int dest=target.I("id");var entries=Parts(Pred(dest));
                    for(int k=0;k<entries.Length;k++){
                        var m=System.Text.RegularExpressions.Regex.Match(entries[k],@"^(\d+)(.*)$");
                        if(!int.TryParse(m.Groups[1].Value,out int row)||row<1||row>Tasks.Count)continue;
                        int from=Tasks[row-1].I("id"); if(after && from!=id || !ActiveDependency(from,dest))continue;
                        int other=after?dest:from;int pos=k;var rel=m.Groups[2].Value;
                        var r=stack.Add(new DockPanel{Margin=new(6,2,6,2)});
                        r.Add(Btn("移除",()=>Stage(dest,from,pos,null)),Dock.Right);
                        r.Add(Btn("修改",()=>{var types=new[]{"FS","FF","SS","SF"};int ix=Pick("关系类型",types.Select(x=>x+(rel.StartsWith(x)?" · 当前":"")));if(ix<0)return;
                            var lag=Ask("工作日间隔","提前为负数，延后为正数",System.Text.RegularExpressions.Regex.Match(rel,@"[+-]\d+").Value);
                            if(lag!=null){int n=lag==""?0:int.Parse(lag);Stage(dest,from,pos,types[ix]+(n==0?"":n.ToString("+0;-0")));}}),Dock.Right);
                        if(other==focus&&(preferred==""||rel.StartsWith(preferred)||preferred=="FS"&&rel=="")){
                            r.Background=Light;r.Loaded+=(_,_)=>r.BringIntoView();
                        }
                        r.Add(Text(rel==""?"FS":rel,13,Blue,true),Dock.Right).Width=96;
                        r.Add(Text($"{Items[other].S("row")}   {Items[other].S("title")}    ·    #{other}",13,Ink));
                    }
                }
            }
        }
        line.Add(Btn("取消",w.Close));line.Add(Btn("应用全部",()=>{if(Edits().Length==0||Change("编辑上下游关系",Edits())){applied=true;SelectTask(id,"pred");Board.Ensure(id,"pred");w.Close();}},"",1));
        w.Closing+=(_,ev)=>{if(!applied&&Edits().Length>0&&!Confirm("放弃尚未应用的关系修改？"))ev.Cancel=true;};
        Render();w.ShowDialog();
    }
}
