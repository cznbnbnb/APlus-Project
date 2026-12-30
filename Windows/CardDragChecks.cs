namespace APlus;

sealed partial class Editor
{
    // Run on the hidden --test-ui shell, with the real templates, hit test,
    // virtualized lists, engine, history and dispatcher. Pass panel positions
    // directly to the gesture handlers; never move the user's system pointer.
    internal void CheckBoardDrag(Action<bool,string> pass,Func<DependencyObject,IEnumerable<ActionButton>> buttons,Action<Action> inspectDetails)
    {
        void Flush(){
            Shell.Dispatcher.Invoke(()=>{},DispatcherPriority.Background);
            Shell.UpdateLayout();
        }
        void Until(Func<bool> ready){
            var frame=new DispatcherFrame();
            var clock=Stopwatch.StartNew();
            var tick=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(12)};
            tick.Tick+=(_,_)=>{if(ready()||clock.ElapsedMilliseconds>=2500)frame.Continue=false;};
            tick.Start();Dispatcher.PushFrame(frame);tick.Stop();
            Flush();
        }
        BoardSurface BoardNow(){
            DependencyObject node=cardLists.First(list=>list.ScrollKey.mode=="board");
            while(node is not BoardSurface)node=VisualTreeHelper.GetParent(node);
            return (BoardSurface)node;
        }
        BoardColumn Lane(string key)=>BoardNow().Targets.Single(c=>c.Key==key);
        ListBoxItem RowFor(int id,string lane="未开始"){
            var list=Lane(lane).List;
            return (ListBoxItem)list.ItemContainerGenerator.ContainerFromItem(Items[id]);
        }
        Point At(FrameworkElement target,double x=.5,double y=.5)=>
            target.TranslatePoint(new Point(target.ActualWidth*x,target.ActualHeight*y),BoardNow());
        Point Field(int id,string key,string lane="未开始"){
            var box=(Border)RowFor(id,lane).Content;
            var button=buttons(box).Single(b=>key=="shortcut"?b.Tag is Action:b.Tag as string==key);
            return At(button);
        }
        BoardSurface Press(Point p,bool toggle=false){
            var board=BoardNow();
            if(!board.Press(p,1,toggle))throw new Exception("Card press missed at "+p);
            return board;
        }
        void Drag(Point start,Point end){
            var board=Press(start);
            board.Move(end);board.Release(end);
            Flush();
        }
        void Back(){Undo();Flush();}
        void View(O query){
            cardQuery=query;cardOrigin.Clear();firstCardColumn=0;locateCard=true;Chrome();locateCard=false;Flush();
        }
        pass(Change("准备看板手势",
            Edit("add",null,"title","原型","owner","甲、乙","phase","迭代 1"),
            Edit("add",null,"title","试装","owner","丙","phase","迭代 2"))&&
            Change("添加后续任务",Edit("add",null,"title","验收","pred","2FS","phase","迭代 3")),
            "Seed isolated board drag tasks");
        Flush();
        var at=Field(1,"owner");
        Press(at).Release(at);Flush();
        pass(EditingCard&&Selected==1,"A short click still opens the right quick editor");
        CloseCardPanel(false);
        at=Field(1,"title");
        inspectDetails(()=>{
            var board=BoardNow();
            if(board.Press(at,2,false))board.Release(at);
        });
        at=Field(1,"shortcut");
        Press(at).Release(at);Flush();
        pass(Items[1].S("lane")=="进行中","Click on the card shortcut still invokes its original action");
        Back();

        var revision=Revision;
        var initial=File.ReadAllBytes(FilePath);
        bool Unchanged()=>Revision==revision&&initial.SequenceEqual(File.ReadAllBytes(FilePath));
        var source=Press(Field(1,"title"));
        var end=At(Lane("进行中").List,.5,.08);
        source.Move(end);
        pass(Unchanged()&&Lane("进行中").Frame.BorderBrush==Blue&&!EditingCard,"Moving across the empty-lane add prompt previews with no write");
        Shell.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice,PresentationSource.FromVisual(Shell),Environment.TickCount,Key.Escape){
            RoutedEvent=Keyboard.PreviewKeyDownEvent});
        pass(boardGesture==null&&draggedCard==null&&Unchanged()&&Selected==1,"Escape cancels without losing the source card");
        source=Press(Field(1,"note"));
        source.Move(end);
        source.RaiseEvent(new MouseEventArgs(Mouse.PrimaryDevice,Environment.TickCount){RoutedEvent=Mouse.LostMouseCaptureEvent});
        pass(boardGesture==null&&draggedCard==null&&Unchanged(),"Losing capture clears preview without a click or a write");
        Drag(Field(1,"owner"),new Point(-16,20));
        pass(Unchanged()&&!EditingCard,"Release outside cancels a field drag");
        Drag(Field(3,"title"),At(Lane("已完成").List,.5,.08));
        pass(Unchanged()&&Selected==3&&jumpBlocker?.Visibility==Visibility.Visible&&blockedTask==3,
            "A blocked drop keeps the source selected and offers the predecessor");
        Drag(Field(1,"progress"),At(RowFor(1)));
        pass(Unchanged()&&undoOrders.Count==0&&!EditingCard,"Dropping on oneself makes no local undo entry");
        Press(Field(2,"title"),true);
        pass(SelectedIDs.SetEquals([1,2]),"Ctrl or Shift click still toggles cards");
        Press(Field(1,"title")).Release(end);Flush();
        pass(SelectedIDs.SetEquals([1])&&Items[1].S("lane")=="进行中"&&Items[2].S("lane")=="未开始"&&!EditingCard,
            "Fast release with no intermediate mouse move targets only the pressed card on the empty column");
        Back();
        Drag(Field(1,"shortcut"),At(Lane("已完成").List,.5,.94));
        pass(Items[1].I("progress")==100&&Selected==1,"Drag from a shortcut onto lower whitespace never fires Start");
        Back();
        Drag(Field(2,"owner"),new Point(BoardNow().ActualWidth/3+1,9));
        pass(Items[2].S("lane")=="进行中"&&!EditingCard,"A column header margin is a valid cross-column target");
        Drag(Field(1,"due"),At(RowFor(2,"进行中")));
        pass(Items[1].S("lane")=="进行中"&&Items[2].S("lane")=="进行中"&&Selected==1&&!EditingCard,
            "Release over another card updates only the source");
        Back();Back();

        revision=Revision;initial=File.ReadAllBytes(FilePath);
        var gap=At(RowFor(2),.5,1)+new Vector(0,Design.Layout.Kanban.CardGap/2);
        source=Press(Field(1,"title"));
        source.Move(gap);
        pass(Lane("未开始").Marker.IsVisible&&Unchanged(),"The gap between cards previews an insertion mark without writing");
        source.Release(gap);Flush();
        pass(Lane("未开始").Ids.SequenceEqual([2,1,3])&&Unchanged(),"A gap is not the end of the column");
        Back();
        pass(Lane("未开始").Ids.SequenceEqual([1,2,3])&&Items[1].S("owner")=="甲、乙"&&Unchanged(),
            "Undo a manual rearrangement without undoing a business edit");
        Drag(Field(3,"priority"),At(Lane("未开始").Frame,.5,.01));
        pass(Lane("未开始").Ids.SequenceEqual([3,1,2])&&Unchanged(),"Header inserts before the top row");
        Back();
        Drag(Field(1,"title"),At(Lane("未开始").List,.5,.98));
        pass(Lane("未开始").Ids.SequenceEqual([2,3,1])&&Unchanged(),"Genuine bottom whitespace appends");
        Back();
        View(new O{["sort"]=new A(new O{["key"]="id",["descending"]=false})});
        Drag(Field(1,"title"),At(RowFor(3),.5,.8));
        pass(undoOrders.Count==0&&Unchanged()&&message.Contains("自动排序"),"Auto sort explains a refused manual move");
        Drag(Field(1,"title"),At(Lane("进行中").List));
        pass(Items[1].S("lane")=="进行中","Auto sort does not disable cross-column edits");
        Back();
        View(new O());
        var schema=Schema();
        schema.Arr("business").Add(new O{["id"]="state-paused",["name"]="暂缓",["color"]=2,["disabled"]=true});
        ApplySchema(schema);Flush();
        revision=Revision;initial=File.ReadAllBytes(FilePath);
        Drag(Field(1,"title"),At(Lane("state-paused").List));
        pass(Unchanged()&&message.Contains("已停用"),"A disabled destination explains the refusal and writes nothing");
        Back();
        View(new O{["filters"]=new A("open")});
        Drag(Field(1,"title"),At(Lane("已完成").List,.5,.09));
        pass(!cardVisible.Contains(1)&&SelectedIDs.Count==0&&hiddenSavedCard==1,"A filtered-out drop cannot leave an invisible edit target");
        Back();
        View(new O{["group"]="owner"});
        Drag(Field(1,"owner","甲"),At(Lane("丙").List));
        pass(Items[1].S("owner")=="丙、乙"&&Selected==1&&cardFocus==Lane("丙").List,
            "Move one of two owners and follow the card into its actual destination");
        Back();
        SwitchView("pair",new ViewPair(Guid.NewGuid(),"calendar","board",true));Flush();
        bool FromCalendar(int id,string destination){
            var board=BoardNow();
            draggedCard=(Items[id],"",default,false);dragMode="calendar";
            try{return board.Receive(At(Lane(destination).List),true);}
            finally{draggedCard=null;dragMode="";Flush();}
        }
        revision=Revision;initial=File.ReadAllBytes(FilePath);
        pass(!FromCalendar(1,"丙")&&Unchanged()&&message.Contains("多位负责人"),
            "A calendar event cannot silently choose which of two owners to replace");
        pass(FromCalendar(2,"甲")&&Items[2].S("owner")=="甲"&&Items[2]["due"]==null,
            "An undated calendar event uses its real source owner when dropped in the paired board");
        Back();
        SwitchView("board");Flush();

        View(new O());
        pass(Change("准备滚动列",Enumerable.Range(4,33).Select(i=>Edit("add",null,"title","任务 "+i,"phase","迭代 "+i)).ToArray()),
            "Seed enough tasks for row recycling and paging");
        SelectTaskOnly(1);View(new O());
        revision=Revision;initial=File.ReadAllBytes(FilePath);
        var list=Lane("未开始").List;
        source=Press(Field(1,"title"));
        source.Move(At(list,.5,.995));
        Until(()=>list.Viewport!.VerticalOffset>0);
        pass(list.Viewport!.VerticalOffset>0&&Unchanged()&&draggedCard?.Task.I("id")==1,
            "Hover near the lower edge scrolls virtual rows without changing the source");
        source.Cancel();
        View(new O{["group"]="phase"});
        source=Press(Field(1,"title","迭代 1"));
        end=At(source,.997,.35);source.Move(end);
        Until(()=>firstCardColumn>0);
        pass(firstCardColumn>0&&Unchanged()&&draggedCard?.Task.I("id")==1,
            "Edge dwell pages horizontally after the original list has been removed");
        var destination=source.Targets[^1].Key;
        source.Release(end);Flush();
        pass(Selected==1&&Items[1].S("phase")==destination&&boardGesture==null&&draggedCard==null,
            "Release after paging commits the column under the cursor exactly once");
        Back();
        pass(Items[1].S("phase")=="迭代 1","One undo restores a move across pages");
    }
}
