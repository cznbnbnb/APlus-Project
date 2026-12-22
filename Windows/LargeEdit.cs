namespace APlus;
sealed partial class Editor
{
    internal Action? AfterSave;
    bool waiting;
    readonly Queue<(string text,Key key,bool shift)> queuedKeys=new();
    internal bool Waiting=>waiting;
    void RecoverPending(string first,string tail=""){
        var pendingText=string.Join("\n",queuedKeys.Select(k=>k.text).Prepend(first).Append(tail).Where(t=>t!=""));
        queuedKeys.Clear();AfterSave=null;
        if(pendingText=="")return;
        Atomic(Recovery+".pending.txt",pendingText);
        Info("后续输入尚未提交，已保留副本",pendingText);
    }
    // One in-flight disk revision per document. Later keystrokes stay in a real
    // TextBox so composition is still handled by the IME while Swift is running.
    async System.Threading.Tasks.Task SaveLarge(TextBox box,Key key,bool keep,bool shift){
        string text=box.Text;
        while(true){
            string label=insertWhere==""?"修改"+LabelFor(editField):"新增任务";
            var edit=insertWhere==""?Edit("update",editId,editField,text):Edit("add",null,"title",text);
            if(insertWhere!=""){
                edit["quick"]=true;
                if(insertWhere!="append")edit.Obj("fields")[insertWhere]=editId.ToString();
            }
            var request=new O{["token"]=State.S("token"),["revision"]=Revision,["file"]=FilePath,
                ["summary"]=label,["textDelta"]=true,["edits"]=new A(edit)};
            waiting=true;Status("处理中 · 正在保存 "+label);box.Clear();

            try{
                var result=await System.Threading.Tasks.Task.Run(()=>{
                    var response=Engine.Send("save",request);
                    if(response["tasks"] is A tasks)foreach(var t in tasks){_=t.I("id");_=t.S("start");}
                    return response;
                });
                if(result.B("expired")||!result.B("ok"))result=Request("save",request);
                Record(result,label);pending=!MatchesDisk();
            }catch(Exception ex){
                var extra=string.Join("\n",queuedKeys.Select(k=>k.text).Append(box.Text).Where(t=>t!=""));
                queuedKeys.Clear();AfterSave=null;waiting=false;box.Text=text;box.SelectAll();
                if(extra!="")Atomic(Recovery+".pending.txt",extra);
                Status("未保存 · "+ex.Message);if(extra!="")Info("后续输入尚未提交，已保留副本",extra);
                return;
            }finally{waiting=false;}
            string tail=box.Text;CancelInput();
            while(true){
                if(keep)StartInsert("after");
                else Board.Navigate(key==Key.Tab?(shift?-1:1):0,key==Key.Tab?0:(shift?-1:1));
                if(queuedKeys.Count==0){
                    if(tail!=""){
                        if(input==null)BeginEdit(Selected,Col,tail);
                        else {input.Text=tail;input.CaretIndex=tail.Length;}
                        if(input==null){RecoverPending(tail);return;}
                    }
                    var deferred=AfterSave;AfterSave=null;
                    if(deferred!=null)_=Dispatcher.BeginInvoke(()=>Run(deferred));
                    return;
                }
                (text,key,shift)=queuedKeys.Dequeue();
                if(string.IsNullOrWhiteSpace(text)){
                    CancelInput();keep=false;continue;
                }
                if(input==null)BeginEdit(Selected,Col,text);else input.Text=text;
                if(input==null){RecoverPending(text,tail);return;}
                keep=insertWhere!=""&&key==Key.Enter;
                if(insertWhere==""&&editField is not ("title" or "owner" or "note" or "duration")){
                    if(!Commit()){RecoverPending(tail);return;}
                    continue;
                }
                box=input;waiting=true;box.Text=tail;waiting=false;
                break;
            }
            if(!Trial)Atomic(Recovery,JsonSerializer.Serialize(new{pid=Environment.ProcessId,file=FilePath,id=editId,field=editField,value=text,insert=insertWhere}));
        }
    }
}
