using System.Runtime.InteropServices;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Interop;

namespace APlus;

static partial class Checks
{
    [DllImport("user32.dll",EntryPoint="GetWindowLongW")]
    static extern int WindowFlags(IntPtr hwnd,int index);
    [DllImport("user32.dll",EntryPoint="SendMessageW")]
    static extern IntPtr HitMessage(IntPtr hwnd,uint msg,IntPtr wParam,IntPtr lParam);

    static IEnumerable<T> Visuals<T>(DependencyObject parent) where T:DependencyObject
    {
        for(int i=0;i<VisualTreeHelper.GetChildrenCount(parent);i++){
            var child=VisualTreeHelper.GetChild(parent,i);
            if(child is T t)yield return t;
            foreach(var item in Visuals<T>(child))yield return item;
        }
    }
    static void Click(Window w,string label)
    {
        var matches=Visuals<ActionButton>(w).Where(x=>AutomationProperties.GetName(x)==label).ToArray();
        if(matches.Length!=1)throw new Exception($"Expected one action {label}, found {matches.Length}");
        var button=matches[0];
        if(!button.IsEnabled)throw new Exception("Disabled action "+label);
        var peer=UIElementAutomationPeer.CreatePeerForElement(button)!;
        ((IInvokeProvider)peer.GetPattern(PatternInterface.Invoke)!).Invoke();
        w.Dispatcher.Invoke(()=>{},DispatcherPriority.Background);
        if(w.IsVisible)w.UpdateLayout();
    }
    static void Inspect(Action open,Action<Window> test)
    {
        var app=Application.Current;
        var before=app.Windows.OfType<Window>().ToHashSet();
        Exception? error=null;
        var op=app.Dispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle,()=>{
            var dialog=app.Windows.OfType<Window>().FirstOrDefault(x=>x.IsVisible&&!before.Contains(x));
            if(dialog==null){error=new Exception("Missing modal window");return;}
            try{dialog.UpdateLayout();test(dialog);}
            catch(Exception ex){error=new Exception(dialog.Title,ex);}
            finally{if(dialog.IsVisible)dialog.Close();}
        });
        open();
        if(op.Abort())throw new Exception("Expected a modal window");
        if(error!=null)throw error;
    }

    static void AlignmentChecks(Shell shell,string dir,Action<bool,string> pass,Action<Window,string> capture)
    {
        bool dark=Dark;Dark=false;
        var file=Path.Combine(dir,"Review-check.aproj");
        File.Copy(Path.Combine(BaseDir,"Examples","Review.aproj"),file,true);
        shell.Open(file);
        shell.UpdateLayout();
        var d=shell.Current!;
        var bytes=File.ReadAllBytes(file);
        var stamp=File.GetLastWriteTimeUtc(file);
        var tasks=d.Plan.Arr("tasks").DeepClone();
        int HistoryCount()=>Engine.Send("history",new O{["file"]=file}).Arr("versions").Count;
        int count=HistoryCount();
        bool Unchanged()=>bytes.SequenceEqual(File.ReadAllBytes(file))&&stamp==File.GetLastWriteTimeUtc(file)
            &&count==HistoryCount()&&JsonNode.DeepEquals(tasks,d.Plan["tasks"]);
        var key="layouts-"+d.StyleData.S("view");
        var prior=Settings[key]?.DeepClone();
        var preset=new O{["density"]="relaxed",["columns"]=new A("id","title","duration"),["widths"]=new O{["title"]=206}};
        Settings[key]=new O{["评审"]=preset};
        Store(); // The shared preset reader imports the previous release's preferences from disk.
        void Choose(string label){
            var group=d.ColumnMenu().Items.OfType<MenuItem>().Single(i=>i.Header.ToString()=="本机列布局");
            group.Items.OfType<MenuItem>().Single(i=>i.Header.ToString()==label).RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
        }
        Choose("评审");
        pass(d.StyleData.S("density")=="relaxed"&&d.Board.Fields.Length==3,"Local preset changes visible columns and density");
        pass(Unchanged(),$"Local preset unchanged bytes={bytes.SequenceEqual(File.ReadAllBytes(file))} timestamp={stamp==File.GetLastWriteTimeUtc(file)} tasks={JsonNode.DeepEquals(tasks,d.Plan["tasks"])} history={count}->{HistoryCount()}");
        d.LayoutChange("widths","title=224");
        d.LayoutChange("density","standard");
        pass(d.StyleData.Obj("widths").I("title")==224&&d.StyleData.S("density")=="standard"&&Unchanged(),"Local resize and spacing leave document alone");
        Choose("使用项目自带布局");
        pass(d.StyleData.S("density")=="compact"&&Unchanged(),"Return to project layout");
        Choose("评审");
        shell.CloseDoc(d);shell.Open(file);shell.UpdateLayout();d=shell.Current!;
        pass(d.StyleData.S("density")=="compact"&&Unchanged(),"Reopen keeps compact layout and history");
        Action Command(string part)=>d.AnalysisCommands().First(x=>x.Item1.Contains(part)).Item2;
        DataGrid GridOf(Window w)=>Visuals<DataGrid>(w).First();
        void Shot(Window w,string name){w.UpdateLayout();capture(w,"alignment-"+name);}
        foreach(var query in new[]{"等待","撞期","赶工","简报","命名版本","单元格历史","新增阶段","创建阶段","添加阶段","新建阶段"}){
            Inspect(shell.Finder,w=>{
                var search=Visuals<TextBox>(w).First();search.Text=query;
                var entries=Visuals<ListBox>(w).Single().Items.OfType<ListBoxItem>();
                string expected=query.EndsWith("阶段")?"插入 › 新增阶段":query;
                pass(entries.Any(i=>i.IsEnabled&&i.Content.ToString()!.Contains(expected)),"Ctrl+K "+query);
            });
        }
        Inspect(Command("工作日历"),w=>{
            var handle=new WindowInteropHelper(w).Handle;
            int flags=WindowFlags(handle,-16);
            if(!SystemParameters.HighContrast){
                var close=(Button)w.Template.FindName("CloseDialog",w);
                var point=close.PointToScreen(new Point(close.ActualWidth/2,close.ActualHeight/2));
                int hit=(int)HitMessage(handle,0x84,0,new IntPtr((((int)point.Y&65535)<<16)|((int)point.X&65535)));
                Shot(w,"calendar");
                pass((flags&0xc00000)==0&&hit==1&&close.IsVisible,$"Calendar single caption flags={flags:X8}, close hit={hit}");
                var closePeer=UIElementAutomationPeer.CreatePeerForElement(close)!;
                ((IInvokeProvider)closePeer.GetPattern(PatternInterface.Invoke)!).Invoke();
                w.Dispatcher.Invoke(()=>{},DispatcherPriority.Background);
                pass(!w.IsVisible,"Calendar custom close command");
            }
        });
        d.SelectTask(d.Tasks[5].I("id"));
        Inspect(d.Impact,w=>{
            var input=Visuals<TextBox>(w).Single(b=>AutomationProperties.GetName(b)=="工期");
            pass(input.Text=="10","Task 6 original duration");
            input.Text="6";Click(w,"预演");
            var grid=GridOf(w);Shot(w,"impact");
            var summary=Visuals<TextBlock>(w).First(t=>t.Text.Contains("交付 ")).Text;
            pass(summary.Contains("2027-01-06")&&summary.Contains("2026-12-30")&&grid.Items.Count==11&&
                 grid.Items.Cast<object>().Count(x=>x.ToString()!.Contains("联动"))==10,"Preview "+summary);
            input.Text="7";pass(grid.Items.Count==0,"Editing invalidates stale preview");Click(w,"取消");
        });
        pass(Unchanged(),"Cancel preview preserves file, revision list, tasks and timestamp");
        Inspect(d.SourcesReport,w=>{
            pass(GridOf(w).Items.Count==18,"Schedule sources 18 rows");
            var kind=Visuals<ComboBox>(w).First();kind.SelectedIndex=2;
            pass(GridOf(w).Items.Count is >0 and <18,"Predecessor filter");
            Shot(w,"sources");
        });
        Inspect(d.ScheduleOptions,w=>pass(Visuals<ComboBox>(w).Any(b=>b.Items.Contains("恢复自动排期")),"Schedule and commitment mode"));
        Inspect(()=>d.Readiness(true),w=>{
            Visuals<DatePicker>(w).First().SelectedDate=new DateTime(2026,12,21);
            var grid=GridOf(w);
            pass(grid.Items.Count==5&&grid.Items.Cast<object>().All(x=>x.ToString()!.Contains("可解锁 = 1")),"Five one-task unlocks with names");
            Shot(w,"unlocks");Click(w,"表中筛选全部结果");
        });
        pass(d.Board.VisibleIds().Count()==5,"Return to sheet with five results");Command("清除筛选")();
        Inspect(d.Backwards,w=>{
            var grid=GridOf(w);pass(grid.Items.Count==18,"Whole-project backward schedule");
            var box=Visuals<ComboBox>(w).First();box.SelectedItem=box.Items.Cast<string>().First(x=>x.StartsWith("9  "));
            pass(grid.Items.Count==9,"Milestone 9 backward schedule");Shot(w,"deadline");
        });
        Inspect(Command("赶工"),w=>pass(GridOf(w).Items.Count==6,"Six individual compression estimates"));
        d.SelectTask(d.Tasks[7].I("id"));
        Inspect(Command("等待原因"),w=>pass(Visuals<TextBox>(w).First().Text.Split("\n\n").Length>=7,"Task 8 waiting reasons and dependency chain"));
        foreach(var label in new[]{"可开工的任务","撞期","实际完工","对比基线","关键路径与总时差","里程碑一览","汇总周会变化"})
            Inspect(Command(label),w=>pass(GridOf(w).IsVisible,label+" data grid"));
        pass(Unchanged(),"Read-only reports and filters preserve file");
        d.SelectTask(6);
        Inspect(()=>d.BriefNodes(),w=>{
            var list=Visuals<ListBox>(w).First();
            pass(list.SelectedItems.Count==1&&(int)((ListBoxItem)list.SelectedItem).Tag==6,"Single selected brief node");
            list.SelectAll();w.UpdateLayout();
            var accept=Visuals<ActionButton>(w).First(b=>AutomationProperties.GetName(b)=="继续导出");
            pass(list.SelectedItems.Count==18&&!accept.IsEnabled,"Brief blocks more than 17 nodes");
            Click(w,"选中里程碑");pass(accept.IsEnabled,"Brief selects available milestones");
        });
        Inspect(()=>d.PreviewExternal(),w=>{
            var image=Visuals<Image>(w).First(i=>i.Source is DrawingImage);
            pass(image.ActualWidth>300,"External PDF preview uses page layout");Shot(w,"external");
            Visuals<ComboBox>(w).First().SelectedIndex=1;
            pass(Visuals<ListBox>(w).Any(l=>l.IsVisible&&l.Items.Count==18),"External field preview");
        });
        var sanitized=d.Transform("sharePreview",new O());
        pass(sanitized.Obj("plan")["baseline"]==null&&sanitized.List("tasks").All(t=>t.S("owner")==""&&t.S("note")==""),"External preview excludes owners, baseline and notes");
        var owner=d.Tasks.Select(t=>t.S("owner")).First(name=>name.Length!=0);
        pass(d.Transform("analysis",new O{["report"]="week",["owner"]=owner}).S("text").StartsWith(owner),"Owner weekly checklist");
        d.SelectTask(17,toggle:true);
        var scope=new O{["ids"]=new A(6,17),["columns"]=new A("duration")};
        var json=File.ReadAllText(Path.Combine(BaseDir,"Examples","Review-suggestions.json"));
        var transfer=new DataObject();
        Inspect(()=>d.RequestScope(true,transfer.SetText),w=>Click(w,"复制上下文"));
        var context=JsonNode.Parse(transfer.GetText())!.AsObject();
        pass(IdsInScope(context).SetEquals([6,17])&&context.List("tasks").All(t=>t["note"]==null),"AI fixed IDs, duration scope and no notes");
        static HashSet<int> IdsInScope(O data)=>data.Obj("scope").Arr("ids").Select(id=>(int)id!).ToHashSet();
        var forbidden=scope.Copy();forbidden["ids"]=new A(6);forbidden["json"]=json;
        bool denied=false;
        try{d.Transform("aiPreview",forbidden);}catch(InvalidOperationException ex){denied=ex.Message.Contains("未授权");}
        pass(denied&&Unchanged(),"Out-of-scope proposal rejected");
        Inspect(()=>d.RequestScope(false),w=>pass(Visuals<CheckBox>(w).Count(c=>c.IsChecked==true)==1,"AI modifier defaults to duration only"));
        void Proposal(Window w){
            string Summary()=>Visuals<TextBlock>(w).First(t=>t.Text.StartsWith("交付 ")).Text;
            var options=Visuals<CheckBox>(w).Where(c=>c.Tag is int).ToArray();
            pass(Summary().Contains("2026-12-31")&&options.Length==2,"Two-group proposal projected delivery");
            void ToggleBox(CheckBox box){box.IsChecked=!box.IsChecked;box.RaiseEvent(new RoutedEventArgs(CheckBox.ClickEvent));w.UpdateLayout();}
            ToggleBox(options[1]);
            var board=Visuals<Board>(w).Single();
            pass(Summary().Contains("2026-12-30")&&GridOf(w).Items.Count>10&&board.VisibleIds().Count()==11,"One group, 11 changed rows and field diff");
            if(d.StyleData.S("density")=="compact")Shot(w,"suggestions");
            ToggleBox(Visuals<CheckBox>(w).Single(c=>c.Content?.ToString()=="只看变化"));
            pass(board.VisibleIds().Count()==18,"Show original table with all rows");
        }
        transfer.SetText(json);
        Inspect(()=>d.ReviewGroups(scope,transfer.GetText()),Proposal);
        pass(Unchanged(),"Cancel group review leaves original, history and timestamp unchanged");
        var axis=d.Board.Pan;
        d.KeyPress(Key.G,true,false,true);d.KeyPress(Key.Right,false,false,false);
        pass(d.Board.AxisFocused&&d.Board.Pan>axis,"Arrow pans timeline without changing task");
        d.KeyPress(Key.Escape,false,false,false);
        d.Present();d.Board.StartMark(new Point(240,110));d.Board.ExtendMark(new Point(280,158));d.Board.EndMark();
        d.Board.StartMark(new Point(510,150));d.Board.EndMark();pass(d.Board.MarkCount==2,"Temporary presentation ink");
        d.KeyPress(Key.Z,true,false,false);pass(d.Board.MarkCount==1,"Undo one stroke");
        d.Board.ClearMarks();d.Present();pass(!d.ReadOnlyMode&&d.Board.MarkCount==0&&Unchanged(),"Clear and exit without saving strokes");
        d.SelectTask(6);d.BeginTrial();
        pass(d.Change("试算",Edit("update",6,"duration","6"))&&d.State.S("end")=="2026-12-30","Trial reschedules");
        d.FinishTrial(false);pass(Unchanged(),"Discard trial preserves project");
        var secondFile=Path.Combine(dir,"Review-peer.aproj");File.Copy(file,secondFile,true);
        shell.Open(secondFile);var peer=shell.Current!;shell.Select(d);shell.UpdateLayout();
        Inspect(d.Overview,w=>{pass(Visuals<CheckBox>(w).Count(b=>b.IsChecked==true)>=2,"Multi-project timeline");Shot(w,"projects");});
        Inspect(d.AlignWindows,w=>{
            var boxes=Visuals<ComboBox>(w).ToList();
            boxes[1].SelectedIndex=Application.Current.Windows.OfType<Shell>().SelectMany(s=>s.Docs).Where(e=>e!=d&&e.Tasks.Any(t=>t.I("duration")==0&&t["end"]!=null)).ToList().IndexOf(peer);
            boxes[2].SelectedIndex=boxes[2].Items.Count-1;
            Click(w,"对齐");
        });
        pass(peer.Shell!=shell&&d.Board.ZeroDay!=null&&peer.Board.ZeroDay!=null&&Math.Abs(d.Board.ZeroOffset)<1&&Math.Abs(peer.Board.ZeroOffset)<1,
            $"Two independent windows aligned D0 offsets {d.Board.ZeroOffset:F1}/{peer.Board.ZeroOffset:F1}");
        var other=peer.Shell;other.CloseDoc(peer);other.Close();
        pass(Unchanged(),"Alignment never writes project");
        d.SelectTask(6);
        Choose("评审");
        Inspect(()=>d.ReviewGroups(scope,json),w=>{Proposal(w);Click(w,"应用勾选项");});
        pass(d.Items[6].I("duration")==6&&d.Items[17].I("duration")==2&&HistoryCount()==count+1,"Apply only the checked group in one version");
        pass(d.StyleData.S("density")=="relaxed"&&d.State.Obj("style").S("density")=="compact"&&
            Engine.Send("inspectFile",new O{["file"]=file}).Obj("style").S("density")=="compact","Real task edit never bakes local preset into file");
        Choose("使用项目自带布局");
        d.Undo();pass(d.Items[6].I("duration")==10,"Undo checked AI changes");
        Inspect(d.Weekly,w=>Click(w,"标记本次周会"));
        int mark=HistoryCount();
        pass(d.Change("修改工期",Edit("update",6,"duration","6")),"Create post-meeting change");
        Inspect(d.Weekly,w=>{
            var from=Visuals<ComboBox>(w).First();
            pass(from.SelectedItem?.ToString()?.StartsWith($"V{mark} ")==true&&GridOf(w).Items.Count>0,"Next meeting starts at marked snapshot");Shot(w,"meeting");
        });
        var restore=d.Transform("restoreCell",new O{["file"]=file,["number"]=1,["id"]=6,["field"]="duration",["index"]=0});
        pass(restore.Arr("changes").Count>10&&restore.I("directId")==6,"Cell restore includes linked changes");
        Inspect(()=>d.ConfirmRestore(restore),w=>{
            var rows=GridOf(w).Items.Cast<object>().Select(a=>a.ToString()!).ToList();
            pass(rows.Any(r=>r.Contains("直接还原"))&&rows.Any(r=>r.Contains("联动")),"Restore preview separates source and followers");Shot(w,"restore");
        });
        d.BeginTrial();
        pass(d.Change("试排删行",Edit("delete",18,"detach","true")),"Trial removes a baseline row");
        Inspect(d.Variance,w=>pass(GridOf(w).Items.Cast<object>().Any(x=>x.ToString()!.Contains("已删除")),"Baseline includes deleted task"));
        d.FinishTrial(false);
        Inspect(d.ClearBaseline,w=>Click(w,"确认"));
        pass(d.Plan["baseline"]==null,"Clear baseline");
        d.Undo();pass(d.Plan["baseline"]!=null,"Undo clear restores baseline");
        var beforePhase=d.Plan.Copy();
        Inspect(d.NewPhase,w=>{
            var fields=Visuals<TextBox>(w).ToArray();
            fields[0].Text="验收准备";fields[1].Text="核对清单";
            Shot(w,"phase-create");Click(w,"创建阶段");
        });
        int firstId=beforePhase.I("nextId");
        pass(d.Task.S("phase")=="验收准备" && d.Task.S("title")=="核对清单" &&
             d.Task.I("id")==firstId && d.Plan.I("nextId")==firstId+1 &&
             d.Plan.Arr("tasks").Count==beforePhase.Arr("tasks").Count+1,"New phase inserts only one real task");
        var withPhase=d.Plan.Copy();
        // Undo restores all project fields but must never recycle an allocated task ID.
        var undone=beforePhase.Copy();
        undone["nextId"]=firstId+1;
        d.Undo();pass(JsonNode.DeepEquals(undone,d.Plan),"One undo removes the phase and task without reusing its ID");
        d.Undo(true);pass(JsonNode.DeepEquals(withPhase,d.Plan),"Redo restores the first task with its original ID");
        d.Undo();
        var beforeCancel=d.Revision;
        Inspect(d.NewPhase,w=>Click(w,"取消"));
        pass(d.Revision==beforeCancel && JsonNode.DeepEquals(undone,d.Plan),"Cancelled phase creation leaves no empty task or revision");
        d.SelectTask(6);d.SelectTask(7,toggle:true);var phase=d.Items[6].S("phase");
        d.PhaseGroup("验收");pass(d.Items[6].S("phase").EndsWith("验收")&&d.Items[7].S("phase").EndsWith("验收"),"Selection joins subphase");
        d.PhaseGroup(null);pass(d.Items[6].S("phase")==phase,"Selection leaves subphase");
        d.SelectTask(6);
        void Settle(){
            var frame=new DispatcherFrame();
            var timer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(360)};
            timer.Tick+=(_,_)=>{timer.Stop();frame.Continue=false;};timer.Start();Dispatcher.PushFrame(frame);
        }
        foreach(bool milestone in new[]{true,false}){
            var previous=d.Tasks.Count;
            Inspect(()=>d.NewTask(milestone),w=>{
                var input=Visuals<TextBox>(w).First(t=>AutomationProperties.GetName(t)==(milestone?"里程碑名称":"任务名称"));
                input.Text=milestone?"节点甲":"工作甲";Settle();Click(w,"应用");
            });
            pass(d.Tasks.Count==previous+1&&d.Task.I("duration")== (milestone?0:1),"Insert "+(milestone?"milestone":"task with details"));
            d.Undo();
        }
        d.SelectTask(6);
        Inspect(Command("命名版本"),w=>{
            var name=Visuals<TextBox>(w).First();name.Text="验收节点";Click(w,"确定");
        });
        pass(Engine.Send("history",new O{["file"]=file}).List("versions").Any(v=>v.S("summary")=="验收节点"),"Name current version");
        Inspect(Command("交付日变化"),w=>pass(Visuals<DataGrid>(w).Any()||Visuals<ListBox>(w).Any(),"Delivery changes window"));
        var fileStyle=d.StyleData.Copy();
        d.BeginTrial();d.KeyPress(Key.D3,true,false,false);
        pass(d.StyleData.B("critical",true)!=fileStyle.B("critical",true),"Critical path visibility");
        d.KeyPress(Key.B,true,false,false);
        pass(d.StyleData.B("showBaseline",true)!=fileStyle.B("showBaseline",true)&&d.Plan["baseline"]!=null,"Toggle overlay retains baseline");
        Inspect(Command("设置当前基线"),w=>{Visuals<TextBox>(w).First().Text="验收基线";Click(w,"确定");});
        pass(d.Plan.Obj("baseline").S("name")=="验收基线","Create named baseline");
        d.FinishTrial(false);
        d.SelectTask(6);
        Inspect(d.Impact,w=>{
            var text=Visuals<TextBox>(w).ToArray();
            foreach(var pair in new[]{("工期","6"),("最早开始日","2026-12-08"),("前置任务","3FS")})
                text.First(x=>AutomationProperties.GetName(x)==pair.Item1).Text=pair.Item2;
            Click(w,"预演");pass(GridOf(w).Items.Count>0,"Preview duration, earliest and predecessor together");
        });
        d.SelectTask(6);
        Inspect(()=>Choose("保存当前布局…"),w=>{Visuals<TextBox>(w).First().Text="本地测试";Click(w,"确定");});
        var clean=File.ReadAllBytes(file);var total=HistoryCount();
        d.LayoutChange("density","relaxed");Choose("使用项目自带布局");Choose("本地测试");
        var presets=Engine.Send("presets",new O{["kind"]="layout"}).Obj("items");
        pass(presets.ContainsKey("评审")&&presets.Obj("本地测试").S("density")==d.StyleData.S("density")
            &&clean.SequenceEqual(File.ReadAllBytes(file))&&total==HistoryCount(),"Round-trip full local preset without writing");
        if(prior==null)Settings.Remove(key);else Settings[key]=prior;Store();Dark=dark;
        shell.CloseDoc(d);
    }
}
