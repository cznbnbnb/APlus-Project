using System.Windows.Controls.Primitives;
namespace APlus;

sealed partial class Editor
{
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
            if(t.Length>0)foreach(var item in Tasks.Where(x=>x.I("id")!=id && (x.S("title").Contains(t,StringComparison.OrdinalIgnoreCase)||t=="#"+x.I("id"))).Take(20))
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
    void RelationRows()
    {
        if(relationId==0||!Items.TryGetValue(relationId,out var center))return;
        var links=Plan.List("tasks").First(t=>t.I("id")==relationId).List("links").ToArray();
        void Side(bool outgoing,IEnumerable<int> ids){
            var band=this.Add(new DockPanel{Background=outgoing?Light:Sand,Height=35},Dock.Top);
            var head=band.Add(Text(outgoing?"  后置":"  前置",12,outgoing?Blue:Warn,true),Dock.Left);head.Width=68;
            band.Add(Btn("编辑关系",()=>RelationsPanel(relationId)),Dock.Right);
            if(!outgoing)band.Add(Btn("",()=>ToggleRelations(relationId),"\uE711",0,"关闭对照"),Dock.Right);
            var strip=Row();band.Add(new ScrollViewer{Content=strip,HorizontalScrollBarVisibility=ScrollBarVisibility.Hidden,VerticalScrollBarVisibility=ScrollBarVisibility.Disabled});
            foreach(int other in ids.Distinct().Where(Items.ContainsKey)){
                var t=Items[other];var target=outgoing?t:center;
                string edge=string.Join("、",Parts(target.S("rowPred")).Where(x=>System.Text.RegularExpressions.Regex.Match(x,@"^\d+").Value==(outgoing?center:t).S("row")));
                strip.Add(Btn($"{t.S("row")}  {t.S("title")}   {edge}",()=>RelationsPanel(relationId), "", 0,t.S("start")+"  –  "+t.S("end")));
                strip.Add(Btn("↗",()=>{relationId=0;NavigateTo(other);}));
            }
            if(strip.Children.Count==0)strip.Add(Text("暂无关系",12,Sub));
        }
        Side(false,links.Select(o=>o.I("id")));Side(true,center.Arr("successors").Select(n=>n!.GetValue<int>()));
    }
    internal void NavigateTo(int id)
    {
        if(!Items.ContainsKey(id))return;
        if(!Board.VisibleIds().Contains(id)){Filter=Query="";HideDone=ShowSearch=false;Folded.Clear();Collapsed.Clear();}
        Refresh();SelectTask(id);Board.Ensure(id,"title");if(Items[id]["start"]!=null)Board.Locate(Items[id].Day("start"));
    }
    internal void RelationsPanel(int id)
    {
        if(!Commit()||ReadOnlyMode||!Items.TryGetValue(id,out var item))return;
        var w=PanelWindow($"依赖关系   ·   {item.S("row")}  {item.S("title")}",790,535,out var panel);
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
            var candidates=Tasks.Where(t=>t.I("id")!=id).ToArray();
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
                        int from=Tasks[row-1].I("id"); if(after && from!=id)continue;
                        int other=after?dest:from;int pos=k;var rel=m.Groups[2].Value;
                        var r=stack.Add(new DockPanel{Margin=new(6,2,6,2)});
                        r.Add(Btn("移除",()=>Stage(dest,from,pos,null)),Dock.Right);
                        r.Add(Btn("修改",()=>{var v=Ask("关系与间隔","新关系",rel);if(!string.IsNullOrWhiteSpace(v))Stage(dest,from,pos,v.Trim());}),Dock.Right);
                        r.Add(Text(rel,13,Blue,true),Dock.Right).Width=96;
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
