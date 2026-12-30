using System.Text.Json.Serialization;
using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace APlus;

sealed partial class Editor
{
    // A split is a preference on this machine. No plan or engine requests
    // are needed to create, resize, rename, swap or remove one.
    internal sealed record ViewPair(Guid Id,string First,string Second,bool Stacked=false,double Ratio=0.5,string Name="")
    {
        [JsonIgnore] public string Title=>Name==""?ViewName(First)+" + "+ViewName(Second):Name;
        [JsonIgnore] public string Description=>ViewName(First)+" + "+ViewName(Second)+(Stacked?" · 上下":" · 左右");
        public ViewPair Swapped()=>this with{First=Second,Second=First,Ratio=1-Ratio};
        public bool Contains(string key)=>First==key||Second==key;
    }
    static readonly string[] pairParts=["list","board","table","free","timeline","calendar"];
    static string ViewName(string key)=>key switch{
        "timeline"=>"甘特图","pair"=>"组合",_=>workModes.Single(m=>m.key==key).label
    };
    ViewPair? pair,backToPair;
    string pairOrigin="gantt";
    Border? pairTool;
    Popup? pairPicker;
    bool HasCardView(string key)=>pair?.Contains(key)??(cardMode==key);
    static List<ViewPair> SavedPairs()=>Settings["workspace.pairs"]?.Deserialize<List<ViewPair>>()??[];
    static void KeepPair(ViewPair choice,bool remove=false)
    {
        var saved=SavedPairs();
        int i=saved.FindIndex(p=>p.Id==choice.Id);
        if(remove)saved.RemoveAll(p=>p.Id==choice.Id);
        else if(i>=0)saved[i]=choice;
        else saved.Add(choice);
        Settings["workspace.pairs"]=JsonSerializer.SerializeToNode(saved);
        Store();
    }
    void SaveAndOpenPair(ViewPair item)
    {
        if(KeepCardEdit()||!Commit())return;
        KeepPair(item);
        SwitchView("pair",item);
    }
    void ChoosePair()
    {
        if(Trial||ReadOnlyMode||KeepCardEdit()||!Commit())return;
        CloseCardPanel(false);
        var choices=new List<(string,Action)>{("新建组合…",()=>EditPair()),
            ((CurrentView=="gantt"?"✓  ":"")+"瀑布    表格 + 甘特图",()=>SwitchView("gantt"))};
        foreach(var saved in SavedPairs()){
            var label=saved.Name==""?saved.Description:saved.Title+"    "+saved.Description;
            choices.Add(((pair?.Id==saved.Id?"✓  ":"")+label,()=>SwitchView("pair",saved)));
        }
        if(pair is {} active){
            choices.Add(("编辑当前组合…",()=>EditPair(active)));
            choices.Add(("交换两边",()=>SaveAndOpenPair(active.Swapped())));
            choices.Add((active.Stacked?"改为左右排列":"改为上下排列",()=>SaveAndOpenPair(active with{Stacked=!active.Stacked})));
            choices.Add(("恢复等分",()=>SaveAndOpenPair(active with{Ratio=0.5})));
        }
        var menu=Menu(choices.ToArray());
        if(pair is {} current){
            Group(menu,"移除当前组合",($"移除「{current.Title}」，保留全部任务",()=>{
                KeepPair(current,true);SwitchView(pairOrigin);backToPair=null;
                Chrome();Status("已移除组合，项目任务未变。");
            }));
        }
        var only=Menu(((CurrentView=="timeline"?"✓  ":"")+"仅看甘特图",()=>SwitchView("timeline")));
        var item=only.Items[0];only.Items.Clear();menu.Items.Add(new Separator());menu.Items.Add(item);
        ShowMenu(menu);
    }

    void EditPair(ViewPair? original=null)
    {
        if(pairTool==null||Trial||ReadOnlyMode||KeepCardEdit()||!Commit())return;
        if(pairPicker!=null)pairPicker.IsOpen=false;
        CloseCardPanel(false);
        var seed=CurrentView=="gantt"?"table":pair?.First??CurrentView;
        var draft=original??new ViewPair(Guid.NewGuid(),seed,CurrentView=="gantt"?"timeline":seed=="calendar"?"board":"calendar");
        var host=new StackPanel{Margin=new(15,12,15,14)};
        var popup=pairPicker=new Popup{
            PlacementTarget=pairTool,Placement=PlacementMode.Bottom,HorizontalOffset=pairTool.ActualWidth-354,VerticalOffset=4,
            StaysOpen=false,AllowsTransparency=true,Child=new Border{
                Width=354,Background=Paper,BorderBrush=Split,BorderThickness=new(1),CornerRadius=new(10),Child=host
            }
        };
        var head=host.Add(new DockPanel());
        var axis=head.Add(Choices(["左右排列","上下排列"],draft.Stacked?1:0,113),Dock.Right);
        AutomationProperties.SetName(axis,"排列方向");
        head.Add(Text(original==null?"新建组合":"编辑组合",15,Ink,true));
        var labels=host.Add(Row());labels.Margin=new(3,10,0,0);
        var left=labels.Add(Text("",12,Sub));left.Width=181;
        var right=labels.Add(Text("",12,Sub));
        var row=host.Add(Row());
        var first=row.Add(Choices(pairParts.Select(ViewName),Array.IndexOf(pairParts,draft.First),133));
        var second=Choices(pairParts.Select(ViewName),Array.IndexOf(pairParts,draft.Second),133);
        var name=Input(draft.Name);
        var hint=Text("",11.5,Sub);
        var swap=row.Add(Btn("交换",()=>{
            draft=draft.Swapped();Sync();
        },"",0,"交换两边"));
        swap.Width=40;swap.Padding=new(0);
        row.Add(second);
        var caption=host.Add(Text("组合名称（选填）",12,Sub));caption.Margin=new(3,10,0,5);
        host.Add(name);name.Margin=new(3,0,3,0);
        AutomationProperties.SetName(name,"组合名称");
        host.Add(hint);hint.Margin=new(3,7,0,12);
        var actions=host.Add(Row());actions.HorizontalAlignment=HorizontalAlignment.Right;
        actions.Add(Btn("取消",()=>popup.IsOpen=false));
        actions.Add(Btn(original==null?"保存并打开":"保存更改",Save,"",1));
        bool rendering=false;
        void Sync(){
            rendering=true;
            first.SelectedIndex=Array.IndexOf(pairParts,draft.First);
            second.SelectedIndex=Array.IndexOf(pairParts,draft.Second);
            left.Text=draft.Stacked?"上方":"左侧";right.Text=draft.Stacked?"下方":"右侧";
            AutomationProperties.SetName(first,left.Text+"视图");AutomationProperties.SetName(second,right.Text+"视图");
            name.ToolTip=ViewName(draft.First)+" + "+ViewName(draft.Second);
            hint.Foreground=Sub;hint.Text="留空时使用「"+name.ToolTip+"」。仅保存在本机。";
            rendering=false;
        }
        void Save(){
            draft=draft with{Name=name.Text.Trim()};
            hint.Foreground=Risk;
            if(new StringInfo(draft.Title).LengthInTextElements>22||draft.Title.IndexOfAny(['\r','\n'])>=0){
                hint.Text="名称请用一行，最多 22 个字。";return;
            }
            if(draft.Title=="瀑布"||SavedPairs().Any(p=>p.Id!=draft.Id&&p.Title==draft.Title)){
                hint.Text="已有同名组合，请换一个名称。";return;
            }
            popup.IsOpen=false;
            Run(()=>SaveAndOpenPair(draft));
        }
        first.SelectionChanged+=(_,_)=>{
            if(rendering)return;
            var key=pairParts[first.SelectedIndex];
            draft=draft with{First=key,Second=draft.Second==key?draft.First:draft.Second};Sync();
        };
        second.SelectionChanged+=(_,_)=>{
            if(rendering)return;
            var key=pairParts[second.SelectedIndex];
            draft=draft with{Second=key,First=draft.First==key?draft.Second:draft.First};Sync();
        };
        axis.SelectionChanged+=(_,_)=>{draft=draft with{Stacked=axis.SelectedIndex==1};Sync();};
        host.PreviewKeyDown+=(_,e)=>{
            if(first.IsDropDownOpen||second.IsDropDownOpen||axis.IsDropDownOpen)return;
            if(e.Key==Key.Escape){popup.IsOpen=false;e.Handled=true;}
            else if(e.Key==Key.Enter&&Keyboard.FocusedElement==name){Save();e.Handled=true;}
        };
        popup.Closed+=(_,_)=>{if(pairPicker==popup)pairPicker=null;};
        KeyboardNavigation.SetTabNavigation(host,KeyboardNavigationMode.Cycle);
        Sync();popup.IsOpen=true;first.Focus();
    }
}
