global using System.IO;
global using System.Diagnostics;
global using System.Globalization;
global using System.Text;
global using System.Text.Json;
global using System.Text.Json.Nodes;
global using System.Windows;
global using System.Windows.Controls;
global using System.Windows.Input;
global using System.Windows.Media;
global using System.Windows.Media.Imaging;
global using System.Windows.Threading;
global using O = System.Text.Json.Nodes.JsonObject;
global using A = System.Text.Json.Nodes.JsonArray;
global using static APlus.Helpers;
global using static APlus.UI;
using System.IO.Compression;

namespace APlus;

static class Helpers
{
    internal static string BaseDir = AppContext.BaseDirectory;
    internal static string Home = Environment.GetEnvironmentVariable("APLUS_PROJECT_HOME") ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "APlus Project");
    internal static string S(this JsonNode? n, string key, string fallback = "") => n?[key]?.ToString() ?? fallback;
    internal static int I(this JsonNode? n, string key, int fallback = 0) => int.TryParse(n.S(key), out int i) ? i : fallback;
    internal static bool B(this JsonNode? n, string key, bool fallback = false) => bool.TryParse(n.S(key), out bool b) ? b : fallback;
    internal static A Arr(this JsonNode? n, string key) => n?[key] as A ?? new A();
    internal static IEnumerable<O> List(this JsonNode? n, string key) => n.Arr(key).OfType<O>();
    internal static O Obj(this JsonNode? n, string key) => n?[key] as O ?? new O();
    internal static O Copy(this O n) => (O)n.DeepClone();
    internal static string Iso(this DateTime date) => date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
    internal static DateTime Day(this JsonNode? n, string key, DateTime fallback = default) => DateTime.TryParse(n.S(key), out var d) ? d.Date : fallback;
    internal static O Edit(string op, int? id = null, params string[] fields)
    {
        O pairs = new(); for (int i = 0; i + 1 < fields.Length; i += 2) pairs[fields[i]] = fields[i + 1];
        return new O { ["op"] = op, ["id"] = id, ["fields"] = pairs };
    }
    internal static void Atomic(string path, string content)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var tmp = path + "." + Guid.NewGuid() + ".tmp";
        try { File.WriteAllText(tmp, content); File.Move(tmp, path, true); } finally { File.Delete(tmp); }
    }
    internal static void Launch(string path) => Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });
    internal static string Pretty(JsonNode n) => n.ToJsonString(new JsonSerializerOptions { WriteIndented = true, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping, TypeInfoResolver = new System.Text.Json.Serialization.Metadata.DefaultJsonTypeInfoResolver() });
}
static class Engine
{
    internal static ProcessStartInfo Start(string exe, params string[] args)
    {
        var p = new ProcessStartInfo(Path.Combine(BaseDir, exe)) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardError = true, RedirectStandardInput = true, RedirectStandardOutput = true, StandardInputEncoding = new UTF8Encoding(false), StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8 };
        foreach (string arg in args) p.ArgumentList.Add(arg);
        return p;
    }
    internal static (double wait,double parse) LastTimings;
    static Process? server;
    static readonly object mutex = new();
    public static void Stop()
    {
        if (server is { HasExited: false }) { server.StandardInput.Close(); if (!server.WaitForExit(1500)) server.Kill(); }
        server?.Dispose(); server = null;
    }
    public static O Send(string action, O? input = null)
    {
        lock (mutex)
        {
            if (server == null || server.HasExited)
            {
                server = Process.Start(Start("aplus-project.exe", "--desktop"))!;
                server.BeginErrorReadLine();
            }
            var timing=Stopwatch.StartNew();
            input ??= new O(); input["action"] = action;
            server.StandardInput.WriteLine(input.ToJsonString()); server.StandardInput.Flush();
            string? response = server.StandardOutput.ReadLine();
            if (response == null) throw new IOException("排期进程意外退出，请重试。");
            double wait=timing.Elapsed.TotalMilliseconds;
            var json = JsonNode.Parse(response)!.AsObject();
            LastTimings=(wait,timing.Elapsed.TotalMilliseconds-wait);
            if (!json.B("ok") && json.S("code") is not ("nonwork" or "conflict")) throw new InvalidOperationException(json.S("error"));
            return json;
        }
    }
    public static O Cli(params string[] args)
    {
        using var p = Process.Start(Start("aplus-project.exe", args))!;
        var output = p.StandardOutput.ReadToEndAsync(); var error = p.StandardError.ReadToEndAsync();
        p.StandardInput.Close(); p.WaitForExit();
        var raw = p.ExitCode == 0 ? output.Result : error.Result;
        O json; try { json = JsonNode.Parse(raw)!.AsObject(); } catch { throw new IOException(raw.Length > 0 ? raw : "命令未返回数据。"); }
        if (!json.B("ok")) throw new CommandFailure(json.S("code"),json.S("error", "操作失败"));
        return json;
    }
}
sealed class CommandFailure(string code,string message):IOException(message)
{
    public string Code {get;}=code;
}
static class Program
{
    [STAThread]
    public static int Main(string[] args)
    {
        try
        {
            if (args.FirstOrDefault() == "--zip-read")
            {
                using var zip = ZipFile.OpenRead(args[1]);
                if (args[3] == "-") File.WriteAllLines(args[2], zip.Entries.Select(e => e.FullName));
                else
                {
                    var e = zip.GetEntry(args[3]) ?? throw new IOException("工作簿缺少 " + args[3]);
                    if (e.Length > 256 * 1024 * 1024) throw new IOException("工作表过大。");
                    e.ExtractToFile(args[2]);
                }
                return 0;
            }
            if (args.FirstOrDefault() == "--zip-write")
            {
                var files = Directory.GetFiles(args[1], "*", SearchOption.AllDirectories);
                using var zip = ZipFile.Open(args[2], ZipArchiveMode.Create);
                foreach (string f in files) zip.CreateEntryFromFile(f, Path.GetRelativePath(args[1], f).Replace('\\', '/'));
                return 0;
            }
            if (args.FirstOrDefault() == "--pdf") { Report.Write(JsonNode.Parse(File.ReadAllText(args[1]))!.AsObject(), args[2]); return 0; }
            Directory.CreateDirectory(Home);
            var app = new Application();
            if (args.FirstOrDefault() == "--test-ui" && Environment.GetEnvironmentVariable("APLUS_PROJECT_HOME") != null) return Checks.Run(args);
            app.DispatcherUnhandledException += (_, e) => { e.Handled = true; DiagnosticLog.Record(DiagnosticLog.Event.AppError); MessageBox.Show(e.Exception.Message, "APlus Project", MessageBoxButton.OK, MessageBoxImage.Warning); };
            if (Routing.Forward(args)) return 0;
            DiagnosticLog.Record(DiagnosticLog.Event.Start);
            UI.LoadSettings();
            app.Deactivated+=(_,_)=>Shell.ForegroundFile="";
            app.Activated+=(_,_)=>UI.ReadSystemAppearance();
            Microsoft.Win32.UserPreferenceChangedEventHandler changed=(_,_)=>{
                if(!app.Dispatcher.HasShutdownStarted)app.Dispatcher.BeginInvoke(UI.ReadSystemAppearance);
            };
            Microsoft.Win32.SystemEvents.UserPreferenceChanged+=changed;
            app.Exit+=(_,_)=>Microsoft.Win32.SystemEvents.UserPreferenceChanged-=changed;
            Routing.Listen(app);
            var shell = new Shell();
            shell.Loaded += (_, _) => { shell.Startup(args); SoftwareUpdate.Start(); };
            return app.Run(shell);
        }
        catch (Exception ex)
        {
            if (args.FirstOrDefault()?.StartsWith("--") != true) { DiagnosticLog.Record(DiagnosticLog.Event.AppError); MessageBox.Show(ex.Message, "APlus Project"); }
            else { Directory.CreateDirectory(Home); File.WriteAllText(Path.Combine(Home, "last-error.txt"), ex.ToString()); }
            return 1;
        }
        finally { SoftwareUpdate.Stop(); Engine.Stop(); }
    }
}
