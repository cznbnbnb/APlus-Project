using System.Windows.Automation;
using System.Windows.Controls.Primitives;

namespace APlus;

sealed partial class Editor
{
    // Keep the editor inside this tab. The rest of the board remains interactive,
    // and a second click can reach the exact same field without a timer.
    Canvas cardLayer = new();
    Border? cardPanel;
    FrameworkElement? cardAnchor;
    Point? cardAnchorPoint;
    internal bool EditingCard => cardPanel!=null;
    Func<bool>? cardDirty;
    Action? saveCardInput;
    const string editReminder="当前输入尚未保存。按 Ctrl+S 保存，按 Esc 取消。";
    void ProtectCardEdit(Func<bool> dirty,Action save)
    {
        cardDirty=dirty;saveCardInput=save;
    }
    internal bool KeepCardEdit()
    {
        if(cardDirty?.Invoke()!=true)return false;
        if(jumpBlocker?.Visibility!=Visibility.Visible)Status(editReminder);
        return true;
    }
    internal void SaveCardInput()
    {
        if(saveCardInput!=null&&cardDirty?.Invoke()==true)saveCardInput();
        else Status("请先完成当前选择，再保存项目。");
    }
    void CloseCardPanel(bool focus=true)
    {
        if(cardPanel==null)return;
        Shell.PreviewMouseDown-=ClickOffCard;
        Shell.PreviewMouseWheel-=ScrollOffCard;
        cardDirty=null;saveCardInput=null;
        cardLayer.Children.Clear();
        cardPanel=null;
        if(jumpBlocker?.Visibility==Visibility.Visible)status.Text=message;
        else if(message==editReminder)Status();
        if(focus && cardAnchor?.IsVisible==true)cardAnchor.Focus();
        cardAnchor=null;
    }
    void ClickOffCard(object sender,MouseButtonEventArgs e)
    {
        if(cardPanel==null||cardPanel.IsMouseOver)return;
        // Following the displayed blocker deliberately leaves the rejected
        // percentage behind. An ordinary outside click still protects edits.
        if(jumpBlocker?.IsMouseOver==true)return;
        if(KeepCardEdit()){e.Handled=true;return;}
        CloseCardPanel(false);
    }
    void ScrollOffCard(object sender,MouseWheelEventArgs e)
    {
        if(cardPanel==null||cardPanel.IsMouseOver)return;
        if(cardDirty?.Invoke()==true){e.Handled=true;return;}
        CloseCardPanel(false);
    }
    void PositionCardPanel()
    {
        if(cardPanel==null||cardAnchor==null||!cardAnchor.IsLoaded)return;
        var pt=cardAnchor.TranslatePoint(cardAnchorPoint??new Point(),cardLayer);
        double aw=cardAnchorPoint==null?cardAnchor.ActualWidth:0,ah=cardAnchorPoint==null?cardAnchor.ActualHeight:0;
        double width=cardLayer.ActualWidth,height=cardLayer.ActualHeight;
        cardPanel.MaxHeight=Math.Max(110,height-12);
        cardPanel.Measure(new Size(width,height));
        double w=cardPanel.DesiredSize.Width,h=cardPanel.DesiredSize.Height;
        double x=pt.X,y=pt.Y+ah+5;
        if(y+h>height-6){
            if(pt.Y-h>=11)y=pt.Y-h-5;
            else if(pt.X+aw+w+12<=width)x=pt.X+aw+6;
            else if(pt.X>=w+12)x=pt.X-w-6;
        }
        x=Math.Clamp(x,6,Math.Max(6,width-w-6));y=Math.Clamp(y,6,Math.Max(6,height-h-6));
        // A wide title row may occupy both sides of a short window. Keep the
        // click point clear so the second click still reaches the same cell.
        if(cardAnchor.IsMouseOver&&width>=2*w+24){
            var point=Mouse.GetPosition(cardLayer);
            if(new Rect(x,y,w,h).Contains(point))x=point.X>width/2?point.X-w-6:point.X+6;
        }
        Canvas.SetLeft(cardPanel,x);Canvas.SetTop(cardPanel,y);
    }
    StackPanel OpenCardPanel(FrameworkElement anchor,string label,int width=300,Action? details=null)
    {
        CloseCardPanel(false);
        cardAnchor=anchor;cardAnchorPoint=null;
        var host=new StackPanel{Margin=new(11,7,11,11)};
        var viewport=new ScrollViewer{Content=host,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,
                                      HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled};
        var panel=cardPanel=cardLayer.Add(new Border{Child=viewport,Width=width,CornerRadius=new(10),
            UseLayoutRounding=true,Background=Paper,BorderBrush=Split,BorderThickness=new(1)});
        AutomationProperties.SetName(panel,label);
        KeyboardNavigation.SetTabNavigation(panel,KeyboardNavigationMode.Cycle);
        var head=host.Add(new DockPanel{Margin=new(0,0,0,6)});
        var close=head.Add(Btn("",()=>CloseCardPanel(),"\uE711",0,"关闭卡片编辑"),Dock.Right);
        close.Padding=new(5,0,5,0);close.Margin=new(0);close.Height=26;
        if(details!=null){
            var full=head.Add(Btn("详情",()=>{CloseCardPanel(false);details();},"\uE8A7"),Dock.Right);
            full.Padding=new(6,0,6,0);full.Height=26;
        }
        head.Add(Text(label,13,Ink,true)).ToolTip=label;
        panel.PreviewKeyDown+=(_,e)=>{
            if(e.Key==Key.Escape){e.Handled=true;CloseCardPanel();}
        };
        panel.SizeChanged+=(_,_)=>PositionCardPanel();
        Shell.PreviewMouseDown+=ClickOffCard;
        Shell.PreviewMouseWheel+=ScrollOffCard;
        return host;
    }
    void ShowCardPanel(FrameworkElement first,bool select=false)
    {
        var panel=cardPanel;
        void FocusFirst(){
            if(cardPanel!=panel)return;
            PositionCardPanel();
            if(Shell.IsActive)first.Focus();
            if(select&&first is TextBox inputBox)inputBox.SelectAll();
        }
        if(first.IsLoaded)FocusFirst();
        else first.Loaded+=(_,_)=>FocusFirst();
    }
    static TextBlock SmallHint(StackPanel host,string message,Brush? color=null)
    {
        var hint=host.Add(Text(message,11.5,color??Sub));
        hint.Margin=new(2,6,2,3);hint.TextWrapping=TextWrapping.Wrap;
        return hint;
    }
    static void CardEnter(TextBox text,Action save)
    {
        text.PreviewKeyDown+=(_,e)=>{
            if(e.Key!=Key.Enter || text.AcceptsReturn&&!Keyboard.Modifiers.HasFlag(ModifierKeys.Control))return;
            e.Handled=true;if(!e.IsRepeat)Run(save);
        };
    }

    internal void QuickAddCard(FrameworkElement? anchor=null,string? target=null,string? due=null,Point? position=null,O? prefill=null,bool resume=false)
    {
        if(!ShowingKanban)return;
        var draft=resume?cardDraft:null;
        position??=draft?.Position;
        if(HasCardView("free")&&position!=null)anchor=(FrameworkElement)freeScroll!.Content;
        anchor??=cardAdd;
        var initial=prefill??draft?.Fields.Copy()??(target==null?new O():MoveCardFields(0,CardGroup,"",target));
        if(due!=null)initial["due"]=due;
        var title=Input(draft?.Title??initial.S("title"));title.MaxLength=500;
        title.CaretIndex=title.Text.Length;
        AutomationProperties.SetName(title,"新卡片标题");
        var group=CardGroup;
        string? caption=target==null?null:cardBoard.List("columns").FirstOrDefault(c=>c.S("key")==target).S("title");
        string heading=caption!=null?"添加到「"+caption+"」":!string.IsNullOrEmpty(due)?"新增 · "+due:"新增卡片";
        var host=OpenCardPanel(anchor,heading,332,()=>{
            initial["title"]=title.Text;
            EditCard(null,initial,position);
        });
        if(HasCardView("free"))cardAnchorPoint=position;
        host.Add(title);PasteIntoCardField(title,anchor,"title",initial);
        if(!resume&&target==null&&due==null&&prefill==null&&position==null&&cardDraft is {} saved){
            var resumeButton=host.Add(Btn("继续上次输入 · "+saved.Title,()=>QuickAddCard(resume:true),"",2));
            resumeButton.HorizontalAlignment=HorizontalAlignment.Left;resumeButton.MaxWidth=299;
            title.TextChanged+=(_,_)=>resumeButton.Visibility=Visibility.Collapsed;
        }
        title.TextChanged+=(_,_)=>cardDraft=title.Text.Trim().Length==0?null:(title.Text,initial.Copy(),position);
        var bottom=host.Add(new DockPanel{Margin=new(0,9,0,0)});
        void Add(bool again){
            string text=title.Text.Trim();
            if(text.Length==0){if(again)CloseCardPanel();return;}
            initial["title"]=text;
            if(!SaveCardEdits(null,initial,position))return;
            if(again){
                var next=target!=null && group==CardGroup ? cardLaneAdd.GetValueOrDefault(target) : null;
                initial.Remove("title");
                QuickAddCard(next,target,due,position is {} p?new Point(p.X,p.Y+191):null,initial);
            }
        }
        var save=bottom.Add(Btn("添加",()=>Add(false),"",1),Dock.Right);
        ProtectCardEdit(()=>!string.IsNullOrWhiteSpace(title.Text),()=>Add(false));
        save.IsEnabled=!string.IsNullOrWhiteSpace(title.Text);
        title.TextChanged+=(_,_)=>save.IsEnabled=!string.IsNullOrWhiteSpace(title.Text);
        bottom.Add(Text("回车连续添加，Esc 收起",11.5,Sub));
        CardEnter(title,()=>Add(true));
        ShowCardPanel(title);
    }
    void QuickCard(O task,string key,FrameworkElement anchor,int predecessorOf=0,string? initialText=null)
    {
        if(!ShowingKanban)return;
        int id=task.I("id");
        if(!Items.ContainsKey(id))return;
        if(key=="details"){EditCard(task);return;}
        if(key=="phase"&&task.I("parentId")!=0){
            Status("子任务沿用父任务的"+CardLabel(key)+"，请修改顶层任务。");return;
        }
        string label=predecessorOf==0?CardLabel(key):$"前置 #{id} · {task.S("title")}";
        Func<string?>? read=null;
        var host=OpenCardPanel(anchor,label,predecessorOf>0?344:key switch {"owner"=>338,"due"=>314,"note"=>346,_=>286},predecessorOf>0?null:()=>{
            var draft=read?.Invoke() is string value?new O{[key]=value}:null;
            EditCard(task,draft);
        });
        if(predecessorOf>0)SmallHint(host,$"仅修改前置任务 #{id} 的状态，#{predecessorOf} 的进度不会自动提交。");
        if(key is "status" or "progress"&&ProgressAdvisory(task) is {Length:>0} advisory)SmallHint(host,advisory,Warn);
        void Apply(string value){
            if(key=="status"){
                if(value==task.S("cardStatus")){CloseCardPanel();return;}
                SaveCardEdits(task,MoveCardFields(id,"status",task.S("cardStatus"),value),keepSelection:predecessorOf>0);
            }else if(value==Raw(task,key)){CloseCardPanel();}
            else SaveCardEdits(task,new O{[key]=value});
        }
        if(key=="owner"){
            var choices=CardRequest("cardChoices",new O{["id"]=id});
            read=EditAssignees(host,task,choices,Apply,anchor);
            return;
        }
        if(key=="due"){
            var today=DateTime.Today;
            var quick=host.Add(new UniformGrid{Rows=1});
            foreach(var (name,date) in new[]{("今天",today),("明天",today.AddDays(1)),("下周一",today.AddDays(7-((int)today.DayOfWeek+6)%7))})
                quick.Add(Btn(name,()=>Apply(date.Iso()),"",2,date.Iso())).Height=28;
            var calendar=host.Add(WorkCalendar(task["due"]==null?null:task.Day("due")));
            read=()=>calendar.SelectedDate?.Iso();
            calendar.SelectedDatesChanged+=(_,_)=>ProtectCardEdit(()=>read()!=task.S("due"),()=>Apply(read()??""));
            calendar.Margin=new(0,6,0,4);
            var controls=host.Add(new DockPanel());
            controls.Add(Btn("设为交期",()=>Apply(calendar.SelectedDate!.Value.Iso()),"",1),Dock.Right).IsEnabled=calendar.SelectedDate!=null;
            var ok=controls.Children[0];
            calendar.SelectedDatesChanged+=(_,_)=>ok.IsEnabled=calendar.SelectedDate!=null;
            controls.Add(Btn("清除交期",()=>Apply(""))).IsEnabled=task["due"]!=null;
            SmallHint(host,"目标交期独立于排期，修改后不移动甘特条。");
            ShowCardPanel(calendar);
            return;
        }
        if(Custom(key) is {} multiple&&multiple.S("kind")=="multiple"){
            var selected=Plan.Arr("tasks")[task.I("row")-1].Obj("values").Arr(key).Select(n=>n!.ToString()).ToHashSet();
            var list=new StackPanel();
            host.Add(new ScrollViewer{Content=list,MaxHeight=218,VerticalScrollBarVisibility=ScrollBarVisibility.Auto});
            var boxes=multiple.List("options").Where(c=>!c.B("disabled")||selected.Contains(c.S("id")))
                .Select(c=>list.Add(new CheckBox{Content=c.S("name"),IsChecked=selected.Contains(c.S("id")),Tag=c.S("id"),
                    Margin=new(4,5,4,5),Foreground=c.B("disabled")?Sub:Ink})).ToArray();
            read=()=>string.Join("、",boxes.Where(b=>b.IsChecked==true).Select(b=>b.Content.ToString()));
            ProtectCardEdit(()=>!selected.SetEquals(boxes.Where(b=>b.IsChecked==true).Select(b=>(string)b.Tag)),()=>Apply(read()!));
            var bottom=host.Add(new DockPanel{LastChildFill=false,Margin=new(0,7,0,0)});
            var confirm=bottom.Add(Btn("确定",()=>{
                var chosen=boxes.Where(b=>b.IsChecked==true).Select(b=>(string)b.Tag).ToArray();
                if(selected.SetEquals(chosen))CloseCardPanel();else Apply(string.Join("、",chosen));
            },"",1),Dock.Right);
            bottom.Add(Btn("清空",()=>{foreach(var b in boxes)b.IsChecked=false;}));
            ShowCardPanel(boxes.Length==0?confirm:boxes[0]);return;
        }
        if(key=="priority"||key=="status"||Custom(key)?.S("kind")=="single"){
            var columns=CardRequest("cardColumns",new O{["group"]=key}).List("columns");
            var selected=key=="status"?task.S("cardStatus"):key=="priority"?task.S(key):
                Plan.Arr("tasks")[task.I("row")-1].Obj("values").Arr(key).FirstOrDefault()?.ToString()??"";
            var buttons=new List<Border>();
            Border? chosen=null;
            foreach(var row in columns){
                string value=row.S("key");
                bool current=selected==value;
                string name=row.S("title");
                bool reopen=key=="status"&&task.S("lane")=="已完成"&&value is not ("未开始" or "进行中" or "已完成");
                var button=host.Add(ChoiceRow(name,current,()=>Apply(value),!row.B("enabled")?"已停用":reopen?"请先重开":""));
                button.IsEnabled=row.B("enabled")&&!reopen;
                if(button.IsEnabled){buttons.Add(button);if(current)chosen=button;}
            }
            if(key=="status"&&predecessorOf==0){
                host.Add(Btn(task.S("blocked")==""?"填写受阻原因":"修改受阻原因",()=>QuickCard(task,"blocked",anchor),"\uE7BA")).IsEnabled=task.I("progress")<100;
            }
            host.PreviewKeyDown+=(_,e)=>{
                if(e.Key is not (Key.Up or Key.Down))return;
                int i=buttons.FindIndex(b=>b.IsKeyboardFocused);
                int at=e.Key==Key.Down?(i+1)%buttons.Count:i<=0?buttons.Count-1:i-1;
                e.Handled=true;buttons[at].Focus();
            };
            ShowCardPanel(chosen??buttons[0]);return;
        }
        if(key=="progress"){
            var current=task.S("progress");
            var entry=host.Add(Input(current));
            AutomationProperties.SetName(entry,"进度百分比");
            PasteIntoCardField(entry,anchor,key);
            var bar=host.Add(new Slider{Minimum=0,Maximum=100,IsSnapToTickEnabled=true,TickFrequency=1,Value=task.I("progress"),Margin=new(3,9,3,7)});
            var shortcuts=host.Add(new UniformGrid{Rows=1});
            foreach(var choice in new[]{"0","25","50","75","100"}){
                var button=shortcuts.Add(Btn(choice+"%",()=>Apply(choice),"",choice==current?2:0));
                button.Padding=new(1,0,1,0);button.Height=26;
            }
            bar.ValueChanged+=(_,_)=>{if(!entry.IsKeyboardFocused)entry.Text=((int)bar.Value).ToString();};
            entry.TextChanged+=(_,_)=>{if(entry.IsKeyboardFocused&&int.TryParse(entry.Text,out int n)&&n is >=0 and <=100)bar.Value=n;};
            var tip=SmallHint(host,"输入 0 至 100，或留空表示进行中、进度待估。");
            void CommitProgress(){
                var text=ProgressEntry(entry.Text);
                if(text.Length==0){SaveCardEdits(task,new O{["status"]="进行中",["progress"]="0"});return;}
                if(!int.TryParse(text,out int n)||n<0||n>100){
                    tip.Text="请输入 0 至 100 之间的整数。";tip.Foreground=Risk;entry.Focus();return;
                }
                Apply(n.ToString());
            }
            host.Add(Btn("保存",CommitProgress,"",1)).HorizontalAlignment=HorizontalAlignment.Right;
            read=()=>entry.Text.Trim();
            ProtectCardEdit(()=>read()!=current,CommitProgress);
            CardEnter(entry,CommitProgress);
            ShowCardPanel(entry,true);return;
        }
        var box=host.Add(Input(initialText??Raw(task,key)));AutomationProperties.SetName(box,label);
        if(initialText!=null)box.CaretIndex=box.Text.Length;
        if(key=="title")box.MaxLength=500;
        if(key!="note")PasteIntoCardField(box,anchor,key);
        if(key=="note"){
            box.AcceptsReturn=true;box.TextWrapping=TextWrapping.Wrap;box.Height=108;
            box.VerticalContentAlignment=VerticalAlignment.Top;box.VerticalScrollBarVisibility=ScrollBarVisibility.Auto;
        }
        if(key=="phase"){
            var choices=CardRequest("cardChoices",new O{["id"]=id}).Arr("phases");
            var list=new StackPanel();
            host.Add(new ScrollViewer{Content=list,MaxHeight=158,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,Margin=new(0,5,0,0)});
            void Filter(){
                list.Children.Clear();
                string q=box.Text==task.S("phase")?"":box.Text.Trim();
                foreach(var value in choices.Select(o=>o!.ToString()).Where(o=>o.Contains(q,StringComparison.OrdinalIgnoreCase)).Take(40))
                    list.Add(ChoiceRow(value,task.S("phase")==value,()=>Apply(value)));
            }
            Filter();box.TextChanged+=(_,_)=>Filter();
            host.PreviewKeyDown+=(_,e)=>{
                if(e.Key is not (Key.Up or Key.Down)||list.Children.Count==0)return;
                int i=list.Children.OfType<Border>().ToList().FindIndex(b=>b.IsKeyboardFocused);
                int next=e.Key==Key.Down?(i+1)%list.Children.Count:i<=0?list.Children.Count-1:i-1;
                e.Handled=true;list.Children[next].Focus();
            };
            if(Tasks.Any(row=>row.I("parentId")==id))SmallHint(host,"下级任务也会沿用新的"+label+"。",Warn);
        }
        var footer=host.Add(new DockPanel{Margin=new(0,10,0,0)});
        void SaveText(){
            if(key=="title"&&string.IsNullOrWhiteSpace(box.Text)){box.Focus();return;}
            Apply(key=="note"?box.Text:box.Text.Trim());
        }
        var apply=footer.Add(Btn("保存",SaveText,"",1),Dock.Right);
        read=()=>box.Text;
        ProtectCardEdit(()=>box.Text!=Raw(task,key),SaveText);
        if(key=="title")box.TextChanged+=(_,_)=>apply.IsEnabled=!string.IsNullOrWhiteSpace(box.Text);
        else if(key=="note")footer.Add(Text("Ctrl+Enter 保存",11.5,Sub));
        else footer.Add(Btn("清除",()=>Apply("")));
        CardEnter(box,SaveText);ShowCardPanel(box,initialText==null&&key!="note");
    }
    static Border ChoiceRow(string label,bool chosen,Action click,string hint="")
    {
        var button=Btn(label,click,chosen?"\uE73E":"",chosen?2:0);
        var line=new DockPanel{LastChildFill=true};
        line.Add(Text(hint,11.5,Sub),Dock.Right).MaxWidth=164;
        var mark=line.Add(Text(chosen?"\uE73E":"",12,Blue));mark.FontFamily=Symbols;mark.Width=19;
        line.Add(Text(label,13,chosen?Blue:Ink,chosen));
        button.Child=line;button.Height=33;button.Padding=new(5,0,6,0);button.Margin=new(0,1,0,1);
        return button;
    }

    Func<string?> EditAssignees(StackPanel host,O task,O choices,Action<string> save,FrameworkElement anchor)
    {
        var selected=Parts(task.S("owner")).ToList();
        bool multi=selected.Count>1;
        var names=choices.List("owners").ToList();
        var searchLine=host.Add(new DockPanel());
        var mode=searchLine.Add(new Border(),Dock.Right);
        var search=searchLine.Add(Input());
        // Search and add are the same entry point. An unmatched name is offered
        // explicitly so clearing the search never changes assignments.
        AutomationProperties.SetName(search,"搜索或添加负责人");
        PasteIntoCardField(search,anchor,"owner");
        search.ToolTip="支持姓名、拼音、首字母，可输入新成员";
        var summary=SmallHint(host,"");
        var rows=new StackPanel();
        var scroll=host.Add(new ScrollViewer{Content=rows,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,MaxHeight=211,Margin=new(0,4,0,4)});
        var footer=host.Add(new DockPanel{LastChildFill=false});
        var confirm=footer.Add(Btn("确定",()=>save(string.Join("、",selected)),"",1),Dock.Right);
        var hits=new List<(Border Button,Action Submit)>();
        var close=footer.Add(Btn("取消",()=>CloseCardPanel()),Dock.Left);
        Border clear=null!;
        clear=footer.Add(Btn("取消指派",()=>{
            if(!multi){save("");return;}
            selected.Clear();Render();search.Focus();
        }),Dock.Right);
        void Choose(string[] entries){
            if(!multi){save(string.Join("、",entries));return;}
            foreach(var name in entries)if(!selected.Remove(name))selected.Add(name);
            if(search.Text.Length>0)search.Clear();else Render();
            search.Focus();
        }
        void Render(){
            hits.Clear();rows.Children.Clear();
            mode.Visibility=multi?Visibility.Collapsed:Visibility.Visible;
            clear.Visibility=selected.Count>0?Visibility.Visible:Visibility.Collapsed;
            confirm.Visibility=close.Visibility=multi?Visibility.Visible:Visibility.Collapsed;
            var q=search.Text.Trim();
            var normalized=q.Replace(" ","").ToLowerInvariant();
            summary.Text=multi?"已选 "+selected.Count+" 人　"+string.Join("、",selected):
                names.Count==0?"输入姓名，添加项目里的第一位负责人":"按项目记录推荐，可输入姓名、拼音或首字母";
            summary.ToolTip=summary.Text;
            summary.TextWrapping=TextWrapping.NoWrap;
            void Add(string title,bool chosen,string reason,Action click){
                var button=rows.Add(ChoiceRow(title,chosen,click,reason));
                button.ToolTip=reason.Length>0?title+" · "+reason:title;
                hits.Add((button,click));
            }
            foreach(var match in names.Where(o=>o.S("name").Contains(q,StringComparison.OrdinalIgnoreCase)||
                o.S("initials").Contains(normalized)||o.S("pinyin").Contains(normalized))
                .OrderByDescending(o=>o.S("name")==q).Take(60)){
                string name=match.S("name");
                bool first=q!=""&&hits.Count==0;
                Add(name,selected.Contains(name),first?"回车选择 · "+match.S("reason"):match.S("reason"),()=>Choose([name]));
                if(first)hits[0].Button.Background=Light;
            }
            foreach(var name in selected.Where(n=>n.Contains(q,StringComparison.OrdinalIgnoreCase)&&!names.Any(o=>o.S("name")==n)))
                Add(name,true,"新成员",()=>Choose([name]));
            var typed=Parts(q);
            if(typed.Length>0 && (typed.Length>1||!selected.Contains(typed[0])&&!names.Any(o=>o.S("name")==typed[0]))){
                string label=multi?"加入选择":"添加并指派";
                Add("＋ "+string.Join("、",typed),false,label,()=>{
                    if(!multi){save(string.Join("、",typed));return;}
                    foreach(string name in typed)if(!selected.Contains(name))selected.Add(name);
                    search.Clear();search.Focus();
                });
            }
            if(q==""&&names.Count>60)SmallHint(rows,"显示前 60 位，输入姓名可继续查找。");
            scroll.ScrollToTop();
        }
        mode.Child=Btn("多选",()=>{multi=true;Render();search.Focus();},"",2);
        search.TextChanged+=(_,_)=>Render();
        host.PreviewKeyDown+=(_,e)=>{
            if(e.Key is Key.Up or Key.Down && hits.Count>0){
                var i=hits.FindIndex(h=>h.Button.IsKeyboardFocused);
                var next=e.Key==Key.Down?(i+1)%hits.Count:i<=0?hits.Count-1:i-1;
                e.Handled=true;hits[next].Button.Focus();
            }
            if(e.Key==Key.Enter&&multi&&Keyboard.Modifiers.HasFlag(ModifierKeys.Control)){
                e.Handled=true;save(string.Join("、",selected));
            }
        };
        CardEnter(search,()=>{
            if(multi&&search.Text.Trim()==""){save(string.Join("、",selected));return;}
            if(hits.Count>0)hits[0].Submit();
        });
        Render();
        ProtectCardEdit(()=>multi&&!selected.SequenceEqual(Parts(task.S("owner"))),()=>save(string.Join("、",selected)));
        ShowCardPanel(search);
        return ()=>multi?string.Join("、",selected):null;
    }
}
