using System.Windows.Automation;

namespace APlus;

sealed partial class Editor
{
    static readonly (string key,string label,string icon)[] workModes=[
        ("list","清单","\uE8FD"),("board","看板","\uE8A9"),("table","表格","\uE80A"),
        ("free","自由板","\uE8A5"),("gantt","瀑布","\uE8A4"),("calendar","日历","\uE787")];
    bool visitedCards,visitedSchedule;
    internal bool TimelineOnly {get;private set;}
    string ScheduleView=>TimelineOnly?"timeline":StyleData.S("view","gantt");
    internal string CurrentView=>ShowingKanban?(pair==null?cardMode:"pair"):ScheduleView;
    string OtherView=>pair!=null?pairOrigin:backToPair!=null?"pair":ShowingKanban?(visitedSchedule?ScheduleView:"gantt"):cardMode;
    readonly Dictionary<string,(double x,double y,double pan,double zoom,double time)> gridOrigins=[];
    readonly Dictionary<(string mode,string group,string column),double> cardOrigin=[];
    HashSet<int>? scheduleScope;
    DateTime cardDay=DateTime.Today;
    // Interleave local order changes with project edits. A lane-only drag
    // can be undone without touching the document or saving a new version.
    record OrderStep(int Depth,int[] Previous,int[] Next);
    readonly Stack<OrderStep> undoOrders=new(),redoOrders=new();
    bool OrderFirst(bool forward)=>(forward?redoOrders:undoOrders).TryPeek(out var step)&&step.Depth==undo.Count&&!Trial;
    void ApplyCardOrder(int[] ids,string message)
    {
        if(ids.Length==0)cardQuery.Remove("order");
        else cardQuery["order"]=JsonSerializer.SerializeToNode(ids);
        Chrome();FocusContent();Status(message);
    }
    internal void MoveWithinColumn(int from,int target,bool after)
    {
        if(!ShowingKanban||from==target||!cardVisible.Contains(from)||!cardVisible.Contains(target)||cardQuery.Arr("sort").Count>0)return;
        var prior=Ids(cardQuery.Arr("order"));
        var order=prior.Length==0?Tasks.Select(t=>t.I("id")).ToList():
            Ids(CardRequest("cardBoard",new O{["view"]=new O{["order"]=cardQuery.Arr("order").DeepClone()}}).Arr("ids")).ToList();
        int old=order.IndexOf(from);
        order.RemoveAt(old);
        int slot=order.IndexOf(target)+(after?1:0);
        if(old==slot)return;
        order.Insert(slot,from);
        var step=new OrderStep(undo.Count,prior,order.ToArray());
        undoOrders.Push(step);redoOrders.Clear();redo.Clear();
        ApplyCardOrder(step.Next,"已调整当前视图的顺序，Ctrl+Z 可撤销这次排序。");
    }

    void CrossViewButton(DockPanel header)
    {
        var destination=OtherView;
        string verb=pair!=null||backToPair!=null||(ShowingKanban?visitedSchedule:visitedCards)?"回到":"去";
        var button=header.Add(Btn(verb+ViewName(destination),()=>SwitchView(destination),"\uE72B",2));
        button.Width=106;button.Padding=new(7,0,7,0);button.Margin=new(0,0,10,0);
    }
    Border? workspaceFilter,undoTool,redoTool;
    void FilterWorkspace()
    {
        if(!Commit())return;
        if(ShowingKanban)OpenCardFilters(workspaceFilter!);
        else Filters();
    }
    void WorkspaceTools(DockPanel line,bool compact)
    {
        var bar=line.Add(Row());
        int filters=ShowingKanban?cardQuery.Arr("filters").Count+cardQuery.Arr("rules").Count+(scheduleScope!=null?1:0):
            (HideDone?1:0)+(Filter!=""?1:0)+(ReportIds!=null?1:0);
        Border Tool(string name,string icon,string hint,Action action,bool active=false)
        {
            var b=bar.Add(Btn(compact?"":name,action,icon,active?2:0,hint));
            b.Width=compact||name==""?31:70;b.Padding=new(4,0,4,0);
            if(name!="")AutomationProperties.SetName(b,name);
            return b;
        }
        undoTool=Tool("","\uE7A7",OrderFirst(false)?"撤销手动排序   Ctrl+Z":"撤销   Ctrl+Z",()=>Undo());
        redoTool=Tool("","\uE7A6",OrderFirst(true)?"重做手动排序   Ctrl+Y":"重做   Ctrl+Y",()=>Undo(true));
        undoTool.IsEnabled=undo.Count>0||OrderFirst(false);
        redoTool.IsEnabled=redo.Count>0||OrderFirst(true);
        Tool("","\uE721","搜索任务   Ctrl+F",Find);
        workspaceFilter=Tool("筛选","\uE71C",(filters>0?$"已启用 {filters} 项筛选":"筛选当前视图")+"   Ctrl+Shift+F",FilterWorkspace,filters>0);
        Tool("AI ﹀","\uE945","复制授权范围或应用 AI 建议   Ctrl+Shift+A",WorkspaceAI,true);
    }
    void ViewButtons(DockPanel line)
    {
        var modes=line.Add(Row(),Dock.Right);
        string current=CurrentView;
        foreach(var (key,label,icon) in workModes.Append(("combine","组合","\uE81E"))){
            bool active=key=="combine"?current is "pair" or "timeline":key==current;
            var hint=key switch {"combine"=>"新建、切换或管理两块视图","gantt"=>"瀑布 · 左侧任务表，右侧甘特图",_=>label};
            var b=modes.Add(Btn(label,()=>{if(key=="combine")ChoosePair();else SwitchView(key);},icon,active?2:0,hint));
            if(key=="combine")pairTool=b;
            // Selection changes paint only. Keep the text in the same place.
            ((TextBlock)((StackPanel)b.Child).Children[1]).FontWeight=FontWeights.Normal;
            AutomationProperties.SetName(b,label);
            AutomationProperties.SetHelpText(b,active?"当前视图 · "+hint:hint);
        }
        void Fit(double width){
            bool compact=width<1350;
            var sizes=Design.Layout.Workspace.WindowsViewWidths;
            double slot=width<1030?sizes.Small:compact?sizes.Compact:sizes.Regular;
            double pad=compact?2:6;
            foreach(Border button in modes.Children){
                button.Padding=new(pad,0,pad,0);
                button.Width=slot;
                ((StackPanel)button.Child).Children[0].Visibility=compact?Visibility.Collapsed:Visibility.Visible;
            }
        }
        Fit((ActualWidth>0?ActualWidth:Shell.ActualWidth)-24);
        line.SizeChanged+=(_,e)=>{if(e.WidthChanged)Fit(e.NewSize.Width);};
    }

    internal void ShowCards(bool show,string view="table")=>SwitchView(show?cardMode:view);
    internal void SwitchView(string mode,ViewPair? choice=null)
    {
        if(Trial||ReadOnlyMode||KeepCardEdit()||!Commit())return;
        if(mode=="pair" && (choice??=backToPair)==null)return;
        bool toCards=mode is not ("table" or "gantt" or "timeline");
        if(toCards&&State["cardLanes"]==null)return;
        if(mode==CurrentView && pair==choice){FocusContent();return;}
        string previous=CurrentView;
        manualStackIDs.Clear();
        bool fromCards=ShowingKanban;
        StopFollowing();Board.ClearPick();Board.AxisFocused=false;DismissFinder();relationId=0;
        if(!fromCards){
            gridOrigins[CurrentView]=(Board.X,Board.Y,Board.Pan,Board.Zoom,Board.TimeZoom);
            if(toCards){
                if(restoreCardScope!=null){
                    if(Filter!=""||Query!=""||HideDone)scheduleScope=Board.VisibleIds().ToHashSet();
                    LeaveCardScope();
                }
                else scheduleScope=ReportIds!=null||Filter!=""||Query!=""||HideDone?Board.VisibleIds().ToHashSet():null;
            }
        }
        if(toCards){
            visitedCards=true;
            if(mode!="pair")cardMode=mode;
        }else{
            visitedSchedule=true;TimelineOnly=mode=="timeline";scheduleMode=TimelineOnly?"gantt":mode;Board.ZeroDay=null;
            if(fromCards)Board.RevealSelection();
            if(gridOrigins.TryGetValue(mode,out var origin))
                (Board.X,Board.Y,Board.Pan,Board.Zoom,Board.TimeZoom)=origin;
            // The table may have narrowed a card search to one row or zero.
            // Clearing just the text does not remove that independent range.
            if(fromCards&&CardsFiltered){
                var before=(ReportIds,reportTitle,Filter,Query,ShowSearch,HideDone,Folded,Collapsed,Board.Y);
                var scope=cardVisible.ToHashSet();
                restoreCardScope=()=>{
                    if(ReportIds!=scope)return;
                    (ReportIds,reportTitle,Filter,Query,ShowSearch,HideDone,Folded,Collapsed,Board.Y)=before;
                    Board.RevealSelection();
                };
                ReportIds=scope;reportTitle=$"工作台范围 {scope.Count} 项";
                Filter=Query="";ShowSearch=HideDone=false;Folded=[];Collapsed=[];
                if(!gridOrigins.ContainsKey(mode))Board.Y=0;
            }
        }
        if(choice!=null && pair==null)pairOrigin=previous;
        backToPair=choice==null?pair:null;
        pair=choice;
        boardView=toCards;
        Refresh();FocusContent();
    }

    // Save WPF's logical scroll offset per lane. Recycled containers retain
    // no state of their own. Searching must still reveal the first new match.
    void RememberCardLists()
    {
        foreach(var list in cardLists)
            if(list.Viewport is {} view&&view.ViewportHeight>0)cardOrigin[list.ScrollKey]=view.VerticalOffset;
    }
    internal void LeaveWorkspace()
    {
        RememberCardLists();
        LeaveFreeBoard();
    }
    internal void CheckCardDay(DateTime today)
    {
        if(!ShowingKanban||today==cardDay||EditingCard||draggedCard!=null)return;
        if(Monday(cardDay)==cardWeek)cardWeek=Monday(today);
        cardDay=today;
        if(HasCardView("calendar"))Chrome();
        else {RememberCardLists();RenderCards();}
    }
}
