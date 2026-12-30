using System.Windows.Controls.Primitives;

namespace APlus;

sealed partial class Editor
{
    BoardSurface? boardGesture;
    string? boardLanding;

    sealed record BoardColumn(string Key,string Name,bool Enabled,int[] Ids,Border Frame,CardList List,Border Marker);

    // The column grid outlives both recycled rows and whole pages of lanes.
    // Capture here, not on a button, a card or a ListBoxItem. The source ID
    // and the field under the initial press stay fixed until release.
    sealed class BoardSurface:UniformGrid
    {
        readonly Editor doc;
        internal readonly List<BoardColumn> Targets=[];
        internal Func<int,bool> Page=null!;
        sealed record Pressed(O Task,string Column,Point Start,Point Offset,Border Card,ActionButton? Field,bool Twice);
        Pressed? pressed;
        BoardColumn? target;
        O? changes;
        string source="";
        bool allowed;
        (int target,bool after) neighbor;
        readonly DispatcherTimer timer=new();
        Point pointer;
        (int x,int y) edge;

        internal BoardSurface(Editor editor)
        {
            doc=editor;Rows=1;Background=Brushes.Transparent;AllowDrop=true;
            timer.Tick+=(_,_)=>ScrollEdge();
            PreviewMouseLeftButtonDown+=(_,e)=>{
                if(!Press(e.GetPosition(this),e.ClickCount,(Keyboard.Modifiers&(ModifierKeys.Control|ModifierKeys.Shift))!=0))return;
                e.Handled=true;
                if(pressed!=null&&!CaptureMouse())Cancel();
            };
            PreviewMouseMove+=(_,e)=>{
                if(pressed==null)return;
                e.Handled=true;
                if(e.LeftButton!=MouseButtonState.Pressed){Cancel();return;}
                Move(e.GetPosition(this));
            };
            PreviewMouseLeftButtonUp+=(_,e)=>{
                if(pressed==null)return;
                e.Handled=true;Release(e.GetPosition(this));
            };
            LostMouseCapture+=(_,e)=>{if(e.OriginalSource==this&&pressed!=null)Cancel();};
            Unloaded+=(_,_)=>Cancel();
            PreviewMouseWheel+=(_,e)=>{
                if(pressed==null)return;
                e.Handled=true;
                if(doc.draggedCard==null||target==null)return;
                Scroll(Keyboard.Modifiers==ModifierKeys.Shift?(Math.Sign(-e.Delta),0):(0,Math.Sign(-e.Delta)));
            };

            // Calendar/free-canvas drags can cross into a paired board and
            // back. Do not claim file drops or another project's task data.
            PreviewDragEnter+=Native;
            PreviewDragOver+=Native;
            PreviewDrop+=Native;
            PreviewDragLeave+=(_,e)=>{
                if(doc.boardGesture==this&&pressed==null&&!new Rect(RenderSize).Contains(e.GetPosition(this)))Cancel();
            };
        }

        internal bool Press(Point at,int clicks,bool toggle)
        {
            var hit=InputHitTest(at) as DependencyObject;
            ActionButton? field=null;
            while(hit!=null&&hit!=this&&hit is not ListBoxItem){
                if(hit is ActionButton button)field=button;
                hit=hit is FrameworkContentElement content?content.Parent:VisualTreeHelper.GetParent(hit);
            }
            if(hit is not ListBoxItem {Content:Border {Tag:int id} box} row||
                ItemsControl.ItemsControlFromItemContainer(row) is not CardList list)return false;
            if(!toggle){
                pressed=new(doc.Items[id],list.ScrollKey.column,at,TranslatePoint(at,box),box,field,clicks==2);
                doc.boardGesture=this;doc.cardFocus=list;
            }
            doc.PickCard(id,box,row,toggle);
            return true;
        }

        bool Started(Point at)
        {
            var p=pressed!;
            if(doc.draggedCard!=null)return true;
            if(Math.Abs(p.Start.X-at.X)<SystemParameters.MinimumHorizontalDragDistance&&
                Math.Abs(p.Start.Y-at.Y)<SystemParameters.MinimumVerticalDragDistance)return false;
            doc.draggedCard=(p.Task,p.Column,p.Offset,false);
            doc.dragMode="board";ForceCursor=true;
            return true;
        }

        internal void Move(Point at)
        {
            if(!Started(at))return;
            if(!new Rect(RenderSize).Contains(at)&&doc.pair is {} pair&&(pair.Contains("calendar")||pair.Contains("free"))
                &&new Rect(doc.cardContent.RenderSize).Contains(TranslatePoint(at,doc.cardContent))){
                var p=pressed!;
                Cancel();
                doc.DragCard(this,p.Task,p.Column,p.Offset,false,"board");
                return;
            }
            Over(at);
        }

        internal void Release(Point at)
        {
            var p=pressed!;
            if(Started(at)){Over(at);CommitDrop();return;}
            Cancel();
            // Focusing a partly visible row can scroll the field after press.
            // Follow the original field, not the row now under the pointer.
            if(!p.Card.IsLoaded||!new Rect(RenderSize).Contains(at))return;
            if(p.Twice)Run(()=>doc.EditCard(p.Task));
            else if(p.Field is {IsEnabled:true} field){
                if(field.Tag is Action action)Run(action);
                else if(field.Tag is string key)Run(()=>doc.QuickCard(p.Task,key,field));
            }
        }

        void Native(object sender,DragEventArgs e)
        {
            if(doc.draggedCard==null)return;
            e.Handled=true;
            e.Effects=Receive(e.GetPosition(this),e.RoutedEvent==PreviewDropEvent)?DragDropEffects.Move:DragDropEffects.None;
        }

        internal bool Receive(Point at,bool drop)
        {
            doc.boardGesture=this;
            Over(at);
            bool move=allowed;
            if(drop)CommitDrop();
            return move;
        }

        void ClearTarget()
        {
            timer.Stop();edge=default;
            if(target!=null){
                target.Frame.BorderBrush=Brushes.Transparent;
                target.Marker.Visibility=Visibility.Collapsed;
            }
            target=null;changes=null;neighbor=default;allowed=false;
        }

        internal void Cancel(bool keepMessage=false)
        {
            if(doc.boardGesture!=this)return;
            doc.boardGesture=null;
            if(!keepMessage&&doc.draggedCard!=null)doc.Status();
            if(pressed!=null){
                pressed=null;doc.draggedCard=null;doc.dragMode="";
            }
            ClearTarget();
            ForceCursor=false;Cursor=null;
            if(IsMouseCaptured)ReleaseMouseCapture();
        }

        // A ListBox measures its logical offset in items. Use the actual
        // rendered row bounds for the remaining distance, including rounding
        // at non-integral display scales. Never scan off-screen tasks.
        static IEnumerable<(int index,double top,double bottom)> RowsInView(CardList list)
        {
            int first=(int)(list.Viewport?.VerticalOffset??0);
            for(int i=first;i<list.Items.Count;i++){
                if(list.ItemContainerGenerator.ContainerFromIndex(i) is not ListBoxItem row)yield break;
                double top=row.TranslatePoint(default,list).Y;
                if(top>=list.ActualHeight)yield break;
                yield return (i,top,top+row.ActualHeight);
            }
        }

        void Over(Point at)
        {
            pointer=at;
            int index=CardDrop.Column(at.X,at.Y,ActualWidth,ActualHeight,Targets.Count);
            if(index<0){
                ClearTarget();Cursor=Cursors.No;
                doc.Status("松开取消拖动。");return;
            }
            var drag=doc.draggedCard!.Value;
            var task=drag.Task;
            int id=task.I("id");
            var lane=Targets[index];
            if(target!=lane){
                ClearTarget();
                target=lane;
                if(doc.dragMode=="board")source=drag.Column;
                else source=doc.cardBoard.List("columns").FirstOrDefault(c=>c.Arr("ids").Any(n=>(int)n! ==id)).S("key");
                string? reason=null;
                if(!doc.Items.TryGetValue(id,out var live)||live!=task||!doc.cardVisible.Contains(id))reason="任务已变化，请重新拖动。";
                else if(source==lane.Key){
                    if(doc.dragMode!="board")reason="这张卡片已在「"+lane.Name+"」。";
                    else if(doc.cardQuery.Arr("sort").Count>0)reason="正在自动排序。清除排序后可手动调整顺序。";
                    else allowed=true;
                }
                else if(!lane.Enabled)reason="「"+lane.Name+"」已停用，请选择其他列。";
                else if(doc.CardGroup=="owner"&&doc.dragMode!="board"&&Parts(task.S("owner")).Length>1)
                    reason="有多位负责人，请从要更换的负责人列拖动。";
                else if(doc.CardGroup!="status"||doc.ProgressAllowed(task,lane.Key)){
                    // The shared engine validates a new destination once on
                    // entry. A hover never writes, and release uses that edit.
                    try{changes=doc.MoveCardFields(id,doc.CardGroup,source,lane.Key);}
                    catch(Exception ex) when(ex is InvalidOperationException or IOException){reason=ex.Message;}
                    if(changes!=null){
                        allowed=true;
                        string hint=doc.CardGroup=="owner"&&Parts(task.S("owner")).Length>1
                            ?(lane.Key==""?$"移除「{source}」":$"将「{source}」换为「{lane.Name}」")+"，其他负责人保留。"
                            :$"修改{doc.CardLabel(doc.CardGroup)}为「{lane.Name}」"+(doc.CardGroup=="status"?"。":"，状态不变。");
                        doc.Status($"#{id}  "+hint);
                    }
                }
                if(reason!=null){doc.Status(reason);doc.status.Foreground=Risk;}
                lane.Frame.BorderBrush=allowed?Blue:Risk;
                Cursor=allowed?Cursors.SizeAll:Cursors.No;
            }

            var list=lane.List;
            double y=TranslatePoint(at,list).Y;
            if(source==lane.Key&&allowed){
                var slot=CardDrop.Insertion(y,list.ActualHeight,RowsInView(list));
                var next=CardDrop.Neighbor(lane.Ids,id,slot.index);
                if(next!=neighbor||lane.Marker.Visibility!=Visibility.Visible){
                    neighbor=next;
                    doc.Status(next.target==0?"松开保持原位。":$"#{id}  移到 #{next.target} "+(next.after?"之后":"之前")+"，只调整当前视图的顺序。");
                }
                if(slot.index<0)lane.Marker.Visibility=Visibility.Collapsed;
                else{
                    double top=Math.Clamp(slot.line-1.5,0,Math.Max(0,list.ActualHeight-3));
                    if(lane.Marker.RenderTransform is not TranslateTransform line||line.Y!=top)
                        lane.Marker.RenderTransform=new TranslateTransform(0,top);
                    lane.Marker.Visibility=Visibility.Visible;
                }
            }
            int side=CardDrop.Edge(at.X,ActualWidth,24);
            int vertical=side==0&&source==lane.Key&&allowed?CardDrop.Edge(Math.Clamp(y,0,list.ActualHeight),list.ActualHeight,36):0;
            if(edge!=(side,vertical)){
                timer.Stop();edge=(side,vertical);
                if(side!=0||vertical!=0){
                    timer.Interval=TimeSpan.FromMilliseconds(side==0?190:390);timer.Start();
                }
            }
        }

        void ScrollEdge()
        {
            timer.Stop();
            if(target==null||!IsLoaded)return;
            if(!Scroll(edge)||target==null||edge==default)return;
            timer.Interval=TimeSpan.FromMilliseconds(edge.x==0?145:390);timer.Start();
        }

        bool Scroll((int x,int y) direction)
        {
            if(direction.x!=0){
                if(!Page(direction.x))return false;
            }else if(target?.List.Viewport is {} scroll&&direction.y!=0){
                double offset=Math.Clamp(scroll.VerticalOffset+direction.y,0,scroll.ScrollableHeight);
                if(offset==scroll.VerticalOffset)return false;
                scroll.ScrollToVerticalOffset(offset);
            }else return false;
            UpdateLayout();
            Over(pointer);return true;
        }

        void CommitDrop()
        {
            var lane=target;
            var task=doc.draggedCard!.Value.Task;
            int id=task.I("id");
            var edit=changes;
            var order=neighbor;
            bool commit=allowed;
            Cancel(true);
            if(lane==null){doc.Status("已取消移动。");return;}
            if(!commit)return;
            if(!doc.Items.TryGetValue(id,out var live)||live!=task){doc.Status("任务已变化，请重新拖动。");return;}
            if(edit==null&&order.target==0){doc.Status("顺序未变。");return;}
            // Scroll to the destination after rebuilding the lists. Keep
            // other lanes' saved offsets and the ordinary undo transaction.
            doc.boardLanding=lane.Key;doc.locateCard=true;
            try{
                if(edit==null)Run(()=>doc.MoveWithinColumn(id,order.target,order.after));
                else Run(()=>{
                    if(!doc.SaveCardEdits(task,edit)){
                        if(doc.jumpBlocker?.Visibility!=Visibility.Visible)doc.Status("已取消移动。");
                    }else if(doc.message=="更新卡片"){
                        string result=doc.CardGroup=="owner"&&lane.Key==""&&edit.S("owner")!=""
                            ?$"已移除「{source}」，其他负责人保留。":$"已将{doc.CardLabel(doc.CardGroup)}改为「{lane.Name}」。";
                        doc.Status($"#{id}  {result}Ctrl+Z 可撤销。");
                    }
                });
            }finally{doc.locateCard=false;doc.boardLanding=null;}
        }
    }
}
