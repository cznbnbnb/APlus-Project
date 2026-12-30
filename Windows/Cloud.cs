using Event = APlus.DiagnosticLog.Event;
namespace APlus;
sealed partial class Editor
{
    bool publishing;
    string syncStatus="";string? syncUrl;
    TextBlock? syncMessage;
    Border? syncStrip;
    void SyncNote(string text,string? url=null){
        syncStatus=text;syncUrl=url;
        if(syncMessage!=null&&syncStrip!=null){
            syncMessage.Text="  "+text;syncStrip.Visibility=text==""?Visibility.Collapsed:Visibility.Visible;
            if(syncStrip.Child is DockPanel p){
                p.Children[0].Visibility=publishing?Visibility.Collapsed:Visibility.Visible;
                p.Children[1].Visibility=url==null?Visibility.Collapsed:Visibility.Visible;
                p.Children[2].Visibility=publishing?Visibility.Visible:Visibility.Collapsed;
            }
        }
    }
    void CloudStrip(){
        var p=new DockPanel();
        syncStrip=this.Add(new Border{Background=Light,Height=32,Child=p},Dock.Bottom);
        p.Add(Btn("关闭",()=>SyncNote("")),Dock.Right);
        p.Add(Btn("打开云表",()=>{if(syncUrl!=null)Launch(syncUrl);}),Dock.Right);
        p.Add(new ProgressBar{Width=68,Height=5,IsIndeterminate=SystemParameters.ClientAreaAnimation,Value=60,Margin=new(10,0,5,0)});
        syncMessage=p.Add(Text("",12,Blue,true));
        SyncNote(syncStatus,syncUrl);
    }

    string Reminder=>"localOnly/"+FilePath.ToUpperInvariant();
    internal bool CheckCloudClose()
    {
        if(publishing){Alert("飞书正在核对本次快照，请等同步结束后再关闭。");return false;}
        if(!State.B("bound") || !State.B("dirtyCloud") || Settings.B(Reminder))return true;
        int n=Pick("飞书尚有未同步的修改",["同步后关闭","仅本次保存在本地","以后此项目仅本地关闭，不再提醒","取消关闭"],"继续",Title+" 已自动保存到本机。");
        if(n==0){Sync(true);return false;}
        if(n==2){Settings[Reminder]=true;Store();}
        return n is 1 or 2;
    }
    void OpenBoundTable()
    {
        if(State.B("bound")&&Uri.TryCreate(State.S("boundURL",syncUrl??""),UriKind.Absolute,out var link)&&link.Scheme=="https")
            Process.Start(new ProcessStartInfo(link.AbsoluteUri){UseShellExecute=true});
        else Alert("此项目尚未绑定可打开的飞书表格。");
    }
    async void BindingDetails(){
        if(!SavedForTools())return;
        var file=FilePath;
        try {
            var result=await System.Threading.Tasks.Task.Run(()=>Engine.Cli("sync",file,"--status"));
            if(IsLoaded && FilePath==file)Info("飞书绑定",Pretty(result));
        }catch(Exception ex){SyncNote("查询绑定失败 · "+ex.Message);}
    }
    void Cloud()=>Pop(("同步当前计划",()=>Sync(false)),("打开已绑定表",OpenBoundTable),("选择多维表格中的数据表…",()=>Sync(false,"choose")),("新建云表并改绑",()=>Sync(false,"--new")),
        ("在其他文件中新建表格",()=>{var url=Ask("在已有文件中新建专用表","飞书链接");if(!string.IsNullOrWhiteSpace(url))Sync(false,"--to",url);}),
        ("重新关联现有多维表格",()=>Sync(false,"restore")),
        ("管理同名责任人",()=>Sync(false,"people")),
        ("查看绑定",BindingDetails),
        ("恢复关闭前同步提醒",()=>{Settings.Remove(Reminder);Store();Status("已恢复关闭提醒");}),
        ("解除绑定",()=>{if(!publishing&&SavedForTools()&&Confirm("只解除本机绑定并保留云表？")){Engine.Send("unbind",new O{["file"]=FilePath});State["bound"]=false;State.Remove("boundURL");syncUrl=null;State["dirtyCloud"]=false;Chrome();}}),
        ("飞书登录与退出",Shell.Account));
    internal static string[]? ChooseTable(O directory,bool restore)
    {
        var tables=directory.List("tables").ToArray();
        var w=PanelWindow(restore?"选择重新关联的数据表":"选择同步到哪张数据表",515,492,out var host);
        host.Add(Text($"{directory.S("name")}    ·    {tables.Length} 张数据表",14,Ink,true),Dock.Top);
        var search=host.Add(Input(),Dock.Top);search.Margin=new(0,10,0,2);
        search.ToolTip="搜索数据表名称";
        System.Windows.Automation.AutomationProperties.SetName(search,"搜索数据表名称");
        var buttons=host.Add(Row(),Dock.Bottom);buttons.HorizontalAlignment=HorizontalAlignment.Right;
        var note=host.Add(Text("",12,Sub),Dock.Bottom);note.Margin=new(0,4,0,14);
        var list=host.Add(Results());
        string[]? answer=null;
        void Accept(){
            if(list.SelectedItem is not ListBoxItem {Tag:O item})return;
            answer=[restore?"--reconnect":"--append-to",item.S("url")];w.DialogResult=true;
        }
        if(!restore)buttons.Add(Btn("新增专用表",()=>{answer=["--to",directory.S("book"),"--base"];w.DialogResult=true;}));
        buttons.Add(Btn("取消",w.Close));
        var next=buttons.Add(Btn(restore?"核对并关联":"下一步",Accept,"",1));
        void Update(){
            next.IsEnabled=list.SelectedIndex>=0;next.Opacity=next.IsEnabled?1:.45;
            note.Text=list.SelectedItem is ListBoxItem {Tag:O item}?$"已选「{item.S("name")}」":
                list.Items.Count==0?(tables.Length==0?"未找到可访问的数据表。":"没有匹配的数据表，请更换关键词。"):"请选择一张数据表。绑定后，点同步就会更新这张表。";
            note.ToolTip=note.Text;
        }
        void Filter(string? id){
            list.Items.Clear();
            foreach(var item in tables.Where(t=>t.S("name").Contains(search.Text.Trim(),StringComparison.CurrentCultureIgnoreCase))){
                var line=new DockPanel{Margin=new(6,4,6,4)};
                line.Add(Text(item["count"]==null?"—":item.I("count")+" 条",12,Sub),Dock.Right);
                line.Add(Text(item.S("name"),13));
                var row=new ListBoxItem{Tag=item,Content=line,ToolTip=item.S("name"),HorizontalContentAlignment=HorizontalAlignment.Stretch};
                list.Items.Add(row);
                if(item.S("id")==id)list.SelectedItem=row;
            }
            Update();
        }
        search.TextChanged+=(_,_)=>Filter(((list.SelectedItem as ListBoxItem)?.Tag as O)?.S("id"));
        list.SelectionChanged+=(_,_)=>Update();
        list.MouseDoubleClick+=(_,e)=>{if(ItemsControl.ContainerFromElement(list,e.OriginalSource as DependencyObject) is ListBoxItem)Accept();};
        Filter(directory.S("selectedID"));
        w.Loaded+=(_,_)=>{search.Focus();if(list.SelectedItem!=null)list.ScrollIntoView(list.SelectedItem);};
        w.PreviewKeyDown+=(_,e)=>{
            if(e.Key==Key.Enter&&Keyboard.FocusedElement is not ActionButton){e.Handled=true;Accept();}
            if(search.IsFocused&&e.Key==Key.Down&&list.Items.Count>0){e.Handled=true;list.Focus();if(list.SelectedIndex<0)list.SelectedIndex=0;}
        };
        return w.ShowDialog()==true?answer:null;
    }
    internal static O? ChooseGroup(O group)
    {
        var people=group.List("candidates").ToList();
        var w=PanelWindow("同名责任人   ·   "+group.S("name"),680,520,out var root);
        var assignments=group.List("tasks").ToArray();
        var description=root.Add(Text(group.B("expired")?"原选择已不可见，请重新核对。":$"默认人选用于全部 {assignments.Length} 项任务，可为单项任务改选。",13,Sub),Dock.Top);
        var task=root.Add(new ComboBox{Height=30,Margin=new(0,12,0,5)},Dock.Top);
        task.Items.Add("全部任务的默认人选");foreach(var t in assignments)task.Items.Add($"{t.I("row")}    {t.S("title")}");
        var buttons=root.Add(Row(),Dock.Bottom);
        var list=root.Add(Results());var choices=group.B("expired")?new O():group.Obj("saved").Copy();
        choices["exceptions"]??=new O();
        foreach(var person in people){
            var card=new StackPanel();card.Add(Text(person.S("name")+"    ·    "+person.S("department","部门未公开"),14,Ink,true));card.Add(Text(person.S("detail"),12,Sub));
            list.Items.Add(new ListBoxItem{Tag=person.S("id"),Content=card,Padding=new(8,10,8,10)});
        }
        bool loading=false;
        string Key()=>task.SelectedIndex<=0?"":assignments[task.SelectedIndex-1].S("key");
        void Show(){
            loading=true;
            string selected=choices.Obj("exceptions").S(Key(),choices.S("id"));
            list.SelectedIndex=people.FindIndex(p=>p.S("id")==selected);loading=false;
        }
        task.SelectionChanged+=(_,_)=>Show();
        list.SelectionChanged+=(_,_)=>{
            if(loading||list.SelectedItem is not ListBoxItem { Tag:string id })return;
            if(Key()=="")choices["id"]=id;
            else if(choices.S("id")==""){Alert("请先设置默认人选。");task.SelectedIndex=0;}
            else if(id==choices.S("id"))choices.Obj("exceptions").Remove(Key());
            else choices.Obj("exceptions")[Key()]=id;
        };
        task.SelectedIndex=0;
        buttons.Add(Btn("取消同步",w.Close));
        buttons.Add(Btn("暂不指定 / 忘记",()=>{choices.Clear();w.DialogResult=true;}));
        buttons.Add(Btn("跟随默认",()=>{choices.Obj("exceptions").Remove(Key());Show();}));
        buttons.Add(Btn("确认人选",()=>{if(choices.S("id")!="")w.DialogResult=true;else Alert("请选择人员或使用暂不指定。");},"",1));
        return w.ShowDialog()==true?choices:null;
    }
    static O Answer(O message)
    {
        var answer=new O{["ok"]=false};
        if(message.S("ask")=="contacts"){
            DiagnosticLog.Record(Event.ContactDenied);
            int choice=Pick("没有搜索飞书人员的权限",["补充授权后再同步","暂不搜索，核对待匹配姓名后继续同步"],"继续",
                "未匹配的姓名会写入待匹配列，已关联的人员会保留。取消不会写入云表。");
            answer["ok"]=choice>=0;answer["pending"]=choice==1;
            if(choice==1)DiagnosticLog.Record(Event.OwnersDeferred);
        }else if(message.S("ask")=="people"){
            var choices=new O();
            foreach(var group in message.List("groups")){
                var choice=ChooseGroup(group);if(choice==null)return answer;
                if(choice.Count>0)choices[group.S("name")]=choice;
            }
            answer["choices"]=choices;answer["ok"]=true;
        }else if(message.S("ask")=="table")answer["ok"]=Confirm(message.S("title")+"\n\n"+message.S("detail"));
        else if(message.S("ask")=="title")answer["ok"]=Confirm($"云端标题为「{message.S("old")}」。更新为「{message.S("new")}」？");
        else if(message.S("ask")=="confirm")answer["ok"]=Confirm("以下人员尚待确认，会保留原有人员。继续同步？\n"+string.Join("\n",message.Arr("rows").Take(25)));
        return answer;
    }
    async System.Threading.Tasks.Task<O> Publish(string[] args)
    {
        using var child=Process.Start(Engine.Start("aplus-project.exe",args))!;
        var error=child.StandardError.ReadToEndAsync();
        try{
            O? result=null;
            while(await child.StandardOutput.ReadLineAsync() is string line){
                var message=JsonNode.Parse(line)!.AsObject();
                if(message["ask"]!=null){await child.StandardInput.WriteLineAsync(Answer(message).ToJsonString());await child.StandardInput.FlushAsync();}
                else if(message["step"]!=null)SyncNote(message.S("step"));
                else result=message;
            }
            await child.WaitForExitAsync();
            string details=await error;
            if(child.ExitCode!=0||result==null){
                O? failure=null;
                try{failure=JsonNode.Parse(details) as O;}catch(JsonException){}
                throw new CommandFailure(failure.S("code"),failure.S("error","飞书未返回结果。"));
            }
            return result;
        }finally{child.StandardInput.Close();}
    }
    async void Sync(bool closeAfter,params string[] extras)
    {
        if(publishing){Status(syncStatus);return;}
        bool close=false;
        var clock=Stopwatch.StartNew();
        try{
            if(extras.Length==0&&!State.B("bound")){
                int choice=Pick("首次同步到飞书",["新建云表","选择多维表格中的数据表","重新关联已同步的表（只读核对）"],"下一步");
                if(choice<0)return;
                extras=[choice switch {1=>"choose",2=>"restore",_=>"--new"}];
            }
            if(!SavedForTools())return;
            string file=FilePath;publishing=true;SyncNote("飞书 · 准备快照与同步预览…");
            DiagnosticLog.Record(Event.SyncStart);
            if(extras.FirstOrDefault() is "choose" or "restore"){
                bool restore=extras[0]=="restore";
                var inputUrl=Ask("选择数据表","多维表格链接","","可粘贴整个多维表格或某张数据表的链接。先读取目录，不写入飞书。");
                if(string.IsNullOrWhiteSpace(inputUrl)){SyncNote("已取消同步");return;}
                SyncNote("正在读取数据表列表…");
                var directory=await System.Threading.Tasks.Task.Run(()=>Engine.Cli("sync","--tables",inputUrl.Trim()));
                if(file!=FilePath){SyncNote("项目已变化，请重新选择目标");return;}
                var target=ChooseTable(directory,restore);
                if(target==null){SyncNote("已取消选择，保留原绑定");return;}
                extras=target;
                if(target[0]=="--append-to" && State.B("bound") &&
                    (State.S("boundURL")==target[1] || State.S("boundURL").StartsWith(target[1]+"&",StringComparison.Ordinal))) extras=[];
            }
            if(extras.FirstOrDefault()=="people"){
                var review=await Publish(["--desktop-cloud","people",file]);Status(review.S("message"));
                var state=await System.Threading.Tasks.Task.Run(()=>Engine.Cli("sync",file,"--dry-run"));State["dirtyCloud"]=state.B("localChanged");SyncNote(review.S("message"));return;
            }
            var preview=await System.Threading.Tasks.Task.Run(()=>Engine.Cli(["sync",file,"--dry-run",..extras]));
            if(file!=FilePath){SyncNote("项目路径已变更，请重新预览");return;}
            var flags=preview.Arr("requiredFlags").Select(n=>n!.ToString()).ToArray();
            bool reconnect=preview.S("action")=="reconnect";
            if(flags.Contains("--replace-sheet")&&!Confirm("升级将移除原同步工作表或将独立原表移至回收站，是否继续？")){SyncNote("已取消同步");return;}
            if(flags.Contains("--allow-empty")&&!Confirm("空计划将清空云表中的任务，是否继续？")){SyncNote("已取消同步");return;}
            if(preview.S("action") is "new_book" or "new_table" && !Confirm($"将「{DeliveryName(Plan)}」的 {preview.I("recordCount")} 条记录同步到飞书？\n{preview.S("target","新建云表")}")){SyncNote("已取消同步");return;}
            SyncNote("正在核对飞书…");
            string[] args=["--desktop-cloud","preview",file,..extras,..flags,"--if-match",preview.S("revision")];
            var result=await Publish(args);
            while(result["feedback"]!=null){
                Info("飞书回填预览",string.Join("\n",result.Arr("feedback").Select(n=>string.Join("   ",n!.AsArray().Select(v=>v!.ToString())))));
                if(!Confirm("确认将反馈合并为本机新版本后同步？")){SyncNote("已取消回填");return;}
                args[1]=result.S("reviewDigest");result=await Publish(args);
                RefreshDisk(true);
            }
            if(!result.B("synced"))throw new IOException("飞书尚未核验结果。");
            if(result["warning"]!=null)Alert(result.S("warning"));
            if(FilePath!=file){SyncNote("已完成原文件的同步，当前副本未同步");return;}
            State["bound"]=true;State["dirtyCloud"]=result.B("localChanged")||Revision!=result.S("lastRevision")||Typing||!MatchesDisk();
            string? url=Uri.TryCreate(result.S("url"),UriKind.Absolute,out var link)&&link.Scheme=="https"?link.AbsoluteUri:null;
            State["boundURL"]=url;
            SyncNote(State.B("dirtyCloud")?"此次快照已同步，后续修改待同步":reconnect||preview.S("action")=="append_table"&&!result.B("written")?"已重新关联，未写入云端":"已同步 · 回读核验完成",url);
            DiagnosticLog.Record(Event.SyncSuccess,clock.ElapsedMilliseconds);
            close=closeAfter&&!State.B("dirtyCloud");
        }catch(Exception ex){
            string code=(ex as CommandFailure)?.Code??"";
            DiagnosticLog.Record(DiagnosticLog.SyncError(code),clock.ElapsedMilliseconds);
            SyncNote(code=="feishu_cancelled"?"已取消同步":"飞书同步未完成 · "+ex.Message);
            if(code is "feishu_people_scope" or "feishu_signed_out" or "feishu_scope")
                FeishuSignIn.Show(code=="feishu_people_scope" || Tasks.Any(t=>!string.IsNullOrWhiteSpace(t.S("owner"))));
        }
        finally{publishing=false;SyncNote(syncStatus,syncUrl);if(close)Shell.CloseDoc(this);}
    }
}
