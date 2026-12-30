"""Check child rollups against the packaged Windows desktop engine, in isolation."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def preview(children, *, start="2026-12-07", pending=False):
    tasks = []
    for i, fields in enumerate([dict(duration=9, unscheduled=pending), *children]):
        task = dict(id=i + 1, title=f"Task {i + 1}", owner="", phase="", duration=1,
                    progress=0, note="", links=[])
        if i:
            task["parentId"] = 1
        task.update(fields)
        tasks.append(task)
    return dict(action="preview", plan=dict(version=5, name="Test", start=start,
                nextId=len(tasks) + 1, tasks=tasks,
                calendar=dict(preset="CN", weekend=[0, 6], holidays=[], workdays=[])))


def check(executable):
    friday = "2026-12-11"
    weekend = dict(duration=4, continuous=True)
    # An old link to an ancestor is dormant while the ancestor is a phase.
    # An outside successor still waits for that phase's last scheduled child.
    link = dict(id=1, type="FS", lag=0)
    linked = preview([dict(duration=3, links=[link]), dict(parentId=None, links=[link])])
    dissolved = dict(linked, edits=[dict(op="dissolve-phase", id=1, fields={})])
    cases = [
        ("no children", preview([]), None, None),
        ("all pending", preview([dict(unscheduled=True)]), None, None),
        ("pending parent", preview([dict(duration=3)], pending=True), 3, "2026-12-09"),
        ("pending sibling", preview([dict(duration=3), dict(unscheduled=True, duration=12)]), 3, "2026-12-09"),
        ("single milestone", preview([dict(duration=0)]), 0, "2026-12-07"),
        ("parallel milestones", preview([dict(duration=0)] * 2), 0, "2026-12-07"),
        ("continuous weekend", preview([weekend], start=friday), 4, "2026-12-14"),
        ("mixed calendars", preview([weekend, dict(duration=3)], start=friday), 4, "2026-12-15"),
        ("positive lag", preview([dict(duration=2), dict(links=[dict(id=2, type="FS", lag=3)])]), 6, "2026-12-14"),
        ("deep tree", preview([dict(parentId=i, duration=5) for i in range(1, 15)]), 5, friday),
        ("parent link", linked, 3, "2026-12-09"),
        ("dissolve parent", dissolved, None, None),
    ]
    requests = "".join(json.dumps(request) + "\n" for _, request, _, _ in cases)
    with tempfile.TemporaryDirectory() as home:
        result = subprocess.run([executable, "--desktop"], input=requests.encode(),
                                env=dict(os.environ, APLUS_PROJECT_HOME=home),
                                stdout=subprocess.PIPE, check=True, timeout=30)
    lines = result.stdout.splitlines()
    assert len(lines) == len(cases)
    for (name, request, days, end), line in zip(cases, lines):
        reply = json.loads(line)
        assert reply["ok"], (name, reply.get("error"))
        parent = reply["tasks"][0]
        summary = parent.get("childSchedule", {})
        assert (summary.get("duration"), summary.get("end")) == (days, end), (name, summary)
        assert parent["duration"] == 9, name
        if request is linked or request is dissolved:
            _, child, successor = reply["tasks"]
            assert reply["plan"]["tasks"][1]["links"] == [link], name
            assert reply["plan"]["tasks"][2]["links"] == [link], name
            if request is linked:
                assert (parent["start"], parent["end"]) == ("2026-12-07", "2026-12-09")
                assert child["start"] == "2026-12-07" and successor["start"] == "2026-12-10"
                assert reply["end"] == "2026-12-10"
            else:
                assert not child.get("parentId") and parent["end"] == "2026-12-17"
                assert child["start"] == successor["start"] == "2026-12-18"
                assert child["end"] == reply["end"] == "2026-12-22"
    print(f"{len(cases)} child schedule checks passed.")


if __name__ == "__main__":
    check(Path(sys.argv[1]).resolve())
