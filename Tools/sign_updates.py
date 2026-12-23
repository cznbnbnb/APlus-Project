"""Create signed GitHub release assets on the maintainer Mac. Never uploads files."""
import argparse
import base64
import html
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import xml.etree.ElementTree as ET
import zipfile

ROOT = Path(__file__).resolve().parents[1]
KEY_FILE = Path.home() / "Library/Application Support/APlus Project Release/update-ed25519.key"
REPO = "https://github.com/cznbnbnb/APlus-Project"
NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", NS)
SPARKLE = "{" + NS + "}"


def latest_changes():
    section = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8").split("\n## ", 2)[1]
    notes = [s[2:] for s in section.splitlines() if s.startswith("- ") and not s.startswith("- **复测")]
    return section.splitlines()[0], notes


def make_feed(package, info, key, notes, sign):
    version = info["CFBundleShortVersionString"]
    base = "APlus-Project-" + version
    names = {f"{base}-app-macOS-{cpu}.zip": "macOS-" + cpu for cpu in ("arm64", "x86_64")}
    names[f"{base}-win-x64.msi"] = "win-x64"
    platform = names.get(package.name)
    if not platform:
        raise ValueError(f"只接受当前版本的独立应用 ZIP 或 MSI，收到 {package.name}")
    mac = platform.startswith("macOS")
    if mac:
        with zipfile.ZipFile(package) as archive:
            contents = "APlus Project.app/Contents/"
            actual = plistlib.loads(archive.read(contents + "Info.plist"))
            for field in ("CFBundleIdentifier", "CFBundleVersion", "CFBundleShortVersionString"):
                if actual[field] != info[field]:
                    raise ValueError("安装包信息不匹配 · " + field)
            if actual.get("SUPublicEDKey") != key:
                raise ValueError("安装包的更新公钥与发布公钥不匹配。")
            with tempfile.TemporaryDirectory() as tmp:
                app = Path(tmp) / "APlus Project.app"
                subprocess.run(["ditto", "-x", "-k", package, tmp], check=True)
                subprocess.run(["codesign", "--verify", "--strict", "--deep", app], check=True)
                subprocess.run(["lipo", app / "Contents/MacOS/APlus Project", "-verify_arch", platform[6:]], check=True)
    else:
        with package.open("rb") as file:
            if file.read(8) != bytes.fromhex("d0cf11e0a1b11ae1"):
                raise ValueError("无法识别 MSI 安装包。")

    root = ET.Element("rss", version="2.0")
    channel = ET.SubElement(root, "channel")
    ET.SubElement(channel, "title").text = "APlus Project"
    if mac:
        ET.SubElement(channel, SPARKLE + "bundleIdentifier").text = info["CFBundleIdentifier"]
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = "APlus Project " + version
    ET.SubElement(item, SPARKLE + "version").text = info["CFBundleVersion"] if mac else version
    ET.SubElement(item, SPARKLE + "shortVersionString").text = version
    ET.SubElement(item, "description").text = "".join("<p>" + html.escape(line) + "</p>" for line in notes)
    if mac:
        ET.SubElement(item, SPARKLE + "minimumSystemVersion").text = info["LSMinimumSystemVersion"]
    signature = sign("-p", package).strip()
    if len(base64.b64decode(signature, validate=True)) != 64:
        raise ValueError("签名长度不正确。")
    sign("--verify", package, signature)
    enclosure = ET.SubElement(item, "enclosure", url=f"{REPO}/releases/download/v{version}/{package.name}",
                              type="application/octet-stream", length=str(package.stat().st_size))
    enclosure.set(SPARKLE + "edSignature", signature)
    if not mac:
        enclosure.set(SPARKLE + "os", "windows-x64")
    feed = package.with_name(f"{base}-{platform}.xml")
    with tempfile.TemporaryDirectory(dir=feed.parent) as tmp:
        candidate = Path(tmp) / feed.name
        ET.ElementTree(root).write(candidate, encoding="utf-8", xml_declaration=True)
        if mac:
            sign(candidate)
            sign("--verify", candidate)
        os.replace(candidate, feed)
    return feed


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="在发布电脑上为安装包生成并验证更新清单，不上传、不发布。")
    parser.add_argument("packages", type=Path, nargs="+")
    args = parser.parse_args()
    info = plistlib.loads((ROOT / "Packaging/Info.plist").read_bytes())
    key = (ROOT / "Shared/UpdateKey.txt").read_text().strip()
    if not KEY_FILE.is_file():
        raise SystemExit("本机未配置发版文件。请在原发布电脑上运行，或先从安全备份恢复。")
    if KEY_FILE.stat().st_mode & 0o077:
        raise SystemExit("发版文件应只允许当前用户读写。")
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    seed = KEY_FILE.read_bytes().strip()
    private = Ed25519PrivateKey.from_private_bytes(base64.b64decode(seed, validate=True))
    if private.public_key().public_bytes_raw() != base64.b64decode(key, validate=True):
        raise SystemExit("本机发版文件和应用不匹配。请确认使用原来的发布电脑。")
    _, notes = latest_changes()
    (ROOT / ".work").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / ".work") as stage:
        subprocess.run(["bash", ROOT / "Tools/sparkle.sh", stage], check=True)
        tools = Path(stage) / "sparkle/bin"
        def sign(*args):
            return subprocess.check_output([tools / "sign_update", "--ed-key-file", "-", *args],
                                           input=seed + b"\n").decode()

        for package in args.packages:
            print(package, "+", make_feed(package, info, key, notes, sign))
