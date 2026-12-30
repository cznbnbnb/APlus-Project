"""Run the shipped app in a disposable HOME, with no external CLI or logged-in Feishu profile."""
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile

original = Path(sys.argv[1]).resolve()
project = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix="APlus Agent ", dir=project / ".work") as home:
    root = Path(home)
    app = root / "Applications" / "APlus Project.app"
    app.parent.mkdir()
    subprocess.run(["/usr/bin/ditto",original,app],check=True)
    contents = app / "Contents"
    exe = contents / "MacOS/APlus Project"
    helper = contents / "Helpers/lark-cli"
    resources = contents / "Resources/Agent"
    info = plistlib.loads((contents/"Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    assert info["SUPublicEDKey"] == (project/"Shared/UpdateKey.txt").read_text().strip()
    assert info["SURequireSignedFeed"] and info["SUVerifyUpdateBeforeExtraction"]
    assert not info["SUEnableAutomaticChecks"] and not info["SUAllowsAutomaticUpdates"]
    assert (contents/"Frameworks/Sparkle.framework/Sparkle").is_file()
    assert (contents/"Resources/Sparkle-LICENSE.txt").stat().st_size > 0
    assert (contents/"Resources/Help.json").read_bytes() == (project/"Shared/Help.json").read_bytes()
    assert (contents/"Resources/CHANGELOG.md").read_bytes() == (project/"CHANGELOG.md").read_bytes()
    assert not any(p.suffix.lower() in (".mp4", ".mov", ".webm") for p in (contents/"Resources").rglob("*"))
    assert "@rpath/Sparkle.framework/" in subprocess.check_output(["otool","-L",exe],text=True)
    for name in [info["CFBundleIconFile"]+".icns","APlusLogo.svg"]:
        assert (contents/"Resources"/name).read_bytes() == (project/"Packaging/Icon"/name).read_bytes()
    assert (contents/"Resources/LICENSE").read_bytes() == (project/"LICENSE").read_bytes()
    standard = ["aplus-project","install-agent.sh","Skills/aplus-project/SKILL.md","Skills/aplus-project/agents/openai.yaml"]
    for filename in standard:
        assert (resources/filename).read_bytes()==(project/filename).read_bytes()
    assert not any(p.name in {"config.json","library.sqlite3","master.key",".lark-cli"} or p.suffix==".aproj" for p in contents.rglob("*"))
    subprocess.run(["/usr/bin/codesign","--verify","--deep","--strict","--all-architectures",app],check=True)
    subprocess.run(["/usr/bin/codesign","--verify","--strict",'-R=anchor apple generic and certificate leaf[subject.OU] = "JBRN9C6V7T"',helper],check=True)

    env = dict(HOME=home, APLUS_PROJECT_HOME=str(root/"library"), PATH="/usr/bin:/bin:/usr/sbin:/sbin",LANG="zh_CN.UTF-8")
    def invoke(*args, ok=True, target=exe, payload=None):
        p = subprocess.run([target,*args],env=env,cwd=root,input=payload,text=True,capture_output=True,timeout=20)
        assert p.returncode==(0 if ok else 1),(p.stderr,p.stdout)
        value = json.loads(p.stdout if ok else p.stderr)
        assert value["ok"]==ok
        return value

    info = invoke("agent","status")
    assert info["bundled"] and not info["installed"]
    assert not (root/".agents").exists() and not (root/".local").exists()
    assert not invoke("sync","--status")["loggedIn"]
    (root/".claude").mkdir()
    (root/".gemini/config").mkdir(parents=True)
    installed = invoke("agent","install")
    assert installed["installed"] and invoke("agent","status")["installed"]
    cli = root/".local/bin/aplus-project"
    skill = root/".agents/skills/aplus-project/SKILL.md"
    assert str(cli)==installed["cli"] and str(skill)==installed["skill"]
    assert (root/".claude/skills/aplus-project/SKILL.md").samefile(skill)
    assert (root/".gemini/config/skills/aplus-project/SKILL.md").samefile(skill)
    stamp = skill.stat().st_mtime_ns
    assert invoke("agent","install")["installed"] and stamp==skill.stat().st_mtime_ns
    caps = invoke("capabilities",target=cli)
    assert caps["version"]==version and caps["commands"]["cloud"]==["sync"]
    assert "unstar" in invoke("capabilities","--query","关闭星标",target=cli)["matches"][0]["example"]
    assert "unstar" in skill.read_text(encoding="utf-8")
    assert caps["captions"]["default"]==["title","duration"]
    assert caps["captions"]["fields"]==["title","duration","dates","owner","progress","status"]
    spec = {"name":"试产","start":"2026-12-14","tasks":[{"title":"打样","owner":"张、林"},{"title":"验收","duration":0,"pred":"打样"}]}
    created = invoke("create","-","--summary",target=cli,payload=json.dumps(spec))
    assert created["draft"] and created["count"]==2
    preview = invoke("sync",created["file"],"--dry-run","--if-match",created["revision"],target=cli)
    assert preview["type"]=="base" and not preview["synced"] and not preview["bound"]
    assert invoke("sync",created["file"],target=cli,ok=False)["code"]=="feishu_signed_out"
    assert not (root/"library/Feishu").exists()
    plan = Path(created["file"])
    original_bytes = plan.read_bytes()
    invoke("insights",plan,"--task","1","--deadline",created["end"],"--milestone","2",target=cli)
    invoke("impact",plan,"-","--summary",target=cli,payload='[{"op":"update","id":1,"duration":7}]')
    assert plan.read_bytes()==original_bytes
    invoke("baseline",plan,"--set","首轮计划","--if-match",created["revision"],target=cli)
    assert invoke("sync",plan,"--if-match",created["revision"],target=cli,ok=False)["code"]=="stale_project"
    for ext in ["xlsx","pdf"]:
        dest = root / ("导出计划."+ext)
        invoke("export",plan,dest,target=cli)
        assert dest.stat().st_size>0
    skill.write_text("个人自定义技能")
    assert not invoke("agent","status")["installed"]
    assert invoke("agent","install",ok=False)["code"]=="agent_install_failed"
    assert skill.read_text()=="个人自定义技能"
    print("App-only distribution OK · bundled CLI and Skill, clean install, idempotent install, custom file retained, new project, offline sync preview and no credentials")
