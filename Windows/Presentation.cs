namespace APlus;

sealed partial class Board
{
    // Store points relative to the column or time axis where the stroke began.
    sealed record Mark(string? Column,List<Point> Points);
    readonly List<Mark> marks=[];
    Mark? drawing;
    internal int MarkCount=>marks.Count;
    double MarkOrigin(string? field)=>field==null?ChartStart-Pan:cols.FirstOrDefault(c=>c.Key==field).Left;
    internal void StartMark(Point p)
    {
        if(!doc.ReadOnlyMode||ReviewOriginal!=null||p.Y<hh||p.Y>=BottomEdge)return;
        var column=gantt&&p.X>=split?null:Field(p);
        drawing=new Mark(column,[]);
        marks.Add(drawing);ExtendMark(p);
    }
    internal void ExtendMark(Point p)
    {
        if(drawing==null)return;
        var point=new Point((p.X-MarkOrigin(drawing.Column))/Zoom,(p.Y+Y-hh)/Zoom);
        if(drawing.Points.Count>0&&(drawing.Points[^1]-point).Length<1)return;
        drawing.Points.Add(point);InvalidateVisual();
    }
    internal void EndMark()
    {
        if(drawing==null)return;
        drawing=null;
        if(IsMouseCaptured)ReleaseMouseCapture();
    }
    internal void UndoMark(){EndMark();if(marks.Count>0)marks.RemoveAt(marks.Count-1);InvalidateVisual();}
    internal void ClearMarks(){EndMark();marks.Clear();InvalidateVisual();}
    void DrawMarks()
    {
        if(marks.Count==0||printing||!doc.ReadOnlyMode)return;
        LimitDrawing(0,hh,W,Math.Max(0,BottomEdge-hh));
        var ink=C(0xe94731,0xff705a);
        Pen Stroke(Brush b,double width)=>new(b,width){StartLineCap=PenLineCap.Round,EndLineCap=PenLineCap.Round,LineJoin=PenLineJoin.Round};
        var halo=Stroke(Paper,5.5);var color=Stroke(ink,3);
        foreach(var mark in marks){
            var x=MarkOrigin(mark.Column);
            Point Map(Point p)=>new(p.X*Zoom+x,hh+p.Y*Zoom-Y);
            var first=Map(mark.Points[0]);
            if(mark.Points.Count==1){g.DrawEllipse(ink,null,first,2,2);continue;}
            var path=new StreamGeometry();
            using(var c=path.Open()){
                c.BeginFigure(first,false,false);
                for(int i=1;i<mark.Points.Count;i++)c.LineTo(Map(mark.Points[i]),true,true);
            }
            path.Freeze();g.DrawGeometry(null,halo,path);g.DrawGeometry(null,color,path);
        }
        g.Pop();
    }
}

sealed partial class Editor
{
    internal void PhaseGroup(string? name)
    {
        if(!Commit()||ReadOnlyMode||SelectedIDs.Count==0)return;
        var update=Transform("phaseGroup",new O{["ids"]=JsonSerializer.SerializeToNode(SelectedIDs),["hideDone"]=HideDone,["name"]=name});
        if(!JsonNode.DeepEquals(Plan,update["plan"]))Adopt(update,name==null?"移出一级阶段":"编入子阶段");
    }
    void AddPhase()
    {
        var name=Ask("将所选任务编入新阶段","阶段名称","","已有阶段会保留，新阶段建在其下。")?.Trim();
        if(!string.IsNullOrEmpty(name))PhaseGroup(name);
    }
    internal void NewPhase()
    {
        if(!Commit()||ReadOnlyMode)return;
        var w=Dialog("新增阶段",450);
        var fields=new StackPanel{Margin=new(19)};w.Content=fields;
        var phase=Input("",260);Labeled(fields,"阶段名称",phase);
        var first=Input("",260);Labeled(fields,"第一项任务",first);
        var tip=fields.Add(Text("在计划末尾创建。阶段自动汇总组内任务，不占任务编号。",12,Sub));
        tip.TextWrapping=TextWrapping.Wrap;tip.Margin=new(0,8,0,16);
        var buttons=fields.Add(Row());buttons.HorizontalAlignment=HorizontalAlignment.Right;
        buttons.Add(Btn("取消",()=>w.DialogResult=false));
        var create=buttons.Add(Btn("创建阶段",()=>w.DialogResult=true,"",1));
        void Validate(){
            create.IsEnabled=phase.Text.Any(c=>!char.IsWhiteSpace(c)&&c!='/'&&c!='／')&&!string.IsNullOrWhiteSpace(first.Text);
            create.Opacity=create.IsEnabled?1:.45;
        }
        phase.TextChanged+=(_,_)=>Validate();first.TextChanged+=(_,_)=>Validate();Validate();
        w.Loaded+=(_,_)=>phase.Focus();
        w.KeyDown+=(_,e)=>{
            if(e.Key==Key.Escape)w.DialogResult=false;
            if(e.Key==Key.Enter){if(create.IsEnabled)w.DialogResult=true;else first.Focus();}
        };
        if(w.ShowDialog()!=true)return;
        var name=phase.Text.Trim();
        if(Change("新增阶段「"+name+"」",Edit("add",null,"title",first.Text.Trim(),"phase",name)))
            NavigateTo(Selected);
    }
    internal void NewTask(bool milestone)
    {
        if(!Commit()||ReadOnlyMode)return;
        var w=PanelWindow(milestone?"新增里程碑":"新增并填写任务详情",645,milestone?484:625,out var root);
        var footer=root.Add(new StackPanel(),Dock.Bottom);
        var fields=new StackPanel();
        root.Add(new ScrollViewer{Content=fields,VerticalScrollBarVisibility=ScrollBarVisibility.Auto});
        var title=Input("",380);Labeled(fields,milestone?"里程碑名称":"任务名称",title);
        var duration=Input(milestone?"0":"1",108);if(!milestone)Labeled(fields,"工期（天）",duration);
        var start=new DatePicker{Width=190};Labeled(fields,milestone?"日期（可选）":"最早开始日",start);
        var pred=Input("",290);Labeled(fields,"前置任务",pred);
        var owner=Input("",290);Labeled(fields,"责任人",owner);
        var phase=Input(Task.S("phase"),290);Labeled(fields,"阶段",phase);
        var note=Input("",380);note.AcceptsReturn=true;note.Height=65;note.TextWrapping=TextWrapping.Wrap;
        if(!milestone)Labeled(fields,"描述",note);
        w.Loaded+=(_,_)=>title.Focus();
        PreviewForm(w,footer,()=>{
            if(title.Text.Trim()=="")throw new InvalidOperationException("尚未修改，请先填写名称。");
            var edit=Edit("add",null,"title",title.Text.Trim(),"duration",duration.Text.Trim(),"owner",owner.Text,
                "note",note.Text,"phase",phase.Text,"pred",pred.Text);
            if(start.SelectedDate is {} date)edit.Obj("fields")["start"]=date.Iso();
            if(Selected>0)edit.Obj("fields")["after"]=Selected.ToString();
            return PreviewEdits(edit);
        },milestone?"新增里程碑":"新增任务");
    }
}
