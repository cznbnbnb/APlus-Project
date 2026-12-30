using System.Windows.Automation;

namespace APlus;

sealed partial class Editor
{
    internal void PickStackCards(params int[] ids)
    {
        for(int i=0;i<ids.Length;i++){
            TrackStackPick(ids[i],i>0);
            int first=rangeAnchor;
            SelectTask(ids[i],toggle:i>0);
            if(SelectedIDs.Contains(first))rangeAnchor=first;
        }
        RefreshCardSelection();
    }

    // Drive the canvas handlers without sending input to a real desktop or
    // entering an OS drag session. Let the actual dispatcher timer arm.
    internal void CheckFreeDrag(int source,int target,Action<bool,string> pass)
    {
        void Flush(){
            Shell.Dispatcher.Invoke(()=>{},DispatcherPriority.Background);
            Shell.UpdateLayout();
        }
        void Dwell(){
            var frame=new DispatcherFrame();
            var timer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(620)};
            timer.Tick+=(_,_)=>{timer.Stop();frame.Continue=false;};
            timer.Start();Dispatcher.PushFrame(frame);
        }
        Canvas BoardCanvas()=>(Canvas)freeScroll!.Content;
        Point offset=new(135,Design.Layout.Kanban.CardHeight/2);
        Point At(int id)=>FreeLocation(id)+new Vector(offset.X,offset.Y);
        void Over(Point at){
            var canvas=BoardCanvas();
            var hit=StackTarget(canvas,source,at);
            PreviewStack(canvas,hit.id,hit.bounds,at);
        }
        try{
            Flush();
            PickStackCards(source);
            draggedCard=(Items[source],"free",offset,false);
            var at=At(target);
            Over(at);
            pass(stackPreview==null,"Merely crossing the center does not create a stack");
            DropFreeCard(BoardCanvas(),source,at,offset,false);
            Flush();
            pass(freeGroups.Count==0&&FreeLocation(target)!=FreeLocation(source),"Quick release keeps both cards reachable");
            Undo();Flush();
            PickStackCards(source);
            draggedCard=(Items[source],"free",offset,false);
            at=At(target);
            Over(at);Dwell();
            pass(stackPreview!=null&&freeGroups.Count==0,"A centered pause previews without modifying the project");
            pass(stackPreview?.Child is StackPanel labels&&labels.Children.OfType<TextBlock>().Any(t=>t.Text==$"#{target}  {Items[target].S("title")}"),
                "Stack preview identifies the card under the pointer by ID and title");
            Over(at+new Vector(121,0));
            pass(stackPreview==null,"Moving away cancels the preview");
            Over(at);Dwell();CancelStackPreview();
            pass(stackPreview==null&&freeGroups.Count==0,"Cancelling clears the armed preview");
            Over(at);Dwell();
            DropFreeCard(BoardCanvas(),source,at,offset,false);Flush();
            pass(freeGroups[target].SequenceEqual([target,source])&&stackFront[target]==source&&Selected==source,
                "Release creates one stack and selects its actual face");
            ToggleStack(target);Flush();
            var blank=new Point(545,373);
            DropFreeCard(BoardCanvas(),source,blank,offset,false);Flush();
            pass(freeGroups.Count==0&&At(source)==blank,"Dragging out one of two cards dissolves the stack");
            Undo();Flush();
            pass(freeGroups[target].SequenceEqual([target,source]),"Undo restores membership and placement in one step");
            Undo();Flush();
            pass(freeGroups.Count==0,"Undo the original drop separately");
            ApplyFreeLayout("move",[source],"测试切换视图",CardPoint(14,2150));
            Flush();
            PickStackCards(target,source);
            freeScroll!.ScrollToVerticalOffset(158);
            Flush();
            var revision=Revision;
            foreach(var next in new[]{"table","list"}){
                SwitchView(next);Flush();
                SwitchView("free");Flush();
                pass(CurrentView=="free"&&Math.Abs(freeScroll!.VerticalOffset-158)<1&&SelectedIDs.SetEquals([target,source])
                    &&manualStackIDs.Count==0&&Revision==revision,"Returning from "+next+" restores scroll and selection without re-arming stacking");
            }
            Undo();Flush();
        }finally{draggedCard=null;CancelStackPreview();}
    }
}

static partial class Checks
{
    static void FreeStackChecks(Shell shell,Editor doc,int id,int second,Action<bool,string> pass,Action<Window,string> capture)
    {
        void Flush(){
            // The virtualized canvas builds its controls in ScrollViewer.Loaded.
            shell.Dispatcher.Invoke(()=>{},DispatcherPriority.Background);
            shell.UpdateLayout();
        }
        bool Has(string title)=>Visuals<ActionButton>(doc).Any(b=>AutomationProperties.GetName(b)==title);
        int Stacks()=>doc.Plan.Obj("cardWorkspace").Arr("stacks").Count;
        doc.CheckFreeDrag(second,id,pass);
        pass(doc.KeyPress(Key.A,true,false,false)&&doc.SelectedIDs.SetEquals([id,second]),"Select the two visible tasks");
        Click(shell,"叠放");
        pass(Stacks()==0&&!Has("叠放这 2 张"),"Ctrl+A cannot implicitly stack the visible set");
        Click(shell,"关闭叠放菜单");
        doc.PickStackCards(id,second);
        Click(shell,"叠放");
        pass(Stacks()==0&&Has("叠放这 2 张"),"Explicit picks require a second confirmation with the card count");
        Click(shell,"叠放这 2 张");
        pass(Stacks()==1&&doc.Selected==id,"Stacking stores one shared group");
        var stable=doc.Revision;
        capture(shell,"agile-stack");
        Click(shell,"下一张");Click(shell,"展开");
        pass(Has($"#{id} 任务名称")&&Has($"#{second} 任务名称"),"Expansion reveals each member after paging");
        Click(shell,"清单");Click(shell,"自由板");
        pass(Has("收起")&&doc.Selected==second,"Switching views restores an expanded group and keeps the selected face");
        Click(shell,"收起");
        pass(doc.Revision==stable&&doc.Selected==second&&doc.SelectedIDs.SetEquals([second])&&
            Has($"#{second} 任务名称")&&!Has($"#{id} 任务名称"),"Selected task follows the face across collapse");
        Inspect(()=>doc.KeyPress(Key.Delete,false,false,false),w=>{
            var message=Visuals<TextBlock>(w).Single(t=>t.Text.StartsWith("删除所选")).Text;
            pass(message.Contains("确认问卷")&&!message.Contains("复测样机"),"Delete names the visible face only");
            Click(w,"确认");
        });
        pass(doc.Items.ContainsKey(id)&&!doc.Items.ContainsKey(second)&&Stacks()==0,"Delete removes the face and dissolves the last pair");
        doc.Undo();Flush();
        pass(Stacks()==1&&doc.Items.ContainsKey(second),"Undo restores the deleted face and stack together");
        var search=Visuals<TextBox>(doc).Single(t=>AutomationProperties.GetName(t)=="搜索卡片");
        search.Text="#"+second;Flush();
        doc.PickStackCards(second);
        Click(shell,"叠放");
        pass(Stacks()==1&&!Has("取出这张")&&!Has($"#{second} 取出这张")&&!Has("拆开整叠"),"Partial stacks cannot move hidden cards");
        Click(shell,"关闭叠放菜单");
        search.Clear();Flush();
        foreach(int take in new[]{second,id}){
            Click(shell,"展开");
            doc.PickStackCards(take==id?second:id);
            Click(shell,$"#{take} 取出这张");
            pass(Stacks()==0&&doc.Tasks.Count==2&&doc.Selected==take,"Take follows its own card, ignoring the previous selection");
            doc.Undo();Flush();
            pass(Stacks()==1,"Undo restores the stack after an inline take");
        }
        Click(shell,"展开");Click(shell,"拆开整叠");
        pass(Stacks()==0&&doc.Tasks.Count==2,"Unstack keeps both tasks");
    }
}
