namespace APlus;

sealed partial class Board : FrameworkElement
{
    public static readonly Dictionary<string,string> Labels = Design.Columns.ToDictionary(c=>c.Key,c=>c.Label);
    static readonly Dictionary<string,int> widths = Design.Columns.ToDictionary(c=>c.Key,c=>c.Width);
    readonly Editor doc;
    class Entry
    {
        public O? Task; public int Id => Task.I("id");
        public string Title = "", Group = ""; public int Depth, Count, Progress, Days; public DateTime Start, End;
        public bool HasChild;
        public bool IsPhase => HasChild || FirstId>0;
        public int ProgressTotal;
        public int Difference, FirstId;
        public Entry Snapshot()=>(Entry)MemberwiseClone();
        public void ReadSummary(O summary)
        {
            Count=summary.I("count");Progress=summary.I("progress");
            Start=summary.Day("start",DateTime.MaxValue);End=summary.Day("end",DateTime.MinValue);
            Days=summary.I("duration");
        }
    }
    readonly List<Entry> rows = [];
    readonly Dictionary<int, int> indexes = [];
    readonly HashSet<DateTime> holidays = [], workdays = [];
    readonly HashSet<int> weekends = [];
    readonly List<(string Key, double Left, double Width)> cols = [];
    readonly List<(int From, int To, string Type, Point A, Point B)> segments = [];
    readonly Dictionary<int, Rect> bars = [];
    readonly HashSet<int> relatives = [];
    Dictionary<int, O> originals = [];
    public double X, Y, Pan, Zoom = 1, TimeZoom = 1;
    double split, tableWidth, dayWidth;
    double rh => Zoom * Design.Layout.RowHeight[doc.StyleData.S("density","compact")];
    double hh => Design.Layout.ColumnHeading * Zoom;
    double W => ActualWidth; double H => ActualHeight;
    internal string? Pane {get;init;}
    internal string PaneKey {get;init;}="";
    bool TimelineOnly=>Pane!=null?Pane=="timeline":doc.TimelineOnly&&!doc.Trial&&!doc.ReadOnlyMode;
    bool gantt => Pane==null?ZeroDay!=null || doc.StyleData.S("view") != "table":Pane=="timeline";
    DateTime first, last; double range;
    public string[] Fields => doc.StyleData.Arr(gantt ? "ganttColumns" : "tableColumns").Select(n => n!.ToString()).ToArray();
    bool Links => doc.StyleData.B("links", true);
    bool Critical => doc.StyleData.B("critical", true);
    DateTime paintedToday=DateTime.Today;
    internal void CheckDay(){if(paintedToday!=DateTime.Today){paintedToday=DateTime.Today;InvalidateVisual();}}
    public Board(Editor editor)
    {
        repeatDuration.Tick+=(_,_)=>{repeatDuration.Interval=TimeSpan.FromMilliseconds(110);StepDuration();};
        flowFrames.Tick+=(_,_)=>{
            if(flowClock.Elapsed.TotalSeconds>1.47||!IsVisible)StopFlow();
            InvalidateVisual();
        };
        previewTimer.Tick+=PreviewTick;
        Unloaded+=(_,_)=>{StopFlow();if(gesture!=null)ClearDrag(true);};
        rowTimer.Tick += (_, _) => TickRows();
        doc = editor; Focusable = true; ClipToBounds = true; SnapsToDevicePixels = true; FocusVisualStyle = null;
        SizeChanged += (_, _) => { MeasureChart(); InvalidateVisual(); };
        KeyboardNavigation.SetTabNavigation(this, KeyboardNavigationMode.None);
        ToolTipService.SetInitialShowDelay(this, 450);
    }
    bool Working(DateTime t) => workdays.Contains(t) || (!holidays.Contains(t) && !weekends.Contains((int)t.DayOfWeek));
    Dictionary<int,O> differences=[];
    internal void Differences(Dictionary<int,O> old)=>differences=old;
    internal void TextChanged(int id,O raw){
        originals[id]=raw;
        if(indexes.TryGetValue(id,out var i))rows[i].Title=raw.S("title");
        if(doc.Query!="")Recalc();else InvalidateVisual();
    }
    internal void ClearDifferences(){
        if(differences.Count==0)return;
        differences.Clear();
        rows.RemoveAll(row=>row.Difference!=0);ReindexFrom(0);
        if(indexes.ContainsKey(0))indexes[0]=rows.IndexOf(insertion);
        InvalidateVisual();
    }
    O? builtFor;
    readonly List<Entry> outline = [];
    readonly Dictionary<int,Entry[]> parents = [];
    readonly HashSet<int> incomplete = [];
    readonly Dictionary<string,Entry> phases = [];
    double anchorSlack;
    int hiddenDone;
    internal int HiddenDone=>hiddenDone;
    internal void Reveal(int id)
    {
        if(!parents.TryGetValue(id,out var trail)) return;
        foreach(var a in trail)
            if(a.Task==null) doc.Collapsed.Remove(a.Group); else doc.Folded.Remove(a.Id);
    }
    internal void RevealSelection()
    {
        if(doc.Folded.Count==0&&doc.Collapsed.Count==0)return;
        // Card edits may have changed the outline since the last table frame.
        // Expand only the selected tasks' ancestors before Recalc prunes rows.
        if(builtFor!=doc.State)BuildTree();
        foreach(int id in doc.SelectedIDs)Reveal(id);
    }
    internal void Depth(int levels)
    {
        doc.Collapsed.Clear();doc.Folded.Clear();
        foreach(var a in outline){
            if(a.Task==null){ if(levels==0)doc.Collapsed.Add(a.Group); }
            else if(a.HasChild && a.Task.I("depth")>=levels-1)doc.Folded.Add(a.Id);
        }
        Recalc();doc.Status();
    }
    internal void ToggleChildren(int id){if(indexes.TryGetValue(id,out int i)&&rows[i].HasChild)ToggleEntry(rows[i]);}
    void ToggleEntry(Entry row)
    {
        if(row.Task==null){if(!doc.Collapsed.Add(row.Group))doc.Collapsed.Remove(row.Group);}
        else if(!doc.Folded.Add(row.Id))doc.Folded.Remove(row.Id);
        var y=Y; Recalc();anchorSlack=y;Y=y;
        if(doc.Selected==0 && row.Task!=null && indexes.ContainsKey(row.Id)) doc.SelectTask(row.Id);
        doc.Status();InvalidateVisual();
    }
    void BuildTree()
    {
        var cal=doc.Plan.Obj("calendar");holidays.Clear();workdays.Clear();weekends.Clear();
        if(cal.S("preset")=="CN"){
            foreach(var d in doc.State.Arr("holidays"))holidays.Add(DateTime.Parse(d!.ToString()));
            foreach(var d in doc.State.Arr("workdates"))workdays.Add(DateTime.Parse(d!.ToString()));
        }
        foreach(var d in cal.Arr("weekend"))weekends.Add((int)d!);
        foreach(var d in cal.Arr("holidays")){var day=DateTime.Parse(d!.ToString());holidays.Add(day);workdays.Remove(day);}
        foreach(var d in cal.Arr("workdays"))workdays.Add(DateTime.Parse(d!.ToString()));
        first=doc.State.Day("start",DateTime.Today).AddDays(-1);last=doc.State.Day("end",first.AddDays(20)).AddDays(2);range=Math.Max(7,(last-first).Days+1);
        originals=doc.Plan.List("tasks").ToDictionary(x=>x.I("id"));IndexLinks();
        outline.Clear();phases.Clear();parents.Clear();incomplete.Clear();
        List<Entry> active=[],stack=[];
        foreach(var t in doc.Tasks){
            int id=t.I("id"),depth=t.I("depth");
            var parts=t.S("phase").Split(['/','／'],StringSplitOptions.TrimEntries|StringSplitOptions.RemoveEmptyEntries);
            int k=0;while(k<active.Count&&k<parts.Length&&active[k].Title==parts[k])k++;
            active.RemoveRange(k,active.Count-k);
            for(;k<parts.Length;k++){
                var g=new Entry{FirstId=id,Group=id+"-"+k,Depth=k,Title=parts[k]};
                g.ReadSummary(t.Obj("groupSummaries").Obj(k.ToString()));
                active.Add(g);phases.Add(g.Group,g);outline.Add(g);
            }
            while(stack.Count>depth)stack.RemoveAt(stack.Count-1);
            var r=new Entry{Task=t,Title=t.S("title"),Depth=depth+parts.Length};
            if(t["phaseSummary"] is O summary){
                r.HasChild=true;r.Group="parent-"+id;r.ReadSummary(summary);
            }else{
                r.Start=t.Day("start",DateTime.MaxValue);r.End=t.Day("end",DateTime.MinValue);
            }
            parents[id]=[..active,..stack];outline.Add(r);stack.Add(r);
            if(r.HasChild)continue;
            int progress=t.I("progress");
            if(progress!=100)foreach(var a in stack)incomplete.Add(a.Id);
            foreach(var a in parents[id])a.ProgressTotal+=progress;
        }
        builtFor=doc.State;
    }
    public void Recalc()
    {
        if(gesture!=null)ClearDrag(true);
        if(builtFor!=doc.State)BuildTree();
        anchorSlack=0;ResetHover();rows.Clear();indexes.Clear();bars.Clear();segments.Clear();
        var emitted=new HashSet<Entry>();hiddenDone=0;
        string q=Pane==null?doc.Query.Trim():"";
        bool browsing=Pane==null&&q==""&&doc.Filter==""&&doc.ReportIds==null;
        foreach(var r in outline){
            if(r.Task is not O t)continue;
            int id=r.Id;
            if(Pane!=null?!doc.InPairScope(id):doc.ReportIds!=null&&!doc.ReportIds.Contains(id))continue;
            if(Pane==null&&doc.HideDone&&!incomplete.Contains(id)){if(!r.HasChild)hiddenDone++;continue;}
            if(r.HasChild && Pane==null && doc.Filter!="")continue;
            if(Pane==null&&doc.Filter!=""&&doc.Filter!=t.S("status")&&doc.Filter!=t.S("displayStatus")&&!(doc.Filter=="已延期"&&t.I("overdue")>0)&&doc.Filter!=t.S("scheduling")&&!(doc.Filter=="受阻"&&t["blocked"]!=null))continue;
            if(q!="" && !Editor.MatchesTask(t,q))continue;
            bool hidden=false;
            foreach(var a in parents[id]){
                if(a.Task==null){
                    if(emitted.Add(a))rows.Add(a);
                    if(browsing&&doc.Collapsed.Contains(a.Group)){hidden=true;break;}
                }else{
                    if(!indexes.ContainsKey(a.Id)){indexes[a.Id]=rows.Count;rows.Add(a);}
                    if(browsing&&doc.Folded.Contains(a.Id)){hidden=true;break;}
                }
            }
            if(hidden)continue;
            indexes[id]=rows.Count;rows.Add(r);
            if(!r.HasChild&&differences.ContainsKey(id))rows.Add(new Entry{Difference=id});
        }
        if(chosenLink is {} l && (!edges.Contains(l)||!indexes.ContainsKey(l.From)||!indexes.ContainsKey(l.To)||!gantt||!Links))chosenLink=null;
        doc.SelectedIDs.RemoveWhere(id=>!indexes.ContainsKey(id));
        if(!indexes.ContainsKey(doc.Selected))doc.Selected=doc.SelectedIDs.FirstOrDefault();
        if(!Fields.Contains(doc.Col))doc.Col="title";
        MeasureChart();InvalidateVisual();
    }
    public IEnumerable<int> VisibleIds() => rows.Where(row => row.Task != null).Select(row => row.Id);
    internal IEnumerable<int> EditableIds() => rows.Where(row => row.Task != null && !row.HasChild).Select(row => row.Id);
    public HashSet<int> RangeBetween(int a, int b)
    {
        if (!indexes.TryGetValue(a, out var start) || !indexes.TryGetValue(b, out var end)) return [b];
        return rows.Skip(Math.Min(start, end)).Take(Math.Abs(start-end)+1)
            .Where(r => r.Task != null && !r.HasChild).Select(r => r.Id).ToHashSet();
    }
    // ID 0 represents a temporary input row. It never becomes part of the plan.
    readonly Entry insertion = new();
    public void ReserveInputRow(int anchor, string where)
    {
        if (where == "parent" && doc.Folded.Remove(anchor)) Recalc();
        int slot = rows.Count;
        if (where != "append" && indexes.TryGetValue(anchor, out int at))
        {
            slot = at;
            if (where != "before")
            {
                // Both siblings and the last child go after the anchor's subtree.
                int depth = rows[at].Task.I("depth");
                slot++;
                while (slot < rows.Count && rows[slot].Task.I("depth") > depth) slot++;
            }
        }
        rows.Insert(slot, insertion);
        indexes[0] = slot;
        ReindexFrom(slot + 1);
    }
    public void ReleaseInputRow()
    {
        // A successful edit already discarded the placeholder in Recalc.
        if (!indexes.Remove(0, out int slot)) return;
        rows.RemoveAt(slot);
        ReindexFrom(slot);
        MeasureChart(); InvalidateVisual();
    }
    void ReindexFrom(int start)
    {
        for (int i = start; i < rows.Count; i++)
            if (rows[i].Task != null) indexes[rows[i].Id] = i;
    }
    double? tempSplit;
    double frozen;
    bool wideDates=>first.Year!=last.Year || !gantt;
    bool Pinned(string key)=>key=="id" || (key=="title" && cols.Count>1 && cols[1].Key=="title");
    void MeasureChart()
    {
        if (W <= 0) return;
        var st = doc.StyleData; var fields = Fields;
        double requested = tempSplit ?? W * (st["split"]==null?.555:st.I("split")/100.0);
        split = TimelineOnly ? 0 : !gantt ? Math.Max(1,W-16) : Math.Clamp(requested, Math.Min(260, W * .5), Math.Max(W * .5, W - 115));
        double Other(string key) => st.Obj("widths").I(key, (wideDates && key is "start" or "end"?90:widths.GetValueOrDefault(key,130))) * Zoom;
        var fixedWidth = fields.Where(k => k != "title").Sum(Other);
        var title = st.Obj("widths").I("title") > 0 ? Other("title") : Math.Clamp(split - fixedWidth, 116 * Zoom, 480 * Zoom);
        bool pinTitle=fields.ElementAtOrDefault(1)=="title";
        if(pinTitle && fields.Length>2)title=Math.Min(title,Math.Max(76,split-Other("id")-Math.Min(160*Zoom,split*.4)));
        frozen=Other("id")+(pinTitle?title:0);
        tableWidth = fixedWidth + title; X = Math.Clamp(X, 0, Math.Max(0, tableWidth - split));
        cols.Clear(); double x = 0;
        foreach (string field in fields) { double cw = field == "title" ? title : Other(field); cols.Add((field, x-(field=="id"||field=="title"&&pinTitle?0:X), cw)); x += cw; }
        // At small scales the normal one- and two-day margins do not fit the outer ports.
        double fit=Math.Min((W-split)/range,(W-split-68)/Math.Max(1,range-3));
        dayWidth = Math.Clamp(TimeZoom * (ZeroDay!=null?Design.Layout.MilestoneDayWidth:st.S("scale") switch { "day" => 29 * Zoom, "week" => 12 * Zoom, "month" => 4 * Zoom, _ => Math.Min(42 * Zoom, fit) }), .4, 130);
        Pan = Math.Clamp(Pan, -(W - split) * 1.25, Math.Max(0, range * dayWidth - (W - split)) + (W - split) * 1.25);
        Y = Math.Clamp(Y, 0, Math.Max(anchorSlack,ScrollLimit));
        if(Pane!=null)doc.AlignPairRows(this);
    }
    double Top(int index) => Math.Round(hh + index * rh - Y);
    double ChartStart=>split+Math.Max(0,28-dayWidth);
    double DateX(DateTime t) => ChartStart + (t - first).Days * dayWidth - Pan;
    DateTime DateAt(double x) => first.AddDays(Math.Clamp((int)Math.Floor((x - ChartStart + Pan) / dayWidth), -55000, 55000));
    public Rect Cell(int id, string key)
    {
        var slot = cols.Find(c => c.Key == key); int i = indexes.GetValueOrDefault(id, rows.Count);
        if(TimelineOnly)return new Rect(10,Math.Max(hh,Top(i)),Math.Clamp(W-36,45,390),rh);
        return new Rect(Math.Max(0, slot.Left), Math.Max(hh, Top(i)), slot.Width == 0 ? 260 : slot.Width, rh);
    }
    public void Ensure(int id, string key)
    {
        int i = indexes.GetValueOrDefault(id, rows.Count);
        if (Top(i) < hh) Y = i * rh;
        if (Top(i) + rh > BottomEdge) Y = hh + (i + 1) * rh - BottomEdge;
        var col = cols.Find(c => c.Key == key);
        if (!Pinned(key) && col.Left < frozen) X += col.Left-frozen; else if (!Pinned(key) && col.Left + col.Width > split) X += col.Left + col.Width - split;
        MeasureChart(); InvalidateVisual();
    }
    public void Locate(DateTime day) { Pan += (DateX(day) - (W + split) / 2); InvalidateVisual(); }
    public string Value(O task, string k) => FormatValue(Editor.DisplayFields(task,k),k);
    string FormatValue(O t, string k) => k switch
    {
        "start" or "end" or "duration" when t["count"]!=null && t["start"]==null=>"待排",
        "id" => t.S("row"),
        "pred" => t.S("rowPred"),
        "duration" => t.S(k) + " 天",
        "start" or "end" or "actual" => t[k] == null ? t.S("scheduling") : t.Day(k).ToString(wideDates?"yyyy-MM-dd":"MM/dd"),
        "progress" => t[k] == null ? "待估" : t.S(k) + "%",
        "remaining" => t[k] == null ? "" : t.S(k) + " 天",
        "status"=>Editor.Raw(t,k)+(t.I("overdue")>0?$" · 延期{t.I("overdue")}天":""),
        _ => Editor.Raw(t,k)
    };
    DrawingContext g = null!;
    readonly Dictionary<(string, int, Brush, bool), FormattedText> cache = [];
    double dpi;
    void Box(double x, double y, double w, double h, Brush color, double radius = 0)
    {
        if (w > 0 && h > 0) g.DrawRoundedRectangle(color, null, new(x, y, w, h), radius, radius);
    }
    void Line(Point a, Point b, Brush color, double w = 1) => g.DrawLine(new Pen(color, w), a, b);
    void Label(string text, double x, double y, double width, double height, Brush color, double size = 12, bool bold = false, bool center = false, bool right = false)
    {
        if (width < 3 || text == "" || x > W || x + width < 0) return;
        int key = (int)(size * Zoom * 100);
        if (text.Length > 220) text = text[..220] + "…";
        if (!cache.TryGetValue((text, key, color, bold), out var f))
        {
            f = new FormattedText(text.Replace('\n', ' ').Replace('\r', ' '), CultureInfo.CurrentCulture, FlowDirection.LeftToRight, new Typeface(Face, FontStyles.Normal, bold ? FontWeights.SemiBold : FontWeights.Normal, FontStretches.Normal), key / 100.0, color, dpi) { MaxLineCount = 1, Trimming = TextTrimming.CharacterEllipsis };
            if (cache.Count > 4800) cache.Clear(); cache[(text, key, color, bold)] = f;
        }
        f.MaxTextWidth = Math.Min(64000, width);
        double off = Math.Max(0, width - f.Width);
        g.DrawText(f, new(Math.Round(x + (center ? off / 2 : right ? off : 0)), Math.Round(y + (height - f.Height) / 2)));
    }
    void LimitDrawing(double x, double y, double w, double h) => g.PushClip(new RectangleGeometry(new(x, y, Math.Max(0, w), Math.Max(0, h))));
    void Diamond(double x, double y, double size, Brush color)
    {
        g.PushTransform(new RotateTransform(45, x, y)); Box(x - size / 2, y - size / 2, size, size, color); g.Pop();
    }
    protected override void OnRender(DrawingContext drawing)
    {
        g = drawing; if (W < 2 || H < 2) return;
        double scale = VisualTreeHelper.GetDpi(this).PixelsPerDip; if (dpi != scale) cache.Clear(); dpi = scale;
        MeasureChart(); bars.Clear(); segments.Clear();
        Box(0, 0, W, H, Paper); Box(0, 0, W, hh, Head);
        int begin = Math.Max(0, (int)(Y / rh)), end = Math.Min(rows.Count, begin + (int)(H / rh) + 2);
        if (gantt) DrawDates();
        LimitDrawing(0, hh, W-(ScrollLimit>0?15:0), BottomEdge - hh);
        for (int i = begin; i < end; i++)
        {
            var row = rows[i]; double y = Top(i);
            if(row.Difference>0){
                var old=differences[row.Difference];var now=doc.Items[row.Difference];
                Box(0,y,W,rh,Sand);
                Label($"   联动   {old.S("start")} – {old.S("end")}  →  {now.S("start")} – {now.S("end")}",10,y,split-15,rh,Warn,11);
                continue;
            }
            if (row == insertion) Box(0, y, W, rh, Light);
            else if (row.Task == null) Box(0, y, W, rh, Stage);
            else if (!printing && doc.SelectedIDs.Contains(row.Id)) Box(0, y, W, rh, Light);
            else if (hover == row.Id) Box(0, y, W, rh, Head);
            else if (row.HasChild) Box(0,y,W,rh,Stage);
            if(!printing && row.Task!=null && doc.ReplayColor(row.Id) is {} mark){
                g.PushOpacity(Design.Motion.ReplayMarks.RowOpacity);
                Box(0,y,W,rh,mark);
                g.Pop();
                Box(0,y+1,Design.Motion.ReplayMarks.EdgeWidth,rh-2,mark,1.5);
            }
            Box(0, y + rh - 1, W, 1, Lines);
            if (row.Task != null && !row.HasChild && row.End >= row.Start)
            {
                bars[row.Id] = Projected(row,i);
            }
        }
        LimitDrawing(0, hh, split, H - hh);
        for(int part=0;part<2;part++){
            var edge=Math.Min(split,frozen);
            LimitDrawing(part==0?0:edge,hh,part==0?edge:split-edge,H-hh);
            for(int i=begin;i<end;i++)DrawCells(i,part==0);
            g.Pop();
        }
        if (!printing && !doc.ReadOnlyMode && !indexes.ContainsKey(0) && Top(rows.Count) < H) {
            Label("＋   新增任务",15,Top(rows.Count),100,rh,Blue,12,true);
            if(ShowPhaseButton){
                Box(PhaseButtonLeft,Top(rows.Count)+rh/2-6,1,12,Rule);
                Label("＋   新增阶段",PhaseButtonLeft+12,Top(rows.Count),100,rh,Blue,12,true);
            }
        }
        g.Pop();
        if (gantt)
        {
            LimitDrawing(split, hh, W - split, H - hh);
            if (Dragging) DrawDragOrigins();
            if (Links) DrawLinks();
            DrawRange();
            for (int i = begin; i < end; i++) DrawBar(i);
            if (Dragging) DrawChartDrag();
            g.Pop();
        }
        if (drag == "row") DrawRowTarget();
        g.Pop();
        LimitDrawing(0, 0, split, hh);
        foreach (var (key, x, width) in cols)
        {
            if(!Pinned(key)&&(x<frozen-.1||x+width>split+.1))continue;
            if(!Pinned(key))LimitDrawing(Math.Min(frozen,split),0,Math.Max(0,split-frozen),hh);
            bool trail=key=="title"&&DrawTrail(x,width);
            Label(doc.LabelFor(key), x + 8, 0, width - 16, trail?hh/2:hh, Sub, 12, true, key != "title"); Box(x + width - 1, 0, 1, hh, Rule);
            if(Pane==null && key=="title" && width>194*Zoom && !doc.ReadOnlyMode)Label(doc.HideDone?"显示全部":"隐藏已完成",x+width-98*Zoom,0,88*Zoom,trail?hh/2:hh,doc.HideDone?Blue:Sub,11,true,true);
            if(!Pinned(key))g.Pop();
        }
        g.Pop(); Box(0, hh - 1, W, 1, Rule);
        if (gantt && !TimelineOnly) { Box(split - 1, 0, 1, H, Split); Box(split - 3, hh / 2 - 8, 5, 16, C(0x8b9ab3), 2); }
        if(printing)return;
        if (ScrollLimit > 0) Box(W - 11.5, ThumbTop, 7, ThumbHeight, drag == "scroll" ? Blue : ScrollGrip, 3.5);
        if (!TimelineOnly && tableWidth > split + 1) Box(X * split / tableWidth, H - 6, split * split / tableWidth, 5, drag == "horizontal" ? Blue : ScrollGrip, 2.5);
        if(drag=="column")Box(cursor.X,0,2,H,Blue);
        if(gantt && dateMark!=null)DrawMark();
        DrawLiveChanges();DrawMarks();
    }
    internal Dictionary<int,O>? ReviewOriginal;
    void DrawCells(int i,bool pinned)
    {
        var r = DisplayedRow(rows[i]);if(r.Difference>0)return; double y = Top(i);
        if (r == insertion) { Label("＋", 12, y, 28, rh, Blue, 12, true, true); return; }
        foreach (var (key, x, w) in cols)
        {
            if(Pinned(key)!=pinned || x + w < 0 || x > split)continue;
            if(!pinned&&(x<frozen-.1||x+w>split+.1)){
                if(key is "start" or "end" or "actual" or "progress" or "duration" or "remaining"||x<frozen-.1)continue;
            }
            if (r.IsPhase)
            {
                if(key=="id"&&r.HasChild){
                    if (!printing && doc.SelectedIDs.Contains(r.Id)) Box(Math.Max(0,x),y,3,rh,Blue);
                    if (!printing && Pane==null && !doc.ReadOnlyMode)Label("⠿",x+5,y,12,rh,Split,10);
                    Label(r.Task.S("row"),x+13,y,w-16,rh,Sub,11.5,true,true);
                }
                else if (key == "title")
                {
                    double pad = 8 + r.Depth*16*Zoom+RowOffset(r.Id);
                    if(Pane==null)Label(Folded(r) ? "›" : "⌄", x + pad, y, 16, rh, Sub, 13, true);
                    Label(r.Title, x + pad + 17, y, w - pad - 50, rh, Ink, 12, true);
                    Label(r.Count.ToString(), x + w - 30, y, 20, rh, Sub, 11, false, false, true);
                }
                else Label(PhaseValue(r,key), x + 3, y, w - 6, rh, Sub, 12, true, true);
                continue;
            }
            Box(x + w - 1, y, 1, rh, Lines);
            var task = DisplayTask(r.Id); bool selected = !printing && !indexes.ContainsKey(0) && doc.Selected == r.Id && doc.Col == key;
            if(ReviewOriginal!=null&&key!="id"&&(!ReviewOriginal.TryGetValue(r.Id,out var old)||Editor.Raw(old,key)!=Editor.Raw(task,key))){
                Box(x+1,y+1,w-2,rh-2,Light,4);
                Box(x+1,y+3,3,rh-6,Blue,1);
            }
            if (selected) g.DrawRectangle(null, new Pen(Blue, 1.4), new(x + .7, y + .7, w - 1.4, rh - 1.4));
            string text = drag=="duration" && key=="duration" && anchorId==r.Id ? durationCount+" 天":Value(task, key); Brush color = Sub;
            if (key == "id")
            {
                if (!printing&&doc.SelectedIDs.Contains(r.Id)) Box(Math.Max(0, x), y, 3, rh, Blue);
                if(NearToday && Near(task,DateTime.Today).level is >0 and var level){g.PushOpacity(level*.24);Box(x+15,y+2,w-20,rh-4,Sand,4);g.Pop();color=Warn;}
                Label("⠿", x + 5, y, 12, rh, Split, 10);
                Label(text, x + 13, y, w - 16, rh, selected ? Blue : color, 11.5, true, true); continue;
            }
            if (key == "title")
            {
                if (Critical && task.B("critical")) Box(x + 5, y + 6, 2, rh - 12, Risk, 1);
                double left = 16 + r.Depth * 16 * Zoom+RowOffset(r.Id);
                if (task.I("duration") == 0) { Diamond(x + left + 5, y + rh / 2, 6 * Zoom, Orange); left += 15; }
                Label(text, x + left, y, w - left - 6, rh, Ink, 12, task.I("duration") == 0); continue;
            }
            if (key == "progress") color = task["progressConflict"]!=null ? Warn : task.I(key) == 100 ? Done : task.I(key) > 0 ? Blue : Sub;
            if(key=="status" && (task["blocked"]!=null || task.I("overdue")>0))color=Warn;
            if(key=="duration" && selected && !doc.ReadOnlyMode) {
                Label("▴",x+w-18,y,17,rh*.5,Blue,10,true,true);
                Label("▾",x+w-18,y+rh*.5,17,rh*.5,Blue,10,true,true);
                Label(text,x+2,y,w-20,rh,color,11,true,true);continue;
            }
            if(key is "owner" or "status" || doc.Custom(key)?.S("kind") is "single" or "multiple"){
                var option=(key=="status"?doc.Plan.Obj("fields").List("business"):doc.Custom(key).List("options")).FirstOrDefault(o=>o.S("name")==Editor.Raw(task,key).Split('、')[0]);
                if(option!=null)color=new Brush[]{Blue,Done,Warn,Risk,C(0x925bc7),Sub}[Math.Clamp(option.I("color"),0,5)];
                Label(text,x+5,y,w-21,rh,color,12,false);
                Label("⌄",x+w-17,y,16,rh,Sub,10,false,true);continue;
            }
            Label(text, x + 6, y, w - 12, rh, color, 12, key == "progress", key is not ("pred" or "note" or "phase"));
        }
    }
    void DrawDates()
    {
        LimitDrawing(split, 0, W - split, H);
        int step = dayWidth < 1 ? 90 : dayWidth < 3 ? 30 : dayWidth < 13 ? 7 : 1;
        var date = DateAt(split);
        if (step == 7) date = date.AddDays(-(((int)date.DayOfWeek + 6) % 7));
        if (step >= 30) date = new DateTime(date.Year, date.Month, 1);
        int month = -1; double lastMonth = -200;
        for (int loop = 0; loop < 3000 && DateX(date) < W + 1; loop++)
        {
            var next = step >= 30 ? date.AddMonths(step == 90 ? 3 : 1) : date.AddDays(step);
            double x = DateX(date), width = DateX(next) - x;
            if (step == 1 && !Working(date)) Box(x, hh / 2, width, H - hh / 2, C(0xf6f8fc, 0x22272f));
            Box(x, hh / 2, 1, H - hh / 2, Lines);
            if (month != date.Month && Math.Max(x, split) - lastMonth > 92 * Zoom && W - Math.Max(x, split) > 88 && ((date.AddMonths(1).AddDays(1 - date.Day) - date).Days * dayWidth > 65 || step >= 7))
            {
                lastMonth = Math.Max(x, split); month = date.Month; Box(x, 0, 1, hh / 2, Rule);
                Label(date.ToString("yyyy 年 M 月"), lastMonth + 6, 0, 120, hh / 2, Sub, 11.5, true);
            }
            bool today = DateTime.Today >= date && DateTime.Today < next;
            if (today) { double tx = DateX(DateTime.Today) + dayWidth / 2; Box(tx - .5, hh, 1, H - hh, Design.Color("amber")); Box(x + 1, hh / 2 + 1, width - 2, hh / 2 - 2, Design.Color("amber"), 5); }
            bool zero=ZeroDay is {} reference&&date<=reference&&reference<next;
            if(zero)Box(x+1,hh/2+1,width-2,hh/2-2,Blue,5);
            Label(ZeroDay is {} anchor?(zero?"0":(date-anchor).Days.ToString("+0;-0;0")):date.ToString(step == 1 ? "%d" : step == 7 ? "M/d" : "M 月"), x + 1, hh / 2, width - 2, hh / 2, zero?Brushes.White:today ? Brushes.Black : Sub, 10.5, today||zero, true); date = next;
        }
        Box(split, hh / 2, W - split, 1, Rule);if(AxisFocused)Box(split,hh-2,W-split,2,Blue); g.Pop();
    }
    void DrawBar(int i)
    {
        var r = DisplayedRow(rows[i]);if(r.Difference>0)return; var task = r.Task; double y = Top(i);
        if(r==insertion)return;
        if (r.IsPhase)
        {
            if(r.Start<=r.End){
                var b=PhaseBar(r,i);
                bool moving=Dragging&&gesture!.Phase==rows[i];
                bool lit=moving||(!printing&&!doc.ReadOnlyMode&&hotPhase==rows[i]&&hotPart=="phase");
                var color=moving&&gesture!.Error!=""?Risk:lit?Blue:C(0x394c6b,0xc8d5e8);
                g.PushOpacity(lit?.42:.31);
                Box(b.Left,b.Top,b.Width,b.Height,color,4*Zoom);
                g.Pop();
                if(r.Progress>0)Box(b.Left,b.Top,Math.Max(3,b.Width*r.Progress/100.0),b.Height,color,4*Zoom);
                if(lit)foreach(double edge in new[]{b.Left,b.Right})Box(edge-1.5*Zoom,b.Top-Zoom,3*Zoom,b.Height+2*Zoom,color,1.5*Zoom);
            }
            if(TimelineOnly){
                var tag=TimelinePhaseLabel(r,i);
                string arrow=Pane!=null?"":Folded(r)?"›  ":"⌄  ";
                Box(tag.Left,tag.Top,tag.Width,tag.Height,Stage,4);
                Label(arrow+r.Title+(r.Start>r.End?" · 待排":""),tag.Left+4,y,tag.Width-8,rh,Ink,12,true);
            }
            return;
        }
        if (r.End < r.Start){
            if(TimelineOnly)Label(r.Title+"  ·  "+task.S("scheduling","待排"),12,y,W-28,rh,Sub,12);
            return;
        }
        if (!bars.TryGetValue(r.Id, out var original)) return;
        var rect=DisplayedBar(r.Id,original);
        task=DisplayTask(r.Id);
        if (rect.Right < split - 340 || rect.Left > W + 300) return;
        var baseline = doc.Plan.Obj("baseline").Obj("dates").Obj(r.Id.ToString());
        if (baseline.Count > 0 && doc.StyleData.B("showBaseline", true))
        {
            var bx = DateX(baseline.Day("start")); Box(bx, y + rh - 4, DateX(baseline.Day("end")) + dayWidth - bx, 2, C(0x8b9ab3));
        }
        double x1 = rect.Left, mid = y + rh / 2, progress = task.I("progress") / 100.0;
        bool critical = Critical && task.B("critical"), selected = !printing && doc.Selected == r.Id, milestone = task.I("duration") == 0;
        bool active=Dragging && (r.Id==anchorId || r.Id==gesture!.TargetId);
        bool highlight = active || relatives.Contains(r.Id) || selected || hover == r.Id;
        var accent=active && gesture!.Error!=""?Risk:Blue;
        if (milestone) Diamond(rect.Left + rect.Width / 2, mid, 10 * Zoom, critical ? Risk : Orange);
        else
        {
            Box(x1, rect.Top, rect.Width, rect.Height, highlight ? C(0x87b3ff, 0x416ca4) : C(0xb8d0ff, 0x385788), 3);
            if (progress > 0) Box(x1, rect.Top, rect.Width * progress, rect.Height, progress == 1 ? Done : Primary, 3);
            if (critical) Box(x1, rect.Bottom + 1, rect.Width, 1.7, Risk, 1);
            if (highlight)
            {
                g.DrawRoundedRectangle(null, new Pen(accent, active?1.8:1.3), new(x1 - 1, rect.Top - 1, rect.Width + 2, rect.Height + 2), 4, 4);
            }
        }
        if(!Dragging || drag!="connect")Grips(r.Id,rect);
        if(NearToday&&Near(task,DateTime.Today).level is >0 and var level){g.PushOpacity(level*.24);Box(x1,rect.Top-3,rect.Width,2,Orange);g.Pop();}
        var fields=doc.PreviewCaptions??doc.CaptionsShown.Select(f=>f!.ToString());
        if(Pane=="timeline"&&!fields.Contains("title"))fields=fields.Prepend("title");
        string caption = string.Join("  ", fields.Select(f => f switch
        {
            "duration" when milestone => "里程碑",
            "title" => task.S("title"),
            "dates" => Value(task,"start") + "–" + Value(task,"end"),
            var key => Value(task, key)
        }).Where(v => v != ""));
        if (caption.Length == 0) return;
        double Measure(string s)=>new FormattedText(s,CultureInfo.CurrentCulture,FlowDirection.LeftToRight,new Typeface(Face,FontStyles.Normal,FontWeights.Normal,FontStretches.Normal),11*Zoom,Ink,dpi).WidthIncludingTrailingWhitespace+6;
        double estimated=Measure(caption);
        if(!milestone&&rect.Width>estimated+14&&x1>=split&&x1+estimated+8<W){
            double edge=x1+rect.Width*progress;
            if(edge>x1){
                LimitDrawing(x1,y,edge-x1,rh);
                Label(caption,x1+9,y,estimated-4,rh,Brushes.White,11);g.Pop();
            }
            if(edge<rect.Right){
                LimitDrawing(edge,y,rect.Right-edge,rh);
                Label(caption,x1+9,y,estimated-4,rh,Dark?Brushes.White:Ink,11);g.Pop();
            }
            return;
        }
        double avail=W-rect.Right-28,leftRoom=x1-split-24;
        bool crossesRight = false, crossesLeft = false;
        foreach (var seg in segments)
        {
            if (Math.Min(seg.A.Y, seg.B.Y) > mid + 4 || Math.Max(seg.A.Y, seg.B.Y) < mid - 4) continue;
            if (Math.Max(seg.A.X, seg.B.X) > rect.Right + 4 && Math.Min(seg.A.X, seg.B.X) < rect.Right + estimated + 8) crossesRight = true;
            if (Math.Min(seg.A.X, seg.B.X) < x1 - 4 && Math.Max(seg.A.X, seg.B.X) > x1 - estimated - 8) crossesLeft = true;
        }
        bool left = avail < estimated && leftRoom > avail || crossesRight && !crossesLeft && leftRoom >= estimated;
        double width = Math.Min(Math.Min(300, estimated), left ? leftRoom : avail);
        if(width<5)return;
        if(width<estimated&&doc.CaptionsShown.Any(x=>x?.ToString()=="duration")){
            var duration=milestone?"里程碑":Value(task,"duration");
            double reserved=Measure(duration);
            if(width>reserved+18&&caption.Contains(task.S("title"))){
                var text=task.S("title");int n=(int)Math.Min(text.Length,Math.Max(1,(width-reserved-14)/(11*Zoom)));
                if(n>0&&char.IsHighSurrogate(text[n-1]))n--;
                caption=text[..n]+(n<text.Length?"… ":" ")+duration;
            }else if(width>=reserved)caption=duration;
        }
        double cx = left ? x1 - width - 23 : rect.Right + 23;
        Box(cx - 1, mid - 7 * Zoom, width + 2, 14 * Zoom, !printing && doc.SelectedIDs.Contains(r.Id) ? Light : Paper, 2);
        Label(caption, cx, y, width, rh, Ink, 11, false, false, left);
    }
    void DrawLinks()
    {
        FlowFrames();
        foreach (bool red in new[] { false, true })
        {
            foreach(var (from,to,type) in edges)
            {
                if(Dragging && gesture!.OldLink==(from,to,type))continue;
                if(!indexes.TryGetValue(to,out var di))continue;
                var row=rows[di];if(row.HasChild||row.End<row.Start)continue;
                var dest=bars.TryGetValue(to,out var d)?DisplayedBar(to,d):Projected(row,di);
                var task=doc.Items[to];
                if (!indexes.TryGetValue(from,out var ix))continue;
                var source=DisplayedRow(rows[ix]);
                if(source.End<source.Start)continue;
                if((Top(ix)>H && Top(di)>H)||(Top(ix)+rh<hh && Top(di)+rh<hh))continue;
                bool critical = Critical && task.B("critical") && (source.HasChild||doc.Items[from].B("critical")) && task.Arr("drivingPredecessors").Any(n => n!.ToString() == from.ToString());
                if (red != critical) continue;
                bool finish = type[0] == 'F', atStart = type[1] == 'S';
                var originBar=bars.TryGetValue(from,out var ob)?DisplayedBar(from,ob):Projected(source,ix);
                double a=finish?originBar.Right:originBar.Left;
                double b = atStart ? dest.Left : dest.Right, ay = Top(ix) + rh / 2, by = dest.Top + dest.Height / 2;
                bool hot = doc.Selected == to || doc.Selected == from || hover == to || hover == from || relatives.Contains(from) && relatives.Contains(to);
                bool picked=chosenLink==(from,to,type);
                Brush brush = red ? Design.Color("criticalLink") : hot||picked ? Blue : Design.Color("connector");
                var pts = ConnectorRoute(a,ay,finish,b,by,atStart);
                for(int j=1;j<pts.Count;j++)segments.Add((from,to,type,pts[j-1],pts[j]));
                if(entering.TryGetValue((from,to,type),out var delay)){
                    double progress=(flowClock.Elapsed.TotalSeconds-delay)/Design.Motion.Dependency.StrokeSeconds;
                    if(progress<1){
                        // A direct drop keeps a continuous route under the travelling accent.
                        if(delay==0){
                            g.PushOpacity(.45);g.DrawGeometry(null,new Pen(brush,1.5),ConnectorPath(pts));g.Pop();
                        }
                        LinkAnimation.Draw(g,pts,new Pen(brush,red?Design.Layout.Connector.Critical:Design.Layout.Connector.Normal),progress,atStart);continue;
                    }
                }
                var geo = ConnectorPath(pts);
                var pen = new Pen(brush,picked?2.6:hot?Design.Layout.Connector.Related:red?Design.Layout.Connector.Critical:Design.Layout.Connector.Normal);
                if(picked)g.DrawGeometry(null,new Pen(Paper,5),geo);
                g.DrawGeometry(null, pen, geo);
                double tip = b + (atStart ? -3.8 : 3.8);
                Line(new(tip, by - 3), new(b, by), brush, pen.Thickness); Line(new(tip, by + 3), new(b, by), brush, pen.Thickness);
            }
        }
    }
    List<Point> ConnectorRoute(double a,double ay,bool finish,double b,double by,bool atStart)
    {
        double gap = Math.Max(5, Zoom * 6), x1 = a + (finish ? gap : -gap), x2 = b + (atStart ? -gap : gap);
        List<Point> pts = [new(a, ay)];
        if(finish && atStart && x2>=x1){
            double elbow=ClearLane(x2,x1,x2,ay,by);
            pts.Add(new(elbow,ay));pts.Add(new(elbow,by));
        }
        else if (finish != atStart) { double x = finish ? Math.Max(x1, x2) : Math.Min(x1, x2); pts.Add(new(x, ay)); pts.Add(new(x, by)); }
        else { var bend = ay + Math.Sign(by - ay) * rh * .5; pts.Add(new(x1, ay)); pts.Add(new(x1, bend)); pts.Add(new(x2, bend)); pts.Add(new(x2, by)); }
        pts.Add(new(b, by));
        return pts;
    }
    static StreamGeometry ConnectorPath(List<Point> pts)
    {
        var geo = new StreamGeometry();
        using (var c = geo.Open())
        {
            c.BeginFigure(pts[0], false, false);
            for (int j = 1; j < pts.Count; j++)
            {
                var p = pts[j];
                if (j == pts.Count - 1) { c.LineTo(p, true, false); break; }
                Vector prev = pts[j - 1] - p, next = pts[j + 1] - p; double rad = Math.Min(3, Math.Min(prev.Length, next.Length) / 2);
                if (rad < .05) { c.LineTo(p, true, false); continue; }
                prev.Normalize(); next.Normalize(); c.LineTo(p + prev * rad, true, false); c.QuadraticBezierTo(p, p + next * rad, true, false);
            }
        }
        return geo;
    }
}
