#!/usr/bin/env python3
"""The Apple IIe build, step 1: the images in place, the platform boots, the logic reaches its title screen through the stub page
(aux memory, ALTZP, the language card), SPACE starts a game, and frames go round."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from sim_appleii import Apple2e, FRAME
from sim_check import labels

ROOT = Path(__file__).resolve().parent.parent
B = ROOT / "build" / "apple2"
sym = {k[2:]: int(v.lstrip("$"), 16) for k, v in
       (l.split(" = ") for l in (B / "logic_syms.inc").read_text().splitlines() if " = " in l and l.startswith("L_"))}
cl = labels(str(B / "logic.lbl"))
PLAT_BOOT, PLAT_MAIN, PLAT_FRAME = 0xD00C, 0xD009, 0xD000

m = Apple2e()
import random
_rnd = random.Random(7)                 # real RAM holds anything at power-on: the buffers must not rely on zero
for _a in list(range(0x10, 0xF0)) + list(range(0x0800, 0xA000)):
    m.main[_a] = _rnd.randrange(256)


def install():
    m.load("aux", 0x0800, (B / "logic.bin").read_bytes())
    m.load("aux", 0x9000, (B / "sprites.bin").read_bytes())
    m.load("main", 0xD000, (B / "platform.bin").read_bytes())
    m.load("main", 0xA000, (B / "mdata.bin").read_bytes())
    stubs = (B / "stubs.bin").read_bytes()
    m.load("main", 0xFE00, stubs)
    m.load("aux", 0xFE00, stubs)


def lv(name, i=0):
    return m.peek("aux", cl[name] + i)


install()
m._lc(0x0B)                         # what the loader does before it jumps: language card bank 1, read RAM, write RAM
m._lc(0x0B)
m.pc = PLAT_BOOT
m.run_frames(60)
t0 = lv("tick")
m.run_frames(10)
assert (lv("tick") - t0) & 0xFF >= 2, f"the logic is waiting in the title screen and the frame count goes round: tick {t0} -> {lv('tick')}"
print(f"boot: the logic reached its title screen (tick {lv('tick')}), the platform's frames count")
m.press(" ")
m.run_frames(4)
m.release()
for _ in range(300):                    # building a level takes a while at 1 MHz
    m.run_frames(1)
    if lv("px") == 196:
        break
assert lv("level") == 0 and lv("lives") == 3 and lv("px") == 196, f"a new game: level {lv('level')} lives {lv('lives')} px {lv('px')}"
print(f"game: SPACE starts level 0 (px {lv('px')}, lives {lv('lives')}); {m.cycles} cycles")


# ---- the display: the picture equals the model built from ROWS and BPAT, every frame, standing and walking
import apple2_model as model
plat = labels(str(B / "platform.lbl"))
zp = lambda name: m.main[plat[name]]


def at_top_of_frame():
    """Run to the top of the platform's main loop: the last frame has been shown, the next not started."""
    for _ in range(3_000_000):
        m.step()
        if m.pc == plat["plat_main"]:
            return
    raise AssertionError("never came round to the top of the main loop")


def check(what):
    base, en = lv("p_spr_base"), lv("p_en")
    for k in range(8):
        if en >> k & 1:
            at = sym["VICBASE"] + ((lv("p_ptr", k) + base) & 255) * 64
            assert sym["SPRAREA"] <= at < sym["SPRAREA"] + 0xE00, f"{what}: sprite {k}'s image at ${at:04X} is not in the sprite blocks"
    diff = model.first_difference(m, zp("disp_w"), zp("disp_cam"), cl, m.peek("aux", cl["cur_w"]))
    assert diff is None, f"{what}: the picture differs from the level at {diff} (window {zp('disp_w')}, {zp('disp_cam')})"


for _ in range(3):
    at_top_of_frame()
check("first picture")
print(f"display: the first picture equals the level (window {zp('disp_w')}, {zp('disp_cam')})")
for n in range(40):
    at_top_of_frame()
    check(f"standing, frame {n}")
print("display: standing still, 40 frames")
m.press("X", True)
moves = 0
last = zp("disp_w")
for n in range(150):
    m.press("X", True)
    at_top_of_frame()
    check(f"walking right, frame {n}")
    if zp("disp_w") != last:
        moves += 1
        last = zp("disp_w")
m.release()
print(f"display: walking right for 150 frames moved the picture {moves} times (to {zp('disp_w')}); every frame equals the level")


# walking left, and the camera moving up and down (the picture shifts a row), and a jump of the window
m.release()
for _ in range(10):
    at_top_of_frame()
last, moves = zp("disp_w"), 0
costs = []
for n in range(150):
    m.press("Z", True)
    c0 = m.cycles
    at_top_of_frame()
    costs.append(m.cycles - c0)
    check(f"walking left, frame {n}")
    if zp("disp_w") != last:
        moves += 1
        last = zp("disp_w")
m.release()
print(f"display: walking left for 150 frames moved the picture {moves} times (to {zp('disp_w')}); every frame equals the level; "
      f"a frame takes {sum(costs) // len(costs)} cycles on average, at most {max(costs)}")
want_cam = cl["want_cam"]
for delta in (1, 1, -1, -1, -1, 1):
    cam = m.peek("aux", cl["cur_cam"])
    if not 0 <= cam + delta <= 7:
        continue
    m.aux[want_cam] = cam + delta
    for _ in range(4):
        at_top_of_frame()
    check(f"camera {cam} -> {cam + delta}")
print(f"display: the camera moved up and down by a row (to row {zp('disp_cam')}); every frame equals the level")
m.aux[cl["t_w"]] = (m.peek("aux", cl["cur_w"]) + 20) & 0xFF
for _ in range(60):
    at_top_of_frame()
check("a jump of the window")
print(f"display: the window jumped (to {zp('disp_w')}); the picture equals the level")


# ---- the sprites: walk, jump, fire, kneel and crawl; every frame equals the model (sprite pixels over the characters)
def play(frames, key=None, apple=(False, False), what=""):
    seen = set()
    for n in range(frames):
        if key:
            m.press(key, True)
        else:
            m.release()
        m.buttons[0], m.buttons[1] = apple
        at_top_of_frame()
        check(f"{what}, frame {n}")
        seen.add(bin(m.peek("aux", cl["p_en"])))
    m.release()
    m.buttons[0] = m.buttons[1] = False
    return seen


enabled = set()
enabled |= play(24, "X", (False, False), "walking")
enabled |= play(30, "X", (True, False), "jumping right")
enabled |= play(30, None, (False, False), "landing")
enabled |= play(40, "Z", (False, True), "walking left firing")
enabled |= play(24, None, (False, True), "firing")
enabled |= play(16, "/", (False, False), "kneeling")
enabled |= play(12, None, (False, False), "kneeling, key up")
enabled |= play(16, "/", (False, False), "crawling")
enabled |= play(40, "X", (False, False), "crawling right")
enabled |= play(30, None, (False, False), "stopped")
print(f"sprites: 266 frames of walking, jumping, firing, kneeling and crawling each equal the model; sprite sets seen: {sorted(enabled)}")
print("apple2 boot OK")


# ---- jump while walking: the keyboard holds one key at a time, so RETURN (jump) hides X (right); the platform keeps the direction
m.release()
for _ in range(5):
    at_top_of_frame()
m.press("X", True)
for _ in range(6):
    at_top_of_frame()
m.press("\r", True)                      # RETURN arrives while X is still down
at_top_of_frame()
bits = bytes(m.peek("aux", sym["KEYBITS"], 3))
want = lambda k: (bits[(k - 1) // 8] >> ((k - 1) % 8)) & 1
assert want(1) and want(7), f"RETURN pressed while X is held: right (1) and jump (7) both held, got {bits.hex()}"   # K_RIGHT, K_JUMP
for _ in range(3):                       # the latch still says RETURN but it is not a new press: right stays, jump was a tap
    at_top_of_frame()
bits = bytes(m.peek("aux", sym["KEYBITS"], 3))
assert want(1) and not want(7), f"after the tap: right held, jump not, got {bits.hex()}"
m.release()
for _ in range(3):
    at_top_of_frame()
if True:
    b2 = bytes(m.peek("aux", sym["KEYBITS"], 3))
    assert b2 == bytes(3), f"all keys up: nothing held, got {b2.hex()}"
print("keys: RETURN while X is held gives right + jump together; all up clears both")
