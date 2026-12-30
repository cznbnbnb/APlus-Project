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
        var tasks=new[]{"产品交付","样机验证","功能测试","资料准备"}.Select((title,i)=>new {
            id=i+1,title,duration=new[]{1,1,3,2}[i],progress=0,owner="",phase="",note="",links=Array.Empty<int>(),
            parentId=new int?[]{null,1,2,1}[i]});
        File.WriteAllText(path,JsonSerializer.Serialize(new {name="子任务工期汇总",start="2026-12-07",nextId=5,version=2,tasks,
            calendar=new {preset="CN",weekend=new[]{0,6},holidays=Array.Empty<string>(),workdays=Array.Empty<string>()}}));
        var d=shell.OpenProject(path);shell.UpdateLayout();
        string Days(int id)=>d.Board.Value(d.Items[id],"duration");
        pass(Days(1)=="3 天" && Days(2)=="3 天","Nested parallel tasks use the enclosing span, not the sum");
        d.Board.CheckChartDrags(pass,render,rollupOnly:true);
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
