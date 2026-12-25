namespace APlus;

// Only enumerated events are recorded. Never persist exception messages, project
// content, paths, account data, URLs or helper output in a feedback attachment.
static class DiagnosticLog
{
    internal const string FileName="APlus-Diagnostics.txt";
    internal enum Event {
        Start, AppError, StatusCheck, SignedIn, SignedOut, LoginStart, LoginFailed, LoginCancelled,
        LoginTimeout, LoginIncomplete, LoginSuccess, ContactRequested, ContactDenied, OwnersDeferred,
        SyncStart, SyncSuccess, SyncCancelled, SyncFailed, SyncOffline, TableDenied, WrongAccount,
        SessionExpired, ConfigError, TableScope, VerificationFailed, FeedbackFailed, FeedbackSent
    }
    const int Limit=40;
    static readonly object gate=new();
    static string StorePath=>Path.Combine(Home,"Windows","diagnostics.log");
    static IEnumerable<string> Read(){
        var source=new FileInfo(StorePath);
        if(!source.Exists || source.Length>16384)return [];
        return File.ReadAllLines(source.FullName).Where(Valid).TakeLast(Limit);
    }
    static bool Valid(string line){
        var fields=line.Split(' ');
        return fields.Length==3 &&
            DateTime.TryParseExact(fields[0],"yyyy-MM-ddTHH:mm:ssZ",CultureInfo.InvariantCulture,DateTimeStyles.None,out _) &&
            Enum.TryParse<Event>(fields[1],out var kind) && Enum.IsDefined(kind) && kind.ToString()==fields[1] &&
            int.TryParse(fields[2],NumberStyles.None,CultureInfo.InvariantCulture,out var ms) && ms<=3600000;
    }
    internal static void Record(Event kind,long ms=0){
        try {
            lock(gate){
                var entry=FormattableString.Invariant($"{DateTime.UtcNow:yyyy-MM-ddTHH:mm:ssZ} {kind} {Math.Clamp(ms,0,3600000)}");
                Atomic(StorePath,string.Join("\n",Read().Append(entry).TakeLast(Limit)));
            }
        } catch(IOException){} catch(UnauthorizedAccessException){}
    }
    internal static string Snapshot(){
        var app=typeof(DiagnosticLog).Assembly.GetName().Version!.ToString(3);
        var header=$"APlus Windows diagnostics v1\nApp {app}\nWindows {Environment.OSVersion.Version.ToString(3)}\nUTC Event Milliseconds\n";
        try {lock(gate)return header+string.Join("\n",Read());}
        catch(IOException){return header;} catch(UnauthorizedAccessException){return header;}
    }
    internal static Event SyncError(string code)=>code switch{
        "feishu_people_scope"=>Event.ContactDenied,
        "feishu_network" or "feishu_people_lookup"=>Event.SyncOffline,
        "feishu_scope"=>Event.TableScope, "feishu_access"=>Event.TableDenied,
        "feishu_account_mismatch"=>Event.WrongAccount, "feishu_signed_out"=>Event.SessionExpired,
        "feishu_cancelled"=>Event.SyncCancelled, "feishu_configuration"=>Event.ConfigError,
        "feishu_verify_failed"=>Event.VerificationFailed,_=>Event.SyncFailed
    };
}
