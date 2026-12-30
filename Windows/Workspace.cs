using System.Windows.Controls.Primitives;
using Microsoft.Win32;
namespace APlus;

sealed partial class Editor
{
    static Window PanelWindow(string title,double width,double height,out DockPanel body)
    {
        var w=Dialog(title,Math.Min(width,SystemParameters.WorkArea.Width*.95));
        w.SizeToContent=SizeToContent.Manual;w.ResizeMode=ResizeMode.CanResizeWithGrip;w.Height=Math.Min(height,w.MaxHeight);
        w.MinWidth=Math.Min(380,w.Width);w.MinHeight=Math.Min(270,w.Height);
        body=new DockPanel{Margin=new(15)};w.Content=body;
        w.PreviewKeyDown+=(_,e)=>{if(e.Key==Key.Escape && !e.Handled){w.Close();e.Handled=true;}};
        return w;
    }
    internal static ListBox Results()=>new(){Background=Paper,Foreground=Ink,BorderBrush=Rule,ItemContainerStyle=ListRow,Margin=new(0,8,0,8)};
    Window? finder;
    bool keepFinderView;
    internal void DismissFinder(){if(finder!=null){keepFinderView=true;finder.Close();}}
    // An owned search window may lose activation to its owner before a paste.
    // Do not send keystrokes into the temporarily highlighted task.
    internal bool RouteFinder(Key key,bool ctrl,bool shift)
    {
        if(finder==null||search==null)return false;
        if(key==Key.Escape){finder.Close();return true;}
        if(key is Key.LeftCtrl or Key.RightCtrl or Key.LeftShift or Key.RightShift or Key.LeftAlt or Key.RightAlt)return false;
        if(finder.ShowActivated)finder.Activate();search.Focus();
        if(ctrl&&key==Key.V)search.Paste();
        else if(ctrl&&key==Key.A)search.SelectAll();
        else if(ctrl&&key==Key.C)search.Copy();
        else if(ctrl&&key==Key.X)search.Cut();
        else if(key is Key.Up or Key.Down or Key.Enter)finderStep?.Invoke(key==Key.Up||key==Key.Enter&&shift?-1:1);
        else if(key==Key.Back)System.Windows.Documents.EditingCommands.Backspace.Execute(null,search);
        else if(key==Key.Delete)System.Windows.Documents.EditingCommands.Delete.Execute(null,search);
        else if(!ctrl)return false;
        return true;
    }
    Action<int>? finderStep;
    internal bool FinderText(string value){
        if(finder==null||search==null)return false;
        if(finder.ShowActivated)finder.Activate();search.Focus();int start=search.SelectionStart;
        search.SelectedText=value;search.Select(start+value.Length,0);return true;
    }
    internal void OpenFinder()
    {
        if(finder!=null){finder.Activate();search?.Focus();return;}
        var w=PanelWindow("查找任务",460,450,out var panel);
        w.Owner=Shell;finder=w;
        var work=SystemParameters.WorkArea;
        w.WindowStartupLocation=WindowStartupLocation.Manual;
        w.Left=Math.Clamp(Shell.Left+Shell.ActualWidth-w.Width-16,work.Left,Math.Max(work.Left,work.Right-w.Width));
        w.Top=Math.Clamp(Shell.Top+90,work.Top,Math.Max(work.Top,work.Bottom-w.Height));
        if(!Shell.ShowInTaskbar){w.Left=Shell.Left;w.Top=Shell.Top;w.ShowActivated=false;}
        int focus=Selected,anchor=rangeAnchor;var saved=SelectedIDs.ToHashSet();var col=Col;var q=Query;var filter=Filter;
        var folded=Folded.ToArray();var collapsed=Collapsed.ToArray();bool hide=HideDone,wasOpen=ShowSearch;
        var view=(Board.X,Board.Y,Board.Pan);keepFinderView=false;var restore=CaptureView();
        var box=panel.Add(Input(Query),Dock.Top);search=box;box.ToolTip="任务名、阶段、责任人、备注、行号或 #ID";
        var footer=panel.Add(Row(),Dock.Bottom);
        var hits=footer.Add(Text("",12,Sub));hits.Width=78;
        var only=footer.Add(new CheckBox{Foreground=Ink,Content="只看命中",VerticalAlignment=VerticalAlignment.Center,Margin=new(0,0,12,0)});
        var list=panel.Add(Results());
        void Visit(){
            if(list.SelectedItem is not ListBoxItem {Tag:int id} || !Items.ContainsKey(id))return;
            Folded=folded.ToHashSet();Collapsed=collapsed.ToHashSet();Board.Reveal(id);HideDone=hide;Filter=filter;Query=q;Board.Recalc();
            if(!Board.VisibleIds().Contains(id)||only.IsChecked==true){ReportIds=null;HideDone=false;Filter="";Query=only.IsChecked==true?box.Text:"";hits.ToolTip="临时显示被筛选的结果，可返回原位";}
            Board.Recalc();SelectTask(id,"title");Board.Ensure(id,"title");
            if(Items[id]["start"]!=null)Board.Locate(Items[id].Day("start"));
        }
        void Fill(){
            string needle=box.Text.Trim();list.Items.Clear();
            foreach(var t in Tasks){
                if(needle!="" && !MatchesTask(t,needle))continue;
                var owner=t["phaseSummary"]!=null?"阶段":t.S("owner");
                list.Items.Add(new ListBoxItem{Tag=t.I("id"),Content=$"{t.S("row"),4}    {t.S("title")}     {owner}    {t.S("phase")}    #{t.I("id")}",Padding=new(6,6,6,6)});
            }
            hits.Text=list.Items.Count+" 项"; if(needle!=""&&list.Items.Count>0)list.SelectedIndex=0;
            if(only.IsChecked==true){Query=needle;Board.Recalc();}
        }
        void Go(){if(list.SelectedItem==null)return;Visit();restorePosition=restore;keepFinderView=true;w.Close();}
        list.SelectionChanged+=(_,_)=>Visit();
        list.MouseDoubleClick+=(_,e)=>{if(e.ChangedButton==MouseButton.Left)Go();};
        footer.Add(Btn("返回",w.Close));footer.Add(Btn("定位",Go,"",1));
        only.Click+=(_,_)=>{Query=only.IsChecked==true?box.Text:"";Board.Recalc();Visit();};
        finderStep=delta=>{
            if(list.Items.Count==0)return;
            list.SelectedIndex=list.SelectedIndex==-1?(delta>0?0:list.Items.Count-1):(list.SelectedIndex+delta+list.Items.Count)%list.Items.Count;
            list.ScrollIntoView(list.SelectedItem);
        };
        w.PreviewKeyDown+=(_,e)=>{
            if(e.Key is not (Key.Up or Key.Down or Key.Enter))return;
            finderStep(e.Key==Key.Up||e.Key==Key.Enter&&Keyboard.Modifiers.HasFlag(ModifierKeys.Shift)?-1:1);e.Handled=true;
        };
        w.Closed+=(_,_)=>{
            finder=null;finderStep=null;search=null;
            if(!keepFinderView){
                Query=q;Filter=filter;HideDone=hide;ShowSearch=wasOpen;Folded.Clear();Folded.UnionWith(folded);Collapsed.Clear();Collapsed.UnionWith(collapsed);
                Selected=focus;SelectedIDs=saved;Col=col;rangeAnchor=anchor;(Board.X,Board.Y,Board.Pan)=view;
            }else ShowSearch=Query!="";
            Board.Recalc();Chrome();Board.Focus();Status();
        };
        box.TextChanged+=(_,_)=>Fill();Fill();w.Show();if(w.ShowActivated)w.Activate();box.Focus();box.SelectAll();
    }
    string DeleteSummary()
    {
        var selected=Tasks.Where(t=>SelectedIDs.Contains(t.I("id"))).Select(t=>t.S("title"));
        var affected=Plan.List("tasks").Where(t=>!SelectedIDs.Contains(t.I("id")) &&
            (SelectedIDs.Contains(t.I("parentId"))||t.List("links").Any(l=>SelectedIDs.Contains(l.I("id"))))).Select(t=>t.S("title")).ToList();
        return $"删除所选 {SelectedIDs.Count} 项任务？\n\n"+string.Join("、",selected.Take(15))+(SelectedIDs.Count>15?" 等":"")+
            (affected.Count>0?$"\n\n将解除依赖或提升层级的 {affected.Count} 项任务\n"+string.Join("、",affected.Take(15)):"");
    }
    void PreviewPaste(List<O> ops)
    {
        var preview=Request("preview",new O{["plan"]=Plan.Copy(),["edits"]=new A(ops.Select(o=>(JsonNode)o.Copy()).ToArray())});
        var rows=preview.List("tasks").ToDictionary(t=>t.I("id"));
        var w=PanelWindow("粘贴预览",700,480,out var panel);
        panel.Add(Text($"将更新 {ops.Count} 行    ·    交付 {State.S("end")} → {preview.S("end")}",14,Ink,true),Dock.Top);
        var line=panel.Add(Row(),Dock.Bottom);line.Add(Btn("取消",w.Close));line.Add(Btn("应用",()=>w.DialogResult=true,"",1));
        var list=panel.Add(Results());
        foreach(var op in ops){
            int id=op.I("id");
            if(!Items.TryGetValue(id,out var before)){list.Items.Add("新增   "+string.Join("    ",op.Obj("fields").Select(a=>a.Value)));continue;}
            foreach(var pair in op.Obj("fields"))list.Items.Add($"{before.S("row")}    {before.S("title")}    {LabelFor(pair.Key)}    {Raw(before,pair.Key)}   →   {Raw(rows[id],pair.Key)}");
        }
        if(w.ShowDialog()==true)Adopt(preview,"粘贴单元格");
    }
    internal const string PackageType="APlus.Project.TaskGroup.v1";
    internal O Package(bool template=false,string name="任务组",bool exact=false)
    {
        return Transform("package",new O{["ids"]=JsonSerializer.SerializeToNode(SelectedIDs),["name"]=name,["exact"]=exact,["template"]=template}).Obj("package").Copy();
    }
    internal void Reuse(O package,int before=0,bool template=false)
    {
        if(!Commit()||ReadOnlyMode)return;
        var at=new O();if(before!=0)at["before"]=before.ToString();else if(Selected>0)at["after"]=Selected.ToString();
        var result=Transform("reuse",new O{["package"]=package.Copy(),["at"]=at,["keep"]=!template,["template"]=template});
        if(package.Arr("outside").Count>0&&!Confirm("以下外部依赖不会随任务组复制，继续？\n"+string.Join("\n",package.Arr("outside").Take(15))))return;
        Adopt(result,"插入任务组");
    }
    internal DataObject TaskGroupData()
    {
        var data=new DataObject();
        data.SetData(PackageType,Package().ToJsonString());
        var ids=ShowingKanban?SelectedCardOrder():Tasks.Select(t=>t.I("id")).Where(SelectedIDs.Contains);
        data.SetText(string.Join("\n",ids.Select(id=>Items[id].S("title"))));
        return data;
    }
    void CopyGroup(){
        if(SelectedIDs.Count==0){Status("请先选择要复制的任务。");return;}
        Clipboard.SetDataObject(TaskGroupData(),true);
        Status("已复制任务组，可粘贴到其他项目。");
    }
    internal void ReuseMenu()
    {
        var library=Engine.Send("presets",new O{["kind"]="task"}).Obj("items");
        List<(string,Action)> actions=[("复制任务组",CopyGroup),
            ("保存为任务模板",()=>{
                var name=Ask("任务模板","名称")?.Trim();
                if(string.IsNullOrEmpty(name)||library.ContainsKey(name)&&!Confirm($"替换本机的「{name}」？"))return;
                Engine.Send("presets",new O{["kind"]="task",["name"]=name,["value"]=Package(true,name)});
                Status($"已在本机保存「{name}」");
            })];
        var remove=new List<(string,Action)>();
        foreach(var (name,value) in library.OrderBy(entry=>entry.Key)){
            if(value is not O package)continue;
            actions.Add(("插入 · "+name,()=>Reuse(package,template:true)));
            remove.Add((name,()=>{
                if(Confirm($"移除本机任务模板「{name}」？"))
                    Engine.Send("presets",new O{["kind"]="task",["name"]=name,["remove"]=true});
            }));
        }
        if(remove.Count>0)actions.Add(("移除模板…",()=>Pop(remove.ToArray())));
        Pop(actions.ToArray());
    }
    internal void CopyImage()
    {
        if(SelectedIDs.Count==0||!Commit())return;
        var img=Board.SelectionImage();
        Clipboard.SetImage(img);Status("选区图片已复制");
    }
}

sealed partial class Board
{
    bool printing;
    internal BitmapSource SelectionImage()
    {
        doc.Shell.UpdateLayout();
        var shot=new Board(doc){printing=true,Zoom=Zoom,TimeZoom=TimeZoom,X=X,Pan=Pan};
        shot.Recalc();
        shot.rows.RemoveAll(r=>r.Task==null||!doc.SelectedIDs.Contains(r.Id));
        shot.indexes.Clear();shot.ReindexFrom(0);
        if(shot.rows.Count==0)throw new InvalidOperationException("请先选择要复制的任务。");
        int width=(int)Math.Ceiling(W>0?W:doc.ActualWidth),height=(int)Math.Ceiling(shot.hh+shot.rh*shot.rows.Count);
        if(width<=0||height>16384||(long)width*height>24000000)
            throw new InvalidOperationException("所选图片过大，请分段复制或先缩小显示。");
        shot.Measure(new Size(width,height));shot.Arrange(new Rect(0,0,width,height));shot.UpdateLayout();
        var result=new RenderTargetBitmap(width,height,96,96,PixelFormats.Pbgra32);
        result.Render(shot);result.Freeze();return result;
    }
}
