; What the two halves of the Apple II build agree on: the logic (auxiliary memory, ALTZP / RAMRD / RAMWRT on) and the platform with
; its display layer (main memory, language card). Both are assembled with this file.

; the page of stubs that exists in the language card of BOTH banks with the same code (the soft switches are flipped from inside it,
; so the instruction after a flip is fetched from the other bank's copy). The logic's calls out and the platform's calls in go
; through it. Each entry is a JMP to the real routine in the stub page.
STUBS       = $fe00
CALL_COMPUTE = STUBS + $00      ; platform -> logic: compute_frame (comes back)
CALL_START   = STUBS + $03      ; platform -> logic: logic_start (does not come back)
CALL_PEEK    = STUBS + $06      ; platform -> logic: A := the byte at aux address X (low) Y (high), in any bank including the language card; X, Y kept
HAL_FRAME    = STUBS + $10      ; logic -> platform: frame_wait   (the platform counts a frame and shows what is staged)
HAL_WAIT     = STUBS + $13      ; logic -> platform: wait_frames, A frames
HAL_CHAR     = STUBS + $16      ; logic -> platform: hal_store_char, character Y has new BBC bytes
HAL_MAIN     = STUBS + $19      ; logic -> platform: hal_main, the main loop (does not come back)
HAL_POLL     = STUBS + $1c      ; logic -> platform: count a video frame if one has started (BORDER); A, Y kept
PV_MAIN_S    = STUBS + $fe      ; one copy per bank: the platform's stack pointer (written and read in the main bank) ...
PV_AUX_S     = STUBS + $ff      ; ... and the logic's (in the aux bank) while the other side runs

; the platform's table of entry points, at the start of its language-card code (main bank); the stubs JSR them
PLAT_BASE    = $d000
PLAT_FRAME   = PLAT_BASE + $00  ; jmp plat_frame
PLAT_WAIT    = PLAT_BASE + $03  ; jmp plat_wait_frames
PLAT_CHAR    = PLAT_BASE + $06  ; jmp plat_char
PLAT_MAIN    = PLAT_BASE + $09  ; jmp plat_main
PLAT_BOOT    = PLAT_BASE + $0c  ; jmp plat_boot: the loader jumps here once the images are in place
PLAT_POLL    = PLAT_BASE + $0f  ; jmp vbl_poll

; the soft switches
RAMRDOFF    = $c002
RAMRDON     = $c003
RAMWRTOFF   = $c004
RAMWRTON    = $c005
ALTZPOFF    = $c008
ALTZPON     = $c009
