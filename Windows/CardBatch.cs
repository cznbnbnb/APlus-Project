using System.Windows.Automation;

namespace APlus;

sealed partial class Editor
{
    void SelectCards(bool all)
    {
        manualStackIDs.Clear();
        foreach(var list in cardLists)list.SelectedIndex=-1;
        int[] targets=all?CardTargets():[];
        SelectedIDs=targets.ToHashSet();
        Selected=rangeAnchor=targets.FirstOrDefault();
        Status();RefreshCardSelection();
    }
    void CardMore(FrameworkElement anchor)
    {
        var host=OpenCardPanel(anchor,"更多",266);
        var ids=CardTargets();
        var chosen=ids.Where(SelectedIDs.Contains).ToArray();
        Border Item(string label,Action run,string icon)=>host.Add(Btn(label,()=>{CloseCardPanel(false);run();},icon));
        if(ids.Length>0){
            Item("全选当前 "+ids.Length+" 项",()=>SelectCards(true),"\uE8B3");
            Item("复制当前任务清单",()=>{
                var lines=ids.Select(id=>{
                    var task=Items[id];
                    return string.Join("\t",new[]{id.ToString(),task.S("title"),task.S("owner"),Raw(task,"status"),task.S("priority"),task.S("due")}
                        .Select(x=>x.Replace('\t',' ').ReplaceLineEndings(" ")));
                });
                Clipboard.SetText(string.Join("\r\n",lines.Prepend("编号\t任务\t负责人\t状态\t优先级\t交期")));
                Status($"已复制当前视图的 {ids.Length} 项，含负责人。");
            },"\uE8C8");
        }
        if(chosen.Length>0){
            Item($"批量修改 {chosen.Length} 项",()=>BatchCards(anchor,chosen),"\uE70F");
            Item("复制任务组",CopyGroup,"\uE8C8");
            Item("取消选中",()=>SelectCards(false),"\uE711");
        }
        Item("批量粘贴",()=>PasteCards(Clipboard.GetDataObject(),anchor),"\uE77F");
        Item("批量添加任务",()=>CaptureTitles(anchor),"\uE8FD");
        Item("新增并填写详情",()=>EditCard(),"\uE710");
        SmallHint(host,"按住 Ctrl 或 Shift 点选多张卡片。");
        ShowCardPanel((FrameworkElement)host.Children[1]);
    }
    void CaptureTitles(FrameworkElement anchor)
    {
        var host=OpenCardPanel(anchor,"批量添加任务",344);
        var box=host.Add(Input());
        box.AcceptsReturn=true;box.TextWrapping=TextWrapping.Wrap;box.Height=128;
        box.VerticalContentAlignment=VerticalAlignment.Top;box.VerticalScrollBarVisibility=ScrollBarVisibility.Auto;
        AutomationProperties.SetName(box,"批量任务标题");
        var hint=SmallHint(host,"每行一个任务，Ctrl+Enter 添加，Ctrl+Z 一次撤销整批。");
        void Save(){
            var titles=box.Text.Split(['\r','\n'],StringSplitOptions.RemoveEmptyEntries|StringSplitOptions.TrimEntries);
            if(titles.Length==0){hint.Text="请至少填一个任务名称。";box.Focus();return;}
            var edits=titles.Select(title=>Edit("add",null,"title",title)).ToList();
            if(Tasks.Count==0&&Title=="未命名项目")
                edits.Insert(0,Edit("project",null,"name",string.Concat(titles[0].EnumerateRunes().Take(90))));
            if(!Change($"批量添加 {titles.Length} 项",edits.ToArray()))return;
            Status($"已添加 {titles.Length} 项"+(CardsFiltered?"，当前筛选仍然生效。":"。")+"Ctrl+Z 可撤销。");
            FocusContent();
        }
        host.Add(Btn("添加任务",Save,"",1)).HorizontalAlignment=HorizontalAlignment.Right;
        ProtectCardEdit(()=>!string.IsNullOrWhiteSpace(box.Text),Save);
        CardEnter(box,Save);ShowCardPanel(box);
    }
    void BatchCards(FrameworkElement anchor,int[] ids)
    {
        var host=OpenCardPanel(anchor,$"批量修改 {ids.Length} 项",310);
        string[] keys=["status","owner","priority","due","phase"];
        var field=host.Add(Choices(keys.Select(k=>k=="owner"?"添加负责人":CardLabel(k)),0,double.NaN));
        field.Margin=new(0,0,0,8);
        var content=host.Add(new StackPanel());
        var hint=SmallHint(host,"");
        Func<string> read=null!;
        void SetField(){
            content.Children.Clear();hint.Foreground=Sub;
            var key=keys[field.SelectedIndex];
            if(key is "status" or "priority"){
                var rows=CardRequest("cardColumns",new O{["group"]=key}).List("columns").Where(c=>c.B("enabled")).ToList();
                var menu=content.Add(Choices(rows.Select(c=>c.S("title")),0,double.NaN));
                read=()=>rows[menu.SelectedIndex].S("key");
                hint.Text=key=="status"?"改为完成时会清除受阻原因。":"只改优先级，保留当前状态。";
            }else if(key=="due"){
                var date=content.Add(new DatePicker{SelectedDate=DateTime.Today,FirstDayOfWeek=DayOfWeek.Monday});
                content.Add(Btn("清除交期",()=>date.SelectedDate=null));
                read=()=>date.SelectedDate?.Iso()??"";
                hint.Text="仅修改目标交期，排期保持不变。";
            }else{
                var text=content.Add(Input());
                AutomationProperties.SetName(text,key=="owner"?"添加负责人":CardLabel(key));
                read=()=>text.Text.Trim();
                hint.Text=key=="owner"?"保留原来的负责人，多人用顿号分隔。":"留空清除。修改整组时，请选齐该组下的全部任务卡片。";
            }
        }
        SetField();field.SelectionChanged+=(_,_)=>SetField();
        void Save(){
            string key=keys[field.SelectedIndex],value=read();
            string[] people=key=="owner"?Parts(value):[];
            hint.Foreground=Risk;
            if(key=="owner"&&people.Length==0){hint.Text="请填写至少一位负责人。";return;}
            var targets=ids;
            if(key=="phase"){
                var selected=ids.ToHashSet();
                var roots=new HashSet<int>();var missing=new HashSet<int>();
                int root=0;
                foreach(var row in Tasks){
                    int id=row.I("id");
                    if(row.I("parentId")==0)root=id;
                    if(row["phaseSummary"]==null)(selected.Contains(id)?roots:missing).Add(root);
                }
                if(roots.Overlaps(missing)){hint.Text="该组还有未选中的任务，请选齐全部任务卡片后再试。";return;}
                targets=roots.ToArray();
            }
            var edits=new List<O>();int reopen=0;
            foreach(int id in targets){
                var task=Items[id];
                string next=key=="owner"?string.Join("、",Parts(task.S("owner")).Union(people)):value;
                if(task.S(key=="status"?"cardStatus":key)==next)continue;
                var edit=Edit("update",id,key,next);
                if(key=="status"&&task.S("lane")=="已完成"){
                    if(next is not ("未开始" or "进行中")){hint.Text="请先重开已完成的任务，再设置业务状态。";return;}
                    if(task.S("actual")!=""){edit.Obj("fields")["actual"]="auto";reopen++;}
                }
                edits.Add(edit);
            }
            if(edits.Count==0){CloseCardPanel();Status("所选卡片已经是这个值。");return;}
            if(reopen>0&&!Confirm($"重开将清除 {reopen} 项任务的实际完工日。继续吗？"))return;
            if(Change("批量修改"+CardLabel(key),edits.ToArray())){
                Status($"已批量修改{CardLabel(key)}，按 Ctrl+Z 可撤销。");FocusContent();
            }
        }
        host.Add(Btn($"应用到 {ids.Length} 项",Save,"",1)).HorizontalAlignment=HorizontalAlignment.Right;
        ShowCardPanel(field);
    }
}
