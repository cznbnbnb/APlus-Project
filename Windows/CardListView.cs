using System.Windows.Automation;

namespace APlus;

sealed partial class Editor
{
    static int CompactWidth(string key)=>key switch{
        "status"=>51,"phase"=>97,"priority"=>69,"owner"=>122,"due"=>85,"progress"=>61,"note"=>49,_=>79
    };
    FrameworkElement ListCards(int[] ids)
    {
        var page=new DockPanel();
        var header=new DockPanel();
        page.Add(new Border{Background=Rail,Height=34,Child=header,Padding=new(13,0,13+SystemParameters.VerticalScrollBarWidth,0),CornerRadius=new(6)},Dock.Top);
        void Sort(string key){
            cardQuery["sort"]??=new A();
            var order=cardQuery.Arr("sort");
            var current=order.OfType<O>().FirstOrDefault(s=>s.S("key")==key);
            if(current!=null){
                if(current.B("descending"))order.Remove(current);else current["descending"]=true;
            }else{
                if(!Keyboard.Modifiers.HasFlag(ModifierKeys.Shift))order.Clear();
                order.Add(new O{["key"]=key,["descending"]=false});
            }
            Chrome();FocusContent();
        }
        void Head(string key,Dock side){
            var order=cardQuery.List("sort").ToList();
            int index=order.FindIndex(s=>s.S("key")==key);
            string label=key=="due"?"交期":key=="title"?"任务名称":CardLabel(key);
            var mark=index<0?"":(order[index].B("descending")?" ↓":" ↑")+(order.Count>1?(index+1).ToString():"");
            var button=header.Add(Btn(label+mark,()=>Sort(key),"",index>=0?2:0,"按"+label+"排序。Shift 点击可追加排序条件。"),side);
            if(key!="title")button.Width=CompactWidth(key);
            button.Padding=new(2,0,2,0);button.Margin=new(0);button.Height=27;
            if(key=="title")((StackPanel)button.Child).HorizontalAlignment=HorizontalAlignment.Left;
            AutomationProperties.SetName(button,"排序 · "+CardLabel(key));
        }
        Head("status",Dock.Left);
        var operations=header.Add(Text("操作",12,Sub),Dock.Right);
        operations.Width=CompactWidth("");operations.TextAlignment=TextAlignment.Center;
        foreach(var key in new[]{"note","progress","due","owner","priority","phase"})Head(key,Dock.Right);
        Head("title",Dock.Left);
        if(ids.Length==0)page.Add(EmptyCards());
        else{
            var list=page.Add(CardsList(ids,"",true));
            ScrollViewer.SetVerticalScrollBarVisibility(list,ScrollBarVisibility.Visible);
        }
        return page;
    }

    void EditFocusedCard(string key)
    {
        if(Task is not {} task)return;
        int id=task.I("id");
        var list=cardLists.FirstOrDefault(l=>l.IsKeyboardFocusWithin&&l.Items.Contains(task));
        if(freeScroll?.IsKeyboardFocusWithin!=true)list??=cardLists.FirstOrDefault(l=>l.Items.Contains(task));
        if(HasCardView("free")&&list==null){
            int location=stackRoot.GetValueOrDefault(id,id);
            if(!expandedStacks.Contains(location)&&stackRoot.ContainsKey(id)&&stackFront.GetValueOrDefault(location)!=id){
                stackFront[location]=id;RenderCards();
            }
            if(expandedStacks.Contains(location))location=id;
            if(!freeFaces.ContainsKey(id))RevealFreeCard(location);
        }else if(list==null && HasCardView("board")){
            RenderCards();
            list=cardLists.FirstOrDefault(l=>l.Items.Contains(task));
        }
        list?.ScrollIntoView(task);
        list?.UpdateLayout();
        void Open(){
            if(!ShowingKanban||Selected!=id||EditingCard)return;
            var row=list?.ItemContainerGenerator.ContainerFromItem(task) as ListBoxItem;
            var box=row?.Content as Border??freeFaces.GetValueOrDefault(id);
            var anchor=box==null?null:CardField(box,key);
            QuickCard(task,key,anchor??(FrameworkElement?)box??cardFocus!);
        }
        if(list==null && HasCardView("free")&&!freeFaces.ContainsKey(id))Dispatcher.BeginInvoke(DispatcherPriority.Loaded,Open);
        else Open();
    }
    static ActionButton? CardField(DependencyObject root,string key)
    {
        if(root is ActionButton action)return action.Tag as string==key?action:null;
        for(int i=0;i<VisualTreeHelper.GetChildrenCount(root);i++)
            if(CardField(VisualTreeHelper.GetChild(root,i),key) is {} field)return field;
        return null;
    }
}
