using System.Windows.Automation;
namespace APlus;

static partial class Checks
{
    static void KanbanChecks(Shell shell,string dir,Action<bool,string> pass,Action<Window,string> capture)
    {
        int count=shell.Docs.Count;
        var current=shell.Current;
        Inspect(()=>shell.New(),w=>{
            capture(w,"project-picker");
            pass(Visuals<ActionButton>(w).Select(AutomationProperties.GetName).ToHashSet().IsSupersetOf(["瀑布计划","敏捷看板","取消"]),"Project picker has two choices and cancel");
            w.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice,PresentationSource.FromVisual(w),Environment.TickCount,Key.Escape){RoutedEvent=Keyboard.PreviewKeyDownEvent});
        });
        pass(shell.Docs.Count==count && shell.Current==current,"Cancel keeps active project and creates no tab");
        Inspect(()=>shell.New(),w=>Click(w,"试用示例看板"));
        pass(shell.Current is {ShowingKanban:true,FilePath:""} sample && sample.Tasks.Count==7,"Example is an independent board without a file");
        shell.CloseDoc(shell.Current!);
        Inspect(()=>shell.New(),w=>Click(w,"瀑布计划"));
        pass(shell.Current is { ShowingKanban:false } plan && plan.Plan["projectType"]==null && plan.Tasks.Count==0,"Waterfall uses the original blank plan");
        shell.CloseDoc(shell.Current!);
        Inspect(()=>shell.New(),w=>Click(w,"敏捷看板"));
        shell.UpdateLayout();
        var doc=shell.Current!;
        ListBox[] Columns()=>Visuals<ListBox>(doc).Where(l=>new[]{"待办","进行中","已完成"}.Contains(AutomationProperties.GetName(l))).ToArray();
        int[] Counts()=>Columns().Select(l=>l.Items.Count).ToArray();
        TextBox Search()=>Visuals<TextBox>(doc).Single(t=>AutomationProperties.GetName(t)=="搜索卡片");
        pass(doc.ShowingKanban && doc.FilePath=="" && Counts().SequenceEqual([0,0,0]),"Agile starts with three empty lanes and no saved file");
        Inspect(()=>Click(shell,"新增卡片"),w=>{
            var fields=Visuals<TextBox>(w).ToArray();
            fields[0].Text="复测样机";
            fields[1].Text="李明";
            fields[^2].Text="第二轮";
            fields[^1].Text="核对开合手感";
            Click(w,"添加");
        });
        shell.UpdateLayout();
        var path=doc.FilePath;
        var row=doc.Tasks.Single();
        int id=row.I("id");
        pass(doc.Draft && File.Exists(path) && doc.Title=="复测样机" && row["start"]==null && row.S("phase")=="第二轮" &&
            row.S("owner")=="李明" && Counts().SequenceEqual([1,0,0]),"Create a card and persist a named unscheduled draft");
        Click(shell,"开始");
        pass(Counts().SequenceEqual([0,1,0]),"Start card with one click");
        Click(shell,"完成");
        pass(doc.Items[id].I("progress")==100 && Counts().SequenceEqual([0,0,1]),"Complete a card");
        doc.Undo();
        pass(Counts().SequenceEqual([0,1,0]),"Undo the lane change");
        doc.Undo(true);
        pass(Counts().SequenceEqual([0,0,1]),"Redo the lane change");
        shell.UpdateLayout();
        Click(shell,"重开");
        doc.ShowCards(false);
        pass(!doc.ShowingKanban && doc.StyleData.S("view")=="table" && doc.Change("进度",Edit("update",id,"progress","45")),"Edit same task in table");
        doc.SelectTask(id);
        doc.ShowCards(true);
        shell.UpdateLayout();
        pass(doc.Items[id].I("progress")==45 && Counts().SequenceEqual([0,1,0]),"Partial progress stays in the middle lane");
        foreach(string term in new[]{"李明","第二轮","开合","复测"}){
            Search().Text=term;
            pass(Counts().SequenceEqual([0,1,0]),"Find a card by "+term);
        }
        Search().Text="没有这张卡";
        pass(Counts().Sum()==0 && doc.SelectedIDs.Count==0,"Filter cannot leave an invisible delete target");
        pass(doc.CommitCard(null,"未开始","title","确认问卷"),"Add while filtered");
        shell.UpdateLayout();
        pass(Search().Text=="" && Counts().SequenceEqual([1,1,0]),"New card appears when excluded by the old query");
        doc.ShowCards(false,"gantt");
        pass(!doc.ShowingKanban && doc.StyleData.S("view")=="gantt" && doc.Tasks.Count==2,"Gantt uses the same task IDs");
        shell.CloseDoc(doc);
        doc=shell.OpenProject(path);
        shell.UpdateLayout();
        pass(doc.ShowingKanban && Counts().SequenceEqual([1,1,0]) && doc.Items[id].I("progress")==45 && doc.Items[id]["start"]==null,"Reopen to the board with progress and pending dates");
        shell.CloseDoc(doc);
        var example=Path.Combine(dir,"Agile-check.aproj");
        File.Copy(Path.Combine(BaseDir,"Examples","Agile.aproj"),example,true);
        doc=shell.OpenProject(example);
        shell.UpdateLayout();
        pass(Counts().SequenceEqual([3,2,2]),"Shared example lane counts");
        capture(shell,"agile-board");
        Search().Text="第二轮试用";
        pass(Counts().SequenceEqual([3,0,0]),"Example iteration filter");
        shell.CloseDoc(doc);
        shell.Select(current);
    }
}
