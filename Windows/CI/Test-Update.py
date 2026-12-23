"""Exercise public release discovery and the real WinSparkle download without a user profile."""
import ctypes
import hashlib
import json
import os
from pathlib import Path
import plistlib
import subprocess
import threading
import urllib.request

if os.getenv("RUNNER_ENVIRONMENT") != "github-hosted" or os.getenv("GITHUB_ACTIONS") != "true":
    raise SystemExit("Only run on a disposable Windows runner.")
repo = "cznbnbnb/APlus-Project"
version = plistlib.loads(Path("Packaging/Info.plist").read_bytes())["CFBundleShortVersionString"]
base = "APlus-Project-" + version
win = base + "-win-x64"
index = urllib.request.Request(f"https://api.github.com/repos/{repo}/releases?per_page=30",
                               headers={"User-Agent": "APlus-Project/" + version})
with urllib.request.urlopen(index, timeout=30) as response:
    catalog = response.read().decode()
release = next(r for r in json.loads(catalog) if r["tag_name"] == "v" + version and not r["draft"] and not r["prerelease"])
assets = {a["name"]: a for a in release["assets"] if a["state"] == "uploaded" and a["size"] > 0}
assert {base + "-app-macOS-arm64.zip", base + "-macOS-arm64.xml", win + ".msi", win + ".xml"} <= assets.keys()
assert "## 本版更新" in release["body"]
print("Public catalog contains both updates and notes", version, flush=True)

dll = ctypes.CDLL(str(Path("Windows/Dependencies/winsparkle/WinSparkle.dll").resolve()))
feed = f"https://github.com/{repo}/releases/download/v{version}/{win}.xml"
done = threading.Event()
downloads = []


@ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_wchar_p)
def received(file):
    downloads.append(Path(file))
    done.set()
    return 1  # Take over from WinSparkle. Never auto-run the downloaded file.


@ctypes.CFUNCTYPE(None)
def failed():
    done.set()


if dll.win_sparkle_set_eddsa_public_key(Path("Shared/UpdateKey.txt").read_bytes().strip()) != 1:
    raise SystemExit("WinSparkle rejected the application update key.")
dll.win_sparkle_set_app_details("APlus Project", "APlus Project", "1.0.0")
dll.win_sparkle_set_appcast_url(feed.encode())
dll.win_sparkle_set_automatic_check_for_updates(0)
dll.win_sparkle_set_user_run_installer_callback(received)
dll.win_sparkle_set_error_callback(failed)
dll.win_sparkle_set_did_not_find_update_callback(failed)
dll.win_sparkle_init()
try:
    dll.win_sparkle_check_update_with_ui_and_install()
    if not done.wait(240) or not downloads:
        raise SystemExit("WinSparkle could not download and verify " + feed)
    package = downloads[0]
    assert package.suffix.lower() == ".msi"
    assert "sha256:" + hashlib.sha256(package.read_bytes()).hexdigest() == assets[win + ".msi"]["digest"]
    print("WinSparkle accepted the public MSI and its digest matches the release", flush=True)
    os.environ["APLUS_PROJECT_HOME"] = str(Path(os.environ["RUNNER_TEMP"]) / "update-check")
    subprocess.run(["msiexec.exe", "/i", package, "/qn", "/norestart"], check=True)
    cli = Path(os.environ["LOCALAPPDATA"]) / "Programs/APlus Project/aplus-project.exe"
    assert subprocess.check_output([cli, "--version"]).decode().strip() == "APlus Project " + version
    request = json.dumps(dict(action="softwareUpdate", releases=catalog)) + "\n"
    result = json.loads(subprocess.check_output([cli, "--desktop"], input=request.encode()))
    update = result["update"]
    assert update["version"] == version and update["upToDate"] and update["summary"]
    print("Installed the downloaded update. Current version and release notes verified.", version)
finally:
    dll.win_sparkle_cleanup()
