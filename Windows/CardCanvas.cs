using System.Windows.Automation;
using System.Windows.Controls.Primitives;
using System.Windows.Media.Animation;

namespace APlus;

sealed partial class Editor
{
    const int tileWidth=270,noteWidth=232;
    readonly Dictionary<int,int> stackFront=[];
    readonly HashSet<int> expandedStacks=[];
    readonly Dictionary<int,Border> freeFaces=[];
    readonly Dictionary<int,int> stackRoot=[];
    readonly Dictionary<int,Action<int>> stackTurns=[];
    ScrollViewer? freeScroll;
    (O Note,Point Offset)? movingNote;
    int freeColumns=3;
    static O CardPoint(double x,double y)=>new(){["x"]=(int)Math.Clamp(Math.Round(x),0,5000000),["y"]=(int)Math.Clamp(Math.Round(y),0,5000000)};
    Point TileLocation(int index)=>new(14+index%freeColumns*290,14+index/freeColumns*191);
    readonly HashSet<int> manualStackIDs=[];
    readonly Dictionary<int,int[]> freeGroups=[];
    readonly Dictionary<int,int> stackTotals=[];
    readonly HashSet<int> stacksWithPhase=[];
    Point freeOffset;
    O freeLocations=new();
    void RememberFreeScroll()
    {
        if(freeScroll?.IsLoaded==true)freeOffset=new(freeScroll.HorizontalOffset,freeScroll.VerticalOffset);
    }
    internal void LeaveFreeBoard()
    {
        RememberFreeScroll();
        manualStackIDs.Clear();
        CancelStackPreview();
    }
    bool IsFreeFace(int id)=>!stackRoot.TryGetValue(id,out int root)||expandedStacks.Contains(root)||stackFront.GetValueOrDefault(root,root)==id;
    bool PartialStack(int root)=>freeGroups.TryGetValue(root,out var group)&&group.Length<stackTotals[root];
    string PartialStackHint(int root)=>stacksWithPhase.Contains(root)
        ?"这叠里有任务已转为阶段。叠放关系已保留，恢复为普通任务后可再调整。"
        :"筛选隐藏了部分卡片。清除筛选后可调整整叠。";
    void TrackStackPick(int id,bool toggle)
    {
        if(!HasCardView("free"))return;
        if(!toggle||!SelectedIDs.SetEquals(manualStackIDs))manualStackIDs.Clear();
        if(toggle&&SelectedIDs.Contains(id))manualStackIDs.Remove(id);
        else manualStackIDs.Add(id);
    }
    void FreeTools(StackPanel tools)
    {
        Border? stack=null;
        stack=tools.Add(Btn("叠放",()=>StackActions(stack!),"\uE81E",0,"拖到另一张卡中央停一下，或按住 Ctrl 点选多张卡片"));
        stack.Padding=new(7,0,7,0);
        Border? add=null;add=tools.Add(Btn("便签",()=>EditNote(add!),"\uE70B"));
        tools.Add(Btn("整理 ﹀",()=>Pop(("整齐排列",()=>ArrangeCards(false)),("优先摆放风险项",()=>ArrangeCards(true)))));
    }
    void ToggleStack(int root)
    {
        int face=stackFront[root];
        if(expandedStacks.Remove(root)){
            if(freeGroups[root].Contains(Selected))face=Selected;
        }else expandedStacks.Add(root);
        stackFront[root]=face;
        SelectTaskOnly(face);
        RenderCards();
        Status(!expandedStacks.Contains(root)?"":PartialStack(root)?PartialStackHint(root):"拖一张卡到空白处可单独取出。点「拆开整叠」可全部分开。");
    }
    void AddStackActions(List<(string,Action)> actions,int id)
    {
        if(!stackRoot.TryGetValue(id,out int root))return;
        if(!expandedStacks.Contains(root)&&stackTurns.TryGetValue(root,out var turn)){
            actions.Add(("上一张",()=>turn(-1)));actions.Add(("下一张",()=>turn(1)));
        }
        if(freeGroups[root].Length>1)actions.Add((expandedStacks.Contains(root)?"收起卡片":"展开卡片",()=>ToggleStack(root)));
        if(PartialStack(root))return;
        actions.Add(("取出这张",()=>SeparateCard(root,id,false)));
        actions.Add(("拆开整叠",()=>SeparateCard(root,id,true)));
    }
    void StackActions(FrameworkElement anchor)
    {
        var actions=new List<(string,Action)>();
        var panel=OpenCardPanel(anchor,"叠放卡片",252);
        if(manualStackIDs.Count>=2&&manualStackIDs.SetEquals(SelectedIDs)&&!manualStackIDs.Any(stackRoot.ContainsKey)){
            int[] picked=Ids(cardBoard.Arr("ids")).Where(manualStackIDs.Contains).OrderByDescending(id=>id==rangeAnchor).ToArray();
            actions.Add(($"叠放这 {picked.Length} 张",()=>{
                if(!manualStackIDs.SetEquals(picked)||!manualStackIDs.SetEquals(SelectedIDs))return;
                if(ApplyFreeLayout("stack",picked,$"已叠放 {picked.Length} 张，点张数展开")){
                    int id=picked[0];expandedStacks.Remove(id);stackFront[id]=id;
                    SelectTaskOnly(id);RenderCards();
                }
            }));
        }else if(SelectedIDs.Count==1&&stackRoot.TryGetValue(Selected,out int root)){
            AddStackActions(actions,Selected);
            if(PartialStack(root))SmallHint(panel,PartialStackHint(root));
        }else SmallHint(panel,"拖到另一张卡中央停一下，或按住 Ctrl 逐张点选。");
        if(freeGroups.Values.Any(g=>g.Length>1)){
            actions.Add(("展开全部叠放",()=>{expandedStacks.UnionWith(freeGroups.Where(g=>g.Value.Length>1).Select(g=>g.Key));RenderCards();}));
            actions.Add(("收起全部叠放",()=>{expandedStacks.Clear();RenderCards();}));
        }
        foreach(var (name,act) in actions)panel.Add(Btn(name,()=>{CloseCardPanel(false);act();}));
        var dismiss=panel.Add(Btn("关闭叠放菜单",()=>CloseCardPanel()));
        ShowCardPanel(panel.Children.OfType<ActionButton>().FirstOrDefault()??dismiss);
    }
    bool ApplyFreeLayout(string operation,int[] ids,string label,O? point=null,int? target=null)
    {
        var request=new O{["columns"]=freeColumns,["operation"]=operation,["ids"]=JsonSerializer.SerializeToNode(ids),
                          ["visible"]=cardBoard.Arr("ids").DeepClone()};
        if(point!=null)request["point"]=point;
        if(target!=null)request["target"]=target.Value;
        var workspace=CardRequest("cardLayout",request).Obj("workspace").Copy();
        if(!SaveWorkspace(workspace,label))return false;
        manualStackIDs.Clear();
        return true;
    }
    void SeparateCard(int root,int id,bool whole,O? point=null)
    {
        if(!ApplyFreeLayout(whole?"split":"take",[id],whole?"已拆开整叠":"已取出卡片",point))return;
        expandedStacks.Remove(root);stackFront.Remove(root);
        SelectTaskOnly(id);RenderCards();
        Dispatcher.BeginInvoke(DispatcherPriority.Loaded,()=>{
            if(ShowingKanban&&HasCardView("free")&&Selected==id&&!freeFaces.ContainsKey(id))RevealFreeCard(id);
        });
    }
    void ArrangeCards(bool byRisk)
    {
        var ids=Ids(cardBoard.Arr("ids"));
        if(byRisk){
            var risk=Ids(CardRequest("cardBoard",new O{["view"]=new O{["filters"]=new A("risk")}}).Arr("ids")).ToHashSet();
            ids=ids.OrderByDescending(risk.Contains).ToArray();
        }
        if(ApplyFreeLayout("arrange",ids,byRisk?"风险项排在前面":"整齐排列")){
            freeOffset=default;
            freeScroll?.ScrollToHome();
        }
    }
    void MoveFreeNote(O note,double x,double y)
    {
        var workspace=CardWorkspace();var pos=CardPoint(x,y);
        var target=workspace.List("notes").First(n=>n.S("id")==note.S("id"));
        target["x"]=pos.I("x");target["y"]=pos.I("y");
        SaveWorkspace(workspace,"移动便签");
    }
    void EditNote(FrameworkElement anchor,O? note=null)
    {
        var host=OpenCardPanel(anchor,note==null?"添加便签":"编辑便签",300);
        var box=host.Add(Input(note.S("text")));
        box.AcceptsReturn=true;box.VerticalContentAlignment=VerticalAlignment.Top;box.Height=90;
        box.TextWrapping=TextWrapping.Wrap;box.MaxLength=500;box.VerticalScrollBarVisibility=ScrollBarVisibility.Auto;
        AutomationProperties.SetName(box,"便签内容");
        var line=host.Add(new DockPanel{Margin=new(0,8,0,0),LastChildFill=false});
        void Save(){
            string text=box.Text.Trim();if(text==""){box.Focus();return;}
            var workspace=CardWorkspace();var notes=workspace.Arr("notes");
            if(note==null){
                int offset=notes.Count%5*18;
                var item=CardPoint(freeScroll!.HorizontalOffset+freeScroll.ViewportWidth-260-offset,freeScroll.VerticalOffset+29+offset);
                item["text"]=text;item["id"]=Guid.NewGuid().ToString("D");notes.Add(item);
            }else notes.OfType<O>().First(n=>n.S("id")==note.S("id"))["text"]=text;
            SaveWorkspace(workspace,"保存便签");
        }
        line.Add(Btn("保存便签",Save,"",1),Dock.Right);
        if(note!=null)line.Add(Btn("删除",()=>{
            var workspace=CardWorkspace();var notes=workspace.Arr("notes");
            notes.Remove(notes.OfType<O>().First(n=>n.S("id")==note.S("id")));
            SaveWorkspace(workspace,"删除便签");
        }, "\uE74D"));
        SmallHint(host,"便签只显示在自由板，不会变成任务。");
        var previous=box.Text;ProtectCardEdit(()=>box.Text!=previous,Save);
        CardEnter(box,Save);ShowCardPanel(box,true);
    }
    Border NoteFace(O note)
    {
        var label=Text(note.S("text"),14,Ink);label.TextWrapping=TextWrapping.Wrap;
        label.VerticalAlignment=VerticalAlignment.Top;
        var box=new Border{Width=noteWidth,Height=130,Padding=new(13),Background=Sand,Child=label,
            BorderBrush=Rule,BorderThickness=new(1),CornerRadius=new(6),Focusable=true,Cursor=Cursors.Hand,ToolTip=note.S("text")};
        AutomationProperties.SetName(box,"便签 "+note.S("text"));
        Point start=default;
        box.MouseLeftButtonDown+=(_,e)=>{SelectTask(0);RefreshCardSelection();start=e.GetPosition(box);box.Focus();box.CaptureMouse();e.Handled=true;};
        box.MouseMove+=(_,e)=>{
            if(!box.IsMouseCaptured||e.LeftButton!=MouseButtonState.Pressed||(start-e.GetPosition(box)).Length<5)return;
            box.ReleaseMouseCapture();movingNote=(note,start);
            try{DragDrop.DoDragDrop(box,new DataObject("APlus.ProjectNote",note.S("id")),DragDropEffects.Move);}
            finally{movingNote=null;}
        };
        box.MouseLeftButtonUp+=(_,e)=>{
            if(!box.IsMouseCaptured)return;
            box.ReleaseMouseCapture();e.Handled=true;EditNote(box,note);
        };
        box.KeyDown+=(_,e)=>{
            if(e.Key==Key.Enter){EditNote(box,note);e.Handled=true;}
        };
        return box;
    }
    // Paging and expansion only affect this editor's view. Persist membership
    // and geometry together for a single undo, including every member's origin.
    FrameworkElement StackFace(int member,int[] ids)
    {
        int root=ids[0];
        var frame=new DockPanel{Width=tileWidth,Focusable=true};
        var rail=frame.Add(Row(),Dock.Bottom);rail.Margin=new(0,10,0,0);
        var body=frame.Add(new Grid());
        bool open=expandedStacks.Contains(root),partial=PartialStack(root);
        int index=0;
        string count=partial?$"显示 {ids.Length} / 共 {stackTotals[root]} 张":$"{ids.Length} 张";
        TextBlock? counter=null;
        void Show(int delta,int go=0){
            int old=ids[index];
            index=go>0?Array.IndexOf(ids,go):(index+delta+ids.Length)%ids.Length;
            int current=ids[index];
            stackFront[root]=current;
            if(counter!=null&&!partial)counter.Text=$"{index+1} / {ids.Length} 张 · 展开";
            if(body.Children.Count>0){
                freeFaces.Remove(old);body.Children.Clear();manualStackIDs.Clear();
                if(current!=Selected){
                    SelectTaskOnly(current);RefreshCardSelection();
                    cardFocus=frame;if(Shell.IsActive)frame.Focus();
                }
            }
            for(int i=Math.Min(2,ids.Length-1);i>0;i--)body.Add(new Border{Margin=new(7*i,4*i,7*i,-4*i),Background=i==2?Stage:Head,
                BorderBrush=Split,BorderThickness=new(1),CornerRadius=new(9),IsHitTestVisible=false});
            var card=body.Add(Card(Items[current],"free"));freeFaces[current]=card;
            if(!partial){
                var grip=body.Add(new Border{Width=11,HorizontalAlignment=HorizontalAlignment.Left,Background=Brushes.Transparent,
                    Cursor=Cursors.SizeAll,ToolTip="拖动手柄移动整叠",Child=new Border{Width=4,Height=32,CornerRadius=new(2),Background=Sub}});
                AutomationProperties.SetName(grip,"移动整叠");
                Point offset=default;
                grip.MouseLeftButtonDown+=(_,e)=>{
                    SelectTaskOnly(current);RefreshCardSelection();offset=e.GetPosition(body);
                    grip.CaptureMouse();e.Handled=true;
                };
                grip.MouseMove+=(_,e)=>{
                    if(!grip.IsMouseCaptured||e.LeftButton!=MouseButtonState.Pressed||(offset-e.GetPosition(body)).Length<5)return;
                    grip.ReleaseMouseCapture();DragCard(grip,Items[current],"free",offset,false);
                };
                grip.MouseLeftButtonUp+=(_,e)=>{grip.ReleaseMouseCapture();e.Handled=true;};
            }
            if(delta!=0&&current!=old&&SystemParameters.ClientAreaAnimation&&!SystemParameters.IsRemoteSession){
                var motion=new TranslateTransform();card.RenderTransform=motion;
                motion.BeginAnimation(TranslateTransform.YProperty,new DoubleAnimation(13*Math.Sign(delta),0,
                    TimeSpan.FromMilliseconds(145)){DecelerationRatio=.85,FillBehavior=FillBehavior.Stop});
            }
        }
        Border Control(string name,string icon,string tip,Action act){
            var b=rail.Add(Btn(name,act,icon,0,tip));
            b.Height=26;b.Margin=new(0);b.Padding=new(5,0,5,0);return b;
        }
        if(open){
            freeFaces[member]=body.Add(Card(Items[member],"free"));
            if(!partial){
                var take=Control("取出这张","",$"取出 #{member}，保留其他卡片",()=>SeparateCard(root,member,false));
                AutomationProperties.SetName(take,$"#{member} 取出这张");
            }
            if(member!=root)return frame;
            var close=Control(count+" · 收起","","收起这组卡片",()=>ToggleStack(root));
            AutomationProperties.SetName(close,"收起");
            if(!partial){
                int Current()=>ids.Contains(Selected)?Selected:root;
                Control("拆开整叠","","保留任务，解除叠放",()=>SeparateCard(root,Current(),true));
            }
            return frame;
        }
        index=Array.IndexOf(ids,stackFront[root]);
        if(ids.Length>1){
            Control("","\uE70E","上一张",()=>Show(-1));
            var expand=Control(count,"","展开这组卡片",()=>ToggleStack(root));
            AutomationProperties.SetName(expand,"展开");
            counter=((StackPanel)expand.Child).Children.OfType<TextBlock>().Single();
            Control("","\uE70D","下一张",()=>Show(1));
            stackTurns[root]=delta=>Show(delta);
            frame.PreviewMouseWheel+=(_,e)=>{e.Handled=true;Show(e.Delta>0?-1:1);};
            frame.PreviewKeyDown+=(_,e)=>{
                if(e.Key is Key.Up or Key.Down){e.Handled=true;Show(e.Key==Key.Up?-1:1);}
            };
        }else rail.Add(Text(count,12,Sub)).ToolTip=PartialStackHint(root);
        int risks=ids.Count(id=>Items[id].S("blocked")!=""||CardOverdue(Items[id]));
        if(risks>0){
            var alert=Control("风险 "+risks,"","跳到下一张逾期或受阻的卡片",()=>{
                int id=Enumerable.Range(1,ids.Length).Select(i=>ids[(index+i)%ids.Length]).First(candidate=>Items[candidate].S("blocked")!=""||CardOverdue(Items[candidate]));
                Show(1,id);
            });
            ((StackPanel)alert.Child).Children.OfType<TextBlock>().First().Foreground=Risk;
        }
        Show(0);
        return frame;
    }
    Point FreeLocation(int id)=>freeLocations[id.ToString()] is O at?new Point(at.I("x"),at.I("y")):TileLocation(Items[id].I("row")-1);
    void RevealFreeCard(int id)
    {
        Point point=FreeLocation(id);
        freeScroll!.ScrollToHorizontalOffset(Math.Max(0,point.X-14));freeScroll.ScrollToVerticalOffset(Math.Max(0,point.Y-14));
    }
    (int Target,Point Point)? stackHover;
    DispatcherTimer? stackTimer;
    Border? stackPreview;
    void CancelStackPreview()
    {
        stackTimer?.Stop();stackTimer=null;stackHover=null;
        if(stackPreview?.Parent is Canvas canvas)canvas.Children.Remove(stackPreview);
        stackPreview=null;
    }
    void PreviewStack(Canvas canvas,int target,Rect bounds,Point at)
    {
        if(stackHover is {} hover&&hover.Target==target&&(hover.Point-at).Length<=9)return;
        CancelStackPreview();
        if(target==0)return;
        stackHover=(target,at);
        var timer=stackTimer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(500)};
        timer.Tick+=(_,_)=>{
            timer.Stop();
            if(stackTimer!=timer||draggedCard==null||!canvas.IsLoaded)return;
            string text=freeGroups.TryGetValue(target,out var group)?$"松手加入，共 {group.Length+1} 张":"松手叠放 2 张";
            int face=group==null?target:stackFront[target];
            string title=$"#{face}  {Items[face].S("title")}";
            var lines=new StackPanel{VerticalAlignment=VerticalAlignment.Center,Margin=new(8,0,8,0)};
            lines.Add(Text(text,13,Brushes.White,true)).TextAlignment=TextAlignment.Center;
            lines.Add(Text(title,11.5,Brushes.White)).TextAlignment=TextAlignment.Center;
            var preview=stackPreview=new Border{Width=bounds.Width-18,Height=54,Background=Primary,CornerRadius=new(9),Child=lines,IsHitTestVisible=false};
            AutomationProperties.SetName(preview,text+" · "+title);
            Canvas.SetLeft(preview,bounds.X+9);Canvas.SetTop(preview,bounds.Y+(Design.Layout.Kanban.CardHeight-preview.Height)/2);
            Panel.SetZIndex(preview,10);canvas.Children.Add(preview);
        };
        timer.Start();
    }
    // Only materialized tiles can be hit. Respect z-order and the Note layer,
    // and use the same hit test at release even if the last DragOver was stale.
    (int id,Rect bounds) FreeHit(Canvas canvas,int source,Point at)
    {
        int best=-1,target=0;
        Rect bounds=Rect.Empty;
        foreach(FrameworkElement item in canvas.Children){
            if(item==stackPreview)continue;
            int id=(int)item.Tag;
            if(id==source)continue;
            var r=new Rect(Canvas.GetLeft(item),Canvas.GetTop(item),item.ActualWidth,item.ActualHeight);
            int z=Panel.GetZIndex(item);
            if(z<best||!r.Contains(at))continue;
            best=z;target=id;bounds=r;
        }
        return (target,bounds);
    }
    (int id,Rect bounds) StackTarget(Canvas canvas,int source,Point at)
    {
        if(stackRoot.ContainsKey(source))return default;
        var (id,bounds)=FreeHit(canvas,source,at);
        if(id==0||stackRoot.TryGetValue(id,out int root)&&(PartialStack(root)||expandedStacks.Contains(root)))return default;
        bounds.Height=Design.Layout.Kanban.CardHeight;
        var center=bounds;
        center.Inflate(-bounds.Width*.21,-bounds.Height*.21);
        return center.Contains(at)?(id,bounds):default;
    }
    void DropFreeCard(Canvas canvas,int id,Point at,Point offset,bool swipe)
    {
        int root=stackRoot.GetValueOrDefault(id,id);
        var point=CardPoint(at.X-offset.X,at.Y-offset.Y);
        if(swipe&&stackTurns.TryGetValue(root,out var turn)){
            var origin=FreeLocation(root);
            double dy=at.Y-offset.Y-origin.Y,dx=at.X-offset.X-origin.X;
            if(Math.Abs(dx)<.35*Math.Abs(dy)){
                if(Math.Abs(dy)>27)turn(dy<0?1:-1);
                return;
            }
        }
        if(PartialStack(root)){
            Status(PartialStackHint(root));return;
        }
        if(stackPreview!=null&&stackHover is {} hover&&(hover.Point-at).Length<=9&&StackTarget(canvas,id,at).id==hover.Target){
            int target=hover.Target;
            int count=(freeGroups.GetValueOrDefault(target)?.Length??1)+1;
            if(ApplyFreeLayout("stack",[id],$"已叠放 {count} 张，点张数展开",target:target)){
                expandedStacks.Remove(target);stackFront[target]=id;SelectTaskOnly(id);RenderCards();
            }
        }else if(expandedStacks.Contains(root)&&freeGroups.ContainsKey(root)){
            if(!FreeHit(canvas,id,at).bounds.IsEmpty){Status("拖到空白处松手，即可取出这张卡。");return;}
            SeparateCard(root,id,false,point);
        }else ApplyFreeLayout("move",[root],freeGroups.ContainsKey(root)?"已移动整叠":"已移动卡片",point);
    }
    FrameworkElement FreeCards(int[] ids)
    {
        var workspace=Plan.Obj("cardWorkspace");
        var positions=workspace.Obj("positions");
        CancelStackPreview();
        var dots=new DrawingBrush(new GeometryDrawing(Split,null,new EllipseGeometry(new Point(9,9),1,1))){
            TileMode=TileMode.Tile,ViewportUnits=BrushMappingMode.Absolute,Viewport=new Rect(0,0,19,19),ViewboxUnits=BrushMappingMode.Absolute,Viewbox=new Rect(0,0,19,19)};
        dots.Freeze();
        var canvas=new Canvas{Width=Math.Max(980,ActualWidth),Height=750,AllowDrop=true,Background=dots};
        var scroll=freeScroll=new ScrollViewer{Content=canvas,Background=Rail,HorizontalScrollBarVisibility=ScrollBarVisibility.Auto,
            VerticalScrollBarVisibility=ScrollBarVisibility.Auto};
        freeFaces.Clear();stackRoot.Clear();stackTurns.Clear();
        var groups=freeGroups;groups.Clear();stackTotals.Clear();stacksWithPhase.Clear();
        foreach(var stack in workspace.List("stacks")){
            var all=Ids(stack.Arr("ids"));
            var members=all.Where(cardVisible.Contains).ToArray();
            if(members.Length==0)continue;
            int root=members[0];
            groups[root]=members;stackTotals[root]=all.Length;
            if(all.Any(id=>Items.GetValueOrDefault(id)?["phaseSummary"]!=null))stacksWithPhase.Add(root);
            if(!expandedStacks.Contains(root)&&members.Contains(Selected))stackFront[root]=Selected;
            else if(!members.Contains(stackFront.GetValueOrDefault(root)))stackFront[root]=root;
            foreach(int id in members)stackRoot[id]=root;
        }
        if(pair==null)SelectedIDs.RemoveWhere(id=>!IsFreeFace(id));
        if(!SelectedIDs.Contains(rangeAnchor))rangeAnchor=Selected;
        if(!SelectedIDs.SetEquals(manualStackIDs))manualStackIDs.Clear();
        var tiles=new List<(Rect bounds,int id,O? note,int[]? group)>();
        double width=0,height=0;
        void AddTile(Rect bounds,int id,O? note,int[]? group){
            tiles.Add((bounds,id,note,group));
            width=Math.Max(width,bounds.Right+20);height=Math.Max(height,bounds.Bottom+104);
        }
        // Recycle only what crosses the viewport edge. Twenty thousand tasks
        // should not allocate twenty thousand trees of WPF controls.
        var shown=new Dictionary<int,FrameworkElement>();
        bool initialized=false;
        void Layout(){
            if(scroll!=freeScroll||!scroll.IsLoaded||scroll.ViewportWidth<=0)return;
            int cols=Math.Max(1,(int)((Math.Max(600,scroll.ViewportWidth)-16)/290));
            if(!initialized||cols!=freeColumns){
                freeColumns=cols;initialized=true;
                tiles.Clear();canvas.Children.Clear();shown.Clear();freeFaces.Clear();stackTurns.Clear();
                width=height=0;
                freeLocations=positions.Count==0&&workspace.Arr("notes").Count==0?new O():
                    CardRequest("cardLayout",new O{["columns"]=freeColumns}).Obj("points");
                foreach(int id in ids){
                    int root=stackRoot.GetValueOrDefault(id,id);
                    var members=groups.GetValueOrDefault(root);
                    if(members!=null&&id!=root&&!expandedStacks.Contains(root))continue;
                    Point pt=FreeLocation(id);
                    AddTile(new Rect(pt.X,pt.Y,tileWidth,Design.Layout.Kanban.CardHeight+(members!=null?42:0)),id,null,members);
                }
                foreach(var note in workspace.List("notes"))AddTile(new Rect(note.I("x"),note.I("y"),noteWidth,130),0,note,null);
            }
            canvas.Width=Math.Max(scroll.ViewportWidth,width);
            canvas.Height=Math.Max(scroll.ViewportHeight,height);
            var viewport=new Rect(scroll.HorizontalOffset-280,scroll.VerticalOffset-180,scroll.ViewportWidth+560,scroll.ViewportHeight+360);
            foreach(var i in shown.Keys.Where(i=>!viewport.IntersectsWith(tiles[i].bounds)).ToArray()){
                var current=tiles[i];
                freeFaces.Remove(current.group==null||expandedStacks.Contains(current.group[0])?current.id:stackFront[current.id]);
                if(current.group!=null)stackTurns.Remove(current.id);
                canvas.Children.Remove(shown[i]);shown.Remove(i);
            }
            for(int i=0;i<tiles.Count;i++){
                var tile=tiles[i];
                if(shown.ContainsKey(i)||!viewport.IntersectsWith(tile.bounds))continue;
                FrameworkElement item;
                if(tile.note!=null)item=NoteFace(tile.note);
                else if(tile.group!=null)item=StackFace(tile.id,tile.group);
                else item=freeFaces[tile.id]=Card(Items[tile.id],"free");
                item.Width=tile.bounds.Width;item.Tag=tile.id;
                Canvas.SetLeft(item,tile.bounds.Left);Canvas.SetTop(item,tile.bounds.Top);
                Panel.SetZIndex(item,tile.note!=null?2:tile.group!=null?1:0);
                canvas.Children.Add(item);shown[i]=item;
            }
        }
        scroll.Loaded+=(_,_)=>{Layout();scroll.ScrollToHorizontalOffset(freeOffset.X);scroll.ScrollToVerticalOffset(freeOffset.Y);};
        scroll.ScrollChanged+=(_,_)=>Layout();
        canvas.DragOver+=(_,e)=>{
            if(draggedCard==null&&movingNote==null)return;
            e.Effects=DragDropEffects.Move;e.Handled=true;
            if(draggedCard is {} drag){
                var at=e.GetPosition(canvas);
                var target=StackTarget(canvas,drag.Task.I("id"),at);
                PreviewStack(canvas,target.id,target.bounds,at);
            }
        };
        canvas.DragLeave+=(_,e)=>{if(!new Rect(canvas.RenderSize).Contains(e.GetPosition(canvas)))CancelStackPreview();};
        canvas.Drop+=(_,e)=>{
            e.Handled=true;
            var at=e.GetPosition(canvas);
            if(movingNote is {} note)
                Run(()=>MoveFreeNote(note.Note,at.X-note.Offset.X,at.Y-note.Offset.Y));
            else if(draggedCard is {} drag)
                Run(()=>DropFreeCard(canvas,drag.Task.I("id"),at,drag.Offset,drag.Swipe));
        };
        AutomationProperties.SetName(canvas,"自由板画布");
        canvas.MouseLeftButtonDown+=(_,e)=>{
            if(e.OriginalSource!=canvas)return;
            manualStackIDs.Clear();SelectTask(0);RefreshCardSelection();
            if(e.ClickCount==2)QuickAddCard(canvas,position:e.GetPosition(canvas));
        };
        return scroll;
    }
}
