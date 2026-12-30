namespace APlus;

sealed partial class Editor
{
    // A report is a snapshot. Its selection is local until the user asks to locate or filter.
    internal HashSet<int>? ReportIds;
    string reportTitle="";
    internal void OnlyRows(string title,IEnumerable<int> ids)
    {
        if(ShowingKanban){SwitchView(ScheduleView);if(ShowingKanban)return;}
        LeaveCardScope();
        RememberPosition();
        ReportIds=ids.Where(Items.ContainsKey).ToHashSet();reportTitle=title;
        Filter=Query="";ShowSearch=HideDone=false;
        Board.Y=0;Collapsed.Clear();Folded.Clear();
        Refresh($"{title} · {ReportIds.Count} 项");
        if(Selected==0)SelectTask(Board.VisibleIds().FirstOrDefault(ReportIds.Contains));
    }
    void ClearFilters()
    {
        if(restoreCardScope!=null){
            var visible=ReportIds;LeaveCardScope();
            if(ReportIds!=visible){Refresh("已退出工作台范围");return;}
        }
        ReportIds=null;Filter=Query="";HideDone=ShowSearch=false;Refresh();
    }
    O ReportData(string report)=>Transform("analysis",new O{["report"]=report});
    O Conditions(string? date=null,int? milestone=null,string? deadline=null,int? task=null)
    {
        var fields=new O();
        if(date!=null)fields["date"]=date;
        if(milestone!=null)fields["milestone"]=milestone.ToString();
        if(deadline!=null)fields["deadline"]=deadline;
        if(task!=null)fields["task"]=task.ToString();
        return Transform("insights",new O{["fields"]=fields});
    }
    static int[] Ids(A a)=>a.Select(n=>(int)n!).ToArray();
    string RowName(int id)=>Items.TryGetValue(id,out var t)?$"{t.I("row")}  {t.S("title")}":"#"+id;
    string Names(A ids)=>string.Join("、",Ids(ids).Select(RowName));
    static string Signed(int n)=>n.ToString("+0;-0;0")+" 天";
    static string Period(O t)=>t["start"]==null?t.S("scheduling","—"):t.S("start")+" – "+t.S("end");

    void Worksheet<T>(string title,WrapPanel tools,Func<IEnumerable<T>> read,Func<T,int[]> ids,
        Action<Action>? listen=null,Func<string>? note=null,Action<int>? adjust=null) where T:class
    {
        var w=PanelWindow(title,1050,595,out var body);
        body.Add(tools,Dock.Top);
        var search=tools.Add(Input("",175));search.ToolTip="按表格内容筛选";search.Margin=new(5,3,3,3);
        var hint=body.Add(Text("",12,Sub),Dock.Top);hint.Margin=new(3,8,0,12);
        var footer=body.Add(new WrapPanel{Margin=new(0,9,0,0)},Dock.Bottom);
        var grid=body.Add(Table());grid.SelectionMode=DataGridSelectionMode.Single;
        grid.LoadingRow+=(_,e)=>e.Row.ToolTip=e.Row.Item.ToString();
        var result=Array.Empty<T>();var shown=result;
        string message="";
        void Locate(bool edit=false){
            if(grid.SelectedItem is not T row)return;
            var keys=ids(row).Where(Items.ContainsKey).ToArray();
            if(keys.Length==0){hint.Text="当前计划已无此任务";return;}
            w.Close();
            if(keys.Length>1)OnlyRows(title,keys);
            else {NavigateTo(keys[0]);if(edit)adjust?.Invoke(keys[0]);}
        }
        footer.Add(Btn("关闭",w.Close));
        footer.Add(Btn("表中筛选全部结果",()=>{if(shown.Length>0){w.Close();OnlyRows(title,shown.SelectMany(ids));}}));
        footer.Add(Btn("定位所选",()=>Locate(),"",adjust==null?1:0));
        if(adjust!=null)footer.Add(Btn("查看与调整",()=>Locate(true),"",1));
        grid.MouseDoubleClick+=(_,e)=>{if(ItemsControl.ContainerFromElement(grid,e.OriginalSource as DependencyObject) is DataGridRow)Locate(adjust!=null);};
        grid.PreviewKeyDown+=(_,e)=>{if(e.Key==Key.Enter){e.Handled=true;Locate(adjust!=null);}};
        void FilterRows(){
            shown=result.Where(x=>x.ToString()!.Contains(search.Text.Trim(),StringComparison.OrdinalIgnoreCase)).ToArray();
            grid.ItemsSource=shown;
            grid.SelectedItem=shown.FirstOrDefault(r=>ids(r).Contains(Selected))??shown.FirstOrDefault();
            hint.Text=$"{shown.Length} 项    {message}";
        }
        void RefreshRows(){
            try{result=read().ToArray();message=note?.Invoke()??"双击定位任务    ·    Ctrl+C 复制";hint.Foreground=Sub;}
            catch(Exception ex){result=[];message=ex.Message;hint.Foreground=Risk;}
            FilterRows();
        }
        search.TextChanged+=(_,_)=>FilterRows();
        listen?.Invoke(RefreshRows);RefreshRows();w.ShowDialog();
    }

    internal void SourcesReport()
    {
        var all=ReportData("sources").List("rows").ToDictionary(x=>x.I("id"));
        var tools=new WrapPanel();
        var mode=tools.Add(Choices(["全部任务","手填日期","前置计算","单次补班","连续计时","待排与待确认","原表日期","旧版受限日期"],0,184));
        bool Include(O t,O a)=>mode.SelectedIndex switch{
            1=>a["earliest"]!=null,2=>a.B("linked"),3=>t.Arr("extraDays").Count>0,4=>t.B("continuous"),
            5=>t["scheduling"]!=null,6=>a.B("fixed"),7=>a["legacy"]!=null,_=>true
        };
        Worksheet("排期来源与补班",tools,()=>from t in Tasks let a=all[t.I("id")] where Include(t,a)
            select new {编号=t.I("id"),任务=t.S("title"),来源=t.S("scheduling",a.B("fixed")?"原表":a["earliest"]!=null?"手填":a.B("linked")?"前置":"默认日"),
                起止=Period(t),最早日=a.S("earliest"),前置任务=t.S("rowPred"),任务日历=t.B("continuous")?"自然日":string.Join("、",t.Arr("extraDays")),
                承诺日=t.S("due"),原受限日=a.S("legacy")},
            x=>[x.编号],update=>mode.SelectionChanged+=(_,_)=>update(),
            ()=>$"默认日 {Plan.S("start")}    ·    实际起点 {State.S("start")}    ·    交付 {State.S("end")}",_=>ScheduleOptions());
    }

    internal void Readiness(bool unlock)
    {
        var tools=new WrapPanel();
        tools.Add(Text("统计日  ",13,Sub));
        var day=tools.Add(new DatePicker{SelectedDate=DateTime.Today,Width=155});
        var mode=tools.Add(Choices(["可开工","待核实","受阻","按可解锁数量排序"],unlock?3:0,180));
        string last="";O data=new();
        Worksheet(unlock?"后续任务解锁排名":"开工条件与阻碍",tools,()=>{
            var date=(day.SelectedDate??DateTime.Today).Iso();
            if(last!=date){data=Conditions(date);last=date;}
            var key=new[]{"ready","verify","blocked","unlocks"}[mode.SelectedIndex];
            var map=data.Obj(key);
            var list=key=="ready"?Ids(data.Arr(key)):map.Select(x=>int.Parse(x.Key)).ToArray();
            return list.OrderByDescending(i=>unlockCount(i)).ThenBy(i=>Items[i].I("row")).Select(i=>{
                var t=Items[i];var entries=map.Arr(i.ToString());
                return new {编号=i,任务=t.S("title"),责任人=t.S("owner"),计划开工=t.S("start"),可解锁=unlockCount(i),
                    条件=key=="unlocks"?"完成后可开工":key=="ready"?"可开工":string.Join("、",entries),
                    后续名单=Names(data.Obj("unlocks").Arr(i.ToString()))};
            });
            int unlockCount(int i)=>data.Obj("unlocks").Arr(i.ToString()).Count;
        },x=>[x.编号],update=>{day.SelectedDateChanged+=(_,_)=>update();mode.SelectionChanged+=(_,_)=>update();});
    }
    void TodayReady()=>OnlyRows("今天可开工",Ids(Conditions(DateTime.Today.Iso()).Arr("ready")));

    void Conflicts()
    {
        var list=Conditions().List("overlap").ToArray();
        Worksheet("责任人时间冲突 · 撞期",new(),()=>list.Select((x,i)=>new{序号=i+1,责任人=x.S("owner"),开始=x.S("start"),结束=x.S("end"),
            重叠工作日=x.I("workdays"),同时排定的任务=Names(x.Arr("ids"))}),r=>Ids(list[r.序号-1].Arr("ids")),
            note:()=>"双击一组冲突，在原表只显示相关任务");
    }
    void Compress()
    {
        var result=ReportData("compression");
        Worksheet("赶工 · 缩短一天就能提前交付",new(),()=>from r in result.List("rows") let t=Items[r.I("id")]
            select new {编号=r.I("id"),任务=t.S("title"),责任人=t.S("owner"),原工期=t.I("duration"),试算工期=r.I("duration"),原交付日=State.S("end"),试算交付日=r.S("end")},
            x=>[x.编号],note:()=>"各行独立试算，效果不可叠加");
    }
    void Forecast()=>Worksheet("计划、预计与实际完工",new(),()=>Tasks.Where(t=>t["phaseSummary"]==null).Select(t=>{
        var finish=t.S("actual",t.S("forecast"));
        return new{编号=t.I("id"),任务=t.S("title"),统计日=t.S("asof","—"),还需天数=t.S("remaining","—"),计划=t.S("end",t.S("scheduling","—")),
            预计=t["actual"]==null?t.S("forecast","—"):"—",实际完工=t.S("actual","—"),
            偏差=finish!=""&&t["end"]!=null?Signed((DateTime.Parse(finish)-t.Day("end")).Days):"—",
            来源=t["actual"]!=null?"实际":t["remaining"]!=null?"估算":finish!=""?"联动":"计划"};
    }),x=>[x.编号],note:()=>$"计划交付 {State.S("end")}    ·    预计交付 {State.S("forecastEnd")}",adjust:_=>Details());
    internal void Backwards()
    {
        var tools=new WrapPanel();var gates=Gates.ToArray();
        var target=tools.Add(Choices(gates.Select(g=>RowName(g.I("id"))).Prepend("项目交付"),0,245));
        var day=tools.Add(new DatePicker{Width=165,SelectedDate=State.Day("end")});
        string info="";
        Worksheet("从目标交付日倒排",tools,()=>{
            int? id=target.SelectedIndex>0?gates[target.SelectedIndex-1].I("id"):null;
            var r=Conditions(milestone:id,deadline:day.SelectedDate?.Iso());
            var rows=r.List("latest").ToList();
            int gap=Math.Max(0,-rows.Select(x=>x.I("margin")).DefaultIfEmpty().Min());
            info=$"目标工作日 {r.S("targetWorkday")}    ·    "+(gap>0?$"还差 {gap} 个工作日":"现有排期可满足目标")+"    ·    只读试算";
            return from x in rows let t=Items[x.I("id")] let causes=Names(t.Arr("drivingPredecessors"))
                select new {编号=x.I("id"),任务=t.S("title"),计划开始=t.S("start"),最晚开工=x.S("start"),最晚完成=x.S("end"),
                    余量=x.I("margin"),限制条件=causes!=""?causes:Plan.Arr("tasks")[t.I("row")-1]?["start"] is {} date?"最早 "+date:"项目起点"};
        },x=>[x.编号],update=>{
            target.SelectionChanged+=(_,_)=>{
                var date=target.SelectedIndex>0?gates[target.SelectedIndex-1].Day("end"):State.Day("end");
                if(day.SelectedDate==date)update();else day.SelectedDate=date;
            };
            day.SelectedDateChanged+=(_,_)=>update();
        },()=>info);
    }

    void WaitReasons()
    {
        if(Task==null||PhaseLocked(Selected))return;
        var data=Conditions(task:Selected);
        var lines=data.Arr("wait").Select(v=>string.Join("    ",v!.AsArray()));
        Info("等待原因 · "+Task.S("title"),Period(Task)+"\n\n"+string.Join("\n\n",lines.DefaultIfEmpty("没有额外等待条件。"))+"\n\n依赖链    "+Names(data.Arr("chain")));
    }
    internal void Variance()
    {
        var b=Plan.Obj("baseline");if(b.Count==0){Alert("请先设置基线。");return;}
        var data=ReportData("baseline");
        Worksheet("对比基线 · "+b.S("name"),new(),()=>data.List("rows").Select(x=>{
            var p=x.Arr("baseline");var a=x.Arr("actual");
            return new{编号=x.I("id"),任务=x.S("title"),基线开始=p.FirstOrDefault()?.ToString(),基线结束=p.LastOrDefault()?.ToString(),
                当前开始=a.FirstOrDefault()?.ToString(),当前结束=a.LastOrDefault()?.ToString(),
                完成偏差=p.Count==0?"新增":a.Count==0?"已删除":Signed(x.I("calendarDays"))};
        }),x=>[x.编号],note:()=>$"基线交付 {b.S("end")}    ·    当前交付 {State.S("end")}    ·    偏差 {Signed(data.I("days"))}");
    }
    internal void ClearBaseline()
    {
        if(Plan["baseline"]!=null&&Confirm("清除当前基线？历史版本中的基线仍保留，可撤销本次操作。"))
            Change("清除当前基线",Edit("baseline",null,"clear","true"));
    }

    internal void Weekly()
    {
        if(Trial||ReadOnlyMode||!Commit()||FilePath=="")return;
        var versions=Engine.Send("history",new O{["file"]=FilePath}).List("versions").OrderByDescending(v=>v.I("version")).ToList();
        if(versions.Count==0)return;
        var index=versions.FindIndex(v=>v.S("source")=="周会");
        if(index<0)index=versions.FindIndex(v=>v.S("source").Contains("标记"));
        var w=PanelWindow("汇总周会变化",920,525,out var root);
        var start=root.Add(Choices(versions.Select(x=>$"V{x.I("version")}    {x.S("created")}    {x.S("summary")}"),
            index<0?versions.Count-1:index,Math.Min(770,w.Width-45)),Dock.Top);
        var hint=root.Add(Text("",13,Sub),Dock.Top);hint.Margin=new(4,10,0,10);
        var footer=root.Add(Row(),Dock.Bottom);
        footer.Add(Btn("关闭",w.Close));
        var mark=footer.Add(Btn("标记本次周会",()=>w.DialogResult=true,"",1));
        var table=root.Add(Table());
        void Compare(){
            mark.IsEnabled=false;table.ItemsSource=null;
            var rows=Transform("weekly",new O{["file"]=FilePath,["number"]=versions[start.SelectedIndex].I("version")}).Arr("rows");
            table.ItemsSource=rows.OfType<A>().Select(x=>new{变化=x[0]?.ToString(),任务=x[1]?.ToString(),责任人=x[2]?.ToString(),之前=x[3]?.ToString(),当前=x[4]?.ToString()}).ToArray();
            hint.Text=$"共 {rows.Count} 条变化    ·    标记后下次自动从本次周会起对比";mark.IsEnabled=true;
        }
        start.SelectionChanged+=(_,_)=>Run(Compare);Compare();
        if(w.ShowDialog()!=true)return;
        Engine.Send("snapshot",new O{["file"]=FilePath,["name"]="周会 · "+DateTime.Now.ToString("MM-dd HH:mm"),["revision"]=Revision,["meeting"]=true});
        Status("已标记本次周会");
    }
    internal bool ConfirmRestore(O next)
    {
        var w=PanelWindow("还原单元格 · 变更预览",890,492,out var root);
        root.Add(Text($"交付 {State.S("end")}  →  {next.S("end")}    ·    只还原所选输入，其余按排期联动",13,Sub),Dock.Top).Margin=new(3,0,0,12);
        var foot=root.Add(Row(),Dock.Bottom);
        foot.Add(Btn("取消",w.Close));
        var list=next.List("changes").Select(x=>new{
            类别=x.I("id")==next.I("directId")&&x.S("field") is not ("排期" or "联动")?"直接还原":"联动",
            任务=x.S("title"),字段=x.S("field"),当前=x.S("before"),还原后=x.S("after")}).ToArray();
        foot.Add(Btn("确认还原",()=>w.DialogResult=true,"",1)).IsEnabled=list.Length!=0;
        root.Add(Table()).ItemsSource=list;
        return w.ShowDialog()==true;
    }
}
