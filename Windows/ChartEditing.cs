namespace APlus;
sealed partial class Board
{
    internal string LinkText((int From,int To,string Type) l){
        var link=originals[l.To].List("links").FirstOrDefault(x=>x.I("id")==l.From&&x.S("type","FS")==l.Type);
        return $"{doc.Items[l.From].S("title")} → {doc.Items[l.To].S("title")} · {l.Type} {link.I("lag"):+0;-0;0} 工作日";
    }
    internal string? LinkHint=>chosenLink is {} l? "Enter 编辑 · Delete 解除    "+LinkText(l):null;
    internal void PickLink((int From,int To,string Type) link){
        doc.SelectTask(0);chosenLink=link;dateMark=null;InvalidateVisual();doc.Status();
    }
    internal bool DeleteLink(){
        if(chosenLink is not {} link)return false;
        if(doc.ReadOnlyMode)return true;
        ClearPick();
        if(!edges.Contains(link))return true;
        var plan=doc.Plan.Copy();
        var links=plan.List("tasks").Single(t=>t.I("id")==link.To).Arr("links");
        var item=links.OfType<O>().FirstOrDefault(l=>l.I("id")==link.From&&l.S("type","FS")==link.Type);
        if(item!=null){links.Remove(item);doc.ReplacePlan(plan,"解除依赖");}
        return true;
    }
    static double Handle(Rect b,bool finish)=>b.Left+b.Width/2+(finish?1:-1)*Math.Max(9,b.Width/2);
    static double Dot(Rect b,bool finish)=>Handle(b,finish)+(finish?11:-11);
    string Part(int id,Point p){
        if(p.X<split||p.Y<hh||p.Y>=BottomEdge||!bars.TryGetValue(id,out var b))return "";
        double dy=p.Y-b.Top-b.Height/2;
        if(Math.Abs(dy)>rh/2)return "";
        bool right=p.X>b.Left+b.Width/2;
        if(Math.Abs(p.X-Dot(b,right))<=5&&Math.Abs(dy)<=5)return "connect";
        if(doc.Items[id].I("duration")!=0){
            if(CanAdjustProgress(id) && Math.Abs(p.X-(b.Left+b.Width*doc.Items[id].I("progress")/100))<5 && Math.Abs(p.Y-b.Bottom-1)<3.5)return "percent";
            if(Math.Abs(p.X-Handle(b,right))<=4&&Math.Abs(dy)<=b.Height/2+2)return right?"resize":"start";
        }
        return Math.Abs(p.X-b.Left-b.Width/2)<=Math.Max(5,b.Width/2)&&Math.Abs(dy)<=b.Height/2+1?"move":"";
    }
    static Point Port(Rect bar,bool right)=>new(Dot(bar,right),bar.Top+bar.Height/2);
    bool CanAdjustProgress(int id)=>doc.Items[id].I("duration")>0 && doc.Items[id]["actual"]==null;

    // Keep hit testing on the original geometry, independent of the rendered preview.
    (int id,string type)? Target(Point p){
        int id=RowUnder(p);
        if(id<=0||id==anchorId||p.X<split+4||p.X>=W-15||p.Y<hh||p.Y>=BottomEdge||!bars.TryGetValue(id,out var b))return null;
        bool right=p.X>b.Left+b.Width/2;
        if(Part(id,p)=="" && !(p.X>=Math.Min(Dot(b,false),b.Left)-4 && p.X<=Math.Max(Dot(b,true),b.Right)+4 &&
            Math.Abs(p.Y-b.Top-b.Height/2)<=b.Height/2+3))return null;
        bool finish=gesture?.FixedFinish ?? origin.X>bars[anchorId].Left+bars[anchorId].Width/2;
        string fixedEnd=finish?"F":"S",freeEnd=right?"F":"S";
        return(id,gesture?.Reverse==true?freeEnd+fixedEnd:fixedEnd+freeEnd);
    }
    string hotPart="";
    Entry? hotPhase;
    bool hotRight;
    void Grips(int id,Rect b){
        if(printing||doc.ReadOnlyMode)return;
        bool active=Dragging && id==anchorId;
        bool linking=Dragging && drag=="connect";
        bool target=linking && gesture!.TargetId==id;
        if(linking ? !active&&!target&&RowUnder(cursor)!=id : id!=doc.Selected&&id!=hover&&!active)return;
        var accent=Dragging && (active||target) && gesture!.Error!=""?Risk:Blue;
        foreach(bool right in new[]{false,true}){
            string part=right?"resize":"start";
            if(!linking && drag!="percent" && doc.Items[id].I("duration")>0){
                bool lit=gesture!=null && id==anchorId ? drag==part : id==hover && hotPart==part;
                double width=lit?5:3;
                g.DrawRoundedRectangle(lit?accent:Paper,new Pen(accent,1.25),
                    new(Handle(b,right)-width/2,b.Top-1,width,b.Height+2),1.6,1.6);
            }
            if(Dragging&&!linking)continue;
            bool picked=linking ? active && right==gesture!.FixedFinish ||
                target && right==(gesture!.Type[gesture.Reverse?0:1]=='F') : id==hover && hotPart=="connect" && hotRight==right;
            double radius=picked?5:3.7;
            g.DrawEllipse(picked?accent:Paper,new Pen(picked?Paper:accent,1.5),Port(b,right),radius,radius);
        }
        if(!linking && CanAdjustProgress(id) && (!Dragging || drag=="percent")){
            var at=new Point(b.Left+b.Width*DisplayTask(id).I("progress")/100,b.Bottom+1);
            double radius=active || id==hover&&hotPart=="percent"?5:3.6;
            g.DrawEllipse(accent,new Pen(Paper,1.3),at,radius,radius);
        }
    }
    internal O DateEdit(int id,string part,int delta){
        var t=doc.Items[id];bool start=part=="start";
        var date=t.Day(part=="resize"?"end":"start").AddDays(delta).Iso();
        if(part=="resize"){
            var edit=Edit("update",id,"end",date);edit["holdStart"]=t.S("start");return edit;
        }
        if(start&&t.I("duration")>0){
            var edit=Edit("update",id,"start",date,"end",t.S("end"));edit["holdEnd"]=t.S("end");return edit;
        }
        return Edit("update",id,"start",date);
    }
    int Delta(Point p)=>(int)Math.Round((p.X-origin.X)/dayWidth);
    internal bool NearToday=true;
    internal static (int level,string text) Near(O t,DateTime today){
        if(t["start"]==null||t["end"]==null||t.I("progress")==100)return default;
        int start=(t.Day("start")-today.Date).Days,end=(t.Day("end")-today.Date).Days;
        int distance=Math.Max(0,Math.Max(start,-end));
        if(distance>3)return default;
        return(4-distance,start>0?(start==1?"明天开始":$"{start} 天后开始"):end<0?(end==-1?"昨天结束，尚未完成":$"{-end} 天前结束，尚未完成"):end==0?"今天截止":start==0?"今天开始":"今天进行中");
    }
    void HoverHint(int id,Point p){
        var part=Part(id,p);var links=p.X>=split&&p.Y>=hh?Relations(p):[];
        int index=Hit(p);
        var phase=p.Y>=hh&&index>=0&&index<rows.Count&&rows[index].IsPhase?rows[index]:null;
        if(OnPhaseBar(index,p))part="phase";
        bool handle=!doc.ReadOnlyMode && Pane==null && id>0 && Field(p)=="id" && p.X<18*Zoom;
        string tip=part switch{
            "start"=>"左柄调整开始，固定结束 · 双击选日期","resize"=>"右柄调整结束，固定开始 · 双击选日期",
            "percent"=>"下沿圆点调整完成度","connect"=>"拖至另一条任务条的起点或终点建立依赖",
            _=>""
        };
        if(part==""&&links.Count>0)tip=LinkText(links[0])+(links.Count>1?$" · 重叠 {links.Count} 条，点击选择":" · 拖动改接，双击编辑，Delete 解除");
        if(phase!=null && tip==""){
            string dates=phase.End<phase.Start?"待排":$"{phase.Start:yyyy/MM/dd} – {phase.End:yyyy/MM/dd} · {phase.Days} 工作日";
            tip=$"{phase.Title} · {phase.Count} 项任务 · {phase.Progress}%\n{dates}";
            if(!doc.ReadOnlyMode){
                if(part=="phase")tip+="\n拖动起点或中部，整体平移（包括已折叠和隐藏的子任务） · Esc 取消";
                else if(Pane==null)tip+="\n点小三角或时间轴空白折叠或展开 · 右键解散此级阶段";
            }
        }else if(tip==""&&doc.Items.TryGetValue(id,out var t)){
            var cell=Field(p);
            string mark=t.I("duration")==0?"里程碑 · 零工期，表示一个节点":part=="move"?"拖动中部平移，保留工期":"";
            if(t.B("critical"))mark+="  关键路径 · 延迟可能影响交付";
            tip=$"{t.S("title")}   {t.S("owner")}   {Value(t,"progress")}   {(NearToday?Near(t,DateTime.Today).text:"")}\n{t.S("start")} – {t.S("end")}  {mark}\n"+(cell is "title" or ""?t.S("note"):Value(t,cell));
        }
        if(handle)tip=CanReorder?"← 升一级，移出当前阶段    → 降一级，移入上一项\n上下拖动调整顺序 · Esc 取消":FilterHint;
        else if(phase==null && doc.Items.TryGetValue(id,out var row) && Editor.ProgressAdvisory(row) is {Length:>0} advisory)tip+="\n"+advisory;
        if(crumbs.Any(c=>c.bounds.Contains(p)))tip=fullPath+" · 点击定位";
        bool right=bars.TryGetValue(id,out var b) && p.X>b.Left+b.Width/2;
        if(hover!=id||part!=hotPart||right!=hotRight||phase!=hotPhase){
            hover=id;hotPart=part;hotRight=right;hotPhase=phase;InvalidateVisual();
        }
        if(handle)Cursor=CanReorder?Cursors.SizeAll:Cursors.No;
        else if(part!="")Cursor=part switch{"resize" or "start"=>Cursors.SizeWE,"connect"=>Cursors.Cross,"move" or "phase"=>Cursors.SizeAll,_=>Cursors.Hand};
        if((ToolTip as ToolTip)?.Content is TextBlock old&&old.Text==tip.Trim())return;
        if(ToolTip is ToolTip prior)prior.IsOpen=false;
        ToolTip=tip==""?null:new ToolTip{Content=new TextBlock{Text=tip.Trim(),Foreground=Ink,TextWrapping=TextWrapping.Wrap,MaxWidth=380,MaxHeight=220},IsHitTestVisible=false,Background=Head,BorderBrush=Split,Padding=new(9),FontFamily=Face};
    }
}
sealed partial class Editor
{
    internal void ReplacePlan(O plan,string summary)=>Record(Execute(new O{["plan"]=plan},summary),summary);
    internal O PreviewEdits(params O[] edits)=>Execute(new O{["edits"]=new A(edits.Select(a=>(JsonNode)a.Copy()).ToArray())},"",false);
}
