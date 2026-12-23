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
    [DllImport(Dll)] static extern void win_sparkle_set_can_shutdown_callback(CanShutdown callback);
    [DllImport(Dll)] static extern void win_sparkle_set_user_run_installer_callback(Installer callback);
    [DllImport(Dll)] static extern void win_sparkle_set_shutdown_request_callback(Callback callback);
    [DllImport(Dll)] static extern void win_sparkle_set_update_dismissed_callback(Callback callback);
    [DllImport(Dll)] static extern void win_sparkle_check_update_with_ui();

    // Native callbacks run on WinSparkle's thread. Keep the delegates rooted.
    delegate int CanShutdown();
    delegate int Installer([MarshalAs(UnmanagedType.LPWStr)] string file);
    delegate void Callback();
    static readonly CanShutdown ready = CheckDocuments;
    static readonly Installer install = Install;
    static readonly Callback shutdown = () => Application.Current.Dispatcher.BeginInvoke(() => Application.Current.Shutdown());
    static readonly Callback dismissed = () => Application.Current.Dispatcher.BeginInvoke(() => showing = false);
    static bool showing;
    static string? feed;
    internal static bool Installing { get; private set; }

    static int CheckDocuments()
    {
        try
        {
            return Application.Current.Dispatcher.Invoke(() =>
            {
                var docs = Application.Current.Windows.OfType<Shell>().SelectMany(w => w.Docs).ToArray();
                return docs.All(d => !d.Waiting) && docs.All(d => d.CheckClose()) ? 1 : 0;
            });
        }
        catch (Exception error)
        {
            // No managed exception may escape a native callback.
            MessageBox.Show(error.Message, "未能关闭项目");
            return 0;
        }
    }

    static int Install(string file)
    {
        // Only the signed MSI is passed to Windows Installer. Never forward feed arguments.
        if (!file.EndsWith(".msi", StringComparison.OrdinalIgnoreCase)) return -1;
        try
        {
            var start = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "msiexec.exe"));
            start.ArgumentList.Add("/i");
            start.ArgumentList.Add(file);
            start.ArgumentList.Add("/norestart");
            using var installer = Process.Start(start);
            if (installer == null) return -1;
            Installing = true;
            return 1;
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "未能安装更新");
            return -1;
        }
    }

    internal static void Stop()
    {
        if (feed != null) win_sparkle_cleanup();
        feed = null;
    }

    internal static async void Check()
    {
        if (showing || Installing) return;
        showing = true;
        bool openedUpdater = false;
        var window = Dialog("正在检查更新…", 360);
        var body = new StackPanel { Margin = new(20) };
        window.Content = body;
        using var cancel = new CancellationTokenSource();
        window.Closed += (_, _) => cancel.Cancel();
        try
        {
            var source = Engine.Send("softwareUpdate");
            string current = source.S("current");
            body.Add(Text($"APlus Project {current}  ·  GitHub Releases", 13, Ink, true));
            body.Add(new ProgressBar { Height = 6, IsIndeterminate = true, Margin = new(0, 18, 0, 14) });
            body.Add(Btn("取消", window.Close)).HorizontalAlignment = HorizontalAlignment.Right;
            window.Show();
            using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(20) };
            http.DefaultRequestHeaders.UserAgent.ParseAdd("APlus-Project/" + current);
            string releases = await http.GetStringAsync(source.S("index"), cancel.Token);
            if (cancel.IsCancellationRequested) return;
            var result = Engine.Send("softwareUpdate", new O { ["releases"] = releases }).Obj("update");
            window.Close();
            string url = result.S("feed");
            if (url == "") { Alert(result.S("message") + "\nAPlus Project " + current); return; }

            string installed = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "APlus Project");
            if (!Path.TrimEndingDirectorySeparator(BaseDir).Equals(installed, StringComparison.OrdinalIgnoreCase) &&
                !Confirm("当前从便携目录运行。更新将安装到当前用户的开始菜单，保留原便携目录。是否继续？")) return;
            if (feed != url)
            {
                Stop();
                using var key = new StreamReader(typeof(SoftwareUpdate).Assembly.GetManifestResourceStream("APlus.UpdateKey.txt")!);
                if (win_sparkle_set_eddsa_public_key(key.ReadToEnd().Trim()) != 1)
                    throw new InvalidDataException("更新验证公钥不可用。");
                win_sparkle_set_app_details("APlus Project", "APlus Project", current);
                win_sparkle_set_appcast_url(url);
                win_sparkle_set_automatic_check_for_updates(0);
                win_sparkle_set_can_shutdown_callback(ready);
                win_sparkle_set_user_run_installer_callback(install);
                win_sparkle_set_shutdown_request_callback(shutdown);
                win_sparkle_set_update_dismissed_callback(dismissed);
                win_sparkle_init();
                feed = url;
            }
            win_sparkle_check_update_with_ui();
            openedUpdater = true;
        }
        catch (OperationCanceledException) when (cancel.IsCancellationRequested) { }
        catch (Exception error) { Alert("未能检查更新。\n" + error.Message); }
        finally
        {
            if (window.IsVisible) window.Close();
            if (!openedUpdater) showing = false;
        }
    }
}
