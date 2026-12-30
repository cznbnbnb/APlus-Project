using System.Windows.Automation;
namespace APlus;

static partial class Checks
{
    static void KanbanChecks(Shell shell,string dir,Action<bool,string> pass,Action<Window,string> capture)
    {
        int count=shell.Docs.Count;
        var current=shell.Current;
        CardDropChecks.Verify(pass);
        shell.New(projectType:"agile");shell.UpdateLayout();
        var dragProject=shell.Current!;
        dragProject.CheckBoardDrag(pass,Visuals<ActionButton>,open=>Inspect(open,w=>{
            pass(w.Title.Contains("任务详情")&&w.Title.Contains("#1"),"A double click opens the pressed card's full details");
            Click(w,"取消");
        }));
        shell.CloseDoc(dragProject);shell.Select(current);
        WorkspaceJourneys(shell,pass);
        ScopeJourneys(shell,dir,pass);
        Inspect(()=>shell.New(),w=>{
            capture(w,"project-picker");
            pass(Visuals<ActionButton>(w).Select(AutomationProperties.GetName).ToHashSet().IsSupersetOf(["瀑布计划","敏捷看板","取消"]),"Project picker has two choices and cancel");
            w.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice,PresentationSource.FromVisual(w),Environment.TickCount,Key.Escape){RoutedEvent=Keyboard.PreviewKeyDownEvent});
        });
        pass(shell.Docs.Count==count && shell.Current==current,"Cancel keeps active project and creates no tab");
        Inspect(()=>shell.New(),w=>Click(w,"试用示例看板"));
        pass(shell.Current is {ShowingKanban:true,FilePath:""} sample && sample.Tasks.Count==7,"Example is an independent board without a file");
        shell.CloseDoc(shell.Current!);
        Inspect(()=>shell.New(),w=>Click(w,"瀑布计划"));
        pass(shell.Current is { ShowingKanban:false } plan && plan.Plan["projectType"]==null && plan.Tasks.Count==0,"Waterfall uses the original blank plan");
        shell.Current!.ShowCards(true);
        pass(shell.Current.ShowingKanban && shell.Current.Plan["projectType"]==null && shell.Current.FilePath=="","Waterfall may inspect cards without converting or saving");
        shell.CloseDoc(shell.Current!);
        Inspect(()=>shell.New(),w=>Click(w,"敏捷看板"));
        shell.UpdateLayout();
        var doc=shell.Current!;
        ListBox[] Columns()=>Visuals<ListBox>(doc).Where(l=>new[]{"待办","进行中","已完成"}.Contains(AutomationProperties.GetName(l))).ToArray();
        int[] Counts()=>Columns().Select(l=>l.Items.Count).ToArray();
        TextBox Search()=>Visuals<TextBox>(doc).Single(t=>AutomationProperties.GetName(t)=="搜索卡片");
        pass(doc.ShowingKanban && doc.FilePath=="" && Counts().SequenceEqual([0,0,0]),"Agile starts with three empty lanes and no saved file");
        TextBox InputOf(string label)=>Visuals<TextBox>(doc).Single(t=>AutomationProperties.GetName(t)==label);
        void KeyOn(UIElement target,Key key){
            target.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice,PresentationSource.FromVisual(target),Environment.TickCount,key){RoutedEvent=Keyboard.PreviewKeyDownEvent});
            shell.Dispatcher.Invoke(()=>{},DispatcherPriority.Background);shell.UpdateLayout();
        }
        string copied="保留原值";
        bool CopyTitles()=>doc.KeyPress(Key.C,true,false,false,value=>copied=value);
        int windows=Application.Current.Windows.Count;
        Click(shell,"新增卡片");
        var title=InputOf("新卡片标题");title.Text="复测样机";KeyOn(title,Key.Enter);
        pass(doc.Tasks.Count==1 && doc.EditingCard && InputOf("新卡片标题").Text=="" && Application.Current.Windows.Count==windows,
            "Enter adds another title in place, without a modal dialog");
        KeyOn(InputOf("新卡片标题"),Key.Escape);
        var path=doc.FilePath;
        var row=doc.Tasks.Single();
        int id=row.I("id");
        pass(!doc.EditingCard && doc.Draft && File.Exists(path) && doc.Title=="复测样机" && row["start"]==null &&
            row.S("owner")=="" && Counts().SequenceEqual([1,0,0]),"Create a named, unscheduled draft from a title alone");
        Click(shell,$"#{id} 负责人");
        InputOf("搜索或添加负责人").Text="李明";Click(shell,"＋ 李明");
        Click(shell,$"#{id} 迭代");InputOf("迭代").Text="第二轮";Click(shell,"保存");
        Click(shell,$"#{id} 备注");InputOf("备注").Text="核对开合手感";Click(shell,"保存");
        Click(shell,$"#{id} 优先级");Click(shell,"高优先级");
        Click(shell,$"#{id} 目标交期");Click(shell,"明天");
        row=doc.Items[id];
        pass(row.S("phase")=="第二轮"&&row.S("owner")=="李明"&&row.S("note")=="核对开合手感"&&
            row.S("priority")=="高"&&row.S("due")==DateTime.Today.AddDays(1).Iso()&&row["start"]==null&&
            Application.Current.Windows.Count==windows,"Field pickers stay in the tab and only edit the chosen field");
        Click(shell,$"#{id} 任务名称");InputOf("任务名称").Text="不保存";
        pass(!CopyTitles()&&copied=="保留原值","Editing text keeps Ctrl+C and leaves the card clipboard alone");
        KeyOn(InputOf("任务名称"),Key.Escape);
        pass(doc.Items[id].S("title")=="复测样机"&&!doc.EditingCard,"Escape cancels a quick field edit");
        Inspect(()=>Click(shell,$"#{id} 任务详情"),w=>{
            pass(Visuals<TextBox>(w).Any(t=>t.Text=="核对开合手感")&&Visuals<DatePicker>(w).Any(d=>d.SelectedDate==DateTime.Today.AddDays(1)),"Explicit details opens the full card");
            Click(w,"取消");
        });
        Click(shell,"开始");
        pass(Counts().SequenceEqual([0,1,0]),"Start card with one click");
        Click(shell,"完成");
        pass(doc.Items[id].I("progress")==100 && Counts().SequenceEqual([0,0,1]),"Complete a card");
        doc.Undo();
        pass(Counts().SequenceEqual([0,1,0]),"Undo the lane change");
        doc.Undo(true);
        pass(Counts().SequenceEqual([0,0,1]),"Redo the lane change");
        shell.UpdateLayout();
        Click(shell,"重开");
        doc.ShowCards(false);
        pass(!doc.ShowingKanban && doc.StyleData.S("view")=="table" && doc.Change("进度",Edit("update",id,"progress","45")),"Edit same task in table");
        doc.SelectTask(id);
        doc.ShowCards(true);
        shell.UpdateLayout();
        pass(doc.Items[id].I("progress")==45 && Counts().SequenceEqual([0,1,0]),"Partial progress stays in the middle lane");
        foreach(string term in new[]{"李明","第二轮","开合","复测"}){
            Search().Text=term;
            pass(Counts().SequenceEqual([0,1,0]),"Find a card by "+term);
        }
        Search().Text="没有这张卡";
        pass(Counts().Sum()==0 && doc.SelectedIDs.Count==0,"Filter cannot leave an invisible delete target");
        pass(CopyTitles()&&copied=="保留原值","Copying an empty filtered selection does not replace clipboard contents");
        pass(doc.CommitCard(null,"未开始","title","确认问卷"),"Add while filtered");
        shell.UpdateLayout();
        pass(Search().Text=="没有这张卡" && Counts().Sum()==0 && doc.SelectedIDs.Count==0,"Creating a nonmatching card preserves the current filter and clears hidden selection");
        Search().Clear();shell.UpdateLayout();
        int second=doc.Tasks.Last().I("id");
        pass(!Visuals<TextBlock>(doc).Any(t=>t.Text.Contains("当前筛选条件未显示")),"Clearing the query dismisses the hidden-card notice");
        Click(shell,$"#{second} 负责人");
        InputOf("搜索或添加负责人").Text="lm";
        pass(Visuals<ActionButton>(doc).Any(b=>AutomationProperties.GetName(b)=="李明"),"Pinyin initials find an existing project member");
        capture(shell,"agile-owner");
        Click(shell,"多选");Click(shell,"李明");
        InputOf("搜索或添加负责人").Text="陈悦";Click(shell,"＋ 陈悦");Click(shell,"确定");
        pass(doc.Items[second].S("owner")=="李明、陈悦"&&doc.Items[id].S("owner")=="李明","Multiple names apply only to the selected card");
        var moved=doc.Transform("cardMove",new O{["id"]=second,["group"]="owner",["from"]="李明",["to"]="小林"});
        var removed=doc.Transform("cardMove",new O{["id"]=second,["group"]="owner",["from"]="李明",["to"]=""});
        pass(moved.Obj("fields").S("owner")=="小林、陈悦"&&removed.Obj("fields").S("owner")=="陈悦",
            "Moving an owner lane replaces or removes only the dragged owner");
        Click(shell,$"#{second} 负责人");Click(shell,"取消指派");Click(shell,"确定");
        pass(doc.Items[second].S("owner")=="","The owner picker can explicitly clear the whole assignment");
        doc.Undo();shell.UpdateLayout();
        doc.KeyPress(Key.A,true,false,false);
        pass(doc.SelectedIDs.SetEquals([id,second]),"Select both cards before narrowing the view");
        Search().Text="#"+second;shell.UpdateLayout();
        pass(doc.SelectedIDs.SetEquals([second])&&doc.Selected==second,"Narrowing the query drops hidden selections and their anchor");
        pass(CopyTitles()&&copied=="确认问卷","Copy excludes the selected card hidden by search");
        Click(shell,"更多 ﹀");Click(shell,"批量修改 1 项");
        Visuals<ComboBox>(doc).Single(c=>c.Items.Contains("添加负责人")).SelectedItem="优先级";
        shell.UpdateLayout();
        Visuals<ComboBox>(doc).Single(c=>c.Items.Contains("中优先级")).SelectedItem="中优先级";
        Click(shell,"应用到 1 项");
        pass(doc.Items[id].S("priority")=="高"&&doc.Items[second].S("priority")=="中","Filtered batch leaves hidden cards untouched");
        doc.Undo();shell.UpdateLayout();
        Search().Clear();doc.KeyPress(Key.A,true,false,false);
        Search().Text="#"+second;shell.UpdateLayout();
        Inspect(()=>doc.KeyPress(Key.Delete,false,false,false),w=>{
            var message=Visuals<TextBlock>(w).Single(t=>t.Text.StartsWith("删除所选")).Text;
            pass(message.Contains("删除所选 1 项")&&message.Contains("确认问卷")&&!message.Contains("复测样机"),
                "Delete confirmation names only the remaining visible card");
            Click(w,"确认");
        });
        pass(doc.Tasks.Count==1&&doc.Items.ContainsKey(id)&&!doc.Items.ContainsKey(second),"Filtered Delete never deletes the other selected card");
        doc.Undo();shell.UpdateLayout();
        pass(doc.Tasks.Count==2&&doc.Items[second].S("priority")=="","Undo restores the visible card alone");
        var stable=doc.Revision;
        Search().Text="#"+second;
        doc.ShowCards(false,"gantt");shell.UpdateLayout();
        pass(doc.Board.VisibleIds().SequenceEqual([second])&&doc.Items[second].I("row")==2&&doc.Revision==stable,
            "Filtered Gantt snapshots matching IDs without renumbering or saving");
        Click(shell,"工作台范围 1 项 · 清除");
        pass(doc.Board.VisibleIds().Count()==2&&doc.Revision==stable,"Exit a card scope in one click");
        doc.ShowCards(true);shell.UpdateLayout();
        pass(Search().Text=="#"+second&&Counts().SequenceEqual([1,0,0]),"Back to cards keeps the query");
        Search().Clear();shell.UpdateLayout();
        Click(shell,"筛选");Visuals<CheckBox>(doc).Single(b=>b.Tag as string=="high").IsChecked=true;Click(shell,"应用筛选");
        pass(Counts().SequenceEqual([0,1,0])&&doc.Revision==stable,"Filtering by priority is personal");
        Click(shell,"视图 ﹀");Click(shell,"另存个人视图");Click(shell,"保存视图");
        Click(shell,"移除条件 高优先级");
        pass(Counts().SequenceEqual([1,1,0]),"Remove a single condition from its chip");
        Click(shell,"排序");Click(shell,"应用排序");
        Click(shell,"按状态 ﹀");Click(shell,"负责人");
        int LaneSize(string label)=>Visuals<ListBox>(doc).Single(b=>AutomationProperties.GetName(b)==label).Items.Count;
        pass(LaneSize("李明")==2&&LaneSize("陈悦")==1&&doc.Revision==stable,"A shared assignee appears in every matching lane, sort and grouping do not write the plan");
        doc.KeyPress(Key.A,true,false,false);
        pass(CopyTitles()&&copied=="复测样机"+Environment.NewLine+"确认问卷","Ctrl+C copies titles only, each multi-owner task just once");
        Click(shell,"清单");
        pass(Visuals<ListBox>(doc).Any(b=>b.Items.Count==2),"List shows a multi-owner task only once");
        capture(shell,"agile-list");
        Click(shell,"排序 · 进度");
        pass(Visuals<ListBox>(doc).Single().Items[0] is O first&&first.I("id")==second,"List header orders progress ascending");
        pass(CopyTitles()&&copied=="确认问卷"+Environment.NewLine+"复测样机","Copy follows sorted IDs just like updating selected rows by paste");
        Click(shell,"排序 · 进度");
        pass(Visuals<ListBox>(doc).Single().Items[0] is O last&&last.I("id")==id,"List header orders progress descending");
        Click(shell,"排序 · 进度");
        doc.SelectTask(id);doc.KeyPress(Key.F2,false,false,false);shell.UpdateLayout();
        pass(InputOf("任务名称").Text=="复测样机","F2 anchors the quick title editor in list mode");
        string beforeCopy=copied;
        pass(!CopyTitles()&&copied==beforeCopy,"F2 editing keeps Ctrl+C and preserves the last copied titles");
        KeyOn(InputOf("任务名称"),Key.Escape);
        Click(shell,"日历");
        pass(LaneSize("交期 未设交期")==1&&doc.Revision==stable,"Calendar keeps undated tasks available without adding a schedule");
        capture(shell,"agile-calendar");
        Click(shell,"自由板");
        doc.QuickAddCard(position:new Point(49,293));shell.UpdateLayout();
        InputOf("新卡片标题").Text="自由板原位添加";Click(shell,"添加");
        var point=doc.Plan.Obj("cardWorkspace").Obj("positions").Obj(doc.Tasks.Last().S("id"));
        pass(point.I("x")==49&&point.I("y")==293,"Free-space title and position commit together");
        doc.Undo();shell.UpdateLayout();
        pass(doc.Tasks.Count==2&&doc.Plan.Obj("cardWorkspace").Obj("positions").Count==0,"Undo removes both the new card and its location");
        FreeStackChecks(shell,doc,id,second,pass,capture);
        Click(shell,"便签");InputOf("便签内容").Text="样机确认点";Click(shell,"保存便签");
        pass(doc.Plan.Obj("cardWorkspace").List("notes").Single().S("text")=="样机确认点"&&doc.Tasks.Count==2,"Sticky notes live outside the task list");
        doc.Undo();shell.UpdateLayout();
        pass(doc.Plan.Obj("cardWorkspace").Arr("notes").Count==0,"Undo sticky note");
        Click(shell,"视图 ﹀");Click(shell,"全部任务");Click(shell,"看板");
        Click(shell,"视图 ﹀");Click(shell,"随项目保存");Click(shell,"保存视图");
        pass(doc.Plan.Obj("cardWorkspace").List("views").Single().S("mode")=="board","Explicit project view survives an ordinary save");
        Click(shell,"更多 ﹀");Click(shell,"批量添加任务");InputOf("批量任务标题").Text="新增一\r\n新增二";Click(shell,"添加任务");
        pass(doc.Tasks.Count==4,"One line per new task");
        doc.Undo();shell.UpdateLayout();
        pass(doc.Tasks.Count==2,"Batch creation is one undo step");
        doc.PreviewCardPaste("任务名称\t负责人\r\n准备评审\t小林\r\n开模验证\t陈悦");shell.UpdateLayout();
        capture(shell,"agile-paste");
        pass(doc.Tasks.Count==2&&LaneSize("待粘贴任务")==2,"Pasting a spreadsheet previews rows before inserting");
        Click(shell,"确认粘贴");
        pass(doc.Tasks.Count==4&&doc.Tasks.Last().S("owner")=="陈悦","Mapped spreadsheet appends two cards");
        doc.Undo();shell.UpdateLayout();
        doc.KeyPress(Key.A,true,false,false);
        doc.PreviewCardPaste("负责人\t优先级\n小王\t中\n小李\t高");shell.UpdateLayout();
        Visuals<ComboBox>(doc).Single(b=>AutomationProperties.GetName(b)=="粘贴方式").SelectedIndex=1;
        pass(doc.Items[id].S("owner")=="李明","Pasting over selection has not changed the original during preview");
        Click(shell,"确认粘贴");
        pass(doc.Items[id].S("owner")=="小王"&&doc.Items[second].S("owner")=="小李"&&doc.Items[id].S("priority")=="中",
            "Updating chosen tasks applies rows by frozen IDs in the current order");
        doc.Undo();shell.UpdateLayout();
        pass(doc.Items[id].S("owner")=="李明"&&doc.Items[second].S("owner")=="李明、陈悦","Undo entire paste");
        doc.SelectTask(id);
        Inspect(()=>doc.RequestScope(false),w=>{
            var tags=Visuals<CheckBox>(w).Select(b=>b.Tag as string).ToHashSet();
            pass(tags.IsSupersetOf(["priority","due","blocked"]),"AI scope includes card fields");
        });
        var scope=new O{["ids"]=new A(id),["columns"]=new A("priority","due","blocked")};
        string later=DateTime.Today.AddDays(10).Iso();
        var json=new A(new O{["op"]="update",["id"]=id,["priority"]="低",["due"]=later,["blocked"]="待补件"}).ToJsonString();
        Inspect(()=>doc.ReviewGroups(scope,json),w=>{
            var rows=Visuals<DataGrid>(w).First().Items.Cast<object>().Select(o=>o.ToString()!).ToArray();
            pass(rows.Any(s=>s.Contains("优先级")&&s.Contains("高")&&s.Contains("低"))&&
                 rows.Any(s=>s.Contains(DateTime.Today.AddDays(1).Iso())&&s.Contains(later))&&rows.Any(s=>s.Contains("待补件")),
                 "AI previews old and new values even without schedule shifts");
            Click(w,"应用勾选项");
        });
        pass(doc.Items[id].S("blocked")=="待补件"&&doc.Items[id].S("due")==later&&doc.Items[id].S("priority")=="低"&&doc.Items[id]["start"]==null,
            "Apply card-only AI changes without inventing dates");
        Click(shell,"定位改动");
        pass(doc.ShowingKanban&&doc.Selected==id,"Locate the accepted AI change without switching layouts");
        doc.Undo();shell.UpdateLayout();
        Click(shell,"按状态 ﹀");Click(shell,"新增自定义列");
        InputOf("新列名称").Text="样品归属";InputOf("新列选项").Text="结构、电子";Click(shell,"添加并分列");
        pass(LaneSize("未填写")==2,"Create a custom single-select lane in the tab");
        Click(shell,$"#{id} 样品归属");Click(shell,"结构");
        pass(LaneSize("结构")==1&&doc.Items[id].I("progress")==45,"Changing a custom lane preserves progress");
        doc.Undo();doc.Undo();shell.UpdateLayout();
        var schema=doc.Schema();
        schema.Arr("business").Add(new O{["id"]="state-review",["name"]="待评审",["color"]=1});
        doc.ApplySchema(schema);shell.UpdateLayout();
        Click(shell,"显示");
        Visuals<TextBox>(doc).Single(b=>b.Text=="0").Text="1";
        Click(shell,"应用");
        Click(shell,$"#{second} 状态");Click(shell,"待评审");
        pass(LaneSize("待评审")==1&&LaneSize("进行中")==1&&doc.Items[second].S("lane")=="进行中"&&
            Visuals<TextBlock>(doc).Any(t=>t.Text.Contains("进行中已超过上限 1 项")),
            "A business status keeps its column and triggers the project-wide work-in-progress warning");
        Search().Text="#"+id;shell.UpdateLayout();
        pass(LaneSize("待评审")==0&&Visuals<TextBlock>(doc).Any(t=>t.Text=="1 · 共 2 / 1"),
            "Filtering out the business column does not decrease the project-wide work-in-progress count");
        Search().Clear();doc.Undo();doc.Undo();shell.UpdateLayout();
        doc.ShowCards(false,"gantt");
        pass(!doc.ShowingKanban && doc.StyleData.S("view")=="gantt" && doc.Tasks.Count==2,"Gantt uses the same task IDs");
        shell.CloseDoc(doc);
        doc=shell.OpenProject(path);
        shell.UpdateLayout();
        pass(doc.ShowingKanban && Counts().SequenceEqual([1,1,0]) && doc.Items[id].I("progress")==45 && doc.Items[id]["start"]==null,"Reopen to the board with progress and pending dates");
        pass(doc.Plan.Obj("cardWorkspace").Arr("views").Count==1,"A project view round-trips through disk");
        Click(shell,"视图 ﹀");
        pass(Visuals<TextBlock>(doc).Any(t=>t.Text=="个人视图"),"Personal views round-trip locally for the same project");
        shell.CloseDoc(doc);
        var example=Path.Combine(dir,"Agile-check.aproj");
        File.Copy(Path.Combine(BaseDir,"Examples","Agile.aproj"),example,true);
        doc=shell.OpenProject(example);
        shell.UpdateLayout();
        pass(Counts().SequenceEqual([3,2,2]),"Shared example lane counts");
        capture(shell,"agile-board");
        double width=shell.Width,height=shell.Height;
        shell.Width=1200;shell.Height=640;shell.Theme();
        void Resize(double value){
            shell.Width=value;shell.Dispatcher.Invoke(()=>{},DispatcherPriority.Background);shell.UpdateLayout();
        }
        Resize(1200);Resize(shell.MinWidth);
        pass(Search().ActualWidth<=171&&Visuals<ActionButton>(doc).Single(b=>AutomationProperties.GetName(b)=="日历")
             .TranslatePoint(new Point(),shell).X<shell.ActualWidth-48,"Narrowing the window keeps all six layouts accessible");
        capture(shell,"agile-narrow");
        Click(shell,"#3 负责人");
        InputOf("搜索或添加负责人").Text="linran";shell.UpdateLayout();
        pass(Visuals<ActionButton>(doc).Any(b=>AutomationProperties.GetName(b)=="林然"),"Full pinyin matches the example owner at minimum width");
        capture(shell,"agile-narrow-owner");
        KeyOn(InputOf("搜索或添加负责人"),Key.Escape);
        shell.Height=height;Resize(width);shell.Theme();shell.UpdateLayout();
        Search().Text="第二轮试用";
        pass(Counts().SequenceEqual([3,0,0]),"Example iteration filter");
        Click(shell,"清单");
        int[] Order()=>Visuals<ListBox>(doc).Single().Items.Cast<O>().Select(t=>t.I("id")).ToArray();
        string Day(int offset)=>DateTime.Today.AddDays(offset).Iso();
        pass(doc.Change("交期样例",Edit("update",1,"due",Day(3)),Edit("update",2,"due",Day(1)),Edit("update",3,"due",Day(2))),
            "Seed three different target dates on the example copy");
        Click(shell,"排序 · 目标交期");
        pass(Order().SequenceEqual([2,3,1]),"Due date sort differs from the file order");
        void PasteDates(params string[] dates){
            doc.KeyPress(Key.A,true,false,false);
            doc.PreviewCardPaste("目标交期\r\n"+string.Join("\r\n",dates),preferred:"due",update:true);
            shell.UpdateLayout();
        }
        stable=doc.Revision;
        PasteDates(Day(6),"错误日期",Day(5));
        pass(!Visuals<ActionButton>(doc).Single(b=>AutomationProperties.GetName(b)=="确认粘贴").IsEnabled&&doc.Revision==stable,
            "Invalid date rejects all three rows without changing the file");
        Click(shell,"取消");
        PasteDates(Day(6),Day(4),Day(5));
        var targets=Visuals<ListBox>(doc).Single(b=>AutomationProperties.GetName(b)=="待粘贴任务");
        pass(targets.Items.Cast<string>().Select(s=>s.Split(' ')[0]).SequenceEqual(["#2","#3","#1"])&&doc.Revision==stable,
            "Date paste preview freezes the original sorted IDs");
        capture(shell,"agile-date-paste");
        Click(shell,"确认粘贴");
        pass(Order().SequenceEqual([3,1,2])&&doc.Items[2].S("due")==Day(6)&&doc.Items[3].S("due")==Day(4)&&doc.Items[1].S("due")==Day(5)
            &&doc.Items[4]["due"]==null&&doc.Tasks.All(t=>t["start"]==null),"Reordering during paste preserves IDs and unscheduled dates");
        doc.Undo();shell.UpdateLayout();
        pass(Order().SequenceEqual([2,3,1])&&doc.Items[2].S("due")==Day(1)&&doc.Items[3].S("due")==Day(2)&&doc.Items[1].S("due")==Day(3),
            "Undo restores all three dates and the previous display order");
        var pair=new O{["ids"]=new A(1,2),["columns"]=new A("priority","due","blocked")};
        var advice=new A(new O{["op"]="update",["id"]=1,["priority"]="高",["due"]=Day(7),["blocked"]="等待确认"},
                         new O{["op"]="update",["id"]=2,["priority"]="中",["due"]=Day(8)}).ToJsonString();
        stable=doc.Revision;
        doc.SelectTask(3);
        Inspect(()=>doc.WithWorkspaceScope(Order(),()=>doc.ReviewGroups(pair,advice)),w=>{
            capture(w,"agile-pair-review");
            Click(w,"取消");
        });
        pass(doc.Revision==stable&&doc.Items[1].S("priority")==""&&doc.Items[2].S("due")==Day(1)&&
            doc.CurrentView=="list"&&Search().Text=="第二轮试用"&&Order().SequenceEqual([2,3,1])&&doc.Selected==3&&doc.SelectedIDs.SetEquals([3]),
            "Cancel a whole-view AI preview, restoring the filtered order, search and original selection");
        Inspect(()=>doc.ReviewGroups(pair,advice),w=>Click(w,"应用勾选项"));
        pass(Order().SequenceEqual([3,1,2])&&doc.Items[1].S("blocked")=="等待确认"&&doc.Items[2].S("priority")=="中"
            &&doc.Items[3].S("due")==Day(2)&&doc.Tasks.All(t=>t["start"]==null),"Apply scoped AI edits to the same filtered list");
        Click(shell,"自由板");
        doc.PickStackCards(3,1,2);Click(shell,"叠放");Click(shell,"叠放这 3 张");
        Click(shell,"风险 1");
        pass(doc.Selected==1&&Visuals<ActionButton>(doc).Any(b=>AutomationProperties.GetName(b)=="#1 任务名称"),
            "A collapsed stack can reveal the blocked member");
        var external=doc.Transform("sharePreview",new O());
        pass(external.Obj("plan")["cardWorkspace"]==null&&external.List("tasks").All(t=>t.S("priority")==""),
            "External copy omits stacks and internal priorities");
        doc.Undo();doc.Undo();shell.UpdateLayout();
        pass(doc.Items[1].S("blocked")==""&&doc.Items[2].S("priority")==""&&doc.Items[1].S("due")==Day(3)&&doc.Items[2].S("due")==Day(1),
            "Undo stack and the entire two-task suggestion");
        shell.CloseDoc(doc);
        shell.Select(current);
    }
    static void CheckCardScroll(Shell shell,Editor doc,Action<bool,string> pass)
    {
        var revision=doc.Revision;
        doc.ShowCards(true);shell.UpdateLayout();
        Click(shell,"清单");
        var list=Visuals<ListBox>(doc).Single();
        int peak=0;
        var clock=Stopwatch.StartNew();
        foreach(int position in new[]{0,9999,19998,14999,0}){
            list.ScrollIntoView(list.Items[position]);
            shell.Dispatcher.Invoke(()=>{},DispatcherPriority.Background);shell.UpdateLayout();
            var row=(ListBoxItem)list.ItemContainerGenerator.ContainerFromIndex(position);
            if(row?.Content is not Border {Tag:int id}||id!=position+2)throw new Exception("Recycled card does not match its task below the phase");
            peak=Math.Max(peak,Visuals<ListBoxItem>(list).Count());
            if(position==9999){
                double offset=Visuals<ScrollViewer>(list).First().VerticalOffset;
                Click(shell,"表格");Click(shell,"回到清单");
                list=Visuals<ListBox>(doc).Single();
                pass(offset>0&&Math.Abs(Visuals<ScrollViewer>(list).First().VerticalOffset-offset)<1,"A long list returns to its previous viewport");
            }
        }
        pass(list.Items.Count==19999 && !list.Items.Contains(doc.Items[1]) && peak<200&&doc.Revision==revision,
            $"Scroll 19999 leaf cards below one phase through five positions in {clock.ElapsedMilliseconds}ms, peak {peak} realized rows, no file changes");
    }
}
