using System.Net.Http;
using System.Runtime.InteropServices;

namespace APlus;

static class SoftwareUpdate
{
    const string Dll = "WinSparkle.dll";
    [DllImport(Dll)] static extern void win_sparkle_init();
    [DllImport(Dll)] static extern void win_sparkle_cleanup();
    [DllImport(Dll)] static extern void win_sparkle_set_appcast_url(string url);
    [DllImport(Dll)] static extern int win_sparkle_set_eddsa_public_key(string key);
    [DllImport(Dll, CharSet=CharSet.Unicode, ExactSpelling=true)]
    static extern void win_sparkle_set_app_details(string company, string name, string version);
    [DllImport(Dll)] static extern void win_sparkle_set_automatic_check_for_updates(int enabled);
    [DllImport(Dll)] static extern void win_sparkle_set_user_run_installer_callback(Installer callback);
    [DllImport(Dll)] static extern void win_sparkle_set_update_dismissed_callback(Callback callback);
    [DllImport(Dll)] static extern void win_sparkle_check_update_with_ui_and_install();

    enum Phase { Idle, Checking, Current, Available, Downloading, Ready, Installing }
    static Phase phase;
    static O update = new();
    static string current = typeof(SoftwareUpdate).Assembly.GetName().Version!.ToString(3);
    static string localNotes = "";
    static string Notes => update.S("summary",update.S("feed")=="" ? localNotes:"此版本未提供更新说明。");
    static string? feed;
    static CancellationTokenSource? checking;
    static FileStream? package;
    static readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromHours(6) };
    internal static bool Installing => phase == Phase.Installing;
    internal static string Title => phase switch
    {
        Phase.Checking => "正在检查…",
        Phase.Current => "已是最新版",
        Phase.Available => "下载新版 " + update.S("version"),
        Phase.Downloading => "正在下载…",
        Phase.Ready => "安装更新",
        Phase.Installing => "正在安装…",
        _ => "检查更新"
    };
    internal static Border Shortcut()
    {
        string glyph = phase switch {
            Phase.Available or Phase.Downloading => "\uE896", Phase.Ready => "\uE73E",
            Phase.Current => "\uE73E", Phase.Checking => "\uE711", _ => "\uE895"
        };
        string tip = phase switch {
            Phase.Checking => "取消检查更新", Phase.Available => "点击查看更新内容，再决定是否下载",
            Phase.Ready => "安装 "+update.S("version")+" 并退出应用", _ => Title
        };
        var button = Btn(Title, Perform, glyph, phase == Phase.Ready ? 1 : phase == Phase.Available ? 2 : 0, tip);
        string preview = Notes.Length > 380 ? Notes[..380]+"…":Notes;
        button.ToolTip = new TextBlock { Text = "APlus Project "+update.S("version",current)+"  ·  "+tip+"\n"+preview,
            MaxWidth=420, TextWrapping=TextWrapping.Wrap, LineHeight=20 };
        ToolTipService.SetShowDuration(button,30000);
        ((StackPanel)button.Child).HorizontalAlignment = HorizontalAlignment.Left;
        button.IsEnabled = phase is not (Phase.Downloading or Phase.Installing);
        return button;
    }
    static void Set(Phase value)
    {
        phase = value;
        foreach (var shell in Application.Current.Windows.OfType<Shell>()) shell.RefreshUpdate();
    }

    internal static void Start()
    {
        if (Environment.GetEnvironmentVariable("APLUS_PROJECT_HOME") != null) return;
        timer.Tick += (_, _) => Check(true);
        timer.Start();
        Check(true);
    }
    static async void Check(bool quiet)
    {
        if (phase is not (Phase.Idle or Phase.Current or Phase.Available)) return;
        using var cancel = new CancellationTokenSource();
        checking = cancel;
        Set(Phase.Checking);
        try
        {
            var source = Engine.Send("softwareUpdate");
            current = source.S("current");
            localNotes = source.S("notes");
            using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(20) };
            http.DefaultRequestHeaders.UserAgent.ParseAdd("APlus-Project/" + current);
            string releases = await http.GetStringAsync(source.S("index"), cancel.Token);
            cancel.Token.ThrowIfCancellationRequested();
            update = Engine.Send("softwareUpdate", new O { ["releases"] = releases }).Obj("update");
            Set(update.S("feed")!="" ? Phase.Available:!quiet && update.B("upToDate") ? Phase.Current:Phase.Idle);
            if (quiet) return;
            if (phase == Phase.Available) Perform();
            else
            {
                Review();
                if (phase == Phase.Current) Set(Phase.Idle);
            }
        }
        catch (OperationCanceledException) when (cancel.IsCancellationRequested) { Set(update.S("feed")=="" ? Phase.Idle:Phase.Available); }
        catch (Exception error)
        {
            Set(update.S("feed")=="" ? Phase.Idle:Phase.Available);
            if (!quiet) Alert("未能检查更新。\n"+error.Message);
        }
        finally { if (checking == cancel) checking = null; }
    }

    static bool Review()
    {
        bool available = update.S("feed")!="";
        var w=Dialog("更新日志",520);
        var body=new DockPanel { Margin=new(22) };
        w.Content=body;
        var bottom=body.Add(new DockPanel { Margin=new(0,20,0,0) },Dock.Bottom);
        bottom.Add(Btn(available ? "下载新版":"完成",()=>w.DialogResult=true,"",1),Dock.Right);
        if(available) bottom.Add(Btn("稍后",()=>w.DialogResult=false),Dock.Right);
        bottom.Add(Text("当前版本  "+current,12,Sub));
        body.Add(Text(available ? "发现新版本 "+update.S("version"):update.S("message"),18,Ink,true),Dock.Top);
        body.Add(Text("APlus Project "+update.S("version")+" 的更新内容",13,Blue),Dock.Top).Margin=new(0,14,0,12);
        var notes=Text(Notes.Replace("\n","\n\n"),13.5);
        notes.TextWrapping=TextWrapping.Wrap;
        notes.LineHeight=19;
        body.Add(new ScrollViewer { Content=notes,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,
            MinHeight=120,MaxHeight=SystemParameters.WorkArea.Height*.5 });
        w.KeyDown+=(_,e)=>{if(e.Key==Key.Escape)w.Close();};
        return w.ShowDialog()==true;
    }

    // WinSparkle calls these on its own thread. Handle the verified MSI ourselves:
    // keep it open read-only, without running an installer or requesting shutdown.
    delegate int Installer([MarshalAs(UnmanagedType.LPWStr)] string file);
    delegate void Callback();
    static readonly Installer downloaded = KeepPackage;
    static readonly Callback dismissed = () => Application.Current.Dispatcher.BeginInvoke(() => {
        if (phase == Phase.Downloading) Set(Phase.Available);
    });
    static int KeepPackage(string file)
    {
        if (!file.EndsWith(".msi", StringComparison.OrdinalIgnoreCase)) return -1;
        try
        {
            var verified = File.OpenRead(file);
            Application.Current.Dispatcher.BeginInvoke(() => { package = verified; Set(Phase.Ready); });
            return 1;
        }
        catch (Exception error)
        {
            Application.Current?.Dispatcher.BeginInvoke(() => Alert("无法保留更新包。\n"+error.Message));
            return -1;
        }
    }
    internal static void Perform()
    {
        if (phase == Phase.Checking) { checking?.Cancel(); return; }
        if (phase is Phase.Idle or Phase.Current) { Check(false); return; }
        if (phase == Phase.Available)
        {
            if (!Review()) return;
            string url = update.S("feed");
            if (feed != url)
            {
                if (feed != null) { win_sparkle_cleanup(); feed = null; }
                using var key = new StreamReader(typeof(SoftwareUpdate).Assembly.GetManifestResourceStream("APlus.UpdateKey.txt")!);
                if (win_sparkle_set_eddsa_public_key(key.ReadToEnd().Trim()) != 1)
                    throw new InvalidDataException("更新验证公钥不可用。");
                win_sparkle_set_app_details("APlus Project", "APlus Project", current);
                win_sparkle_set_appcast_url(url);
                win_sparkle_set_automatic_check_for_updates(0);
                win_sparkle_set_user_run_installer_callback(downloaded);
                win_sparkle_set_update_dismissed_callback(dismissed);
                win_sparkle_init();
                feed = url;
            }
            Set(Phase.Downloading);
            win_sparkle_check_update_with_ui_and_install();
            return;
        }
        if (phase != Phase.Ready || package == null) return;
        string installed = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "APlus Project");
        string saved = Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\APlus Project",
            "InstallLocation", "") as string ?? "";
        if(!string.IsNullOrEmpty(saved)) installed = Path.TrimEndingDirectorySeparator(saved);
        if (!Path.TrimEndingDirectorySeparator(BaseDir).Equals(installed, StringComparison.OrdinalIgnoreCase) &&
            !Confirm("当前从便携目录运行。更新将安装到当前用户的开始菜单，保留原便携目录。是否继续？")) return;
        var docs = Application.Current.Windows.OfType<Shell>().SelectMany(w => w.Docs).ToArray();
        if (docs.Any(d => d.Waiting)) { Alert("请等项目保存或同步完成后再安装。"); return; }
        if (!docs.All(d => d.CheckClose())) return;
        var start = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "msiexec.exe"));
        start.ArgumentList.Add("/i");
        start.ArgumentList.Add(package.Name);
        start.ArgumentList.Add("/norestart");
        using var installer = Process.Start(start);
        if (installer == null) { Alert("未能启动安装程序。"); return; }
        Set(Phase.Installing);
        Application.Current.Shutdown();
    }

    internal static void Stop()
    {
        timer.Stop();
        checking?.Cancel();
        package?.Dispose();
        if (feed != null) win_sparkle_cleanup();
    }
}
