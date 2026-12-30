using Microsoft.Win32;
using System.Windows.Controls.Primitives;
namespace APlus;

sealed partial class Editor : DockPanel
{
    public Shell Shell;
    public Board Board;
    public O State;
    public O Plan => State.Obj("plan");
    O? localLayout;
    string localName="",localKey="";
    // A view switch belongs to this tab. Keep the document's preferred view
    // intact, including across edits, disk refreshes and undo.
    string? scheduleMode;
    O? styleSource,displayStyle;
    public O StyleData {
        get {
            var layout=localLayout?.Obj("layout")??State.Obj("style");
            if(scheduleMode==null||layout.S("view")==scheduleMode)return layout;
            if(styleSource!=layout||displayStyle==null||displayStyle.S("view")!=scheduleMode){
                styleSource=layout;displayStyle=layout.Copy();displayStyle["view"]=scheduleMode;
            }
            return displayStyle;
        }
    }
    public A CaptionsShown => (localLayout??State).Arr("visibleCaptions");
    public string Title => Plan.S("name");
    public string FilePath = "";
    public string Revision = "";
    public bool Draft, Trial, ReadOnlyMode;
    public bool Typing => EditingCard || input != null || search?.IsKeyboardFocusWithin == true || cardSearch?.IsKeyboardFocusWithin == true;
    public int Selected;
    int rangeAnchor;
    public HashSet<int> SelectedIDs = [];
    public string Col = "title", Query = "", Filter = "";
    public bool HideDone, ShowSearch;
    public HashSet<int> Folded = [];
    public HashSet<string> Collapsed = [];
    public Dictionary<int, O> Items = [];
    public List<O> Tasks = [];
    int leafCount,completedCount,inProgressCount;
    public O? Task => Items.GetValueOrDefault(Selected);
    O? trialStart;
    string? trialView;
    readonly Stack<O> undo = new(), redo = new();
    int trialDepth;
    O[]? redoBeforeTrial;
    Grid stage = new(); Canvas overlay = new() { ClipToBounds = true };
    TextBox? input, search;
    int editId; string editField = "", editOld = "", insertWhere = "";
    internal bool DeferredChrome;
    bool committing;
    Action? repositionInput;
    TextBlock status = Text(""); string message = "";
    DateTime stamp;
    FileSystemWatcher? watcher; volatile bool pending;
    public readonly string Recovery = Path.Combine(Home, "Windows", "recover-" + Guid.NewGuid() + ".json");
    string ViewFile => Path.Combine(Home, "Windows", "views", Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(Encoding.UTF8.GetBytes(FilePath.ToUpperInvariant()))) + ".json");
    public Editor(Shell shell, O state)
    {
        Shell = shell; State = state; Board = new Board(this);
        shiftTimer.Tick+=(_,_)=>{if(!Board.IsMouseCaptured)CloseShift();};
        Board.SizeChanged += (_, _) => { if (!committing) repositionInput?.Invoke(); };
        stage.Add(Board); stage.Add(overlay); Directory.CreateDirectory(Path.GetDirectoryName(Recovery)!);
        stage.LayoutUpdated+=(_,_)=>PlaceBands();
        Take(state); boardView=state["lanes"]!=null;visitedCards=boardView;visitedSchedule=!boardView;Selected = Tasks.FirstOrDefault().I("id");
        if (FilePath != "" && File.Exists(ViewFile))
        {
            try
            {
                var v = JsonNode.Parse(File.ReadAllText(ViewFile))!.AsObject();
                if (Items.ContainsKey(v.I("selected"))) Selected = v.I("selected");
                if (v.S("revision")==Revision && v["selection"] is A ids)
                {
                    if(v["replayMarks"] is A saved)
                        ReplayKey.Restore(saved.Deserialize<ReplayMark[]>()!,v.B("marksHidden"),Items);
                    SelectedIDs = ids.Select(i => (int)i!).Where(Items.ContainsKey).ToHashSet();
                    if (v.I("selected")==0 && SelectedIDs.Count==0) Selected=0;
                    rangeAnchor=SelectedIDs.Contains(v.I("anchor")) ? v.I("anchor") : Selected;
                }
                personalCardViews = v.Arr("cardViews");
                Col = v.S("col", "title"); Query = v.S("query"); ShowSearch = Query.Length>0; Filter = v.S("filter"); HideDone = v.B("hide");
                Board.Y = v.I("y"); Board.X = v.I("x"); Board.Pan = v.I("pan"); Board.Zoom = v.I("zoom", 100) / 100.0;
                Folded = v.Arr("fold").Select(n => (int)n!).ToHashSet(); Collapsed = v.Arr("groups").Select(n => n!.ToString()).ToHashSet();
            }
            catch { }
        }
        if (Selected > 0) SelectedIDs.Add(Selected);
        // The previous session may have closed from a card selected inside
        // a collapsed table group. Reveal it before pruning restored IDs.
        Board.RevealSelection();
        Board.Recalc();
    }
    void Take(O state)
    {
        CloseShift();
        int former=Tasks.FindIndex(row=>row.I("id")==Selected);
        var previousItems=Items;
        State = state; Tasks = state.List("tasks").ToList(); Items = Tasks.ToDictionary(t => t.I("id"));
        leafCount=completedCount=inProgressCount=0;
        foreach(var task in Tasks){
            if(task["phaseSummary"]!=null)continue;
            leafCount++;
            if(task.I("progress")==100)completedCount++;
            if(task.S("lane")=="进行中")inProgressCount++;
        }
        if(!Trial&&!ReplayKey.Empty)ReplayKey.Record([],Items);
        changedCards.Clear();lastCardChanges=[];cardChangeIndex=-1;
        if(ShowingKanban && previousItems.Count>0 && SystemParameters.ClientAreaAnimation&&!SystemParameters.IsRemoteSession){
            // Pulse the cards the user was looking at, without diffing the
            // entire plan or animating offscreen records on every AI write.
            foreach(var box in realizedCards){
                int id=(int)box.Tag;
                if(Items.TryGetValue(id,out var current)&&previousItems.TryGetValue(id,out var old)&&
                    (current.S("title")!=old.S("title")||current.S("owner")!=old.S("owner")||current.S("phase")!=old.S("phase")||
                     current.S("priority")!=old.S("priority")||current.S("cardStatus")!=old.S("cardStatus")||
                     current.S("due")!=old.S("due")||current.S("note")!=old.S("note")||current.S("blocked")!=old.S("blocked")||
                     current.S("progress")!=old.S("progress")||!JsonNode.DeepEquals(current["displayValues"],old["displayValues"])))changedCards.Add(id);
            }
            changedAt=Environment.TickCount64;
        }
        if (state["file"] != null)
        {
            string path = Path.GetFullPath(state.S("file"));
            if (path != FilePath) {
                ReplayKey=new();
                bool firstSave=FilePath==""&&personalCardViews.Count!=0;
                FilePath=path;Watch();
                if(firstSave)WritePersonalViews();
            }
            Revision = state.S("revision", Revision); Draft = state.B("draft");
            stamp = File.GetLastWriteTimeUtc(FilePath); pending = false;
        }
        SelectedIDs.RemoveWhere(id => !Items.ContainsKey(id));
        if (Selected != 0 && !Items.ContainsKey(Selected)) Selected = Tasks.Count==0?0:Tasks[Math.Clamp(former,0,Tasks.Count-1)].I("id");
        if (Selected > 0 && SelectedIDs.Count == 0) SelectedIDs.Add(Selected);
    }
    void Watch()
    {
        watcher?.Dispose(); if (!File.Exists(FilePath)) return;
        watcher = new FileSystemWatcher(Path.GetDirectoryName(FilePath)!, Path.GetFileName(FilePath));
        watcher.Changed += (_, _) => pending = true; watcher.Created += (_, _) => pending = true; watcher.Renamed += (_, _) => pending = true; watcher.EnableRaisingEvents = true;
    }
    void SaveView()
    {
        if (FilePath == "") return;
        Atomic(ViewFile, JsonSerializer.Serialize(new { cardViews = personalCardViews, selected = Selected, selection = SelectedIDs,
            anchor=rangeAnchor, revision=Revision, replayMarks=ReplayKey.Saved, marksHidden=ReplayKey.Hidden,
            col = Col, query = Query, filter = Filter, hide = HideDone, y = (int)Board.Y, x = (int)Board.X,
            pan = (int)Board.Pan, zoom = (int)(Board.Zoom * 100), fold = Folded, groups = Collapsed }));
    }
    public void Release() { CloseCardPanel(false);LeaveCardScope();CloseShift();finder?.Close();StopFollowing();SaveView(); watcher?.Dispose(); File.Delete(Recovery); }
    public void RefreshDisk(bool force = false) => RefreshDisk(force,()=>Shell.IsActive);
    void RefreshDisk(bool force,Func<bool> foreground)
    {
        if (waiting ||FilePath == "" || finder!=null || Typing || Trial || Board.IsMouseCaptured || !File.Exists(FilePath) || (!force && !IsLoaded)) return;
        if (!force && !pending && stamp == File.GetLastWriteTimeUtc(FilePath)) return;
        try
        {
            var now = Engine.Send("load", new O { ["file"] = FilePath });
            pending = false; stamp = File.GetLastWriteTimeUtc(FilePath);
            if (Revision == now.S("revision")) {
                if(backgroundPending){backgroundPending=false;Shell.RedrawTabs();}
                return;
            }
            var previous=State;var previousItems=Items;
            bool follow=!ShowingKanban && !force && !backgroundPending && Shell.Current==this && foreground();
            backgroundPending=false; StopFollowing(); Take(now);
            if(follow)ShowShifts(previousItems);
            undo.Clear();redo.Clear();undoOrders.Clear();redoOrders.Clear();
            if(!ShowingKanban)Board.Recalc();
            Status(ShowingKanban&&Unread?"AI 已更新项目，可定位改动或查看完整回放。":"文件已更新，已载入外部修改");
            // Follow can add the return action. Build the toolbar only once,
            // after the new selection and follow state are both known.
            try {
                if(Unread && State.Obj("notice").I("last")!=previous.Obj("notice").I("last"))
                    Follow(previous,foreground,follow);
            }
            finally { RefreshFrame(); }
        }
        catch (Exception ex) { Status(ex.Message); }
    }
    public void Refresh(string hint = "")
    {
        if(!ShowingKanban)Board.Recalc();
        RefreshFrame(); Status(hint);
    }
    void RefreshFrame()
    {
        Chrome(); Shell.RedrawTabs(); Shell.Title = Title + "  ·  APlus Project";
    }
    public void SelectTask(int id, string col = "title", bool extend = false, bool toggle = false)
    {
        if (!Commit()) return;
        Board.ClearPick();
        if(relationId!=0 && (id!=relationId || col!="pred")){relationId=0;Chrome();}
        if((extend || toggle) && Task?["phaseSummary"]!=null){SelectedIDs.Clear();Selected=rangeAnchor=0;}
        if (extend && Selected > 0)
        {
            if (!SelectedIDs.Contains(rangeAnchor)) rangeAnchor = Selected;
            SelectedIDs = (pairGrids.FirstOrDefault(g=>g.IsKeyboardFocusWithin)??Board).RangeBetween(rangeAnchor, id);
        }
        else if (toggle)
        {
            if (!SelectedIDs.Add(id)) { SelectedIDs.Remove(id); id = SelectedIDs.LastOrDefault(); }
            rangeAnchor = id;
        }
        else { SelectedIDs.Clear(); if (id > 0) SelectedIDs.Add(id); rangeAnchor = id; }
        Selected = id; Col = col; Board.InvalidateVisual(); Status();
        if(pair!=null && ShowingKanban)RefreshCardSelection();
    }
    public void Status(string text = "")
    {
        if(jumpBlocker!=null)jumpBlocker.Visibility=Visibility.Collapsed;
        if(ShowingKanban){
            message=text;status.Text=text==""?cardTip:text;
            status.ToolTip=status.Text;
            status.Foreground=text==""?Sub:Blue;return;
        }
        bool phase=Task?["phaseSummary"]!=null;
        if(detailLabel!=null)detailLabel.Text=phase?"阶段":SelectedIDs.Count>1?$"批量编辑 {SelectedIDs.Count} 项":"详情";
        if(phase&&text=="")text=PhaseHint;
        if(text=="")text=Board.LinkHint??"";message = text; var t = Task;
        status.Text = text != "" ? text : t == null ? "双击单元格编辑    ·    Ctrl+K 查找命令" : $"第 {t.I("row")} 行   {t.S("title")}    ·    " + (SelectedIDs.Count > 1 ? $"已选 {SelectedIDs.Count} 项" : t.B("critical") ? "关键任务" : $"总时差 {t.I("slackWorkdays")} 天");
        if(text==""&&!Settings.B("noTips") && t!=null)status.Text=(SelectedIDs.Count>1?$"已选 {SelectedIDs.Count} 项 · Ctrl+D 填充":$"第 {t.I("row")} 行 · F2 编辑 · Ctrl+Enter 上插")+"    "+t.S("title");
        status.ToolTip=status.Text;
        status.Foreground = text != "" ? Blue : t.B("critical") ? Risk : Sub;
    }
    O Request(string action, O request)
    {
        var reply = Engine.Send(action, request);
        if (reply.B("expired"))
        {
            request.Remove("token"); request["plan"] = Plan.Copy(); request["base"] = Plan.Copy();
            reply = Engine.Send(action, request);
        }
        if (reply.S("code") == "nonwork")
        {
            int choice = Pick("所选日期为休息日", ["只为该任务补班", "项目全体补班", "顺延到下个工作日"], "应用");
            if (choice < 0) throw new OperationCanceledException();
            request["nonwork"] = new[] { "task", "project", "next" }[choice]; reply = Engine.Send(action, request);
        }
        if (reply.S("code") == "conflict")
        {
            int choice = Pick("同一内容被同时修改", ["保留我的修改", "保留磁盘修改", "将我的修改另存为草稿"], "继续", reply.S("error"));
            if (choice < 0) throw new OperationCanceledException();
            if (choice == 2) return Engine.Send("save", new O { ["plan"] = reply["candidate"]?.DeepClone() ?? Plan.Copy(), ["summary"] = "冲突副本" });
            request["choice"] = choice == 0 ? "local" : "disk"; request["chosenRevision"] = reply.S("revision");
            reply = Engine.Send(action, request);
        }
        if (!reply.B("ok")) throw new IOException(reply.S("error"));
        return reply;
    }
    O Execute(O data, string label, bool persist = true)
    {
        if (ReadOnlyMode) throw new InvalidOperationException("请先退出演示模式。");
        bool editing = data["plan"] == null;
        if (editing && State["token"] != null) data["token"] = State.S("token");
        else data["plan"] ??= Plan.Copy();
        if (Trial || !persist) return Request("preview", data);
        if(!ShowingKanban&&Tasks.Count>=1000&&data["token"]!=null&&FilePath!="")data["textDelta"]=true;
        data["summary"] = label;
        if (FilePath != "") { data["file"] = FilePath; data["revision"] = Revision; if (!editing) data["base"] = Plan.Copy(); }
        return Request("save", data);
    }
    void Record(O state, string hint)
    {
        if(!Trial)redoOrders.Clear();
        StopFollowing();returnView=null;
        if(state["delta"] is O delta){
            int id=delta.I("id");var item=Items[id];var old=Plan;
            var updated=old.Copy();
            var raw=updated.Arr("tasks")[item.I("row")-1]!.AsObject();
            if(raw.I("id")!=id)throw new InvalidDataException("任务行已变动，请重新载入。");
            undo.Push(old);redo.Clear();CloseShift();
            if(undoTool!=null)undoTool.IsEnabled=true;
            if(redoTool!=null)redoTool.IsEnabled=false;
            foreach(var k in new[]{"title","owner","note"}){raw[k]=delta.S(k);item[k]=delta.S(k);}
            State["plan"]=updated;
            State.Remove("notice");
            foreach(var pair in state)if(pair.Key!="delta")State[pair.Key]=pair.Value?.DeepClone();
            Revision=state.S("revision");stamp=File.GetLastWriteTimeUtc(FilePath);pending=false;
            Board.TextChanged(id,raw);if(pair!=null && ShowingKanban)RenderCards();Status(hint+" · 已保存");Shell.RedrawTabs();return;
        }
        if (state.B("merged"))
        {
            undo.Clear();undoOrders.Clear(); undo.Push(state.Obj("previous").Copy()); hint = "已合并外部更改";
        }
        else undo.Push(Plan);
        var previousItems=Items;
        int priorRow=Task.I("row");
        redo.Clear(); Take(state);if(!ShowingKanban)ShowShifts(previousItems);
        if (state.Arr("ids").LastOrDefault() is JsonNode addedId && Items.ContainsKey((int)addedId)) { Selected = (int)addedId; SelectedIDs = [Selected]; }
        if (state.B("rescued")) { hint = "无法合并，已另存为本地草稿。原文件未覆盖。"; Alert(hint); }
        Refresh(hint);
        if(!ShowingKanban&&HideDone&&Selected==0&&priorRow>0&&Board.EditableIds().Any()){
            int near=Board.EditableIds().MinBy(i=>Math.Abs(Items[i].I("row")-priorRow));
            SelectTaskOnly(near);Board.Ensure(near,Col);Status(hint);
        }
    }
    void SelectTaskOnly(int id){Selected=rangeAnchor=id;SelectedIDs=[id];Board.InvalidateVisual();}
    public bool Change(string label, params O[] edits)
    {
        if (waiting||ReadOnlyMode || (!committing && !Commit())) return false;
        try
        {
            var result = Execute(new O { ["edits"] = new A(edits.Select(a => (JsonNode?)a.Copy()).ToArray()) }, label);
            if(result.B("unchanged")){Status("已按工作日历对齐，阶段日期不变");return false;}
            Record(result, label); return true;
        }
        catch (OperationCanceledException) { return false; }
        catch (Exception ex) { Alert(ex.Message); return false; }
    }
    public void LayoutChange(params string[] fields)
    {
        if(fields is ["view",var view]){SwitchView(view);return;}
        if(localLayout==null){
            // Column edits apply to whichever grid the user sees. Preserve
            // the view stored with the document in the same undo transaction.
            if(fields.Contains("columns")&&StyleData.S("view")!=State.Obj("style").S("view"))
                Change("调整排版",Edit("layout",null,["view",StyleData.S("view"),..fields]),Edit("layout",null,"view",State.Obj("style").S("view")));
            else Change("调整排版",Edit("layout",null,fields));
            return;
        }
        if(waiting||ReadOnlyMode||!Commit())return;
        SetLocalLayout(localKey,localName,StyleData,new A(Edit("layout",null,fields).Obj("fields").Copy()));
    }
    void SetLocalLayout(string key,string name,O? layout,A? changes=null,bool reset=false)
    {
        if(layout==null)localLayout=null;
        else {
            var request=new O{["layout"]=layout.Copy(),["changes"]=changes};
            if(State["token"]!=null)request["token"]=State.S("token");
            else request["plan"]=Plan.Copy();
            localLayout=Request("localLayout",request);
        }
        localName=name;localKey=key;
        if(!Board.Fields.Contains(Col))Col="title";
        if(reset){Board.X=Board.Pan=0;Board.TimeZoom=1;}
        Refresh(localLayout==null?"已恢复项目自带布局":"本机布局 · "+name);
    }
    public void Undo(bool forward = false)
    {
        if (ReadOnlyMode || !Commit()) return;
        if(OrderFirst(forward)){
            var step=(forward?redoOrders:undoOrders).Pop();
            (forward?undoOrders:redoOrders).Push(step);
            ApplyCardOrder(forward?step.Next:step.Previous,forward?"已重做卡片手动排序":"已撤销卡片手动排序");
            return;
        }
        var source = forward ? redo : undo; var target = forward ? undo : redo;
        if (source.Count == 0 || (!forward && Trial && source.Count <= trialDepth)) return;
        var copy = source.Peek().Copy(); copy["nextId"] = Math.Max(Plan.I("nextId"), copy.I("nextId"));
        var result = Execute(new O { ["plan"] = copy }, forward ? "重做" : "撤销");
        target.Push(Plan); source.Pop(); Take(result); Refresh(forward ? "已重做" : "已撤销");
    }
    public void BeginTrial()
    {
        if (ReadOnlyMode || Trial || !Commit()) return;
        trialView=scheduleMode;CloseShift();trialStart = State; trialDepth = undo.Count; Trial = true; redoBeforeTrial = redo.ToArray(); redo.Clear(); Refresh("试排期间不修改原文件");
    }
    public void FinishTrial(bool accept)
    {
        if (!Trial || !Commit()) return;
        O proposed = State; Trial = false; State = trialStart!;scheduleMode=trialView;
        try
        {
            O? result = accept ? Execute(new O { ["plan"] = proposed.Obj("plan").Copy() }, "采用试排") : null;
            while (undo.Count > trialDepth) undo.Pop(); redo.Clear();
            if (accept) Record(result!, "已采用试排");
            else
            {
                foreach (var saved in (redoBeforeTrial ?? []).Reverse()) redo.Push(saved);
                Take(trialStart!); Refresh("已放弃试排");
            }
            redoBeforeTrial = null; trialStart = null;
        }
        catch { Trial = true; Take(proposed); throw; }
    }
    public bool CheckClose()
    {
        if(KeepCardEdit()){
            if(!Confirm("当前卡片还有未保存的输入，放弃这些输入并关闭项目？"))return false;
            CloseCardPanel(false);
        }
        if (!Commit()) return false;
        if (Trial) { int n = Pick("关闭前处理试排", ["采用试排", "放弃试排"]); if (n < 0) return false; FinishTrial(n == 0); if (Trial) return false; }
        return CheckCloudClose();
    }
    public void SaveDraft() { Take(Execute(new O(), "保存本地草稿")); Refresh("已保存到草稿箱"); }
    public void Save(bool copy = false)
    {
        if(EditingCard){SaveCardInput();return;}
        if (!Commit() || ReadOnlyMode) return;
        if (Trial) { Alert("请先采用或放弃试排。"); return; }
        if (!copy && FilePath != "" && !Draft && File.Exists(FilePath)) { RefreshDisk(); if (!MatchesDisk()) throw new IOException("磁盘文件已改变，请另存副本。"); Status("已保存  ·  " + FilePath); return; }
        var f = new SaveFileDialog { Filter = "APlus Project|*.aproj", FileName = Suggested(Plan) + (copy ? " - 副本" : ""), DefaultExt = ".aproj" };
        if (f.ShowDialog() != true) return;
        SaveAs(f.FileName, copy);
    }
    internal void SaveAs(string path, bool copy)
    {
        path = Path.GetFullPath(path);
        if (Application.Current.Windows.OfType<Shell>().SelectMany(w => w.Docs)
            .Any(d => string.Equals(d.FilePath, path, StringComparison.OrdinalIgnoreCase)))
            throw new IOException("这个文件正在编辑，请选择其他文件名。");
        var req = new O { ["file"] = path, ["plan"] = Plan.Copy(), ["replace"] = File.Exists(path), ["summary"] = copy ? "另存副本" : "保存项目" };
        if (!copy && Draft) { req["moving"] = FilePath; req["oldRevision"] = Revision; }
        Take(Request("save", req)); Refresh("已保存  ·  " + FilePath);
    }
    public void StartInsert(string where = "")
    {
        if (!Commit() || ReadOnlyMode) return;
        if (where != "" && Selected == 0) where = "";
        int anchor = where == "" ? 0 : Selected;
        BeginEdit(anchor, "title", "", where == "" ? "append" : where);
    }
    public void BeginEdit(int id, string field, string? initial = null, string insert = "")
    {
        if (ReadOnlyMode || !Commit()) return;
        if (ShowingKanban) { EditCard(Items.GetValueOrDefault(id)); return; }
        if (field == "id") return;
        if(relationId!=0){relationId=0;Chrome();}
        if (!Items.TryGetValue(id, out var t) && id != 0) return;
        if (insert == "" && id == 0) insert = "append";
        if (insert=="" && PhaseLocked(id))return;
        Board.ClearHint();editId = id; editField = field; insertWhere = insert;
        if(id!=0 && initial==null && (field=="status" || Custom(field)?.S("kind") is "single" or "multiple")){OptionsFor(id,field);return;}
        if (id != 0) SelectTask(id, field);
        Col = field;
        if (insert != "") Board.ReserveInputRow(id, insert);
        int cellId = insert == "" ? id : 0;
        Board.Ensure(cellId, field);
        string value = insert != "" ? "" : Raw(t!,field);
        if (initial == null && field is "start" or "end" or "actual")
        {
            PickDate(t!,field);Board.Focus();return;
        }
        if (initial == null && field == "remaining")
        {
            var vals = Form("更新剩余工期", [("剩余工作日", value), ("统计日", t.S("asof", DateTime.Today.Iso()))]);
            if (vals != null) Change("更新剩余工期", Edit("update", id, "remaining", vals[0], "asof", vals[0] == "" ? "" : vals[1])); return;
        }
        var r = Board.Cell(cellId, field);
        editOld = value; input = Input(initial ?? value, Math.Min(Math.Max(72, r.Width), Math.Max(90, ActualWidth - r.Left)));
        var box = input;
        if(field=="pred"){box.Width=Math.Min(740,Math.Max(320,ActualWidth-32));SuggestLinks(box,id);}
        box.MinHeight = Math.Max(24, r.Height); box.Padding = new(5, 0, 5, 0); box.BorderBrush = Blue; box.BorderThickness = new(1.6); box.FontSize = 12 * Board.Zoom;
        if (field == "note") { box.Height = 98; box.Width = 300; box.TextWrapping = TextWrapping.Wrap; box.AcceptsReturn = true; }
        void Place()
        {
            var cell = Board.Cell(cellId, field);
            if (insert != "")
            {
                box.MinHeight = 0;
                box.Height = Math.Floor(cell.Height);
                box.Width = cell.Width;
            }
            Canvas.SetLeft(box, Math.Max(0, Math.Min(cell.Left, Board.ActualWidth - box.Width)));
            Canvas.SetTop(box, insert != "" ? cell.Top : Math.Max(0, Math.Min(cell.Top, stage.ActualHeight - (field == "note" ? 98 : 26))));
        }
        Place();
        repositionInput = () => { Board.Ensure(cellId, field); Place(); };
        overlay.Children.Add(box);
        box.PreviewKeyDown += async (_, e) =>
        {
            if(e.Handled || e.Key==Key.ImeProcessed)return;
            bool submit = e.Key == Key.Tab || e.Key == Key.Enter && (!box.AcceptsReturn || Keyboard.Modifiers.HasFlag(ModifierKeys.Control));
            if(waiting){
                if(submit){
                    e.Handled=true;
                    queuedKeys.Enqueue((box.Text,e.Key,Keyboard.Modifiers.HasFlag(ModifierKeys.Shift)));
                    box.Clear();
                }
                return;
            }
            if((e.Key==Key.Left && box.CaretIndex==0 || e.Key==Key.Right && box.CaretIndex==box.Text.Length) && box.SelectionLength==0 && insert=="" && field!="note"){e.Handled=true;if(Commit()) Board.Navigate(e.Key==Key.Left?-1:1,0);return;}
            if (e.Key == Key.Escape) { CancelInput(); e.Handled = true; }
            if (submit)
            {
                e.Handled = true; bool keep = insert != "" && e.Key == Key.Enter && box.Text.Trim() != "";
                if(Tasks.Count>=1000&&!Trial&&FilePath!=""&&State["token"]!=null&&
                    (insert!=""||field is "title" or "owner" or "note" or "duration")&&box.Text!=editOld&&box.Text.Trim()!=""){
                    await SaveLarge(box,e.Key,keep,Keyboard.Modifiers.HasFlag(ModifierKeys.Shift));return;
                }
                if (!Commit()) return;
                if (keep) StartInsert("after"); else if (e.Key == Key.Tab) Board.Navigate(Keyboard.Modifiers == ModifierKeys.Shift ? -1 : 1, 0); else Board.Navigate(0, Keyboard.Modifiers.HasFlag(ModifierKeys.Shift)?-1:1);
            }
        };
        box.LostKeyboardFocus += (_, _) => { if (!committing && !waiting && input == box) Dispatcher.BeginInvoke(() => { if (!box.IsKeyboardFocusWithin && input == box && Shell.IsActive) Commit(); }); };
        box.TextChanged += (_, _) =>
        {
            if (Trial || waiting || input != box) return;
            if (insert != "" && string.IsNullOrWhiteSpace(box.Text)) { File.Delete(Recovery); return; }
            Atomic(Recovery, JsonSerializer.Serialize(new { pid = Environment.ProcessId, file = FilePath, id, field, value = box.Text, insert = insertWhere }));
        };
        if (!Trial && initial != null && (insert == "" || initial.Length > 0)) Atomic(Recovery, JsonSerializer.Serialize(new { pid = Environment.ProcessId, file = FilePath, id, field, value = box.Text, insert = insertWhere }));
        box.Focus(); Keyboard.Focus(box); if (initial == null) box.SelectAll(); else box.CaretIndex = box.Text.Length;
    }
    void CancelInput() { if (input == null) return; CloseSuggest(); var old = input; input = null; repositionInput = null; overlay.Children.Remove(old); Board.ReleaseInputRow();if(DeferredChrome){DeferredChrome=false;Chrome();} File.Delete(Recovery); Board.Focus(); }
    public bool Commit()
    {
        if(waiting)return false;
        if (input == null || committing) return true;
        committing = true;
        try
        {
            string text = input.Text; bool ok = true;
            if (insertWhere != "")
            {
                if (text.Trim() != "")
                {
                    var edit = Edit("add", null, "title", text); edit["quick"] = true;
                    if (insertWhere != "append") edit.Obj("fields")[insertWhere] = editId.ToString();
                    if (Tasks.Count == 0 && Title == "未命名项目") ok = Change("新建项目", Edit("project", null, "name", text.Trim()[..Math.Min(180, text.Trim().Length)]), edit);
                    else ok = Change("新增任务", edit);
                }
            }
            else if (text != editOld) ok = CommitField(editId, editField, text);
            if (ok) { CancelInput(); Board.Ensure(Selected, Col); }
            else input?.Focus();
            return ok;
        }
        finally { committing = false; }
    }
    public bool CommitField(int id, string key, string value)
    {
        if(PhaseLocked(id))return false;
        if ((key is "start" or "end" or "actual") && value.Length >= 8 && DateTime.TryParse(value, out var date)) value = date.Iso();
        var change = Edit("update", id, key, FromDisplayedText(key,value));
        var raw = Plan.List("tasks").FirstOrDefault(t => t.I("id") == id);
        if (key == "start" && value != "auto" && raw.Arr("links").Count == 1 && raw?["start"] == null && raw.Arr("links")[0].S("type") == "FS") change.Obj("fields")["adjust-link"] = raw.Arr("links")[0].S("id") + "FS";
        return Change("修改" + LabelFor(key), change);
    }
}
