#!/usr/bin/env python3
"""Pack the Apple IIe version into build/apple2/droid.apl, the program file LinApple loads and runs (-P): loader.bin at $0800, then
the images, each padded to whole pages, with the loader's table filled in. (A bootable disk is a separate step.)"""
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
B = ROOT / "build" / "apple2"
IMAGES = [("logic.bin", 0x08, 0), ("sprites.bin", 0x90, 0), ("platform.bin", 0xD0, 1), ("stubs.bin", 0xFE, 1), ("stubs.bin", 0xFE, 2), ("mdata.bin", 0xA0, 1)]


def main():
    loader = bytearray((B / "loader.bin").read_bytes())
    assert len(loader) <= 0x100, "the loader must fit in the page before the images"
    labels = {}
    for line in (B / "loader.lbl").read_text().splitlines():
        p = line.split()
        if len(p) == 3 and p[0] == "al":
            labels[p[2].lstrip(".")] = int(p[1], 16)
    table = labels["table"] - 0x0800
    loader += bytes(0x100 - len(loader))
    body = bytearray()
    cache = {}
    for i, (name, dest, mode) in enumerate(IMAGES):
        if name not in cache:
            data = (B / name).read_bytes()
            data += bytes(-len(data) % 256)
            cache[name] = (0x09 + len(body) // 256, data)
            body += data
        src, data = cache[name]
        loader[table + 6 * i:table + 6 * i + 4] = bytes([src, dest, len(data) // 256, mode])
    end = 0x0800 + len(loader) + len(body)
    assert end <= 0xBF00, f"the program would end at ${end:04X}"
    out = struct.pack("<HH", 0x0800, len(loader) + len(body)) + bytes(loader) + bytes(body)
    (B / "droid.apl").write_bytes(out)
    print(f"droid.apl: {len(out)} bytes, loaded at $0800 to ${end:04X}")


if __name__ == "__main__":
    main()
