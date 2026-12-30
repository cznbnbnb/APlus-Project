namespace APlus;

// Row moves use fixed task IDs. Visible row numbers include phase headings and can
// change while the pointer scrolls. Only the final drop goes to the Swift engine.
sealed partial class Board
{
    internal record RowDrop(string Field, int Target, string Hint, int Highlight = 0, int Gap = -1, string? Phase = null);
    internal sealed class Block
    {
        public readonly List<int> Roots = [];
        public readonly HashSet<int> Members = [];
        public readonly HashSet<int> Selection;
        public readonly List<O> Tasks;
        readonly HashSet<int> hidden = [];
        readonly string? parentName;
        readonly bool restoresParent;
        public Block(Editor doc)
        {
            Tasks = doc.Tasks;
            Selection = new(doc.SelectedIDs);
            int lastEnd = 0;
            for (int i = 0; i < Tasks.Count; i++)
            {
                var task = Tasks[i];
                if (doc.HideDone && !doc.Board.incomplete.Contains(task.I("id"))) hidden.Add(i);
                bool inside = Members.Contains(task.I("parentId"));
                if (!inside && !Selection.Contains(task.I("id"))) continue;
                if (!inside)
                {
                    // Bridge completed siblings only when the completed-row filter is active.
                    if (Roots.Count>0 && doc.HideDone && i>lastEnd && Siblings(Roots[^1],i)
                        && Enumerable.Range(lastEnd,i-lastEnd).All(j=>hidden.Contains(j) && Tasks[j].S("phase")==task.S("phase")))
                    {
                        for (int j=lastEnd;j<i;j++)
                        {
                            if (!Members.Contains(Tasks[j].I("parentId"))) Roots.Add(j);
                            Members.Add(Tasks[j].I("id"));
                        }
                    }
                    Roots.Add(i);
                }
                Members.Add(task.I("id")); lastEnd = i+1;
            }
            if(Roots.Count>0 && Tasks[Roots[0]].I("parentId") is >0 and var parent){
                parentName=doc.Items[parent].S("title");
                restoresParent=!Tasks.Any(t=>t.I("parentId")==parent && !Members.Contains(t.I("id")));
            }
        }
        bool Siblings(int a,int b) => Tasks[a].I("parentId")==Tasks[b].I("parentId") && Tasks[a].S("phase")==Tasks[b].S("phase");
        public RowDrop? Relative(string direction)
        {
            if (Roots.Count==0) return null;
            int first=Roots[0], last=Roots[^1];
            if (!Roots.All(i=>Siblings(first,i))) return null;
            if (direction=="outdent")
            {
                int parent=Tasks[first].I("parentId");
                return parent==0 ? null : new("after",parent,$"← 升一级 · 移出「{parentName}」"+(restoresParent?" · 恢复为普通任务":""),parent);
            }
            int step=direction=="down" ? 1 : -1;
            int depth=Tasks[first].I("depth");
            for (int i=(step>0 ? last : first)+step; i>=0 && i<Tasks.Count; i+=step)
            {
                if (Tasks[i].I("depth")>depth) continue;
                if (!Siblings(first,i)) break;
                if (hidden.Contains(i)) continue;
                int id=Tasks[i].I("id");
                return direction switch
                {
                    "indent" => new("parent",id,"→ 降一级 · 移入「"+Tasks[i].S("title")+"」"+(Tasks[i]["phaseSummary"]==null?" · 转为阶段":""),id),
                    "up" => new("before",id,"上移"),
                    "down" => new("after",id,"下移"),
                    _ => null
                };
            }
            return null;
        }
        public string Blocked(string direction){
            if(Roots.Count==0 || !Roots.All(i=>Siblings(Roots[0],i)))return "所选任务不在同一层级或阶段，无法一起移动";
            return direction switch{
                "indent"=>"→ 无法降级 · 同一阶段内没有可移入的上一项",
                "outdent"=>"← 无法升级 · 已在最上层",
                _=>"已在当前层级的边界"
            };
        }
    }

    Block? movingRows;
    RowDrop? proposed;
    bool crossedRow, clickToSelect, rowRefused;
    string rowHint="";
    long offsetStart;
    double offsetFrom,offsetTo,offsetNow;
    double RowOffset(int id)=>offsetNow!=0 && movingRows!.Members.Contains(id)?offsetNow*Zoom:0;
    int hoverParent;
    long enteredAt;
    readonly DispatcherTimer rowTimer = new() { Interval=TimeSpan.FromMilliseconds(24) };
    internal bool CanReorder => !doc.ReadOnlyMode && doc.Query.Trim()=="" && doc.Filter=="" && doc.ReportIds==null;
    string FilterHint => doc.ReportIds!=null?"当前只显示部分任务，请点底部「清除」再移动任务":"请先清除搜索或状态筛选，再移动任务";

    void StartRows()
    {
        if (!CanReorder) { doc.Status(FilterHint); return; }
        movingRows = new Block(doc); ResetHover(); Cursor=Cursors.SizeAll;
        rowTimer.Start();
    }
    void TickRows()
    {
        if (drag!="row" || !IsMouseCaptured || Mouse.LeftButton!=MouseButtonState.Pressed)
        {
            rowTimer.Stop();
            if (drag=="row") CancelDrag();
            return;
        }
        if (crossedRow && cursor.X>=0 && cursor.X<split && cursor.Y>=hh && cursor.Y<H)
        {
            double distance=Math.Max(0,cursor.Y-H+26)-Math.Max(0,hh+26-cursor.Y);
            if (distance!=0) { Y+=Math.Sign(distance)*Math.Max(1,Math.Abs(distance)*.45); MeasureChart(); }
        }
        UpdateRows(cursor, Environment.TickCount64);
    }
    [System.Runtime.InteropServices.DllImport("user32.dll",ExactSpelling=true)]
    static extern nint MonitorFromPoint(System.Drawing.Point pt,uint flags);

    internal RowDrop? RowDestination(Block block,Point p,Point start,double fromY,long now,
        ref bool crossed,ref int over,ref long since,out string hint,out bool refused,double screenLeftGap=double.PositiveInfinity)
    {
        hint="松开取消";refused=false;
        if (Math.Abs(p.Y-start.Y+Y-fromY)>=rh*.52) crossed=true;
        if ((p.X<0 && (crossed || p.X < -48)) || p.X>=split || p.Y<hh || p.Y>=H) { over=0; return null; }
        if (!crossed)
        {
            over=0;
            double left=start.X-p.X;
            bool edgeOutdent=screenLeftGap<=1 && left>=6 && left+screenLeftGap<18 && left>Math.Abs(p.Y-start.Y);
            if (Math.Abs(left)<18 && !edgeOutdent) {
                hint=Math.Abs(p.X-start.X)<4?"← 升一级    → 降一级    ↕ 调整顺序":
                    (p.X>start.X?"→ 继续右拖降一级":"← 继续左拖升一级")+" · 松开取消";
                return null;
            }
            var direction=p.X>start.X ? "indent" : "outdent";
            var dest=block.Relative(direction);
            refused=dest==null;
            hint=dest?.Hint ?? block.Blocked(direction);
            return dest;
        }
        int i=Hit(p);
        if (i<0) { over=0; return null; }
        double fraction=(p.Y-Top(i))/rh;
        bool gap=i>=rows.Count || fraction<.26 || fraction>=.74;
        if (gap && fraction>=.74) i++;
        if (i>=rows.Count)
        {
            over=0;
            if (block.Tasks.Count==0 || block.Members.Contains(block.Tasks[^1].I("id"))) return null;
            return new("parent",0,"移至末尾",Gap:rows.Count);
        }
        var target=rows[i];
        if (target.Task==null)
        {
            over=0;
            if (!int.TryParse(target.Group.Split('-')[0], out int head) || block.Members.Contains(head)) return null;
            var phase=doc.Items[head].S("phase");
            if (!gap) phase=string.Join(" / ",phase.Split(['/', '／'],StringSplitOptions.TrimEntries).Take(target.Depth+1));
            return new("before",head,"移到「"+phase+"」开头",Gap:i,Phase:phase);
        }
        int id=target.Id;
        if (block.Members.Contains(id))
        {
            over=0; hint="不能移入自身或子任务";
            return null;
        }
        if (gap)
        {
            over=0;
            int first=block.Roots[0];
            var firstTask=block.Tasks[first];
            if (target.Task.I("row")==first+block.Members.Count+1 && firstTask.I("parentId")==target.Task.I("parentId")
                && firstTask.S("phase")==target.Task.S("phase") && block.Roots.All(j=>block.Tasks[j].I("parentId")==firstTask.I("parentId") && block.Tasks[j].S("phase")==firstTask.S("phase"))) return null;
            return new("before",id,"插入到「"+target.Title+"」之前",Gap:i);
        }
        if (over!=id) { over=id; since=now; }
        if (now-since<320) { hint="停留后移入「"+target.Title+"」，现在松开取消"; return null; }
        return new("parent",id,"移入「"+target.Title+"」"+(target.HasChild?"":" · 转为阶段"),id);
    }
    void UpdateRows(Point p,long now)
    {
        if (movingRows==null) return;
        // The grip can begin less than one indent from a real screen edge.
        // Probe in physical pixels so an adjacent monitor remains a normal drag.
        double screenLeftGap=double.PositiveInfinity;
        if(!crossedRow && !sweepCandidate && anchorColumn=="id" && origin.X-p.X is >=6 and <18){
            var at=PointToScreen(p);
            int x=(int)Math.Round(at.X),y=(int)Math.Round(at.Y);
            double scale=VisualTreeHelper.GetDpi(this).DpiScaleX;
            for(int pixels=0;pixels<=scale;pixels++){
                if(MonitorFromPoint(new(x-pixels-1,y),0)!=0)continue;
                screenLeftGap=pixels/scale;
                break;
            }
        }
        proposed=RowDestination(movingRows,p,origin,originY,now,ref crossedRow,ref hoverParent,ref enteredAt,out var hint,out rowRefused,screenLeftGap);
        double target=crossedRow||proposed==null ? 0 : proposed.Field=="parent" ? 16 : -16;
        if(target!=offsetTo){offsetFrom=offsetNow;offsetTo=target;offsetStart=now;}
        double t=SystemParameters.ClientAreaAnimation&&!SystemParameters.IsRemoteSession?Math.Clamp((now-offsetStart)/220.0,0,1):1;
        offsetNow=offsetFrom+(offsetTo-offsetFrom)*(1+(t-1)*(t-1)*(3*t-1));
        string next=proposed?.Hint ?? hint;
        if(rowHint!=next){rowHint=next;doc.Status($"移动 {movingRows.Members.Count} 项    ·    "+next);}
        Cursor=target!=0?Cursors.SizeWE:rowRefused?Cursors.No:Cursors.SizeAll;
        InvalidateVisual();
    }
    void DrawRowTarget()
    {
        if (movingRows==null) return;
        if (proposed is { Gap:>=0 } drop)
        {
            double y=Top(drop.Gap);
            Box(0,y-1,split,2,Blue);
            g.DrawEllipse(Blue,null,new(5,y),4,4);
        }
        else if (indexes.TryGetValue(proposed?.Highlight ?? hoverParent,out var index))
        {
            var y=Top(index);
            g.DrawRoundedRectangle(null,new Pen(Blue,1.7),new(2,y+1,split-4,rh-2),3,3);
            if (proposed==null)
                Box(2,y+rh-2,(split-4)*Math.Clamp((Environment.TickCount64-enteredAt)/320.0,0,1),2,Blue);
        }
        if(!crossedRow && rowHint!="" && BodyHeight>rh+28){
            double width=Math.Min(W-32,(rowHint.Length*13+28)*Zoom);
            double x=Math.Clamp(cursor.X+12,6,W-width-18);
            double y=cursor.Y+rh/2+28*Zoom<BottomEdge?cursor.Y+rh/2+2:cursor.Y-rh/2-26*Zoom;
            var accent=proposed!=null?Blue:rowRefused?Warn:Sub;
            g.DrawRoundedRectangle(Paper,new Pen(accent,1.1),new(x,y,width,24*Zoom),6,6);
            Label(rowHint,x+8,y,width-16,24*Zoom,accent,11.5,true);
        }
    }
    void StopRows()
    {
        rowTimer.Stop(); movingRows=null; proposed=null;
        crossedRow=clickToSelect=rowRefused=false;hoverParent=0;
        offsetNow=offsetTo=offsetFrom=0;rowHint="";
        Cursor=Cursors.Arrow;
    }
    internal void MoveRelative(string direction)
    {
        if (!CanReorder) { doc.Status(FilterHint); return; }
        var block = new Block(doc);
        if (block.Relative(direction) is RowDrop drop) doc.ApplyMove(block,drop);
        else doc.Status(block.Blocked(direction));
    }
}

sealed partial class Editor
{
    internal void ApplyMove(Board.Block block,Board.RowDrop drop)
    {
        if (ReadOnlyMode || block.Roots.Count==0 || block.Members.Contains(drop.Target) || !ReferenceEquals(block.Tasks,Tasks)) return;
        var edit=Edit("move",null,drop.Field,drop.Target.ToString());
        if (drop.Phase!=null) edit.Obj("fields")["phase"]=drop.Phase;
        edit["ids"]=JsonSerializer.SerializeToNode(block.Roots.Select(i=>Tasks[i].I("id")).ToArray());
        int first=Tasks[block.Roots[0]].I("id");
        if (!Change(drop.Hint,edit)) return;
        if (drop.Field=="parent") Folded.Remove(drop.Target);
        // Expanding the destination must not lose the user's original selection.
        Board.Recalc();
        SelectedIDs=Board.VisibleIds().Where(block.Selection.Contains).ToHashSet();
        Selected=SelectedIDs.Contains(first) ? first : SelectedIDs.FirstOrDefault();
        rangeAnchor=Selected; Col="title";
        if (Selected>0) Board.Ensure(Selected,Col);
        Board.InvalidateVisual(); Status($"移动 {block.Members.Count} 项    ·    "+drop.Hint);
    }
}
