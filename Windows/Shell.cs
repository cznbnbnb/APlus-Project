using Microsoft.Win32;
using System.Windows.Shell;
using System.Windows.Controls.Primitives;
namespace APlus;

sealed partial class Shell : Window
{
    internal readonly List<Editor> Docs = [];
    public Editor? Current;
    internal static string ForegroundFile = "";

    // Checking the selected document after layout skips hidden tabs during
    // session restore. Opening a dialog does not start a new application visit.
    void CheckForeground()
    {
        if (!IsActive || closing) return;
        Run(RefreshPreferences);
        if (Current == null) {
            ForegroundFile = "";
            if (Keyboard.FocusedElement is not TextBox && HomeStamp != homeStamp) Run(HomePage);
            return;
        }
        if (!Current.IsLoaded) return;
        bool entering = ForegroundFile != Current.FilePath;
        if (entering) Current.CheckBackground();
        Current.RefreshViewsIfChanged();
        Current.RefreshDisk();
        if (!entering || Current.Typing || Current.Trial || Current.Waiting) return;
        ForegroundFile = Current.FilePath;
        if (ForegroundFile == "" || !File.Exists(ForegroundFile)) return;
        try {
            var result = Engine.Send("visit",new O{["file"]=ForegroundFile,["revision"]=Current.Revision});
            if (!result.B("recorded")) ForegroundFile = "";
        } catch (Exception error) { Current.Status("未能记录回放起点 · "+error.Message); }
    }
    DockPanel frame = new(); Border host = new(); StackPanel tabs = Row();
    string session = Path.Combine(Home, "Windows", "session.json");
    DispatcherTimer poll = new() { Interval = TimeSpan.FromMilliseconds(1150) };
    int section;
    string homeQuery="";
    double homeOffset;
    HashSet<string> homeFiles=new(StringComparer.OrdinalIgnoreCase);
    bool closing;
    bool narrow;
    static List<O> savedWindows = [];
    O? removed;
    public Shell()
    {
        Title = "APlus Project"; Width = Math.Min(1460, SystemParameters.WorkArea.Width * .95); Height = Math.Min(920, SystemParameters.WorkArea.Height * .92);
        MinWidth = 900; MinHeight = 535; WindowStartupLocation = WindowStartupLocation.CenterScreen; FontFamily = Face; WindowStyle = WindowStyle.None;
        WindowChrome.SetWindowChrome(this, new WindowChrome { CaptionHeight = 0, CornerRadius = new(5), GlassFrameThickness = new(0), ResizeBorderThickness = new(5), UseAeroCaptionButtons = false });
        TextOptions.SetTextFormattingMode(this, TextFormattingMode.Display); UseLayoutRounding = true;
        AllowDrop = true; Drop += Dropped; DragOver += (_, e) => { if (e.Data.GetDataPresent(DataFormats.FileDrop)||e.Data.GetDataPresent(Editor.PackageType)) { e.Effects = DragDropEffects.Copy; e.Handled = true; } };
        PreviewKeyDown += Keys;
        PreviewMouseDown+=(_,_)=>Current?.DismissFinder();
        SizeChanged += (_, _) => { if(frame.Children.Count>0 && Keyboard.FocusedElement is not ActionButton)RedrawTabs();bool now = ActualWidth < 1330; if (narrow != now) { narrow = now; if (Current?.Typing == false) Current?.Chrome();else if(Current!=null)Current.DeferredChrome=true; } };
        StateChanged += (_, _) => frame.Margin = WindowState == WindowState.Maximized ? new(7) : new(0);
        Activated += (_,_) => Dispatcher.BeginInvoke(CheckForeground,DispatcherPriority.Loaded);
        Deactivated += (_,_) => Current?.StopFollowing();
        poll.Tick += (_, _) => { Current?.Board.CheckDay();Current?.CheckCardDay(DateTime.Today);CheckForeground();
            foreach(var doc in Docs) if(doc!=Current || !IsActive) doc.CheckBackground(); }; poll.Start();
        Closing += (_, e) =>
        {
            if (closing) return;
            if(Docs.FirstOrDefault(d=>d.Waiting) is {} busy){busy.AfterSave=Close;e.Cancel=true;return;}
            if (!SoftwareUpdate.Installing)
                foreach (var doc in Docs.ToArray()) if (!doc.CheckClose()) { e.Cancel = true; return; }
            closing = true; Persist();
            foreach (var doc in Docs) doc.Release();
            poll.Stop();
        };
    }
    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        // WPF only raises MouseWheel for the vertical axis.
        if (PresentationSource.FromVisual(this) is System.Windows.Interop.HwndSource source)
            source.AddHook(HorizontalWheelMessage);
    }
    IntPtr HorizontalWheelMessage(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        const int WM_MOUSEHWHEEL = 0x020E;
        if (msg == WM_MOUSEHWHEEL && Current?.Board is { IsVisible:true } board)
        {
            long xy=lParam.ToInt64();
            var p=board.PointFromScreen(new Point((short)xy,(short)(xy>>16)));
            if (new Rect(board.RenderSize).Contains(p))
            {
                handled=true;
                int delta=(short)(wParam.ToInt64()>>16);
                Dispatcher.BeginInvoke(() => { if (Current?.Board==board) board.HorizontalWheel(p,delta); });
            }
        }
        return IntPtr.Zero;
    }
    public void Startup(string[] args)
    {
        var settingsFolder = Directory.CreateDirectory(Path.Combine(Home, "Windows"));
        Select(null);
        if (args.Length == 0 && Settings.B("resume") && File.Exists(session))
            Run(() =>
            {
                var saved = JsonNode.Parse(File.ReadAllText(session))!.AsArray();
                if (saved.FirstOrDefault() is JsonValue) { foreach (var file in saved) if (File.Exists(file!.ToString())) Open(file.ToString()); return; }
                foreach (var group in saved.OfType<O>())
                {
                    var files = group.Arr("files").Select(path => path!.ToString()).Where(File.Exists).ToArray();
                    if (files.Length == 0) continue;
                    var win = Docs.Count == 0 ? this : new Shell();
                    if (win != this) { win.Show(); win.Select(null); }
                    foreach (var path in files) Run(() => win.Open(path));
                    win.Select(win.Docs.FirstOrDefault(d => d.FilePath == group.S("active")) ?? win.Docs.FirstOrDefault());
                }
            });
        foreach (var path in args.Where(File.Exists)) Run(() => Open(path));
        foreach (var recovery in Directory.GetFiles(settingsFolder.FullName, "recover-*.json"))
        {
            Run(() =>
            {
                var x = JsonNode.Parse(File.ReadAllText(recovery))!.AsObject();
                if (Process.GetProcessesByName("APlus Project").Any(p => p.Id == x.I("pid"))) return;
                if (Confirm("发现上次退出前未提交的输入。恢复编辑？\n" + x.S("file")))
                {
                    if (File.Exists(x.S("file")))
                    {
                        var target = OpenProject(x.S("file"));
                        if (target.Items.ContainsKey(x.I("id")) || x.I("id") == 0) target.BeginEdit(x.I("id"), x.S("field"), x.S("value"), x.S("insert"));
                        else Info("原行已移除，已找回未提交内容", x.S("value"));
                    }
                    else { New(); Current?.BeginEdit(0, "title", x.S("value"), "append"); }
                }
                File.Delete(recovery);
            });
        }
    }
    void Persist()
    {
        if (Docs.Count > 0) savedWindows.Add(new O { ["active"] = Current?.FilePath, ["files"] = JsonSerializer.SerializeToNode(Docs.Select(d => d.FilePath).Where(File.Exists).Distinct()) });
        if (!Application.Current.Windows.OfType<Shell>().Any(win => win != this && !win.closing)) Atomic(session, JsonSerializer.Serialize(savedWindows));
    }
    public void New(bool sample = false,string? projectType = null)
    {
        if(!sample && projectType==null){
            if(PickProject() is not {} choice)return;
            (projectType,sample)=choice;
        }
        if(Current?.Commit()==false)return;
        Attach(new Editor(this,Engine.Send(sample?"demo":"new",new O{["projectType"]=projectType??"waterfall"})));
    }
    public void Attach(Editor d)
    {
        d.Shell = this; Docs.Add(d); Select(d);
    }
    public void Open(string path)
    {
        path = Path.GetFullPath(path);
        if (Path.GetExtension(path).ToLowerInvariant() is not (".aproj" or ".planline")) { Import(path); return; }
        OpenProject(path);
    }
    internal Editor OpenProject(string path)
    {
        path = Path.GetFullPath(path);
        foreach (var win in Application.Current.Windows.OfType<Shell>())
        {
            var found = win.Docs.FirstOrDefault(d => string.Equals(d.FilePath, path, StringComparison.OrdinalIgnoreCase));
            if (found != null)
            {
                win.Select(found);
                if (win.WindowState == WindowState.Minimized) win.WindowState = WindowState.Normal;
                win.Activate(); return found;
            }
        }
        var doc = new Editor(this, Engine.Send("load", new O { ["file"] = path })); Attach(doc); return doc;
    }
    public void Browse()
    {
        var f = new OpenFileDialog { Filter = "项目文件|*.aproj;*.planline|所有支持格式|*.aproj;*.planline;*.xlsx;*.csv;*.tsv;*.xml;*.txt", Multiselect = true };
        if (f.ShowDialog(this) == true) foreach (var p in f.FileNames) Run(() => Open(p));
    }
    public void CloseDoc(Editor doc)
    {
        int i = Docs.IndexOf(doc);
        if(doc.Waiting){doc.AfterSave=()=>CloseDoc(doc);return;}
        if (i < 0 || !doc.CheckClose()) return;
        Docs.RemoveAt(i); doc.Release();
        if (Current == doc) Select(Docs.Count == 0 ? null : Docs[Math.Min(i, Docs.Count - 1)]);
        else RedrawTabs();
    }
    public void Select(Editor? doc)
    {
        if(Current?.Waiting==true&&Current!=doc){Current.AfterSave=()=>Select(doc);return;}
        if(Current!=doc&&Current?.KeepCardEdit()==true)return;
        if (Current != null && Current != doc && !Current.Commit()) return;
        if(Current!=doc){Current?.LeaveWorkspace();Current?.DismissFinder();Current?.StopFollowing();}
        Current = doc; Title = (doc?.Title is string s ? s + "  ·  " : "") + "APlus Project";
        Background = Paper; Foreground = Ink;
        if (Content == null)
        {
            Content = frame; frame.Add(new Border(), Dock.Top); frame.Add(host);
        }
        RedrawTabs();
        Dispatcher.BeginInvoke(CheckForeground,DispatcherPriority.Loaded);
        if (doc == null) HomePage();
        else { updateSlot = null; host.Child = doc; doc.Chrome(); doc.FocusContent(); doc.Board.InvalidateVisual(); Dispatcher.BeginInvoke(() => { if (Current == doc && !doc.Typing) doc.FocusContent(); }); }
    }
    public void Theme()=>Appearance(Dark?"light":"dark");
    void Appearance(string mode)
    {
        if (Current?.Commit() == false) return;
        UpdatePreference("appearance",mode);
        foreach (var win in Application.Current.Windows.OfType<Shell>().ToArray()) win.Select(win.Current);
    }
    internal Border AppearanceButton()
    {
        var b=Btn("",Theme,Dark?"\uE706":"\uE708",0,"切换外观，右键选择跟随系统");
        var options=new[]{("system","跟随系统"),("light","浅色"),("dark","深色")};
        b.ContextMenu=Menu(options.Select(o=>((Settings.S("appearance","system")==o.Item1?"✓   ":"      ")+o.Item2,(Action)(()=>Appearance(o.Item1)))).ToArray());
        return b;
    }
    internal static int TabIndexAfterRemoval(int from,int slot)=>slot>from?slot-1:slot;
    void Transfer(Editor doc, Shell dest, int index = -1)
    {
        if (!doc.Commit()) return;
        var src=doc.Shell;
        if(src==dest&&index>=0){
            index=TabIndexAfterRemoval(Docs.IndexOf(doc),index);
            if(index==Docs.IndexOf(doc))return;
        }
        src.Docs.Remove(doc);
        if (src != dest)
        {
            if (src.Current == doc) src.Select(src.Docs.LastOrDefault());
            else src.RedrawTabs();
        }
        doc.Shell = dest; dest.Docs.Insert(index < 0 ? dest.Docs.Count : Math.Min(index, dest.Docs.Count), doc);
        dest.Select(doc); if(!Checks.Running)dest.Activate();
    }
    internal void Detach(Editor doc)
    {
        if (!doc.Commit()) return;
        var other = new Shell();
        if(Checks.Running){other.WindowStartupLocation=WindowStartupLocation.Manual;other.Left=other.Top=-15000;other.ShowInTaskbar=other.ShowActivated=false;}
        other.Show();Transfer(doc,other);
    }
    void MergeWindows()
    {
        foreach (var other in Application.Current.Windows.OfType<Shell>().Where(s => s != this).ToArray())
        {
            foreach (var editor in other.Docs.ToArray()) Transfer(editor, this);
            if (other.Docs.Count == 0) other.Close();
        }
    }
    void Dropped(object sender, DragEventArgs e)
    {
        if(Current!=null && e.Data.GetData(Editor.PackageType) is string group){
            Run(()=>Current.Reuse(JsonNode.Parse(group)!.AsObject(),Current.ShowingKanban?0:Current.Board.RowUnder(e.GetPosition(Current.Board))));
            e.Handled=true;return;
        }
        if (e.Data.GetData(DataFormats.FileDrop) is string[] files) foreach (string file in files) Run(() => Open(file));
        if (e.Data.GetData(typeof(Editor)) is Editor doc && e.GetPosition(this).Y < 52)
        {
            var target = tabs.Children.OfType<Border>().FirstOrDefault(b => b.Tag is Editor && e.GetPosition(b).X < b.ActualWidth * .5);
            Transfer(doc, this, target?.Tag is Editor d ? Docs.IndexOf(d) : -1); e.Effects = DragDropEffects.Move;
        }
    }
    public void RedrawTabs()
    {
        if (frame.Children.Count == 0) return;
        var strip = new DockPanel { Height = 39, Background = C(0xe9eff8, 0x14171d), LastChildFill = true };
        strip.MouseLeftButtonDown += (_, e) => { if (e.ClickCount == 2) Maximize(); else if (e.LeftButton == MouseButtonState.Pressed) DragMove(); };
        var controls = strip.Add(Row(), Dock.Right);
        controls.Add(Btn("", () => WindowState = WindowState.Minimized, "\uE921", 0, "最小化"));
        controls.Add(Btn("", Maximize, WindowState == WindowState.Maximized ? "\uE923" : "\uE922", 0, "最大化或还原"));
        controls.Add(Btn("", Close, "\uE8BB", 0, "关闭窗口"));
        var tools=Row();
        var wrap=strip.Add(Row());
        var max=Math.Max(300,ActualWidth-262);
        tools.Add(Btn("", () => New(), "\uE710", 0, "新建瀑布计划或敏捷看板   Ctrl+N"));
        var overflow=tools.Add(Btn("", () => Pop(Docs.Select(d => (d.Title+"   "+d.FilePath, (Action)(() => Select(d)))).Append(("合并所有项目窗口", MergeWindows)).ToArray()), "\uE70D", 0, "所有标签"));
        tabs = Row(); var sc = wrap.Add(new ScrollViewer { MaxWidth=max,Content = tabs, HorizontalAlignment = HorizontalAlignment.Left, HorizontalScrollBarVisibility = ScrollBarVisibility.Hidden, VerticalScrollBarVisibility = ScrollBarVisibility.Disabled });
        sc.PreviewMouseWheel += (_, e) => sc.ScrollToHorizontalOffset(sc.HorizontalOffset - e.Delta);
        void Tab(Editor? doc)
        {
            bool on = doc == Current;
            var item = tabs.Add(new Border { Tag = doc, Height = 35, CornerRadius = new CornerRadius(8, 8, 0, 0), Margin = new(4, 4, 0, 0), Background = on ? Paper : Brushes.Transparent, Padding = new(12, 0, 4, 0), MaxWidth = 240, ToolTip = doc?.FilePath });
            var r = new DockPanel(); item.Child = r;
            var glyph = r.Add(Text(doc == null ? "\uE80F" : doc.Draft || doc.FilePath == "" ? "\uE70F" : "\uE9D2", 14, doc == null ? Sub : doc.Draft || doc.FilePath == "" ? Orange : Blue));
            glyph.FontFamily = Symbols; glyph.Margin = new(0, 0, 8, 0);
            if (doc != null) { var close = r.Add(Btn("", () => CloseDoc(doc), "\uE8BB", 0, "关闭标签"), Dock.Right); close.Padding = new(6, 0, 6, 0); close.Height = 24;
                if(!on){close.Opacity=0;item.MouseEnter+=(_,_)=>close.Opacity=1;item.MouseLeave+=(_,_)=>close.Opacity=0;close.GotKeyboardFocus+=(_,_)=>close.Opacity=1;}
                item.ToolTip=doc.Title+"\n"+doc.FilePath;item.MaxWidth=Math.Clamp(max/Math.Max(1,Docs.Count),126,240); }
            if(doc?.Unread==true)r.Add(Text("●  ",10,Blue));
            r.Add(Text(doc?.Title ?? "最近项目", 13, on ? Ink : Sub, on)).Margin = new(0, 0, 10, 0);
            if (on) item.Loaded += (_, _) => item.BringIntoView();
            Point? down = null; bool cancel = false;
            item.MouseLeftButtonDown += (_, e) => { e.Handled = true; down = e.GetPosition(this); item.CaptureMouse(); };
            item.MouseLeftButtonUp += (_, e) => { item.ReleaseMouseCapture(); if (down != null) Select(doc); down = null; e.Handled = true; };
            item.QueryContinueDrag += (_, e) => { if (e.EscapePressed) cancel = true; };
            item.MouseMove += (_, e) =>
            {
                if (doc == null || down == null || e.LeftButton != MouseButtonState.Pressed || (e.GetPosition(this) - down.Value).Length < 7) return;
                down = null; cancel = false; item.ReleaseMouseCapture();
                if (DragDrop.DoDragDrop(item, new DataObject(typeof(Editor), doc), DragDropEffects.Move) == DragDropEffects.None && !cancel) Detach(doc);
            };
            if (doc != null) item.ContextMenu = Menu(("在独立窗口打开", () => Detach(doc)), ("合并所有项目窗口", MergeWindows), ("关闭标签", () => CloseDoc(doc)));
        }
        Tab(null); foreach (var d in Docs) Tab(d);
        tabs.Measure(new Size(double.PositiveInfinity,39));
        overflow.Visibility=tabs.DesiredSize.Width>max?Visibility.Visible:Visibility.Collapsed;
        tools.Children[0].SetValue(ContextMenuProperty,Menu(("合并所有项目窗口",MergeWindows)));
        wrap.Children.Add(tools);
        Border? marker=null;
        void Clear(){if(marker!=null){marker.BorderThickness=new(0);marker=null;}}
        strip.DragLeave+=(_,_)=>Clear();strip.PreviewDrop+=(_,_)=>Clear();
        strip.DragOver+=(_,e)=>{
            if(!e.Data.GetDataPresent(typeof(Editor)))return;
            Clear();var rows=tabs.Children.OfType<Border>().Where(b=>b.Tag is Editor).ToArray();
            var before=rows.FirstOrDefault(b=>e.GetPosition(b).X<b.ActualWidth*.5);
            marker=before??rows.LastOrDefault();
            if(marker!=null){marker.BorderBrush=Blue;marker.BorderThickness=before!=null?new(2,0,0,0):new(0,0,2,0);}
            e.Effects=DragDropEffects.Move;e.Handled=true;
        };
        ((Border)frame.Children[0]).Child = strip;
    }
    void Maximize() => WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized;
    void Keys(object sender, KeyEventArgs e)
    {
        if(e.Key==Key.Escape&&Current?.CancelViewGesture()==true){e.Handled=true;return;}
        var key = e.Key == Key.System ? e.SystemKey : e.Key;
        bool ctrl = Keyboard.Modifiers.HasFlag(ModifierKeys.Control), shift = Keyboard.Modifiers.HasFlag(ModifierKeys.Shift), alt = Keyboard.Modifiers.HasFlag(ModifierKeys.Alt);
        if(Current?.EditingCard==true){
            if(ctrl&&!alt&&key==Key.S){e.Handled=true;if(!e.IsRepeat)Run(Current.SaveCardInput);}
            return;
        }
        if(Current?.Waiting==true){
            if(ctrl&&key==Key.W){CloseDoc(Current);e.Handled=true;}
            else if(ctrl&&key==Key.Tab){Select(Docs[(Docs.IndexOf(Current)+(shift?-1:1)+Docs.Count)%Docs.Count]);e.Handled=true;}
            return;
        }
        if(ctrl && !alt && !shift && key is Key.N or Key.T){
            e.Handled=true;if(!e.IsRepeat)Run(()=>New());return;
        }
        if(Keyboard.FocusedElement is ActionButton){
            if(e.Key==Key.Escape){Current?.FocusContent();e.Handled=true;return;}
            bool cardEdit=Current?.ShowingKanban==true&&key is Key.Tab or Key.F2;
            if(!cardEdit&&(Keyboard.Modifiers==ModifierKeys.None||e.Key==Key.Tab))return;
        }
        if(Keyboard.FocusedElement is TextBox && Current?.Typing!=true)return;
        if (Current == null && ctrl && key == Key.Z && removed != null && Keyboard.FocusedElement is not TextBox) { removed["restore"] = true; Engine.Send("membership", removed); removed = null; HomePage(); e.Handled = true; return; }
        if(Current?.RouteFinder(key,ctrl,shift)==true){e.Handled=true;return;}
        if (Current?.Typing == true && !(ctrl && key is Key.S or Key.W or Key.Tab)) return;
        Action? cmd = (ctrl, key) switch
        {
            (true, Key.N) when shift => () => { var w = new Shell(); w.Show(); w.Select(null); }
            ,
            (true, Key.O) => Browse,
            (true, Key.I) when alt => () => Import(),
            (true, Key.W) when Current != null => () => CloseDoc(Current),
            (true, Key.Tab) when Docs.Count > 0 => () => Select(Docs[(Docs.IndexOf(Current!) + (shift ? -1 : 1) + Docs.Count) % Docs.Count]),
            (true, Key.D0) when shift => () => Select(null),
            (true, Key.K) => Finder,
            _ => null
        };
        if (cmd != null) { e.Handled = true; Run(cmd); }
        else if (Current != null) Run(() => e.Handled = Current.KeyPress(key, ctrl, shift, alt));
    }
    public void Finder()
    {
        List<(string, Action)> commands = [("新建项目 · 瀑布计划或敏捷看板    Ctrl+N", () => New()), ("打开项目    Ctrl+O", Browse), ("从文件导入计划", () => Import()), ("最近项目", () => Select(null)), ("切换深浅外观", Theme), ("外观跟随系统",()=>Appearance("system")), ("管理飞书账号", Account), ("安装或检查 Agent 工具", Agent), ("合并所有项目窗口", MergeWindows), ("从 Mac 项目库备份迁移", Migrate)];
        commands.Add(("帮助 › 使用帮助与快捷键", () => Help.Show()));
        commands.Add(("帮助 › AI 协作入门", () => Help.Show(true)));
        commands.Add(("帮助 › 问题反馈与提交记录", Help.Feedback));
        commands.Add(("帮助 › Windows 完整使用说明", () => Info("Windows 使用说明", File.ReadAllText(Path.Combine(BaseDir, "Windows使用说明.md")))));
        commands.Add((SoftwareUpdate.Title=="检查更新" ? "应用 › 检查更新…" : "应用 › 检查更新 · "+SoftwareUpdate.Title, SoftwareUpdate.Perform));
        if(Current is {} d){
            commands.AddRange(d.AnalysisCommands());
            var paths=new Dictionary<string,string>{
                ["项目设置与平移"]="项目 › 项目设置与平移",["任务详情与承诺日"]="任务 › 详情与承诺日",["新建子任务"]="插入 › 添加子任务",
                ["隐藏已完成"]="筛选 › 隐藏已完成    Ctrl+4",["查找任务"]="编辑 › 查找任务    Ctrl+F",["列与排版"]="表格 › 列与排版",
                ["标注"]="甘特 › 标注",["导出 Excel"]="导出 › Excel 工作簿",["导出 PDF"]="导出 › PDF 项目计划",
                ["演示模式"]="项目 › 演示模式",["另存副本"]="项目 › 另存副本    Ctrl+Shift+S",["回填 Excel"]="项目 › 回填 Excel",
                ["追加导入"]="项目 › 追加导入",["保存交付版"]="项目 › 保存交付版",["向下填充 Ctrl+D"]="任务 › 向下填充    Ctrl+D",
                ["项目字段与状态"]="列 › 项目字段与状态",["任务模板"]="任务 › 复用任务和模板",["编辑前置和后置任务"]="任务 › 编辑前置和后置任务",
                ["查看最近回放"]="历史 › 查看最近回放"};
            foreach(var (name,action) in d.Commands())if(paths.TryGetValue(name,out var path))commands.Add((path,action));
        }
        var reasons=commands.Select(c=>Current?.Unavailable(c.Item1)??"").ToArray();
        int ix=Pick("找功能 · Ctrl+K",commands.Select((c,i)=>(c.Item1.Contains('›')?"":i<10?"应用 › ":"项目 › ")+c.Item1+(reasons[i]==""?"":"    · "+reasons[i])), "执行","",i=>reasons[i]=="",
            i=>commands[i].Item1 switch {
                "插入 › 新增阶段"=>"新建阶段 创建阶段 添加阶段 第一项任务",
                "任务 › 将所选任务编入新阶段"=>"任务分组 编入阶段 批量分组",
                _=>""
            });
        if(ix>=0&&reasons[ix]=="")commands[ix].Item2();else Current?.FocusContent();
    }
    Border? updateSlot;
    internal void RefreshUpdate()
    {
        if (Current == null && updateSlot != null) updateSlot.Child = SoftwareUpdate.Shortcut();
    }
    DateTime homeStamp;
    static DateTime HomeStamp=>File.GetLastWriteTimeUtc(Path.Combine(Home,"library.sqlite3"));
    void HomePage()
    {
        homeStamp=HomeStamp;
        var list = Engine.Send("home").List("projects").ToArray();
        var body = new DockPanel { Background = Paper }; host.Child = body;
        var rail=new DockPanel{Width=221,Background=Rail,LastChildFill=false};
        body.Add(new ScrollViewer{Content=rail,Width=239,Background=Rail,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled,VerticalScrollBarVisibility=ScrollBarVisibility.Auto});
        var head = rail.Add(Row(), Dock.Top); head.Margin = new(17, 29, 0, 28);
        head.Add(new Image { Source = BitmapFrame.Create(new Uri("pack://application:,,,/Logo.png")), Width = 43, Height = 43 });
        head.Add(Text("APlus Project", 19, Ink, true)).Margin = new(8, 0, 0, 0);
        void Item(string name, string glyph, Action action, int kind = 0, int top = 4)
        {
            var b = rail.Add(Btn(name, action, glyph, kind), Dock.Top); b.Margin = new(18, top, 18, 2); b.Height = 36;
            if (kind is 0 or 2) ((StackPanel)b.Child).HorizontalAlignment = HorizontalAlignment.Left;
        }
        Item("新建项目", "\uE710", () => New(), 1, 0); Item("打开项目", "\uE8E5", Browse, 3); Item("导入计划", "\uE8B5", () => Import(), 3);
        string[] titles = ["最近项目", "星标", "草稿箱", "导入合集"], icons = ["\uE823", "\uE734", "\uE70F", "\uE8B7"];
        bool Match(O p, int i) => i switch { 0 => p["opened"] != null, 1 => p.B("starred"), 2 => p.B("draft"), _ => p.S("collection") != "" };
        for (int i = 0; i < 4; i++) { int j = i; Item(titles[i] + "   " + list.Count(p => Match(p, j)), icons[i], () => { homeFiles.Clear();homeQuery="";homeOffset=0;section = j; removed = null; HomePage(); }, i == section ? 2 : 0, i == 0 ? 31 : 2); }
        var bottom = rail.Add(new StackPanel { Margin = new(17, 10, 17, 24) }, Dock.Bottom);
        foreach (var (label, glyph, action) in new (string, string, Action)[] { ("飞书账号", "\uE753", Account), ("AI 协作与命令行", "\uE756", Agent), ("迁移 Mac 项目库", "\uE896", Migrate), ("使用帮助", "\uE897", () => Help.Show()), ("问题反馈", "\uE8BD", Help.Feedback) })
            ((StackPanel)bottom.Add(Btn(label, action, glyph)).Child).HorizontalAlignment = HorizontalAlignment.Left;
        updateSlot = bottom.Add(new Border { Child = SoftwareUpdate.Shortcut() });
        var main = body.Add(new DockPanel { Margin = new(36, 30, 36, 25) });
        var bar = main.Add(new DockPanel { Height = 40 }, Dock.Top);
        bar.Add(AppearanceButton(),Dock.Right);
        var search = bar.Add(Input(homeQuery, 225), Dock.Right); search.ToolTip = "搜索名称或文件路径"; bar.Add(Text("搜索    ", 12, Sub), Dock.Right); search.Height = 32;
        bar.Add(Text(titles[section], 23, Ink, true));
        var actions=main.Add(new WrapPanel(),Dock.Bottom);
        var footer = main.Add(new WrapPanel { Margin = new(0, 10, 0, 0) }, Dock.Bottom);
        var resume = footer.Add(new CheckBox { Content = "启动时继续上次工作", IsChecked = Settings.B("resume"), Foreground = Sub, VerticalAlignment = VerticalAlignment.Center });
        resume.Click += (_, _) => Run(()=>UpdatePreference("resume",resume.IsChecked == true?"on":"off"));
        footer.Add(Btn("体验 AI 回放",()=>Editor.ReplayWindow(),"\uE768",2),Dock.Right);
        footer.Add(Btn("打开示例计划", () => New(true), "\uE9D2", 3), Dock.Right);
        footer.Add(Btn("交付评审示例", () => Attach(new Editor(this, Engine.Send("preview", new O { ["plan"] = JsonNode.Parse(File.ReadAllText(Path.Combine(BaseDir, "Examples", "Review.aproj"))) }))), "\uE9F9", 0), Dock.Right);
        void Restore()
        {
            if (removed == null) return;
            removed["restore"] = true; Engine.Send("membership", removed); removed = null; HomePage();
        }
        if (removed != null) main.Add(Btn("撤销移除", Restore, "\uE7A7", 2), Dock.Right);
        var header=main.Add(new DockPanel{Margin=new(16,10,13,0)},Dock.Top);
        header.Add(Text("  "+ "☆",12,Sub)).Width=40;
        header.Add(Text("历史",12,Sub),Dock.Right).Width=40;
        var modifiedHeader=header.Add(Text("最近修改",12,Sub),Dock.Right);modifiedHeader.Width=125;
        header.Add(Text("预计交付",12,Sub),Dock.Right).Width=100;
        header.Add(Text("任务数",12,Sub),Dock.Right).Width=89;
        header.Add(Text("项目名称 / 文件位置",12,Sub));
        main.SizeChanged+=(_,_)=>modifiedHeader.Visibility=main.ActualWidth>760?Visibility.Visible:Visibility.Collapsed;

        var itemHost = main.Add(new Grid { Margin = new(0, 19, 0, 0) });
        void Filter()
        {
            itemHost.Children.Clear();actions.Children.Clear();footer.Visibility=Visibility.Visible;
            homeQuery=search.Text;var filtered = list.Where(p => Match(p, section) && (p.S("name") + " " + p.S("file")).Contains(search.Text, StringComparison.OrdinalIgnoreCase)).ToArray();
            if (filtered.Length == 0)
            {
                var empty = itemHost.Add(new StackPanel { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center });
                var sym = empty.Add(Text("\uE9D2", 42, C(0x7394cb))); sym.FontFamily = Symbols; sym.HorizontalAlignment = HorizontalAlignment.Center;
                empty.Add(Text(search.Text != "" ? "没有匹配的项目" : "暂无" + titles[section].Replace("草稿箱", "草稿"), 18, Ink, true)).Margin = new(0, 19, 0, 18);
                if (section == 0 && search.Text == "") empty.Add(Btn("打开示例计划", () => New(true), "\uE8A5", 3));
                return;
            }
            var box = itemHost.Add(new ListBox { ItemContainerStyle = ListRow, Background = Paper, BorderThickness = new(0), HorizontalContentAlignment = HorizontalAlignment.Stretch, SelectionMode = SelectionMode.Extended });
            ScrollViewer.SetHorizontalScrollBarVisibility(box, ScrollBarVisibility.Disabled);
            string previous = "";
            void OpenItems() { foreach (var i in box.SelectedItems.OfType<ListBoxItem>().ToArray()) if (i.Tag is O p) Run(() => Open(p.S("file"))); }
            void RemoveSelected()
            {
                var entries = box.SelectedItems.OfType<ListBoxItem>().Select(item => item.Tag).OfType<O>().ToList();
                if (entries.Count == 0) return;
                if (section == 2)
                {
                    if (entries.Count != 1) { Alert("请逐份确认要移入回收站的草稿。"); return; }
                    var item = entries[0]; string path = Path.GetFullPath(item.S("file"));
                    if (!item.B("draft") || !string.Equals(Path.GetDirectoryName(path), Path.GetFullPath(Path.Combine(Home, "Drafts")), StringComparison.OrdinalIgnoreCase)) return;
                    if (Application.Current.Windows.OfType<Shell>().Any(w => w.Docs.Any(d => d.FilePath.Equals(path, StringComparison.OrdinalIgnoreCase)))) { Alert("请先关闭这份草稿。"); return; }
                    if (!Confirm("将草稿「" + item.S("name") + "」移入系统回收站？")) return;
                    if (File.Exists(path)) Microsoft.VisualBasic.FileIO.FileSystem.DeleteFile(path, Microsoft.VisualBasic.FileIO.UIOption.OnlyErrorDialogs, Microsoft.VisualBasic.FileIO.RecycleOption.SendToRecycleBin);
                    Engine.Send("trashed", new O { ["file"] = path });
                }
                else
                {
                    removed = new O { ["section"] = section, ["items"] = new A(entries.Select(o => (JsonNode?)o.Copy()).ToArray()) };
                    Engine.Send("membership", removed);
                }
                HomePage();
            }
            var selectedCount=actions.Add(Text("",12,Blue,true));
            actions.Add(Btn("全选结果",()=>{foreach(ListBoxItem b in box.Items)if(b.Tag is O)b.IsSelected=true;}));
            actions.Add(Btn("取消选择",box.UnselectAll));
            actions.Add(Btn(section switch{1=>"取消星标",2=>"移入回收站",3=>"移出合集",_=>"从最近项目移除"},RemoveSelected));
            actions.Visibility=Visibility.Collapsed;
            box.SelectionChanged+=(_,_)=>{
                homeFiles=box.SelectedItems.OfType<ListBoxItem>().Select(b=>b.Tag).OfType<O>().Select(p=>p.S("file")).ToHashSet(StringComparer.OrdinalIgnoreCase);
                selectedCount.Text=$"已选 {homeFiles.Count} / {filtered.Length}   ";
                actions.Visibility=homeFiles.Count>0?Visibility.Visible:Visibility.Collapsed;
                footer.Visibility=homeFiles.Count>0?Visibility.Collapsed:Visibility.Visible;
            };
            var priorFiles=homeFiles.ToArray();var offset=homeOffset;
            box.Loaded+=(_,_)=>{
                foreach(ListBoxItem row in box.Items)if(row.Tag is O p&&priorFiles.Contains(p.S("file")))row.IsSelected=true;
                if(VisualTreeHelper.GetChildrenCount(box)>0 && VisualTreeHelper.GetChild(box,0) is Border {Child:ScrollViewer viewer}){
                    viewer.ScrollToVerticalOffset(offset);viewer.ScrollChanged+=(_,_)=>homeOffset=viewer.VerticalOffset;
                }
            };
            box.PreviewMouseRightButtonDown += (_, e) =>
            {
                if (ItemsControl.ContainerFromElement(box, e.OriginalSource as DependencyObject) is ListBoxItem { Tag: O } row)
                {
                    if (!row.IsSelected) { box.UnselectAll(); row.IsSelected = true; }
                    row.Focus(); e.Handled = true;
                }
            };
            box.KeyDown += (_, e) => { if (e.Key == Key.Enter) OpenItems(); if (e.Key == Key.Delete) RemoveSelected(); };
            if (removed != null) box.Loaded += (_, _) => box.Focus();
            foreach (var entry in filtered)
            {
                string file = entry.S("file"), group = entry.Day("opened", entry.Day("modified")).ToString("yyyy 年 M 月 d 日");
                if (group == DateTime.Today.ToString("yyyy 年 M 月 d 日")) group = "今天";
                if (group != previous) { box.Items.Add(new ListBoxItem { Content = Text(group, 12, Sub, true), Padding = new(7, 17, 0, 8), IsEnabled = false }); previous = group; }
                var r = new DockPanel { Height = 64,ToolTip=file };
                r.Add(Btn("", () => { Engine.Send("star", new O { ["file"] = file, ["value"] = !entry.B("starred") }); HomePage(); }, entry.B("starred") ? "\uE735" : "\uE734", entry.B("starred") ? 2 : 0, "星标"));
                r.Add(Btn("", () => { if(File.Exists(file))OpenProject(file).History();else Editor.HistoryFor(file,null); }, "\uE81C", 0, "历史版本"), Dock.Right);
                var modified=r.Add(Text(entry.Day("modified").ToString("yyyy-MM-dd HH:mm"),12,Sub),Dock.Right);modified.Width=125;
                modified.SetBinding(VisibilityProperty,new System.Windows.Data.Binding("Visibility"){Source=modifiedHeader});
                r.Add(Text(entry.S("end"), 12, Sub), Dock.Right).Width = 100;
                r.Add(Text(entry.I("count") + " 项任务", 12, Sub), Dock.Right).Width = 89;
                var col = r.Add(new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new(9, 0, 12, 0) });
                col.Add(Text((entry.B("unreadChange")?"●  ":"")+entry.S("name"), 14, Ink, true));
                col.Add(Text(!entry.B("exists") ? "文件已移走" : entry.B("draft") ? "本地草稿" : file, 11.5, Sub)).Margin = new(0, 4, 0, 0);
                var row = new ListBoxItem { Content = new Border { Child = r, BorderBrush = Lines, BorderThickness = new(0, 0, 0, 1) }, Tag = entry };
                row.MouseDoubleClick += (_, e) => { if (e.ChangedButton == MouseButton.Left) OpenItems(); };
                row.ContextMenu = Menu(("打开", OpenItems), ("在独立窗口打开", () =>
                {
                    var opened = OpenProject(file);
                    if (opened.Shell == this || opened.Shell.Docs.Count > 1) Detach(opened);
                }
                ),
                    ("打开所在文件夹", () => Launch(Path.GetDirectoryName(file)!)), ("复制为草稿", () => { var doc = new Editor(this, Engine.Send("preview", new O { ["plan"] = JsonNode.Parse(File.ReadAllText(file)) })); Attach(doc); doc.SaveDraft(); }
                ),
                    (section switch { 1 => "取消星标", 2 => "移入回收站", 3 => "移出合集", _ => "从最近项目移除" }, RemoveSelected));
                box.Items.Add(row);
            }
        }
        Filter(); search.TextChanged += (_, _) => {homeOffset=0;homeFiles.Clear();Filter();};
    }
}

