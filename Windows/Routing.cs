using System.IO.Pipes;
namespace APlus;

static class Routing
{
    static string PipeName => "APlusProject.Windows." + Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(Encoding.UTF8.GetBytes(Home.ToLowerInvariant())))[..20];
    internal static bool Forward(string[] args)
    {
        var files = args.Where(File.Exists).Select(Path.GetFullPath).ToArray();
        if (files.Length == 0 || files.Any(f => !Valid(f))) return false;
        try
        {
            using var connection = new NamedPipeClientStream(".", PipeName, PipeDirection.InOut, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
            connection.Connect(180);
            using var send = new StreamWriter(connection, new UTF8Encoding(false), leaveOpen: true) { AutoFlush = true };
            send.WriteLine(JsonSerializer.Serialize(files));
            using var reply = new StreamReader(connection); return reply.ReadLineAsync().WaitAsync(TimeSpan.FromSeconds(2)).GetAwaiter().GetResult() == "received";
        }
        catch { return false; }
    }
    static bool Valid(string path) => Path.IsPathFullyQualified(path) && Path.GetExtension(path).ToLowerInvariant() is ".aproj" or ".planline";
    internal static void Listen(Application app)
    {
        var cancel = new CancellationTokenSource();
        app.Exit += (_, _) => cancel.Cancel();
        _ = System.Threading.Tasks.Task.Run(async () =>
        {
            while (!cancel.IsCancellationRequested)
            {
                try
                {
                    using var pipe = new NamedPipeServerStream(PipeName, PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
                    await pipe.WaitForConnectionAsync(cancel.Token);
                    using var read = new StreamReader(pipe, leaveOpen: true);
                    var line = await read.ReadLineAsync(cancel.Token).AsTask().WaitAsync(TimeSpan.FromSeconds(5));
                    if (line == null || line.Length > 262144) continue;
                    var files = JsonSerializer.Deserialize<string[]>(line);
                    if (files == null || files.Any(f => !Valid(f))) continue;
                    using var send = new StreamWriter(pipe, new UTF8Encoding(false), leaveOpen: true) { AutoFlush = true };
                    send.WriteLine("received");
                    _ = app.Dispatcher.BeginInvoke(() =>
                    {
                        var windows = app.Windows.OfType<Shell>().ToList();
                        var window = windows.FirstOrDefault(w => w.IsActive) ?? windows.FirstOrDefault();
                        if (window == null) return;
                        if (window.WindowState == WindowState.Minimized) window.WindowState = WindowState.Normal;
                        window.Activate();
                        foreach (var f in files) Run(() => window.Open(f));
                    });
                }
                catch (OperationCanceledException) { break; }
                catch (IOException) { await System.Threading.Tasks.Task.Delay(350); }
                catch (TimeoutException) { }
                catch (JsonException) { }
            }
        });
    }
}
