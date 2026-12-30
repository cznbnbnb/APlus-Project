namespace APlus;

sealed partial class Board
{
    // Keep every rendered part of a date preview together while the next one is in flight.
    sealed class ChartPreview
    {
        public bool Nonwork;
        public readonly Dictionary<int,O> Tasks = [];
        public readonly Dictionary<string,Entry> Phases = [];
        public readonly Dictionary<int,Rect> Destinations = [];
    }

    // One pointer capture owns its previews. The document, selection geometry and undo stack
    // remain untouched until the mouse is released.
    sealed class ChartGesture(O state, Rect bar, bool finish)
    {
        public readonly O State = state;
        public readonly Rect Original = bar;
        public readonly bool FixedFinish = finish;
        public Entry? Phase;
        public (int From,int To,string Type)? OldLink;
        public bool Reverse, Started, Pending;
        public double? LastDateX;
        public int? Days;
        public int Percent = -1, TargetId;
        public string Type = "", Error = "", Hint = "";
        public O[] Edits = [];
        public ChartPreview Preview = new();
        public readonly Dictionary<int,Rect> Frames = [];
        public readonly Stopwatch Clock = Stopwatch.StartNew();
        public double LastMove, LastFrame;
    }

    ChartGesture? gesture;
    bool Dragging => !printing && gesture is { Started:true };
    readonly DispatcherTimer previewTimer = new(){ Interval=TimeSpan.FromMilliseconds(36) };
    bool previewBusy, animating;
    Entry DisplayedRow(Entry row) => Dragging && row.IsPhase ? gesture!.Preview.Phases.GetValueOrDefault(row.Group,row) : row;
    O DisplayTask(int id) => Dragging && gesture!.Preview.Tasks.TryGetValue(id,out var t) ? t : doc.Items[id];
    Rect DisplayedBar(int id,Rect original) => Dragging ? gesture!.Frames.GetValueOrDefault(id,original) : original;

    Rect PhaseBar(Entry phase,int row)
    {
        double left=DateX(phase.Start)+1;
        return new(left,Top(row)+rh/2-4*Zoom,Math.Max(5,DateX(phase.End)+dayWidth-left-1),8*Zoom);
    }
    Rect TimelinePhaseLabel(Entry phase,int row)
    {
        double left=8,right=W-18;
        if(phase.Start<=phase.End){
            var b=PhaseBar(phase,row);
            if(b.Left-left>Math.Min(220,W*.35))right=b.Left-6;
            else if(right-b.Right>92)left=b.Right+6;
            else{
                left=Math.Max(left,b.Left+10);
                right=Math.Min(right,Math.Max(W*.38,b.Left+b.Width*.46));
            }
        }
        double wanted=(34+13*phase.Title.Length+(phase.Start>phase.End?52:0))*Zoom;
        return new(left,Top(row)+rh/2-9*Zoom,Math.Max(0,Math.Min(wanted,right-left)),18*Zoom);
    }
    bool OnPhaseBar(int i,Point p)
    {
        if(p.X<split || p.Y<hh || p.Y>=BottomEdge || i<0 || i>=rows.Count || !gantt)return false;
        var phase=rows[i];
        if(!phase.IsPhase||phase.Start>phase.End||TimelineOnly&&TimelinePhaseLabel(phase,i).Contains(p))return false;
        var hit=PhaseBar(phase,i);
        hit.Inflate(5,Math.Min(6,(rh-hit.Height)/2));
        return hit.Contains(p);
    }
    void ArmPhase(int i)
    {
        drag="phase";anchorId=0;chosenLink=null;dateMark=brushEnd=null;
        gesture=new(doc.State,PhaseBar(rows[i],i),false){Phase=rows[i]};
        ResetHover();InvalidateVisual();
    }

    void ArmBar(int id,Point p)
    {
        var part=Part(id,p);
        if(part=="")return;
        drag=part;anchorId=id;
        var bar=bars[id];
        gesture=new(doc.State,bar,p.X>bar.Left+bar.Width/2);
        ResetHover();
    }

    // Pull the nearer end of an existing connector. The opposite port stays attached.
    void ArmLink((int From,int To,string Type) link,Point p)
    {
        Rect Bounds(int id)=>bars.TryGetValue(id,out var b)?b:Projected(rows[indexes[id]],indexes[id]);
        var from=Bounds(link.From);var to=Bounds(link.To);
        bool reverse=(p-Port(from,link.Type[0]=='F')).LengthSquared < (p-Port(to,link.Type[1]=='F')).LengthSquared;
        drag="connect";anchorId=reverse?link.To:link.From;
        gesture=new(doc.State,reverse?to:from,link.Type[reverse?1:0]=='F'){OldLink=link,Reverse=reverse};
    }

    O[] LinkEdits(ChartGesture s)
    {
        int from=s.Reverse?s.TargetId:anchorId, to=s.Reverse?anchorId:s.TargetId;
        if(s.OldLink==(from,to,s.Type))return [];
        if(!doc.ActiveDependency(from,to)){s.Error="子任务不能依赖自己的阶段";return [];}
        if(edges.Contains((from,to,s.Type))){s.Error="已存在这条依赖";return [];}
        var edits=new List<O>();
        List<string> Parts(int id)=>doc.Items[id].S("rowPred").Split(',',StringSplitOptions.TrimEntries|StringSplitOptions.RemoveEmptyEntries).ToList();
        O Set(int id,List<string> parts)=>Edit("update",id,"pred",string.Join(", ",parts));
        var entries=Parts(to);
        int index=entries.Count;
        string suffix="";
        if(s.OldLink is {} old)
        {
            var links=originals[old.To].List("links").ToList();
            int pos=links.FindIndex(l=>l.I("id")==old.From && l.S("type","FS")==old.Type);
            var prior=old.To==to?entries:Parts(old.To);
            if(pos<0||pos>=prior.Count){s.Error="原依赖已变更";return [];}
            // Retain lag and simultaneous milestone handoffs. The engine validates the new pair.
            var link=links[pos];
            int lag=link.I("lag");
            suffix=(link.B("sameTime")?"=":"")+(lag==0?"":lag.ToString("+0;-0",CultureInfo.InvariantCulture));
            prior.RemoveAt(pos);
            if(old.To==to)index=pos;
            else edits.Add(Set(old.To,prior));
        }
        entries.Insert(index,doc.Items[from].S("row")+s.Type+suffix);
        edits.Add(Set(to,entries));
        return edits.ToArray();
    }

    void UpdateChartDrag(Point p)
    {
        if(gesture is not {} s)return;
        if(doc.ReadOnlyMode || s.State!=doc.State){ClearDrag(true);return;}
        cursor=p;
        if(s.LastDateX==p.X)return;
        if(!s.Started)
        {
            s.Started=true;dateMark=brushEnd=null;StopFlow();
            Cursor=drag switch{"move" or "phase"=>Cursors.SizeAll,"connect"=>Cursors.Cross,_=>Cursors.SizeWE};
        }
        s.LastMove=s.Clock.Elapsed.TotalMilliseconds;
        if(drag=="connect")
        {
            var target=Target(p);
            int id=target?.id??0;
            bool self=id==0 && RowUnder(p)==anchorId && Part(anchorId,p)!="";
            if(id!=s.TargetId || (target?.type??"")!=s.Type || self!=(s.Error=="不能连接自身"))
            {
                s.TargetId=id;s.Type=target?.type??"";
                s.Error=self?"不能连接自身":"";
                QueuePreview(s,id>0?LinkEdits(s):[]);
            }
        }
        else if(drag=="percent")
        {
            int value=Math.Clamp((int)Math.Round((p.X-s.Original.Left)*100/s.Original.Width),0,100);
            if(s.Percent!=value)
            {
                s.Percent=value;
                var t=doc.Items[anchorId];
                s.Error=Editor.Constraint(t,"",value) is {} key?t.S(key):"";
                if(s.Error!=""){
                    s.Preview=new();s.Edits=[];
                    RefreshDrag(s);return;
                }
                var shown=t.Copy();shown["progress"]=value;s.Preview.Tasks[anchorId]=shown;
                foreach(var phase in parents[anchorId])
                {
                    var summary=phase.Snapshot();
                    summary.Progress=(summary.ProgressTotal+value-t.I("progress"))/summary.Count;
                    s.Preview.Phases[phase.Group]=summary;
                }
                s.Edits=t.I("progress",-1)==value?[]:[Edit("update",anchorId,"progress",value.ToString())];
            }
        }
        else if(s.Phase is {} phase)
        {
            int days=Math.Abs(p.X-origin.X)<2?0:(int)Math.Round((p.X-origin.X)/dayWidth,MidpointRounding.AwayFromZero);
            s.LastDateX=p.X;
            if(s.Days!=days)
            {
                s.Days=days;s.Error="";
                QueuePreview(s,days==0?[]:[PhaseEdit(phase,phase.Start.AddDays(days))]);
            }
        }
        else
        {
            int days=Delta(p);
            if(s.Days!=days)
            {
                s.Days=days;s.Error="";
                var task=doc.Items[anchorId];
                int span=(task.Day("end")-task.Day("start")).Days;
                if(drag=="start"&&days>span || drag=="resize"&&days < -span)s.Error="开始不能晚于结束";
                QueuePreview(s,days==0||s.Error!=""?[]:[DateEdit(anchorId,drag,days)]);
            }
            // Snapping can put the painted grip ahead of or behind the pointer. Resume
            // from the painted position without a reverse jump, catching up over travel.
            var b=s.Original;
            var shown=s.Frames.GetValueOrDefault(anchorId,b);
            double step=p.X-(s.LastDateX??origin.X);
            s.LastDateX=p.X;
            double Follow(double current,double raw) =>
                Math.Clamp(raw,current+Math.Min(0,step*2),current+Math.Max(0,step*2));
            double dx=p.X-origin.X,min=Math.Max(1,dayWidth-2);
            if(drag=="resize")b.Width=Math.Max(min,Follow(shown.Right,b.Right+dx)-b.Left);
            else
            {
                double left=Follow(shown.Left,b.Left+dx);
                b=drag=="start"
                    ? new(Math.Min(b.Right-min,left),b.Top,Math.Max(min,b.Right-left),b.Height)
                    : new(left,b.Top,shown.Width,b.Height);
            }
            s.Frames[anchorId]=b;
        }
        RefreshDrag(s);
    }

    void QueuePreview(ChartGesture s,O[] edits)
    {
        s.Edits=edits;s.Pending=edits.Length!=0;
        if(s.Days==0)s.Preview=new();
        // A stream of date changes must not continually postpone the next calculation.
        if(s.Pending)previewTimer.Start();
        else previewTimer.Stop();
    }

    // Coalesce rapid movement, with at most one outstanding schedule per board. A stale
    // response cannot mutate a new gesture, even when the pointer returns to the same day.
    async void PreviewTick(object? sender,EventArgs args)
    {
        if(previewBusy)return;
        previewTimer.Stop();
        if(gesture is not { Pending:true } s)return;
        var edits=s.Edits;
        bool Current()=>gesture==s && edits==s.Edits && s.State==doc.State && !doc.ReadOnlyMode;
        try
        {
            previewBusy=true;
            var request=new O{["edits"]=new A(edits.Select(e=>(JsonNode)e.Copy()).ToArray()),["nonwork"]="next"};
            if(drag!="connect")
            {
                request["visible"]=new A(bars.Keys.Select(i=>(JsonNode)JsonValue.Create(i)!).ToArray());
                var groups=new A();
                var parents=new A();
                for(int i=(int)(Y/rh);i<rows.Count && Top(i)<H;i++)
                    if(rows[i] is { FirstId:>0 } phase)
                        groups.Add(new O{["first"]=phase.FirstId,["group"]=phase.Group,["depth"]=phase.Depth});
                    else if(rows[i].HasChild)parents.Add(rows[i].Id);
                request["groups"]=groups;
                request["parents"]=parents;
            }
            if(s.State["token"]!=null)request["token"]=s.State.S("token");
            else request["plan"]=doc.Plan.Copy();
            var reply=await Task.Run(()=>Engine.Send("dragPreview",request));
            if(!Current())return;
            if(reply.B("expired"))
            {
                request.Remove("token");request["plan"]=doc.Plan.Copy();
                reply=await Task.Run(()=>Engine.Send("dragPreview",request));
                if(!Current())return;
            }
            if(!reply.B("ok"))throw new InvalidDataException(reply.S("error"));
            if(drag!="connect")
            {
                var next=new ChartPreview{Nonwork=reply.B("nonwork")};
                foreach(var group in reply.List("groups"))
                {
                    var summary=phases[group.S("group")].Snapshot();
                    summary.ReadSummary(group);
                    next.Phases[summary.Group]=summary;
                }
                foreach(var span in reply.List("tasks"))
                {
                    int id=span.I("id");
                    if(!bars.TryGetValue(id,out var b))continue;
                    var t=doc.Items[id];
                    if(id!=anchorId && t.S("start")==span.S("start") && t.S("end")==span.S("end"))continue;
                    var shown=t.Copy();
                    shown["start"]=span.S("start");shown["end"]=span.S("end");shown["duration"]=span.I("duration");
                    next.Tasks[id]=shown;
                    next.Destinations[id]=BarRect(span.Day("start"),span.Day("end"),span.I("duration")==0,b.Top+b.Height/2);
                }
                foreach(var parent in reply.List("parents")){
                    int id=parent.I("id");
                    var summary=rows[indexes[id]].Snapshot();
                    summary.ReadSummary(parent.Obj("phaseSummary"));
                    next.Phases[summary.Group]=summary;
                    var shown=doc.Items[id].Copy();
                    shown["phaseSummary"]=parent.Obj("phaseSummary").Copy();
                    shown["childSchedule"]=parent["childSchedule"]?.DeepClone();
                    next.Tasks[id]=shown;
                }
                s.Preview=next;
            }
        }
        catch(Exception ex){
            if(Current()){
                s.Error=ex.Message;
                if(s.Phase!=null){s.Preview=new();s.Frames.Clear();}
            }
        }
        finally{previewBusy=false;}
        if(!Current())return;
        s.Pending=false;RefreshDrag(s);
    }

    void RefreshDrag(ChartGesture s)
    {
        var hint=DragHint(s);
        if(hint!=s.Hint){s.Hint=hint;doc.Status(hint);}
        if(!SystemParameters.ClientAreaAnimation||SystemParameters.IsRemoteSession)AdvanceBars(s,1,true);
        else if(!animating && drag!="percent")
        {
            animating=true;s.LastFrame=s.Clock.Elapsed.TotalMilliseconds;
            CompositionTarget.Rendering+=DragFrame;
        }
        InvalidateVisual();
    }

    void EndAnimation()
    {
        if(!animating)return;
        animating=false;CompositionTarget.Rendering-=DragFrame;
    }

    void DragFrame(object? sender,EventArgs args)
    {
        if(gesture is not {} s || !IsVisible){EndAnimation();return;}
        double now=s.Clock.Elapsed.TotalMilliseconds;
        double amount=1-Math.Exp(-(now-s.LastFrame)/32);
        s.LastFrame=now;
        if(drag=="connect" ? now-s.LastMove>=650 : !AdvanceBars(s,amount,now-s.LastMove>=48))EndAnimation();
        InvalidateVisual();
    }

    bool AdvanceBars(ChartGesture s,double amount,bool settle)
    {
        if(s.Pending || s.Error!="")return false;
        bool more=false;
        foreach(var (id,original) in bars)
        {
            var target=s.Preview.Destinations.GetValueOrDefault(id,original);
            var current=s.Frames.GetValueOrDefault(id,original);
            if(current==target)continue;
            if(id==anchorId&&!settle){more=true;continue;}
            double dx=target.Left-current.Left,dw=target.Width-current.Width;
            if(amount==1 || Math.Abs(dx)+Math.Abs(dw)<.35)s.Frames[id]=target;
            else
            {
                s.Frames[id]=new(current.X+dx*amount,current.Top,current.Width+dw*amount,current.Height);
                more=true;
            }
        }
        return more;
    }

    void EndChartDrag()
    {
        EndAnimation();previewTimer.Stop();gesture=null;Cursor=Cursors.Arrow;
    }
    void DropChart(Point p)
    {
        if(gesture is not {} s)return;
        if(moved || (p-origin).Length>3)UpdateChartDrag(p);
        if(gesture!=s)return;
        string action=drag;
        ClearDrag(false);
        if(!s.Started)return;
        if(action=="percent"&&s.Error!=""){doc.ProgressAllowed(doc.Items[anchorId],"",s.Percent);return;}
        if(s.Error!="" || s.Edits.Length==0){doc.Status(s.Error);return;}
        if(s.Phase is {} phase && !s.Pending && s.Preview.Phases.TryGetValue(phase.Group,out var target) && target.Start==phase.Start){
            doc.Status("已按工作日历对齐，阶段日期不变");return;
        }
        string title=action switch{"connect"=>s.OldLink==null?"建立依赖":"改接依赖","percent"=>"修改完成度","phase"=>"平移阶段",_=>"调整任务日期"};
        committingLink=action=="connect";
        if(committingLink)chosenLink=null;
        doc.Status();
        try{doc.Change(title,s.Edits);}
        finally{committingLink=false;}
    }
}
