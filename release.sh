#!/bin/bash
# Rebuild and verify a local distribution. The installed app is left untouched.
set -euo pipefail
cd -P "$(dirname "$0")"
mkdir -p .work
stage=$(mktemp -d "$PWD/.work/release.XXXXXX")
trap 'rm -rf "$stage"' EXIT
APLUS_PROJECT_BUILD_DIR="$stage/APlus Project" ./build.sh
app="$stage/APlus Project/APlus Project.app"
export APLUS_PROJECT_BIN="$app/Contents/MacOS/APlus Project"
export APLUS_PROJECT_HOME="$stage/home"
mkdir -p "$APLUS_PROJECT_HOME"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
test "$("$APLUS_PROJECT_BIN" --version)" = "APlus Project $version"
export PYTHONDONTWRITEBYTECODE=1
python3 Tests/cli.py
python3 Tests/create.py
python3 Tests/usability.py
python3 Tools/sync.py --check
python3 Tests/parity.py
./Tests/features.sh
./Tests/native.sh
appArchive="APlus-Project-${version}-app-macOS-$(uname -m).zip"
ditto -c -k --keepParent --norsrc "$app" "$stage/$appArchive"
python3 -B Tests/updates.py "$stage/$appArchive"
ditto -x -k "$stage/$appArchive" "$stage/standalone"
python3 -B Tests/distribution.py "$stage/standalone/APlus Project.app"
archive="APlus-Project-${version%.0}-macOS-$(uname -m).zip"
mkdir -p "$stage/APlus Project/docs"
for item in aplus-project install-agent.sh Skills README.md LICENSE CHANGELOG.md CONTRIBUTING.md \
    AGENTS.md WINDOWS-PROMPT.txt WINDOWS-SYNC.txt Shared Tools \
    Windows/{.gitattributes,.gitignore,AGENTS.md,README.md,Sync-2.13.8.md,status.json,LICENSE,NOTICE.md,Windows使用说明.md} \
    Windows/{APlus.csproj,Controls.xaml,Widgets.xaml,Logo.png,Licenses,Skills,Engine} Windows/*.cs Windows/*.ps1 Windows/build-engine.cmd \
    Windows/Native/{bridge.c,bridge.h,build.cmd,module.modulemap} Windows/Setup/{package.ps1,Dialogs.wxi,Feedback.c,banner.ps1,feedback.cmd,verify.ps1} Windows/Tests/*.{py,swift} Windows/Tests/Fixtures/Agent-2.13.20.md \
    Windows/Dependencies/{swift-runtime.txt,lzfse-lzfse-1.0,lark/CHANGELOG.md,lark/LICENSE,lark/README.md} \
    Windows/Verification/{README.md,2.13.8,2.13.8.1,2.13.10,2.13.16,2.13.17,2.13.18,2.13.19,2.13.20,2.15.0,2.16.1} \
    docs/APlus-Project-2.1-UX.md docs/APlus-Project-2.2.md docs/APlus-Project-2.3.md docs/screenshots \
    docs/APlus-Project-2.13.md docs/PRD.md docs/AI-CLI.md docs/Visual.md docs/Contract.md docs/Compare.html docs/visual \
    Examples Sources Tests Packaging build.sh release.sh .gitignore .gitattributes; do
    mkdir -p "$stage/APlus Project/$(dirname "$item")"
    ditto --norsrc "$item" "$stage/APlus Project/$item"
done
ditto -c -k --keepParent --norsrc "$stage/APlus Project" "$stage/$archive"
ditto -x -k "$stage/$archive" "$stage/test"
unpacked="$stage/test/APlus Project"
codesign --verify --strict --deep "$unpacked/APlus Project.app"
diff -qr --no-dereference "$stage/standalone/APlus Project.app" "$unpacked/APlus Project.app"
cmp LICENSE "$unpacked/LICENSE"
test -x "$unpacked/install-agent.sh"
test -s "$unpacked/Skills/aplus-project/agents/openai.yaml"
python3 "$unpacked/Tools/sync.py" --check
test "$("$unpacked/aplus-project" --version)" = "APlus Project $version"
"$unpacked/aplus-project" check "$unpacked/Examples/Review.aproj" --summary
"$unpacked/aplus-project" check "$unpacked/Examples/Outline.aproj" --summary
"$unpacked/aplus-project" import "$unpacked/Examples/Outline.xlsx" "$stage/check.aproj" --summary
"$unpacked/aplus-project" list "$stage/check.aproj" > "$stage/from-xlsx.json"
"$unpacked/aplus-project" list "$unpacked/Examples/Outline.aproj" > "$stage/from-project.json"
python3 - "$stage" <<'PY'
import json, pathlib, re, subprocess, sys
root = pathlib.Path(sys.argv[1])
contents = root / "test/APlus Project/APlus Project.app/Contents"
helper = contents / "Helpers/lark-cli"
assert (contents / "Resources/lark-cli-LICENSE.txt").read_bytes() == pathlib.Path("Packaging/lark-cli-LICENSE.txt").read_bytes()
assert not any(p.name in {"config.json", "library.sqlite3", "master.key", ".lark-cli"} for p in contents.rglob("*"))
home = root / "clean Feishu"
home.mkdir(mode=0o700)
env = {"HOME": str(home), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LARKSUITE_CLI_CONFIG_DIR": str(home),
       "LARKSUITE_CLI_NO_UPDATE_NOTIFIER": "1", "LARKSUITE_CLI_NO_SKILLS_NOTIFIER": "1"}
def standalone(*args):
    return subprocess.run([helper, *args], env=env, cwd=home, capture_output=True, timeout=20)
assert b"1.0.99" in standalone("--version").stdout
unauthenticated = standalone("auth", "status", "--json")
assert unauthenticated.returncode != 0 and json.loads(unauthenticated.stderr)["error"]["subtype"] == "not_configured"
# Offline placeholders for argument parsing. All operations below are dry runs.
(home / "config.json").write_text(json.dumps({"apps": [{"appId": "cli_aplus_test", "appSecret": "offline-placeholder",
    "brand": "feishu", "users": [{"userOpenId": "ou_aplus_test", "userName": "Test"}]}]}))
for args in [("sheets","spreadsheets","get","--spreadsheet-token","Test123"),
             ("wiki","spaces","get_node","--token","Test123"),
             ("sheets","+workbook-info","--url","https://example.feishu.cn/sheets/Test123")]:
    result = standalone(*args, "--as", "user", "--format", "json", "--dry-run")
    dry = json.loads(result.stdout)
    assert result.returncode == 0 and dry["ok"] and dry["dry_run"] and dry["identity"]=="user" and dry["data"]["api"]
print("飞书组件复验通过 · 独立启动、空账号隔离、文件与知识库元数据、工作表命令预演")
source, decoded = [json.loads((root / f).read_text())["tasks"] for f in ("from-project.json","from-xlsx.json")]
if decoded != source or not any(t["parentId"] for t in source):
    sys.exit("层级示例回读校验失败")
product = root / "test" / "APlus Project"
guide = (product / "docs" / "APlus-Project-2.2.md").read_text()
if [int(i) for i in re.findall(r"^\| (\d+) \|", guide, re.M)] != list(range(1, 49)):
    sys.exit("改进入口清单不完整")
guide = (product / "docs" / "APlus-Project-2.3.md").read_text()
entries = re.findall(r"^\| (\d+) \| ([^|]+?) \|",guide,re.M)
if [int(i) for i,_ in entries] != list(range(1,53)) or any(len(t)>20 for _,t in entries):
    sys.exit("2.3 改进清单与版本不符")
examples = product / "Examples"
plan = examples / "Review.aproj"
original = plan.read_bytes()
cli = product / "aplus-project"
skill = (product / "Skills" / "aplus-project" / "SKILL.md").read_text()
example = re.search(r"<<'APLUS_JSON'\n(.*?)\nAPLUS_JSON", skill, re.S).group(1)
preview = json.loads(subprocess.check_output([cli, "create", "-", "--dry-run", "--summary"], input=example.encode()))
if preview["saved"] or preview["count"] != 5 or preview["milestones"][0]["date"] != preview["end"]:
    sys.exit("Agent 技能中的新建示例校验失败")
merged = json.loads(subprocess.check_output([cli, "merge", plan, examples / "Review.xlsx", "--dry-run", "--summary"]))
if merged["changes"] or merged["skipped"] or merged["saved"]:
    sys.exit("未编辑的工作簿应当与原计划一致")
for group, end, linked in [("1", "2026-12-30", 10), ("2", "2027-01-07", 1), ("1,2", "2026-12-31", 9)]:
    args = [cli, "review", plan, examples / "Review-suggestions.json", "--ids", "6,17", "--groups", group]
    result = json.loads(subprocess.check_output(args))
    changes = result["impact"]
    if changes["afterEnd"] != end or changes["counts"]["linked"] != linked or result["saved"]:
        sys.exit(f"建议组 {group} 与示例不一致")
if plan.read_bytes() != original:
    sys.exit("预演写入了示例计划")
print("解压复验通过 · Agent 建计划、2.3 的 52 项入口、层级导入、Excel 零改动、三组建议组合和原文件一致性")
PY
mv "$stage/$appArchive" "$appArchive"
mv "$stage/$archive" "$archive"
checksums="APlus-Project-${version%.0}-SHA256.txt"
shasum -a 256 "$appArchive" "$archive" | tee "$checksums"
shasum -a 256 -c "$checksums"
