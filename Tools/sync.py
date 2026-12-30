"""Read the two platforms' progress and print the remaining requirements. No network or writes."""
import argparse
import json
from pathlib import Path
import plistlib
import re
import sys
from xml.etree import ElementTree
from urllib.parse import unquote

root = Path(__file__).resolve().parents[1]
if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")
parser = argparse.ArgumentParser(description="从更新日志生成跨端任务清单。省略 --since 时按 Windows 验收记录计算。")
parser.add_argument("--since", help="假设已完整验收的版本，如 2.8.4 或 v2.9.2-r1")
parser.add_argument("--status", type=Path, default=root / "Windows/status.json",
                    help="可选的 Windows 验收记录，路径相对当前目录")
parser.add_argument("--check", action="store_true", help="检查模块、版本、资源和文档链接")
args = parser.parse_args()


def read(path):
    return (root / path).read_text(encoding="utf-8")


def check(condition, message):
    if not condition:
        raise SystemExit("检查失败 · " + message)


release = plistlib.loads((root / "Packaging/Info.plist").read_bytes())["CFBundleShortVersionString"]
modules = dict(re.findall(r"^## ([A-Z]+) · (.+)$", read("docs/PRD.md"), re.M))
changes = {}
for section in re.split(r"^## ", read("CHANGELOG.md"), flags=re.M)[1:]:
    header, body = section.split("\n", 1)
    version = header.split()[0]
    areas = body.strip().splitlines()[0].split()
    check(len(areas) > 1 and areas[0] == "模块" and all(i in modules for i in areas[1:]), header)
    check(re.fullmatch(r"\d+\.\d+\.\d+", version) and version not in changes, header)
    check("**复测**" in body, "缺少复测步骤 " + version)
    changes[version] = (areas[1:], section.strip())
versions = list(changes)
check(versions and versions[0] == release, "更新日志和 Info.plist 版本不一致")
check(versions == sorted(versions, key=lambda v: tuple(map(int, v.split("."))), reverse=True), "版本需从新到旧")
check(args.status.is_file(), "找不到验收记录 " + str(args.status))
state = json.loads(args.status.read_bytes())
check(set(state["modules"]) == set(modules), str(args.status) + " 与 PRD 模块不一致")
check(set(modules) == {m for names, _ in changes.values() for m in names}, "有模块没有对应版本")
completed = state["verifiedThrough"]
check(completed is None or completed in changes, "未知的已验收版本")
for name, record in state["modules"].items():
    if record is not None:
        check(record["version"] in changes and record["evidence"].strip(), "缺少验证版本或证据 " + name)
    if completed:
        check(record is not None and versions.index(record["version"]) <= versions.index(completed),
              "模块验收落后于整体标记 " + name)

if args.check:
    from windows_icon import windows_icon

    project = ElementTree.parse(root / "Windows/APlus.csproj")
    check(project.findtext("./PropertyGroup/Version") == release, "Windows 工程版本不一致")
    check(f'let appVersion = "{release}"' in read("Windows/Engine/Windows.swift"), "Windows CLI 版本不一致")
    check(read("Windows/Windows使用说明.md").startswith("APlus Project " + release + " "), "Windows 使用说明版本不一致")
    check(read("Windows/LICENSE") == read("LICENSE"), "两端的分发许可不一致")
    sources = read("Shared/SwiftSources.txt").splitlines()
    check(sources and sources == sorted(set(sources)), "共享编译清单应按文件名排序且无重复")
    for source in sources:
        check(re.fullmatch(r"[A-Za-z0-9_]+\.swift", source) and (root / "Sources" / source).is_file(),
              "共享 Swift 文件缺失或文件名不受构建脚本支持 " + source)
        check(not (root / "Windows/Engine" / source).exists(), "Windows 内出现共享文件副本 " + source)
    check("Shared\\SwiftSources.txt" in read("Windows/build-engine.cmd"), "Windows 未引用共享编译清单")
    for asset in ["../Shared/Design.json", "../Examples/**/*", "../Shared/Fixtures/*.aproj"]:
        check(any(node.get("Include") == asset for node in project.iter()), "Windows 未引用 " + asset)
    check(project.findtext("./PropertyGroup/ApplicationIcon") == "../Shared/APlusProject.ico", "Windows 未引用共享图标")
    check((root / "Shared/APlusProject.ico").read_bytes() == windows_icon(),
          "Windows 图标与原始图层不一致，请运行 python Tools/windows_icon.py")
    for name, record in state["modules"].items():
        if record and not record["evidence"].startswith("https://"):
            evidence = record["evidence"].split("#")[0]
            check((args.status.parent / evidence).is_file(), "Windows 实测记录缺失 " + name + " " + evidence)
    design = json.loads(read("Shared/Design.json"))
    colors = re.findall(r"(\w+) = pair\(0x(\w+),0x(\w+)\)", read("Sources/Drawing.swift"))
    check(colors, "未找到原生配色")
    for key, light, dark in colors:
        check(design["colors"][key] == {"light":"#"+light, "dark":"#"+dark}, "配色 " + key)
    rows = read("Sources/Rows.swift")
    cols = re.findall(r'case \.(\w+): return "(.*?)"', rows.split("var isDate")[0].split("var label:String")[-1])
    check(cols and cols == [(c["key"],c["label"]) for c in design["columns"]], "字段名或列顺序")
    width_code = rows.split("var width:CGFloat")[1].split("var key:String")[0]
    widths = {key: int(size) for cases, size in re.findall(r"case ([.\w, ]+): return (\d+)", width_code)
              for key in re.findall(r"\.(\w+)", cases)}
    for column in design["columns"]:
        check(widths[column["key"]] == column["width"], "默认列宽 " + column["key"])
    for name, size in re.findall(r"case \.(\w+): return (\d+)", rows.split("enum Density")[1].split("var label")[0]):
        check(design["geometry"]["rowHeight"][name] == int(size), "行高 " + name)
    effects = read("Sources/RowEffects.swift")
    for name in ("birth", "death", "dustEnd", "closeStart"):
        value = re.search(rf"static let {name}:CGFloat = ([\d.]+)(?:/([\d.]+))?$", effects, re.M)
        key = name + "Seconds" if name in ("birth", "death") else name
        check(value and abs(float(value[1])/float(value[2] or 1) - design["motion"][key]) < 1e-8, "动效 " + name)
    capabilities = json.loads(read("Shared/Capabilities.json"))
    check(capabilities["version"] == release, "需更新 capabilities")
    check(capabilities["captions"]["default"] == design["defaults"]["captions"], "默认甘特标注")
    for asset in ["icon","windows"]:
        check((root/design["brand"][asset]).is_file(), design["brand"][asset])
    expected = json.loads(read("Shared/Expected.json"))
    examples = [*root.glob("Examples/*.aproj"), *root.glob("Shared/Fixtures/*.aproj")]
    check({p.name for p in examples} == set(expected), "测试样例与参考结果不一致")
    check({json.loads(p.read_bytes())["version"] for p in examples} >= {1,2,3,4,5}, "缺少某代文件样本")
    for p in examples:
        plan = json.loads(p.read_bytes())
        check([t["id"] for t in plan["tasks"]] == [t["id"] for t in expected[p.name]["tasks"]], p.name)
    scenes = re.findall(r'^\["[^"]+","([a-z0-9-]+)",', read("docs/Compare.html"), re.M)
    check(scenes and len(scenes) == len(set(scenes)), "场景列表为空或重复")
    check(set(scenes) == {p.stem for p in root.glob("docs/visual/*.png")}, "对照页与图片不一致")
    revisions = re.findall(r'<option value="(\d+\.\d+\.\d+)">', read("docs/Compare.html"))
    check(revisions and all((root/f"docs/visual/versions/{v}-add.png").is_file() for v in revisions),
          "缺少历史动效参考图")
    documented = re.findall(r'\]\(\.\./(?:Examples|Shared/Fixtures)/([^)]+\.aproj)\) \|', read("docs/Contract.md"))
    check(set(documented) == set(expected), "文件协议样本清单与验收输入不一致")
    docs = [root/name for name in ["AGENTS.md", "Windows/AGENTS.md", "Windows/Verification/README.md", "README.md", "CHANGELOG.md", "CONTRIBUTING.md", "Windows/README.md",
                                  "Windows/Sync-2.13.8.md",
                                  "docs/PRD.md", "docs/AI-CLI.md", "docs/Visual.md", "docs/Contract.md", "docs/APlus-Project-2.13.md"]]
    for path in docs:
        content = path.read_text(encoding="utf-8")
        for link in re.findall(r"\]\(([^)]+)\)",content):
            if link.startswith(("https://","http://","#")):
                continue
            dest = path.parent / unquote(link.split("#")[0])
            check(dest.exists(), str(path.name) + " 的链接 " + link)
    print(f"基准 {release} · {len(sources)} 份共享 Swift 源码 · {len(versions)} 个版本 · {len(modules)} 个模块 · {len(scenes)} 个场景 · {len(expected)} 个文件。静态检查通过。")
    if not args.since:
        sys.exit(0)

baseline = args.since.lstrip("v") if args.since else completed
if baseline == "2.9.2-r1":  # MIT license reissue of the same application build
    baseline = "2.9.2"
if args.since and baseline not in changes:
    parser.error("找不到该基准。已收录版本 " + "、".join(versions))
print("# Windows 对齐清单 · 目标 " + release)
print("\n起点 " + (baseline or "尚无整体验收记录") + ("（按指定基准预览）" if args.since else "（按各模块验收记录）"))
pending = {}
for name, record in state["modules"].items():
    last = baseline if args.since else (record["version"] if record else None)
    later = versions[:versions.index(last)] if last else versions
    affected = [v for v in later if name in changes[v][0]]
    if affected:
        pending[name] = affected
for name, affected in pending.items():
    print(f"- {name} · {modules[name]}　{'、'.join(reversed(affected))}")
if not pending:
    print("\n该基准之后没有记录到变化。此结果只表示日志差异，不代表本机已通过测试。")
else:
    print("\n对照 docs/PRD.md 和 docs/Visual.md，按以下项目在 Windows 本机复测并记录差异。优先遵循后续版本修订。")
    for version in reversed(versions):
        if any(version in vs for vs in pending.values()):
            print("\n## " + changes[version][1])
    print("\n在隔离资料库运行 Tests/parity.py。回填验收记录时附实测证据，未验证的模块保留原状态。")
