using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace APlus;

sealed partial class Editor
{
    sealed record ViewSettings(List<string> Pinned,List<ViewPair> Pairs);
    sealed record ViewLink(string Key,string Label,string Icon,ViewPair? Pair=null)
    {
        public string Hint=>Pair!=null?Pair.Description:Key switch {
            "chart"=>"瀑布 · 左侧任务表，右侧甘特图","timeline"=>"甘特图 · 只看时间轴",
            "combine"=>"更多视图 · 打开、固定或新建组合",_=>Label
        };
    }
    static readonly JsonSerializerOptions viewJson=new(){PropertyNamingPolicy=JsonNamingPolicy.CamelCase};
    static ViewLink[] defaultViews=>workModes.Select(m=>new ViewLink(m.key=="gantt"?"chart":m.key,m.label,m.icon)).ToArray();
    static readonly ViewLink moreViews=new("combine","更多视图","\uE81E");
    string ActiveViewKey=>pair?.Shortcut??(CurrentView=="gantt"?"chart":CurrentView);
    static DateTime ViewStamp=>File.GetLastWriteTimeUtc(Path.Combine(Home,"views.json"));
    DateTime viewsModified;
    ViewSettings? viewSettings;
    ViewSettings LoadViews()
    {
        viewsModified=ViewStamp;
        return Engine.Send("localViews").Obj("views").Deserialize<ViewSettings>(viewJson)!;
    }
    ViewSettings Views=>viewSettings??=LoadViews();
    List<ViewPair> SavedPairs()=>Views.Pairs;
    IEnumerable<ViewLink> ViewLinks()=>defaultViews.Concat(SavedPairs().Select(v=>new ViewLink(v.Shortcut,v.Title,"\uE81E",v)));

    internal void RefreshViewsIfChanged()
    {
        if(viewSettings==null || viewsModified==ViewStamp || Typing || Trial || ReadOnlyMode || Waiting ||
           viewDrag!=null || pairPicker?.IsOpen==true)return;
        var old=viewSettings;
        try { viewSettings=LoadViews(); }
        catch(Exception ex){ Status("无法读取本机视图 · "+ex.Message);return; }
        CloseViewDrawer();
        if(backToPair!=null)backToPair=Views.Pairs.Find(p=>p.Id==backToPair.Id);
        if(pair!=null&&old.Pairs.Any(p=>p.Id==pair.Id)){
            var current=Views.Pairs.Find(p=>p.Id==pair.Id);
            if(current==null){
                SwitchView(pairOrigin);backToPair=null;
            }else if(current!=pair){
                SwitchView("pair",current);return;
            }
        }
        Chrome();
    }
    void StoreViews(ViewSettings next)
    {
        if(ViewStamp!=viewsModified){
            RefreshViewsIfChanged();
            throw new InvalidOperationException("顶栏刚刚有变化，请按新位置重试。");
        }
        Engine.Send("localViews",new O{["views"]=JsonSerializer.SerializeToNode(next,viewJson)});
        viewSettings=next;viewsModified=ViewStamp;
    }
    void KeepPair(ViewPair choice,bool remove=false)
    {
        var pairs=new List<ViewPair>(SavedPairs());
        int i=pairs.FindIndex(p=>p.Id==choice.Id);
        if(remove)pairs.RemoveAll(p=>p.Id==choice.Id);
        else if(i>=0)pairs[i]=choice;
        else pairs.Add(choice);
        StoreViews(new(remove?Views.Pinned.Where(key=>key!=choice.Shortcut).ToList():Views.Pinned,pairs));
        if(backToPair?.Id==choice.Id)backToPair=remove?null:choice;
    }
    void OpenLink(ViewLink link)
    {
        CloseViewDrawer();
        if(link.Pair!=null)SwitchView("pair",link.Pair);
        else SwitchView(link.Key=="chart"?"gantt":link.Key);
    }

    // The index is a gap in the original row, before moving its source.
    internal static List<string> PlaceView(List<string> pinned,string key,int? before)
    {
        var next=new List<string>(pinned);
        int old=next.IndexOf(key);
        if(old>=0)next.RemoveAt(old);
        if(before is int destination){
            if(old>=0&&old<destination)destination--;
            next.Insert(Math.Clamp(destination,0,next.Count),key);
        }
        return next;
    }
    void ResetViewBar()
    {
        CloseViewDrawer();
        StoreViews(Views with{Pinned=defaultViews.Select(v=>v.Key).ToList()});
        RebuildViewButtons();
        Status("已恢复默认顶栏，保存的组合仍在「更多视图」里。");
    }
    void PlaceView(ViewLink item,int? before)
    {
        var keys=PlaceView(Views.Pinned,item.Key,before);
        if(keys.SequenceEqual(Views.Pinned))return;
        StoreViews(Views with{Pinned=keys});
        RebuildViewButtons();
        if(viewDrawer?.IsOpen==true)PopulateDrawer();
        Status(before==null?$"「{item.Label}」已收进「更多视图」，可随时拖回。":$"已调整「{item.Label}」在顶栏的位置。");
    }
    void ViewMenu(ViewLink item)
    {
        CloseViewDrawer();
        var choices=new List<(string,Action)>();
        if(item!=moreViews){
            choices.Add(($"打开「{item.Label}」",()=>OpenLink(item)));
            int i=Views.Pinned.IndexOf(item.Key);
            if(i<0)choices.Add(("固定到顶栏",()=>PlaceView(item,0)));
            else {
                choices.Add(("从顶栏收起",()=>PlaceView(item,null)));
                if(i>0)choices.Add(("向左移动",()=>PlaceView(item,i-1)));
                if(i+1<Views.Pinned.Count)choices.Add(("向右移动",()=>PlaceView(item,i+2)));
            }
        }
        if(item.Pair is {} current){
            choices.Add(("编辑组合…",()=>EditPair(current)));
            choices.Add(("交换两边",()=>SaveAndOpenPair(current.Swapped())));
            choices.Add((current.Stacked?"改为左右排列":"改为上下排列",()=>SaveAndOpenPair(current with{Stacked=!current.Stacked})));
            choices.Add(("恢复等分",()=>SaveAndOpenPair(current with{Ratio=0.5})));
            choices.Add(("移除组合…",()=>{
                if(KeepCardEdit()||!Commit()||!Confirm($"移除组合「{current.Title}」？所有任务都会保留。"))return;
                KeepPair(current,true);
                if(pair?.Id==current.Id){SwitchView(pairOrigin);backToPair=null;}
                Chrome();Status("已移除组合，项目任务未变。");
            }));
        }
        choices.Add(("新建组合…",()=>EditPair()));
        choices.Add(("恢复默认顶栏",ResetViewBar));
        Pop(choices.ToArray());
    }


    StackPanel? modeBar;
    readonly List<(ViewLink link,Border button)> visibleModes=[];
    double modeWidth,modeSlot;
    double ViewWidth(ViewLink v)=>v==moreViews?(modeWidth<1410?70:94):v.Pair!=null?(modeWidth<1410?92:126):modeSlot;
    void ViewButtons(DockPanel line)
    {
        var bar=modeBar=line.Add(Row(),Dock.Right);
        modeWidth=(ActualWidth>0?ActualWidth:Shell.ActualWidth)-24;
        RebuildViewButtons();
        line.SizeChanged+=(_,e)=>{
            if(!e.WidthChanged||bar!=modeBar)return;
            modeWidth=e.NewSize.Width;
            CloseViewDrawer();RebuildViewButtons();
        };
        bar.Unloaded+=(_,_)=>{if(bar==modeBar)CloseViewDrawer();};
    }
    internal static int VisibleViewCount(IEnumerable<double> widths,double lineWidth,double slot)
    {
        // Use the same budget across the schedule, card and split workspaces.
        double remaining=Math.Max(7*(slot+4),lineWidth-(lineWidth<1306?665:870));
        int count=0;
        foreach(double width in widths){
            remaining-=width+4;
            if(remaining<0)break;
            count++;
        }
        return count;
    }
    void RebuildViewButtons()
    {
        if(modeBar==null)return;
        bool compact=modeWidth<1410;
        var sizes=Design.Layout.Workspace.WindowsViewWidths;
        modeSlot=modeWidth<1030?sizes.Small:compact?sizes.Compact:sizes.Regular;
        var links=ViewLinks().ToDictionary(v=>v.Key);
        var keys=Views.Pinned.Select(key=>links[key]).ToList();
        int count=VisibleViewCount(keys.Select(ViewWidth),modeWidth,modeSlot);
        var shown=keys.Take(count).ToList();
        bool moreSelected=shown.All(v=>v.Key!=ActiveViewKey);
        visibleModes.Clear();
        modeBar.Children.Clear();
        foreach(var item in shown.Append(moreViews)){
            bool more=item==moreViews;
            bool active=more?moreSelected:item.Key==ActiveViewKey;
            var b=modeBar.Add(Btn(item.Label,()=>{if(more)ChoosePair();else OpenLink(item);},item.Icon,active?2:0,item.Hint));
            if(more)pairTool=b;else visibleModes.Add((item,b));
            var inner=(StackPanel)b.Child;
            inner.Children[0].Visibility=compact?Visibility.Collapsed:Visibility.Visible;
            var label=(TextBlock)inner.Children[1];
            label.FontWeight=FontWeights.Normal;
            b.Width=ViewWidth(item);
            b.Padding=new(compact?2:5,0,compact?2:5,0);
            if(item.Pair!=null)label.MaxWidth=b.Width-(compact?8:36);
            AutomationProperties.SetName(b,item.Label);
            AutomationProperties.SetHelpText(b,active?"当前视图 · "+item.Hint:item.Hint);
            LinkGestures(b,item,false);
        }
    }

    Popup? viewDrawer;
    StackPanel? drawerList;
    void ChoosePair()
    {
        if(viewDrawer?.IsOpen==true){CloseViewDrawer();return;}
        if(pairTool==null||Trial||ReadOnlyMode||KeepCardEdit()||!Commit())return;
        CloseCardPanel(false);
        if(pairPicker!=null)pairPicker.IsOpen=false;
        var panel=new StackPanel{Margin=new(10,9,10,8)};
        var header=panel.Add(new DockPanel());
        var create=header.Add(Btn("新建组合",()=>EditPair(),"\uE710",2),Dock.Right);
        header.Add(Text("  更多视图",14,Ink,true));
        panel.Add(new ScrollViewer{
            MaxHeight=Math.Clamp(Shell.ActualHeight-265,144,468),
            VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled,
            Content=drawerList=new StackPanel()
        });
        var footer=panel.Add(new DockPanel{Margin=new(0,7,0,0)});
        footer.Add(Btn("恢复默认顶栏",ResetViewBar),Dock.Right);
        footer.Add(Text("  拖到顶栏或右键整理",11,Sub));
        var popup=viewDrawer=new Popup{
            PlacementTarget=pairTool,Placement=PlacementMode.Bottom,HorizontalOffset=pairTool.ActualWidth-322,VerticalOffset=4,
            StaysOpen=true,AllowsTransparency=true,Child=new Border{
                Width=322,Background=Paper,BorderBrush=Split,BorderThickness=new(1),CornerRadius=new(10),Child=panel
            }
        };
        PopulateDrawer();
        panel.PreviewKeyDown+=(_,e)=>{
            if(e.Key==Key.Escape){CancelViewGesture();e.Handled=true;return;}
            if(e.Key is not (Key.Up or Key.Down))return;
            var buttons=drawerList.Children.OfType<DockPanel>().Select(row=>(Border)row.Children[row.Children.Count-1]).ToArray();
            int i=Array.FindIndex(buttons,b=>b.IsKeyboardFocusWithin);
            int next=i<0?0:Math.Clamp(i+(e.Key==Key.Down?1:-1),0,buttons.Length-1);
            buttons[next].Focus();e.Handled=true;
        };
        KeyboardNavigation.SetTabNavigation(panel,KeyboardNavigationMode.Cycle);
        Shell.PreviewMouseDown+=OutsideDrawer;
        Shell.Deactivated+=LeaveDrawer;
        popup.IsOpen=true;
        if(InputManager.Current.MostRecentInputDevice is KeyboardDevice)create.Focus();
    }
    void OutsideDrawer(object sender,MouseButtonEventArgs e)
    {
        if(pairTool?.IsMouseOver!=true&&viewDrawer?.Child?.IsMouseOver!=true)CloseViewDrawer();
    }
    void LeaveDrawer(object? sender,EventArgs e)=>CloseViewDrawer();
    void CloseViewDrawer()
    {
        CancelViewDrag();
        if(viewDrawer==null)return;
        Shell.PreviewMouseDown-=OutsideDrawer;
        Shell.Deactivated-=LeaveDrawer;
        viewDrawer.IsOpen=false;
        viewDrawer=null;drawerList=null;
    }


    void PopulateDrawer()
    {
        var list=drawerList!;
        list.Children.Clear();
        var all=ViewLinks().ToDictionary(v=>v.Key);
        void GroupRows(string header,IEnumerable<ViewLink> items){
            bool first=true;
            foreach(var item in items){
                if(first){list.Add(Text(header,11,Sub,true)).Margin=new(8,9,0,3);first=false;}
                var line=list.Add(new DockPanel());
                bool pinned=Views.Pinned.Contains(item.Key);
                var pin=line.Add(Btn("",()=>PlaceView(item,pinned?null:0),pinned?"\uE77A":"\uE718",pinned?2:0,pinned?"从顶栏收起":"固定到顶栏"),Dock.Right);
                AutomationProperties.SetName(pin,(pinned?"从顶栏收起":"固定到顶栏")+"「"+item.Label+"」");
                var more=line.Add(Btn("",()=>ViewMenu(item),"\uE712",0,"更多操作"),Dock.Right);
                AutomationProperties.SetName(more,"管理「"+item.Label+"」");
                var btn=line.Add(Btn(item.Label,()=>OpenLink(item),item.Icon,item.Key==ActiveViewKey?2:0,item.Hint));
                var inner=(StackPanel)btn.Child;
                inner.HorizontalAlignment=HorizontalAlignment.Left;
                ((TextBlock)inner.Children[1]).MaxWidth=156;
                LinkGestures(btn,item,true);
                btn.PreviewKeyDown+=(_,e)=>{
                    if(e.Key==Key.Space){e.Handled=true;PlaceView(item,pinned?null:0);}
                };
            }
        }
        GroupRows("已收起",all.Values.Where(i=>!Views.Pinned.Contains(i.Key)));
        GroupRows("窗口较窄，暂时收在这里",Views.Pinned.Skip(visibleModes.Count).Select(key=>all[key]));
        GroupRows("已在顶栏",visibleModes.Select(v=>v.link));
    }

    // A popup lives in a separate WPF window. Hit-test in the toolbar's
    // coordinates even when the original mouse capture belongs to a row.
    sealed record ViewDrag(Border Source,ViewLink Link,Point Start,bool Drawer);
    ViewDrag? viewDrag;
    Popup? viewFeedback;
    Border? targetButton;
    (bool valid,int? before,Border? target) ViewDrop(Point p)
    {
        var bar=modeBar!;
        if(p.Y < -7||p.Y>bar.ActualHeight+7||p.X < -43||p.X>bar.ActualWidth+4)return default;
        if(p.X>=pairTool!.TranslatePoint(new Point(),bar).X-2)
            return viewDrag!.Drawer?(true,0,pairTool):(true,null,pairTool);
        int at=0;
        foreach(var (_,button) in visibleModes){
            if(p.X<button.TranslatePoint(new Point(),bar).X+button.ActualWidth/2)break;
            at++;
        }
        if(viewDrag!.Drawer&&!visibleModes.Any(v=>v.link.Key==viewDrag.Link.Key)){
            var widths=visibleModes.Select(v=>v.button.Width).ToList();
            widths.Insert(at,ViewWidth(viewDrag.Link));
            while(at>0&&VisibleViewCount(widths,modeWidth,modeSlot)<=at){
                (widths[at],widths[at-1])=(widths[at-1],widths[at]);
                at--;
            }
        }
        return(true,at,at==visibleModes.Count?pairTool:visibleModes[at].button);
    }
    void CancelViewDrag()
    {
        if(viewDrag==null)return;
        var source=viewDrag.Source;viewDrag=null;
        if(viewFeedback!=null){viewFeedback.IsOpen=false;viewFeedback=null;}
        if(targetButton!=null){targetButton.BorderBrush=Brushes.Transparent;targetButton=null;}
        if(source.IsMouseCaptured)source.ReleaseMouseCapture();
        source.Opacity=1;
    }
    internal bool CancelViewGesture()
    {
        if(boardGesture!=null){boardGesture.Cancel();return true;}
        if(viewDrag!=null){CancelViewDrag();return true;}
        if(viewDrawer==null)return false;
        CloseViewDrawer();pairTool?.Focus();return true;
    }
    void LinkGestures(Border button,ViewLink item,bool fromDrawer)
    {
        button.PreviewMouseRightButtonUp+=(_,e)=>{e.Handled=true;Run(()=>ViewMenu(item));};
        button.PreviewKeyDown+=(_,e)=>{
            if(e.Key==Key.Apps||e.Key==Key.F10&&Keyboard.Modifiers.HasFlag(ModifierKeys.Shift)){
                e.Handled=true;Run(()=>ViewMenu(item));
            }
        };
        if(item==moreViews)return;
        Point Position(MouseEventArgs e)=>modeBar!.PointFromScreen(button.PointToScreen(e.GetPosition(button)));
        button.PreviewMouseLeftButtonDown+=(_,e)=>viewDrag=new(button,item,Position(e),fromDrawer);
        button.LostMouseCapture+=(_,_)=>{if(viewDrag?.Source==button)CancelViewDrag();};
        button.PreviewMouseMove+=(_,e)=>{
            if(viewDrag?.Source!=button||!button.IsMouseCaptured||e.LeftButton!=MouseButtonState.Pressed)return;
            var p=Position(e);
            if(viewFeedback==null){
                if((p-viewDrag.Start).Length<5)return;
                button.Opacity=.62;
                viewFeedback=new Popup{PlacementTarget=modeBar,Placement=PlacementMode.Relative,
                    StaysOpen=true,AllowsTransparency=true,IsHitTestVisible=false,Child=new Border{
                        Padding=new(10,6,10,6),Background=Blue,CornerRadius=new(6),Child=Text("",12,Brushes.White,true),IsHitTestVisible=false
                    }};
            }
            var (valid,before,target)=ViewDrop(p);
            if(targetButton!=null)targetButton.BorderBrush=Brushes.Transparent;
            targetButton=target;
            if(target!=null)target.BorderBrush=Blue;
            var caption=(TextBlock)((Border)viewFeedback.Child).Child;
            caption.Text=!valid?"松开取消":before==null?"收进更多视图":before==0?"放到顶栏最左侧":
                before<visibleModes.Count?"放在「"+visibleModes[before.Value].link.Label+"」前":"放到顶栏末尾";
            viewFeedback.HorizontalOffset=Math.Clamp(p.X-45,-50,Math.Max(0,modeBar!.ActualWidth-158));
            viewFeedback.VerticalOffset=p.Y-42;
            viewFeedback.IsOpen=true;
        };
        button.PreviewMouseLeftButtonUp+=(_,e)=>{
            if(viewDrag?.Source!=button||viewFeedback==null)return;
            e.Handled=true;
            var drop=ViewDrop(Position(e));
            CancelViewDrag();
            if(!drop.valid)return;
            CloseViewDrawer();
            Run(()=>PlaceView(item,drop.before));
        };
    }
}
