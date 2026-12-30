namespace APlus;

sealed partial class Board
{
    int hover = -1, anchorId;
    Point origin, cursor;
    double originPan, originY, anchorWidth, originX;
    string drag = "", anchorColumn = "";
    bool moved;
    double BottomEdge=>H-(Pane!=null||!TimelineOnly&&tableWidth>split+1?9:0);
    double BodyHeight => Math.Max(0,BottomEdge-hh);
    double ScrollLimit => Math.Max(0,(rows.Count+2)*rh-BodyHeight);
    double ThumbHeight => Math.Min(BodyHeight, Math.Max(22, BodyHeight*BodyHeight/((rows.Count+2)*rh)));
    double ScrollScale => ScrollLimit / Math.Max(1,BodyHeight-ThumbHeight);
    double ThumbTop => hh + Y / Math.Max(1, ScrollScale);
    internal void HorizontalWheel(Point p,int delta)
    {
        if (IsMouseCaptured || !doc.Commit()) return;
        ResetHover();
        if (p.X<split) X+=delta*.65; else Pan+=delta*.65;
        MeasureChart(); InvalidateVisual();
    }
    internal int RowUnder(Point p)=>Hit(p) is var i && i>=0 && i<rows.Count?rows[i].Id:0;
    int Hit(Point p) => (int)Math.Floor((p.Y - hh + Y) / rh);
    string Field(Point p) => p.X >= split ? "" : cols.FirstOrDefault(c => p.X >= c.Left && p.X < c.Left + c.Width).Key ?? "";
    List<(int From, int To, string Type)> Relations(Point p) => segments.Where(s =>
        p.X >= Math.Min(s.A.X, s.B.X) - 3 && p.X <= Math.Max(s.A.X, s.B.X) + 3 && p.Y >= Math.Min(s.A.Y, s.B.Y) - 3 && p.Y <= Math.Max(s.A.Y, s.B.Y) + 3)
        .Select(s => (s.From, s.To, s.Type)).Distinct().Reverse().ToList();
    public void ZoomBy(double factor, bool time = false, double center = -1)
    {
        if (!doc.Commit()) return;
        anchorSlack=0;ResetHover();
        if (center < split) center = (W + split) / 2;
        bool keepFit = !time && Pan == 0 && TimeZoom == 1 && doc.StyleData.S("scale", "fit") == "fit";
        double day = (center - ChartStart + Pan) / Math.Max(.4, dayWidth), old = rh;
        if (time) TimeZoom = factor == 0 ? 1 : Math.Clamp(TimeZoom * factor, .05, 35);
        else Zoom = factor == 0 ? 1 : Math.Clamp(Zoom * factor, .7, 2.5);
        Y *= rh / old; MeasureChart(); Pan = factor == 0 || keepFit ? 0 : day * dayWidth - center + ChartStart;
        if(Pane==null)doc.Chrome();
        InvalidateVisual();
    }
    public void Navigate(int dx, int dy, bool extend = false)
    {
        var fields = Fields; int i = indexes.GetValueOrDefault(doc.Selected, -1), col = Array.IndexOf(fields, doc.Col);
        if (i < 0) { i = -1; dy = 1; }
        col = Math.Clamp(col + dx, 0, fields.Length - 1);
        if (dy != 0) { do { i += Math.Sign(dy); } while (i >= 0 && i < rows.Count && (rows[i].Task == null||(extend||Pane!=null)&&rows[i].HasChild)); }
        if (i >= 0 && i < rows.Count) { doc.SelectTask(rows[i].Id, fields[col], extend); Ensure(doc.Selected, doc.Col); }
    }
    public void ExpandAll() { doc.Collapsed.Clear(); doc.Folded.Clear(); Recalc(); }
    public void Trace(bool on)
    {
        relatives.Clear();
        if (on && doc.Task != null)
        {
            foreach (bool prev in new[] { true, false })
            {
                var q = new Queue<int>(); q.Enqueue(doc.Selected); HashSet<int> seen = [];
                while (q.Count > 0)
                {
                    var id = q.Dequeue(); if (!seen.Add(id)) continue; relatives.Add(id);
                    if (prev) { foreach(var l in originals[id].List("links"))if(doc.ActiveDependency(l.I("id"),id))q.Enqueue(l.I("id")); }
                    else foreach(var n in doc.Items[id].Arr("successors"))if(doc.ActiveDependency(id,(int)n!))q.Enqueue((int)n!);
                }
            }
        }
        InvalidateVisual();
    }
    protected override void OnKeyUp(KeyEventArgs e) { if (e.Key == Key.Space) Trace(false); }
    protected override void OnTextInput(TextCompositionEventArgs e)
    {
        base.OnTextInput(e);
        if (string.IsNullOrEmpty(e.Text) || char.IsControl(e.Text[0]) || Keyboard.Modifiers.HasFlag(ModifierKeys.Control) || e.Text == " ") return;
        e.Handled=true;
        if(Pane!=null){doc.PairText(this,e.Text);return;}
        if(doc.FinderText(e.Text))return;
        if (doc.Task == null) doc.BeginEdit(0, "title", e.Text, "append"); else doc.BeginEdit(doc.Selected, doc.Col, e.Text);
    }
    protected override void OnMouseWheel(MouseWheelEventArgs e)
    {
        anchorSlack=0;doc.StopFollowing();
        if (!doc.Commit()) return;
        if (IsMouseCaptured && (drag!="row" || Keyboard.Modifiers != ModifierKeys.None)) return;
        ResetHover();
        var p = e.GetPosition(this); e.Handled = true;
        if (Keyboard.Modifiers.HasFlag(ModifierKeys.Control)) ZoomBy(Math.Pow(1.1, e.Delta / 120.0), false, p.X);
        else if (Keyboard.Modifiers.HasFlag(ModifierKeys.Alt)) ZoomBy(Math.Pow(1.15, e.Delta / 120.0), true, p.X);
        else if (Keyboard.Modifiers.HasFlag(ModifierKeys.Shift) || p.Y < hh) { if (p.X < split) X -= e.Delta * .65; else Pan -= e.Delta * .65; }
        else Y -= e.Delta * .025 * rh;
        MeasureChart(); if (drag=="row") UpdateRows(p,Environment.TickCount64); InvalidateVisual();
    }
    ContextMenu? rightMenu;
    bool takingOver;
    long takeoverAt;
    internal bool IsVisibleRow(int id)=>indexes.ContainsKey(id);
    const double PhaseButtonLeft=120;
    bool ShowPhaseButton=>Pane==null && split>=PhaseButtonLeft+110;

    internal ContextMenu? MenuAt(Point p, int? hit = null)
    {
        if(p.Y>BottomEdge||p.X>W-16&&ScrollLimit>0)return null;
        if (p.Y < hh) return doc.ReadOnlyMode||Pane!=null ? null : doc.ColumnMenu(Field(p));
        int i = hit ?? Hit(p);
        if (i < 0) return null;
        if (i >= rows.Count || rows[i] == insertion)
            return doc.ReadOnlyMode ? null : Pane!=null?Menu(("新增任务",()=>doc.QuickAddCard(this))):Menu(("新增任务", () => doc.StartInsert()),("新增阶段",doc.NewPhase));
        var row = rows[i];
        if(row.Difference>0)return null;
        if (row.IsPhase){
            if(Pane!=null)return null;
            if(row.HasChild)doc.SelectTask(row.Id);
            return PhaseMenu(row);
        }
        var field = Field(p);
        if (field == "") field = "title";
        if (!doc.SelectedIDs.Contains(row.Id)) doc.SelectTask(row.Id, field);
        else { doc.Selected = row.Id; doc.Col = field; doc.Status(); InvalidateVisual(); }
        if(Pane!=null)return doc.PairMenu(this,row.Id,field,p);
        return doc.TaskMenu(p.X>=split);
    }
    protected override void OnMouseDown(MouseButtonEventArgs e)
    {
        AxisFocused=false;
        rightMenu = null;
        if(doc.ReadOnlyMode&&ReviewOriginal==null&&e.ChangedButton==MouseButton.Left&&!IsMouseCaptured){
            StartMark(e.GetPosition(this));
            if(drawing!=null){CaptureMouse();e.Handled=true;return;}
        }
        if(doc.TakeControl(e.GetPosition(this))||e.ClickCount>1&&takeoverAt!=0&&Environment.TickCount64-takeoverAt<650){
            takeoverAt=Environment.TickCount64;takingOver=true;CaptureMouse();e.Handled=true;return;
        }
        doc.StopFollowing();
        if (IsMouseCaptured) { if (e.ChangedButton == MouseButton.Right) CancelDrag(); e.Handled = true; return; }
        // Closing an empty insertion row can move the clicked task up a row.
        int oldRow = Hit(e.GetPosition(this));
        Entry? target = indexes.ContainsKey(0) && oldRow >= 0 && oldRow < rows.Count ? rows[oldRow] : null;
        if (!doc.Commit()) return;
        Focus(); e.Handled = true;
        ResetHover();
        var p = origin = cursor = e.GetPosition(this); moved = false; drag = "";
        int i = target == null ? Hit(p) : target == insertion ? -1 : target.Task != null ? indexes.GetValueOrDefault(target.Id, -1) : rows.FindIndex(r => r.Group == target.Group);
        if (e.ChangedButton == MouseButton.Right) { rightMenu = ReviewOriginal==null?MenuAt(p, i):null; return; }
        if (e.ChangedButton is not (MouseButton.Middle or MouseButton.Left)) return;
        if (e.ChangedButton == MouseButton.Middle) { originPan = Pan; originY = Y; drag = "pan"; CaptureMouse(); return; }
        if (gantt && !TimelineOnly && Math.Abs(p.X - split) <= 4) { drag = "split"; CaptureMouse(); return; }
        if (p.X >= W-16 && p.Y>=hh && ScrollLimit>0)
        {
            anchorSlack=0;
            if (p.Y<ThumbTop || p.Y>ThumbTop+ThumbHeight)
                Y=Math.Clamp((p.Y-hh-ThumbHeight/2)*ScrollScale,0,ScrollLimit);
            originY=Y; drag="scroll"; CaptureMouse(); InvalidateVisual(); return;
        }
        if (p.Y >= H-7 && p.X < split && tableWidth > split+1)
        {
            drag = "horizontal";
            double thumb = split * split / tableWidth, start = X * split / tableWidth;
            if (p.X < start || p.X > start + thumb)
                X = Math.Clamp((p.X - thumb/2) * tableWidth / split, 0, tableWidth - split);
            originX = X;
            MeasureChart(); InvalidateVisual(); CaptureMouse(); return;
        }
        var col = Field(p);
        if (p.Y < hh)
        {
            if(Pane=="table")return;
            if(col=="title"&&JumpTrail(p))return;
            if(col=="title" && cols.First(c=>c.Key=="title") is var nameCol && nameCol.Width>194*Zoom && p.X>nameCol.Left+nameCol.Width-100*Zoom && p.X<nameCol.Left+nameCol.Width-5){doc.ToggleDone();return;}
            if (p.X >= split) {dateMark=DateAt(p.X);brushEnd=null;InvalidateVisual();drag = "pan"; originPan = Pan; originY = Y; CaptureMouse(); return; }
            var edge = cols.FirstOrDefault(c => (Pinned(c.Key)||p.X>frozen) && Math.Abs(c.Left + c.Width - p.X) < 4);
            if(edge.Key!=null&&e.ClickCount==2){doc.LayoutChange("widths",edge.Key+"=auto");return;}
            if (edge.Key != null) { anchorColumn = edge.Key; anchorWidth = edge.Width; drag = "width"; }
            else { anchorColumn = col; drag = "column"; }
            CaptureMouse(); return;
        }
        if (target == insertion) return;
        if(p.X>=split && gantt){
            dateMark=DateAt(p.X);brushEnd=null;
            if(Keyboard.Modifiers.HasFlag(ModifierKeys.Control)){drag="brush"; CaptureMouse();InvalidateVisual();return;}
            if(OnPhaseBar(i,p)){
                if(!doc.ReadOnlyMode){
                    ArmPhase(i);
                    if(!CaptureMouse())ClearDrag(true);
                }
                return;
            }
            var hits=Relations(p);
            bool onBar=Part(RowUnder(p),p)!="";
            if(hits.Count>0 && !onBar){
                int j=hits.Count==1?0:Pick("选择依赖关系",hits.Select(l=>$"{doc.Items[l.From].S("title")}  →  {doc.Items[l.To].S("title")}   {l.Type}"));
                if(j>=0){
                    PickLink(hits[j]);
                    if(e.ClickCount>1)EditPicked();
                    else if(!doc.ReadOnlyMode && hits.Count==1){
                        ArmLink(hits[j],p);
                        if(!CaptureMouse())ClearDrag(true);
                    }
                }
                return;
            }
        }else dateMark=brushEnd=null;
        chosenLink=null;
        if(i>=rows.Count)doc.CloseShift();
        if (i >= rows.Count) {
            if(i==rows.Count && p.X<split && !doc.ReadOnlyMode){
                if(Pane=="table")doc.QuickAddCard(this);
                else if(!ShowPhaseButton || p.X<PhaseButtonLeft)doc.StartInsert();
                else if(p.X<PhaseButtonLeft+110)doc.NewPhase();
            }
            return;
        }
        if (i < 0) return;
        var r = rows[i];
        if(r.Difference>0){doc.CloseShift();return;}
        if (r.IsPhase)
        {
            dateMark=brushEnd=null;
            if(Pane!=null)return;
            if(r.HasChild && col=="id" && e.ClickCount==1){
                doc.SelectTask(r.Id,col);
                if(!doc.ReadOnlyMode){
                    anchorId=r.Id;anchorColumn=col;originY=Y;drag="row";sweepCandidate=false;
                    if(!CaptureMouse())ClearDrag(true);
                }
            }
            else if(col=="title" && p.X>cols.Find(c=>c.Key=="title").Left+25+r.Depth*16*Zoom){
                if(e.ClickCount==2)Rename(r);
                else if(r.HasChild)doc.SelectTask(r.Id);
                else if(e.ClickCount==1)ToggleEntry(r);
            }
            else if(e.ClickCount==1)ToggleEntry(r);
            return;
        }
        var mods = Keyboard.Modifiers;
        bool shift = mods.HasFlag(ModifierKeys.Shift), ctrl = mods.HasFlag(ModifierKeys.Control);
        if(Pane=="table"){
            if(shift||ctrl)doc.SelectTask(r.Id,col,shift,ctrl);
            else doc.PairCell(this,r.Id,col,p,e.ClickCount>1);
            return;
        }
        if(!shift && !ctrl && !doc.ReadOnlyMode && col!="" && e.ClickCount==1){
            var cell=cols.First(c=>c.Key==col);double remaining=cell.Left+cell.Width-p.X;
            if(remaining<=18 && (col is "owner" or "status" || doc.Custom(col)?.S("kind") is "single" or "multiple")){doc.OptionsFor(r.Id,col);return;}
            if(remaining<=20 && col=="duration" && doc.Selected==r.Id && doc.Col==col){
                anchorId=r.Id;durationStep=p.Y<Top(i)+rh/2?1:-1;durationCount=r.Task.I("duration");drag="duration";
                if(CaptureMouse()){StepDuration();repeatDuration.Interval=TimeSpan.FromMilliseconds(420);repeatDuration.Start();}return;
            }
        }
        if (col is "id" or "title" && e.ClickCount==1 && !shift && !ctrl)
        {
            savedSelection=doc.SelectedIDs.ToArray();savedSelected=doc.Selected;
            sweepCandidate=col!="id"||p.X>=18*Zoom;
            clickToSelect = doc.SelectedIDs.Count>1 && doc.SelectedIDs.Contains(r.Id);
            if (!clickToSelect) doc.SelectTask(r.Id,col);
            if (!doc.ReadOnlyMode || clickToSelect)
            {
                anchorId=r.Id; anchorColumn=col; originY=Y; drag="row";
                if (!CaptureMouse()) { StopRows(); drag=""; }
            }
            return;
        }
        doc.SelectTask(r.Id, col == "" ? "title" : col, Keyboard.Modifiers.HasFlag(ModifierKeys.Shift), Keyboard.Modifiers.HasFlag(ModifierKeys.Control));
        if(Pane=="timeline"&&e.ClickCount==2){doc.PairCell(this,r.Id,"title",p,true);return;}
        if (e.ClickCount == 2) { if(col==""&&Part(r.Id,p) is "start" or "resize")doc.BeginEdit(r.Id,Part(r.Id,p)=="start"?"start":"end");else if (col == "") doc.Details(); else doc.BeginEdit(r.Id, col); return; }
        if (doc.ReadOnlyMode || (shift && col!="") || ctrl) return;
        if(col=="pred"){doc.ToggleRelations(r.Id);return;}
        anchorId = r.Id;
        if (col is "id" or "title" && doc.SelectedIDs.Contains(r.Id))
        {
            anchorColumn=col; originY=Y; drag="row";
        }
        else if(col=="")ArmBar(r.Id,p);
        if (drag != "" && !CaptureMouse()) ClearDrag(true);
    }
    protected override void OnMouseMove(MouseEventArgs e)
    {
        if(drawing!=null){ExtendMark(e.GetPosition(this));e.Handled=true;return;}
        if(takingOver){e.Handled=true;return;}
        var p = cursor = e.GetPosition(this); int i = Hit(p);
        if (IsMouseCaptured)
        {
            if ((p - origin).Length >= 4) moved = true;
            if (!moved) return;
            if(gesture!=null){UpdateChartDrag(p);return;}
            switch (drag)
            {
                case "brush":brushEnd=DateAt(p.X);InvalidateVisual();return;
                case "sweep":Sweep(p);return;
                case "row":
                    if (movingRows==null && sweepCandidate && Math.Abs(p.Y-origin.Y)>Math.Abs(p.X-origin.X)){
                        drag="sweep";Sweep(p);return;
                    }
                    if(!doc.ReadOnlyMode && movingRows==null && !sweepCandidate && Keyboard.Modifiers.HasFlag(ModifierKeys.Alt)){
                        ClearDrag(false);var group=new DataObject(Editor.PackageType,doc.Package().ToJsonString());
                        DragDrop.DoDragDrop(this,group,DragDropEffects.Copy);return;
                    }
                    if (!doc.ReadOnlyMode)
                    {
                        if (movingRows==null)
                        {
                            StartRows();
                        }
                        UpdateRows(p,Environment.TickCount64);
                    }
                    return;
                case "pan": Pan = originPan + origin.X - p.X; Y = originY + (origin.Y - p.Y); break;
                case "horizontal": X = originX + (p.X - origin.X) * tableWidth / split; break;
                case "scroll": Y = originY + (p.Y-origin.Y)*ScrollScale; break;
                case "split": tempSplit = Math.Clamp(p.X, W * .25, W * .8); break;
                case "width": case "column": Cursor = Cursors.SizeWE; break;
            }
            MeasureChart(); InvalidateVisual(); return;
        }
        bool edge = gantt && !TimelineOnly && Math.Abs(p.X - split) <= 4 || !TimelineOnly && p.Y < hh && cols.Any(c => Math.Abs(p.X - c.Left - c.Width) < 4);
        Cursor = edge || p.Y >= H-7 && p.X < split && tableWidth > split+1 ? Cursors.SizeWE : Cursors.Arrow;
        int id = i >= 0 && i < rows.Count && p.Y >= hh ? rows[i].Id : 0;
        if(dateMark!=null && p.X>=split && hover!=id)RangeHint(id);
        HoverHint(id,p);
    }
    internal void ClearHint()=>ResetHover();
    void ResetHover()
    {
        if (ToolTip is ToolTip tip) tip.IsOpen=false;
        hover=0;hotPart="";hotPhase=null;ToolTip=null;
    }
    protected override void OnMouseLeave(MouseEventArgs e) { ResetHover(); InvalidateVisual(); }
    protected override void OnLostMouseCapture(MouseEventArgs e)
    {
        drawing=null;takingOver=false;base.OnLostMouseCapture(e);
        if (drag != "") ClearDrag(true);
    }
    void ClearDrag(bool restore)
    {
        if(gesture!=null)EndChartDrag();
        if(drag=="duration")repeatDuration.Stop();
        if(drag=="sweep" && restore){doc.SelectedIDs=savedSelection.ToHashSet();doc.Selected=savedSelected;}
        if(drag=="brush"&&restore)brushEnd=dateMark=null;
        if (drag=="row")
        {
            if (restore) Y=originY;
            StopRows();
        }
        drag=""; tempSplit=null;
        if (IsMouseCaptured) ReleaseMouseCapture();
        MeasureChart(); InvalidateVisual();
        if (restore) doc.Status();
    }
    public bool CancelDrag() { if (!IsMouseCaptured && gesture==null) return false; ClearDrag(true); return true; }
    protected override void OnMouseUp(MouseButtonEventArgs e)
    {
        if(drawing!=null&&e.ChangedButton==MouseButton.Left){ExtendMark(e.GetPosition(this));EndMark();e.Handled=true;return;}
        if(takingOver){takingOver=false;ReleaseMouseCapture();e.Handled=true;return;}
        if (e.ChangedButton == MouseButton.Right)
        {
            e.Handled = true;
            var menu = rightMenu; rightMenu = null;
            if (menu != null) ShowMenu(menu);
            return;
        }
        if (!IsMouseCaptured || (e.ChangedButton != MouseButton.Left && drag != "pan")) return;
        string action = drag;
        var p = e.GetPosition(this);
        if(gesture!=null){e.Handled=true;DropChart(p);return;}
        if(action=="sweep"){Sweep(p);ClearDrag(false);return;}
        if(action=="duration"){ClearDrag(false);doc.CommitField(anchorId,"duration",durationCount.ToString());return;}
        if(action=="brush"){var date=dateMark;ClearDrag(false);if(date!=null&&moved)ZoomRange(date.Value,DateAt(p.X));return;}
        if (action=="scroll") Y=originY+(p.Y-origin.Y)*ScrollScale;
        if (action=="horizontal") X=originX+(p.X-origin.X)*tableWidth/split;
        if (action=="row")
        {
            e.Handled=true;
            if (!moved && (p-origin).Length>=4 && !doc.ReadOnlyMode) { moved=true; StartRows(); }
            if(movingRows!=null && p.X>=split && doc.SelectedIDs.Count==1 && !doc.ReadOnlyMode && doc.Items[anchorId]["phaseSummary"]==null){ClearDrag(false);Run(()=>Splice(p));return;}
            if (moved) UpdateRows(p,Environment.TickCount64);
            var block=movingRows; var drop=proposed;
            bool select=clickToSelect;
            string refusal=rowRefused ? rowHint : "";
            ClearDrag(drop==null && block!=null);
            if (block!=null && drop!=null) doc.ApplyMove(block,drop);
            else if (refusal!="") doc.Status(refusal);
            else if (!moved && select) doc.SelectTask(anchorId,anchorColumn);
            return;
        }
        ClearDrag(false); if (!moved) return;
        if (doc.ReadOnlyMode) return;
        switch (action)
        {
            case "width": doc.LayoutChange("widths", anchorColumn + "=" + (int)Math.Clamp((anchorWidth + p.X - origin.X) / Zoom, anchorColumn == "title" ? 100 : 40, 650)); break;
            case "split": doc.LayoutChange("split", ((int)Math.Clamp(p.X * 100 / W, 25, 80)).ToString()); break;
            case "column":
                var names = Fields.ToList(); int pos = names.IndexOf(Field(p));
                if (pos > 0 && names.IndexOf(anchorColumn) > 0) { names.Remove(anchorColumn); names.Insert(pos, anchorColumn); doc.LayoutChange("columns", string.Join(",", names)); }
                break;
        }
    }
}
