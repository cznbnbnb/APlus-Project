using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace APlus;

sealed partial class Editor
{
    DateTime cardWeek=Monday(DateTime.Today);
    static DateTime Monday(DateTime date)=>date.Date.AddDays(-(((int)date.DayOfWeek+6)%7));

    void CalendarTools(StackPanel tools)
    {
        void Jump(DateTime date){cardWeek=Monday(date);Chrome();FocusContent();}
        tools.Add(Btn("",()=>Jump(cardWeek.AddDays(-14)),"\uE76B",0,"上两周"));
        tools.Add(Btn("今天",()=>Jump(DateTime.Today),"",2));
        tools.Add(Btn("",()=>Jump(cardWeek.AddDays(14)),"\uE76C",0,"下两周"));
        tools.Add(Text($"{cardWeek:yyyy/M/d} – {cardWeek.AddDays(13):M/d}",12,Sub,true))
            .ToolTip="拖放只改目标交期，不改变任务排期。";
    }
    Border CalendarEvent(O task,string column,ListBoxItem row)
    {
        int id=task.I("id");
        bool done=task.S("lane")=="已完成",overdue=CardOverdue(task);
        var color=overdue?Risk:done?Done:Blue;
        string label=(column=="other"?task.Day("due").ToString("M/d")+"  ":"")+task.S("title");
        var line=new DockPanel();
        line.Add(Text(done?"✓":"●",done?12:8,color,true)).Margin=new(0,0,5,0);
        line.Add(Text(label,12,done?Sub:Ink));
        ActionButton? entry=null;
        entry=new ActionButton(()=>{SelectTaskOnly(id);QuickCard(task,"due",entry!);}){
            Background=overdue?Sand:done?Stage:Light,Padding=new(5,0,5,0),BorderThickness=new(1),BorderBrush=Brushes.Transparent,
            Child=line,Height=29,CornerRadius=new(5),Focusable=true,Cursor=Cursors.Hand,Tag="due",
            ToolTip=$"#{id} {task.S("title")}　{task.S("owner","未指派")}\n{task.S("due","未设交期")}  ·  单击修改交期，双击打开详情"};
        AutomationProperties.SetName(entry,$"#{id} 目标交期");
        entry.GotKeyboardFocus+=(_,_)=>entry.BorderBrush=Blue;
        entry.LostKeyboardFocus+=(_,_)=>entry.BorderBrush=Brushes.Transparent;
        var box=new Border{BorderBrush=SelectedIDs.Contains(id)?Blue:Rule,BorderThickness=new(1),CornerRadius=new(6),Child=entry,Tag=id};
        CardGestures(box,task,column,row,[entry]);return box;
    }
    FrameworkElement CalendarCards(int[] ids)
    {
        var buckets=Enumerable.Range(0,16).Select(_=>new List<int>()).ToArray();
        foreach(int id in ids){
            var task=Items[id];
            if(task["due"]==null){buckets[14].Add(id);continue;}
            int days=(task.Day("due")-cardWeek).Days;
            buckets[days is >=0 and <14?days:15].Add(id);
        }
        // Copy, paste and batch tools use exactly the order painted below.
        // Keep the user's sort inside each date, followed by the two trays.
        if(pair==null)cardBoard["ids"]=JsonSerializer.SerializeToNode(buckets.SelectMany(day=>day));
        var grid=new DockPanel{Background=Rail};
        var lower=grid.Add(new UniformGrid{Rows=1,Height=pair==null?Math.Clamp((ActualHeight-190)*.3,112,218):118},Dock.Bottom);
        var daysGrid=grid.Add(new UniformGrid{Rows=2,Columns=7});
        for(int i=0;i<buckets.Length;i++){
            if(i==15&&buckets[i].Count==0)continue;
            DateTime? day=i<14?cardWeek.AddDays(i):null;
            bool today=day==DateTime.Today;
            string value=day?.Iso()??(i==14?"":"other");
            string label=day==null?i==14?"未设交期":"其他日期":day.Value.ToString("M/d")+"  "+(today?"今天":"周"+"一二三四五六日"[i%7]);
            string reason=day==null?"":DayReason(day.Value,Plan.Obj("calendar"));
            bool rest=reason.Contains("休")||reason.Contains("假");
            var panel=new DockPanel();
            var target=(i<14?daysGrid:lower).Add(new Border{Child=panel,Background=rest?Head:Paper,Padding=new(4,0,4,3),
                BorderThickness=new(1),BorderBrush=today?Blue:Lines,CornerRadius=new(6),Margin=new(2),AllowDrop=i!=15});
            var heading=panel.Add(new DockPanel{Height=32},Dock.Top);
            if(i!=15){
                Border? add=null;
                add=heading.Add(Btn("",()=>QuickAddCard(add!,due:value),"\uE710",0,label+"新增卡片"),Dock.Right);
                add.Padding=new(4,0,4,0);add.Height=24;
            }
            if(day==null||buckets[i].Count>0&&Shell.ActualWidth>1060)
                heading.Add(Text(buckets[i].Count.ToString(),11.5,Sub),Dock.Right).Margin=new(0,0,3,0);
            var title=heading.Add(Text(label,12,today?Blue:rest?Sub:Ink,true));
            title.Margin=new(4,0,0,0);
            title.ToolTip=day==null?label:value+" · "+reason;
            var area=panel.Add(new Grid());
            var list=area.Add(CardsList(buckets[i].ToArray(),value,true,true));
            AutomationProperties.SetName(list,"交期 "+(day==null?label:value));
            if(i==14&&buckets[i].Count==0)area.Add(Text("把任务拖到这里可清除交期，排期保持不变。",12,Sub)).IsHitTestVisible=false;
            if(i==15)continue;
            target.DragOver+=(_,e)=>{
                if(draggedCard is not {} drag)return;
                e.Handled=true;
                bool move=drag.Task.S("due")!=value;
                e.Effects=move?DragDropEffects.Move:DragDropEffects.None;
                target.BorderBrush=move||today?Blue:Lines;
                if(move)Status((day==null?"清除目标交期":"目标交期改为 "+value)+"，不移动甘特条。");
            };
            target.DragLeave+=(_,_)=>target.BorderBrush=today?Blue:Lines;
            target.Drop+=(_,e)=>{
                if(draggedCard is not {} drag)return;
                target.BorderBrush=today?Blue:Lines;e.Handled=true;
                if(drag.Task.S("due")!=value)Run(()=>SaveCardEdits(drag.Task,new O{["due"]=value}));
            };
        }
        return grid;
    }
}
