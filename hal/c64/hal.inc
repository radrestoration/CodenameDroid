; The C64's side of the contract with the shared game logic (see hal/README.md).

IRQLINE     = 20                ; the raster line of the frame interrupt

; the border shows the time in a build with PROFILE: blue the game, red the screen matrix, black idle
.macro BORDER colour
.ifdef PROFILE
    lda #colour
    sta $d020
.endif
.endmacro


; ---- the contract's macros (small enough to be inlined) ----------------------------------------------------------------------

; HAL_WAIT_SHOWN: the logic has set `ready` (a picture is staged): wait until the display has taken it over. The C64's raster
; interrupt does that, and clears `ready`.
.macro HAL_WAIT_SHOWN
:   lda ready
    bne :-
.endmacro

; the RAM under the C64's I/O area is visible to the CPU / the I/O area is back (the sprite blocks live under it)
.macro HAL_RAM_UNDER_IO
    lda #$34
    sta $01
.endmacro

.macro HAL_IO_VISIBLE
    lda #$35
    sta $01
.endmacro

; HAL_SPRITES_ENABLE: the sprite enable mask is in A
; HAL_POLL_TIME: between long jobs, let the platform look at the clock: nothing here
.macro HAL_POLL_TIME
.endmacro

.macro HAL_TITLE_TICK              ; the title loop's step counter, once a pass (a pass is one frame here)
    lda ta
    clc
    adc add
    sta ta
.endmacro

; HAL_TEXT_PIXELS: a font byte (the red pixels of a glyph, low nibble) in A, and the byte to store in A: nothing here
; HAL_MATRIX_TOUCH: the logic changes a cell of the shown matrix (A, X and Y kept, or A free): nothing here
.macro HAL_MATRIX_TOUCH
.endmacro

.macro HAL_TEXT_PIXELS
.endmacro

.macro HAL_SPRITES_ENABLE
    sta $d015
.endmacro
