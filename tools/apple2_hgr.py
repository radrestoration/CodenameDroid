"""Colour Hi-Res for the Apple II version: how a BBC byte (four pixels of two bits) becomes the seven dots of a Hi-Res byte.

All bytes use the second palette (bit 7 set): a lit dot alone shows orange in an odd screen column and blue in an even one, two
neighbouring lit dots show white, and dark is black. The BBC's red becomes orange, its cyan blue. A cell is four BBC pixels (eight
dots' worth) in one byte (seven dots), so one pixel gets a single dot; which one is chosen to lose least. The colour of a dot depends
on the parity of its column, so a byte is encoded for the parity of its screen byte (0 or 1), and the picture only ever moves by
whole pairs of bytes."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bbcmem

ORANGE_PARITY = 1           # a lit dot alone in an odd column is orange (even: blue): HCOLOR 5 ($AA) is dots 1, 3, 5 of an even byte
BLACK, RED, CYAN, WHITE = 0, 1, 2, 3


def _render(dots, parity):
    """What each of the seven dots of a byte shows: 0 dark, RED (orange), CYAN (blue) or WHITE (a lit neighbour in the byte)."""
    out = []
    for i in range(7):
        if not dots[i]:
            out.append(BLACK)
        elif (i > 0 and dots[i - 1]) or (i < 6 and dots[i + 1]):
            out.append(WHITE)
        else:
            out.append(RED if ((parity + i) & 1) == ORANGE_PARITY else CYAN)
    return out


def _pixel_cost(target, shown, width_one):
    """How far the dots a pixel got (their rendered colours) are from the pixel's colour."""
    lit = [c for c in shown if c != BLACK]
    if target == BLACK:
        return 2.0 * len(lit)
    if not lit:
        return 3.0
    if target == WHITE:
        return sum(0.0 if c == WHITE else 1.0 for c in lit) + (0.5 if len(lit) < len(shown) and not width_one else 0.0)
    return sum(0.0 if c == target else (1.5 if c == WHITE else 2.5) for c in lit)


def encode(byte, parity):
    """The Hi-Res byte (bit 7 set) for BBC byte `byte` at a screen byte of the given parity: of every way to give one pixel a single
    dot and the others two, and every pattern of the seven dots, the one whose rendered colours (a lit dot beside another shows
    white, which is what ruins detailed art) are closest to the four pixels."""
    px = bbcmem.pixels(byte)
    best = None
    for k in range(4):
        groups = []
        s = 0
        for p in range(4):
            w = 1 if p == k else 2
            groups.append(range(s, s + w))
            s += w
        for pattern in range(128):
            dots = [(pattern >> i) & 1 for i in range(7)]
            shown = _render(dots, parity)
            cost = sum(_pixel_cost(px[p], [shown[i] for i in groups[p]], len(groups[p]) == 1) for p in range(4))
            key = (cost, bin(pattern).count("1"), k, pattern)
            if best is None or key < best[0]:
                best = (key, pattern)
    return 0x80 | best[1]


def table(parity):
    return bytes(encode(b, parity) for b in range(256))


def conv_tables():
    """512 bytes: the conversion for even screen bytes, then for odd ones."""
    return table(0) + table(1)


def slot_bits(pixel, n):
    """The bits of a BBC byte (MODE 5) for a pixel value 0 - 3 in pixel slot n (0 - 3, left to right)."""
    return ((pixel >> 1) << (7 - n)) | ((pixel & 1) << (3 - n))


def sprite_tables():
    """A sprite byte is four two-bit pixels (the C64's multicolour format, the left one in the high bits). Placed s (0 - 3) BBC
    pixels into a cell, its first 4 - s pixels fall in that cell (table A: BBC format, slots s ..) and the others in the next cell
    (table B: slots 0 ..). Then MASK: from such a byte the bits to replace (both bits of every non-transparent pixel)."""
    a = bytearray()
    b = bytearray()
    for s in range(4):
        for byte in range(256):
            px = [(byte >> (6 - 2 * j)) & 3 for j in range(4)]
            da = db = 0
            for j in range(4):
                if s + j < 4:
                    da |= slot_bits(px[j], s + j)
                else:
                    db |= slot_bits(px[j], s + j - 4)
            a.append(da)
            b.append(db)
    mask = bytearray()
    for d in range(256):
        t = ((d >> 4) | d) & 0x0F
        mask.append(t | (t << 4))
    return bytes(a), bytes(b), bytes(mask)


def rgb_of_line(bytes_):
    """Rough colours of a Hi-Res scanline (a list of bytes, left to right, all with bit 7 set) as a list of (r, g, b) per dot."""
    dots = []
    for b in bytes_:
        for i in range(7):
            dots.append((b >> i) & 1)
    out = []
    for x, d in enumerate(dots):
        if not d:
            out.append((0, 0, 0))
        elif (x > 0 and dots[x - 1]) or (x + 1 < len(dots) and dots[x + 1]):
            out.append((255, 255, 255))
        else:
            out.append((255, 106, 60) if (x & 1) == ORANGE_PARITY else (20, 207, 253))
    return out


if __name__ == "__main__":
    out = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "build", "apple2")
    os.makedirs(out, exist_ok=True)
    a, b, mask = sprite_tables()
    data = conv_tables() + a + b + mask         # $000 even, $100 odd conversion; $200 sprite table A (4 x 256), $600 B, $a00 mask
    open(os.path.join(out, "conv.bin"), "wb").write(data)
    print(f"conv.bin: {len(data)} bytes")
