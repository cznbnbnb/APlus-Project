"""Exercise the end-to-end creation contract with a temporary APlus library."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

import cli


class CreatePlan(unittest.TestCase):
    invoke = cli.PlanTests.invoke

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        self.library = self.folder / "library"
        self.path = self.folder / "研发 计划.aproj"
        self.spec = {
            "name": "小批量试产",
            "start": "2026-12-14",
            "tasks": [
                {"title": "需求确认", "owner": "产品", "phase": "准备"},
                {"title": "硬件", "phase": "开发", "pred": "需求确认", "duration": 4},
                {"title": "固件", "phase": "开发", "duration": 3, "pred": {"硬件": "SS"}},
                {"title": "联调", "owner": "测试", "pred": ["固件", "硬件"], "duration": 2},
                {"title": "交付", "duration": 0, "pred": {"联调": "FF"}}
            ]
        }

    def test_caption_choices_on_create(self):
        defaults = self.invoke("create","--dry-run",payload=self.spec)
        self.assertEqual(defaults["visibleCaptions"],["title","duration"])
        fields = ["title","duration","owner","status"]
        self.spec["layout"] = {"captions":fields}
        saved = self.invoke("create","-",payload=self.spec)
        self.assertEqual(self.invoke("layout",saved["file"])["visibleCaptions"],fields)
        self.assertEqual(saved["tasks"],defaults["tasks"])

    def test_agent_stdin_to_draft_and_followup(self):
        preview = self.invoke("create", "--dry-run", "--open", payload=self.spec)
        self.assertFalse(preview["saved"])
        self.assertIsNone(preview["file"])
        self.assertNotIn("openRequested", preview)
        self.assertFalse(self.library.exists())
        result = self.invoke("create", "-", payload=self.spec)
        self.assertTrue(result["saved"] and result["draft"])
        file = Path(result["file"])
        self.assertTrue(file.parent.samefile(self.library / "Drafts"))
        self.assertEqual(result["tasks"], preview["tasks"])
        self.assertEqual([t["start"] for t in result["tasks"]], [
            "2026-12-14", "2026-12-15", "2026-12-15", "2026-12-21", "2026-12-22"
        ])
        self.assertEqual(result["criticalIDs"], [1, 2, 4, 5])
        self.assertEqual(result["milestones"], [{"id": 5, "title": "交付", "date": "2026-12-22"}])
        for cmd in ("recent", "drafts"):
            entries = self.invoke(cmd, "--query", self.spec["name"])["projects"]
            self.assertEqual([p["file"] for p in entries], [str(file)])
        self.assertEqual(self.invoke("history", file)["count"], 1)
        self.assertEqual(self.invoke("list", file)["tasks"], result["tasks"])
        self.invoke("batch", file, "-", payload=[dict(op="update", id=2, duration=5)])
        self.assertEqual(self.invoke("check", file)["end"], "2026-12-23")
        self.assertEqual(self.invoke("history", file)["count"], 2)

    def test_source_layout_and_exports(self):
        self.spec["layout"] = {
            "density": "compact", "view": "gantt", "critical": True,
            "columns": ["id", "title", "start", "end", "status", "note"],
            "widths": {"title": 242}, "scale": "week", "links": False
        }
        source = self.folder / "项目 输入.json"
        text = json.dumps(self.spec, ensure_ascii=False)
        source.write_text(text)
        args = ["create", source, "--output", self.path, "--summary"]
        result = self.invoke(*args)
        self.assertTrue(result["saved"])
        self.assertFalse(result["draft"])
        self.assertNotIn("tasks", result)
        self.assertEqual(source.read_text(), text)
        check = self.invoke("check", self.path)
        self.assertEqual(check["layout"]["ganttColumns"], self.spec["layout"]["columns"])
        self.assertEqual(check["layout"]["widths"]["title"], 242)
        self.assertFalse(check["layout"]["links"])
        self.assertEqual(self.invoke("drafts")["count"], 0)
        original = self.path.read_bytes()
        self.invoke(*args, ok=False)
        self.invoke(*args, "--dry-run", ok=False)
        self.invoke(*args, "--force", ok=False)
        self.assertEqual(self.path.read_bytes(), original)
        self.assertEqual(self.invoke("history", self.path)["count"], 1)
        for ext, prefix in [("xlsx", b"PK"), ("pdf", b"%PDF")]:
            out = self.path.with_suffix("." + ext)
            self.invoke("export", self.path, out)
            self.assertTrue(out.read_bytes().startswith(prefix))

    def test_structured_tasks_sibling_and_forward_links(self):
        self.spec["tasks"] = [
            {"title": "样机", "phase": "研发/硬件", "children": [
                {"title": "打样", "key": "P1", "duration": 2,
                 "children": [{"title": "焊接", "pred": "P1"}]},
                {"title": "打样", "key": "P2", "duration": 3, "pred": {"P1": "SS+1"}},
            ]},
            {"title": "集成", "pred": {"P2": "FS", "焊接": "FF+2", "备料": "SF"}},
            {"title": "备料", "pred": 1}
        ]
        result = self.invoke("create", "--output", self.path, payload=self.spec)
        self.assertEqual(result["keyIDs"], {"P1": 2, "P2": 4})
        tasks = self.invoke("list", self.path)["tasks"]
        self.assertEqual([x["depth"] for x in tasks], [0, 1, 2, 1, 0, 0])
        self.assertEqual([x["parentId"] for x in tasks], [None, 1, 2, 1, None, None])
        self.assertEqual(tasks[2]["phase"], "研发/硬件")
        self.assertEqual(tasks[4]["pred"], "3FF+2, 4FS, 6SF")
        self.assertEqual(tasks[4]["start"], "2026-12-18")

    def test_forward_dates_resolved_in_dependency_order(self):
        self.spec["tasks"] = [
            dict(title="整机验收", pred="联调", end="2026-12-21"),
            dict(title="联调", pred="打样", end="2026-12-17"),
            dict(title="打样", duration=2),
        ]
        result = self.invoke("create", payload=self.spec)
        self.assertEqual([(t["start"], t["end"], t["duration"]) for t in result["tasks"]], [
            ("2026-12-18", "2026-12-21", 2), ("2026-12-16", "2026-12-17", 2), ("2026-12-14", "2026-12-15", 2)
        ])
        self.assertEqual([t["pred"] for t in result["tasks"]], ["2FS", "3FS", ""])
        self.assertEqual(self.invoke("history", result["file"])["count"], 1)

    def test_many_siblings_keep_order_and_phase(self):
        children = [dict(title=f"样品 {i}") for i in range(1000)]
        self.spec["tasks"] = [
            dict(title="备料", phase="试产", children=children),
            dict(title="核对", phase="复核", pred=["样品 0", "样品 999"])
        ]
        result = self.invoke("create", "-", "--dry-run", payload=self.spec)
        tasks = result["tasks"]
        self.assertEqual([t["title"] for t in tasks[1:-1]], [t["title"] for t in children])
        self.assertTrue(all(t["parentId"] == 1 and t["phase"] == "试产" for t in tasks[1:-1]))
        self.assertIsNone(tasks[-1]["parentId"])
        self.assertEqual(tasks[-1]["pred"], "2FS, 1001FS")
        self.assertFalse(self.library.exists())

    def test_calendar_dates_and_status(self):
        self.spec.update(calendar=dict(preset="none", weekend=[0, 6],
                                       holidays=["2026-12-15"], workdays=["2026-12-19"]))
        self.spec["tasks"] = [
            dict(title="入库", duration=5, progress=20, note="待复核"),
            dict(title="交付", pred="1FS", end="2026-12-22", due="2026-12-21"),
            dict(title="跟进", start="pending", status="进行中"),
            dict(title="验收", duration=0, pred="3FS"),
        ]
        result = self.invoke("create", "--dry-run", payload=self.spec)
        self.assertEqual(result["tasks"][0]["status"], "进行中")
        self.assertEqual(result["tasks"][0]["end"], "2026-12-19")
        self.assertEqual(result["tasks"][1]["duration"], 2)
        self.assertEqual(result["tasks"][1]["lateDays"], 1)
        self.assertEqual(result["pendingCount"], 2)
        self.assertIsNone(result["tasks"][2]["progress"])
        self.assertIsNone(result["milestones"][0]["date"])
        self.assertFalse(self.library.exists())

    def test_nonworking_day_choices(self):
        self.spec["tasks"] = [dict(title="周末评审", start="2026-12-19"), dict(title="打样", duration=6)]
        result = self.invoke("create", "-", payload=self.spec, ok=False)
        self.assertEqual(result["code"], "nonworking_date")
        self.assertEqual(result["dates"][0]["next"], "2026-12-21")
        self.assertFalse(self.library.exists())
        for key, review, sample in [
            ("task", "2026-12-19", "2026-12-21"),
            ("project", "2026-12-19", "2026-12-19"),
            ("next", "2026-12-21", "2026-12-21")
        ]:
            plan = self.invoke("create", "--dry-run", "--nonwork", key, payload=self.spec)
            self.assertEqual([x["end"] for x in plan["tasks"]], [review, sample])
        self.assertFalse(self.library.exists())

    def test_rejected_inputs_never_create_partial_files(self):
        wrong = [
            {}, {"tasks": []}, {"tasks": ["任务"]}, {"start": "今天", "typo": 1},
            {"start": 7}, {"calendar": {"weekend": list(range(7))}},
            {"layout": {"columns": ["title", "id"]}}, {"tasks": [{"title": "任务", "cost": 7}]},
            {"tasks": [{"title": "A", "pred": "B"}, {"title": "B", "pred": "A"}]},
            {"tasks": [{"title": "A"}, {"title": "A"}, {"title": "B", "pred": "A"}]},
            {"tasks": [{"title": "A", "key": "x"}, {"title": "B", "key": "x"}]},
            {"tasks": [{"title": "A"}, {"title": "B", "pred": {"A": "FS,3FS"}}]},
            {"tasks": [{"title": "A", "pred": ["未定义"]}]},
            {"tasks": [{"title": "A", "pred": "不存在"}]},
            {"tasks": [{"title": "A", "key": "B"}, {"title": "B"}, {"title": "C", "pred": "B"}]},
            {"tasks": [{"title": "A", "phase": "1", "children": [{"title": "B", "phase": "2"}]}]},
            {"tasks": [{"title": "A", "duration": 3, "end": "2026-12-16"}]},
            {"tasks": [{"title": "A", "start": "pending", "end": "2026-12-16"}]},
            {"tasks": [{"title": "A", "pred": "B", "end": "2026-12-16"}, {"title": "B", "start": "待排"}]},
            {"tasks": [{"title": "空子项", "children": [False]}]},
            {"tasks": [{"title": "一"}, {"title": "二", "duration": True}]},
            {"tasks": [{"title": "一"}, {"title": "二", "duration": -2}]},
            {"tasks": [{"title": "一"}, {"title": "二", "pred": 9}]},
        ]
        for fields in wrong:
            spec = dict(self.spec, **fields) if fields else fields
            with self.subTest(fields=fields):
                self.invoke("create", "-", "--output", self.path, payload=spec, ok=False)
                self.assertFalse(self.path.exists())
                self.assertFalse(self.library.exists())
        for options in [
            ["--draft", "--output", self.path], ["--output", self.folder / "wrong.pdf"],
            ["--output", self.folder / "missing" / "plan.aproj"], ["--nonwork", "unknown"]
        ]:
            self.invoke("create", *options, payload=self.spec, ok=False)
        self.assertFalse(self.library.exists())

    def test_summary_and_all_pending(self):
        self.spec["tasks"] = [dict(title=f"里程碑 {i}", duration=0, key=f"m{i}", start="pending") for i in range(30)]
        r = self.invoke("create", "--summary", payload=self.spec)
        self.assertIsNone(r["start"])
        self.assertIsNone(r["end"])
        self.assertTrue(r["saved"] and r["truncated"])
        self.assertEqual((r["pendingCount"], r["milestoneCount"], r["criticalCount"]), (30, 30, 0))
        self.assertEqual((len(r["milestones"]), len(r["keyIDs"])), (20, 20))

    def test_built_in_example_and_bad_json(self):
        env = dict(os.environ, APLUS_PROJECT_HOME=str(self.library))
        example = subprocess.check_output([cli.BIN, "create", "--example"], env=env)
        result = self.invoke("create", "-", "--dry-run", payload=json.loads(example))
        self.assertEqual(result["milestoneCount"], 1)
        self.assertGreater(result["count"], 1)
        proc = subprocess.run([cli.BIN, "create", "-"], capture_output=True, env=env, input=b'{"name":')
        self.assertEqual(proc.returncode, 1)
        self.assertFalse(json.loads(proc.stderr)["ok"])
        self.assertIn("JSON", json.loads(proc.stderr)["error"])
        self.assertFalse(self.library.exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
