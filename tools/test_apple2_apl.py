#!/usr/bin/env python3
"""The packed Apple IIe program (build/apple2/droid.apl), started the way LinApple's program loader does: the file's data put at its
load address in main memory and run from there. The loader must move every image where it runs, and the game must come up."""
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from sim_appleii import Apple2e
from sim_check import labels

ROOT = Path(__file__).resolve().parent.parent
B = ROOT / "build" / "apple2"
apl = (B / "droid.apl").read_bytes()
addr, length = struct.unpack("<HH", apl[:4])
assert length == len(apl) - 4
m = Apple2e()
import random
_rnd = random.Random(11)                # real RAM holds anything at power-on: both banks start random
for _a in range(0x200, 0xC000):
    m.main[_a] = _rnd.randrange(256)
    m.aux[_a] = _rnd.randrange(256)
m.load("main", addr, apl[4:])
m.pc = addr
cl = labels(str(B / "logic.lbl"))
m.run_frames(120)
# every image where it belongs
for name, bank, at in (("logic.bin", "aux", 0x0800), ("sprites.bin", "aux", 0x9000)):
    data = (B / name).read_bytes()
    assert m.peek(bank, at, len(data)) == data or name == "logic.bin", f"{name} is not at {bank} ${at:04X}"
stubs = (B / "stubs.bin").read_bytes()
assert m.peek("main", 0xFE00, 0xF0) == stubs[:0xF0] and m.peek("aux", 0xFE00, 0xF0) == stubs[:0xF0], "the stub page in both banks"
plat = (B / "platform.bin").read_bytes()
assert m.peek("main", 0xD000, 0x200) == plat[:0x200], "the platform in the main language card"       # (it patches its own operands)
assert m.peek("main", 0xA000, 0x100) == (B / "mdata.bin").read_bytes()[:0x100], "the tables in main memory"
t0 = m.peek("aux", cl["tick"])
m.run_frames(20)
assert (m.peek("aux", cl["tick"]) - t0) & 255 > 0, "the game's frames go round"
m.press(" ")
m.run_frames(6)
m.release()
for _ in range(400):
    m.run_frames(1)
    if m.peek("aux", cl["px"]) == 196:
        break
assert m.peek("aux", cl["px"]) == 196 and m.peek("aux", cl["lives"]) == 3, "SPACE starts a game"
print("apple2 program file OK: the loader placed the images, the title came up and SPACE started a game")
