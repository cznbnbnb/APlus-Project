namespace APlus;

// A read-only chart. Render time comes entirely from the slider so scrubbing is deterministic.
sealed class ReviewTimeline : FrameworkElement
{
    Dictionary<int,O> before=[],after=[],changes=[],links=[];
    internal ReplayMarks? Marks;
    internal void MarkSteps(IEnumerable<O> played,bool includeStep,bool hidden)
    {
        Marks=new ReplayMarks{Hidden=hidden};
        Marks.Record(played,includeStep?after:before);
        InvalidateVisual();
    }
    readonly List<(Rect area,int id)> hitRows=[];
    internal int HitTask(Point p)=>hitRows.FirstOrDefault(r=>r.area.Contains(p)).id;
    List<int> sequence=[];int focus,scroll;bool compare;double phase=1;
    DateTime start,end;
    bool showLinks,table,critical;
    string[] captions=[];
    public double Progress{get=>phase;set{if(phase==value)return;phase=value;InvalidateVisual();}}
    public void Clear(){Marks=null;sequence.Clear();pages.Clear();hitRows.Clear();labels.Clear();previous.Clear();InvalidateVisual();}

    // Only continuous playback supplies frame times. A pause or a scrub isn't a slow frame.
    internal bool ShowParticles {get;set;} = SystemParameters.ClientAreaAnimation &&
        !SystemParameters.IsRemoteSession && (RenderCapability.Tier >> 16) >= 2;
    int slowFrames;
    internal void ObserveFrame(double seconds)
    {
        if(!ShowParticles)return;
        var budget=Design.Motion.WindowsReplay;
        slowFrames=seconds>budget.SlowFrameSeconds?slowFrames+1:0;
        if(slowFrames>=budget.SlowFrameCount){
            ShowParticles=false;
            InvalidateVisual();
        }
    }
    readonly InkEffect inkEffect=new();
    static readonly Typeface typeface=new(Face,FontStyles.Normal,FontWeights.Normal,FontStretches.Normal);
    readonly record struct LabelKey(string Text,double Width,Brush Ink,double Size,double Dpi);
    Dictionary<LabelKey,FormattedText> labels=[],previous=[];

    // A page covers every changed row in its span. Keep two distant groups
    // together when both fit, without losing the middle of a larger batch.
    readonly List<(int first,int second,int cut,int id)> pages=[];
    int page;
    int Capacity=>Math.Max(1,(int)((ActualHeight-34)/36));
    internal int PageCount=>Math.Max(1,pages.Count);
    internal int CurrentPage=>page;
    internal int FocusedId=>focus;
    internal int PageFor(int id){
        int row=sequence.IndexOf(id);
        return Math.Max(0,pages.FindIndex(p=>row>=p.first && row<p.first+p.cut ||
            p.second>=0 && row>=p.second && row<p.second+Capacity-1-p.cut));
    }
    internal void ShowPage(int index){
        if(pages.Count==0)return;
        page=Math.Clamp(index,0,pages.Count-1);
        focus=pages[page].id;scroll=0;InvalidateVisual();
    }
    void Paginate(){
        pages.Clear();
        page=0;
        if(compare||sequence.Count==0)return;
        int capacity=Capacity;
        var rows=Enumerable.Range(0,sequence.Count).Where(i=>changes.ContainsKey(sequence[i])).ToArray();
        int Around(int low,int high,int count)=>Math.Clamp((low+high-count+1)/2,0,Math.Max(0,sequence.Count-count));
        for(int i=0;i<rows.Length;){
            int j=i+1;
            while(j<rows.Length && rows[j]-rows[i]<capacity)j++;
            int first=Around(rows[i],rows[j-1],capacity);
            int cut=capacity,second=-1;
            if(j<rows.Length && capacity>=3){
                int group1=rows[j-1]-rows[i]+1;
                int group2=rows[^1]-rows[j]+1;
                if(group1+group2<capacity){
                    cut=Math.Clamp((capacity-1)/2,group1,capacity-1-group2);
                    first=Around(rows[i],rows[j-1],cut);
                    second=Around(rows[j],rows[^1],capacity-cut-1);
                    j=rows.Length;
                }
            }
            int id=sequence[rows[i]];
            for(int k=i;k<j;k++)if(changes[sequence[rows[k]]].B("milestone")){id=sequence[rows[k]];break;}
            pages.Add((first,second,cut,id));
            i=j;
        }
    }
    protected override void OnRenderSizeChanged(SizeChangedInfo info){
        base.OnRenderSizeChanged(info);
        if(!info.HeightChanged||compare||sequence.Count==0)return;
        Paginate();
        ShowPage(PageFor(focus));
    }
    double? split;
    double zoom=1,offset;
    internal double Divider => table?ActualWidth:Math.Clamp(split??Math.Max(350,ActualWidth*.48),
        Math.Min(298,ActualWidth*.65),Math.Max(0,ActualWidth-Math.Min(135,ActualWidth*.35)));
    internal void SetDivider(double? position){split=position;InvalidateVisual();}
    internal void ZoomBy(double factor)
    {
        double center=(offset+.5)/zoom;
        if(zoom==1 && (after.GetValueOrDefault(focus)??before.GetValueOrDefault(focus)) is O row && row["start"]!=null)
            center=((row.Day("start")-start).Days+(row.Day("end")-start).Days+1)*.5/Math.Max(1,(end-start).Days+1);
        zoom=Math.Clamp(zoom*factor,1,16);
        offset=Math.Clamp(center*zoom-.5,0,zoom-1);
        InvalidateVisual();
    }
    public void FocusId(int id){if(id==0)return;focus=id;scroll=0;InvalidateVisual();}
    public ReviewTimeline(){
        ClipToBounds=true;
        MouseMove+=(_,e)=>{
            double x=e.GetPosition(this).X;
            if(IsMouseCaptured)SetDivider(x);
            Cursor=!table&&(IsMouseCaptured||Math.Abs(x-Divider)<=7)?Cursors.SizeWE:Cursors.Arrow;
        };
        MouseLeftButtonDown+=(_,e)=>{
            if(table||Math.Abs(e.GetPosition(this).X-Divider)>7)return;
            if(e.ClickCount==2)SetDivider(null);else CaptureMouse();
            e.Handled=true;
        };
        MouseLeftButtonUp+=(_,e)=>{
            if(IsMouseCaptured){ReleaseMouseCapture();e.Handled=true;}
        };
        MouseWheel+=(_,e)=>{
            if(Keyboard.Modifiers.HasFlag(ModifierKeys.Control))ZoomBy(e.Delta>0?1.4:1/1.4);
            else if(Keyboard.Modifiers.HasFlag(ModifierKeys.Shift))offset=Math.Clamp(offset-Math.Sign(e.Delta)*.18,0,zoom-1);
            else scroll=Math.Clamp(scroll-Math.Sign(e.Delta)*3,-sequence.Count,sequence.Count);
            InvalidateVisual();e.Handled=true;
        };
    }
    public void Pair(O a,O b,O[] diff,bool comparison,O? displayStyle=null,A? displayCaptions=null)
    {
        var style=displayStyle??b.Obj("style");
        table=style.S("view")=="table";
        showLinks=!table && style.B("links",true);
        critical=style.B("critical",true);
        captions=(displayCaptions??b.Arr("visibleCaptions")).Select(x=>x!.ToString()).ToArray();
        compare=comparison;scroll=0;phase=compare?1:0;
        before=a.List("tasks").ToDictionary(t=>t.I("id"));after=b.List("tasks").ToDictionary(t=>t.I("id"));
        links=showLinks&&!compare
            ?a.Obj("plan").List("tasks").Concat(b.Obj("plan").List("tasks")).GroupBy(t=>t.I("id")).ToDictionary(g=>g.Key,g=>g.Last())
            :[];
        changes=diff.Where(t=>t.I("id")!=0).GroupBy(t=>t.I("id")).ToDictionary(g=>g.Key,g=>g.First());
        sequence=after.Keys.Concat(before.Keys.Except(after.Keys)).OrderBy(id=>(after.GetValueOrDefault(id)??before[id]).I("row")).ToList();
        if(comparison && changes.Count>0)sequence=sequence.Where(changes.ContainsKey).ToList();
        focus=diff.FirstOrDefault(t=>t.B("milestone")).I("id",changes.Keys.FirstOrDefault());
        Paginate();
        ShowPage(0);
        var dates=before.Values.Concat(after.Values).Where(t=>t["start"]!=null).ToArray();
        start=dates.Length==0?DateTime.Today:dates.Min(t=>t.Day("start"));end=dates.Length==0?start.AddDays(6):dates.Max(t=>t.Day("end"));
        InvalidateVisual();
    }
    static double Bound01(double x)=>Math.Clamp(x,0,1);
    protected override void OnRender(DrawingContext dc){
        double width=ActualWidth,height=ActualHeight;
        if(width<120||height<60)return;
        dc.DrawRectangle(Paper,null,new Rect(RenderSize));
        double dpi=VisualTreeHelper.GetDpi(this).PixelsPerDip;
        // Retain only the last frame while reusing text layout at the same width, scale and theme.
        (previous,labels)=(labels,previous);
        labels.Clear();
        FormattedText Format(string s,double max,Brush ink,double size=12){
            var key=new LabelKey(s,Math.Max(2,max),ink,size,dpi);
            if(labels.TryGetValue(key,out var text))return text;
            if(!previous.TryGetValue(key,out text))
                text=new(s,CultureInfo.CurrentCulture,FlowDirection.LeftToRight,typeface,size,ink,dpi){
                    MaxLineCount=1,MaxTextWidth=key.Width,Trimming=TextTrimming.CharacterEllipsis};
            labels.Add(key,text);
            return text;
        }
        void Caption(string s,double x,double y,double w,Brush ink,double size=12){if(w>6)dc.DrawText(Format(s,w,ink,size),new(x,y));}
        double col=Divider,viewWidth=Math.Max(1,width-col-12);
        double day=viewWidth*zoom/Math.Max(1,(end-start).Days+1);
        double origin=col-offset*viewWidth;
        bool dates=col>=295,owner=col>=416,progress=col>=493;
        double field=col-54-(owner?78:0)-(dates?112:0)-(progress?59:0);
        double dateX=field+(owner?78:0);
        double lineWidth=Math.Min(Design.Motion.BirthFront.MaxWidth,width*Design.Motion.BirthFront.WidthFraction);
        dc.DrawRectangle(Head,null,new Rect(0,0,width,34));
        Caption("序号      任务名称",8,8,field-12,Sub);
        if(owner)Caption("责任人",field,8,72,Sub);
        if(dates)Caption("起止日期",dateX,8,108,Sub);
        if(progress)Caption("进度",col-113,8,53,Sub);
        Caption("工期",col-54,8,50,Sub);
        foreach(double x in new[]{43d,field,col-54,col})if(x>0)dc.DrawLine(new Pen(Lines,1),new(x,0),new(x,height));
        if(!table){
            dc.DrawRectangle(Split,null,new Rect(col-.5,0,1,height));
            dc.DrawRoundedRectangle(Cursor==Cursors.SizeWE?Blue:Sub,null,new Rect(col-2.5,8,5,18),2.5,2.5);
        }
        var plot=new RectangleGeometry(new Rect(col,0,Math.Max(0,width-col),height));
        dc.PushClip(plot);
        int length=(end-start).Days+1;
        int tick=Math.Max(1,(int)Math.Ceiling((start.Year==end.Year?46:60)/day));
        for(int i=0;!table&&i<length;i+=day>=6?1:tick){
            double x=origin+i*day;
            if(x>width)break;
            if(x+Math.Max(60,day)<col)continue;
            var date=start.AddDays(i);
            if(day>=6&&date.DayOfWeek is DayOfWeek.Saturday or DayOfWeek.Sunday)dc.DrawRectangle(Head,null,new Rect(x,34,day,height-34));
            dc.DrawLine(new Pen(Lines,1),new(x,0),new(x,height));
            if(i%tick==0 && x>=col-1)Caption(date.ToString(start.Year==end.Year?"MM/dd":"yy/MM/dd"),x+7,8,54,Sub,11);
        }
        dc.Pop();
        if(sequence.Count==0){Caption("此版本没有任务差异",12,55,width-20,Sub);return;}
        int capacity=Capacity;
        int first=pages.Count>0 ? pages[page].first : Math.Clamp(sequence.IndexOf(focus)-capacity/2,0,Math.Max(0,sequence.Count-capacity));
        int cut=-1;
        IEnumerable<int> positions;
        if(scroll==0 && pages.Count>0 && pages[page].second>=0){
            cut=pages[page].cut;
            positions=Enumerable.Range(first,cut).Concat(Enumerable.Range(pages[page].second,capacity-1-cut));
        }else{
            scroll=Math.Clamp(scroll,-first,Math.Max(0,sequence.Count-capacity)-first);
            positions=Enumerable.Range(first+scroll,Math.Min(capacity,sequence.Count));
        }
        hitRows.Clear();var drawn=new Dictionary<int,Rect>();double y=34;
        foreach(var (k,index) in positions.Select((v,i)=>(v,i))){
            if(index==cut){dc.DrawRectangle(Stage,null,new Rect(0,y,width,32));Caption("···    中间未变动的任务已收起",14,y+8,width-20,Sub);y+=32;}
            int id=sequence[k];O? old=before.GetValueOrDefault(id),now=after.GetValueOrDefault(id);var t=now??old!;
            bool add=old==null,del=now==null,selected=changes.ContainsKey(id);
            double grow=compare?1:add?Bound01(phase/.185):del?1-Bound01((phase-Design.Motion.CloseStart)/(1-Design.Motion.CloseStart)):1;
            double h=36*grow;if(h<1)continue;hitRows.Add((new Rect(0,y,width,h),id));
            double reveal=compare?1:add?Bound01((phase-.17)/.62):del?1-Bound01(phase/Design.Motion.DustEnd):1;
            var tint=selected ? Design.Color(changes[id].S("swatch",del?"amber":"blue")) : Marks?.ColorFor(id);
            if(tint!=null && (phase<1||Marks?.Hidden!=true)){
                double marker=compare||!selected?1:add?Bound01((phase-.16)/.09):del?reveal:1;
                dc.PushOpacity(Design.Motion.ReplayMarks.RowOpacity*marker);
                dc.DrawRectangle(tint,null,new Rect(0,y,width,h));dc.Pop();
                dc.PushOpacity(marker);dc.DrawRectangle(tint,null,new Rect(0,y,Design.Motion.ReplayMarks.EdgeWidth,h));dc.Pop();
            }
            dc.PushClip(new RectangleGeometry(new Rect(0,y,width,h)));
            dc.DrawLine(new Pen(Lines,1),new(0,y+h-.5),new(width,y+h-.5));
            Caption(t.S("row"),9,y+10,36,Sub);
            double mid=y+18;
            bool changed=old!=null && now!=null;
            string title=changed&&phase<.5?old!.S("title"):t.S("title");
            string duration=changed&&phase<.5?old!.S("duration"):t.S("duration");
            var visible=changed&&phase<.5?old!:t;
            if(ShowParticles&&!compare&&add&&id==focus&&reveal>0&&reveal<1){
                var glow=C(0x174fa5,0xa5e6ff).Color;
                var clear=Color.FromArgb(0,glow.R,glow.G,glow.B);
                var wash=new LinearGradientBrush(clear,clear,0);
                wash.GradientStops.Add(new GradientStop(Color.FromArgb(41,glow.R,glow.G,glow.B),.5));
                double span=lineWidth*Design.Motion.BirthFront.LightWidthFactor,front=reveal*(width+span)-span;
                dc.DrawRectangle(wash,null,new Rect(front,y,span,h));
                foreach(double yy in new[]{y,y+h-Design.Motion.BirthFront.EdgeHeight})dc.DrawRectangle(wash,null,new Rect(front,yy,span,Design.Motion.BirthFront.EdgeHeight));
            }
            void CellText(string value,double x,double cellWidth,Brush brush,bool featured=false){
                if(cellWidth<=2||string.IsNullOrEmpty(value)||reveal<=0)return;
                var text=Format(value,cellWidth,brush);
                var at=new Point(x,y+10);
                if(reveal>=1){dc.DrawText(text,at);return;}
                double w=Math.Min(text.Width,text.MaxTextWidth);
                if(w<=0)return;
                double edge=w*(del?1-reveal:reveal);
                dc.PushClip(new RectangleGeometry(new Rect(del?x+edge:x,at.Y-2,w*reveal,text.Height+4)));
                dc.DrawText(text,at);
                dc.Pop();
                if(featured)inkEffect.Paint(dc,text,at,edge,del,ShowParticles);
            }
            CellText(title,48,field-55,del?Warn:Ink,id==focus);
            if(owner)CellText(visible.S("owner"),field+4,70,Sub);
            if(progress)CellText(visible.S("progress")+"%",col-113,53,Sub);
            if(dates)CellText(visible["start"]==null?"待定":visible.Day("start").ToString("MM/dd")+" – "+visible.Day("end").ToString("MM/dd"),dateX,108,Sub);
            CellText(duration+" 天",col-50,47,Sub);
            if(table){dc.Pop();y+=h;continue;}
            dc.PushClip(plot);
            Rect Span(O row)=>new(origin+(row.Day("start")-start).Days*day,mid-6,Math.Max(4,(row.Day("end")-row.Day("start")).Days*day+day-2),12);
            if(old?["start"]!=null && (compare||changed&&selected)){
                Rect prev=Span(old);prev.Y-=5;dc.DrawRoundedRectangle(null,new Pen(Sub,1.2),prev,3,3);
            }
            if(t["start"]!=null && (!del||!compare)){
                var rect=Span(t);
                if(!compare && old?["start"]!=null && !del){
                    var from=Span(old);double u=phase*phase*(3-2*phase);
                    rect.X=from.X+(rect.X-from.X)*u;rect.Width=from.Width+(rect.Width-from.Width)*u;
                }
                if(compare)rect.Y+=6;
                drawn[id]=rect;
                var color=t.I("progress")==100?Done:critical&&t.B("critical")?Risk:Blue;
                if(t.I("duration")==0){
                    var center=new Point(rect.X+rect.Width/2,mid);dc.PushOpacity(reveal);dc.PushTransform(new RotateTransform(45,center.X,center.Y));dc.DrawRectangle(color,null,new Rect(center.X-5,center.Y-5,10,10));dc.Pop();dc.Pop();
                    drawn[id]=new Rect(center.X-6,mid-6,12,12);
                }else {
                    var part=new Rect(rect.X+(del?rect.Width*(1-reveal):0),rect.Y,rect.Width*reveal,rect.Height);
                    dc.PushOpacity(selected?1:.6);dc.DrawRoundedRectangle(color,null,part,3,3);
                    int completed=visible.I("progress");
                    if(completed is >0 and <100)dc.DrawRoundedRectangle(Done,null,new Rect(part.X,part.Y,part.Width*completed/100,part.Height),3,3);
                    dc.Pop();
                    if(!compare&&selected&&id==focus){
                        string caption=string.Join("  ",captions.Select(k=>k switch{
                            "duration"=>duration+" 天","progress"=>visible.S("progress")+"%",
                            "dates"=>visible.Day("start").ToString("MM/dd")+"–"+visible.Day("end").ToString("MM/dd"),
                            _=>Editor.Raw(visible,k)}).Where(v=>v!=""));
                        double room=width-rect.Right-10;
                        if(room>78)CellText(caption,rect.Right+8,room,Ink);
                        else if(rect.Left-col>95){
                            double space=Math.Min(rect.Left-col-12,Format(caption,Math.Max(100,width),Ink).Width+2);
                            CellText(caption,rect.Left-space-8,space,Ink);
                        }
                    }
                }
            }
            dc.Pop();dc.Pop();y+=h;
        }
        if(compare||!showLinks)return;
        dc.PushClip(plot);
        foreach(bool red in new[]{false,true})foreach(var (id,b) in drawn){
            var row=after.GetValueOrDefault(id)??before[id];
            foreach(var edge in links[id].List("links")){
                int parent=edge.I("id"); if(!drawn.TryGetValue(parent,out var a))continue;
                bool driving=critical && row.B("critical") && (after.GetValueOrDefault(parent)??before[parent]).B("critical") && row.Arr("drivingPredecessors").Any(n=>n!.GetValue<int>()==parent);if(driving!=red)continue;
                var type=edge.S("type","FS");double x1=type[0]=='F'?a.Right:a.Left,x2=type[1]=='F'?b.Right:b.Left;
                bool fromFinish=type[0]=='F',toStart=type[1]=='S';
                double sx=x1+(fromFinish?7:-7),ex=x2+(toStart?-7:7),ay=a.Y+6,by=b.Y+6;
                bool gone=!after.ContainsKey(id)||!after.ContainsKey(parent),added=!before.ContainsKey(id)||!before.ContainsKey(parent);
                double p=gone?1-Bound01(phase/.23):added?Bound01((phase-Design.Motion.CloseStart)/(1-Design.Motion.CloseStart)):1;
                var pen=new Pen(Design.Color(red?"criticalLink":"connector"),red?Design.Layout.Connector.Critical:Design.Layout.Connector.Normal);
                List<Point> path=[new(x1,ay)];
                if(fromFinish!=toStart){
                    double x=fromFinish?Math.Max(sx,ex):Math.Min(sx,ex);
                    path.Add(new(x,ay));path.Add(new(x,by));
                }else if(fromFinish?sx<=ex:sx>=ex){
                    path.Add(new(ex,ay));path.Add(new(ex,by));
                }else{
                    double bend=ay+Math.Sign(by-ay)*Math.Min(18,Math.Abs(by-ay)/2);
                    path.AddRange([new(sx,ay),new(sx,bend),new(ex,bend),new(ex,by)]);
                }
                path.Add(new(x2,by));
                LinkAnimation.Draw(dc,path,pen,p,toStart);
            }
        }
        dc.Pop();
    }
}

sealed class InkEffect
{
    FormattedText? source;
    Point?[] columns=[];

    // One outline sample per horizontal unit. The sweep visits only the narrow band at the edge.
    public void Paint(DrawingContext dc,FormattedText text,Point origin,double edge,bool remove,bool particles)
    {
        var ink=remove?Warn:C(0x174fa5,0xa5e6ff);
        if(!particles){
            dc.DrawRectangle(ink,null,new Rect(origin.X+edge,origin.Y,1.5,text.Height));
            return;
        }
        if(source!=text){
            source=text;
            columns=new Point?[(int)Math.Ceiling(Math.Min(text.Width,text.MaxTextWidth))];
            void Sample(Point p){
                int x=(int)Math.Floor(p.X);
                if(x>=0&&x<columns.Length)columns[x]=p;
            }
            foreach(var figure in text.BuildGeometry(default).GetFlattenedPathGeometry(.5,ToleranceType.Absolute).Figures){
                Sample(figure.StartPoint);
                foreach(var segment in figure.Segments){
                    if(segment is PolyLineSegment poly)foreach(var p in poly.Points)Sample(p);
                    else if(segment is LineSegment line)Sample(line.Point);
                }
            }
        }
        dc.PushOpacity(.72);
        int limit=Design.Motion.WindowsReplay.ParticleLimit,first=(int)Math.Ceiling(edge);
        for(int x=first;x<Math.Min(columns.Length,first+limit);x++){
            if(columns[x] is not Point p)continue;
            double drift=Math.Min(1,(p.X-edge)/limit),r=.45+drift*.65;
            double lift=(x*37%97/96.0-.5)*23*drift;
            dc.DrawEllipse(ink,null,new Point(origin.X+p.X+drift*7,origin.Y+p.Y+lift),r,r);
        }
        dc.Pop();
    }
}
