"""Prepare the public source snapshot and platform updates from a tested commit."""
import argparse
import hashlib
import json
from pathlib import Path
import platform
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile

from sign_updates import latest_changes

repo = "cznbnbnb/APlus-Project"


def require_main(head):
    remote = subprocess.check_output(["gh", "api", f"repos/{repo}/commits/main", "--jq", ".sha"], text=True)
    if remote.strip() != head:
        raise SystemExit("本地提交与 GitHub 主线不同，请先核对合并结果。")


def windows_digest(version, msi):
    """The tested MSI must be identified in the committed Windows verification record."""
    digest = hashlib.sha256(msi.read_bytes()).hexdigest()
    check_windows_record(version, msi.name, digest)
    return digest


def check_windows_record(version, filename, digest):
    record = Path(f"Windows/Verification/{version}/README.md")
    evidence = subprocess.run(["git", "show", "HEAD:" + record.as_posix()], capture_output=True)
    if evidence.returncode:
        raise SystemExit(f"未找到已提交的 Windows 验收记录 {record}。")
    lines = evidence.stdout.decode("utf-8").splitlines()
    entries = [line for line in lines if line.endswith("  " + filename)]
    if entries != [digest + "  " + filename]:
        raise SystemExit(f"安装包与 {record} 的实机验收记录不一致。请先核对并合入该版本的 MSI 校验值。")


def windows_release(tag):
    release = json.loads(subprocess.check_output(["gh", "api", f"repos/{repo}/releases/tags/{tag}"]))
    if release["draft"] or release["prerelease"] or release["tag_name"] != tag:
        raise SystemExit("只能给同一版本的正式发布补充 Windows 更新。")
    return release


# The in-app updater uses only versioned MSI/XML pairs. GitHub's
# /releases/latest/download/ endpoint also needs this exact name on Mac-first releases.
WINDOWS_DOWNLOAD = "APlus-Project-win-x64.msi"
DOWNLOAD_LABEL = "Windows x64 · 固定下载链接（{}）"


def latest_windows(releases):
    candidates = []
    for release in releases:
        tag = release["tag_name"]
        if release["draft"] or release["prerelease"] or not re.fullmatch(r"v\d+\.\d+\.\d+", tag):
            continue
        files = {a["name"]: a for a in release["assets"] if a["state"] == "uploaded" and a["size"] > 0}
        stem = f"APlus-Project-{tag[1:]}-win-x64"
        if stem + ".msi" in files and stem + ".xml" in files:
            candidates.append((tag, files[stem + ".msi"]))
    if not candidates:
        raise SystemExit("没有可供固定链接使用的正式 Windows 版本。")
    return max(candidates, key=lambda item: tuple(map(int, item[0][1:].split("."))))


def prepare_windows_download(stage, version, packages):
    """Populate the draft before making it latest, even when only Mac is ready."""
    target = stage / WINDOWS_DOWNLOAD
    msi = next((p for p in packages if p.suffix == ".msi"), None)
    if msi is None:
        releases = json.loads(subprocess.check_output(["gh", "api", f"repos/{repo}/releases?per_page=100"]))
        tag, source = latest_windows(releases)
        version = tag[1:]
        msi = stage / source["name"]
        subprocess.run(["gh", "release", "download", tag, "-R", repo, "--pattern", msi.name,
                        "--dir", stage], check=True)
        if source["digest"] != "sha256:" + windows_digest(version, msi):
            raise SystemExit("Windows 下载文件与公开校验值不一致。")
    shutil.copyfile(msi, target)
    return target, DOWNLOAD_LABEL.format(version)


def update_windows_download(release, msi):
    """Switch only the managed copy after the signed, versioned pair is public."""
    tag = release["tag_name"]
    label = DOWNLOAD_LABEL.format(tag[1:])
    digest = "sha256:" + hashlib.sha256(msi.read_bytes()).hexdigest()
    assets = {a["name"]: a for a in release["assets"]}
    previous = WINDOWS_DOWNLOAD + ".previous"
    pending = WINDOWS_DOWNLOAD + ".pending"

    def matches(asset):
        return (asset["state"] == "uploaded" and asset["digest"] == digest
                and asset["size"] == msi.stat().st_size)

    def rename(asset, name):
        subprocess.run(["gh", "api", "-X", "PATCH", f"repos/{repo}/releases/assets/{asset['id']}",
                        "-f", "name=" + name, "-f", "label=" + asset["label"], "--silent"], check=True)

    current = assets.get(WINDOWS_DOWNLOAD)
    if current and matches(current):
        return
    # Resume safely if a previous run stopped between the two renames.
    if not current and previous in assets:
        current = assets[previous]
    if current:
        # A placeholder may be replaced only if it is our copy of an older verified build.
        old = re.fullmatch(DOWNLOAD_LABEL.format(r"(\d+\.\d+\.\d+)"), current.get("label") or "")
        if not old or tuple(map(int, old[1].split("."))) >= tuple(map(int, tag[1:].split("."))):
            raise SystemExit("固定链接已有其他内容，未覆盖。")
        check_windows_record(old[1], f"APlus-Project-{old[1]}-win-x64.msi",
                             current["digest"].removeprefix("sha256:"))
        if previous in assets and WINDOWS_DOWNLOAD in assets:
            raise SystemExit("上次切换尚未完成，请先检查固定链接。")
        if previous in assets:
            rename(current, WINDOWS_DOWNLOAD)

    name = pending if current else WINDOWS_DOWNLOAD
    if name not in assets:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / name
            shutil.copyfile(msi, path)
            subprocess.run(["gh", "release", "upload", tag, "-R", repo, f"{path}#{label}"], check=True)
        assets = {a["name"]: a for a in windows_release(tag)["assets"]}
    if name not in assets or not matches(assets[name]) or assets[name].get("label") != label:
        raise SystemExit("固定下载副本校验失败，未切换链接。")
    if current:
        # Upload and check the full MSI before changing names. Keep the previous
        # copy until the new one is available, and restore it if the rename fails.
        rename(current, previous)
        try:
            rename(assets[pending], WINDOWS_DOWNLOAD)
        except (subprocess.CalledProcessError, KeyboardInterrupt):
            rename(current, WINDOWS_DOWNLOAD)
            raise
        published = {a["name"]: a for a in windows_release(tag)["assets"]}
        if not matches(published[WINDOWS_DOWNLOAD]) or published[previous]["id"] != current["id"]:
            raise SystemExit("固定下载链接切换后校验失败，保留备份。")
        subprocess.run(["gh", "api", "-X", "DELETE", f"repos/{repo}/releases/assets/{current['id']}"],
                       check=True)


def add_windows(tag, msi, *, upload_only=False):
    """Keep versioned assets intact. Refresh the download copy only after signing."""
    release = windows_release(tag)
    xml = msi.with_suffix(".xml")
    packages = [msi] if upload_only else [msi, xml]
    expected = {p.name: "sha256:" + hashlib.sha256(p.read_bytes()).hexdigest() for p in packages}
    existing = {a["name"]: a["digest"] for a in release["assets"]}
    if xml.name in existing and msi.name not in existing:
        raise SystemExit("发布页已有 Windows 清单却缺少安装包，请先检查发布记录。")
    for name, digest in expected.items():
        if name in existing and existing[name] != digest:
            raise SystemExit(f"已有同名文件且内容不同，未覆盖 {name}。请核对构建版本。")
    # Only offer the update once the MSI has arrived intact. An interrupted transfer can be resumed.
    for path in packages:
        if path.name not in existing:
            subprocess.run(["gh", "release", "upload", tag, "-R", repo, path], check=True)
            release = windows_release(tag)
        if not any(a["name"] == path.name and a["state"] == "uploaded" and a["digest"] == expected[path.name]
                   for a in release["assets"]):
            raise SystemExit(f"GitHub 上的 {path.name} 未通过校验，请检查后重试。")
    if not upload_only:
        update_windows_download(release, msi)
    print("Windows 安装包已核对" if upload_only else "Windows 更新已就绪", release["html_url"], flush=True)


def publish_windows(version, msi):
    """Start one signing run for the exact MSI tested on the Windows PC."""
    digest = windows_digest(version, msi)
    add_windows("v" + version, msi, upload_only=True)
    request = {"ref": "main", "inputs": {"version": version, "sha256": digest}}
    run = json.loads(subprocess.check_output([
        "gh", "api", "-H", "X-GitHub-Api-Version: 2026-03-10", "--method", "POST",
        f"repos/{repo}/actions/workflows/windows-release.yml/dispatches", "--input", "-"
    ], input=json.dumps(request).encode()))
    print("正在核对并发布 Windows 更新", run["html_url"], flush=True)
    subprocess.run(["gh", "run", "watch", str(run["workflow_run_id"]), "-R", repo,
                    "--compact", "--exit-status"], check=True)
    release = windows_release("v" + version)
    uploaded = {a["name"]: a["digest"] for a in release["assets"] if a["state"] == "uploaded" and a["size"] > 0}
    if (uploaded.get(msi.name) != "sha256:" + digest or msi.with_suffix(".xml").name not in uploaded
            or uploaded.get(WINDOWS_DOWNLOAD) != "sha256:" + digest):
        raise SystemExit("发布页缺少匹配的 Windows 安装包、更新清单或固定下载副本，请查看本次签发结果。")
    print("Windows 更新已就绪", release["html_url"])


def main():
    parser = argparse.ArgumentParser(description="从仓库根目录准备 GitHub Release，默认只在本机生成文件。")
    parser.add_argument("packages", type=Path, nargs="*", help="本机构建的 Mac 应用 ZIP，可同时传入已验收的 MSI。省略时运行 release.sh。")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--publish-windows", type=Path, metavar="MSI", help="从 Windows 本机上传已验收的 MSI，调用 GitHub 签发更新并等待结果")
    action.add_argument("--add-windows", type=Path, metavar="MSI", help="将 Windows 电脑验收的安装包和更新清单补到同版本正式发布")
    action.add_argument("--publish", type=Path, metavar="NOTES", help="使用指定的发布说明上传、核对并公开发布")
    args = parser.parse_args()
    if subprocess.run(["git", "diff", "--quiet", "HEAD", "--"]).returncode:
        raise SystemExit("请先提交并核对要发布的改动。")
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    version = plistlib.loads(Path("Packaging/Info.plist").read_bytes())["CFBundleShortVersionString"]
    tag = "v" + version
    windows = args.publish_windows or args.add_windows
    if windows:
        if args.packages or windows.name != f"APlus-Project-{version}-win-x64.msi":
            parser.error(f"只接受 APlus-Project-{version}-win-x64.msi")
        args.packages = [windows]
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
        if args.publish_windows and not hashes.is_file():
            raise SystemExit("请保留打包时在 MSI 同目录生成的 SHA256.txt。")
        if original.suffix == ".msi" and hashes.is_file():
            expected = hashlib.sha256(copy.read_bytes()).hexdigest() + "  " + copy.name
            if expected not in hashes.read_text(encoding="ascii").splitlines():
                raise SystemExit("Windows 安装包与本机构建的校验文件不匹配，已停止发布。")
    if args.publish_windows:
        require_main(head)
        publish_windows(version, packages[0])
        return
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
        require_main(head)
        download, label = prepare_windows_download(stage, version, packages)
        expected[download.name] = "sha256:" + hashlib.sha256(download.read_bytes()).hexdigest()
        subprocess.run(["gh", "release", "create", tag, "-R", repo, "--target", head, "--draft",
                        "--title", "APlus Project " + title, "--notes-file", args.publish, *assets,
                        f"{download}#{label}"], check=True)
        releases = json.loads(subprocess.check_output(["gh", "api", f"repos/{repo}/releases"]))
        draft = next(r for r in releases if r["tag_name"] == tag and r["draft"] and r["target_commitish"] == head)
        uploaded = {a["name"]: a["digest"] for a in draft["assets"] if a["state"] == "uploaded"}
        if uploaded != expected:
            raise SystemExit("GitHub 上的文件与本地不一致，保留草稿待检查。")
        subprocess.run(["gh", "release", "edit", tag, "-R", repo, "--draft=false", "--latest"], check=True)


if __name__ == "__main__":
    main()
