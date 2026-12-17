"""Pack the existing, pixel-aligned icon resources into a Windows ICO on macOS."""
from pathlib import Path
import struct
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as folder:
    iconset = Path(folder) / "APlus.iconset"
    subprocess.run(["iconutil", "-c", "iconset", "-o", iconset, root / "Packaging/Icon/APlusProject.icns"], check=True)
    sizes = [(16,"16x16"), (32,"32x32"), (64,"32x32@2x"), (128,"128x128"), (256,"256x256")]
    header = struct.pack("<HHH", 0, 1, len(sizes))
    payload = bytearray()
    for size, name in sizes:
        png = (iconset / ("icon_" + name + ".png")).read_bytes()
        if png[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", png[16:24]) != (size, size):
            raise ValueError("Unexpected icon resource: " + name)
        header += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32,
                              len(png), 6 + 16 * len(sizes) + len(payload))
        payload += png
    (root / "Shared/APlusProject.ico").write_bytes(header + payload)
