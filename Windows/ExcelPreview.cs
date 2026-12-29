using System.ComponentModel;
using System.Windows.Automation;
using System.Windows.Data;

namespace APlus;

sealed partial class Editor
{
    internal sealed class ExcelRow(int index,O change,string caption,string group) : INotifyPropertyChanged
    {
        internal int Index=>index;
        internal string Cell=>change.S("id")+"."+change.S("field");
        internal bool Conflict=>change.B("conflict");
        internal string Warning=>change.S("warning");
        public string 任务=>"#"+change.S("id")+"  "+change.S("title");
        public string 字段=>caption;
        public string 导出原值=>Show("base");
        public string 本机=>Show("current");
        public string 将写入=>Show("value");
        public string 提示=>Warning!=""?"不可回填 · "+Warning:(Conflict?"冲突  ":"")+group;
        string Show(string key)=>change.S(key) is {Length:>0} value?value:key=="value"?"清空":"（空）";
        public bool 采用 {get;private set;}=!change.B("conflict")&&change.S("warning")=="";
        public event PropertyChangedEventHandler? PropertyChanged;
        internal void Include(bool selected){
            if(Warning!=""||采用==selected)return;
            采用=selected;
            PropertyChanged?.Invoke(this,new(nameof(采用)));
        }
    }

    internal string[]? ChooseExcelEdits(O preview)
    {
        var cells=preview.List("changes").ToArray();
        var links=new Dictionary<int,(int number,int[] members)>();
        int number=0;
        foreach(var list in preview.Arr("linked").OfType<A>()){
            int[] members=Ids(list);
            number++;
            foreach(int i in members)links[i]=(number,members);
        }
        var rows=cells.Select((cell,i)=>{
            string key=cell.S("field");
            string label=key switch {
                "start" when cell.B("derived")=>"倒推开始日","due"=>"目标交期","status"=>"状态",
                "blocked"=>"受阻原因","asof"=>"统计日","earliest"=>"最早开始日","actual"=>"实际完工日",
                "remaining"=>"剩余工期",_=>LabelFor(key)
            };
            string note=links.TryGetValue(i,out var link)?"联动 "+link.number:"";
            if(cell.B("derived"))note+="  自动调整";
            return new ExcelRow(i,cell,label,note);
        }).ToArray();
        var w=PanelWindow("回填 Excel · 核对修改",1060,595,out var body);
        var summary=body.Add(Text("",14,Ink,true),Dock.Top);
        var help=body.Add(Text("单击行或按空格切换。联动项一起回填，有冲突的组默认保留本机值。",12,Sub),Dock.Top);
        help.Margin=new(0,6,0,12);
        if(preview.Arr("skipped").Count>0){
            var skipped=body.Add(Text("跳过 "+preview.Arr("skipped").Count+" 项 · 悬停查看编号",12,Warn),Dock.Top);
            skipped.ToolTip=string.Join("、",preview.Arr("skipped"));
        }
        var footer=body.Add(Row(),Dock.Bottom);footer.Margin=new(0,12,0,0);
        footer.Add(Btn("取消",w.Close));
        var apply=footer.Add(Btn("回填勾选项",()=>w.DialogResult=true,"",1));
        var grid=body.Add(Table());
        AutomationProperties.SetName(grid,"Excel 回填差异");
        grid.AutoGenerateColumns=false;grid.CanUserSortColumns=false;grid.SelectionMode=DataGridSelectionMode.Single;
        grid.Columns.Add(new DataGridCheckBoxColumn{Header="采用",Binding=new Binding("采用"){Mode=BindingMode.OneWay},Width=51});
        foreach(var (name,width) in new[]{("任务",2.0),("字段",1.05),("导出原值",1.4),("本机",1.4),("将写入",1.4),("提示",1.35)})
            grid.Columns.Add(new DataGridTextColumn{Header=name,Binding=new Binding(name),Width=new DataGridLength(width,DataGridLengthUnitType.Star)});
        grid.ItemsSource=rows;
        grid.LoadingRow+=(_,e)=>{
            var r=(ExcelRow)e.Row.Item;
            e.Row.Foreground=r.Conflict?Risk:Ink;
            e.Row.ToolTip=$"{r.任务} · {r.字段}　{r.提示}\n导出时　{r.导出原值}\n本机　{r.本机}\n将写入　{r.将写入}";
        };
        void Count(){
            int selected=rows.Count(r=>r.采用);
            int overwrite=rows.Count(r=>r.Conflict&&r.采用);
            summary.Text=$"准备回填 {selected} / {rows.Length} 格　　有冲突 {rows.Count(r=>r.Conflict)} 格"+(overwrite>0?$"　　将覆盖其中 {overwrite} 格":"");
            summary.Foreground=overwrite>0?Risk:Ink;
            apply.IsEnabled=selected>0;
        }
        void Toggle(ExcelRow row){
            if(row.Warning!=""){
                help.Text="不可回填 · "+row.Warning;help.Foreground=Risk;help.ToolTip=help.Text;return;
            }
            bool value=!row.采用;
            if(links.TryGetValue(row.Index,out var group))foreach(int i in group.members)rows[i].Include(value);
            else row.Include(value);
            Count();
        }
        grid.PreviewMouseLeftButtonDown+=(_,e)=>{
            if(e.ClickCount==1&&ItemsControl.ContainerFromElement(grid,e.OriginalSource as DependencyObject) is DataGridRow {Item:ExcelRow row})Toggle(row);
        };
        grid.PreviewKeyDown+=(_,e)=>{
            if(e.Key==Key.Space&&grid.SelectedItem is ExcelRow row){e.Handled=true;if(!e.IsRepeat)Toggle(row);}
        };
        footer.Add(Btn("仅回填无冲突项",()=>{foreach(var row in rows)row.Include(!row.Conflict);Count();}));
        footer.Add(Btn("取消全选",()=>{foreach(var row in rows)row.Include(false);Count();}));
        Count();
        if(w.ShowDialog()!=true)return null;
        return rows.Where(row=>row.采用).Select(row=>row.Cell).ToArray();
    }
}
