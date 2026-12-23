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


def add_windows(tag, msi):
    """Complete a published version without replacing any existing file or tag."""
    url = f"repos/{repo}/releases/tags/{tag}"
    release = json.loads(subprocess.check_output(["gh", "api", url]))
    if release["draft"] or release["prerelease"] or release["tag_name"] != tag:
        raise SystemExit("只能给同一版本的正式发布补充 Windows 更新。")
    packages = [msi, msi.with_suffix(".xml")]
    expected = {p.name: "sha256:" + hashlib.sha256(p.read_bytes()).hexdigest() for p in packages}
    existing = {a["name"]: a["digest"] for a in release["assets"]}
    for name, digest in expected.items():
        if name in existing and existing[name] != digest:
            raise SystemExit(f"已有同名文件且内容不同，未覆盖 {name}。请核对构建版本。")
    # Only offer the update once the MSI has arrived intact. An interrupted transfer can be resumed.
    for path in packages:
        if path.name not in existing:
            subprocess.run(["gh", "release", "upload", tag, "-R", repo, path], check=True)
            release = json.loads(subprocess.check_output(["gh", "api", url]))
        if not any(a["name"] == path.name and a["state"] == "uploaded" and a["digest"] == expected[path.name]
                   for a in release["assets"]):
            raise SystemExit(f"GitHub 上的 {path.name} 未通过校验，请检查后重试。")
    print("Windows 更新已就绪", release["html_url"])


def main():
    parser = argparse.ArgumentParser(description="从仓库根目录准备 GitHub Release，默认只在本机生成文件。")
    parser.add_argument("packages", type=Path, nargs="*", help="本机构建的 Mac 应用 ZIP，可同时传入已验收的 MSI。省略时运行 release.sh。")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--add-windows", type=Path, metavar="MSI", help="将 Windows 电脑验收的安装包和更新清单补到同版本正式发布")
    action.add_argument("--publish", type=Path, metavar="NOTES", help="使用指定的发布说明上传、核对并公开发布")
    args = parser.parse_args()
    if subprocess.run(["git", "diff", "--quiet", "HEAD", "--"]).returncode:
        raise SystemExit("请先提交并核对要发布的改动。")
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    version = plistlib.loads(Path("Packaging/Info.plist").read_bytes())["CFBundleShortVersionString"]
    tag = "v" + version
    if args.add_windows:
        if args.packages or args.add_windows.name != f"APlus-Project-{version}-win-x64.msi":
            parser.error(f"--add-windows 只接受 APlus-Project-{version}-win-x64.msi")
        args.packages = [args.add_windows]
    if args.publish:
        title, changes = latest_changes()
        notes = args.publish.read_text(encoding="utf-8").split("\n## ", 1)[0]
        expected_notes = ["## 本版更新"] + ["- " + line for line in changes]
        if not changes or [s.strip() for s in notes.splitlines() if s.strip()] != expected_notes:
            raise SystemExit("请以「## 本版更新」开头，逐条复制 CHANGELOG.md 的本版改动，省略复测段。安装步骤另起二级标题。")
    if not args.packages:
        subprocess.run(["./release.sh"], check=True)
        args.packages = [Path(f"APlus-Project-{version}-app-macOS-{platform.machine()}.zip")]
    Path(".work").mkdir(exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix=f"github-{tag}-", dir=".work"))
    packages = [Path(shutil.copyfile(p, stage / p.name)) for p in args.packages]
    for original, copy in zip(args.packages, packages):
        hashes = original.with_name("SHA256.txt")
        if original.suffix == ".msi" and hashes.is_file():
            expected = hashlib.sha256(copy.read_bytes()).hexdigest() + "  " + copy.name
            if expected not in hashes.read_text(encoding="ascii").splitlines():
                raise SystemExit("Windows 安装包与本机构建的校验文件不匹配，已停止发布。")
    subprocess.run([sys.executable, "-B", "Tools/sign_updates.py", *packages], check=True)
    if args.add_windows:
        add_windows(tag, packages[0])
        return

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
