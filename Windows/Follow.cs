namespace APlus;

sealed partial class Editor
{
    bool backgroundPending;
    (double x,double y,double pan)? returnView;
    ReviewTimeline? live;
    readonly Dictionary<int,int> liveContext=[];
    DispatcherTimer? followEnd;
    EventHandler? followFrame;
    internal bool Unread=>backgroundPending || State["notice"] is O note && note.I("seen")==0;
    internal void CheckBackground()
    {
        if(backgroundPending||FilePath==""||!pending && stamp==File.GetLastWriteTimeUtc(FilePath))return;
        if(!File.Exists(FilePath))return;
        backgroundPending=true;Shell.RedrawTabs();
    }
    internal void StopFollowing(){
        followEnd?.Stop();
        followEnd=null;
        if(followFrame!=null) CompositionTarget.Rendering-=followFrame;
        followFrame=null;
        if(live!=null){overlay.Children.Remove(live);live=null;}
        Board.StopChanges();
    }
    internal void Follow(O previous) => Follow(previous,()=>Shell.IsActive);
    void Follow(O previous,Func<bool> foreground,bool animate=true)
    {
        if(State["notice"] is not O notice||notice.I("seen")!=0)return;
        var report=Engine.Send("replay",new O{["file"]=FilePath,["event"]=true,["since"]=previous.Obj("notice").I("last")});
        if(report.I("last")!=notice.I("last")){pending=true;return;}
        var changes=report.List("items").ToArray();
        var important=changes.FirstOrDefault(t=>t.B("milestone"))??changes.FirstOrDefault();
        if(important==null)return;
        StopFollowing();
        if(ReplayKey.Hidden)ReplayKey=new();
        ReplayKey.Record(changes,Items);
        if(ShowingKanban){
            lastCardChanges=changes.Select(t=>t.I("id")).Where(Items.ContainsKey).Distinct().ToArray();
            return;
        }
        if(!animate)return;
        var previouslyUnread=previous["notice"] is O prior&&prior.I("seen")==0;
        if(previouslyUnread||!SystemParameters.ClientAreaAnimation||Filter!=""||Query!=""||HideDone||
            changes.Any(c=>Items.ContainsKey(c.I("id"))&&!Board.IsVisibleRow(c.I("id")))){
            Status($"AI 修改了 {changes.Length} 项 · 点击查看回放");return;
        }
        restorePosition??=CaptureView();
        returnView??=(Board.X,Board.Y,Board.Pan);
        int id=important.I("id");
        if(Items.ContainsKey(id)&&Board.IsVisibleRow(id)){
            Board.Ensure(id,"title");if(Items[id]["start"]!=null)Board.Locate(Items[id].Day("start"));
        }
        Status(report.S("summary")+"   "+report.S("delivery"));
        int expected=notice.I("last");var version=Revision;
        var rows=changes.Where(t=>t.I("row")>0).Select(t=>t.I("row")).ToList();
        bool split=rows.Count>1 && rows.Max()-rows.Min()>Math.Max(6,Board.ActualHeight/30);
        bool removed=changes.Any(c=>c.S("action")=="删除");
        if(split || removed || changes.Any(t=>t.S("action") is "新增" or "移动")){
            liveContext.Clear();
            if(removed){
                var old=previous.List("tasks").Select(t=>t.I("id")).ToArray();
                // Prefer the next surviving task. A deleted tail falls back to the last survivor.
                int neighbor=old.LastOrDefault(Items.ContainsKey);
                for(int i=old.Length-1;i>=0;i--){
                    if(Items.ContainsKey(old[i]))neighbor=old[i];
                    else if(neighbor!=0)liveContext[old[i]]=neighbor;
                }
            }
            live=new ReviewTimeline{Width=Math.Max(320,Board.ActualWidth),Height=Math.Max(170,Board.ActualHeight),IsHitTestVisible=false};
            live.Marks=ReplayKey;
            live.Pair(previous,State,changes,false,StyleData,CaptionsShown);overlay.Children.Add(live);
        }else Board.BeginChanges(previous,changes);
        // Stop requesting frames after the transition. A single timer also
        // covers stationary highlights and the time to read the final state.
        double duration=removed?Design.Motion.DeathSeconds:Design.Motion.BirthSeconds;
        bool Active()=>IsLoaded && Shell.Current==this && foreground();
        var end=new DispatcherTimer { Interval=TimeSpan.FromSeconds(duration*1.8) };
        followEnd=end;
        end.Tick+=(_,_)=>{
            if(followEnd!=end)return;
            bool shown=Active() && (live==null || live.Progress>=1);
            StopFollowing();
            if(shown && State.Obj("notice").I("last")==expected && Revision==version &&
               !pending && File.Exists(FilePath) && stamp==File.GetLastWriteTimeUtc(FilePath)){
                Run(()=>{
                    Engine.Send("seen",new O{["file"]=FilePath,["number"]=expected});
                    notice["seen"]=1;
                    RefreshReplayButton();Shell.RedrawTabs();
                });
            }
        };
        end.Start();
        if(live is not {} timeline)return;
        var clock=new Stopwatch();
        double previousFrame=0;
        followFrame=(_,_)=>{
            if(followEnd!=end)return;
            if(!Active()){StopFollowing();return;}
            // Layout and drawing the underlying plan can take several frames.
            // Preserve the beginning of the animation, even on a cold load.
            if(!clock.IsRunning){clock.Start();end.Stop();end.Start();return;}
            double elapsed=clock.Elapsed.TotalSeconds;
            double dt=elapsed-previousFrame;
            if(!timeline.ShowParticles && elapsed<duration && dt<Design.Motion.WindowsReplay.LightFrameSeconds)return;
            if(previousFrame>0)timeline.ObserveFrame(dt);
            previousFrame=elapsed;
            timeline.Progress=Math.Min(1,elapsed/duration);
            if(timeline.Progress>=1){
                CompositionTarget.Rendering-=followFrame;
                followFrame=null;
            }
        };
        CompositionTarget.Rendering+=followFrame;
    }
    internal bool TakeControl(Point p){
        if(followEnd==null)return false;
        int id=live?.HitTask(p)??Board.RowUnder(p);StopFollowing();
        if(id>0&&Items.ContainsKey(id))NavigateTo(id);
        else{
            if(id>0&&liveContext.TryGetValue(id,out int neighbor)&&Items.ContainsKey(neighbor))Board.Ensure(neighbor,"title");
            Status(id>0?"该任务已经删除，已保留附近位置":"已停止跟随 · 可回到原位");
        }
        return true;
    }
    void GoBack(){
        StopFollowing();
        if(restorePosition is {} restore){returnView=null;restorePosition=null;restore();return;}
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
