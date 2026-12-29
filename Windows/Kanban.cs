using System.Windows.Controls.Primitives;
namespace APlus;

sealed partial class Editor
{
    bool boardView;
    internal bool ShowingKanban => boardView && State["lanes"]!=null && !Trial && !ReadOnlyMode;
    TextBox? cardSearch;
    UIElement? cardFocus;
    string searchCards="";
    O? draggedCard;
    const string cardTip="点卡片编辑，拖到另一列更新状态。需要安排日期时切到表格或甘特图。";

    internal void FocusContent()
    {
        if(ShowingKanban)cardFocus?.Focus();else Board.Focus();
    }
    internal void ShowCards(bool show,string view="table")
    {
        if(!Commit() || Trial || ReadOnlyMode)return;
        StopFollowing();Board.ClearPick();Board.AxisFocused=false;DismissFinder();relationId=0;
        boardView=show;
        if(!show && StyleData.S("view")!=view)LayoutChange("view",view);
        else Chrome();
        FocusContent();
    }

    // Use the shared edit path so a drag and a form submission have identical undo and history semantics.
    internal bool CommitCard(O? task,string lane,params string[] fields)
    {
        bool adding=task==null;
        var edit=Edit(adding?"add":"update",adding?null:task.I("id"),fields);
        var values=edit.Obj("fields");
        if(task.S("lane")!=lane){
            if(task.S("actual")!=""){
                if(!Confirm($"重新打开这张卡片将清除实际完工日 {task.S("actual")}。继续吗？"))return false;
                values["actual"]="auto";
            }
            values["status"]=lane;
        }
        if(values.Count==0)return true;
        if(task!=null)SelectTaskOnly(task.I("id"));
        string filter=searchCards;
        if(fields.Length>0 && !CardMatches(values,filter.Trim()))searchCards="";
        bool saved;
        if(adding && Tasks.Count==0 && Title=="未命名项目"){
            var name=values.S("title").Trim();
            saved=Change("新建项目",Edit("project",null,"name",string.Concat(name.EnumerateRunes().Take(90))),edit);
        }else saved=Change(adding?"新增卡片":"更新卡片",edit);
        if(!saved)searchCards=filter;
        return saved;
    }

    static bool CardMatches(O t,string query)=>query=="" || t.S("title").Contains(query,StringComparison.CurrentCultureIgnoreCase) ||
        t.S("phase").Contains(query,StringComparison.CurrentCultureIgnoreCase) || t.S("owner").Contains(query,StringComparison.CurrentCultureIgnoreCase) ||
        t.S("note").Contains(query,StringComparison.CurrentCultureIgnoreCase);

    void EditCard(O? task=null,int lane=0)
    {
        var lanes=State.List("lanes").ToList();
        if(task!=null)lane=lanes.FindIndex(x=>x.S("status")==task.S("lane"));
        var w=Dialog(task==null?"新增卡片":"编辑卡片",510);
        var panel=new StackPanel{Margin=new(22,16,22,18)};
        w.Content=panel;
        panel.Add(Text("任务名称",12.5,Ink,true));
        var title=panel.Add(Input(task.S("title")));title.Margin=new(0,5,0,13);
        var pair=panel.Add(new UniformGrid{Columns=2});
        var people=pair.Add(new StackPanel{Margin=new(0,0,10,0)});
        people.Add(Text("负责人",12.5,Ink,true));
        var owner=people.Add(Input(task.S("owner")));owner.Margin=new(0,5,0,0);
        var states=pair.Add(new StackPanel{Margin=new(5,0,0,0)});
        states.Add(Text("状态",12.5,Ink,true));
        var state=states.Add(Choices(lanes.Select(x=>x.S("title")),lane,double.NaN));
        state.Margin=new(0,5,0,0);
        panel.Add(Text("迭代或阶段",12.5,Ink,true)).Margin=new(0,12,0,5);
        var phase=panel.Add(Input(task.S("phase")));phase.IsEnabled=task.I("parentId")==0;
        panel.Add(Text("备注",12.5,Ink,true)).Margin=new(0,12,0,5);
        var note=panel.Add(Input(task.S("note")));
        note.AcceptsReturn=true;note.Height=64;note.TextWrapping=TextWrapping.Wrap;
        note.VerticalContentAlignment=VerticalAlignment.Top;note.VerticalScrollBarVisibility=ScrollBarVisibility.Auto;
        var row=panel.Add(new DockPanel{LastChildFill=false,Margin=new(0,16,0,0)});
        void SaveCard(){
            if(string.IsNullOrWhiteSpace(title.Text)){title.Focus();return;}
            if(CommitCard(task,lanes[state.SelectedIndex].S("status"),"title",title.Text,"owner",owner.Text,
                          "phase",phase.Text,"note",note.Text))w.DialogResult=true;
        }
        var save=row.Add(Btn(task==null?"添加":"保存",SaveCard,"",1),Dock.Right);
        save.IsEnabled=!string.IsNullOrWhiteSpace(title.Text);
        title.TextChanged+=(_,_)=>save.IsEnabled=!string.IsNullOrWhiteSpace(title.Text);
        row.Add(Btn("取消",()=>w.DialogResult=false,"",3),Dock.Right);
        if(task!=null)row.Add(Btn("删除卡片",()=>{SelectTaskOnly(task.I("id"));Delete();if(!Items.ContainsKey(task.I("id")))w.DialogResult=true;}));
        w.Loaded+=(_,_)=>{title.Focus();title.SelectAll();};
        w.PreviewKeyDown+=(_,e)=>{
            if(e.Key==Key.Escape){w.DialogResult=false;e.Handled=true;}
            if(e.Key==Key.Enter && Keyboard.FocusedElement is TextBox box && box!=note){e.Handled=true;Run(SaveCard);}
        };
        w.ShowDialog();
    }

    // Only the cards in the viewport need controls. Recycle containers as the list scrolls.
    sealed class CardList(Editor doc,int lane) : ListBox
    {
        protected override void PrepareContainerForItemOverride(DependencyObject element,object item)
        {
            base.PrepareContainerForItemOverride(element,item);
            var row=(ListBoxItem)element;
            row.Padding=new(0);row.Margin=new(0,0,0,Design.Layout.Kanban.CardGap);row.BorderThickness=new(0);
            row.HorizontalContentAlignment=HorizontalAlignment.Stretch;
            row.Content=doc.Card((O)item,lane,row);
        }
        protected override void ClearContainerForItemOverride(DependencyObject element,object item)
        {
            ((ListBoxItem)element).Content=null;
            base.ClearContainerForItemOverride(element,item);
        }
    }
    Border Card(O task,int index,ListBoxItem row)
    {
        var lane=State.List("lanes").ElementAt(index);
        int id=task.I("id");
        var box=new Border{Height=Design.Layout.Kanban.CardHeight,Padding=new(13,10,13,9),CornerRadius=new(9),
            BorderThickness=new(1),BorderBrush=Selected==id?Blue:Rule,Background=Paper,Cursor=Cursors.Hand};
        var body=new DockPanel();box.Child=body;
        body.Add(Text(task.S("title"),14,Ink,true),Dock.Top).ToolTip=task.S("title");
        var lower=body.Add(new DockPanel(),Dock.Bottom);
        string action=index==0?"开始":index==1?"完成":"重开";
        var change=lower.Add(Btn(action,()=>CommitCard(task,State.List("lanes").ElementAt(index==1?2:1).S("status")),"",index==0?2:0),Dock.Right);
        change.Height=25;change.ToolTip=action+" · "+task.S("title");
        if(index==1){change.Background=C(0xe4f7f2,0x1e3b37);((StackPanel)change.Child).Children.OfType<TextBlock>().First().Foreground=Done;}
        if(task.I("progress") is >0 and <100)lower.Add(Text(task.I("progress")+"%  ",11.5,Blue),Dock.Right);
        var owner=task.S("owner");
        var initial=Text(owner==""?"○":StringInfo.GetNextTextElement(owner),11,Sub,true);
        initial.HorizontalAlignment=HorizontalAlignment.Center;
        lower.Add(new Border{Background=Stage,CornerRadius=new(11),Width=22,Height=22,Child=initial,Margin=new(0,0,7,0)});
        lower.Add(Text(owner==""?"未指派":owner,11.5,Sub));
        var detail=string.Join("  ·  ",new[]{task.S("phase"),task.S("note")}.Where(s=>s.Length>0));
        bool blocked=task.S("blocked")!="";
        body.Add(Text(blocked?"受阻 · "+task.S("blocked"):detail.Length>0?detail.ReplaceLineEndings(" "):"任务 #"+id,12,blocked?Warn:Sub));
        System.Windows.Automation.AutomationProperties.SetName(box,task.S("title")+" · "+lane.S("title"));
        Point start=default;
        box.MouseLeftButtonDown+=(_,e)=>{
            e.Handled=true;
            row.IsSelected=true;row.Focus();
            start=e.GetPosition(box);box.CaptureMouse();
        };
        box.MouseMove+=(_,e)=>{
            if(!box.IsMouseCaptured||e.LeftButton!=MouseButtonState.Pressed||(start-e.GetPosition(box)).Length<5)return;
            box.ReleaseMouseCapture();draggedCard=task;
            try { DragDrop.DoDragDrop(box,new DataObject("APlus.ProjectCard",id),DragDropEffects.Move); }
            finally { draggedCard=null; }
        };
        box.MouseLeftButtonUp+=(_,e)=>{
            if(!box.IsMouseCaptured)return;
            box.ReleaseMouseCapture();e.Handled=true;
            if(new Rect(box.RenderSize).Contains(e.GetPosition(box)))Run(()=>EditCard(task));
        };
        return box;
    }
    readonly List<CardList> cardLists=[];
    void Kanban(DockPanel bar,DockPanel foot)
    {
        cardLists.Clear();
        var lanes=State.List("lanes").ToList();
        var controls=bar.Add(Row());
        var add=controls.Add(Btn("新增卡片",()=>EditCard(),"\uE710",1));
        controls.Add(Btn("",()=>Undo(),"\uE7A7",0,"撤销   Ctrl+Z")).IsEnabled=undo.Count>0;
        controls.Add(Btn("",()=>Undo(true),"\uE7A6",0,"重做   Ctrl+Y")).IsEnabled=redo.Count>0;
        var finder=controls.Add(new Grid{Margin=new(12,0,0,0)});
        cardSearch=finder.Add(Input(searchCards,Shell.ActualWidth<1080?188:248));
        cardSearch.Height=30;
        var prompt=finder.Add(Text("搜索卡片、负责人或迭代",12,Sub));
        prompt.IsHitTestVisible=false;prompt.Margin=new(10,0,0,0);
        System.Windows.Automation.AutomationProperties.SetName(cardSearch,"搜索卡片");
        var modes=bar.Add(Row(),Dock.Right);
        if(Tasks.Count>0 && Shell.ActualWidth>=970){
            int count=Tasks.Count(t=>t.S("lane")==lanes[2].S("status"));
            var progress=modes.Add(new Border{Width=74,Height=6,Background=Stage,CornerRadius=new(3)});
            progress.Child=new Border{Width=74.0*count/Tasks.Count,Background=Done,CornerRadius=new(3),HorizontalAlignment=HorizontalAlignment.Left};
            modes.Add(Text($"{count}/{Tasks.Count}",11.5,Sub,true)).Margin=new(8,0,16,0);
        }
        modes.Add(Btn("看板",()=>cardSearch.Focus(),"\uE8A9",2));
        modes.Add(Btn("表格",()=>ShowCards(false),"\uE8FD"));
        modes.Add(Btn("甘特图",()=>ShowCards(false,"gantt"),"\uE9D2"));
        bar.Add(new Border());
        status=foot.Add(Text("",11.5,Sub));Status(message);
        CloudStrip();
        var columns=this.Add(new UniformGrid{Rows=1,Columns=lanes.Count,Margin=new(10,9,10,8)});
        var lists=new List<(CardList list,TextBlock count,Border empty,TextBlock noResults)>();
        for(int i=0;i<lanes.Count;i++){
            int index=i;var lane=lanes[index];string key=lane.S("status");
            var color=index==0?Sub:index==1?Blue:Done;
            var panel=new DockPanel();
            var column=columns.Add(new Border{Child=panel,Background=Rail,CornerRadius=new(11),BorderThickness=new(2),
                Margin=new(Design.Layout.Kanban.ColumnGap/2,0,Design.Layout.Kanban.ColumnGap/2,0),Padding=new(9,0,9,6),AllowDrop=true});
            var header=panel.Add(new DockPanel{Height=Design.Layout.Kanban.HeaderHeight,LastChildFill=false},Dock.Top);
            header.Add(Btn("",()=>EditCard(null,index),"\uE710",0,"在「"+lane.S("title")+"」新增卡片"),Dock.Right);
            header.Add(Text(new[]{"○","◐","●"}[i],16,color,true)).Margin=new(4,0,9,0);
            header.Add(Text(lane.S("title"),14,Ink,true));
            var count=Text("",11.5,color,true);
            header.Add(new Border{Height=21,Background=Paper,CornerRadius=new(7),Child=count,Margin=new(10,0,0,0),Padding=new(8,0,8,0)});
            var area=panel.Add(new Grid());
            var list=area.Add(new CardList(this,index){Background=Brushes.Transparent,BorderThickness=new(0),ItemContainerStyle=ListRow});
            cardLists.Add(list);
            System.Windows.Automation.AutomationProperties.SetName(list,lane.S("title"));
            ScrollViewer.SetHorizontalScrollBarVisibility(list,ScrollBarVisibility.Disabled);
            VirtualizingPanel.SetVirtualizationMode(list,VirtualizationMode.Recycling);
            list.SelectionChanged+=(_,e)=>{
                foreach(var previous in e.RemovedItems)
                    if(list.ItemContainerGenerator.ContainerFromItem(previous) is ListBoxItem {Content:Border box})box.BorderBrush=Rule;
                if(list.SelectedItem is not O row)return;
                foreach(var other in cardLists)if(other!=list)other.SelectedIndex=-1;
                SelectTaskOnly(row.I("id"));cardFocus=list;
                if(list.ItemContainerGenerator.ContainerFromItem(row) is ListBoxItem {Content:Border card})card.BorderBrush=Blue;
            };
            list.PreviewKeyDown+=(_,e)=>{
                if(Keyboard.FocusedElement is ActionButton)return;
                if(list.SelectedItem is O row && e.Key is Key.Enter or Key.Space){
                    e.Handled=true;Run(()=>EditCard(row));
                }
            };
            var empty=area.Add(Btn(new[]{"点击这里添加第一个待办","开始时，把待办拖到这里","完成的任务会留在这里"}[index],()=>EditCard(null,index),"\uE710"));
            empty.Height=Design.Layout.Kanban.CardHeight;empty.VerticalAlignment=VerticalAlignment.Top;
            var noResults=area.Add(Text("没有匹配的卡片",12,Sub));
            noResults.HorizontalAlignment=HorizontalAlignment.Center;noResults.VerticalAlignment=VerticalAlignment.Top;noResults.Margin=new(0,32,0,0);
            lists.Add((list,count,empty,noResults));
            column.DragOver+=(_,e)=>{
                if(draggedCard==null)return;
                e.Handled=true;e.Effects=draggedCard.S("lane")==key?DragDropEffects.None:DragDropEffects.Move;
                column.BorderBrush=e.Effects==DragDropEffects.Move?color:Brushes.Transparent;
            };
            column.DragLeave+=(_,_)=>column.BorderBrush=Brushes.Transparent;
            column.Drop+=(_,e)=>{
                column.BorderBrush=Brushes.Transparent;
                if(draggedCard==null)return;
                e.Handled=true;
                if(draggedCard.S("lane")!=key)Run(()=>CommitCard(draggedCard,key));
            };
        }
        void FilterCards(){
            searchCards=cardSearch.Text;
            string q=searchCards.Trim();
            prompt.Visibility=searchCards==""?Visibility.Visible:Visibility.Collapsed;
            var matches=Tasks.Where(t=>CardMatches(t,q)).ToLookup(t=>t.S("lane"));
            if(Task is {} selected && !CardMatches(selected,q))SelectTask(0);
            cardFocus=add;
            for(int i=0;i<lanes.Count;i++){
                var (list,count,empty,noResults)=lists[i];
                var items=matches[lanes[i].S("status")].ToList();
                list.ItemsSource=items;
                count.Text=items.Count.ToString();
                empty.Visibility=items.Count==0&&q==""?Visibility.Visible:Visibility.Collapsed;
                noResults.Visibility=items.Count==0&&q!=""?Visibility.Visible:Visibility.Collapsed;
                if(items.Contains(Task!)){list.SelectedItem=Task;list.ScrollIntoView(Task);}
            }
        }
        cardSearch.TextChanged+=(_,_)=>FilterCards();
        cardSearch.PreviewKeyDown+=(_,e)=>{
            if(e.Key==Key.Escape){cardSearch.Clear();FocusContent();e.Handled=true;}
            if(e.Key==Key.Enter && cardLists.FirstOrDefault(l=>l.HasItems) is {} first){
                first.SelectedIndex=0;first.ScrollIntoView(first.SelectedItem);first.Focus();e.Handled=true;
            }
        };
        FilterCards();
    }
}
