namespace APlus;

// Measure UI delivery separately from rendering an individual static frame.
// The hidden WPF window must not take focus from a real document.
sealed class MotionSample
{
    readonly Stopwatch clock=Stopwatch.StartNew();
    readonly List<double> intervals=[];
    double last, peak, peakAt, first;
    internal void Frame()
    {
        double now=clock.Elapsed.TotalMilliseconds;
        if(last>0){
            if(now-last>peak){peak=now-last;peakAt=last;}
            intervals.Add(now-last);
        }else first=now;
        last=now;
    }
    internal static void Wait(Func<bool> finished,int seconds)
    {
        var time=Stopwatch.StartNew();
        var frame=new DispatcherFrame();
        var timer=new DispatcherTimer { Interval=TimeSpan.FromMilliseconds(25) };
        timer.Tick+=(_,_)=>{ if(finished() || time.Elapsed.TotalSeconds>seconds)frame.Continue=false; };
        timer.Start();
        try { Dispatcher.PushFrame(frame); }
        finally { timer.Stop(); }
    }
    internal void Save(string dir,string name,ReviewTimeline timeline)
    {
        intervals.Sort();
        if(intervals.Count==0)throw new Exception("No playback samples for "+name);
        double At(double p)=>intervals[(int)((intervals.Count-1)*p)];
        var record=new {name,frames=intervals.Count+1,elapsedMs=last,firstMs=first,maxAtMs=peakAt,medianMs=At(.5),p95Ms=At(.95),maxMs=At(1),
            over50=intervals.Count(d=>d>50),particles=timeline.ShowParticles,remote=SystemParameters.IsRemoteSession,
            tier=RenderCapability.Tier>>16,dpi=VisualTreeHelper.GetDpi(timeline).PixelsPerInchX};
        File.AppendAllText(Path.Combine(dir,"motion.jsonl"),JsonSerializer.Serialize(record)+"\n");
    }
}

sealed partial class Editor
{
    internal void MeasureFollow(string dir,Action<bool,string> pass)
    {
        Dispatcher.Invoke(()=>{}, DispatcherPriority.Loaded);
        var originalIds=Tasks.Select(t=>t.I("id")).ToArray();
        int insertedId=0;
        foreach(bool insert in new[]{true,false}){
            if(insert) Engine.Cli("--agent","insert",FilePath,"--before","1","--title","跟随验证");
            else Engine.Cli("--agent","delete",FilePath,insertedId.ToString());
            RefreshDisk(false,()=>true);
            if(insert){
                insertedId=Tasks[0].I("id");
                pass(!originalIds.Contains(insertedId)&&Tasks[0].S("title")=="跟随验证",
                    "Inserted row one has its own stable task ID");
            }else pass(Tasks.Select(t=>t.I("id")).SequenceEqual(originalIds),
                "Deleting the inserted task leaves all original tasks in order");
            var data=File.ReadAllBytes(FilePath);
            var active=live??throw new Exception($"Missing follow timeline (loaded={IsLoaded}, background={backgroundPending}, current={Shell.Current==this}, pending={pending}, unread={Unread}, status={message})");
            var sample=new MotionSample();
            double last=-1;
            EventHandler tick=(_,_)=>{
                if(active.Progress!=last){sample.Frame();last=active.Progress;}
            };
            CompositionTarget.Rendering+=tick;
            try { MotionSample.Wait(()=>followEnd==null,6); }
            finally { CompositionTarget.Rendering-=tick; }
            sample.Save(dir,insert?"insert":"delete",active);
            pass(replayButton?.ToolTip is "回放" or "查看回放","Completed follow clears the unread toolbar label");
            pass(last==1 && followFrame==null && live==null && !Unread && data.SequenceEqual(File.ReadAllBytes(FilePath)),
                 $"Follow {(insert?"insertion":"deletion")} reaches final frame without editing file");
            pass(insert?ReplayColor(insertedId)==Blue:ReplayKey.Removed.Any(t=>t.Id==insertedId&&t.OldRow==1&&t.Name=="跟随验证"),
                "Stopping the live overlay keeps the inserted task or its deleted title");
        }
        var prior=State;
        Engine.Cli("--agent","insert",FilePath,"--before","2","--title","暂停跟随");
        var foreground=true;
        RefreshDisk(false,()=>foreground);
        MotionSample.Wait(()=>live?.Progress>.1,2);
        pass(live?.Progress is >0 and <1,"Following starts before losing focus");
        foreground=false;
        MotionSample.Wait(()=>followEnd==null,2);
        pass(live==null && followFrame==null && followEnd==null && Unread,"Losing focus stops the animation and retains unread edits");
        var saved=File.ReadAllBytes(FilePath);
        Follow(prior,()=>true);
        MotionSample.Wait(()=>live?.Progress>.08,2);
        pass(live?.Progress is >0 and <1 && TakeControl(new Point(56,51)) && !TakeControl(new Point(56,51))
             && followFrame==null && followEnd==null && Unread && saved.SequenceEqual(File.ReadAllBytes(FilePath)),
             "Click takes over follow exactly once and keeps the unplayed change unread");
    }
}
