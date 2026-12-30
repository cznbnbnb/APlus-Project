namespace APlus;

sealed partial class Board
{
    readonly Stopwatch flowClock=new();
    readonly DispatcherTimer flowFrames=new(){Interval=TimeSpan.FromMilliseconds(24)};
    HashSet<(int From,int To,string Type)> edges=[];
    Dictionary<(int From,int To,string Type),double> entering=[];
    bool showingLinks, committingLink;
    void IndexLinks()
    {
        var next=originals.SelectMany(t=>t.Value.List("links").Select(l=>(From:l.I("id"),To:t.Key,Type:l.S("type","FS"))))
            .Where(l=>doc.ActiveDependency(l.From,l.To)).ToHashSet();
        bool showing=Links&&gantt;
        if(!showing||printing||!SystemParameters.ClientAreaAnimation||!doc.Shell.ShowInTaskbar){
            StopFlow();
        }else{
            var changes=showingLinks?next.Except(edges).ToArray():next.ToArray();
            if(changes.Length>0){
                var receivers=changes.Select(k=>k.To).ToHashSet();
                var second=changes.Where(k=>receivers.Contains(k.From)).Select(k=>k.To).ToHashSet();
                entering=changes.ToDictionary(k=>k,k=>committingLink?0:(showingLinks?.32:.10)+
                    Design.Motion.Dependency.LevelDelaySeconds*(second.Contains(k.From)?2:receivers.Contains(k.From)?1:0));
                flowClock.Reset();
            }
        }
        edges=next;showingLinks=showing;
    }
    void StopFlow(){flowFrames.Stop();flowClock.Reset();entering.Clear();}
    void FlowFrames()
    {
        if(entering.Count==0||flowClock.IsRunning||!IsVisible)return;
        flowClock.Start();flowFrames.Start();
    }
}

static class LinkAnimation
{
    // Length-based interpolation keeps long vertical and short horizontal runs at the same speed.
    public static void Draw(DrawingContext dc,IReadOnlyList<Point> pts,Pen pen,double progress,bool atStart)
    {
        if(progress<=0||pts.Count<2)return;
        double total=0;
        for(int i=1;i<pts.Count;i++)total+=(pts[i]-pts[i-1]).Length;
        var timing=Design.Motion.Dependency;
        double remaining=total*Math.Min(1,progress/timing.ArrowStart),fade=Math.Clamp((1-progress)/(1-timing.ArrowStart),0,1);
        var tip=pts[0];
        for(int i=1;i<pts.Count;i++){
            var v=pts[i]-pts[i-1];double len=v.Length;
            if(len<.001)continue;
            tip=pts[i-1]+v*Math.Min(1,remaining/len);
            dc.DrawLine(pen,pts[i-1],tip);
            if(remaining<len){
                dc.PushOpacity(.32*fade);
                dc.DrawLine(new Pen(pen.Brush,pen.Thickness+1.9),tip-v*(Math.Min(remaining,23)/len),tip);
                dc.Pop();break;
            }
            remaining-=len;
        }
        double arrow=Math.Clamp((progress-timing.ArrowStart)/(timing.ArrowEnd-timing.ArrowStart),0,1);
        if(arrow>0)foreach(double side in new[]{-3d,3d})
            dc.DrawLine(pen,tip+new Vector(atStart?-4:4,side)*arrow,tip);
        if(fade>0){
            dc.PushOpacity(.25*fade);dc.DrawEllipse(pen.Brush,null,tip,4,4);dc.Pop();
            dc.DrawEllipse(pen.Brush,null,tip,1.9*fade,1.9*fade);
        }
    }
}
