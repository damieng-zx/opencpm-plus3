; BDOSTEST.COM — BDOS function tester: F1..F35, F37, F59, F98, F104, F105,
; F107, F111, F112 and F152
;
; For each function, prints: "Fnn FNAME  : result"
; Non-blocking calls are executed and return value shown.
; Blocking calls (F1, F10, and F3 on another system) are skipped unless the
; console has input.  F6 waits for you to press K.  The last lines give the
; number of failures, if there were any.
;
; The file and drive tests work on the drive the program is run from (its
; "home"), not always A:: F13 selects A: again, so each test that follows an F13
; selects home back first.  The write tests create and delete TEMP.$$$ and
; TEMP2.$$$ there, so run it from a scratch disc.  It must hold CPM3.SYS and
; SMOKE.TXT in user 0, where the tests run.
;
; Runs on this system and on Locomotive's CP/M Plus.  Here the printer and the
; serial port are null devices that take every character; elsewhere there may
; be nothing attached and F4, F5 and F112 would wait for ever, so they ask the
; BIOS for the device's status first and show SKIP if it is not ready.
;
; Build: sjasmplus --raw=build/bdostest.com src/test/bdostest.asm

    ORG 0100h

BDOS        EQU 0005h

; ============================================================
; Entry
; ============================================================
start:
    ; Is this our CP/M 3?  F120 (the SETDEF order byte) is ours, 0-3; any other
    ; CP/M 3 answers an unknown function with FFh.
    ld e, 0
    ld c, 120
    call BDOS
    cp 4
    ld a, 0
    jr nc, .foreign
    inc a
.foreign:
    ld (ours), a

    ld c, 25                ; F25: the drive this is run from
    call BDOS
    ld (home), a
    ld e, 0xFF              ; F32: work in user 0, and go back at the end
    ld c, 32
    call BDOS
    ld (home_user), a
    ld e, 0
    ld c, 32
    call BDOS
    ld de, dat_saved        ; the F104 test sets the clock
    ld c, 105
    call BDOS
    call wipe_temps         ; what an interrupted run left

    ld de, msg_header
    ld c, 9
    call BDOS

    ; Run tests in order
    call tst_f02        ; F2  C_WRITE  — always works (non-blocking)
    call tst_f09        ; F9  C_WSTR   — always works (non-blocking)
    call tst_f11        ; F11 C_STAT   — check before F1/F10
    call tst_f01        ; F1  C_READ   — skip if F11 returned 0
    call tst_f03        ; F3  A_READ   — ours returns 1Ah; blocks elsewhere
    call tst_f04        ; F4  A_WRITE  — non-blocking output (may be unimpl)
    call tst_f05        ; F5  L_WRITE  — non-blocking output (may be unimpl)
    call tst_f06        ; F6  D_IO     — test read-status mode (E=FFh)
    call tst_f07        ; F7  AUX_IST  — auxiliary input status
    call tst_f08        ; F8  AUX_OST  — auxiliary output status
    call tst_f10        ; F10 C_RSTR   — skip (always blocks)
    call tst_f12        ; F12 VERSION  — return version number
    call tst_f13        ; F13 RESET    — reset disk system
    call tst_f14        ; F14 SELDSK   — select disk
    call tst_f15        ; F15 OPEN     — open file
    call tst_f16        ; F16 CLOSE    — close file
    call tst_f17        ; F17 SEARCH1  — search first
    call tst_f18        ; F18 SEARCHN  — search next
    call tst_f19        ; F19 DELETE   — delete file
    call tst_f20        ; F20 READ     — read sequential
    call tst_f21        ; F21 WRITE    — write sequential
    call tst_f22        ; F22 MAKE     — make (create) file
    call tst_f23        ; F23 RENAME   — rename file
    call tst_f24        ; F24 LOGINV   — return login vector
    call tst_f25        ; F25 CURDSK   — return current disk
    call tst_f26        ; F26 SETDMA   — set DMA address
    call tst_f27        ; F27 GETALLOC — get allocation vector
    call tst_f28        ; F28 WRTPROT  — write protect disk
    call tst_f29        ; F29 GETROVEC — get read-only vector
    call tst_f30        ; F30 SETATTR  — set file attributes
    call tst_f31        ; F31 GETDPB   — get DPB address
    call tst_f32        ; F32 USRCOD   — get/set user code
    call tst_f33        ; F33 RDRAND   — read random
    call tst_f34        ; F34 WRRAND   — write random
    call tst_f35        ; F35 FILSIZ   — compute file size
    call tst_f37        ; F37 RESETDRV - reset drive vector
    call tst_f98        ; F98 CLEANUP  - clean up disc
    call tst_f107       ; F107 SERIAL   - get serial number
    call tst_f152       ; F152 PARSE    - parse filename
    call tst_f112       ; F112 PRTBLK   - print block to printer
    call tst_f59        ; F59 LOADOVL - load an overlay file
    call tst_f111       ; F111 PRINTBLK - print a block
    call tst_f104       ; F104 SETDATE — set date/time + F105 round-trip

    ld de, dat_saved        ; F104 clears the seconds
    ld c, 104
    call BDOS
    ld a, (home_user)
    ld e, a
    ld c, 32
    call BDOS
    ld a, (failures)
    or a
    jr z, .done
    ld b, a
    xor a
.decimal:
    add a, 1
    daa
    djnz .decimal
    push af
    ld de, msg_failures
    ld c, 9
    call BDOS
    pop af
    call print_hex_a
.done:
    ld de, msg_done
    ld c, 9
    call BDOS
    rst 0                  ; Warm boot (ret won't work — no return address on stack)

; ============================================================
; cons_stat: last result from F11 (0=no char, FF=char ready)
; ============================================================
cons_stat: DB 0
ours:      DB 0                 ; 1 = this is our CP/M 3
home:      DB 0                 ; the drive it was run from (0 = A:)
home_user: DB 0                 ; the user number it was run from
failures:  DB 0

; reselect_home: F14 to the home drive (F13 leaves A: selected).
reselect_home:
    ld a, (home)
    ld e, a
    ld c, 14
    jp BDOS

; fail_short, fail_suffix: count a failure, print it and end the line.  The
; test may have left its files behind, so delete them too.
fail_suffix:
    ld de, msg_fail_suffix
    jr fail_out
fail_short:
    ld de, msg_fail_short
fail_out:
    ld hl, failures
    inc (hl)
    ld c, 9
    call BDOS
    call wipe_temps
    jp print_crlf

; wipe_temps: delete TEMP.$$$ and TEMP2.$$$, even if they are read-only.
; Leaves the normal error mode.
;   Clobbers: AF, BC, DE, HL
wipe_temps:
    ld hl, fn_temp
    call .wipe
    ld hl, fn_temp2
.wipe:
    push hl
    ld e, 0xFF              ; F45: return errors, the file may not exist
    ld c, 45
    call BDOS
    call clear_test_fcb
    pop hl
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C           ; F30 with no attribute bits, then F19
    ld c, 30
    call BDOS
    ld de, 0x005C
    ld c, 19
    call BDOS
    ld e, 0
    ld c, 45
    jp BDOS

; dir_entry: HL = the entry F17 or F18 found, with the DMA at DE
;   In:  A = the index returned, DE = DMA address
;   Clobbers: AF
dir_entry:
    rrca
    rrca
    rrca                    ; index x 32
    ld l, a
    ld h, 0
    add hl, de
    ret

; home_mask: A = login-vector bit of the home drive (1 for A:, 2 for B:)
; Clobbers: B
home_mask:
    ld a, (home)
    ld b, a
    ld a, 1
    inc b
.shift:
    dec b
    ret z
    add a, a
    jr .shift

; ============================================================
; device_ready: is the device whose BIOS status function is A ready?
;   Ours are always ready (null devices).  Elsewhere ask the BIOS.
;   In:  A = BIOS function (15 LISTST, 19 AUXOST)
;   Out: NZ = ready
;   Clobbers: AF, BC, DE, HL
; ============================================================
device_ready:
    ld b, a
    ld a, (ours)
    or a
    ret nz                  ; NZ: ready
    ld a, b
    ld l, a
    ld h, 0
    ld e, l
    ld d, h
    add hl, hl
    add hl, de              ; 3 * function
    ex de, hl
    ld hl, (0x0001)         ; WBOOT entry = BIOS base + 3
    dec hl
    dec hl
    dec hl
    add hl, de              ; HL = the BIOS entry
    call .entry
    or a                    ; the BIOS returns A = 0 or FFh, not a flag
    ret
.entry:
    ; lint-exempt: stack  ; indirect jump; the BIOS returns to our caller
    jp (hl)

; ============================================================
; skip_device: print "SKIP (device not ready)" and the line end
; skip_foreign: print "SKIP (this system only)" and the line end
; ============================================================
skip_device:
    ld de, msg_skip_device
    ld c, 9
    call BDOS
    jp print_crlf

skip_foreign:
    ld de, msg_skip_foreign
    ld c, 9
    call BDOS
    jp print_crlf

; ============================================================
; F2: Console Output
;   Write a visible char. Visual confirmation that it appears.
; ============================================================
tst_f02:
    ld de, lbl_f02
    call print_label        ; "F02 C_WRITE  : ["

    ld e, 'Z'               ; Write a 'Z' as the test char
    ld c, 2
    call BDOS               ; Should output 'Z' to screen

    ld de, msg_visual_ok    ; "] <- visual OK"
    ld c, 9
    call BDOS
    jp print_crlf

; ============================================================
; F9: Print String
;   Print a $ terminated string at DE.
; ============================================================
tst_f09:
    ld de, lbl_f09
    call print_label        ; "F09 C_WSTR   : ["

    ld de, f09_test_str     ; "TEST$"
    ld c, 9
    call BDOS               ; Should print "TEST"

    ld de, msg_visual_ok
    ld c, 9
    call BDOS
    jp print_crlf

; ============================================================
; F11: Console Status
;   Returns 0=no char, 01h or FFh=char available.
;   Save result in cons_stat for F1/F10 gating.
; ============================================================
tst_f11:
    ld de, lbl_f11
    call print_label        ; "F11 C_STAT   : "

    ld c, 11
    call BDOS               ; Returns in A (and L)
    ld (cons_stat), a       ; Save for F1/F10 tests
    ; CP/M 3 gives 0 or 1 or 0 or FFh, and L = A
    cp 1
    jp nz, aux_status_report
    dec l
    jp nz, fail_short
    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf

; ============================================================
; F1: Console Input (blocks until keypress)
;   Skip unless F11 reported a char is ready.
; ============================================================
tst_f01:
    ld de, lbl_f01
    call print_label        ; "F01 C_READ   : "

    ld a, (cons_stat)
    or a
    jr z, .skip             ; No char ready

    ld c, 1
    call BDOS               ; Returns char in A
    call print_hex_a
    ld de, msg_h
    ld c, 9
    call BDOS
    jp print_crlf

.skip:
    ld de, msg_skip_no_input
    ld c, 9
    call BDOS
    jp print_crlf

; ============================================================
; F3: Auxiliary (Reader) Input
;   Ours is a null device that returns ^Z.  Elsewhere it would block.
; ============================================================
tst_f03:
    ld de, lbl_f03
    call print_label
    ld a, (ours)
    or a
    jr z, .skip
    ld c, 3
    call BDOS
    cp 0x1A
    jp nz, fail_short
    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.skip:
    ld de, msg_skip_blocks
    ld c, 9
    call BDOS
    jp print_crlf

; ============================================================
; F4: Auxiliary (Punch) Output
;   Write a char to aux port. Non-blocking if unimplemented.
;   Return value shown (0 if unimpl, else char echoed in some impls).
; ============================================================
tst_f04:
    ld de, lbl_f04
    call print_label
    ld a, 19                ; AUXOST
    call device_ready
    jp z, skip_device

    ld e, 'X'               ; Output char 'X' to aux
    ld c, 4
    call BDOS
    ; A = return value (0 for unimplemented)
    call print_hex_a
    ld de, msg_h_ret
    ld c, 9
    call BDOS
    jp print_crlf

; ============================================================
; F5: List (Printer) Output
;   Write a char to printer. Non-blocking if unimplemented.
; ============================================================
tst_f05:
    ld de, lbl_f05
    call print_label
    ld a, 15                ; LISTST
    call device_ready
    jp z, skip_device

    ld e, 'X'               ; Output char 'X' to list
    ld c, 5
    call BDOS
    call print_hex_a
    ld de, msg_h_ret
    ld c, 9
    call BDOS
    jp print_crlf

; ============================================================
; F6: Direct Console I/O
;   E=FFh: returns console status/char (non-blocking read-status)
;   E=FEh: returns status only (no read) in some impls
;   We use E=FFh which returns 0 if no char, else the char.
; ============================================================
tst_f06:
    ld de, lbl_f06
    call print_label

    ; E=FFh: non-blocking read, 0 when no key is waiting.
    ld e, 0FFh              ; Read-status mode
    ld c, 6
    call BDOS               ; Returns 0 (no char) or char value in A
    call print_hex_a
    ld de, msg_h_ret
    ld c, 9
    call BDOS
    call print_crlf

    ; E=FDh: wait for a key and return it without echoing.  The runner
    ; presses 'K' when it sees the prompt, so this call must block
    ; and then hand back 'K'.  If E=FDh were treated as output it
    ; would return at once, and a "press any key" prompt such as
    ; DISCKIT's confirmation page would carry straight on.
    ld de, msg_fd_wait
    ld c, 9
    call BDOS
    ld e, 0FDh              ; wait for a key, no echo
    ld c, 6
    call BDOS
    and 5Fh                 ; fold to upper case
    cp 'K'
    ld de, msg_fd_bad
    jp nz, fail_out
    ld de, msg_fd_ok
    ld c, 9
    call BDOS
    jp print_crlf

; ============================================================
; F7: Auxiliary input status
;   CP/M 3: A = FFh if a character is ready on AUX, 00h if not.
;   Either is acceptable here (the port may have no device); anything
;   else means the call is still the CP/M 2.2 "get IOBYTE".
; ============================================================
tst_f07:
    ld de, lbl_f07
    call print_label

    ld c, 7
    call BDOS
    jp aux_status_report

; ============================================================
; F8: Auxiliary output status
;   CP/M 3: A = FFh if AUX can take a character, 00h if not.  The
;   CP/M 2.2 "set IOBYTE" took E; run it with a value no status
;   would produce so a call that still echoes E is caught.
; ============================================================
tst_f08:
    ld de, lbl_f08
    call print_label

    ld e, 0A5h
    ld c, 8
    call BDOS
    jp aux_status_report

; aux_status_report - PASS when A is 00h or FFh and L equals A, else FAIL.
;   In:       A = value returned by F7/F8, L = second return register
;   Clobbers: AF, BC, DE, HL
aux_status_report:
    ld b, a
    cp l
    jr nz, .asr_fail
    ld a, b
    or a
    jr z, .asr_pass
    inc a                   ; FFh -> 0
    jr nz, .asr_fail
.asr_pass:
    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.asr_fail:
    ld a, b
    call print_hex_a
    ld de, msg_h
    ld c, 9
    call BDOS
    jp fail_short

; ============================================================
; F10: Read Console Buffer (blocks until CR)
;   Always skip.
; ============================================================
tst_f10:
    ld de, lbl_f10
    call print_label
    ld de, msg_skip_blocks
    ld c, 9
    call BDOS
    jp print_crlf

; ============================================================
; F12: Return Version
;   Returns HL = version. H=system type (0=CP/M), L=0x31.
; ============================================================
tst_f12:
    ld de, lbl_f12
    call print_label

    ld c, 12
    call BDOS               ; Returns version in HL (and A=L)
    push hl
    ld a, h
    call print_hex_a        ; Print H (system type)
    pop hl
    ld a, l
    call print_hex_a        ; Print L (version)
    ld de, msg_h
    ld c, 9
    call BDOS

    ; Check: expect 0x0031 (H=0 CP/M, L=0x31 version 3.1)
    ld c, 12
    call BDOS
    ld a, l
    cp 0x31
    jr nz, .f12_fail
    ld a, h
    or a
    jr nz, .f12_fail
    ld de, msg_pass_suffix
    ld c, 9
    call BDOS
    jp print_crlf
.f12_fail:
    jp fail_suffix

; ============================================================
; F13: Reset Disk System
;   Resets DMA to 0080h, clears login/RO vectors, re-selects A:.
;   Verify by checking DMA is reset after changing it.
; ============================================================
tst_f13:
    ld de, lbl_f13
    call print_label

    ; Set DMA to a non-default address
    ld de, dma_test_buf
    ld c, 26                ; F26: Set DMA
    call BDOS

    ; Reset disk system
    ld c, 13
    call BDOS

    ; F13 should have reset DMA to 0080h.  Clear that record, search
    ; (F17 writes to the DMA) and look for the entry there.
    ld hl, 0x0080
    ld b, l
.f13_clear:
    ld (hl), 0
    inc hl
    djnz .f13_clear

    ; Search for *.* (any file) — should find at least one
    ld hl, fcb_wild
    ld de, 0x005C
    ld bc, 13
    ldir
    ld de, 0x005C
    ld c, 17                ; F17: Search First
    call BDOS
    cp 0xFF
    jr z, .f13_fail         ; No files found = something wrong

    ; The entry's name starts with a printing character.
    ld de, 0x0080
    call dir_entry
    inc hl
    ld a, (hl)
    cp '!'
    jr c, .f13_fail         ; nothing arrived at 0080h
    cp 0x7F
    jr nc, .f13_fail

    ; and A: is selected
    ld c, 25
    call BDOS
    or a
    jr nz, .f13_fail

    call reselect_home
    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f13_fail:
    call reselect_home
    jp fail_short

; ============================================================
; F14: Select Disk
;   E = drive (0=A:). Returns 0 on success, 0xFF on invalid.
;   Test: select another drive (C:, or A: when home is not A:) and see F25
;   follow, select P: (refused, F25 unchanged), then go back home.
; ============================================================
tst_f14:
    ld de, lbl_f14
    call print_label
    ld e, 0xFF              ; F45: return errors
    ld c, 45
    call BDOS

    ld a, (home)
    or a
    ld a, 0
    jr nz, .f14_other
    ld a, 2
.f14_other:
    call .f14_select
    cp 0xFF
    jr z, .f14_no_c         ; a system without a C:
    ld a, b
    cp c
    jr nz, .f14_fail
.f14_no_c:
    ld a, c
    ld (.f14_was), a
    ld a, 15                ; P:
    call .f14_select
    inc a
    jr nz, .f14_fail
    ld a, (.f14_was)
    cp c
    jr nz, .f14_fail
    ld a, (home)
    call .f14_select
    or a
    jr nz, .f14_fail
    ld a, b
    cp c
    jr nz, .f14_fail
    ld e, 0
    ld c, 45
    call BDOS

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f14_fail:
    call reselect_home
    jp fail_short           ; also restores the error mode

.f14_was: DB 0

; .f14_select: F14 to drive A.  Out: A = F14's result, B = the drive asked
; for, C = the drive F25 gives
.f14_select:
    ld e, a
    push de
    ld c, 14
    call BDOS
    push af
    ld c, 25
    call BDOS
    ld c, a
    pop af
    pop de
    ld b, e
    ret

; ============================================================
; F15: Open File
;   DE = FCB. Returns 0 on success, 0xFF if not found.
;   Test: open CPM3.SYS (should exist), open NOFILE.XXX (should fail).
; ============================================================
tst_f15:
    ld de, lbl_f15
    call print_label

    ; Reset DMA (search/open may use it)
    ld de, 0x0080
    ld c, 26
    call BDOS

    ; Set up FCB for CPM3.SYS
    call clear_test_fcb
    ld hl, fn_cpm3sys
    ld de, 0x005D           ; FCB+1 = filename
    ld bc, 11
    ldir

    ; Open CPM3.SYS
    ld de, 0x005C
    ld c, 15
    call BDOS
    cp 0xFF
    jr z, .f15_fail         ; Should have found it

    ; Now try opening a non-existent file
    call clear_test_fcb
    ld hl, fn_nofile
    ld de, 0x005D
    ld bc, 11
    ldir

    ld de, 0x005C
    ld c, 15
    call BDOS
    cp 0xFF
    jr nz, .f15_fail        ; Should NOT have found it

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f15_fail:
    jp fail_short

; ============================================================
; F16: Close File
;   Open SMOKE.TXT, then close it. Should return 0 (success).
; ============================================================
tst_f16:
    ld de, lbl_f16
    call print_label

    ; Reset DMA
    ld de, 0x0080
    ld c, 26
    call BDOS

    ; Set up FCB for SMOKE.TXT
    call clear_test_fcb
    ld hl, fn_smoke
    ld de, 0x005D
    ld bc, 11
    ldir

    ; Open
    ld de, 0x005C
    ld c, 15
    call BDOS
    cp 0xFF
    jr z, .f16_fail

    ; Close
    ld de, 0x005C
    ld c, 16
    call BDOS
    cp 0xFF
    jr z, .f16_fail

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f16_fail:
    jp fail_short

; ============================================================
; F17: Search First
;   Search for CPM3.SYS — should find it (A=0..3).
;   Search for NOFILE.XXX — should return 0xFF.
; ============================================================
tst_f17:
    ld de, lbl_f17
    call print_label

    ld de, 0x0080
    ld c, 26
    call BDOS

    ; Search for CPM3.SYS
    call clear_test_fcb
    ld hl, fn_cpm3sys
    ld de, 0x005D
    ld bc, 11
    ldir

    ld de, 0x005C
    ld c, 17
    call BDOS
    cp 0xFF
    jr z, .f17_fail         ; Should have found it

    ; A stale S2 (module byte) must not hide the file: unless EX is '?',
    ; F17 clears S2 before matching (DRI's clr$modnum).  Condor's DBMS
    ; searches with an FCB inside its code whose S2 holds 0CDh.
    ld a, 0xCD
    ld (0x005C + 14), a
    ld de, 0x005C
    ld c, 17
    call BDOS
    cp 0xFF
    jr z, .f17_fail

    ; Search for NOFILE.XXX
    call clear_test_fcb
    ld hl, fn_nofile
    ld de, 0x005D
    ld bc, 11
    ldir

    ld de, 0x005C
    ld c, 17
    call BDOS
    cp 0xFF
    jr nz, .f17_fail        ; Should NOT find it

    ; A '?' in the drive byte asks for every directory entry, whatever the
    ; name says (CP/M 3 match-all; DIR.COM scans the directory this way).
    ; "ZZZZZZZZZZZ" matches no real file, so only the '?' can make this work.
    call clear_test_fcb
    ld hl, fn_zzz
    ld de, 0x005D
    ld bc, 11
    ldir
    ld a, '?'
    ld (0x005C), a

    ld de, 0x005C
    ld c, 17
    call BDOS
    cp 0xFF
    jr z, .f17_fail         ; match-all must find something

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f17_fail:
    jp fail_short

; ============================================================
; F18: Search Next
;   Search *.* with F17, then F18 should find more files.
; ============================================================
tst_f18:
    ld de, lbl_f18
    call print_label

    ld de, 0x0080
    ld c, 26
    call BDOS

    ; Search *.* (wildcard)
    call clear_test_fcb
    ld hl, fcb_wild + 1         ; just the 11-byte name "???????????"
    ld de, 0x005D
    ld bc, 11
    ldir

    ld de, 0x005C
    ld c, 17                    ; Search First
    call BDOS
    cp 0xFF
    jr z, .f18_fail             ; No files at all?
    ld de, 0x0080               ; keep the user and name found
    call dir_entry
    ld de, dma_test_buf
    ld bc, 12
    ldir

    ; Search Next — should find another file
    ld de, 0x005C
    ld c, 18
    call BDOS
    cp 0xFF
    jr z, .f18_fail             ; Only one file on disk?
    ld de, 0x0080
    call dir_entry
    ld de, dma_test_buf
    ld b, 12
    call cmp_b
    jr z, .f18_fail             ; the same entry again

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f18_fail:
    jp fail_short

; ============================================================
; F19: Delete File
;   Create a temp file (F22), then delete it (F19), then search
;   to confirm it's gone.
; ============================================================
tst_f19:
    ld de, lbl_f19
    call print_label

    ld de, 0x0080
    ld c, 26
    call BDOS

    ; Create TEMP.$$$ via F22 (Make)
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir

    ld de, 0x005C
    ld c, 22                    ; Make File
    call BDOS
    cp 0xFF
    jr z, .f19_fail

    ; Close it
    ld de, 0x005C
    ld c, 16
    call BDOS

    ; Delete it
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir

    ld de, 0x005C
    ld c, 19                    ; Delete
    call BDOS
    cp 0xFF
    jr z, .f19_fail             ; Delete failed?

    ; Search for it — should NOT find it
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir

    ld de, 0x005C
    ld c, 17
    call BDOS
    cp 0xFF
    jr nz, .f19_fail            ; Still found = delete didn't work

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f19_fail:
    jp fail_short

; ============================================================
; F20: Read Sequential
;   Open SMOKE.TXT, read one record, check first byte = 'S'.
; ============================================================
tst_f20:
    ld de, lbl_f20
    call print_label

    ld de, 0x0080
    ld c, 26
    call BDOS

    ; Open SMOKE.TXT
    call clear_test_fcb
    ld hl, fn_smoke
    ld de, 0x005D
    ld bc, 11
    ldir

    ld de, 0x005C
    ld c, 15
    call BDOS
    cp 0xFF
    jr z, .f20_fail

    ; Read one record
    ld de, 0x0080
    ld c, 26
    call BDOS
    ld de, 0x005C
    ld c, 20
    call BDOS
    or a
    jr nz, .f20_fail            ; Read error

    ; Check first byte = 'S' (SMOKE OK)
    ld a, (0x0080)
    cp 'S'
    jr nz, .f20_fail

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f20_fail:
    jp fail_short

; ============================================================
; F21: Write Sequential
;   Create TEMP.$$$, write one record of 'W', close, reopen,
;   read back and verify, then delete.
; ============================================================
tst_f21:
    ld de, lbl_f21
    call print_label

    ld de, 0x0080
    ld c, 26
    call BDOS

    ; Create TEMP.$$$
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 22                    ; Make
    call BDOS
    cp 0xFF
    jp z, .f21_fail

    ; Fill DMA with 'W'
    ld hl, 0x0080
    ld b, 128
.f21_fill:
    ld (hl), 'W'
    inc hl
    djnz .f21_fill

    ; Write one record
    ld de, 0x0080
    ld c, 26
    call BDOS
    ld de, 0x005C
    ld c, 21                    ; Write Sequential
    call BDOS
    or a
    jr nz, .f21_fail

    ; Close
    ld de, 0x005C
    ld c, 16
    call BDOS

    ; Reopen and read back
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 15
    call BDOS
    cp 0xFF
    jr z, .f21_fail

    ; Clear DMA, read
    xor a
    ld (0x0080), a
    ld (0x00FF), a
    ld de, 0x0080
    ld c, 26
    call BDOS
    ld de, 0x005C
    ld c, 20
    call BDOS
    or a
    jr nz, .f21_fail

    ; Verify the first and last bytes = 'W'
    ld a, (0x0080)
    cp 'W'
    jr nz, .f21_fail
    ld a, (0x00FF)
    cp 'W'
    jr nz, .f21_fail

    ; Cleanup: delete TEMP.$$$
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 19
    call BDOS

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f21_fail:
    jp fail_short

; ============================================================
; F22: Make File
;   Create TEMP.$$$, verify it exists with F17, then delete.
; ============================================================
tst_f22:
    ld de, lbl_f22
    call print_label

    ld de, 0x0080
    ld c, 26
    call BDOS

    ; Delete old copy if any
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 19
    call BDOS

    ; Make
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 22
    call BDOS
    cp 0xFF
    jr z, .f22_fail

    ; Close it
    ld de, 0x005C
    ld c, 16
    call BDOS

    ; Search for it
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 17
    call BDOS
    cp 0xFF
    jr z, .f22_fail             ; Should be found

    ; Cleanup
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 19
    call BDOS

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f22_fail:
    jp fail_short

; ============================================================
; F23: Rename File
;   Create TEMP.$$$, rename to TEMP2.$$$, verify old gone
;   and new found, then delete new.
; ============================================================
tst_f23:
    ld de, lbl_f23
    call print_label

    ld de, 0x0080
    ld c, 26
    call BDOS

    ; Create TEMP.$$$
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 22
    call BDOS
    cp 0xFF
    jp z, .f23_fail

    ; Close it
    ld de, 0x005C
    ld c, 16
    call BDOS

    ; Rename: FCB bytes 1-11 = old, bytes 17-27 = new
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D               ; FCB+1 = old name
    ld bc, 11
    ldir
    ld hl, fn_temp2
    ld de, 0x005C + 17          ; FCB+17 = new name
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 23                    ; Rename
    call BDOS
    cp 0xFF
    jp z, .f23_fail

    ; Search for new name — should exist
    call clear_test_fcb
    ld hl, fn_temp2
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 17
    call BDOS
    cp 0xFF
    jp z, .f23_fail

    ; Search for old name — should be gone
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 17
    call BDOS
    cp 0xFF
    jp nz, .f23_fail            ; Old name still found = fail

    ; Cleanup: delete TEMP2.$$$
    call clear_test_fcb
    ld hl, fn_temp2
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 19
    call BDOS

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f23_fail:
    jp fail_short

; ============================================================
; F24: Return Login Vector
;   The home drive is logged in, so its bit should be set.
; ============================================================
tst_f24:
    ld de, lbl_f24
    call print_label

    ld c, 24
    call BDOS               ; HL = login vector
    ld a, l
    call print_hex_a
    ld de, msg_h
    ld c, 9
    call BDOS

    ; The home drive's bit must be set (it is logged in)
    ld c, 24
    call BDOS
    call home_mask
    and l
    jr z, .f24_fail

    ld de, msg_pass_suffix
    ld c, 9
    call BDOS
    jp print_crlf
.f24_fail:
    jp fail_suffix

; ============================================================
; F25: Return Current Disk
;   Should return the drive the program was run from.
; ============================================================
tst_f25:
    ld de, lbl_f25
    call print_label

    ld c, 25
    call BDOS               ; A = current disk (0=A:)
    push af
    call print_hex_a
    ld de, msg_h
    ld c, 9
    call BDOS
    pop af
    ld hl, home
    cp (hl)                 ; still the home drive
    jr nz, .f25_fail

    ld de, msg_pass_suffix
    ld c, 9
    call BDOS
    jp print_crlf
.f25_fail:
    jp fail_suffix

; ============================================================
; F26: Set DMA Address
;   Set DMA to a known address, do a search, verify result is there.
; ============================================================
tst_f26:
    ld de, lbl_f26
    call print_label

    ; Set DMA to dma_test_buf (safe area in our data section)
    ld de, dma_test_buf
    ld c, 26
    call BDOS

    ; Clear test buffer
    ld hl, dma_test_buf
    ld b, 128
.f26_clear:
    ld (hl), 0
    inc hl
    djnz .f26_clear

    ; Search for CPM3.SYS — result should go to dma_test_buf
    call clear_test_fcb
    ld hl, fn_cpm3sys
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 17
    call BDOS
    cp 0xFF
    jp z, .f26_fail

    ; The entry found must hold the name (attribute bits are in the type)
    ld de, dma_test_buf
    call dir_entry
    inc hl
    ld de, fn_cpm3sys
    ld b, 8
    call cmp_b
    jp nz, .f26_fail

    ; Restore DMA to default
    ld de, 0x0080
    ld c, 26
    call BDOS

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f26_fail:
    ld de, 0x0080
    ld c, 26
    call BDOS
    jp fail_short

; ============================================================
; F27: Get Allocation Vector
;   Returns HL = address of ALV. Should be non-zero.
; ============================================================
tst_f27:
    ld de, lbl_f27
    call print_label

    ld c, 27
    call BDOS               ; HL = ALV address
    ld a, h
    or l
    jp z, .f27_fail         ; Zero = not set up
    ; ALV is in system memory (bank 4), can't read from TPA.
    ; Just verify the pointer is non-zero.

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f27_fail:
    jp fail_short

; ============================================================
; F28: Write Protect Disk
;   Write-protect current disk, check RO vector, then reset
;   disk system to clear the protection.
; ============================================================
tst_f28:
    ld de, lbl_f28
    call print_label

    ; Check RO vector is 0 before
    ld c, 29
    call BDOS
    ld a, l
    or h
    jp nz, .f28_fail        ; Already read-only?

    ; Write-protect current disk
    ld c, 28
    call BDOS

    ; Check RO vector — the home drive's bit should be set
    ld c, 29
    call BDOS
    call home_mask
    and l
    jp z, .f28_fail

    ; Reset disk system to clear RO (and back to A:)
    ld c, 13
    call BDOS
    call reselect_home

    ; Verify RO vector is cleared
    ld c, 29
    call BDOS
    ld a, l
    or h
    jp nz, .f28_fail

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f28_fail:
    ; Reset disk system to restore state
    ld c, 13
    call BDOS
    call reselect_home
    jp fail_short

; ============================================================
; F29: Get Read-Only Vector
;   After F13 reset, should be 0.
; ============================================================
tst_f29:
    ld de, lbl_f29
    call print_label

    ld c, 29
    call BDOS               ; HL = RO vector
    push hl
    ld a, l
    call print_hex_a
    ld de, msg_h
    ld c, 9
    call BDOS
    pop hl
    ld a, l
    or h
    jp nz, .f29_fail        ; Should be 0 after reset

    ld de, msg_pass_suffix
    ld c, 9
    call BDOS
    jp print_crlf
.f29_fail:
    jp fail_suffix

; ============================================================
; F30: Set File Attributes
;   Create TEMP.$$$, set R/O attribute (byte 9 bit 7), verify
;   by searching and checking the attribute, then clear and delete.
; ============================================================
tst_f30:
    ld de, lbl_f30
    call print_label

    ld de, 0x0080
    ld c, 26
    call BDOS

    ; Create TEMP.$$$
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 22                    ; Make
    call BDOS
    cp 0xFF
    jp z, .f30_fail

    ; Close
    ld de, 0x005C
    ld c, 16
    call BDOS

    ; Set R/O attribute: set bit 7 of FCB byte 9 (T1)
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld a, (0x005C + 9)          ; T1 byte
    or 0x80                     ; Set R/O bit
    ld (0x005C + 9), a
    ld de, 0x005C
    ld c, 30                    ; Set File Attributes
    call BDOS
    cp 0xFF
    jp z, .f30_fail

    ; Search for TEMP.$$$ and check R/O bit in result
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 17                    ; Search First
    call BDOS
    cp 0xFF
    jp z, .f30_fail

    ; A = index (0-3). Entry at DMA + A*32, byte 9 should have bit 7 set.
    ld l, a
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl                 ; HL = A * 32
    ld de, 0x0080
    add hl, de                 ; HL = entry address
    ld de, 9
    add hl, de                 ; HL = &entry[9] (T1)
    ld a, (hl)
    bit 7, a
    jp z, .f30_fail             ; R/O bit not set = fail

    ; Cleanup: clear R/O and delete
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 30                    ; Clear attributes
    call BDOS
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 19                    ; Delete
    call BDOS

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f30_fail:
    ; Cleanup attempt
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 19
    call BDOS
    jp fail_short

; ============================================================
; F31: Get DPB Address
;   Returns HL = DPB pointer. Should be non-zero.
;   We can't read DPB from TPA (it's in system memory), but
;   we verify the pointer is reasonable.
; ============================================================
tst_f31:
    ld de, lbl_f31
    call print_label

    ld c, 31
    call BDOS               ; HL = DPB address
    ld a, h
    or l
    jp z, .f31_fail

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f31_fail:
    jp fail_short

; ============================================================
; F32: Get/Set User Code
;   E=0xFF: get current user, E=0-15: set user.
;   Test: get (should be 0), set to 5, get (should be 5),
;   restore to 0.
; ============================================================
tst_f32:
    ld de, lbl_f32
    call print_label

    ; Get current user (should be 0)
    ld e, 0xFF
    ld c, 32
    call BDOS
    or a
    jp nz, .f32_fail

    ; Set user to 5
    ld e, 5
    ld c, 32
    call BDOS

    ; Get — should be 5
    ld e, 0xFF
    ld c, 32
    call BDOS
    cp 5
    jp nz, .f32_fail

    ; Restore to 0
    ld e, 0
    ld c, 32
    call BDOS

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f32_fail:
    ld e, 0
    ld c, 32
    call BDOS
    jp fail_short

; ============================================================
; F33: Read Random
;   Open SMOKE.TXT, set R0=0 R1=0 R2=0, read random record 0,
;   check first byte = 'S'.
; ============================================================
tst_f33:
    ld de, lbl_f33
    call print_label

    ld de, 0x0080
    ld c, 26
    call BDOS

    ; Open SMOKE.TXT
    call clear_test_fcb
    ld hl, fn_smoke
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 15
    call BDOS
    cp 0xFF
    jp z, .f33_fail

    ; Set random record to 0
    xor a
    ld (0x005C + 33), a        ; R0
    ld (0x005C + 34), a        ; R1
    ld (0x005C + 35), a        ; R2

    ; Read random
    ld de, 0x0080
    ld c, 26
    call BDOS
    ld de, 0x005C
    ld c, 33
    call BDOS
    or a
    jp nz, .f33_fail

    ; Check first byte = 'S'
    ld a, (0x0080)
    cp 'S'
    jp nz, .f33_fail

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f33_fail:
    jp fail_short

; ============================================================
; F34: Write Random
;   Create TEMP.$$$, write record 3 with 'R', read back record 3,
;   verify, then delete.
; ============================================================
tst_f34:
    ld de, lbl_f34
    call print_label

    ld de, 0x0080
    ld c, 26
    call BDOS

    ; Delete old copy
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 19
    call BDOS

    ; Create
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 22
    call BDOS
    cp 0xFF
    jp z, .f34_fail

    ; Fill DMA with 'R'
    ld hl, 0x0080
    ld b, 128
.f34_fill:
    ld (hl), 'R'
    inc hl
    djnz .f34_fill

    ; Set random record to 3
    ld a, 3
    ld (0x005C + 33), a
    xor a
    ld (0x005C + 34), a
    ld (0x005C + 35), a

    ; Write random
    ld de, 0x0080
    ld c, 26
    call BDOS
    ld de, 0x005C
    ld c, 34
    call BDOS
    or a
    jp nz, .f34_fail

    ; Close
    ld de, 0x005C
    ld c, 16
    call BDOS

    ; Reopen
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 15
    call BDOS
    cp 0xFF
    jp z, .f34_fail

    ; Clear DMA, read record 3
    xor a
    ld (0x0080), a
    ld a, 3
    ld (0x005C + 33), a
    xor a
    ld (0x005C + 34), a
    ld (0x005C + 35), a
    ld de, 0x0080
    ld c, 26
    call BDOS
    ld de, 0x005C
    ld c, 33                    ; Read random
    call BDOS
    or a
    jp nz, .f34_fail

    ld a, (0x0080)
    cp 'R'
    jp nz, .f34_fail

    ; Cleanup
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 19
    call BDOS

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f34_fail:
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 19
    call BDOS
    jp fail_short

; ============================================================
; F35: Compute File Size
;   SMOKE.TXT is one record.
; ============================================================
tst_f35:
    ld de, lbl_f35
    call print_label

    ld de, 0x0080
    ld c, 26
    call BDOS

    call clear_test_fcb
    ld hl, fn_smoke
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 35                    ; Compute File Size
    call BDOS

    ld a, (0x005C + 33)         ; R0
    dec a
    ld hl, (0x005C + 34)        ; R1, R2
    or h
    or l
    jp nz, .f35_fail

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f35_fail:
    jp fail_short

; ============================================================
; ============================================================
; F59: Load Overlay
;   Create a one-record file, open it, point R0/R1 at E000h and call
;   F59; the 128 bytes must land there.
; ============================================================
tst_f59:
    ld de, lbl_f59
    call print_label
    ld a, (ours)               ; F59 needs the system's loader module and its
    or a                       ; calling convention is not the same on every
    jp z, skip_foreign         ; CP/M 3

    ; Create TEMP.$$$ and write a 128-byte pattern (128..1).
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 22                    ; Make
    call BDOS
    cp 0xFF
    jp z, .f59_fail

    ld hl, 0x0080
    ld b, 128
.f59_fill:
    ld a, b
    ld (hl), a
    inc hl
    djnz .f59_fill

    ld de, 0x0080
    ld c, 26                    ; Set DMA
    call BDOS
    ld de, 0x005C
    ld c, 21                    ; Write Sequential
    call BDOS
    or a
    jp nz, .f59_fail

    ld de, 0x005C
    ld c, 16                    ; Close
    call BDOS

    ; Reopen and load it to E000h.
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 15                    ; Open
    call BDOS
    cp 0xFF
    jp z, .f59_fail

    ld hl, 0xE000               ; an earlier run may have left the pattern
    ld b, 128
.f59_clear:
    ld (hl), 0
    inc hl
    djnz .f59_clear

    xor a
    ld (0x005C + 33), a          ; R0 = E000h (load address low)
    ld a, 0xE0
    ld (0x005C + 34), a          ; R1 = load address high
    ld de, 0x005C
    ld c, 59                    ; Load Overlay
    call BDOS
    or a
    jp nz, .f59_fail

    ; Verify all 128 bytes.
    ld hl, 0xE000
    ld b, 128
.f59_check:
    ld a, b
    cp (hl)
    jp nz, .f59_fail
    inc hl
    djnz .f59_check

    ; Cleanup.
    call clear_test_fcb
    ld hl, fn_temp
    ld de, 0x005D
    ld bc, 11
    ldir
    ld de, 0x005C
    ld c, 19                    ; Delete
    call BDOS

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f59_fail:
    jp fail_short

; ============================================================
; F111: Print Block
;   CB = text address + length; the block must appear on the console.
; ============================================================
tst_f111:
    ld de, lbl_f111
    call print_label

    ld de, f111_cb
    ld c, 111                   ; Print Block
    call BDOS

    jp print_crlf

; ============================================================
; F104/F105: Set/Get Date and Time
;   Round-trip: load DAT buffer with known values, call F104,
;   then F105 into a separate buffer, compare all 4 fields.  F104 clears
;   the seconds, which F105 returns in A (and here the day in HL).
; ============================================================
tst_f104:
    ld de, lbl_f104
    call print_label

    ; Input: days=0x1234 (Fri 1990-10-05), hour=0x14 (BCD), min=0x37 (BCD)
    ld hl, dat_in
    ld (hl), 0x34          ; days_lo
    inc hl
    ld (hl), 0x12          ; days_hi
    inc hl
    ld (hl), 0x14          ; BCD hour
    inc hl
    ld (hl), 0x37          ; BCD min

    ld de, dat_in
    ld c, 104              ; F104 Set Date/Time
    call BDOS

    ; Zero the output buffer first so stale bytes can't fake a pass
    ld hl, dat_out
    ld b, 5
.f104_zero:
    ld (hl), 0
    inc hl
    djnz .f104_zero

    ld de, 0x0080
    ld c, 26               ; F26 Set DMA away from the DAT: F105 must use DE
    call BDOS

    ld de, dat_out         ; F105 takes the buffer in DE
    ld c, 105              ; F105 Get Date/Time
    call BDOS
    cp 0x05
    jp nc, .f104_fail      ; the clock has only just been set
    ld a, (ours)
    or a
    jr z, .f104_dat
    ld de, 0x1234
    sbc hl, de
    jp nz, .f104_fail
.f104_dat:

    ld a, (dat_out)
    cp 0x34
    jp nz, .f104_fail
    ld a, (dat_out+1)
    cp 0x12
    jp nz, .f104_fail
    ld a, (dat_out+2)
    cp 0x14
    jp nz, .f104_fail
    ld a, (dat_out+3)
    cp 0x37
    jp nz, .f104_fail

    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.f104_fail:
    jp fail_short

; ============================================================
; Helpers
; ============================================================

; clear_test_fcb: zero 36 bytes at 005Ch
clear_test_fcb:
    ld hl, 0x005C
    ld b, 36
.clr:
    ld (hl), 0
    inc hl
    djnz .clr
    ret

; print_label: print DE string ($ terminated) — label with colon
print_label:
    ld c, 9
    call BDOS
    ret

; print_crlf: print CR LF
print_crlf:
    ld de, crlf
    ld c, 9
    call BDOS
    ret

; print_hex_a: print A as 2 uppercase hex digits
print_hex_a:
    push af
    ; High nibble
    rra
    rra
    rra
    rra
    and 0Fh
    call .nibble
    pop af
    ; Low nibble
    and 0Fh
    ; fall through
.nibble:
    cp 10
    jr c, .is_digit
    add a, 'A' - 10
    jr .out
.is_digit:
    add a, '0'
.out:
    ld e, a
    ld c, 2
    jp BDOS

; ============================================================
; F37: Reset Drive
;   DE = drive vector (bit 0 = A:).  A = 0, and the current drive survives.
; ============================================================
tst_f37:
    ld de, lbl_f37
    call print_label
    call home_mask
    ld e, a
    ld d, 0                    ; reset the home drive
    ld c, 37
    call BDOS
    ; F37 has no defined A result; its effect is that the drive is logged out.
    ld c, 24                   ; F24: login vector
    call BDOS
    call home_mask
    and l
    jr nz, .fail
    ld c, 31                   ; F31: select the current drive, logging it in
    call BDOS
    ld c, 24
    call BDOS
    call home_mask
    and l
    jr z, .fail
    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.fail:
    jp fail_short

; ============================================================
; F98: Clean Up Disc
;   A = 0; our buffers are per-call, so there is nothing to purge.
; ============================================================
tst_f98:
    ld de, lbl_f98
    call print_label
    ld c, 98
    call BDOS
    or a
    jr nz, .fail
    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.fail:
    jp fail_short

; ============================================================
; F107: Get Serial Number
;   DE = 6-byte TPA buffer; A = 0 and the buffer gets "OPNCP3".
; ============================================================
tst_f107:
    ld de, lbl_f107
    call print_label
    ld de, f107_buf
    ld c, 107
    call BDOS
    or a
    jr nz, .fail
    ld a, (ours)               ; the serial number is each system's own
    or a                       ; ("OPNCP3" here): elsewhere it only has to answer
    jr z, .f107_ok
    ld hl, f107_buf
    ld de, serial_expect
    ld b, 6
.cmp:
    ld a, (de)
    cp (hl)
    jr nz, .fail
    inc hl
    inc de
    djnz .cmp
.f107_ok:
    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.fail:
    jp fail_short

; ============================================================
; F152: Parse Filename
;   A drive, lower case, a type and a password; '*' with '=' straight after
;   (HL = the delimiter); a bad drive and a name too long (HL = 0FFFFh).
;   The checks hold for any CP/M 3: bytes 24, 25 and 27-35 are not checked.
; ============================================================
tst_f152:
    ld de, lbl_f152
    call print_label
    ld hl, p152_s1
    call do_f152
    ld a, h
    or l
    jr nz, .fail                ; NUL straight after: HL = 0
    ld hl, p152_fcb
    ld de, p152_e1
    ld b, 24
    call cmp_b
    jr nz, .fail
    ld a, (p152_fcb + 26)
    cp 2                        ; password length
    jr nz, .fail
    ld hl, p152_s2
    call do_f152
    ld de, p152_s2 + 3
    or a
    sbc hl, de
    jr nz, .fail                ; HL = the '='
    ld hl, p152_fcb
    ld de, p152_e2
    ld b, 12
    call cmp_b
    jr nz, .fail
    ld hl, p152_s3
    call do_f152
    inc hl
    ld a, h
    or l
    jr nz, .fail                ; Q: is no drive
    ld hl, p152_s4
    call do_f152
    inc hl
    ld a, h
    or l
    jr nz, .fail                ; nine-character name
    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.fail:
    jp fail_short

; do_f152: parse the string at HL into p152_fcb. Out: HL = F152's result
do_f152:
    ld (p152_pfcb), hl
    ld de, p152_pfcb
    ld c, 152
    jp BDOS

; cmp_b: Z if the B bytes at HL equal those at DE
cmp_b:
    ld a, (de)
    cp (hl)
    ret nz
    inc hl
    inc de
    djnz cmp_b
    ret

p152_pfcb: DW 0, p152_fcb
p152_fcb:  DS 36, 0E5h
p152_s1:   DB "  b:foo.Txt;pw", 0
p152_e1:   DB 2, "FOO     TXT", 0, 0, 0, 0, "PW      "
p152_s2:   DB "*.C=X", 0Dh
p152_e2:   DB 0, "????????C  "
p152_s3:   DB "Q:X", 0
p152_s4:   DB "ABCDEFGHI", 0

; ============================================================
; F112: Print Block to Printer
;   No printer is fitted, so a valid control block is discarded and A = 0.
; ============================================================
tst_f112:
    ld de, lbl_f112
    call print_label
    ld a, 15                ; LISTST
    call device_ready
    jp z, skip_device
    ld de, f112_cb
    ld c, 112
    call BDOS
    or a
    jr nz, .fail
    ld de, msg_pass_short
    ld c, 9
    call BDOS
    jp print_crlf
.fail:
    jp fail_short

; ============================================================
; Strings
; ============================================================

msg_header:
    DB 0Dh, 0Ah
    DB "BDOS Tester", 0Dh, 0Ah
    DB "--------------------", 0Dh, 0Ah
    DB '$'

lbl_f01:    DB "F01 C_READ   : $"
lbl_f02:    DB "F02 C_WRITE  : [$"
lbl_f03:    DB "F03 A_READ   : $"
lbl_f04:    DB "F04 A_WRITE  : $"
lbl_f05:    DB "F05 L_WRITE  : $"
lbl_f06:    DB "F06 D_IO/R   : $"
lbl_f07:    DB "F07 AUX_IST  : $"
lbl_f08:    DB "F08 AUX_OST  : $"
lbl_f09:    DB "F09 C_WSTR   : [$"
lbl_f10:    DB "F10 C_RSTR   : $"
lbl_f11:    DB "F11 C_STAT   : $"
lbl_f12:    DB "F12 VERSION  : $"
lbl_f13:    DB "F13 RESET    : $"
lbl_f14:    DB "F14 SELDSK   : $"
lbl_f15:    DB "F15 OPEN     : $"
lbl_f16:    DB "F16 CLOSE    : $"
lbl_f17:    DB "F17 SEARCH1  : $"
lbl_f18:    DB "F18 SEARCHN  : $"
lbl_f19:    DB "F19 DELETE   : $"
lbl_f20:    DB "F20 READ     : $"
lbl_f21:    DB "F21 WRITE    : $"
lbl_f22:    DB "F22 MAKE     : $"
lbl_f23:    DB "F23 RENAME   : $"
lbl_f24:    DB "F24 LOGINV   : $"
lbl_f25:    DB "F25 CURDSK   : $"
lbl_f26:    DB "F26 SETDMA   : $"
lbl_f27:    DB "F27 GETALLOC : $"
lbl_f28:    DB "F28 WRTPROT  : $"
lbl_f29:    DB "F29 GETROVEC : $"
lbl_f30:    DB "F30 SETATTR  : $"
lbl_f31:    DB "F31 GETDPB   : $"
lbl_f32:    DB "F32 USRCOD   : $"
lbl_f33:    DB "F33 RDRAND   : $"
lbl_f34:    DB "F34 WRRAND   : $"
lbl_f35:    DB "F35 FILSIZ   : $"
lbl_f59:    DB "F59 LOADOVL  : $"
lbl_f111:   DB "F111 PRTBLK  : [$"
f111_cb:    DW f111_text
            DW 6
f111_text:  DB "F111OK"
lbl_f104:   DB "F104 SETDATE: $"

f09_test_str:   DB "TEST$"

msg_visual_ok:  DB "] visual OK$"
msg_h:          DB "h$"
msg_fd_wait: db "FDh wait: press K ", '$'
msg_fd_ok:   db "OK (blocked)", '$'
msg_fd_bad:  db "FAIL (did not block)", '$'
msg_h_ret:      DB "h (ret)$"
msg_pass_suffix:DB " OK (round-trip)$"
msg_fail_suffix:DB " FAIL (no round-trip)$"
msg_pass_short:    DB "PASS$"
msg_fail_short:    DB "FAIL$"
msg_skip_no_input: DB "SKIP (no char ready)$"
msg_skip_blocks:   DB "SKIP (blocks)$"
msg_skip_device:   DB "SKIP (device not ready)$"
msg_skip_foreign:  DB "SKIP (this system only)$"

fn_cpm3sys: DB "CPM3    SYS"
fn_zzz:     DB "ZZZZZZZZZZZ"
fn_smoke: DB "SMOKE   TXT"
fn_nofile:  DB "NOFILE  XXX"
fn_temp:    DB "TEMP    $$$"
fn_temp2:   DB "TEMP2   $$$"
fcb_wild:   DB 0, "???????????", 0

dma_test_buf: DS 128           ; Safe DMA target for F26 test
dat_saved:    DS 4             ; the clock before the F104 test
dat_in:       DS 4             ; 4-byte DAT input to F104
dat_out:      DS 5             ; 5-byte DAT output from F105 (includes sec)

msg_failures: DB 0Dh, 0Ah, "Failures: $"
msg_done:
    DB 0Dh, 0Ah
    DB "--------------------", 0Dh, 0Ah
    DB "Done.", 0Dh, 0Ah
    DB '$'

crlf:   DB 0Dh, 0Ah, '$'

lbl_f37:    DB "F37 RESETDRV : $"
lbl_f98:    DB "F98 CLEANUP  : $"
lbl_f107:   DB "F107 SERIAL  : $"
lbl_f152:   DB "F152 PARSE   : $"
lbl_f112:   DB "F112 PRTBLK  : $"
f107_buf:   DS 6
serial_expect: DB "OPNCP3"
f112_cb:    DW f112_text
            DW 6
f112_text:  DB "PRNTOK"
