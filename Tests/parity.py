"""Exercise either desktop CLI against the same offline Mac reference data."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
EX = ROOT / "Examples"
DATA = ROOT / "Shared"
GOLD = DATA / "Expected.json"
FIXTURES = sorted([*EX.glob("*.aproj"), *(DATA / "Fixtures").glob("*.aproj")])
FIELDS = ("id", "row", "title", "owner", "note", "parentId", "depth", "phase", "pred", "rowPred",
          "start", "end", "duration", "progress", "status", "lane", "scheduling", "phaseSummary", "critical", "drivingPredecessors",
          "slackWorkdays", "actual", "remaining", "asof", "forecast", "due", "lateDays", "blocked")


class Parity(unittest.TestCase):
    maxDiff = 1800

    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="APlus parity ")
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        self.path = self.folder / "计划 A.aproj"
        self.env = dict(os.environ, APLUS_PROJECT_HOME=str(self.folder / "library"))

    def call(self, *args, data=None, ok=True):
        result = subprocess.run([CLI, *args], env=self.env, cwd=self.folder, capture_output=True,
                                input=json.dumps(data, ensure_ascii=False).encode() if data is not None else None,
                                timeout=40)
        self.assertEqual(result.returncode, 0 if ok else 1, result.stderr.decode(errors="replace"))
        value = json.loads(result.stdout if ok else result.stderr)
        self.assertIs(value["ok"], ok)
        return value

    def snapshot(self, path):
        values = self.call("list", path)
        self.assertEqual(values["revision"], hashlib.sha256(path.read_bytes()).hexdigest())
        summary = self.call("check", path, "--summary")
        view = {k: summary[k] for k in ("name", "start", "defaultStart", "end", "forecastEnd", "count",
                                         "nextId", "criticalIDs", "calendar", "visibleCaptions", "layout")}
        self.assertEqual(values["projectType"], summary["projectType"])
        if summary["projectType"] != "waterfall":
            view["projectType"] = summary["projectType"]
        view["tasks"] = [{k: row[k] for k in FIELDS if k in row} for row in values["tasks"]]
        return view

    def test_capabilities(self):
        reference = json.loads((DATA / "Capabilities.json").read_bytes())
        actual = self.call("capabilities")
        for key in ("format", "idField", "rowField", "projectTypes", "captions", "sync", "replay", "workspace","actions","localViews",
                    "proposal", "merge", "progressRules"):
            self.assertEqual(actual[key], reference[key])
        for group, commands in reference["commands"].items():
            self.assertLessEqual(set(commands), set(actual["commands"][group]), group)
        self.assertLessEqual(set(reference["insights"]), set(actual["insights"]))
        commands = {cmd for group in actual["commands"].values() for cmd in group}
        self.assertEqual(commands,{line.split()[0] for line in actual["actions"].values()})
        help_text = subprocess.check_output([CLI,"--help"],env=self.env,cwd=self.folder,timeout=20).decode()
        for name in commands:
            self.assertIn("aplus-project "+name,help_text)
        for term in ("取消星标","关闭星标","移除星标","去掉星标","取消收藏","取消标星","unstar"):
            matches = self.call("capabilities","--query",term)["matches"]
            self.assertIn("unstar FILE --dry-run",[row["example"] for row in matches])

        for term,feature in (("启动时继续上次工作","--resume"),("使用技巧提示","--tips"),
                             ("关键路径","--critical"),("依赖连线","--links"),("基线","--baseline")):
            examples = [row["example"] for row in self.call("capabilities","--query",term)["matches"]]
            for state in ("on","off"):
                self.assertTrue(any(feature+" "+state in line for line in examples),(term,state))

    def test_chinese_action_examples(self):
        # Run the published snippets, substituting only the documented placeholders.
        # Window launch is previewed here. Agent status needs the installed resources
        # and is exercised from the packaged app in the distribution tests.
        self.call("init",self.path,"--start","2026-12-07")
        self.call("batch",self.path,"-",data=[dict(op="add",title="任务"+str(i),duration=2) for i in range(1,7)])
        self.call("update",self.path,"3","--pred","1")
        self.call("baseline",self.path,"--set","准备稿")
        revision = self.call("--agent","update",self.path,"2","--owner","甲")["revision"]
        latest = str(self.call("history",self.path)["history"][0]["version"])
        self.call("views","create","清单","日历","--name","周会")
        self.call("templates","save",self.path,"模板名","--ids","1,2")
        self.call("templates","save",self.path,"模板名","--kind","layout")
        rules = self.folder/"library"/"import-columns.json"
        rules.write_text(json.dumps([dict(name="模板名",labels=["标题"],keys=["title"])]))
        view = dict(name="名称",mode="board",query=dict(filters=["open"]))
        self.call("workspace",self.path,"--personal","--put-view","-",data=view)
        revision = self.call("workspace",self.path,"--put-view","-",data=view)["revision"]
        self.call("export",self.path,"来源.xlsx")
        original = self.path.read_bytes()
        stages = self.folder/"阶段.aproj"
        self.call("init",stages,"--start","2026-12-07")
        self.call("batch",stages,"-",data=[dict(op="add",title="试制",phase="交付"),
                                          dict(op="add",title="装配",parent=1,duration=2)])
        stage_bytes = stages.read_bytes()
        changes = [dict(op="update",id=2,duration=5)]
        for label, example in self.call("capabilities")["actions"].items():
            with self.subTest(action=label, example=example):
                args = example.split()
                cmd = args[0]
                if cmd == "agent":
                    self.assertEqual(args, ["agent","status"])
                    continue
                if cmd == "open":
                    args.append("--dry-run")
                new = cmd in ("init","demo","import")
                values = {"FILE":"新项目.aproj" if new else self.path,"ID":"2","REVISION":revision,
                          "VERSION":latest if "--mark-read" in args else "2","日期":"2026-12-21",
                          "SOURCE.xlsx":"来源.xlsx","URL":"https://example.feishu.cn/base/Base123?table=previous",
                          "TABLE_URL":"https://example.feishu.cn/base/Base123?table=chosen"}
                if cmd in ("move-phase","dissolve-phase"):
                    values.update(FILE=stages,ID="1")
                if args[:2]==["sync","--tables"]:
                    # The shared FeishuBaseTests cover successful, authenticated directory reads.
                    # Never ask the real service for a test project's table names.
                    self.assertEqual(args,["sync","--tables","URL"])
                    reply = self.call("--agent","sync","--tables","https://example.feishu.cn/base/Base123",ok=False)
                    self.assertEqual(reply["code"],"feishu_signed_out")
                    self.assertFalse(reply.get("saved"))
                    continue
                if cmd=="views" and "create" in args:
                    values["周会"]="新组合"
                if cmd=="templates" and "save" in args:
                    values["模板名"]="新模板"
                payload = None
                if cmd=="create":
                    payload = dict(name="试排",tasks=[dict(title="准备")])
                elif cmd=="workspace":
                    if "--put-view" in args:
                        payload = dict(view,name="新筛选")
                    if "--set" in args:
                        payload = dict(positions={"2":{"x":40,"y":10}})
                    if "--query" in args:
                        payload = view["query"]
                elif cmd=="review":
                    payload = dict(groups=[dict(name="工期",operations=changes)])
                elif cmd in ("batch","impact"):
                    payload = changes
                elif cmd=="outline":
                    outline = self.folder/"标题.txt"
                    outline.write_text("新阶段\n  打样",encoding="utf-8")
                    values["-"]=outline
                reply = self.call("--agent",*[values.get(v,v) for v in args],data=payload)
                if "--append-to" in args:
                    self.assertEqual((reply["action"],reply["target"]),("append_table",values["TABLE_URL"]))
                    self.assertFalse(reply["remoteChecked"])
                if "--dry-run" in args:
                    self.assertFalse(reply.get("saved"))
        self.assertEqual(self.path.read_bytes(),original)
        self.assertEqual(stages.read_bytes(),stage_bytes)

    def test_personal_workspace_and_ai(self):
        self.call("init",self.path)
        self.call("--agent","add",self.path,"--title","资料","--owner","甲")
        original = self.path.read_bytes()
        self.assertTrue(self.call("--agent","star",self.path)["saved"])
        self.assertEqual(self.call("recent","--starred")["count"],1)
        self.call("recent","--remove",self.path)
        self.assertEqual(self.call("--agent","unstar",self.path)["changed"],1)
        self.assertEqual(self.call("recent","--starred")["count"],0)
        self.assertEqual(self.call("projects")["count"],1)
        self.call("recent","--add",self.path)
        self.assertEqual(self.call("recent")["count"],1)
        views = self.call("views","create","看板","甘特图","--name","周会","--pin")
        self.assertTrue(views["pinned"][0].startswith("pair/"))
        self.call("views","edit","周会","--axis","上下")
        self.assertEqual(self.call("views")["views"][-1]["axis"],"vertical")
        self.call("views","hide","周会")
        self.call("views","remove","周会")
        self.assertEqual(self.call("views")["pinned"],["list","board","table","free","chart","timeline","calendar"])
        self.call("settings","--appearance","dark","--resume","on","--tips","off","--dry-run")
        self.assertEqual(self.call("settings")["appearance"],"system")
        self.call("settings","--appearance","dark","--resume","on","--tips","off")
        prefs = self.call("settings")
        self.assertEqual((prefs["appearance"],prefs["resume"],prefs["tips"]),("dark",True,False))
        self.call("settings","--resume","off","--tips","invalid",ok=False)
        self.assertTrue(self.call("settings")["resume"])
        self.call("templates","save",self.path,"资料","--ids","1")
        self.assertEqual(self.path.read_bytes(),original)
        self.assertFalse(self.call("sync",self.path,"--unbind","--dry-run")["changed"])
        self.assertEqual(self.call("template",self.path,"资料")["ids"],[2])
        self.assertEqual(self.call("duplicate",self.path,"1")["ids"],[3])
        self.assertEqual(self.call("history",self.path,"--id","1","--field","owner")["count"],1)
        self.assertEqual(self.call("replay",self.path,"--from","1","--ai")["count"],1)

    def test_private_and_shared_view_with_same_name(self):
        self.call("init",self.path,"--project-type","agile")
        self.call("add",self.path,"--title","跟进")
        self.call("add",self.path,"--title","核对","--progress","100")
        note = {"id":"n1","x":20,"y":10,"text":"保留原便签"}
        position = {"1":{"x":150,"y":70}}
        self.call("workspace",self.path,"--set","-",data={"notes":[note],"positions":position})
        public = {"name":"例会","mode":"board","query":{"group":"owner"}}
        private = {"name":"例会","mode":"list","query":{"filters":["open"]}}
        self.call("workspace",self.path,"--put-view","-",data=public)
        original = self.path.read_bytes()
        history = self.call("history",self.path)["count"]
        local = ["workspace",self.path,"--personal"]
        self.assertFalse(self.call(*local,"--put-view","-","--dry-run",data=private)["saved"])
        self.assertEqual(self.call(*local)["viewNames"],[])
        self.call(*local,"--set","-",data={"positions":{}},ok=False)
        self.call(*local,"--put-view","-","--if-match","stale",data=private,ok=False)
        self.call(*local,"--put-view","-",data=private)
        self.assertEqual(self.call(*local,"--view","例会")["matchedCount"],1)
        self.assertEqual(self.call("workspace",self.path,"--view","例会")["matchedCount"],2)
        self.call(*local,"--put-view","-",data=dict(private,mode="calendar"))
        self.assertEqual(self.call(*local)["viewNames"],["例会"])
        self.call(*local,"--remove-view","例会")
        self.assertEqual(self.call(*local)["viewNames"],[])
        self.assertEqual(self.path.read_bytes(),original)
        self.assertEqual(self.call("history",self.path)["count"],history)
        shared = self.call("workspace",self.path,"--include-notes")["workspace"]
        self.assertEqual(shared["views"][0]["mode"],"board")
        self.assertEqual(shared["notes"],[note])
        self.assertEqual(shared["positions"],position)
        self.call("workspace",self.path,"--remove-view","例会")
        self.assertEqual(self.call("workspace",self.path)["viewNames"],[])

    def test_plans(self):
        expected = json.loads(GOLD.read_bytes())
        self.assertEqual(set(expected), {path.name for path in FIXTURES})
        for source in FIXTURES:
            with self.subTest(file=source.name):
                shutil.copyfile(source, self.path)
                self.assertEqual(self.snapshot(self.path), expected[source.name])
                self.assertEqual(source.read_bytes(), self.path.read_bytes())

    def test_create_and_move(self):
        spec = {"name": "排期", "start": "2026-12-14", "tasks": [
            {"title": "准备", "duration": 2}, {"title": "验收", "duration": 0, "pred": {"准备": "FF"}}]}
        before = self.call("create", "-", "--dry-run", data=spec)
        self.assertFalse(before["saved"])
        result = self.call("create", "-", data=spec)
        self.assertTrue(result["draft"])
        path = Path(result["file"])
        self.assertTrue(path.parent.samefile(self.folder / "library" / "Drafts"))
        self.assertEqual(result["tasks"], before["tasks"])
        self.assertEqual(self.call("history", path)["count"], 1)
        self.call("insert", path, "--before", "1", "--title", "补充")
        rows = self.call("list", path)["tasks"]
        self.assertEqual([(r["id"], r["row"]) for r in rows], [(3, 1), (1, 2), (2, 3)])
        self.assertEqual((rows[-1]["pred"], rows[-1]["rowPred"]), ("1FF", "2FF"))

    def test_project_fields_and_identity(self):
        shutil.copyfile(next(p for p in FIXTURES if p.name == "Fields.aproj"), self.path)
        located = self.call("locate", self.path, "--row", "2", "--name", "联调")
        self.assertTrue(located["unique"])
        self.assertEqual(located["matches"][0]["id"], 12)
        self.assertFalse(self.call("locate", self.path, "--id", "12", "--row", "3")["unique"])
        schema = self.call("fields", self.path)["fields"]
        self.assertEqual(schema["names"]["owner"], "经办人")
        rows = self.call("list", self.path)["tasks"]
        self.assertEqual((rows[1]["status"], rows[1]["displayStatus"]), ("进行中", "closed"))
        self.assertEqual(rows[1]["values"]["field-group"], ["b", "a"])
        self.assertEqual(rows[2]["businessState"], "hold")
        schema["columns"][0]["options"][0]["name"] = "加工"
        self.call("fields", self.path, "--set", "-", "--if-match", located["revision"], data=schema)
        task = self.call("list", self.path)["tasks"][1]
        self.assertEqual(task["values"]["field-group"], ["b", "a"])
        self.assertEqual(task["displayValues"]["field-group"], "测试、加工")

    def test_agent_conflict_and_recovery(self):
        shutil.copyfile(EX / "Review.aproj", self.path)
        rev = self.call("list", self.path)["revision"]
        ops = [{"op":"update", "id":6, "duration":6}]
        before = self.path.read_bytes()
        preview = self.call("batch", self.path, "-", "--if-match", rev, "--dry-run", data=ops)
        self.assertFalse(preview["saved"])
        self.assertEqual(self.path.read_bytes(), before)
        approved = self.call("batch", self.path, "-", "--if-match", rev, data=ops)
        self.assertEqual(approved["end"], "2026-12-30")
        edited = self.path.read_bytes()
        self.assertNotEqual(before, edited)
        stale = self.call("batch", self.path, "-", "--if-match", rev, data=ops, ok=False)
        self.assertEqual(stale["code"], "stale_project")
        self.assertEqual(self.path.read_bytes(), edited)
        self.call("restore", self.path,  "1")
        self.assertEqual(self.snapshot(self.path), json.loads(GOLD.read_bytes())["Review.aproj"])

    def test_previews(self):
        shutil.copyfile(EX / "Review.aproj", self.path)
        for group, end, linked in [("1","2026-12-30",10), ("2","2027-01-07",1), ("1,2","2026-12-31",9)]:
            preview = self.call("review", self.path, EX / "Review-suggestions.json", "--ids", "6,17", "--groups", group)
            self.assertEqual(preview["impact"]["afterEnd"], end)
            self.assertEqual(preview["impact"]["counts"]["linked"], linked)
            self.assertFalse(preview["saved"])
        cloud = self.call("sync", self.path, "--dry-run")
        self.assertEqual((cloud["type"],cloud["count"],cloud["recordCount"]), ("base",18,24))
        self.assertFalse(cloud["synced"] or cloud["remoteChecked"] or cloud["written"] or cloud["bound"])
        self.assertEqual(self.path.read_bytes(), (EX / "Review.aproj").read_bytes())

    def test_shared_workspace(self):
        shutil.copyfile(EX / "Agile.aproj", self.path)
        before = self.path.read_bytes()
        initial = self.call("workspace", self.path, "--owners", "3")
        self.assertEqual(initial["board"]["ids"], list(range(1,8)))
        self.assertEqual([p["name"] for p in initial["owners"][:2]], ["林然","周航"])
        query = {"group":"owner","filters":["open"],"rules":[{"key":"phase","value":"第二轮试用"}],"order":[3,1]}
        shown = self.call("workspace", self.path, "--query", "-", data=query)
        self.assertEqual(shown["board"]["ids"], [3,1,2])
        payload = {"views":[{"name":"本轮","query":query}],"positions":{"2":{"x":40,"y":15}},
                   "stacks":[{"ids":[1,2]}],"notes":[{"id":"n1","x":0,"y":100,"text":"仅共享项目内可读"}]}
        options = ["workspace",self.path,"--set","-","--if-match",initial["revision"]]
        preview = self.call(*options, "--dry-run", "--view", "本轮", data=payload)
        self.assertFalse(preview["saved"])
        self.assertEqual(preview["board"],shown["board"])
        self.assertNotIn("notes",preview["workspace"])
        self.assertNotIn("仅共享项目内可读",json.dumps(preview,ensure_ascii=False))
        for bad in ({"unknown":1},{"positions":{"55":{"x":1,"y":1}}},{"stacks":[{"ids":[1,99]}]},
                    {"views":[{"name":"错误","query":{"order":[999]}}]},
                    {"views":[{"name":"错误","query":{"group":"field-missing"}}]}):
            self.call(*options, data=bad, ok=False)
        self.assertEqual(before,self.path.read_bytes())
        saved = self.call("--agent", *options, data=payload)
        self.assertTrue(saved["saved"])
        self.assertNotEqual(saved["revision"],initial["revision"])
        self.assertEqual(self.call(*options, data={"notes":[]}, ok=False)["code"],"stale_project")
        reopened = self.call("workspace",self.path,"--view","本轮")
        self.assertEqual(reopened["noteCount"],1)
        self.assertEqual(reopened["board"],shown["board"])
        self.assertNotIn("notes",reopened["workspace"])
        updated = self.call("workspace",self.path,"--set","-","--if-match",saved["revision"],"--include-notes",data={"stacks":[]})
        self.assertEqual(updated["workspace"]["notes"],payload["notes"])
        self.assertEqual(updated["workspace"]["positions"],payload["positions"])
        self.assertEqual(updated["workspace"]["stacks"],[])
        self.assertEqual(json.loads(before)["tasks"], json.loads(self.path.read_bytes())["tasks"])
        self.assertFalse(self.call("workspace",self.path,"--set","-",data={"stacks":[]})["saved"])

    def test_scoped_card_edits(self):
        shutil.copyfile(EX / "Agile.aproj", self.path)
        cols = ["--ids","3","--columns","priority,due,blocked"]
        context = self.call("context",self.path,*cols)
        review = ["review",self.path,"-",*cols,"--if-match",context["revision"]]
        edits = [{"op":"update","id":3,"priority":"高","due":"2027-01-10","blocked":"等待复核"}]
        preview = self.call(*review,data=edits)
        self.assertFalse(preview["saved"])
        self.assertEqual(preview["revision"],context["revision"])
        self.assertEqual({c["field"] for c in preview["changes"]},{"优先级","目标日","受阻"})
        saved = self.call("--agent",*review,"--apply",data=edits)
        self.assertEqual(saved["revision"],hashlib.sha256(self.path.read_bytes()).hexdigest())
        self.assertEqual(self.call(*review,"--apply",data=edits,ok=False)["code"],"stale_project")
        self.assertEqual(self.call("context",self.path,*cols,"--if-match",context["revision"],ok=False)["code"],"stale_project")
        task = self.call("get",self.path,"3")["task"]
        self.assertIsNone(task["start"])
        self.assertEqual((task["priority"],task["due"],task["blocked"]),("高","2027-01-10","等待复核"))
        finish = [{"op":"update","id":3,"progress":100}]
        only = ["review",self.path,"-","--ids","3","--if-match",saved["revision"],"--columns"]
        self.assertIn("blocked",self.call(*only,"progress","--apply",data=finish,ok=False)["error"])
        allowed = self.call(*only,"progress,blocked",data=finish)
        self.assertIn(("受阻","等待复核",""),[(c["field"],c["before"],c["after"]) for c in allowed["changes"]])
        self.assertEqual(saved["revision"],hashlib.sha256(self.path.read_bytes()).hexdigest())

    def test_priority_workbook_privacy(self):
        for source in (EX / "Review.aproj", DATA / "Fixtures" / "Tracking.aproj", EX / "Agile.aproj"):
            with self.subTest(source=source.name):
                project = self.folder / source.name
                shutil.copyfile(source,project)
                task = self.call("list",project)["tasks"][0]
                change = self.call("update",project,str(task["id"]),"--priority","高","--owner","合成负责人",
                                   "--note","合成内部描述")
                shared = {"views":[{"name":"合成私有筛选"}],"notes":[{"id":"n","text":"合成工作台便签","x":1,"y":2}]}
                self.call("workspace",project,"--set","-","--if-match",change["revision"],data=shared)
                internal = project.with_suffix(".xlsx")
                self.call("export",project,internal)
                with zipfile.ZipFile(internal) as book:
                    contents = book.read("xl/worksheets/sheet1.xml").decode()
                self.assertIn("priority",contents)
                self.assertNotIn("合成工作台便签",contents)
                self.assertNotIn("合成私有筛选",contents)
                restored = self.folder / ("回读-" + source.name)
                self.call("import",internal,restored)
                loaded = self.call("list",restored)["tasks"][0]
                self.assertEqual((loaded["priority"],loaded["owner"],loaded["start"]),("高","合成负责人",task["start"]))
                external = self.folder / ("外发-" + internal.name)
                self.call("export",project,external,"--external")
                with zipfile.ZipFile(external) as book:
                    contents = b"".join(book.read(n) for n in book.namelist())
                for token in ["priority","合成负责人","合成内部描述","合成私有筛选","合成工作台便签"]:
                    self.assertNotIn(token.encode(),contents)

    def test_invalid_batch(self):
        shutil.copyfile(EX / "Headset.aproj", self.path)
        before = self.path.read_bytes()
        self.call("batch", self.path, "-", data=[{"op":"update","id":2,"title":"不应写入"},
                  {"op":"update","id":1,"pred":"18FS"}], ok=False)
        self.assertEqual(self.path.read_bytes(), before)

    def test_transfer(self):
        for name in ("Trial.csv","Trial.xml"):
            path = self.folder / (name + ".aproj")
            self.call("import", EX / name, path)
            self.assertEqual(self.call("check", path, "--summary")["count"], 4)
        shutil.copyfile(EX / "Outline.aproj", self.path)
        xlsx, pdf = self.folder / "导出.xlsx", self.folder / "导出.pdf"
        self.call("export", self.path, xlsx)
        self.call("export", self.path, pdf)
        self.assertEqual(pdf.read_bytes()[:5], b"%PDF-")
        self.assertTrue(zipfile.is_zipfile(xlsx))
        target = self.folder / "回读.aproj"
        self.call("import", xlsx, target)
        self.assertEqual(self.call("list", target)["tasks"], self.call("list", self.path)["tasks"])

    def test_cross_write(self):
        for source in FIXTURES:
            with self.subTest(file=source.name):
                target = self.folder / source.name
                shutil.copyfile(source, target)
                first = self.call("list", target)["tasks"][0]
                self.call("update", target, str(first["id"]), "--note", "跨平台回读")
                self.call("update", target, str(first["id"]), "--note", first["note"])
                self.assertEqual(json.loads(target.read_bytes()), json.loads(source.read_bytes()))
                if WRITE_COPIES:
                    with (WRITE_COPIES / source.name).open("xb") as output:
                        output.write(target.read_bytes())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cli", default=os.environ.get("APLUS_PROJECT_BIN") or str(ROOT / "aplus-project"))
    parser.add_argument("--write-copies", type=Path, help="Save only edited synthetic projects in a NEW folder")
    parser.add_argument("--read-copies", type=Path, help="Check projects rewritten on the other OS")
    args = parser.parse_args()
    CLI = str(Path(shutil.which(args.cli) or args.cli).resolve())
    if not Path(CLI).is_file():
        parser.error("Specify a built CLI with --cli")
    WRITE_COPIES = args.write_copies
    if WRITE_COPIES:
        WRITE_COPIES.mkdir(parents=True, exist_ok=False)
    if args.read_copies:
        if {p.name for p in args.read_copies.glob("*.aproj")} != {p.name for p in FIXTURES}:
            parser.error("Exchange folder and fixture names differ")
        FIXTURES = sorted(args.read_copies.glob("*.aproj"))
    unittest.main(argv=[__file__], verbosity=2)
