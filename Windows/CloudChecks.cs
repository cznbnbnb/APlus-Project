using System.Threading;
using System.Threading.Tasks;
using Event=APlus.DiagnosticLog.Event;

namespace APlus;
static partial class Checks
{
    static void CloudChecks(Shell shell,Action<bool,string> pass,Action<Window,string> capture){
        var directory=new O{["name"]="计划列表",["book"]="https://example.feishu.cn/base/Example",
            ["tables"]=new A(Enumerable.Range(1,15).Select(i=>new O{["id"]="tbl"+i,["name"]="项目 "+i,["count"]=i,
                ["url"]="https://example.feishu.cn/base/Example?table=tbl"+i}).ToArray())};
        string[]? selected=null;
        Inspect(()=>selected=Editor.ChooseTable(directory,false),window=>{
            var list=Visuals<ListBox>(window).Single();
            pass(list.SelectedIndex==-1 && list.Items.Count==15,"Base root picker has no implicit first table");
            var search=Visuals<TextBox>(window).Single();
            search.Text="15";list.SelectedIndex=0;
            search.Clear();window.UpdateLayout();
            pass(list.SelectedIndex==14,"Filter and unfilter preserve the selected table ID");
            capture(window,"feishu-tables");Click(window,"下一步");
        });
        pass(selected is ["--append-to","https://example.feishu.cn/base/Example?table=tbl15"],"Only the explicitly selected table is returned");
        directory["selectedID"]="tbl8";
        Inspect(()=>selected=Editor.ChooseTable(directory,true),window=>{
            pass(Visuals<ListBox>(window).Single().SelectedIndex==7,"URL preselects the indicated table");
            Click(window,"取消");
        });
        pass(selected==null,"Cancelled table picker returns no sync operation");
        string Scopes(bool contacts)=>Engine.Send("feishuScopes",new O{["people"]=contacts}).S("scopes");
        var basic=Scopes(false);
        pass(!basic.Contains("contact:") && basic.Contains("base:record:update") &&
            Scopes(true)==basic+" contact:user:search","Project owner scope is optional and matches the shared login");
        var opened=0;
        var events=new FeishuTool.LoginEvents(false,_=>opened++);
        events.Receive("""{"event":"device_authorization","verification_uri_complete":"https://feishu.cn.invalid/auth"}""");
        events.Receive("""{"event":"device_authorization","verification_uri_complete":"https://accounts.feishu.cn/device"}""");
        events.Receive("""{"event":"authorization_complete","missing":["contact:user:search"]}""");
        pass(events.ContactMissing && !events.OtherMissing && opened==1,"Only trusted sign-in links and explicit partial grants");
        var fake=new O{["openId"]="ou_synthetic",["userName"]="演示账号",["available"]=true,["scope"]=basic};
        pass(FeishuTool.Available(fake)&&!FeishuTool.HasContact(fake),"Table access does not imply contact search");
        var gate=new TaskCompletionSource<O>(TaskCreationOptions.RunContinuationsAsynchronously);
        var login=FeishuSignIn.Create(true,ct=>gate.Task.WaitAsync(ct));
        login.Show();login.UpdateLayout();
        try{
            int pulses=0;
            var timer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(30)};
            timer.Tick+=(_,_)=>pulses++;timer.Start();
            MotionSample.Wait(()=>pulses>=8,2);timer.Stop();
            pass(shell.IsEnabled && pulses>=8 && Visuals<ProgressBar>(login).Any(b=>b.IsVisible)
                && Visuals<CheckBox>(login).Single().IsChecked==true,"Main dispatcher remains responsive during delayed sign-in");
            gate.SetResult(fake);
            MotionSample.Wait(()=>Visuals<TextBlock>(login).Any(t=>t.Text.StartsWith("已登录")),3);
            pass(Visuals<TextBlock>(login).Any(t=>t.Text.Contains("尚未获得人员搜索权限")),"Missing contact permission shown after login");
            capture(login,"signin-contact");
        }finally{login.Close();}
        CancellationToken waiting=default;
        var check=FeishuSignIn.Create(false,ct=>{waiting=ct;return Task.Delay(30000,ct).ContinueWith(_=>fake,ct);});
        check.Show();check.UpdateLayout();check.Close();
        pass(waiting.IsCancellationRequested && shell.IsEnabled,"Closing sign-in cancels outstanding status request");
        var powershell=Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe");
        var slow=Engine.Start(powershell,"-NoProfile","-NonInteractive","-WindowStyle","Hidden","-Command","Start-Sleep -Seconds 30");
        var stalled=Task.Run(()=>FeishuTool.Read(slow,CancellationToken.None,1,null,false));
        MotionSample.Wait(()=>stalled.IsCompleted,6);
        pass(stalled.IsCompleted && stalled.Exception?.InnerException is TimeoutException,"Silent helper pipe times out and releases the login window");
        var trace=Path.Combine(Home,"Windows","diagnostics.log");
        File.AppendAllText(trace,"\n2026-12-01T00:00:00Z ou_synthetic 1\nhttps://invalid.example?token=private\n");
        DiagnosticLog.Record(Event.ContactDenied,28);
        var log=DiagnosticLog.Snapshot();
        pass(log.Contains("ContactDenied 28") && !log.Contains("ou_") && !log.Contains("private") &&
            !log.Contains("演示账号") && !log.Contains(Home),"Feedback diagnostics contain only allowlisted events");
        const string link="https://sharetronic.feishu.cn/share/base/form/shrExample";
        var feedback=FeedbackForm.Create(link);
        feedback.Show();feedback.UpdateLayout();
        try{
            var attach=Visuals<CheckBox>(feedback).Single();
            var preview=Visuals<TextBox>(feedback).Single(t=>t.IsReadOnly);
            pass(attach.IsChecked==false && !preview.IsVisible,"Feedback starts without a log");
            Visuals<TextBox>(feedback).Single(t=>!t.IsReadOnly).Text="登录后同步提示缺少人员权限";
            attach.IsChecked=true;feedback.UpdateLayout();
            pass(preview.IsVisible && preview.Text.Replace("\r\n","\n")==log,"Opt-in preview equals submitted log");
            capture(feedback,"feedback-log");
            attach.IsChecked=false;
            pass(preview.Visibility==Visibility.Collapsed,"Unchecking removes the attachment");
        }finally{feedback.Close();}
        var form=JsonNode.Parse("""
        {"ok":true,"identity":"user","data":{"base_token":"MockBase","questions":[
          {"type":"text","id":"fld1","title":"遇到了什么问题，或希望改进什么？"},
          {"type":"select","id":"fld2","title":"这条反馈属于哪一类？","options":[{"name":"功能异常"}]},
          {"type":"select","id":"fld3","title":"你用的是哪种系统？","options":[{"name":"Windows"}]},
          {"type":"text","id":"fld4","title":"软件版本"},
          {"type":"attachment","id":"fld5","title":"补充截图或录屏","accepted_file_types":[]}]}}
        """)!.AsObject();
        foreach(bool include in new[]{false,true}){
            int calls=0;string? temp=null;bool correct=false;
            Task<string> Request(string[] args,CancellationToken cancel,int seconds,string? dir){
                calls++;
                if(args[1]=="+form-detail")return Task.FromResult(form.ToJsonString());
                temp=dir!;
                var payload=JsonNode.Parse(File.ReadAllText(Path.Combine(temp,"submission.json")))!.AsObject();
                var path=Path.Combine(temp,DiagnosticLog.FileName);
                correct=args[1]=="+form-submit" && args.Contains("--yes") && args.Contains("@submission.json")
                    && !string.Join(" ",args).Contains("复测样例") && payload.Obj("fields").S("fld1")=="复测样例"
                    && (payload["attachments"]!=null)==include && args.Contains("--base-token")==include
                    && File.Exists(path)==include && (!include || File.ReadAllText(path)==log);
                return Task.FromResult("""{"ok":true,"identity":"user","data":{"can_submit_again":true}}""");
            }
            var send=FeedbackForm.Submit(link,"复测样例","功能异常",include?log:null,CancellationToken.None,Request);
            MotionSample.Wait(()=>send.IsCompleted,5);send.GetAwaiter().GetResult();
            pass(calls==2 && correct && temp!=null && !Directory.Exists(temp),
                "Mock form reads schema first, cleans temporary data, attachment="+include);
        }
        int writes=0;string? failedPath=null;
        var failed=FeedbackForm.Submit(link,"失败复测","功能异常",log,CancellationToken.None,(args,ct,sec,dir)=>{
            if(args[1]=="+form-detail")return Task.FromResult(form.ToJsonString());
            writes++;failedPath=dir;throw new TimeoutException();
        });
        MotionSample.Wait(()=>failed.IsCompleted,5);
        pass(failed.Exception?.InnerException is TimeoutException && writes==1 && failedPath!=null && !Directory.Exists(failedPath),
            "Ambiguous submission cleaned up with no automatic retry");
    }
}
