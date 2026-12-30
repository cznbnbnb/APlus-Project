namespace APlus;

sealed partial class Board
{
    string DragHint(ChartGesture s)
    {
        if(s.Error!="")return s.Error;
        if(drag=="connect")
        {
            if(s.TargetId==0)return s.OldLink==null?"拖到另一任务的起点或终点":"拖到新端点，松开空白处取消";
            string relation=s.Type switch{"FS"=>"完成 → 开始","FF"=>"完成 → 完成","SS"=>"开始 → 开始",_=>"开始 → 完成"};
            string arrow=s.Reverse?" ← ":" → ";
            string pair=doc.Items[anchorId].S("title")+arrow+doc.Items[s.TargetId].S("title");
            return $"{s.Type}   {relation}   ·   {pair}";
        }
        if(drag=="percent")return $"完成度   {s.Percent}%";
        if(s.Phase is {} phase)
        {
            if(s.Pending)return $"平移整个阶段 · 正在核对 {phase.Start.AddDays(s.Days??0):MM/dd} 的排期";
            var target=DisplayedRow(phase);
            return $"平移整个阶段 · {target.Start:yyyy/MM/dd} – {target.End:yyyy/MM/dd} · {target.Days} 工作日"
                +(s.Days!=0 && target.Start!=phase.Start.AddDays(s.Days??0)?" · 已按工作日调整":"");
        }
        string action=drag switch{"resize"=>"结束","start"=>"开始",_=>"移动"};
        var task=DisplayTask(anchorId);
        string fmt=wideDates?"yyyy/MM/dd":"MM/dd";
        string dates=task.Day("start").ToString(fmt);
        if(task.I("duration")==0)action="里程碑";
        else dates+=$" – {task.Day("end").ToString(fmt)}   ·   {task.I("duration")} 天";
        return $"{action}   {dates}"+(s.Preview.Nonwork?"   ·   顺延预览":"");
    }

    void DrawDragOrigins()
    {
        var s=gesture!;
        var accent=s.Error==""?Blue:Risk;
        if(drag=="connect")
        {
            if(s.TargetId>0 && bars.TryGetValue(s.TargetId,out var b))
            {
                g.PushOpacity(.1);Box(split,b.Top+b.Height/2-rh/2,W-split,rh,accent);g.Pop();
            }
            return;
        }
        if(drag=="percent")return;
        var outline=new Pen(Sub,1.1){DashStyle=new DashStyle([3,2],0)};
        if(s.Phase!=null)
        {
            var projected=s.Original;
            g.DrawRoundedRectangle(Head,outline,projected,3,3);
            if(s.Pending || s.Error!=""){
                projected.Offset(cursor.X-origin.X,0);
                g.DrawRoundedRectangle(null,new Pen(accent,1.5){DashStyle=DashStyles.Dash},projected,3,3);
            }
        }
        foreach(var (id,bar) in bars)
        {
            var live=DisplayedBar(id,bar);
            if(id!=anchorId && bar==live)continue;
            bool milestone=doc.Items[id].I("duration")==0;
            if(live!=bar)
            {
                g.PushOpacity(.52);
                if(milestone)Diamond(bar.Left+bar.Width/2,bar.Top+bar.Height/2,10*Zoom,Sub);
                else g.DrawRoundedRectangle(Head,outline,bar,3,3);
                g.Pop();
            }
            if(id!=anchorId)continue;
            // A light halo lifts the dragged bar. Keep baseline and grid readable.
            g.PushOpacity(.15);
            var halo=live;halo.Inflate(milestone?7:4,4);
            g.DrawRoundedRectangle(accent,null,halo,7,7);g.Pop();
            if(s.Error!="")continue;
            var landing=s.Preview.Destinations.GetValueOrDefault(id,live);
            g.PushOpacity(.38);
            var pen=new Pen(accent,1){DashStyle=new DashStyle([3,3],0)};
            void Guide(double x)=>g.DrawLine(pen,new(x,hh),new(x,landing.Bottom+rh*.45));
            if(milestone)Guide(landing.Left+landing.Width/2);
            else
            {
                if(drag!="resize")Guide(landing.Left-1);
                if(drag!="start")Guide(landing.Right+1);
            }
            g.Pop();
        }
    }

    void DrawPortLink(ChartGesture s,Brush accent)
    {
        var fixedPort=Port(s.Original,s.FixedFinish);
        bool snapped=s.TargetId!=0 && bars.ContainsKey(s.TargetId);
        bool right=snapped ? s.Type[s.Reverse?0:1]=='F' : cursor.X<fixedPort.X;
        var freePort=snapped?Port(bars[s.TargetId],right):cursor;
        Point a=s.Reverse?freePort:fixedPort,b=s.Reverse?fixedPort:freePort;
        bool finish=s.Reverse?right:s.FixedFinish,atStart=!(s.Reverse?s.FixedFinish:right);
        double direction=atStart?1:-1;
        var tip=b-new Vector(direction*(snapped||s.Reverse?6:0),0);
        var points=ConnectorRoute(a.X,a.Y,finish,tip.X,tip.Y,atStart);
        var path=ConnectorPath(points);
        g.DrawGeometry(null,new Pen(Paper,5.5),path);
        var pen=new Pen(accent,2.3){StartLineCap=PenLineCap.Round,EndLineCap=PenLineCap.Round};
        g.DrawGeometry(null,pen,path);
        if(animating && s.Error=="")
        {
            double t=Math.Clamp((s.Clock.Elapsed.TotalMilliseconds-s.LastMove)/650,0,1);
            var pulse=new Pen(Paper,1.6){DashStyle=new DashStyle([4,7],-t*55),DashCap=PenLineCap.Round};
            g.PushOpacity(.65*(1-t));g.DrawGeometry(null,pulse,path);g.Pop();
        }
        foreach(double dy in new[]{-3.2,3.2})g.DrawLine(pen,tip,tip+new Vector(-direction*4.5,dy));
        Grips(anchorId,s.Original);
        int candidate=RowUnder(cursor);
        if(candidate!=anchorId && bars.TryGetValue(candidate,out var bar))Grips(candidate,bar);
    }

    void DrawChartDrag()
    {
        var s=gesture!;
        var accent=s.Error!=""?Risk:drag=="percent" && s.Percent==100?Done:Blue;
        if(drag=="connect")DrawPortLink(s,accent);
        // Keep the pointer and both ports clear, even on the first or last visible row.
        double center=drag=="connect"?cursor.Y:s.Original.Top+s.Original.Height/2;
        double height=26*Zoom, space=W-split-36;
        if(space<32 || BottomEdge-hh<height+8)return;
        string hint=s.Hint;
        if(hint.Length>120)hint=hint[..120]+"…";
        var text=new FormattedText(hint,CultureInfo.CurrentCulture,FlowDirection.LeftToRight,
            new Typeface(Face,FontStyles.Normal,FontWeights.SemiBold,FontStretches.Normal),11.5*Zoom,Ink,dpi);
        double width=Math.Min(space,Math.Ceiling(text.WidthIncludingTrailingWhitespace)+32*Zoom);
        double x=Math.Clamp(cursor.X-width/2,split+8,W-width-20);
        double padding=Math.Max(16*Zoom,rh*.55);
        double y=center-height-padding;
        if(drag=="connect")
        {
            // Put the badge on the far side of the drop row, away from the incoming line.
            if(s.TargetId!=0 && bars.TryGetValue(s.TargetId,out var target))center=target.Top+target.Height/2;
            bool below=center>s.Original.Top+s.Original.Height/2;
            y=below && center+padding+height<=BottomEdge-4 ? center+padding : center-padding-height;
            double offset=26*Zoom;
            if(cursor.X+offset+width<W-20)x=cursor.X+offset;
            else if(cursor.X-offset-width>split+8)x=cursor.X-offset-width;
        }
        if(y<hh+4)y=center+padding;
        y=Math.Clamp(y,hh+4,BottomEdge-height-4);
        // Prefer empty chart space over covering a neighbouring task or its short caption.
        double clear=x;
        foreach(var (id,bar) in bars)
        {
            var live=DisplayedBar(id,bar);
            if(live.Top>y+height+2 || live.Bottom<y-2 || live.Left>x+width+8)continue;
            double after=live.Right+Math.Min(160,64+doc.Items[id].S("title").Length*12)*Zoom;
            if(after>clear && after+width<W-20)clear=after;
        }
        x=clear;
        g.PushOpacity(.14);Box(x,y+2,width,height,Brushes.Black,7);g.Pop();
        g.DrawRoundedRectangle(Paper,new Pen(accent,1.1),new(x,y,width,height),7,7);
        g.DrawEllipse(accent,null,new(x+11*Zoom,y+height/2),3*Zoom,3*Zoom);
        Label(hint,x+20*Zoom,y,width-26*Zoom,height,Ink,11.5,true);
    }
}
