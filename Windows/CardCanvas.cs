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
    void FreeTools(StackPanel tools)
    {
        var stack=tools.Add(Btn("叠放",StackActions,"\uE81E",0,"Ctrl 或 Shift 点选多张卡片，再点叠放"));
        stack.Padding=new(7,0,7,0);
        Border? add=null;add=tools.Add(Btn("便签",()=>EditNote(add!),"\uE70B"));
        tools.Add(Btn("整理 ﹀",()=>Pop(("整齐排列",()=>ArrangeCards(false)),("优先摆放风险项",()=>ArrangeCards(true)))));
    }
    void StackActions()
    {
        if(SelectedIDs.Count>=2){StackSelected();return;}
        var actions=new List<(string,Action)>();
        if(stackRoot.TryGetValue(Selected,out int root)){
            int id=Selected;
            if(stackTurns.TryGetValue(root,out var turn)&&!expandedStacks.Contains(root)){
                actions.Add(("上一张",()=>turn(-1)));actions.Add(("下一张",()=>turn(1)));
            }
            actions.Add(("取出当前卡片",()=>TakeFromStack(root,id)));
            actions.Add(("拆开整叠",()=>Unstack(root)));
        }else if(cardVisible.Count>1)actions.Add(($"叠放可见的 {cardVisible.Count} 项",()=>{SelectCards(true);StackSelected();}));
        if(stackRoot.Count>0){
            actions.Add(("展开全部叠放",()=>{expandedStacks.UnionWith(stackRoot.Values);RenderCards();}));
            actions.Add(("收起全部叠放",()=>{expandedStacks.Clear();RenderCards();}));
        }
        if(actions.Count==0)Status("按住 Ctrl 或 Shift 点选两张以上卡片，再点「叠放」。");
        else Pop(actions.ToArray());
    }
    void TakeFromStack(int root,int id)
    {
        var workspace=CardWorkspace();
        var stacks=workspace.Arr("stacks");
        var group=stacks.OfType<O>().First(s=>Ids(s.Arr("ids")).Contains(root));
        var rest=Ids(group.Arr("ids")).Where(member=>member!=id).ToArray();
        if(rest.Length<2)stacks.Remove(group);
        else group["ids"]=JsonSerializer.SerializeToNode(rest);
        expandedStacks.Remove(root);stackFront.Remove(root);
        SaveWorkspace(workspace,"取出当前卡片");
    }
    void StackSelected()
    {
        int[] ids=Ids(cardBoard.Arr("ids")).Where(SelectedIDs.Contains).ToArray();
        if(ids.Length<2){
            Status("按住 Ctrl 或 Shift 点选两张以上卡片，再点「叠放」。打开堆叠右侧菜单可拆开。");
            return;
        }
        if(Plan.Obj("cardWorkspace").List("stacks").Any(s=>Ids(s.Arr("ids")).Any(SelectedIDs.Contains))){
            Status("所选任务已在叠放中，请先拆开。");return;
        }
        if(SelectedIDs.Contains(rangeAnchor))ids=ids.OrderByDescending(id=>id==rangeAnchor).ToArray();
        var workspace=CardWorkspace();
        workspace.Arr("stacks").Add(new O{["ids"]=JsonSerializer.SerializeToNode(ids)});
        SelectTaskOnly(ids[0]);stackFront[ids[0]]=ids[0];expandedStacks.Remove(ids[0]);
        SaveWorkspace(workspace,$"已叠放 {ids.Length} 张卡片");
    }
    void Unstack(int root)
    {
        var workspace=CardWorkspace();
        var stacks=workspace.Arr("stacks");
        var group=stacks.OfType<O>().First(s=>Ids(s.Arr("ids")).Contains(root));
        stacks.Remove(group);stackFront.Remove(root);expandedStacks.Remove(root);
        SaveWorkspace(workspace,"拆开卡片");
    }
    void ArrangeCards(bool byRisk)
    {
        var workspace=CardWorkspace();
        var positions=workspace.Obj("positions");
        var ids=Ids(cardBoard.Arr("ids"));
        if(byRisk){
            var risk=Ids(CardRequest("cardBoard",new O{["view"]=new O{["filters"]=new A("risk")}}).Arr("ids")).ToHashSet();
            ids=ids.OrderByDescending(risk.Contains).ToArray();
        }
        for(int i=0;i<ids.Length;i++){
            var point=TileLocation(i);positions[ids[i].ToString()]=CardPoint(point.X,point.Y);
        }
        SaveWorkspace(workspace,byRisk?"风险项排在前面":"整齐排列");
        freeScroll?.ScrollToHome();
    }
    void MoveFreeObject(int id,O? note,double x,double y)
    {
        var workspace=CardWorkspace();var pos=CardPoint(x,y);
        if(note==null){
            workspace.Obj("positions")[id.ToString()]=pos;
        }else{
            var target=workspace.List("notes").First(n=>n.S("id")==note.S("id"));
            target["x"]=pos.I("x");target["y"]=pos.I("y");
        }
        SaveWorkspace(workspace,note==null?"移动卡片位置":"移动便签");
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
    // A stack is a projection of task IDs. Paging and expanding are ephemeral;
    // moving the collapsed face changes its first card's position only.
    FrameworkElement StackFace(int root,int[] ids)
    {
        var frame=new DockPanel{Width=tileWidth,Focusable=true};
        var rail=frame.Add(Row(),Dock.Bottom);rail.Margin=new(0,10,0,0);
        var body=frame.Add(new Grid());
        var risk=ids.Where(id=>Items[id].S("blocked")!=""||CardOverdue(Items[id])).ToArray();
        bool open=expandedStacks.Contains(root);
        int index=open?0:Math.Max(0,Array.IndexOf(ids,stackFront.GetValueOrDefault(root)));
        var count=Text("",11.5,Sub,true);count.TextAlignment=TextAlignment.Center;count.MinWidth=37;count.MaxWidth=64;
        void Show(int delta,int go=0){
            int old=ids[index];
            index=go>0?Array.IndexOf(ids,go):(index+delta+ids.Length)%ids.Length;
            int current=ids[index];
            if(!open||!stackFront.ContainsKey(root))stackFront[root]=current;
            count.Text=(index+1)+"/"+ids.Length;count.ToolTip=count.Text;
            if(body.Children.Count>0){
                freeFaces.Remove(old);body.Children.Clear();SelectTaskOnly(current);RefreshCardSelection();
                cardFocus=frame;if(Shell.IsActive)frame.Focus();
            }
            for(int i=2;i>0&&!open;i--)body.Add(new Border{Margin=new(7*i,4*i,7*i,-4*i),Background=i==2?Stage:Head,
                BorderBrush=Split,BorderThickness=new(1),CornerRadius=new(9),IsHitTestVisible=false});
            var card=body.Add(Card(Items[current],"free"));freeFaces[current]=card;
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
        if(!open){
            Control("","\uE70E","上一张",()=>Show(-1));rail.Add(count);
            Control("","\uE70D","下一张",()=>Show(1));
            stackTurns[root]=delta=>Show(delta);
            frame.PreviewMouseWheel+=(_,e)=>{e.Handled=true;Show(e.Delta>0?-1:1);};
            frame.PreviewKeyDown+=(_,e)=>{
                if(e.Key is Key.Up or Key.Down){e.Handled=true;Show(e.Key==Key.Up?-1:1);}
            };
        }else rail.Add(Text($"{ids.Length} 项",12,Sub));
        if(risk.Length>0){
            var alert=Control("风险 "+risk.Length,"","跳到下一张逾期或受阻的卡片",()=>{
                int start=open?Math.Max(0,Array.IndexOf(ids,Selected)):index;
                int id=Enumerable.Range(1,ids.Length).Select(i=>ids[(start+i)%ids.Length]).First(candidate=>Items[candidate].S("blocked")!=""||CardOverdue(Items[candidate]));
                if(!open)Show(1,id);
                else{
                    SelectTaskOnly(id);RefreshCardSelection();
                    if(freeFaces.TryGetValue(id,out var card))card.BringIntoView();
                    else RevealFreeCard(id);
                }
            });
            ((StackPanel)alert.Child).Children.OfType<TextBlock>().First().Foreground=Risk;
        }
        Control(open?"收起":"展开","","临时展开或收起这一组",()=>{
            if(open)expandedStacks.Remove(root);else expandedStacks.Add(root);
            RenderCards();
        });
        Control("拆开","","保留任务，解除叠放",()=>Unstack(root));
        Show(0);
        return frame;
    }
    void RevealFreeCard(int id)
    {
        var at=Plan.Obj("cardWorkspace").Obj("positions")[id.ToString()] as O;
        Point point=at==null?TileLocation(Items[id].I("row")-1):new Point(at.I("x"),at.I("y"));
        freeScroll!.ScrollToHorizontalOffset(Math.Max(0,point.X-14));freeScroll.ScrollToVerticalOffset(Math.Max(0,point.Y-14));
    }
    FrameworkElement FreeCards(int[] ids)
    {
        var workspace=Plan.Obj("cardWorkspace");
        var positions=workspace.Obj("positions");
        double x=freeScroll?.HorizontalOffset??0,y=freeScroll?.VerticalOffset??0;
        var dots=new DrawingBrush(new GeometryDrawing(Split,null,new EllipseGeometry(new Point(9,9),1,1))){
            TileMode=TileMode.Tile,ViewportUnits=BrushMappingMode.Absolute,Viewport=new Rect(0,0,19,19),ViewboxUnits=BrushMappingMode.Absolute,Viewbox=new Rect(0,0,19,19)};
        dots.Freeze();
        var canvas=new Canvas{Width=Math.Max(980,ActualWidth),Height=750,AllowDrop=true,Background=dots};
        var scroll=freeScroll=new ScrollViewer{Content=canvas,Background=Rail,HorizontalScrollBarVisibility=ScrollBarVisibility.Auto,
            VerticalScrollBarVisibility=ScrollBarVisibility.Auto};
        freeFaces.Clear();stackRoot.Clear();stackTurns.Clear();
        var groups=new Dictionary<int,int[]>();
        foreach(var stack in workspace.List("stacks")){
            var members=Ids(stack.Arr("ids")).Where(cardVisible.Contains).ToArray();
            if(members.Length<2)continue;
            int root=members[0];
            groups[root]=members;
            foreach(int id in members)stackRoot[id]=root;
        }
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
                foreach(int id in ids){
                    int root=stackRoot.GetValueOrDefault(id,id);
                    var members=groups.GetValueOrDefault(root);
                    bool isFace=members!=null&&id==members[0];
                    if(members!=null&&!isFace&&!expandedStacks.Contains(root))continue;
                    int location=isFace?root:id;
                    var at=positions[location.ToString()] as O;
                    Point pt=at==null?TileLocation(Items[location].I("row")-1):new Point(at.I("x"),at.I("y"));
                    AddTile(new Rect(pt.X,pt.Y,tileWidth,Design.Layout.Kanban.CardHeight+(isFace?42:0)),location,null,isFace?members:null);
                }
                foreach(var note in workspace.List("notes"))AddTile(new Rect(note.I("x"),note.I("y"),noteWidth,130),0,note,null);
            }
            canvas.Width=Math.Max(scroll.ViewportWidth,width);
            canvas.Height=Math.Max(scroll.ViewportHeight,height);
            var viewport=new Rect(scroll.HorizontalOffset-280,scroll.VerticalOffset-180,scroll.ViewportWidth+560,scroll.ViewportHeight+360);
            foreach(var i in shown.Keys.Where(i=>!viewport.IntersectsWith(tiles[i].bounds)).ToArray()){
                var current=tiles[i];
                freeFaces.Remove(current.group==null?current.id:expandedStacks.Contains(current.id)?current.group[0]:stackFront[current.id]);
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
                item.Width=tile.bounds.Width;
                Canvas.SetLeft(item,tile.bounds.Left);Canvas.SetTop(item,tile.bounds.Top);
                Panel.SetZIndex(item,tile.note!=null?2:tile.group!=null?1:0);
                canvas.Children.Add(item);shown[i]=item;
            }
        }
        scroll.Loaded+=(_,_)=>{scroll.ScrollToHorizontalOffset(x);scroll.ScrollToVerticalOffset(y);Layout();};
        scroll.ScrollChanged+=(_,_)=>Layout();
        canvas.DragOver+=(_,e)=>{if(draggedCard==null&&movingNote==null)return;e.Effects=DragDropEffects.Move;e.Handled=true;};
        canvas.Drop+=(_,e)=>{
            e.Handled=true;
            var at=e.GetPosition(canvas);
            if(movingNote is {} note)
                Run(()=>MoveFreeObject(0,note.Note,at.X-note.Offset.X,at.Y-note.Offset.Y));
            else if(draggedCard is {} drag){
                int id=drag.Task.I("id"),root=stackRoot.GetValueOrDefault(id,id);
                if(expandedStacks.Contains(root)&&groups.TryGetValue(root,out var group)&&group[0]!=id)root=id;
                double left=at.X-drag.Offset.X,top=at.Y-drag.Offset.Y;
                if(drag.Swipe&&stackTurns.TryGetValue(root,out var turn)){
                    var tile=tiles.First(t=>t.id==root);
                    double dy=top-tile.bounds.Top;
                    if(Math.Abs(dy)>27&&Math.Abs(left-tile.bounds.Left)<.35*Math.Abs(dy)){
                        turn(dy<0?1:-1);return;
                    }
                }
                Run(()=>MoveFreeObject(root,null,left,top));
            }
        };
        AutomationProperties.SetName(canvas,"自由板画布");
        canvas.MouseLeftButtonDown+=(_,e)=>{
            if(e.OriginalSource!=canvas)return;
            SelectTask(0);RefreshCardSelection();
            if(e.ClickCount==2)QuickAddCard(canvas,position:e.GetPosition(canvas));
        };
        return scroll;
    }
}
