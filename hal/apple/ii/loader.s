; The Apple IIe loader: LinApple's program loader (-P) puts this file at $0800 of main memory and starts it. After the code come the
; images (tools/pack_apple2.py pads each to whole pages and fills in `table`); this moves them where they run - the logic and the
; sprite blocks into the auxiliary 64 KB, the platform into the main bank's language card, the stub page into both language cards -
; and starts the platform. It uses only absolute addressing (no zero page, no stack), because ALTZP is on while it fills the aux
; language card.
.setcpu "6502"
.include "common.inc"

; table entries (6 bytes): source page, destination page, pages, mode (0 aux RAM, 1 main language card, 2 aux language card)
; (A write to $0800 - $BFFF with RAMWRT on goes to aux memory, so the code that fills aux RAM keeps its pointers in the zero page,
; which RAMWRT does not move; the one that fills the aux language card runs with ALTZP on, which moves the zero page, so it patches
; its own operands - RAMWRT is off then.)
rsrc = $fa
rdst = $fc
pagesz = $fe
.segment "CODE"
start:  sei
        cld
        bit     $c08b                   ; language card: bank 1, read RAM, write RAM (two reads)
        bit     $c08b
        ; real RAM holds anything at power-on and the logic counts on zeroed memory (the simulator's is zero): clear the aux bank
        ; first - RAM $0200 - $BFFF, then with ALTZP on its zero page and its language card $D000 - $FDFF
        lda     #0
        tay
        sta     rdst
        ldx     #2
        stx     rdst + 1
        sta     RAMWRTON
:       sta     (rdst),y
        iny
        bne     :-
        inc     rdst + 1
        ldx     rdst + 1
        cpx     #$c0
        bne     :-
        sta     RAMWRTOFF
        sta     ALTZPON
        tax
:       sta     a:$0000,x               ; (RAMWRT is off, so the operand patches below go to main memory)
        inx
        bne     :-
zl:     sta     a:$d000,x
        inx
        bne     zl
        inc     zl + 2
        ldy     zl + 2
        cpy     #$fe
        bne     zl
        sta     ALTZPOFF
        ldx     #0
next:   lda     table + 2,x             ; a page count of 0 ends the table
        beq     done
        stx     entry
        lda     table,x
        sta     rsrc + 1
        sta     rd + 2
        lda     table + 1,x
        sta     rdst + 1
        sta     wr + 2
        lda     table + 2,x
        sta     pages
        sta     pagesz
        lda     #0
        sta     rsrc
        sta     rdst
        lda     table + 3,x
        cmp     #2
        beq     aux_lc
        cmp     #1
        beq     main_lc
        sta     RAMWRTON                ; mode 0: aux RAM
        jsr     copy_zp
        sta     RAMWRTOFF
        jmp     advance
main_lc:
        jsr     copy_zp                 ; main bank's language card: the plain write
        jmp     advance
aux_lc: sta     ALTZPON                 ; aux language card
        jsr     copy_abs
        sta     ALTZPOFF
advance:
        lda     entry
        clc
        adc     #6
        tax
        jmp     next
done:   sta     RAMWRTOFF
        sta     ALTZPOFF
        jmp     PLAT_BOOT

; copy_zp: pages x 256 bytes from (rsrc) to (rdst)
copy_zp:
        ldy     #0
:       lda     (rsrc),y
        sta     (rdst),y
        iny
        bne     :-
        inc     rsrc + 1
        inc     rdst + 1
        dec     pagesz
        bne     copy_zp
        rts

; copy_abs: the same with the operands patched (rd + 2, wr + 2)
copy_abs:
        ldx     #0
rd:     lda     a:$0000,x
wr:     sta     a:$0000,x
        inx
        bne     rd
        inc     rd + 2
        inc     wr + 2
        dec     pages
        bne     copy_abs
        rts

pages:  .byte   0
entry:  .byte   0
table:  .res    6 * 8
