"""Exercise the publication path without the maintainer's private key or a network service."""
import base64
import hashlib
from importlib.util import find_spec
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
from unittest import TestCase
from unittest.mock import patch
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / "Tools"))
from sign_updates import make_feed, SPARKLE
from publish import add_windows, publish_windows, windows_digest
from windows_release import sign_windows


def check_windows_upload(msi):
    tag = "v" + version
    mac = dict(name=f"APlus-Project-{version}-macOS-arm64.xml", digest="unchanged", state="uploaded", size=10)
    release = dict(tag_name=tag, draft=False, prerelease=False, assets=[mac], html_url="offline")
    uploads = []
    digest = hashlib.sha256(msi.read_bytes()).hexdigest()
    record = f"{digest}  {msi.name}\r\n".encode()
    xml = msi.with_suffix(".xml")
    calls = []

    def request(command, input=None):
        if command[-1] == "-":
            assert command[-3].endswith("/actions/workflows/windows-release.yml/dispatches")
            assert json.loads(input) == {"ref": "main", "inputs": {"version": version, "sha256": digest}}
            calls.append("dispatch")
            return json.dumps({"workflow_run_id": 42, "html_url": "offline"})
        assert command[-1].endswith("/releases/tags/" + tag)
        return json.dumps(release)

    def upload(command, check=False, capture_output=False):
        if command[:2] == ["git", "show"]:
            assert command[-1] == f"HEAD:Windows/Verification/{version}/README.md"
            return subprocess.CompletedProcess(command, 0, stdout=record)
        if command[:3] == ["gh", "run", "watch"]:
            assert check and command[3] == "42" and "--exit-status" in command
            calls.append("watch")
            return
        assert command[:4] == ["gh", "release", "upload", tag] and check
        path = command[-1]
        uploads.append(path.name)
        release["assets"].append(dict(name=path.name, state="uploaded", size=path.stat().st_size,
                                      digest="sha256:" + hashlib.sha256(path.read_bytes()).hexdigest()))

    with patch("subprocess.check_output", side_effect=request), \
         patch("subprocess.run", side_effect=upload):
        for invalid in ({"draft": True}, {"prerelease": True}, {"tag_name": "v0.1.0"}):
            with patch.dict(release, invalid), TestCase().assertRaises(SystemExit):
                publish_windows(version, msi)
        record = b"other build\n"
        with TestCase().assertRaises(SystemExit):
            publish_windows(version, msi)
        assert not uploads and not calls
        record = f"{digest}  {msi.name}\r\n".encode()
        assert windows_digest(version, msi) == digest
        # A successful job with no published XML is not a successful release.
        with TestCase().assertRaises(SystemExit):
            publish_windows(version, msi)
        assert uploads == [msi.name] and calls == ["dispatch", "watch"]
        with patch.dict(release["assets"][1], state="starter"), TestCase().assertRaises(SystemExit):
            add_windows(tag, msi)
        assert uploads == [msi.name]
        add_windows(tag, msi)
        add_windows(tag, msi)
        publish_windows(version, msi)
        assert calls == ["dispatch", "watch"] * 2
        assert uploads == [msi.name, xml.name]
        assert release["assets"][0] == mac
        with patch.dict(release, assets=[mac, release["assets"][2]]), TestCase().assertRaises(SystemExit):
            add_windows(tag, msi, upload_only=True)
        release["assets"].pop()
        add_windows(tag, msi)
        assert uploads[2:] == [xml.name]
        release["assets"][1]["digest"] = "other-build"
        with TestCase().assertRaises(SystemExit):
            add_windows(tag, msi)
        assert len(uploads) == 3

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
            # A normal Mac build does not require the release machine's Python package.
            if find_spec("cryptography"):
                from cryptography.exceptions import InvalidSignature
                from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
                from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat
                test_key = Ed25519PrivateKey.from_private_bytes(base64.b64decode(seed)).public_key()
                raw = test_key.public_bytes(Encoding.Raw, PublicFormat.Raw)
                expected = feed.read_bytes()
                notes = ["离线测试 <A> & B"]
                sign_windows(win, info, base64.b64encode(raw), seed, notes)
                with TestCase().assertRaises(InvalidSignature):
                    sign_windows(win, info, public, seed, notes)
                assert feed.read_bytes() == expected
                print("Windows 两种签发方式逐字节一致，错配凭证已拒绝")
            check_windows_upload(win)
        signature = enclosure.get(SPARKLE + "edSignature")
        sign("--verify", package, signature)
        with package.open("ab") as out:
            out.write(b"altered")
        reject(package, signature)
    print("更新发布离线复验通过 · Mac 真包、Windows 模拟文件、签名清单、篡改拒绝")
