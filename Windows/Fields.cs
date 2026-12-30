namespace APlus;

sealed partial class Editor
{
    public string LabelFor(string key) => Plan.Obj("fields").Obj("names").S(key, Custom(key)?.S("name") ?? Board.Labels.GetValueOrDefault(key,key));
    public O? Custom(string key) => key.StartsWith("field-") ? Plan.Obj("fields").List("columns").FirstOrDefault(c=>c.S("id")==key) : null;
    internal IEnumerable<string> AllKeys => Board.Labels.Keys.Concat(Plan.Obj("fields").List("columns").Select(f=>f.S("id")));
    internal static O DisplayFields(O task,string key) =>
        key is not ("id" or "title") && task["phaseSummary"] is O summary ? summary : task;
    const string PhaseHint="阶段汇总子任务。拖动汇总条可整体平移，右键可添加子任务或解散阶段。";
    bool PhaseLocked(int id){
        if(Items.GetValueOrDefault(id)?["phaseSummary"]==null)return false;
        Status(PhaseHint);return true;
    }
    internal static string Raw(O task,string key) => key switch {
        "pred"=>task.S("rowPred"), "status"=>task.S("displayStatus",task.S("status")),
        _ when key.StartsWith("field-")=>task.Obj("displayValues").S(key), _=>task.S(key)
    };
    internal O Schema() => Plan["fields"] is O f ? f.Copy() : new O {["names"]=new O(),["statesByName"]=new O(),["business"]=new A(),["columns"]=new A(),["showLate"]=false};
    internal O Transform(string action,O args)
    {
        args["plan"]=Plan.Copy(); return Engine.Send(action,args);
    }
    internal void Adopt(O proposed,string label)
    {
        if(ReadOnlyMode || !Commit())return;
        var state=Execute(new O{["plan"]=proposed.Obj("plan").Copy()},label);
        if(proposed["ids"]!=null)state["ids"]=proposed["ids"]!.DeepClone();
        Record(state,label);
    }
    internal void ApplySchema(O fields,string? show=null)
    {
        if(!Commit()||ReadOnlyMode)return;
        Adopt(Transform("schema",new O{["fields"]=fields,["show"]=show}),"更新项目字段");
    }
    void RenameColumn(string key)
    {
        var name=Ask("修改列名", "列名", LabelFor(key))?.Trim();
        if(string.IsNullOrEmpty(name))return;
        var schema=Schema();
        if(Custom(key)!=null)schema.List("columns").First(c=>c.S("id")==key)["name"]=name;
        else if(Board.Labels[key]==name)schema.Obj("names").Remove(key);
        else schema.Obj("names")[key]=name;
        ApplySchema(schema);
    }
    static string[] Parts(string text)=>text.Split(['，',',','、',';','；','\r','\n'],StringSplitOptions.RemoveEmptyEntries|StringSplitOptions.TrimEntries).Distinct().ToArray();
    void NewColumn()
    {
        int kind=Pick("添加项目列",["文本","单选","多选"],"下一步");
        if(kind<0)return;
        var values=Form("新建列",kind==0?[("名称","")]:[("名称",""),("*选项，每行一项","")],"添加");
        if(values==null)return;
        var schema=Schema(); var id="field-"+Guid.NewGuid().ToString("N");
        var options=new A();
        foreach(var value in Parts(values.ElementAtOrDefault(1)??""))options.Add(Option(value,options.Count));
        schema.Arr("columns").Add(new O{["name"]=values[0].Trim(),["kind"]=new[]{"text","single","multiple"}[kind],["id"]=id,["options"]=options});
        ApplySchema(schema,id);
    }
    static O Option(string name,int n)=>new(){["id"]=Guid.NewGuid().ToString("N"),["name"]=name,["color"]=n%6};
    void EditOptions(string key)
    {
        var schema=Schema(); bool state=key=="status";
        A options=state?schema.Arr("business"):schema.List("columns").First(c=>c.S("id")==key).Arr("options");
        var builtin=state?new[]{"未开始","进行中","已完成"}:Array.Empty<string>();
        var w=Dialog(state?"状态与业务选项":LabelFor(key)+" · 选项",530);
        var panel=new DockPanel{Margin=new(18)};w.Content=panel;
        var buttons=panel.Add(Row(),Dock.Bottom);
        var grid=new StackPanel();panel.Add(new ScrollViewer{Content=grid,MaxHeight=440,VerticalScrollBarVisibility=ScrollBarVisibility.Auto});
        grid.Add(Text("改名保留现有引用。已停用的选项仍保留历史值。",12,Sub));
        List<Action> edits=[];
        foreach(var b in builtin)
        {
            var line=grid.Add(Row());line.Add(Text(b,13,Sub)).Width=110;
            var tb=line.Add(Input(schema.Obj("statesByName").S(b,b),290));
            edits.Add(()=>{if(tb.Text.Trim()==b)schema.Obj("statesByName").Remove(b);else schema.Obj("statesByName")[b]=tb.Text.Trim();});
        }
        void Add(O opt)
        {
            var line=grid.Add(Row());line.Margin=new(0,6,0,4);
            var tb=line.Add(Input(opt.S("name"),205));
            var swatches=new[]{Blue,Done,Warn,Risk,C(0x935bd4),Sub};
            int color=Math.Clamp(opt.I("color"),0,5);
            var circle=line.Add(new Border{Width=16,Height=16,CornerRadius=new(8),Background=swatches[color],Margin=new(10,0,12,0),Cursor=Cursors.Hand,ToolTip="切换颜色"});
            circle.MouseLeftButtonDown+=(_,_)=>circle.Background=swatches[color=(color+1)%swatches.Length];
            var off=line.Add(new CheckBox{Content="停用",IsChecked=opt.B("disabled"),Foreground=Ink,VerticalAlignment=VerticalAlignment.Center});
            line.Add(Btn("移除",()=>{options.Remove(opt);grid.Children.Remove(line);}));
            edits.Add(()=>{opt["name"]=tb.Text.Trim();opt["color"]=color;opt["disabled"]=off.IsChecked==true;});
        }
        foreach(var opt in options.OfType<O>())Add(opt);
        buttons.Add(Btn("＋ 添加选项",()=>{var opt=Option("",options.Count);options.Add(opt);Add(opt);}));
        buttons.Add(Btn("取消",()=>w.DialogResult=false));
        buttons.Add(Btn("应用",()=>{foreach(var edit in edits)edit();ApplySchema(schema.Copy());w.DialogResult=true;},"",1));
        w.ShowDialog();
    }
    void FieldMenu(List<(string,Action)> actions,string key)
    {
        if(key!="")
        {
            actions.Add(("修改列名 · "+LabelFor(key),()=>RenameColumn(key)));
            if(key=="status"||Custom(key)?.S("kind") is "single" or "multiple")actions.Add(("编辑选项",()=>EditOptions(key)));
        }
        actions.Add(("添加自定义列…",NewColumn));
        actions.Add(("设置状态与业务选项",()=>EditOptions("status")));
        bool late=Plan.Obj("fields").B("showLate");
        actions.Add(((late?"✓ ":"")+"显示已延期",()=>{var s=Schema();s["showLate"]=!late;if(late&&Filter=="已延期")Filter="";ApplySchema(s);}));
        actions.Add(((Filter=="已延期"?"✓ ":"")+"只看已延期",()=>{if(!late){var s=Schema();s["showLate"]=true;ApplySchema(s);}Filter=Filter=="已延期"?"":"已延期";Refresh();}));
        actions.Add(("-",()=>{}));
    }
    internal bool ApplySelected(string key,string value,bool skipFirst=false)
    {
        var ids=Board.EditableIds().Where(SelectedIDs.Contains).ToArray();
        if(ids.Length==0 || key=="id")return false;
        var ops=ids.Skip(skipFirst?1:0).Select(id=>Edit("update",id,key,value)).ToArray();
        if(ops.Length==0)return false;
        int active=Selected;
        if(!Change("批量修改"+LabelFor(key),ops))return false;
        SelectedIDs=Board.VisibleIds().Intersect(ids).ToHashSet();
        Selected=SelectedIDs.Contains(active)?active:SelectedIDs.FirstOrDefault();
        Board.InvalidateVisual();Status();return true;
    }
    IEnumerable<(string key,string title)> StatusChoices()
    {
        var schema=Plan.Obj("fields");
        foreach(string key in new[]{"未开始","进行中","已完成","受阻"})
            yield return (key,schema.Obj("statesByName").S(key,key));
        foreach(var option in schema.List("business").Where(o=>!o.B("disabled")))
            yield return (option.S("id"),option.S("name"));
    }
    string FromDisplayedText(string key,string value)=>key=="status"?
        StatusChoices().FirstOrDefault(x=>x.title==value.Trim()).key??value:value;
    void FillDown()
    {
        if(ShowingKanban)return;
        var first=Board.EditableIds().FirstOrDefault(SelectedIDs.Contains);
        if(first!=0 && SelectedIDs.Count>1 && Col!="id")ApplySelected(Col,FromDisplayedText(Col,Raw(Items[first],Col)),true);
    }
    internal void OptionsFor(int id,string field)
    {
        if(ReadOnlyMode||!Items.TryGetValue(id,out var task)||PhaseLocked(id))return;
        if(!SelectedIDs.Contains(id))SelectTask(id,field);
        Selected=id;Col=field;
        string current=Raw(task,field);
        if(field=="status")
        {
            var entries=new List<(string,Action)>();
            foreach(var (key,label) in StatusChoices())
                entries.Add(((label==current?"✓ ":"")+label,()=>ApplySelected(field,key)));
            Pop(entries.ToArray());return;
        }
        bool people=field=="owner";
        var config=Custom(field);
        var choices=people?Tasks.SelectMany(t=>Parts(t.S("owner"))).Distinct().Order().ToArray():
            config.List("options").Where(o=>!o.B("disabled")||Parts(current).Contains(o.S("name"))).Select(o=>o.S("name")).ToArray();
        if(!people&&config.S("kind")=="single")
        {
            var n=Pick(LabelFor(field),choices.Prepend("清除选择")); if(n>=0)ApplySelected(field,n==0?"":choices[n-1]);return;
        }
        var w=Dialog(LabelFor(field)+" · 多选",400); var panel=new DockPanel{Margin=new(16)};w.Content=panel;
        var line=panel.Add(Row(),Dock.Bottom);
        var add=panel.Add(Input(),Dock.Top);add.Visibility=people?Visibility.Visible:Visibility.Collapsed;
        add.ToolTip="新增责任人，多个名字用顿号分隔";
        var stack=new StackPanel();panel.Add(new ScrollViewer{Content=stack,MaxHeight=310,VerticalScrollBarVisibility=ScrollBarVisibility.Auto});
        var checks=Parts(current).Concat(choices).Distinct().Select(s=>stack.Add(new CheckBox{Content=s,Foreground=Ink,IsChecked=Parts(current).Contains(s),Margin=new(4,7,4,7)})).ToList();
        if(people)line.Add(Btn("复制本周待办",()=>{
            var owners=checks.Where(c=>c.IsChecked==true).Select(c=>(string)c.Content).ToArray();
            if(owners.Length==0){Alert("请先勾选责任人。");return;}
            var text=string.Join("\n\n",owners.Select(o=>Transform("analysis",new O{["report"]="week",["owner"]=o}).S("text")));
            Clipboard.SetText(text);Status("已复制本周待办");w.Close();
        }));
        line.Add(Btn("取消",()=>w.DialogResult=false));line.Add(Btn("应用",()=>w.DialogResult=true,"",1));
        if(w.ShowDialog()==true)ApplySelected(field,string.Join("、",checks.Where(c=>c.IsChecked==true).Select(c=>(string)c.Content).Concat(Parts(add.Text)).Distinct()));
    }
}
