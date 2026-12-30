namespace APlus;

static partial class UI
{
    static readonly Dictionary<int, SolidColorBrush> colors = new();
    static ResourceDictionary? styles;
    static ResourceDictionary templates => styles ??= new ResourceDictionary { Source = new Uri("pack://application:,,,/Controls.xaml") };
    static ResourceDictionary? widgets;
    static bool dark;
    public static bool Dark
    {
        get => dark;
        set
        {
            dark = value;
            var r = Application.Current.Resources;
            r["APlusSub"] = Sub; r["APlusLight"] = Light; r["APlusRule"] = Rule;
            r["APlusHead"] = Head; r["APlusFocus"] = Blue;
            r["APlusInk"] = Ink; r["APlusPaper"] = Paper; r["APlusSplit"] = Split;
            r["APlusPrimary"] = Primary; r["APlusStroke"] = C(0x8191aa,0x8395af);
            r["APlusThumb"] = ScrollGrip;
            if (!SystemParameters.HighContrast) {
                widgets ??= new ResourceDictionary { Source = new Uri("pack://application:,,,/Widgets.xaml") };
                if (!r.MergedDictionaries.Contains(widgets)) r.MergedDictionaries.Add(widgets);
            }
        }
    }
    public static Style ListRow => (Style)templates["ListRow"];
    public static O Settings = new();
    static string prefs => Path.Combine(Home, "Windows", "preferences.json");
    public static void LoadSettings()
    {
        try { Settings = JsonNode.Parse(File.ReadAllText(prefs))!.AsObject(); } catch { Settings = new(); }
        Settings["appearance"]??=Settings["dark"]==null?"system":Settings.B("dark")?"dark":"light";
        preferenceStamp=PreferenceStamp;
        if(File.Exists(Path.Combine(Home,"personal.json")))ReadPreferences();
        Dark = PreferredDark;
    }
    static DateTime preferenceStamp;
    static DateTime PreferenceStamp=>File.GetLastWriteTimeUtc(Path.Combine(Home,"personal.json"));
    static void ReadPreferences(O? changes=null)
    {
        var current=Engine.Send("preferences",new O{["settings"]=changes});
        preferenceStamp=PreferenceStamp;
        Settings["appearance"]=current.S("appearance");
        Settings["resume"]=current.B("resume");
        Settings["noTips"]=!current.B("tips");
        Dark=PreferredDark;
    }
    public static void UpdatePreference(string name,string value)
    {
        ReadPreferences(new O{[name]=value});
        Store();
    }
    public static void RefreshPreferences()
    {
        if(preferenceStamp==PreferenceStamp)return;
        var windows=Application.Current.Windows.OfType<Shell>().ToArray();
        if(Keyboard.FocusedElement is TextBox||windows.Any(w=>w.Current?.Typing==true))return;
        preferenceStamp=PreferenceStamp;
        ReadPreferences();
        foreach(var w in windows)w.Select(w.Current);
    }
    public static bool PreferredDark=>Settings.S("appearance") switch {
        "dark"=>true,"light"=>false,
        _=>Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) is int n && n == 0
    };
    public static void ReadSystemAppearance(){
        if(Settings.S("appearance")!="system"||Dark==PreferredDark)return;
        var windows=Application.Current.Windows.OfType<Shell>().ToArray();
        if(windows.Any(w=>w.Current?.Typing==true))return;
        Dark=PreferredDark;
        foreach(var w in windows)w.Select(w.Current);
    }
    public static void Store() { Settings["dark"] = Dark; Atomic(prefs, Settings.ToJsonString()); }
    public static SolidColorBrush C(int light, int dark = -1)
    {
        int i = Dark && dark != -1 ? dark : light;
        if (!colors.TryGetValue(i, out var b)) { b = new(Color.FromRgb((byte)(i >> 16), (byte)(i >> 8), (byte)i)); b.Freeze(); colors[i] = b; }
        return b;
    }
    public static SolidColorBrush ScrollGrip => C(0xa8b5c9,0x65738b);
    public static SolidColorBrush Paper => Design.Color("paper");
    public static SolidColorBrush Rail => Design.Color("rail");
    public static SolidColorBrush Ink => Design.Color("text");
    public static SolidColorBrush Sub => Design.Color("sub");
    public static SolidColorBrush Rule => Design.Color("rule");
    public static SolidColorBrush Lines => Design.Color("grid");
    public static SolidColorBrush Head => Design.Color("head");
    public static SolidColorBrush Blue => Design.Color("blue");
    public static SolidColorBrush Light => Design.Color("focus");
    public static SolidColorBrush Primary => Design.Color("primary");
    public static SolidColorBrush Done => Design.Color("done");
    public static SolidColorBrush Orange => Design.Color("orange");
    public static SolidColorBrush Risk => Design.Color("risk");
    public static SolidColorBrush Stage => Design.Color("stage");
    public static SolidColorBrush Split => Design.Color("split");
    public static SolidColorBrush Sand => Design.Color("sand");
    public static SolidColorBrush Warn => Design.Color("warn");
    public static readonly FontFamily Face = new("Segoe UI, Microsoft YaHei UI");
    public static readonly FontFamily Symbols = new("Segoe Fluent Icons, Segoe MDL2 Assets");
    public static T Add<T>(this Panel box, T child, Dock dock = Dock.Left) where T : UIElement
    {
        DockPanel.SetDock(child, dock); box.Children.Add(child); return child;
    }
    public static StackPanel Row() => new() { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
    public static TextBlock Text(string line, double size = 13, Brush? brush = null, bool bold = false) => new()
    {
        FontSize = size,
        Text = line,
        Foreground = brush ?? Ink,
        FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal,
        VerticalAlignment = VerticalAlignment.Center,
        TextTrimming = TextTrimming.CharacterEllipsis,
        FontFamily = Face
    };
    public static TextBox Input(string s = "", double w = double.NaN)
    {
        var box = new TextBox { Text = s, Width = w, Foreground = Ink, Background = Paper, BorderBrush = Split, BorderThickness = new(1), Padding = new Thickness(8, 5, 8, 5), FontSize = 13, CaretBrush = Blue, VerticalContentAlignment = VerticalAlignment.Center };
        var paste = new PasteCommand(box);
        var menu = Menu(("撤销\tCtrl+Z", ApplicationCommands.Undo), ("重做\tCtrl+Y", ApplicationCommands.Redo),
            ("-", null), ("剪切\tCtrl+X", ApplicationCommands.Cut), ("复制\tCtrl+C", ApplicationCommands.Copy),
            ("粘贴\tCtrl+V", paste), ("-", null), ("全选\tCtrl+A", ApplicationCommands.SelectAll));
        foreach (var item in menu.Items.OfType<MenuItem>()) item.CommandTarget = box;
        menu.Opened += (_,_) => paste.Refresh();
        if (!SystemParameters.HighContrast) box.Template = (ControlTemplate)templates["FieldFrame"];
        box.ContextMenu = menu;
        return box;
    }
    // Routed Paste.CanExecute tries to open the clipboard on every WPF command
    // requery, even for hidden menus. A busy clipboard can stall every editor.
    // Inspect the format only while the menu is shown. Actual paste and Ctrl+V
    // continue to use the TextBox command and its normal read-only checks.
    sealed class PasteCommand(TextBox target) : ICommand
    {
        [System.Runtime.InteropServices.DllImport("user32.dll")]
        static extern bool IsClipboardFormatAvailable(uint format);
        const uint UnicodeText=13;
        bool hasText;
        public bool CanExecute(object? parameter) => hasText && target.IsEnabled && !target.IsReadOnly;
        public void Execute(object? parameter) => Run(target.Paste);
        public event EventHandler? CanExecuteChanged;
        internal void Refresh()
        {
            // WPF can close the popup before dispatching its menu command.
            hasText=target.IsEnabled && !target.IsReadOnly && IsClipboardFormatAvailable(UnicodeText);
            CanExecuteChanged?.Invoke(this, EventArgs.Empty);
        }
    }
    static ContextMenu Menu(params (string name, ICommand? command)[] commands)
    {
        var menu = Menu(commands.Select(c => (c.name,(Action)(()=>{}))).ToArray());
        for (int i=0; i<commands.Length; i++)
            if (menu.Items[i] is MenuItem item) item.Command=commands[i].command;
        return menu;
    }
    public static Border Btn(string label, Action act, string icon = "", int kind = 0, string tip = "")
    {
        var fg = kind == 1 ? Brushes.White : kind == 2 ? Blue : Ink;
        var row = Row(); row.HorizontalAlignment = HorizontalAlignment.Center;
        if (icon != "") { var glyph = row.Add(Text(icon, 14, kind == 0 ? Sub : fg)); glyph.FontFamily = Symbols; if (label != "") glyph.Margin = new(0, 0, 7, 0); }
        if (label != "") row.Add(Text(label, 12.5, fg, kind == 1 || kind == 2));
        Brush fill = kind == 1 ? Primary : kind == 2 ? Light : Brushes.Transparent;
        var b = new ActionButton(act)
        {
            Background = fill,
            CornerRadius = new(6),
            Padding = new(label == "" ? 8 : 11, 0, label == "" ? 8 : 11, 0),
            Height = 31,
            Margin = new(2, 0, 2, 0),
            Child = row,
            Focusable = true,
            VerticalAlignment = VerticalAlignment.Center,
            BorderBrush = kind == 3 ? Split : Brushes.Transparent,
            BorderThickness = new(1),
            Cursor = Cursors.Hand
        };
        b.ToolTip=tip!=""?tip:label;
        b.GotKeyboardFocus+=(_,_)=>{b.BorderBrush=kind==1?Ink:Blue;b.BringIntoView();};
        b.LostKeyboardFocus+=(_,_)=>b.BorderBrush=kind==3?Split:Brushes.Transparent;
        System.Windows.Automation.AutomationProperties.SetName(b, label != "" ? label : tip);
        void Paint()
        {
            if (!b.IsEnabled) { b.Background = kind == 1 ? Design.Color("disabled") : fill; return; }
            b.Background = !b.IsMouseOver ? fill : kind == 1 ? C(0x224ebf) : kind == 2 ? C(0xdfeaff, 0x324e79) : Stage;
        }
        b.IsEnabledChanged += (_, _) =>
        {
            if (!b.IsEnabled && b.IsMouseCaptured) b.ReleaseMouseCapture();
            b.Cursor = b.IsEnabled ? Cursors.Hand : Cursors.Arrow;
            if (kind == 1)
            {
                foreach (var text in row.Children.OfType<TextBlock>()) text.Foreground = b.IsEnabled ? fg : Ink;
            }
            else row.Opacity = b.IsEnabled ? 1 : .5;
            Paint();
        };
        b.MouseEnter += (_, _) => Paint();
        b.MouseLeave += (_, _) => Paint();
        b.MouseLeftButtonDown += (_, e) => { e.Handled = true; b.CaptureMouse(); };
        b.MouseLeftButtonUp += (_, e) =>
        {
            e.Handled = true;
            if (!b.IsMouseCaptured) return;
            bool inside = new Rect(b.RenderSize).Contains(e.GetPosition(b));
            b.ReleaseMouseCapture();
            if (inside && b.IsEnabled) Run(act);
        };
        return b;
    }
    public static void Run(Action action) { try { action(); } catch (Exception ex) { Alert(ex.Message); } }
    public static void Alert(string s) { if (Environment.GetCommandLineArgs().Contains("--test-ui")) throw new Exception(s); Notice(s, false); }
    public static bool Confirm(string s) => Notice(s, true);
    public static ContextMenu Menu(params (string name, Action onClick)[] items)
    {
        var m = new ContextMenu
        {
            Template = (ControlTemplate)templates["Popup"], FontFamily = Face, FontSize = 13,
            MinWidth = 188, MaxWidth = 420, MaxHeight = Math.Max(140,SystemParameters.WorkArea.Height - 24),
            Background = Paper, Foreground = Ink, BorderBrush = Rule, SnapsToDevicePixels = true,
            UseLayoutRounding = true, HasDropShadow = true
        };
        foreach (var (name, action) in items)
        {
            if (name == "-") { m.Items.Add(new Separator { Template = (ControlTemplate)templates["Divider"] }); continue; }
            var parts = name.Split('\t'); var mi = new MenuItem { Template = (ControlTemplate)templates["Command"], Foreground = Ink, FocusVisualStyle = null, Header = parts[0], InputGestureText = parts.ElementAtOrDefault(1) ?? "", Padding = new(7, 5, 9, 5) };
            mi.Click += (_, _) => Run(action); m.Items.Add(mi);
        }
        return m;
    }
    public static void Group(ContextMenu parent,string name,params (string,Action)[] commands){
        var wrap=Menu((name,()=>{}));var mi=(MenuItem)wrap.Items[0];wrap.Items.Clear();
        mi.InputGestureText="›";mi.Background=Paper;mi.BorderBrush=Rule;
        var child=Menu(commands);
        foreach(var row in child.Items.Cast<object>().ToArray()){child.Items.Remove(row);mi.Items.Add(row);}
        parent.Items.Add(mi);
    }
    public static void Pop(params (string, Action)[] items) => ShowMenu(Menu(items));
    public static void ShowMenu(ContextMenu menu)
    {
        if(Keyboard.FocusedElement is ActionButton button && InputManager.Current.MostRecentInputDevice is KeyboardDevice){
            menu.PlacementTarget=button;menu.Placement=System.Windows.Controls.Primitives.PlacementMode.Bottom;
            menu.Opened+=(_,_)=>menu.MoveFocus(new TraversalRequest(FocusNavigationDirection.First));
        }else menu.Placement = System.Windows.Controls.Primitives.PlacementMode.MousePoint;
        menu.IsOpen = true;
    }
    public static Window Dialog(string title, double width)
    {
        var owner = Application.Current.Windows.OfType<Window>().FirstOrDefault(w => w.IsActive);
        var dialog = new Window
        {
            Title = title,
            Owner = owner,
            Width = Math.Min(width,SystemParameters.WorkArea.Width*.97),
            MaxHeight = SystemParameters.WorkArea.Height * .88,
            WindowStartupLocation = owner == null ? WindowStartupLocation.CenterScreen : WindowStartupLocation.CenterOwner,
            Background = Paper,
            Foreground = Ink,
            FontFamily = Face,
            SizeToContent = SizeToContent.Height,
            ShowInTaskbar = false,
            ResizeMode = ResizeMode.NoResize
        };
        if (Checks.Running) {
            dialog.ShowActivated = false;
            dialog.WindowStartupLocation = WindowStartupLocation.Manual;
            dialog.Left = dialog.Top = -15000;
        }
        StyleDialog(dialog);
        return dialog;
    }
    public static string[]? Form(string title, (string name, string value)[] fields, string accept = "确定", string hint = "")
    {
        var w = Dialog(title, 490); var host = new DockPanel { Margin = new(20) }; w.Content = host;
        var row = host.Add(Row(), Dock.Bottom); row.HorizontalAlignment = HorizontalAlignment.Right; row.Margin = new(0, 17, 0, 0);
        row.Add(Btn("取消", () => w.DialogResult = false)); row.Add(Btn(accept, () => w.DialogResult = true, "", 1));
        if (hint != "") { var bl = host.Add(Text(hint, 12, Sub), Dock.Top); bl.TextWrapping = TextWrapping.Wrap; bl.Margin = new(0, 0, 0, 13); }
        var stack = new StackPanel(); host.Add(new ScrollViewer { Content = stack, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, MaxHeight = SystemParameters.WorkArea.Height * .62 });
        List<TextBox> boxes = [];
        foreach (var (name, value) in fields)
        {
            var line = stack.Add(new DockPanel { Margin = new(0, 4, 0, 4) });
            bool multi = name.StartsWith('*'); line.Add(Text(name.TrimStart('*'), 13, Sub)).Width = 108;
            var box = line.Add(Input(value)); boxes.Add(box); box.MinHeight = 31;
            if (multi) { box.Height = 104; box.AcceptsReturn = true; box.TextWrapping = TextWrapping.Wrap; box.VerticalContentAlignment = VerticalAlignment.Top; box.VerticalScrollBarVisibility = ScrollBarVisibility.Auto; }
        }
        w.Loaded += (_, _) => { if (boxes.Count > 0) { boxes[0].Focus(); boxes[0].SelectAll(); } };
        w.KeyDown += (_, e) => { if (e.Key == Key.Escape) w.DialogResult = false; if (e.Key == Key.Enter && Keyboard.FocusedElement is not TextBox { AcceptsReturn: true }) w.DialogResult = true; };
        return w.ShowDialog() == true ? boxes.Select(b => b.Text).ToArray() : null;
    }
    public static string? Ask(string title, string label, string value = "", string hint = "") => Form(title, [(label, value)], "确定", hint)?[0];
    public static void Info(string title, string body)
    {
        var w = Dialog(title, 680);
        var viewer = Input(body); viewer.IsReadOnly = true; viewer.TextWrapping = TextWrapping.Wrap; viewer.BorderThickness = new(0);
        viewer.Padding = new(20); viewer.VerticalScrollBarVisibility = ScrollBarVisibility.Auto; viewer.MaxHeight = SystemParameters.WorkArea.Height * .74;
        w.Content = viewer; w.KeyDown += (_, e) => { if (e.Key == Key.Escape) w.Close(); }; w.ShowDialog();
    }
    public static int Pick(string title, IEnumerable<string> lines, string accept = "选择", string hint = "", Func<int,bool>? available=null, Func<int,string>? keywords=null)
    {
        var w = Dialog(title, 595); var host = new DockPanel { Margin = new(16) }; w.Content = host;
        if (hint != "") { var h = host.Add(Text(hint, 12, Sub), Dock.Top); h.TextWrapping = TextWrapping.Wrap; h.Margin = new(0, 0, 0, 10); }
        var box = host.Add(Input(), Dock.Top); var buttons = host.Add(Row(), Dock.Bottom); buttons.HorizontalAlignment = HorizontalAlignment.Right;
        var list = host.Add(new ListBox { ItemContainerStyle = ListRow, MaxHeight = 370, MinHeight = 110, Margin = new(0, 10, 0, 12), Background = Paper, Foreground = Ink, BorderBrush = Rule, FontSize = 13 });
        var values = lines.ToArray();
        void Filter()
        {
            list.Items.Clear();
            for (int i = 0; i < values.Length; i++) if (values[i].Contains(box.Text, StringComparison.OrdinalIgnoreCase) ||
                keywords?.Invoke(i).Contains(box.Text,StringComparison.OrdinalIgnoreCase)==true)
                list.Items.Add(new ListBoxItem { Content = values[i],Tag=i,IsEnabled=available?.Invoke(i)??true,Padding=new(8,7,8,7),ToolTip=values[i] });
            list.SelectedItem=list.Items.OfType<ListBoxItem>().FirstOrDefault(x=>x.IsEnabled);
        }
        void Accept() { if (list.SelectedItem is ListBoxItem {IsEnabled:true}) w.DialogResult = true; }
        Filter(); box.TextChanged += (_, _) => Filter(); buttons.Add(Btn("取消", () => w.DialogResult = false)); buttons.Add(Btn(accept, Accept, "", 1));
        list.MouseDoubleClick += (_, e) => { if (e.ChangedButton == MouseButton.Left && ItemsControl.ContainerFromElement(list, e.OriginalSource as DependencyObject) is ListBoxItem) Accept(); }; w.Loaded += (_, _) => box.Focus();
        w.PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape) w.DialogResult = false; if (e.Key == Key.Enter && Keyboard.FocusedElement is not ActionButton){e.Handled=true;Accept();}
            if (box.IsFocused && list.Items.Count > 0 && e.Key is Key.Down or Key.Up) { int step=e.Key==Key.Down?1:-1;for(int n=list.SelectedIndex+step;n>=0&&n<list.Items.Count;n+=step)if(((ListBoxItem)list.Items[n]).IsEnabled){list.SelectedIndex=n;list.ScrollIntoView(list.SelectedItem);break;} e.Handled = true; }
        };
        return w.ShowDialog() == true ? (int)((ListBoxItem)list.SelectedItem).Tag : -1;
    }
}
