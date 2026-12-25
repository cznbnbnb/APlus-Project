using System.Threading;
using System.Threading.Tasks;

namespace APlus;

// The helper uses the application's own user profile. A slow network, browser
// launch or token refresh must never occupy WPF's dispatcher or the edit engine.
static class FeishuTool
{
    internal static ProcessStartInfo Options(string[] args,string? folder=null){
        var profile=Path.Combine(Home,"Feishu");
        Directory.CreateDirectory(profile);
        var options=Engine.Start("lark-cli.exe",args);
        options.WorkingDirectory=folder??profile;
        options.Environment.Clear();
        options.Environment["SystemRoot"]=Environment.GetEnvironmentVariable("SystemRoot");
        foreach(string key in new[]{"HOME","USERPROFILE","LOCALAPPDATA","APPDATA","LARKSUITE_CLI_CONFIG_DIR"})
            options.Environment[key]=profile;
        options.Environment["TEMP"]=options.Environment["TMP"]=Path.GetTempPath();
        options.Environment["LARKSUITE_CLI_NO_UPDATE_NOTIFIER"]="1";
        options.Environment["LARKSUITE_CLI_NO_SKILLS_NOTIFIER"]="1";
        return options;
    }
    internal static Task<string> Run(string[] args,CancellationToken cancel,int seconds,string? folder=null,Action<string>? receive=null)
        =>Task.Run(()=>Read(Options(args,folder),cancel,seconds,receive,args[0]=="config"),cancel);

    internal static async Task<string> Read(ProcessStartInfo options,CancellationToken cancel,int seconds,Action<string>? receive,bool registration){
        using var limit=CancellationTokenSource.CreateLinkedTokenSource(cancel);
        limit.CancelAfter(TimeSpan.FromSeconds(seconds));
        var token=limit.Token;
        token.ThrowIfCancellationRequested();
        using var process=Process.Start(options)??throw new IOException("无法启动飞书组件。");
        // A helper that never writes a newline can leave a Windows pipe read
        // pending. Terminate our helper to unblock both readers on cancellation.
        void Stop(){
            try{if(!process.HasExited)process.Kill();}
            catch(InvalidOperationException){}catch(System.ComponentModel.Win32Exception){}
        }
        using var stop=token.Register(Stop);
        try{
            process.StandardInput.Close();
            var reader=registration?process.StandardError:process.StandardOutput;
            var drain=(registration?process.StandardOutput:process.StandardError).BaseStream.CopyToAsync(Stream.Null,token);
            var output=new StringBuilder();
            while(await reader.ReadLineAsync(token).ConfigureAwait(false) is string line){
                token.ThrowIfCancellationRequested();
                if(receive!=null)receive(line);
                else output.AppendLine(line);
            }
            await process.WaitForExitAsync(token).ConfigureAwait(false);
            await drain.ConfigureAwait(false);
            token.ThrowIfCancellationRequested();
            if(process.ExitCode!=0)throw new IOException("飞书未完成操作。");
            return output.ToString();
        }catch(OperationCanceledException) when(!cancel.IsCancellationRequested){
            throw new TimeoutException("飞书响应超时。");
        }finally{Stop();}
    }
    internal static async Task<O> Status(CancellationToken token){
        if(!File.Exists(Path.Combine(Home,"Feishu","config.json")))return new O();
        var raw=await Run(["auth","status","--json"],token,20);
        var state=JsonNode.Parse(raw)?.AsObject()??throw new InvalidDataException();
        return state.Obj("identities").Obj("user");
    }
    internal static bool Available(O user)=>user.B("available") && user.S("openId")!="";
    internal static bool HasContact(O user)=>user["scope"] is A scopes
        ? scopes.Any(x=>x?.ToString()=="contact:user:search")
        : user.S("scope").Split([' ',',','\n','\t'],StringSplitOptions.RemoveEmptyEntries).Contains("contact:user:search");

    internal static bool TrustedLink(string url,bool register){
        return Uri.TryCreate(url,UriKind.Absolute,out var u) && u.Scheme=="https" && u.IsDefaultPort && u.UserInfo=="" &&
            new[]{"feishu.cn","larksuite.com"}.Any(host=>u.Host==host||u.Host.EndsWith("."+host,StringComparison.OrdinalIgnoreCase)) &&
            (!register || u.AbsolutePath=="/page/cli" && u.Query.Contains("user_code="));
    }
    internal sealed class LoginEvents(bool register,Action<string> open){
        internal bool Sent {get;private set;}
        internal bool ContactMissing {get;private set;}
        internal bool OtherMissing {get;private set;}
        internal bool Denied {get;private set;}
        internal void Receive(string line){
            string url=line.Trim();
            if(!register){
                O evt;
                try{if(JsonNode.Parse(line) is not O value)return; evt=value;}catch(JsonException){return;}
                switch(evt.S("event")){
                    case "authorization_complete":
                        foreach(var name in evt.Arr("missing")){
                            if(name?.ToString()=="contact:user:search")ContactMissing=true;
                            else OtherMissing=true;
                        }
                        return;
                    case "authorization_failed": Denied=true;return;
                    case "device_authorization":url=evt.S("verification_uri_complete");break;
                    default:return;
                }
            }
            if(!Sent && TrustedLink(url,register)){Sent=true;open(url);}
        }
    }
}
