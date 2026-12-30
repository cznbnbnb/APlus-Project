using Microsoft.Win32;
namespace APlus;

sealed partial class Editor
{
    TextBlock? detailLabel;
    Border? replayButton;
    static string ReplayLabel(bool narrow,bool unread)=>unread?(narrow?"未读":"AI 修改 · 查看变化"):(narrow?"回放":"查看回放");
    void RefreshReplayButton(){
        if(replayButton?.Child is not StackPanel row)return;
        string label=ReplayLabel(Shell.ActualWidth is >0 and <1330,Unread);
        row.Children.OfType<TextBlock>().Last().Text=label;
        replayButton.ToolTip=label;
        System.Windows.Automation.AutomationProperties.SetName(replayButton,label);
    }
    public void Chrome()
    {
        bool wasFocused = Board.IsKeyboardFocusWithin;
        RememberCardLists();RememberFreeScroll();
        if(pairPicker!=null)pairPicker.IsOpen=false;
        CloseViewDrawer();
        RememberPairGrids();pairTool=null;
        CloseCardPanel(false);
        detailLabel=null;Children.Clear(); Background = Paper;
        DockPanel Bar(double height, Dock dock = Dock.Top)
        {
            var line = this.Add(new Border { Height = height, BorderThickness = new(0, 0, 0, 1), BorderBrush = Rule, Padding = new(12, 0, 12, 0) }, dock);
            var dp = new DockPanel(); line.Child = dp; return dp;
        }
        bool narrow = Shell.ActualWidth > 0 && Shell.ActualWidth < 1330;
        var upper = Bar(57);
        upper.Add(Btn("", () => Shell.Select(null), "\uE80F", 3, "最近项目")).Margin = new(2, 0, 11, 0);
        bool workspace=State["cardLanes"]!=null&&!Trial&&!ReadOnlyMode;
        if(workspace)CrossViewButton(upper);
        var opts = upper.Add(Row(), Dock.Right);
        opts.Add(Shell.AppearanceButton());
        opts.Add(Btn("分析  ﹀", Analysis, "\uE9D2", 2));
        opts.Add(Btn("历史", History, "\uE81C"));
        replayButton=State["notice"]!=null&&!Trial?opts.Add(Btn(ReplayLabel(narrow,Unread),()=>ShowReplay(),"\uE768",2)):null;
        if(!ShowingKanban&&(returnView!=null||restorePosition!=null))opts.Add(Btn("回到原位",GoBack));
        if(!workspace)opts.Add(Btn("", Find, "\uE721", 0, "搜索任务   Ctrl+F"));
        else if(!narrow)opts.Add(Btn("找功能",Shell.Finder,"",0,"Ctrl+K"));
        if (!narrow) opts.Add(Btn("", Shell.Browse, "\uE8E5", 0, "打开项目   Ctrl+O"));
        if (!narrow) opts.Add(Btn("", () => Shell.Import(), "\uE8B5", 0, "导入计划"));
        var cloud=opts.Add(Btn("",()=>Sync(false),"\uE753",State.B("dirtyCloud")?2:0,"同步到飞书，右键管理绑定与同名人员"));
        cloud.MouseRightButtonUp+=(_,e)=>{e.Handled=true;Cloud();};
        opts.Add(Btn(narrow ? "" : "工作日历", CalendarSettings, "\uE787", 0, "工作日历"));
        opts.Add(Btn("导出  ﹀", () => Pop(("Excel 工作簿", () => Export("xlsx")), ("PDF 项目计划", () => Export("pdf")), ("单页里程碑简报", () => Export("pdf", true)), ("对外分享 PDF", () => Export("pdf", false, true)), ("对外分享 Excel", () => Export("xlsx", false, true)), ("只读演示", Present)), "\uE72D", 3));
        var project = upper.Add(new StackPanel { VerticalAlignment = VerticalAlignment.Center, Cursor = Cursors.Hand });
        var title = project.Add(new DockPanel { LastChildFill = false, HorizontalAlignment = HorizontalAlignment.Left, MaxWidth = Math.Max(130, (ActualWidth > 0 ? ActualWidth : 1300) - (workspace?895:770)) });
        var flag = title.Add(new Border { Background = Stage, CornerRadius = new(5), Padding = new(7, 2, 7, 2), Child = Text(Trial ? "试排" : ReadOnlyMode ? "演示" : FilePath == "" ? "未保存" : Draft ? "草稿" : "已保存", 10.5, Sub) }, Dock.Right);
        flag.HorizontalAlignment = HorizontalAlignment.Left;
        var heading = title.Add(Text(DeliveryName(Plan) + "  ﹀", 15, Ink, true)); heading.ToolTip = FilePath; heading.Margin = new(0, 0, 10, 0);
        System.Windows.Automation.AutomationProperties.SetName(heading,"当前项目名称");
        string dates=State["lanes"]!=null&&State.I("workdays")==0?"日期待排":$"{State.S("start")}   –   {State.S("end")}    /    {State.I("workdays")} 个工作日";
        project.Add(Text(ShowingKanban?$"{pair?.Title??CardModeName}  ·  {leafCount} 项任务":TimelineOnly&&!Trial?"甘特图  ·  "+dates:dates,11.5,Sub)).Margin = new(0, 2, 0, 0);
        project.MouseLeftButtonUp += (_, _) => Pop(("项目设置", Project), ("保存\tCtrl+S", () => Save()), ("另存副本\tCtrl+Shift+S", () => Save(true)), ("命名版本", Snapshot), ("另存交付版",IssueEdition), ("设置基线", Baseline), ("从文件追加任务", () => Shell.Import(null, this)), ("回填 Excel", MergeExcel), ("查找命令\tCtrl+K", Shell.Finder), ("只读演示", Present));
        var line=Bar(45);
        workspaceFilter=undoTool=redoTool=null;
        if(workspace){ViewButtons(line);WorkspaceTools(line,narrow);}
        if(ShowingKanban){Kanban(line,Bar(34,Dock.Bottom));return;}
        cardSearch=null;cardFocus=null;cardLists.Clear();
        if(cardContent!=null)cardContent.Child=null;
        freeScroll=null;stackTurns.Clear();stackRoot.Clear();freeFaces.Clear();
        manualStackIDs.Clear();
        var left=line.Add(Row());
        KeyboardNavigation.SetTabNavigation(line,KeyboardNavigationMode.Once);
        KeyboardNavigation.SetDirectionalNavigation(line,KeyboardNavigationMode.Cycle);
        if (ReadOnlyMode){
            left.Add(Btn("退出演示",Present,"\uE711",1));
            left.Add(Btn("撤一笔",Board.UndoMark,"\uE7A7",0,"Ctrl+Z"));
            left.Add(Btn("清空圈画",Board.ClearMarks));
            if(!narrow)left.Add(Text("  拖动画线  ·  Esc 退出",12,Sub));
        }
        else
        {
            left.Add(Btn("插入 ﹀",()=>Pop(("上方插入\tCtrl+Enter",()=>StartInsert("before")),("下方插入",()=>StartInsert("after")),("添加子任务",()=>StartInsert("parent")),("新增阶段",NewPhase),("新增里程碑",()=>NewTask(true)),("新增并填写任务详情",()=>NewTask(false))), "\uE710", 1));
            if(!narrow&&!workspace)left.Add(Btn("找功能",Shell.Finder,"",0,"Ctrl+K"));
            var detail=left.Add(Btn(narrow ? "" : "详情", Details, "\uE713", 0, "任务详情"));
            if(!narrow)detailLabel=((StackPanel)detail.Child).Children.OfType<TextBlock>().Last();
            if (!narrow) left.Add(Btn("", Delete, "\uE74D", 0, "删除所选对象 · Delete"));
            if(!workspace){
                left.Add(Btn("", () => Undo(), "\uE7A7", 0, "撤销   Ctrl+Z")); left.Add(Btn("", () => Undo(true), "\uE7A6", 0, "重做   Ctrl+Y"));
            }
        }
        if(!workspace)left.Add(Btn("筛选", Filters, "\uE71C", HideDone || Filter != "" || Query != "" ? 2 : 0));
        left.Add(Btn("列", Columns, "\uE8FD"));
        if (!narrow) left.Add(Btn("", () => Move("outdent"), "\uE8E4", 0, "升级   Alt+←")); if (!narrow) left.Add(Btn("", () => Move("indent"), "\uE8E3", 0, "降级   Alt+→"));
        if(!ReadOnlyMode)left.Add(Btn("更多 ﹀",More));
        var right = line.Add(Row(), Dock.Right);
        if (StyleData.S("view") == "gantt")
        {
            right.Add(Btn(narrow || workspace ? "" : "关键路径", () => Toggle("critical"), "\uE8AB", StyleData.B("critical", true) ? 2 : 0, "关键路径"));
            right.Add(Btn(narrow || workspace ? "" : "今天", () => Board.Locate(DateTime.Today), "\uE81D", 0, "定位今天"));
            right.Add(Btn(StyleData.S("scale") switch { "day" => "日  ﹀", "week" => "周  ﹀", "month" => "月  ﹀", _ => narrow?"适应 ﹀":"适应窗口  ﹀" }, Scales, "", 3));
            right.Add(Btn("", () => Toggle("links"), "\uE71B", StyleData.B("links") ? 2 : 0, "显示依赖线"));
            if(!narrow)right.Add(Btn(string.Join("＋",CaptionsShown.Select(c=>c!.ToString() switch{"title"=>"名称","dates"=>"日期",var k=>LabelFor(k)})) is {Length:>0 and <=7} cap?cap:"标注", Captions));
        }
        if(workspace){
            void FitTools(double width){
                foreach(Border button in left.Children.OfType<Border>().Concat(right.Children.OfType<Border>())){
                    double pad=width<960?2:width<1060?4:width<1430?6:8;
                    button.Padding=new(pad,0,pad,0);
                }
            }
            FitTools(Shell.ActualWidth-24);
            line.SizeChanged+=(_,e)=>{if(e.WidthChanged)FitTools(e.NewSize.Width);};
        }else if(!ReadOnlyMode){
            right.Add(Btn("表格",()=>{scheduleMode="table";TimelineOnly=false;Refresh();},"\uE8FD",StyleData.S("view")=="table"?2:0));
            right.Add(Btn("瀑布",()=>{scheduleMode="gantt";TimelineOnly=false;Refresh();},"\uE9D2",StyleData.S("view")=="gantt"?2:0));
        }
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
        foot.Add(Text($"  共 {leafCount} 项任务     已完成 {completedCount} 项       ", 11.5, Sub));
        if(ReportIds!=null)foot.Add(Btn($"{reportTitle} · 清除",ClearFilters));
        if(HideDone)foot.Add(Btn($"已隐藏 {Board.HiddenDone} 项 · 显示",HideCompleted));
        var z = foot.Add(Row(), Dock.Right);
        if(!narrow&&(ReplayKey.Empty||ReplayKey.Hidden)&&StyleData.S("view")!="table"){if(StyleData.B("critical",true))z.Add(Text("▬ 关键路径   ", 11.5, Risk)); z.Add(Text("▬ 计划   ", 11.5, Blue)); z.Add(Text("◆ 里程碑   ", 11.5, Orange)); if(Plan["baseline"]!=null&&StyleData.B("showBaseline",true))z.Add(Text("▬ 基线    ", 11.5, Sub));}
        z.Add(Btn("", () => Board.ZoomBy(1 / 1.1), "\uE738", 0, "缩小")); z.Add(Btn($"{Board.Zoom:P0}".Replace(" ", ""), () => Board.ZoomBy(0))); z.Add(Btn("", () => Board.ZoomBy(1.1), "\uE710", 0, "放大"));
        BlockerButton(foot);
        ReplayFooter(foot);
        status = foot.Add(Text("", 11.5, Sub)); Status(message);
        if (Trial)
        {
            var b = Bar(39, Dock.Bottom); b.Background = Sand; b.Add(Btn("采用试排", () => FinishTrial(true), "\uE73E", 1), Dock.Right);
            b.Add(Btn("放弃试排", () => FinishTrial(false)), Dock.Right);
            b.Add(Text($"  试排中    {trialStart.S("end")}   →   {State.S("end")}     ·    尚未写入", 12, Warn, true));
        }
        DateStrip();
        CloudStrip();
        RelationRows();
        this.Add(stage); if (wasFocused && !Typing) Board.Focus();
    }
    void Toggle(string field) => LayoutChange(field, StyleData.B(field == "baseline" ? "showBaseline" : field, true) ? "off" : "on");
    void Find() {
        if(ShowingKanban){cardSearch?.Focus();cardSearch?.SelectAll();return;}
        if(Commit()) OpenFinder();
    }
    void FocusTimeline()
    {
        if(!Commit())return;
        if(ShowingKanban){
            if(pairGrids.FirstOrDefault(g=>g.Pane=="timeline") is {} axis){
                axis.Focus();axis.AxisFocused=true;axis.InvalidateVisual();Status("时间轴 · 方向键平移，Shift 加速，Esc 退出");return;
            }
            Status("请先打开瀑布或带甘特图的组合");return;
        }
        if(StyleData.S("view")=="table"&&Board.ZeroDay==null){Status("请先切换到瀑布，查看右侧甘特图");return;}
        Board.Focus();Board.AxisFocused=true;Board.InvalidateVisual();Status("时间轴 · 方向键平移，Shift 加速，Esc 返回表格");
    }
    void Scales() => Pop(("聚焦时间轴\tCtrl+Alt+G",FocusTimeline),("适应窗口", () => Scale("fit")), ("日", () => Scale("day")), ("周", () => Scale("week")), ("月", () => Scale("month")), ("缩放至选区",Board.ZoomSelection),("定位选中任务", () => Board.Locate(Task.Day("start", DateTime.Today))));
    void Scale(string scale) { Board.TimeZoom = 1; Board.Pan = 0; LayoutChange("scale", scale); }
    void Filters()
    {
        var items = new List<(string, Action)> { ("清除筛选",ClearFilters), ("只看今天可开工", TodayReady), ((HideDone ? "✓ " : "") + "隐藏已完成", HideCompleted) };
        foreach (string name in new[] { "未开始", "进行中", "已完成", "受阻", "待排", "待确认" }.Concat(Plan.Obj("fields").List("business").Select(x=>x.S("name")))) items.Add(((Filter == name ? "✓ " : "") + Plan.Obj("fields").Obj("statesByName").S(name,name), () => { HideDone = false; Filter = Filter == name ? "" : name; Refresh(); }));
        items.Add(((Board.NearToday?"✓ ":"")+"突出今天和近期任务",()=>{Board.NearToday=!Board.NearToday;Board.InvalidateVisual();}));items.Add(("折叠全部层级",()=>Board.Depth(0)));items.Add(("只看一级任务（保留阶段）",()=>Board.Depth(1)));items.Add(("展开至二级任务",()=>Board.Depth(2)));items.Add(("展开全部层级", Board.ExpandAll)); Pop(items.ToArray());
    }
    internal void ToggleDone()=>HideCompleted();
    void HideCompleted() { HideDone = !HideDone; Filter = ""; Refresh(); }
    public void Columns() => ShowMenu(ColumnMenu());
    internal ContextMenu ColumnMenu()=>ColumnMenu("");
    internal ContextMenu ColumnMenu(string column)
    {
        var items=new List<(string,Action)>();FieldMenu(items,column);
        var fields=Board.Fields.ToList();int at=fields.IndexOf(column);
        void MoveColumn(int target){fields.RemoveAt(at);fields.Insert(target,column);LayoutChange("columns",string.Join(",",fields));}
        if(at>=0){
            var local=new List<(string,Action)>();
            if(at>1)local.Add(("向左移动",()=>MoveColumn(at-1)));
            if(at>0&&at<fields.Count-1)local.Add(("向右移动",()=>MoveColumn(at+1)));
            local.Add(("恢复此列宽度",()=>LayoutChange("widths",column+"=auto")));
            if(column is not ("title" or "id"))local.Add(("隐藏此列",()=>LayoutChange("columns",string.Join(",",fields.Where(k=>k!=column)))));
            items.InsertRange(1,local);
        }
        items.Add(("选择可见列…",ChooseColumns));
        var menu=Menu(items.ToArray());
        Group(menu,"行距",("紧凑",()=>LayoutChange("density","compact")),("标准",()=>LayoutChange("density","standard")),("宽松",()=>LayoutChange("density","relaxed")));
        string layoutKey="layouts-"+StyleData.S("view");
        var saved=Engine.Send("presets",new O{["kind"]="layout"}).Obj("items");
        void Restore()=>SetLocalLayout("","",null,reset:true);
        var layouts=new List<(string,Action)>{
            ("保存当前布局…",()=>{
                var name=Ask("本机列布局","名称",localName==""?"常用":localName)?.Trim();
                if(string.IsNullOrEmpty(name)||saved.ContainsKey(name)&&!Confirm($"替换本机的「{name}」？"))return;
                Engine.Send("presets",new O{["kind"]="layout",["name"]=name,["value"]=StyleData.Copy()});
                SetLocalLayout(layoutKey,name,StyleData);
            }),
            ((localLayout==null?"✓ ":"")+"使用项目自带布局",Restore)
        };
        var remove=new List<(string,Action)>();
        foreach(var (name,record) in saved.OrderBy(x=>x.Key)){
            if(record is not O preset)continue;
            bool active=localName==name;
            layouts.Add(((active?"✓ ":"")+name,()=>{
                var layout=preset.Copy();
                var keys=AllKeys.ToHashSet();
                foreach(var list in new[]{"tableColumns","ganttColumns"})
                    layout[list]=JsonSerializer.SerializeToNode(layout.Arr(list).Select(x=>x!.ToString()).Where(keys.Contains));
                foreach(var col in layout.Obj("widths").Select(x=>x.Key).Except(keys).ToArray())layout.Obj("widths").Remove(col);
                SetLocalLayout(layoutKey,name,layout,reset:true);
            }));
            remove.Add((name,()=>{
                if(!Confirm($"移除本机布局「{name}」？"))return;
                Engine.Send("presets",new O{["kind"]="layout",["name"]=name,["remove"]=true});
                if(active)Restore();
            }));
        }
        if(remove.Count>0)layouts.Add(("移除布局…",()=>Pop(remove.ToArray())));
        Group(menu,"本机列布局",layouts.ToArray());
        Group(menu,localLayout==null?"重置项目排版":"重置当前视图",
            ("恢复列序",()=>LayoutChange("columns",string.Join(",",AllKeys.Where(fields.Contains)))),
            ("恢复全部排版",()=>LayoutChange("reset","true")));
        return menu;
    }
    void ChooseColumns(){
        var w=PanelWindow("选择可见列",410,510,out var root);
        var search=root.Add(Input(),Dock.Top);
        var selected=Board.Fields.ToList();
        root.Add(Btn("应用",()=>{LayoutChange("columns",string.Join(",",selected));w.Close();},"",1),Dock.Bottom);
        var stack=new StackPanel();root.Add(new ScrollViewer{Content=stack,VerticalScrollBarVisibility=ScrollBarVisibility.Auto});
        foreach(var key in AllKeys){
            var box=stack.Add(new CheckBox{Content=LabelFor(key),Foreground=Ink,IsChecked=selected.Contains(key),IsEnabled=key is not ("id" or "title"),Margin=new(6)});
            box.Click+=(_,_)=>{if(!selected.Remove(key))selected.Add(key);};
            search.TextChanged+=(_,_)=>box.Visibility=LabelFor(key).Contains(search.Text,StringComparison.OrdinalIgnoreCase)?Visibility.Visible:Visibility.Collapsed;
        }
        w.ShowDialog();
    }
    internal string[]? PreviewCaptions;
    void Captions()
    {
        if(!Commit()||ReadOnlyMode)return;
        var active=CaptionsShown.Select(n=>n!.ToString()).ToHashSet();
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
        var presets=list.Add(new WrapPanel{Margin=new(0,4,0,4)});
        void Preset(params string[] keys){foreach(var pair in boxes)pair.Value.IsChecked=keys.Contains(pair.Key);Preview();}
        presets.Add(Btn("仅工期",()=>Preset("duration")));
        presets.Add(Btn("名称和日期",()=>Preset("title","dates")));
        presets.Add(Btn("执行进度",()=>Preset("title","owner","progress","status")));
        var footer=list.Add(Row());footer.Margin=new(0,12,0,0);
        footer.Add(Btn("默认",()=>{foreach(var pair in boxes)pair.Value.IsChecked=pair.Key is "title" or "duration";Preview();}));
        footer.Add(Btn("清空",()=>{foreach(var box in boxes.Values)box.IsChecked=false;Preview();}));
        footer.Add(Btn("取消",w.Close));footer.Add(Btn("应用",()=>w.DialogResult=true,"",1));
        try{
            if(w.ShowDialog()==true&&PreviewCaptions!=null&&!active.SetEquals(PreviewCaptions))
                LayoutChange("captions",PreviewCaptions.Length==0?"none":string.Join(",",PreviewCaptions));
        }finally{PreviewCaptions=null;Board.InvalidateVisual();}
    }
    void Delete()
    {
        if(ReadOnlyMode)return;
        if(ShowingKanban){
            LimitCardSelection();
            if(cardMode=="free")SelectedIDs.IntersectWith(CardTargets());
        }
        else if(Board.DeleteLink())return;
        if(SelectedIDs.Any(PhaseLocked))return;
        if(SelectedIDs.Count==0)return;
        var edits=Tasks.Where(t=>SelectedIDs.Contains(t.I("id"))).Reverse().Select(t=>Edit("delete",t.I("id"),"detach","true")).ToArray();
        if(Confirm(DeleteSummary()))Change("删除任务",edits);
    }
    public void Move(string direction)
    {
        if (!ReadOnlyMode && Commit() && SelectedIDs.Count > 0) Board.MoveRelative(direction);
    }
    internal ContextMenu TaskMenu(bool bar=false)
    {
        if(ReadOnlyMode)return Menu(("复制\tCtrl+C",CopyCells),("复制固定 ID",()=>Clipboard.SetText("#"+Selected)),("退出演示",Present));
        var count=SelectedIDs.Count;string label=LabelFor(Col);
        var items=new List<(string,Action)>();
        if(count>1){
            items.Add(($"批量编辑 {count} 项",Details));
            if(Col!="id")items.Add(("向下填充\tCtrl+D",FillDown));
            items.Add(("编辑单元格",()=>BeginEdit(Selected,Col=="id"?"title":Col)));
            items.Add(("批量调整工期",()=>TaskTool("adjust")));items.Add(("依次串联任务",()=>TaskTool("chain")));
        }else if(bar){
            items.Add(("调整开始日期",()=>BeginEdit(Selected,"start")));items.Add(("调整结束日期",()=>BeginEdit(Selected,"end")));
            items.Add(("编辑上下游关系",()=>RelationsPanel(Selected)));
        }else items.Add(((Col is "start" or "end" or "actual"?"打开"+label+"日期日历":"编辑"+label),()=>BeginEdit(Selected,Col=="id"?"title":Col)));
        items.Add(("复制"+label+"\tCtrl+C",CopyCells));items.Add(("粘贴\tCtrl+V",Paste));items.Add(("单元格历史\tCtrl+Alt+Y",CellHistory));
        if(count<=1)items.Add(("任务详情",Details));
        var menu=Menu(items.ToArray());
        Group(menu,"新增与插入",("上方插入\tCtrl+Enter",()=>StartInsert("before")),("下方插入",()=>StartInsert("after")),("添加子任务",()=>StartInsert("parent")),("新增阶段",NewPhase),("新增里程碑",()=>NewTask(true)),("新增并填写任务详情",()=>NewTask(false)));
        Group(menu,"层级与顺序",("升级\tAlt+←",()=>Move("outdent")),("降级\tAlt+→",()=>Move("indent")),("收起或展开子任务",()=>Board.ToggleChildren(Selected)),("将所选任务编入新阶段",AddPhase),("移出一级阶段",()=>PhaseGroup(null)));
        Group(menu,"排期与依赖",("预演工期影响",Impact),("追踪依赖与等待",Insights),("编辑上下游关系",()=>RelationsPanel(Selected)),("调整工期",()=>TaskTool("adjust")));
        Group(menu,"复制与模板",("复制固定 ID",()=>Clipboard.SetText("#"+Selected)),("复制任务与子树",()=>TaskTool("duplicate")),("复用任务和模板",ReuseMenu),("复制选区图片",CopyImage));
        Group(menu,"版本与历史",("单元格历史",CellHistory),("历史版本",History));
        var tail=Menu(("-",()=>{}),("删除任务\tDelete",Delete));
        while(tail.Items.Count>0){var o=tail.Items[0];tail.Items.RemoveAt(0);menu.Items.Add(o);}
        return menu;
    }
    void CopyCells()
    {
        if (SelectedIDs.Count == 0 || SelectedIDs.Any(PhaseLocked)) return;
        string Cell(O task,string key)=>Raw(DisplayFields(task,key),key);
        var data = Tasks.Where(t => SelectedIDs.Contains(t.I("id"))).Select(t => Col == "id" ? string.Join("\t", Board.Fields.Skip(1).Select(k => Cell(t,k))) : Cell(t,Col));
        var tsv=string.Join(Environment.NewLine,data);
        if(Col!="id"){Clipboard.SetText(tsv);return;}
        var rows=new DataObject();rows.SetText(tsv);
        rows.SetData(PackageType,Package(exact:true).ToJsonString());
        Clipboard.SetDataObject(rows,true);
    }
    void Paste()
    {
        if(PhaseLocked(Selected))return;
        if(Clipboard.ContainsData(PackageType) && Clipboard.GetData(PackageType) is string raw) {Reuse(JsonNode.Parse(raw)!.AsObject());return;}
        if (Clipboard.ContainsText()) PasteText(Clipboard.GetText(),true);
    }
    internal void PasteText(string text,bool preview=false)
    {
        if (ReadOnlyMode || !Commit()) return;
        string s = text.Replace("\r\n", "\n").Replace('\r','\n').TrimEnd('\n');
        if (s.Length == 0) return;
        if (PhaseLocked(Selected))return;
        if(SelectedIDs.Count>1 && Col!="id" && !s.Contains('\t') && !s.Contains('\n')) {ApplySelected(Col,FromDisplayedText(Col,s));return;}
        bool multiline = s.Contains('\n');
        if (Task == null && Tasks.Count > 0)
            throw new InvalidOperationException("请先选择要粘贴的可见任务。");
        if (Task == null || multiline && !s.Contains('\t') && Col == "title" && SelectedIDs.Count < 2)
        {
            var p = Engine.Send("outline", new O { ["plan"] = Plan.Copy(), ["text"] = s });
            Record(Execute(new O { ["plan"] = p.Obj("plan").Copy() }, "粘贴任务"), "已插入清单"); return;
        }
        var visible = Board.EditableIds().ToArray();
        bool selectedRange = multiline && SelectedIDs.Count > 1;
        var targets = selectedRange ? visible.Where(SelectedIDs.Contains).ToArray() : visible.SkipWhile(id => id != Selected).ToArray();
        var lines = s.Split('\n');
        if (lines.Length > targets.Length && (selectedRange || visible.Length != leafCount))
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
            for(int j=0; j<cells.Length; j++) edit.Obj("fields")[keys[field+j]] = FromDisplayedText(keys[field+j],cells[j]);
            ops.Add(edit);
        }
        if(preview && (multiline || s.Contains('\t'))){PreviewPaste(ops);return;}
        Change("粘贴单元格", ops.ToArray());
    }
    IEnumerable<(string group,string label,Action run)> AnalysisItems(){
        yield return ("","关键路径与总时差",CriticalList);
        yield return ("","突出关键路径\tCtrl+3",()=>Toggle("critical"));
        if(Trial){yield return ("","采用试排",()=>FinishTrial(true));yield return ("","放弃试排",()=>FinishTrial(false));}
        else yield return ("","开始试排\tCtrl+Alt+R",BeginTrial);
        yield return ("排期与试排","预演修改对工期的影响",Impact);
        yield return ("排期与试排","排期来源与补班",SourcesReport);
        yield return ("排期与试排","设置任务排期与承诺日",ScheduleOptions);
        yield return ("排期与试排","查看任务等待原因",WaitReasons);
        yield return ("AI 协作","复制选区和可修改范围给 AI",CopyContext);
        yield return ("AI 协作","从剪贴板粘贴 AI 建议",()=>ReadSuggestion(true));
        yield return ("AI 协作","从文件应用 AI 修改建议",Review);
        yield return ("交付与工期","赶工 · 查找能提前交付的任务",Compress);
        yield return ("交付与工期","从交付日期倒推",Backwards);
        yield return ("交付与工期","对比计划、预计与实际完工",Forecast);
        yield return ("执行与人员","开工条件、人员负荷与依赖",Insights);
        yield return ("执行与人员","可开工的任务与阻碍",()=>Readiness(false));
        yield return ("执行与人员","按可解锁的后续任务数排序",()=>Readiness(true));
        yield return ("执行与人员","责任人时间冲突 · 撞期",Conflicts);
        yield return ("里程碑","里程碑一览",Milestones);
        yield return ("里程碑","汇总多项目里程碑",Overview);
        yield return ("里程碑","按里程碑对齐两个窗口",AlignWindows);
        yield return ("里程碑","导出单页里程碑简报",()=>Export("pdf",true));
        yield return ("计划基线","设置当前基线",Baseline);
        yield return ("计划基线","显示或隐藏基线",()=>Toggle("baseline"));
        yield return ("计划基线","对比基线",Variance);
        yield return ("计划基线","清除当前基线\tCtrl+Alt+B",ClearBaseline);
        yield return ("版本与变更","单元格历史",CellHistory);
        yield return ("版本与变更","命名版本",Snapshot);
        yield return ("版本与变更","AI 回放 · 自选回放区间",()=>ReplayWindow(FilePath,pick:true));
        yield return ("版本与变更","历史版本",History);
        yield return ("版本与变更","汇总周会变化",Weekly);
        yield return ("版本与变更","交付日变化",()=>DeliveryChanges(FilePath));
    }
    void Analysis(){
        var menu=Menu(AnalysisItems().Where(x=>x.group=="").Select(x=>(x.label,x.run)).ToArray());
        foreach(var g in AnalysisItems().Where(x=>x.group!="").GroupBy(x=>x.group))
            Group(menu,g.Key,g.Select(x=>(x.label,x.run)).ToArray());
        foreach(var top in menu.Items.OfType<MenuItem>()){
            foreach(var item in top.HasItems?top.Items.OfType<MenuItem>():new[]{top}){
                string reason=Unavailable(item.Header?.ToString()??"");
                if(reason!=""){item.InputGestureText=reason;item.IsEnabled=false;}
            }
        }
        ShowMenu(menu);
    }
    void More()=>Pop(("找功能\tCtrl+K",Shell.Finder),("打开项目\tCtrl+O",Shell.Browse),("导入计划",()=>Shell.Import()),("任务详情",Details),("删除所选对象\tDelete",Delete),("上方插入",()=>StartInsert("before")),("下方插入",()=>StartInsert("after")),("添加子任务",()=>StartInsert("parent")),("新增阶段",NewPhase),("升级\tAlt+←",()=>Move("outdent")),("降级\tAlt+→",()=>Move("indent")),("复制选区图片",CopyImage),("复用任务和模板",ReuseMenu),("列与排版",Columns),("甘特标注",Captions),("切换快捷提示",()=>{UpdatePreference("tips",Settings.B("noTips")?"on":"off");Status();}));
    void Milestones()=>ReportRows("里程碑",Tasks.Where(t=>t["phaseSummary"]==null&&t.I("duration")==0&&t["end"]!=null),_=>"里程碑");
    void CriticalList()=>ReportRows("关键路径与总时差",Tasks.Where(t=>t["phaseSummary"]==null&&t["start"]!=null),t=>t.B("critical")?"关键任务":"非关键任务");
    internal static DataGrid Table()=>new(){IsReadOnly=true,AutoGenerateColumns=true,CanUserAddRows=false,CanUserSortColumns=true,CanUserResizeColumns=true,SelectionUnit=DataGridSelectionUnit.FullRow,HeadersVisibility=DataGridHeadersVisibility.Column,Background=Paper,RowBackground=Paper,AlternatingRowBackground=Head,Foreground=Ink,HorizontalGridLinesBrush=Rule,VerticalGridLinesBrush=Rule,BorderBrush=Rule,RowHeight=29,ClipboardCopyMode=DataGridClipboardCopyMode.IncludeHeader};
    void ReportRows(string title,IEnumerable<O> rows,Func<O,string> why){
        var w=PanelWindow(title,985,590,out var root);
        var text=root.Add(Input(),Dock.Top);text.ToolTip="按任务、阶段、人员或原因筛选";
        var line=root.Add(Row(),Dock.Bottom);
        var tip=line.Add(Text("",12,Sub));var grid=root.Add(Table());
        var data=rows.Select(t=>new{编号=t.I("id"),任务=t.S("title"),阶段=t.S("phase"),责任人=t.S("owner"),开始=t.S("start"),结束=t.S("end"),余量=t.I("slackWorkdays"),原因=why(t)}).ToList();
        void Filter(){
            var list=data.Where(r=>r.ToString()!.Contains(text.Text.Trim(),StringComparison.OrdinalIgnoreCase)).ToList();
            grid.ItemsSource=list;tip.Text=list.Count==0?"没有符合条件的任务":$"{list.Count} 项 · 双击定位 · Ctrl+C 复制";
        }
        void Jump(){
            if(grid.SelectedItem==null)return;
            var row=data.Single(x=>ReferenceEquals(x,grid.SelectedItem));w.Close();NavigateTo(row.编号);
        }
        grid.LoadingRow+=(_,e)=>e.Row.ToolTip=e.Row.Item.ToString();
        grid.MouseDoubleClick+=(_,e)=>{if(ItemsControl.ContainerFromElement(grid,e.OriginalSource as DependencyObject) is DataGridRow)Jump();};
        grid.PreviewKeyDown+=(_,e)=>{if(e.Key==Key.Enter){e.Handled=true;Jump();}};
        line.Add(Btn("定位任务",Jump));line.Add(Btn("关闭",w.Close));text.TextChanged+=(_,_)=>Filter();Filter();w.ShowDialog();
    }
    void Insights()
    {
        var fields = new O(); if (Selected > 0) fields["task"] = Selected.ToString();
        var r = Engine.Send("insights", new O { ["plan"] = Plan.Copy(), ["fields"] = fields });
        var notes=Tasks.ToDictionary(t=>t.I("id"),t=>new List<string>());
        void Add(int id,string value){if(notes.TryGetValue(id,out var list))list.Add(value);}
        foreach(var (key,label) in new[]{("ready","可开工"),("compression","可压缩工期"),("chain","依赖链")})
            foreach(var id in r.Arr(key))Add((int)id!,label);
        foreach(var key in new[]{"blocked","verify"})foreach(var entry in r.Obj(key))Add(int.Parse(entry.Key),(key=="blocked"?"受阻 ":"待核实 ")+string.Join("，",entry.Value!.AsArray()));
        foreach(var issue in r.List("overlap"))foreach(var id in issue.Arr("ids"))Add((int)id!,$"人员撞期 {issue.S("owner")} {issue.S("start")} – {issue.S("end")}");
        foreach(var wait in r.Arr("wait"))Add(Selected,"等待 "+string.Join(" ",wait!.AsArray()));
        ReportRows("开工条件、人员负荷与依赖",Tasks,t=>string.Join(" · ",notes[t.I("id")]));
    }
    void Baseline() { var name = Ask("设置基线", "名称", DateTime.Now.ToString("yyyy-MM-dd") + " 评审稿", "现有基线将保留在历史版本中。"); if (name != null) Change("设置基线", Edit("baseline", null, "set", name)); }
    void Snapshot()
    {
        if(ReadOnlyMode||Trial||!Commit()||FilePath==""){Status("请先保存项目或结束试排");return;}
        var name=Ask("命名当前版本","名称");
        if(!string.IsNullOrWhiteSpace(name))Engine.Send("snapshot",new O{["file"]=FilePath,["name"]=name,["revision"]=Revision});
    }
    void TaskTool(string name)
    {
        if (SelectedIDs.Count == 0 || !Commit() || ReadOnlyMode || SelectedIDs.Any(PhaseLocked)) return;
        int by = 0; if (name == "adjust" && !int.TryParse(Ask("调整选中任务工期", "增减天数", "1"), out by)) return;
        var ids = Tasks.Where(t => SelectedIDs.Contains(t.I("id"))).Select(t => t.I("id")).ToArray();
        var preview = Engine.Send("taskTool", new O { ["plan"] = Plan.Copy(), ["command"] = name, ["ids"] = JsonSerializer.SerializeToNode(ids), ["by"] = by });
        if(name=="duplicate" && preview.Arr("detached").Count>0 &&
           !Confirm("副本将解除组外前置关系，继续复制？\n"+string.Join("\n",preview.Arr("detached").Select(x=>x!.ToString()))))return;
        Record(Execute(new O { ["plan"] = preview.Obj("plan").Copy() }, "批量更新任务"), "已更新任务");
    }
    void CellHistory()
    {
        if (ReadOnlyMode||!Commit()||Selected == 0 || FilePath == ""||PhaseLocked(Selected)) return;
        var source=State;var revision=Revision;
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
        if(!ConfirmRestore(candidate))return;
        if(source!=State||revision!=Revision||!Trial&&!MatchesDisk())throw new IOException("项目已有变化，请重新预览。");
        Adopt(candidate,"恢复单元格");
    }
    Action? previousView;
    internal void Present()
    {
        if(!Commit()||KeepCardEdit())return;
        Board.AxisFocused=false;Board.ClearMarks();
        if(!ReadOnlyMode){
            previousView=CaptureView();
            if(ShowingKanban){
                ReportIds=CardsFiltered?cardVisible.ToHashSet():null;reportTitle=$"工作台范围 {cardVisible.Count} 项";
                ShowSearch=HideDone=false;Filter=Query="";Folded=[];Collapsed=[];
            }
            ReadOnlyMode=true;Refresh();
        }else{
            ReadOnlyMode=false;
            if(previousView!=null)previousView();else Refresh();
            previousView=null;
        }
        FocusContent();
    }
    public IEnumerable<(string, Action)> Commands() => [("项目设置与平移", Project), ("工作日历", CalendarSettings), ("任务详情与承诺日", Details), ("新建子任务", () => StartInsert("parent")), ("列与排版", Columns), ("隐藏已完成", HideCompleted), ("查找任务", Find), ("倒推排期", Backwards), ("分析人员负荷与撞期", Insights), ("分析关键路径", CriticalList), ("分析版本历史", History), ("设置基线", Baseline), ("分析基线差异", Variance), ("预演工期影响", Impact), ("开始试排", BeginTrial), ("标注", Captions), ("里程碑一览", Milestones), ("周会变化", Weekly), ("导出 Excel", () => Export("xlsx")), ("导出 PDF", () => Export("pdf")), ("同步到飞书", Cloud), ("演示模式", Present), ("另存副本", () => Save(true)), ("回填 Excel", MergeExcel), ("追加导入", () => Shell.Import(null, this)), ("审阅 AI 建议", Review),("保存交付版",IssueEdition),("向下填充 Ctrl+D",FillDown),("项目字段与状态",Columns),("任务模板",ReuseMenu),("编辑前置和后置任务",()=>RelationsPanel(Selected)),("复制选区图片",CopyImage),("查看最近回放",()=>ShowReplay())];
    internal string Unavailable(string label){
        bool Match(params string[] keys)=>keys.Any(label.Contains);
        if(ShowingKanban&&Match("向下填充","添加子任务","选区图片","列与排版","隐藏已完成","编辑前置和后置任务","甘特 › 标注",
            "折叠全部层级","展开全部层级","聚焦时间轴","任务 › 层级","编入新阶段","移出一级阶段"))return "请先切到表格或瀑布";
        if(ReadOnlyMode&&!Match("演示模式","查找任务","关键路径","历史","里程碑","外观","最近项目","打开项目","负荷","交付日变化"))return "请先退出只读演示";
        if(Selected==0&&Match("填充","调整工期","详情与承诺日","子任务","缩进","预演","前置","选区图片","模板","编入新阶段","移出一级阶段"))return "请先选择任务";
        if(Task?["phaseSummary"]!=null&&Match("填充","调整工期","等待原因","设置任务排期","预演修改","编辑前置","单元格历史","复制选区和可修改范围","AI 建议","AI 修改建议"))return "阶段只显示汇总，请选择子任务";
        if(SelectedIDs.Count==0&&Match("复制选区和可修改范围","AI 建议","AI 修改建议"))return "请先选择授权任务";
        if(SelectedIDs.Count!=1&&Match("等待原因","设置任务排期","预演修改","单元格历史"))return "请选择一项任务";
        if(Plan["baseline"]==null&&Match("对比基线","基线差异","隐藏基线","清除当前基线"))return "请先设置基线";
        if(Trial&&Match("同步","交付版","另存","开始试排","周会","命名版本","回放区间"))return "请先结束试排";
        if(FilePath==""&&Match("版本历史","历史版本","交付日变化","周会","单元格历史","命名版本","回放区间"))return "请先保存项目";
        return "";
    }
    internal IEnumerable<(string,Action)> AnalysisCommands(){
        foreach(var c in AnalysisItems())yield return ("分析 › "+(c.group==""?"":c.group+" › ")+c.label,c.run);
        yield return ("插入 › 新增阶段",NewPhase);
        yield return ("插入 › 新增里程碑",()=>NewTask(true));
        yield return ("插入 › 新增并填写任务详情",()=>NewTask(false));
        yield return ("任务 › 将所选任务编入新阶段",AddPhase);
        yield return ("任务 › 移出一级阶段",()=>PhaseGroup(null));
        yield return ("导出 › 对外分享 PDF · 预览",()=>Export("pdf",false,true));
        yield return ("导出 › 对外分享 Excel",()=>Export("xlsx",false,true));
        yield return ("任务 › 层级 › 降级 · 缩进    Alt+→",()=>Move("indent"));
        yield return ("任务 › 层级 › 升级 · 减少缩进    Alt+←",()=>Move("outdent"));
        yield return ("项目 › 工作日历 · 调休",CalendarSettings);
        yield return ("任务 › 复制选区图片 · 截图",CopyImage);
        yield return ("协作 › 飞书同步 · 云同步",()=>Sync(false));
        if(!ReadOnlyMode&&!Trial&&State["cardLanes"]!=null){
            yield return ("视图 › 瀑布 · 表格 + 甘特图    Ctrl+1",()=>SwitchView("gantt"));
            yield return ("视图 › 甘特图 · 只看时间轴",()=>SwitchView("timeline"));
            yield return ("视图 › 更多视图",ChoosePair);
            yield return ("视图 › 更多视图 › 新建组合",()=>EditPair());
            yield return ("视图 › 恢复默认顶栏",ResetViewBar);
            foreach(var item in SavedPairs())yield return ("视图 › 更多视图 › "+item.Title,()=>SwitchView("pair",item));
        }
        yield return ("甘特图 › 聚焦时间轴 · 方向键平移    Ctrl+Alt+G",FocusTimeline);
        yield return ("协作 › 打开已绑定表",OpenBoundTable);
        yield return ("筛选 › 只看今天可开工",TodayReady);
        yield return ("筛选 › 清除筛选",()=>{if(ShowingKanban)ClearCardFilters();else ClearFilters();});
        yield return ("筛选 › 折叠全部层级",()=>Board.Depth(0));
        yield return ("筛选 › 展开全部层级",Board.ExpandAll);
    }
    public bool KeyPress(Key key, bool ctrl, bool shift, bool alt, Action<string>? copyCardText=null)
    {
        if(Waiting)return true;
        if(ctrl&&shift&&!alt&&workspaceFilter!=null){
            if(key==Key.F){FilterWorkspace();return true;}
            if(key==Key.A){WorkspaceAI();return true;}
        }
        if(ShowingKanban){
            if(!ctrl&&!alt&&key==Key.Escape && pairGrids.Any(grid=>grid.CancelDrag()))return true;
            if(ctrl&&alt&&key==Key.R){BeginTrial();return true;}
            if(ctrl&&alt&&pairGrids.FirstOrDefault(g=>g.Pane=="timeline") is {} axis){
                switch(key){
                    case Key.G: FocusTimeline();return true;
                    case Key.T: axis.Locate(DateTime.Today);return true;
                    case Key.D9: axis.ZoomSelection();return true;
                    case Key.D0: axis.TimeZoom=1;axis.Pan=0;axis.InvalidateVisual();return true;
                    case Key.OemPlus: case Key.Add: axis.ZoomBy(1.15,true);return true;
                    case Key.OemMinus: case Key.Subtract: axis.ZoomBy(1/1.15,true);return true;
                }
            }
            if(!ctrl&&!alt&&pairGrids.FirstOrDefault(g=>g.IsKeyboardFocusWithin) is {} pane){
                if(pane.PanKey(key,shift))return true;
                if(key is Key.Up or Key.Down){pane.Navigate(0,key==Key.Down?1:-1,shift);return true;}
                if(key is Key.Right or Key.Left){
                    int direction=key==Key.Right?1:-1;
                    if(pane.Pane=="table")pane.Navigate(direction,0);
                    else pane.HorizontalWheel(new Point(15,15),direction*120);
                    return true;
                }
                if(Task!=null&&key is Key.Enter or Key.Space){EditCard(Task);return true;}
                if(Task!=null&&(key==Key.F2||key==Key.Tab&&!shift)){
                    var cell=pane.Cell(Selected,Col);
                    PairCell(pane,Selected,key==Key.F2?"title":"owner",new Point(cell.X,cell.Bottom),false);
                    return true;
                }
            }
            if(ctrl && key==Key.Enter){QuickAddCard();return true;}
            if(ctrl && key==Key.A){SelectCards(true);return true;}
            if(ctrl&&!alt&&!shift&&key==Key.C){
                if(Typing||Keyboard.FocusedElement is TextBox)return false;
                CopyCardTitles(copyCardText??Clipboard.SetText);return true;
            }
            if(ctrl && !alt && key==Key.V){PasteCards(Clipboard.GetDataObject());return true;}
            if(!ctrl && key==Key.Escape){SelectCards(false);return true;}
            if(!ctrl&&!alt&&Task!=null&&(key==Key.F2||key==Key.Tab&&!shift&&cardContent.IsKeyboardFocusWithin)){
                EditFocusedCard(key==Key.Tab?"owner":"title");return true;
            }
            if(!ctrl && key==Key.Delete && Task!=null){Delete();return true;}
            if(ctrl && key is Key.D1 or Key.D2){ShowCards(false,key==Key.D1?"gantt":"table");return true;}
            if(!ctrl || alt || key is not (Key.S or Key.Z or Key.Y or Key.F))return false;
        }
        if(ReadOnlyMode&&ctrl&&key==Key.Z){Board.UndoMark();return true;}
        if(!ctrl&&!alt&&Board.PanKey(key,shift))return true;
        if(!ctrl&&!alt&&key==Key.Tab&&Board.IsKeyboardFocused){Board.MoveFocus(new TraversalRequest(shift?FocusNavigationDirection.Previous:FocusNavigationDirection.Next));return true;}
        if (ctrl && alt)
        {
            switch (key)
            {
                case Key.G: FocusTimeline(); break;
                case Key.B: ClearBaseline(); break;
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
                    Board.ClearPick();SelectedIDs = Board.EditableIds().ToHashSet();
                    if (!SelectedIDs.Contains(Selected)) Selected = SelectedIDs.FirstOrDefault();
                    rangeAnchor = Selected; Board.InvalidateVisual(); Status(); break;
                case Key.C: CopyCells(); break;
                case Key.V: Paste(); break;
                case Key.B: if (shift) Variance(); else Toggle("baseline"); break;
                case Key.D3: Toggle("critical"); break;
                case Key.D1: SwitchView("gantt");break;
                case Key.D2: SwitchView("table");break;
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
                case Key.Enter: if(Board.EditPicked()) break; if(Task?["phaseSummary"]!=null)Board.ToggleChildren(Selected);else if (Selected == 0) StartInsert(); else if(Col=="owner") OptionsFor(Selected,Col); else BeginEdit(Selected, Col); break;
                case Key.F2: if(Selected==0)StartInsert();else BeginEdit(Selected,Col,Col is "start" or "end" or "actual"? Raw(Task!,Col):null);break;
                case Key.Insert: StartInsert("before"); break;
                case Key.Delete: Delete(); break;
                case Key.Escape: if (!Board.CancelDrag() && !Board.ClearPick() && !CloseShift()) { if (ReadOnlyMode) Present(); else ClearFilters(); } break;
                case Key.Space: Board.Trace(true); break;
                default: return false;
            }
        }
        return true;
    }
}
