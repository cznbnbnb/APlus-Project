using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Media.Animation;

namespace APlus;

sealed partial class Editor
{
    bool boardView;
    internal bool ShowingKanban => boardView && State["cardLanes"]!=null && !Trial && !ReadOnlyMode;
    TextBox? cardSearch;
    FrameworkElement? cardFocus;
    Border cardAdd=null!,cardContent=null!;
    readonly Dictionary<string,FrameworkElement> cardLaneAdd=[];
    readonly List<CardList> cardLists=[];
    string cardMode="board",cardExtra="";
    (string Title,O Fields,Point? Position)? cardDraft;
    int cardLimit;
    // Business states get their own columns, but all active work counts toward the limit.
    int InProgressCount=>Tasks.Count(t=>t.S("lane")=="进行中");
    const string cardTip="单击改一项，双击看详情。Ctrl+Enter 连续添加，Esc 收起。";
    O cardQuery=new(),cardBoard=new();
    A personalCardViews=new();
    (O Task,string Column,Point Offset,bool Swipe)? draggedCard;
    HashSet<int> cardVisible=[];
    int hiddenSavedCard;
    string HiddenCardMessage=>$"已保存 #{hiddenSavedCard}，当前筛选条件未显示这张卡片。可清除筛选或按 Ctrl+Z 撤销。";
    string CardGroup=>cardQuery.S("group","status");
    string CardModeName=>cardMode switch {"list"=>"清单","free"=>"自由板","calendar"=>"交期日历",_=>"看板"};
    string CardLabel(string key)=>key switch {
        "title"=>"任务名称","status"=>"状态","owner"=>"负责人","due"=>"目标交期",
        "blocked"=>"受阻原因","priority"=>"优先级","progress"=>"进度","note"=>"备注",
        "phase"=>State["lanes"]==null?"阶段":"迭代","id"=>"编号","details"=>"任务详情",_=>LabelFor(key)
    };
    internal void FocusContent()
    {
        if(ShowingKanban)cardFocus?.Focus();else Board.Focus();
    }
    Action? restoreCardScope;
    void LeaveCardScope()
    {
        restoreCardScope?.Invoke();restoreCardScope=null;
    }
    internal void ShowCards(bool show,string view="table")
    {
        if(!Commit() || Trial || ReadOnlyMode)return;
        bool carry=!show&&ShowingKanban&&CardsFiltered;
        StopFollowing();Board.ClearPick();Board.AxisFocused=false;DismissFinder();relationId=0;
        if(show){
            LeaveCardScope();
            if(localKey=="card-scope"){localLayout=null;localName=localKey="";}
        }
        boardView=show;
        if(carry){
            // Reuse the report filter to retain real outline row numbers.
            // Snapshot membership, never reorder or modify the underlying plan.
            var before=(ReportIds,reportTitle,Filter,Query,ShowSearch,HideDone,Folded,Collapsed,Board.Y);
            var scope=cardVisible.ToHashSet();
            restoreCardScope=()=>{
                if(ReportIds==scope)(ReportIds,reportTitle,Filter,Query,ShowSearch,HideDone,Folded,Collapsed,Board.Y)=before;
            };
            ReportIds=scope;reportTitle=$"工作台范围 {scope.Count} 项";
            Filter=Query="";ShowSearch=HideDone=false;Folded=[];Collapsed=[];Board.Y=0;
            var fields=Edit("layout",null,"view",view).Obj("fields").Copy();
            SetLocalLayout(localLayout==null?"card-scope":localKey,localLayout==null?"工作台范围":localName,StyleData,new A(fields));
            Status($"{reportTitle} · 沿用原表行号，清除后退出范围。");
        }
        else if(!show && StyleData.S("view")!=view)LayoutChange("view",view);
        else {if(!show)Board.Recalc();Chrome();}
        FocusContent();
    }
    O CardRequest(string action,O request)
    {
        if(State["token"]!=null)request["token"]=State.S("token");
        else request["plan"]=Plan.Copy();
        return Request(action,request);
    }
    O MoveCardFields(int id,string group,string from,string to)
        =>CardRequest("cardMove",new O{["id"]=id,["group"]=group,["from"]=from,["to"]=to}).Obj("fields").Copy();

    internal bool CommitCard(O? task,string lane,params string[] fields)
    {
        var values=Edit("update",null,fields).Obj("fields").Copy();
        if(task.S("cardStatus")!=lane)values["status"]=lane;
        return SaveCardEdits(task,values);
    }
    // Only send the field the user chose. Structural edits, autosave, external
    // changes and undo all pass through the same transaction as the grid.
    bool SaveCardEdits(O? task,O fields,Point? position=null)
    {
        if(task!=null && fields.Count==0){CloseCardPanel();return true;}
        bool adding=task==null;
        if(task.S("actual")!="" && (fields["status"]!=null&&fields.S("status")!="已完成"||
                                   fields["progress"]!=null&&fields.I("progress")<100)){
            if(!Confirm($"重新打开这张卡片将清除实际完工日 {task.S("actual")}。继续吗？"))return false;
            fields["actual"]="auto";
        }
        var edit=Edit(adding?"add":"update",task?.I("id"));
        edit["fields"]=fields.Copy();
        int id=adding?Plan.I("nextId"):task.I("id");
        if(!adding)SelectTaskOnly(id);
        bool named=adding&&Tasks.Count==0&&Title=="未命名项目";
        string label=named?"新建项目":adding?"新增卡片":"更新卡片";
        O[] edits=named?[Edit("project",null,"name",string.Concat(fields.S("title").Trim().EnumerateRunes().Take(90))),edit]:[edit];
        if(adding&&position is {} point){
            // Add and place in one history entry. The engine allocates the ID.
            var proposed=PreviewEdits(edits);
            id=(int)proposed.Arr("ids").Last()!;
            var workspace=CardWorkspace();
            workspace.Obj("positions")[id.ToString()]=CardPoint(point.X,point.Y);
            proposed.Obj("plan")["cardWorkspace"]=workspace;
            Adopt(proposed,label);
        }else if(!Change(label,edits))return false;
        if(adding)cardDraft=null;
        if(!cardVisible.Contains(id)){hiddenSavedCard=id;Status(HiddenCardMessage);}
        else if(cardLimit>0 && Items[id].S("lane")=="进行中" && InProgressCount>cardLimit)
            Status($"已保存 #{id}。进行中已超过上限 {cardLimit} 项，仍可继续。");
        FocusContent();
        return true;
    }

    // An explicit Details command or double-click opens the complete record.
    void EditCard(O? task=null,O? initial=null,Point? position=null)
    {
        if(!ShowingKanban)return;
        CloseCardPanel(false);
        var source=task??initial??new O();
        var states=CardRequest("cardColumns",new O{["group"]="status"}).List("columns")
            .Where(c=>c.B("enabled")||c.S("key")==source.S("cardStatus")).ToList();
        string current=source.S("cardStatus",source.S("status","未开始"));
        var w=Dialog(task==null?"新增卡片":"任务详情  ·  #"+task.I("id"),532);
        var body=new DockPanel{Margin=new(18,14,18,16)};
        w.Content=body;
        var buttons=body.Add(new DockPanel{LastChildFill=false,Margin=new(0,14,0,0)},Dock.Bottom);
        var panel=new StackPanel();
        body.Add(new ScrollViewer{Content=panel,VerticalScrollBarVisibility=ScrollBarVisibility.Auto});
        panel.Add(Text("任务名称",12.5,Ink,true));
        var title=panel.Add(Input(source.S("title")));title.MaxLength=500;title.Margin=new(0,5,0,0);
        var grid=panel.Add(new UniformGrid{Columns=2,Margin=new(-5,0,-5,0)});
        T Pair<T>(string key,T control) where T:FrameworkElement{
            var pair=grid.Add(new StackPanel{Margin=new(5,10,5,0)});
            pair.Add(Text(CardLabel(key),12.5,Ink,true)).Margin=new(0,0,0,4);
            AutomationProperties.SetName(control,CardLabel(key));return pair.Add(control);
        }
        var owner=Pair("owner",Input(source.S("owner")));owner.ToolTip="多人请用顿号分隔";
        var phase=Pair("phase",Input(source.S("phase")));phase.IsEnabled=source.I("parentId")==0;
        var statusBox=Pair("status",Choices(states.Select(x=>x.S("title")),states.FindIndex(x=>x.S("key")==current),double.NaN));
        var progress=Pair("progress",Input(source.S("progress",current=="已完成"?"100":current=="未开始"?"0":"")));
        progress.ToolTip="0 至 100，留空为待估";
        string[] priorities=["高","中","低",""];
        var priority=Pair("priority",Choices(["高","中","低","无优先级"],Array.IndexOf(priorities,source.S("priority")),double.NaN));
        var due=Pair("due",new DatePicker{SelectedDate=source.S("due")==""?null:source.Day("due")});
        due.ToolTip="只改目标交期，不移动甘特条";
        panel.Add(Text("受阻原因",12.5,Ink,true)).Margin=new(0,10,0,4);
        var blocked=panel.Add(Input(source.S("blocked")));blocked.IsEnabled=current!="已完成";
        panel.Add(Text("备注",12.5,Ink,true)).Margin=new(0,10,0,4);
        var note=panel.Add(Input(source.S("note")));
        note.AcceptsReturn=true;note.Height=66;note.TextWrapping=TextWrapping.Wrap;
        note.VerticalContentAlignment=VerticalAlignment.Top;note.VerticalScrollBarVisibility=ScrollBarVisibility.Auto;
        List<(string key,string value,TextBox input)> extra=[];
        foreach(var field in Plan.Obj("fields").List("columns")){
            string key=field.S("id"),value=task!=null?Raw(task,key):source.S(key);
            if(task==null&&value!="")value=field.List("options").FirstOrDefault(o=>o.S("id")==value).S("name",value);
            panel.Add(Text(field.S("name"),12.5,Ink,true)).Margin=new(0,10,0,4);
            var control=panel.Add(Input(value));extra.Add((key,value,control));
            if(field.S("kind")!="text")control.ToolTip=string.Join("、",field.List("options").Where(o=>!o.B("disabled")).Select(o=>o.S("name")));
        }
        var hint=SmallHint(panel,"",Warn);
        string StateKey()=>states[statusBox.SelectedIndex].S("key");
        statusBox.SelectionChanged+=(_,_)=>{
            string key=StateKey();
            blocked.IsEnabled=key!="已完成";
            progress.Text=key switch{"已完成"=>"100","未开始"=>"0",_=>source.I("progress") is >0 and <100?source.S("progress"):""};
            hint.Text=!blocked.IsEnabled&&blocked.Text!=""?"完成后将清除受阻原因。":"";
        };
        void SaveCard(){
            if(string.IsNullOrWhiteSpace(title.Text)){title.Focus();return;}
            var values=initial?.Copy()??new O();
            void Update(string key,string value){
                if(task==null||source.S(key)!=value)values[key]=value;
            }
            Update("title",title.Text.Trim());Update("owner",owner.Text.Trim());
            if(phase.IsEnabled)Update("phase",phase.Text.Trim());
            Update("note",note.Text);Update("priority",priorities[priority.SelectedIndex]);
            Update("due",due.SelectedDate?.Iso()??"");
            var entry=progress.Text.Trim().TrimEnd('%','％');
            if(entry!=""&&(!int.TryParse(entry,out int value)||value<0||value>100)){
                hint.Text="进度请输入 0 至 100 之间的整数。";progress.Focus();return;
            }
            string state=StateKey();
            if(entry!=source.S("progress")){
                values["progress"]=entry==""?"0":entry;
                if(state is "未开始" or "进行中" or "已完成")
                    state=entry=="100"?"已完成":entry=="0"?"未开始":"进行中";
            }
            if(state!=current||task==null||entry==""&&values["progress"]!=null)values["status"]=state;
            if(state!="已完成")Update("blocked",blocked.Text.Trim());
            foreach(var item in extra)if(item.input.Text!=item.value)values[item.key]=item.input.Text;
            if(SaveCardEdits(task,values,position))w.DialogResult=true;
        }
        var save=buttons.Add(Btn(task==null?"添加":"保存",SaveCard,"",1),Dock.Right);
        save.IsEnabled=!string.IsNullOrWhiteSpace(title.Text);
        title.TextChanged+=(_,_)=>save.IsEnabled=!string.IsNullOrWhiteSpace(title.Text);
        buttons.Add(Btn("取消",()=>w.DialogResult=false,"",3),Dock.Right);
        if(task!=null)buttons.Add(Btn("删除卡片",()=>{SelectTaskOnly(task.I("id"));Delete();if(!Items.ContainsKey(task.I("id")))w.DialogResult=true;}));
        w.Loaded+=(_,_)=>{title.Focus();title.SelectAll();};
        w.PreviewKeyDown+=(_,e)=>{
            if(e.Key==Key.Escape){w.DialogResult=false;e.Handled=true;}
            if(e.Key==Key.Enter && Keyboard.FocusedElement is TextBox box && box!=note){e.Handled=true;Run(SaveCard);}
        };
        w.ShowDialog();
    }


    // Only materialize the visible cards. The same row renderer is reused for
    // the list, the free canvas and every column of the board.
    sealed class CardList(Editor doc,string column,bool compact,bool calendar) : ListBox
    {
        protected override void PrepareContainerForItemOverride(DependencyObject element,object item)
        {
            base.PrepareContainerForItemOverride(element,item);
            var row=(ListBoxItem)element;
            row.Padding=new(0);row.Margin=new(0,0,0,compact?1:Design.Layout.Kanban.CardGap);row.BorderThickness=new(0);
            row.HorizontalContentAlignment=HorizontalAlignment.Stretch;
            row.Content=calendar?doc.CalendarEvent((O)item,column,row):doc.Card((O)item,column,row,compact);
        }
        protected override void ClearContainerForItemOverride(DependencyObject element,object item)
        {
            ((ListBoxItem)element).Content=null;
            base.ClearContainerForItemOverride(element,item);
        }
    }
    static bool CardOverdue(O task)=>task.I("progress")<100 && task["due"]!=null && task.Day("due")<DateTime.Today;
    static string DueText(O task)
    {
        if(task["due"]==null)return "设交期";
        var day=task.Day("due");return day==DateTime.Today?"今天":day==DateTime.Today.AddDays(1)?"明天":day.ToString("M/d");
    }
    Brush CardColor(string key)=>key switch {"未开始"=>Sub,"进行中"=>Blue,"已完成"=>Done,"高"=>Warn,
        _=>Plan.Obj("fields").List("business").FirstOrDefault(c=>c.S("id")==key).I("color",-1) switch {
            0=>Blue,1=>Done,2=>Warn,3=>Risk,4=>C(0x7441bc,0xc19aee),_=>Sub
        }};
    Border Card(O task,string column,ListBoxItem? row=null,bool compact=false)
    {
        int id=task.I("id");
        string lane=task.S("lane"),state=task.S("cardStatus"),title=task.S("title"),phase=task.S("phase");
        Brush color=CardColor(state);
        bool done=lane=="已完成",todo=lane=="未开始";
        var box=new Border{Height=compact?47:Design.Layout.Kanban.CardHeight,Padding=compact?new(11,6,11,6):new(10,7,10,7),
            CornerRadius=new(compact?4:9),BorderThickness=new(1),BorderBrush=SelectedIDs.Contains(id)?Blue:compact?Lines:Rule,
            Background=Paper,Cursor=Cursors.Hand,Tag=id};
        var body=new DockPanel();box.Child=body;
        List<ActionButton> fields=[];
        ActionButton Field(string key,string text,Brush brush,double width=double.NaN,double size=11.5,bool bold=false){
            ActionButton? button=null;
            var content=Text(text,size,brush,bold);
            button=new ActionButton(()=>{SelectTaskOnly(id);QuickCard(task,key,button!);}){
                Child=content,Height=24,Width=width,BorderThickness=new(1),Background=Brushes.Transparent,Focusable=true,
                BorderBrush=Brushes.Transparent,Padding=new(3,0,3,0),Tag=key,CornerRadius=new(5),VerticalAlignment=VerticalAlignment.Center};
            string name=CardLabel(key);
            button.ToolTip=key=="details"?"打开完整任务 · 双击卡片":name+" · "+(key=="status"?Raw(task,key):key=="due"?task.S(key,"未设置"):text);
            AutomationProperties.SetName(button,$"#{id} {name}");
            button.MouseEnter+=(_,_)=>button.Background=Light;
            button.MouseLeave+=(_,_)=>button.Background=Brushes.Transparent;
            button.GotKeyboardFocus+=(_,_)=>button.BorderBrush=Blue;
            button.LostKeyboardFocus+=(_,_)=>button.BorderBrush=Brushes.Transparent;
            fields.Add(button);
            return button;
        }
        var top=compact?body:body.Add(new DockPanel{Height=26},Dock.Top);
        var lower=compact?body:body.Add(new DockPanel{Height=28},Dock.Bottom);
        var middle=compact?body:body.Add(new DockPanel{Height=28,Margin=new(0,4,0,0)},Dock.Top);
        var indicator=top.Add(Field("status",done?"●":todo?"○":"◐",color,compact?CompactWidth("status"):23,14,true));
        ((TextBlock)indicator.Child).TextAlignment=TextAlignment.Center;
        var detail=top.Add(Field("details","\uE8A7",Sub,24,12),Dock.Right);
        ((TextBlock)detail.Child).FontFamily=Symbols;
        var action=lower.Add(Btn(todo?"开始":done?"重开":"完成",()=>CommitCard(task,done||todo?"进行中":"已完成"),"",todo?2:0),Dock.Right);
        action.Height=25;action.Width=51;action.Padding=new(4,0,4,0);action.ToolTip=action.ToolTip+" · "+title;
        if(!done&&!todo){
            action.Background=C(0xe4f7f2,0x1e3b37);
            ((StackPanel)action.Child).Children.OfType<TextBlock>().First().Foreground=Done;
        }
        if(compact){
            string key=task.S("blocked")==""?"note":"blocked";
            var notes=lower.Add(Field(key,key=="blocked"?"受阻":task.S("note")==""?"＋":"备注",key=="blocked"?Warn:Sub,CompactWidth("note")),Dock.Right);
            notes.ToolTip=task.S(key)==""?"添加备注":task.S(key);
            ((TextBlock)notes.Child).TextAlignment=TextAlignment.Center;
        }
        var progress=lower.Add(Field("progress",task["progress"]==null?"待估":task.S("progress")+"%",color,compact?CompactWidth("progress"):48,12,true),Dock.Right);
        ((TextBlock)progress.Child).TextAlignment=TextAlignment.Center;
        var owner=task.S("owner");
        var people=Field("owner",owner==""?"未指派":owner,Sub,compact?CompactWidth("owner"):double.NaN,12);
        var owners=new DockPanel();
        var initial=owners.Add(new Border{Width=21,Height=21,Background=owner==""?Stage:Light,Margin=new(0,0,6,0),CornerRadius=new(11)});
        var icon=Text(owner==""?"\uE77B":StringInfo.GetNextTextElement(owner),11,owner==""?Sub:Blue,true);
        if(owner=="")icon.FontFamily=Symbols;
        icon.TextAlignment=TextAlignment.Center;initial.Child=icon;
        owners.Add(Text(owner==""?"未指派":owner,12,Sub));people.Child=owners;
        if(!compact)lower.Add(people);
        var due=middle.Add(Field("due",DueText(task),CardOverdue(task)?Risk:task.Day("due")==DateTime.Today&&!done?Blue:Sub,compact?CompactWidth("due"):65),Dock.Right);
        ((TextBlock)due.Child).TextAlignment=compact?TextAlignment.Center:TextAlignment.Right;
        if(compact)lower.Add(people,Dock.Right);
        var priority=task.S("priority");
        var flag=middle.Add(Field("priority",priority==""?"优先级":"⚑ "+priority,priority switch {"高"=>Warn,"中"=>Blue,_=>Sub},compact?CompactWidth("priority"):57),Dock.Right);
        ((TextBlock)flag.Child).TextAlignment=TextAlignment.Center;
        if(priority=="高"){flag.Background=Sand;flag.MouseLeave+=(_,_)=>flag.Background=Sand;}
        middle.Add(Field("phase",phase==""?"未设"+CardLabel("phase"):phase,Sub,compact?CompactWidth("phase"):double.NaN),compact?Dock.Right:Dock.Left);
        if(!compact){
            var text=body.Add(new DockPanel());
            var note=task.S("note").ReplaceLineEndings(" ");
            if(task.S("blocked")!="")text.Add(Field("blocked","受阻 · "+task.S("blocked"),Warn));
            else{
                var field=Custom(cardExtra);
                if(field!=null){
                    string shown=Raw(task,cardExtra);
                    text.Add(Field(cardExtra,field.S("name")+" · "+(shown==""?"未填写":shown),Blue,note==""?double.NaN:135));
                }
                string business=state==lane?"":Raw(task,"status")+"  ";
                if(field==null||note!="")text.Add(Field("note",business+(note==""?"添加备注":note),Sub));
            }
        }
        top.Add(Field("title",title,Ink,double.NaN,14,!compact));
        AutomationProperties.SetName(box,$"#{id} {title} · {Raw(task,"status")}");
        CardGestures(box,task,column,row,fields);
        return box;
    }
    readonly HashSet<Border> realizedCards=[];
    void RefreshCardSelection()
    {
        foreach(var box in realizedCards)box.BorderBrush=SelectedIDs.Contains((int)box.Tag)?Blue:Rule;
        if(SelectedIDs.Count>1)Status($"已选 {SelectedIDs.Count} 项，可"+(cardMode=="free"?"叠放或":"")+"在「更多」中批量修改。");
    }
    void CardGestures(Border box,O task,string column,ListBoxItem? row,List<ActionButton> fields)
    {
        int id=task.I("id");
        box.Loaded+=(_,_)=>{realizedCards.Add(box);box.BorderBrush=SelectedIDs.Contains(id)?Blue:Rule;};
        box.Unloaded+=(_,_)=>realizedCards.Remove(box);
        box.Focusable=row==null;
        Point start=default;
        bool twice=false;
        ActionButton? pressed=null;
        void Select(){
            SelectTaskOnly(id);
            if(row!=null){row.IsSelected=true;row.Focus();}
            else {cardFocus=box;box.Focus();}
            RefreshCardSelection();
        }
        box.MouseLeftButtonDown+=(_,e)=>{
            e.Handled=true;
            if((Keyboard.Modifiers&(ModifierKeys.Control|ModifierKeys.Shift))!=0){
                foreach(var list in cardLists)list.SelectedIndex=-1;
                int first=rangeAnchor;
                SelectTask(id,toggle:true);
                if(SelectedIDs.Contains(first))rangeAnchor=first;
                RefreshCardSelection();return;
            }
            Select();
            start=e.GetPosition(box);
            twice=e.ClickCount==2;
            pressed=fields.FirstOrDefault(f=>new Rect(f.RenderSize).Contains(e.GetPosition(f)));
            box.CaptureMouse();
        };
        box.MouseMove+=(_,e)=>{
            if(!box.IsMouseCaptured||e.LeftButton!=MouseButtonState.Pressed||(start-e.GetPosition(box)).Length<5)return;
            box.ReleaseMouseCapture();
            DragCard(box,task,column,start,pressed!=null);
        };
        box.MouseLeftButtonUp+=(_,e)=>{
            if(!box.IsMouseCaptured)return;
            box.ReleaseMouseCapture();e.Handled=true;
            if(!new Rect(box.RenderSize).Contains(e.GetPosition(box)))return;
            if(twice)Run(()=>EditCard(task));
            else if(pressed!=null)Run(()=>QuickCard(task,(string)pressed.Tag,pressed));
        };
        box.MouseRightButtonUp+=(_,e)=>{
            e.Handled=true;Select();
            var actions=new List<(string,Action)>{("任务详情",()=>EditCard(task))};
            foreach(var key in new[]{"status","owner","priority","phase","progress","due","blocked","note"}
                    .Concat(Plan.Obj("fields").List("columns").Select(f=>f.S("id")))){
                if(key=="blocked"&&task.S("lane")=="已完成")continue;
                actions.Add((CardLabel(key),()=>QuickCard(task,key,box)));
            }
            actions.Add(("-",()=>{}));actions.Add(("删除卡片",Delete));Pop(actions.ToArray());
        };
        SignalCard(box,id);
    }
    void DragCard(FrameworkElement source,O task,string column,Point start,bool swipe)
    {
        draggedCard=(task,column,start,swipe);
        try{DragDrop.DoDragDrop(source,new DataObject("APlus.ProjectCard",task.I("id")),DragDropEffects.Move);}
        finally{draggedCard=null;}
    }
    HashSet<int> changedCards=[];
    long changedAt;
    void SignalCard(Border card,int id)
    {
        if(!changedCards.Contains(id)||Environment.TickCount64-changedAt>900||!SystemParameters.ClientAreaAnimation||SystemParameters.IsRemoteSession)return;
        if(card.Background is SolidColorBrush fill){
            var highlight=fill.Clone();
            card.Background=highlight;
            highlight.BeginAnimation(SolidColorBrush.ColorProperty,new ColorAnimation(Sand.Color,fill.Color,TimeSpan.FromMilliseconds(780)){FillBehavior=FillBehavior.Stop});
        }
        card.BeginAnimation(OpacityProperty,new DoubleAnimation(.63,1,TimeSpan.FromMilliseconds(190)){FillBehavior=FillBehavior.Stop});
    }


    void Kanban(DockPanel bar,DockPanel foot)
    {
        if(CardGroup.StartsWith("field-")&&Custom(CardGroup)?.S("kind")!="single")cardQuery["group"]="status";
        if(cardExtra!=""&&Custom(cardExtra)==null)cardExtra="";
        cardLists.Clear();cardLaneAdd.Clear();
        var tools=bar.Add(Row());
        cardAdd=tools.Add(Btn("新增卡片",()=>QuickAddCard(),"\uE710",1,"先写标题，回车连续添加   Ctrl+Enter"));
        tools.Add(Btn("",()=>Undo(),"\uE7A7",0,"撤销   Ctrl+Z")).IsEnabled=undo.Count>0;
        tools.Add(Btn("",()=>Undo(true),"\uE7A6",0,"重做   Ctrl+Y")).IsEnabled=redo.Count>0;
        var finder=tools.Add(new Grid{Margin=new(9,0,0,0)});
        cardSearch=finder.Add(Input(cardQuery.S("text")));
        cardSearch.Height=30;
        var prompt=finder.Add(Text("搜索任务、负责人或 #编号",12,Sub));
        prompt.IsHitTestVisible=false;prompt.Margin=new(10,0,0,0);
        AutomationProperties.SetName(cardSearch,"搜索卡片");
        var modes=bar.Add(Row(),Dock.Right);
        foreach(var (mode,label,icon) in new[]{("list","清单","\uE8FD"),("board","看板","\uE8A9"),("table","表格","\uE80A"),
                ("free","自由板","\uE8A5"),("gantt","甘特图","\uE9D2"),("calendar","日历","\uE787")}){
            modes.Add(Btn(label,()=>{
                if(mode is "table" or "gantt"){ShowCards(false,mode);return;}
                cardMode=mode;Chrome();FocusContent();
            },icon,mode==cardMode?2:0));
        }
        // Resize in place so an open field editor and IME composition survive.
        void FitModes(double width){
            bool compact=width<1076;
            finder.Width=compact?170:237;
            foreach(Border button in modes.Children){
                button.Padding=compact?new(8,0,8,0):new(11,0,11,0);
                ((StackPanel)button.Child).Children[0].Visibility=compact?Visibility.Collapsed:Visibility.Visible;
            }
        }
        FitModes(Shell.ActualWidth-24);
        bar.SizeChanged+=(_,e)=>{if(e.WidthChanged)FitModes(e.NewSize.Width);};
        bar.Add(new Border());
        cardLocate=foot.Add(Btn("定位改动",LocateCardChange,"\uE721",2,"查看下一张发生变化的卡片"),Dock.Right);
        cardLocate.Height=27;UpdateCardNotice();
        status=foot.Add(Text("",11.5,Sub));Status(message);
        CloudStrip();
        var line=this.Add(new DockPanel{LastChildFill=true,Height=40,Margin=new(15,1,14,0)},Dock.Top);
        CardTools(line);CardConditions();
        var surface=this.Add(new Grid{ClipToBounds=true});
        cardContent=surface.Add(new Border{Margin=new(10,6,10,8)});
        cardLayer=surface.Add(new Canvas());
        cardLayer.Unloaded+=(sender,_)=>{if(sender==cardLayer)CloseCardPanel(false);};
        cardLayer.SizeChanged+=(_,_)=>PositionCardPanel();
        var box=cardSearch;
        void FilterCards(){
            cardQuery["text"]=box.Text;prompt.Visibility=box.Text==""?Visibility.Visible:Visibility.Collapsed;
            RenderCards();
        }
        box.TextChanged+=(_,_)=>FilterCards();
        box.PreviewKeyDown+=(_,e)=>{
            if(e.Key==Key.Escape){box.Clear();FocusContent();e.Handled=true;}
            if(e.Key==Key.Enter && cardLists.FirstOrDefault(l=>l.HasItems) is {} first){
                first.SelectedIndex=0;first.ScrollIntoView(first.SelectedItem);first.Focus();e.Handled=true;
            }
        };
        FilterCards();
    }
    void CopyCardTitles(Action<string> copy)
    {
        // Match paste order, not selection order or the duplicated faces in owner lanes.
        var titles=Ids(cardBoard.Arr("ids")).Where(SelectedIDs.Contains).Distinct()
            .Select(id=>Items[id].S("title").Replace('\t',' ').ReplaceLineEndings(" ")).ToArray();
        if(titles.Length==0){Status("请先选中需要复制的任务。");return;}
        copy(string.Join(Environment.NewLine,titles));
        Status($"已复制 {titles.Length} 项任务名称。");
    }
    void LimitCardSelection()
    {
        SelectedIDs.IntersectWith(cardVisible);
        if(!SelectedIDs.Contains(Selected))Selected=SelectedIDs.FirstOrDefault();
        if(!SelectedIDs.Contains(rangeAnchor))rangeAnchor=Selected;
    }
    void RenderCards()
    {
        CloseCardPanel(false);
        cardBoard=CardRequest("cardBoard",new O{["view"]=cardQuery.Copy()});
        var ids=Ids(cardBoard.Arr("ids"));
        cardVisible=ids.ToHashSet();
        if(hiddenSavedCard!=0 && (!Items.ContainsKey(hiddenSavedCard)||cardVisible.Contains(hiddenSavedCard))){
            if(message==HiddenCardMessage)Status();
            hiddenSavedCard=0;
        }
        LimitCardSelection();
        cardFocus=cardAdd;cardLists.Clear();cardLaneAdd.Clear();
        cardContent.Child=null;
        if(cardMode!="free"){freeScroll=null;freeFaces.Clear();stackRoot.Clear();stackTurns.Clear();}
        cardCount.Text=(ids.Length==Tasks.Count?"共 "+ids.Length:"显示 "+ids.Length+" / "+Tasks.Count)+" 项";
        RefreshConditions();
        cardClear.Visibility=CardsFiltered?Visibility.Visible:Visibility.Collapsed;
        switch(cardMode){
            case "board":
                cardContent.Child=ColumnsView();break;
            case "list":
                cardContent.Child=ListCards(ids);break;
            case "free":
                cardContent.Child=FreeCards(ids);break;
            case "calendar":
                cardContent.Child=CalendarCards(ids);break;
        }
        if(ids.Length==0&&CardsFiltered)Status("没有符合条件的任务。清除筛选后可查看全部任务。");
        else if(message.StartsWith("没有符合条件"))Status();
    }
    FrameworkElement EmptyCards()
    {
        var button=Btn(CardsFiltered?"暂无匹配，清除筛选":"记下第一件事",()=>{
            if(CardsFiltered)ClearCardFilters();else QuickAddCard();
        },CardsFiltered?"\uE711":"\uE710",2);
        button.HorizontalAlignment=HorizontalAlignment.Center;return button;
    }
    CardList CardsList(int[] ids,string column,bool compact,bool calendar=false)
    {
        var list=new CardList(this,column,compact,calendar){Background=Brushes.Transparent,BorderThickness=new(0),ItemContainerStyle=ListRow,AllowDrop=true};
        cardLists.Add(list);
        ScrollViewer.SetHorizontalScrollBarVisibility(list,ScrollBarVisibility.Disabled);
        VirtualizingPanel.SetVirtualizationMode(list,VirtualizationMode.Recycling);
        list.SelectionChanged+=(_,e)=>{
            if(list.SelectedItem is not O row)return;
            foreach(var other in cardLists)if(other!=list)other.SelectedIndex=-1;
            SelectTaskOnly(row.I("id"));cardFocus=list;RefreshCardSelection();
        };
        list.PreviewKeyDown+=(_,e)=>{
            if(Keyboard.FocusedElement is ActionButton)return;
            if(list.SelectedItem is O row && e.Key is Key.Enter or Key.Space){
                e.Handled=true;Run(()=>EditCard(row));
            }
        };
        var entries=ids.Select(id=>Items[id]).ToList();
        list.ItemsSource=entries;
        if(entries.Contains(Task!) && cardFocus==cardAdd){
            if(SelectedIDs.Count==1)list.SelectedItem=Task;
            cardFocus=list;list.ScrollIntoView(Task);
        }
        if(calendar)return list;
        list.DragOver+=(_,e)=>{
            if(draggedCard is not {} drag||drag.Column!=column)return;
            e.Handled=true;
            bool sorting=cardQuery.Arr("sort").Count>0;
            e.Effects=sorting?DragDropEffects.None:DragDropEffects.Move;
            Status(sorting?"已有自动排序，清除排序后可手动调整顺序。":"只调整当前视图的顺序，不移动原表任务。");
        };
        list.Drop+=(_,e)=>{
            if(draggedCard is not {} drag||drag.Column!=column)return;
            e.Handled=true;
            if(cardQuery.Arr("sort").Count!=0)return;
            var order=cardQuery.Arr("order").Count==0?Tasks.Select(t=>t.I("id")).ToList():
                Ids(CardRequest("cardBoard",new O{["view"]=new O{["order"]=cardQuery.Arr("order").DeepClone()}}).Arr("ids")).ToList();
            int from=drag.Task.I("id");
            order.Remove(from);
            var last=ids.LastOrDefault(id=>id!=from);
            if(last==0)return;
            int slot=order.IndexOf(last)+1;
            if(ItemsControl.ContainerFromElement(list,e.OriginalSource as DependencyObject) is ListBoxItem {Content:Border {Tag:int target}} item){
                if(target==from)return;
                slot=order.IndexOf(target)+(e.GetPosition(item).Y>item.ActualHeight/2?1:0);
            }
            if(slot<0)return;
            order.Insert(slot,from);
            cardQuery["order"]=JsonSerializer.SerializeToNode(order);
            RenderCards();
            Status("已调整当前视图的手动顺序，可在「排序」里恢复原表顺序。");
        };
        return list;
    }
    int firstCardColumn;
    string lastCardGroup="";
    FrameworkElement ColumnsView()
    {
        var lanes=cardBoard.List("columns").ToList();
        int running=cardLimit>0?InProgressCount:0;
        var board=new DockPanel();
        var navigation=board.Add(new DockPanel{Margin=new(6,5,6,0),Height=28},Dock.Bottom);
        var columns=board.Add(new UniformGrid{Rows=1});
        int size=Math.Clamp((int)((Shell.ActualWidth-26)/273),3,12);
        if(lastCardGroup!=CardGroup){firstCardColumn=0;lastCardGroup=CardGroup;}
        if(lanes.Count>size){
            var selected=Selected;
            int target=selected>0?lanes.FindIndex(l=>l.Arr("ids").Any(value=>value!.GetValue<int>()==selected)):-1;
            if(target<0&&CardsFiltered)target=lanes.FindIndex(l=>l.Arr("ids").Count>0);
            if(target>=0&&(target<firstCardColumn||target>=firstCardColumn+size))firstCardColumn=target;
        }
        var range=navigation.Add(Text("",11.5,Sub,true));
        range.Margin=new(4,0,12,0);
        Border back=null!,next=null!;
        var scroll=new ScrollBar{Orientation=Orientation.Horizontal,SmallChange=1,VerticalAlignment=VerticalAlignment.Center};
        next=navigation.Add(Btn("",()=>Show(firstCardColumn+1),"\uE76C",0,"下一列"),Dock.Right);
        back=navigation.Add(Btn("",()=>Show(firstCardColumn-1),"\uE76B",0,"上一列"),Dock.Right);
        navigation.Add(scroll);
        AutomationProperties.SetName(scroll,"看板分列");
        // Realize a screenful of lanes only. A project can have thousands
        // of phases or assignees, each with its own virtualized list.
        void Show(int offset){
            CloseCardPanel(false);
            cardFocus=cardAdd;cardLists.Clear();cardLaneAdd.Clear();columns.Children.Clear();
            navigation.Visibility=lanes.Count>size?Visibility.Visible:Visibility.Collapsed;
            int limit=Math.Max(0,lanes.Count-size);
            firstCardColumn=Math.Clamp(offset,0,limit);
            columns.Columns=Math.Min(size,lanes.Count);
            range.Text=$"第 {firstCardColumn+1} – {firstCardColumn+columns.Columns} 列，共 {lanes.Count} 列";
            back.IsEnabled=firstCardColumn>0;next.IsEnabled=firstCardColumn<limit;
            scroll.Maximum=limit;scroll.LargeChange=scroll.ViewportSize=size;scroll.Value=firstCardColumn;
            foreach(var lane in lanes.Skip(firstCardColumn).Take(size))CardColumn(columns,lane,running);
        }
        scroll.Scroll+=(_,e)=>{int offset=(int)Math.Round(e.NewValue);if(offset!=firstCardColumn)Show(offset);};
        board.SizeChanged+=(_,e)=>{
            int count=Math.Clamp((int)(e.NewSize.Width/273),3,12);
            if(count==size||cardContent.Child!=board)return;
            size=count;Show(firstCardColumn);
        };
        board.PreviewMouseWheel+=(_,e)=>{
            if(Keyboard.Modifiers!=ModifierKeys.Shift||lanes.Count<=size)return;
            e.Handled=true;Show(firstCardColumn+(e.Delta>0?-1:1));
        };
        Show(firstCardColumn);
        return board;
    }
    void CardColumn(UniformGrid columns,O lane,int running)
    {
        string key=lane.S("key"),name=lane.S("title");
        var ids=Ids(lane.Arr("ids"));
        var color=CardGroup=="status"?CardColor(key):Blue;
        var panel=new DockPanel();
        var column=columns.Add(new Border{Child=panel,Background=Rail,CornerRadius=new(11),BorderThickness=new(2),
            Margin=new(Design.Layout.Kanban.ColumnGap/2,0,Design.Layout.Kanban.ColumnGap/2,0),Padding=new(8,0,8,6),AllowDrop=true});
        var header=panel.Add(new DockPanel{Height=Design.Layout.Kanban.HeaderHeight},Dock.Top);
        var plus=header.Add(Btn("",()=>QuickAddCard(cardLaneAdd[key],key),"\uE710",0,"在「"+name+"」新增卡片"),Dock.Right);
        plus.IsEnabled=lane.B("enabled");cardLaneAdd[key]=plus;
        header.Add(Text(key switch {"未开始"=>"○","进行中"=>"◐","已完成"=>"●",_=>"•"},16,color,true)).Margin=new(4,0,9,0);
        bool limited=CardGroup=="status"&&key=="进行中"&&cardLimit>0;
        var count=Text(ids.Length+(limited?$" · 共 {running} / {cardLimit}":""),11.5,limited&&running>cardLimit?Risk:color,true);
        if(limited)count.ToolTip="全项目进行中 "+running+" 项，提醒上限 "+cardLimit;
        header.Add(new Border{Height=21,Background=Paper,CornerRadius=new(7),Child=count,Margin=new(6,0,0,0),Padding=new(7,0,7,0)},Dock.Right);
        header.Add(Text(name,14,Ink,true)).ToolTip=name;
        var area=panel.Add(new Grid());
        var list=area.Add(CardsList(ids,key,false));
        AutomationProperties.SetName(list,name);
        if(ids.Length==0){
            string caption=!lane.B("enabled")?"已停用":CardsFiltered?"没有匹配的卡片":key switch{
                "未开始"=>"添加第一个待办","进行中"=>"开始时，把待办拖到这里","已完成"=>"完成的任务会留在这里",_=>"添加任务"};
            var empty=area.Add(Btn(caption,()=>QuickAddCard(plus,key),CardsFiltered?"":"\uE710"));
            empty.Height=Design.Layout.Kanban.CardHeight;empty.VerticalAlignment=VerticalAlignment.Top;
            empty.IsEnabled=lane.B("enabled")&&!CardsFiltered;
        }
        column.DragOver+=(_,e)=>{
            if(draggedCard is not {} drag)return;
            e.Handled=true;e.Effects=drag.Column==key||!lane.B("enabled")?DragDropEffects.None:DragDropEffects.Move;
            column.BorderBrush=e.Effects==DragDropEffects.Move?color:Brushes.Transparent;
            if(e.Effects==DragDropEffects.Move){
                if(CardGroup=="owner"&&Parts(drag.Task.S("owner")).Length>1)
                    Status((key==""?$"移除「{drag.Column}」":$"将「{drag.Column}」换为「{name}」")+"，其他负责人保留。");
                else Status("将修改"+CardLabel(CardGroup)+"到「"+name+"」"+(CardGroup=="status"?"":"，状态不变"));
            }
        };
        column.DragLeave+=(_,_)=>column.BorderBrush=Brushes.Transparent;
        column.Drop+=(_,e)=>{
            column.BorderBrush=Brushes.Transparent;
            if(draggedCard is not {} drag||drag.Column==key||!lane.B("enabled"))return;
            e.Handled=true;
            Run(()=>SaveCardEdits(drag.Task,MoveCardFields(drag.Task.I("id"),CardGroup,drag.Column,key)));
        };
    }
}
