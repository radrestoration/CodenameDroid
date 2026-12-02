"""An Apple IIe (128 KB, 6502) for the headless tests: tools/sim6502.py's NMOS 6502 with the IIe's memory map - main and auxiliary
64 KB with RAMRD / RAMWRT / ALTZP, the language card (RAM read / write enable, banks 1 and 2, the two-reads rule), the keyboard and
buttons, the vertical-blank flag, and a record of the display switches. No ROM (reads of ROM give 0), no 80STORE, no interrupts."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from sim6502 import CPU

FRAME = 17030                       # CPU cycles in a video frame (65 x 262); the vertical blank is the last 70 of the 262 lines
VBL_START = 65 * 192


class Apple2e(CPU):
    def __init__(self):
        super().__init__()
        self.main = bytearray(0x10000)
        self.aux = bytearray(0x10000)
        self.lc2 = {False: bytearray(0x1000), True: bytearray(0x1000)}      # bank 2 of the language card: [aux?] -> $D000-$DFFF
        self.ramrd = self.ramwrt = self.altzp = False
        self.lc_read = self.lc_write = self.lc_bank2 = False
        self.prewrite = False
        self.key = 0                # last key (bit 7 = strobe)
        self.key_down = False
        self.buttons = [False, False, False]
        self.sw = {"text": True, "mixed": False, "page2": False, "hires": False}
        self.watch = {}             # address -> fn(cpu, write, value): called for loads / stores of I/O addresses

    # ---- memory
    def _arr(self, a, write):
        if a < 0x200:
            return self.aux if self.altzp else self.main
        if a < 0xC000:
            return self.aux if (self.ramwrt if write else self.ramrd) else self.main
        return self.aux if self.altzp else self.main

    def rd(self, a):
        a &= 0xFFFF
        if a < 0xC000:
            return self._arr(a, False)[a]
        if a < 0xD000:
            return self._io_read(a)
        if not self.lc_read:
            return 0
        if a < 0xE000 and self.lc_bank2:
            return self.lc2[self.altzp][a - 0xD000]
        return self._arr(a, False)[a]

    def wr(self, a, v):
        a &= 0xFFFF
        v &= 0xFF
        if a < 0xC000:
            self._arr(a, True)[a] = v
        elif a < 0xD000:
            self._io_write(a, v)
        elif self.lc_write:
            if a < 0xE000 and self.lc_bank2:
                self.lc2[self.altzp][a - 0xD000] = v
            else:
                self._arr(a, True)[a] = v
        for h in self.write_hooks:
            h(a, v)

    def push(self, v):
        self.wr(0x100 + self.sp, v)
        self.sp = (self.sp - 1) & 0xFF

    def pull(self):
        self.sp = (self.sp + 1) & 0xFF
        return self.rd(0x100 + self.sp)

    # ---- the I/O page
    def _io_read(self, a):
        off = a & 0xFF
        if a in self.watch:
            self.watch[a](self, False, 0)
        if off == 0x00:
            return self.key
        if off == 0x10:
            r = (0x80 if self.key_down else 0) | (self.key & 0x7F)
            self.key &= 0x7F
            return r
        if off == 0x19:
            return 0x00 if self.cycles % FRAME >= VBL_START else 0x80
        if off in (0x61, 0x62, 0x63):
            return 0x80 if self.buttons[off - 0x61] else 0
        if off == 0x13: return 0x80 if self.ramrd else 0
        if off == 0x14: return 0x80 if self.ramwrt else 0
        if off == 0x16: return 0x80 if self.altzp else 0
        if 0x50 <= off <= 0x57:
            self._display_switch(off)
        if 0x80 <= off <= 0x8F:
            self._lc(off)
        return 0

    def _io_write(self, a, v):
        off = a & 0xFF
        if a in self.watch:
            self.watch[a](self, True, v)
        if off in (0x02, 0x03):
            self.ramrd = bool(off & 1)
        elif off in (0x04, 0x05):
            self.ramwrt = bool(off & 1)
        elif off in (0x08, 0x09):
            self.altzp = bool(off & 1)
        elif off == 0x10:
            self.key &= 0x7F
        elif 0x50 <= off <= 0x57:
            self._display_switch(off)
        elif 0x80 <= off <= 0x8F:
            self.prewrite = False

    def _display_switch(self, off):
        self.sw[("text", "mixed", "page2", "hires")[(off - 0x50) // 2]] = bool(off & 1)

    def _lc(self, off):
        self.lc_bank2 = not (off & 8)
        low = off & 3
        self.lc_read = low in (0, 3)
        if off & 1:
            if self.prewrite:
                self.lc_write = True
            self.prewrite = True
        else:
            self.lc_write = False
            self.prewrite = False

    # ---- helpers for tests: direct access to a bank, whatever the switches say
    def load(self, bank, addr, data):
        """bank 'main' / 'aux' (the language card's bank 1 and the $E000 up are in the same arrays)."""
        arr = self.aux if bank == "aux" else self.main
        arr[addr:addr + len(data)] = data

    def peek(self, bank, addr, n=1):
        arr = self.aux if bank == "aux" else self.main
        return bytes(arr[addr:addr + n]) if n > 1 else arr[addr]

    def press(self, ch, down=True):
        self.key = (ch if isinstance(ch, int) else ord(ch)) | 0x80
        self.key_down = down

    def release(self):
        self.key_down = False

    def run_frames(self, frames, trap=None, limit=40_000_000):
        """Run until `frames` video frames of simulated time have passed."""
        end = self.cycles + frames * FRAME
        n = 0
        while self.cycles < end:
            self.step()
            n += 1
            if n > limit:
                raise AssertionError("instruction limit")
