using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
namespace APlus;
static partial class Checks
{
    static void IssueChecks(Shell shell,string dir,Action<bool,string> pass,Action<string> render){
        for(int from=0;from<3;from++)for(int slot=0;slot<=3;slot++){
            var order=new List<int>{0,1,2};order.RemoveAt(from);order.Insert(Shell.TabIndexAfterRemoval(from,slot),from);
            var expected=Enumerable.Range(0,3).Take(slot).Where(i=>i!=from).Append(from).Concat(Enumerable.Range(0,3).Skip(slot).Where(i=>i!=from));
            pass(order.SequenceEqual(expected),$"Tab {from} to slot {slot}");
        }
        var btn=Btn("打开",()=>{});var peer=UIElementAutomationPeer.CreatePeerForElement(btn)!;
        pass(peer.GetAutomationControlType()==AutomationControlType.Button&&peer.GetPattern(PatternInterface.Invoke) is IInvokeProvider&&peer.GetName()=="打开","UI Automation name, button role and Invoke");
        var fixedDate=new DateTime(2026,12,25);
        foreach(int n in Enumerable.Range(-4,9)){
            var t=new O{["start"]=fixedDate.AddDays(n).Iso(),["end"]=fixedDate.AddDays(n).Iso()};
            pass(Board.Near(t,fixedDate).level==4-Math.Abs(n),"Calendar proximity "+n);
            t["progress"]=100;if(Board.Near(t,fixedDate).level!=0)throw new Exception("Completed task highlighted");
        }
        shell.New(projectType:"waterfall");var d=shell.Current!;
        pass(Editor.DeliveryName(d.Plan).EndsWith(" V01"),"New project edition");
        pass(d.Change("测试工程",Edit("project",null,"name","验证甘特","start","2026-12-07"),
            Edit("add",null,"title","甲","phase","设计 / 样机","duration","3","progress","100"),
            Edit("add",null,"title","乙","phase","设计 / 样机","duration","2"),
            Edit("add",null,"title","丙","phase","生产 / 样机","duration","1"),
            Edit("add",null,"title","丁","phase","生产 / 样机","duration","2")),"Create test project");
        d.Change("前置",Edit("update",2,"pred","1FS,4SS"));shell.UpdateLayout();
        shell.UpdateLayout();
        d.SelectTask(3);d.SelectTask(4,extend:true);
        d.Board.PickLink((1,2,"FS"));
        pass(d.SelectedIDs.Count==0&&d.Board.LinkHint!.Contains("甲 → 乙"),"Pick link clears multi-selection");
        d.KeyPress(Key.Delete,false,false,false);d.KeyPress(Key.Delete,false,false,false);
        pass(d.Tasks.Count==4&&d.Plan.List("tasks").Single(t=>t.I("id")==2).List("links").Single().I("id")==4,"Double Delete removes only selected link");
        d.Undo();pass(d.Tasks.Count==4&&d.Items[2].S("rowPred").Contains("1FS"),"Undo link removal");
        d.Board.PickLink((1,2,"FS"));d.KeyPress(Key.Escape,false,false,false);d.KeyPress(Key.Delete,false,false,false);
        pass(d.Selected==0&&d.Tasks.Count==4,"Escape then Delete has no stale target");
        d.Board.CheckChart(pass);
        d.Board.CheckChartDrags(pass,render);
        d.Change("左柄",d.Board.DateEdit(1,"start",1));pass(d.Items[1].S("end")=="2026-12-09"&&d.Items[1].I("duration")==2,"Start handle preserves finish");d.Undo();
        d.Change("平移",d.Board.DateEdit(1,"move",1));pass(d.Items[1].I("duration")==3,"Middle preserves duration");d.Undo();
        d.BeginTrial();d.Change("增删改期",Edit("add",null,"title","新行"),Edit("update",1,"duration","4"));
        pass(d.HasDatePreview,"Inserting and shifting in one operation keeps feedback");d.FinishTrial(false);
        d.HideDone=true;d.Refresh();d.Board.CheckStage(pass);
        d.HideDone=false;d.Refresh();d.Board.Depth(0);d.Board.Reveal(2);d.Board.Recalc();
        pass(d.Board.VisibleIds().SequenceEqual([1,2]),"Finder reveals only target branch");d.Board.ExpandAll();
        d.SelectTask(1);d.SelectTask(3,extend:true);d.Board.Depth(0);
        pass(d.SelectedIDs.Count==0,"Collapse clears hidden selection");
        d.Board.ExpandAll();d.SelectTask(2);
        foreach(int width in new[]{900,1159,1160,1440}){
            shell.Width=width;shell.Height=width==900?535:760;shell.UpdateLayout();render("toolbar-"+width);
            pass(d.Board.ActualWidth>800&&d.Board.ActualHeight>200,"Board remains available at "+width);
        }
        d.BeginTrial();d.LayoutChange("split","37");d.Board.X=170;shell.UpdateLayout();render("frozen-edge");
        d.Board.Ensure(4,"progress");shell.UpdateLayout();
        pass(d.Board.Cell(4,"progress").Bottom<d.Board.ActualHeight-7,"Last cell clears lower scrollbar");
        d.FinishTrial(false);d.Board.X=0;d.Refresh();
        d.ToggleRelations(2);shell.UpdateLayout();render("relation-bands");d.ToggleRelations(2);
        d.SelectTask(2,"pred");d.BeginEdit(2,"pred");shell.UpdateLayout();
        pass(d.Typing,"Predecessor editor accepts keyboard focus");d.Commit();
        d.SelectTask(2);
        void CancelDialog(Action open,string name,Action<Window>? check=null){
            var revision=d.Revision;Exception? fail=null;
            shell.Dispatcher.BeginInvoke(DispatcherPriority.Loaded,()=>{
                foreach(var other in Application.Current.Windows.OfType<Window>().Where(v=>v!=shell&&v.IsVisible)){other.Left=-15000;other.Top=-15000;}
            });
            shell.Dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle,()=>{
                var window=Application.Current.Windows.OfType<Window>().FirstOrDefault(x=>x!=shell && x.IsVisible);
                if(window==null){fail=new Exception("Window missing "+name);return;}
                try{
                    window.UpdateLayout();check?.Invoke(window);
                    var root=(FrameworkElement)window;
                    var bitmap=new RenderTargetBitmap((int)root.ActualWidth,(int)root.ActualHeight,96,96,PixelFormats.Pbgra32);
                    bitmap.Render(root);var enc=new PngBitmapEncoder();enc.Frames.Add(BitmapFrame.Create(bitmap));
                    using var output=File.Create(Path.Combine(dir,name+".png"));enc.Save(output);
                }catch(Exception ex){fail=ex;}finally{window.Close();}
            });
            open();if(fail!=null)throw fail;
            pass(d.Revision==revision&&d.MatchesDisk(),"Open and cancel "+name+" leaves disk unchanged");
        }
        CancelDialog(()=>Editor.ReplayWindow(d.FilePath,pick:true),"replay-range",win=>{
            var boxes=Descendants<ComboBox>(win).ToArray();
            pass(boxes.Length==3 && boxes[0].Items.Count>=2 && boxes[1].Items.Count==boxes[0].Items.Count,
                 "Replay picker offers both version boundaries and a source filter");
        });
        CancelDialog(()=>Editor.ReplayWindow(),"replay-report",win=>{
            pass(Descendants<GridSplitter>(win).Count()==2 && Descendants<ReviewTimeline>(win).Count()==1,
                 "Replay report has adjustable list, chart and change details");
        });
        if(Environment.GetCommandLineArgs().Contains("--motion") && SystemParameters.ClientAreaAnimation)
            CancelDialog(()=>Editor.ReplayWindow(),"motion-replay",win=>{
                var chart=Descendants<ReviewTimeline>(win).Single();
                var slider=Descendants<Slider>(win).Single();
                var play=Descendants<ActionButton>(win).Single(b=>System.Windows.Automation.AutomationProperties.GetName(b)=="从头播放");
                var invoke=(IInvokeProvider)UIElementAutomationPeer.CreatePeerForElement(play)!.GetPattern(PatternInterface.Invoke)!;
                var sample=new MotionSample();
                var visited=new HashSet<int>();
                slider.ValueChanged+=(_,_)=>{sample.Frame();visited.Add((int)slider.Value);};
                invoke.Invoke();
                MotionSample.Wait(()=>slider.Value>=slider.Maximum,45);
                sample.Save(dir,"replay",chart);
                pass(visited.IsSupersetOf(Enumerable.Range(0,7))&&slider.Value>=slider.Maximum,
                    "Real-time playback reaches all seven steps and stops");
                ActionButton Command(string name)=>Descendants<ActionButton>(win)
                    .Single(b=>System.Windows.Automation.AutomationProperties.GetName(b)==name);
                void Press(string name){
                    var peer=UIElementAutomationPeer.CreatePeerForElement(Command(name))!;
                    ((IInvokeProvider)peer.GetPattern(PatternInterface.Invoke)!).Invoke();
                    win.Dispatcher.Invoke(()=>{},DispatcherPriority.Background);
                }
                var rates=Descendants<ComboBox>(win).Single(c=>c.Items.Count>0 && c.Items[0]?.ToString()?.EndsWith("×")==true);
                rates.SelectedIndex=rates.Items.Count-1;
                Press("从头播放");
                MotionSample.Wait(()=>slider.Value is >.05 and <1,3);
                Press("暂停");
                var paused=slider.Value;
                var settle=Stopwatch.StartNew();
                MotionSample.Wait(()=>settle.ElapsedMilliseconds>=120,1);
                pass(paused is >0 and <1 && slider.Value==paused,"Pause freezes accelerated replay");
                slider.Value=5.75;
                slider.Value=1.25;
                pass(Math.Abs(chart.Progress-.25)<.001,"Scrubbing backwards while paused changes phase");
                Press("下一步");
                pass(slider.Value==2 && chart.Progress==1,"Next step shows its final state");
                Press("上一步");
                pass(slider.Value==1 && chart.Progress==1,"Previous step keeps dates and final state");
                slider.Value=6.5;
                chart.ShowParticles=false;
                Press("播放");
                MotionSample.Wait(()=>slider.Value>=slider.Maximum,5);
                pass(slider.Value==7 && chart.Progress==1,"Lightweight replay resumes and finishes");
                pass(chart.Marks?.Removed.Length==3 && chart.Marks.ColorFor(241)==Blue,"Replay retains earlier tasks and all three deletion records");
                Press("隐藏标记");
                pass(chart.Marks?.ColorFor(241)==null && slider.Value==7,"Hiding marks does not rewind the player");
                Press("显示标记");
                win.Height-=18;win.UpdateLayout();
                pass(chart.Marks?.ColorFor(241)==Blue && chart.Marks.Removed.Length==3 && slider.Value==7,
                    "Showing marks and resizing retains the settled frame");
                slider.Value=.5;
                pass(chart.Marks?.Removed.Length==0 && chart.Marks.ColorFor(46)==null,"Rewinding never shows later edits or deletions");
            });
        bool wasDark=Dark;
        try{
            Dark=true;
            CancelDialog(()=>Editor.ReplayWindow(),"replay-compact",win=>{
                win.Width=870;win.Height=535;win.UpdateLayout();
                var slider=Descendants<Slider>(win).Single();
                var player=Descendants<ReviewTimeline>(win).Single();
                var filters=Descendants<ComboBox>(win).Single(x=>x.Items.Count==4);
                var query=Descendants<TextBox>(win).Single(t=>!t.IsReadOnly);
                var rows=Descendants<ListBox>(win).Single();
                filters.SelectedIndex=1;win.UpdateLayout();
                var changed=Descendants<TextBox>(win).First(t=>t.IsReadOnly && t.Text.Length>1 && t.Text!="—");
                var key=changed.Text;
                query.Text=key;
                pass(rows.Items.Count>0 && Descendants<TextBox>(win).Any(t=>t.IsReadOnly && t.Text==key),
                    "Replay search and selectable old or new values");
                query.Text="no-task-matches-21310";
                pass(rows.Items.Count==0 && !Descendants<TextBox>(win).Any(t=>t.IsReadOnly),"Empty replay search clears old details");
                query.Clear();
                filters.SelectedIndex=2;
                pass(rows.Items.Cast<ListBoxItem>().All(t=>Descendants<TextBlock>(t).Any(v=>v.Text.Contains("◆"))),"Milestone filter excludes other tasks");
                filters.SelectedIndex=3;
                pass(rows.Items.Count>0,"Schedule filter has results");
                filters.SelectedIndex=1;
                slider.Value=5.5;win.UpdateLayout();
                pass(player.ActualHeight>=142 && slider.ActualWidth>=80 && player.PageCount==1 && Math.Abs(player.Progress-.5)<.001 &&
                     Descendants<TextBlock>(win).Any(t=>t.Text.Contains("第 6 / 7 步")),
                     $"Narrow dark player keeps scrubber {slider.ActualWidth:F0}, chart {player.ActualHeight:F0}, seek {slider.Value:F2} and progress {player.Progress:F2} visible");
            });
        }finally{Dark=wasDark;}
        if(!SystemParameters.HighContrast)WidgetChecks(dir,pass);
        CancelDialog(d.Details,"single");
        d.SelectTask(4,toggle:true);CancelDialog(d.Details,"batch");d.SelectTask(2);
        CancelDialog(()=>d.BeginEdit(2,"start"),"date-picker");
        try{
            foreach(bool dark in new[]{false,true}){
                Dark=dark;
                CancelDialog(()=>d.BeginEdit(2,"end"),dark?"end-conflict-dark":"end-conflict",win=>{
                    var apply=Descendants<ActionButton>(win).Single(b=>System.Windows.Automation.AutomationProperties.GetName(b)=="应用");
                    var picker=Descendants<System.Windows.Controls.Calendar>(win).Single();
                    Descendants<ComboBox>(win).First().SelectedIndex=1;
                    void Conflict(){
                        picker.SelectedDate=new DateTime(2026,12,8);
                        MotionSample.Wait(()=>apply.ToolTip?.ToString()?.Contains("2026-12-11")==true,3);
                        pass(!apply.IsEnabled && apply.Background==Design.Color("disabled") && apply.Cursor==Cursors.Arrow &&
                            ToolTipService.GetShowOnDisabled(apply) && System.Windows.Automation.AutomationProperties.GetHelpText(apply).Contains("前置"),
                            "Conflicting finish shows disabled action and feasible date");
                    }
                    Conflict();
                    picker.SelectedDate=new DateTime(2026,12,14);
                    MotionSample.Wait(()=>apply.IsEnabled,3);
                    pass(apply.Background==Primary && apply.Cursor==Cursors.Hand && apply.ToolTip?.ToString()=="应用" &&
                        System.Windows.Automation.AutomationProperties.GetHelpText(apply)=="","Valid finish restores action and clears conflict");
                    Conflict();
                });
            }
        }finally{Dark=wasDark;}
        CancelDialog(d.Commands().First(x=>x.Item1=="工作日历").Item2,"calendar");
        CancelDialog(d.Commands().First(x=>x.Item1=="项目设置与平移").Item2,"project-options");
        CancelDialog(()=>d.RelationsPanel(2),"relations");
        foreach(var file in new[]{"Outline.xlsx","Trial.csv","Trial.xml"})
            CancelDialog(()=>shell.Import(Path.Combine(BaseDir,"Examples",file)),"import-"+file,win=>{
                var rows=((DockPanel)win.Content).Children.OfType<DataGrid>().Single();
                if(rows.Items.Count==0)throw new Exception("No preview rows for "+file);
            });
        static IEnumerable<T> Descendants<T>(DependencyObject root) where T:DependencyObject{
            foreach(var child in LogicalTreeHelper.GetChildren(root).OfType<DependencyObject>()){
                if(child is T element)yield return element;
                foreach(var c in Descendants<T>(child))yield return c;
            }
        }
        try {
            Dark=true;
            CancelDialog(()=>shell.Import(Path.Combine(BaseDir,"Examples","Trial.csv")),"import-dark",win=>{
                var table=Descendants<DataGrid>(win).Single();
                var expand=Descendants<Expander>(win).Single();
                expand.IsExpanded=true;table.SelectedIndex=1;win.UpdateLayout();
                pass(table.SelectedIndex==1 && expand.IsExpanded && table.Columns.Count>2,"Dark import preview expands and selects a row");
            });
        } finally { Dark=wasDark; }
        void ApplyDialog(Action open,Action<Window> edit,Func<bool> changed,string name){
            Exception? failure=null;var previous=d.Plan.Copy();
            shell.Dispatcher.BeginInvoke(DispatcherPriority.Loaded,()=>{
                var window=Application.Current.Windows.OfType<Window>().First(v=>v!=shell&&v.IsVisible);
                window.Left=-15000;window.Top=-15000;
                try{
                    edit(window);
                    var wait=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(350)};
                    wait.Tick+=(_,_)=>{
                        wait.Stop();
                        try{
                            var button=Descendants<ActionButton>(window).Single(b=>System.Windows.Automation.AutomationProperties.GetName(b)=="应用");
                            if(!button.IsEnabled)throw new Exception("Invalid preview "+name+" "+string.Join(" ",Descendants<TextBlock>(window).Select(t=>t.Text).TakeLast(5)));
                            var action=(IInvokeProvider)UIElementAutomationPeer.CreatePeerForElement(button)!.GetPattern(PatternInterface.Invoke)!;
                            action.Invoke();
                            window.Dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle,()=>{if(window.IsVisible)window.Close();});
                        }catch(Exception ex){failure=ex;window.Close();}
                    };wait.Start();
                }catch(Exception ex){failure=ex;window.Close();}
            });
            open();if(failure!=null)throw failure;
            pass(changed()&&d.MatchesDisk(),name+" apply, version and disk");
            d.Undo();pass(JsonNode.DeepEquals(previous,d.Plan),name+" atomic undo");
        }
        ApplyDialog(d.Commands().First(x=>x.Item1=="工作日历").Item2,win=>{
            var box=Descendants<CheckBox>(win).Single(x=>x.Content?.ToString()=="周六");
            box.IsChecked=true;box.RaiseEvent(new RoutedEventArgs(System.Windows.Controls.Primitives.ButtonBase.ClickEvent));
            var cell=Descendants<ActionButton>(win).First(b=>b.Tag is DateTime day&&day.Day==8);
            ((IInvokeProvider)UIElementAutomationPeer.CreatePeerForElement(cell)!.GetPattern(PatternInterface.Invoke)!).Invoke();
        },()=>d.Plan.Obj("calendar").Arr("holidays").Any(v=>v!.ToString()=="2026-12-08"),"Calendar exception");
        d.SelectTask(1,"owner");d.SelectTask(3,"owner",toggle:true);
        ApplyDialog(d.Details,win=>{
            var mode=Descendants<ComboBox>(win).First();mode.SelectedIndex=1;
            Descendants<TextBox>(win).First().Text="多选经办";
        },()=>d.Items[1].S("owner")=="多选经办"&&d.Items[3].S("owner")=="多选经办"&&d.Items[2].S("owner")!="多选经办"&&d.Items[1].S("title")=="甲","Non-contiguous batch owner");
        d.SelectTask(1);
        ApplyDialog(()=>d.BeginEdit(1,"end"),win=>{
            Descendants<System.Windows.Controls.Calendar>(win).Single().SelectedDate=new DateTime(2026,12,10);
        },()=>d.Items[1].I("duration")==4,"End date calendar");
        ApplyDialog(d.Commands().First(x=>x.Item1=="项目设置与平移").Item2,win=>{
            Descendants<TextBox>(win).First().Text="更新验证";
            Descendants<TextBox>(win).Last().Text="7";
        },()=>Editor.DeliveryName(d.Plan)=="更新验证 V07","Project edition and name");
        var versions=Engine.Send("history",new O{["file"]=d.FilePath}).List("versions").Select(v=>v.I("version")).OrderDescending().ToArray();
        var old=Engine.Send("historyIndex",new O{["file"]=d.FilePath,["number"]=versions[1]});
        pass(old.S("name")=="更新验证 V07"&&old.Arr("ids").Count==4,"History index uses historical delivery name and task ids");
        pass(Editor.MatchesTask(new O{["id"]=10,["title"]="#1"},"#1")==false,"ID search ignores similar digits in title");
        d.Change("三层大纲",Edit("add",null,"title","顶层","progress","100"),Edit("add",null,"title","二级","progress","100","parent","5"),Edit("add",null,"title","三级","parent","6"));
        d.HideDone=true;d.Refresh();pass(new[]{5,6,7}.All(d.Board.VisibleIds().Contains),"Hidden complete ancestors retain unfinished grandchild");
        d.Board.ToggleChildren(5);pass(d.Board.VisibleIds().Contains(5)&&!d.Board.VisibleIds().Contains(7),"Collapsed complete parent remains reachable");
        d.Board.ExpandAll();d.CommitField(7,"progress","100");
        pass(!d.Board.VisibleIds().Any(k=>k>=5),"Entire completed branch hidden");
        d.HideDone=false;d.Refresh();d.Board.ToggleChildren(5);
        var before=d.State;var view=d.Board.Y;
        Engine.Cli("--agent","update",d.FilePath,"7","--owner","外部验证");d.RefreshDisk(true);
        d.Follow(before);
        pass(d.Unread&&d.Folded.Contains(5)&&d.Board.Y==view,"Hidden agent change remains unread without moving the view");
        before=d.State;Engine.Cli("--agent","update",d.FilePath,"3","--owner","第二次更新");d.RefreshDisk(true);d.Follow(before);
        pass(d.Unread&&d.Folded.Contains(5),"Newer agent update cannot mark previous unseen edits read");
        pass(d.ReplayColor(7)==Design.Color("replayEdit") && d.ReplayColor(3)==Design.Color("replayEdit"),
            "Unplayed edits stay marked by ID across successive saves while a group is folded");
        d.Board.ExpandAll();
        d.SelectTask(3);d.Board.Ensure(3,"title");shell.UpdateLayout();
        d.BeginTrial();d.Change("删除与改期",Edit("delete",7,"detach","true"),Edit("update",1,"duration","5"));
        pass(d.HasDatePreview,"Deleting and rescheduling still shows shifts");d.FinishTrial(false);
        d.BeginTrial();d.Change("仅新增",Edit("add",null,"title","独立任务"));
        pass(!d.HasDatePreview,"New independent task does not create false shifts");d.FinishTrial(false);
        var csv=Path.Combine(dir,"two-headings.csv");
        File.WriteAllText(csv,"示例表,,\n任务名称,责任人,工期\n整理,张三,1\n复查,李四,2\n");
        CancelDialog(()=>shell.Import(csv),"two-headings",win=>{
            var rows=((DockPanel)win.Content).Children.OfType<DataGrid>().Single();
            if(rows.Items.Count!=2)throw new Exception("Two-line heading detection");
        });
        shell.CloseDoc(d);
    }
}
sealed partial class Board
{
    internal void CheckStage(Action<bool,string> pass){
        var e=rows.First(r=>r.Group=="1-0");
        pass(e.Count==2&&e.Progress==100&&!indexes.ContainsKey(1)&&indexes.ContainsKey(2),"Stage totals retain completed tasks");
        ToggleEntry(e);doc.ToggleDone();doc.ToggleDone();
        pass(doc.Collapsed.Contains("1-0")&&!indexes.ContainsKey(2),"Fold key stable when first row hidden");ExpandAll();
    }
    internal void CheckChart(Action<bool,string> pass){
        foreach(double zoom in new[]{.7,1,1.25,1.3,1.5}){
            Zoom=zoom;MeasureChart();InvalidateVisual();doc.Shell.UpdateLayout();
            var b=bars[1];var c=bars[2];anchorId=1;
            pass(Part(1,new(Handle(b,false),b.Top+b.Height/2))=="start"&&Part(1,new(Dot(b,true),b.Top+b.Height/2))=="connect","Independent handles "+zoom);
            foreach(bool from in new[]{false,true})foreach(bool to in new[]{false,true}){
                origin=new(Dot(b,from),b.Top+b.Height/2);
                pass(Target(new(Dot(c,to),c.Top+c.Height/2))?.type==(from?"F":"S")+(to?"F":"S"),$"Link target {from} {to} at {zoom}");
            }
            pass(Target(new(split-1,c.Top+2))==null&&Target(new(W-17,c.Top+2))==null&&Target(origin)==null,"Reject non-target drops");
        }
        Zoom=1;MeasureChart();InvalidateVisual();
    }
}
