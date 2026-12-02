; The page of stubs both banks share (language card $FE00 of the main bank and of the aux bank, the same code). The soft switches that
; change bank are flipped from inside it, so the instruction after a flip is fetched from the other bank's copy: the code is the same
; and only the two stack-pointer variables differ.
;
; Platform -> logic: CALL_COMPUTE (compute_frame, comes back) and CALL_START (logic_start, does not).
; Logic -> platform: HAL_FRAME, HAL_WAIT, HAL_CHAR (come back) and HAL_MAIN (does not). A and Y go through untouched, X is clobbered.
; The logic's side is RAMRD + RAMWRT + ALTZP on; the platform's is all off (it switches RAMRD / RAMWRT itself where it reads or writes the logic's memory).
.setcpu "6502"
.include "common.inc"
.include "logic_syms.inc"

.segment "STUBS"
        .assert * = CALL_COMPUTE, error, "stub page"
        jmp     call_compute
        .assert * = CALL_START, error, "stub page"
        jmp     call_start
        .assert * = CALL_PEEK, error, "stub page"
        jmp     call_peek
        .res    HAL_FRAME - CALL_PEEK - 3
        jmp     hal_frame
        jmp     hal_wait
        jmp     hal_char
        jmp     hal_main
        jmp     hal_poll

; the platform's side: into the logic and back
.macro to_aux
        tsx
        stx     PV_MAIN_S
        sta     ALTZPON         ; (the next instruction is fetched from the aux bank's copy of this page)
        sta     RAMRDON
        sta     RAMWRTON
        ldx     PV_AUX_S
        txs
.endmacro

.macro to_main
        tsx
        stx     PV_AUX_S
        sta     RAMRDOFF
        sta     RAMWRTOFF
        sta     ALTZPOFF
        ldx     PV_MAIN_S
        txs
.endmacro

call_compute:
        to_aux
        jsr     L_compute_frame
        to_main
        rts

call_start:
        to_aux
        jmp     L_logic_start

; call_peek: no stack is used in the aux bank, and the operand is patched in the aux bank's copy of this page
call_peek:
        sta     ALTZPON
        sta     RAMRDON
        stx     peek_op + 1
        sty     peek_op + 2
peek_op:
        lda     $ffff
        sta     RAMRDOFF
        sta     ALTZPOFF
        rts

; the logic's side: out to the platform and back
hal_frame:
        to_main
        jsr     PLAT_FRAME
        jmp     back_to_aux

hal_wait:
        to_main
        jsr     PLAT_WAIT
        jmp     back_to_aux

hal_char:
        to_main
        jsr     PLAT_CHAR
        jmp     back_to_aux

hal_main:
        to_main
        jmp     PLAT_MAIN

hal_poll:
        to_main
        jsr     PLAT_POLL
        jmp     back_to_aux

back_to_aux:
        to_aux
        rts


.segment "STUBVARS"
        .byte   $ff, $ff                ; PV_MAIN_S, PV_AUX_S
