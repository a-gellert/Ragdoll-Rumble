import os
import struct
import zlib


def chunk(tag, data):
    return (
        struct.pack(">I", len(data))
        + tag
        + data
        + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    )


def write_png(path, rgba):
    raw = b"\x00" + bytes(rgba)
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


out = os.path.join(os.path.dirname(__file__), "..", "assets", "textures")
os.makedirs(out, exist_ok=True)
colors = {
    "orange": (255, 120, 50, 255),
    "green": (80, 150, 95, 255),
    "blue": (70, 130, 210, 255),
    "white": (255, 255, 255, 255),
    "dark": (30, 34, 44, 255),
    "red": (220, 80, 70, 255),
    "yellow": (240, 200, 70, 255),
    "purple": (150, 100, 220, 255),
}
for name, rgba in colors.items():
    write_png(os.path.join(out, name + ".png"), rgba)
    print(name + ".png")
