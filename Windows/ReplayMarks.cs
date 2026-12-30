using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace APlus;

// Swift assigns the action and swatch. Retain only the small display values,
// never the JsonObjects (which would keep an entire report alive via Parent).
readonly record struct ReplayMark(int Id,string Action,string Swatch,int Order,int OldRow,string Name)
{
    internal string FormerTitle=>$"原第 {OldRow} 行 · {Name}";
}

sealed class ReplayMarks
{
    readonly Dictionary<int,ReplayMark> entries=[];
    internal bool Hidden;
    internal bool Empty=>entries.Count==0;
    internal IEnumerable<ReplayMark> Saved=>entries.Values;
    internal void Restore(ReplayMark[] saved,bool hidden,IReadOnlyDictionary<int,O> tasks)
    {
        foreach(var item in saved)
            if(!string.IsNullOrEmpty(item.Swatch) && Design.HasColor(item.Swatch))entries[item.Id]=item;
        Hidden=hidden;
        Record([],tasks);
    }
    internal ReplayMark[] Removed {get;private set;}=[];
    internal SolidColorBrush? ColorFor(int id)=>!Hidden && id>0 && entries.TryGetValue(id,out var mark) && mark.Action!="删除"
        ? Design.Color(mark.Swatch):null;

    internal void Record(IEnumerable<O> changes,IReadOnlyDictionary<int,O> tasks)
    {
        foreach(var item in changes){
            int id=item.I("id");
            entries[id]=new(id,item.S("action"),item.S("swatch","blue"),item.I("markOrder"),
                item.I("oldRow"),item.S("action")=="删除"?item.S("name"):"");
        }
        foreach(var (id,mark) in entries)
            if(id!=0 && tasks.ContainsKey(id)==(mark.Action=="删除"))entries.Remove(id);
        Removed=entries.Values.Where(m=>m.Action=="删除").OrderBy(m=>m.OldRow).ThenBy(m=>m.Id).ToArray();
    }

    internal DockPanel Legend(Action refresh,double width=850)
    {
        var strip=new DockPanel{VerticalAlignment=VerticalAlignment.Center};
        var toggle=strip.Add(Btn(Hidden?"显示标记":"隐藏标记",()=>{Hidden=!Hidden;refresh();},"\uE7B3",2),Dock.Right);
        toggle.Height=25;toggle.Padding=new(8,0,8,0);
        if(Hidden){strip.Add(new Border());return strip;}
        var labels=strip.Add(Row());
        var groups=entries.Values.Where(t=>t.Action!="删除").GroupBy(t=>t.Action).OrderBy(g=>g.First().Order).ToArray();
        if(groups.Length*75+100+(Removed.Length>0?175:0)>width){
            labels.Add(Text($"变动 {entries.Count-Removed.Length} 项   ",11.5,Sub,true))
                .ToolTip=string.Join("　",groups.Select(g=>$"{g.Key} {g.Count()}"));
        }else foreach(var group in groups){
            labels.Add(new Border{Width=8,Height=8,Background=Design.Color(group.First().Swatch),
                CornerRadius=new(2),Margin=new(4,0,6,0)});
            labels.Add(Text(group.Key+" "+group.Count(),11.5,Ink,true)).Margin=new(0,0,10,0);
        }
        if(Removed.Length==0){strip.Add(new Border());return strip;}
        ActionButton? deleted=null;
        deleted=new ActionButton(()=>{
            var list=new StackPanel();
            list.Add(Text($"已删除 {Removed.Length} 项　·　删除前的位置",13,Design.Color("amberText"),true));
            var details=list.Add(new ScrollViewer{VerticalScrollBarVisibility=ScrollBarVisibility.Auto,MaxHeight=330,Margin=new(0,10,0,0)});
            details.Content=new TextBox{Text=string.Join("\n\n",Removed.Select(t=>$"原第 {t.OldRow} 行　#{t.Id}　{t.Name}")),
                TextWrapping=TextWrapping.Wrap,IsReadOnly=true,BorderThickness=new(0),Background=Paper,Foreground=Ink};
            var popup=new Popup{Placement=PlacementMode.Top,PlacementTarget=deleted,StaysOpen=false,
                Child=new Border{Width=396,Padding=new(15),BorderThickness=new(1),BorderBrush=Split,Background=Paper,Child=list}};
            list.PreviewKeyDown+=(_,e)=>{if(e.Key==Key.Escape){popup.IsOpen=false;e.Handled=true;}};
            popup.IsOpen=true;
            ((TextBox)details.Content).Focus();
        }){
            Child=Text($"−  删除 {Removed.Length}　{Removed[0].FormerTitle}   ﹀",11.5,Design.Color("amberText"),true),
            ToolTip="查看已删除任务的原行号、编号和名称",Background=Design.Color("replayDeletion"),Height=24,MaxWidth=480,Padding=new(9,0,9,0),
            Margin=new(3,0,8,0),CornerRadius=new(6),Focusable=true,Cursor=Cursors.Hand,HorizontalAlignment=HorizontalAlignment.Left
        };
        AutomationProperties.SetName(deleted,$"查看已删除的 {Removed.Length} 项");
        strip.Add(deleted);
        return strip;
    }
}

sealed partial class Editor
{
    internal ReplayMarks ReplayKey=new();
    internal SolidColorBrush? ReplayColor(int id)=>Trial||ReadOnlyMode?null:ReplayKey.ColorFor(id);
    void ReplayFooter(DockPanel foot)
    {
        if(ReplayKey.Empty||Trial||ReadOnlyMode)return;
        double width=Math.Max(300,Shell.ActualWidth-(ShowingKanban?270:435));
        var strip=foot.Add(ReplayKey.Legend(()=>{Chrome();Board.InvalidateVisual();},width),Dock.Right);
        strip.MaxWidth=width;
    }
}
