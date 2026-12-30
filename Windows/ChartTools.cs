namespace APlus;
sealed partial class Board
{
    (int From,int To,string Type)? chosenLink;
    DateTime? dateMark;
    DateTime? brushEnd;
    readonly DispatcherTimer repeatDuration=new(){Interval=TimeSpan.FromMilliseconds(420)};
    int durationStep, durationCount;
    bool sweepCandidate;
    int[] savedSelection=[];
    int savedSelected;
    internal bool ClearPick(){
        if(chosenLink==null && dateMark==null)return false;
        chosenLink=null;dateMark=brushEnd=null;InvalidateVisual();doc.Status();return true;
    }
    internal bool EditPicked(){
        if(chosenLink is not {} link)return false;
        doc.RelationsPanel(link.To,link.From,link.Type);return true;
    }
    Rect Projected(Entry row,int index){
        if(row.IsPhase)return PhaseBar(row,index);
        return BarRect(row.Start,row.End,row.Task!.I("duration")==0,Top(index)+rh/2);
    }
    Rect BarRect(DateTime start,DateTime end,bool milestone,double center){
        double x=DateX(start),width=((end-start).Days+1)*dayWidth;
        if(milestone){x+=dayWidth/2-5;width=10;}
        return new(x+1,center-5.5*Zoom,Math.Max(1,width-2),11*Zoom);
    }
    double ClearLane(double x,double min,double max,double a,double b)
    {
        if(max-min<4)return x;
        foreach(var (id,bar) in bars){
            var r=DisplayedBar(id,bar);
            if(r.Top>=Math.Max(a,b)||r.Bottom<=Math.Min(a,b))continue;
            if(x>=r.Left-3&&x<=r.Right+3 && r.Left-4>=min)x=r.Left-4;
        }
        return Math.Clamp(x,min,max);
    }
    void DrawRange()
    {
        if(dateMark==null)return;
        DateTime start=dateMark.Value,end=brushEnd??start;
        if(brushEnd==null && doc.Items.TryGetValue(doc.Selected,out var item) && Editor.DisplayFields(item,"start") is {} span && span["start"]!=null){
            start=span.Day("start");end=span.Day("end");
        }
        if(start>end)(start,end)=(end,start);
        var pen=new Pen(Blue,1.2){DashStyle=new DashStyle([4,3],0)};
        double left=DateX(start),right=DateX(end.AddDays(1));
        g.PushOpacity(.055);Box(left,hh,right-left,H-hh,Blue);g.Pop();
        if(start==end)left+=dayWidth/2;
        g.DrawLine(pen,new(left,hh),new(left,H));
        if(start!=end)g.DrawLine(pen,new(right,hh),new(right,H));
    }
    void DrawMark()
    {
        double x=Math.Clamp(DateX(dateMark!.Value),split,Math.Max(split,W-168));
        Box(x,0,168,hh/2,Light,3);
        Label(dateMark.Value.ToString("yyyy-MM-dd dddd",CultureInfo.GetCultureInfo("zh-CN")),x+4,0,160,hh/2,Blue,11,true,true);
    }
    void RangeHint(int other){
        if(!doc.Items.TryGetValue(doc.Selected,out var a)||!doc.Items.TryGetValue(other,out var b)||a["phaseSummary"]!=null||b["phaseSummary"]!=null||a["start"]==null||b["start"]==null)return;
        var start=a.Day("start")>b.Day("start")?a.Day("start"):b.Day("start");
        var end=a.Day("end")<b.Day("end")?a.Day("end"):b.Day("end");
        int n=(end-start).Days+1;
        doc.Status(other==doc.Selected?$"{a.S("start")}  –  {a.S("end")}":$"{a.S("title")}  /  {b.S("title")}    "+(n>0?$"重叠 {n} 天":n==0?"紧接":$"相隔 {-n} 天"));
    }
    void ZoomRange(DateTime a,DateTime b){
        if(a>b)(a,b)=(b,a);
        double newDay=Math.Clamp((W-split)/Math.Max(3,(b-a).Days+3),.4,130);
        TimeZoom*=newDay/dayWidth;
        MeasureChart();Pan+=(DateX(a)-dayWidth)-ChartStart;MeasureChart();InvalidateVisual();
    }
    internal void ZoomSelection(){
        var items=doc.SelectedIDs.Where(doc.Items.ContainsKey).Select(id=>Editor.DisplayFields(doc.Items[id],"start")).Where(t=>t["start"]!=null).ToArray();
        if(items.Length!=0)ZoomRange(items.Min(t=>t.Day("start")),items.Max(t=>t.Day("end")));
    }
    void Sweep(Point p)
    {
        if(p.Y<hh+6)Y-=rh;
        if(p.Y>H-10)Y+=rh;
        MeasureChart();
        if(rows.Count==0)return;
        int i=Math.Clamp(Hit(p),0,rows.Count-1);
        if(rows[i].Task==null||rows[i].HasChild)return;
        doc.SelectedIDs=RangeBetween(anchorId,rows[i].Id);doc.Selected=rows[i].Id;doc.Col=anchorColumn;
        InvalidateVisual();doc.Status();
    }
    void StepDuration()
    {
        if(drag!="duration" || !doc.Items.ContainsKey(anchorId)){repeatDuration.Stop();return;}
        durationCount=Math.Clamp(durationCount+durationStep,0,10000);
        doc.Status("工期  "+durationCount+" 天，松开应用");InvalidateVisual();
    }
    bool Splice(Point p){
        if(p.X<split || !Links)return false;
        var match=Relations(p).FirstOrDefault(x=>x.Type=="FS" && x.From!=anchorId&&x.To!=anchorId);
        if(match==default)return false;
        var next=doc.Transform("splice",new O{["id"]=anchorId,["from"]=match.From,["to"]=match.To});
        if(Confirm($"将「{doc.Items[anchorId].S("title")}」插入「{doc.Items[match.From].S("title")}」与「{doc.Items[match.To].S("title")}」之间？\n预计交付 {next.S("end")}"))doc.Adopt(next,"插入依赖连线");
        return true;
    }
}
