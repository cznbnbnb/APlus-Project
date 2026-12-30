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
    string cardTip=>pair!=null?"两边共用任务和筛选。拖动分隔线调整大小，双击等分。":cardMode=="free"?"拖到另一张卡中央停半秒，看到提示再松手。点张数展开，拖左侧手柄移动整叠。":"单击改一项，双击看详情。Ctrl+Enter 连续添加，Esc 收起。";
    O cardQuery=new(),cardBoard=new();
    A personalCardViews=new();
    (O Task,string Column,Point Offset,bool Swipe)? draggedCard;
    HashSet<int> cardVisible=[];
    bool locateCard;
    int blockedTask;
    string blockedEvent="";
    Border? jumpBlocker;
    internal static string ProgressAdvisory(O task)
    {
        var conflict=task.S("progressConflict");
        var note=task.S("progressTimingNote");
        return conflict!=""&&note!=""?conflict+"\n"+note:conflict+note;
    }
    // Only a single trailing percentage sign is notation. Preserve malformed
    // input for the editor, including when it is passed on to Details.
    static string ProgressEntry(string text)
    {
        var raw=text.Trim();
        if(raw.Length>1&&raw[^1] is '%' or '％')raw=raw[..^1].TrimEnd();
        return int.TryParse(raw,out int n)?n.ToString(CultureInfo.InvariantCulture):raw;
    }
    void LocateBlockers(FrameworkElement? anchor=null)
    {
        if(!Items.TryGetValue(blockedTask,out var task))return;
        int[] ids=Ids(task.Arr(blockedEvent+"Ids"));
        void Show(int id){
            if(ShowingKanban&&Items[id]["phaseSummary"]==null)QuickCard(Items[id],"status",anchor??jumpBlocker!,predecessorOf:blockedTask);
            else NavigateTo(id);
        }
        if(ids.Length<=1)Show(task.I(blockedEvent+"Id"));
        else Pop(ids.Select(id=>($"#{id}  {Items[id].S("title")}",(Action)(()=>Show(id)))).ToArray());
    }
    void BlockerButton(DockPanel foot)
    {
        jumpBlocker=foot.Add(Btn("定位前置",()=>LocateBlockers(),"\uE721",2),Dock.Right);
        jumpBlocker.Height=27;jumpBlocker.Visibility=Visibility.Collapsed;
    }
    // The engine supplies both the explanation and the task ID. Only guard
    // direct transitions here: a batch can also finish its own predecessor.
    internal static string? Constraint(O task,string status,int progress=-1)
    {
        if(progress==100||status=="已完成")return task.I("progress")==100?null:"finishBlocker";
        if(progress>task.I("progress")||status=="进行中"&&task.I("progress")==0&&task.S("status")!="进行中")
            return "startBlocker";
        return null;
    }
    internal bool ProgressAllowed(O task,string status,int progress=-1)
    {
        string? key=Constraint(task,status,progress);
        if(key==null||task[key]==null)return true;
        blockedTask=task.I("id");blockedEvent=key;
        string reason=task.S(key);
        Status(reason);this.status.Foreground=Risk;
        if(jumpBlocker!=null){
            var label=task.Arr(key+"Ids").Count>1?"查看前置 ﹀":"查看前置 #"+task.I(key+"Id");
            if(AutomationProperties.GetName(jumpBlocker)!=label){
                ((StackPanel)jumpBlocker.Child).Children.OfType<TextBlock>().Last().Text=label;
                AutomationProperties.SetName(jumpBlocker,label);
            }
            jumpBlocker.ToolTip=reason;
            jumpBlocker.Visibility=Visibility.Visible;
        }
        return false;
    }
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
    bool SaveCardEdits(O? task,O fields,Point? position=null,bool keepSelection=false)
    {
        if(task!=null && fields.Count==0){CloseCardPanel();return true;}
        if(task!=null&&!ProgressAllowed(task,fields.S("status"),fields.I("progress",-1)))return false;
        bool adding=task==null;
        if(task.S("actual")!="" && (fields["status"]!=null&&fields.S("status")!="已完成"||
                                   fields["progress"]!=null&&fields.I("progress")<100)){
            if(!Confirm($"重新打开这张卡片将清除实际完工日 {task.S("actual")}。继续吗？"))return false;
            fields["actual"]="auto";
        }
        var edit=Edit(adding?"add":"update",task?.I("id"));
        edit["fields"]=fields.Copy();
        int id=adding?Plan.I("nextId"):task.I("id");
        int origin=Selected;
        if(!adding&&!keepSelection)SelectTaskOnly(id);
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
        if(keepSelection && Selected!=origin && Items.ContainsKey(origin)){
            SelectTaskOnly(origin);
            RefreshCardSelection();
        }
        if(adding)cardDraft=null;
        if(!cardVisible.Contains(id)){hiddenSavedCard=id;Status(HiddenCardMessage);}
        else if(cardLimit>0 && Items[id].S("lane")=="进行中" && inProgressCount>cardLimit)
            Status($"已保存 #{id}。进行中已超过上限 {cardLimit} 项，仍可继续。");
        FocusContent();
        return true;
    }

    // An explicit Details command or double-click opens the complete record.
    void EditCard(O? task=null,O? initial=null,Point? position=null)
    {
        if(!ShowingKanban)return;
        CloseCardPanel(false);
        var source=task?.Copy()??new O();
        if(initial!=null)
            foreach(var (key,value) in initial)source[key]=value?.DeepClone();
        var states=CardRequest("cardColumns",new O{["group"]="status"}).List("columns")
            .Where(c=>(c.B("enabled")||c.S("key")==source.S("cardStatus"))&&
                (task.S("lane")!="已完成"||c.S("key") is "未开始" or "进行中" or "已完成")).ToList();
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
        if(task!=null&&ProgressAdvisory(task) is {Length:>0} advisory)SmallHint(panel,advisory,Warn);
        panel.Add(Text("受阻原因",12.5,Ink,true)).Margin=new(0,10,0,4);
        var blocked=panel.Add(Input(source.S("blocked")));blocked.IsEnabled=current!="已完成";
        panel.Add(Text("备注",12.5,Ink,true)).Margin=new(0,10,0,4);
        var note=panel.Add(Input(source.S("note")));
        AutomationProperties.SetName(note,"备注");
        note.AcceptsReturn=true;note.Height=66;note.TextWrapping=TextWrapping.Wrap;
        note.VerticalContentAlignment=VerticalAlignment.Top;note.VerticalScrollBarVisibility=ScrollBarVisibility.Auto;
        List<(string key,string value,TextBox input)> extra=[];
        foreach(var field in Plan.Obj("fields").List("columns")){
            string key=field.S("id"),value=task!=null?Raw(task,key):source.S(key);
            if(task==null&&value!="")value=field.List("options").FirstOrDefault(o=>o.S("id")==value).S("name",value);
            panel.Add(Text(field.S("name"),12.5,Ink,true)).Margin=new(0,10,0,4);
            var control=panel.Add(Input(initial.S(key,value)));extra.Add((key,value,control));
            if(field.S("kind")!="text")control.ToolTip=string.Join("、",field.List("options").Where(o=>!o.B("disabled")).Select(o=>o.S("name")));
        }
        var hint=SmallHint(panel,"",Warn);
        string StateKey()=>states[statusBox.SelectedIndex].S("key");
        string Percent()=>ProgressEntry(progress.Text);
        bool editingProgress=initial?["progress"]!=null,adjusting=false;
        bool Mismatch(){
            if(!editingProgress)return false;
            var entry=Percent();
            return StateKey() switch {
                "已完成"=>entry!="100","未开始"=>entry!="0","进行中"=>entry is "0" or "100",_=>entry=="100"
            };
        }
        void UpdateHint(){
            blocked.IsEnabled=StateKey()!="已完成";
            hint.Text=Mismatch()?"状态与刚输入的进度不一致。请核对进度或重新选择状态。":
                !blocked.IsEnabled&&blocked.Text!=""?"完成后将清除受阻原因。":"";
        }
        statusBox.SelectionChanged+=(_,_)=>{
            if(!editingProgress){
                adjusting=true;
                progress.Text=StateKey() switch{"已完成"=>"100","未开始"=>"0",_=>int.TryParse(Percent(),out int n)&&n is >0 and <100?Percent():""};
                adjusting=false;
            }
            UpdateHint();
        };
        void SetProgressState(){
            if(adjusting)return;
            editingProgress=true;
            string value=Percent();int n=-1;
            if(value!=""&&(!int.TryParse(value,out n)||n<0||n>100))return;
            if(n==100||StateKey() is "已完成" or "进行中" or "未开始"){
                var key=n==100?"已完成":n==0?"未开始":"进行中";
                statusBox.SelectedIndex=states.FindIndex(x=>x.S("key")==key);
            }
            UpdateHint();
        }
        progress.TextChanged+=(_,_)=>SetProgressState();
        if(editingProgress)SetProgressState();
        void SaveCard(){
            if(string.IsNullOrWhiteSpace(title.Text)){title.Focus();return;}
            var values=task==null&&initial!=null?initial.Copy():new O();
            void Update(string key,string value){
                if(task==null||task.S(key)!=value)values[key]=value;
            }
            Update("title",title.Text.Trim());Update("owner",owner.Text.Trim());
            if(phase.IsEnabled)Update("phase",phase.Text.Trim());
            Update("note",note.Text);Update("priority",priorities[priority.SelectedIndex]);
            Update("due",due.SelectedDate?.Iso()??"");
            var entry=Percent();
            if(entry!=""&&(!int.TryParse(entry,out int value)||value<0||value>100)){
                hint.Text="进度请输入 0 至 100 之间的整数。";progress.Focus();return;
            }
            if(Mismatch()){UpdateHint();progress.Focus();return;}
            string state=StateKey();
            if(entry!=task.S("progress")){
                values["progress"]=entry==""?"0":entry;
                if(state is "未开始" or "进行中" or "已完成")
                    state=entry=="100"?"已完成":entry=="0"?"未开始":"进行中";
            }
            if(state!=current||task==null||entry==""&&values["progress"]!=null)values["status"]=state;
            if(state!="已完成")Update("blocked",blocked.Text.Trim());
            foreach(var item in extra)if(item.input.Text!=item.value)values[item.key]=item.input.Text;
            if(task!=null&&Constraint(task,values.S("status"),values.I("progress",-1)) is {} key&&task[key]!=null){
                hint.Text=task.S(key);hint.Foreground=Risk;return;
            }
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
            if(e.Key==Key.Enter && Keyboard.FocusedElement is TextBox box && box!=note&&!due.IsKeyboardFocusWithin){e.Handled=true;Run(SaveCard);}
        };
        w.ShowDialog();
    }


    // Only materialize the visible cards. The same row renderer is reused for
    // the list, the free canvas and every column of the board.
    sealed class CardList(Editor doc,string column,bool compact,bool calendar) : ListBox
    {
        internal readonly (string mode,string group,string column) ScrollKey=(calendar?"calendar":compact?"list":"board",doc.CardGroup,column);
        internal ScrollViewer? Viewport{
            get{
                DependencyObject element=this;
                while(VisualTreeHelper.GetChildrenCount(element)>0){
                    element=VisualTreeHelper.GetChild(element,0);
                    if(element is ScrollViewer scroll)return scroll;
                }
                return null;
            }
        }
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
        string lane=task.S("lane"),state=task.S("cardStatus"),title=task.S("title");
        string phase=Items.GetValueOrDefault(task.I("parentId")).S("title",task.S("phase"));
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
            if(key=="phase"&&task.I("parentId")!=0)button.ToolTip="上级阶段 · "+text+(task.S("phase")==""?"":"\n"+name+" · "+task.S("phase"))+"\n单击在排期中定位上级";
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
        string next=done||todo?"进行中":"已完成";
        string wait=done?"":task.S(todo?"startBlocker":"finishBlocker");
        Border? action=null;
        void TakeAction(){
            if(wait==""){CommitCard(task,next);return;}
            if(KeepCardEdit())return;
            SelectTaskOnly(id);
            if(!ProgressAllowed(task,next))LocateBlockers(action);
        }
        action=lower.Add(Btn(wait!=""?"看前置":todo?"开始":done?"重开":"完成",TakeAction,"",wait!=""||todo?2:0),Dock.Right);
        // The board decides between clicking and dragging before the button
        // can capture the pointer. Keyboard and accessibility still use Btn.
        if(row!=null&&!compact)action.Tag=(Action)TakeAction;
        action.Height=25;action.Width=51;action.Padding=new(4,0,4,0);action.ToolTip=action.ToolTip+" · "+title;
        if(wait!=""){
            action.ToolTip=wait;
            AutomationProperties.SetName(action,$"#{id} 看前置");
        }else if(!done&&!todo){
            action.Background=C(0xe4f7f2,0x1e3b37);
            ((StackPanel)action.Child).Children.OfType<TextBlock>().First().Foreground=Done;
        }
        if(compact){
            string key=task.S("blocked")==""?"note":"blocked";
            var notes=lower.Add(Field(key,key=="blocked"?"受阻":task.S("note")==""?"＋":"备注",key=="blocked"?Warn:Sub,CompactWidth("note")),Dock.Right);
            notes.ToolTip=task.S(key)==""?"添加备注":task.S(key);
            ((TextBlock)notes.Child).TextAlignment=TextAlignment.Center;
        }
        var progress=lower.Add(Field("progress",task["progress"]==null?"待估":task.S("progress")+"%",task["progressConflict"]!=null?Warn:color,compact?CompactWidth("progress"):48,12,true),Dock.Right);
        ((TextBlock)progress.Child).TextAlignment=TextAlignment.Center;
        if(ProgressAdvisory(task) is {Length:>0} advisory){
            progress.ToolTip+="\n"+advisory;indicator.ToolTip+="\n"+advisory;
            AutomationProperties.SetHelpText(progress,advisory);
            if(task["progressConflict"]!=null){progress.Background=Sand;progress.MouseLeave+=(_,_)=>progress.Background=Sand;}
        }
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
        CardGestures(box,task,column,row,fields,compact?"list":row==null?"free":"board");
        return box;
    }
    readonly HashSet<Border> realizedCards=[];
    void RefreshCardSelection()
    {
        SyncPairSelection();
        foreach(var box in realizedCards)box.BorderBrush=SelectedIDs.Contains((int)box.Tag)?Blue:Rule;
        if(SelectedIDs.Count>1){
            bool canStack=HasCardView("free")&&manualStackIDs.SetEquals(SelectedIDs)&&!SelectedIDs.Any(stackRoot.ContainsKey);
            Status($"已选 {SelectedIDs.Count} 项，可"+(canStack?"叠放或":"")+"在「更多」中批量修改。");
        }
    }
    void PickCard(int id,Border box,ListBoxItem? row,bool toggle=false)
    {
        TrackStackPick(id,toggle);
        if(toggle){
            foreach(var list in cardLists)list.SelectedIndex=-1;
            int first=rangeAnchor;
            SelectTask(id,toggle:true);
            if(SelectedIDs.Contains(first))rangeAnchor=first;
        }else{
            SelectTaskOnly(id);
            if(row!=null){row.IsSelected=true;row.Focus();}
            else {cardFocus=box;box.Focus();}
        }
        RefreshCardSelection();
    }
    void CardGestures(Border box,O task,string column,ListBoxItem? row,List<ActionButton> fields,string mode="calendar")
    {
        int id=task.I("id");
        box.Loaded+=(_,_)=>{realizedCards.Add(box);box.BorderBrush=SelectedIDs.Contains(id)?Blue:Rule;};
        box.Unloaded+=(_,_)=>realizedCards.Remove(box);
        box.Focusable=row==null;
        if(mode!="board"){
            Point start=default;
            bool twice=false;
            ActionButton? pressed=null;
            box.MouseLeftButtonDown+=(_,e)=>{
                e.Handled=true;
                bool toggle=(Keyboard.Modifiers&(ModifierKeys.Control|ModifierKeys.Shift))!=0;
                PickCard(id,box,row,toggle);
                if(toggle)return;
                start=e.GetPosition(box);
                twice=e.ClickCount==2;
                pressed=fields.FirstOrDefault(f=>new Rect(f.RenderSize).Contains(e.GetPosition(f)));
                box.CaptureMouse();
            };
            box.MouseMove+=(_,e)=>{
                if(!box.IsMouseCaptured||e.LeftButton!=MouseButtonState.Pressed||(start-e.GetPosition(box)).Length<5)return;
                box.ReleaseMouseCapture();
                DragCard(box,task,column,start,mode=="free"||pressed!=null,mode);
            };
            box.MouseLeftButtonUp+=(_,e)=>{
                if(!box.IsMouseCaptured)return;
                box.ReleaseMouseCapture();e.Handled=true;
                if(!new Rect(box.RenderSize).Contains(e.GetPosition(box)))return;
                if(twice)Run(()=>EditCard(task));
                else if(pressed!=null)Run(()=>QuickCard(task,(string)pressed.Tag,pressed));
            };
        }
        box.MouseRightButtonUp+=(_,e)=>{
            e.Handled=true;PickCard(id,box,row);
            var actions=new List<(string,Action)>{("任务详情",()=>EditCard(task))};
            foreach(var key in new[]{"status","owner","priority","phase","progress","due","blocked","note"}
                    .Concat(Plan.Obj("fields").List("columns").Select(f=>f.S("id")))){
                if(key=="blocked"&&task.S("lane")=="已完成")continue;
                actions.Add((CardLabel(key),()=>QuickCard(task,key,box)));
            }
            if(row==null)AddStackActions(actions,id);
            actions.Add(("-",()=>{}));actions.Add(("删除卡片",Delete));Pop(actions.ToArray());
        };
        SignalCard(box,id);
    }
    string dragMode="";
    void DragCard(FrameworkElement source,O task,string column,Point start,bool swipe,string mode="free")
    {
        draggedCard=(task,column,start,swipe);dragMode=mode;
        try{DragDrop.DoDragDrop(source,new DataObject("APlus.ProjectCard",task.I("id")),DragDropEffects.Move);}
        finally{boardGesture?.Cancel();draggedCard=null;dragMode="";CancelStackPreview();}
    }
    HashSet<int> changedCards=[];
    long changedAt;
    void SignalCard(Border card,int id)
    {
        var mark=ReplayColor(id);
        if(mark!=null){
            var wash=mark.Clone();
            wash.Opacity=Design.Motion.ReplayMarks.RowOpacity;
            if(card.Child is ActionButton appointment)appointment.Background=wash;
            else card.Background=wash;
            var body=card.Child;
            var layer=new Grid();
            card.Child=layer;
            layer.Add(body);
            layer.Add(new Border{Width=Design.Motion.ReplayMarks.EdgeWidth,Background=mark,
                HorizontalAlignment=HorizontalAlignment.Left,Margin=new(1,4,0,4),CornerRadius=new(2),IsHitTestVisible=false});
        }
        if(!changedCards.Contains(id)||Environment.TickCount64-changedAt>900||!SystemParameters.ClientAreaAnimation||SystemParameters.IsRemoteSession)return;
        if(card.Background is SolidColorBrush fill){
            var highlight=fill.Clone();
            card.Background=highlight;
            highlight.BeginAnimation(SolidColorBrush.ColorProperty,new ColorAnimation((mark??Sand).Color,fill.Color,TimeSpan.FromMilliseconds(780)){FillBehavior=FillBehavior.Stop});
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
        var finder=tools.Add(new Grid{Margin=new(9,0,0,0)});
        cardSearch=finder.Add(Input(cardQuery.S("text")));
        cardSearch.Height=30;
        var prompt=finder.Add(Text("搜索任务、负责人或 #编号",12,Sub));
        prompt.IsHitTestVisible=false;prompt.Margin=new(10,0,0,0);
        AutomationProperties.SetName(cardSearch,"搜索卡片");
        void FitSearch(double width)=>finder.Width=width<1076?170:237;
        FitSearch(Shell.ActualWidth-24);
        bar.SizeChanged+=(_,e)=>{if(e.WidthChanged)FitSearch(e.NewSize.Width);};
        bar.Add(new Border());
        cardLocate=foot.Add(Btn("定位改动",LocateCardChange,"\uE721",2,"查看下一张发生变化的卡片"),Dock.Right);
        cardLocate.Height=27;UpdateCardNotice();
        BlockerButton(foot);
        ReplayFooter(foot);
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
            if(cardQuery.S("text")!=box.Text)cardOrigin.Clear();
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
        var titles=SelectedCardOrder()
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
        RememberFreeScroll();
        CloseCardPanel(false);
        cardBoard=CardRequest("cardBoard",new O{["view"]=cardQuery.Copy()});
        if(scheduleScope!=null){
            foreach(var group in cardBoard.List("columns").Prepend(cardBoard))
                group["ids"]=JsonSerializer.SerializeToNode(Ids(group.Arr("ids")).Where(scheduleScope.Contains));
        }
        var ids=Ids(cardBoard.Arr("ids"));
        cardVisible=ids.ToHashSet();
        if(hiddenSavedCard!=0 && (!Items.ContainsKey(hiddenSavedCard)||cardVisible.Contains(hiddenSavedCard))){
            if(message==HiddenCardMessage)Status();
            hiddenSavedCard=0;
        }
        LimitCardSelection();
        cardFocus=cardAdd;cardLists.Clear();cardLaneAdd.Clear();
        cardContent.Child=null;
        RememberPairGrids();
        if(!HasCardView("free")){manualStackIDs.Clear();freeScroll=null;freeFaces.Clear();stackRoot.Clear();stackTurns.Clear();}
        cardCount.Text=(ids.Length==leafCount?"共 "+ids.Length:"显示 "+ids.Length+" / "+leafCount)+" 项";
        RefreshConditions();
        cardClear.Visibility=CardsFiltered?Visibility.Visible:Visibility.Collapsed;
        if(pair!=null)cardContent.Child=PairedWorkspace(pair,ids);
        else switch(cardMode){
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
        if(!compact)VirtualizingPanel.SetScrollUnit(list,ScrollUnit.Item);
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
        bool restore=cardOrigin.TryGetValue(list.ScrollKey,out double offset);
        bool destination=boardLanding==null||list.ScrollKey.mode=="board"&&column==boardLanding;
        if(restore&&(!locateCard||!destination))list.Loaded+=(_,_)=>list.Viewport?.ScrollToVerticalOffset(offset);
        if(destination&&entries.Contains(Task!)&&(cardFocus==cardAdd||boardLanding!=null)){
            if(SelectedIDs.Count==1)list.SelectedItem=Task;
            cardFocus=list;if(!restore||locateCard)list.ScrollIntoView(Task);
        }
        if(calendar||!compact)return list;
        list.DragOver+=(_,e)=>{
            if(draggedCard==null||dragMode!="list")return;
            e.Handled=true;
            bool sorting=cardQuery.Arr("sort").Count>0;
            e.Effects=sorting?DragDropEffects.None:DragDropEffects.Move;
            Status(sorting?"已有自动排序，清除排序后可手动调整顺序。":"只调整当前视图的顺序，不移动原表任务。");
        };
        list.Drop+=(_,e)=>{
            if(draggedCard is not {} drag||dragMode!="list")return;
            e.Handled=true;
            if(cardQuery.Arr("sort").Count!=0)return;
            int from=drag.Task.I("id");
            if(ItemsControl.ContainerFromElement(list,e.OriginalSource as DependencyObject) is ListBoxItem {Content:Border {Tag:int target}} item)
                MoveWithinColumn(from,target,e.GetPosition(item).Y>item.ActualHeight/2);
            else MoveWithinColumn(from,ids.LastOrDefault(id=>id!=from),true);
        };
        return list;
    }
    int firstCardColumn;
    string lastCardGroup="";
    FrameworkElement ColumnsView()
    {
        var lanes=cardBoard.List("columns").ToList();
        int running=cardLimit>0?inProgressCount:0;
        var board=new DockPanel();
        var navigation=board.Add(new DockPanel{Margin=new(6,5,6,0),Height=28},Dock.Bottom);
        var columns=board.Add(new BoardSurface(this));
        int size=Math.Clamp((int)((Shell.ActualWidth-26)/273),3,12);
        if(lastCardGroup!=CardGroup){firstCardColumn=0;lastCardGroup=CardGroup;}
        int landing=boardLanding==null?-1:lanes.FindIndex(l=>l.S("key")==boardLanding&&l.Arr("ids").Any(value=>value!.GetValue<int>()==Selected));
        if(landing<0)boardLanding=null;
        if(lanes.Count>size){
            var selected=Selected;
            int target=landing>=0?landing:selected>0?lanes.FindIndex(l=>l.Arr("ids").Any(value=>value!.GetValue<int>()==selected)):-1;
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
            RememberCardLists();
            if(cardFocus is CardList {ScrollKey.mode:"board"})cardFocus=cardAdd;
            cardLists.RemoveAll(l=>l.ScrollKey.mode=="board");cardLaneAdd.Clear();columns.Children.Clear();columns.Targets.Clear();
            navigation.Visibility=lanes.Count>size?Visibility.Visible:Visibility.Collapsed;
            int limit=Math.Max(0,lanes.Count-size);
            firstCardColumn=Math.Clamp(offset,0,limit);
            columns.Columns=Math.Min(size,lanes.Count);
            range.Text=$"第 {firstCardColumn+1} – {firstCardColumn+columns.Columns} 列，共 {lanes.Count} 列";
            back.IsEnabled=firstCardColumn>0;next.IsEnabled=firstCardColumn<limit;
            scroll.Maximum=limit;scroll.LargeChange=scroll.ViewportSize=size;scroll.Value=firstCardColumn;
            foreach(var lane in lanes.Skip(firstCardColumn).Take(size))CardColumn(columns,lane,running);
        }
        columns.Page=direction=>{
            int offset=firstCardColumn+direction;
            if(offset<0||offset+size>lanes.Count)return false;
            Show(offset);return true;
        };
        if(pair!=null)revealPairLane=id=>{
            if(lanes.Count<=size||cardLists.Any(list=>list.ScrollKey.mode=="board"&&list.Items.Contains(Items[id])))return;
            int index=lanes.FindIndex(l=>l.Arr("ids").Any(value=>value!.GetValue<int>()==id));
            if(index>=0&&(index<firstCardColumn||index>=firstCardColumn+size))Show(index);
        };
        scroll.Scroll+=(_,e)=>{int offset=(int)Math.Round(e.NewValue);if(offset!=firstCardColumn)Show(offset);};
        board.SizeChanged+=(_,e)=>{
            int count=Math.Clamp((int)(e.NewSize.Width/273),pair!=null?1:3,12);
            if(count==size||!board.IsDescendantOf(cardContent))return;
            size=count;Show(firstCardColumn);
            if(Selected!=0)revealPairLane?.Invoke(Selected);
        };
        board.PreviewMouseWheel+=(_,e)=>{
            if(boardGesture!=null||Keyboard.Modifiers!=ModifierKeys.Shift||lanes.Count<=size)return;
            e.Handled=true;Show(firstCardColumn+(e.Delta>0?-1:1));
        };
        Show(firstCardColumn);
        return board;
    }
    void CardColumn(BoardSurface columns,O lane,int running)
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
        var marker=area.Add(new Border{Height=3,CornerRadius=new(1.5),Background=Blue,IsHitTestVisible=false,
            VerticalAlignment=VerticalAlignment.Top,Visibility=Visibility.Collapsed});
        columns.Targets.Add(new BoardColumn(key,name,lane.B("enabled"),ids,column,list,marker));
    }
}
