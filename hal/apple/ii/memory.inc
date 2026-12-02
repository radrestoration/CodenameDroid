; The memory map of the game logic on the Apple IIe / IIc (128 KB). The logic runs in the AUXILIARY 64 KB (RAMRD, RAMWRT and ALTZP
; on); the main 64 KB holds the Hi-Res screen, the display layer and the platform (see README.md).
;
; What the display layer reads has to be in the aux bank's ordinary RAM ($0200-$BFFF): the platform reads it from main-bank code in
; the language card with RAMRD on, but the aux language card (ALTZP on) is invisible to it, because ALTZP swaps the code with it.
;
;   aux $0200-$04FF   the logic's variables (BSS); KEYBITS ($04FD) the keys held; MAPC ($0500) the lift ride's scratch page;
;                     MIRROR_TABLE ($0600); DIRTY ($0700) which characters the display layer has to redraw
;   aux $0800-$8BFF   its code and read-only data (logic.bin); SHADOW ($8C00): what the display layer has drawn
;   aux $9000-$9FFF   the sprite blocks (sprites.bin) and, in the same 4 KB, the lift ride's three player blocks
;   aux $A000-$BDFF   MAT_A, MAT_B (the screen matrices), BPAT (the characters' BBC bytes), LTILES (the levels' tile maps)
;   aux language card $D000-$FDFF (bank 1, ALTZP on): ROWS (the level as a character map), the character-sharing tables, the lift
;                     ride's slab, then the page of stubs both sides share ($FE00)
MAT_A       = $a000             ; the two screen matrices (40 x 25; the sprite pointers of the C64 are written 1016 bytes in)
MAT_B       = $a400
RIDE_MAT_A  = MAT_A
RIDE_MAT_B  = MAT_B
BPAT        = $a800             ; the BBC bytes of each character: line n of character c at BPAT + n * 256 + c  (2 KB)
LTILES      = $b000             ; the 14 levels' tile maps as they stand (a page each: $b000-$bdff)
ROWS        = $d000             ; 32 rows of 256 characters ($d000-$efff)
HEAD        = $f000             ; character sharing: hash chains
NXT         = $f100
TG          = $f200             ; the level's tile grids: 16 characters for each of the 16 nibbles
TGALT       = $f300             ; the chandelier turned the other way
SND         = $f800             ; the sound driver's variables
SLABO       = $f900             ; the lift ride's scratch (src/lift.s): the old level's slab (1280 bytes, to $fdff) ...
SLABN       = ROWS + $1800      ; ... the new level's ...
TMPB        = ROWS + $1000      ; ... the old level's characters' bytes (both in ROWS, which is made again afterwards) ...
MAPC        = $0500             ; ... old character -> character of the ride's set (a page)
SPRAREA     = $9000             ; the sprite blocks (in place: nothing is copied)
VICBASE     = SPRAREA - $40 * 64        ; the sprite pointers count 64-byte blocks from here ($8000)
SPRBASE     = $40               ; their pointer base
RIDE_PTR    = $7a               ; the lift ride's three player sprite blocks (pointer values, with p_spr_base 0)
RIDE_SPR    = VICBASE + RIDE_PTR * 64       ; = $9e80: inside the sprite area, after the blocks
MIRROR_TABLE = $0600            ; a byte with its four two-bit pixels in the other order (made at start)
mirror_table = MIRROR_TABLE
D018_A      = $20               ; values the logic stages for the C64's display register (the display layer ignores them)
D018_B      = $30
RIDE_D018_A = $24
RIDE_D018_B = $34
KEYBITS     = $04fd             ; the keys held, as the platform leaves them for hal_scan_keys (3 bytes: bit n - 1 is key n)
DIRTY       = $0700             ; 256 flags: character c has changed since the display layer last drew it
SHADOW      = $8c00             ; 24 x 40 character numbers: what the display layer has drawn (960 bytes)
RIDE_STEP   = 4                 ; the lift ride moves four rows a frame: drawing a frame takes the Apple II about 250K cycles
