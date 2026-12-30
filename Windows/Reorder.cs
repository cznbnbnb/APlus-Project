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
        public Block(Editor doc)
        {
            Tasks = doc.Tasks;
            Selection = new(doc.SelectedIDs);
            int lastEnd = 0;
            for (int i = 0; i < Tasks.Count; i++)
            {
                var task = Tasks[i];
                if (doc.HideDone && task.I("progress")==100) hidden.Add(i);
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
                return parent==0 ? null : new("after",parent,"升一级，移到父任务之后",parent);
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
                    "indent" => new("parent",id,"降一级，移入「"+Tasks[i].S("title")+"」",id),
                    "up" => new("before",id,"上移"),
                    "down" => new("after",id,"下移"),
                    _ => null
                };
            }
            return null;
        }
    }

    Block? movingRows;
    RowDrop? proposed;
    bool crossedRow, clickToSelect, foldOnClick;
    int hoverParent;
    long enteredAt;
    readonly DispatcherTimer rowTimer = new() { Interval=TimeSpan.FromMilliseconds(24) };
    internal bool CanReorder => !doc.ReadOnlyMode && doc.Query.Trim()=="" && doc.Filter=="";
    const string FilterHint = "请先清除搜索或状态筛选，再移动任务";
    const string LevelHint = "请选择同一父任务、同一阶段下可以调整的任务";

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
    internal RowDrop? RowDestination(Block block,Point p,Point start,double fromY,long now,
        ref bool crossed,ref int over,ref long since,out string hint)
    {
        hint="松开取消";
        if (Math.Abs(p.Y-start.Y+Y-fromY)>=rh*.52) crossed=true;
        if ((p.X<0 && (crossed || p.X < -48 || p.X-start.X > -18)) || p.X>=split || p.Y<hh || p.Y>=H) { over=0; return null; }
        if (!crossed)
        {
            over=0;
            if (Math.Abs(p.X-start.X)<18) { hint="右拖降级，左拖升级，上下拖动调整顺序"; return null; }
            var dest=block.Relative(p.X>start.X ? "indent" : "outdent");
            hint=dest?.Hint ?? LevelHint;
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
        return new("parent",id,"作为「"+target.Title+"」的子任务，自动汇总工期",id);
    }
    void UpdateRows(Point p,long now)
    {
        if (movingRows==null) return;
        proposed=RowDestination(movingRows,p,origin,originY,now,ref crossedRow,ref hoverParent,ref enteredAt,out var hint);
        int count=movingRows.Members.Count;
        doc.Status($"移动 {count} 项    ·    "+(proposed?.Hint ?? hint));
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
    }
    void StopRows()
    {
        rowTimer.Stop(); movingRows=null; proposed=null;
        crossedRow=clickToSelect=foldOnClick=false; hoverParent=0;
        Cursor=Cursors.Arrow;
    }
    internal void MoveRelative(string direction)
    {
        if (!CanReorder) { doc.Status(FilterHint); return; }
        var block = new Block(doc);
        if (block.Relative(direction) is RowDrop drop) doc.ApplyMove(block,drop);
        else doc.Status(LevelHint);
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
