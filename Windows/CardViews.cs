using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace APlus;

sealed partial class Editor
{
    TextBlock cardCount=null!;
    Border cardClear=null!;
    bool HasCardQuery=>cardQuery.S("text").Trim().Length>0||cardQuery.Arr("filters").Count>0||cardQuery.Arr("rules").Count>0;
    bool CardsFiltered=>HasCardQuery||scheduleScope!=null;
    static readonly (string key,string title)[] quickFilters=[("open","未完成"),("unowned","未指派"),("nodate","无交期"),("high","高优先级"),("blocked","受阻"),("late","逾期"),("risk","有风险")];
    IEnumerable<string> CardKeys(bool group=false)
    {
        string[] builtins=group?["status","owner","phase","priority"]:["title","owner","status","phase","priority","due","progress","blocked","note","id"];
        return builtins.Concat(Plan.Obj("fields").List("columns").Where(c=>!group||c.S("kind")=="single").Select(c=>c.S("id")));
    }
    O CardWorkspace()=>Plan["cardWorkspace"] is O w?w.Copy():
        new O{["views"]=new A(),["stacks"]=new A(),["positions"]=new O(),["notes"]=new A()};
    bool SaveWorkspace(O workspace,string label)
    {
        var previous=Plan["cardWorkspace"];
        if(previous!=null&&JsonNode.DeepEquals(previous,workspace))return false;
        var before=State;
        Adopt(Transform("cardWorkspace",new O{["workspace"]=workspace}),label);
        return State!=before;
    }
    // A range imported from the table is backed by its live filter. Removing
    // the chip explicitly clears that source too, so a newly selected card
    // cannot disappear when the user returns to the table or Gantt view.
    void ClearScheduleScope()
    {
        if(scheduleScope==null)return;
        scheduleScope=null;
        ReportIds=null;reportTitle=Filter=Query="";
        ShowSearch=HideDone=false;
    }
    void ClearCardFilters()
    {
        ClearScheduleScope();manualStackIDs.Clear();
        foreach(var key in new[]{"filters","rules","text","any"})cardQuery.Remove(key);
        Chrome();FocusContent();
    }

    // The header edits this tab's query. Saved project views and canvas
    // geometry only enter the document through an explicit SaveWorkspace.
    void CardTools(DockPanel bar)
    {
        var tools=bar.Add(Row());
        bool compact=Shell.ActualWidth<1130;
        Border Tool(string caption,string icon,Action<FrameworkElement> open,bool active=false,string hint=""){
            Border? anchor=null;
            anchor=tools.Add(Btn(caption,()=>open(anchor!),compact&&caption!=""?"":icon,active?2:0,hint));
            anchor.Padding=new(compact?6:9,0,compact?6:9,0);
            return anchor;
        }
        Tool("视图 ﹀","\uE8B7",ViewMenu);
        int sorts=cardQuery.Arr("sort").Count;
        if(pair!=null||cardMode!="free")Tool(sorts==0?"排序":"排序 "+sorts,"\uE8CB",OpenCardSort,sorts>0||cardQuery.Arr("order").Count>0);
        if(HasCardView("board")){
            var groups=Tool("按"+CardLabel(CardGroup)+" ﹀","\uE8A9",anchor=>{
                var host=OpenCardPanel(anchor,"按哪个字段分列",238);
                foreach(var key in CardKeys(true)){
                    host.Add(ChoiceRow(CardLabel(key),key==CardGroup,()=>{cardQuery["group"]=key;if(key.StartsWith("field-"))cardExtra=key;Chrome();FocusContent();}));
                }
                host.Add(Btn("新增自定义列",AddCardColumn,"\uE710"));
                ShowCardPanel((FrameworkElement)host.Children[1]);
            },CardGroup!="status");
            groups.MaxWidth=130;
            Tool("显示","\uE713",CardDisplay);
        }
        if(pair!=null){
            var edit=Tool("编辑组合","\uE713",_=>EditPair(pair),false,pair.Description);
            edit.MaxWidth=95;
        }
        else if(cardMode=="free")FreeTools(tools);
        else if(cardMode=="calendar")CalendarTools(tools);
        cardClear=tools.Add(Btn("清除筛选",ClearCardFilters,"\uE711",2));
        var right=bar.Add(Row(),Dock.Right);
        Border? more=null;
        more=right.Add(Btn("更多 ﹀",()=>CardMore(more!)));
        cardCount=bar.Add(Text("",11.5,Sub));
        cardCount.HorizontalAlignment=HorizontalAlignment.Right;cardCount.Margin=new(4,0,4,0);
    }
    Border? cardLocate;
    int[] lastCardChanges=[];
    int cardChangeIndex=-1;
    void UpdateCardNotice()
    {
        if(cardLocate!=null)cardLocate.Visibility=lastCardChanges.Length>0||Unread?Visibility.Visible:Visibility.Collapsed;
    }
    void LocateCardChange()
    {
        // External edits never take focus or force a report open. Fetch the
        // full change list only when the user asks to visit the changed cards.
        if(lastCardChanges.Length==0&&Unread&&FilePath!=""){
            var report=Engine.Send("replay",new O{["file"]=FilePath,["event"]=true});
            if(report.I("last")!=State.Obj("notice").I("last")){pending=true;Status("正在接收下一次修改。");return;}
            lastCardChanges=report.List("items").Select(c=>c.I("id")).Where(Items.ContainsKey).Distinct().ToArray();
        }
        int[] matches=lastCardChanges.Where(cardVisible.Contains).ToArray();
        if(matches.Length==0){Status("当前视图没有可定位的变化。可清除筛选或查看完整回放。");return;}
        cardChangeIndex=(cardChangeIndex+1)%matches.Length;
        int id=matches[cardChangeIndex];
        RevealCard(id);
        Status($"改动 {cardChangeIndex+1} / {matches.Length}　#{id} {Items[id].S("title")}");
    }
    void RevealCard(int id)
    {
        var task=Items[id];
        manualStackIDs.Clear();
        SelectTaskOnly(id);
        int tile=stackRoot.GetValueOrDefault(id,id);
        if(expandedStacks.Contains(tile))tile=id;
        else if(stackRoot.ContainsKey(id))stackFront[tile]=id;
        if(HasCardView("calendar")&&task["due"]!=null)cardWeek=Monday(task.Day("due"));
        changedCards.Clear();changedCards.Add(id);changedAt=Environment.TickCount64;
        locateCard=true;
        Chrome();
        locateCard=false;
        if(HasCardView("free"))Dispatcher.BeginInvoke(DispatcherPriority.Loaded,()=>{
            if(ShowingKanban&&HasCardView("free")&&Selected==id)RevealFreeCard(tile);
        });
        FocusContent();RefreshCardSelection();
    }
    // A preview may use the whole view while only one task is selected.
    // Keep that scope temporary, including when the dialog is cancelled.
    internal void WithWorkspaceScope(int[] ids,Action action)
    {
        var before=SelectedIDs;int selectedId=Selected,anchor=rangeAnchor;var source=State;
        SelectedIDs=ids.ToHashSet();Selected=ids[0];
        try{action();}
        finally{
            if(source!=State)before.IntersectWith(ShowingKanban?CardTargets():Board.VisibleIds());
            SelectedIDs=before;
            Selected=before.Contains(selectedId)?selectedId:before.FirstOrDefault();
            rangeAnchor=before.Contains(anchor)?anchor:Selected;
            if(ShowingKanban&&source!=State)RenderCards();
            else if(ShowingKanban)RefreshCardSelection();
            else {Board.InvalidateVisual();Status();}
        }
    }
    void WorkspaceAI()
    {
        if(!Commit())return;
        var choices=new List<(string,Action)>();
        var visible=ShowingKanban?CardTargets():Board.VisibleIds().ToArray();
        var selected=visible.Where(SelectedIDs.Contains).ToArray();
        void Offer(int[] ids,string label){
            if(ids.Length==0)return;
            choices.Add(($"复制{label} {ids.Length} 项给 AI",()=>WithWorkspaceScope(ids,CopyContext)));
            choices.Add(($"从剪贴板预览{label}建议",()=>WithWorkspaceScope(ids,()=>ReadSuggestion(true))));
            choices.Add(($"从文件预览{label}建议",()=>WithWorkspaceScope(ids,Review)));
        }
        Offer(selected,"所选");
        if(visible.Length!=selected.Length)Offer(visible,"当前视图");
        if(choices.Count>0)choices.Add(("-",()=>{}));
        if(FilePath!="")choices.Add(("回看项目修改",()=>ReplayWindow(FilePath,pick:true)));
        choices.Add(("设置 AI 助手",Shell.Agent));
        Pop(choices.ToArray());
    }
    void AddCardColumn()
    {
        var host=OpenCardPanel(cardAnchor!,"新增自定义单选列",314);
        SmallHint(host,"字段名称");
        var name=host.Add(Input());AutomationProperties.SetName(name,"新列名称");
        SmallHint(host,"选项，每行一项，也可用顿号分隔");
        var values=host.Add(Input());values.Height=92;values.AcceptsReturn=true;values.VerticalScrollBarVisibility=ScrollBarVisibility.Auto;
        values.VerticalContentAlignment=VerticalAlignment.Top;AutomationProperties.SetName(values,"新列选项");
        var hint=SmallHint(host,"添加后自动分列。拖动卡片只修改这一项。");
        void Add(){
            var label=name.Text.Trim();var choices=Parts(values.Text);
            if(label==""||choices.Length==0){hint.Text="请填写字段名称和至少一个选项。";hint.Foreground=Risk;return;}
            var schema=Schema();
            string key="field-"+Guid.NewGuid().ToString("N");
            var options=new A();
            foreach(string title in choices)options.Add(Option(title,options.Count));
            schema.Arr("columns").Add(new O{["name"]=label,["id"]=key,["kind"]="single",["options"]=options});
            ApplySchema(schema,key);
            if(Custom(key)==null)return;
            cardExtra=key;cardQuery["group"]=key;cardMode="board";
            Chrome();Status("已按「"+label+"」分列，跨列只改这个字段。");
        }
        host.Add(Btn("添加并分列",Add,"",1)).HorizontalAlignment=HorizontalAlignment.Right;
        CardEnter(name,()=>values.Focus());CardEnter(values,Add);ShowCardPanel(name);
    }
    void CardDisplay(FrameworkElement anchor)
    {
        var host=OpenCardPanel(anchor,"卡片显示与提醒",306);
        var fields=Plan.Obj("fields").List("columns").Where(c=>c.S("kind")=="single").ToArray();
        SmallHint(host,"卡片上额外显示一个单选字段");
        var choose=host.Add(Choices(fields.Select(c=>c.S("name")).Prepend("只显示备注"),Array.FindIndex(fields,c=>c.S("id")==cardExtra)+1,double.NaN));
        var manage=host.Add(Row());
        manage.Add(Btn("新增自定义列",AddCardColumn));
        var edit=manage.Add(Btn("管理选项",()=>{CloseCardPanel();EditOptions(fields[choose.SelectedIndex-1].S("id"));}));
        edit.IsEnabled=choose.SelectedIndex>0;
        choose.SelectionChanged+=(_,_)=>edit.IsEnabled=choose.SelectedIndex>0;
        SmallHint(host,"进行中上限，填 0 关闭。超出只提醒。");
        var limit=host.Add(Input(cardLimit.ToString()));
        var hint=SmallHint(host,"",Risk);
        var footer=host.Add(Row());footer.HorizontalAlignment=HorizontalAlignment.Right;
        footer.Add(Btn("状态选项",()=>{CloseCardPanel();EditOptions("status");}));
        void Save(){
            if(!int.TryParse(limit.Text,out int n)||n<0||n>20000){hint.Text="请填写 0 至 20000 的整数。";limit.Focus();return;}
            cardLimit=n;cardExtra=choose.SelectedIndex>0?fields[choose.SelectedIndex-1].S("id"):"";
            RenderCards();
        }
        footer.Add(Btn("应用",Save,"",1));CardEnter(limit,Save);ShowCardPanel(choose);
    }
    void ReadPersonalViews()
    {
        if(FilePath!="")personalCardViews=Engine.Send("personalCardViews",new O{["file"]=FilePath}).Arr("views");
    }
    void WritePersonalViews()
    {
        if(FilePath!="")Engine.Send("personalCardViews",new O{["file"]=FilePath,["views"]=personalCardViews.DeepClone()});
    }
    void ViewMenu(FrameworkElement anchor)
    {
        ReadPersonalViews();
        var host=OpenCardPanel(anchor,"切换视图",303);
        void Switch(O preset){
            ClearScheduleScope();manualStackIDs.Clear();
            cardQuery=preset.Obj("query").Copy();cardMode=preset.S("mode","board");
            cardExtra=preset.S("field");cardLimit=preset.I("limit");
            Chrome();FocusContent();Status("已切换到「"+preset.S("name")+"」");
        }
        foreach(var (name,filter) in new[]{("全部任务",""),("未完成","open"),("有风险","risk"),("未指派","unowned"),("按负责人看","owner")}){
            var q=new O();
            if(filter=="owner")q["group"]="owner";
            else if(filter!="")q["filters"]=new A(filter);
            host.Add(ChoiceRow(name,false,()=>Switch(new O{["query"]=q,["name"]=name,["mode"]=filter=="owner"?"board":cardMode})));
        }
        foreach(bool shared in new[]{false,true}){
            var views=shared?Plan.Obj("cardWorkspace").Arr("views"):personalCardViews;
            if(views.Count>0)SmallHint(host,shared?"项目视图":"个人视图");
            foreach(var view in views.OfType<O>()){
                string name=view.S("name");
                var line=host.Add(new DockPanel());
                line.Add(Btn("",()=>{
                    CloseCardPanel();
                    if(!Confirm("移除视图「"+name+"」？任务内容和自由板位置会保留。"))return;
                    if(shared){
                        var workspace=CardWorkspace();
                        workspace.Arr("views").RemoveAt(views.IndexOf(view));
                        SaveWorkspace(workspace,"移除项目视图");
                    }else{personalCardViews.Remove(view);WritePersonalViews();}
                },"\uE711",0,"移除「"+name+"」"),Dock.Right);
                line.Add(ChoiceRow(name,false,()=>Switch(view)));
            }
        }
        var bottom=host.Add(Row());
        bottom.Margin=new(0,7,0,0);
        bottom.Add(Btn("另存个人视图",()=>SaveCardView(anchor,false),"\uE77B",2));
        bottom.Add(Btn("随项目保存",()=>SaveCardView(anchor,true),"\uE74E",3));
        ShowCardPanel((FrameworkElement)host.Children[1]);
    }
    void SaveCardView(FrameworkElement anchor,bool shared)
    {
        var host=OpenCardPanel(anchor,shared?"随项目保存":"另存个人视图");
        var name=host.Add(Input(CardModeName));name.MaxLength=80;
        var hint=SmallHint(host,shared?"保存当前分列、搜索、筛选和排序，打开此项目的人都能看见。":
            FilePath==""?"首次保存项目前，个人视图只保留在这个标签页。":"只在本机此项目中显示，原文件不变。");
        void Save(){
            string title=name.Text.Trim();
            var workspace=CardWorkspace();
            if(!shared)ReadPersonalViews();
            var views=shared?workspace.Arr("views"):personalCardViews;
            if(title==""||views.OfType<O>().Any(v=>string.Equals(v.S("name"),title,StringComparison.OrdinalIgnoreCase))){
                hint.Text="请填写不重复的视图名称。";hint.Foreground=Risk;name.Focus();return;
            }
            views.Add(new O{["name"]=title,["mode"]=cardMode,["query"]=cardQuery.Copy(),["field"]=cardExtra,["limit"]=cardLimit});
            if(shared)SaveWorkspace(workspace,"保存项目视图");
            else{WritePersonalViews();CloseCardPanel();Status("已保存个人视图「"+title+"」");}
        }
        host.Add(Btn("保存视图",Save,"",1)).HorizontalAlignment=HorizontalAlignment.Right;
        CardEnter(name,Save);ShowCardPanel(name,true);
    }


    void OpenCardFilters(FrameworkElement anchor)=>OpenCardFilters(anchor,-1);
    void OpenCardFilters(FrameworkElement anchor,int focusIndex)
    {
        var host=OpenCardPanel(anchor,"筛选当前视图",443);
        var grid=host.Add(new UniformGrid{Columns=4});
        var active=cardQuery.Arr("filters").Select(x=>x!.ToString()).ToHashSet();
        var boxes=quickFilters.Select(item=>grid.Add(new CheckBox{Content=item.title,Tag=item.key,Foreground=Ink,
            IsChecked=active.Contains(item.key),Margin=new(2,5,0,5)})).ToArray();
        var head=host.Add(new DockPanel{Margin=new(0,8,0,3)});
        var any=head.Add(Choices(["满足下列全部条件","满足下列任一条件"],cardQuery.B("any")?1:0,160));
        var rows=host.Add(new StackPanel());
        var keys=CardKeys().Concat(cardQuery.List("rules").Select(r=>r.S("key"))).Distinct().ToArray();
        var hint=SmallHint(host,"快捷筛选始终同时满足，可叠加其他条件。");
        var edits=new List<Func<O>>();
        FrameworkElement focus=boxes[0];
        void AddRule(O rule){
            var line=rows.Add(new DockPanel());
            var key=line.Add(Choices(keys.Select(CardLabel),Math.Max(0,Array.IndexOf(keys,rule.S("key"))),105));
            if(edits.Count==focusIndex)focus=key;
            var comparison=line.Add(Choices([],0,92));
            var holder=new Border{Margin=new(1,2,1,2)};
            var choices=new List<O>();
            var value=rule.S("value");
            string Key()=>keys[key.SelectedIndex];
            var ops=new List<(string key,string label)>();
            string Operator()=>ops[comparison.SelectedIndex].key;
            bool NoValue()=>Operator() is "blank" or "filled" or "today" or "soon" or "late";
            void ShowValue(){
                if(comparison.SelectedIndex<0)return;
                string field=Key();
                if(NoValue()){holder.Child=null;return;}
                if((field is "owner" or "phase" or "status" or "priority"||Custom(field)?.S("kind")=="single")&&Operator()!="has"){
                    choices=CardRequest("cardColumns",new O{["group"]=field}).List("columns").Where(c=>c.S("key")!="").ToList();
                    if(choices.Count>0){
                        int i=choices.FindIndex(x=>x.S("key")==value);
                        if(i<0)i=choices.FindIndex(x=>x.S("title")==value);
                        if(i<0&&value!=""){
                            i=choices.Count;
                            choices.Add(new O{["key"]=value,["title"]=value+"（当前无此选项）"});
                        }
                        var items=Choices(choices.Select(x=>x.S("title")),Math.Max(0,i),double.NaN);
                        if(value=="")value=choices[items.SelectedIndex].S("key");
                        items.SelectionChanged+=(_,_)=>value=choices[items.SelectedIndex].S("key");
                        holder.Child=items;return;
                    }
                }
                if(field=="due"&&Operator()!="has"){
                    var date=new DatePicker{SelectedDate=DateTime.TryParse(value,out var day)?day:value==""?DateTime.Today:null};
                    value=date.SelectedDate?.Iso()??"";
                    date.SelectedDateChanged+=(_,_)=>value=date.SelectedDate?.Iso()??"";
                    holder.Child=date;return;
                }
                var input=Input(value);input.TextChanged+=(_,_)=>value=input.Text.Trim();
                AutomationProperties.SetName(input,"筛选值");holder.Child=input;
            }
            void Operators(string selected){
                string field=Key();
                ops=[("eq","是"),("no","不是"),("blank","为空"),("filled","不为空")];
                if(field is "due" or "progress" or "id"){
                    ops.Add(("has","包含"));
                    ops.Add(("lt",field=="due"?"早于":"小于"));ops.Add(("gt",field=="due"?"晚于":"大于"));
                }else{
                    ops.Insert(0,("has","包含"));
                    if(field=="priority")ops.AddRange([("lt","低于"),("gt","高于")]);
                }
                if(field=="due")ops.AddRange([("today","今天"),("soon","未来 7 天"),("late","已逾期")]);
                comparison.ItemsSource=ops.Select(x=>x.label).ToArray();
                int index=ops.FindIndex(x=>x.key==selected);
                comparison.SelectedIndex=index>=0?index:field is "owner" or "phase" or "priority" or "status"||Custom(field)?.S("kind")=="single"?1:0;
            }
            comparison.SelectionChanged+=(_,_)=>ShowValue();
            key.SelectionChanged+=(_,_)=>{value="";Operators("");};
            Operators(rule.S("op"));
            O Current()=>new(){["key"]=Key(),["op"]=Operator(),["value"]=NoValue()?"":value};
            edits.Add(Current);
            line.Add(Btn("",()=>{rows.Children.Remove(line);edits.Remove(Current);PositionCardPanel();},"\uE711",0,"移除条件"),Dock.Right);
            line.Add(holder);
        }
        foreach(var rule in cardQuery.List("rules"))AddRule(rule);
        head.Add(Btn("添加条件",()=>{AddRule(new O());PositionCardPanel();},"\uE710"),Dock.Right);
        var footer=host.Add(new DockPanel{Margin=new(0,8,0,0)});
        footer.Add(Btn("应用筛选",()=>{
            var rules=edits.Select(get=>get()).ToArray();
            foreach(var rule in rules){
                if(rule.S("op") is "blank" or "filled" or "today" or "soon" or "late")continue;
                var value=rule.S("value").Trim();
                if(value==""){hint.Text="请补充筛选值，或使用「为空」。";hint.Foreground=Risk;return;}
                if(rule.S("key")=="progress"&&rule.S("op")!="has"){
                    if(!int.TryParse(ProgressEntry(value),out int n)||n<0||n>100){
                        hint.Text="进度请填写 0 至 100 的整数。";hint.Foreground=Risk;return;
                    }
                    rule["value"]=n.ToString(CultureInfo.InvariantCulture);
                }
            }
            cardQuery["filters"]=JsonSerializer.SerializeToNode(boxes.Where(b=>b.IsChecked==true).Select(b=>b.Tag));
            cardQuery["rules"]=new A(rules);cardQuery["any"]=any.SelectedIndex==1;
            Chrome();FocusContent();
        },"",1),Dock.Right);
        footer.Add(Btn("清除筛选",ClearCardFilters));
        ShowCardPanel(focus);
    }
    void OpenCardSort(FrameworkElement anchor)=>OpenCardSort(anchor,0);
    void OpenCardSort(FrameworkElement anchor,int focusIndex)
    {
        var host=OpenCardPanel(anchor,"排序",329);
        var keys=CardKeys().Concat(cardQuery.List("sort").Select(s=>s.S("key"))).Distinct().ToArray();
        var entries=new List<(ComboBox field,ComboBox direction)>();
        var rows=host.Add(new StackPanel());
        void AddItem(string key,bool descending){
            var line=rows.Add(Row());
            var field=line.Add(Choices(keys.Select(CardLabel),Math.Max(0,Array.IndexOf(keys,key)),139));
            var order=line.Add(Choices(["升序 ↑","降序 ↓"],descending?1:0,98));
            entries.Add((field,order));
            line.Add(Btn("",()=>{entries.Remove((field,order));rows.Children.Remove(line);PositionCardPanel();},"\uE711",0,"移除排序"));
        }
        foreach(var sort in cardQuery.List("sort"))AddItem(sort.S("key"),sort.B("descending"));
        if(entries.Count==0)AddItem("due",false);
        host.Add(Btn("添加次级排序",()=>{
            var unused=keys.FirstOrDefault(k=>entries.All(p=>keys[p.field.SelectedIndex]!=k));
            if(unused!=null){AddItem(unused,false);PositionCardPanel();}
        },"\uE710"));
        var hint=SmallHint(host,"从上到下依次比较，空值排在最后。");
        var footer=host.Add(new DockPanel{Margin=new(0,8,0,0)});
        footer.Add(Btn("应用排序",()=>{
            if(entries.Select(e=>e.field.SelectedIndex).Distinct().Count()!=entries.Count){
                hint.Text="一个字段只能排序一次。";hint.Foreground=Risk;return;
            }
            cardQuery["sort"]=new A(entries.Select(e=>(JsonNode)new O{["key"]=keys[e.field.SelectedIndex],["descending"]=e.direction.SelectedIndex==1}).ToArray());
            Chrome();FocusContent();
        },"",1),Dock.Right);
        footer.Add(Btn("手动顺序",()=>{cardQuery.Remove("sort");Chrome();FocusContent();}),Dock.Left);
        footer.Add(Btn("恢复原表顺序",()=>{cardQuery.Remove("sort");cardQuery.Remove("order");Chrome();FocusContent();}));
        ShowCardPanel(entries[focusIndex].field);
    }
}
