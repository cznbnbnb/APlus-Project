namespace APlus;
sealed partial class Shell
{
    static readonly Dictionary<string,string> importKeys=new(){
        ["-"]="忽略",["id"]="原始编号",["title"]="任务名称",["level"]="层级",["parent"]="父任务",["phase"]="阶段",
        ["owner"]="责任人",["duration"]="工期",["start"]="开始",["end"]="结束",["earliest"]="最早开始",["pred"]="前置",
        ["progress"]="进度",["status"]="状态",["actual"]="实际完工",["note"]="描述",["due"]="承诺日",["remaining"]="剩余工期",["asof"]="统计日"};
    void ImportPreview(string source,Editor? append){
        var book=Engine.Cli("import",source,"--sheets");
        var w=Dialog("导入预览 · "+Path.GetFileName(source),Math.Min(1090,SystemParameters.WorkArea.Width*.94));
        w.SizeToContent=SizeToContent.Manual;w.Height=Math.Min(670,w.MaxHeight);w.ResizeMode=ResizeMode.CanResizeWithGrip;
        var root=new DockPanel{Margin=new(12)};w.Content=root;
        var top=root.Add(new WrapPanel(),Dock.Top);
        var sheets=book.Arr("sheets").Select(n=>n!.ToString()).ToList();
        var sheet=top.Add(Editor.Choices(sheets,Math.Max(0,sheets.IndexOf(book.S("recommended"))),180));
        var policy=top.Add(Editor.Choices(["自动判断日期","沿用原表日期","按依赖重排","采用原始开始日"]));
        var target=top.Add(Editor.Choices(Current==null||Current.Trial||Current.ReadOnlyMode?["新建草稿"]:["新建草稿","追加到当前项目"],append==null?0:1));
        var detected=top.Add(Text("",12,Sub));
        var more=root.Add(new Expander{Header="表头、行范围与匹配模板",Foreground=Ink,Margin=new(0,5,0,5)},Dock.Top);
        var row=new WrapPanel();more.Content=row;
        TextBox Range(string label){
            row.Add(Text(label.Trim(),12,Sub)).Margin=new(3,0,7,0);
            var input=row.Add(Input("",57));input.Margin=new(0,3,8,3);return input;
        }
        var header=Range("表头行 ");var first=Range(" 从 ");var last=Range(" 到 ");
        var template=row.Add(Editor.Choices(new[]{"自动识别"}.Concat(book.Arr("templates").Select(v=>v!.ToString()))));
        row.Add(Text("另存模板",12,Sub)).Margin=new(10,0,7,0);var save=row.Add(Input("",120));save.Margin=new(0,3,0,3);
        var map=new StackPanel();root.Add(new ScrollViewer{Content=map,Height=144,Margin=new(0,3,0,6),VerticalScrollBarVisibility=ScrollBarVisibility.Auto},Dock.Top);
        var buttons=root.Add(Row(),Dock.Bottom);
        var warning=root.Add(Editor.Results(),Dock.Bottom);warning.Height=60;
        var table=root.Add(Editor.Table());var message=buttons.Add(Text("",12,Sub));message.MaxWidth=430;
        var columns=new List<(ComboBox box,string[] keys)>();bool rebuilding=false;
        string[]? args=null;string? revision=null;DateTime timestamp=default;
        var timer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(260)};
        void Preview(bool reset){
            timer.Stop();if(rebuilding)return;
            rebuilding=true;args=null;table.ItemsSource=null;warning.Items.Clear();
            try{
                var page=sheet.SelectedItem!.ToString()!;
                var request=new O{["file"]=source,["sheet"]=page};
                if(header.Text!="")request["header"]=int.Parse(header.Text);
                if(template.SelectedIndex>0)request["template"]=template.SelectedItem!.ToString();
                if(reset){
                    columns.Clear();map.Children.Clear();
                    var m=Engine.Send("importSheet",request);
                    detected.Text=$"识别表头   {m.I("header")} 行    原列 → 项目字段";
                    for(int i=0;i<m.Arr("keys").Count;i++){
                        string key=m.Arr("keys")[i]!.ToString();
                        var line=map.Add(Row());var values=importKeys.Keys.Append(key).Distinct().ToArray();
                        line.Add(Text($"{i+1}   {m.Arr("headings")[i]}",12,Ink)).Width=185;
                        var field=line.Add(Editor.Choices(values.Select(k=>importKeys.GetValueOrDefault(k,k)),Array.IndexOf(values,key)));
                        columns.Add((field,values));field.SelectionChanged+=(_,_)=>Queue(false);
                        var sample=string.Join("   ·   ",m.Arr("examples").OfType<A>().Select(a=>a.ElementAtOrDefault(i)?.ToString()));
                        line.Add(Text(sample,12,Sub)).ToolTip=sample;
                    }
                }
                var dest=target.SelectedIndex==1?Current:null;
                List<string> a=["import",source];
                timestamp=File.GetLastWriteTimeUtc(source);
                if(dest!=null){
                    if(dest.FilePath==""||!dest.MatchesDisk())throw new InvalidOperationException("请先保存或重新载入当前项目，再追加。");
                    revision=dest.Revision;a.AddRange([dest.FilePath,"--append"]);
                }
                a.AddRange(["--sheet",page,"--dates",new[]{"auto","keep","reflow","source"}[policy.SelectedIndex]]);
                foreach(var (k,v) in new[]{("header",header),("from-row",first),("to-row",last)})if(v.Text!="")a.AddRange(["--"+k,v.Text]);
                if(template.SelectedIndex>0)a.AddRange(["--template",template.SelectedItem!.ToString()!]);
                a.AddRange(["--columns",string.Join(",",columns.Select(c=>c.keys[c.box.SelectedIndex]))]);
                var r=Engine.Cli([..a,"--dry-run"]);var tasks=r.List("tasks").ToDictionary(t=>t.I("id"));
                var result=r.List("mapping").Select(m=>{
                    var t=tasks[m.I("id")];return new {原行=m.I("row"),任务=new string('　',Math.Clamp(t.I("depth"),0,24))+t.S("title"),责任人=t.S("owner"),原始日期=m.S("originalDates"),试排=m.S("projectedStart")+" – "+m.S("projectedEnd"),采用=t.S("start")+" – "+t.S("end")};
                }).ToList();
                table.ItemsSource=result;
                void Issue(string label,int line){
                    var b=new ListBoxItem{Content=label,ToolTip=label};
                    b.Selected+=(_,_)=>{var item=result.MinBy(row=>Math.Abs(row.原行-line));if(item!=null){table.SelectedItem=item;table.ScrollIntoView(item);}};
                    warning.Items.Add(b);
                }
                foreach(var m in r.List("differences"))Issue("日期差异 · 第 "+m.I("row")+" 行    "+m.S("source"),m.I("row"));
                foreach(var v in r.Arr("warnings")){var s=v!.ToString();int.TryParse(System.Text.RegularExpressions.Regex.Match(s,@"\d+").Value,out int n);Issue("提示 · "+s,n);}
                message.Text=$"{result.Count} 项任务 · {r.I("links")} 条依赖 · 交付 {r.S("end")}";
                args=a.ToArray();
            }catch(Exception ex){message.Text="请检查匹配规则";warning.Items.Add(ex.Message);}
            finally{rebuilding=false;}
        }
        bool pending=false;
        void Queue(bool reset){if(rebuilding)return;pending|=reset;args=null;timer.Stop();timer.Start();}
        timer.Tick+=(_,_)=>{Preview(pending);pending=false;};
        foreach(var box in new[]{sheet,policy,target,template})box.SelectionChanged+=(_,_)=>Queue(box==sheet||box==template);
        foreach(var input in new[]{header,first,last})input.TextChanged+=(_,_)=>Queue(input==header);
        buttons.Add(Btn("刷新预览",()=>Preview(false)));buttons.Add(Btn("取消",w.Close));
        buttons.Add(Btn("确认导入",()=>{
            if(args==null){Preview(pending);return;}
            var dest=target.SelectedIndex==1?Current:null;
            if(timestamp!=File.GetLastWriteTimeUtc(source)||dest!=null&&(dest.Revision!=revision||!dest.MatchesDisk())){args=null;Alert("文件已更新，请重新载入并刷新预览。");return;}
            var saved=Engine.Cli(save.Text.Trim()==""?args:[..args,"--save-template",save.Text.Trim()]);
            w.Close();if(dest==null)Open(saved.S("file"));else dest.ReloadChanged("已追加任务");
        },"",1));
        w.Closed+=(_,_)=>timer.Stop();Preview(true);w.ShowDialog();
    }
}
