namespace APlus;

sealed partial class Editor
{
    readonly DispatcherTimer shiftTimer=new(){Interval=TimeSpan.FromSeconds(5)};
    readonly List<(int Id,string Text)> shifts=[];
    bool pinnedShift;
    int shiftIndex;
    Border? strip;
    internal bool HasDatePreview=>shifts.Count>0;
    internal bool ShiftPinned=>pinnedShift;
    internal bool CloseShift(){
        if(!HasDatePreview)return false;
        shiftTimer.Stop();shifts.Clear();pinnedShift=false;shiftIndex=0;
        if(strip!=null){Children.Remove(strip);strip=null;}Board.ClearDifferences();
        return true;
    }
    internal void ToggleShift(){
        if(!HasDatePreview)return;
        pinnedShift=!pinnedShift;
        if(pinnedShift)shiftTimer.Stop();else shiftTimer.Start();
        UpdateStrip();
    }
    void ShowShifts(Dictionary<int,O> before)
    {
        if(before.Count==0)return;
        var direct=State.Arr("ids").Select(x=>(int)x!).ToHashSet();
        foreach(var item in Tasks){
            var id=item.I("id");
            if(!before.TryGetValue(id,out var old)||item["phaseSummary"]!=null||old["phaseSummary"]!=null||old["start"]==null||item["start"]==null||
                old.S("start")==item.S("start")&&old.S("end")==item.S("end"))continue;
            int days=(item.Day("end")-old.Day("end")).Days;
            var delta=days==0?"结束日不变":(days>0?"推迟":"提前")+Math.Abs(days)+" 天";
            var text=(direct.Contains(id)?"直接修改  ":"联动改期  ")+$"第 {item.I("row")} 行   {item.S("title")}    {old.S("start")} – {old.S("end")}   →   {item.S("start")} – {item.S("end")}    ·    {delta}";
            shifts.Add((id,text));
        }
        if(!HasDatePreview)return;
        var linkedRows=shifts.Where(a=>!direct.Contains(a.Id)).ToArray();
        if(linkedRows.Length is >0 and <=3)Board.Differences(linkedRows.ToDictionary(a=>a.Id,a=>before[a.Id]));
        int linked=shifts.FindIndex(a=>!direct.Contains(a.Id));
        shiftIndex=Math.Max(0,linked);shiftTimer.Start();
    }
    void VisitShift(int step)
    {
        if(!HasDatePreview)return;
        pinnedShift=true;shiftTimer.Stop();
        shiftIndex=(shiftIndex+shifts.Count+step)%shifts.Count;
        int id=shifts[shiftIndex].Id;
        if(Board.VisibleIds().Contains(id)){
            Board.Ensure(id,"title");Board.Locate(Items[id].Day("start"));Board.InvalidateVisual();
        }
        UpdateStrip();
    }
    void UpdateStrip()
    {
        if(strip==null||!HasDatePreview)return;
        var row=new DockPanel();
        row.Add(Btn("",()=>CloseShift(),"\uE711",0,"关闭改期提示"),Dock.Right);
        if(shifts.Count>1){
            row.Add(Btn("",()=>VisitShift(1),"\uE76C",0,"下一项改期"),Dock.Right);
            row.Add(Btn("",()=>VisitShift(-1),"\uE76B",0,"上一项改期"),Dock.Right);
        }
        row.Add(Btn(pinnedShift?"已暂留":"点此暂留",ToggleShift,"",2),Dock.Right);
        var label=row.Add(Text($"   改期 {shiftIndex+1}/{shifts.Count}     {shifts[shiftIndex].Text}",12,Blue,true));
        label.ToolTip=shifts[shiftIndex].Text;label.Cursor=Cursors.Hand;
        label.MouseLeftButtonUp+=(_,e)=>{e.Handled=true;ToggleShift();};
        strip.Child=row;
    }
    void DateStrip(){
        if(!HasDatePreview)return;
        strip=this.Add(new Border{Background=Light,Height=34,Padding=new(9,0,9,0)},Dock.Bottom);
        UpdateStrip();
    }
}
