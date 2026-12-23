"""Exercise the publication path without the maintainer's private key or a network service."""
import base64
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / "Tools"))
from sign_updates import make_feed, SPARKLE

info = plistlib.loads((root / "Packaging/Info.plist").read_bytes())
version = info["CFBundleShortVersionString"]
public = (root / "Shared/UpdateKey.txt").read_text().strip()
assert len(base64.b64decode(public, validate=True)) == 32
source = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory(dir=root / ".work") as temp:
    directory = Path(temp)
    subprocess.run(["bash", root / "Tools/sparkle.sh", directory], check=True)
    seed = base64.b64encode(os.urandom(32)) + b"\n"
    signer = [directory / "sparkle/bin/sign_update", "--ed-key-file", "-"]

    def sign(*args):
        return subprocess.check_output([*signer, *args], input=seed).decode()

    def reject(*args):
        p = subprocess.run([*signer, "--verify", *args], input=seed, capture_output=True)
        assert p.returncode != 0, "unexpectedly verified modified update"

    mac = directory / source.name
    shutil.copyfile(source, mac)
    win = directory / f"APlus-Project-{version}-win-x64.msi"
    win.write_bytes(bytes.fromhex("d0cf11e0a1b11ae1") + b"offline signature test")
    for package in (mac, win):
        feed = make_feed(package, info, public, ["离线测试 <A> & B"], sign)
        channel = ET.parse(feed).find("channel")
        item = channel.find("item")
        enclosure = item.find("enclosure")
        assert enclosure.get("url") == f"https://github.com/cznbnbnb/APlus-Project/releases/download/v{version}/{package.name}"
        assert int(enclosure.get("length")) == package.stat().st_size
        assert item.findtext(SPARKLE + "shortVersionString") == version
        assert "&lt;A&gt; &amp; B" in item.findtext("description")
        if package == mac:
            assert channel.findtext(SPARKLE + "bundleIdentifier") == info["CFBundleIdentifier"]
            assert item.findtext(SPARKLE + "version") == info["CFBundleVersion"]
            sign("--verify", feed)
            feed.write_bytes(feed.read_bytes().replace(b"Project", b"ProJect"))
            reject(feed)
        else:
            assert enclosure.get(SPARKLE + "os") == "windows-x64"
            assert item.findtext(SPARKLE + "version") == version
        signature = enclosure.get(SPARKLE + "edSignature")
        sign("--verify", package, signature)
        with package.open("ab") as out:
            out.write(b"altered")
        reject(package, signature)
    print("更新发布离线复验通过 · Mac 真包、Windows 模拟文件、签名清单、篡改拒绝")
