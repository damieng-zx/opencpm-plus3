; REGTEST.COM — BDOS register and result-register test
;
; CP/M 3 returns every BDOS result in HL with A = L and B = H ("for
; compatibility": BDS C's bdos() builds its result from B and A).  Programs
; may also rely on DE, IX and IY surviving a call.  Part 1 plants magic
; values in BC/DE/IX/IY, makes a BDOS call, and reports per register:
;
;   F12: B+ D+ X+ Y+      B: '+' = B equals H on return, '-' = it does not
;                         D, X, Y: '+' = preserved, '-' = CLOBBERED,
;                         '.' = not checked (register is a call input)
;
; E carries call inputs on some functions, so only D is checked for DE.
; IX and IY are checked in full.  Functions exercised: F12 (core), F2
; (console/screen path), F25 (disk status), F13 (disk reset), F15 OPEN
; (file path, FCB shadow).
;
; Part 2 calls a table of functions and checks the result registers:
;
;   F011:B+L+H+K+         B: B = H, L: A = L, H: H = 0 for a function whose
;                         result is one byte ('.' for a 16-bit result),
;                         K: C, DE, IX and IY kept, which only this BDOS
;                         promises; three to a line
;
; The files it opens are CPM3.SYS, read only, and one that does not exist.
;
; A stray H on an 8-bit result is what BDS C programs see as a non-zero
; result (USQ reads F11 as a key always pending).  tools/zx84_regtest.py
; fails on any '-'.
;
; Build: sjasmplus --raw=build/regtest.com src/test/regtest.asm

    ORG 0100h

BDOS        EQU 0005h

; ============================================================
; Entry
; ============================================================
start:
    ld de, msg_header
    ld c, 9
    call BDOS

    ; --- F12 VERSION: no register inputs, core BDOS path ---
    call set_magic
    ld c, 12
    call BDOS
    call report_f12

    ; --- F2 CONOUT: E is input; exercises console/screen path ---
    call set_magic
    ld e, '*'
    ld c, 2
    call BDOS
    call report_f2

    ; --- F25 CURDSK: no register inputs; disk subsystem ---
    call set_magic
    ld c, 25
    call BDOS
    call report_f25

    ; --- F13 DISK RESET: no register inputs ---
    call set_magic
    ld c, 13
    call BDOS
    call report_f13

    ; --- F15 OPEN: DE is input (FCB); file path with FCB shadow ---
    call prep_fcb
    call set_magic
    ld de, 0x005C
    ld c, 15
    call BDOS
    call report_f15
    ld de, 0x005C               ; close it again
    ld c, 16
    call BDOS

    call ba_tests

    ld de, msg_done
    ld c, 9
    call BDOS
    rst 0                       ; warm boot back to CCP

; ============================================================
; Helpers
; ============================================================

; set_magic: plant the magic values in BC, DE, IX, IY
set_magic:
    ld bc, 0x1234
    ld de, 0x5678
    ld ix, 0xBEEF
    ld iy, 0xCAFE
    ret

; Comparators: A = '+' if the register still holds its magic, '-' if not.
; Only the non-input bytes are checked: B for BC (C = function number)
; and D for DE (E carries call inputs on some functions).
ck_bc:                          ; CP/M 3: B = H on return
    ld a, b
    cp h
    jr nz, ck_no
    jr ck_yes
ck_de:
    ld a, d
    cp 0x56
    jr nz, ck_no
    jr ck_yes
ck_ix:
    ld a, ixh
    cp 0xBE
    jr nz, ck_no
    ld a, ixl
    cp 0xEF
    jr nz, ck_no
    jr ck_yes
ck_iy:
    ld a, iyh
    cp 0xCA
    jr nz, ck_no
    ld a, iyl
    cp 0xFE
    jr nz, ck_no
ck_yes:
    ld a, '+'
    ret
ck_no:
    ld a, '-'
    ret

; Report builders: patch the template, print via F9.
; Template layout: "F12: B. D. X. Y." — codes at offsets 6, 9, 12, 15.
report_f12:
    call ck_bc
    ld (out_f12 + 6), a
    call ck_de
    ld (out_f12 + 9), a
    call ck_ix
    ld (out_f12 + 12), a
    call ck_iy
    ld (out_f12 + 15), a
    ld de, out_f12
    ld c, 9
    jp BDOS

report_f2:                      ; DE is an input — not checked
    call ck_bc
    ld (out_f2 + 6), a
    call ck_ix
    ld (out_f2 + 12), a
    call ck_iy
    ld (out_f2 + 15), a
    ld de, out_f2
    ld c, 9
    jp BDOS

report_f25:
    call ck_bc
    ld (out_f25 + 6), a
    call ck_de
    ld (out_f25 + 9), a
    call ck_ix
    ld (out_f25 + 12), a
    call ck_iy
    ld (out_f25 + 15), a
    ld de, out_f25
    ld c, 9
    jp BDOS

report_f13:
    call ck_bc
    ld (out_f13 + 6), a
    call ck_de
    ld (out_f13 + 9), a
    call ck_ix
    ld (out_f13 + 12), a
    call ck_iy
    ld (out_f13 + 15), a
    ld de, out_f13
    ld c, 9
    jp BDOS

report_f15:                     ; DE is an input — not checked
    call ck_bc
    ld (out_f15 + 6), a
    call ck_ix
    ld (out_f15 + 12), a
    call ck_iy
    ld (out_f15 + 15), a
    ld de, out_f15
    ld c, 9
    jp BDOS

; prep_fcb: zero the default FCB at 005Ch, set name CPM3    SYS,
; point DMA at 0080h.
prep_fcb:
    ld hl, 0x005C
    ld b, 36
.clr:
    ld (hl), 0
    inc hl
    djnz .clr
    ld hl, fn_cpm3sys
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x0080
    ld c, 26                    ; F26 SETDMA
    jp BDOS

; ============================================================
; Part 2: result registers.  Each ba_table entry is the function, the
; result kind (0 = 16-bit, 1 = 8-bit) and DE.  It runs in error mode FFh, so a
; failing file call returns its result here instead of ending the program.
; ============================================================
ba_tests:
    ld e, 0xFF
    ld c, 45
    call BDOS
    call prep_fcb               ; the F15 entry opens CPM3.SYS again
    ld hl, ba_table
.next:
    ld a, (hl)
    or a
    jr z, .end
    ld (ba_func), a
    inc hl
    ld a, (hl)
    ld (ba_kind), a
    inc hl
    ld e, (hl)
    inc hl
    ld d, (hl)
    inc hl
    push hl
    ld (ba_de), de
    ld a, (ba_func)
    ld c, a
    ld b, 0x12                  ; must come back as H, not as this
    ld ix, 0xBEEF
    ld iy, 0xCAFE
    call BDOS
    ld (ba_hl), hl
    ld (ba_a), a
    ld a, b
    ld (ba_b), a
    ld a, (ba_func)
    xor c
    ld (ba_kept), a             ; any bit left set = a register changed
    ld hl, (ba_de)
    call ba_differ
    push ix
    pop de
    ld hl, 0xBEEF
    call ba_differ
    push iy
    pop de
    ld hl, 0xCAFE
    call ba_differ
    call ba_report
    pop hl
    jr .next
.end:
    ld e, 0                     ; the default error mode again
    ld c, 45
    call BDOS
    ld de, msg_crlf
    jp pstr

; ba_differ: note in ba_kept whether HL and DE differ
ba_differ:
    or a
    sbc hl, de
    ld a, (ba_kept)
    or h
    or l
    ld (ba_kept), a
    ret

; ba_report: print "Fnnn:B?L?H?K? " for the call just made, a new line
; after every third
ba_report:
    ld de, msg_ba_f
    call pstr
    ld a, (ba_func)
    call pr_dec3
    ld de, msg_ba_b
    call pstr
    ld a, (ba_hl + 1)
    ld hl, ba_b
    cp (hl)
    call mark
    ld de, msg_ba_l
    call pstr
    ld a, (ba_hl)
    ld hl, ba_a
    cp (hl)
    call mark
    ld de, msg_ba_h
    call pstr
    ld a, (ba_kind)
    or a
    ld a, '.'
    jr z, .put
    ld a, (ba_hl + 1)
    or a
    call mark
    jr .eol
.put:
    call putch
.eol:
    ld de, msg_ba_k
    call pstr
    ld a, (ba_kept)
    or a
    call mark
    ld a, ' '
    call putch
    ld hl, ba_col
    inc (hl)
    ld a, (hl)
    cp 3
    ret nz
    ld (hl), 0
    ld de, msg_crlf
    jp pstr

; mark: print '+' if Z, else '-'
mark:
    ld a, '+'
    jr z, putch
    ld a, '-'
putch:
    push af
    push de
    ld e, a
    ld c, 2
    call BDOS
    pop de
    pop af
    ret

pstr:
    ld c, 9
    jp BDOS

; pr_dec3: print A as three decimal digits
pr_dec3:
    ld b, 100
    call .dig
    ld b, 10
    call .dig
    ld b, 1
.dig:
    ld c, '0' - 1
.sub:
    inc c
    sub b
    jr nc, .sub
    add a, b
    push af
    ld a, c
    call putch
    pop af
    ret

ba_func: DB 0
ba_kind: DB 0
ba_a:    DB 0
ba_b:    DB 0
ba_hl:   DW 0
ba_de:   DW 0
ba_kept: DB 0
ba_col:  DB 0

; Function, kind (0 = 16-bit result, 1 = 8-bit), DE
ba_table:
    DB 2, 1
    DW ' '                      ; F2 console output
    DB 6, 1
    DW 0x00FE                   ; F6 console status
    DB 6, 1
    DW 0x00FF                   ; F6 input, nothing typed
    DB 7, 1
    DW 0                        ; F7 aux input status
    DB 8, 1
    DW 0                        ; F8 aux output status
    DB 9, 1
    DW msg_ba_f9                ; F9 print string
    DB 11, 1
    DW 0                        ; F11 console status (USQ's poll)
    DB 12, 0
    DW 0                        ; F12 version
    DB 13, 1
    DW 0                        ; F13 reset disks
    DB 14, 0
    DW 99                       ; F14 refuses a drive past P: (H = error 4)
    DB 17, 1
    DW 0x005C                   ; F17 search first (CPM3.SYS)
    DB 18, 1
    DW 0x005C                   ; F18 search next
    DB 15, 1
    DW 0x005C                   ; F15 open it
    DB 20, 1
    DW 0x005C                   ; F20 read a record
    DB 33, 1
    DW 0x005C                   ; F33 read record 0
    DB 36, 1
    DW 0x005C                   ; F36 set random record
    DB 35, 1
    DW 0x005C                   ; F35 file size
    DB 16, 1
    DW 0x005C                   ; F16 close it
    DB 15, 1
    DW ba_none                  ; F15, F19, F23 and F30 on a missing file
    DB 19, 1
    DW ba_none
    DB 23, 1
    DW ba_none
    DB 30, 1
    DW ba_none
    DB 24, 0
    DW 0                        ; F24 login vector
    DB 25, 1
    DW 0                        ; F25 current disk
    DB 26, 1
    DW 0x0080                   ; F26 set DMA
    DB 27, 0
    DW 0                        ; F27 allocation vector address
    DB 29, 0
    DW 0                        ; F29 read-only vector
    DB 31, 0
    DW 0                        ; F31 DPB address
    DB 32, 1
    DW 0x00FF                   ; F32 get user
    DB 37, 1
    DW 0                        ; F37 reset no drives
    DB 44, 1
    DW 1                        ; F44 multi-sector count 1
    DB 45, 1
    DW 0x00FF                   ; F45 error mode, as it already is
    DB 46, 1
    DW 0                        ; F46 free space, into the DMA buffer
    DB 48, 1
    DW 0                        ; F48 flush buffers
    DB 49, 0
    DW ba_scb                   ; F49 get an SCB word
    DB 98, 1
    DW 0                        ; F98 clean up disc
    ; F105 is not here: it returns the seconds in A and the day in HL.
    DB 107, 1
    DW ba_dat                   ; F107 serial number
    DB 108, 0
    DW 0xFFFF                   ; F108 get return code
    DB 109, 0
    DW 0xFFFF                   ; F109 get console mode
    DB 110, 1
    DW 0xFFFF                   ; F110 get delimiter
    DB 111, 1
    DW ba_ccb                   ; F111 print a block, of no characters
    DB 112, 1
    DW ba_ccb                   ; F112 list the same block
    DB 152, 0
    DW ba_pfcb                  ; F152 parse filename
    DB 0

ba_none: DB 0, "NOSUCH  $$$"
         DS 4
         DB 0, "NOSUCH2 $$$"
         DS 8
ba_scb:  DB 0x1A, 0, 0, 0       ; console width and page
ba_dat:  DS 6
ba_ccb:  DW msg_ba_f9, 0
ba_pfcb: DW ba_name, ba_fcb
ba_name: DB "A:REGTEST.COM", 0
ba_fcb:  DS 36

msg_ba_f:  DB "F$"
msg_ba_b:  DB ":B$"
msg_ba_l:  DB "L$"
msg_ba_h:  DB "H$"
msg_ba_k:  DB "K$"
msg_ba_f9: DB "$"
msg_crlf:  DB 0Dh, 0Ah, '$'

; ============================================================
; Data
; ============================================================

msg_header:
    DB 0Dh, 0Ah
    DB "REGTEST: BDOS registers", 0Dh, 0Ah
    DB "(B+ = B is H; + = right, - = wrong)", 0Dh, 0Ah
    DB '$'

out_f12: DB "F12: B. D. X. Y.", 0Dh, 0Ah, '$'
out_f2:  DB "F02: B. D. X. Y.", 0Dh, 0Ah, '$'
out_f25: DB "F25: B. D. X. Y.", 0Dh, 0Ah, '$'
out_f13: DB "F13: B. D. X. Y.", 0Dh, 0Ah, '$'
out_f15: DB "F15: B. D. X. Y.", 0Dh, 0Ah, '$'

fn_cpm3sys: DB "CPM3    SYS"

msg_done:
    DB 0Dh, 0Ah, "REGTEST DONE", 0Dh, 0Ah, '$'
