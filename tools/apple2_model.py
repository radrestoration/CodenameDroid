"""The Apple II picture the logic's memory describes, built independently of the 6502 display code: cell (row r, screen byte b) is
the character ROWS[disp_cam + r][disp_w + b], converted line by line for the parity of b (tools/apple2_hgr.py)."""
import apple2_hgr as hgr

CONV = hgr.conv_tables()
BPAT, ROWS = 0xA800, 0xD000                 # hal/apple/ii/memory.inc


VICBASE = 0x8000
SYM = {}


def _bits(pixel, n):
    return ((pixel >> 1) << (7 - n)) | ((pixel & 1) << (3 - n))


def sprite_pixels(m, cur_w, disp_w, labels):
    """{(x, y): colour} of the sprites over the 160 x 192 BBC-pixel picture: sprite k enabled by bit k of p_en, x = p_sx (+256 by
    p_msb) - 24 - t_xs C64 pixels (two to a BBC pixel; asserted even), plus the lag of the picture behind the camera, y = p_sy - 50;
    21 lines of 3 bytes at VICBASE + (p_ptr + p_spr_base) * 64, four two-bit pixels a byte, the left one in the high bits, 0
    transparent; sprite 0 in front."""
    rd = lambda name, i=0: m.peek("aux", labels[name] + i)
    en, msb, txs, base = rd("p_en"), rd("p_msb"), rd("t_xs"), rd("p_spr_base")
    dd = (cur_w - disp_w + 128) % 256 - 128
    px = {}
    for k in range(7, -1, -1):
        if not en >> k & 1:
            continue
        x = rd("p_sx", k) | ((msb >> k & 1) << 8)
        x = x - 24 - txs
        assert x % 2 == 0, f"sprite {k} at odd x {x}"
        bx, y0 = x // 2 + 4 * dd, rd("p_sy", k) - 50
        img = VICBASE + ((rd("p_ptr", k) + base) & 255) * 64
        for j in range(21):
            for i in range(12):
                v = (m.peek("aux", img + j * 3 + i // 4) >> (6 - 2 * (i % 4))) & 3
                if v and 0 <= bx + i < 160 and 0 <= y0 + j < 192:
                    px[(bx + i, y0 + j)] = v
    return px


def hgr_address(y, base=0x2000):
    return base + (y & 7) * 0x400 + ((y >> 3) & 7) * 0x80 + (y >> 6) * 0x28


def expected_lines(m, disp_w, disp_cam, rows=24, sprites=None):
    """{scanline: 40 bytes} for the cells the display shows, with the sprites' pixels (sprite_pixels) over them if given."""
    out = {}
    for r in range(rows):
        codes = [m.peek("aux", ROWS + ((disp_cam + r) & 31) * 256 + ((disp_w + b) & 255)) for b in range(40)]
        for l in range(8):
            line = bytearray()
            for b in range(40):
                byte = m.peek("aux", BPAT + l * 256 + codes[b])
                if sprites:
                    for n in range(4):
                        v = sprites.get((b * 4 + n, r * 8 + l))
                        if v:
                            byte = (byte & ~_bits(3, n) & 0xFF) | _bits(v, n)
                line.append(CONV[(b & 1) * 256 + byte])
            out[r * 8 + l] = bytes(line)
    return out


def screen_lines(m, rows=24):
    """The Hi-Res page the display is showing (page 2 after a scroll built the picture on it)."""
    base = 0x4000 if getattr(m, 'sw', {}).get('page2') else 0x2000
    return {y: bytes(m.main[hgr_address(y, base):hgr_address(y, base) + 40]) for y in range(rows * 8)}


def first_difference(m, disp_w, disp_cam, labels=None, cur_w=None):
    sprites = sprite_pixels(m, cur_w, disp_w, labels) if labels else None
    want, got = expected_lines(m, disp_w, disp_cam, sprites=sprites), screen_lines(m)
    for y in range(192):
        if want[y] != got[y]:
            b = next(i for i in range(40) if want[y][i] != got[y][i])
            return f"scanline {y} (cell row {y // 8}, byte {b}): got {got[y][b]:02x} want {want[y][b]:02x}"
    return None
