using System.Windows.Automation;

namespace APlus;

sealed partial class Editor
{
    int[] CardTargets()
    {
        var ids=Ids(cardBoard.Arr("ids"));
        return pair==null&&cardMode=="free"?ids.Where(IsFreeFace).ToArray():ids;
    }
    int[] SelectedCardOrder()=>CardTargets().Where(SelectedIDs.Contains).Distinct().ToArray();

    internal void PasteCards(IDataObject? data,FrameworkElement? anchor=null)
    {
        if(data?.GetData(PackageType) is string raw){
            manualStackIDs.Clear();
            Reuse(JsonNode.Parse(raw)!.AsObject());
            return;
        }
        PreviewCardPaste(data?.GetData(DataFormats.UnicodeText) as string??"",anchor);
    }

    void PasteIntoCardField(TextBox box,FrameworkElement anchor,string key,O? defaults=null)
    {
        DataObject.AddPastingHandler(box,(_,e)=>{
            if(e.DataObject.GetData(DataFormats.UnicodeText) is not string text ||
                text.TrimEnd('\r','\n').IndexOfAny(['\t','\r','\n'])<0)return;
            e.CancelCommand();
            Run(()=>PreviewCardPaste(text,anchor,key,defaults,defaults==null));
        });
    }

    // Capture IDs in the filtered and sorted view's order once. Column mapping,
    // empty-cell handling, and validation are shared with the Mac application.
    internal void PreviewCardPaste(string text,FrameworkElement? anchor=null,string preferred="title",O? defaults=null,bool update=false)
    {
        if(string.IsNullOrWhiteSpace(text)){Status("请先复制一段表格或多行任务。");return;}
        int[] selected=SelectedCardOrder();
        var mapping=CardRequest("cardPasteMapping",new O{["text"]=text,["preferred"]=preferred});
        var options=mapping.List("options").ToList();
        var names=options.Select(c=>c.S("title")).ToArray();
        var host=OpenCardPanel(anchor??cardAdd,"批量粘贴 · 预览",536);
        var head=host.Add(new DockPanel());
        var mode=head.Add(Choices(["新增任务",$"按顺序更新所选 {selected.Length} 项"],update&&selected.Length>0?1:0,221));
        mode.IsEnabled=selected.Length>0;
        AutomationProperties.SetName(mode,"粘贴方式");
        var header=head.Add(new CheckBox{Foreground=Ink,IsChecked=mapping.B("header"),Content="首行为表头，跳过",Margin=new(8,4,0,4),VerticalAlignment=VerticalAlignment.Center});
        var cols=new StackPanel();
        host.Add(new ScrollViewer{Content=cols,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,MaxHeight=147,Margin=new(0,4,0,5)});
        var sample=mapping.Arr("samples");
        var suggested=mapping.Arr("columns");
        var selectedFields=new List<ComboBox>();
        for(int i=0;i<suggested.Count;i++){
            var line=cols.Add(new DockPanel());
            string value=sample[i]!.ToString().ReplaceLineEndings(" ");
            int index=options.FindIndex(c=>c.S("key")==suggested[i]!.ToString());
            var field=line.Add(Choices(names,index,178),Dock.Right);
            AutomationProperties.SetName(field,$"第 {i+1} 列映射");
            var label=line.Add(Text($"第 {i+1} 列　"+(value.Length==0?"（空）":value),12,Sub));
            label.ToolTip=value;
            selectedFields.Add(field);
        }
        var caption=SmallHint(host,"");
        var preview=host.Add(new ListBox{BorderThickness=new(0),Background=Rail,Foreground=Ink,FontSize=12,MaxHeight=134,MinHeight=35,ItemContainerStyle=ListRow});
        AutomationProperties.SetName(preview,"待粘贴任务");
        var approval=host.Add(new CheckBox{Foreground=Risk,Margin=new(0,7,0,0),Visibility=Visibility.Collapsed});
        var help=SmallHint(host,"空单元格保留原值。只粘贴一行时，会应用到每个选中的任务。");
        var bottom=host.Add(Row());bottom.HorizontalAlignment=HorizontalAlignment.Right;
        bottom.Add(Btn("取消",()=>CloseCardPanel()));
        O[] edits=[];
        void Save(){
            if(edits.Length==0)return;
            var batch=edits.ToList();
            bool adding=mode.SelectedIndex==0;
            if(adding&&Tasks.Count==0&&Title=="未命名项目"){
                string name=edits[0].Obj("fields").S("title").Trim();
                batch.Insert(0,Edit("project",null,"name",string.Concat(name.EnumerateRunes().Take(90))));
            }
            if(!Change(adding?"批量粘贴新增任务":"批量粘贴更新任务",batch.ToArray()))return;
            manualStackIDs.Clear();
            Status($"已应用 {edits.Length} 项修改。Ctrl+Z 一次撤销整批。");FocusContent();
        }
        var apply=bottom.Add(Btn("确认粘贴",Save,"",1));
        void Enable()=>apply.IsEnabled=edits.Length>0&&(approval.Visibility!=Visibility.Visible||approval.IsChecked==true);
        approval.Checked+=(_,_)=>Enable();approval.Unchecked+=(_,_)=>Enable();
        void Preview(){
            edits=[];approval.Visibility=Visibility.Collapsed;approval.IsChecked=false;
            preview.ItemsSource=null;caption.Foreground=Sub;
            bool adding=mode.SelectedIndex==0;
            help.Text=adding?"请核对任务名称和字段。空单元格不覆盖默认值。":"按当前视图锁定的任务编号更新，空单元格不覆盖原值。仅一行时应用到全部所选项。";
            try{
                var command=new O{["text"]=text,["header"]=header.IsChecked==true,["ids"]=adding?new A():JsonSerializer.SerializeToNode(selected),
                    ["columns"]=JsonSerializer.SerializeToNode(selectedFields.Select(field=>options[field.SelectedIndex].S("key"))),
                    ["defaults"]=adding&&defaults!=null?defaults.Copy():new O()};
                var result=CardRequest("cardPaste",command);
                edits=result.List("edits").ToArray();
                caption.Text=result.S("summary");
                preview.ItemsSource=result.List("rows").Select(r=>$"#{r.I("id")}  {r.S("title")}     {r.S("detail")}").ToArray();
                int reopen=result.Arr("reopen").Count;
                if(reopen>0){
                    approval.Content=$"我确认重开 {reopen} 项任务，并清除对应的实际完工日。";
                    approval.Visibility=Visibility.Visible;
                }
            }catch(InvalidOperationException ex){caption.Text=ex.Message;caption.Foreground=Risk;}
            Enable();
        }
        mode.SelectionChanged+=(_,_)=>Preview();header.Click+=(_,_)=>Preview();
        foreach(var field in selectedFields)field.SelectionChanged+=(_,_)=>Preview();
        Preview();ShowCardPanel(mode.IsEnabled?mode:header);
    }
}
