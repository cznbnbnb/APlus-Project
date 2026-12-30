namespace APlus;

sealed partial class Board
{
    internal void CheckChartDrags(Action<bool,string> pass,Action<string> render,bool rollupOnly=false)
    {
        var shell=doc.Shell;
        void Layout(){InvalidateVisual();shell.UpdateLayout();}
        void Until(Func<bool> ready)
        {
            var timer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(12)};
            var frame=new DispatcherFrame();
            var clock=Stopwatch.StartNew();
            timer.Tick+=(_,_)=>{if(ready()||clock.ElapsedMilliseconds>4000)frame.Continue=false;};
            timer.Start();Dispatcher.PushFrame(frame);timer.Stop();
            if(!ready())throw new Exception("Drag timeout "+drag+" "+gesture?.Hint);
            Layout();
        }
        void Settle()=>Until(()=>gesture is { Pending:false } && !animating);
        void Begin(int id,string action,bool right=true)
        {
            doc.SelectTask(id);Layout();
            var b=bars[id];double y=b.Top+b.Height/2;
            origin=cursor=action switch
            {
                "start" or "resize"=>new(Handle(b,action=="resize"),y),
                "percent"=>new(b.Left+b.Width*doc.Items[id].I("progress")/100,b.Bottom+1),
                "connect"=>Port(b,right),
                _=>new(b.Left+b.Width/2,y)
            };
            moved=true;ArmBar(id,origin);
            if(drag!=action)throw new Exception($"Expected {action}, hit {drag} for {id}");
        }
        void Cancel(){ClearDrag(true);Layout();}
        void Undo(){doc.Undo();doc.CloseShift();Layout();}
        Point Days(double n)=>origin+new Vector(n*dayWidth,0);
        void Go(Point p){UpdateChartDrag(p);Layout();}
        void To(int id,bool finish)=>Go(Port(bars[id],finish));

        Layout();
        var revision=doc.Revision;var plan=doc.Plan.ToJsonString();
        if(rollupOnly){
            Entry Parent(int id)=>rows[indexes[id]];
            ContextMenu Actions(Entry phase)=>MenuAt(new Point(72,Top(rows.IndexOf(phase))+rh/2))!;
            void DissolveMenu(Entry phase){
                var items=Actions(phase).Items.OfType<MenuItem>().ToArray();
                pass(items.All(x=>x.Header.ToString() is not ("任务详情" or "删除任务" or "编辑单元格")),
                    "Phase menu exposes only phase actions");
                items.Single(x=>x.Header.ToString()=="解散阶段").RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
                Layout();
            }
            void BeginPhase(Entry phase,bool edge){
                int i=rows.IndexOf(phase);
                var bar=PhaseBar(phase,i);
                origin=cursor=new(edge?bar.Left:bar.Left+bar.Width/2,bar.Top+bar.Height/2);
                moved=true;
                if(!OnPhaseBar(i,origin))throw new Exception("Unreachable phase bar "+phase.Title);
                ArmPhase(i);
            }
            pass(Parent(1).HasChild && Parent(1).Count==2 && Parent(1).Progress==0
                && !bars.ContainsKey(1) && !bars.ContainsKey(2) && bars.ContainsKey(3)
                && PhaseValue(Parent(1),"duration")=="3 天" && PhaseValue(Parent(1),"owner")==""
                && PhaseValue(Parent(1),"status")=="" && PhaseValue(Parent(1),"remaining")=="",
                "Parents have one rollup and no task handles, owner, status or remaining work");
            Begin(3,"percent");Go(new(bars[3].Left+bars[3].Width*.43,origin.Y));
            pass(DisplayedRow(Parent(1)).Progress==21 && DisplayedRow(Parent(2)).Progress==43 &&
                 DisplayedRow(phases["1-1"]).Progress==21,"A progress drag counts leaves once at every depth");
            Cancel();
            Begin(3,"resize");Go(Days(2));Settle();
            pass(Value(DisplayTask(1),"duration")=="5 天" && Value(DisplayTask(2),"duration")=="5 天"
                && DisplayedRow(Parent(1)).Days==5 && DisplayedRow(phases["1-1"]).Days==5
                && Value(doc.Items[1],"duration")=="3 天" && doc.Revision==revision && doc.MatchesDisk(),
                "Resizing a leaf previews both ancestors without writing");
            Cancel();
            pass(Value(DisplayTask(1),"duration")=="3 天","Cancelled gesture restores the child span");
            Begin(3,"resize");Go(Days(2));Settle();DropChart(cursor);Layout();
            pass(Value(doc.Items[1],"duration")=="5 天" && doc.Items[3].I("duration")==5,
                "Dropping the grip updates the parent immediately");
            Undo();
            pass(Value(doc.Items[1],"duration")=="3 天","Undo restores parent and child together");
            revision=doc.Revision;
            BeginPhase(Parent(1),true);Go(Days(1));Go(Days(2));Go(Days(3));Settle();
            pass(DisplayedRow(Parent(1)).Start==new DateTime(2026,12,10) && DisplayedRow(phases["1-0"]).End==new DateTime(2026,12,14)
                && DisplayTask(3).I("duration")==3 && DisplayTask(4).I("duration")==2 && doc.Revision==revision,
                "The latest phase drag previews both levels and preserves task durations across a weekend");
            render("phase-preview");
            doc.KeyPress(Key.Escape,false,false,false);Layout();
            pass(gesture==null && doc.Revision==revision && doc.MatchesDisk() && Parent(1).Start==new DateTime(2026,12,7),
                "Esc cancels a phase preview and restores the original dates");
            BeginPhase(Parent(1),false);Go(Days(-1));DropChart(cursor);Layout();
            pass(doc.Revision==revision,"Fast drop on Sunday aligned to the original Monday creates no revision");
            ToggleChildren(1);Layout();
            BeginPhase(Parent(1),false);Go(Days(3));Settle();DropChart(cursor);Layout();
            pass(doc.Items[3].S("end")=="2026-12-14" && doc.Items[4].S("start")=="2026-12-10"
                && doc.Items[1].I("duration")==1 && doc.Items[1].S("owner")=="原负责人" && doc.Folded.Contains(1),
                "Dragging the middle of a folded parent moves the hidden children, not the stored task");
            Undo();ExpandAll();Layout();
            pass(doc.Items[3].S("start")=="2026-12-07" && doc.Items[4].S("start")=="2026-12-07",
                "One undo restores all children after moving a folded phase");
            BeginPhase(phases["1-1"],true);Go(Days(3));DropChart(cursor);Layout();
            pass(doc.Items[3].S("start")=="2026-12-10" && doc.Items[5].S("start")=="2026-12-07",
                "Fast drop on a named phase uses the addressed segment only");
            Undo();
            doc.CommitField(3,"pred","5FS");doc.CloseShift();Layout();
            revision=doc.Revision;
            BeginPhase(Parent(2),false);Go(Days(-1));Settle();
            pass(gesture!.Error.Contains("#5") && gesture.Error.Contains("前置"),"Rejected phase drag identifies the outside predecessor");
            DropChart(cursor);
            pass(doc.Revision==revision && doc.MatchesDisk(),"Rejected phase drop changes neither disk nor history");
            Undo();
            doc.Change("阶段前置",Edit("update",2,"pred","4FS"),Edit("update",3,"pred","1FS"),Edit("update",5,"pred","1FS"));
            doc.CloseShift();Layout();
            bool FromPhase(){
                var phase=PhaseBar(DisplayedRow(Parent(1)),indexes[1]);
                var first=segments.FirstOrDefault(s=>s.From==1 && s.To==5);
                return (first.A-new Point(phase.Right,phase.Top+phase.Height/2)).Length<.01 && segments.All(s=>s.From==1 && s.To==5);
            }
            pass(FromPhase() && doc.Items[5].S("start")=="2026-12-10" && doc.Items[3].S("start")=="2026-12-07"
                && doc.Items[2].S("rowPred")=="4FS" && doc.Items[3].S("rowPred")=="1FS",
                "Only external successors draw from the phase, with stored inputs and self-ancestor links intact");
            ToggleChildren(1);Layout();
            pass(FromPhase(),"A folded phase keeps its outgoing link on the summary bar");
            BeginPhase(Parent(1),false);Go(Days(3));Settle();
            pass(FromPhase() && DisplayTask(5).S("start")=="2026-12-15","The successor and its connector follow the phase preview");
            Cancel();ExpandAll();Undo();
            DissolveMenu(Parent(1));
            pass(!Parent(1).HasChild && bars.ContainsKey(1) && doc.Items[1].S("note")=="保留资料"
                && doc.Items[1].I("progress")==49 && doc.Items[2].I("parentId")==0 && doc.Items[3].I("parentId")==2,
                "Dissolving the parent restores its own task without flattening nested phases");
            Undo();
            DissolveMenu(phases["1-1"]);
            pass(doc.Items[1].S("phase")=="试产" && Parent(1).HasChild && doc.Items[3].I("parentId")==2,
                "Dissolving a named level preserves the task hierarchy");
            Undo();
            doc.SelectTask(3);var block=new Block(doc);
            bool crossed=false;int over=0;long entered=0;
            double y=Top(indexes[3])+rh/2;
            RowDrop? AtLeft(double startX,double x,double gap,double dy=0)=>RowDestination(block,new(x,y+dy),new(startX,y),Y,0,
                ref crossed,ref over,ref entered,out _,out _,gap);
            pass(AtLeft(9,0,0) is {Field:"after",Target:2} && AtLeft(9,1,1)?.Target==2 && AtLeft(6,0,0)?.Target==2,
                "A six-dot grip against the physical left edge can outdent at six DIPs");
            pass(AtLeft(9,2,2)==null && AtLeft(9,9,9)==null && AtLeft(9,0,double.PositiveInfinity)==null
                && AtLeft(5,0,0)==null && AtLeft(9,1,1,8)==null && AtLeft(18,1,1)==null
                && AtLeft(18,0,double.PositiveInfinity)?.Target==2 && doc.Items[3].I("parentId")==2,
                "Returning from the edge cancels, seams and a short wobble do not trigger, normal 18-DIP drags still work");
            var outdent=AtLeft(9,0,0)!;
            pass(outdent.Hint.Contains("← 升一级")&&outdent.Hint.Contains("恢复为普通任务"),
                "The last child explains that its former parent will revert to a task");
            doc.ApplyMove(block,outdent);Layout();
            pass(!Parent(2).HasChild && bars.ContainsKey(2) && Parent(1).HasChild,"Moving out only restores the immediate parent");
            Undo();
            doc.Change("待排",Edit("update",3,"start","pending"),Edit("update",4,"start","pending"));
            doc.CloseShift();Layout();
            pass(PhaseValue(Parent(1),"duration")=="待排" && Parent(1).End<Parent(1).Start
                && !bars.ContainsKey(1) && phases["1-1"].End<phases["1-1"].Start,
                "Unscheduled descendants never reveal the stored parent's dates");
            Undo();
            return;
        }
        foreach(var mode in new[]{"start","resize","move"})
        {
            Begin(1,mode);
            Go(Days(.68));Settle();
            var grip=DisplayedBar(1,bars[1]);
            var row=DisplayTask(1);var next=DisplayTask(2);
            var group=DisplayedRow(phases["1-0"]);
            string hint=gesture!.Hint;
            Go(Days(.68)+new Vector(0,1));
            pass(DisplayedBar(1,bars[1])==grip,$"Gantt {mode} vertical jitter preserves snapped position");
            Go(Days(.69));
            pass(DisplayedBar(1,bars[1])==grip,$"Gantt {mode} small forward motion never pulls the grip backward");

            Go(Days(1.65));
            var pending=DisplayTask(1);
            var summary=DisplayedRow(phases["1-0"]);
            pass(gesture.Pending && pending.S("start")==row.S("start") && pending.S("end")==row.S("end")
                && pending.I("duration")==row.I("duration") && gesture.Hint==hint
                && summary.Start==group.Start && summary.End==group.End && summary.Days==group.Days
                && DisplayTask(2).S("end")==next.S("end"),
                $"Gantt {mode} pending frame keeps the previous dates, phase, successor and hint");
            Settle();
            pass(DisplayTask(1).S("start")==(mode=="resize"?"2026-12-07":"2026-12-09") &&
                 DisplayTask(1).S("end")==(mode=="start"?"2026-12-09":"2026-12-11") &&
                 gesture.Hint!=hint && doc.Revision==revision,
                 $"Gantt {mode} switches directly to the new preview without writing");
            Cancel();
        }
        Begin(1,"move");
        var bar=bars[1];var follower=bars[2];
        Go(Days(.34));
        pass(Math.Abs(DisplayedBar(1,bar).Left-bar.Left-.34*dayWidth)<.01,"Gantt follows sub-day motion before snapping");
        Go(Days(2));Go(Days(1));Settle();
        var live=DisplayedBar(1,bar);
        pass(live.Left>bar.Left && DisplayTask(1).S("start")=="2026-12-08" && DisplayTask(1).I("duration")==3,
            "Gantt latest drag wins and preserves working duration");
        pass(DisplayedBar(2,follower).Left>follower.Left &&
            segments.Any(l=>l.From==1&&l.To==2&&Math.Abs(l.A.X-live.Right)<.01) &&
            segments.Any(l=>l.From==1&&l.To==2&&Math.Abs(l.B.X-DisplayedBar(2,follower).Left)<.01),
            "Gantt downstream preview reroutes both ends of live connector");
        var phase=phases["1-0"];
        pass(DisplayedRow(phase).Start==new DateTime(2026,12,8) && DisplayedRow(phase).End==new DateTime(2026,12,14) &&
             DisplayedRow(phase).Days==5 && phase.Start==new DateTime(2026,12,7),"Gantt parent summary follows the schedule without mutation");
        render("gantt-move");
        pass(doc.Revision==revision && doc.Plan.ToJsonString()==plan && doc.MatchesDisk() && bars[1]==bar,
            "Gantt preview leaves disk, plan and hit testing unchanged");
        doc.KeyPress(Key.Escape,false,false,false);Layout();
        pass(gesture==null&&!animating&&!previewTimer.IsEnabled && DisplayedBar(1,bar)==bar && doc.Revision==revision,"Gantt cancel removes every preview");
        Begin(1,"resize");Go(Days(1));
        RaiseEvent(new MouseEventArgs(Mouse.PrimaryDevice,Environment.TickCount){RoutedEvent=Mouse.LostMouseCaptureEvent});
        pass(gesture==null&&!previewTimer.IsEnabled&&!animating && doc.Revision==revision,"Gantt lost capture cancels scheduled work");
        Begin(1,"start");Go(Days(1));Settle();
        live=DisplayedBar(1,bar);
        pass(live.Left>bar.Left&&live.Right==bar.Right&&DisplayTask(1).I("duration")==2,"Gantt leading grip previews fixed finish");
        render("gantt-start");
        Go(Days(5));DropChart(cursor);
        pass(gesture==null&&doc.Revision==revision,"Gantt crossed handles reject drop");
        Begin(1,"resize");Go(Days(2));Settle();
        live=DisplayedBar(1,bar);
        pass(live.Left==bar.Left&&live.Right>bar.Right&&DisplayTask(1).I("duration")==5,"Gantt trailing grip previews fixed start");
        render("gantt-end");
        DropChart(cursor);
        pass(doc.Items[1].I("duration")==5 && gesture==null,"Gantt release applies previewed duration");
        Undo();
        pass(doc.Items[1].I("duration")==3&&doc.Items[2].S("start")=="2026-12-10","Gantt single undo restores chain");
        Begin(1,"move");Go(Days(5));Settle();
        pass(gesture!.Preview.Nonwork && DisplayTask(1).S("start")=="2026-12-14","Gantt rest-day preview uses next workday");
        Go(Days(0));Settle();
        pass(DisplayedBar(1,bars[1])==bars[1] && gesture.Edits.Length==0,"Gantt returning to original day clears pending edit");
        Cancel();

        Begin(1,"percent");Go(new(bar.Left+bar.Width*.43,origin.Y));
        pass(DisplayTask(1).I("progress")==43&&doc.Items[1].I("progress")==100,"Gantt live progress is isolated from plan");
        pass(DisplayedRow(phases["1-0"]).Progress==21,"Gantt progress of 43 and 0 rounds down to 21% in their phase");
        render("gantt-progress");
        Go(new(bar.Left-30,origin.Y));pass(gesture!.Percent==0,"Gantt progress clamps at zero");
        Go(new(bar.Right+30,origin.Y));pass(gesture!.Percent==100,"Gantt progress clamps at completion");
        Go(new(bar.Left+bar.Width*.65,origin.Y));DropChart(cursor);
        pass(doc.Items[1].I("progress")==65,"Gantt progress release matches preview");Undo();

        revision=doc.Revision;
        Begin(2,"percent");Go(new(bars[2].Right,origin.Y));
        pass(gesture!.Error.Contains("丁")&&gesture.Edits.Length==0&&DisplayTask(2).I("progress")==0,
            "A blocked SS predecessor is named while dragging and no false completion is previewed");
        DropChart(cursor);
        pass(doc.Revision==revision&&doc.Items[2].I("progress")==0,"A blocked progress drop leaves the project unchanged");
        Begin(1,"connect");To(2,false);
        pass(gesture!.Error!="" && gesture.Edits.Length==0,"Gantt duplicate rejected before release");
        To(1,true);pass(gesture.Error!="","Gantt self-link rejected");
        Go(new(split+2,origin.Y+50));DropChart(cursor);
        pass(doc.Revision==revision && !animating,"Gantt empty release makes no history");
        Begin(2,"connect");To(1,false);Settle();
        pass(gesture!.Error!=""&&doc.Revision==revision,"Gantt cyclic link preview rejected");
        render("gantt-cycle");DropChart(cursor);
        foreach(bool from in new[]{false,true})
        foreach(bool to in new[]{false,true})
        {
            Begin(1,"connect",from);To(3,to);
            string type=(from?"F":"S")+(to?"F":"S");
            Until(()=>gesture is { Pending:false });
            pass(gesture!.Type==type && gesture.Error=="","Gantt valid live port pair "+type);
            if(type=="FS")
            {
                render("gantt-link");
                shell.Theme();Layout();render("gantt-link-dark");shell.Theme();Layout();
                DropChart(cursor);
                pass(doc.Items[3].S("rowPred")=="1FS","Gantt snap creates one dependency");Undo();
            }
            else Cancel();
        }

        void Reconnect(bool source)
        {
            var link=(1,2,"FS");
            PickLink(link);Layout();
            var p=Port(bars[source?1:2],source);
            origin=cursor=p;moved=true;ArmLink(link,p);
            To(3,source);
            Until(()=>gesture is { Pending:false });
            pass(gesture!.Reverse==source&&gesture.Error=="","Gantt rewire preview "+(source?"source":"destination"));
            DropChart(cursor);
        }
        Reconnect(false);
        pass(doc.Items[2].S("rowPred")=="4SS"&&doc.Items[3].S("rowPred")=="1FS","Gantt rewire target keeps other links");Undo();
        Reconnect(true);
        pass(doc.Items[2].S("rowPred")=="3FS, 4SS","Gantt rewire source keeps ordering");Undo();
        pass(doc.Items[2].S("rowPred")=="1FS, 4SS"&&doc.Items[3].S("rowPred")=="","Gantt rewire undoes atomically");
        Begin(1,"move");Go(Days(2));PreviewTick(null,EventArgs.Empty);Cancel();
        Begin(1,"move");Go(Days(1));Settle();
        pass(DisplayTask(1).S("start")=="2026-12-08","Gantt late replies cannot cross captures");Cancel();
        doc.BeginTrial();doc.Change("里程碑预览",Edit("update",3,"duration","0"));Layout();
        Begin(3,"move");Go(Days(2));Settle();
        pass(DisplayTask(3).I("duration")==0 && DisplayedBar(3,bars[3]).Left>bars[3].Left,"Gantt milestone moves as a diamond");Cancel();
        doc.FinishTrial(false);Layout();

        doc.BeginTrial();
        doc.Change("完成约束",Edit("update",2,"pred","1FF"));Layout();
        Begin(2,"resize");Go(Days(-1));Settle();
        pass(gesture!.Error.Contains("前置约束"),"Gantt FF constraint rejects impossible earlier finish");DropChart(cursor);
        pass(doc.Items[2].S("start")=="2026-12-08" && doc.Items[2].I("duration")==2,"Gantt constrained resize leaves dates unchanged");
        Begin(2,"start");Go(Days(-1));Settle();
        pass(DisplayTask(2).S("start")=="2026-12-07" && DisplayTask(2).S("end")=="2026-12-09" &&
             DisplayTask(2).I("duration")==3,"Gantt FF leading grip recomputes duration before scheduling");Cancel();
        doc.Change("调整前置",Edit("update",2,"pred","1FS"));Layout();
        Begin(2,"start");Go(Days(-1));Settle();
        pass(gesture!.Error.Contains("另一端"),"Gantt FS grip blocks indirect movement of fixed finish");Cancel();
        doc.FinishTrial(false);Layout();

        doc.BeginTrial();
        doc.Change("跨年预览",Edit("project",null,"start","2026-12-28"),
            Edit("update",3,"title","整机样品及长时间运行稳定性测试记录与验收报告归档"),
            Edit("update",4,"pred","3SF"));Layout();
        foreach(double z in new[]{.7,1,1.5})
        {
            Zoom=z;TimeZoom=1;Layout();
            Begin(1,"connect");To(4,false);
            Until(()=>gesture is { Pending:false });
            pass(gesture!.Type=="FS" && gesture.Error=="" && bars[1].Top>hh && bars[4].Bottom<BottomEdge,
                "Gantt crossing links and first to last snap at "+z);
            render("gantt-zoom-"+(int)(100*z));Cancel();
            TimeZoom=.23;Layout();
            var shortBar=bars[3];double y=shortBar.Top+shortBar.Height/2;
            pass(Part(3,new(Handle(shortBar,false),y))=="start" && Part(3,new(Handle(shortBar,true),y))=="resize"
                && Part(3,new(shortBar.Left+shortBar.Width/2,y))=="move" && Part(3,Port(shortBar,true))=="connect" && Part(3,Port(shortBar,false))=="connect",
                "Gantt short bar keeps distinct resize, move and connect zones at "+z);
        }
        Zoom=TimeZoom=1;doc.FinishTrial(false);Layout();

        doc.BeginTrial();
        var many=Enumerable.Range(5,121).Select(n=>Edit("add",null,"title","验收任务 "+n,"duration","1")).ToArray();
        doc.Change("滚动关系",many);
        var last=doc.Tasks.Last().I("id");
        doc.CommitField(last,"pred","1FS,2FS,3FS");doc.CloseShift();
        doc.SelectTask(last,"pred");Ensure(last,"pred");Layout();
        doc.ToggleRelations(last);Layout();render("gantt-row125");
        pass(doc.Items[last].I("row")==125 && doc.Items[last].S("rowPred")=="1FS, 2FS, 3FS" && bars.ContainsKey(last)
            && Cell(last,"pred").Bottom<=BottomEdge+1 && segments.Any(l=>l.From==1&&l.To==last),"Gantt row 125 retains all three offscreen predecessors");
        doc.ToggleRelations(last);doc.BeginEdit(last,"pred");Layout();
        pass(doc.Typing && doc.Selected==last && bars.ContainsKey(last),"Gantt row 125 stays visible during predecessor editing");
        doc.Commit();doc.Change("上游重排",Edit("update",3,"duration","10"));Layout();
        pass(doc.Items[last].Day("start")>doc.Items[3].Day("end") && doc.Items[last].Arr("drivingPredecessors").Any(v=>v!.ToString()=="3"),
            "Gantt strongest of three constraints reschedules row 125");
        doc.FinishTrial(false);Y=X=0;Layout();
    }
}
