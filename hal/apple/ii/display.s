; The Apple IIe Hi-Res display layer: colour (black, white, orange for the BBC's red, blue for its cyan), 280 x 192, a cell being one
; byte (seven dots) wide and eight lines tall, 40 x 24 cells. Runs in the main bank's language card; the platform calls
;   display_init     once
;   display_char     character Y has new BBC bytes in L_BPAT (aux): convert it
;   display_present  show the staged picture: the matrix (L_MAT_A / L_MAT_B in aux) and the sprites
; The logic's memory is read with RAMRD on (the code is in the language card, so the switch does not change what runs) and written
; with RAMWRT on; the Hi-Res page is main memory, read with RAMRD off and written with RAMWRT off.
;
; A dot's colour depends on the parity of its column, so a byte is converted for the parity of its screen byte (tools/apple2_hgr.py):
; the glyph tables gl0 / gl1 hold, for each character, its eight lines for even and for odd screen bytes. The picture therefore only
; moves by whole pairs of bytes, and the display lags the logic's camera by up to a cell: `disp_w` is the window column the screen
; shows, `cw` the logic's; screen byte b shows matrix column b - (cw - disp_w).
.setcpu "6502"
.include "common.inc"
.include "logic_syms.inc"
.export display_init, display_present, display_present_hold, display_char, display_flip
.import vbl_poll

HGR         = $2000
ROWS_SHOWN  = 24
SHIFT       = 4                 ; the picture moves this many cells at a time (an even number up to 8: the Hi-Res page's gaps are 8 bytes)

.segment "ZEROPAGE"
disp_w:   .res 1                ; the window column the screen shows ($ff: nothing drawn yet)
disp_cam: .res 1
cw:       .res 1                ; the logic's window now
cc:       .res 1
ecount:   .res 1
hid:      .res 1                ; (the other page while copying)
pg:       .res 1                ; the Hi-Res page being drawn on, as the high byte offset from page 1: 0 or $20 ...
flip:     .res 1                ; ... and whether the display still has to show it (a scroll builds the new picture on the hidden page)
passn:    .res 1                ; the passes counted, for the full look at the matrix every 8th
lastdd:   .res 1                ; the picture's lag at the last pass
ride:     .res 1                ; the logic is showing the lift's ride
dd:       .res 1                ; cw - disp_w: -(SHIFT - 1) .. SHIFT - 1 (the screen byte b shows matrix column b - dd) ...
ddh:      .res 1                ; ... and its sign extension ($00 or $ff)
xlo:      .res 1                ; the screen bytes whose matrix column exists: xlo .. xhi
xhi:      .res 1
matlo:    .res 1                ; the matrix being shown
mathi:    .res 1
anydirty: .res 1
chr:      .res 1
row:      .res 1
code:     .res 1
col:      .res 1
rowset:   .res 1                ; the row the pointers p0 .. p7 are set for ($ff: none)
mrow:     .res 2                ; the matrix row being scanned (address of column 0 of the screen-aligned row)
srow:     .res 2                ; its shadow
src:      .res 2
dst:      .res 2
cnt:      .res 2
dir:      .res 1
lines:    .res 1
p0:       .res 16               ; eight pointers: the row's scanlines 0 - 7
; the sprites
drew:     .res 1                ; the picture changed since the sprites were last composed (a shift, or a cell drawn)
shdc:     .res 1                ; ... by a shift: where a cell's old picture went (columns: -2, 0 or 2) ...
shdr:     .res 1                ; ... (rows: -1, 0 or 1)
ddprev:   .res 1
bxl:      .res 1
bxh:      .res 1
oi:       .res 1
pd:       .res 1
pm:       .res 1
sp_k:     .res 1
sp_bx:    .res 1                ; the sprite's left edge in BBC pixels of the screen, plus 16
sp_ypos:  .res 1                ; p_sy + 14: the screen line is ypos - 64 + j
sp_j0:    .res 1
sp_j1:    .res 1
sp_j:     .res 1
sp_row:   .res 1
sp_c:     .res 1
sp_taba:  .res 2
sp_tabb:  .res 2
img:      .res 2                ; the sprite's image (a copy in main memory)
ptrd:     .res 2
ptrm:     .res 2
tmpd:     .res 1
tmpm:     .res 1
stamp:    .res 1
nu:       .res 1                ; the cells to compose, their rows and columns in ur / uc
nnew:     .res 1                ; the cells the sprites cover now, in nr / nc
nold:     .res 1                ; and last time, in or_ / oc
mrk:      .res 2
convp:    .res 2
cr:       .res 1
cc_:      .res 1
dp:       .res 16               ; the row's eight scanlines in the layer's data ...
mp:       .res 16               ; ... and its mask
bg:       .res 8                ; the background of the cell being composed
lrow:     .res 1                ; the row dp / mp are set for ($ff: none)
sx16:     .res 2
sidx:     .res 1
t0:       .res 1
t1:       .res 1
sp_c0:    .res 1

.segment "SPRBUF"               ; main memory, $6000 up (the Hi-Res page 2, $4000, is the hidden page)
layd:     .res 192 * 40         ; the sprites' pixels in BBC format, by scanline and screen byte ...
laym:     .res 192 * 40         ; ... and which bits they cover
layend:
.segment "SPRBUF2"              ; main memory, $0800 up
mark:     .res 24 * 40
ur:       .res 256
uc:       .res 256
nr:       .res 192
nc:       .res 192
or_:      .res 192
oc:       .res 192
spl:      .res 32               ; the sprite registers as last latched: p_sx .. p_en (26), t_xs, p_spr_base
spprev:   .res 32               ; and as last composed
spimg:    .res 64               ; the image of the sprite being plotted
rowof:    .res 4 * 256          ; the screen row and byte of the cells of each scan chunk (by the chunk's X)
colof:    .res 4 * 256

.segment "GLYPHS"
gl0:      .res 8 * 256          ; for each line, 256 characters; screen bytes of even parity
gl1:      .res 8 * 256

.segment "RODATA"
conv0:
          .incbin "conv.bin", 0, 256
conv1:
          .incbin "conv.bin", 256, 256
; the address of a cell row's first scanline, and of any scanline
rowlo:
          .repeat 24, r
          .byte <(HGR + (r & 7) * $80 + (r >> 3) * $28)
          .endrepeat
rowhi:
          .repeat 24, r
          .byte >(HGR + (r & 7) * $80 + (r >> 3) * $28)
          .endrepeat
r40lo:
          .repeat 24, r
          .byte <(r * 40)
          .endrepeat
r40hi:
          .repeat 24, r
          .byte >(r * 40)
          .endrepeat
linelo:
          .repeat 192, yl
          .byte <(HGR + (yl & 7) * $400 + ((yl >> 3) & 7) * $80 + (yl >> 6) * $28)
          .endrepeat
linehi:
          .repeat 192, yl
          .byte >(HGR + (yl & 7) * $400 + ((yl >> 3) & 7) * $80 + (yl >> 6) * $28)
          .endrepeat

.segment "CODE"

; ---- once -------------------------------------------------------------------------------------------------------------------
display_init:
        lda     #<layd                  ; the sprite layer and its mask: empty (real RAM holds anything; layd is page aligned)
        sta     dst
        lda     #>layd
        sta     dst + 1
        lda     #0
        tay
:       sta     (dst),y
        iny
        bne     :-
        inc     dst + 1
        ldx     dst + 1
        cpx     #>layend
        bne     :-
        lda     #<mark                  ; the cell lists, the sprite registers: empty too (up to rowof, which is filled below)
        sta     dst
        lda     #>mark
        sta     dst + 1
        lda     #0
        tay
:       sta     (dst),y
        iny
        bne     :-
        inc     dst + 1
        ldx     dst + 1
        cpx     #>rowof
        bne     :-
        sta     pg
        sta     flip
        lda     #$80                    ; black: a blank character is the byte conv(0)
        ldx     #0
:       sta     gl0,x
        sta     gl0 + 256,x
        sta     gl0 + 512,x
        sta     gl0 + 768,x
        sta     gl0 + 1024,x
        sta     gl0 + 1280,x
        sta     gl0 + 1536,x
        sta     gl0 + 1792,x
        sta     gl1,x
        sta     gl1 + 256,x
        sta     gl1 + 512,x
        sta     gl1 + 768,x
        sta     gl1 + 1024,x
        sta     gl1 + 1280,x
        sta     gl1 + 1536,x
        sta     gl1 + 1792,x
        inx
        bne     :-
        ; the Hi-Res page 1
        lda     #0
        sta     dst
        lda     #>HGR
        sta     dst + 1
        ldx     #32
        ldy     #0
:       lda     #$80
        sta     (dst),y
        iny
        bne     :-
        inc     dst + 1
        dex
        bne     :-
        lda     #$ff
        sta     disp_w
        sta     rowset
        lda     #0
        sta     anydirty
        ; rowof / colof: flat cell i = 256 chunk + X (chunk 3: X starts at 64, i = 768 + X - 64)
        lda     #0
        sta     cr
        sta     cc_
        ldx     #0
:       lda     cr
        sta     rowof,x
        lda     cc_
        sta     colof,x
        inc     cc_
        lda     cc_
        cmp     #40
        bne     :+
        lda     #0
        sta     cc_
        inc     cr
:       inx
        bne     :--
        ldx     #0
        ; the three more chunks continue the same count
:       lda     cr
        sta     rowof + 256,x
        lda     cc_
        sta     colof + 256,x
        inc     cc_
        lda     cc_
        cmp     #40
        bne     :+
        lda     #0
        sta     cc_
        inc     cr
:       inx
        bne     :--
        ldx     #0
:       lda     cr
        sta     rowof + 512,x
        lda     cc_
        sta     colof + 512,x
        inc     cc_
        lda     cc_
        cmp     #40
        bne     :+
        lda     #0
        sta     cc_
        inc     cr
:       inx
        bne     :--
        ldx     #64
:       lda     cr
        sta     rowof + 768,x
        lda     cc_
        sta     colof + 768,x
        inc     cc_
        lda     cc_
        cmp     #40
        bne     :+
        lda     #0
        sta     cc_
        inc     cr
:       inx
        bne     :--
        rts

; ---- a character has new BBC bytes ------------------------------------------------------------------------------------------
; Y = the character. Its eight lines are converted for even and odd screen bytes; it is marked dirty so that the cells showing it are
; drawn again.
display_char:
        sta     RAMRDON
.repeat 8, l
        lda     L_BPAT + l * 256,y
        tax
        lda     conv0,x
        sta     gl0 + l * 256,y
        lda     conv1,x
        sta     gl1 + l * 256,y
.endrepeat
        sta     RAMRDOFF
        sta     RAMWRTON
        lda     #1
        sta     L_DIRTY,y
        sta     RAMWRTOFF
        sta     anydirty
        rts

; ---- cells ------------------------------------------------------------------------------------------------------------------
; set_row: A = the cell row: p0 .. p7 point at its scanlines
set_row:
        sta     rowset
        tax
        lda     rowhi,x
        clc
        adc     pg
        tay
        lda     rowlo,x
        sta     p0
        sta     p0 + 2
        sta     p0 + 4
        sta     p0 + 6
        sta     p0 + 8
        sta     p0 + 10
        sta     p0 + 12
        sta     p0 + 14
        sty     p0 + 1
        tya
        clc
        adc     #4
        sta     p0 + 3
        adc     #4
        sta     p0 + 5
        adc     #4
        sta     p0 + 7
        adc     #4
        sta     p0 + 9
        adc     #4
        sta     p0 + 11
        adc     #4
        sta     p0 + 13
        adc     #4
        sta     p0 + 15
        rts

; draw_cell: character X at screen byte Y of the row p0 .. p7 are set for (the registers are lost)
draw_cell:
        tya
        lsr     a
        bcs     @odd
.repeat 8, l
        lda     gl0 + l * 256,x
        sta     (p0 + 2 * l),y
.endrepeat
        rts
@odd:
.repeat 8, l
        lda     gl1 + l * 256,x
        sta     (p0 + 2 * l),y
.endrepeat
        rts

; ---- the matrix being shown --------------------------------------------------------------------------------------------------
; mat_base: matlo / mathi := the address of the matrix the logic shows
mat_base:
        sta     RAMRDON
        lda     L_cur_buf
        sta     RAMRDOFF
        cmp     #0
        bne     @b
        lda     #>L_MAT_A
        jmp     @set
@b:     lda     #>L_MAT_B
@set:   sta     mathi
        lda     #0
        sta     matlo
        rts

; draw_row: cell row `row` of the screen, from the matrix, bytes xlo .. xhi (and the shadow). RAMRD and RAMWRT off.
draw_row:
        lda     row
        jsr     set_row
        ; the matrix row's address in src: mat + row * 40 - dd; the shadow's in dst
        jsr     row_addresses
        ldy     xlo
@cell:  sty     col
        jsr     vbl_poll
        sta     RAMRDON
        lda     (src),y
        sta     code
        sta     RAMRDOFF
        sta     RAMWRTON
        sta     (dst),y                 ; (the shadow)
        sta     RAMWRTOFF
        ldx     code
        ldy     col
        jsr     draw_cell
        ldy     col
        cpy     xhi
        beq     @done
        iny
        jmp     @cell
@done:  rts

; row_addresses: src := the matrix row `row` shifted so that index b is screen byte b (the address of matrix column 0 minus dd), dst := its shadow
row_addresses:
        ldx     row
        lda     r40lo,x
        clc
        adc     matlo
        sta     src
        lda     r40hi,x
        adc     mathi
        sta     src + 1
        lda     src                     ; - dd (sign extended)
        sec
        sbc     dd
        sta     src
        lda     src + 1
        sbc     ddh
        sta     src + 1
        lda     r40lo,x
        clc
        adc     #<L_SHADOW
        sta     dst
        lda     r40hi,x
        adc     #>L_SHADOW
        sta     dst + 1
        rts

; set_range: xlo / xhi := the screen bytes that have a matrix column (b - dd in 0 .. 39), from dd
set_range:
        lda     #0
        sta     xlo
        lda     #39
        sta     xhi
        lda     dd
        beq     @done
        bmi     @neg
        sta     xlo                     ; dd > 0: bytes 0 .. dd - 1 have no column
        rts
@neg:   clc
        adc     #39                     ; dd < 0: bytes 39 + dd + 1 .. 39 have none
        sta     xhi
@done:  rts

; ---- the whole picture -----------------------------------------------------------------------------------------------------
full_redraw:
        lda     cw
        sta     disp_w
        lda     cc
        sta     disp_cam
        lda     #0
        sta     dd
        sta     ddh
        jsr     set_range
        lda     #0
        sta     row
@r:     jsr     draw_row
        inc     row
        lda     row
        cmp     #ROWS_SHOWN
        bne     @r
        jsr     clear_dirty
        lda     #1
        sta     drew
        jmp     sprite_stage

; clear_dirty: no character needs drawing again
clear_dirty:
        lda     #0
        sta     anydirty
        sta     RAMWRTON
        tax
:       sta     L_DIRTY,x
        inx
        bne     :-
        sta     RAMWRTOFF
        rts

; ---- scrolling ---------------------------------------------------------------------------------------------------------------
; shift_cols: dir = 1: every scanline moves left by two bytes (the camera went right), dir = $ff: right by two. The two bytes
; uncovered are drawn by the caller. The shadow moves with it. The Hi-Res page is moved as ONE block by two bytes: that shifts every
; scanline, and puts the neighbouring scanline's end bytes (or a gap's) where the two uncovered bytes are - which the caller draws over.
shift_cols:
        lda     #1
        sta     drew
        lda     dir
        bmi     :+
        lda     #<-SHIFT                ; the camera went right: the pictures move left
        .byte   $2c
:       lda     #SHIFT
        sta     shdc
        jsr     vbl_poll
        sta     RAMRDON                 ; the shadow first (not visible): by SHIFT, a page at a time
        sta     RAMWRTON
        lda     dir
        bmi     @sright
        ldx     #0                      ; left: ascending
:       lda     L_SHADOW + SHIFT,x
        sta     L_SHADOW,x
        inx
        bne     :-
:       lda     L_SHADOW + 256 + SHIFT,x
        sta     L_SHADOW + 256,x
        inx
        bne     :-
:       lda     L_SHADOW + 512 + SHIFT,x
        sta     L_SHADOW + 512,x
        inx
        bne     :-
:       lda     L_SHADOW + 768 + SHIFT,x
        sta     L_SHADOW + 768,x
        inx
        cpx     #192
        bne     :-
        jmp     @shdone
@sright:
        ldx     #191 - SHIFT            ; right: descending (the last page holds only 192 bytes)
:       lda     L_SHADOW + 768,x
        sta     L_SHADOW + 768 + SHIFT,x
        dex
        cpx     #$ff
        bne     :-
        ldx     #255
:       lda     L_SHADOW + 512,x
        sta     L_SHADOW + 512 + SHIFT,x
        dex
        cpx     #$ff
        bne     :-
        ldx     #255
:       lda     L_SHADOW + 256,x
        sta     L_SHADOW + 256 + SHIFT,x
        dex
        cpx     #$ff
        bne     :-
        ldx     #255
:       lda     L_SHADOW,x
        sta     L_SHADOW + SHIFT,x
        dex
        cpx     #$ff
        bne     :-
@shdone:
        sta     RAMRDOFF
        sta     RAMWRTOFF
        jsr     vbl_poll
        ; the Hi-Res page: the visible one is copied, shifted, into the hidden one (the Hi-Res layout is the same in both: it is moved
        ; as ONE block, which puts the neighbouring scanline's end bytes (or a gap's) where the uncovered bytes are, and the caller
        ; draws over them - on the hidden page, so that nothing half-done is ever seen)
        lda     pg
        bne     @from2
        lda     dir
        bmi     :+
        jsr     cols_left_12
        jmp     @swap
:       jsr     cols_right_12
        jmp     @swap
@from2: lda     dir
        bmi     :+
        jsr     cols_left_21
        jmp     @swap
:       jsr     cols_right_21
@swap:  lda     pg
        eor     #$20
        sta     pg
        lda     #1
        sta     flip
        rts

; cols_left_12 / _21: page 1 -> page 2 (page 2 -> page 1), every byte x receives the byte SHIFT above it
cols_left_12:
        ldx     #0
@l:     .repeat 32, p
        lda     HGR + SHIFT + p * 256,x
        sta     HGR + $2000 + p * 256,x
        .endrepeat
        jsr     vbl_poll
        inx
        beq     :+
        jmp     @l
:       rts

cols_left_21:
        ldx     #0
@l:     .repeat 32, p
        lda     HGR + $2000 + SHIFT + p * 256,x
        sta     HGR + p * 256,x
        .endrepeat
        jsr     vbl_poll
        inx
        beq     :+
        jmp     @l
:       rts

; cols_right_12 / _21: every byte x + SHIFT receives byte x; the last SHIFT bytes of each page (a gap in the layout) are not moved
cols_right_12:
        ldx     #255 - SHIFT
@r:     .repeat 32, p
        lda     HGR + p * 256,x
        sta     HGR + $2000 + SHIFT + p * 256,x
        .endrepeat
        jsr     vbl_poll
        dex
        cpx     #$ff
        beq     :+
        jmp     @r
:       rts

cols_right_21:
        ldx     #255 - SHIFT
@r:     .repeat 32, p
        lda     HGR + $2000 + p * 256,x
        sta     HGR + SHIFT + p * 256,x
        .endrepeat
        jsr     vbl_poll
        dex
        cpx     #$ff
        beq     :+
        jmp     @r
:       rts

; shift_rows: dir = 1: every row moves up one row (the camera went down), $ff: down. The shadow moves with it. The row uncovered is
; drawn by the caller.
shift_rows:
        lda     #1
        sta     drew
        lda     dir
        bmi     :+
        lda     #$ff                    ; the camera went down: the pictures move up
        .byte   $2c
:       lda     #1
        sta     shdr
        lda     pg                      ; the lines are copied from the visible page into the hidden one
        eor     #$20
        sta     hid
        lda     dir
        bmi     @down
        lda     #0                      ; up: scanline y receives y + 8
        sta     lines
@u:     jsr     vbl_poll
        ldx     lines
        lda     linelo,x
        sta     dst
        lda     linehi,x
        clc
        adc     hid
        sta     dst + 1
        lda     linelo + 8,x
        sta     src
        lda     linehi + 8,x
        clc
        adc     pg
        sta     src + 1
        jsr     copy_line
        inc     lines
        lda     lines
        cmp     #192 - 8
        bne     @u
        jsr     swap_pages
        lda     #<(L_SHADOW + 40)
        sta     src
        lda     #>(L_SHADOW + 40)
        sta     src + 1
        lda     #<L_SHADOW
        sta     dst
        lda     #>L_SHADOW
        sta     dst + 1
        lda     #<(960 - 40)
        ldx     #>(960 - 40)
        jmp     move_up
@down:  lda     #192 - 8 - 1            ; down: scanline y + 8 receives y, from the bottom
        sta     lines
@d:     jsr     vbl_poll
        ldx     lines
        lda     linelo + 8,x
        sta     dst
        lda     linehi + 8,x
        clc
        adc     hid
        sta     dst + 1
        lda     linelo,x
        sta     src
        lda     linehi,x
        clc
        adc     pg
        sta     src + 1
        jsr     copy_line
        dec     lines
        lda     lines
        cmp     #$ff
        bne     @d
        jsr     swap_pages
        lda     #<(L_SHADOW + 960 - 41)
        sta     src
        lda     #>(L_SHADOW + 960 - 41)
        sta     src + 1
        lda     #<(L_SHADOW + 960 - 1)
        sta     dst
        lda     #>(L_SHADOW + 960 - 1)
        sta     dst + 1
        lda     #<(960 - 40)
        ldx     #>(960 - 40)
        jmp     move_down

; swap_pages: what is drawn from now on goes on the hidden page, and the display shows it when the pass is done
swap_pages:
        lda     pg
        eor     #$20
        sta     pg
        lda     #1
        sta     flip
        rts

; display_flip: show the page that was built (the platform calls it after display_present)
display_flip:
        lda     flip
        beq     @done
        lda     #0
        sta     flip
        lda     pg
        beq     @one
        bit     $c055                   ; page 2
        rts
@one:   bit     $c054                   ; page 1
@done:  rts

; copy_line: 40 bytes from (src) to (dst)
copy_line:
        ldy     #39
:       lda     (src),y
        sta     (dst),y
        dey
        bpl     :-
        rts

; move_up / move_down: A (low) X (high) bytes in the logic's memory from (src) to (dst): move_up ascending (the destination is lower),
; move_down descending (src and dst point at the last bytes)
move_up:
        sta     cnt
        stx     cnt + 1
        sta     RAMRDON
        sta     RAMWRTON
        ldy     #0
@l:     lda     cnt
        ora     cnt + 1
        beq     @done
        lda     (src),y
        sta     (dst),y
        iny
        bne     :+
        inc     src + 1
        inc     dst + 1
:       lda     cnt
        bne     :+
        dec     cnt + 1
:       dec     cnt
        jmp     @l
@done:  sta     RAMRDOFF
        sta     RAMWRTOFF
        rts

move_down:
        sta     cnt
        stx     cnt + 1
        sta     RAMRDON
        sta     RAMWRTON
        ldy     #0
@l:     lda     cnt
        ora     cnt + 1
        beq     @done
        lda     (src),y
        sta     (dst),y
        lda     src
        bne     :+
        dec     src + 1
:       dec     src
        lda     dst
        bne     :+
        dec     dst + 1
:       dec     dst
        lda     cnt
        bne     :+
        dec     cnt + 1
:       dec     cnt
        jmp     @l
@done:  sta     RAMRDOFF
        sta     RAMWRTOFF
        rts

; ---- showing the staged picture -----------------------------------------------------------------------------------------------
display_present:
        jsr     sprites_latch
display_present_hold:
        lda     #0
        sta     drew
        sta     shdc
        sta     shdr
        jsr     mat_base
        sta     RAMRDON
        lda     L_cur_w
        sta     cw
        lda     L_cur_cam
        sta     cc
        lda     L_lift_screen
        sta     ride
        sta     RAMRDOFF
        lda     disp_w
        cmp     #$ff
        bne     :+
        jmp     full_redraw             ; the first picture
:       lda     ride                    ; the lift's ride: the matrix is a picture of its own, with the cabin's sprites placed for it, so
        beq     :+                      ; the picture must not lag the camera
        lda     cw
        cmp     disp_w
        beq     :+
        jmp     full_redraw
:       lda     cc                      ; vertical: the camera moved a row, or more
        sec
        sbc     disp_cam
        beq     @cols
        cmp     #1
        beq     @rowdown
        cmp     #$ff
        beq     @rowup
        jmp     full_redraw
@rowdown:
        lda     #1
        sta     dir
        jsr     shift_rows
        lda     #ROWS_SHOWN - 1
        sta     row
        inc     disp_cam
        jmp     @newrow
@rowup: lda     #$ff
        sta     dir
        jsr     shift_rows
        lda     #0
        sta     row
        dec     disp_cam
@newrow:
        jsr     lag
        jsr     draw_row
        lda     dd                      ; while the picture lags the camera, the new row's byte at the far edge has no matrix column:
        beq     @cols                   ; ask the logic's level map (in the aux language card, out of this code's reach) for it
        jsr     draw_edge_from_map
@cols:  lda     flip                    ; (a row shift this pass: the picture is on the hidden page, the sideways move waits)
        bne     @scan
        lda     cw                      ; horizontal: a lag of up to SHIFT - 1 cells is kept; SHIFT cells move the picture
        sec
        sbc     disp_w
        bmi     @neg
        cmp     #SHIFT
        bcc     @scan
        cmp     #33
        bcc     @left
        jmp     full_redraw             ; a jump
@neg:   cmp     #<-SHIFT + 1
        bcs     @scan
        cmp     #<-32
        bcs     @right
        jmp     full_redraw
@left:  lda     #1
        sta     dir
        jsr     shift_cols
        lda     disp_w
        clc
        adc     #SHIFT
        sta     disp_w
        lda     #40 - SHIFT
        jmp     @edge
@right: lda     #$ff
        sta     dir
        jsr     shift_cols
        lda     disp_w
        sec
        sbc     #SHIFT
        sta     disp_w
        lda     #0
@edge:  sta     col                     ; the first of the SHIFT uncovered bytes
        jsr     lag
        ; (the uncovered bytes have matrix columns: the camera was at least SHIFT cells ahead or behind)
        lda     #0
        sta     row
@er:    jsr     vbl_poll
        lda     row
        jsr     set_row
        jsr     row_addresses
        ldy     col
        ldx     #SHIFT
@ec:    stx     ecount
        jsr     edge_cell
        ldy     chr
        iny
        ldx     ecount
        dex
        bne     @ec
        inc     row
        lda     row
        cmp     #ROWS_SHOWN
        bne     @er
@scan:  jsr     lag
        lda     anydirty
        bne     @slow
        lda     flip                    ; the matrix is looked at in full when it may have changed: a shift or a drawn cell in this pass,
        ora     drew                    ; the ride, a new matrix (cur_buf), a cell the logic wrote (mdirty), and now and then in any case
        ora     ride
        bne     @look
        inc     passn
        lda     passn
        and     #7
        beq     @look
        sta     RAMRDON
        lda     L_mdirty
        sta     RAMRDOFF
        bne     @look
        lda     dd                      ; the camera moved a cell: the picture lags it more, and nothing in view is new; when it lags
        sec                             ; less (the other way round, or a shift) a byte of the picture comes into view
        sbc     lastdd
        beq     @quiet
        ldx     lastdd
        beq     @quiet
        bmi     @lneg
        cmp     #$80
        bcs     @look                   ; lag was positive and fell
        bcc     @quiet
@lneg:  cmp     #$80
        bcc     @look                   ; lag was negative and rose
@quiet: lda     dd
        sta     lastdd
        jmp     sprite_stage            ; nothing to draw but the sprites
@look:  lda     dd
        sta     lastdd
        lda     #0
        sta     RAMWRTON
        sta     L_mdirty
        sta     RAMWRTOFF
        jmp     fast_scan
@slow:  jmp     scan

; edge_cell: the cell at screen byte Y of the current row from the matrix (and the shadow)
edge_cell:
        sty     chr
        sta     RAMRDON
        lda     (src),y
        sta     code
        sta     RAMRDOFF
        sta     RAMWRTON
        sta     (dst),y
        sta     RAMWRTOFF
        ldx     code
        ldy     chr
        jsr     draw_cell
        ldy     chr
        rts

; lag: dd := cw - disp_w (the camera is up to a cell ahead or behind the picture), and the range of screen bytes that has a column
lag:    lda     cw
        sec
        sbc     disp_w
        sta     dd
        ldx     #0
        cmp     #$80
        bcc     :+
        ldx     #$ff
:       stx     ddh
        jmp     set_range

; ---- the difference between the matrix and what is drawn ---------------------------------------------------------------------
scan:
        lda     anydirty
        sta     col                     ; (nonzero: also cells whose character changed)
        lda     #0
        sta     row
@row:   jsr     vbl_poll
        lda     #$ff
        sta     rowset
        jsr     row_addresses           ; src: the matrix row aligned to the screen bytes, dst: its shadow
        sta     RAMRDON
        ldy     xhi
@cell:  lda     (src),y
        cmp     (dst),y
        bne     @draw
        ldx     col
        beq     @next
        tax                             ; same character: has it changed?
        lda     L_DIRTY,x
        beq     @next
        txa
@draw:  sta     code
        sty     chr
        lda     #1
        sta     drew
        sta     RAMRDOFF
        lda     rowset
        cmp     row
        beq     :+
        lda     row
        jsr     set_row
:       sta     RAMWRTON
        lda     code
        ldy     chr
        sta     (dst),y
        sta     RAMWRTOFF
        ldx     code
        jsr     draw_cell
        ldy     chr
        sta     RAMRDON
@next:  cpy     xlo
        beq     @rowdone
        dey
        jmp     @cell
@rowdone:
        sta     RAMRDOFF
        inc     row
        lda     row
        cmp     #ROWS_SHOWN
        bne     @row
        lda     col
        beq     :+
        jsr     clear_dirty
:       jmp     sprite_stage

; ---- the sprites -------------------------------------------------------------------------------------------------------------
; The logic stages up to eight C64 hardware sprites (p_sx, p_sy, p_ptr, p_msb, p_en, p_spr_base, t_xs): 12 two-bit pixels by 21
; lines, 0 transparent, 1 / 2 / 3 the BBC colours. They are drawn in the BBC's pixel format and converted with the cell, so they
; follow the same colour rules as the background: each sprite is plotted into a layer (layd: the pixel bits by scanline and screen
; byte, laym: which bits), and then every cell the sprites cover now or covered last time (or that was shifted, or drawn) is made
; from its background character with the layer over it and written once (no erasing first, so nothing flickers within a cell).

; sprites_latch: the registers the logic has staged (the platform calls display_present when its `ready` is set) into spl
sprites_latch:
        sta     RAMRDON
        ldx     #25
:       lda     L_p_sx,x
        sta     spl,x
        dex
        bpl     :-
        lda     L_t_xs
        sta     spl + 26
        lda     L_p_spr_base
        sta     spl + 27
        sta     RAMRDOFF
        rts

bit_k:  .byte   $01, $02, $04, $08, $10, $20, $40, $80

; add_u: the cell (cr, cc_) goes in the list ur / uc unless it is there already
add_u:
        ldx     cr
        lda     r40lo,x
        clc
        adc     #<mark
        sta     mrk
        lda     r40hi,x
        adc     #>mark
        sta     mrk + 1
        ldy     cc_
        lda     (mrk),y
        cmp     stamp
        beq     @have
        ldx     nu
        cpx     #255
        beq     @have
        lda     stamp
        sta     (mrk),y
        lda     cr
        sta     ur,x
        lda     cc_
        sta     uc,x
        inc     nu
@have:  rts

sprite_stage:
        lda     spl + 25                ; p_en
        ora     nold
        bne     :+
        rts
:       lda     drew
        bne     @compose
        ldx     #27
:       lda     spl,x
        cmp     spprev,x
        bne     @compose
        dex
        bpl     :-
        lda     dd
        cmp     ddprev
        bne     @compose
        rts
@compose:
        inc     stamp
        bne     @stamped
        ldx     #0                      ; the stamps wrapped round: clear the marks
        txa
@clr:   sta     mark,x
        sta     mark + 256,x
        sta     mark + 512,x
        sta     mark + 768,x
        inx
        bne     @clr
        lda     #1
        sta     stamp
@stamped:
        lda     #0
        sta     nu
        sta     nnew
        ; the cells that had sprite pixels, and where a shift put them
        ldx     #0
@old:   cpx     nold
        beq     @olddone
        stx     oi
        jsr     vbl_poll
        lda     or_,x
        sta     cr
        lda     oc,x
        sta     cc_
        jsr     add_u
        lda     shdc
        ora     shdr
        beq     @nextold
        ldx     oi
        lda     oc,x
        clc
        adc     shdc
        cmp     #40
        bcs     @nextold
        sta     cc_
        lda     or_,x
        clc
        adc     shdr
        cmp     #ROWS_SHOWN
        bcs     @nextold
        sta     cr
        jsr     add_u
@nextold:
        ldx     oi
        inx
        jmp     @old
@olddone:
        ; the sprites, 7 down to 0 so that 0 ends in front
        lda     #7
        sta     sp_k
@spr:   jsr     vbl_poll
        ldx     sp_k
        lda     spl + 25
        and     bit_k,x
        beq     @nextspr
        jsr     sprite_position         ; carry set: not on the screen
        bcs     @nextspr
        jsr     sprite_cells
        jsr     sprite_plot
@nextspr:
        dec     sp_k
        bpl     @spr
        jsr     compose
        ; the cells the sprites cover now are the next frame's old cells
        ldx     nnew
        stx     nold
        beq     @saved
:       dex
        lda     nr,x
        sta     or_,x
        lda     nc,x
        sta     oc,x
        cpx     #0
        bne     :-
@saved: ldx     #27
:       lda     spl,x
        sta     spprev,x
        dex
        bpl     :-
        lda     dd
        sta     ddprev
        rts

; sprite_position: sprite sp_k: sp_bx := its left edge in BBC pixels + 16, sp_ypos := p_sy + 14, sp_j0 / sp_j1 := the image lines on
; the screen. Carry set if nothing of it is on the screen.
sprite_position:
        ldx     sp_k
        lda     spl + 8,x               ; p_sy
        cmp     #30                     ; the line of the sprite's last row is p_sy - 50 + 20
        bcc     @off
        cmp     #242                    ; its first is below the 192 lines
        bcs     @off
        clc
        adc     #14
        sta     sp_ypos
        ldy     #0                      ; j0
        cmp     #64
        bcs     :+
        lda     #64
        sec
        sbc     sp_ypos
        tay
:       sty     sp_j0
        lda     #255
        sec
        sbc     sp_ypos
        cmp     #20
        bcc     :+
        lda     #20
:       sta     sp_j1
        ; x: p_sx + 256 * msb - 24 - t_xs, halved (a BBC pixel is two C64 pixels), plus 4 per cell of lag, plus 16
        lda     spl,x
        sta     sx16
        lda     #0
        sta     sx16 + 1
        lda     spl + 24
        and     bit_k,x
        beq     :+
        inc     sx16 + 1
:       lda     spl + 26
        clc
        adc     #24
        sta     tmpd
        lda     sx16
        sec
        sbc     tmpd
        sta     sx16
        lda     sx16 + 1
        sbc     #0
        sta     sx16 + 1
        cmp     #$80
        ror     sx16 + 1
        ror     sx16
        lda     sx16
        clc
        adc     #16
        sta     bxl
        lda     sx16 + 1
        adc     #0
        sta     bxh
        lda     dd
        asl     a
        asl     a
        clc
        adc     bxl
        sta     bxl
        lda     bxh
        adc     ddh
        sta     bxh
        bne     @off
        lda     bxl
        cmp     #5
        bcc     @off
        cmp     #176
        bcs     @off
        sta     sp_bx
        clc
        rts
@off:   sec
        rts

; sprite_cells: the cells sprite sp_k covers go in the list of cells to compose and in the list of cells covered now
sprite_cells:
        lda     sp_bx                   ; columns: (bx >> 2) - 4 .. ((bx + 11) >> 2) - 4, within 0 - 39
        lsr     a
        lsr     a
        sec
        sbc     #4
        bcs     :+
        lda     #0
:       sta     tmpd                    ; the first
        lda     sp_bx
        clc
        adc     #11
        lsr     a
        lsr     a
        sec
        sbc     #4
        cmp     #40
        bcc     :+
        lda     #39
:       sta     tmpm                    ; the last
        lda     sp_ypos                 ; rows: ((ypos + j0) >> 3) - 8 .. ((ypos + j1) >> 3) - 8, within 0 - 23
        clc
        adc     sp_j0
        lsr     a
        lsr     a
        lsr     a
        sec
        sbc     #8
        bcs     :+
        lda     #0
:       sta     cr
        lda     sp_ypos
        clc
        adc     sp_j1
        lsr     a
        lsr     a
        lsr     a
        sec
        sbc     #8
        cmp     #ROWS_SHOWN
        bcc     :+
        lda     #ROWS_SHOWN - 1
:       sta     sp_row                  ; the last row
@r:     lda     tmpd
        sta     cc_
@c:     jsr     add_u
        ldx     nnew
        cpx     #192
        bcs     :+
        lda     cr
        sta     nr,x
        lda     cc_
        sta     nc,x
        inc     nnew
:       lda     cc_
        cmp     tmpm
        beq     :+
        inc     cc_
        jmp     @c
:       lda     cr
        cmp     sp_row
        beq     :+
        inc     cr
        jmp     @r
:       rts

; sprite_plot: sprite sp_k's pixels into the layer
sprite_plot:
        ldx     sp_k                    ; its image: VICBASE + (p_ptr + p_spr_base) * 64, copied to spimg
        lda     spl + 16,x
        clc
        adc     spl + 27
        sta     tmpd
        lsr     a
        lsr     a
        clc
        adc     #>L_VICBASE
        sta     src + 1
        lda     tmpd
        and     #3
        lsr     a
        ror     a
        ror     a                       ; (v and 3) * 64
        sta     src
        sta     RAMRDON
        ldy     #62
:       lda     (src),y
        sta     spimg,y
        dey
        bpl     :-
        sta     RAMRDOFF
        lda     sp_bx                   ; s = the pixels into a cell (the same for the three bytes of a line), and the first cell
        and     #3
        clc
        adc     #>sprta
        sta     sp_taba + 1
        lda     #<sprta
        sta     sp_taba
        lda     sp_bx
        and     #3
        clc
        adc     #>sprtb
        sta     sp_tabb + 1
        lda     #<sprtb
        sta     sp_tabb
        lda     sp_bx
        lsr     a
        lsr     a
        sec
        sbc     #4
        sta     sp_c0
        lda     sp_j0                   ; oi = j0 * 3: the image byte
        asl     a
        clc
        adc     sp_j0
        sta     oi
        lda     sp_j0
        sta     sp_j
@line:  jsr     vbl_poll
        lda     sp_ypos                 ; the scanline y = ypos + j - 64
        clc
        adc     sp_j
        sec
        sbc     #64
        tax
        lda     ly40lo,x                ; (layd and laym are page aligned: only the high bytes differ)
        sta     ptrd
        sta     ptrm
        lda     ly40hi,x
        clc
        adc     #>layd
        sta     ptrd + 1
        lda     ly40hi,x
        clc
        adc     #>laym
        sta     ptrm + 1
        lda     #0
        sta     cc_                     ; kb, the byte of the image line
@byte:  ldx     oi
        lda     spimg,x
        beq     @nextbyte
        sta     tmpd                    ; the sprite byte
        lda     sp_c0                   ; the cell this byte starts in: c0 + kb (a negative one is >= 40 here)
        clc
        adc     cc_
        sta     sp_c
        ldy     tmpd
        lda     (sp_taba),y             ; the part in that cell
        beq     @partb
        ldy     sp_c
        cpy     #40
        bcs     @partb
        jsr     plot_a
@partb: ldy     tmpd
        lda     (sp_tabb),y             ; and the part in the next
        beq     @nextbyte
        ldy     sp_c
        iny
        cpy     #40
        bcs     @nextbyte
        jsr     plot_a
@nextbyte:
        inc     oi
        inc     cc_
        lda     cc_
        cmp     #3
        bne     @byte
        inc     sp_j
        lda     sp_j
        cmp     sp_j1
        beq     :+
        bcs     @done
:       jmp     @line
@done:  rts

; plot_a: the BBC-format byte A at screen byte Y of the scanline ptrd / ptrm point at: replace the bits its pixels cover
plot_a:
        sta     pd
        tax
        lda     maskof,x
        sta     pm
        eor     #$ff
        and     (ptrd),y
        ora     pd
        sta     (ptrd),y
        lda     (ptrm),y
        ora     pm
        sta     (ptrm),y
        rts

; set_layer: dp / mp := the eight scanlines of cell row cr in the layer
set_layer:
        ldx     cr
        lda     r320lo,x
        sta     tmpd
        lda     r320hi,x
        clc
        adc     #>layd
        sta     tmpm
.repeat 8, l
        lda     tmpd
        clc
        adc     #<(l * 40)
        sta     dp + 2 * l
        lda     tmpm
        adc     #>(l * 40)
        sta     dp + 2 * l + 1
        lda     dp + 2 * l
        sta     mp + 2 * l
        lda     dp + 2 * l + 1
        clc
        adc     #>(laym - layd)
        sta     mp + 2 * l + 1
.endrepeat
        rts

; compose: every cell in ur / uc is made from its background character with the layer over it, written to the screen once, and the
; layer cleared there
compose:
        lda     #$ff
        sta     lrow
        ldx     #0
@cell:  cpx     nu
        bne     :+
        rts
:       stx     oi
        jsr     vbl_poll
        lda     ur,x
        sta     cr
        lda     uc,x
        sta     cc_
        lda     cr
        cmp     lrow
        beq     @same
        sta     lrow
        jsr     set_row
        jsr     set_layer
@same:  ldx     cr                      ; the background: the character in the shadow, its eight BBC bytes
        lda     r40lo,x
        clc
        adc     #<L_SHADOW
        sta     src
        lda     r40hi,x
        adc     #>L_SHADOW
        sta     src + 1
        sta     RAMRDON
        ldy     cc_
        lda     (src),y
        tay
.repeat 8, l
        lda     L_BPAT + l * 256,y
        sta     bg + l
.endrepeat
        sta     RAMRDOFF
        lda     cc_                     ; the conversion for this screen byte's parity
        lsr     a
        bcs     @odd
        lda     #<conv0
        sta     convp
        lda     #>conv0
        bne     @conv
@odd:   lda     #<conv1
        sta     convp
        lda     #>conv1
@conv:  sta     convp + 1
.repeat 8, l
        ldy     cc_
        lda     (mp + 2 * l),y
        eor     #$ff
        and     bg + l
        ora     (dp + 2 * l),y
        tay
        lda     (convp),y
        ldy     cc_
        sta     (p0 + 2 * l),y
        lda     #0
        sta     (dp + 2 * l),y
        sta     (mp + 2 * l),y
.endrepeat
        ldx     oi
        inx
        jmp     @cell

; ---- the difference between the matrix and what is drawn, fast ---------------------------------------------------------------
; When no character has changed: the 960 matrix cells against the shadow, in four chunks of 256 (the last 192), the matrix read at
; its base - dd so that cell i of the matrix lines up with screen cell i. The cells at the end of a row that have no matrix
; column (when the picture lags the camera) compare against a neighbouring row's cell and may differ: the handler skips them.
fast_scan:
        sta     RAMRDON
        lda     matlo                   ; t = the matrix - dd
        sec
        sbc     dd
        sta     t0
        lda     mathi
        sbc     ddh
        sta     t1
        lda     t0
        sta     c0op + 1
        sta     c1op + 1
        sta     c2op + 1
        lda     t1
        sta     c0op + 2
        clc
        adc     #1
        sta     c1op + 2
        adc     #1
        sta     c2op + 2
        lda     t0                      ; chunk 3 starts at X = 64: base + 768 - 64
        sec
        sbc     #64
        sta     c3op + 1
        lda     t1
        sbc     #0
        clc
        adc     #3
        sta     c3op + 2
        ldx     #0
fs_c0:
c0op:   lda     $ffff,x
        cmp     L_SHADOW,x
        bne     fs_m0
fs_b0:    inx
        bne     fs_c0
fs_c1x:   jsr     vbl_poll
        ldx     #0
fs_c1:
c1op:   lda     $ffff,x
        cmp     L_SHADOW + 256,x
        bne     fs_m1
fs_b1:    inx
        bne     fs_c1
        jsr     vbl_poll
        ldx     #0
fs_c2:
c2op:   lda     $ffff,x
        cmp     L_SHADOW + 512,x
        bne     fs_m2
fs_b2:    inx
        bne     fs_c2
        jsr     vbl_poll
        ldx     #64
fs_c3:
c3op:   lda     $ffff,x
        cmp     L_SHADOW + 768 - 64,x
        bne     fs_m3
fs_b3:    inx
        bne     fs_c3
        sta     RAMRDOFF
        jmp     sprite_stage
fs_m0:    sta     code
        sta     RAMRDOFF                ; (the tables are in main memory)
        lda     rowof,x
        sta     cr
        lda     colof,x
        sta     cc_
        jsr     scan_cell
        jmp     fs_b0
fs_m1:    sta     code
        sta     RAMRDOFF                ; (the tables are in main memory)
        lda     rowof + 256,x
        sta     cr
        lda     colof + 256,x
        sta     cc_
        jsr     scan_cell
        jmp     fs_b1
fs_m2:    sta     code
        sta     RAMRDOFF                ; (the tables are in main memory)
        lda     rowof + 512,x
        sta     cr
        lda     colof + 512,x
        sta     cc_
        jsr     scan_cell
        jmp     fs_b2
fs_m3:    sta     code
        sta     RAMRDOFF                ; (the tables are in main memory)
        lda     rowof + 768,x
        sta     cr
        lda     colof + 768,x
        sta     cc_
        jsr     scan_cell
        jmp     fs_b3

; scan_cell: the matrix says `code` at screen cell (cr, cc_) and the shadow differs: draw it (unless the byte has no matrix column).
; X is kept; RAMRD is off on entry and on on return.
scan_cell:
        stx     sidx
        ldy     cc_
        cpy     xlo
        bcc     @skip
        cpy     xhi
        beq     @do
        bcs     @skip
@do:    lda     #1
        sta     drew
        lda     cr
        sta     row
        sta     RAMRDOFF
        cmp     rowset
        beq     :+
        jsr     set_row
:       jsr     row_addresses           ; dst: the row's shadow
        ldy     cc_
        sta     RAMWRTON
        lda     code
        sta     (dst),y
        sta     RAMWRTOFF
        ldx     code
        jsr     draw_cell
@skip:  sta     RAMRDON
        ldx     sidx
        rts

; ---- tables that live in main memory ($9000 up), loaded by the loader: they are read with RAMRD off, from code that does not need
; the language card's room
.segment "MDATA"
sprta:
          .incbin "conv.bin", 512, 1024         ; a sprite byte placed s pixels into a cell: the part in this cell, s * 256
sprtb:
          .incbin "conv.bin", 1536, 1024        ; ... and the part in the next
maskof:
          .incbin "conv.bin", 2560, 256         ; the bits a BBC byte's non-transparent pixels cover
ly40lo:
          .repeat 192, yl
          .byte <(yl * 40)
          .endrepeat
ly40hi:
          .repeat 192, yl
          .byte >(yl * 40)
          .endrepeat
r320lo:
          .repeat 24, r
          .byte <(r * 320)
          .endrepeat
r320hi:
          .repeat 24, r
          .byte >(r * 320)
          .endrepeat

; draw_edge_from_map: the cells of the row `row` at the screen bytes that have no matrix column (0 .. dd - 1 when dd > 0, 40 + dd .. 39
; when dd < 0), from the logic's level map ROWS[disp_cam + row][disp_w + byte], and into the shadow
draw_edge_from_map:
        lda     dd
        bmi     @neg
        ldx     #0                      ; the first byte and how many
        stx     col
        sta     ecount
        jmp     @next
@neg:   clc
        adc     #40
        sta     col
        lda     #40
        sec
        sbc     col
        sta     ecount
@next:  lda     col
        clc
        adc     disp_w
        tax                             ; the map column
        lda     disp_cam
        clc
        adc     row
        clc
        adc     #>L_ROWS
        tay
        jsr     CALL_PEEK               ; A := ROWS[...]
        sta     code
        lda     row
        jsr     set_row
        jsr     row_addresses
        ldy     col
        sta     RAMWRTON
        lda     code
        sta     (dst),y
        sta     RAMWRTOFF
        ldx     code
        ldy     col
        jsr     draw_cell
        inc     col
        dec     ecount
        bne     @next
        rts
