; The memory map of the game logic on this platform: where it keeps its tables. The C64's (VIC-II bank 3); the IIgs keeps it so that
; the logic and its data run unchanged in a bank of their own. A platform with other constraints (hal/apple/ii/) has its own.
; ---- memory
BPAT        = $ee00             ; the BBC bytes of each character: line n of character c at BPAT + n * 256 + c
HEAD        = $f600             ; character sharing: hash chains
NXT         = $f700
TG          = $f800             ; the level's tile grids: 16 characters for each of the 16 nibbles
TGALT       = $f900             ; the chandelier turned the other way
ROWS        = $a000             ; 32 rows of 256 characters ($a000-$bfff)
CHARSET     = $c000             ; VIC-II bank 3
MAT_A       = $c800
MAT_B       = $cc00
RIDE_CHARSET = $d000            ; lift display charset; ride sprites are staged at $de80
RIDE_MAT_A  = MAT_A
RIDE_MAT_B  = MAT_B
STAGE_CHARSET = $d800           ; next level's charset while the ride is displayed
SPRAREA     = $d000             ; the sprite blocks, copied under the I/O area at start
SPRBASE     = $40               ; their pointer base
D018_A      = $20
D018_B      = $30
RIDE_D018_A = $24
RIDE_D018_B = $34
LTILES      = $e000             ; the 14 levels' tile maps as they stand (a page each: $e000-$edff)
MIRROR_TABLE = $0600            ; a byte with its four two-bit pixels in the other order (made at start)
mirror_table = MIRROR_TABLE
SND         = $fa00             ; the sound driver's variables
VICBASE     = $c000             ; the sprite pointers count 64-byte blocks from here
RIDE_PTR    = $7a               ; the lift ride's three player sprite blocks (pointer values, with p_spr_base 0)
RIDE_SPR    = VICBASE + RIDE_PTR * 64       ; = $de80
SLABO       = $fa80             ; the lift ride's scratch (src/lift.s): the old level's slab (renumbered characters) ...
SLABN       = $b800             ; ... the new level's ...
TMPB        = $b000             ; ... the old level's characters' bytes (both in ROWS, which is made again afterwards) ...
MAPC        = $0500             ; ... old character -> character of the ride's set (a page)
