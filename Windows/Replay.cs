namespace APlus;

sealed partial class Editor
{
    static ListBoxItem DetailItem(O item)
    {
        var content = new StackPanel();
        var action = item.S("action");
        var line=content.Add(new DockPanel());
        line.Add(Text(action+"   ",12,Design.Color(action=="删除"?"amberText":item.S("swatch","sub")),true));
        var label = line.Add(Text((item.B("milestone") ? "◆  " : "")+item.S("name"),13,Ink,true));
        label.ToolTip = label.Text;
        var color = item.I("direction") > 0 ? Risk : item.I("direction") < 0 ? Done : Sub;
        content.Add(Text(item.S("detail"),12,color)).Margin = new(0,3,0,0);
        var detail = item.List("dates").Concat(item.List("fields")).Where(x=>x.B("changed"))
            .Select(x=>$"{x.S("name")}   {x.S("before")} → {x.S("after")}");
        string help = item.S("location")+"\n"+string.Join("\n",detail);
        return new ListBoxItem { Content=content, Padding=new(8,6,8,6), Tag=item.I("id"),
            ToolTip=new TextBlock{Text=help,TextWrapping=TextWrapping.Wrap,MaxWidth=550} };
    }

    internal void ShowReplay(bool pick=false)
    {
        if(FilePath=="" || !Commit()) return;
        StopFollowing();
        ReplayWindow(FilePath,pick:pick,notice:State["notice"] as O,finished:(marks,frame)=>{
            if(!JsonNode.DeepEquals(frame["plan"],Plan))return;
            ReplayKey=marks;
            Chrome();Board.InvalidateVisual();
        });
        RefreshReplayButton();
        Shell.RedrawTabs();
    }

    const string ReplayTimeFormat="yyyy-MM-dd HH:mm:ss";

    // Match the last revision visible in the chosen local second. A version
    // selected from the menu stays exact even if several saves share a second.
    internal static int ReplayTimeIndex(DateTimeOffset[] stamps,string text)
    {
        if(!DateTimeOffset.TryParseExact(text.Trim(),ReplayTimeFormat,CultureInfo.InvariantCulture,
            DateTimeStyles.AssumeLocal,out var at))return -1;
        return Math.Max(0,Array.FindLastIndex(stamps,t=>t.ToUnixTimeSeconds()<=at.ToUnixTimeSeconds()));
    }

    static O? PickReplayRange(string file,O initial)
    {
        var index=Engine.Send("replayTimeline",new O{["file"]=file});
        var versions=index.List("versions").ToArray();
        if(versions.Length<2) { Alert("需要至少两个历史版本才能回放。"); return null; }
        var names=versions.Select(v=>$"V{v.I("version")}    {v.S("author")}    {v.S("summary")}").ToArray();
        var stamps=versions.Select(v=>DateTimeOffset.Parse(v.S("created"),CultureInfo.InvariantCulture).ToLocalTime()).ToArray();
        var w=Dialog("选择回放区间",646);
        var panel=new StackPanel{Margin=new(20)};
        w.Content=panel;
        panel.Add(Text("从哪个版本开始看？",17,Ink,true));
        panel.Add(Text("可以选择版本或输入本地时间。起点作为对照，回放它之后的修改，包含终点。",12,Sub)).Margin=new(0,5,0,15);
        var choices=panel.Add(Row());
        choices.Margin=new(0,0,0,9);
        ComboBox Boundary(string title,int n)
        {
            var line=panel.Add(new DockPanel{Margin=new(0,2,0,2)});
            line.Add(Text(title,13,Ink,true),Dock.Left).Width=60;
            var time=line.Add(Input("",180),Dock.Right);
            time.Margin=new(8,3,0,3);
            var combo=line.Add(Choices(names,Math.Max(0,Array.FindIndex(versions,v=>v.I("version")==n)),double.NaN));
            System.Windows.Automation.AutomationProperties.SetName(combo,title+"版本");
            System.Windows.Automation.AutomationProperties.SetName(time,title+"时间");
            time.ToolTip="本地时间，格式为 yyyy-MM-dd HH:mm:ss。同一秒内的多次修改可按版本区分。";
            bool changing=false;
            void Display()
            {
                if(changing || combo.SelectedIndex<0)return;
                changing=true;
                time.Text=stamps[combo.SelectedIndex].ToString(ReplayTimeFormat,CultureInfo.InvariantCulture);
                combo.ToolTip=names[combo.SelectedIndex];
                changing=false;
            }
            Display();
            combo.SelectionChanged+=(_,_)=>Display();
            time.TextChanged+=(_,_)=>{
                if(changing)return;
                changing=true;
                combo.SelectedIndex=ReplayTimeIndex(stamps,time.Text);
                combo.ToolTip=combo.SelectedItem;
                changing=false;
            };
            return combo;
        }
        int last=versions[^1].I("version");
        var start=Boundary("起点",initial.I("first",index.I("from",last-1)+1)-1);
        var end=Boundary("终点",initial.I("last",index.I("to",last)));
        void Set(int a,int b){
            start.SelectedIndex=Array.FindIndex(versions,v=>v.I("version")==a);
            end.SelectedIndex=Array.FindIndex(versions,v=>v.I("version")==b);
        }
        if(index.I("previous")>0 && index.I("previous")<index.I("current"))
            choices.Add(Btn("两次打开之间",()=>Set(index.I("previous"),index.I("current"))));
        if(index.I("current")>0 && index.I("current")<last)
            choices.Add(Btn("本次打开后",()=>Set(index.I("current"),last)));
        choices.Add(Btn("最近一次",()=>Set(last-1,last)));
        choices.Add(Btn("全部版本",()=>Set(versions[0].I("version"),last)));
        var filter=panel.Add(Row());filter.Margin=new(0,5,0,0);
        filter.Add(Text("来源",13,Ink,true)).Width=60;
        var scope=filter.Add(Choices(["仅 AI 修改","全部来源"],initial.B("onlyAI",true)?0:1,145));
        var note=panel.Add(Text("",12,Sub)); note.Margin=new(0,8,0,12);
        var actions=panel.Add(Row());actions.HorizontalAlignment=HorizontalAlignment.Right;
        actions.Add(Btn("取消",()=>w.Close()));
        O? selected=null;
        var view=actions.Add(Btn("查看变化",()=>{
            selected=Engine.Send("replay",new O{["file"]=file,["from"]=versions[start.SelectedIndex].I("version"),
                ["to"]=versions[end.SelectedIndex].I("version"),["onlyAI"]=scope.SelectedIndex==0});
            w.Close();
        },"",1));
        void Refresh()
        {
            int a=start.SelectedIndex,b=end.SelectedIndex;
            string? error=null;
            if(a<0 || b<0)error="请按 yyyy-MM-dd HH:mm:ss 输入日期和时间，或直接选择版本。";
            else if(a>=b)error="请选择较早的起点和较晚的终点。";
            else{
                int ai=versions[(a+1)..(b+1)].Count(v=>v.S("author")=="AI");
                if(ai==0 && scope.SelectedIndex==0)error="这一段没有 AI 修改，试试全部来源或其他区间。";
                else note.Text=$"V{versions[a].I("version")} → V{versions[b].I("version")}    ·    AI 修改 {ai} 次"+
                    (b-a==ai?"":scope.SelectedIndex==0?$"    ·    已跳过其他修改 {b-a-ai} 次":$"    ·    其他修改 {b-a-ai} 次");
            }
            if(error!=null)note.Text=error;
            note.Foreground=error==null?Sub:Risk;
            view.IsEnabled=error==null;view.Opacity=view.IsEnabled?1:.45;
        }
        start.SelectionChanged+=(_,_)=>Refresh();
        end.SelectionChanged+=(_,_)=>Refresh();
        scope.SelectionChanged+=(_,_)=>Refresh();
        Refresh();
        w.ShowDialog();
        return selected;
    }

    internal static void ReplayWindow(string file="",int? number=null,int? from=null,bool pick=false,O? notice=null,Action<ReplayMarks,O>? finished=null)
    {
        O? report=file=="" ? Engine.Send("replayDemo") :
            pick ? PickReplayRange(file,new O()) :
            Engine.Send("replay",new O{["file"]=file,["number"]=number,["from"]=from,["to"]=number,
                ["onlyAI"]=false,["announced"]=notice!=null && notice.I("seen")==0});
        if(report.B("chooseRange")) report=PickReplayRange(file,new O());
        while(report!=null) {
            int last=notice.I("last");
            if(notice!=null && last>0 && notice.I("seen")==0 && report.List("steps").Any(s=>s.I("version")==last)) {
                Engine.Send("seen",new O{["file"]=file,["number"]=last});
                notice["seen"]=1;
            }
            report=ReplayReportWindow(file,report,finished);
        }
    }

    static O? ReplayReportWindow(string file,O report,Action<ReplayMarks,O>? finished)
    {
        var steps=report.List("steps").ToArray();
        var all=report.List("items").ToArray();
        bool mixed=report.B("interleaved");
        var w=PanelWindow("回放报告   ·   "+(file==""?"体验项目":Path.GetFileNameWithoutExtension(file)),1280,810,out var root);
        w.MinWidth=Math.Min(w.Width,860);
        w.MinHeight=Math.Min(w.Height,520);
        O? nextReport=null;
        var heading=root.Add(new DockPanel{Margin=new(2,2,0,12)},Dock.Top);
        var actions=heading.Add(Row(),Dock.Right);
        var title=heading.Add(new StackPanel());
        title.Add(Text(report.S("delivery"),17,Ink,true));
        string scope=report.S("range");
        int skipped=report.I("last")-report.I("first")+1-steps.Length;
        string summary=report.B("onlyAI") && skipped>0
            ? $"{steps.Length} 次 AI 修改 · 已跳过其他来源 {skipped} 次"
            : report.S("summary");
        var subtitle=title.Add(Text($"{(scope==""?"操作回放":scope)}    V{report.I("first")-1} → V{report.I("last")}    ·    {summary}    ·    只读",12,Sub));
        subtitle.Margin=new(0,4,0,0);subtitle.ToolTip=subtitle.Text;
        var footer=root.Add(new DockPanel{Margin=new(0,10,0,0)},Dock.Bottom);
        var buttons=footer.Add(Row());
        var indicator=footer.Add(Text("",12,Sub),Dock.Right);
        var rates=Design.Motion.PlaybackRates;
        var rate=footer.Add(Choices(rates.Select(x=>x+"×"),Array.IndexOf(rates,1d),76),Dock.Right);
        var position=footer.Add(new Slider{Minimum=0,Maximum=steps.Length,IsMoveToPointEnabled=true,
            SmallChange=.05,LargeChange=1,Margin=new(14,0,14,0),VerticalAlignment=VerticalAlignment.Center});
        // Reserve the same height in comparison and playback. A layout change
        // on the first tick would otherwise pause the player via SizeChanged.
        var key=root.Add(new Border{Height=Design.Motion.ReplayMarks.LegendHeight,Background=Head,Padding=new(10,0,10,0),
            Margin=new(0,6,0,0)},Dock.Bottom);
        var main=root.Add(new Grid());
        main.ColumnDefinitions.Add(new ColumnDefinition{Width=new(291),MinWidth=204,MaxWidth=490});
        main.ColumnDefinitions.Add(new ColumnDefinition{Width=new(8)});
        main.ColumnDefinitions.Add(new ColumnDefinition{Width=new(1,GridUnitType.Star),MinWidth=320});
        var side=main.Add(new DockPanel());
        var splitter=main.Add(new GridSplitter{Width=8,Background=Rule,HorizontalAlignment=HorizontalAlignment.Center,
            ResizeDirection=GridResizeDirection.Columns,ResizeBehavior=GridResizeBehavior.PreviousAndNext,ToolTip="拖动调整变更列表宽度"});
        Grid.SetColumn(splitter,1);
        var content=main.Add(new Grid{Margin=new(6,0,0,0)});Grid.SetColumn(content,2);
        content.RowDefinitions.Add(new RowDefinition{Height=new(7,GridUnitType.Star),MinHeight=186});
        content.RowDefinitions.Add(new RowDefinition{Height=new(9)});
        content.RowDefinitions.Add(new RowDefinition{Height=new(3,GridUnitType.Star),MinHeight=90});
        var chartPanel=content.Add(new DockPanel());
        var chartHead=chartPanel.Add(new DockPanel{Margin=new(0,0,0,6)},Dock.Top);
        var chart=new ReviewTimeline();
        var adjust=chartHead.Add(Row(),Dock.Right);
        adjust.Add(Btn("−",()=>chart.ZoomBy(1/1.4),"",0,"缩小时间轴"));
        adjust.Add(Btn("适应",()=>chart.ZoomBy(0),"",2,"显示完整时间轴"));
        adjust.Add(Btn("+",()=>chart.ZoomBy(1.4),"",0,"放大时间轴"));
        var caption=chartHead.Add(Text("",13,Ink,true));
        chartPanel.Add(chart);
        var bottom=content.Add(new GridSplitter{Height=9,Background=Rule,HorizontalAlignment=HorizontalAlignment.Stretch,
            VerticalAlignment=VerticalAlignment.Center,ResizeDirection=GridResizeDirection.Rows,
            ResizeBehavior=GridResizeBehavior.PreviousAndNext,ToolTip="拖动调整修改详情高度"});
        Grid.SetRow(bottom,1);
        var details=content.Add(new ScrollViewer{VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled});
        Grid.SetRow(details,2);
        var fields=new StackPanel();details.Content=fields;
        var mode=side.Add(Choices([$"{(mixed?"逐次变化":"最终变化")}    {all.Length}",$"全部步骤    {steps.Length}",
            $"里程碑    {all.Count(x=>x.B("milestone"))}",$"时间变化    {all.Count(x=>x.B("timeChange"))}"],0,double.NaN),Dock.Top);
        var find=side.Add(new DockPanel{Margin=new(0,6,0,0)},Dock.Top);
        find.Add(Text("搜索  ",12,Sub),Dock.Left);
        var search=find.Add(Input());
        search.ToolTip="搜索任务、字段、修改前后的内容或 #编号";
        System.Windows.Automation.AutomationProperties.SetName(search,"搜索回放变化");
        var hint=side.Add(Text("单击查看前后对比，双击回放",12,Sub),Dock.Bottom);
        var rows=side.Add(Results());
        ScrollViewer.SetHorizontalScrollBarVisibility(rows,ScrollBarVisibility.Disabled);
        bool playing=false,updating=false;
        int current=-1,screen=-1;
        int marked=-1;
        bool hidden=false;
        ReplayMarks? completed=null;
        void Legend()
        {
            if(chart.Marks is not {} marks || marks.Empty){
                key.Child=Text("播放后会保留变化标记",11.5,Sub);
                return;
            }
            key.Child=marks.Legend(()=>{
                hidden=marks.Hidden;
                chart.InvalidateVisual();
                Legend();
            });
        }
        O[] currentItems=[];
        double speed=1,stepSeconds=Design.Motion.BirthSeconds;
        var clock=new Stopwatch();
        var control=Text("播放",13,Brushes.White,true);
        var entries=new List<(O item,int step)>();
        if(file!="") actions.Add(Btn("选择区间",()=>{
            Pause();
            nextReport=PickReplayRange(file,report);
            if(nextReport!=null) w.Close();
        },"\uE787",2));
        actions.Add(Btn("返回项目",w.Close));
        var cache=new Dictionary<int,O>();
        O Read(int n)
        {
            if(file=="")return report.Arr("frames")[n-1]!.AsObject();
            if(cache.TryGetValue(n,out var frame))return frame;
            if(cache.Count>=4)cache.Remove(cache.Keys.First());
            return cache[n]=Version(file,n);
        }
        void Describe(O item,int before,int after)
        {
            fields.Children.Clear();
            details.ScrollToTop();
            if(item.Count==0){fields.Add(Text("项目设置已更新。",13,Sub));return;}
            var header=fields.Add(Text(item.S("name")+"    ·    "+item.S("location"),13,Ink,true));
            header.TextTrimming=TextTrimming.None;header.TextWrapping=TextWrapping.Wrap;
            header.Margin=new(6,4,6,6);
            void Line(string name,string old,string value,bool isTitle=false,bool changed=false)
            {
                var grid=fields.Add(new Grid{Background=isTitle?Stage:Paper});
                grid.ColumnDefinitions.Add(new ColumnDefinition{Width=new(91)});
                grid.ColumnDefinitions.Add(new ColumnDefinition());
                grid.ColumnDefinitions.Add(new ColumnDefinition());
                foreach(var (text,column) in new[]{(name,0),(old,1),(value,2)}){
                    if(!isTitle && column>0){
                        var valueBox=grid.Add(Input(text==""?"—":text));
                        valueBox.IsReadOnly=true;valueBox.TextWrapping=TextWrapping.Wrap;
                        valueBox.BorderThickness=new(0);valueBox.Padding=new(4,5,4,5);valueBox.FontSize=12;
                        valueBox.Foreground=column==2 && changed?Blue:Ink;
                        if(column==2 && changed)valueBox.FontWeight=FontWeights.SemiBold;
                        valueBox.VerticalAlignment=VerticalAlignment.Top;
                        System.Windows.Automation.AutomationProperties.SetName(valueBox,name+(column==1?"修改前":"修改后"));
                        Grid.SetColumn(valueBox,column);
                    }else{
                        var label=grid.Add(Text(text,12,column==0?Sub:Ink,isTitle));
                        label.Margin=new(7,5,7,5);label.TextWrapping=TextWrapping.Wrap;label.TextTrimming=TextTrimming.None;
                        label.VerticalAlignment=VerticalAlignment.Top;
                        Grid.SetColumn(label,column);
                    }
                }
            }
            Line("字段",$"修改前    V{before}",$"修改后    V{after}",true);
            foreach(var field in item.List("dates").Concat(item.List("fields")))
                Line(field.S("name"),field.S("before"),field.S("after"),changed:field.B("changed"));
        }
        void ShowItem(int index)
        {
            if(index<0 || index>=entries.Count)return;
            Pause();
            marked=-1;
            var (item,step)=entries[index];
            var n=steps[step].I("version");
            bool single=mixed || mode.SelectedIndex==1;
            int a=single?n-1:steps[0].I("version")-1,b=single?n:steps[^1].I("version");
            var items=single?steps[step].List("items").ToArray():all;
            chart.Pair(Read(a),Read(b),items,true);
            chart.MarkSteps(items,true,hidden);
            Legend();
            chart.FocusId(item.I("id"));
            Describe(item,a,b);
            current=screen=-1;
            caption.Text=$"V{a} 空心    →    V{b} 实心    ·    {item.S("detail")}";
            caption.ToolTip=caption.Text;
            updating=true;position.Value=step;updating=false;
            indicator.Text=$"  第 {step+1} / {steps.Length} 步  ";
        }
        void Populate()
        {
            Pause();
            marked=-1;chart.Marks=null;key.Child=null;
            current=screen=-1;
            updating=true;
            string query=search.Text.Trim();
            rows.Items.Clear();entries.Clear();
            void Add(O item,int step){
                int view=mode.SelectedIndex;
                if(view==2 && !item.B("milestone") || view==3 && !item.B("timeChange"))return;
                if(query.Length>0){
                    bool Match(string text)=>text.Contains(query,StringComparison.CurrentCultureIgnoreCase);
                    bool found=query.StartsWith('#') && int.TryParse(query.AsSpan(1),out int id)
                        ? id==item.I("id")
                        : Match(item.S("name")) || Match(item.S("detail")) || Match(item.S("action")) ||
                          item.List("fields").Concat(item.List("dates")).Any(f=>Match(f.S("name")) || Match(f.S("before")) || Match(f.S("after")));
                    if(!found)return;
                }
                var row=DetailItem(item);
                if(mixed || view==1){
                    var v=steps[step];
                    ((StackPanel)row.Content).Children.Insert(0,Text($"V{v.I("version")}    {v.S("author")}    {DateTime.Parse(v.S("created")):MM/dd HH:mm:ss}",11,Blue));
                }
                rows.Items.Add(row);
                entries.Add((item,step));
            }
            if(mixed || mode.SelectedIndex==1){
                for(int i=0;i<steps.Length;i++){
                    var items=steps[i].List("items").ToArray();
                    if(items.Length==0 && mode.SelectedIndex==1)
                        Add(new O{["name"]=steps[i].S("summary"),["action"]="项目",["detail"]="排期不变"},i);
                    foreach(var item in items)Add(item,i);
                }
            } else {
                var lastStep=new Dictionary<int,int>();
                for(int i=0;i<steps.Length;i++)
                    foreach(var item in steps[i].List("items"))lastStep[item.I("id")]=i;
                foreach(var item in all)Add(item,lastStep.GetValueOrDefault(item.I("id")));
            }
            updating=false;
            if(entries.Count==0){
                chart.Clear();fields.Children.Clear();caption.Text=query==""?"此分类没有变化":"没有匹配的变化";
                caption.ToolTip=null;indicator.Text="";
            } else rows.SelectedIndex=0;
        }
        void UpdateMarks()
        {
            bool include=screen>0 || chart.Progress>=1;
            int count=current+(include?1:0);
            if(marked!=count){
                marked=count;
                chart.MarkSteps(steps.Take(count).SelectMany(t=>t.List("items")),include,hidden);
                Legend();
            }
            if(current==steps.Length-1 && screen==chart.PageCount-1 && chart.Progress>=1)completed=chart.Marks;
        }
        void Seek(double value,int? target=null)
        {
            int index=Math.Clamp((int)value,0,steps.Length-1);
            var step=steps[index];
            int version=step.I("version");
            if(current!=index){
                marked=-1;
                currentItems=step.List("items").ToArray();
                stepSeconds=currentItems.Any(o=>o.S("action")=="删除")?Design.Motion.DeathSeconds:Design.Motion.BirthSeconds;
                chart.Pair(Read(version-1),Read(version),currentItems,false);
                current=index;screen=-1;
            }
            if(target.HasValue){
                value=index+chart.PageFor(target.Value)/(double)chart.PageCount;
                updating=true;position.Value=value;updating=false;
            }
            double progress=(value-index)*chart.PageCount;
            int page=Math.Clamp((int)(progress+1e-8),0,chart.PageCount-1);
            if(screen!=page){
                chart.ShowPage(page);
                screen=page;
                var item=currentItems.FirstOrDefault(i=>i.I("id")==chart.FocusedId)??new O();
                caption.Text=$"V{version-1} → V{version}    ·    {step.S("author")}    {step.S("summary")}";
                caption.ToolTip=caption.Text;
                Describe(item,version-1,version);
                string screenHint=chart.PageCount==1?"":$" · {page+1}/{chart.PageCount} 屏";
                indicator.Text=$"  第 {current+1} / {steps.Length} 步{screenHint}  ";
                updating=true;
                rows.SelectedIndex=entries.FindIndex(pair=>pair.step==index && pair.item.I("id")==item.I("id"));
                if(rows.SelectedItem!=null)rows.ScrollIntoView(rows.SelectedItem);
                updating=false;
                clock.Restart();
            }
            chart.Progress=SystemParameters.ClientAreaAnimation?Math.Clamp(progress-page,0,1):1;
            UpdateMarks();
        }
        void Jump(int step)
        {
            Pause();
            position.Value=Math.Clamp(step,0,steps.Length-1);
            Seek(position.Value);
            chart.Progress=1;
            UpdateMarks();
        }
        void Tick(object? sender,EventArgs args)
        {
            if(!playing)return;
            var dt=clock.Elapsed.TotalSeconds;
            if(!chart.ShowParticles && dt<Design.Motion.WindowsReplay.LightFrameSeconds)return;
            chart.ObserveFrame(dt);
            dt=Math.Min(dt,.08);clock.Restart();
            position.Value=Math.Min(steps.Length,position.Value+dt*speed/stepSeconds/chart.PageCount);
            if(position.Value>=steps.Length) Pause();
        }
        void SetPlaybackLabel(string label)
        {
            control.Text=label;
            if(control.Parent is Border button){
                button.ToolTip=label;
                System.Windows.Automation.AutomationProperties.SetName(button,label);
            }
        }
        void Pause()
        {
            if(!playing)return;
            playing=false;clock.Stop();CompositionTarget.Rendering-=Tick;
            chart.ObserveFrame(0);
            SetPlaybackLabel("播放");
        }
        void Play(int? at=null,int? task=null)
        {
            if(playing && !at.HasValue){Pause();return;}
            Pause();
            if(!at.HasValue && current<0 && rows.SelectedIndex>=0){
                var entry=entries[rows.SelectedIndex];
                at=entry.step;task=entry.item.I("id");
            }
            if(at.HasValue || current<0 || position.Value>=steps.Length){
                updating=true;position.Value=at??0;updating=false;
                Seek(position.Value,task);
            }
            SetPlaybackLabel("暂停");
            playing=true;clock.Restart();CompositionTarget.Rendering+=Tick;
        }
        splitter.MouseDoubleClick+=(_,e)=>{main.ColumnDefinitions[0].Width=new(291);e.Handled=true;};
        bottom.MouseDoubleClick+=(_,e)=>{
            content.RowDefinitions[0].Height=new(7,GridUnitType.Star);
            content.RowDefinitions[2].Height=new(3,GridUnitType.Star);
            e.Handled=true;
        };
        main.PreviewMouseDown+=(_,_)=>Pause();
        main.PreviewMouseWheel+=(_,_)=>Pause();
        chart.SizeChanged+=(_,e)=>{
            if(!e.HeightChanged || current<0)return;
            Pause();
            screen=-1;
            // Keep the visible task and the animation phase when the available
            // height changes the number of screens in a step.
            bool end=position.Value>=steps.Length;
            double fraction=Math.Min(.999999,chart.Progress);
            updating=true;
            position.Value=end?steps.Length:current+(chart.CurrentPage+fraction)/chart.PageCount;
            updating=false;
            Seek(position.Value);
        };
        search.TextChanged+=(_,_)=>Run(Populate);
        mode.SelectionChanged+=(_,_)=>Run(Populate);
        rows.SelectionChanged+=(_,_)=>{if(!updating)Run(()=>ShowItem(rows.SelectedIndex));};
        rows.MouseDoubleClick+=(_,e)=>{
            if(rows.SelectedIndex<0 || ItemsControl.ContainerFromElement(rows,(DependencyObject)e.OriginalSource) is not ListBoxItem)return;
            var entry=entries[rows.SelectedIndex];
            Run(()=>Play(entry.step,entry.item.I("id")));e.Handled=true;
        };
        chart.MouseLeftButtonDown+=(_,e)=>{
            int id=chart.HitTask(e.GetPosition(chart));
            if(id==0)return;
            int index=entries.FindIndex(x=>x.item.I("id")==id && (current<0 || x.step==current));
            if(index<0)index=entries.FindIndex(x=>x.item.I("id")==id);
            if(index<0)return;
            if(index==rows.SelectedIndex)Run(()=>ShowItem(index));
            else rows.SelectedIndex=index;
            rows.ScrollIntoView(rows.SelectedItem);
        };
        rate.SelectionChanged+=(_,_)=>speed=rates[rate.SelectedIndex];
        position.ValueChanged+=(_,_)=>{if(!updating)Seek(position.Value);};
        position.PreviewMouseLeftButtonDown+=(_,_)=>Pause();
        buttons.Add(Btn("从头播放",()=>Play(0),"\uE72C"));
        buttons.Add(Btn("上一步",()=>Jump((current<0?(int)position.Value:current)-1)));
        var toggle=buttons.Add(Btn("播放",()=>Play(),"",1));
        toggle.Child=control;control.HorizontalAlignment=HorizontalAlignment.Center;toggle.Width=76;
        buttons.Add(Btn("下一步",()=>Jump((current<0?(int)position.Value:current)+1)));
        w.PreviewKeyDown+=(_,e)=>{
            if(e.Handled || Keyboard.FocusedElement is ComboBox or TextBox or Slider or ActionButton or GridSplitter)return;
            if(e.Key==Key.Space)Play();
            else if(e.Key is Key.Left or Key.Right) Jump((current<0?(int)position.Value:current)+(e.Key==Key.Left?-1:1));
            else return;
            e.Handled=true;
        };
        w.Closed+=(_,_)=>Pause();
        w.Deactivated+=(_,_)=>Pause();
        Populate();
        if(file=="" && SystemParameters.ClientAreaAnimation) w.ContentRendered+=(_,_)=>Play(0);
        w.ShowDialog();
        if(completed!=null && finished!=null){
            completed.Hidden=hidden;
            finished(completed,Read(steps[^1].I("version")));
        }
        return nextReport;
    }
}
