"""Prepare the public source snapshot and platform updates from a tested commit."""
import argparse
import hashlib
import json
from pathlib import Path
import platform
import plistlib
import shutil
import subprocess
import sys
import tempfile

from sign_updates import latest_changes

repo = "cznbnbnb/APlus-Project"


def fetch_windows(head, version, stage):
    """Only consume the Windows build of this repository's exact main commit."""
    runs = json.loads(subprocess.check_output([
        "gh", "api", f"repos/{repo}/actions/workflows/windows.yml/runs?branch=main&head_sha={head}"
    ]))["workflow_runs"]
    run = next((r for r in runs if r["head_sha"] == head and r["head_branch"] == "main"
                and r["head_repository"]["full_name"] == repo and r["event"] in ("push", "workflow_dispatch")), None)
    if not run:
        raise SystemExit("未找到当前主线提交的 Windows 构建。可在 GitHub Actions → Windows x64 选择 main 重新运行。")
    print("使用 GitHub Windows 构建", run["html_url"], flush=True)
    if run["status"] != "completed":
        subprocess.run(["gh", "run", "watch", str(run["id"]), "-R", repo, "--exit-status", "--interval", "15"], check=True)
    elif run["conclusion"] != "success":
        raise SystemExit("Windows 构建或测试未通过。请先检查上述运行记录。")
    package = stage / f"APlus-Project-{version}-win-x64.msi"
    with tempfile.TemporaryDirectory(dir=stage) as tmp:
        subprocess.run(["gh", "run", "download", str(run["id"]), "-R", repo, "-n", "windows-x64", "-D", tmp], check=True)
        msi = Path(tmp) / package.name
        hashes = (Path(tmp) / "SHA256.txt").read_text(encoding="ascii").splitlines()
        if not msi.is_file() or f"{hashlib.sha256(msi.read_bytes()).hexdigest()}  {package.name}" not in hashes:
            raise SystemExit("Windows 安装包的版本或校验值不匹配，已停止发布。")
        msi.replace(package)
    return package


def main():
    parser = argparse.ArgumentParser(description="从仓库根目录准备 GitHub Release，默认只在本机生成文件。")
    parser.add_argument("packages", type=Path, nargs="*", help="已验证的 Mac 独立应用 ZIP。省略时自动运行 release.sh。可另传 MSI 做离线预演。")
    parser.add_argument("--publish", type=Path, metavar="NOTES", help="使用指定的发布说明上传、核对并公开发布")
    args = parser.parse_args()
    if subprocess.run(["git", "diff", "--quiet", "HEAD", "--"]).returncode:
        raise SystemExit("请先提交并核对要发布的改动。")
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    version = plistlib.loads(Path("Packaging/Info.plist").read_bytes())["CFBundleShortVersionString"]
    tag = "v" + version
    if args.publish:
        title, changes = latest_changes()
        notes = args.publish.read_text(encoding="utf-8").split("\n## ", 1)[0]
        expected_notes = ["## 本版更新"] + ["- " + line for line in changes]
        if not changes or [s.strip() for s in notes.splitlines() if s.strip()] != expected_notes:
            raise SystemExit("请以「## 本版更新」开头，逐条复制 CHANGELOG.md 的本版改动，省略复测段。安装步骤另起二级标题。")
        if any(p.suffix == ".msi" for p in args.packages):
            raise SystemExit("正式发布自动使用 GitHub 主线测试通过的 Windows 安装包，请只传入 Mac 应用 ZIP。")
    if not args.packages:
        subprocess.run(["./release.sh"], check=True)
        args.packages = [Path(f"APlus-Project-{version}-app-macOS-{platform.machine()}.zip")]
    if not any(p.suffix == ".zip" for p in args.packages):
        raise SystemExit("双端发布需要 Mac 应用 ZIP。")
    Path(".work").mkdir(exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix=f"github-{tag}-", dir=".work"))
    packages = [Path(shutil.copyfile(p, stage / p.name)) for p in args.packages]
    if not any(p.suffix == ".msi" for p in packages):
        packages.append(fetch_windows(head, version, stage))

    # Export the commit, never the working directory. Upload only the named files.
    source = stage / "APlus-Project-Source.zip"
    subprocess.run(["git", "archive", "--format=zip", "--prefix=APlus-Project/", "-o", source, head], check=True)
    checksum = source.with_suffix(".zip.sha256")
    checksum.write_text(f"{hashlib.sha256(source.read_bytes()).hexdigest()}  {source.name}\n")
    assets = [source, checksum]
    for filename in ("WINDOWS-PROMPT.txt", "WINDOWS-SYNC.txt"):
        copy = stage / filename
        copy.write_bytes(subprocess.check_output(["git", "show", head + ":" + filename]))
        assets.append(copy)
    subprocess.run([sys.executable, "-B", "Tools/sign_updates.py", *packages], check=True)
    for package in packages:
        assets.extend([package, package.with_name(package.stem.replace("-app-macOS-", "-macOS-") + ".xml")])
    expected = {p.name: "sha256:" + hashlib.sha256(p.read_bytes()).hexdigest() for p in assets}
    for name, digest in expected.items():
        print(digest, name, flush=True)

    if args.publish:
        remote_main = subprocess.check_output(["gh", "api", f"repos/{repo}/commits/main", "--jq", ".sha"], text=True)
        if remote_main.strip() != head:
            raise SystemExit("本地提交与 GitHub 主线不同，请先核对合并结果。")
        subprocess.run(["gh", "release", "create", tag, "-R", repo, "--target", head, "--draft",
                        "--title", "APlus Project " + title, "--notes-file", args.publish, *assets], check=True)
        releases = json.loads(subprocess.check_output(["gh", "api", f"repos/{repo}/releases"]))
        draft = next(r for r in releases if r["tag_name"] == tag and r["draft"] and r["target_commitish"] == head)
        uploaded = {a["name"]: a["digest"] for a in draft["assets"] if a["state"] == "uploaded"}
        if uploaded != expected:
            raise SystemExit("GitHub 上的文件与本地不一致，保留草稿待检查。")
        subprocess.run(["gh", "release", "edit", tag, "-R", repo, "--draft=false", "--latest"], check=True)


if __name__ == "__main__":
    main()
