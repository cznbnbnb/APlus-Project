namespace APlus;

sealed partial class Editor
{
    bool backgroundPending;
    (double x,double y,double pan)? returnView;
    ReviewTimeline? live;
    readonly DispatcherTimer followClock=new(){Interval=TimeSpan.FromMilliseconds(32)};
    EventHandler? nextFrame;
    internal bool Unread=>backgroundPending || State["notice"] is O note && note.I("seen")==0;
    internal void CheckBackground()
    {
        if(backgroundPending||FilePath==""||!pending && stamp==File.GetLastWriteTimeUtc(FilePath))return;
        if(!File.Exists(FilePath))return;
        backgroundPending=true;Shell.RedrawTabs();
    }
    internal void StopFollowing(){
        followClock.Stop();
        if(nextFrame!=null){followClock.Tick-=nextFrame;nextFrame=null;}
        if(live!=null){overlay.Children.Remove(live);live=null;}
        Board.StopChanges();
    }
    internal void Follow(O previous)
    {
        if(State["notice"] is not O notice||notice.I("seen")!=0)return;
        var report=Engine.Send("replay",new O{["file"]=FilePath,["number"]=notice.I("last")});
        var changes=report.List("items").ToArray();
        var important=changes.FirstOrDefault(t=>t.B("milestone"))??changes.FirstOrDefault();
        if(important==null)return;
        StopFollowing();
        returnView??=(Board.X,Board.Y,Board.Pan);
        int id=important.I("id");
        if(Items.ContainsKey(id)&&Board.VisibleIds().Contains(id)){
            Board.Ensure(id,"title");if(Items[id]["start"]!=null)Board.Locate(Items[id].Day("start"));
        }
        Status(report.S("summary")+"   "+report.S("delivery"));
        Engine.Send("seen",new O{["file"]=FilePath,["number"]=notice.I("last")});notice["seen"]=1;
        Shell.RedrawTabs();Chrome();
        if(!SystemParameters.ClientAreaAnimation)return;
        var rows=changes.Where(t=>t.I("row")>0).Select(t=>t.I("row")).ToList();
        bool split=rows.Count>1 && rows.Max()-rows.Min()>Math.Max(6,Board.ActualHeight/30);
        if(split || changes.Any(t=>t.S("action") is "新增" or "删除" or "移动")){
            live=new ReviewTimeline{Width=Math.Max(320,Board.ActualWidth),Height=Math.Max(170,Board.ActualHeight),IsHitTestVisible=false};
            live.Pair(previous,State,changes,false);overlay.Children.Add(live);
        }else Board.BeginChanges(previous,changes);
        var clock=Stopwatch.StartNew();
        double duration=changes.Any(t=>t.S("action")=="删除")?1.46:1.36;
        nextFrame=(_,_)=>{
            double p=clock.Elapsed.TotalSeconds/duration;
            if(!IsLoaded || Shell.Current!=this || p>1.8){StopFollowing();return;}
            if(live!=null)live.Progress=Math.Min(1,p);
            else Board.InvalidateVisual();
        };
        followClock.Tick+=nextFrame;followClock.Start();
    }
    void GoBack(){
        StopFollowing();
        if(returnView is {} view){(Board.X,Board.Y,Board.Pan)=view;Board.InvalidateVisual();}
        returnView=null;Chrome();
    }
}

sealed partial class Board
{
    Dictionary<int,O>? earlier;
    internal void BeginChanges(O previous,O[] changes){
        var ids=changes.Select(x=>x.I("id")).ToHashSet();
        earlier=previous.List("tasks").Where(t=>ids.Contains(t.I("id"))).ToDictionary(t=>t.I("id"));
        InvalidateVisual();
    }
    internal void StopChanges(){if(earlier!=null){earlier=null;InvalidateVisual();}}
    void DrawLiveChanges(){
        if(earlier==null)return;
        foreach(var (id,old) in earlier){
            if(!indexes.TryGetValue(id,out var i)||!doc.Items.TryGetValue(id,out var task))continue;
            double y=Top(i);if(y<hh||y>=H)continue;
            foreach(var (key,x,width) in cols){
                if(x<0||x+width>split||!Pinned(key)&&x<frozen||Value(old,key)==Value(task,key))continue;
                Box(x,y,width,rh,Sand,3);Label(Value(old,key)+" → "+Value(task,key),x+3,y,width-6,rh,Warn,10,true,true);
            }
            if(gantt && old["start"]!=null && old["end"]!=null && (old.S("start")!=task.S("start")||old.S("end")!=task.S("end"))){
                LimitDrawing(split,hh,W-split,H-hh);
                var left=DateX(old.Day("start"));var right=DateX(old.Day("end").AddDays(1));
                g.DrawRoundedRectangle(null,new Pen(Warn,1.4){DashStyle=DashStyles.Dash},new(left,y+1,right-left,Math.Max(3,rh-2)),3,3);g.Pop();
            }
        }
    }
}
