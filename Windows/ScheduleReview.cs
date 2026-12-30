namespace APlus;

sealed partial class Editor
{
    internal void ScheduleOptions()
    {
        if(ReadOnlyMode||!Commit()||Task is not O t||PhaseLocked(Selected))return;
        int id=Selected;
        var a=ReportData("sources").List("rows").Single(x=>x.I("id")==id);
        var w=PanelWindow("排期与承诺 · "+t.S("title"),676,580,out var body);
        var bottom=body.Add(new StackPanel(),Dock.Bottom);
        var form=new StackPanel();
        body.Add(new ScrollViewer{Content=form,VerticalScrollBarVisibility=ScrollBarVisibility.Auto});
        List<string> modes=["保留现有排期","恢复自动排期","暂不排日期"];
        if(a["legacy"]!=null)modes.Add("采用旧输入 "+a.S("legacy"));
        var start=Choices(modes,0,260);Labeled(form,"日期来源",start);
        var due=new DatePicker{SelectedDate=t["due"]==null?null:t.Day("due"),Width=180};Labeled(form,"承诺日",due);
        var blocked=Input(t.S("blocked"),375);blocked.IsEnabled=t.I("progress")<100;Labeled(form,"受阻原因",blocked);
        var continuous=new CheckBox{IsChecked=t.B("continuous"),Content="连续自然日，周末照算",Foreground=Ink};
        Labeled(form,"计时方式",continuous);
        var days=Input(string.Join(",",t.Arr("extraDays")),379);Labeled(form,"仅本任务补班",days);
        form.Add(Text("多个日期用逗号分隔，清空可取消补班。",12,Sub)).Margin=new(130,4,0,14);
        var waits=a.List("waits").ToArray();
        var flex=new List<CheckBox>();
        form.Add(Text("可消耗缓冲",13,Ink,true));
        if(waits.Length==0)form.Add(Text("没有带正间隔的前置关系。",12,Sub));
        foreach(var wait in waits){
            var box=form.Add(new CheckBox{Content=$"{RowName(wait.I("id"))}    {wait.S("type")} + {wait.I("lag")} 天",
                Foreground=Ink,IsChecked=wait.B("buffer"),Margin=new(2,7,2,5)});
            flex.Add(box);
        }
        PreviewForm(w,bottom,()=>{
            var edit=Edit("update",id);var f=edit.Obj("fields");
            if(start.SelectedIndex>0)f["start"]=start.SelectedIndex switch{1=>"auto",2=>"pending",_=>a.S("legacy")};
            var deadline=due.SelectedDate?.Iso()??"";
            if(deadline!=t.S("due"))f["due"]=deadline;
            if(blocked.Text!=t.S("blocked"))f["blocked"]=blocked.Text;
            if(continuous.IsChecked!=t.B("continuous"))f["continuous"]=continuous.IsChecked==true?"on":"off";
            if(days.Text!=string.Join(",",t.Arr("extraDays")))f["extra-days"]=days.Text.Trim();
            if(waits.Where((v,i)=>v.B("buffer")!=flex[i].IsChecked).Any())
                f["buffer"]=string.Join(",",waits.Where((v,i)=>flex[i].IsChecked==true).Select(v=>v.S("key")));
            if(f.Count==0)throw new InvalidOperationException("尚未修改");
            return PreviewEdits(edit);
        },"调整排期与承诺",[id]);
    }

    internal void Impact()
    {
        if(!Commit()||ReadOnlyMode||Task is not O t||PhaseLocked(Selected))return;
        int id=Selected;
        var source=State;var revision=Revision;
        var raw=Plan.List("tasks").First(x=>x.I("id")==id);
        var w=PanelWindow("预演修改对工期的影响",980,580,out var root);
        root.Add(Text(RowName(id),15,Ink,true),Dock.Top).Margin=new(3,0,0,9);
        var fields=root.Add(new WrapPanel(),Dock.Top);
        TextBox Field(string label,string value,double width){
            fields.Add(Text(label,13,Sub)).Margin=new(5,0,6,0);
            var input=fields.Add(Input(value,width));
            System.Windows.Automation.AutomationProperties.SetName(input,label);return input;
        }
        var duration=Field("工期",t.S("duration"),65);
        string original=raw.S("start",t.S("scheduling")=="待排"?"pending":"auto");
        var start=Field("最早开始日",original,138);
        var pred=Field("前置任务",t.S("rowPred"),228);
        var footer=root.Add(new WrapPanel{Margin=new(0,10,0,0)},Dock.Bottom);
        var hint=root.Add(Text("",13,Sub),Dock.Top);hint.Margin=new(4,12,0,12);hint.TextWrapping=TextWrapping.Wrap;
        var table=root.Add(Table());O? candidate=null;
        footer.Add(Btn("取消",w.Close));
        var apply=Btn("应用修改",()=>{if(candidate!=null)w.DialogResult=true;},"",1);
        void Reset(){
            candidate=null;apply.IsEnabled=false;table.ItemsSource=null;hint.Foreground=Sub;
            hint.Text="最早开始日可填日期、auto 或 pending，前置使用行号。预演不会写入文件。";
        }
        void Calculate(){
            Reset();
            var edit=Edit("update",id);var f=edit.Obj("fields");
            if(duration.Text.Trim()!=t.S("duration"))f["duration"]=duration.Text.Trim();
            if(start.Text.Trim()!=original)f["start"]=start.Text.Trim()==""?"auto":start.Text.Trim();
            if(pred.Text.Trim()!=t.S("rowPred"))f["pred"]=pred.Text.Trim();
            if(f.Count==0){hint.Text="请先修改工期、最早开始日或前置任务。";return;}
            try{
                var result=Request("impact",new O{["plan"]=Plan.Copy(),["edits"]=new A(edit)});
                var delta=result.Obj("impact");
                var changes=delta.List("shifted").Select(x=>new {
                    来源=x.B("direct")?"直接修改":"联动",任务=x.S("title"),原开始=x.Arr("before")[0]!.ToString(),
                    原结束=x.Arr("before")[1]!.ToString(),新开始=x.Arr("after")[0]!.ToString(),新结束=x.Arr("after")[1]!.ToString()
                }).ToArray();
                table.ItemsSource=changes;
                if(changes.Length==0)table.ItemsSource=result.List("changes").Select(r=>new {任务=r.S("title"),字段=r.S("field"),修改前=r.S("before"),修改后=r.S("after")}).ToArray();
                hint.Text=$"交付 {delta.S("beforeEnd","待排")}  →  {delta.S("afterEnd","待排")}    ·    直接修改 {delta.Obj("counts").I("updated")} 项    ·    联动 {delta.Obj("counts").I("linked")} 项    ·    "+Signed(delta.I("calendarDays"));
                candidate=result;apply.IsEnabled=!JsonNode.DeepEquals(Plan,result["plan"]);
            }catch(OperationCanceledException){Reset();}
            catch(Exception ex){hint.Text=ex.Message;hint.Foreground=Risk;}
        }
        fields.Add(Btn("预演",Calculate,"",2)).Margin=new(8,0,0,0);
        footer.Add(apply);
        foreach(var box in new[]{duration,start,pred}){
            box.TextChanged+=(_,_)=>Reset();
            box.KeyDown+=(_,e)=>{if(e.Key==Key.Enter){e.Handled=true;Calculate();}};
        }
        Reset();
        if(w.ShowDialog()!=true||candidate==null)return;
        if(State!=source||revision!=Revision||!Trial&&FilePath!=""&&!MatchesDisk())throw new IOException("计划已有变化，请重新预演。");
        Adopt(candidate,"应用预演");
    }
}
