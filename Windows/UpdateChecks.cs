namespace APlus;

static partial class Checks
{
    static void UpdateChecks(Shell shell,string dir,Action<bool,string> pass,Action<string> render)
    {
        string fields=Path.Combine(dir,"字段与交付.aproj");
        File.Copy(Path.Combine(BaseDir,"Shared","Fixtures","Fields.aproj"),fields,true);
        shell.Open(fields);shell.UpdateLayout();
        var d=shell.Current!;
        string Raw(int id,string col)=>Editor.Raw(d.Items[id],col);
        pass(d.Plan.I("version")==5 && d.LabelFor("owner")=="经办人" && d.LabelFor("field-group")=="工种","v5 custom headings");
        pass(Raw(9,"status")=="挂起" && Raw(12,"status")=="closed" && Raw(12,"field-group")=="测试、机加","v5 mapped states and multiple values");
        var schema=d.Schema();
        schema.List("columns").Single().List("options").Last()["name"]="检测";
        d.ApplySchema(schema,"field-group");shell.UpdateLayout();
        pass(d.Board.Fields.Contains("field-group")&&Raw(12,"field-group")=="检测、机加","Rename custom option by stable ID and reveal column");
        d.Undo();pass(Raw(12,"field-group")=="测试、机加","Undo project schema edit");d.Undo(true);
        d.SelectTask(12,"field-group");d.Board.Ensure(12,"field-group");render("fields");
        d.Adopt(d.Edition(7),"交付 V07");
        shell.CloseDoc(d);shell.Open(fields);d=shell.Current!;
        pass(Editor.DeliveryName(d.Plan).EndsWith("V07")&&d.Plan.Obj("edition").I("number")==7 && d.Plan.List("tasks").Single(t=>t.I("id")==12).Obj("values").Arr("field-group").First()!.ToString()=="b" && Raw(12,"field-group")=="检测、机加","Reopen v5 with edition and stable option IDs");
        d.SelectTask(4,"owner");d.SelectTask(9,"owner",true);d.PasteText("联调小组");
        pass(d.SelectedIDs.Count==3 && d.Tasks.All(t=>t.S("owner")=="联调小组"),"Paste one value across all selected cells");
        d.Undo();pass(Raw(4,"owner")=="" && Raw(12,"owner")=="测试组","Undo multi-selection paste as a unit");
        d.SelectTask(12,"owner");d.SelectTask(9,"owner",true);
        pass(d.KeyPress(Key.D,true,false,false)&&Raw(9,"owner")=="测试组"&&Raw(4,"owner")=="","Ctrl+D fills down within selection");
        d.SelectTask(4);d.SelectTask(9,toggle:true);
        var shot=d.Board.SelectionImage();
        pass(shot.PixelHeight==Math.Ceiling(88*d.Board.Zoom)&&shot.PixelWidth>100 && d.SelectedIDs.SetEquals([4,9]),"Selection image includes only two non-adjacent tasks and header");
        d.SelectTask(9);d.KeyPress(Key.Enter,true,false,false);shell.UpdateLayout();
        TextBox InputBox()=>((Grid)d.Board.Parent).Children.OfType<Canvas>().Single().Children.OfType<TextBox>().Single();
        InputBox().Text="上方新任务";d.Commit();
        pass(d.Tasks[2].S("title")=="上方新任务" && d.Tasks[3].I("id")==9,"Ctrl+Enter inserts before current task");
        d.SelectTask(9);d.KeyPress(Key.F2,false,false,false);shell.UpdateLayout();
        pass(InputBox().Text=="交接","F2 starts with the current task name");d.Commit();
        d.SelectTask(12);
        var disk=File.ReadAllBytes(fields);d.OpenFinder();shell.UpdateLayout();
        pass(d.FinderText("#9")&&d.Selected==9,"Search text routed to finder even if owner regained focus");
        pass(d.RouteFinder(Key.Escape,false,false)&&d.Selected==12 && disk.SequenceEqual(File.ReadAllBytes(fields)),"Escape restores prior selection and leaves document unchanged");
        var local=new DateTimeOffset(new DateTime(2026,12,15,12,30,20,DateTimeKind.Local));
        DateTimeOffset[] stamps=[local.AddSeconds(-3),local,local.AddMilliseconds(810),local.AddSeconds(2)];
        pass(Editor.ReplayTimeIndex(stamps,"2026-12-15 12:30:19")==0 &&
             Editor.ReplayTimeIndex(stamps,"2026-12-15 12:30:20")==2 &&
             Editor.ReplayTimeIndex(stamps,"2026-12-15 12:30:21")==2 &&
             Editor.ReplayTimeIndex(stamps,"2026-12-15 12:30:22")==3 &&
             Editor.ReplayTimeIndex(stamps,"2026-12-15 12:30")==-1,"Local replay time resolves to the latest save in a second");
        var latest=Engine.Send("history",new O{["file"]=fields}).List("versions").Max(t=>t.I("version"));
        var comparison=Engine.Send("compare",new O{["file"]=fields,["old"]=1,["number"]=latest});
        var replay=Engine.Send("replay",new O{["file"]=fields,["number"]=latest});
        pass(comparison.Arr("items").Count>0 && replay.Arr("steps").Count==1 && disk.SequenceEqual(File.ReadAllBytes(fields)),"Compare and replay persisted versions without modifying the plan");
        shell.CloseDoc(d);

        var demo=Engine.Send("replayDemo");var steps=demo.List("steps").ToArray();var frames=demo.List("frames").ToArray();
        pass(steps.Length==7&&frames.Length==8&&frames[0].Arr("tasks").Count==240,"240 tasks and seven replay transitions");
        pass(steps[4].List("items").Count(t=>t.S("action")=="联动")==2 && steps[5].List("items").All(t=>t.S("action")=="新增") && steps[6].List("items").Count(t=>t.S("action")=="删除")==2,"Replay successor shifts and split additions and removals");
        var chart=new ReviewTimeline();
        const int width=1120,height=480;
        chart.Measure(new Size(width,height));chart.Arrange(new Rect(0,0,width,height));
        byte[] Sample(double p,string name){
            chart.Progress=p;chart.UpdateLayout();
            var img=new RenderTargetBitmap(width,height,96,96,PixelFormats.Pbgra32);img.Render(chart);
            if(name!=""){
                using var output=File.Create(Path.Combine(dir,name+".png"));
                var encoder=new PngBitmapEncoder();encoder.Frames.Add(BitmapFrame.Create(img));encoder.Save(output);
            }
            byte[] data=new byte[width*height*4];img.CopyPixels(data,width*4,0);return data;
        }
        bool initialParticles=chart.ShowParticles;
        pass(initialParticles==(SystemParameters.ClientAreaAnimation && !SystemParameters.IsRemoteSession &&
            (RenderCapability.Tier>>16)>=2),"Replay uses the local animation and graphics settings");
        static int Dots(Drawing drawing)=>drawing switch{
            DrawingGroup group=>group.Children.Sum(Dots),
            GeometryDrawing { Geometry: EllipseGeometry }=>1,
            _=>0
        };
        int Grains()=>Dots(VisualTreeHelper.GetDrawing(chart));
        var budget=Design.Motion.WindowsReplay;
        chart.ShowParticles=true;
        chart.Pair(frames[0],frames[1],steps[0].List("items").ToArray(),false);
        var ink=Sample(.39,"replay-title-ink");
        pass(Grains()>0 && Grains()<=budget.ParticleLimit,"Only a bounded set of title particles appears");
        Sample(.52,"");
        pass(ink.SequenceEqual(Sample(.39,"")),"Title ink is deterministic after reverse scrubbing");
        var finished=Sample(1,"");
        chart.ObserveFrame(.08);chart.ObserveFrame(.08);chart.ObserveFrame(.016);
        chart.ObserveFrame(.08);chart.ObserveFrame(.08);
        pass(chart.ShowParticles,"An isolated slow frame does not change the replay style");
        chart.ObserveFrame(.08);
        var simple=Sample(.39,"replay-light");
        pass(!chart.ShowParticles && Grains()==0 && !simple.SequenceEqual(ink) && !simple.SequenceEqual(finished),
             "Slow playback keeps the reveal and drops particles");
        pass(finished.SequenceEqual(Sample(1,"")) && simple.SequenceEqual(Sample(.39,"")),
             "Light motion reaches the same final image and seeks backwards");
        chart.MarkSteps(steps[0].List("items"),true,false);
        pass(finished.SequenceEqual(Sample(1,"")) && chart.Marks!.ColorFor(241)==Blue,
            "The final frame retains the blue addition without a rendering loop");
        chart.Marks!.Hidden=true;chart.InvalidateVisual();
        pass(!finished.SequenceEqual(Sample(1,"")) && chart.Marks.ColorFor(241)==null,
            "Hide marks repaints the same tasks without the tint");
        chart.Pair(frames[6],frames[7],steps[6].List("items").ToArray(),false);
        chart.MarkSteps(steps.SelectMany(t=>t.List("items")),true,false);
        var key=chart.Marks!;
        pass(key.Removed.Select(r=>r.Id).SequenceEqual([242,7,243]) && key.Removed[1].FormerTitle=="原第 8 行 · 旧版调焦治具复测" &&
            key.ColorFor(242)==null && key.ColorFor(241)==Blue && key.ColorFor(38)==Done &&
            key.ColorFor(46)==Design.Color("replayEdit") && key.ColorFor(47)==Design.Color("replayCascade"),
            "Seven saves retain previous actions and separately list the three removed tasks");
        var persisted=JsonSerializer.Serialize(key.Saved);
        var restored=new ReplayMarks();
        restored.Restore(JsonSerializer.Deserialize<ReplayMark[]>(persisted)!,true,frames[7].List("tasks").ToDictionary(t=>t.I("id")));
        pass(restored.ColorFor(241)==null && restored.Removed.SequenceEqual(key.Removed),"Reopening hidden marks retains deleted task names");
        restored.Hidden=false;
        pass(restored.ColorFor(241)==Blue && restored.ColorFor(38)==Done,"Restoring hidden marks uses the original colours");
        chart.Marks=null;
        chart.ShowParticles=initialParticles;
        chart.Pair(frames[0],frames[1],steps[0].List("items").ToArray(),false);
        var original=Sample(.5,"");
        double initial=chart.Divider;
        chart.SetDivider(initial+92);
        pass(Math.Abs(chart.Divider-initial-92)<.1 && !original.SequenceEqual(Sample(.5,"replay-wide-table")),
             "Table dates and plot respond to the replay divider");
        chart.SetDivider(null);
        chart.ZoomBy(1.4);
        pass(!original.SequenceEqual(Sample(.5,"replay-time-zoom")),"Replay timeline zoom");
        chart.ZoomBy(0);
        pass(original.SequenceEqual(Sample(.5,"")),"Replay table and plot reset deterministically");
        // A split screen is sufficient for rows 2 and 222. Six clusters of
        // eight require several screens, including the four middle clusters.
        var distant=steps[5].List("items").ToArray();
        chart.Pair(frames[5],frames[6],distant,false);
        Sample(.55,"");
        int[] VisibleRows()=>Enumerable.Range(0,(height-34)/4).Select(i=>chart.HitTask(new Point(55,35+i*4))).Distinct().ToArray();
        pass(chart.PageCount==1 && distant.All(t=>VisibleRows().Contains(t.I("id"))),
             "Both distant additions are on the same screen");
        foreach(int step in new[]{5,6}){
            var changes=steps[step].List("items").ToArray();
            chart.ShowParticles=true;
            chart.Pair(frames[step],frames[step+1],changes,false);
            Sample(.42,"");
            var shown=VisibleRows();
            int dots=Grains();
            var result=Sample(1,"");
            chart.ShowParticles=false;
            var light=Sample(.42,"");
            pass(dots<=budget.ParticleLimit && Grains()==0 && shown.SequenceEqual(VisibleRows()),
                 "Split transition keeps the same visible rows with one particle budget at step "+(step+1));
            pass(result.SequenceEqual(Sample(1,"")) && light.SequenceEqual(Sample(.42,"")),
                 "Split transition keeps the final content and scrub position at step "+(step+1));
        }
        chart.ShowParticles=initialParticles;
        var source=frames[0].List("tasks").ToArray();
        var spread=Enumerable.Range(0,6).SelectMany(k=>source.Skip(k*44+1).Take(8))
            .Select(t=>new O{["id"]=t.I("id"),["action"]="修改"}).ToArray();
        var revised=frames[0].Copy();
        var ids=spread.Select(t=>t.I("id")).ToHashSet();
        foreach(var row in revised.List("tasks").Where(row=>ids.Contains(row.I("id"))))row["title"]="已修改 "+row.S("title");
        foreach(int pageHeight in new[]{480,178,323}){
            chart.Measure(new Size(width,pageHeight));chart.Arrange(new Rect(0,0,width,pageHeight));
            chart.Pair(frames[0],revised,spread,false);
            var seen=new HashSet<int>();
            for(int i=0;i<chart.PageCount;i++){
                chart.ShowPage(i);Sample(.63,"");
                var visible=VisibleRows().ToHashSet();
                seen.UnionWith(ids.Where(id=>chart.PageFor(id)==i && visible.Contains(id)));
            }
            pass(seen.Count==48 && chart.PageCount>1,"Replay covers six clusters and 48 changes at height "+pageHeight);
        }
        chart.Measure(new Size(width,height));chart.Arrange(new Rect(0,0,width,height));
        for(int n=0;n<steps.Length;n++){
            chart.Pair(frames[n],frames[n+1],steps[n].List("items").ToArray(),false);
            var mid=Sample(.53,"replay-"+(n+1));
            var end=Sample(1,n==0?"replay-final":"");
            pass(mid.SequenceEqual(Sample(.53,"")) && (n!=0|| !mid.SequenceEqual(end)),"Replay frame is deterministic after scrubbing step "+(n+1));
        }
    }
}
