using System.Windows.Automation;

namespace APlus;

sealed partial class Editor
{
    ScrollViewer conditionStrip=null!;
    StackPanel conditionLabels=null!;
    void CardConditions()
    {
        conditionLabels=Row();
        conditionStrip=this.Add(new ScrollViewer{Content=conditionLabels,HorizontalScrollBarVisibility=ScrollBarVisibility.Auto,
            VerticalScrollBarVisibility=ScrollBarVisibility.Disabled,Margin=new(14,0,14,0),MaxHeight=49},Dock.Top);
        conditionStrip.PreviewMouseWheel+=(_,e)=>{
            if(conditionStrip.ScrollableWidth==0)return;
            conditionStrip.ScrollToHorizontalOffset(conditionStrip.HorizontalOffset-e.Delta);e.Handled=true;
        };
    }

    void RefreshConditions()
    {
        conditionLabels.Children.Clear();
        void Chip(string label,Action<FrameworkElement> edit,Action remove){
            var line=Row();
            conditionLabels.Add(new Border{Child=line,CornerRadius=new(6),Background=Light,Margin=new(2,0,3,2)});
            Border? name=null;
            name=line.Add(Btn(label,()=>edit(name!),"",2,"点击修改 · "+label));
            name.Height=26;name.Padding=new(5,0,3,0);name.MaxWidth=210;
            AutomationProperties.SetName(name,"编辑条件 "+label);
            var close=line.Add(Btn("",remove,"\uE711",2,"移除条件 "+label));
            close.Height=25;close.Padding=new(2,0,2,0);
        }
        string text=cardQuery.S("text").Trim();
        if(scheduleScope!=null)
            Chip($"表格范围 {scheduleScope.Count} 项",_=>SwitchView(ScheduleView),()=>{ClearScheduleScope();Chrome();FocusContent();});
        if(text!="")Chip("搜索 "+text,_=>{cardSearch!.Focus();cardSearch.SelectAll();},()=>cardSearch!.Clear());
        foreach(string part in new[]{"filters","rules","sort"}){
            var values=cardQuery.Arr(part);
            for(int i=0;i<values.Count;i++){
                int index=i;
                string caption;
                if(part=="filters")caption=quickFilters.First(item=>item.key==values[index]!.ToString()).title;
                else{
                    var entry=values[i]!.AsObject();
                    string key=entry.S("key");
                    if(part=="sort")caption=CardLabel(key)+(entry.B("descending")?" ↓":" ↑");
                    else {
                        string op=entry.S("op","eq"),value=entry.S("value");
                        string name=op switch{
                            "eq"=>"是","no"=>"不是","has"=>"含","blank"=>"为空","filled"=>"不为空",
                            "lt"=>key=="priority"?"低于":key=="due"?"早于":"小于",
                            "gt"=>key=="priority"?"高于":key=="due"?"晚于":"大于",
                            "today"=>"今天","soon"=>"未来 7 天","late"=>"已逾期",_=>op
                        };
                        if(key=="status")value=Plan.Obj("fields").List("business").FirstOrDefault(c=>c.S("id")==value).S("name",
                            Plan.Obj("fields").Obj("statesByName").S(value,value));
                        else if(Custom(key) is {} field)value=field.List("options").FirstOrDefault(c=>c.S("id")==value).S("name",value);
                        caption=(index>0&&cardQuery.B("any")?"或 ":"")+CardLabel(key)+" "+name+(value!=""?" "+value:"");
                    }
                }
                Chip(caption,anchor=>{
                    if(part=="sort")OpenCardSort(anchor,index);
                    else OpenCardFilters(anchor,part=="rules"?index:-1);
                },()=>{values.RemoveAt(index);Chrome();FocusContent();});
            }
        }
        if(cardQuery.Arr("order").Count>0&&cardQuery.Arr("sort").Count==0)
            Chip("手动排序",OpenCardSort,()=>{cardQuery.Remove("order");Chrome();FocusContent();});
        conditionStrip.Visibility=conditionLabels.Children.Count>0?Visibility.Visible:Visibility.Collapsed;
    }
}
