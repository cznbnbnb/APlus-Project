using System.Windows.Interop;

namespace APlus;

static partial class Checks
{
    static void RollupChecks(Shell shell,string dir,Action<bool,string> pass,Action<string> render)
    {
        // Exercise the icons Windows actually receives, including the small taskbar size.
        foreach(int kind in new[]{0,1}){
            var icon=HitMessage(new WindowInteropHelper(shell).Handle,0x7f,kind,0);
            var source=Imaging.CreateBitmapSourceFromHIcon(icon,Int32Rect.Empty,BitmapSizeOptions.FromEmptyOptions());
            var bitmap=new FormatConvertedBitmap(source,PixelFormats.Bgra32,null,0);
            var pixels=new byte[bitmap.PixelWidth*bitmap.PixelHeight*4];
            bitmap.CopyPixels(pixels,bitmap.PixelWidth*4,0);
            int blue=0,opaque=0;
            for(int n=0;n<pixels.Length;n+=4){
                if(pixels[n+3]<200)continue;
                opaque++;
                if(pixels[n]>pixels[n+2]+20 && pixels[n+1]>pixels[n+2])blue++;
            }
            pass(opaque>pixels.Length/8 && blue>opaque*.75,$"Windows shell icon {kind} retains the blue AP palette at {bitmap.PixelWidth}px");
        }
        string path=Path.Combine(dir,"Subtasks.aproj");
        var tasks=new[]{"产品交付","样机验证","功能测试","资料准备","外部条件"}.Select((title,i)=>new {
            id=i+1,title,duration=new[]{1,1,3,2,3}[i],progress=i==0?49:0,owner=i==0?"原负责人":"",
            phase=i==4?"":"试产 / 校准",note=i==0?"保留资料":"",links=Array.Empty<int>(),
            parentId=new int?[]{null,1,2,1,null}[i]});
        File.WriteAllText(path,JsonSerializer.Serialize(new {name="子任务工期汇总",start="2026-12-07",nextId=6,version=2,tasks,
            calendar=new {preset="CN",weekend=new[]{0,6},holidays=Array.Empty<string>(),workdays=Array.Empty<string>()}}));
        var d=shell.OpenProject(path);shell.UpdateLayout();
        string Days(int id)=>d.Board.Value(d.Items[id],"duration");
        pass(Days(1)=="3 天" && Days(2)=="3 天","Nested parallel tasks use the enclosing span, not the sum");
        d.Board.CheckChartDrags(pass,render,rollupOnly:true);
        d.SelectTask(1,"owner");
        string previous=d.Plan.ToJsonString();
        d.BeginEdit(1,"owner","不可写");d.PasteText("不可写");
        pass(!d.Typing&&!d.CommitField(1,"progress","100")&&d.Plan.ToJsonString()==previous,
            "Text entry, paste and progress cannot overwrite stored parent data");
        pass(d.Unavailable("查看任务等待原因").Contains("子任务") && d.RequestScope(true,_=>{})==null,
            "A heading cannot expose the stored task through analysis or an AI edit scope");
        d.KeyPress(Key.A,true,false,false);
        pass(d.SelectedIDs.SetEquals([3,4,5]),"Select all targets visible leaves only");
        d.Folded.Add(1);d.Filter=d.Items[3].S("status");d.Board.Recalc();
        d.KeyPress(Key.A,true,false,false);
        pass(d.Filter!=""&&d.Board.VisibleIds().SequenceEqual([1,2,3,4,5])&&d.SelectedIDs.SetEquals([3,4,5]),
            "Status filtering reveals folded matches with their headings, but selects only editable tasks");
        d.Filter="";d.Board.Recalc();
        pass(d.Folded.Contains(1)&&d.Board.VisibleIds().SequenceEqual([1,5]),"Clearing a filter restores the original fold");
        d.Folded.Clear();d.Board.Recalc();d.KeyPress(Key.A,true,false,false);
        d.ShowCards(true);shell.UpdateLayout();
        pass(d.LeafCardScope() && d.SelectedIDs.SetEquals([3,4,5]),
            "The card view uses the same leaves and does not count the parent's own progress");
        d.SwitchView("pair",new Editor.ViewPair(Guid.NewGuid(),"table","board",false,.5));
        shell.Dispatcher.Invoke(()=>{},DispatcherPriority.Background);shell.UpdateLayout();
        var pane=Visuals<Board>(d).Single(x=>x.Pane=="table");
        d.SelectTask(3);pane.Navigate(0,-1);
        pass(d.Selected==3 && pane.EditableIds().SequenceEqual([3,4,5]),
            "A paired table never moves keyboard selection to the heading above the first card");
        pane.Navigate(0,1);
        pass(d.Selected==4,"A paired table navigates between leaf tasks");
        d.ShowCards(false,"gantt");shell.UpdateLayout();
        d.CommitField(3,"duration","7");d.CloseShift();shell.UpdateLayout();
        pass(Days(1)=="7 天" && Days(2)=="7 天" && d.Items[1].Obj("childSchedule").S("end")=="2026-12-15",
            "Editing a grandchild recalculates dates across a weekend");
        render("subtasks");
        d.Board.ToggleChildren(1);
        pass(Days(1)=="7 天" && !d.Board.VisibleIds().Contains(3),"Folding retains hidden child work");
        d.Board.ToggleChildren(1);
        d.CommitField(3,"duration","1");d.CloseShift();
        pass(Days(1)=="2 天" && Days(2)=="1 天","Shortening a leaf can switch the controlling branch");
        d.CommitField(4,"pred","3FS");d.CloseShift();
        pass(Days(1)=="3 天","A sequential dependency extends the parent span");
        var saved=JsonNode.Parse(File.ReadAllText(path))!;
        pass(saved.List("tasks").First().I("duration")==1 && saved.List("tasks").All(t=>t["childSchedule"]==null),
            "Derived spans never overwrite independent task work or leak into project files");
        shell.CloseDoc(d);
        d=shell.OpenProject(path);shell.UpdateLayout();
        pass(Days(1)=="3 天" && d.Items[4].S("rowPred")=="3FS","Reopen reconstructs spans and preserves links");
        shell.CloseDoc(d);
    }
}

sealed partial class Editor
{
    internal bool LeafCardScope()=>cardVisible.SetEquals([3,4,5]) && inProgressCount==0 && cardCount.Text=="共 3 项";
}
