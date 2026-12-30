using System.Windows.Controls.Primitives;
namespace APlus;
sealed partial class Editor
{
    internal static ComboBox Choices(IEnumerable<string> values,int index=0,double width=150){
        var box=new ComboBox{Width=width,MinHeight=29,Margin=new(3),ItemsSource=values.ToArray(),SelectedIndex=index};
        return box;
    }
    static void Labeled(Panel panel,string label,FrameworkElement input){
        var row=panel.Add(Row());row.Margin=new(1,3,1,3);row.Add(Text(label,12,Sub)).Width=126;row.Add(input);
        System.Windows.Automation.AutomationProperties.SetName(input,label);
    }
    string ImpactText(O next,IEnumerable<int>? direct=null){
        var ids=direct?.ToHashSet()??[];
        var diff=next.List("tasks").Where(t=>Items.TryGetValue(t.I("id"),out var a)&&(t.S("start")!=a.S("start")||t.S("end")!=a.S("end"))).ToArray();
        return $"交付 {State.S("end")} → {next.S("end")}   改期 {diff.Length} 项 · 联动 {diff.Count(t=>!ids.Contains(t.I("id")))} 项\n"+
            string.Join("\n",diff.Select(t=>$"{t.S("title")}    {Items[t.I("id")].S("end")} → {t.S("end")}"));
    }
    void PreviewForm(Window w,Panel container,Func<O> build,string label,int[]? ids=null,Func<O,string>? extra=null,Panel? actions=null){
        var preview=Text("",12,Sub);preview.TextWrapping=TextWrapping.Wrap;preview.Margin=new(4,10,4,8);
        container.Add(new ScrollViewer{Content=preview,MaxHeight=Math.Min(145,w.MaxHeight*.21),VerticalScrollBarVisibility=ScrollBarVisibility.Auto});
        var buttons=(actions??container).Add(Row());buttons.HorizontalAlignment=HorizontalAlignment.Right;
        buttons.Add(Btn("取消",w.Close)).MinWidth=75;
        var source=State;O? candidate=null;
        var apply=buttons.Add(Btn("应用",()=>{
            if(source!=State){Alert("项目已更新，请重新预览。");return;}
            if(candidate==null||!Commit())return;
            Adopt(candidate,label);w.Close();
        },"",1));
        apply.MinWidth=82;apply.Margin=new(8,0,0,0);
        ToolTipService.SetShowOnDisabled(apply,true);
        void SetReason(string? reason){
            apply.ToolTip=reason??"应用";
            System.Windows.Automation.AutomationProperties.SetHelpText(apply,reason??"");
            apply.IsEnabled=reason==null;
        }
        var timer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(175)};
        void Update(){
            timer.Stop();candidate=null;
            try{
                var result=build();preview.Text=(extra?.Invoke(result)??"")+ImpactText(result,ids);
                candidate=result;SetReason(null);preview.Foreground=Sub;
            }catch(Exception ex){
                preview.Text=ex.Message;preview.Foreground=ex.Message.StartsWith("尚未修改")||ex.Message.StartsWith("选择要修改")?Sub:Risk;
                SetReason(ex.Message);
            }
        }
        void Queue(){SetReason("正在检查修改…");candidate=null;timer.Stop();timer.Start();}
        timer.Tick+=(_,_)=>Update();
        w.AddHandler(TextBoxBase.TextChangedEvent,new TextChangedEventHandler((_,_)=>Queue()));
        w.AddHandler(Selector.SelectionChangedEvent,new SelectionChangedEventHandler((_,_)=>Queue()));
        w.AddHandler(ToggleButton.CheckedEvent,new RoutedEventHandler((_,_)=>Queue()));
        w.AddHandler(ToggleButton.UncheckedEvent,new RoutedEventHandler((_,_)=>Queue()));
        void Listen(DependencyObject parent){
            foreach(var child in LogicalTreeHelper.GetChildren(parent).OfType<DependencyObject>()){
                if(child is DatePicker date)date.SelectedDateChanged+=(_,_)=>Queue();
                else if(child is System.Windows.Controls.Calendar calendar)calendar.SelectedDatesChanged+=(_,_)=>Queue();
                else Listen(child);
            }
        }
        Listen(w);
        w.Loaded+=(_,_)=>Update();w.Closed+=(_,_)=>timer.Stop();
        w.PreviewKeyDown+=(_,e)=>{if(e.Key==Key.Escape)w.Close();};
        w.ShowDialog();
    }
    void Project(){
        if(!Commit()||ReadOnlyMode)return;
        var w=Dialog("项目设置",550);var form=new StackPanel{Margin=new(16)};w.Content=form;
        var name=Input(Title,314);Labeled(form,"项目名称",name);
        var start=new DatePicker{SelectedDate=Plan.Day("start"),Width=170};Labeled(form,"默认开始日",start);
        var shift=Input("",100);Labeled(form,"整份平移（工作日）",shift);
        var info=form.Add(Text("",12,Sub));var original=Plan.Day("start");
        void Mode(){
            bool moving=shift.Text.Trim()!="";
            // Keep a conflicting changed start editable until the user resolves it.
            start.IsEnabled=!moving||start.SelectedDate!=original;
            info.Text=$"实际起点 {State.S("start")}   "+(moving?"平移含手动日期，默认起点输入暂停生效":"手动日期可以早于默认起点");
        }
        Mode();shift.TextChanged+=(_,_)=>Mode();start.SelectedDateChanged+=(_,_)=>Mode();
        var edition=Plan.Obj("edition");
        var enabled=form.Add(new CheckBox{Content="文件名附版本号",IsChecked=edition.B("enabled"),Foreground=Ink,Margin=new(3,14,3,5)});
        var number=Input(edition.S("number","1"),100);Labeled(form,"交付版号",number);
        form.Add(Text("交付版号独立于历史序号。磁盘上的原文件不会自动改名。",12,Sub));
        PreviewForm(w,form,()=>{
            if(shift.Text.Trim()!=""&&start.SelectedDate!=original)throw new InvalidOperationException("请先还原默认开始日或清空平移天数，两项不能同时修改。");
            var next=PreviewEdits(Edit("project",null,"name",name.Text,shift.Text.Trim()==""?"start":"shift",shift.Text.Trim()==""?start.SelectedDate?.Iso()??"":shift.Text.Trim()));
            if(!int.TryParse(number.Text,out var n)||n<1||n>999999)throw new InvalidOperationException("交付版号应在 1 至 999999 之间。");
            if(edition.B("enabled")==enabled.IsChecked&&n==edition.I("number",1))return next;
            return Engine.Send("edition",new O{["plan"]=next.Obj("plan").Copy(),["edition"]=new O{["enabled"]=enabled.IsChecked==true,["number"]=n}});
        },"设置项目",null,next=>"文件名  "+Suggested(next.Obj("plan"))+".aproj\n");
    }
    static string Suggested(O plan)=>string.Concat(DeliveryName(plan).Split(Path.GetInvalidFileNameChars(),StringSplitOptions.RemoveEmptyEntries));
    void Place(Window w,int id,string col){
        if(!Board.IsVisible)return;
        var r=Board.Cell(id,col);
        w.WindowStartupLocation=WindowStartupLocation.Manual;
        w.SourceInitialized+=(_,_)=>{
            var origin=Board.PointToScreen(r.BottomLeft);
            var transform=PresentationSource.FromVisual(Board)!.CompositionTarget.TransformFromDevice;
            var pt=transform.Transform(origin);var area=SystemParameters.WorkArea;
            w.Left=Math.Clamp(pt.X,area.Left,Math.Max(area.Left,area.Right-w.Width));
            w.Top=Math.Clamp(pt.Y,area.Top,Math.Max(area.Top,area.Bottom-Math.Min(610,w.MaxHeight)));
        };
    }
    string DayReason(DateTime d,O c){
        var iso=d.Iso();
        bool Has(O o,string k)=>o.Arr(k).Any(v=>v?.ToString()==iso);
        if(Has(c,"workdays"))return "自定义补班";
        if(Has(c,"holidays"))return "自定义休息";
        if(c.S("preset")=="CN"){
            if(Has(State,"workdates"))return "法定补班";
            if(Has(State,"holidays"))return "法定假期";
        }
        return c.Arr("weekend").Any(v=>v!.ToString()==((int)d.DayOfWeek).ToString())?"周休息日":"工作日";
    }
    System.Windows.Controls.Calendar WorkCalendar(DateTime? original){
        var picker=new System.Windows.Controls.Calendar{SelectedDate=original,DisplayDate=original??DateTime.Today,FirstDayOfWeek=DayOfWeek.Monday};
        picker.CalendarDayButtonStyle=new Style(typeof(CalendarDayButton),Application.Current.TryFindResource("DateCell") as Style);
        picker.CalendarDayButtonStyle.Setters.Add(new EventSetter(FrameworkElement.LoadedEvent,new RoutedEventHandler((sender,_)=>{
            var day=(CalendarDayButton)sender;
            void Hint(){
                if(day.DataContext is not DateTime date)return;
                var reason=DayReason(date,Plan.Obj("calendar"));day.ToolTip=date.Iso()+" · "+reason;
                day.FontWeight=reason is "工作日" or "周休息日"?FontWeights.Normal:FontWeights.Bold;
                day.Foreground=reason.Contains("休")||reason.Contains("假")?C(0xb44724,0xffac86):Ink;
            }
            Hint();day.DataContextChanged+=(_,_)=>Hint();
        })));
        return picker;
    }
    void PickDate(O t,string field){
        int id=t.I("id");var w=Dialog(LabelFor(field)+" · "+t.S("title"),520);Place(w,id,field);
        var form=new StackPanel{Margin=new(14)};w.Content=new ScrollViewer{Content=form,VerticalScrollBarVisibility=ScrollBarVisibility.Auto};
        var original=t.Day(field,DateTime.Today);
        var picker=form.Add(WorkCalendar(original));
        var links=Plan.List("tasks").Single(a=>a.I("id")==id).List("links").ToArray();
        var mode=form.Add(Choices(field=="start"?new[]{"最早开始日","恢复自动","待排"}.Concat(links.Select(l=>$"随 {Items[l.I("id")].S("title")} · {l.S("type","FS")} {l.I("lag"):+0;-0;0} 工作日")):field=="end"?["改工期，固定开始","整体移动，保留工期"]:["指定实际完工","清除实际完工"],0,385));
        var rest=form.Add(Choices(["休息日顺延至下个工作日","为此任务补班","为项目补班"],0,300));
        form.Add(Text($"原日期 {t.S(field,"未设置")}    项目默认开始 {Plan.S("start")}",12,Sub));
        PreviewForm(w,form,()=>{
            var edit=Edit("update",id,field,picker.SelectedDate?.Iso()??"auto","nonwork",new[]{"next","task","project"}[rest.SelectedIndex]);
            var f=edit.Obj("fields");int n=mode.SelectedIndex;
            if(field=="end")f["end-mode"]=n==1?"move":"duration";
            else if(field=="start"&&n>=3){var l=links[n-3];f["adjust-link"]=l.S("id")+l.S("type","FS");}
            else if(n>0)f[field]=n==2?"pending":"auto";
            return PreviewEdits(edit);
        },"修改"+LabelFor(field),[id],next=>{
            var r=next.List("tasks").Single(x=>x.I("id")==id);
            return DayReason(picker.SelectedDate??original,Plan.Obj("calendar"))+$"    {r.S("start","待排")} → {r.S("end","待排")}    {r.I("duration")} 天\n";
        });
    }
    public void Details(){
        if(ReadOnlyMode||!Commit())return;
        if(Task is not O task){StartInsert();return;}
        var ids=Tasks.Select(t=>t.I("id")).Where(SelectedIDs.Contains).ToArray();
        bool batch=ids.Length>1;
        var w=PanelWindow(batch?$"批量编辑 {ids.Length} 项":"任务详情 · "+task.S("title"),755,660,out var body);
        var form=new StackPanel();
        var bottom=body.Add(new StackPanel(),Dock.Bottom);
        body.Add(new ScrollViewer{Content=form,VerticalScrollBarVisibility=ScrollBarVisibility.Auto});
        var editors=new List<(string key,Func<string> value,string initial,ComboBox? operation)>();
        if(batch)form.Add(Text(string.Join("、",ids.Select(i=>Items[i].S("title"))),12,Blue)).ToolTip=string.Join("\n",ids.Select(i=>Items[i].S("title")));
        else if(ProgressAdvisory(task) is {Length:>0} advisory)SmallHint(form,advisory,Warn);
        if(!batch && task["childSchedule"] is O span)
            SmallHint(form,$"子任务汇总  {span.S("start")} 至 {span.S("end")}，共 {span.I("duration")} 天。下方可单独调整本项排期。",Blue);
        var advanced=new StackPanel();
        string[] keys=["title","owner","duration","phase","progress","status","note","start","end","pred","due","continuous","extra-days","blocked","actual","remaining","asof"];
        if(batch)keys=[..keys.Concat(AllKeys.Where(k=>k.StartsWith("field-"))).OrderBy(k=>k==Col?0:1)];
        foreach(var key in keys){
            var panel=!batch&&Array.IndexOf(keys,key)>=10?advanced:form;
            if(!batch&&key is "title" or "start" or "blocked")panel.Add(Text(key=="title"?"基本信息":key=="start"?"排期与关系":"执行记录",13,Blue,true)).Margin=new(1,8,1,4);
            var line=panel.Add(Row());line.Margin=new(2,4,2,4);
            string label=key switch{"due"=>"承诺日","blocked"=>"受阻原因","extra-days"=>"额外工作日","continuous"=>"连续自然日","asof"=>"统计日",_=>LabelFor(key)};
            if(!batch && IsSummary(task,key))label="本项"+label;
            line.Add(Text(label,12,Sub)).Width=106;
            var op=batch?line.Add(Choices(["保持原值","设为","主动清空"],0,105)):null;
            if(op!=null){op.Margin=new(0,0,10,0);op.VerticalAlignment=VerticalAlignment.Center;}
            var initial=batch?"":Raw(task,key);
            Func<string> read;
            if(key is "start" or "end" or "actual" or "due" or "asof"){
                var date=line.Add(new DatePicker{Width=180,SelectedDate=DateTime.TryParse(initial,out var d)?d:null});
                read=()=>date.SelectedDate?.Iso()??"";
            }else if(key=="continuous"){
                var check=line.Add(new CheckBox{Content="开启",Foreground=Ink,IsChecked=!batch&&task.B("continuous")});
                read=()=>check.IsChecked==true?"on":"off";
            }else if(key=="extra-days"){
                var days=line.Add(Input(batch?"":string.Join(",",task.Arr("extraDays")),285));
                var date=line.Add(new DatePicker{Width=145,Margin=new(8,0,0,0)});
                date.SelectedDateChanged+=(_,_)=>{if(date.SelectedDate is {} d)days.Text=string.Join(",",Parts(days.Text).Append(d.Iso()).Distinct());};
                read=()=>days.Text;
            }else if(key=="status"){
                var values=StatusChoices().ToList();
                int current=values.FindIndex(choice=>choice.title==initial);
                if(current<0){current=values.Count;values.Add((initial,initial));}
                var field=line.Add(Choices(values.Select(choice=>choice.title),current,220));
                read=()=>values[field.SelectedIndex].key;
            }else{
                var box=line.Add(Input(initial,420));read=()=>box.Text;
            }
            editors.Add((key,read,read(),op));
        }
        if(!batch)form.Add(new Expander{Header="更多排期与执行记录",Content=advanced,Foreground=Ink});
        PreviewForm(w,bottom,()=>{
            var fields=new O();
            foreach(var f in editors){
                var v=f.value();
                if(batch){
                    if(f.operation!.SelectedIndex==0)continue;
                    if(f.operation.SelectedIndex==2)v=f.key=="continuous"?"off":"";
                    else if(string.IsNullOrWhiteSpace(v))throw new InvalidOperationException(LabelFor(f.key)+" 需要填写，清空请选择主动清空。");
                }else if(v==f.initial)continue;
                fields[f.key]=v;
            }
            if(fields.Count==0)throw new InvalidOperationException(batch?"选择要修改的字段，其余字段保留各自原值。":"尚未修改");
            var edits=ids.Select(id=>new O{["op"]="update",["id"]=id,["fields"]=fields.Copy()}).ToArray();
            try{return PreviewEdits(edits);}catch(Exception ex){
                var m=System.Text.RegularExpressions.Regex.Match(ex.Message,@"第 (\d+) 项操作");
                var prefix=m.Success&&int.TryParse(m.Groups[1].Value,out int n)&&n>0&&n<=ids.Length?Items[ids[n-1]].S("title")+" · ":"";
                throw new InvalidOperationException(prefix+string.Join("、",fields.Select(p=>LabelFor(p.Key)))+"  "+ex.Message);
            }
        },batch?"批量编辑任务":"修改任务详情",ids,_=>$"直接修改 {ids.Length} 项   ");
    }
    void CalendarSettings(){
        if(!Commit()||ReadOnlyMode)return;
        var w=PanelWindow("工作日历",856,540,out var panel);w.MinWidth=Math.Min(760,w.Width);w.MinHeight=Math.Min(465,w.Height);
        var c=Plan.Obj("calendar").Copy();
        var controls=panel.Add(Row(),Dock.Top);
        var preset=controls.Add(Choices(["中国大陆法定节假日","仅按周休与例外"],c.S("preset")=="CN"?0:1,175));
        var mode=controls.Add(Choices(["工作日","休息日","还原默认"],1,120));
        var week=panel.Add(Row(),Dock.Top);week.Add(Text("周休  "));var boxes=new Dictionary<int,CheckBox>();
        foreach(int n in new[]{1,2,3,4,5,6,0})boxes[n]=week.Add(new CheckBox{Content="周"+"日一二三四五六"[n],Foreground=Ink,Margin=new(6),IsChecked=c.Arr("weekend").Any(x=>(int)x! == n)});
        var grid=panel.Add(new DockPanel{Width=445,Margin=new(0,12,10,0)},Dock.Left);
        var nav=grid.Add(Row(),Dock.Top);var month=State.Day("start",DateTime.Today);month=month.AddDays(1-month.Day);
        var days=grid.Add(new UniformGrid{Columns=7,Rows=7});
        var right=panel.Add(new DockPanel{Margin=new(12,20,4,4)});
        var commands=right.Add(new StackPanel{Margin=new(0,12,0,0)},Dock.Bottom);
        var side=new StackPanel();
        right.Add(new ScrollViewer{Content=side,VerticalScrollBarVisibility=ScrollBarVisibility.Auto});
        side.Add(Text("调整预览",14,Ink,true)).Margin=new(0,0,0,10);
        var reason=side.Add(Text("",12,Ink));side.Add(Text("按住鼠标划过多个日期，应用后可一次撤销。",11,Sub)).TextWrapping=TextWrapping.Wrap;
        var changed=side.Add(Input());changed.Visibility=Visibility.Collapsed;
        var add=c.Arr("workdays").Select(x=>x!.ToString()).ToHashSet();var off=c.Arr("holidays").Select(x=>x!.ToString()).ToHashSet();
        void Paint(){
            c["preset"]=preset.SelectedIndex==0?"CN":"none";c["weekend"]=JsonSerializer.SerializeToNode(boxes.Where(b=>b.Value.IsChecked==true).Select(b=>b.Key));
            c["holidays"]=JsonSerializer.SerializeToNode(off);c["workdays"]=JsonSerializer.SerializeToNode(add);
            foreach(Border b in days.Children.OfType<Border>()){
                var d=(DateTime)b.Tag;string why=DayReason(d,c);b.ToolTip=d.Iso()+" "+why;
                b.Background=why.Contains("休")||why.Contains("假")?Sand:why.Contains("班")?Light:Head;
                b.Child=Text(d.Day+"  "+(why.Contains("班")?"班":why.Contains("休")||why.Contains("假")?"休":""),12,Ink,true);
            }
        }
        bool dragging=false;var heading=Text("",14,Ink,true);nav.Add(Btn("‹ 上月",()=>{month=month.AddMonths(-1);Draw();}));nav.Add(heading);nav.Add(Btn("下月 ›",()=>{month=month.AddMonths(1);Draw();}));nav.Add(Btn("今天",()=>{month=DateTime.Today.AddDays(1-DateTime.Today.Day);Draw();}));
        w.PreviewMouseUp+=(_,_)=>dragging=false;w.Deactivated+=(_,_)=>dragging=false;
        void Draw(){
            days.Children.Clear();heading.Text=month.ToString("yyyy 年 MM 月");
            foreach(char d in "一二三四五六日")days.Add(Text("  周"+d,12,Sub));
            for(int i=0;i<((int)month.DayOfWeek+6)%7;i++)days.Add(new Grid());
            for(int i=0;i<DateTime.DaysInMonth(month.Year,month.Month);i++){
                var d=month.AddDays(i);var key=d.Iso();
                void Set(){add.Remove(key);off.Remove(key);if(mode.SelectedIndex==0)add.Add(key);if(mode.SelectedIndex==1)off.Add(key);Paint();changed.Text=Guid.NewGuid().ToString();reason.Text=key+" "+DayReason(d,c);}
                var cell=days.Add(new ActionButton(Set){Tag=d,Margin=new(2),Padding=new(5),CornerRadius=new(4),Focusable=true});
                System.Windows.Automation.AutomationProperties.SetName(cell,key);
                cell.MouseLeftButtonDown+=(_,e)=>{dragging=true;Set();e.Handled=true;};
                cell.MouseEnter+=(_,e)=>{if(dragging&&e.LeftButton==MouseButtonState.Pressed)Set();reason.Text=key+" "+DayReason(d,c);};
            }
            Paint();
        }
        foreach(var b in boxes.Values)b.Click+=(_,_)=>Paint();preset.SelectionChanged+=(_,_)=>Paint();Draw();
        PreviewForm(w,side,()=>PreviewEdits(Edit("calendar",null,"preset",c.S("preset"),"weekend",string.Join(",",boxes.Where(b=>b.Value.IsChecked==true).Select(b=>b.Key)),"holidays",string.Join(",",off.Order()),"workdays",string.Join(",",add.Order()))),"修改工作日历",actions:commands);
    }
}
