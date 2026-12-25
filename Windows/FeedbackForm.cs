using Microsoft.Win32;
using System.Threading;
using System.Threading.Tasks;
namespace APlus;

static class FeedbackForm
{
    static readonly string[] Categories=["功能异常","使用不便","功能建议","其他"];
    static string Version=>typeof(FeedbackForm).Assembly.GetName().Version!.ToString(3);

    // Resolve the form just before an explicit submission. Never guess the
    // destination if the owner changes questions or the attachment policy.
    internal static O Payload(O form,string text,string kind,bool includeLog){
        O Question(string title,string type,string? option=null){
            var q=form.List("questions").SingleOrDefault(v=>v.S("title")==title && v.S("type")==type);
            if(q==null || !q.S("id").StartsWith("fld",StringComparison.Ordinal) ||
                (option!=null && !q.List("options").Any(o=>o.S("name")==option)))throw new InvalidDataException();
            return q;
        }
        var fields=new O{
            [Question("遇到了什么问题，或希望改进什么？","text").S("id")]=text,
            [Question("这条反馈属于哪一类？","select",kind).S("id")]=kind,
            [Question("你用的是哪种系统？","select","Windows").S("id")]="Windows",
            [Question("软件版本","text").S("id")]=Version
        };
        var submission=new O{["fields"]=fields};
        if(includeLog){
            var slot=Question("补充截图或录屏","attachment");
            if(slot.Arr("accepted_file_types").Count!=0 || form.S("base_token")=="")throw new InvalidDataException();
            submission["attachments"]=new O{[slot.S("id")]=new A("./"+DiagnosticLog.FileName)};
        }
        return submission;
    }
    internal delegate Task<string> Request(string[] args,CancellationToken cancel,int seconds,string? dir);
    internal static async Task Submit(string link,string text,string kind,string? log,CancellationToken token,Request request){
        var url=new Uri(link);
        if(url.Scheme!="https"||url.Host!="sharetronic.feishu.cn"||!url.AbsolutePath.StartsWith("/share/base/",StringComparison.Ordinal))
            throw new InvalidDataException();
        string share=url.Segments.Last();
        var detail=await request(["base","+form-detail","--as","user","--format","json","--share-token",share],token,20,null);
        var info=JsonNode.Parse(detail) as O;
        if(info==null||!info.B("ok")||info.S("identity")!="user")throw new InvalidDataException();
        var form=info.Obj("data");
        var payload=Payload(form,text,kind,log!=null);
        var dir=Directory.CreateTempSubdirectory("aplus-feedback-");
        string file=Path.Combine(dir.FullName,"submission.json"), attachment=Path.Combine(dir.FullName,DiagnosticLog.FileName);
        try{
            var args=new List<string>{"base","+form-submit","--as","user","--format","json","--share-token",share,"--json","@submission.json"};
            if(log!=null){
                await File.WriteAllTextAsync(attachment,log,token);
                args.AddRange(["--base-token",form.S("base_token")]);
            }
            await File.WriteAllTextAsync(file,payload.ToJsonString(),token);
            token.ThrowIfCancellationRequested();
            // Only the explicit submit button reaches this write. Never retry.
            args.Add("--yes");
            var result=await request(args.ToArray(),token,60,dir.FullName);
            var reply=JsonNode.Parse(result) as O;
            if(reply==null||!reply.B("ok")||reply.S("identity")!="user"||reply.B("dry_run")||reply["data"] is not O)
                throw new IOException();
        }finally{
            try{File.Delete(file);File.Delete(attachment);dir.Delete();}
            catch(IOException){}catch(UnauthorizedAccessException){}
        }
    }
    static bool SaveLog(Window owner,string text){
        var file=new SaveFileDialog{Title="保存诊断日志",Filter="诊断日志|*.txt",FileName=DiagnosticLog.FileName};
        if(file.ShowDialog(owner)!=true)return false;
        Atomic(file.FileName,text);
        return true;
    }
    internal static Window Create(string url){
        var w=Dialog("问题反馈",530);
        var host=new StackPanel{Margin=new(20,16,20,18)};
        w.Content=new ScrollViewer{Content=host,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,MaxHeight=w.MaxHeight-52};
        var header=host.Add(Row());
        header.Add(Text("反馈类型",13,Ink,true)).Margin=new(0,0,10,0);
        var category=header.Add(Editor.Choices(Categories,0,137));
        header.Add(Text("Windows   ·   "+Version,12,Sub)).Margin=new(16,0,0,0);
        host.Add(Text("遇到了什么问题，或希望改进什么？",13,Ink,true)).Margin=new(0,14,0,8);
        var description=host.Add(Input());description.Height=100;description.TextWrapping=TextWrapping.Wrap;
        description.AcceptsReturn=true;description.VerticalContentAlignment=VerticalAlignment.Top;
        description.VerticalScrollBarVisibility=ScrollBarVisibility.Auto;description.MaxLength=3000;
        System.Windows.Automation.AutomationProperties.SetName(description,"反馈内容");
        var log=DiagnosticLog.Snapshot();
        var opts=host.Add(new DockPanel{Margin=new(0,10,0,0)});
        var save=opts.Add(Btn("导出日志",()=>SaveLog(w,log),"",2),Dock.Right);
        var attach=opts.Add(new CheckBox{Content="附上诊断日志（可选）",IsChecked=false,Foreground=Ink,VerticalAlignment=VerticalAlignment.Center});
        var info=host.Add(Text("只记录软件和系统版本、时间、操作结果与耗时，不包含账号、项目内容或文件路径。",12,Sub));
        info.TextWrapping=TextWrapping.Wrap;info.Margin=new(0,4,0,10);
        var preview=host.Add(Input(log));preview.Height=124;preview.IsReadOnly=true;
        preview.VerticalScrollBarVisibility=ScrollBarVisibility.Auto;preview.HorizontalScrollBarVisibility=ScrollBarVisibility.Auto;
        preview.VerticalContentAlignment=VerticalAlignment.Top;preview.FontSize=12;preview.Visibility=Visibility.Collapsed;
        System.Windows.Automation.AutomationProperties.SetName(preview,"将要附上的诊断日志");
        attach.Checked+=(_,_)=>{preview.Visibility=Visibility.Visible;preview.ScrollToEnd();};
        attach.Unchecked+=(_,_)=>preview.Visibility=Visibility.Collapsed;
        var note=host.Add(Text("提交会使用当前飞书账号发送至项目反馈表。免登录或需附截图时，可改用网页问卷。",12,Sub));
        note.TextWrapping=TextWrapping.Wrap;note.Margin=new(0,6,0,12);
        var footer=host.Add(new DockPanel());
        var cancel=new CancellationTokenSource();
        bool busy=false;
        var browser=footer.Add(Btn("免登录问卷",()=>{
            if(attach.IsChecked==true){
                if(!Confirm("网页问卷需要手动添加附件。先保存日志，再在问卷的「补充截图或录屏」中选择此文件。是否继续？")||!SaveLog(w,log))return;
            }
            Launch(url);
        },"",2),Dock.Left);
        var buttons=footer.Add(Row());buttons.HorizontalAlignment=HorizontalAlignment.Right;
        buttons.Add(Btn("取消",w.Close));
        Border send=null!;
        send=buttons.Add(Btn("提交反馈",async ()=>{
            string text=description.Text.Trim();
            if(busy||text=="")return;
            busy=true; send.IsEnabled=category.IsEnabled=attach.IsEnabled=browser.IsEnabled=save.IsEnabled=false;
            description.IsReadOnly=true;
            note.Foreground=Sub;note.Text="正在提交，请稍候…";
            bool attempted=false;
            try{
                await Submit(url,text,Categories[category.SelectedIndex],attach.IsChecked==true?log:null,cancel.Token,
                    (args,token,seconds,folder)=>{
                        attempted=args[1]=="+form-submit";
                        return FeishuTool.Run(args,token,seconds,folder);
                    });
                if(cancel.IsCancellationRequested)return;
                DiagnosticLog.Record(DiagnosticLog.Event.FeedbackSent);
                busy=false;w.Close();Alert("反馈已提交，谢谢。");
            }catch(Exception){
                if(cancel.IsCancellationRequested)return;
                DiagnosticLog.Record(DiagnosticLog.Event.FeedbackFailed);
                busy=false;note.Foreground=Risk;
                note.Text=attempted?"未确认是否提交成功，请先在网页问卷检查记录，避免重复提交。"
                    :"无法读取问卷，尚未提交。请检查飞书登录和权限，或使用免登录问卷。";
                send.IsEnabled=category.IsEnabled=attach.IsEnabled=browser.IsEnabled=save.IsEnabled=true;
                description.IsReadOnly=false;
            }
        },"",1));
        send.IsEnabled=false;
        description.TextChanged+=(_,_)=>send.IsEnabled=!busy && !string.IsNullOrWhiteSpace(description.Text);
        w.Closing+=(_,e)=>{
            if(busy&&!w.Dispatcher.HasShutdownStarted&&!Confirm("停止等待反馈结果？已发出的提交可能仍会成功，请先核对提交记录再重试。"))e.Cancel=true;
        };
        w.Closed+=(_,_)=>{cancel.Cancel();cancel.Dispose();};
        w.PreviewKeyDown+=(_,e)=>{if(e.Key==Key.Escape&&!busy)w.Close();};
        return w;
    }
}
