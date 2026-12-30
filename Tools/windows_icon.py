"""Pack the original ICNS PNG payloads verbatim, including the small taskbar icons."""
from pathlib import Path
import struct

root = Path(__file__).resolve().parents[1]
sizes = [(16, b"icp4"), (32, b"icp5"), (64, b"ic12"), (128, b"ic07"), (256, b"ic08")]


def windows_icon():
    # iconutil may re-encode icp4/icp5 into noisy, yet structurally valid PNGs.
    source = (root / "Packaging/Icon/APlusProject.icns").read_bytes()
    if source[:4] != b"icns" or int.from_bytes(source[4:8], "big") != len(source):
        raise ValueError("Invalid ICNS header")
    layers = {}
    offset = 8
    while offset < len(source):
        tag, length = struct.unpack_from(">4sI", source, offset)
        if length < 8 or offset + length > len(source):
            raise ValueError("Invalid ICNS layer length")
        layers[tag] = source[offset + 8:offset + length]
        offset += length

    header = struct.pack("<HHH", 0, 1, len(sizes))
    payload = bytearray()
    for size, tag in sizes:
        png = layers.get(tag, b"")
        if png[:8] != b"\x89PNG\r\n\x1a\n" or png[16:24] != struct.pack(">II", size, size):
            raise ValueError(f"Missing or invalid {size}px icon layer")
        header += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32,
                              len(png), 6 + 16 * len(sizes) + len(payload))
        payload += png
    return header + payload


if __name__ == "__main__":
    (root / "Shared/APlusProject.ico").write_bytes(windows_icon())
