; Apple IIe / IIc platform for the game logic (which runs in the auxiliary 64 KB; see README.md). This is the platform's own code, in the
; main bank's language card at $D000: the keyboard, the frame loop, and the display layer's entry points. Interrupts are never enabled.
;
; Every video frame: wait for the vertical blank, read the keyboard into KEYBITS (in the logic's memory), run the logic's compute_frame
; (keys, game steps, camera, view) through the stub page, and show what it staged. The logic reaches back here (frame_wait, wait_frames,
; hal_store_char, hal_main) through the same page. The platform runs with RAMRD / RAMWRT / ALTZP off; it turns RAMRD on where it reads
; the logic's memory and RAMWRT on where it writes it.
;
; Keys (one ordinary key at a time, plus the two Apple keys, since the keyboard register shows only the newest key):
;   X / right arrow: right   Z / left arrow: left   ; / up arrow: up   / or down arrow: down   RETURN: jump   = : fire
;   Open Apple: jump (hold it with X or Z to jump sideways)   Solid Apple / Option: fire   A J D O S B M P DEL ESC TAB SPACE as the C64 port
.setcpu "6502"
.include "common.inc"
.include "logic_syms.inc"
.import display_init, display_present, display_present_hold, display_char, display_flip
.export vbl_poll

.segment "ZEROPAGE"
kb0:      .res 1                ; the keys held (3 bytes), built here and copied into the logic's KEYBITS
kb1:      .res 1
kb2:      .res 1
fresh:    .res 1
lastkey:  .res 1
dirk:     .res 1                ; the direction key number still held when an action key hides it
wanted:   .res 1
count:    .res 1
wcount:   .res 1
vlast:    .res 1                ; $C019 as last seen ...
vcount:   .res 1                ; ... and how many video frames have started since the last wait_vbl
dtv:      .res 1                ; the frames the last pass of the main loop took

.segment "ENTRY"
        jmp     plat_frame
        jmp     plat_wait_frames
        jmp     plat_char
        jmp     plat_main
        jmp     plat_boot
        jmp     vbl_poll

.segment "CODE"

; plat_boot: the images are in place (logic and sprites in aux memory, this code and the stub page in the language card): start
plat_boot:
        sei
        cld
        ldx     #$ff
        txs
        bit     $c08b                   ; language card: bank 1, read RAM, write RAM (two reads)
        bit     $c08b
        sta     RAMRDOFF
        sta     RAMWRTOFF
        sta     ALTZPOFF
        bit     $c050                   ; graphics
        bit     $c052                   ; full screen
        bit     $c054                   ; page 1
        bit     $c057                   ; Hi-Res
        lda     #0                      ; real RAM starts with anything in it (the simulator's is zero): the platform's zero page ...
        ldx     #$10
:       sta     $00,x
        inx
        cpx     #$f0
        bne     :-
        jsr     display_init            ; ... and the display's buffers (the sprite layer must start empty) are cleared there
        jmp     CALL_START              ; the logic: tables, title screen, a new game; it ends in plat_main

; the logic's hal_main: the main loop
plat_main:
        jsr     vbl_poll                ; the frames this pass took: those that started meanwhile, and the one wait_vbl waits for
        lda     vcount
        clc
        adc     #1
        cmp     #17
        bcc     :+
        lda     #16                     ; (the C64's main loop never counts more than 3; this machine's frames can be longer than 3 video frames)
:       sta     dtv
        jsr     wait_vbl
        jsr     read_host_keys
        jsr     tick
        lda     dtv
        jsr     set_dt
        jsr     CALL_COMPUTE
        jsr     show                    ; what the C64's raster interrupt does with the staged picture
        jmp     plat_main

; the logic's frame_wait: one frame passes: wait for the blank, read the keys, count the tick, show a staged picture
plat_frame:
        jsr     vbl_poll                ; dt: the video frames this pass took, as in plat_main (the title screen's animation counts them)
        lda     vcount
        clc
        adc     #1
        cmp     #17
        bcc     :+
        lda     #16
:       sta     dtv
        jsr     wait_vbl
        jsr     read_host_keys
        jsr     tick
        lda     dtv
        jsr     set_dt
        jmp     show_if_ready

; the logic's wait_frames: A frames
plat_wait_frames:
        sta     wcount                  ; (wait_vbl uses `count`)
:       lda     wcount
        beq     :+
        dec     wcount
        jsr     plat_frame
        jmp     :-
:       rts

; the logic's hal_store_char: character Y has new BBC bytes in BPAT
plat_char:
        jmp     display_char

; ---- helpers for the logic's memory
; tick += 1 and dt := A (in the logic's memory)
tick:   sta     RAMRDON
        sta     RAMWRTON
        inc     L_tick
        sta     RAMWRTOFF
        sta     RAMRDOFF
        rts

set_dt: sta     RAMWRTON
        sta     L_dt
        sta     RAMWRTOFF
        rts

; show: the staged picture: `ready` is cleared (the logic may stage the next), and the display layer shows it
show:   sta     RAMWRTON
        lda     #0
        sta     L_ready
        sta     RAMWRTOFF
        jsr     display_present
        jmp     display_flip

show_if_ready:
        sta     RAMRDON
        lda     L_ready
        sta     RAMRDOFF
        beq     :+
        jmp     show
:       jsr     display_present_hold
        jmp     display_flip             ; (the matrix is live: modal screens change it without staging; the sprites wait for `ready`)

; wait for the start of the next vertical blank, then for its end ($C019 bit 7 is 0 during the blank). Each wait gives up after about
; two frames, so that an emulator without the flag only runs too fast instead of hanging.
wait_vbl:
        lda     #0
        sta     count
        ldx     #0
:       lda     $c019
        bpl     @inblank
        inx
        bne     :-
        inc     count
        lda     count
        cmp     #8
        bne     :-
@inblank:
        ldx     #0
        stx     count
:       lda     $c019
        bmi     @done
        inx
        bne     :-
        inc     count
        lda     count
        cmp     #8
        bne     :-
@done:  lda     #0
        sta     vcount
        lda     $c019
        sta     vlast
        rts

; vbl_poll: count a video frame if the blank has started since the last look (call it at least every 4500 cycles); only A is lost
vbl_poll:
        lda     $c019
        eor     vlast
        bpl     @same                   ; bit 7 unchanged
        lda     vlast
        eor     #$80
        sta     vlast
        bmi     @same                   ; the blank ended
        inc     vcount
@same:  rts

; ---- the keyboard
; The newest key wins; $C010's bit 7 says whether a key is still down. A tap that ended before we looked still counts for this frame.
read_host_keys:
        lda     #0
        sta     kb0
        sta     kb1
        sta     kb2
        sta     fresh
        lda     $c000
        bpl     no_new
        and     #$7f
        sta     lastkey
        inc     fresh
no_new: lda     $c010
        bmi     ordinary
        lda     fresh
        bne     ordinary
        lda     #0                      ; no key is down: no direction is held either
        sta     dirk
        beq     modifiers
ordinary:
        lda     lastkey
        cmp     #'a'
        bcc     look
        cmp     #'z' + 1
        bcs     look
        sbc     #$1f                    ; lower case to upper (carry is clear here: A - $20)
look:   sta     wanted
        ldx     #0
search: lda     keymap,x
        beq     unmapped
        cmp     wanted
        beq     found
        inx
        inx
        bne     search
unmapped:
        lda     #0
        sta     dirk
        beq     modifiers
found:  lda     keymap + 1,x
        cmp     #K_JUMP                 ; The keyboard holds one key at a time: a new key hides the one still held. An action key (jump,
        beq     action                  ; fire) is pressed while a direction is held, so the direction stays held (as long as some key
        cmp     #K_FIRE                 ; is down) and the action joins it.
        beq     action
        sta     dirk
        jsr     set_key_bit
        jmp     modifiers
action: pha                             ; an action key counts when it is pressed (a new strobe): its code stays in the latch after it is
        lda     fresh                   ; let go while a direction key is still down, and must not read as held then
        beq     :+
        pla
        jsr     set_key_bit
        jmp     @dir
:       pla
@dir:   lda     dirk
        beq     modifiers
        jsr     set_key_bit
modifiers:
        lda     $c063                   ; Shift: jump (a button, so it goes with any direction key)
        bpl     :+
        lda     #K_JUMP
        jsr     set_key_bit
:       lda     $c061                   ; Open Apple
        bpl     :+
        lda     #K_JUMP
        jsr     set_key_bit
:       lda     $c062                   ; Solid Apple / Option
        bpl     :+
        lda     #K_FIRE
        jsr     set_key_bit
:       sta     RAMWRTON
        lda     kb0
        sta     KEYBITS_
        lda     kb1
        sta     KEYBITS_ + 1
        lda     kb2
        sta     KEYBITS_ + 2
        sta     RAMWRTOFF
        rts

KEYBITS_ = L_KEYBITS

; set_key_bit: key number A (1 - 20) is held: bit A - 1 of kb0 .. kb2
set_key_bit:
        sec
        sbc     #1
        pha
        lsr     a
        lsr     a
        lsr     a
        tax
        pla
        and     #7
        tay
        lda     keybit,y
        ora     kb0,x
        sta     kb0,x
        rts

keybit: .byte   $01, $02, $04, $08, $10, $20, $40, $80

.include "keymap.inc"
