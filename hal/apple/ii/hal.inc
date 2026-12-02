; The Apple IIe side of the contract with the shared game logic (see hal/README.md), for the logic's own code (auxiliary memory).
; The routines are stubs in the shared stub page that switch to the platform in main memory and back (stubs.s).
.include "common.inc"

; a staged picture is shown by the platform's frame, which also counts `tick`
.macro HAL_WAIT_SHOWN
    jsr frame_wait
.endmacro

; there is no I/O area over the RAM, no sprite chip and no timing aid
.macro HAL_RAM_UNDER_IO
.endmacro

.macro HAL_IO_VISIBLE
.endmacro

.macro HAL_POLL_TIME                ; the platform counts video frames by looking at the blank now and then
    jsr HAL_POLL
.endmacro

.macro HAL_TITLE_TICK              ; the title loop's step counter: one add for every video frame the pass took (dt)
    ldx dt
    bne :+
    inx
:   lda ta
    clc
    adc add
    sta ta
    dex
    bne :-
.endmacro

; HAL_MATRIX_TOUCH: the logic changes a cell of the shown matrix (A is lost): the display looks for the change this pass
.macro HAL_MATRIX_TOUCH
    lda #1
    sta mdirty
.endmacro

.macro HAL_TEXT_PIXELS                ; the font's red pixels become white (both bits): a lit dot alone is orange or blue, and a one-pixel stroke
    sta glyph_tmp               ; of two dots or so is then a row of dotted gaps, unreadable; white strokes are solid
    asl
    asl
    asl
    asl
    ora glyph_tmp
.endmacro

.macro HAL_SPRITES_ENABLE
.endmacro

.macro BORDER colour
    jsr HAL_POLL                ; (the platform counts video frames by looking at the vertical blank now and then)
.endmacro

HAL_NO_SPRITE_COPY = 1          ; the sprite blocks are linked at SPRAREA: copy_sprites has nothing to do
