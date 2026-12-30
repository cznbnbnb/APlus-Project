namespace APlus;
sealed partial class Editor
{
    Action? restorePosition;
    internal void RememberPosition()=>restorePosition??=CaptureView();
    internal Action CaptureView(){
        var snapshot=(Selected,rangeAnchor,Col,Filter,Query,ShowSearch,HideDone,ReportIds,reportTitle,Board.X,Board.Y,Board.Pan,Board.Zoom,Board.TimeZoom,Board.ZeroDay);
        var selection=SelectedIDs.ToHashSet();var folds=Folded.ToHashSet();var groups=Collapsed.ToHashSet();
        return ()=>{
            (Selected,rangeAnchor,Col,Filter,Query,ShowSearch,HideDone,ReportIds,reportTitle,Board.X,Board.Y,Board.Pan,Board.Zoom,Board.TimeZoom,Board.ZeroDay)=snapshot;
            SelectedIDs=selection;Folded=folds;Collapsed=groups;Refresh();Board.Focus();
        };
    }
    internal static bool MatchesTask(O t,string q){
        if(q.StartsWith('#')&&int.TryParse(q[1..],out int id))return t.I("id")==id;
        if(int.TryParse(q,out int row))return row==t.I("row");
        return string.Join(" ",t.S("title"),t.S("phase"),t.S("owner"),t.S("note"),Raw(t,"status"),string.Join(" ",t.Obj("displayValues").Select(p=>p.Value))).Contains(q,StringComparison.OrdinalIgnoreCase);
    }
}
sealed partial class Board
{
    readonly List<(Rect bounds,Entry entry)> crumbs=[];
    string fullPath="";
    bool DrawTrail(double x,double width){
        crumbs.Clear();fullPath="";
        if(printing||Y<rh||rows.Count==0)return false;
        int firstRow=Math.Min(rows.Count-1,(int)Math.Ceiling(Y/rh));
        int current=rows.FindIndex(firstRow,r=>r.Task!=null);
        if(current<0||Top(current)>=BottomEdge)return false;
        var trail=parents[rows[current].Id].Where(a=>a.Task!=null?indexes.GetValueOrDefault(a.Id,int.MaxValue)<firstRow:rows.IndexOf(a)<firstRow).ToArray();
        if(trail.Length==0)return false;
        fullPath=string.Join(" › ",trail.Select(t=>t.Title));
        int n=Math.Clamp((int)(width/(77*Zoom)),1,trail.Length);
        var visible=trail.TakeLast(n).ToArray();
        double span=(width-12)/n;
        for(int i=0;i<n;i++){
            var r=new Rect(x+5+i*span,hh/2,span,hh/2-1);crumbs.Add((r,visible[i]));
            string prefix=i==0&&n<trail.Length?$"+{trail.Length-n} › ":i>0?"› ":"";
            Label(prefix+visible[i].Title,r.Left,r.Top,r.Width,r.Height,Blue,10,true);
        }
        return true;
    }
    bool JumpTrail(Point p){
        var entry=crumbs.FirstOrDefault(c=>c.bounds.Contains(p)).entry;
        if(entry==null)return false;
        if(entry.Task!=null)doc.NavigateTo(entry.Id);
        else{doc.RememberPosition();Y=Math.Max(0,rows.IndexOf(entry)*rh);doc.Chrome();InvalidateVisual();}
        return true;
    }
    ContextMenu PhaseMenu(Entry r){
        var m=Menu((doc.Collapsed.Contains(r.Group)?"展开阶段":"折叠阶段",()=>ToggleEntry(r)),("展开全部",ExpandAll));
        if(!doc.ReadOnlyMode){
            var item=new MenuItem{Header="重命名此阶段"};item.Click+=(_,_)=>Run(()=>Rename(r));m.Items.Add(item);
            var add=new MenuItem{Header="在此阶段新增任务"};m.Items.Add(add);
            add.Click+=(_,_)=>Run(()=>{
                var title=Ask("在「"+r.Title+"」新增任务","任务名称")?.Trim();
                if(string.IsNullOrEmpty(title))return;
                var anchor=doc.Tasks.Last(t=>t.I("parentId")==0 && parents[t.I("id")].Contains(r));
                var path=anchor.S("phase").Split(['/','／'],StringSplitOptions.TrimEntries|StringSplitOptions.RemoveEmptyEntries);
                var edit=Edit("add",null,"title",title,"after",anchor.S("id"),"phase",string.Join(" / ",path.Take(r.Depth+1)));
                if(doc.Change("在此阶段新增任务",edit))doc.NavigateTo(doc.Selected);
            });
            var phase=new MenuItem{Header="新增阶段"};phase.Click+=(_,_)=>Run(doc.NewPhase);m.Items.Add(phase);
        }
        return m;
    }
    void Rename(Entry r){
        if(doc.ReadOnlyMode)return;
        var members=doc.Tasks.Where(t=>parents[t.I("id")].Contains(r)).ToArray();
        var result=Form("重命名此阶段",[("阶段名称",r.Title)],"应用",$"当前连续分支共 {members.Length} 项，含隐藏任务。留空移除此级，使用 / 拆分子级。");
        if(result==null||result[0].Trim()==r.Title)return;
        var edits=members.Select(t=>{
            var names=t.S("phase").Split(['/','／'],StringSplitOptions.TrimEntries|StringSplitOptions.RemoveEmptyEntries);
            names[r.Depth]=result[0].Trim();
            return Edit("update",t.I("id"),"phase",string.Join(" / ",names.Where(s=>s!="")));
        }).ToArray();
        doc.Change("重命名阶段",edits);
    }
}
