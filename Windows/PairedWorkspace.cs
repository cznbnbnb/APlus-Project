using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace APlus;

sealed partial class Editor
{
    readonly List<Board> pairGrids=[];
    Action<int>? revealPairLane;
    internal bool InPairScope(int id)=>cardVisible.Contains(id);
    void RememberPairGrids()
    {
        foreach(var grid in pairGrids)
            gridOrigins[grid.PaneKey]=(grid.X,grid.Y,grid.Pan,grid.Zoom,grid.TimeZoom);
        pairGrids.Clear();revealPairLane=null;
    }
    internal void AlignPairRows(Board source)
    {
        if(pair?.Stacked!=false||pairGrids.Count!=2)return;
        foreach(var grid in pairGrids){
            if(grid==source||grid.ActualHeight==0||grid.Y==source.Y&&grid.Zoom==source.Zoom)continue;
            grid.Y=source.Y;grid.Zoom=source.Zoom;grid.InvalidateVisual();
        }
    }
    internal ContextMenu PairMenu(Board sender,int id,string field,Point at)
    {
        var actions=new List<(string,Action)>{("任务详情",()=>EditCard(Items[id]))};
        foreach(var key in new[]{field=="id"?"title":field,"status","owner","progress","due","note"}.Distinct())
            actions.Add(("编辑"+CardLabel(key),()=>PairCell(sender,id,key,at,false)));
        actions.Add(("单独打开"+ViewName(sender.Pane!),()=>SwitchView(sender.Pane!)));
        actions.Add(("-",()=>{}));actions.Add((SelectedIDs.Count>1?$"删除已选 {SelectedIDs.Count} 项":"删除任务",Delete));
        return Menu(actions.ToArray());
    }
    internal void PairText(Board pane,string text)
    {
        if(Task==null){QuickAddCard(pane,prefill:new O{["title"]=text});return;}
        string key=pane.Pane=="table"&&Col!="id"?Col:"title";
        var cell=pane.Cell(Selected,key);
        PairCell(pane,Selected,key,new Point(cell.X,cell.Bottom),false,text);
    }
    internal void PairCell(Board sender,int id,string key,Point point,bool full,string? initialText=null)
    {
        if(KeepCardEdit())return;
        SelectTask(id,key);
        if(full){EditCard(Items[id]);return;}
        if(key is "id" or "")return;
        QuickCard(Items[id],key,sender,initialText:initialText);
        if(cardPanel!=null){cardAnchorPoint=point;PositionCardPanel();}
    }
    void SyncPairSelection()
    {
        if(pair==null||!ShowingKanban||cardContent.Child==null)return;
        foreach(var grid in pairGrids){
            if(Selected!=0 && grid.ActualHeight>0 && !grid.IsKeyboardFocusWithin)grid.Ensure(Selected,"title");
            grid.InvalidateVisual();
        }
        if(Selected==0 || Task==null)return;
        revealPairLane?.Invoke(Selected);
        foreach(var list in cardLists)
            if(!list.IsKeyboardFocusWithin && list.Items.Contains(Task))list.ScrollIntoView(Task);
        if(pair.Contains("free")&&freeScroll?.IsKeyboardFocusWithin==false){
            int tile=Selected;
            if(stackRoot.TryGetValue(Selected,out int root)&&!expandedStacks.Contains(root)){
                tile=root;
                if(stackFront[root]!=Selected&&stackTurns.TryGetValue(root,out var turn)){
                    var ids=freeGroups[root];
                    turn(Array.IndexOf(ids,Selected)-Array.IndexOf(ids,stackFront[root]));
                }else stackFront[root]=Selected;
            }
            var pt=FreeLocation(tile);
            if(pt.X<freeScroll.HorizontalOffset||pt.X+tileWidth>freeScroll.HorizontalOffset+freeScroll.ViewportWidth||
               pt.Y<freeScroll.VerticalOffset||pt.Y+Design.Layout.Kanban.CardHeight>freeScroll.VerticalOffset+freeScroll.ViewportHeight)
                RevealFreeCard(tile);
        }
    }

    FrameworkElement PairedWorkspace(ViewPair layout,int[] ids)
    {
        var area=new Grid{ClipToBounds=true};
        AutomationProperties.SetName(area,layout.Title);
        bool stacked=layout.Stacked;
        for(int i=0;i<3;i++){
            var length=i==1?new GridLength(10):new GridLength(i==0?layout.Ratio:1-layout.Ratio,GridUnitType.Star);
            if(stacked)area.RowDefinitions.Add(new(){Height=length,MinHeight=i==1?10:128});
            else area.ColumnDefinitions.Add(new(){Width=length,MinWidth=i==1?10:276});
        }
        void Put(UIElement piece,int index)
        {
            if(stacked)Grid.SetRow(piece,index);else Grid.SetColumn(piece,index);
            area.Children.Add(piece);
        }
        // Use the same task list and editor on both sides. Only geometry,
        // scrolling and pointer gestures are local to the individual view.
        FrameworkElement Member(string mode,bool first)
        {
            var pane=new DockPanel{ClipToBounds=true};
            AutomationProperties.SetName(pane,ViewName(mode)+"窗格");
            var bar=new DockPanel{LastChildFill=false};
            pane.Add(new Border{Child=bar,Background=Head,Height=34,Margin=new(0,0,0,4)},Dock.Top);
            void Choose(){
                if(KeepCardEdit()||pair is not {} current)return;
                void Replace(string key){
                    if(key==mode)return;
                    if(current.Contains(key)){SaveAndOpenPair(current.Swapped());return;}
                    var changed=first?current with{First=key}:current with{Second=key};
                    if(SavedPairs().Any(p=>p.Id!=current.Id&&p.Title==changed.Title))changed=changed with{Name=current.Title};
                    SaveAndOpenPair(changed);
                }
                Pop(pairParts.Select(key=>((key==mode?"✓  ":"")+ViewName(key),(Action)(()=>Replace(key)))).ToArray());
            }
            var name=bar.Add(Btn(ViewName(mode)+" ﹀",Choose,"",0,"更换这块视图"));
            AutomationProperties.SetName(name,"更换"+ViewName(mode)+"窗格");
            var full=bar.Add(Btn("",()=>SwitchView(mode),"\uE740",0,"单独打开"+ViewName(mode)+"，可在左上角回到组合"),Dock.Right);
            AutomationProperties.SetName(full,"单独打开"+ViewName(mode));
            var actions=bar.Add(Row(),Dock.Right);
            FrameworkElement child;
            switch(mode){
                case "board": child=ColumnsView();break;
                case "list": child=ListCards(ids);break;
                case "free": child=FreeCards(ids);FreeTools(actions);break;
                case "calendar": child=CalendarCards(ids);CalendarTools(actions);break;
                default:
                    var grid=new Board(this){Pane=mode,PaneKey=layout.Id.ToString()+mode};
                    if(gridOrigins.TryGetValue(grid.PaneKey,out var pos))
                        (grid.X,grid.Y,grid.Pan,grid.Zoom,grid.TimeZoom)=pos;
                    pairGrids.Add(grid);
                    grid.Recalc();
                    if(Selected!=0)grid.Loaded+=(_,_)=>{if(Selected!=0)grid.Ensure(Selected,"title");};
                    if(mode=="timeline"){
                        actions.Add(Btn("",()=>grid.ZoomBy(1/1.25,true),"\uE71F",0,"缩小时间轴"));
                        actions.Add(Btn("全程",()=>{grid.TimeZoom=1;grid.Pan=0;grid.InvalidateVisual();},"",0,"适应窗口"));
                        actions.Add(Btn("",()=>grid.ZoomBy(1.25,true),"\uE8A3",0,"放大时间轴"));
                    }
                    child=grid;break;
            }
            foreach(var button in actions.Children.OfType<Border>()){button.Padding=new(5,0,5,0);button.Height=27;}
            if(mode=="calendar"&&actions.Children[^1] is TextBlock dates)
                pane.SizeChanged+=(_,e)=>dates.Visibility=e.NewSize.Width<465?Visibility.Collapsed:Visibility.Visible;
            if(mode is "list" or "calendar"){
                child.MinWidth=mode=="list"?820:875;
                if(mode=="calendar")child.MinHeight=382;
                child=new ScrollViewer{Content=child,HorizontalScrollBarVisibility=ScrollBarVisibility.Auto,
                    VerticalScrollBarVisibility=mode=="calendar"?ScrollBarVisibility.Auto:ScrollBarVisibility.Disabled};
            }
            pane.Add(child);
            return pane;
        }
        Put(Member(layout.First,true),0);
        Put(Member(layout.Second,false),2);
        var divider=new GridSplitter{
            ResizeDirection=stacked?GridResizeDirection.Rows:GridResizeDirection.Columns,
            ResizeBehavior=GridResizeBehavior.PreviousAndNext,Background=Rail,
            HorizontalAlignment=HorizontalAlignment.Stretch,VerticalAlignment=VerticalAlignment.Stretch,
            ToolTip="拖动分隔线调整大小，双击恢复等分",KeyboardIncrement=10,ShowsPreview=true
        };
        AutomationProperties.SetName(divider,"调整组合视图比例");
        Put(divider,1);
        Put(new Border{Background=Split,CornerRadius=new(2),Width=stacked?34:3,Height=stacked?3:34,IsHitTestVisible=false},1);
        void SaveSize(bool reset)
        {
            if(pair==null)return;
            double total=(stacked?area.ActualHeight:area.ActualWidth)-10;
            if(total<=0)return;
            double size=stacked?area.RowDefinitions[0].ActualHeight:area.ColumnDefinitions[0].ActualWidth;
            double ratio=reset?0.5:Math.Clamp(size/total,0.15,0.85);
            if(stacked){
                area.RowDefinitions[0].Height=new(ratio,GridUnitType.Star);
                area.RowDefinitions[2].Height=new(1-ratio,GridUnitType.Star);
            }else{
                area.ColumnDefinitions[0].Width=new(ratio,GridUnitType.Star);
                area.ColumnDefinitions[2].Width=new(1-ratio,GridUnitType.Star);
            }
            pair=pair with{Ratio=ratio};
            KeepPair(pair);
        }
        divider.DragCompleted+=(_,e)=>{if(!e.Canceled)Run(()=>SaveSize(false));};
        divider.KeyUp+=(_,e)=>{if(e.Key is Key.Up or Key.Down or Key.Left or Key.Right)Run(()=>SaveSize(false));};
        divider.PreviewMouseDoubleClick+=(_,e)=>{e.Handled=true;Run(()=>SaveSize(true));};
        divider.MouseEnter+=(_,_)=>divider.Background=Light;
        divider.MouseLeave+=(_,_)=>divider.Background=Rail;
        return area;
    }
}
