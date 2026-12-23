"""Finish an explicitly requested Windows release. The signing step runs offline."""
import argparse
import base64
import os
from pathlib import Path
import plistlib
import subprocess

from publish import add_windows, repo, windows_digest, windows_release
from sign_updates import latest_changes, make_feed


def sign_windows(msi, info, public, seed, notes):
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey

    private = Ed25519PrivateKey.from_private_bytes(base64.b64decode(seed.strip(), validate=True))
    verifier = Ed25519PublicKey.from_public_bytes(base64.b64decode(public, validate=True))

    def sign(action, package, signature=None):
        if action == "-p":
            return base64.b64encode(private.sign(package.read_bytes())).decode("ascii")
        verifier.verify(base64.b64decode(signature, validate=True), package.read_bytes())

    return make_feed(msi, info, public, notes, sign)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("step", choices=["download", "sign", "publish"])
    step = parser.parse_args().step
    info = plistlib.loads(Path("Packaging/Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    if version != os.environ["RELEASE_VERSION"]:
        raise SystemExit("申请发布的版本与主线版本不同。")
    tag = "v" + version
    msi = Path(".work") / f"APlus-Project-{version}-win-x64.msi"
    digest = os.environ["MSI_SHA256"]
    if step == "download":
        release = windows_release(tag)
        if not any(a["name"] == msi.name and a["state"] == "uploaded" and a["digest"] == "sha256:" + digest
                   for a in release["assets"]):
            raise SystemExit("正式发布中没有与本次请求一致的完整 MSI。")
        subprocess.run(["gh", "release", "download", tag, "-R", repo, "--pattern", msi.name,
                        "--dir", msi.parent], check=True)
    elif step == "sign":
        seed = os.environ.pop("APLUS_UPDATE_KEY")
        if windows_digest(version, msi) != digest:
            raise SystemExit("下载的 MSI 与 Windows 提交的校验值不同。")
        public = Path("Shared/UpdateKey.txt").read_text().strip()
        _, notes = latest_changes()
        print(sign_windows(msi, info, public, seed, notes))
    else:
        add_windows(tag, msi)


if __name__ == "__main__":
    main()
