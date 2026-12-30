"""Integration tests for the built command. Uses only Python's standard library."""
import json
import os
import pathlib
import subprocess
import tempfile
import unittest
import zipfile
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parents[1]
BIN = os.environ.get("APLUS_PROJECT_BIN",str(ROOT / "aplus-project"))

class PlanTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.folder = pathlib.Path(self.tmp.name)
        self.path = self.folder / "测试 计划.aproj"
        self.call("init", "--name", "测试", "--start", "2026-12-07")

    def call(self, cmd, *argv, payload=None, ok=True):
        return self.invoke(cmd,self.path,*argv,payload=payload,ok=ok)

    def invoke(self,cmd,*argv,payload=None,ok=True):
        proc = subprocess.run([BIN, cmd, *map(str,argv)],
                              env=dict(os.environ,APLUS_PROJECT_HOME=str(self.folder / "library")),
                              capture_output=True, text=True, timeout=12,
                              input=json.dumps(payload,ensure_ascii=False) if payload is not None else None)
        self.assertEqual(proc.returncode, 0 if ok else 1,(proc.stderr,proc.stdout))
        result = json.loads(proc.stdout if ok else proc.stderr)
        self.assertEqual(result["ok"],ok)
        return result

    def test_library_membership_is_local_and_reversible(self):
        original = self.path.read_bytes()
        revisions = self.call("history")["history"]
        other = self.folder/"外部副本.aproj"
        other.write_bytes(original)
        self.assertEqual(self.invoke("star",self.path,other,"--dry-run")["changed"],2)
        self.assertEqual(self.invoke("recent","--starred")["count"],0)
        self.assertEqual(self.invoke("projects")["count"],1)
        self.invoke("star",self.path,self.folder/"不存在.aproj",ok=False)
        self.invoke("star",self.path,self.path,ok=False)
        self.invoke("star",self.path,"--starr",ok=False)
        self.assertEqual(self.invoke("recent","--starred")["count"],0)
        self.assertEqual(self.invoke("--agent","star",self.path,other)["changed"],2)
        self.assertEqual(self.invoke("recent","--starred")["count"],2)
        self.assertFalse(self.call("star")["saved"])
        self.assertEqual(self.invoke("recent")["count"],1)
        self.invoke("collect","验收",self.path,other)
        self.invoke("recent","--remove",self.path)
        self.assertEqual(self.invoke("recent")["count"],0)
        self.assertEqual(self.invoke("collections","--starred")["count"],2)
        other.unlink()
        self.assertFalse(self.invoke("unstar",self.path,other,"--dry-run")["saved"])
        self.assertEqual(self.invoke("--agent","unstar",self.path,other)["changed"],2)
        self.assertEqual(self.invoke("recent","--starred")["count"],0)
        self.assertEqual(self.call("unstar")["changed"],0)
        self.assertEqual(self.invoke("collections")["count"],2)
        self.assertEqual(self.invoke("uncollect",self.path,other)["changed"],2)
        self.assertEqual(self.invoke("collections")["count"],0)
        self.assertEqual(self.invoke("projects","--query","测试 计划")["count"],1)
        self.assertTrue(self.invoke("recent","--add",self.path)["saved"])
        self.assertEqual(self.invoke("recent")["projects"][0]["file"],str(self.path))
        self.assertEqual(self.path.read_bytes(),original)
        self.assertEqual(self.call("history")["history"],revisions)

    def test_local_views_toolbar_and_combinations(self):
        original = self.path.read_bytes()
        state = self.folder/"library"/"views.json"
        defaults = ["list","board","table","free","chart","timeline","calendar"]
        self.assertEqual(self.invoke("views")["pinned"],defaults)
        self.assertFalse(self.invoke("views","hide","甘特图","--dry-run")["saved"])
        self.assertFalse(state.exists())
        self.assertNotIn("timeline",self.invoke("views","hide","甘特图")["pinned"])
        self.assertEqual(self.invoke("views","pin","gantt","--after","瀑布")["pinned"],defaults)
        preview = self.invoke("views","create","看板","甘特图","--axis","上下","--ratio","0.4",
                              "--name","复盘","--pin","--dry-run")
        self.assertEqual(preview["views"][-1]["axis"],"vertical")
        self.assertEqual(self.invoke("views")["pinned"],defaults)
        made = self.invoke("--agent","views","create","board","timeline","--axis","上下","--ratio","0.4",
                           "--name","复盘","--pin")
        key = made["pinned"][0]
        self.assertTrue(key.startswith("pair/"))
        self.assertFalse(self.invoke("views","pin",key)["changed"])
        for args in [("create","看板","board"),("create","瀑布","日历"),("create","看板","表格","--name","甘特图"),
                     ("create","table","free","--name","复盘"),("edit",key,"--ratio","nan"),
                     ("edit",key,"--name","Gantt"),("edit",key,"--name","PAIR/abc"),
                     ("edit",key,"--axis","斜线"),("remove","日历"),("pin",key,"--after",key)]:
            self.invoke("views",*args,ok=False)
        self.assertEqual(self.invoke("views")["views"],made["views"])
        self.invoke("views","edit","复盘","--name","晨会","--first","calendar")
        swap = self.invoke("views","swap","晨会")["views"][-1]
        self.assertEqual((swap["key"],swap["first"],swap["second"],swap["ratio"]),(key,"timeline","calendar",0.6))
        self.assertEqual(self.invoke("views","pin",key,"--before","日历")["pinned"][-2],key)
        for name in defaults+[key]:
            self.invoke("views","hide",name)
        self.assertEqual(self.invoke("views")["pinned"],[])
        restored = self.invoke("views","reset")
        self.assertEqual(restored["pinned"],defaults)
        self.assertEqual(restored["views"][-1]["title"],"晨会")
        self.invoke("views","pin","晨会")
        self.assertEqual(self.invoke("views","remove",key)["pinned"],defaults)
        self.assertEqual(self.path.read_bytes(),original)

    def test_personal_task_layout_and_import_templates(self):
        self.call("add","--title","试做","--owner","旧项目负责人","--duration",2,"--progress",50,
                  "--due","2026-12-16","--start","2026-12-09")
        self.call("add","--title","签收","--pred","1")
        self.call("layout","--view","table","--density","relaxed")
        old = self.path.read_bytes()
        cmd = ["templates","save",self.path,"交付","--ids","1,2"]
        self.assertFalse(self.invoke(*cmd,"--dry-run")["saved"])
        self.assertEqual(self.invoke("templates")["count"],0)
        self.assertTrue(self.invoke(*cmd)["saved"])
        self.invoke(*cmd,ok=False)
        self.invoke(*cmd,"--if-match","old","--force",ok=False)
        first = self.invoke("templates","show","交付")["template"]["tasks"][0]
        self.assertEqual(first["owner"],"")
        self.assertEqual(first["progress"],0)
        for key in ["start","due","legacyStart","fixed","actual","extraDays","source"]:
            self.assertNotIn(key,first)
        self.invoke("templates","save",self.path,"周会","--kind","layout")
        self.assertEqual(self.path.read_bytes(),old)
        other = self.folder/"复用.aproj"
        rev = self.invoke("init",other)["revision"]
        self.assertEqual(self.invoke("template",other,"交付","--dry-run")["count"],2)
        self.invoke("template",other,"交付","--if-match",rev)
        self.assertEqual(self.invoke("get",other,1)["task"]["successors"],[2])
        self.invoke("template",other,"周会","--kind","layout")
        self.assertEqual(self.invoke("layout",other)["layout"]["density"],"relaxed")
        self.invoke("templates","remove","交付")
        self.invoke("templates","remove","周会","--kind","layout")
        self.assertEqual(self.invoke("templates","list","--kind","layout")["count"],0)
        self.assertEqual(self.invoke("list",other)["count"],2)
        mapping = self.folder/"library"/"import-columns.json"
        mapping.write_text(json.dumps([dict(name="本机规则",labels=["标题"],keys=["title"])]))
        self.assertEqual(self.invoke("templates","--kind","import")["names"],["本机规则"])
        self.invoke("templates","remove","本机规则","--kind","import","--dry-run")
        self.assertEqual(len(json.loads(mapping.read_text())),1)
        self.invoke("templates","remove","本机规则","--kind","import")
        self.assertEqual(json.loads(mapping.read_text()),[])

    def test_fields_round_trip_and_stable_ids(self):
        self.call("add","--title","组装")
        self.call("insert","--before",1,"--title","组装")
        located = self.call("locate","--row",2,"--name","组装")
        self.assertEqual(located["matches"][0]["id"],1)
        self.assertFalse(self.call("locate","--name","组装")["unique"])
        self.assertFalse(self.call("locate","--row",1,"--id",1)["unique"])
        fields = self.call("fields")["fields"]
        fields.update(names={"title":"计划工作","owner":"经办人"},statesByName={"进行中":"closed"},
                      business=[dict(id="hold",name="挂起")],showLate=True,columns=[
                          dict(id="field-group",kind="multiple",name="工种",options=[dict(id="a",name="机加"),dict(id="b",name="测试")])])
        self.call("fields","--set","-","--if-match",located["revision"],payload=fields)
        self.call("delete",1,"--if-match",located["revision"],ok=False)
        self.call("update",1,"--status","closed","--progress",30,"--field-group","测试、机加")
        item = self.task(1)
        self.assertEqual((item["status"],item["displayStatus"],item["progress"]),("进行中","closed",30))
        self.call("update",1,"--status","挂起")
        self.assertEqual(self.task(1)["progress"],30)
        self.assertEqual(self.task(1)["businessState"],"hold")
        self.call("update",1,"--field-group","未定义",ok=False)
        self.assertEqual(self.task(1)["values"]["field-group"],["b","a"])
        fields["columns"][0]["options"][0]["name"]="加工"
        self.call("fields","--set","-",payload=fields)
        workbook = self.folder/"交换.xlsx"
        self.call("export",workbook)
        self.assertEqual(self.call("merge",workbook,"--dry-run")["changes"],[])
        new = self.folder/"回读.aproj"
        self.invoke("import",workbook,new)
        copy = self.invoke("get",new,1)["task"]
        self.assertEqual(copy["displayValues"]["field-group"],"测试、加工")
        self.assertEqual(copy["displayStatus"],"挂起")
        self.assertEqual(copy["progress"],30)
        self.call("update",1,"--status","已完成")
        self.assertEqual(self.task(1)["displayStatus"],"已完成")
        self.call("update",1,"--progress",40)
        self.assertEqual(self.task(1)["displayStatus"],"挂起")

    def test_reader_closes_early(self):
        self.call("add","--title","待删除")
        read, write = os.pipe()
        os.close(read)
        try:
            result = subprocess.run([BIN,"delete",str(self.path),"1"],stdout=write,stderr=subprocess.PIPE,
                                    env=dict(os.environ,APLUS_PROJECT_HOME=str(self.folder/"library")))
        finally:
            os.close(write)
        self.assertGreaterEqual(result.returncode,0)
        self.assertEqual(self.call("list")["count"],0)

    def batch(self, entries, *opts, **kw):
        return self.call("batch","-",*opts,payload=entries,**kw)

    def task(self, n):
        return self.call("get", n)["task"]

    def test_progress_validates_the_final_batch(self):
        self.batch([dict(op="add",title="备料"), dict(op="add",title="装配",pred="1")])
        original = self.path.read_bytes()
        checks = self.call("insights","--task",2)["progressChecks"]
        self.assertEqual((checks["startBlockerIds"],checks["finishBlockerIds"]),([1],[1]))
        self.assertIn("备料",checks["finishBlocker"])
        self.assertNotIn("progressConflict",checks)
        finish = dict(op="update",id=2,progress=100)
        self.call("update",2,"--status","进行中",ok=False)
        self.call("update",2,"--actual","2026-12-09",ok=False)
        self.batch([dict(op="update",id=1,owner="临时"),finish],ok=False)
        self.assertEqual(self.path.read_bytes(),original)
        operations = [finish,dict(op="update",id=1,progress=100)]
        self.batch(operations,"--dry-run")
        self.assertEqual(self.path.read_bytes(),original)
        self.batch(operations)
        saved = self.path.read_bytes()
        self.call("update",1,"--progress",50,ok=False)
        self.assertEqual(self.path.read_bytes(),saved)
        self.assertEqual([self.task(n)["progress"] for n in (1,2)],[100,100])
        self.assertEqual(self.call("insights","--task",2)["progressChecks"]["finishBlockerIds"],[])

    def test_gantt_caption_fields(self):
        self.call("add","--title","样品试装","--duration","3")
        task = self.task(1)
        self.assertEqual(self.call("layout")["visibleCaptions"],["title","duration"])
        for mode,expected in [
            ("both",["title","dates"]),("dates",["dates"]),("title",["title"]),("none",[]),
            ("duration",["duration"]),("status,owner,progress",["owner","progress","status"]),
            ("progress,dates,title,duration",["title","duration","dates","progress"]),
            ("default",["title","duration"])
        ]:
            result = self.call("layout","--captions",mode)
            self.assertEqual(result["visibleCaptions"],expected)
            self.assertEqual(self.call("layout")["visibleCaptions"],expected)
        before = self.path.read_bytes()
        self.assertNotIn("captions",json.loads(before)["layout"])
        for invalid in ["duration,missing","title,title","none,owner","default,dates",","]:
            self.call("layout","--captions",invalid,ok=False)
        proposed = self.call("layout","--captions","title,owner","--dry-run")
        self.assertEqual(proposed["visibleCaptions"],["title","owner"])
        self.assertEqual(self.path.read_bytes(),before)
        self.assertEqual(self.task(1),task)

    def test_sync_preview_is_offline_and_layout_captions(self):
        self.assertFalse(self.invoke("sync","--status")["loggedIn"])
        self.call("add","--title","研发","--owner","林、陈")
        self.call("add","--title","验证","--parent","1")
        self.call("layout","--captions","dates")
        self.assertEqual(self.call("layout")["layout"]["captions"],"dates")
        self.call("layout","--captions","invalid",ok=False)
        before = self.path.read_bytes()
        preview = self.call("sync","--dry-run")
        self.assertEqual(preview["count"],2)
        self.assertEqual(preview["type"],"base")
        self.assertIn("父记录",preview["fields"])
        self.assertIn("责任人",preview["fields"])
        self.assertNotIn("任务描述",preview["fields"])
        self.assertFalse(preview["synced"] or preview["bound"] or preview["remoteChecked"])
        self.assertEqual(self.call("sync","--if-match",preview["revision"],ok=False)["code"],"feishu_signed_out")
        self.assertEqual(self.call("sync","--if-match","old",ok=False)["code"],"stale_project")
        self.assertFalse(self.call("sync","--status")["bound"])
        self.call("sync","--dry-run","--to","https://invalid.example/base/abc",ok=False)
        self.call("sync","--status","--new",ok=False)
        dst = self.call("sync","--to","https://example.feishu.cn/base/Base123?table=previous","--dry-run")
        self.assertEqual(dst["target"],"https://example.feishu.cn/base/Base123")
        self.assertEqual(dst["action"],"new_table")
        link = "https://example.feishu.cn/base/Base123?table=previous"
        reconnect = self.call("sync","--reconnect",link,"--dry-run")
        self.assertEqual(reconnect["action"],"reconnect")
        self.assertEqual(reconnect["target"],link)
        self.assertFalse(reconnect["remoteChecked"] or reconnect["written"])
        self.call("sync","--reconnect",link,"--new","--dry-run",ok=False)
        self.call("sync","--reconnect",link,"--replace-sheet","--dry-run",ok=False)
        self.call("sync","--reconnect","https://invalid.example/base/abc","--dry-run",ok=False)
        self.assertEqual(self.path.read_bytes(),before)
        self.assertFalse((self.folder/"library"/"Feishu").exists())

    def test_agent_cannot_commit_a_stale_preview(self):
        old = self.call("add","--title","备料","--owner","原责任人")["revision"]
        self.assertEqual(old,self.call("list")["revision"])
        ops = [dict(op="update",id=1,owner="AI 建议")]
        preview = self.batch(ops,"--if-match",old,"--dry-run","--summary")
        self.assertEqual(preview["revision"],old)
        saved = self.call("update",1,"--owner","手动调整")["revision"]
        self.assertNotEqual(old,saved)
        history = self.call("history")["count"]
        stale = self.batch(ops,"--if-match",preview["revision"],ok=False)
        self.assertFalse(stale["saved"])
        self.assertEqual(stale["code"],"stale_project")
        self.assertEqual(self.task(1)["owner"],"手动调整")
        self.assertEqual(self.call("history")["count"],history)
        self.assertEqual(self.call("check","--summary")["revision"],saved)
        revised = self.batch([dict(op="update",id=1,note="核对后补充")],"--if-match",saved)
        self.assertEqual(self.call("list")["revision"],revised["revision"])
        self.assertEqual(self.task(1)["owner"],"手动调整")
        self.assertEqual(self.task(1)["note"],"核对后补充")

    def test_copy_draft_open_preview_and_replay(self):
        self.invoke("--agent","add",self.path,"--title","整理")
        self.call("update",1,"--owner","人工")
        rev = self.invoke("--agent","update",self.path,1,"--duration",3)["revision"]
        original = self.path.read_bytes()
        self.assertFalse(self.call("open","--dry-run")["openRequested"])
        self.assertFalse(self.call("copy","--dry-run","--open")["openRequested"])
        self.assertEqual(self.invoke("drafts")["count"],0)
        self.call("copy","--output",self.path,ok=False)
        self.call("copy","--if-match","过期",ok=False)
        draft = self.call("copy","--name","新副本","--if-match",rev)
        self.assertTrue(draft["draft"])
        self.assertEqual(self.invoke("drafts")["projects"][0]["name"],"新副本")
        self.assertEqual(self.invoke("history",draft["file"])["count"],1)
        self.assertEqual(self.invoke("get",draft["file"],1)["task"]["owner"],"人工")
        steps = self.call("replay","--from",1,"--to",4,"--ai")["steps"]
        self.assertEqual([row["version"] for row in steps],[2,4])
        self.assertEqual(steps[-1]["changes"][0]["id"],1)
        self.assertTrue(self.call("replay","--summary")["unread"])
        self.assertFalse(self.call("replay","--mark-read",4,"--dry-run")["saved"])
        self.assertTrue(self.call("replay","--mark-read",4)["saved"])
        self.assertFalse(self.call("replay")["unread"])
        self.assertFalse(self.call("replay","--mark-read",4)["saved"])
        self.assertEqual(self.path.read_bytes(),original)

    def test_cell_history_restore_and_meeting(self):
        self.call("add","--title","校样","--owner","甲","--duration",2)
        version = self.call("history")["history"][0]["version"]
        rev = self.call("update",1,"--owner","乙","--duration",5,"--progress",40)["revision"]
        before = self.path.read_bytes()
        cells = self.call("history","--id",1,"--field","owner")["history"]
        self.assertEqual([r["value"] for r in cells],["乙","甲"])
        self.assertTrue(self.call("history","--delivery")["history"])
        self.assertIn("校样",[r[1] for r in self.call("history","--since",version)["rows"]])
        for options in [("--id",1),("--field","owner"),("--id",1,"--field","id"),
                        ("--id",1,"--field","end","--source","1.owner"),
                        ("--id",1,"--field","owner","--if-match","stale")]:
            self.call("restore",version,*options,ok=False)
        preview = self.call("restore",version,"--id",1,"--field","end","--dry-run")
        self.assertEqual(preview["restoredCell"],"1.duration")
        self.assertEqual(self.path.read_bytes(),before)
        restored = self.call("restore",version,"--id",1,"--field","owner","--if-match",rev)
        self.assertEqual(restored["restoredCell"],"1.owner")
        row = self.task(1)
        self.assertEqual((row["owner"],row["duration"],row["progress"]),("甲",5,40))
        self.assertEqual(self.call("history","--id",1,"--field","owner")["count"],3)

    def test_duplicate_subtree_and_external_dependencies(self):
        self.call("add","--title","分组")
        self.call("add","--title","准备","--parent",1,"--progress",100)
        self.call("add","--title","提交","--parent",1,"--pred","2")
        before = self.path.read_bytes()
        self.assertTrue(self.call("duplicate","3","--dry-run")["detached"])
        self.call("duplicate","3",ok=False)
        self.call("duplicate","2,900",ok=False)
        self.call("duplicate","1,1",ok=False)
        self.call("duplicate","1","--if-match","旧版本",ok=False)
        preview=self.call("duplicate","1","--dry-run")
        self.assertEqual(self.path.read_bytes(),before)
        self.assertEqual(preview["ids"],[4,5,6])
        self.call("duplicate","1")
        self.assertEqual(self.task(5)["parentId"],4)
        self.assertEqual(self.task(5)["progress"],0)
        self.assertEqual(self.task(2)["progress"],100)
        self.assertIn(6,self.task(5)["successors"])
        self.call("duplicate","3","--detach")
        self.assertEqual(self.task(7)["pred"],"")
        dest = self.folder/"目标.aproj"
        self.invoke("init",dest)
        self.assertEqual(self.invoke("duplicate",dest,1,"--from",self.path,"--exact")["ids"],[1])

    def test_history_baseline_dry_run_restore(self):
        self.batch([dict(op="add",title="打样",duration=4),dict(op="add",title="检验",pred="1")])
        self.call("baseline","--set","评审稿")
        self.call("history","--name","会后确认")
        before = self.path.read_bytes()
        history = self.call("history")["history"]
        self.assertEqual(len(history),4)
        self.assertEqual(history[0]["summary"],"会后确认")
        ops = [dict(op="update",id=1,duration=7),dict(op="update",id=1,owner="AI")]
        preview = self.call("impact","-",payload=ops)
        self.assertFalse(preview["saved"])
        self.assertEqual(self.call("impact",1,"--duration",7)["impact"],preview["impact"])
        self.assertEqual(self.path.read_bytes(),before)
        self.assertEqual(self.call("history")["history"],history)
        self.assertEqual(self.batch(ops,"--label","试算后调整")["impact"],preview["impact"])
        self.assertEqual(self.call("history")["count"],5)
        self.assertEqual(self.call("history","--version",5)["plan"]["tasks"][0]["owner"],"AI")
        self.assertEqual(self.call("baseline")["baseline"]["calendarDays"],5)
        changes = self.call("diff",4,5)
        self.assertEqual(changes["impact"]["shifted"][-1]["direct"],False)
        self.assertIn("联动",[d["field"] for d in changes["changes"]])
        self.assertEqual(self.call("restore",4,"--dry-run")["impact"]["calendarDays"],-5)
        self.assertEqual(self.call("history")["count"],5)
        self.call("restore",4)
        self.assertEqual(self.path.read_bytes(),before)
        self.assertEqual(self.call("history")["count"],6)
        self.assertEqual(self.call("diff",4)["changes"],[])
        self.call("restore",5,"--output",self.folder/"copy.aproj")
        self.assertEqual(self.path.read_bytes(),before)
        self.assertEqual(self.invoke("recent")["count"],2)
        self.call("restore",999,ok=False)
        self.assertEqual(self.call("history")["count"],6)
        self.call("baseline","--clear")
        self.assertIsNone(self.call("baseline")["baseline"])

    def test_impact_is_read_only_even_for_flag_like_text(self):
        self.call("add","--title","--critical")
        before = self.path.read_bytes()
        history = self.call("history")
        self.assertEqual(len(self.call("list","--query","--critical")["tasks"]),1)
        for opts in [("--title","--dry-run"),("--duration","2","--dry-run")]:
            self.assertFalse(self.call("impact",1,*opts)["saved"])
        self.batch([dict(op="update",id=1,title="不写入")],"--label"," ",ok=False)
        self.assertEqual(self.path.read_bytes(),before)
        self.assertEqual(self.call("history"),history)

    def test_history_on_legacy_file(self):
        old = self.folder/"legacy.aproj"
        old.write_bytes((ROOT / "Examples/Headset.aproj").read_bytes())
        result = self.invoke("update",old,6,"--duration",10)
        self.assertEqual(result["impact"]["calendarDays"],7)
        self.assertEqual(len(result["impact"]["shifted"]),11)
        self.assertEqual(self.invoke("history",old)["count"],2)
        self.invoke("restore",old,1)
        self.assertEqual(self.invoke("get",old,6)["task"]["duration"],6)
        self.assertEqual(self.invoke("recent","--query","试产")["count"],1)
        self.assertFalse(self.invoke("drafts")["projects"])

    def test_recover_unindexed_overwrite_and_damaged_document(self):
        path = self.folder / "来自旧版.aproj"
        path.write_bytes((ROOT / "Examples/Headset.aproj").read_bytes())
        self.invoke("init",path,"--name","新计划","--force")
        self.assertEqual(self.invoke("history",path)["count"],2)
        path.write_bytes(b"damaged")
        target = self.folder / "找回旧计划.aproj"
        self.invoke("restore",path,1,"--output",target)
        self.assertEqual(path.read_bytes(),b"damaged")
        self.assertEqual(self.invoke("check",target)["count"],18)
        path.unlink()
        self.assertFalse(self.invoke("recent","--query","新计划")["projects"][0]["exists"])
        self.assertEqual(len(self.invoke("history",path,"--version",1)["plan"]["tasks"]),18)

    def test_critical_path_and_manual_start(self):
        self.batch([dict(op="add",title="A",duration=5),dict(op="add",title="B",duration=3),
                    dict(op="add",title="C",duration=2,pred="1FS, 2FS"),
                    dict(op="add",title="D",duration=0,pred="3FF")])
        self.assertEqual(self.call("critical")["criticalIDs"],[1,3,4])
        self.assertEqual(self.task(2)["slackWorkdays"],2)
        self.assertEqual(self.task(3)["drivingPredecessors"],[1])
        self.assertEqual(len(self.call("list","--critical")["tasks"]),3)
        self.call("update",3,"--start","2026-12-17")
        self.assertEqual(self.call("critical")["criticalIDs"],[3,4])
        self.assertEqual(self.task(1)["slackWorkdays"],3)
        self.call("layout","--critical","on","--baseline","off")
        self.assertTrue(self.call("layout")["layout"]["critical"])

    def test_four_links_and_offsets(self):
        tasks = self.batch([
            dict(op="add",title="P",duration=5,start="2026-12-09"),
            dict(op="add",title="FS",pred="1",duration=2),
            dict(op="add",title="SS",pred="1SS+2",duration=2),
            dict(op="add",title="FF",pred="1FF",duration=3),
            dict(op="add",title="SF",pred="1SF",duration=2),
            dict(op="add",title="both",pred="1FS-1, 3SS+3",duration=0),
        ])["tasks"]
        self.assertEqual([(t["start"][-2:],t["end"][-2:]) for t in tasks],
                         [("09","15"),("16","17"),("11","14"),("11","15"),("08","09"),("16","16")])
        self.assertEqual(self.task(1)["successors"],[2,3,4,5,6])
        self.call("update",1,"--duration",7)
        self.assertEqual(self.task(6)["start"],"2026-12-17")
        self.call("update",1,"--start","auto")
        self.assertEqual(self.task(1)["start"],"2026-12-07")

    def test_forward_reference_reorder_delete(self):
        self.batch([dict(op="add",title="B",pred="2"),dict(op="add",title="A",duration=2)])
        self.assertEqual(self.task(1)["start"],"2026-12-09")
        self.call("insert","--before",1,"--title","intro")
        self.call("move",2,"--after",3)
        self.assertEqual([t["id"] for t in self.call("list")["tasks"]],[3,2,1])
        self.assertEqual(self.task(1)["pred"],"2FS")
        self.call("delete",2,ok=False)
        self.call("delete",2,"--detach")
        self.assertEqual(self.task(1)["pred"],"")
        self.assertEqual(self.call("add","--title","next")["ids"],[4])

    def test_phase_edit_preview_save_restore_and_batch(self):
        self.batch([dict(op="add",title="母任务",phase="项目 / 试制",duration=40,owner="甲",note="原资料"),
                    dict(op="add",title="装配",parent=1,duration=2),
                    dict(op="add",title="验证",parent=1,pred="2FS"),
                    dict(op="add",title="待排",parent=1,start="pending"),
                    dict(op="add",title="其他",phase="项目 / 交付"),
                    dict(op="add",title="同名另一段",phase="项目 / 试制")])
        self.assertEqual(self.task(1)["phaseSummary"],dict(count=3,progress=0,start="2026-12-07",end="2026-12-09",duration=3))
        initial = self.path.read_bytes()
        rev = self.call("check")["revision"]
        change = dict(op="move-phase",id=1,depth=1,start="2026-12-11")
        preview = self.call("impact","-",payload=[change])
        self.assertEqual(preview["ids"],[2,3])
        self.assertEqual(self.call("move-phase",1,"--start",change["start"],"--dry-run")["impact"],preview["impact"])
        self.assertFalse(preview["saved"])
        self.assertEqual(self.path.read_bytes(),initial)
        saved = self.call("move-phase",1,"--depth",1,"--start",change["start"],"--if-match",rev)
        self.assertEqual(saved["impact"],preview["impact"])
        self.assertEqual(self.task(1)["phaseSummary"]["end"],"2026-12-15")
        self.assertEqual((self.task(3)["earliest"],self.task(3)["pred"]),("auto","2FS"))
        self.assertIsNone(self.task(4)["start"])
        self.assertEqual(self.task(6)["start"],"2026-12-07")
        moved = self.path.read_bytes()
        stale = self.call("dissolve-phase",1,"--if-match",rev,ok=False)
        self.assertEqual(stale["code"],"stale_project")
        for cmd in [("dissolve-phase",2,"--depth",1),("dissolve-phase",2),
                    ("dissolve-phase",1,"--depth",-1),("dissolve-phase",1,"--start","2026-12-14"),
                    ("move-phase",1),("move-phase",1,"--start","auto")]:
            self.call(*cmd,ok=False)
        self.batch([dict(op="dissolve-phase",id=1),dict(op="move-phase",id=1,start=change["start"])],ok=False)
        self.assertEqual(self.path.read_bytes(),moved)
        version = self.call("history")["count"]
        self.assertEqual(self.call("dissolve-phase",1,"--if-match",saved["revision"])["ids"],[2,3,4])
        self.assertEqual(self.call("history")["count"],version+1)
        self.assertNotIn("phaseSummary",self.task(1))
        self.assertEqual((self.task(1)["duration"],self.task(1)["note"],self.task(1)["owner"]),(40,"原资料","甲"))
        self.assertIsNone(self.task(2)["parentId"])
        self.assertEqual(self.task(3)["pred"],"2FS")
        self.call("restore",version)
        self.assertEqual(self.task(1)["phaseSummary"]["end"],"2026-12-15")
        self.assertEqual(self.task(2)["parentId"],1)
        self.batch([dict(op="move-phase",id=1,start="2026-12-07"),dict(op="dissolve-phase",id=1,depth=1)])
        self.assertEqual(self.task(1)["phaseSummary"]["start"],"2026-12-07")
        self.assertEqual(self.task(2)["phase"],"项目")
        self.assertEqual(self.task(6)["phase"],"项目 / 试制")

    def test_phase_edit_predecessor_conflict_is_atomic(self):
        self.batch([dict(op="add",title="前置",duration=3),dict(op="add",title="准备",phase="生产"),
                    dict(op="add",title="生产",phase="生产",pred="1FS")])
        original = self.path.read_bytes()
        conflict = self.call("move-phase",2,"--depth",0,"--start","2026-12-04",ok=False)
        self.assertIn("前置任务 #1",conflict["error"])
        self.assertIn("2026-12-10",conflict["error"])
        self.assertEqual(self.path.read_bytes(),original)

    def test_tree_move_and_stable_dependencies(self):
        self.call("demo","--force","--start","2026-11-30")
        original = self.call("list")["tasks"]
        def fingerprint(tasks):
            return {t["id"]:(t["pred"],t["duration"],None if t["id"] == 10 else (t["start"],t["end"])) for t in tasks}
        self.assertEqual(self.task(8)["rowPred"],"5FS, 6FS, 7FS")
        self.call("insert","--before",6,"--title","补充")
        self.assertEqual((self.task(19)["row"],self.task(6)["row"],self.task(8)["row"]),(6,7,9))
        self.assertEqual(self.task(8)["rowPred"],"5FS, 7FS, 8FS")
        self.assertEqual(self.task(8)["pred"],"5FS, 6FS, 7FS")
        self.call("delete",19)
        self.call("baseline","--set","冻结")
        initial = self.path.read_bytes()
        preview = self.call("impact","-",payload=[dict(op="move",ids=[8,5,2],parent=10)])
        self.assertFalse(preview["saved"])
        self.assertEqual(self.path.read_bytes(),initial)
        self.assertEqual(preview["ids"],[2,5,8])
        self.assertEqual(preview["impact"]["counts"]["shifted"],0)
        history = self.call("history")["count"]
        moved = self.call("move","8,5,2","--parent",10)
        self.assertEqual(moved["ids"],[2,5,8])
        self.assertEqual(moved["impact"],preview["impact"])
        self.assertEqual([t["parentId"] for t in moved["tasks"]],[10]*3)
        self.assertEqual(self.call("history")["count"],history+1)
        self.assertIn("父任务",[c["field"] for c in self.call("diff",history)["changes"]])
        tasks = self.call("list")["tasks"]
        start = next(i for i,t in enumerate(tasks) if t["id"]==10)
        self.assertEqual([t["id"] for t in tasks[start:start+4]],[10,2,5,8])
        self.assertEqual(fingerprint(tasks),fingerprint(original))
        phase, *children = tasks[start:start+4]
        self.assertEqual((phase["start"],phase["end"]), (min(t["start"] for t in children),max(t["end"] for t in children)))
        self.assertEqual(phase["phaseSummary"]["count"],3)
        self.assertFalse(phase["critical"])
        self.assertEqual(json.loads(self.path.read_bytes())["version"],2)
        # 8 waits on 7, which waits on 5. Making 5 the phase containing 8
        # would create a loop. A new independent sibling can move normally.
        before_indent = self.path.read_bytes()
        self.call("move",8,"--direction","indent",ok=False)
        self.assertEqual(self.path.read_bytes(),before_indent)
        self.call("insert","--after",5,"--title","单独检查")
        self.call("move",20,"--direction","indent")
        self.assertEqual((self.task(20)["parentId"],self.task(20)["depth"]),(5,2))
        self.call("move",20,"--direction","outdent")
        self.assertEqual(self.task(20)["parentId"],10)
        self.call("delete",20)
        self.call("move",8,"--direction","up")
        self.assertLess(self.task(8)["row"],self.task(5)["row"])
        self.call("move",8,"--direction","down")
        result = self.batch([dict(op="move",ids=[2,10],before=1)])
        self.assertEqual(result["ids"],[10,2,5,8])
        self.assertEqual(self.task(5)["phase"],self.task(1)["phase"])
        self.assertEqual(self.task(5)["parentId"],10)
        self.assertEqual(fingerprint(self.call("list")["tasks"]),fingerprint(original))
        self.assertEqual(self.call("baseline")["baseline"]["calendarDays"],0)

    def test_tree_boundaries_and_delete(self):
        self.batch([dict(op="add",title="A"),dict(op="add",title="B",parent=1),
                    dict(op="add",title="C",parent=2),dict(op="add",title="D",parent=1),
                    dict(op="insert",title="E",after=2),dict(op="insert",title="F",after=1)])
        self.assertEqual([t["id"] for t in self.call("list")["tasks"]],[1,2,3,5,4,6])
        self.assertEqual([self.task(i)["parentId"] for i in range(1,7)],[None,1,2,1,1,None])
        original = self.path.read_bytes()
        for bad in [dict(id=1,parent=3),dict(ids=[1,3],parent=2),dict(id=2,before=3),
                    dict(id=2,after=2),dict(id=1,parent=1),dict(ids=[2,4],parent=9),
                    dict(ids=[1,2],direction="indent"),dict(ids=[3,5],direction="outdent"),
                    dict(ids=[],parent=1),dict(ids=[3,3],parent=1),dict(id=1,ids=[2],before=6)]:
            self.batch([dict(op="move",**bad)],ok=False)
            self.assertEqual(original,self.path.read_bytes())
        self.call("update",1,"--phase","硬件")
        self.assertEqual(self.task(3)["phase"],"硬件")
        self.call("delete",2)
        self.assertEqual(self.task(3)["parentId"],1)
        self.call("delete",1)
        self.assertTrue(all(t["parentId"] is None for t in self.call("list")["tasks"]))
        for parent in (3,6,9000):
            broken=json.loads(original)
            broken["tasks"][1]["parentId"]=parent
            self.path.write_text(json.dumps(broken))
            self.call("check",ok=False)

    def test_invalid_rollback(self):
        self.call("add","--title","A")
        original = self.path.read_bytes()
        for patch in [{"pred":"1FF"},{"pred":"33FS"},{"duration":-1},{"start":"2026-02-29"},
                      {"progress":101},{"progress":"bad"},{"pred":"1AB"},{"unexpected":1},{"title":" "}]:
            self.batch([dict(op="add",title="B"),dict(op="update",id=1,**patch)],ok=False)
        self.assertIn("循环",self.batch([dict(op="update",id=1,pred="2"),dict(op="add",title="B",pred="1")],ok=False)["error"])
        self.call("calendar","--weekend","0,1,2,3,4,5,6",ok=False)
        self.call("calendar","--holidays","2026-12-10","--workdays","2026-12-10",ok=False)
        self.call("init",ok=False)
        preview = self.call("add","--title","B","--dry-run")
        self.assertEqual(preview["count"],2)
        self.assertFalse(preview["saved"])
        self.assertEqual(self.path.read_bytes(),original)

    def test_holiday_and_makeup_day(self):
        self.call("project","--start","2026-09-30")
        self.call("add","--title","样机","--duration",2)
        self.assertEqual(self.task(1)["end"],"2026-10-08")
        self.call("update",1,"--end","2026-10-10")
        self.assertEqual(self.task(1)["duration"],4)
        self.call("calendar","--holidays","2026-10-09","--workdays","2026-10-03")
        self.assertEqual(self.task(1)["end"],"2026-10-10")
        self.call("calendar","--preset","none","--weekend","","--holidays","","--workdays","")
        self.assertEqual(self.task(1)["end"],"2026-10-03")
        self.call("calendar","--preset","CN","--weekend","0,6")
        self.call("project","--start","2027-02-04")
        self.call("update",1,"--duration",2)
        self.assertEqual(self.task(1)["end"],"2027-02-14")
        self.call("update",1,"--end","2027-02-13",ok=False)

    def test_status_search_and_dates(self):
        self.call("add","--title","制作","--owner","陈","--progress",50,"--phase","A","--note","采集")
        self.assertEqual(len(self.call("list","--query","采集","--owner","陈","--status","进行中")["tasks"]),1)
        self.call("update",1,"--end","2026-12-14")
        self.assertEqual(self.task(1)["duration"],6)
        self.assertFalse(self.call("list","--status","已完成")["tasks"])
        self.call("update",1,"--progress",100)
        self.assertEqual(self.task(1)["status"],"已完成")

    def test_bulk_export(self):
        text = '=1+2 & <a> "内容"'
        # Keep a dependency chain and cover every percentage without reporting
        # work against unfinished FS predecessors.
        many = [dict(op="add",title=text if i == 0 else "t"+str(i),phase="试产",pred=str(min(i,49)) if i else "",
                     note="含有\n换行",progress=100 if i < 49 else i-49) for i in range(150)]
        self.batch(many)
        sheet = self.folder / "test.xlsx"
        pdf = self.folder / "test.pdf"
        self.call("export",sheet)
        self.call("export",sheet,ok=False)
        self.call("export",pdf)
        self.assertTrue(pdf.read_bytes().startswith(b"%PDF-"))
        with zipfile.ZipFile(sheet) as z:
            self.assertIsNone(z.testzip())
            for n in z.namelist():
                if n.endswith(".xml") or n.endswith(".rels"): ET.fromstring(z.read(n))
            root = ET.fromstring(z.read("xl/worksheets/sheet1.xml"))
            self.assertEqual(len(root.findall(".//{*}row")),154)
            self.assertEqual(root.find('.//{*}c[@r="B5"]/{*}is/{*}t').text,text)
            self.assertFalse(root.findall(".//{*}f"))
            self.assertEqual(root.find(".//{*}pane").get("topLeftCell"),"C5")
            self.assertEqual(root.find(".//{*}autoFilter").get("ref"),"A4:N154")
            self.assertEqual(root.find(".//{*}pageSetup").get("fitToWidth"),"1")
            self.assertEqual(root.find('.//{*}row[@r="5"]').get("ht"),"32")
            self.assertEqual(root.find('.//{*}c[@r="K5"]/{*}is/{*}t').text,"含有\n换行")

    def test_import_quotes_ids_and_append(self):
        self.call("add","--title","原计划同号任务")
        src = self.folder / "供应表.csv"
        src.write_text('\ufeff编号,任务名称,前置任务,工期,开始日期,进度,备注\r\n'
                       '41,收货,1FF,0,,0,"多行\n备注"\r\n'
                       '1,"验收 ""A"", B",,2,2026年12月9日,30%,\r\n'
                       '72,评审,"41FS,1SS+1",1,,0,',encoding="utf-8")
        args = ("import",src,self.path,"--append")
        old = self.path.read_bytes()
        dry = self.invoke(*args,"--dry-run")
        self.assertEqual(self.path.read_bytes(),old)
        self.assertEqual(dry["tasks"][0]["pred"],"3FF")
        self.assertEqual(dry["tasks"][0]["note"],"多行\n备注")
        self.assertEqual(dry["tasks"][1]["title"],'验收 "A", B')
        result = self.invoke(*args)
        self.assertEqual(result["mapping"],dry["mapping"])
        self.assertEqual(self.task(4)["pred"],"2FS, 3SS+1")
        self.assertEqual(self.task(4)["end"],"2026-12-11")
        self.assertEqual(self.call("history")["count"],3)
        self.assertEqual(self.invoke("import",src,"--draft")["imported"],3)
        self.assertEqual(len(self.invoke("drafts")["projects"]),1)

    def test_import_bad_reference_fails_atomically(self):
        self.call("add","--title","不应被旧编号引用")
        src = self.folder/"rows.csv"
        old = self.path.read_bytes()
        for row in ["9,外部任务,1","8,A,9\n9,B,8","1,开始,\n1,重复,","1,未闭合,\"2"]:
            src.write_text("ID,任务名称,前置\n"+row,encoding="utf-8")
            self.invoke("import",src,self.path,"--append",ok=False)
            self.assertEqual(self.path.read_bytes(),old)
            self.assertEqual(self.call("history")["count"],2)
        src.write_text("ID,任务名称,前置\n7,开始,",encoding="utf-8")
        self.invoke("import",src,self.path,ok=False)
        self.invoke("import",src,src,ok=False)

    def test_import_project_xml(self):
        result = self.invoke("import",ROOT/"Examples/Trial.xml","--dry-run")
        self.assertEqual(result["links"],4)
        self.assertEqual(result["end"],"2026-12-16")
        tasks = result["tasks"]
        self.assertEqual([t["pred"] for t in tasks],["","1SS+1","1FS, 2SF","3FF"])
        self.assertEqual(tasks[0]["phase"],"试制 / 结构")
        self.assertEqual(tasks[2]["owner"],"周航、林然")
        self.assertEqual(tasks[3]["duration"],0)
        self.assertFalse(self.invoke("drafts")["projects"])

    def test_xml_lag_units_and_migration_errors(self):
        source = (ROOT / "Examples/Trial.xml").read_text()
        src = self.folder / "转换.xml"
        for old,new in [("<LagFormat>7","<LagFormat>19"),("<Type>3","<CrossProject>1</CrossProject><Type>3"),
                        ("<Type>2","<Type>9"),("<PredecessorUID>36","<PredecessorUID>2")]:
            src.write_text(source.replace(old,new))
            self.invoke("import",src,ok=False)
        self.assertEqual(self.invoke("drafts")["count"],0)
        src.write_text(source.replace("PT16H","PT12H").replace(">4800<",">-3600<"))
        output = self.invoke("import",src,"--dry-run")
        self.assertEqual(output["tasks"][0]["duration"],2)
        self.assertEqual(output["tasks"][1]["pred"],"1SS")
        self.assertEqual(output["tasks"][0]["source"]["duration"],"1.5")
        self.assertEqual(output["tasks"][1]["source"]["pred"],"10SS-0.75")
        self.assertGreaterEqual(len(output["warnings"]),2)

    def test_external_excel_sheets_shared_strings_and_1904_calendar(self):
        src = self.folder / "排期.xlsx"
        with zipfile.ZipFile(src,"w") as book:
            book.writestr("xl/workbook.xml",'<workbook xmlns:r="urn:relations"><workbookPr date1904="1"/><sheets>'
                          '<sheet name="封面" r:id="a"/><sheet name="试产" r:id="b"/></sheets></workbook>')
            book.writestr("xl/_rels/workbook.xml.rels",'<Relationships>'
                          '<Relationship Id="a" Type="rel/worksheet" Target="worksheets/a.xml"/>'
                          '<Relationship Id="b" Type="rel/worksheet" Target="/xl/worksheets/test.xml"/></Relationships>')
            book.writestr("xl/styles.xml",'<styleSheet><cellXfs><xf numFmtId="0"/><xf numFmtId="10"/></cellXfs></styleSheet>')
            book.writestr("xl/sharedStrings.xml",'<sst><si><t>任务名称</t></si><si><t>计划开始</t></si><si><t>进度</t></si>'
                          '<si><r><t>现场</t></r><r><t>试产</t></r></si></sst>')
            book.writestr("xl/worksheets/a.xml",'<worksheet><sheetData/></worksheet>')
            book.writestr("xl/worksheets/test.xml",'<worksheet><sheetData>'
                          '<row r="5"><c r="A5" t="s"><v>0</v></c><c r="C5" t="s"><v>1</v></c><c r="D5" t="s"><v>2</v></c></row>'
                          '<row r="6"><c r="A6" t="s"><v>3</v></c><c r="C6"><v>44908.375</v></c>'
                          '<c r="D6" s="1"><f>1/1</f><v>1</v></c></row></sheetData></worksheet>')
        self.assertEqual(self.invoke("import",src,"--sheets")["sheets"],["封面","试产"])
        automatic = self.invoke("import",src,"--dry-run")
        self.assertEqual(automatic["sheet"],"试产")
        self.invoke("import",src,"--sheet","封面","--dry-run",ok=False)
        row = self.invoke("import",src,"--sheet","试产","--dry-run")["tasks"][0]
        self.assertEqual(automatic["tasks"][0],row)
        self.assertEqual((row["title"],row["start"],row["progress"]),("现场试产","2026-12-14",100))

    def test_import_text_encodings_and_ignored_fields(self):
        src = self.folder/"项目.csv"
        src.write_bytes('任务名称;部门;金额\n结构评审;制造;10\n'.encode('gb18030'))
        data = self.invoke("import",src,"--dry-run")
        self.assertEqual(data["imported"],1)
        self.assertEqual(data["tasks"][0]["title"],"结构评审")
        self.assertIn("部门",data["warnings"][0])
        src.write_text('任务名称,描述\n结构评审,"含有\t制表符"\n')
        self.assertEqual(self.invoke("import",src,"--dry-run")["tasks"][0]["note"],"含有\t制表符")

    def test_import_excel_round_trip(self):
        self.batch([dict(op="calendar",preset="none",holidays="2026-12-08",workdays="2026-12-12"),
                    dict(op="add",title="A",duration=3,progress=100,phase="结构 / 试制"),
                    dict(op="add",title="B",duration=2,pred="1SS+1",note="两行\n备注",progress=1),
                    dict(op="add",title="交付",duration=0,pred="1FF,2FF",start="2026-12-06",nonwork="next")])
        src = self.folder/"往返.xlsx"
        dest = self.folder/"落地.aproj"
        self.call("export",src)
        self.assertEqual(self.invoke("import",src,"--sheets")["sheets"],["项目计划"])
        data = self.invoke("import",src,dest,"--sheet","项目计划")
        self.assertEqual(data["warnings"],[])
        self.assertEqual(data["tasks"],self.call("list")["tasks"])
        self.assertEqual(self.invoke("check",dest)["calendar"],self.call("check")["calendar"])
        self.assertEqual(self.invoke("import",ROOT/"Examples/Headset.xlsx","--dry-run")["imported"],18)

    def test_tree_workbook_round_trip(self):
        self.batch([dict(op="add",title="总装",pred="2FS,3FF",duration=2,owner="装配负责人",note="内部备注"),
                    dict(op="add",title="结构",duration=3,progress=80),dict(op="add",title="电路",pred="2SS+1"),
                    dict(op="add",title="标签",duration=0,pred="1SF"),
                    dict(op="insert",before=1,title="立项"),
                    dict(op="move",ids=[2,3],parent=1),dict(op="move",id=4,parent=3)])
        original = self.call("list")["tasks"]
        src, dest = self.folder/"层次.xlsx", self.folder/"新项目.aproj"
        self.call("export",src)
        with zipfile.ZipFile(src) as z:
            xml = ET.fromstring(z.read("xl/worksheets/sheet1.xml"))
            def cell(code):
                return "".join(xml.find('.//{*}c[@r="%s"]'%code).itertext())
            self.assertEqual([cell(c) for c in ["A4","A5","M5","A6","C6","D6","E6","F6","G6","H6","K6","M6","N9"]],
                             ["序号","1","5","2","","3",cell("E7"),cell("F7"),"","0.4","","1","3"])
            self.assertEqual(json.loads(cell("O6"))["phaseTask"]["id"],1)
            self.assertEqual(cell("I6"),"阶段")
            self.assertEqual(xml.find('.//{*}col[@min="15"]').get("hidden"),"1")
            self.assertIn("共 3 项任务",cell("A3"))
            self.assertEqual(xml.find('.//{*}row[@r="9"]').get("outlineLevel"),"2")
            self.assertEqual(xml.find('.//{*}outlinePr').get("summaryBelow"),"0")
            styles = ET.fromstring(z.read("xl/styles.xml")).find(".//{*}cellXfs")
            style = int(xml.find('.//{*}c[@r="B9"]').get("s"))
            self.assertEqual(styles[style].find("{*}alignment").get("indent"),"2")
        prior = self.path.read_bytes()
        self.assertEqual(self.call("merge",src)["changes"],[])
        self.assertEqual(prior,self.path.read_bytes())
        external = self.folder/"层次外发.xlsx"
        self.call("export",external,"--external")
        with zipfile.ZipFile(external) as z:
            contents = "".join(z.read(key).decode() for key in z.namelist())
            for hidden in ["phaseTask","装配负责人","内部备注","3FS, 4FF","排期选项"]:
                self.assertNotIn(hidden,contents)
            xml = ET.fromstring(z.read("xl/worksheets/sheet1.xml"))
            self.assertEqual([cell(c) for c in ["C6","D6","G6","H6","I6","K6"]],["","3","","0.4","阶段",""])
        self.assertEqual(self.invoke("import",src,dest)["tasks"],original)
        self.assertEqual(self.invoke("list",dest)["tasks"],original)
        added = self.invoke("import",src,self.path,"--append")["tasks"]
        self.assertEqual([t["id"] for t in added],[6,7,8,9,10])
        self.assertEqual([t["parentId"] for t in added],[None,None,7,7,9])
        self.assertEqual((added[1]["pred"],added[4]["pred"]),("8FS, 9FF","7SF"))
        self.assertEqual(self.call("list")["tasks"][:5],original)
        self.call("dissolve-phase",9)
        self.call("dissolve-phase",7)
        restored = self.task(7)
        self.assertNotIn("phaseSummary",restored)
        self.assertEqual((restored["owner"],restored["note"],restored["duration"],restored["pred"]),
                         ("装配负责人","内部备注",2,"8FS, 9FF"))

    def test_tree_workbook_summary_is_not_a_task_edit(self):
        self.batch([dict(op="add",title="生产",duration=7,start="2026-12-10",owner="甲",note="原说明",
                         progress=25,remaining=2,asof="2026-12-11",due="2026-12-23",blocked="内部原因",priority="高"),
                    dict(op="add",title="备料",parent=1,start="pending")])
        original = self.call("list")["tasks"]
        sheet = self.returned_workbook({})
        with zipfile.ZipFile(sheet) as z:
            xml = ET.fromstring(z.read("xl/worksheets/sheet1.xml"))
            def cell(code):
                return "".join(xml.find('.//{*}c[@r="%s"]'%code).itertext())
            self.assertEqual([cell(c+"5") for c in "CDEFGKLOPQRS"],["","","待排"]+[""]*9)
        self.assertEqual(self.call("merge",sheet,"--dry-run")["changes"],[])
        self.assertEqual(self.invoke("import",sheet,self.folder/"恢复.aproj")["tasks"],original)
        changed = self.returned_workbook({"C5":"错填","D5":"3","H5":"78%","C6":"乙"})
        self.assertEqual([(c["id"],c["field"]) for c in self.call("merge",changed)["changes"]],[(2,"owner")])
        self.assertEqual(self.task(1),original[0])
        self.assertEqual(self.task(2)["owner"],"乙")

    def test_tree_workbook_legacy_dates_are_not_edits(self):
        self.batch([dict(op="add",title="组装",duration=4,priority="高"),
                    dict(op="add",title="安装",parent=1),
                    dict(op="add",title="收货",pred="1FS")])
        self.assertEqual(self.task(3)["start"],"2026-12-08")
        # A 2.16.2 recipient saw the original four days on row 5.
        legacy = {"D5":"4","F5":"2026-12-10","I5":"未开始","L5":"自动",
                  "O5":'{"buffers":[],"priority":"高"}',"E7":"2026-12-11","F7":"2026-12-11"}
        sheet = self.returned_workbook(legacy)
        unchanged = self.path.read_bytes()
        self.assertEqual(self.call("merge",sheet)["changes"],[])
        self.assertEqual(self.path.read_bytes(),unchanged)
        self.assertEqual(self.invoke("import",sheet,self.folder/"旧表.aproj")["tasks"],self.call("list")["tasks"])
        edited = self.returned_workbook(dict(legacy,C7="乙",E7="2026-12-14"))
        changes = self.call("merge",edited,"--dry-run")["changes"]
        self.assertEqual([(c["field"],c["value"]) for c in changes],[("owner","乙"),("start","2026-12-14")])
        self.assertEqual(changes[1]["base"],"2026-12-11")
        # A new workbook really changed if the recipient chose December 11.
        changed = self.returned_workbook({"E7":"2026-12-11"})
        self.assertEqual(self.call("merge",changed,"--dry-run")["changes"][0]["base"],"2026-12-08")

    def test_external_outline_columns(self):
        source = self.folder / "结构.csv"
        source.write_text("编号,任务名称,父任务编号\n20,收尾,\n51,打包,20\n")
        data = self.invoke("import",source,"--dry-run")["tasks"]
        self.assertEqual([t["parentId"] for t in data],[None,1])
        head = "序号,任务名称,固定ID,父任务ID\n"
        source.write_text(head+"1,收尾,100,\n2,打包,,100\n")
        data = self.invoke("import",source,"--dry-run")["tasks"]
        self.assertEqual((data[1]["id"],data[1]["parentId"]),(101,100))
        for rows in ["1,A,2,\n2,B,2,\n","1,A,0,\n","1,A,2,5\n","1,A,3,3\n","1,A,2,3\n2,B,3,2\n"]:
            source.write_text(head+rows)
            self.invoke("import",source,"--dry-run",ok=False)

        source.write_text(head+"1,A,2,3\n2,B,3,\n")
        preview=self.invoke("import",source,"--dry-run")
        self.assertEqual([(t["id"],t["parentId"]) for t in preview["tasks"]],[(3,None),(2,3)])
        self.assertTrue(all(m["reordered"] for m in preview["mapping"]))

    def test_import_manual_mapping_and_date_modes(self):
        src = self.folder/"手动.tsv"
        src.write_text("计划\t日历\t其他\t前置\n支持\t20261207\tN\t\n评审\t2026/12/15\tT\t1FS",encoding="utf-16")
        args = ("import",src,"--dry-run","--header","1","--columns","title,start,-,pred")
        result = self.invoke(*args)
        self.assertEqual(result["tasks"][1]["start"],"2026-12-08")
        self.assertTrue(result["warnings"])
        self.assertEqual(self.invoke(*args,"--dates","keep")["tasks"][1]["start"],"2026-12-15")
        self.assertEqual(self.invoke(*args,"--dates","reflow")["tasks"][0]["earliest"],"auto")

    def test_milestone_end(self):
        self.call("add","--title","节点","--duration",0)
        self.call("update",1,"--end","2026-12-11")
        self.assertEqual(self.task(1)["start"],"2026-12-11")
        self.assertEqual(self.task(1)["duration"],0)

    def test_layout_and_preview(self):
        self.batch([dict(op="add",title="样机"),dict(op="add",title="出货",pred="1FS")])
        old = self.path.read_bytes()
        original = self.call("layout")["layout"]
        ops = [dict(op="layout",view="table",columns="id,title,phase,owner",density="standard",
                    widths="title=300,owner=99",split=63,scale="week",links=False),
               dict(op="update",id=1,duration=3)]
        dry = self.batch(ops,"--dry-run")
        self.assertEqual(self.path.read_bytes(),old)
        impact = dry["impact"]
        self.assertEqual(impact["beforeLayout"],original)
        self.assertEqual(impact["beforeEnd"],"2026-12-08")
        self.assertEqual(impact["afterEnd"],"2026-12-10")
        self.assertEqual(impact["calendarDays"],2)
        self.assertEqual([(t["id"],t["direct"]) for t in impact["shifted"]],[(1,True),(2,False)])
        self.assertEqual(self.batch(ops)["impact"],impact)
        style = self.call("layout")["layout"]
        self.assertEqual(style["tableColumns"],["id","title","phase","owner"])
        self.assertEqual(style["widths"]["owner"],99)
        self.assertFalse(style["links"])
        switched = self.call("layout","--view","gantt","--columns","id,title,progress","--widths","title=auto")["layout"]
        self.assertEqual(switched["tableColumns"],style["tableColumns"])
        self.assertEqual(switched["widths"],{"owner":99})
        self.assertEqual(self.call("layout","--reset")["layout"],original)

    def test_movable_title_both_views_and_legacy_layout(self):
        self.call("add", "--title", "样机")
        self.call("layout","--columns","id,owner,title,end,start","--widths","end=94")
        self.call("layout","--view","table","--columns","id,actual,progress,title,remaining")
        layout = self.call("layout")["layout"]
        self.assertEqual(layout["ganttColumns"],["id","owner","title","end","start"])
        self.assertEqual(layout["tableColumns"],["id","actual","progress","title","remaining"])
        saved = json.loads(self.path.read_text())
        self.assertEqual(saved["layout"]["tableColumns"],["id","title","progress"])
        self.assertEqual(saved["trackingLayout"]["tableColumns"],["id","title","actual","progress","remaining"])
        self.assertEqual(saved["layout"]["ganttColumns"],["id","title","owner","end","start"])
        self.call("update","1","--actual","2026-12-08")
        self.assertEqual(self.call("layout")["layout"],layout)
        self.assertEqual(self.call("layout","--view","gantt")["layout"]["widths"], {"end":94})
        self.assertEqual(self.task(1)["title"],"样机")

    def test_invalid_layout_rolls_back(self):
        before = self.path.read_bytes()
        for patch in [dict(columns="id,owner"),dict(columns="id,title,id"),dict(columns="title,id,owner"),
                      dict(columns="id,start,title,title"),dict(widths="owner=12"),
                      dict(split=1),dict(scale="year"),dict(columns="id,title,unknown"),
                      dict(density="bad"),dict(view="default"),dict(links="no")]:
            self.batch([dict(op="add",title="预备"),dict(op="layout",**patch)],ok=False)
        self.assertEqual(before,self.path.read_bytes())

    def test_compact_preview(self):
        self.batch([dict(op="add",title="首项"),dict(op="add",title="末项",pred="1")])
        original = self.path.read_bytes()
        result = self.batch([dict(op="move",id=2,before=1),dict(op="update",id=1,duration=4)],
                            "--dry-run","--summary")
        self.assertNotIn("tasks",result)
        self.assertFalse(result["saved"])
        self.assertEqual(result["impact"]["moved"],[{"id":2,"before":2,"after":1}])
        self.assertEqual(result["impact"]["shifted"][0]["after"],["2026-12-11","2026-12-11"])
        self.assertEqual(self.path.read_bytes(),original)

    def test_summary_bounds_large_dependency_lists(self):
        ops = [dict(op="add", title=f"任务 {i}", pred=str(i) if i else "") for i in range(180)]
        added = self.batch(ops,"--summary")
        self.assertTrue(added["truncated"])
        self.assertEqual(added["impact"]["counts"]["added"],180)
        self.assertEqual(len(added["ids"]),20)
        check = self.call("check","--summary")
        self.assertEqual(check["criticalCount"],180)
        self.assertEqual(len(check["criticalIDs"]),20)
        short = self.call("impact",1,"--duration",4,"--summary")
        full = self.call("impact",1,"--duration",4)
        self.assertTrue(short["truncated"])
        self.assertEqual(short["impact"]["counts"]["linked"],179)
        self.assertEqual(len(full["impact"]["shifted"]),180)
        self.assertEqual(short["impact"]["shifted"],full["impact"]["shifted"][:20])
        self.assertEqual(self.task(1)["duration"],1)

    def test_finish_constraints_resize(self):
        self.batch([
            dict(op="add",title="装配",duration=5),
            dict(op="add",title="交接",start="2026-12-11"),
            dict(op="add",title="联调",pred="1FF",duration=2),
            dict(op="add",title="轮班",pred="2SF",duration=2),
            dict(op="add",title="验收",pred="3FS,4FS",duration=0)
        ])
        for n in (3,4):
            old = self.path.read_bytes()
            self.call("update",n,"--end","2026-12-10",ok=False)
            self.call("update",n,"--end","2026-12-13",ok=False)
            self.assertEqual(self.path.read_bytes(),old)
            self.call("update",n,"--end","2026-12-14")
            task = self.task(n)
            self.assertEqual((task["start"],task["end"],task["duration"]),("2026-12-10","2026-12-14",3))
        self.assertEqual(self.task(5)["start"],"2026-12-15")
        self.call("update",1,"--duration",8)
        self.assertEqual(self.task(3)["end"],"2026-12-16")
        self.assertEqual(self.task(5)["start"],"2026-12-17")

    def test_mixed_links_and_workday_exceptions(self):
        self.batch([
            dict(op="calendar",holidays="2026-12-14",workdays="2026-12-12"),
            dict(op="add",title="硬件",duration=4),
            dict(op="add",title="软件",start="2026-12-11",duration=2),
            dict(op="add",title="联调",pred="1SS+1,2FF+1",duration=2),
            dict(op="add",title="交付",pred="1FS,3FF",duration=0),
            dict(op="add",title="主动等待",pred="1FS,2FF-2",duration=2)
        ])
        self.assertEqual(self.task(3)["start"],"2026-12-12")
        self.call("update",3,"--end","2026-12-17")
        self.assertEqual(self.task(3)["duration"],4)
        self.assertEqual(self.task(4)["end"],"2026-12-17")
        self.call("update",5,"--end","2026-12-16")
        self.assertEqual(self.task(5)["earliest"],"auto")
        self.call("update",3,"--start","auto")
        self.assertEqual(self.task(3)["end"],"2026-12-15")

    def returned_workbook(self, edits):
        sheet = self.folder / "项目回填.xlsx"
        self.call("export",sheet,"--force")
        with zipfile.ZipFile(sheet) as z:
            contents = {n:z.read(n) for n in z.namelist()}
        key = "xl/worksheets/sheet1.xml"
        xml = ET.fromstring(contents[key])
        for ref, text in edits.items():
            cell = xml.find(f'.//{{*}}c[@r="{ref}"]')
            self.assertIsNotNone(cell, ref)
            namespace = cell.tag.rsplit("}",1)[0]+"}"
            for child in list(cell):
                cell.remove(child)
            if isinstance(text,tuple):
                formula, value = text
                cell.set("t","e" if value == "#VALUE!" else "str")
                ET.SubElement(cell,namespace+"f").text = formula
                if value is not None:
                    ET.SubElement(cell,namespace+"v").text = value
            else:
                cell.set("t","inlineStr")
                ET.SubElement(ET.SubElement(cell,namespace+"is"),namespace+"t").text = text
        contents[key] = ET.tostring(xml,encoding="utf-8",xml_declaration=True)
        with zipfile.ZipFile(sheet,"w") as z:
            for name,data in contents.items():
                z.writestr(name,data)
        return sheet

    def test_excel_reconcile_visible_fields_and_pending_finish(self):
        self.path = self.folder / "待排任务.aproj"
        self.call("init","--name","交付","--start","2026-12-07","--project-type","agile")
        self.call("add","--title","确认","--duration",2)
        self.call("add","--title","验证")
        sheet = self.returned_workbook({"R5":"2026-12-11","S5":"等样机","F5":"2026-12-10","C5":"乙","I6":"已完成"})
        original = self.path.read_bytes()
        preview = self.call("merge",sheet,"--dry-run")
        self.assertEqual({c["field"] for c in preview["changes"]},{"owner","start","end","status","progress","due","blocked"})
        self.call("merge",sheet,"--use","1.owner,1.end",ok=False)
        self.assertEqual(original,self.path.read_bytes())
        self.call("merge",sheet)
        first = self.task(1)
        self.assertEqual((first["start"],first["end"],first["owner"],first["due"],first["blocked"]),
                         ("2026-12-09","2026-12-10","乙","2026-12-11","等样机"))
        self.assertEqual(self.task(2)["progress"],100)
        self.assertFalse(self.call("merge",sheet)["changes"])

    def test_excel_completion_retains_new_local_changes_by_default(self):
        self.call("add","--title","联调","--progress",40,"--remaining",2,"--asof","2026-12-08")
        fields = self.call("fields")["fields"]
        fields.update(statesByName={"已完成":"已验收"})
        self.call("fields","--set","-",payload=fields)
        sheet = self.returned_workbook({"I5":"已验收"})
        self.call("update",1,"--remaining",3,"--blocked","等待复测")
        before = self.path.read_bytes()
        diff = self.call("merge",sheet)
        self.assertFalse(diff["saved"])
        self.assertEqual({x["field"] for x in diff["changes"]},{"status","progress","blocked","remaining","asof"})
        self.assertTrue(all(x["conflict"] for x in diff["changes"]))
        self.call("merge",sheet,"--use","1.status",ok=False)
        self.assertEqual(before,self.path.read_bytes())
        self.call("merge",sheet,"--use","1.status,1.progress,1.remaining,1.asof,1.blocked")
        task = self.task(1)
        self.assertEqual((task["progress"],task.get("blocked"),task["remaining"],task["asof"]),(100,None,None,None))

    def test_excel_uncached_or_broken_formulas_cannot_clear_values(self):
        self.call("add","--title","检查","--owner","甲","--blocked","等复测","--due","2026-12-18","--note","保留")
        sheet = self.returned_workbook({"C5":("A9",None),"K5":("A1+B1","#VALUE!"),
                                        "R5":("TODAY()",None),"S5":("A8",None),"J5":('="验证"',"验证")})
        before = self.path.read_bytes()
        preview = self.call("merge",sheet,"--dry-run")
        warns = {c["field"] for c in preview["changes"] if c["conflict"] and c.get("warning")}
        self.assertEqual(warns,{"owner","note","due","blocked"})
        self.call("merge",sheet,"--use","1.phase,1.owner",ok=False)
        self.assertEqual(before,self.path.read_bytes())
        self.call("merge",sheet)
        task = self.task(1)
        self.assertEqual((task["phase"],task["owner"],task["note"],task["due"],task["blocked"]),
                         ("验证","甲","保留","2026-12-18","等复测"))

    def test_excel_invalid_progress_or_dates_only_block_related_edits(self):
        self.path = self.folder / "待排回填.aproj"
        self.call("init","--name","测试","--start","2026-12-07","--project-type","agile")
        self.call("add","--title","验证","--duration",2,"--progress",40,"--blocked","等样机")
        sheet = self.returned_workbook({"C5":"乙","D5":"3","F5":"2026-12-32","H5":"99.5%","I5":"已完成"})
        preview = self.call("merge",sheet,"--dry-run")
        blocked = {x["field"]:x["warning"] for x in preview["changes"] if x.get("warning")}
        self.assertEqual(set(blocked),{"duration","end","progress","status"})
        self.assertIn("99.5%",blocked["progress"])
        self.assertIn("2026-12-32",blocked["end"])
        self.call("merge",sheet,"--use","1.progress,1.status",ok=False)
        self.call("merge",sheet)
        task = self.task(1)
        self.assertEqual((task["owner"],task["duration"],task["start"],task["progress"],task["blocked"]),
                         ("乙",2,None,40,"等样机"))

    def test_excel_reused_names_never_redirect_to_a_different_id(self):
        self.call("add","--title","复核","--progress",40)
        schema = self.call("fields")["fields"]
        schema.update(statesByName={"已完成":"验收通过"},columns=[
            dict(id="field-part",kind="single",name="类型",options=[dict(id="a",name="甲"),dict(id="b",name="乙")])])
        self.call("fields","--set","-",payload=schema)
        sheet = self.returned_workbook({"C5":"丙","I5":"验收通过","U5":"甲"})
        schema.update(statesByName={"已完成":"已交付"},business=[dict(id="hold",name="验收通过")])
        schema["columns"][0]["options"] = [dict(id="a",name="改名"),dict(id="b",name="甲")]
        self.call("fields","--set","-",payload=schema)
        preview = self.call("merge",sheet,"--dry-run")
        self.assertEqual({c["field"] for c in preview["changes"] if c.get("warning")},{"status","field-part"})
        self.call("merge",sheet,"--use","1.status",ok=False)
        self.call("merge",sheet,"--use","1.field-part",ok=False)
        self.call("merge",sheet)
        task = self.task(1)
        self.assertEqual((task["progress"],task.get("businessState"),task.get("values"),task["owner"]),(40,None,None,"丙"))

    def test_excel_does_not_claim_an_impossible_start(self):
        self.call("add","--title","备料","--duration",3)
        self.call("add","--title","装配","--pred",1)
        sheet = self.returned_workbook({"C6":"乙","E6":"2026-12-07"})
        original = self.path.read_bytes()
        preview = self.call("merge",sheet,"--dry-run")
        self.assertTrue(next(c for c in preview["changes"] if c["field"]=="start")["warning"])
        self.call("merge",sheet,"--use","2.start",ok=False)
        self.assertEqual(self.path.read_bytes(),original)
        self.call("merge",sheet)
        task = self.task(2)
        self.assertEqual((task["owner"],task["start"],task["earliest"]),("乙","2026-12-10","auto"))
        # A coordinated change to both rows can make a formerly blocked date exact.
        sheet = self.returned_workbook({"D5":"1","E6":"2026-12-08"})
        self.call("merge",sheet)
        self.assertEqual(self.task(2)["start"],"2026-12-08")

    def test_excel_preserves_unrelated_edits_when_actual_conflicts(self):
        self.call("add","--title","验证","--progress",40)
        sheet = self.returned_workbook({"C5":"乙","I5":"未开始"})
        self.call("update",1,"--actual","2026-12-08")
        preview = self.call("merge",sheet,"--dry-run")
        self.assertTrue(next(c for c in preview["changes"] if c["field"]=="status")["conflict"])
        self.call("merge",sheet,"--use","1.owner")
        task = self.task(1)
        self.assertEqual((task["progress"],task["actual"],task["owner"]),(100,"2026-12-08","乙"))

    def test_excel_progress_checks_locally_changed_business_state(self):
        self.call("add","--title","确认","--progress",40)
        schema = self.call("fields")["fields"]
        schema.update(business=[dict(id="review",name="暂停")])
        self.call("fields","--set","-",payload=schema)
        sheet = self.returned_workbook({"H5":"100%"})
        self.call("update",1,"--status","暂停")
        before = self.path.read_bytes()
        diff = self.call("merge",sheet)
        self.assertEqual({c["field"] for c in diff["changes"] if c["conflict"]},{"progress","status"})
        self.assertEqual(before,self.path.read_bytes())
        self.call("merge",sheet,"--use","1.progress",ok=False)
        self.call("merge",sheet,"--use","1.progress,1.status")
        self.assertEqual(self.task(1)["progress"],100)

    def test_merge_three_way_with_deleted_row(self):
        self.batch([dict(op="add",title="设计",owner="甲",duration=3),
                    dict(op="add",title="评审",duration=0,pred="1FF"),dict(op="add",title="记录")])
        sheet = self.folder/"回填.xlsx"
        self.call("export",sheet)
        self.assertFalse(self.call("merge",sheet)["saved"])
        self.call("update",1,"--owner","丙")
        self.call("move",2,"--before",1)
        with zipfile.ZipFile(sheet) as z:
            contents = {n:z.read(n) for n in z.namelist()}
        key = "xl/worksheets/sheet1.xml"
        xml = ET.fromstring(contents[key])
        xml.find('.//{*}c[@r="C5"]/{*}is/{*}t').text="乙"
        xml.find('.//{*}c[@r="D5"]/{*}v').text="5"
        data=xml.find('{*}sheetData')
        data.remove(data.find('{*}row[@r="7"]'))
        def save():
            contents[key]=ET.tostring(xml,encoding="utf-8",xml_declaration=True)
            with zipfile.ZipFile(sheet,"w") as z:
                for n,blob in contents.items(): z.writestr(n,blob)
        save()
        before=self.path.read_bytes()
        diff=self.call("merge",sheet,"--dry-run")
        self.assertEqual([x["field"] for x in diff["changes"]],["owner","duration"])
        self.assertTrue(diff["changes"][0]["conflict"])
        self.assertEqual(self.path.read_bytes(),before)
        self.call("merge",sheet)
        self.assertEqual((self.task(1)["owner"],self.task(1)["duration"],self.task(1)["row"]),("丙",5,2))
        self.assertEqual(self.task(3)["title"],"记录")
        self.assertEqual(self.task(2)["pred"],"1FF")
        self.assertFalse(self.call("merge",sheet)["saved"])
        self.call("merge",sheet,"--use","1.owner")
        self.assertEqual(self.task(1)["owner"],"乙")
        xml.find('.//{*}c[@r="M5"]/{*}is/{*}t').text=""
        save()
        self.call("merge",sheet,ok=False)

    def test_completion_forecast_and_insights(self):
        self.batch([dict(op="add",title="装配",duration=3,owner="陆",progress=20),
                    dict(op="add",title="包装",pred="1FS",duration=2),
                    dict(op="add",title="检查",owner="陆",duration=3),
                    dict(op="add",title="交付",pred="2FF,3FF",duration=0)])
        self.call("update",1,"--remaining",4,"--asof","2026-12-09")
        self.assertEqual(self.task(1)["end"],"2026-12-09")
        self.assertEqual(self.task(1)["forecast"],"2026-12-14")
        self.assertEqual(self.task(4)["forecast"],"2026-12-16")
        plan=self.call("insights","--task",2,"--date","2026-12-09","--deadline","2026-12-10","--milestone",4)
        self.assertEqual(plan["compression"],[1,2])
        self.assertEqual(plan["overlap"][0]["workdays"],3)
        self.assertEqual(plan["unlocks"]["1"],[2])
        self.assertEqual(plan["latest"][0]["margin"],-1)
        self.call("update",3,"--actual","2026-12-08")
        self.assertEqual(self.task(3)["progress"],100)
        self.call("update",3,"--progress",0,ok=False)
        xlsx=self.folder/"执行.xlsx"
        self.call("export",xlsx)
        self.assertEqual(self.invoke("import",xlsx,"--dry-run")["tasks"],self.call("list")["tasks"])
        self.assertEqual(self.call("merge",xlsx)["changes"],[])
        self.call("update",1,"--actual","2026-12-10")
        self.assertIsNone(self.task(1)["remaining"])
        self.assertEqual(self.task(4)["forecast"],"2026-12-14")
        self.assertEqual(self.task(3)["actual"],"2026-12-08")

    def test_paste_hierarchy_link_operations(self):
        text=self.folder/"清单.txt"
        text.write_text("试产\n  装配\n  返修\n  入库\n交付")
        self.call("outline",text)
        self.assertEqual(self.task(4)["parentId"],1)
        original = self.path.read_bytes()
        self.call("adjust","1,2","--by","+1",ok=False)
        self.call("chain","1,2",ok=False)
        self.assertEqual(self.path.read_bytes(),original)
        self.call("chain","4,2,5")
        self.call("splice",3,"--from",2,"--to",4)
        self.assertEqual((self.task(3)["pred"],self.task(4)["pred"]),("2FS","3FS"))
        self.call("adjust","2,3,4","--by","+1")
        self.assertEqual(self.task(2)["duration"],2)
        self.call("adjust","2,3,4","--by","-2",ok=False)
        self.call("update",2,"--start","+2天")
        self.assertEqual(self.task(2)["start"],"2026-12-09")

    def test_phase_pdf_uses_summary_in_both_editions(self):
        import re
        self.batch([
            dict(op="add",title="外部准备",progress=100),
            dict(op="add",title="总装阶段",phase="试制 / 模块",owner="旧负责人",progress=89,duration=97,pred="1SS",due="2027-09-28"),
            dict(op="add",title="安装阶段",parent=2,progress=79,duration=98,owner="停用负责人"),
            dict(op="add",title="甲部件",parent=3,duration=3,owner="叶子甲",progress=60),
            dict(op="add",title="乙部件",parent=2,duration=2,owner="叶子乙",progress=20),
            dict(op="add",title="交接",pred="2FS"),
            dict(op="add",title="待分配阶段",owner="临时负责人",progress=99,duration=96),
            dict(op="add",title="待排任务",parent=7,start="pending")])
        before=self.path.read_bytes()
        for external in (False,True):
            pdf=self.folder/("对外.pdf" if external else "计划.pdf")
            self.call("export",pdf,*(["--external"] if external else []))
            if os.name=="nt":
                # The Windows renderer embeds searchable UTF-16 text alongside its glyph outlines.
                import zlib
                data=pdf.read_bytes()
                labels=[]
                for m in re.finditer(rb"/Filter /FlateDecode /Length (\d+) >>\s*stream\r?\n",data):
                    content=zlib.decompress(data[m.end():m.end()+int(m[1])])
                    labels.extend(bytes.fromhex(h.decode()).decode("utf-16-be") for h in re.findall(rb"<([0-9A-F]+)> Tj",content))
                text="".join(labels)
            else:
                script='ObjC.import("PDFKit"); function run(args){return ObjC.unwrap($.PDFDocument.alloc.initWithURL($.NSURL.fileURLWithPath(args[0])).string)}'
                text=subprocess.check_output(["/usr/bin/osascript","-l","JavaScript","-e",script,str(pdf)],text=True,timeout=12)
            text="".join(text.split())
            for shown in ("2总装阶段3天2026-12-072026-12-0940%","3安装阶段3天2026-12-072026-12-0960%",
                          "7待分配阶段—待排—0%","6交接1天2026-12-102026-12-102FS","试制3天","模块3天"):
                self.assertIn(shown,text)
            for hidden in ("旧负责人","停用负责人","临时负责人","89%","79%","99%","97天","98天","96天","1SS","2027-09-28"):
                self.assertNotIn(hidden,text)
            for name in ("叶子甲","叶子乙","责任人"):
                self.assertEqual(name in text,not external)
        self.assertEqual(self.path.read_bytes(),before)

    def test_external_workbook_excludes_hidden_details(self):
        self.batch([dict(op="add",title="外发节点",duration=0,owner="测试私密姓名",note="绝密备注"),
                    dict(op="baseline",set="内部专用基线")])
        external=self.folder/"外发.xlsx"
        self.call("export",external,"--external")
        with zipfile.ZipFile(external) as z:
            text="".join(z.read(n).decode("utf8") for n in z.namelist())
        for hidden in ["测试私密姓名","绝密备注","内部专用基线","责任人","任务描述","AP22 "]:
            self.assertNotIn(hidden,text)
        self.assertIn("外发节点",text)
        self.assertEqual(self.task(1)["note"],"绝密备注")
        self.call("merge",external,ok=False)
        self.call("export",self.folder/"简报.pdf","--brief")
        self.call("export",self.folder/"汇报.pdf","--external")
        self.batch([dict(op="add",title=f"项目{i}",duration=0) for i in range(18)])
        self.call("export",self.folder/"超页.pdf","--brief",ok=False)
        self.call("export",self.folder/"选择.pdf","--brief","--ids","1,2,3")

    def test_proposal_scope_groups_and_effects(self):
        self.batch([dict(op="add",title="源",note="私密",duration=2),
                    dict(op="add",title="目标",duration=3,pred="1"),
                    dict(op="add",title="后续",duration=1,pred="2")])
        context=self.call("context","--ids","2")["context"]
        self.assertEqual([t["id"] for t in context["tasks"]],[1,2])
        self.assertNotIn("私密",str(context))
        self.assertTrue(all("note" not in t and "successors" not in t for t in context["tasks"]))
        def payload(op):
            return dict(groups=[dict(name="试算",operations=[op])])
        base=self.path.read_bytes()
        for op in [dict(op="update",id=2,owner="王"),dict(op="delete",id=2),dict(op="update",id=1,duration=7),
                   dict(op="update",id=2,actual="2026-12-15"),dict(op="update",id=2,duration=True)]:
            self.call("review","-","--ids","2","--apply",payload=payload(op),ok=False)
        groups=dict(groups=[dict(name="工期",operations=[dict(op="update",id=2,duration=4)]),
                         dict(name="改名",operations=[dict(op="update",id=2,title="收尾")])])
        args=["-","--ids","2","--columns","duration,title"]
        preview=self.call("review",*args,payload=groups)
        self.assertFalse(preview["saved"])
        self.assertEqual([s["id"] for s in preview["impact"]["shifted"] if not s["direct"]],[3])
        self.assertEqual(self.path.read_bytes(),base)
        self.call("review",*args,"--groups",1,"--apply",payload=groups)
        self.assertEqual(self.task(2)["duration"],4)
        self.assertEqual(self.task(2)["title"],"目标")
        self.assertEqual(self.task(3)["start"],"2026-12-15")
        self.call("review","-","--ids","2","--columns","actual","--apply",
                  payload=payload(dict(op="update",id=2,actual="2026-12-14")),ok=False)
        self.assertEqual(self.task(2)["progress"],0)

    def test_proposal_insertion_references_and_hidden_writes(self):
        self.batch([dict(op="add",title="总装"),dict(op="add",title="部件",parent=1),dict(op="add",title="评审")])
        self.call("review","-","--ids","1","--columns","phase","--apply",
                  payload=[dict(op="update",id=1,phase="不允许整组换阶段")],ok=False)
        groups=[dict(name="增设任务",operations=[dict(op="insert",after=1,title="复检",pred="1FS")]),
                dict(name="非必要",operations=[dict(op="add",after=1,title="额外")]),
                dict(name="接入",operations=[dict(op="update",id=3,pred="4FS")])]
        args=["-","--ids","1,3","--columns","title,pred"]
        self.call("review",*args,payload=groups,ok=False)
        self.call("review",*args,"--allow-insert","--apply",payload=[dict(op="update",id=1,title="直接改阶段")],ok=False)
        reply=self.call("review",*args,"--allow-insert","--groups",1,"--apply",payload=groups)
        self.assertEqual(len(reply["groups"]),2)
        self.assertEqual(self.task(3)["pred"],"4FS")
        self.assertEqual(self.task(4)["title"],"复检")
        self.assertEqual(self.call("check")["count"],4)

    def test_proposal_interleaved_dependencies_apply_in_source_order(self):
        self.call("add","--title","原始","--note","这句不能泄露")
        self.assertNotIn("这句不能泄露",str(self.call("context","--ids","1","--columns","note")))
        groups = [dict(name="前置插入", operations=[dict(op="insert",after=1,title="新增")]),
                  dict(name="独立修改", operations=[dict(op="update",id=1,title="中间值")]),
                  dict(name="关联修改", operations=[dict(op="update",id=2,title="已关联"),
                                             dict(op="update",id=1,title="末值")])]
        args=["-","--ids","1","--columns","title","--allow-insert"]
        preview = self.call("review",*args,payload=groups)
        self.assertEqual(len(preview["groups"]),2)
        self.assertEqual(self.task(1)["title"],"原始")
        self.call("review",*args,"--apply",payload=groups)
        self.assertEqual(self.task(1)["title"],"末值")
        self.assertEqual(self.task(2)["title"],"已关联")

    def test_merge_finish_dependencies_and_original_bytes(self):
        self.call("add","--title","装配","--progress",30,"--remaining",2,"--asof","2026-12-07")
        # A user can have the same legacy project in compact rather than pretty JSON.
        self.path.write_text(json.dumps(json.loads(self.path.read_bytes()),ensure_ascii=False))
        sheet=self.folder/"修改进度.xlsx"
        self.call("export",sheet)
        self.assertEqual(self.call("merge",sheet)["changes"],[])
        self.call("update",1,"--owner","本机")
        with zipfile.ZipFile(sheet) as z:
            contents = {n:z.read(n) for n in z.namelist()}
        key = "xl/worksheets/sheet1.xml"
        xml = ET.fromstring(contents[key])
        xml.find('.//{*}c[@r="O5"]/{*}is/{*}t').text="2026-12-12"
        contents[key]=ET.tostring(xml,encoding="utf-8",xml_declaration=True)
        with zipfile.ZipFile(sheet,"w") as z:
            for name,data in contents.items():
                z.writestr(name,data)
        before=self.path.read_bytes()
        diff=self.call("merge",sheet,"--dry-run")
        self.assertEqual({x["field"] for x in diff["changes"]},{"actual","progress","status","remaining","asof"})
        self.call("merge",sheet,"--use","1.actual",ok=False)
        self.assertEqual(before,self.path.read_bytes())
        self.call("merge",sheet)
        task=self.task(1)
        self.assertEqual([task[k] for k in ["owner","progress","actual","remaining","asof"]],
                         ["本机",100,"2026-12-12",None,None])
        self.assertEqual(self.call("merge",sheet)["changes"],[])
    def test_nonwork_actual_finish_and_readiness(self):
        self.call("project","--start","2026-12-05")
        self.batch([dict(op="add",title="上游",duration=2,actual="2026-12-12"),
                    dict(op="add",title="下游",pred="1FS"),
                    dict(op="add",title="同步验收",duration=0,pred="1FF"),
                    dict(op="add",title="提前检查",duration=0,pred="1FF-1"),
                    dict(op="add",title="等待核实",progress=100),
                    dict(op="add",title="待确认项",pred="5")])
        self.assertEqual(self.task(1)["actual"],"2026-12-12")
        self.assertEqual([self.task(i)["forecast"] for i in [2,3,4]],["2026-12-14","2026-12-14","2026-12-11"])
        friday=self.call("insights","--date","2026-12-11","--task",1)
        self.assertIn("休息日",friday["wait"][0][2])
        self.assertEqual(friday["ready"],[4])
        self.assertIn("6",friday["verify"])
        monday=self.call("insights","--date","2026-12-14")
        self.assertEqual(monday["ready"],[2,3,4])
        self.assertNotIn("1",monday["unlocks"])
        self.assertEqual(self.task(1)["end"],"2026-12-08")

    def test_tracking_layout_keeps_earlier_file_formats_readable(self):
        self.call("add","--title","装配")
        self.call("layout","--columns","id,title,remaining,start","--widths","title=240,remaining=101,actual=110")
        style=self.call("layout","--view","table","--columns","id,title,actual,end")["layout"]
        for version in (1,2):
            if version==2:
                self.call("add","--parent",1,"--title","复检")
            data=json.loads(self.path.read_bytes())
            self.assertEqual(data["version"],version)
            self.assertEqual(data["layout"]["ganttColumns"],["id","title","start"])
            self.assertEqual(data["layout"]["tableColumns"],["id","title","end"])
            self.assertEqual(data["layout"]["widths"],{"title":240})
            self.assertEqual(data["trackingLayout"],style)
            self.assertEqual(self.call("layout")["layout"],style)
            sheet=self.folder/f"排版{version}.xlsx"
            self.call("export",sheet)
            self.assertEqual(self.call("merge",sheet,"--dry-run")["changes"],[])
        self.call("update",1,"--actual","2026-12-09")
        data=json.loads(self.path.read_bytes())
        self.assertEqual(data["version"],3)
        self.assertNotIn("trackingLayout",data)
        self.assertEqual(data["layout"],style)
        self.assertEqual(self.task(1)["actual"],"2026-12-09")

if __name__ == "__main__":
    unittest.main(verbosity=2)
