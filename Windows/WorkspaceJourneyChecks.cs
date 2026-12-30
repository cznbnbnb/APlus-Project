using System.Windows.Automation;

namespace APlus;

sealed partial class Editor
{
    internal static void CheckViewOrder(Action<bool,string> pass)
    {
        var defaults=new List<string>{"list","board","table","free","chart","timeline","calendar"};
        var hidden=PlaceView(defaults,"timeline",null);
        pass(!hidden.Contains("timeline")&&defaults.Count==7,"Hide pure Gantt without deleting waterfall or mutating the starting list");
        pass(PlaceView(hidden,"timeline",5).SequenceEqual(defaults),"Return Gantt to the gap next to waterfall");
        pass(PlaceView(defaults,"list",7).Last()=="list"&&PlaceView(defaults,"calendar",0).First()=="calendar","Move in both directions");
        pass(PlaceView(defaults,"table",3).SequenceEqual(defaults),"Dropping immediately after itself makes no change");
        pass(PlaceView([],"calendar",0).Single()=="calendar","Restore from an empty toolbar");
        foreach(double width in new[]{876,966,1030,1190,1306,1410,1600,2100}){
            double slot=width<1030?47:width<1410?51:76;
            pass(VisibleViewCount(Enumerable.Repeat(slot,7),width,slot)==7,"Seven stable default slots at "+width);
            var custom=Enumerable.Repeat(width<1410?92d:126d,50);
            int count=VisibleViewCount(custom,width,slot);
            pass(count>0&&count<50,"Personal combinations have a reachable overflow at "+width);
        }
    }
    internal void CheckViewShelf(Action<bool,string> pass){
        string initial=CurrentView,revision=Revision;
        var original=Views;
        var timeline=defaultViews.Single(item=>item.Key=="timeline");
        OpenLink(timeline);
        pass(CurrentView=="timeline"&&TimelineOnly&&pairTool!=null,"Pure Gantt directly available, with More views");
        PlaceView(timeline,null);
        pass(CurrentView=="timeline"&&!Views.Pinned.Contains("timeline")&&visibleModes.All(v=>v.link!=timeline),
            "Hiding the active view never switches documents or modes");
        PlaceView(timeline,0);
        pass(visibleModes[0].link.Key=="timeline","Move the hidden view to the front");
        var sample=new ViewPair(Guid.NewGuid(),"board","calendar",true,.43,"组合操作验收");
        KeepPair(sample);PlaceView(new ViewLink(sample.Shortcut,sample.Title,"",sample),0);
        pass(LoadViews().Pinned.First()==sample.Shortcut,"CLI and WPF read the same saved order");
        KeepPair(sample with{Name="改名后保留位置"});
        pass(LoadViews().Pairs.Any(p=>p.Id==sample.Id&&p.Title=="改名后保留位置")&&Views.Pinned.First()==sample.Shortcut,
            "Renaming a pinned combination retains its stable ID");
        ResetViewBar();
        pass(SavedPairs().Any(v=>v.Id==sample.Id)&&Views.Pinned.Contains("timeline"),"Reset preserves personal pairs");
        StoreViews(original);RebuildViewButtons();
        SwitchView(initial);
        pass(Revision==revision,"Moving shortcuts does not save the plan");
    }
    internal void CheckPairStack(Action<bool,string> pass){
        SelectTask(1);
        var grid=pairGrids.Single();
        PairText(grid,"标题首字");
        pass(cardDirty?.Invoke()==true&&cardAnchor==grid,"Typing directly into a pair retains the initial text and uses the visible table");
        CloseCardPanel(false);
        pass(ApplyFreeLayout("stack",[1,2,3],"叠放 3 张"),"Create a stack inside the pair");
        Shell.Dispatcher.Invoke(()=>{},DispatcherPriority.Background);
        Shell.UpdateLayout();
        pairGrids.Single().Navigate(0,1);
        pass(Selected==2&&IsFreeFace(2)&&!IsFreeFace(1),"Table navigation brings the same card to the front");
        SelectTask(3,toggle:true);
        RenderCards();
        pass(SelectedIDs.SetEquals([2,3])&&IsFreeFace(3),"Keep table multi-selection when the canvas reflows");
        SelectCards(true);
        pass(SelectedIDs.Count==7,"Select all inside the table includes covered cards once");
        Undo();
    }
    internal void SimulateYesterday(){
        cardDay=DateTime.Today.AddDays(-1);
        cardWeek=Monday(cardDay);
    }
    internal bool ShowingToday=>cardDay==DateTime.Today&&cardWeek==Monday(cardDay);
    internal void ApplySavedConditions(params O[] rules){
        cardQuery=new O{["rules"]=new A(rules)};
        Chrome();
    }
}

static partial class Checks
{
    static void ScopeJourneys(Shell shell,string dir,Action<bool,string> pass)
    {
        var previous=shell.Current;
        string path=Path.Combine(dir,"Card-scope.aproj");
        File.Copy(Path.Combine(BaseDir,"Examples","Agile.aproj"),path,true);
        var d=shell.OpenProject(path);
        void Flush(){
            shell.Dispatcher.Invoke(()=>{},DispatcherPriority.Background);
            shell.UpdateLayout();
        }
        Flush();
        bool Selected(int id)=>d.Selected==id&&d.SelectedIDs.SetEquals([id]);
        TextBox Search()=>Visuals<TextBox>(d).Single(t=>AutomationProperties.GetName(t)=="搜索卡片");
        foreach(string source in new[]{"hide completed","query","report"}){
            d.SelectTask(1);Click(shell,"表格");
            if(source=="hide completed")d.ToggleDone();
            else if(source=="query"){d.Query="#1";d.Refresh();}
            else d.OnlyRows("报告范围",[1,2]);
            Flush();Click(shell,"瀑布");
            pass(!d.Board.VisibleIds().Contains(6),"Table to Gantt keeps the narrower "+source);
            Click(shell,"看板");Click(shell,"清除筛选");
            Click(shell,"#6 负责人");Click(shell,"周航");Click(shell,"回到瀑布");
            pass(Selected(6)&&d.Board.VisibleIds().Count()==7&&d.Items[6].S("owner")=="周航"&&d.Items[1].S("owner")=="林然",
                "Clearing "+source+" on cards keeps the edited completed task selected on return");
            d.Undo();Flush();Click(shell,"看板");
        }
        var revision=d.Revision;
        foreach(string search in new[]{"#2","#200"}){
            int[] matches=search=="#2"?[2]:[];
            Search().Text="第二轮试用";Flush();
            Click(shell,"表格");Click(shell,"瀑布");
            d.Query=search;d.Refresh();Flush();
            Click(shell,"看板");Search().Clear();Flush();
            d.KeyPress(Key.A,true,false,false);
            pass(d.SelectedIDs.SetEquals(matches),"Clearing only the text keeps the narrower table scope for "+search);
            Click(shell,"回到瀑布");d.KeyPress(Key.A,true,false,false);
            pass(d.Board.VisibleIds().SequenceEqual(matches)&&d.SelectedIDs.SetEquals(matches)&&d.Revision==revision,
                "Gantt never broadens a retained card range, including no matches: "+search);
            Click(shell,"看板");Click(shell,"清除筛选");
        }
        d.SelectTask(1);Search().Text="第二轮试用";Flush();
        Click(shell,"表格");Click(shell,"瀑布");d.SelectTask(2);
        d.BeginTrial();Flush();Click(shell,"放弃试排");
        pass(Selected(2)&&d.CurrentView=="gantt"&&d.Board.VisibleIds().SequenceEqual([1,2,3])&&d.Revision==revision,
            "Cancel trial from a card range without reverting a newer Gantt selection");
        Click(shell,"表格");Click(shell,"工作台范围 3 项 · 清除");
        pass(Selected(2)&&d.Board.VisibleIds().Count()==7,"Clearing a card range retains the most recent table selection");
        Click(shell,"看板");d.SelectTask(1);Click(shell,"表格");d.SelectTask(2);
        d.Save();shell.CloseDoc(d);d=shell.OpenProject(path);Flush();
        pass(Selected(2)&&d.ShowingKanban&&d.Revision==revision,"Closing from a temporary table range remembers the newer selection");
        Click(shell,"表格");
        d.SelectTask(2);d.Move("indent");
        pass(d.Items[2].I("parentId")==1&&d.Change("独立折叠组",
            Edit("add",null,"title","保持收起","phase","第三轮试用"),Edit("add",null,"title","子任务","parent","8")),
            "Prepare a selected child and a separate collapsed group");
        d.Collapsed=["1-0","8-0"];d.Folded=[1,8];d.Refresh();Flush();
        pass(!d.Board.VisibleIds().Contains(2),"The first collapsed stage hides its child");
        Click(shell,"看板");d.SelectTask(2);d.SelectTask(4,toggle:true);
        revision=d.Revision;Click(shell,"瀑布");
        pass(d.Selected==4&&d.SelectedIDs.SetEquals([2,4])&&d.Board.VisibleIds().Contains(2)
            &&d.Folded.SetEquals([8])&&d.Collapsed.SetEquals(["8-0"])&&d.Revision==revision,
            "Open just the ancestors of both selected cards and leave unrelated groups folded");
        d.Collapsed=["1-0","8-0"];d.Folded=[1,8];d.Refresh();Flush();
        Click(shell,"看板");d.SelectTask(2);d.SelectTask(4,toggle:true);
        d.Save();shell.CloseDoc(d);d=shell.OpenProject(path);Flush();
        pass(d.Selected==4&&d.SelectedIDs.SetEquals([2,4])&&d.Folded.SetEquals([8])&&d.Collapsed.SetEquals(["8-0"]),
            "Closing directly on cards keeps the latest multi-selection and unrelated folds on reopen");
        shell.CloseDoc(d);shell.Select(previous);
        PairJourneys(shell,dir,pass);
    }

    static void PairJourneys(Shell shell,string dir,Action<bool,string> pass)
    {
        var previous=shell.Current;
        string path=Path.Combine(dir,"Pair-journeys.aproj");
        File.Copy(Path.Combine(BaseDir,"Examples","Agile.aproj"),path,true);
        var d=shell.OpenProject(path);
        void Flush(){
            shell.Dispatcher.Invoke(()=>{},DispatcherPriority.Background);
            shell.UpdateLayout();
        }
        Flush();
        var revision=d.Revision;
        var bytes=File.ReadAllBytes(path);
        Editor.CheckViewOrder(pass);
        d.CheckViewShelf(pass);Flush();
        var parts=new[]{"list","board","table","free","timeline","calendar"};
        int cases=0;
        foreach(var first in parts){
            foreach(var second in parts.Where(p=>p!=first)){
                foreach(bool stacked in new[]{false,true}){
                    var layout=new Editor.ViewPair(Guid.NewGuid(),first,second,stacked,.42);
                    d.SwitchView("pair",layout);Flush();
                    var divider=Visuals<GridSplitter>(d).Single(v=>AutomationProperties.GetName(v)=="调整组合视图比例");
                    var panes=Visuals<DockPanel>(d).Where(v=>AutomationProperties.GetName(v).EndsWith("窗格")).ToArray();
                    if(d.CurrentView!="pair"||!divider.IsVisible||panes.Length!=2||panes.Any(p=>p.ActualWidth<200||p.ActualHeight<90))
                        throw new Exception("Unusable pair "+layout.Description);
                    var delta=panes[1].TranslatePoint(new Point(),d)-panes[0].TranslatePoint(new Point(),d);
                    if(stacked?delta.Y<=0||delta.X!=0:delta.X<=0||delta.Y!=0)
                        throw new Exception("Wrong axis "+layout.Description);
                    foreach(var grid in Visuals<Board>(d))
                        if(grid.VisibleIds().Count()!=7)throw new Exception("Wrong pair rows "+layout.Description);
                    cases++;
                }
            }
        }
        pass(cases==60&&revision==d.Revision&&File.ReadAllBytes(path).SequenceEqual(bytes),
            "All 60 two-pane layouts preserve the project including its revision");
        var review=new Editor.ViewPair(Guid.NewGuid(),"board","table",true,.5,"协同复核");
        d.SwitchView("pair",review);Flush();
        Board Grid()=>Visuals<Board>(d).Single(g=>g.Pane=="table");
        TextBox Search()=>Visuals<TextBox>(d).Single(t=>AutomationProperties.GetName(t)=="搜索卡片");
        d.SelectTask(2);
        Search().Text="#1";Flush();
        pass(Grid().VisibleIds().SequenceEqual([1])&&!d.SelectedIDs.Contains(2),"Paired filter removes hidden selected rows from both views");
        Search().Text="#1234";Flush();
        pass(!Grid().VisibleIds().Any()&&d.SelectedIDs.Count==0,"An empty result stays empty inside a pair");
        Search().Clear();Flush();
        d.SelectTask(1);
        Click(shell,"单独打开表格");
        pass(d.CurrentView=="table"&&d.Selected==1,"Expand the table with the same task selected");
        Click(shell,"回到组合");
        pass(d.CurrentView=="pair"&&Grid().VisibleIds().Count()==7,"Return from the table to the active pair");
        d.SwitchView("timeline");Flush();
        pass(d.TimelineOnly&&d.CurrentView=="timeline","A full-width Gantt is separate from the waterfall button");
        Click(shell,"回到组合");
        string oldTitle=d.Items[1].S("title");
        pass(d.Change("组合中改标题",Edit("update",1,"title","两处都能看到的新标题")),"Edit one task in the pair");
        Flush();
        bool BoardHas(string title)=>Visuals<ListBox>(d).Any(l=>l.Items.OfType<O>().Any(t=>t.I("id")==1&&t.S("title")==title));
        pass(BoardHas("两处都能看到的新标题")&&Grid().VisibleIds().Contains(1),"A single edit updates table and cards");
        d.Undo();Flush();
        pass(BoardHas(oldTitle)&&d.Items[1].S("title")==oldTitle&&d.CurrentView=="pair","Undo once restores the whole pair");
        d.BeginTrial();Flush();Click(shell,"放弃试排");
        pass(d.CurrentView=="pair"&&Grid().VisibleIds().Count()==7,"Cancel trial returns to the pair");
        Click(shell,"瀑布");
        pass(d.CurrentView=="gantt"&&!d.TimelineOnly,"Waterfall reopens the single linked grid");
        d.SwitchView("pair",new Editor.ViewPair(Guid.NewGuid(),"table","free",false,.5));Flush();
        d.CheckPairStack(pass);Flush();
        pass(d.CurrentView=="pair"&&Grid().VisibleIds().Count()==7,"Undo stack keeps both views");
        shell.CloseDoc(d);shell.Select(previous);
    }

    // Run inside the existing hidden test shell. Use an in-memory DataObject
    // for both text and task packages, never the user's Windows clipboard.
    static void WorkspaceJourneys(Shell shell,Action<bool,string> pass)
    {
        var previous=shell.Current;
        void Flush(){
            shell.Dispatcher.Invoke(()=>{},DispatcherPriority.Background);
            shell.UpdateLayout();
        }
        static void KeyOn(UIElement target,Key key){
            target.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice,PresentationSource.FromVisual(target),Environment.TickCount,key){
                RoutedEvent=Keyboard.PreviewKeyDownEvent});
        }
        shell.New(projectType:"agile");Flush();
        var d=shell.Current!;
        string Name(DependencyObject element)=>AutomationProperties.GetName(element);
        TextBox Field(string key)=>Visuals<TextBox>(d).Single(t=>Name(t)==key);
        ActionButton Button(string label)=>Visuals<ActionButton>(d).Single(b=>Name(b)==label);
        int[] Ordered()=>Visuals<ListBox>(d).Single().Items.Cast<O>().Select(row=>row.I("id")).ToArray();
        int[] Selected()=>d.SelectedIDs.Order().ToArray();
        void All(){d.KeyPress(Key.A,true,false,false);Flush();}
        int History()=>Engine.Send("history",new O{["file"]=d.FilePath}).Arr("versions").Count;
        var week=DateTime.Today.AddDays(-(((int)DateTime.Today.DayOfWeek+6)%7));
        pass(d.Change("测试三项任务",
            Edit("add",null,"title","核对外壳","phase","试用","due",week.AddDays(45).Iso(),"priority","高"),
            Edit("add",null,"title","核对按键","phase","试用","owner","王明华","duration","4","due",week.AddDays(43).Iso(),"priority","高"))
            &&d.Change("添加后续任务",Edit("add",null,"title","验证交接","phase","交付","owner","王明","pred","2FS+2","due",week.AddDays(44).Iso())),
            "Seed isolated agenda with a dependency, overlapping names and nonchronological dates");
        Flush();
        string path=d.FilePath;
        O DiskTask(int id)=>JsonNode.Parse(File.ReadAllText(path))!.List("tasks").Single(t=>t.I("id")==id);
        Click(shell,"#1 负责人");
        Field("搜索或添加负责人").Text="王明";KeyOn(Field("搜索或添加负责人"),Key.Enter);Flush();
        pass(DiskTask(1).S("owner")=="王明","Enter chooses the exact name over a recommended longer name");
        d.Undo();Flush();
        Click(shell,"#1 负责人");Field("搜索或添加负责人").Text="王明";Click(shell,"王明华");
        pass(DiskTask(1).S("owner")=="王明华","An explicit choice overrides the default exact match");
        d.Undo();Flush();

        Click(shell,"#1 备注");Field("备注").Text="输入后转详情";
        Inspect(()=>Click(shell,"详情"),w=>{
            pass(Visuals<TextBox>(w).Single(box=>Name(box)=="备注").Text=="输入后转详情","Details carries the open quick note");
            Click(w,"保存");
        });
        pass(DiskTask(1).S("note")=="输入后转详情","Details saves the text typed in the quick editor");
        Click(shell,"#1 备注");var note=Field("备注");note.Text="在原位置继续写";
        d.SimulateYesterday();d.CheckCardDay(DateTime.Today);
        var wheel=new MouseWheelEventArgs(Mouse.PrimaryDevice,Environment.TickCount,-120){RoutedEvent=Mouse.PreviewMouseWheelEvent};
        shell.RaiseEvent(wheel);
        pass(d.EditingCard&&!d.ShowingToday&&note.Text=="在原位置继续写"&&DiskTask(1).S("note")=="输入后转详情",
            "An outside wheel event and date rollover preserve uncommitted text");
        d.KeyPress(Key.S,true,false,false);Flush();d.CheckCardDay(DateTime.Today);Flush();
        pass(d.ShowingToday&&!d.EditingCard&&DiskTask(1).S("note")=="在原位置继续写","Ctrl+S commits the open field before refreshing for today");
        var beforeProgress=d.Revision;
        Click(shell,"#1 进度");
        foreach(var malformed in new[]{"10%0","10%%","100%%","％"}){
            Field("进度百分比").Text=malformed;d.SaveCardInput();Flush();
            pass(d.EditingCard&&d.Revision==beforeProgress&&Field("进度百分比").Text==malformed,
                "Quick progress rejects malformed input without rewriting it: "+malformed);
        }
        Field("进度百分比").Text="10%%";
        Inspect(()=>Click(shell,"详情"),w=>{
            var box=Visuals<TextBox>(w).Single(t=>Name(t)=="进度");
            var status=Visuals<ComboBox>(w).Single(t=>Name(t)=="状态");
            Click(w,"保存");
            pass(w.IsVisible&&d.Revision==beforeProgress&&box.Text=="10%%","Details cannot silently remove a second percent sign");
            box.Text="50％";status.SelectedItem="进行中";
            pass(box.Text=="50％"&&status.SelectedItem?.ToString()=="进行中","Changing status retains the typed percentage");
            Click(w,"保存");
        });
        pass(DiskTask(1).I("progress")==50,"Details writes 50 percent to the task");
        d.Undo();Flush();
        Inspect(()=>Click(shell,"#1 任务详情"),w=>{
            Visuals<ComboBox>(w).Single(t=>Name(t)=="状态").SelectedItem="进行中";
            Visuals<TextBox>(w).Single(t=>Name(t)=="进度").Text="50";
            Click(w,"保存");
        });
        pass(DiskTask(1).I("progress")==50,"Setting the status first produces the same progress");
        d.Undo();Flush();

        d.QuickAddCard(target:"已完成");Flush();Field("新卡片标题").Text="先搁置";
        KeyOn(Field("新卡片标题"),Key.Escape);
        var text=new DataObject();text.SetText("新贴入的任务");d.PasteCards(text);Flush();
        Click(shell,"确认粘贴");
        pass(d.Tasks.Last().S("lane")=="未开始"&&d.Tasks.Last().S("title")=="新贴入的任务",
            "Plain text paste cannot inherit an abandoned completed-lane draft");
        d.Present();Flush();
        pass(d.ReadOnlyMode&&d.Board.VisibleIds().SequenceEqual(d.Tasks.Select(t=>t.I("id"))),
            "Presentation rebuilds visible rows immediately after an addition");
        d.Present();d.Undo();Flush();
        d.Present();Flush();
        pass(d.Board.VisibleIds().SequenceEqual([1,2,3]),"Presentation discards stale row IDs after a removal");
        d.Present();Flush();

        var revision=d.Revision;int versions=History();var initial=File.ReadAllBytes(path);
        Click(shell,"#3 看前置");
        pass(d.Selected==3&&d.Revision==revision&&Visuals<TextBlock>(d).Any(t=>t.Text.StartsWith("前置 #2")),
            "The card's prerequisite action opens its blocker in place without starting the successor");
        Click(shell,"关闭卡片编辑");
        Click(shell,"#3 进度");
        pass(Visuals<TextBlock>(d).Any(t=>t.Text.Contains("需要多等")&&t.Text.Contains("核实间隔")),
            "Progress exposes the lag advisory without guessing actual dates");
        Field("进度百分比").Text="100";d.SaveCardInput();Flush();
        pass(d.KeepCardEdit()&&Button("查看前置 #2").IsVisible&&d.Revision==revision,
            "A blocked keyboard edit preserves input and offers a path to the predecessor");
        Click(shell,"查看前置 #2");
        pass(d.Selected==3&&d.Revision==revision&&Visuals<TextBlock>(d).Any(t=>t.Text.StartsWith("前置 #2")),
            "Jump straight from rejected input to prerequisite status without changing the selection");
        Click(shell,"已完成");
        pass(d.Selected==3&&DiskTask(2).I("progress")==100&&DiskTask(3).I("progress")==0,
            "Resolving a blocker saves only the prerequisite, never the rejected child progress");
        d.Undo();Flush();
        revision=d.Revision;versions=History();initial=File.ReadAllBytes(path);
        d.SelectTask(3);
        pass(!d.ProgressAllowed(d.Items[3],"进行中")&&!d.ProgressAllowed(d.Items[3],"已完成")&&
            !d.CommitCard(d.Items[3],"已完成")&&d.Items[3].I("progress")==0&&d.Revision==revision,
            "Drag feedback and direct completion agree on the blocked FS successor");
        Click(shell,"查看前置 #2");
        pass(d.Selected==3&&d.EditingCard&&d.ShowingKanban,"The blocked transition shows its predecessor without modifying the task");
        Click(shell,"关闭卡片编辑");

        double width=shell.Width;
        shell.Width=shell.MinWidth;Flush();
        string[] names=["清单","看板","表格","自由板","瀑布","甘特图","日历","更多视图","撤销   Ctrl+Z","重做   Ctrl+Y","搜索任务   Ctrl+F","筛选","AI ﹀"];
        double TitleX()=>Visuals<TextBlock>(d).Single(t=>Name(t)=="当前项目名称").TranslatePoint(new Point(),shell).X;
        Point[] Origins()=>names.Select(label=>Button(label).TranslatePoint(new Point(),shell)).ToArray();
        Point[] Captions()=>names.Take(7).Select(label=>((StackPanel)Button(label).Child).Children[1].TranslatePoint(new Point(),shell)).ToArray();
        var titleOrigin=TitleX();
        var positions=Origins();
        var captions=Captions();
        Click(shell,"清单");
        Field("搜索卡片").Text="核对";
        pass(d.KeyPress(Key.F,true,true,false)&&d.EditingCard,"Ctrl+Shift+F opens the card filter without changing the search");
        Flush();
        Visuals<CheckBox>(d).Single(b=>b.Tag as string=="high").IsChecked=true;Click(shell,"应用筛选");
        All();
        void ValidateViews(){
            if(Math.Abs(TitleX()-titleOrigin)>2)throw new Exception("Project title moved with the return label");
            var slot=Button("清单").RenderSize;
            var current=Captions();
            for(int i=0;i<names.Length;i++){
                var b=Button(names[i]);var origin=b.TranslatePoint(new Point(),shell);
                if(!b.IsVisible||b.ToolTip==null||b.ActualWidth<30||origin.X+b.ActualWidth>shell.ActualWidth||(origin-positions[i]).Length>1)
                    throw new Exception("View navigation moved or clipped: "+names[i]);
                if(i<captions.Length&&(Math.Abs(b.ActualWidth-slot.Width)>1||Math.Abs(b.ActualHeight-slot.Height)>1||
                    (current[i]-captions[i]).Length>1||((TextBlock)((StackPanel)b.Child).Children[1]).FontWeight!=FontWeights.Normal))
                    throw new Exception("View size, weight or caption changed: "+names[i]);
            }
        }
        Click(shell,"去瀑布");ValidateViews();
        pass(d.CurrentView=="gantt"&&d.Board.VisibleIds().SequenceEqual([1,2])&&Selected().SequenceEqual([1,2]),
            "Two combined filters and a multi-selection carry into Gantt without renumbering");
        var suggestion=new A(new O{["op"]="update",["id"]=1,["priority"]="中"}).ToJsonString();
        var scope=new O{["ids"]=new A(1),["columns"]=new A("priority")};
        Inspect(()=>d.WithWorkspaceScope([1],()=>d.ReviewGroups(scope,suggestion)),w=>Click(w,"取消"));
        pass(d.CurrentView=="gantt"&&d.Board.VisibleIds().SequenceEqual([1,2])&&Selected().SequenceEqual([1,2])&&d.Revision==revision,
            "Cancel a scoped AI preview without leaving the original Gantt result or selection");
        d.Board.Zoom=1.23;d.Board.TimeZoom=1.75;
        Click(shell,"表格");ValidateViews();
        d.Board.Zoom=.9;
        Click(shell,"回到清单");ValidateViews();
        pass(Field("搜索卡片").Text=="核对"&&Selected().SequenceEqual([1,2])&&Ordered().SequenceEqual([1,2]),
            "The cross-view button restores the list, search and multi-selection");
        Click(shell,"日历");ValidateViews();Click(shell,"回到表格");ValidateViews();
        pass(d.CurrentView=="table"&&Math.Abs(d.Board.Zoom-.9)<.001,"Table zoom survives a calendar visit");
        Click(shell,"瀑布");ValidateViews();
        pass(Math.Abs(d.Board.Zoom-1.23)<.001&&Math.Abs(d.Board.TimeZoom-1.75)<.001,"Gantt zoom remains independent of table zoom");
        d.Query="按键";d.Refresh();Flush();
        Click(shell,"回到日历");All();
        pass(Selected().SequenceEqual([2]),"A second filter applied in Gantt stays narrow on return to cards");
        Click(shell,"移除条件 表格范围 1 项");All();
        pass(Selected().SequenceEqual([1,2]),"Clearing the temporary scope keeps the original card conditions");
        Click(shell,"清除筛选");Click(shell,"看板");ValidateViews();
        Click(shell,"甘特图");ValidateViews();
        pass(d.CurrentView=="timeline"&&d.TimelineOnly,"Open the full Gantt directly at minimum width");
        Click(shell,"自由板");ValidateViews();Click(shell,"清单");ValidateViews();
        pass(d.Revision==revision&&initial.SequenceEqual(File.ReadAllBytes(path))&&History()==versions,
            "Navigating all seven views at minimum width creates no write and no history entry");
        foreach(double targetWidth in new[]{1170,1500}){
            shell.Width=targetWidth;Flush();
            titleOrigin=TitleX();positions=Origins();captions=Captions();
            foreach(string name in new[]{"看板","表格","自由板","瀑布","甘特图","日历","清单"}){Click(shell,name);ValidateViews();}
        }
        pass(d.Revision==revision&&History()==versions,"Compact and wide toolbars keep seven equal slots and fixed captions");
        shell.Width=width;Flush();

        d.OnlyRows("可开工结果",[1,2]);Flush();All();
        pass(!d.ShowingKanban&&Selected().SequenceEqual([1,2]),"Report Results selects only the two matching table rows");
        Click(shell,"回到清单");All();
        pass(Ordered().SequenceEqual([1,2])&&Selected().SequenceEqual([1,2]),"Returning to cards keeps the report's scope for Ctrl+A");
        d.PreviewCardPaste("负责人\n甲\n乙",preferred:"owner",update:true);Flush();Click(shell,"确认粘贴");
        pass(DiskTask(1).S("owner")=="甲"&&DiskTask(2).S("owner")=="乙"&&DiskTask(3).S("owner")=="王明",
            "Updating report matches leaves the third task alone");
        d.Undo();Flush();
        Click(shell,"清除筛选");Click(shell,"表格");
        pass(d.Board.VisibleIds().SequenceEqual([1,2,3]),"Explicitly clearing the card-side range removes the originating report filter");
        Click(shell,"回到清单");
        pass(Ordered().SequenceEqual([1,2,3]),"Clearing the report restores all tasks on both sides");
        d.ApplySavedConditions(new O{["key"]="owner",["op"]="eq",["value"]="已离开"},
            new O{["key"]="id",["op"]="has",["value"]="1"});Flush();
        Click(shell,"筛选");Click(shell,"应用筛选");
        pass(Visuals<TextBlock>(d).Any(t=>t.Text.Contains("已离开"))&&Visuals<TextBlock>(d).Any(t=>t.Text=="编号 含 1")&&d.SelectedIDs.Count==0,
            "Reapplying a shared condition retains a removed owner and the Mac contains operator");
        Click(shell,"清除筛选");
        pass(d.Change("指派任务",Edit("update",1,"owner","新负责人")),"Assign before a local reorder");
        revision=d.Revision;versions=History();
        d.MoveWithinColumn(2,1,false);Flush();
        pass(Ordered().SequenceEqual([2,1,3]),"A same-lane reorder changes only the visible order");
        d.Undo();Flush();
        pass(Ordered().SequenceEqual([1,2,3])&&d.Revision==revision&&History()==versions&&DiskTask(1).S("owner")=="新负责人",
            "Undo restores card order first without undoing the assignment");
        d.Undo(true);Flush();
        pass(Ordered().SequenceEqual([2,1,3])&&d.Revision==revision,"Redo restores the local order without touching the file");
        d.Undo();d.Undo();Flush();
        pass(DiskTask(1).S("owner")=="","The next undo restores the earlier owner");

        Click(shell,"日历");for(int i=0;i<3;i++)Click(shell,"下两周");
        All();string copied="";
        d.KeyPress(Key.C,true,false,false,t=>copied=t);
        pass(copied==string.Join(Environment.NewLine,new[]{"核对按键","验证交接","核对外壳"}),
            "Calendar copy follows day buckets after navigating into another month");
        d.PreviewCardPaste("负责人\t目标交期\n甲\t"+week.AddDays(45).Iso()+"\n乙\t"+week.AddDays(43).Iso()+"\n丙\t"+week.AddDays(44).Iso(),
            preferred:"owner",update:true);Flush();Click(shell,"确认粘贴");
        pass(DiskTask(2).S("owner")=="甲"&&DiskTask(3).S("owner")=="乙"&&DiskTask(1).S("owner")=="丙",
            "A paste that changes dates still uses the original visible calendar order");
        d.Undo();Flush();
        d.SelectTask(2);d.SelectTask(3,toggle:true);
        var group=d.TaskGroupData();
        shell.New(projectType:"agile");var peer=shell.Current!;
        peer.Change("保留原任务",Edit("add",null,"title","已有任务甲"),Edit("add",null,"title","已有任务乙"));
        peer.PasteCards(group);Flush();
        var inserted=peer.Plan.List("tasks").Skip(2).ToArray();
        pass(inserted.Length==2&&inserted[0].I("id")!=2&&inserted[0].I("duration")==4&&inserted[0].S("owner")=="王明华"&&
            inserted[0].S("phase")=="试用"&&inserted[1].S("phase")=="交付"&&
            inserted[1].S("due")==week.AddDays(44).Iso()&&inserted[1].Arr("links")[0].I("id")==inserted[0].I("id"),
            "Cross-project card paste preserves duration, owner, due date and remapped internal dependencies");
        peer.Undo();Flush();
        pass(peer.Tasks.Count==2&&d.Tasks.Count==3,"Undoing a pasted group leaves its source project intact");
        shell.CloseDoc(peer);shell.Select(d);Flush();
        pass(d.KeyPress(Key.R,true,false,true)&&d.Trial,"The advertised trial shortcut also works on cards");
        d.FinishTrial(false);Flush();
        pass(d.CurrentView=="calendar","Exiting a trial restores the previous card view");
        ExcelJourney(d,pass);
        shell.CloseDoc(d);shell.Select(previous);
    }

    static void ExcelJourney(Editor doc,Action<bool,string> pass)
    {
        static O Cell(string key,string value,bool conflict=true)=>new(){
            ["field"]=key,["id"]=1,["title"]="核对外壳",["base"]="旧值",["current"]="本机值",["value"]=value,
            ["derived"]=key=="start",["conflict"]=conflict};
        var invalid=Cell("owner","");invalid["warning"]="单元格公式出错";
        var preview=new O{["changes"]=new A(Cell("start","2026-01-02"),Cell("end","2026-01-05"),Cell("due","2026-01-06",false),invalid),
            ["linked"]=new A(new A(0,1))};
        string[]? chosen=null;
        Inspect(()=>chosen=doc.ChooseExcelEdits(preview),w=>{
            var grid=Visuals<DataGrid>(w).Single();
            var rows=grid.Items.Cast<Editor.ExcelRow>().ToArray();
            pass(!rows[0].采用&&!rows[1].采用&&rows[2].采用&&!rows[3].采用&&rows[0].字段=="倒推开始日"&&
                rows[1].提示.Contains("联动")&&rows[3].提示.Contains("公式出错"),"Excel preview skips the entire conflicting group and explains unavailable cells");
            void Toggle(int index){
                grid.SelectedIndex=index;
                grid.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice,PresentationSource.FromVisual(grid),Environment.TickCount,Key.Space){RoutedEvent=Keyboard.PreviewKeyDownEvent});
            }
            Toggle(0);Toggle(3);
            pass(rows[0].采用&&rows[1].采用&&!rows[3].采用,"Space toggles linked dates together and leaves formula errors unchecked");
            Click(w,"回填勾选项");
        });
        pass(chosen!=null&&chosen.SequenceEqual(["1.start","1.end","1.due"]),"Excel returns only reviewed task-field pairs");
    }
}
