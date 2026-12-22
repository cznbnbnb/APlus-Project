using Microsoft.Win32;
namespace APlus;

sealed partial class Editor
{
    public void Chrome()
    {
        bool wasFocused = Board.IsKeyboardFocusWithin;
        Children.Clear(); Background = Paper;
        DockPanel Bar(double height, Dock dock = Dock.Top)
        {
            var line = this.Add(new Border { Height = height, BorderThickness = new(0, 0, 0, 1), BorderBrush = Rule, Padding = new(12, 0, 12, 0) }, dock);
            var dp = new DockPanel(); line.Child = dp; return dp;
        }
        bool narrow = Shell.ActualWidth > 0 && Shell.ActualWidth < 1160;
        var upper = Bar(57);
        upper.Add(Btn("", () => Shell.Select(null), "\uE80F", 3, "最近项目")).Margin = new(2, 0, 11, 0);
        var opts = upper.Add(Row(), Dock.Right);
        opts.Add(Shell.AppearanceButton());
        opts.Add(Btn("分析  ﹀", Analysis, "\uE9D2", 2));
        opts.Add(Btn("历史", History, "\uE81C"));
        if(State["notice"]!=null&&!Trial)opts.Add(Btn(narrow?"回放":"查看回放",()=>ShowReplay(),"\uE768",2));
        if(returnView!=null)opts.Add(Btn("回到原位",GoBack));
        opts.Add(Btn("", Find, "\uE721", 0, "搜索任务   Ctrl+F"));
        if (!narrow) opts.Add(Btn("", Shell.Browse, "\uE8E5", 0, "打开项目   Ctrl+O"));
        if (!narrow) opts.Add(Btn("", () => Shell.Import(), "\uE8B5", 0, "导入计划"));
        var cloud=opts.Add(Btn("",()=>Sync(false),"\uE753",State.B("dirtyCloud")?2:0,"同步到飞书，右键管理绑定与同名人员"));
        cloud.MouseRightButtonUp+=(_,e)=>{e.Handled=true;Cloud();};
        opts.Add(Btn(narrow ? "" : "工作日历", CalendarSettings, "\uE787", 0, "工作日历"));
        opts.Add(Btn("导出  ﹀", () => Pop(("Excel 工作簿", () => Export("xlsx")), ("PDF 项目计划", () => Export("pdf")), ("单页里程碑简报", () => Export("pdf", true)), ("对外分享 PDF", () => Export("pdf", false, true)), ("对外分享 Excel", () => Export("xlsx", false, true)), ("只读演示", Present)), "\uE72D", 3));
        var project = upper.Add(new StackPanel { VerticalAlignment = VerticalAlignment.Center, Cursor = Cursors.Hand });
        var title = project.Add(new DockPanel { LastChildFill = false, HorizontalAlignment = HorizontalAlignment.Left, MaxWidth = Math.Max(145, (ActualWidth > 0 ? ActualWidth : 1300) - 770) });
        var flag = title.Add(new Border { Background = Stage, CornerRadius = new(5), Padding = new(7, 2, 7, 2), Child = Text(Trial ? "试排" : ReadOnlyMode ? "演示" : FilePath == "" ? "未保存" : Draft ? "草稿" : "已保存", 10.5, Sub) }, Dock.Right);
        flag.HorizontalAlignment = HorizontalAlignment.Left;
        var heading = title.Add(Text(DeliveryName(Plan) + "  ﹀", 15, Ink, true)); heading.ToolTip = FilePath; heading.Margin = new(0, 0, 10, 0);
        project.Add(Text($"{State.S("start")}   –   {State.S("end")}    /    {State.I("workdays")} 个工作日", 11.5, Sub)).Margin = new(0, 2, 0, 0);
        project.MouseLeftButtonUp += (_, _) => Pop(("项目设置", Project), ("保存\tCtrl+S", () => Save()), ("另存副本\tCtrl+Shift+S", () => Save(true)), ("命名版本", Snapshot), ("另存交付版",IssueEdition), ("设置基线", Baseline), ("从文件追加任务", () => Shell.Import(null, this)), ("回填 Excel", MergeExcel), ("查找命令\tCtrl+K", Shell.Finder), ("只读演示", Present));
        var line = Bar(45); var left = line.Add(Row());
        if (ReadOnlyMode) left.Add(Btn("退出演示", Present, "\uE711", 1));
        else
        {
            left.Add(Btn("上方插入", () => StartInsert("before"), "\uE710", 1));
            if (!narrow) left.Add(Btn("下插", () => StartInsert("after"), "\uE74B"));
            left.Add(Btn(narrow ? "" : "详情", Details, "\uE713", 0, "任务详情"));
            if (!narrow) left.Add(Btn("", Delete, "\uE74D", 0, "删除任务"));
            left.Add(Btn("", () => Undo(), "\uE7A7", 0, "撤销   Ctrl+Z")); left.Add(Btn("", () => Undo(true), "\uE7A6", 0, "重做   Ctrl+Y"));
        }
        left.Add(Btn("筛选", Filters, "\uE71C", HideDone || Filter != "" || Query != "" ? 2 : 0)); left.Add(Btn("列", Columns, "\uE8FD"));
        if (!narrow) left.Add(Btn("", () => Move("outdent"), "\uE8E4", 0, "升级   Alt+←")); if (!narrow) left.Add(Btn("", () => Move("indent"), "\uE8E3", 0, "降级   Alt+→"));
        var right = line.Add(Row(), Dock.Right);
        if (StyleData.S("view") == "gantt")
        {
            right.Add(Btn(narrow ? "" : "关键路径", () => Toggle("critical"), "\uE8AB", StyleData.B("critical", true) ? 2 : 0, "关键路径"));
            right.Add(Btn(narrow ? "" : "今天", () => Board.Locate(DateTime.Today), "\uE81D", 0, "定位今天"));
            right.Add(Btn(StyleData.S("scale") switch { "day" => "日  ﹀", "week" => "周  ﹀", "month" => "月  ﹀", _ => "适应窗口  ﹀" }, Scales, "", 3));
            right.Add(Btn("", () => Toggle("links"), "\uE71B", StyleData.B("links") ? 2 : 0, "显示依赖线"));
            right.Add(Btn("标注", Captions));
        }
        right.Add(Btn("表格", () => LayoutChange("view", "table"), "\uE8FD", StyleData.S("view") == "table" ? 2 : 0));
        right.Add(Btn("甘特图", () => LayoutChange("view", "gantt"), "\uE9D2", StyleData.S("view") == "gantt" ? 2 : 0));
        line.Add(new Border());
        if (ShowSearch && finder==null)
        {
            var s = Bar(41); s.Add(Btn("关闭", () => { Query = ""; ShowSearch = false; Board.Recalc(); Chrome(); Board.Focus(); }, "\uE711"), Dock.Right);
            s.Add(Text(" 搜索任务    ", 12, Sub)); search = s.Add(Input(Query)); search.Height = 29;
            search.TextChanged += (_, _) => { Query = search.Text; Board.Y = 0; Board.Recalc(); Status(); };
            search.PreviewKeyDown += (_, e) => { if (e.Key == Key.Escape) { ShowSearch = false; Query = ""; Chrome(); Board.Recalc(); Board.Focus(); e.Handled = true; } };
        }
        else if(finder==null)search = null;
        var foot = Bar(30, Dock.Bottom); foot.Background = Head;
        foot.Add(Text($"  共 {Tasks.Count} 项任务     已完成 {Tasks.Count(t => t.I("progress") == 100)} 项       ", 11.5, Sub));
        var z = foot.Add(Row(), Dock.Right);
        z.Add(Text("▬ 关键路径   ", 11.5, Risk)); z.Add(Text("▬ 计划   ", 11.5, Blue)); z.Add(Text("◆ 里程碑   ", 11.5, Orange)); z.Add(Text("▬ 基线    ", 11.5, Sub));
        z.Add(Btn("", () => Board.ZoomBy(1 / 1.1), "\uE738", 0, "缩小")); z.Add(Btn($"{Board.Zoom:P0}".Replace(" ", ""), () => Board.ZoomBy(0))); z.Add(Btn("", () => Board.ZoomBy(1.1), "\uE710", 0, "放大"));
        status = foot.Add(Text("", 11.5, Sub)); Status(message);
        if (Trial)
        {
            var b = Bar(39, Dock.Bottom); b.Background = Sand; b.Add(Btn("采用试排", () => FinishTrial(true), "\uE73E", 1), Dock.Right);
            b.Add(Btn("放弃试排", () => FinishTrial(false)), Dock.Right);
            b.Add(Text($"  试排中    {trialStart.S("end")}   →   {State.S("end")}     ·    尚未写入", 12, Warn, true));
        }
        DateStrip();
        RelationRows();
        this.Add(stage); if (wasFocused && !Typing) Board.Focus();
    }
    void Toggle(string field) => LayoutChange(field, StyleData.B(field == "baseline" ? "showBaseline" : field, true) ? "off" : "on");
    void Find() { if(Commit()) OpenFinder(); }
    void Scales() => Pop(("适应窗口", () => Scale("fit")), ("日", () => Scale("day")), ("周", () => Scale("week")), ("月", () => Scale("month")), ("缩放至选区",Board.ZoomSelection),("定位选中任务", () => Board.Locate(Task.Day("start", DateTime.Today))));
    void Scale(string scale) { Board.TimeZoom = 1; Board.Pan = 0; LayoutChange("scale", scale); }
    void Filters()
    {
        var items = new List<(string, Action)> { ("清除筛选", () => { Filter = ""; Query = ""; ShowSearch = HideDone = false; Refresh(); }), ((HideDone ? "✓ " : "") + "隐藏已完成", HideCompleted) };
        foreach (string name in new[] { "未开始", "进行中", "已完成", "受阻", "待排", "待确认" }.Concat(Plan.Obj("fields").List("business").Select(x=>x.S("name")))) items.Add(((Filter == name ? "✓ " : "") + name, () => { HideDone = false; Filter = Filter == name ? "" : name; Refresh(); }));
        items.Add(("展开全部", Board.ExpandAll)); Pop(items.ToArray());
    }
    internal void ToggleDone()=>HideCompleted();
    void HideCompleted() { HideDone = !HideDone; Filter = ""; Refresh(); }
    public void Columns() => ShowMenu(ColumnMenu());
    internal ContextMenu ColumnMenu()=>ColumnMenu("");
    internal ContextMenu ColumnMenu(string column)
    {
        var items = new List<(string, Action)>();
        FieldMenu(items,column);
        foreach (var pair in AllKeys.Where(k=>k is not ("id" or "title")).Select(k=>new KeyValuePair<string,string>(k,LabelFor(k))))
        {
            var keys = Board.Fields.ToList();
            items.Add(((keys.Contains(pair.Key) ? "✓   " : "      ") + pair.Value, () => { if (!keys.Remove(pair.Key)) keys.Add(pair.Key); LayoutChange("columns", string.Join(",", keys)); }));
        }
        items.AddRange([("-", () => { }), ("紧凑行高", () => LayoutChange("density", "compact")), ("标准行高", () => LayoutChange("density", "standard")), ("宽松行高", () => LayoutChange("density", "relaxed")), ("恢复排版", () => LayoutChange("reset", "true"))]); return Menu(items.ToArray());
    }
    internal string[]? PreviewCaptions;
    void Captions()
    {
        if(!Commit()||ReadOnlyMode)return;
        var active=State.Arr("visibleCaptions").Select(n=>n!.ToString()).ToHashSet();
        string[] fields=["title","duration","dates","owner","progress","status"];
        var w=Dialog("甘特图标注",360);w.Owner=Shell;
        var list=new StackPanel{Margin=new(18)};w.Content=list;
        var boxes=new Dictionary<string,CheckBox>();
        void Preview(){
            PreviewCaptions=fields.Where(k=>boxes[k].IsChecked==true).ToArray();
            Board.InvalidateVisual();
        }
        foreach(var k in fields){
            var box=list.Add(new CheckBox{Content=k=="dates"?"起止日期":LabelFor(k),IsChecked=active.Contains(k),Foreground=Ink,Margin=new(4,7,4,7)});
            boxes[k]=box;box.Click+=(_,_)=>Preview();
        }
        var footer=list.Add(Row());footer.Margin=new(0,12,0,0);
        footer.Add(Btn("默认",()=>{foreach(var pair in boxes)pair.Value.IsChecked=pair.Key is "title" or "duration";Preview();}));
        footer.Add(Btn("清空",()=>{foreach(var box in boxes.Values)box.IsChecked=false;Preview();}));
        footer.Add(Btn("取消",w.Close));footer.Add(Btn("应用",()=>w.DialogResult=true,"",1));
        try{
            if(w.ShowDialog()==true&&PreviewCaptions!=null&&!active.SetEquals(PreviewCaptions))
                LayoutChange("captions",PreviewCaptions.Length==0?"none":string.Join(",",PreviewCaptions));
        }finally{PreviewCaptions=null;Board.InvalidateVisual();}
    }
    void Project()
    {
        var a = Form("项目设置", [("项目名称", Title), ("默认开始日", Plan.S("start")), ("平移工作日", "")]);
        if (a != null) Change("设置项目", a[2] == "" ? Edit("project", null, "name", a[0], "start", a[1]) : Edit("project", null, "name", a[0], "shift", a[2]));
    }
    void CalendarSettings()
    {
        var c = Plan.Obj("calendar"); string Join(string key) => string.Join(",", c.Arr(key).Select(x => x!.ToString()));
        var a = Form("工作日历", [("预设", c.S("preset")), ("周休息日", Join("weekend")), ("*额外休息日", Join("holidays")), ("*额外工作日", Join("workdays"))], "应用", "CN 使用原版大陆日历，none 仅使用自定义规则。周日为 0，周六为 6。多项用逗号分隔，日期格式为 yyyy-MM-dd。");
        if (a != null) Change("修改日历", Edit("calendar", null, "preset", a[0], "weekend", a[1], "holidays", a[2], "workdays", a[3]));
    }
    public void Details()
    {
        if (Task is not O t) { StartInsert(); return; }
        string[] fields = ["title", "owner", "duration", "pred", "progress", "phase", "note", "due", "blocked", "continuous", "extra-days", "actual", "remaining", "asof"];
        string[] labels = ["名称", "责任人", "工期", "前置行号", "进度 %", "阶段", "*任务描述", "承诺日", "受阻原因", "连续自然日", "额外工作日", "实际完工", "剩余工期", "统计日"];
        var values = fields.Select(k => k switch { "pred" => t.S("rowPred"), "continuous" => t.B(k) ? "on" : "off", "extra-days" => string.Join(",", t.Arr("extraDays").Select(n => n!.ToString())), _ => t.S(k) }).ToArray();
        var a = Form($"任务详情   ·   第 {t.I("row")} 行", labels.Zip(values).ToArray(), "应用", "日期使用 yyyy-MM-dd。连续自然日填 on 或 off。前置示例为 2FS, 4SS+1。");
        if (a == null) return; var edit = Edit("update", Selected);
        for (int i = 0; i < a.Length; i++) if (a[i] != values[i]) edit.Obj("fields")[fields[i]] = a[i];
        if (edit.Obj("fields").Count != 0) Change("修改任务详情", edit);
    }
    void Delete()
    {
        if (ReadOnlyMode || SelectedIDs.Count == 0 || !Confirm(DeleteSummary())) return;
        Change("删除任务", Tasks.Where(t => SelectedIDs.Contains(t.I("id"))).Reverse().Select(t => Edit("delete", t.I("id"), "detach", "true")).ToArray());
    }
    public void Move(string direction)
    {
        if (!ReadOnlyMode && Commit() && SelectedIDs.Count > 0) Board.MoveRelative(direction);
    }
    internal ContextMenu TaskMenu() => ReadOnlyMode
        ? Menu(("复制\tCtrl+C", CopyCells), ("复制固定 ID", () => Clipboard.SetText("#" + Selected)), ("退出演示", Present))
        : Menu(("上方插入", () => StartInsert("before")), ("下方插入", () => StartInsert("after")), ("添加子任务", () => StartInsert("parent")), ("任务详情", Details), ("编辑单元格", () => BeginEdit(Selected, Col == "id" ? "title" : Col)), ("复制\tCtrl+C", CopyCells), ("粘贴\tCtrl+V", Paste), ("复制固定 ID", () => Clipboard.SetText("#" + Selected)), ("-", () => { }), ("升级\tAlt+←", () => Move("outdent")), ("降级\tAlt+→", () => Move("indent")), ("预演工期影响", Impact), ("追踪依赖与等待", Insights), ("向下填充\tCtrl+D",FillDown), ("复制任务与子树", () => TaskTool("duplicate")), ("复用任务和模板",ReuseMenu), ("复制选区图片",CopyImage), ("编辑上下游关系",()=>RelationsPanel(Selected)), ("依次串联任务", () => TaskTool("chain")), ("批量调整工期", () => TaskTool("adjust")), ("单元格历史", CellHistory), ("历史版本", History), ("删除任务", Delete));
    void CopyCells()
    {
        if (SelectedIDs.Count == 0) return;
        var data = Tasks.Where(t => SelectedIDs.Contains(t.I("id"))).Select(t => Col == "id" ? string.Join("\t", Board.Fields.Skip(1).Select(k => Raw(t,k))) : Raw(t,Col));
        var tsv=string.Join(Environment.NewLine,data);
        if(Col!="id"){Clipboard.SetText(tsv);return;}
        var rows=new DataObject();rows.SetText(tsv);
        rows.SetData(PackageType,Package(exact:true).ToJsonString());
        Clipboard.SetDataObject(rows,true);
    }
    void Paste()
    {
        if(Clipboard.ContainsData(PackageType) && Clipboard.GetData(PackageType) is string raw) {Reuse(JsonNode.Parse(raw)!.AsObject());return;}
        if (Clipboard.ContainsText()) PasteText(Clipboard.GetText(),true);
    }
    internal void PasteText(string text,bool preview=false)
    {
        if (ReadOnlyMode || !Commit()) return;
        string s = text.Replace("\r\n", "\n").Replace('\r','\n').TrimEnd('\n');
        if (s.Length == 0) return;
        if(SelectedIDs.Count>1 && Col!="id" && !s.Contains('\t') && !s.Contains('\n')) {ApplySelected(Col,s);return;}
        bool multiline = s.Contains('\n');
        if (Task == null && Tasks.Count > 0)
            throw new InvalidOperationException("请先选择要粘贴的可见任务。");
        if (Task == null || multiline && !s.Contains('\t') && Col == "title" && SelectedIDs.Count < 2)
        {
            var p = Engine.Send("outline", new O { ["plan"] = Plan.Copy(), ["text"] = s });
            Record(Execute(new O { ["plan"] = p.Obj("plan").Copy() }, "粘贴任务"), "已插入清单"); return;
        }
        var visible = Board.VisibleIds().ToArray();
        bool selectedRange = multiline && SelectedIDs.Count > 1;
        var targets = selectedRange ? visible.Where(SelectedIDs.Contains).ToArray() : visible.SkipWhile(id => id != Selected).ToArray();
        var lines = s.Split('\n');
        if (lines.Length > targets.Length && (selectedRange || visible.Length != Tasks.Count))
            throw new InvalidOperationException("粘贴行数超过当前可见范围，请调整选区或清除筛选。");
        if(selectedRange && !s.Contains('\t') && lines.Length!=targets.Length)throw new InvalidOperationException($"选中了 {targets.Length} 项，请粘贴一个值或相同数量的行。");
        var keys = Board.Fields;
        int field = Math.Max(1, Array.IndexOf(keys, Col));
        List<O> ops = [];
        for(int i=0;i<lines.Length;i++)
        {
            var cells = lines[i].Split('\t');
            if (field + cells.Length > keys.Length)
                throw new InvalidOperationException("粘贴内容超出可见列，请调整起始列。");
            var edit = i < targets.Length ? Edit("update", targets[i]) : Edit("add");
            for(int j=0; j<cells.Length; j++) edit.Obj("fields")[keys[field+j]] = cells[j];
            ops.Add(edit);
        }
        if(preview && (multiline || s.Contains('\t'))){PreviewPaste(ops);return;}
        Change("粘贴单元格", ops.ToArray());
    }
    void Analysis() => Pop((Trial ? "采用试排" : "开始试排   Ctrl+Alt+R", () => { if (Trial) FinishTrial(true); else BeginTrial(); }), ("预演修改对工期的影响", Impact), ("关键路径与总时差", CriticalList), ("开工条件、人员负荷与依赖", Insights), ("从交付日期倒推", Backwards), ("对比计划、预计与实际完工", Forecast), ("里程碑一览", Milestones), ("-", () => { }), ("设置当前基线", Baseline), ("显示或隐藏基线", () => Toggle("baseline")), ("对比基线", Variance), ("汇总周会变化", Weekly), ("应用 AI 修改建议", Review), ("复用任务和模板",ReuseMenu),("复制选区图片",CopyImage));
    void Milestones() => Info("里程碑", string.Join("\n", Tasks.Where(t => t.I("duration") == 0).Select(t => t.S("end") + "    " + t.S("title"))));
    void Forecast() => Info("计划  /  预计  /  实际完工", string.Join("\n", Tasks.Select(t => $"{t.S("end", "待排")}    {t.S("forecast", "—")}    {t.S("actual", "—")}    {t.S("title")}")));
    void CriticalList() => Info("关键路径与总时差", string.Join("\n", Tasks.Where(t => t["start"] != null).Select(t => $"{t.S("row"),3}     {(t.B("critical") ? "关键任务" : "余量 " + t.I("slackWorkdays") + " 天")}      {t.S("title")}")));
    void Impact()
    {
        if (Task is not O t) return;
        var value = Ask("预演修改对工期的影响", "工期（天）", t.S("duration"), t.S("title")); if (value == null) return;
        var edit = Edit("update", Selected, "duration", value);
        var res = Request("impact", new O { ["plan"] = Plan.Copy(), ["edits"] = new A(edit.Copy()) }).Obj("impact");
        if (Confirm($"交付日    {res.S("beforeEnd")}  →  {res.S("afterEnd")}\n联动 {res.Obj("counts").I("linked")} 项任务，变化 {res.I("calendarDays")} 天。\n\n确定应用修改？")) Change("应用预演", edit);
    }
    void Insights()
    {
        var fields = new O(); if (Selected > 0) fields["task"] = Selected.ToString();
        var r = Engine.Send("insights", new O { ["plan"] = Plan.Copy(), ["fields"] = fields });
        string Titles(A ids) => string.Join("、", ids.Select(id => Items.GetValueOrDefault((int)id!).S("title")));
        string Reasons(string key) => string.Join("\n", r.Obj(key).Select(x => Items.GetValueOrDefault(int.Parse(x.Key)).S("title") + "    " + string.Join("，", x.Value!.AsArray().Select(n => n!.ToString()))));
        Info("开工条件与人员负荷", string.Join("\n\n", new[] { "可开工\n" + Titles(r.Arr("ready")), "受阻\n" + Reasons("blocked"), "待核实\n" + Reasons("verify"), "可压缩工期\n" + Titles(r.Arr("compression")), "依赖链\n" + Titles(r.Arr("chain")), "等待原因\n" + string.Join("\n", r.Arr("wait").Select(x => string.Join("  ", x!.AsArray().Select(n => n!.ToString())))), "人员撞期\n" + string.Join("\n", r.List("overlap").Select(o => $"{o.S("owner")}   {o.S("start")} – {o.S("end")}   {Titles(o.Arr("ids"))}")) }));
    }
    void Backwards()
    {
        var deadline = Ask("倒推排期", "目标交付日", State.S("end")); if (deadline == null) return;
        var r = Engine.Send("insights", new O { ["plan"] = Plan.Copy(), ["fields"] = new O { ["deadline"] = deadline } });
        Info("最晚可执行日期", string.Join("\n", r.List("latest").Select(x => $"{x.S("start")}  –  {x.S("end")}    余量 {x.I("margin")} 天     {Items[x.I("id")].S("title")}")));
    }
    void Baseline() { var name = Ask("设置基线", "名称", DateTime.Now.ToString("yyyy-MM-dd") + " 评审稿", "现有基线将保留在历史版本中。"); if (name != null) Change("设置基线", Edit("baseline", null, "set", name)); }
    void Variance()
    {
        var b = Plan.Obj("baseline"); if (b.Count == 0) { Alert("尚未设置基线。"); return; }
        Info("基线对比  ·  " + b.S("name"), string.Join("\n", Tasks.Select(t => { var d = b.Obj("dates").Obj(t.S("id")); return d.Count == 0 || t["end"] == null ? "新增或待排    " + t.S("title") : $"{d.S("end")}  →  {t.S("end")}    {(t.Day("end") - d.Day("end")).Days:+0;-0;0} 天     {t.S("title")}"; })));
    }
    void Snapshot() { if (FilePath == "") { Alert("请先保存项目。"); return; } var name = Ask("命名当前版本", "名称"); if (name != null) Engine.Send("snapshot", new O { ["file"] = FilePath, ["name"] = name }); }
    void TaskTool(string name)
    {
        if (SelectedIDs.Count == 0 || !Commit() || ReadOnlyMode) return;
        int by = 0; if (name == "adjust" && !int.TryParse(Ask("调整选中任务工期", "增减天数", "1"), out by)) return;
        var ids = Tasks.Where(t => SelectedIDs.Contains(t.I("id"))).Select(t => t.I("id")).ToArray();
        var preview = Engine.Send("taskTool", new O { ["plan"] = Plan.Copy(), ["command"] = name, ["ids"] = JsonSerializer.SerializeToNode(ids), ["by"] = by });
        Record(Execute(new O { ["plan"] = preview.Obj("plan").Copy() }, "批量更新任务"), "已更新任务");
    }
    void CellHistory()
    {
        if (Selected == 0 || FilePath == "") return;
        var req = new O { ["file"] = FilePath, ["id"] = Selected, ["field"] = Col };
        var changes = Engine.Send("cellHistory", req).List("versions").ToArray();
        int i = Pick("单元格历史  ·  " + LabelFor(Col), changes.Select(v => $"V{v.I("version")}    {v.S("value")}    {v.S("summary")}"), "查看恢复选项");
        if (i < 0) return;
        req["number"] = changes[i].I("version"); req["plan"] = Plan.Copy();
        var options = Engine.Send("restoreCell", req).Arr("choices");
        if (options.Count == 0) { Alert("当前值无需恢复或无法单独恢复。"); return; }
        int choice = Pick("选择需要还原的输入", options.Select(n => n!.ToString()), "预览");
        if (choice < 0) return; req["index"] = choice;
        var candidate = Engine.Send("restoreCell", req);
        if (Confirm($"将选择的字段恢复至该版本，交付日期变为 {candidate.S("end")}。继续？")) Record(Execute(new O { ["plan"] = candidate.Obj("plan").Copy() }, "恢复单元格"), "已恢复单元格");
    }
    void Weekly()
    {
        if (FilePath == "") return; var v = Engine.Send("history", new O { ["file"] = FilePath }).List("versions").ToArray();
        int i = Pick("选择周会对照版本", v.Select(x => x.S("created") + "    " + x.S("summary"))); if (i >= 0)
        {
            var rows = Engine.Send("weekly", new O { ["file"] = FilePath, ["number"] = v[i].I("version"), ["plan"] = Plan.Copy() }).Arr("rows");
            Info("周会变化", rows.Count == 0 ? "没有执行或排期变化。" : string.Join("\n", rows.Select(n => string.Join("   ", n!.AsArray().Select(x => x!.ToString())))));
        }
    }
    (double zoom, double scale, double pan, double x, double y)? previousView;
    internal void Present()
    {
        if (!Commit()) return;
        if (!ReadOnlyMode) previousView = (Board.Zoom, Board.TimeZoom, Board.Pan, Board.X, Board.Y);
        else if (previousView is { } v) { (Board.Zoom, Board.TimeZoom, Board.Pan, Board.X, Board.Y) = v; Board.InvalidateVisual(); }
        ReadOnlyMode = !ReadOnlyMode; Chrome(); Board.Focus();
    }
    public IEnumerable<(string, Action)> Commands() => [("项目设置与平移", Project), ("工作日历", CalendarSettings), ("任务详情与承诺日", Details), ("新建子任务", () => StartInsert("parent")), ("列与排版", Columns), ("隐藏已完成", HideCompleted), ("查找任务", Find), ("倒推排期", Backwards), ("分析人员负荷与撞期", Insights), ("分析关键路径", CriticalList), ("分析版本历史", History), ("设置基线", Baseline), ("分析基线差异", Variance), ("预演工期影响", Impact), ("开始试排", BeginTrial), ("标注", Captions), ("里程碑一览", Milestones), ("周会变化", Weekly), ("导出 Excel", () => Export("xlsx")), ("导出 PDF", () => Export("pdf")), ("同步到飞书", Cloud), ("演示模式", Present), ("另存副本", () => Save(true)), ("回填 Excel", MergeExcel), ("追加导入", () => Shell.Import(null, this)), ("审阅 AI 建议", Review),("保存交付版",IssueEdition),("向下填充 Ctrl+D",FillDown),("项目字段与状态",Columns),("任务模板",ReuseMenu),("编辑前置和后置任务",()=>RelationsPanel(Selected)),("复制选区图片",CopyImage),("查看最近回放",()=>ShowReplay())];
    public bool KeyPress(Key key, bool ctrl, bool shift, bool alt)
    {
        if (ctrl && alt)
        {
            switch (key)
            {
                case Key.R: BeginTrial(); break;
                case Key.T: Board.Locate(DateTime.Today); break;
                case Key.Y: CellHistory(); break;
                case Key.V: Shell.PasteImport(); break;
                case Key.D9: Board.ZoomSelection();break;
                case Key.D0: Scale("fit"); break;
                case Key.OemPlus: case Key.Add: Board.ZoomBy(1.15, true); break;
                case Key.OemMinus: case Key.Subtract: Board.ZoomBy(1 / 1.15, true); break;
                default: return false;
            }
        }
        else if (ctrl)
        {
            switch (key)
            {
                case Key.S: Save(shift); break;
                case Key.F: Find(); break;
                case Key.Z: Undo(shift); break;
                case Key.Y: if (shift) History(); else Undo(true); break;
                case Key.A:
                    SelectedIDs = Board.VisibleIds().ToHashSet();
                    if (!SelectedIDs.Contains(Selected)) Selected = SelectedIDs.FirstOrDefault();
                    rangeAnchor = Selected; Board.InvalidateVisual(); Status(); break;
                case Key.C: CopyCells(); break;
                case Key.V: Paste(); break;
                case Key.B: if (shift) Variance(); else Toggle("baseline"); break;
                case Key.D3: Toggle("critical"); break;
                case Key.D4: HideCompleted(); break;
                case Key.D: FillDown(); break;
                case Key.Enter: StartInsert("before"); break;
                case Key.OemPlus: case Key.Add: Board.ZoomBy(1.1); break;
                case Key.OemMinus: case Key.Subtract: Board.ZoomBy(1 / 1.1); break;
                case Key.D0: Board.ZoomBy(0); break;
                default: return false;
            }
        }
        else if (alt)
        {
            if (key is Key.Left or Key.Right or Key.Up or Key.Down) Move(key switch { Key.Left => "outdent", Key.Right => "indent", Key.Up => "up", _ => "down" }); else return false;
        }
        else
        {
            switch (key)
            {
                case Key.Left: case Key.Right: case Key.Tab: Board.Navigate(key == Key.Left || key == Key.Tab && shift ? -1 : 1, 0); break;
                case Key.Up: case Key.Down: Board.Navigate(0, key == Key.Up ? -1 : 1, shift); break;
                case Key.Enter: if(Board.EditPicked()) break; if (Selected == 0) StartInsert(); else if(Col=="owner") OptionsFor(Selected,Col); else BeginEdit(Selected, Col); break;
                case Key.F2: if(Selected==0)StartInsert();else BeginEdit(Selected,Col,Col is "start" or "end" or "actual"? Raw(Task!,Col):null);break;
                case Key.Insert: StartInsert("before"); break;
                case Key.Delete: Delete(); break;
                case Key.Escape: if (!Board.CancelDrag() && !Board.ClearPick() && !CloseShift()) { if (ReadOnlyMode) Present(); else { Filter = Query = ""; HideDone = ShowSearch = false; Refresh(); } } break;
                case Key.Space: Board.Trace(true); break;
                default: return false;
            }
        }
        return true;
    }
}
