namespace APlus;

static partial class Checks
{
    internal static bool Running { get; private set; }
    public static int Run(string[] args)
    {
        Running=true;
        System.Threading.SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext(Dispatcher.CurrentDispatcher));
        string dir = Path.GetFullPath(args[1]); Directory.CreateDirectory(dir);
        string log = Path.Combine(dir, "test.txt"); File.WriteAllText(log, "");
        void pass(bool b, string s) { if (!b) throw new Exception(s); File.AppendAllText(log, s + " OK\n"); }
        UI.Dark = false;
        var shell = new Shell { Width = 1420, Height = 894, Left = -15000, Top = -15000, ShowInTaskbar = false, ShowActivated = false, WindowStartupLocation = WindowStartupLocation.Manual };
        shell.Show(); shell.Startup([]);
        pass(Directory.Exists(Path.Combine(Home, "Windows")), "First launch creates recovery directory");
        void Render(string name) => Capture(shell, name);
        void Capture(Window window, string name)
        {
            window.UpdateLayout();
            var root = (FrameworkElement)VisualTreeHelper.GetChild(window, 0);
            var img = new RenderTargetBitmap((int)root.ActualWidth, (int)root.ActualHeight, 96, 96, PixelFormats.Pbgra32); img.Render(root);
            using var output = File.Create(Path.Combine(dir, name + ".png")); var enc = new PngBitmapEncoder(); enc.Frames.Add(BitmapFrame.Create(img)); enc.Save(output);
        }
        Render("home");
        if(args.Contains("--rollup-only")){RollupChecks(shell,dir,pass,Render);shell.Close();return 0;}
        if(args.Contains("--cloud-only")){CloudChecks(shell,pass,Capture);shell.Close();return 0;}
        if(args.Contains("--alignment-only")){AlignmentChecks(shell,dir,pass,Capture);shell.Close();return 0;}
        if(args.Contains("--kanban-only")){KanbanChecks(shell,dir,pass,Capture);shell.Close();return 0;}
        if(args.Contains("--widgets-only")){WidgetChecks(dir,pass);shell.Close();return 0;}
        if(args.Contains("--follow-only")){
            for(int i=1;i<=3;i++){
                string testFile=Path.Combine(dir,$"跟随-{i}.aproj");
                File.Copy(Path.Combine(BaseDir,"Examples","Review.aproj"),testFile,true);
                shell.Open(testFile);shell.UpdateLayout();
                var testDoc=shell.Current!;
                testDoc.MeasureFollow(dir,pass);
                shell.CloseDoc(testDoc);
            }
            shell.Close();return 0;
        }
        var buttons = Children<ActionButton>(shell).Select(System.Windows.Automation.AutomationProperties.GetName).ToHashSet();
        pass(buttons.IsSupersetOf(["使用帮助","问题反馈","检查更新"]), "Home has help, feedback and update actions");
        CloudChecks(shell,pass,Capture);
        var guide = Help.CreateWindow(true);
        guide.ShowActivated = false;
        guide.WindowStartupLocation = WindowStartupLocation.Manual;
        guide.Left = guide.Top = -15000;
        guide.Show();
        try
        {
            var search = Children<TextBox>(guide).Single();
            bool Shows(string text) => Children<TextBlock>(guide).Any(t=>t.IsVisible && t.Text.Contains(text));
            Capture(guide, "help-ai");
            pass(Shows("体验 AI 回放") && Shows("样机制作") && Shows("再看一次")==SystemParameters.ClientAreaAnimation,
                "AI introduction has a replay action and follows Windows animation preference");
            using var stream = typeof(Help).Assembly.GetManifestResourceStream("APlus.Help.json")!;
            var topics = JsonNode.Parse(stream)!.List("topics").ToList();
            foreach (var topic in topics)
            {
                search.Text = topic.S("title");
                guide.UpdateLayout();
                pass(Shows(topic.S("question")), "Search help for "+search.Text);
            }
            search.Text = "常用快捷键";
            guide.UpdateLayout();
            pass(Shows("Ctrl+K") && Shows("Alt+") && !Shows("⌘") && !Shows("⌥"), "Help uses Windows shortcuts");
            search.Text = "no-such-help-topic";
            guide.UpdateLayout();
            pass(Shows("没找到相关帮助") && !Shows("体验 AI 回放"), "Empty help search hides the replay action");
            search.Clear();
            guide.UpdateLayout();
            pass(topics.All(t=>Shows(t.S("title"))) && Shows(topics[0].S("question")), "Clearing help search restores all topics");
        }
        finally { guide.Close(); }
        string sample = Path.Combine(dir, "评审 计划.aproj"); File.Copy(Path.Combine(BaseDir, "Examples", "Review.aproj"), sample, true);
        shell.Open(sample); var d = shell.Current!;
        pass(d.State.S("end") == "2027-01-06" && d.Tasks.Count == 18, "Open");
        d.SelectTask(6, "duration"); d.BeginTrial(); d.CommitField(6, "duration", "6");
        pass(d.State.S("end") == "2026-12-30" && Engine.Cli("check", sample).S("end") == "2027-01-06", "Trial");
        pass(d.HasDatePreview,"Local reschedule shows before and after dates");
        d.ToggleShift();pass(d.ShiftPinned,"Pin date shift without writing to the plan");Render("shift-pinned");
        pass(d.CloseShift()&&!d.HasDatePreview,"Dismiss pinned date shift");
        Render("trial"); shell.Theme(); Render("dark"); shell.Theme();
        d.FinishTrial(false); pass(d.State.S("end") == "2027-01-06", "Cancel");
        d.SelectTask(6, "duration"); d.BeginEdit(6, "duration", "6"); d.Commit();
        pass(d.State.S("end") == "2026-12-30" && Engine.Cli("check", sample).S("end") == "2026-12-30", "Inline edit");
        d.Undo(); pass(d.State.S("end") == "2027-01-06", "Undo");
        d.Undo(true); pass(d.State.S("end") == "2026-12-30", "Redo");
        d.SaveAs(Path.Combine(dir, "副本.aproj"), true);
        pass(Engine.Cli("check", d.FilePath).S("end") == "2026-12-30", "Save copy");
        shell.New(projectType:"waterfall"); shell.Current!.BeginEdit(0, "title", "中文输入", "append"); shell.Current.Commit();
        pass(shell.Current.Draft && shell.Current.Tasks.Count == 1, "Draft");
        shell.Select(d); pass(shell.Docs.Count == 2 && d.Selected == 6, "Tab state");
        d.Board.ZoomBy(1.25); Render("zoom125");
        d.Board.ZoomBy(1.2); Render("zoom150");
        d.Board.ZoomBy(0); d.LayoutChange("view", "table"); Render("table");
        Engine.Cli("update", d.FilePath, "4", "--owner", "外部"); d.RefreshDisk(true);
        pass(d.Items[4].S("owner") == "外部", "External refresh");
        Engine.Cli("update", d.FilePath, "3", "--owner", "其他人"); d.CommitField(4, "owner", "编辑");
        pass(d.Items[3].S("owner") == "其他人" && d.Items[4].S("owner") == "编辑", "Concurrent merge");
        shell.Select(null); Render("recent");
        static IEnumerable<T> Children<T>(DependencyObject parent) where T:DependencyObject
        {
            for(int i=0; i<VisualTreeHelper.GetChildrenCount(parent); i++)
            {
                var child = VisualTreeHelper.GetChild(parent,i);
                if(child is T found) yield return found;
                foreach(var item in Children<T>(child)) yield return item;
            }
        }
        void CheckMenu(ContextMenu menu, string name)
        {
            menu.Measure(new Size(500, 800));
            menu.Arrange(new Rect(menu.DesiredSize)); menu.UpdateLayout();
            int w=(int)Math.Ceiling(menu.ActualWidth), h=(int)Math.Ceiling(menu.ActualHeight);
            var img = new RenderTargetBitmap(w,h,96,96,PixelFormats.Pbgra32);
            img.Render(menu);
            using var output = File.Create(Path.Combine(dir,name+".png"));
            var enc = new PngBitmapEncoder(); enc.Frames.Add(BitmapFrame.Create(img)); enc.Save(output);
            byte[] pixels = new byte[w*h*4]; img.CopyPixels(pixels,w*4,0);
            int matching=0;
            for(int y=9;y<h-9;y++)
            {
                int p=(w*y+9)*4; var c=UI.Paper.Color;
                if(pixels[p]==c.B && pixels[p+1]==c.G && pixels[p+2]==c.R && pixels[p+3]==255) matching++;
            }
            pass(w>=170 && h>=60 && matching>(h-18)*.85, name+" menu has no system gutter");
        }
        foreach (var mode in new[]{"dark","light"})
        {
            shell.Theme(); shell.UpdateLayout();
            var selections=Children<ListBox>(shell).Single();
            var firstRow = selections.Items.OfType<ListBoxItem>().First(row=>row.Tag is O);
            firstRow.IsSelected=true;
            Render("selected-"+mode);
            var rowBorder = (Border)VisualTreeHelper.GetChild(firstRow,0);
            pass(rowBorder.Background == UI.Light && rowBorder.BorderBrush != Brushes.White, "Selected project uses "+mode+" palette");
            var otherRow=selections.Items.OfType<ListBoxItem>().Where(row=>row.Tag is O).Skip(1).First();
            otherRow.RaiseEvent(new MouseButtonEventArgs(Mouse.PrimaryDevice, Environment.TickCount, MouseButton.Right)
                { RoutedEvent = Mouse.PreviewMouseDownEvent });
            pass(otherRow.IsSelected && !firstRow.IsSelected, "Right click selects pointed project "+mode);
            firstRow.IsSelected = true;
            otherRow.RaiseEvent(new MouseButtonEventArgs(Mouse.PrimaryDevice, Environment.TickCount, MouseButton.Right)
                { RoutedEvent = Mouse.PreviewMouseDownEvent });
            pass(selections.SelectedItems.Count == 2, "Right click preserves multi-project selection "+mode);
            firstRow.RaiseEvent(new MouseButtonEventArgs(Mouse.PrimaryDevice, Environment.TickCount, MouseButton.Right)
                { RoutedEvent = Control.MouseDoubleClickEvent });
            pass(shell.Current==null, "Double right click does not open projects "+mode);
            CheckMenu(firstRow.ContextMenu!, "projects-"+mode);
            var textField = Children<TextBox>(shell).First();
            CheckMenu(textField.ContextMenu!, "text-"+mode);
            pass(textField.ContextMenu!.Items.OfType<MenuItem>().All(i=>i.CommandTarget==textField && i.Command!=null), "Text commands target the clicked control "+mode);
            var paste=textField.ContextMenu.Items.OfType<MenuItem>().Single(i=>i.Header.ToString()=="粘贴");
            pass(paste.Command!=null && !paste.Command.CanExecute(null), "Closed text menu does not query paste data "+mode);
            var popup=firstRow.ContextMenu!;
            popup.PlacementTarget=firstRow;
            popup.Placement=System.Windows.Controls.Primitives.PlacementMode.Bottom;
            popup.Opacity=0;
            try
            {
                popup.IsOpen=true; popup.UpdateLayout();
                pass(popup.IsOpen && PresentationSource.FromVisual(popup)!=null && popup.ActualWidth>=170,
                    "Native project popup window opens "+mode);
            }
            finally { popup.IsOpen=false; popup.Opacity=1; }
            pass(!popup.IsOpen,"Native popup dismissed "+mode);
            CheckMenu(d.TaskMenu(), "tasks-"+mode);
            CheckMenu(d.ColumnMenu(), "columns-"+mode);
            var tab = Children<Border>(shell).First(x=>x.Tag is Editor);
            CheckMenu(tab.ContextMenu!, "tabs-"+mode);
        }
        shell.Select(d);
        shell.UpdateLayout();
        static Point At(Rect cell) => new(cell.X+cell.Width/2,cell.Y+cell.Height/2);
        static IEnumerable<MenuItem> Commands(ItemsControl control)=>control.Items.OfType<MenuItem>().SelectMany(i=>Commands(i).Prepend(i));
        static void Choose(ContextMenu menu, string name) => Commands(menu).First(i=>i.Header.ToString()==name)
            .RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
        d.SelectTask(1);
        d.Board.Navigate(0,1,true); d.Board.Navigate(0,1,true); d.Board.Navigate(0,1,true);
        pass(d.SelectedIDs.SetEquals([1,2,3,4]), "Repeated Shift Down extends from original row");
        d.Board.Navigate(0,-1,true);
        pass(d.SelectedIDs.SetEquals([1,2,3]), "Shift Up shrinks existing selection");
        var ownerMenu=d.Board.MenuAt(At(d.Board.Cell(1,"owner")))!;
        pass(d.Selected==1 && d.Col=="owner" && d.SelectedIDs.SetEquals([1,2,3]), "Task menu targets clicked cell and retains selected group");
        Choose(ownerMenu,"编辑单元格");
        pass(d.Typing && ((Grid)d.Board.Parent).Children.OfType<Canvas>().Single().Children.OfType<TextBox>().Single().Text==d.Items[1].S("owner"), "Menu opens correct inline editor");
        d.Commit();
        var heading=new Point(80,d.Board.Cell(1,"title").Top-10);
        var stageMenu=d.Board.MenuAt(heading)!;
        pass(!d.Typing && d.Collapsed.Count==0 && stageMenu.Items.OfType<MenuItem>().Any(i=>i.Header.ToString()=="折叠阶段"), "Right click on group does not toggle it");
        Choose(stageMenu,"折叠阶段");
        pass(!d.Board.VisibleIds().Contains(1) && d.SelectedIDs.Count==0, "Collapse removes hidden targets from selection");
        d.KeyPress(Key.A,true,false,false);
        pass(d.SelectedIDs.Count>0 && d.SelectedIDs.SetEquals(d.Board.VisibleIds()) && !d.SelectedIDs.Contains(1), "Select all excludes collapsed tasks");
        d.Board.ExpandAll();
        d.Query="#6"; d.Board.Recalc(); d.KeyPress(Key.A,true,false,false);
        pass(d.SelectedIDs.SetEquals([6]) && d.Selected==6, "Select all respects search results");
        d.Query=""; d.Board.Recalc();
        d.SelectTask(6); d.SelectTask(6,toggle:true);
        pass(d.Selected==0 && d.SelectedIDs.Count==0, "Ctrl deselect clears action target");
        d.SelectTask(6); d.Present();
        var readOnly=d.Board.MenuAt(At(d.Board.Cell(6,"title")))!;
        d.Undo(); d.BeginTrial();
        pass(!d.Trial && !readOnly.Items.OfType<MenuItem>().Any(i=>i.Header.ToString()=="删除任务"), "Presentation menu and keyboard prevent edits");
        d.Present();
        var ver = Engine.Send("cellHistory", new O { ["file"] = d.FilePath, ["id"] = 4, ["field"] = "owner" });
        pass(ver.Arr("versions").Count >= 2, "Cell history");
        var data = Engine.Send("home").List("projects").First();
        O membership = new() { ["items"] = new A(data.Copy()), ["section"] = 0 };
        Engine.Send("membership", membership);
        membership["restore"] = true; Engine.Send("membership", membership);
        pass(Engine.Cli("recent").List("projects").Any(p => p.S("file") == data.S("file")), "Recent membership undo");

        var draft = shell.Docs[1]; shell.Select(draft);
        draft.SaveAs(Path.Combine(dir, "正式计划.aproj"), false);
        pass(!draft.Draft && File.Exists(draft.FilePath), "Draft to file");
        draft.BeginEdit(1, "title", "联调 3天 @小陈", "after"); draft.Commit();
        pass(draft.Tasks.Count == 2 && draft.Tasks[1].I("duration") == 3 && draft.Tasks[1].S("owner") == "小陈", "Quick entry");
        var second = new Shell { Left = -15000, Top = -15000, ShowActivated = false, ShowInTaskbar = false, WindowStartupLocation = WindowStartupLocation.Manual };
        second.Show(); second.Select(null);
        var resolved = second.OpenProject(d.FilePath);
        pass(shell.Current == d && resolved == d && second.Docs.Count == 0, "Duplicate open resolves original editor across windows");
        second.New(projectType:"waterfall");
        var previousBytes=File.ReadAllBytes(d.FilePath);
        bool rejected=false;
        try { second.Current!.SaveAs(d.FilePath,true); } catch(IOException) { rejected=true; }
        pass(rejected && File.ReadAllBytes(d.FilePath).SequenceEqual(previousBytes), "Save As cannot overwrite a project open in another window");
        second.Close();
        shell.New(projectType:"waterfall"); var inactive = shell.Current!; shell.Select(d); shell.CloseDoc(inactive);
        pass(shell.Current==d && shell.Docs.Count==2, "Closing background tab retains current project");
        shell.Width = 975; shell.UpdateLayout(); Render("narrow"); shell.Width = 1420; shell.UpdateLayout();
        shell.Select(draft); draft.BeginTrial(); draft.CommitField(2, "duration", "4"); draft.FinishTrial(true);
        pass(draft.Items[2].I("duration") == 4, "Adopt trial");
        draft.Undo(); draft.BeginTrial(); draft.CommitField(2,"duration","5"); draft.FinishTrial(false);
        draft.Undo(true);
        pass(draft.Items[2].I("duration")==4, "Cancelling trial restores earlier redo history");
        shell.Select(d);
        foreach (var name in new[] { "Headset", "Outline", "Review" })
        {
            var input = Path.Combine(BaseDir, "Examples", name + ".aproj"); var source = JsonNode.Parse(File.ReadAllText(input))!.AsObject();
            var saved = Engine.Send("save", new O { ["plan"] = source.Copy(), ["file"] = Path.Combine(dir, name + "-roundtrip.aproj") });
            var read = JsonNode.Parse(File.ReadAllText(saved.S("file")));
            pass(JsonNode.DeepEquals(source, read), "Roundtrip " + name);
        }
        if (args.Contains("--large"))
        {
            foreach (var (size,linked) in new[] { (74,false), (5000,false), (20000,false), (5000,true) })
            {
                var path = Path.Combine(dir, "压力测试-" + (linked?"含依赖-":"") + size + ".aproj");
                var tasks = Enumerable.Range(1, size).Select(id => new { id, title = "任务" + id, owner = "测试", phase = "阶段", duration = 1, progress = id % 2 * 100, links = linked && id>5 && id%5==0 ? new[]{new{id=id-2,type="FS",lag=1},new{id=id-1,type="SS",lag=0}} : [], note = "", parentId = id == 1 ? (int?)null : linked && id>5 && id%5!=1 ? id-(id-1)%5 : 1 });
                File.WriteAllText(path, JsonSerializer.Serialize(new { calendar = new { preset = "CN", weekend = new[] { 0, 6 }, holidays = Array.Empty<string>(), workdays = Array.Empty<string>() }, name = "快速折叠", nextId = size + 1, start = "2026-12-01", tasks, version = 2 }));
                var timer = Stopwatch.StartNew(); shell.Open(path); shell.UpdateLayout(); var l = shell.Current!;
                long load = timer.ElapsedMilliseconds; timer.Restart();
                if(linked)pass(l.Plan.List("tasks").First(t=>t.I("id")==10).Arr("links").Count==2 && l.Items[10].I("parentId")==6,"Linked sample 5000 with two predecessors and three levels");
                long worst=0;var anchorY=l.Board.Cell(1,"title").Y;
                for(int n=0;n<12;n++){
                    long now=timer.ElapsedMilliseconds;l.Board.ToggleChildren(1);shell.UpdateLayout();
                    worst=Math.Max(worst,timer.ElapsedMilliseconds-now);
                    if(Math.Abs(l.Board.Cell(1,"title").Y-anchorY)>1)throw new Exception("Fold anchor moved");
                }
                long fold = timer.ElapsedMilliseconds; timer.Restart();
                l.SelectTask(3, "duration"); l.CommitField(3, "duration", "2"); shell.UpdateLayout(); long edit = timer.ElapsedMilliseconds;
                string PartsOfEdit(long elapsed){
                    var (wait,parse)=Engine.LastTimings;
                    return $" [engine {wait:F1}ms, JSON {parse:F1}ms, UI and save bookkeeping {Math.Max(0,elapsed-wait-parse):F1}ms]";
                }
                pass(l.Tasks.Count == size && l.Items[3].I("duration") == 2, "Large " + size + " open " + load + "ms, fold x12 " + fold + "ms, edit " +edit+"ms"+PartsOfEdit(edit));
                foreach(var key in new[]{"title","owner"}){
                    timer.Restart();l.CommitField(3,key,"改名-"+size);shell.UpdateLayout();
                    pass(l.Items[3].S(key)=="改名-"+size&&l.MatchesDisk(),$"Large {size} {key} {timer.ElapsedMilliseconds}ms, worst fold {worst}ms, anchor drift 0"+PartsOfEdit(timer.ElapsedMilliseconds));
                }
                l.Undo();pass(l.Items[3].S("owner")=="测试"&&l.Items[3].S("title")=="改名-"+size,"Undo text edit preserves prior change");
                if(size>=74){
                    l.BeginEdit(3,"title");shell.UpdateLayout();
                    var cell=((Grid)l.Board.Parent).Children.OfType<Canvas>().Single().Children.OfType<TextBox>().Single();
                    void Send(string name){
                        cell.Text=name;
                        cell.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice,PresentationSource.FromVisual(cell),Environment.TickCount,Key.Enter){RoutedEvent=Keyboard.PreviewKeyDownEvent});
                    }
                    var latency=Stopwatch.StartNew();Send("顺序甲");long firstFeedback=latency.ElapsedMilliseconds;
                    if(size>=1000){Send("顺序乙");if(linked)shell.Select(null);}else{l.BeginEdit(4,"title");shell.UpdateLayout();cell=((Grid)l.Board.Parent).Children.OfType<Canvas>().Single().Children.OfType<TextBox>().Single();Send("顺序乙");}long stalled=0,previousTime=0;
                    var frame=new DispatcherFrame();var pulse=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(15)};
                    pulse.Tick+=(_,_)=>{
                        long now=latency.ElapsedMilliseconds;stalled=Math.Max(stalled,now-previousTime);previousTime=now;
                        if((!l.Waiting&&(!linked||shell.Current==null))||now>20000)frame.Continue=false;
                    };
                    pulse.Start();Dispatcher.PushFrame(frame);pulse.Stop();
                    pass(!l.Waiting&&l.Items[3].S("title")=="顺序甲"&&l.Items[4].S("title")=="顺序乙"&&l.MatchesDisk(),$"Large {size} two Enter edits {latency.ElapsedMilliseconds}ms, first feedback {firstFeedback}ms, longest UI pulse {stalled}ms");
                    if(linked){
                        pass(shell.Current==null,"Switch tabs waits for both pending changes");
                        shell.Select(l);shell.UpdateLayout();
                    }
                    l.Undo();pass(l.Items[3].S("title")=="顺序甲"&&l.Items[4].S("title")!="顺序乙","Undo only last queued edit");
                }
                if(size==20000)CheckCardScroll(shell,l,pass);
                shell.CloseDoc(l);
            }
        }
        shell.New(projectType:"waterfall"); shell.UpdateLayout();
        var entry = shell.Current!;
        TextBox Inline()
        {
            shell.UpdateLayout();
            return ((Grid)entry.Board.Parent).Children.OfType<Canvas>().Single().Children.OfType<TextBox>().Single();
        }
        void KeyPress(Key key, string? text = null)
        {
            var box = Inline();
            if (text != null) box.Text = text;
            var ev = new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(box), Environment.TickCount, key)
                { RoutedEvent = Keyboard.PreviewKeyDownEvent };
            box.RaiseEvent(ev); shell.UpdateLayout();
            if (!ev.Handled) throw new Exception("Unprocessed key " + key);
        }
        double EditorTop() => Inline().TranslatePoint(new Point(), entry.Board).Y;
        var blankMenu=entry.Board.MenuAt(At(entry.Board.Cell(0,"title")))!;
        pass(!entry.Typing && entry.Tasks.Count==0, "Right click on new row does not open editor");
        Choose(blankMenu,"新增任务");
        Inline().Text = "临时输入";
        pass(File.Exists(entry.Recovery), "Unsubmitted entry has recovery record");
        Inline().Text = "";
        pass(!File.Exists(entry.Recovery), "Clearing new entry discards blank recovery");
        KeyPress(Key.Enter, "设计评审");
        KeyPress(Key.Enter, "样品制作");
        KeyPress(Key.Enter, "交付验收");
        Render("continuous");
        string[] names = ["设计评审", "样品制作", "交付验收"];
        pass(entry.Tasks.Select(t => t.S("title")).SequenceEqual(names)
            && JsonNode.Parse(File.ReadAllText(entry.FilePath))!.List("tasks").Select(t => t.S("title")).SequenceEqual(names), "Enter saves three names in order");
        var lastCell = entry.Board.Cell(entry.Selected, "title");
        File.AppendAllText(log, $"Editor top {EditorTop()}, last task bounds {lastCell.Top}..{lastCell.Bottom}\n");
        pass(Inline().Text == "" && EditorTop() >= lastCell.Bottom - 0.5, "Next input stays below saved title");
        KeyPress(Key.Escape);
        pass(!entry.Typing && entry.Tasks.Count == 3, "Esc ends entry without adding blank task");
        bool FitsBetween(int before, int after)
        {
            var top = EditorTop();
            return top >= entry.Board.Cell(before, "title").Bottom - .75
                && top + Inline().ActualHeight <= entry.Board.Cell(after, "title").Top + .75;
        }
        entry.SelectTask(2); entry.StartInsert("before");
        pass(FitsBetween(1, 2), "Insert above leaves adjacent names visible");
        KeyPress(Key.Enter, "准备物料");
        pass(entry.Tasks[1].S("title") == "准备物料" && FitsBetween(4, 2), "Enter in the middle opens a spare row");
        KeyPress(Key.Enter, "物料到货");
        KeyPress(Key.Enter);
        pass(!entry.Typing && entry.Tasks.Count == 5 && entry.Tasks[2].S("title") == "物料到货" && entry.Tasks[3].S("title") == "样品制作", "Empty Enter removes only the spare row");
        entry.SelectTask(2); entry.StartInsert("parent");
        KeyPress(Key.Enter, "首件检查");
        pass(entry.Items[6].I("parentId") == 2 && FitsBetween(6, 3), "Child entry keeps correct parent and row");
        KeyPress(Key.Escape);
        var parentCell=entry.Board.Cell(2,"title");
        var parentMenu=entry.Board.MenuAt(new Point(parentCell.Left+8,parentCell.Top+10))!;
        pass(entry.Folded.Count==0 && entry.Selected==2 && !entry.Typing, "Right click on parent arrow leaves subtree expanded");
        Choose(parentMenu,"下方插入");
        pass(FitsBetween(6, 3), "Insert after a parent clears the whole subtree");
        KeyPress(Key.Escape);
        entry.BeginEdit(3, "title");
        KeyPress(Key.Enter, "正式验收");
        pass(!entry.Typing && entry.Items[3].S("title") == "正式验收", "Rename and Enter preserves edited title");
        entry.BeginTrial();
        entry.Folded.Add(2); entry.Board.Recalc(); entry.SelectTask(2,"owner");
        string originalChild=entry.Items[6].S("owner");
        string originalParent=entry.Items[2].S("owner");
        entry.PasteText("甲\n乙");
        pass(entry.Items[2].S("owner")==originalParent && entry.Items[3].S("owner")=="" && entry.Items[6].S("owner")==originalChild, "Paste cannot edit a folded phase or spill onto the next task");
        entry.SelectTask(5,"owner");entry.PasteText("甲\n乙");
        pass(entry.Items[5].S("owner")=="甲" && entry.Items[3].S("owner")=="乙" && entry.Items[2].S("owner")==originalParent && entry.Items[6].S("owner")==originalChild,
            "Paste from a real task skips the phase row and its folded child");
        entry.Board.ExpandAll();
        entry.Query="#6"; entry.Board.Recalc(); entry.SelectTask(6,"owner");
        string previous=entry.Plan.ToJsonString();
        bool stopped=false;
        try { entry.PasteText("超出\n范围"); } catch(InvalidOperationException) { stopped=true; }
        pass(stopped && entry.Plan.ToJsonString()==previous, "Filtered paste overflow is atomic");
        entry.Query=""; entry.Board.Recalc();
        entry.SelectTask(1,"owner"); entry.SelectTask(3,"owner",toggle:true);
        entry.PasteText("项目组\n验收组");
        pass(entry.Items[1].S("owner")=="项目组" && entry.Items[3].S("owner")=="验收组" && entry.Items[2].S("owner")==originalParent, "Noncontiguous paste updates only selected tasks");
        entry.FinishTrial(false);
        pass(entry.Items[1].S("owner")=="" && entry.Items[3].S("owner")=="", "Discard restores original owners");
        entry.Board.ZoomBy(1.5); shell.UpdateLayout();
        pass(Math.Abs(entry.Board.Pan)<.01,"Zoom in fit mode retains visible dates");
        entry.StartInsert();
        for (int k = 1; k <= 22; k++) KeyPress(Key.Enter, "后续任务" + k);
        pass(entry.Board.Y > 0 && EditorTop() >= entry.Board.Cell(entry.Selected, "title").Bottom - 1
            && EditorTop() + Inline().ActualHeight <= entry.Board.ActualHeight + 1, "Scrolled entry at 150 percent keeps input on screen");
        Render("continuous-scroll");
        KeyPress(Key.Escape);
        var savedNames = entry.Tasks.Select(t => t.S("title")).ToArray();
        entry.Query="#3"; entry.ShowSearch=true; entry.Board.Recalc();
        string pathToReopen = entry.FilePath;
        shell.CloseDoc(entry); shell.Open(pathToReopen);
        pass(shell.Current!.Tasks.Select(t => t.S("title")).SequenceEqual(savedNames), "All task names survive reopening");
        pass(shell.Current!.ShowSearch && shell.Current.Query=="#3" && shell.Current.Board.VisibleIds().SequenceEqual([3]), "Reopened filtered project exposes its search field");
        string gestureFile=Path.Combine(dir,"任务分级.aproj");
        var gestures=Enumerable.Range(1,50).Select(id=>new {id,title="工序 "+id,duration=1,progress=0,owner="",phase="",note="",links=Array.Empty<int>()});
        File.WriteAllText(gestureFile,JsonSerializer.Serialize(new {name="分级与多选测试",start="2026-12-07",nextId=51,version=2,tasks=gestures,calendar=new {preset="CN",weekend=new[]{0,6},holidays=Array.Empty<string>(),workdays=Array.Empty<string>()}}));
        shell.Open(gestureFile); shell.UpdateLayout();
        var project=shell.Current!;
        var board=project.Board;
        int Parent(int id) => project.Items[id].I("parentId");
        project.SelectTask(2); project.SelectTask(4,"title",extend:true);
        var motion=new Board.Block(project);
        var pt=At(board.Cell(3,"title")); bool crossed=false; int over=0; long entered=0;
        Board.RowDrop? Target(Point point,long time=0) => board.RowDestination(motion,point,pt,0,time,ref crossed,ref over,ref entered,out _,out _);
        pass(Target(pt+new Vector(15,1))==null && !crossed,"Short pointer wobble leaves order unchanged");
        pass(motion.Relative("outdent")==null && motion.Blocked("outdent").Contains("已在最上层"),"A root explains why it cannot move left");
        var right=Target(pt+new Vector(60,2))!;
        pass(right.Hint.Contains("→ 降一级") && right.Hint.Contains("转为阶段"),"Indent preview describes the new phase before committing");
        pass(right is { Field:"parent",Target:1 } && Parent(2)==0,"Horizontal preview does not write task changes");
        project.ApplyMove(motion,right);
        pass(Parent(2)==1 && Parent(3)==1 && Parent(4)==1 && project.SelectedIDs.SetEquals([2,3,4]),"Indent three tasks and retain selection");
        Render("indent-three");
        var moved=new Board.Block(project);
        bool side=false;int hovered=0;long dwell=0;
        var left=board.RowDestination(moved,new Point(-14,pt.Y),new Point(10,pt.Y),board.Y,0,ref side,ref hovered,ref dwell,out _,out _);
        pass(left!=null && left.Hint.Contains("← 升一级") && left.Hint.Contains("恢复为普通任务"),"Moving the last children 14 DIPs off the left edge previews restoring their parent");
        project.ApplyMove(moved,left!);
        pass(Parent(2)==0 && Parent(3)==0 && Parent(4)==0 && project.SelectedIDs.Count==3,"Outdent the same three rows");
        project.Undo(); pass(Parent(2)==1 && Parent(4)==1,"One undo restores the whole subtree");
        project.Undo(true); pass(Parent(2)==0 && Parent(4)==0,"One redo reapplies the whole move");
        motion=new Board.Block(project);
        var to=At(board.Cell(7,"title"));
        pass(Target(to,100)==null && Target(to,419)==null,"Hover shorter than 320 ms does not adopt tasks");
        var inside=Target(to,420)!;
        pass(inside is { Field:"parent",Target:7 } && Target(pt+new Vector(80,0),421)==null,"Dwell accepts a parent and crossing rows locks vertical mode");
        project.ApplyMove(motion,inside);
        pass(Parent(2)==7 && Parent(3)==7 && Parent(4)==7,"Drop under another task as children");
        project.SelectTask(7);
        motion=new Board.Block(project);
        pass(motion.Members.SetEquals([2,3,4,7]) && Target(At(board.Cell(2,"title")),1000)==null,"Cannot drop a parent on its descendant");
        project.Folded.Add(7);board.Recalc();project.Move("indent");
        pass(Parent(7)==6 && Parent(4)==7 && project.Items[3].I("depth")==2 && !board.VisibleIds().Contains(2),"Move folded subtree without flattening children");
        project.Move("outdent");board.ExpandAll();
        project.SelectTask(2); project.SelectTask(4,"title",extend:true);
        var indices=project.Tasks.Select(t=>t.I("id")).ToArray();
        project.Filter="未开始";board.Recalc();project.Move("outdent");
        pass(Parent(2)==7 && project.Tasks.Select(t=>t.I("id")).SequenceEqual(indices),"State filter blocks structural move");
        project.Filter=""; board.Recalc();
        project.Move("outdent");project.SelectTask(2);project.SelectTask(4,"title",toggle:true);
        project.Move("indent");
        pass(project.SelectedIDs.SetEquals([2,4]) && Parent(2)==7 && Parent(3)==0 && Parent(4)==7,"Noncontiguous siblings preserve the unselected row");
        shell.CloseDoc(project);shell.Open(gestureFile);shell.UpdateLayout();
        project=shell.Current!;board=project.Board;
        pass(project.SelectedIDs.SetEquals([2,4]) && Parent(2)==7 && Parent(4)==7,"Reopen restores selected fixed IDs and parent IDs");
        pass(project.Tasks.Select(t=>t.I("id")).Order().SequenceEqual(Enumerable.Range(1,50)),"All 50 stable task IDs retained");
        project.SelectTask(1);
        var previousPlan=project.Plan.ToJsonString();project.Move("indent");project.Move("outdent");
        pass(previousPlan==project.Plan.ToJsonString(),"First root cannot be indented or outdented");
        shell.CloseDoc(project);
        var blocked = Engine.Send("load", new O { ["file"] = sample });
        Engine.Cli("update", sample, "6", "--owner", "外部");
        var clash = Engine.Send("save", new O { ["file"] = sample, ["token"] = blocked.S("token"), ["revision"] = blocked.S("revision"), ["edits"] = new A(Edit("update", 6, "owner", "本机")) });
        pass(clash.S("code") == "conflict" && Engine.Cli("get", sample, "6").ToJsonString().Contains("owner"), "Conflicting concurrent edits are blocked");
        var ephemeral = Path.Combine(dir, "临时.aproj"); File.Copy(sample, ephemeral, true);
        var opened = Engine.Send("load", new O { ["file"] = ephemeral }); File.Delete(ephemeral);
        var rescued = Engine.Send("save", new O { ["file"] = ephemeral, ["token"] = opened.S("token"), ["revision"] = opened.S("revision"), ["edits"] = new A(Edit("update", 6, "owner", "保留")) });
        pass(rescued.B("rescued") && rescued.B("draft") && !File.Exists(ephemeral), "Rescue externally removed file");
        UpdateChecks(shell,dir,pass,Render);
        if(args.Contains("--motion") && SystemParameters.ClientAreaAnimation){
            string follow=Path.Combine(dir,"连续跟随.aproj");
            File.Copy(Path.Combine(BaseDir,"Examples","Review.aproj"),follow,true);
            shell.Open(follow); shell.UpdateLayout();
            var live=shell.Current!;
            live.MeasureFollow(dir,pass);
            shell.CloseDoc(live);
        }
        IssueChecks(shell,dir,pass,Render);
        RollupChecks(shell,dir,pass,Render);
        AlignmentChecks(shell,dir,pass,Capture);
        KanbanChecks(shell,dir,pass,Capture);
        shell.Close(); return 0;
    }
}
