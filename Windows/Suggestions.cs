using Microsoft.Win32;
namespace APlus;

sealed partial class Editor
{
    O? previousScope;
    internal O? RequestScope(bool copying,Action<string>? copy=null)
    {
        if(!Commit()||ReadOnlyMode)return null;
        if(SelectedIDs.Count==0){Alert("请先选择允许 AI 修改的任务。");return null;}
        if(SelectedIDs.Any(id=>Items[id]["phaseSummary"]!=null)){Status("阶段只显示汇总，请选中允许 AI 修改的子任务。");return null;}
        var prior=previousScope!=null&&SelectedIDs.SetEquals(Ids(previousScope.Arr("ids")))?previousScope:null;
        var w=Dialog(copying?"复制选区给 AI":"核对 AI 建议的范围",635);
        var form=new StackPanel{Margin=new(20)};w.Content=form;
        var description=string.Join("、",Tasks.Where(t=>SelectedIDs.Contains(t.I("id"))).Select(t=>t.S("title")));
        form.Add(Text($"已选 {SelectedIDs.Count} 项    ·    {description}",14,Ink,true)).ToolTip=description;
        var selected=Input(string.Join(",",SelectedIDs.Order()),374);Labeled(form,"任务固定 ID",selected);
        form.Add(Text("允许直接修改的字段",13,Sub)).Margin=new(0,12,0,7);
        var grid=form.Add(new System.Windows.Controls.Primitives.UniformGrid{Columns=3});
        string[] keys=["title","phase","owner","duration","start","pred","progress","actual","remaining","asof","note","priority","due","blocked"];
        var columns=keys.Select(k=>grid.Add(new CheckBox{
            Content=k switch{"start"=>"最早开始日","asof"=>"统计日","priority" or "due" or "blocked"=>CardLabel(k),_=>LabelFor(k)},Foreground=Ink,
            Tag=k,Margin=new(4,8,0,8),IsChecked=prior==null?k=="duration":prior.Arr("columns").Any(x=>x!.ToString()==k)
        })).ToArray();
        if(SelectedIDs.Any(id=>Items[id].S("blocked")!=""))form.Add(Text("选区有受阻任务。让 AI 将其进度改为 100% 时，请一并勾选「受阻原因」。",12,Warn));
        var insert=form.Add(new CheckBox{Content="允许在授权行旁或下方插入任务（需授权任务名称）",Foreground=Ink,Margin=new(4,12,0,12),IsChecked=prior.B("insert")});
        form.Add(Text(copying?"仅复制选区、必要的上级、前置和日历，不包含备注，不联网。":"只处理已授权的直接修改，联动变化会单独列出。",12,Sub));
        var buttons=form.Add(Row());buttons.Margin=new(0,15,0,0);buttons.HorizontalAlignment=HorizontalAlignment.Right;
        buttons.Add(Btn("取消",w.Close));
        O? answer=null;
        buttons.Add(Btn(copying?"复制上下文":"预览建议",()=>{
            var ids=Parts(selected.Text).Select(s=>int.TryParse(s.TrimStart('#'),out int id)?id:0).Distinct().ToArray();
            if(ids.Any(id=>Items.GetValueOrDefault(id)?["phaseSummary"]!=null)){Alert("阶段只显示汇总，请填写允许 AI 修改的子任务编号。");return;}
            if(ShowingKanban&&ids.Any(id=>!SelectedIDs.Contains(id)||!cardVisible.Contains(id))){Alert("请只填写已选且在当前视图可见的任务编号。");return;}
            var fields=columns.Where(b=>b.IsChecked==true).Select(b=>(string)b.Tag).ToArray();
            var scope=new O{["ids"]=JsonSerializer.SerializeToNode(ids),["columns"]=JsonSerializer.SerializeToNode(fields),["insert"]=insert.IsChecked==true};
            var context=Transform("aiContext",scope.Copy()).Obj("context");
            if(copying)(copy??Clipboard.SetText)(Pretty(context));
            answer=previousScope=scope;w.DialogResult=true;
        },"",1));
        return w.ShowDialog()==true?answer:null;
    }
    void CopyContext(){if(RequestScope(true)!=null)Status("已复制 AI 上下文和授权范围");}
    void Review()=>ReadSuggestion(false);
    void ReadSuggestion(bool clipboard)
    {
        if(RequestScope(false) is not {} scope)return;
        string json;
        if(clipboard)json=Clipboard.GetText();
        else {
            var f=new OpenFileDialog{Filter="AI 修改建议|*.json;*.txt"};
            if(f.ShowDialog()!=true)return;
            json=File.ReadAllText(f.FileName);
        }
        if(string.IsNullOrWhiteSpace(json))throw new InvalidDataException("请先复制 JSON 格式的修改建议。");
        ReviewGroups(scope,json);
    }
    internal void ReviewGroups(O scope,string json)
    {
        var source=State;var revision=Revision;
        var request=scope.Copy();request["json"]=json;
        O Evaluate(int[]? groups=null){
            var req=request.Copy();
            if(groups!=null)req["groups"]=JsonSerializer.SerializeToNode(groups);
            return Transform("aiPreview",req);
        }
        var initial=Evaluate();
        var w=PanelWindow("在原表预览 AI 修改建议",1180,748,out var body);
        var header=body.Add(Text("",14,Ink,true),Dock.Top);header.Margin=new(2,0,0,8);
        var tools=new WrapPanel();
        body.Add(new ScrollViewer{Content=tools,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,MaxHeight=115},Dock.Top);
        var only=tools.Add(new CheckBox{Content="只看变化",Foreground=Ink,Margin=new(3,6,15,8),IsChecked=true});
        var groups=initial.List("groups").Select(g=>tools.Add(new CheckBox{
            Content=$"{g.S("name")} · {g.I("operations")} 项",Tag=g.I("index"),Foreground=Ink,IsChecked=true,Margin=new(3,6,14,8)
        })).ToArray();
        var footer=body.Add(Row(),Dock.Bottom);footer.Margin=new(0,10,0,0);
        footer.Add(Btn("取消",w.Close));O? candidate=null;
        var accept=footer.Add(Btn("应用勾选项",()=>{if(candidate!=null)w.DialogResult=true;},"",1));
        footer.Add(Text("    蓝色标记变更单元格，选中下方明细可定位任务。",12,Sub));
        var details=body.Add(Table(),Dock.Bottom);details.Height=Math.Min(200,w.Height*.29);
        var host=body.Add(new Border{Margin=new(0,0,0,10),BorderBrush=Rule,BorderThickness=new(1)});
        Editor? view=null;
        void Filter(){
            if(view==null||candidate==null)return;
            view.ReportIds=only.IsChecked==true?candidate.List("changes").Select(x=>x.I("id")).Where(i=>i>0).ToHashSet():null;
            view.Board.Y=0;view.Board.Recalc();
        }
        void Show(O next){
            header.ToolTip=null;
            candidate=next;
            view=new Editor(Shell,next){ReadOnlyMode=true,localLayout=this.localLayout,scheduleMode=this.scheduleMode};
            view.Board.ReviewOriginal=Items;view.Board.Zoom=.9;
            view.Add(view.stage);host.Child=view;Filter();
            var delta=next.Obj("impact");var count=delta.Obj("counts");
            header.Text=$"交付 {delta.S("beforeEnd")}  →  {delta.S("afterEnd")}    ·    直接修改 {count.I("updated")} 项    联动 {count.I("linked")} 项    新增 {count.I("added")} 项";
            var direct=Ids(delta.Arr("updated")).Concat(Ids(delta.Arr("added"))).ToHashSet();
            var rows=next.List("changes").Select(x=>new{类别=x["id"]==null?"项目":direct.Contains(x.I("id"))?"直接修改":"联动",
                编号=x.I("id"),任务=x.S("title"),字段=x.S("field"),修改前=x.S("before"),建议值=x.S("after")}).ToList();
            details.ItemsSource=rows;accept.IsEnabled=rows.Count!=0;
            details.Tag=(Action)(()=>{
                var row=rows.FirstOrDefault(r=>r==details.SelectedItem);
                if(row==null||row.编号==0||view==null)return;
                view.SelectTask(row.编号);view.Board.Ensure(row.编号,"title");
            });
        }
        details.SelectionChanged+=(_,_)=>{if(details.Tag is Action locate)locate();};
        only.Click+=(_,_)=>Filter();
        void Update(){
            var selected=groups.Where(b=>b.IsChecked==true).Select(b=>(int)b.Tag).ToArray();
            candidate=null;accept.IsEnabled=false;details.Tag=null;details.ItemsSource=null;host.Child=null;
            view?.Release();view=null;
            if(selected.Length==0){header.Text="请选择需要应用的建议组";return;}
            try{Show(Evaluate(selected));}catch(Exception ex){header.Text=ex.Message;header.ToolTip=ex.Message;}
        }
        foreach(var box in groups)box.Click+=(_,_)=>Update();
        try{
            Show(initial);
            if(w.ShowDialog()!=true||candidate==null)return;
            if(source!=State||revision!=Revision||!Trial&&FilePath!=""&&!MatchesDisk())throw new IOException("项目内容已有变化，请重新核对。");
            Adopt(candidate,"应用 AI 修改建议");
            if(!Trial && State!=source && JsonNode.DeepEquals(Plan,candidate["plan"])){
                ReplayKey=new();
                ReplayKey.Record(candidate.List("marks"),Items);
                Chrome();Board.InvalidateVisual();
            }
            if(ShowingKanban){
                lastCardChanges=candidate.List("changes").Select(c=>c.I("id")).Where(Items.ContainsKey).Distinct().ToArray();
                UpdateCardNotice();
            }
        }finally{view?.Release();}
    }
}
