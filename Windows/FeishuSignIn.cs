using System.Threading;
using System.Threading.Tasks;
using Event = APlus.DiagnosticLog.Event;

namespace APlus;

static class FeishuSignIn
{
    static Window? active;
    internal static void Show(bool people){
        if(active!=null){active.Activate();return;}
        active=Create(people,FeishuTool.Status);
        active.Closed+=(_,_)=>active=null;
        active.Show();
    }

    internal static Window Create(bool people,Func<CancellationToken,Task<O>> status){
        var w=Dialog("飞书账号",465);
        var panel=new StackPanel{Margin=new(22,18,22,18)};
        w.Content=panel;
        var title=panel.Add(Text("正在检查登录状态…",16,Ink,true));
        title.TextWrapping=TextWrapping.Wrap;
        var tip=panel.Add(Text("",13,Sub));
        tip.TextWrapping=TextWrapping.Wrap;tip.Margin=new(0,8,0,12);
        var waiting=panel.Add(new ProgressBar{Height=4,IsIndeterminate=SystemParameters.ClientAreaAnimation,Value=50});
        var contacts=panel.Add(new CheckBox{Content="允许搜索飞书人员，用于匹配项目责任人",Foreground=Ink,IsChecked=people,Margin=new(0,15,0,15)});
        var row=panel.Add(Row());row.HorizontalAlignment=HorizontalAlignment.Right;
        var cancel=new CancellationTokenSource();
        bool busy=false,online=false;
        Border signOut=null!,signIn=null!,close=null!;
        signOut=row.Add(Btn("退出账号",()=>{if(Confirm("退出当前设备的飞书账号？项目绑定将保留。"))Begin("logout");}));
        close=row.Add(Btn("关闭",w.Close));
        signIn=row.Add(Btn("登录或重新授权",()=>Begin("login"),"",1));
        void Enable(bool value){
            busy=!value;
            signIn.IsEnabled=value;contacts.IsEnabled=value;signOut.IsEnabled=value;
            signOut.Visibility=online?Visibility.Visible:Visibility.Collapsed;
            waiting.Visibility=value?Visibility.Collapsed:Visibility.Visible;
            close.ToolTip=value?"关闭":"关闭并取消当前操作";
        }
        async void Begin(string mode){
            if(busy)return;
            Enable(false);
            var clock=Stopwatch.StartNew();
            bool request=contacts.IsChecked==true;
            var token=cancel.Token;
            var progress=new Progress<string>(s=>{if(busy&&w.IsVisible)tip.Text=s;});
            bool login=mode=="login";
            DiagnosticLog.Record(login?Event.LoginStart:Event.StatusCheck);
            tip.Foreground=Sub;
            tip.Text="可以继续编辑项目。关闭此窗口将取消等待。";
            try{
                FeishuTool.LoginEvents? auth=null;
                if(login){
                    title.Text="正在获取飞书授权链接…";
                    if(request)DiagnosticLog.Record(Event.ContactRequested);
                    var scopes=await Task.Run(()=>Engine.Send("feishuScopes",new O{["people"]=request}).S("scopes"),token);
                    if(scopes.Length==0)throw new InvalidDataException();
                    var setup=!File.Exists(Path.Combine(Home,"Feishu","config.json"));
                    foreach(bool register in setup?new[]{true,false}:new[]{false}){
                        token.ThrowIfCancellationRequested();
                        title.Text=register?"正在接入飞书…":"正在登录飞书…";
                        auth=new FeishuTool.LoginEvents(register,url=>{
                            token.ThrowIfCancellationRequested();
                            ((IProgress<string>)progress).Report("请在浏览器中授权。等待期间可以继续使用项目窗口。");
                            Launch(url);
                        });
                        string[] args=register?["config","init","--new","--brand","feishu","--lang","zh"]
                                              :["auth","login","--scope",scopes,"--json"];
                        try {await FeishuTool.Run(args,token,240,receive:auth.Receive);}
                        catch(IOException) when(auth.Sent && (auth.ContactMissing||auth.OtherMissing)){ }
                        if(!auth.Sent||auth.Denied)throw new IOException();
                    }
                    title.Text="正在核对授权结果…";
                }else if(mode=="logout"){
                    title.Text="正在退出飞书…";
                    var raw=await FeishuTool.Run(["auth","logout","--json"],token,20);
                    if(JsonNode.Parse(raw)?.B("ok")!=true)throw new IOException();
                }
                var user=await status(token);
                token.ThrowIfCancellationRequested();
                online=FeishuTool.Available(user);
                if((login&&!online) || (mode=="logout"&&online))throw new IOException();
                bool hasPeople=FeishuTool.HasContact(user);
                bool missing=request && (auth?.ContactMissing==true || (user["scope"]!=null&&!hasPeople));
                if(mode=="check"&&hasPeople)contacts.IsChecked=true;
                title.Text=online?"已登录  "+user.S("userName","飞书用户"):"尚未登录";
                if(online && (missing || auth?.OtherMissing==true)){
                    tip.Foreground=Risk;
                    tip.Text=missing?"尚未获得人员搜索权限。请勾选下方选项并重新授权。若组织未开放，可在同步时保留待匹配姓名。"
                        :"部分表格权限未获批准，请重新授权或联系组织管理员。";
                    DiagnosticLog.Record(missing?Event.ContactDenied:Event.LoginIncomplete,clock.ElapsedMilliseconds);
                }else{
                    tip.Text=online?(login?"授权完成。请回到项目重新同步。":"同步时使用此账号。登录不会上传项目。")
                        :"仅在确认同步后上传项目。登录期间可以继续编辑。";
                    DiagnosticLog.Record(login?Event.LoginSuccess:online?Event.SignedIn:Event.SignedOut,clock.ElapsedMilliseconds);
                }
            }catch(OperationCanceledException) when(token.IsCancellationRequested){
                DiagnosticLog.Record(Event.LoginCancelled,clock.ElapsedMilliseconds);
            }catch(Exception ex){
                bool timedOut=ex is TimeoutException;
                DiagnosticLog.Record(timedOut?Event.LoginTimeout:Event.LoginFailed,clock.ElapsedMilliseconds);
                title.Text=timedOut?"等待飞书超时":mode=="check"?"无法确认登录状态":login?"授权未完成":"未确认退出";
                tip.Foreground=Risk;
                tip.Text="请检查网络后重试。若飞书提示权限未开通，请联系组织管理员。";
            }finally{
                if(!token.IsCancellationRequested)Enable(true);
            }
        }
        w.Loaded+=(_,_)=>Begin("check");
        w.Closed+=(_,_)=>{cancel.Cancel();cancel.Dispose();};
        w.PreviewKeyDown+=(_,e)=>{if(e.Key==Key.Escape)w.Close();};
        return w;
    }
}
