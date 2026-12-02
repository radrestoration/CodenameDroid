# Apple IIe / IIc (128 KB)

Colour Hi-Res (280 x 192): black, white, orange for the BBC's red and blue for its cyan; 40 x 24 cells of 7 dots by 8 lines; the camera
moves the picture two cells at a time. Plain 6502 code. `./run-apple2.sh` builds and runs it in LinApple (set `LINAPPLE` in
`tools.cfg`); `make test-apple2` runs the headless checks (an Apple IIe simulator, `tools/sim_appleii.py`, no emulator).

## Why it is built the way it is

The shared logic and its tables need about 55 KB, the Hi-Res page 8 KB and the display layer several more: more than one 64 KB bank.
So the machine's two banks are used:

* **auxiliary bank** (RAMRD, RAMWRT and ALTZP on): the game logic - `src/` assembled with `logic_hal.s` (`logic.s`, `logic.cfg`,
  `memory.inc`). Code and read-only data at $0800, the sprite blocks at $9000, the matrices, characters and level tile maps at
  $A000, the level map `ROWS` and the character-sharing tables in the language card.
* **main bank**: the Hi-Res page and the platform (`platform.s`, `display.s`): the keyboard, the frame loop, the display layer. Its code
  and glyph tables are in the main language card ($D000 up), so that it can turn RAMRD on to read the logic's memory and RAMWRT to write it
  without changing what is being executed. What the display layer reads has to be in the aux bank's ordinary RAM, not in its
  language card (ALTZP swaps the language card, and with it the code).
* **the page of stubs** (`stubs.s`, $FE00 of both language cards, the same code): the soft switches are flipped from inside it. The
  logic's calls out (`frame_wait`, `wait_frames`, `hal_store_char`, `hal_main`, BORDER) and the platform's calls in (`compute_frame`,
  `logic_start`, and a peek at the aux language card) go through it; only the two stack pointers differ between the copies.

## Colour

Every Hi-Res byte has bit 7 set (second palette): a lone lit dot is orange in an odd screen column and blue in an even one, two
neighbours are white. A BBC byte (four pixels) becomes seven dots; one pixel gets a single dot, the one that loses least
(`tools/apple2_hgr.py`). A dot's colour depends on the parity of its column, so each character has two glyphs, for even and odd
screen bytes, and the picture only moves by whole pairs of bytes: the display lags the camera by up to a cell and shifts two at a time.
Sprites are drawn in the BBC's pixel format over the character and converted with the cell, so they follow the same rules.

## Loading

`droid.apl` (tools/pack_apple2.py) is LinApple's program file: `loader.s` at $0800, then the images; the loader moves each where it
runs and jumps to `plat_boot`. A bootable disk is not done yet.

## Speed

About 90% of the BBC's game speed (the main loop counts the video frames a pass took, by looking at the vertical blank now and then,
and the logic catches up), at 10 - 15 pictures a second. A scroll moves the picture 8 cells at a time and costs about 240,000 cycles, an idle frame about 35,000. A scroll (sideways or a row up/down) is built on the hidden Hi-Res page 2 ($4000: the visible page is copied shifted into it, the uncovered cells and the sprites drawn there) and shown by flipping to it when the pass is done, so no half-drawn picture is ever seen; the page being drawn on is `pg` in display.s. Main memory: the display's small buffers at $0800, the sprite layer at $6000, the sprite tables at $A000.

The Apple II keyboard holds one key at a time, so a key pressed while another is held hides it: the platform keeps the last direction key while an action key (jump = RETURN, fire = `=`) is pressed, as long as some key is down; the Open Apple button (jump) and Solid Apple (fire) are separate and always combine.
