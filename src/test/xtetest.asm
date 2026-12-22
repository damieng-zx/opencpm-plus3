; XTE-TEST.COM — XBIOS Terminal Emulator function tester
;
; Tests XBIOS TE functions via USERF (BIOS function 30).
;
; Runs on this system and on Locomotive's CP/M Plus.  The tests act on the
; drive it is run from (A: or B:), so use a scratch disc: they format, write
; and rewrite tracks.  Checks of our own limits and extensions (a bank other
; than 1, bad-spec rejection, the key-token queue as a retrievable queue, the
; expansion-string limit, CD_INFO, our device names) run only here and show
; SKIP elsewhere, and the ones that need a held or injected key SKIP too.
;
; Test 10 formats tracks 38 and 39.  It runs only when "FMT!" is at DC00h,
; which the emulator runner puts there; the program clears it at once.
;
; The number of failures is printed at the end.
;
; Build: sjasmplus --raw=build/xtetest.com src/test/xtetest.asm

    ORG 0100h

BDOS        EQU 0005h

; The drive under test is the one the program was run from, never a fixed
; unit 0: the disc calls below format and rewrite tracks, and with the system
; disc in A: and this disc in B: a hard-coded 0 would hit the system disc.
; LD_BC_UNIT loads B with `hi` and C with that drive's unit (0 = A:, 1 = B:).
    MACRO LD_BC_UNIT hi
    ld a, (unit)
    ld c, a
    ld b, hi
    ENDM

; XBIOS extended jumpblock entries (bank 0, per the +3 CP/M Plus manual).
; USERF takes the entry address inline; our dispatcher uses its low byte.
XB_UNKNOWN      EQU 0xB6        ; no such entry
TE_ASK          EQU 0x00BF
TE_RESET        EQU 0x00C2
TE_STL_ASK      EQU 0x00C5
TE_STL_ON_OFF   EQU 0x00C8
TE_SET_INK      EQU 0x00CB
TE_SET_BORDER   EQU 0x00CE
TE_SET_SPEED    EQU 0x00D1
SCR_RUN_ROUTINE EQU 0x00E9

; Phase-1 XBIOS disc entries
DD_INIT         EQU 0x0080
DD_SETUP        EQU 0x0083
DD_SEL_FORMAT   EQU 0x0095
DD_READ_ID      EQU 0x009B
DD_L_ON_MOTOR   EQU 0x00A4
DD_L_T_OFF_MOTOR EQU 0x00A7
DD_OFF_MOTOR    EQU 0x00AA
DD_L_SEEK       EQU 0x00B3
DD_READ_SECTOR  EQU 0x0086
DD_WRITE        EQU 0x0089
DD_CHECK_SECTOR EQU 0x008C
DD_FORMAT       EQU 0x008F
DD_LOGIN        EQU 0x0092
DD_L_DPB        EQU 0x009E
DD_L_XDPB       EQU 0x00A1
DD_L_READ       EQU 0x00AD
DD_L_WRITE      EQU 0x00B0
KM_SET_EXPAND   EQU 0x00D4
KM_SET_KEY      EQU 0x00D7
KM_KT_GET       EQU 0x00DA
KM_KT_PUT       EQU 0x00DD
KM_SET_SPEED    EQU 0x00E0
CD_VERSION      EQU 0x00E3
CD_INFO         EQU 0x00E6
DD_DRIVE_STATUS EQU 0x0098

FILLER          EQU 0xA7       ; test 10's format filler
WIPE            EQU 0xE6       ; what a read buffer holds before the read
ST1_ERRORS      EQU 0x37       ; DE, OR, ND, NW, MA (EN is normal)

; ============================================================
; Entry
; ============================================================
start:
    ; The tests keep fonts and sectors up to EFFFh.
    ld a, (0x0007)
    cp 0xF1
    ld de, msg_memory
    jr c, .refuse

    ; The drive under test: the current drive, which must be A: or B: (the
    ; only units the XBIOS disc calls address).
    ld c, 25                    ; F25: return the current disc
    call BDOS
    cp 2
    jr c, .unit_ok
    ld de, msg_unit
.refuse:
    ld c, 9
    call BDOS
    rst 0
.unit_ok:
    ld (unit), a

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

    ; Compute USERF address from page zero
    ld hl, (0x0001)
    dec hl
    dec hl
    dec hl                      ; HL = BIOS base (bios_visible)
    ld de, 90
    add hl, de                  ; HL = USERF entry
    ld (userf_trampoline + 1), hl  ; Patch CALL in trampoline

    ; With one drive, B: is a second disc in unit 0.
    ld hl, CD_INFO
    ld (userf_dw), hl
    call userf_trampoline
    or a
    jr nz, .two_drives
    ld (unit), a
.two_drives:
    call patch_pb_units

    ; The screen tests need the whole text on the screen at once.
    ld hl, TE_ASK
    ld (userf_dw), hl
    call userf_trampoline
    ld a, e
    cp 79
    ld de, msg_80
    jp z, .refuse

    ; What the tests change and xt_cleanup puts back.
    ld hl, TE_STL_ASK
    ld (userf_dw), hl
    call userf_trampoline
    ld (stl_was), a
    ld c, 109                   ; F109: console mode (TE_RESET clears part)
    ld de, 0xFFFF
    call BDOS
    ld (conmode_was), hl
    xor a
    ld (0xD100), a              ; test 7's flag

    ; === Test 0: TE_RESET (run first — clears screen) ===
    ld hl, TE_RESET
    ld (userf_dw), hl
    call userf_trampoline

    ; --- Banner (after reset so it's visible) ---
    ld de, msg_header
    ld c, 9
    call BDOS

    ; === Test 1: TE_SET_BORDER (red) ===
    ld de, msg_t1
    ld c, 9
    call BDOS

    ld hl, TE_SET_BORDER
    ld (userf_dw), hl
    ld b, 0x0C                  ; Red: GG=00 RR=11 BB=00
    call userf_trampoline

    ld de, msg_ok
    ld c, 9
    call BDOS

    ; === Test 2: TE_ASK ===
    ; The verdicts of tests 2-4 go into early_results: test 6 clears the
    ; screen, so they are printed after it.
    ld de, msg_t2
    ld c, 9
    call BDOS

    ld hl, TE_ASK
    ld (userf_dw), hl
    call userf_trampoline
    ; B=top, C=left, D=height-1, E=width-1, H=row, L=col
    ld (res_cursor), hl
    ld a, e
    inc a
    ld (res_w), a
    ld a, d
    inc a
    ld (res_h), a
    push bc
    call print_ask
    pop bc

    ld a, b                     ; the whole screen
    or c
    jr nz, .t2_bad
    ld a, (stl_was)             ; 24 rows, or 23 with the status line on
    or a
    ld b, 24
    jr z, .t2_height
    dec b
.t2_height:
    ld a, (res_h)
    cp b
    jr nz, .t2_bad
    ld a, (res_w)
    cp 32
    jr z, .t2_width
    cp 51
    jr z, .t2_width
    cp 64
    jr nz, .t2_bad
.t2_width:
    ; Two lines and "2.TE_ASK:" were printed since the reset homed the cursor.
    ld hl, (res_cursor)
    ld de, 0x0209
    or a
    sbc hl, de
    jr nz, .t2_bad
    ld a, 1
    ld (r_ask), a
.t2_bad:

    ; === Test 3: TE_SET_INK (yellow ink on black paper) ===
    ld de, msg_t3
    ld c, 9
    call BDOS

    ; Set paper to black
    ld hl, TE_SET_INK
    ld (userf_dw), hl
    ld a, 0                     ; paper
    ld b, 0x00                  ; black
    ld c, 0x00
    call userf_trampoline

    ; Set ink to yellow
    ld hl, TE_SET_INK
    ld (userf_dw), hl
    ld a, 1                     ; ink
    ld b, 0x3C                  ; yellow: GG=11 RR=11 BB=00
    ld c, 0x3C
    call userf_trampoline

    ld de, msg_yellow
    ld c, 9
    call BDOS
    ld b, 0x06                  ; yellow on black: bright needs both inks high
    call check_attr
    ld (r_ink), a

    ; --- Test 3b: both inks to a different flash colour ---
    ; Black paper with a yellow flash value, then yellow ink with a black
    ; flash value.  Both cells must carry the FLASH attribute (0x86).
    ld hl, TE_SET_INK
    ld (userf_dw), hl
    ld a, 0                     ; paper
    ld b, 0x00                  ; black
    ld c, 0x3C                  ; different => flashing
    call userf_trampoline

    ld hl, TE_SET_INK
    ld (userf_dw), hl
    ld a, 1                     ; ink
    ld b, 0x3C                  ; yellow
    ld c, 0x00                  ; different => flashing
    call userf_trampoline

    ld de, msg_flash
    ld c, 9
    call BDOS
    ld b, 0x86
    call check_attr
    ld (r_flash), a

    ; === Test 4: TE_STL_ASK / TE_STL_ON_OFF ===
    ld de, msg_t4
    ld c, 9
    call BDOS

    ; Disable first, so the test is independent of the current state.
    xor a
    ld hl, TE_STL_ON_OFF
    ld (userf_dw), hl
    call userf_trampoline
    or a
    jr nz, .stl_bad

    ; Enable: A = FFh, Z clear.
    ld a, 0xFF
    ld hl, TE_STL_ON_OFF
    ld (userf_dw), hl
    call userf_trampoline
    push af
    pop bc                      ; B = A, C = F
    ld a, b
    cp 0xFF
    jr nz, .stl_bad
    bit 6, c                    ; Z must be clear when enabled
    jr nz, .stl_bad

    ; TE_ASK now reports one row less: D = height - 1 = 22.
    ld hl, TE_ASK
    ld (userf_dw), hl
    call userf_trampoline
    ld a, d
    cp 22
    jr nz, .stl_bad

    ; ASK agrees: A = FFh, Z clear.
    ld hl, TE_STL_ASK
    ld (userf_dw), hl
    call userf_trampoline
    push af
    pop bc
    ld a, b
    cp 0xFF
    jr nz, .stl_bad
    bit 6, c
    jr nz, .stl_bad

    ; Disable again: A = 0, Z set.
    xor a
    ld hl, TE_STL_ON_OFF
    ld (userf_dw), hl
    call userf_trampoline
    or a
    jr nz, .stl_bad

    ; TE_ASK is back to 24 text rows: D = 23.
    ld hl, TE_ASK
    ld (userf_dw), hl
    call userf_trampoline
    ld a, d
    cp 23
    jr nz, .stl_bad

    ; ASK: A = 0, Z set.
    ld hl, TE_STL_ASK
    ld (userf_dw), hl
    call userf_trampoline
    push af
    pop bc
    ld a, b
    or a
    jr nz, .stl_bad
    bit 6, c
    jr z, .stl_bad
    ld a, 1
    ld (r_stl), a
.stl_bad:
    ld a, (stl_was)             ; as it was found
    ld hl, TE_STL_ON_OFF
    ld (userf_dw), hl
    call userf_trampoline

    ; === Test 5: Restore border (blue) ===
    ld de, msg_t5
    ld c, 9
    call BDOS

    ld hl, TE_SET_BORDER
    ld (userf_dw), hl
    ld b, 0x01                  ; Blue: GG=00 RR=00 BB=01
    call userf_trampoline

    ld de, msg_ok
    ld c, 9
    call BDOS

    ; === Test 5b: TE_SET_SPEED (accepted and ignored on +3) ===
    ld de, msg_t5b
    ld c, 9
    call BDOS

    ld hl, TE_SET_SPEED
    ld (userf_dw), hl
    ld hl, 0x0A0A               ; H = main delay, L = alternate delay
    call userf_trampoline

    ld de, msg_ok
    ld c, 9
    call BDOS

    ; === Test 6: TE_RESET (restore defaults after colour changes) ===
    ld hl, TE_RESET
    ld (userf_dw), hl
    call userf_trampoline

    ld hl, TE_ASK               ; it homes the cursor
    ld (userf_dw), hl
    call userf_trampoline
    ld a, h
    or l
    push af
    ld de, msg_t6
    ld c, 9
    call BDOS
    ld b, 0x0F                  ; white on blue, white not bright
    ld a, (ours)
    or a
    call nz, reset_attr
    pop bc                      ; B = 0 if the cursor was home
    or b
    ld de, msg_ok
    jr z, .t6_print
    ld de, msg_fail
.t6_print:
    call verdict

    ; Now the results of tests 2-4.
    ld hl, early_results
.early:
    ld a, (hl)
    inc hl
    ld e, (hl)
    inc hl
    ld d, (hl)
    inc hl
    push hl
    push af
    ld a, d
    or e
    jr z, .early_done
    ld c, 9
    call BDOS
    pop af
    or a
    ld de, msg_fail
    jr z, .early_print
    dec a
    ld de, msg_ok
    jr z, .early_print
    ld de, msg_skip
.early_print:
    call verdict
    pop hl
    jr .early
.early_done:
    pop af
    pop hl

    ; === Test 7: SCR_RUN_ROUTINE ===
    ; Copy the test routine into common memory (C000-F5FF), then run it
    ; with the screen paged in.  The routine checks DE/HL/IX/IY pass-through
    ; and writes 5Ah to the bottom-right attribute cell (bank 5, 5AFFh).
    ld de, msg_t7
    ld c, 9
    call BDOS

    ld hl, srr_code
    ld de, 0xD000
    ld bc, srr_code_end - srr_code
    ldir

    ld hl, SCR_RUN_ROUTINE
    ld (userf_dw), hl
    ld bc, 0xD000
    ld de, 0x1111
    ld hl, 0x2222
    ld ix, 0x3333
    ld iy, 0x4444
    call userf_trampoline

    ; DE = 1234h, HL = 5678h, IX = 9ABCh, IY = DEF0h
    ld a, d
    cp 0x12
    jr nz, .t7_fail
    ld a, e
    cp 0x34
    jr nz, .t7_fail
    ld a, h
    cp 0x56
    jr nz, .t7_fail
    ld a, l
    cp 0x78
    jr nz, .t7_fail
    push ix
    pop bc
    ld a, b
    cp 0x9A
    jr nz, .t7_fail
    ld a, c
    cp 0xBC
    jr nz, .t7_fail
    push iy
    pop bc
    ld a, b
    cp 0xDE
    jr nz, .t7_fail
    ld a, c
    cp 0xF0
    jr nz, .t7_fail
    ld a, (0xD100)              ; routine's input pass-through flag
    cp 1
    jr nz, .t7_fail
    ld a, (ours)
    or a
    jr z, .t7_ok
    call test_font_callbacks
    jr nz, .t7_fail
    ; A routine in the TPA would vanish with the bank switch: not run.
    ld a, 2
    ld (0xD100), a
    ld bc, srr_code
    ld de, 0x1111
    ld hl, 0x2222
    ld ix, 0x3333
    ld iy, 0x4444
    call userf_trampoline
    ld hl, 0xD100
    ld a, (hl)
    ld (hl), 1                  ; for the smoke runner: the first call ran
    cp 2
    jr nz, .t7_fail
.t7_ok:
    ld de, msg_ok
    jr .t7_print
.t7_fail:
    ld de, msg_fail
.t7_print:
    call verdict

    ; === Test 8: phase-1 XBIOS disc calls ===
    ld de, msg_t8
    ld c, 9
    call BDOS

    xor a
    ld (t8_ok), a

    ; DD_INIT
    ld hl, DD_INIT
    ld (userf_dw), hl
    call userf_trampoline

    ; DD_SEL_FORMAT: format 0 (+3/PCW SS), XDPB at D200h
    ld hl, DD_SEL_FORMAT
    ld (userf_dw), hl
    xor a
    ld ix, 0xD200
    call userf_trampoline
    jp nc, .t8_done

    ; SPT=36, BSH=3, BLM=7 at D200h..D203h
    ld a, (0xD200)
    cp 36
    jp nz, .t8_done
    ld a, (0xD201)
    or a
    jp nz, .t8_done
    ld a, (0xD202)
    cp 3
    jp nz, .t8_done
    ld a, (0xD203)
    cp 7
    jp nz, .t8_done

    ; DD_L_ON_MOTOR must preserve AF/BC/DE/HL
    ld hl, DD_L_ON_MOTOR
    call regs_kept
    jp nz, .t8_done

    ; DD_L_SEEK: out to track 5 and back, asking the disc each time
    ld d, 5
    call seek_and_ask
    jp nz, .t8_done
    ld d, 0
    call seek_and_ask
    jp nz, .t8_done

    ; DD_READ_ID: unit 0, logical track 0
    ld hl, DD_READ_ID
    ld (userf_dw), hl
    LD_BC_UNIT 0
    ld d, 0
    ld ix, 0xD200
    call userf_trampoline
    jp nc, .t8_done
    cp 1                        ; READ ID returns the first sector found
    jp c, .t8_done
    cp 10                       ; +3 sectors are numbered 1-9
    jp nc, .t8_done
    ld a, (hl)                  ; result count
    cp 7
    jp nz, .t8_done
    ld de, 6
    add hl, de
    ld a, (hl)                  ; R
    cp 1
    jp c, .t8_done
    cp 10
    jp nc, .t8_done

    ; DD_L_T_OFF_MOTOR must preserve AF/BC/DE/HL
    ld hl, DD_L_T_OFF_MOTOR
    call regs_kept
    jp nz, .t8_done

    ld a, 1
    ld (t8_ok), a

.t8_done:
    ; Always stop the motor, even after a failure.
    ld hl, DD_L_T_OFF_MOTOR
    ld (userf_dw), hl
    call userf_trampoline
    ld hl, DD_OFF_MOTOR
    ld (userf_dw), hl
    call userf_trampoline

    ld a, (t8_ok)
    or a
    ld de, msg_fail
    jr z, .t8_print
    ld de, msg_ok
.t8_print:
    call verdict

    ; === Test 9: phase-2 disc calls ===
    ld de, msg_t9
    ld c, 9
    call BDOS

    xor a
    ld (t9_ok), a

    ; DD_LOGIN: unit 0, XDPB at D200h
    ld hl, DD_LOGIN
    ld (userf_dw), hl
    LD_BC_UNIT 0
    ld ix, 0xD200
    call userf_trampoline
    jp nc, .t9_fail_restore
    ; A = disc type.  Both layouts this system builds must log in:
    ;   0 = +3 180K SS (8-bit blocks, 64 directory entries)
    ;   3 = 720K PCW DS/DD (16-bit blocks, 128 directory entries)
    ; The ALV (DE) and hash (HL) sizes must agree with the DSM/DRM that
    ; DD_LOGIN copied into the XDPB, so derive them here rather than
    ; hardcoding one layout's numbers.
    cp 3
    jr z, .t9_type3
    cp 0
    jp nz, .t9_fail_restore
    ld a, (0xD207)              ; DRM = 63
    cp 63
    jp nz, .t9_fail_restore
    ld a, (0xD208)
    or a
    jp nz, .t9_fail_restore
    jr .t9_derived

.t9_type3:
    ld a, (0xD207)              ; DRM = 127
    cp 127
    jp nz, .t9_fail_restore
    ld a, (0xD208)
    or a
    jp nz, .t9_fail_restore

.t9_derived:
    ; DD_LOGIN returns DE = floor(DSM / 4) + 2 and HL = 4 * (DRM + 1),
    ; computed from the XDPB it just filled in.  Recompute both here from
    ; the same XDPB and compare, so the check is layout-independent.
    ld (0xD240), de             ; save the BIOS's DE
    ld (0xD242), hl             ; save the BIOS's HL
    ld a, (0xD205)
    ld l, a
    ld a, (0xD206)
    ld h, a                     ; HL = DSM
    srl h
    rr l
    srl h
    rr l                        ; HL = floor(DSM / 4)
    inc hl
    inc hl                      ; + 2
    ld a, (0xD241)
    or a
    jp nz, .t9_fail_restore
    ld a, (0xD240)
    cp l
    jp nz, .t9_fail_restore
    ld a, h
    or a
    jp nz, .t9_fail_restore

    ld a, (0xD207)
    ld l, a
    ld a, (0xD208)
    ld h, a                     ; HL = DRM
    inc hl
    add hl, hl
    add hl, hl                  ; HL = 4 * (DRM + 1)
    ld a, (0xD243)
    cp h
    jp nz, .t9_fail_restore
    ld a, (0xD242)
    cp l
    jp nz, .t9_fail_restore
.t9_spec:
    ; DD_READ_SECTOR: logical track 0, sector 0 into D300h
    call wipe_d300
    ld hl, DD_READ_SECTOR
    ld (userf_dw), hl
    LD_BC_UNIT 1
    ld de, 0
    ld hl, 0xD300
    ld ix, 0xD200
    call userf_trampoline
    jp nc, .t9_fail_restore

    ; The boot sector must carry the AMSDOS disc spec for the layout.
    call check_boot_spec
    jp nz, .t9_fail_restore

    ; DD_WRITE: write the same sector back unchanged
    ld hl, DD_WRITE
    ld (userf_dw), hl
    LD_BC_UNIT 1
    ld de, 0
    ld hl, 0xD300
    ld ix, 0xD200
    call userf_trampoline
    jp nc, .t9_fail_restore

    ; DD_CHECK_SECTOR: equal buffer
    ld hl, DD_CHECK_SECTOR
    ld (userf_dw), hl
    LD_BC_UNIT 1
    ld de, 0
    ld hl, 0xD300
    ld ix, 0xD200
    call userf_trampoline
    jp nc, .t9_fail_restore
    jp nz, .t9_fail_restore

    ; DD_CHECK_SECTOR: one byte different
    ld a, 1
    ld (0xD300), a
    ld hl, DD_CHECK_SECTOR
    ld (userf_dw), hl
    LD_BC_UNIT 1
    ld de, 0
    ld hl, 0xD300
    ld ix, 0xD200
    call userf_trampoline
    jp nc, .t9_fail_restore
    jp z, .t9_fail_restore
    xor a
    ld (0xD300), a

    ; Change the last sector of track 0, which no boot code uses, and put it
    ; back.  Sector 1 is read in between, and must not look like sector 0.
    ld hl, DD_READ_SECTOR
    ld de, 8
    call sector_d300
    jp nc, .t9_fail_restore
    ld hl, 0xD300
    ld de, 0xE000
    ld bc, 512
    ldir
    call invert_d300
    ld hl, DD_WRITE
    ld de, 8
    call sector_d300
    jp nc, .t9_restore
    ld hl, DD_READ_SECTOR
    ld de, 1
    call sector_d300
    jp nc, .t9_restore
    call check_boot_spec
    jp z, .t9_restore
    ld hl, DD_READ_SECTOR
    ld de, 8
    call sector_d300
    jp nc, .t9_restore
    call invert_d300            ; what was there again, if the write worked
    call same_e000
    jp nz, .t9_restore
    call .t9_put_back
    jp nz, .t9_fail_restore

    ; DD_FORMAT: an unsupported bank must fail without formatting.  Only our
    ; XBIOS refuses bank 0; Locomotive's accepts it and would format track 0
    ; from the junk at D400h, so this must not run there.
    ld a, (ours)
    or a
    jr z, .t9_bank_ok
    ld hl, DD_FORMAT
    ld (userf_dw), hl
    LD_BC_UNIT 0
    ld de, 0
    ld hl, 0xD400
    ld ix, 0xD200
    call userf_trampoline
    jp c, .t9_fail_restore
    cp 9
    jp nz, .t9_fail_restore
.t9_bank_ok:

    ld a, 1
    ld (t9_ok), a
    jr .t9_done

.t9_put_back:                   ; E000h to sector 8; Z = it is there
    ld hl, 0xE000
    ld de, 0xD300
    ld bc, 512
    ldir
    ld hl, DD_WRITE
    ld de, 8
    call sector_d300
    jr nc, .t9_not_back
    ld hl, DD_READ_SECTOR
    ld de, 8
    call sector_d300
    jr nc, .t9_not_back
    jp same_e000
.t9_not_back:
    or 1
    ret

.t9_restore:
    call .t9_put_back
.t9_fail_restore:
    xor a
    ld (0xD300), a
.t9_done:
    ld a, (t9_ok)
    or a
    ld de, msg_fail
    jr z, .t9_print
    ld de, msg_ok
.t9_print:
    call verdict

    ; === Test 10: optional destructive DD_FORMAT test ===
    ; Only runs when the harness has put the signature at DC00h, so the
    ; normal boot-disk self-test never formats anything.
    ld hl, 0xDC00
    ld de, fmt_signature
    ld b, 4
    ld c, 0                     ; C = 0 while it matches
.t10_armed:
    ld a, (de)
    xor (hl)
    or c
    ld c, a
    ld (hl), 0                  ; one run only
    inc hl
    inc de
    djnz .t10_armed
    or a
    jp nz, .t10_skip
    ld de, msg_t10
    ld c, 9
    call BDOS

    ld a, (t9_ok)               ; needs the XDPB test 9 logged in
    or a
    jp z, .t10_fail

    ; Header table at D500h: logical track 39, sectors 1-9, N=2.
    ; The CHRN written into the sector IDs must be the physical cylinder
    ; and head, which depend on the disc's sidedness (logical track 39 is
    ; cylinder 39 on a single-sided disk, cylinder 19 head 1 on an
    ; alternating double-sided one).
    ld a, 39
    call logical_geom           ; A = cylinder, B = head
    ld (t10_cyl), a
    ld a, b
    ld (t10_head), a

    ld hl, 0xD500
    ld b, 1
.t10_hdr:
    ld a, (t10_cyl)
    ld (hl), a
    inc hl
    ld a, (t10_head)
    ld (hl), a
    inc hl
    ld a, b
    ld (hl), a
    inc hl
    ld a, 2
    ld (hl), a
    inc hl
    inc b
    ld a, b
    cp 10
    jr nz, .t10_hdr

    ; DD_FORMAT: B=1, D=39, HL=D500h, IX=D200h; a filler no unused sector
    ; holds already
    ld hl, DD_FORMAT
    ld (userf_dw), hl
    LD_BC_UNIT 1
    ld de, 0x2700 + FILLER
    ld hl, 0xD500
    ld ix, 0xD200
    call userf_trampoline
    jp nc, .t10_fail

    ; Read track 39 sector 0 back into D300h.
    call wipe_d300
    ld hl, DD_READ_SECTOR
    ld (userf_dw), hl
    LD_BC_UNIT 1
    ld de, 0x2700
    ld hl, 0xD300
    ld ix, 0xD200
    call userf_trampoline
    jp nc, .t10_fail

    call is_filler
    jp nz, .t10_fail

    ; READ ID on the freshly formatted 9-sector track.
    ld hl, DD_READ_ID
    ld (userf_dw), hl
    LD_BC_UNIT 0
    ld d, 39
    ld ix, 0xD200
    call userf_trampoline
    jp nc, .t10_fail
    cp 1
    jp c, .t10_fail
    cp 10
    jp nc, .t10_fail

    ; Copy the XDPB and change it to 8 sectors/track.
    ld hl, 0xD200
    ld de, 0xD220
    ld bc, 27
    ldir
    ld a, 8
    ld (0xD220 + 19), a

    ; Header table at D520h: logical track 38, sectors 1-8.
    ld a, 38
    call logical_geom           ; A = cylinder, B = head
    ld (t10_cyl), a
    ld a, b
    ld (t10_head), a

    ; The raw FDC parameter blocks below name a cylinder and head
    ; directly, so point them at the physical geometry of logical track 38.
    ld hl, fmtwrite_multi_pb
    call patch_pb
    ld hl, fmtread1_pb
    call patch_pb
    ld hl, fmtread2_pb
    call patch_pb

    ld hl, 0xD520
    ld b, 1
.t10_hdr8:
    ld a, (t10_cyl)
    ld (hl), a
    inc hl
    ld a, (t10_head)
    ld (hl), a
    inc hl
    ld a, b
    ld (hl), a
    inc hl
    ld a, 2
    ld (hl), a
    inc hl
    inc b
    ld a, b
    cp 9
    jr nz, .t10_hdr8

    ; DD_FORMAT track 38 with the 8-sector XDPB.
    ld hl, DD_FORMAT
    ld (userf_dw), hl
    LD_BC_UNIT 1
    ld de, 0x2600 + FILLER
    ld hl, 0xD520
    ld ix, 0xD220
    call userf_trampoline
    jp nc, .t10_fail

    ; READ ID must report one of the eight sectors, never 9.
    ld hl, DD_READ_ID
    ld (userf_dw), hl
    LD_BC_UNIT 0
    ld d, 38
    ld ix, 0xD220
    call userf_trampoline
    jp nc, .t10_fail
    cp 1
    jp c, .t10_fail
    cp 9
    jp nc, .t10_fail

    ; The ninth sector was left out of the 8-sector track, so reading it
    ; must fail: the controller reports only "no data" (ST1 bit 2).
    ld hl, DD_READ_SECTOR
    ld (userf_dw), hl
    LD_BC_UNIT 1
    ld de, 0x2608               ; track 38, sector 8 = ID 9
    ld hl, 0xD300
    ld ix, 0xD220
    call userf_trampoline
    jp c, .t10_fail
    cp 3
    jp nz, .t10_fail

    ; Sector 7 (ID 8) is present and filled.
    call wipe_d300
    ld hl, DD_READ_SECTOR
    ld (userf_dw), hl
    LD_BC_UNIT 1
    ld de, 0x2607
    ld hl, 0xD300
    ld ix, 0xD220
    call userf_trampoline
    jp nc, .t10_fail
    call is_filler
    jp nz, .t10_fail

    ; DD_L_WRITE multi-sector: write sectors 1-2 of track 38 in one WRITE
    ; DATA MULTIPLE command, then read each back and compare.
    ld hl, 0xC000
    ld bc, 512
    ld a, 0xAA
.t10_fill_a:
    ld (hl), a
    inc hl
    dec bc
    ld a, b
    or c
    jr nz, .t10_fill_a

    ld bc, 512
    ld a, 0x55
.t10_fill_b:
    ld (hl), a
    inc hl
    dec bc
    ld a, b
    or c
    jr nz, .t10_fill_b

    ld hl, fmtwrite_multi_pb
    ld de, DD_L_WRITE
    call raw_cmd
    jp nz, .t10_fail

    ; Sector 1 must hold the 0xAA half.
    call wipe_d300
    ld hl, fmtread1_pb
    ld de, DD_L_READ
    call raw_cmd
    jp nz, .t10_fail
    ld de, 0xC000
    call same_d300
    jp nz, .t10_fail

    ; Sector 2 must hold the 0x55 half.
    call wipe_d300
    ld hl, fmtread2_pb
    ld de, DD_L_READ
    call raw_cmd
    jp nz, .t10_fail
    ld de, 0xC200
    call same_d300
    jp nz, .t10_fail

    ld de, msg_ok
    jr .t10_print
.t10_fail:
    ld de, msg_fail
.t10_print:
    call verdict
.t10_skip:

    ; === Test 11: DD_SETUP ===
    ld de, msg_t11
    ld c, 9
    call BDOS

    ; Default +3 parameter block at D600h
    ld hl, dd_setup_defaults
    ld de, 0xD600
    ld bc, 7
    ldir

    ld hl, DD_SETUP
    ld (userf_dw), hl
    ld hl, 0xD600
    call userf_trampoline

    ld de, msg_ok
    ld c, 9
    call BDOS

    ; === Test 12: DD_L_DPB ===
    ld de, msg_t12
    ld c, 9
    call BDOS

    ld hl, dd_l_spec
    ld de, 0xD700
    ld bc, 10
    ldir

    ld hl, DD_L_DPB
    ld (userf_dw), hl
    ld hl, 0xD700
    ld ix, 0xD800
    call userf_trampoline
    jp nc, .t12_fail
    cp 0
    jp nz, .t12_fail

    ; Standard +3 DPB: SPT=36 BSH=3 BLM=7 EXM=0 DSM=174 DRM=63
    ; AL0=C0 AL1=00 CKS=16 OFF=1 PSH=2 PHM=3
    ld a, (0xD800)
    cp 36
    jp nz, .t12_fail
    ld a, (0xD801)
    or a
    jp nz, .t12_fail
    ld a, (0xD802)
    cp 3
    jp nz, .t12_fail
    ld a, (0xD803)
    cp 7
    jp nz, .t12_fail
    ld a, (0xD804)
    or a
    jp nz, .t12_fail
    ld a, (0xD805)
    cp 174
    jp nz, .t12_fail
    ld a, (0xD806)
    or a
    jp nz, .t12_fail
    ld a, (0xD807)
    cp 63
    jp nz, .t12_fail
    ld a, (0xD808)
    or a
    jp nz, .t12_fail
    ld a, (0xD809)
    cp 0xC0
    jp nz, .t12_fail
    ld a, (0xD80A)
    or a
    jp nz, .t12_fail
    ld a, (0xD80B)
    cp 16
    jp nz, .t12_fail
    ld a, (0xD80C)
    or a
    jp nz, .t12_fail
    ld a, (0xD80D)
    cp 1
    jp nz, .t12_fail
    ld a, (0xD80E)
    or a
    jp nz, .t12_fail
    ld a, (0xD80F)
    cp 2
    jp nz, .t12_fail
    ld a, (0xD810)
    cp 3
    jp nz, .t12_fail
    ld de, msg_ok
    jr .t12_print
.t12_fail:
    ld de, msg_fail
.t12_print:
    call verdict

    ; === Test 13: DD_L_XDPB ===
    ld de, msg_t13
    ld c, 9
    call BDOS

    ld hl, DD_L_XDPB
    ld (userf_dw), hl
    ld hl, 0xD700
    ld ix, 0xD820
    call userf_trampoline
    jp nc, .t13_fail
    cp 0
    jp nz, .t13_fail

    ; DPB prefix
    ld a, (0xD820)
    cp 36
    jp nz, .t13_fail
    ld a, (0xD822)
    cp 3
    jp nz, .t13_fail
    ld a, (0xD825)
    cp 174
    jp nz, .t13_fail
    ld a, (0xD827)
    cp 63
    jp nz, .t13_fail

    ; Extension: sides, tracks, sectors, first, size, gap1, gap2,
    ; flags, freeze
    ld a, (0xD831)
    or a
    jp nz, .t13_fail
    ld a, (0xD832)
    cp 40
    jp nz, .t13_fail
    ld a, (0xD833)
    cp 9
    jp nz, .t13_fail
    ld a, (0xD834)
    cp 1
    jp nz, .t13_fail
    ld a, (0xD835)
    or a
    jp nz, .t13_fail
    ld a, (0xD836)
    cp 2
    jp nz, .t13_fail
    ld a, (0xD837)
    cp 0x2A
    jp nz, .t13_fail
    ld a, (0xD838)
    cp 0x52
    jp nz, .t13_fail
    ld a, (0xD839)              ; flags: MFM + skip deleted data (60h)
    cp 0x60
    jp nz, .t13_fail
    ld a, (0xD83A)              ; freeze: 0
    or a
    jp nz, .t13_fail

    ; DD_SEL_FORMAT's templates: tracks a side and first sector ID
    ld hl, DD_SEL_FORMAT
    ld (userf_dw), hl
    ld hl, t13_formats
    ld e, 0
.t13_format:
    push hl
    push de
    ld a, e
    ld ix, 0xD820
    call userf_trampoline
    pop de
    pop hl
    jp nc, .t13_fail
    cp e
    jp nz, .t13_fail
    ld a, (0xD832)
    cp (hl)
    jp nz, .t13_fail
    inc hl
    ld a, (0xD834)
    cp (hl)
    jp nz, .t13_fail
    inc hl
    inc e
    ld a, e
    cp 4
    jr nz, .t13_format
.t13_done:
    ld de, msg_ok
    jr .t13_print
.t13_fail:
    ld de, msg_fail
.t13_print:
    call verdict

    ; === Test 14: DD_L_READ ===
    ld de, msg_t14
    ld c, 9
    call BDOS

    xor a
    ld (t14_ok), a

    ; Motor on and seek track 0.
    ld hl, DD_L_ON_MOTOR
    ld (userf_dw), hl
    call userf_trampoline
    ld hl, DD_L_SEEK
    ld (userf_dw), hl
    LD_BC_UNIT 0
    ld d, 0
    ld ix, 0xD200
    call userf_trampoline
    jp nc, .t14_motor_off

    ; READ ID via DD_L_READ: command 4Ah, unit/head 00h, count 0.
    ld hl, lread_id_pb
    ld de, 0xD900
    ld bc, 8
    ldir
    ld hl, DD_L_READ
    ld (userf_dw), hl
    ld hl, 0xD900
    call userf_trampoline
    ld a, (hl)                  ; result count
    cp 7
    jp nz, .t14_motor_off
    inc hl
    ld a, (hl)                  ; ST0
    and 0xC0
    cp 0x80
    jp nc, .t14_motor_off
    inc hl
    ld a, (hl)                  ; ST1
    and ST1_ERRORS
    jp nz, .t14_motor_off
    ld de, 4                    ; HL + 4 = R (ST0 ST1 ST2 C H R)
    add hl, de
    ld a, (hl)
    cp 1
    jp c, .t14_motor_off
    cp 10
    jp nc, .t14_motor_off

    ; READ DATA sector 1: command 46h, unit/head 0, C=0, H=0, R=1,
    ; N=2, EOT=1, GPL=2Ah, DTL=FFh, count=512, buffer=D300h.
    call wipe_d300
    ld hl, lread_data_pb
    ld de, DD_L_READ
    call raw_cmd
    jp nz, .t14_motor_off

    ; Boot sector must carry the AMSDOS spec of the layout it is on.
    call check_boot_spec
    jp nz, .t14_motor_off

    ; Sector 2 on the disc is DD_READ_SECTOR's sector 1.
    ld hl, 0xE000
    ld bc, 512
    call wipe
    ld hl, lread_one_pb
    ld de, DD_L_READ
    call raw_cmd
    jp nz, .t14_motor_off
    ld hl, DD_READ_SECTOR
    ld de, 1
    call sector_d300
    jp nc, .t14_motor_off
    call same_e000
    jp nz, .t14_motor_off

    ld a, 1
    ld (t14_ok), a

.t14_motor_off:
    ld hl, DD_L_T_OFF_MOTOR
    ld (userf_dw), hl
    call userf_trampoline
    ld hl, DD_OFF_MOTOR
    ld (userf_dw), hl
    call userf_trampoline

    ld a, (t14_ok)
    or a
    ld de, msg_fail
    jr z, .t14_print
    ld de, msg_ok
.t14_print:
    call verdict

    ; === Test 15: DD_L_WRITE ===
    ld de, msg_t15
    ld c, 9
    call BDOS

    xor a
    ld (t15_ok), a

    ld hl, DD_L_ON_MOTOR
    ld (userf_dw), hl
    call userf_trampoline
    ld hl, DD_L_SEEK
    ld (userf_dw), hl
    LD_BC_UNIT 0
    ld d, 0
    ld ix, 0xD200
    call userf_trampoline
    jp nc, .t15_motor_off

    ; Change sector 9 of track 0 with raw commands and put it back, as test
    ; 9 did.  Nothing is written that was not read first.
    call .t15_read
    jp nz, .t15_motor_off
    ld hl, 0xD300
    ld de, 0xE000
    ld bc, 512
    ldir
    call invert_d300
    call .t15_write
    push af
    ld hl, DD_READ_SECTOR       ; another sector, then this one again
    ld de, 0
    call sector_d300
    call .t15_read
    push af
    call invert_d300
    call same_e000
    push af
    ld hl, 0xE000
    ld de, 0xD300
    ld bc, 512
    ldir
    call .t15_write
    push af
    call .t15_read
    call z, same_e000
    push af
    ld b, 5                     ; all five steps must have worked
    ld c, 1
.t15_sum:
    pop af
    jr z, .t15_step
    ld c, 0
.t15_step:
    djnz .t15_sum
    ld a, c
    or a
    jp z, .t15_motor_off

    ld a, 1
    ld (t15_ok), a
    jr .t15_motor_off

.t15_read:                      ; Z = sector 9 is in D300h
    call wipe_d300
    ld hl, lread_data_pb
    ld de, DD_L_READ
    jr .t15_raw
.t15_write:                     ; Z = D300h is in sector 9
    ld hl, lwrite_data_pb
    ld de, DD_L_WRITE
.t15_raw:
    ld (userf_dw), de
    ld de, 0xD900
    ld bc, 15
    ldir
    ld a, 9
    ld (0xD90A), a              ; R
    ld (0xD90C), a              ; EOT
    jp raw_go

.t15_motor_off:
    ld hl, DD_L_T_OFF_MOTOR
    ld (userf_dw), hl
    call userf_trampoline
    ld hl, DD_OFF_MOTOR
    ld (userf_dw), hl
    call userf_trampoline

    ld a, (t15_ok)
    or a
    ld de, msg_fail
    jr z, .t15_print
    ld de, msg_ok
.t15_print:
    call verdict

    ; === Test 16: KM_SET_SPEED ===
    ld de, msg_t16
    ld c, 9
    call BDOS

    ld hl, KM_SET_SPEED
    ld (userf_dw), hl
    ld hl, 0x0A05               ; H = 10 scans delay, L = 5 scans rate
    call userf_trampoline

    ld de, msg_ok
    ld c, 9
    call BDOS

    ; === Test 17: KM_KT_PUT ===
    ld de, msg_t17
    ld c, 9
    call BDOS

    ; Put two tokens and check the registers survive.
    ld hl, KM_KT_PUT
    ld (userf_dw), hl
    ld bc, 0x082B               ; caps-lock shift, key 2Bh
    call userf_trampoline
    ld a, b
    cp 0x08
    jp nz, .t17_fail
    ld a, c
    cp 0x2B
    jp nz, .t17_fail

    ld bc, 0x001F               ; no shift, key 1Fh
    call userf_trampoline

    ld de, msg_ok
    jr .t17_print
.t17_fail:
    ld de, msg_fail
.t17_print:
    call verdict

    ; === Test 18: KM_KT_GET ===
    ld de, msg_t18
    ld c, 9
    call BDOS
    ld a, (ours)
    or a
    jp nz, .t18_go
    ld de, msg_skip
    jp .t18_print
.t18_go:

    ld hl, KM_KT_GET
    ld (userf_dw), hl
    call userf_trampoline
    jp nc, .t18_fail
    ld a, b
    cp 0x08                     ; caps-lock shift state
    jp nz, .t18_fail
    ld a, c
    cp 0x2B
    jp nz, .t18_fail

    call userf_trampoline
    jp nc, .t18_fail
    ld a, b
    or a
    jp nz, .t18_fail
    ld a, c
    cp 0x1F
    jp nz, .t18_fail

    ; Empty queue: carry clear, B = last lock state (0), C undefined.
    call userf_trampoline
    jp c, .t18_fail
    ld a, b
    or a
    jp nz, .t18_fail

    ; DE and HL must survive the call.
    ld de, 0x1234
    ld hl, 0x5678
    call userf_trampoline
    jp c, .t18_fail
    ld a, d
    cp 0x12
    jp nz, .t18_fail
    ld a, e
    cp 0x34
    jp nz, .t18_fail
    ld a, h
    cp 0x56
    jp nz, .t18_fail
    ld a, l
    cp 0x78
    jp nz, .t18_fail

    ld de, msg_ok
    jr .t18_print
.t18_fail:
    ld de, msg_fail
.t18_print:
    call verdict

    ; === Test 19: KM_SET_KEY ===
    ; Remap Z (raw key 1) in the normal table to 'Q', then wait for the
    ; harness to press Z and check the translated character.
    ld de, msg_t19
    ld a, (ours)
    or a
    jr nz, .t19_ask
    ld de, msg_t19 + msg_t19_ask    ; no key wanted
.t19_ask:
    ld c, 9
    call BDOS
    ld a, (ours)
    or a
    jp nz, .t19_go
    ld de, msg_skip
    jp .t19c_print
.t19_go:

    ld hl, KM_SET_KEY
    ld (userf_dw), hl
    ld bc, 0x5101               ; B = 'Q', C = key 1 (Z)
    ld de, 0x0100               ; D = normal table, E = unchanged
    call userf_trampoline
    ld a, c
    cp 1
    jp nz, .t19_fail
    ld a, b
    cp 0x51
    jp nz, .t19_fail
    ld a, d
    cp 0x01
    jp nz, .t19_fail

.t19_wait:
    ld c, 6                     ; direct console input, no echo
    ld e, 0xFF
    call BDOS
    or a
    jr z, .t19_wait
    cp 0x51                     ; 'Q'
    jp nz, .t19_fail

    ; Restore the built-in translation for key 1.
    ld hl, KM_SET_KEY
    ld (userf_dw), hl
    ld bc, 0xFF01
    ld de, 0x0100
    call userf_trampoline

    ld de, msg_ok
    jr .t19_print
.t19_fail:
    ld de, msg_fail
.t19_print:
    call verdict

    ; === Test 19b: KM_SET_KEY CAPS table end-to-end ===
    ; Remap X (raw key 2) in the CAPS table to 'Q', then wait for the
    ; harness to press CAPS+X and check the translated character.
    ld hl, KM_SET_KEY
    ld (userf_dw), hl
    ld bc, 0x5102               ; B = 'Q', C = key 2 (X)
    ld de, 0x0200               ; D = CAPS table, E = unchanged
    call userf_trampoline
    ld a, c
    cp 2
    jp nz, .t19c_fail
    ld a, b
    cp 0x51
    jp nz, .t19c_fail
    ld a, d
    cp 0x02
    jp nz, .t19c_fail

    ld de, msg_t19c
    ld c, 9
    call BDOS

.t19c_wait:
    ld c, 6                     ; direct console input, no echo
    ld e, 0xFF
    call BDOS
    or a
    jr z, .t19c_wait
    cp 0x51                     ; 'Q' from the CAPS table
    jp nz, .t19c_fail

    ; Restore the built-in CAPS translation for key 2.
    ld hl, KM_SET_KEY
    ld (userf_dw), hl
    ld bc, 0xFF02
    ld de, 0x0200
    call userf_trampoline

    ld de, msg_ok
    jr .t19c_print
.t19c_fail:
    ld de, msg_fail
.t19c_print:
    call verdict

    ; === Test 20: KM_SET_EXPAND ===
    ld de, msg_t20
    ld c, 9
    call BDOS

    ; String at DD00h (common memory).
    ld hl, exp_string
    ld de, 0xDD00
    ld bc, 5
    ldir

    ld hl, KM_SET_EXPAND
    ld (userf_dw), hl
    ld hl, 0xDD00
    ld bc, 0x8505               ; B = token 85h, C = 5 characters
    call userf_trampoline
    jp nc, .t20_fail

    ; What counts as a bad token or a too-long string is ours: Locomotive's
    ; accepts both.
    ld a, (ours)
    or a
    jr z, .t20_done

    ; Token 7Fh is not an expansion token.
    ld hl, 0xDD00
    ld bc, 0x7F05
    call userf_trampoline
    jp c, .t20_fail

    ; 32 characters is too long.
    ld hl, 0xDD00
    ld bc, 0x8520
    call userf_trampoline
    jp c, .t20_fail
.t20_done:

    ld de, msg_ok
    jr .t20_print
.t20_fail:
    ld de, msg_fail
.t20_print:
    call verdict

    ; === Test 21: CD_VERSION ===
    ld de, msg_t21
    ld c, 9
    call BDOS

    ld hl, CD_VERSION
    ld (userf_dw), hl
    call userf_trampoline
    cp 3                        ; machine type 3 (+3)
    jp nz, .t21_fail
    ; Ours is v0.9 (OS_VERSION_MAJOR/MINOR in src/bios/bios.zpa);
    ; Locomotive's CP/M Plus reports 1.0.
    ld hl, 0x0100
    ld a, (ours)
    or a
    jr z, .t21_cmp
    ld hl, 0x0009
.t21_cmp:
    or a
    sbc hl, bc
    jp nz, .t21_fail

    ld de, msg_ok
    jr .t21_print
.t21_fail:
    ld de, msg_fail
.t21_print:
    call verdict

    ; === Test 22: CD_INFO ===
    ld de, msg_t22
    ld c, 9
    call BDOS

    ; A = 0FFh when a second drive is fitted, else 0: it must agree with what
    ; the drive itself says (ST3 for unit 1).  C (serial) and
    ; D/E (corrupt on the +3) are not checked.
    ld hl, DD_DRIVE_STATUS
    ld (userf_dw), hl
    ld c, 1                     ; unit 1, head 0
    call userf_trampoline
    and 0x78
    ld (t22_fitted), a
    ld hl, CD_INFO
    ld (userf_dw), hl
    call userf_trampoline
    ld c, a                     ; C = the A that CD_INFO returned
    ld a, b
    cp 8                        ; 128K = 8 x 16K banks
    jp nz, .t22_fail
    ld a, (t22_fitted)
    cp 0x18                     ; Ready, WP or both Track 0 and Two-Sided
    ld a, c
    jr c, .t22_one
    cp 0xFF                     ; fitted: A must be FFh
    jp nz, .t22_fail
    jr .t22_a_ok
.t22_one:
    or a                        ; not fitted: A must be 0
    jp nz, .t22_fail
.t22_a_ok:

    ld de, msg_ok
    jr .t22_print
.t22_fail:
    ld de, msg_fail
.t22_print:
    call verdict

    ; === Test 23: DD_DRIVE_STATUS ===
    ld de, msg_t23
    ld c, 9
    call BDOS

    ; Drive A, head 0: the controller reports Ready (a disc is loaded), the
    ; unit/head bits echo the request, and B/DE must survive.
    ld hl, DD_DRIVE_STATUS
    ld (userf_dw), hl
    LD_BC_UNIT 0x12  ; B = 12h, C = unit 0 head 0
    ld de, 0x3456
    call userf_trampoline
    and 0x27                    ; Ready + head + unit
    ld c, a
    ld a, (unit)
    or 0x20                     ; ready, head 0, the unit under test
    cp c
    jp nz, .t23_fail
    ld a, b
    cp 0x12
    jp nz, .t23_fail
    ld a, d
    cp 0x34
    jp nz, .t23_fail
    ld a, e
    cp 0x56
    jp nz, .t23_fail

    ; The drive under test, head 1: ST3 bit 2 mirrors the requested head.
    ld a, (unit)
    or 4
    ld c, a
    ld b, 0x12
    ld de, 0x3456
    call userf_trampoline
    and 0x27
    ld c, a
    ld a, (unit)
    or 0x24
    cp c
    jp nz, .t23_fail

    ; The other drive: the unit bits follow the request.  Whether it is ready
    ; is down to whether it exists and holds a disc.
    ld a, (unit)
    xor 1
    ld c, a
    ld b, a
    call userf_trampoline
    and 0x03
    cp b
    jp nz, .t23_fail

    ld de, msg_ok
    jr .t23_print
.t23_fail:
    ld de, msg_fail
.t23_print:
    call verdict

    ; === Test 24: KM_KT queue overflow and wrap ===
    ld de, msg_t24
    ld c, 9
    call BDOS
    ld a, (ours)
    or a
    jp nz, .t24_go
    ld de, msg_skip
    jp .t24_print
.t24_go:

    ; Put 17 tokens: the queue is 16 deep, so the last one is dropped.
    ld hl, KM_KT_PUT
    ld (userf_dw), hl
    ld ix, 17
    ld c, 0x40
.t24_fill:
    ld b, 0
    call userf_trampoline
    inc c
    dec ix
    ld a, ixh
    or ixl
    jr nz, .t24_fill

    ; Drain 16 in order and check the 17th (0x50) was discarded.
    ld hl, KM_KT_GET
    ld (userf_dw), hl
    ld ix, 16
    ld e, 0x40
.t24_drain:
    call userf_trampoline
    jp nc, .t24_fail
    ld a, c
    cp e
    jp nz, .t24_fail
    inc e
    dec ix
    ld a, ixh
    or ixl
    jr nz, .t24_drain

    ; Queue must be empty now (the 17th put was dropped).
    call userf_trampoline
    jp c, .t24_fail

    ; 20 put/get cycles exercise head/tail wrap past 16.
    ld ix, 20
    ld e, 0x60
.t24_wrap:
    ld hl, KM_KT_PUT
    ld (userf_dw), hl
    ld b, 0
    ld c, e
    call userf_trampoline
    ld hl, KM_KT_GET
    ld (userf_dw), hl
    call userf_trampoline
    jp nc, .t24_fail
    ld a, c
    cp e
    jp nz, .t24_fail
    inc e
    dec ix
    ld a, ixh
    or ixl
    jr nz, .t24_wrap

    ld de, msg_ok
    jr .t24_print
.t24_fail:
    ld de, msg_fail
.t24_print:
    call verdict

    ; === Test 25: KM_SET_KEY masks and bounds ===
    ; The smoke runner reads the table back from bank 6; these calls just
    ; set entries in the non-normal tables plus the no-op cases, so later
    ; smoke commands are not affected by remapped letters.
    ld de, msg_t25
    ld c, 9
    call BDOS

    ld hl, KM_SET_KEY
    ld (userf_dw), hl

    ; Key 2 (X) -> 'A' in CAPS only.
    ld bc, 0x4102
    ld de, 0x0200
    call userf_trampoline

    ; Key 3 (C) -> 'B' in SYMB only.
    ld bc, 0x4203
    ld de, 0x0400
    call userf_trampoline

    ; Key 4 (V) -> 'C' in EXTEND only.
    ld bc, 0x4304
    ld de, 0x0800
    call userf_trampoline

    ; Key 5 (A) -> 'F' in CAPS, SYMB and EXTEND (combined mask, no normal).
    ld bc, 0x4605
    ld de, 0x0E00
    call userf_trampoline

    ; Key 6 (S) -> 'G' in CAPS...
    ld bc, 0x4706
    ld de, 0x0200
    call userf_trampoline
    ; ...then an invalid key number (40) and a zero mask must not change it.
    ld bc, 0x4828
    ld de, 0x0200
    call userf_trampoline
    ld bc, 0x4906
    ld de, 0x0000
    call userf_trampoline

    ; Boundary key 39 (B) -> 'J' in CAPS.
    ld bc, 0x4A27
    ld de, 0x0200
    call userf_trampoline

    ld de, msg_ok
    ld c, 9
    call BDOS

    ; === Test 26: KM_SET_EXPAND boundaries ===
    ld de, msg_t26
    ld c, 9
    call BDOS

    ; 31-byte string in common memory.
    ld hl, exp31
    ld de, 0xDD20
    ld bc, 31
    ldir

    ld hl, KM_SET_EXPAND
    ld (userf_dw), hl

    ; Token 80h, length 0 (empty string).
    ld hl, 0xDD20
    ld bc, 0x8000
    call userf_trampoline
    jp nc, .t26_fail

    ; Token 80h, length 32: too long, slot must stay empty (our limit).
    ld a, (ours)
    or a
    jr z, .t26_big
    ld hl, 0xDD20
    ld bc, 0x8020
    call userf_trampoline
    jp c, .t26_fail
.t26_big:

    ; Token 9Eh, length 31 (maximum).  Ours takes a string below C000h too.
    ld hl, 0xDD20
    ld a, (ours)
    or a
    jr z, .t26_max
    ld hl, exp31
.t26_max:
    ld bc, 0x9E1F
    call userf_trampoline
    jp nc, .t26_fail

    ; Token 9Fh is not an expansion token (ours; Locomotive's takes it).
    ld a, (ours)
    or a
    jr z, .t26_end
    ld hl, 0xDD20
    ld bc, 0x9F01
    call userf_trampoline
    jp c, .t26_fail
.t26_end:

    ld de, msg_ok
    jr .t26_print
.t26_fail:
    ld de, msg_fail
.t26_print:
    call verdict

    ; === Test 27: KM_SET_SPEED 0 means 256 ===
    ; Leave 0/0 in place; the smoke runner reads the stored words.
    ld de, msg_t27
    ld c, 9
    call BDOS

    ld hl, KM_SET_SPEED
    ld (userf_dw), hl
    ld hl, 0x0000
    call userf_trampoline

    ld de, msg_ok
    ld c, 9
    call BDOS

    ; === Test 28: DD_L_READ depth ===
    ld de, msg_t28
    ld c, 9
    call BDOS

    xor a
    ld (t28_ok), a

    ; Motor on, seek track 0.
    ld hl, DD_L_ON_MOTOR
    ld (userf_dw), hl
    call userf_trampoline
    ld hl, DD_L_SEEK
    ld (userf_dw), hl
    LD_BC_UNIT 0
    ld d, 0
    ld ix, 0xD200
    call userf_trampoline
    jp nc, .t28_off

    ; Multi-sector READ DATA: sectors 1-2 into D400h (1024 bytes).
    ld hl, 0xD400
    ld bc, 1024
    call wipe
    ld hl, lread_multi_pb
    ld de, DD_L_READ
    call raw_cmd
    jp nz, .t28_off

    ; Single-sector READ DATA for sector 2 into E000h.
    ld hl, 0xE000
    ld bc, 512
    call wipe
    ld hl, lread_one_pb
    ld de, DD_L_READ
    call raw_cmd
    jp nz, .t28_off

    ; The second half of the multi-sector read must match sector 2.
    ld hl, 0xD600
    ld de, 0xE000
    ld bc, 512
.t28_cmp:
    ld a, (de)
    cp (hl)
    jp nz, .t28_off
    inc hl
    inc de
    dec bc
    ld a, b
    or c
    jr nz, .t28_cmp

    ; Bank != 1 is rejected without transferring data.  That is ours: on
    ; Locomotive's CP/M Plus bank 0 is a real bank, so the read goes ahead and
    ; the write below would overwrite this disc's boot sector.
    ld a, (ours)
    or a
    jr z, .t28_missing
    ld hl, lread_bank0_pb
    ld de, 0xD900
    ld bc, 15
    ldir
    ld hl, DD_L_READ
    ld (userf_dw), hl
    ld hl, 0xD900
    call userf_trampoline
    ld a, (hl)
    or a
    jp nz, .t28_off

    ; DD_L_WRITE with bank 0 must not transfer either.
    ld hl, lwrite_bank0_pb
    ld de, 0xD900
    ld bc, 15
    ldir
    ld hl, DD_L_WRITE
    ld (userf_dw), hl
    ld hl, 0xD900
    call userf_trampoline
    ld a, (hl)
    or a
    jp nz, .t28_off

.t28_missing:
    ; Missing sector: the result phase must still come back (ND/MA set).
    ld hl, lread_bad_pb
    ld de, 0xD900
    ld bc, 15
    ldir
    ld hl, DD_L_READ
    ld (userf_dw), hl
    ld hl, 0xD900
    call userf_trampoline
    ld a, (hl)
    cp 7
    jp nz, .t28_off
    inc hl
    inc hl
    ld a, (hl)                  ; ST1
    and 0x05                    ; ND or MA
    jp z, .t28_off

    ; DD_READ_SECTOR must report it too: 3 = data error (ours).
    ld hl, DD_READ_SECTOR
    ld de, 19                   ; ID 20
    call sector_d300
    jp c, .t28_off
    ld b, a
    ld a, (ours)
    or a
    jr z, .t28_ok
    ld a, b
    cp 3
    jp nz, .t28_off
.t28_ok:

    ld a, 1
    ld (t28_ok), a

.t28_off:
    ld hl, DD_L_T_OFF_MOTOR
    ld (userf_dw), hl
    call userf_trampoline
    ld hl, DD_OFF_MOTOR
    ld (userf_dw), hl
    call userf_trampoline

    ld a, (t28_ok)
    or a
    ld de, msg_fail
    jr z, .t28_print
    ld de, msg_ok
.t28_print:
    call verdict

    ; === Test 29: invalid DPB/XDPB specs ===
    ld de, msg_t29
    ld c, 9
    call BDOS
    ld a, (ours)
    or a
    jp nz, .t29_go
    ld de, msg_skip
    jp .t29_print
.t29_go:

    ld ix, bad_specs
    ld b, 8
.t29_loop:
    push bc
    push ix
    push ix
    pop hl
    ld de, 0xD700
    ld bc, 10
    ldir
    ld hl, DD_L_XDPB
    ld (userf_dw), hl
    ld hl, 0xD700
    ld ix, 0xD800
    call userf_trampoline
    pop ix
    pop bc
    jp c, .t29_fail
    cp 6
    jp nz, .t29_fail
    ld de, 10
    add ix, de
    djnz .t29_loop

    ; DD_L_DPB must reject the same way (type 4 for a single check).
    ld hl, bad_specs
    ld de, 0xD700
    ld bc, 10
    ldir
    ld hl, DD_L_DPB
    ld (userf_dw), hl
    ld hl, 0xD700
    ld ix, 0xD800
    call userf_trampoline
    jp c, .t29_fail
    cp 6
    jp nz, .t29_fail

    ; DD_SEL_FORMAT rejects format 4.
    ld hl, DD_SEL_FORMAT
    ld (userf_dw), hl
    ld a, 4
    ld ix, 0xD800
    call userf_trampoline
    jp c, .t29_fail
    cp 6
    jp nz, .t29_fail

    ld de, msg_ok
    jr .t29_print
.t29_fail:
    ld de, msg_fail
.t29_print:
    call verdict

    ; === Test 30: DD_SETUP edge values ===
    ; Motor-off 0 (never), step rate 0 (clamped to 16 ms), HUT 15,
    ; head-load 0x7F with non-DMA set.  Left in place for the smoke to read.
    ld de, msg_t30
    ld c, 9
    call BDOS

    ld hl, setup_pb_edge
    ld de, 0xD600
    ld bc, 7
    ldir
    ld hl, DD_SETUP
    ld (userf_dw), hl
    ld hl, 0xD600
    call userf_trampoline

    ld de, msg_ok
    ld c, 9
    call BDOS

    ; Stop the motor now: DD_SETUP's "0 = never turn off" edge value is
    ; deliberately left in memory for the smoke, but tests 31-34 never touch
    ; the disk, so a user run must not leave the drive spinning.
    ld hl, DD_OFF_MOTOR
    ld (userf_dw), hl
    call userf_trampoline

    ; === Test 31: KM_SET_SPEED repeat cadence ===
    ; Fast (delay 1, rate 1) while the harness holds a key must repeat;
    ; slow (delay 250) over the same hold must deliver exactly one character.
    ld de, msg_t31
    ld a, (ours)
    or a
    jr nz, .t31_ask
    ld de, msg_t31 + msg_t31_ask
.t31_ask:
    ld c, 9
    call BDOS
    ld a, (ours)
    or a
    jp nz, .t31_go
    ld de, msg_skip
    jp .t31_print
.t31_go:

    ld hl, KM_SET_SPEED
    ld (userf_dw), hl
    ld hl, 0x0101               ; H = delay 1, L = rate 1
    call userf_trampoline

    ; Wait for the key, then count until 2000 consecutive empty reads.
.t31_fast_wait:
    ld c, 6
    ld e, 0xFF
    call BDOS
    or a
    jr z, .t31_fast_wait

    ld bc, 1                    ; one character already received
    ld de, 2000
.t31_fast_loop:
    push bc
    push de
    ld c, 6
    ld e, 0xFF
    call BDOS
    pop de
    pop bc
    or a
    jr z, .t31_fast_miss
    inc bc
    ld de, 2000
    jr .t31_fast_loop
.t31_fast_miss:
    dec de
    ld a, d
    or e
    jr nz, .t31_fast_loop

    ; At least three characters means the repeat fired while held.
    ld a, b
    or a
    jr nz, .t31_fast_ok
    ld a, c
    cp 3
    jp c, .t31_fail

.t31_fast_ok:
    ; Slow: the start-up delay outlasts the harness hold.
    ld hl, KM_SET_SPEED
    ld (userf_dw), hl
    ld hl, 0xFA01               ; H = delay 250 scans, L = rate 1
    call userf_trampoline

    ld de, msg_t31b
    ld c, 9
    call BDOS

.t31_slow_wait:
    ld c, 6
    ld e, 0xFF
    call BDOS
    or a
    jr z, .t31_slow_wait

    ld bc, 1
    ld de, 2000
.t31_slow_loop:
    push bc
    push de
    ld c, 6
    ld e, 0xFF
    call BDOS
    pop de
    pop bc
    or a
    jr z, .t31_slow_miss
    inc bc
    ld de, 2000
    jr .t31_slow_loop
.t31_slow_miss:
    dec de
    ld a, d
    or e
    jr nz, .t31_slow_loop

    ; Exactly one character: no repeat inside the hold.
    ld a, b
    or a
    jp nz, .t31_fail
    ld a, c
    cp 1
    jp nz, .t31_fail

    ; Leave 0/0 (256 scans) as test 27 did, for the smoke read-back.
    ld hl, KM_SET_SPEED
    ld (userf_dw), hl
    ld hl, 0x0000
    call userf_trampoline

    ld de, msg_t31ok
    jr .t31_print
.t31_fail:
    ld de, msg_fail
.t31_print:
    call verdict

    ; === Test 32: DD_FORMAT rejects bad banks and unfitted units ===
    ; These return before any FDC access, so this runs on the boot disk.
    ld de, msg_t32
    ld c, 9
    call BDOS
    ld a, (ours)
    or a
    jp nz, .t32_go
    ld de, msg_skip
    jp .t32_print
.t32_go:

    ld hl, DD_FORMAT
    ld (userf_dw), hl

    ; Bank 1 but the XDPB is below C000h -> A = 9 (test 9 covers bank 0).
    LD_BC_UNIT 1
    ld de, 0x26E5
    ld hl, 0xD520
    ld ix, 0xB000
    call userf_trampoline
    jp c, .t32_fail
    cp 9
    jp nz, .t32_fail

    ; The sector calls refuse the same things, and bank 0.
    ld hl, t32_calls
    ld b, 3
.t32_next:
    push bc
    ld e, (hl)
    inc hl
    ld d, 0
    ld (userf_dw), de
    push hl
    ld ix, 0xD200
    ld b, 0                     ; bank 0
    call .t32_call
    jr c, .t32_drop
    cp 9
    jr nz, .t32_drop
    ld ix, 0xB000               ; XDPB in the TPA
    ld b, 1
    call .t32_call
    jr c, .t32_drop
    cp 9
    jr nz, .t32_drop
    ld ix, 0xD200
    ld bc, 0x0102               ; unit 2
    call .t32_unit
    jr c, .t32_drop
    or a
    jr nz, .t32_drop
    pop hl
    pop bc
    djnz .t32_next

    ld hl, XB_UNKNOWN           ; an entry that does not exist
    ld (userf_dw), hl
    xor a
    call userf_trampoline
    cp 0xFF
    jp nz, .t32_fail
    ld hl, DD_FORMAT
    ld (userf_dw), hl

    ; Unit 2 is not fitted -> A = 0.  (Units 0 and 1 are addressed; the
    ; FDC reports whether a drive is actually there.)
    ld bc, 0x0102
    ld de, 0x26E5
    ld hl, 0xD520
    ld ix, 0xD220
    call userf_trampoline
    jp c, .t32_fail
    or a
    jp nz, .t32_fail

    ld de, msg_ok
    jr .t32_print
.t32_call:                      ; bank B, the drive under test
    ld a, (unit)
    ld c, a
.t32_unit:
    ld de, 0
    ld hl, 0xD300
    jp userf_trampoline
.t32_drop:
    pop hl
    pop bc
.t32_fail:
    ld de, msg_fail
.t32_print:
    call verdict

    ; === Test 33: ESC X viewport and TE_ASK ===
    ; The marker is printed after the viewport is restored: text written
    ; inside the small viewport would not sit next to it on screen.
    ; Home the cursor while the viewport is still the whole screen.
    ld a, 0x1B
    call t33_put
    ld a, 'Y'
    call t33_put
    ld a, 32
    call t33_put
    ld a, 32
    call t33_put

    ; ESC X top=2 left=3 height=4 width=10
    ld a, 0x1B
    call t33_put
    ld a, 'X'
    call t33_put
    ld a, 2 + 32
    call t33_put
    ld a, 3 + 32
    call t33_put
    ld a, (4 - 1) + 32
    call t33_put
    ld a, (10 - 1) + 32
    call t33_put

    ld hl, TE_ASK
    ld (userf_dw), hl
    call userf_trampoline
    push hl
    push de
    push bc

    ; Put the whole screen back before anything is judged or printed.
    ld a, 0x1B
    call t33_put
    ld a, 'X'
    call t33_put
    ld a, 32
    call t33_put
    ld a, 32
    call t33_put
    ld a, (res_h)
    add a, 31                   ; height - 1 + 32
    call t33_put
    ld a, (res_w)
    add a, 31
    call t33_put

    ; Back on the full screen: park the cursor at the bottom so the result
    ; does not overwrite rows near the top (the expanded viewport keeps the
    ; cursor at the same absolute position, which is correct but here sits
    ; at the top of the screen).
    ld a, 0x1B
    call t33_put
    ld a, 'Y'
    call t33_put
    ld a, (res_h)
    add a, 30                   ; the last row but one
    call t33_put
    ld a, 32
    call t33_put

    ld de, msg_t33
    ld c, 9
    call BDOS

    ; B=2 C=3 D=3 E=9, cursor clamped to H=0 L=0
    pop hl
    ld bc, 0x0203
    or a
    sbc hl, bc
    pop hl                      ; the size
    pop de                      ; the cursor
    jr nz, .t33_fail
    ld a, d
    or e
    jr nz, .t33_fail
    ld de, 0x0309
    sbc hl, de
    jr nz, .t33_fail
    ld de, msg_ok
    jr .t33_print
.t33_fail:
    ld de, msg_fail
.t33_print:
    call verdict

    ; ------------------------------------------------------------------
    ; Test 34: DEVTBL returns a table a TPA program can actually READ.
    ; The table must live in common memory: bank 4 is not mapped in mode 0,
    ; so a bank-4 table would read as garbage here.
    ; ------------------------------------------------------------------
    ld de, msg_t34
    ld c, 9
    call BDOS

    ; BIOS function 20 = DEVTBL, at bios_base + 20*3.
    ld hl, (0x0001)             ; page zero WBOOT vector = bios_visible + 3
    dec hl
    dec hl
    dec hl                      ; HL = bios_visible (BIOS base)
    ld de, 20 * 3
    add hl, de                  ; HL = DEVTBL entry
    ld (t34_call + 1), hl
t34_call:
    call 0                      ; target written above
    ld a, h
    or l
    jr z, t34_fail             ; null table

    ; HL now points at the table in common memory.  Check it is real data
    ; and not a bank-4 address we cannot see (a 16-bit compare, not just the
    ; high byte: the table at FFD3 has high byte FF).
    ; The common area starts at the TPA top, the high byte of the BDOS entry
    ; at 0006h (F600h here, F400h on Locomotive's CP/M Plus).
    push hl
    ld de, (0x0006)
    ld e, 0
    or a
    sbc hl, de
    pop hl
    jr c, t34_fail              ; below common memory
    ; The +3's three devices, in Locomotive's order and names: CRT, LPT, SIO,
    ; each a 6-byte space-padded name + mode + baud code, then the terminator.
    ld (t34_start), hl
    ld de, t34_names
    ld b, 3
t34_ent:
    push bc
    ld b, 6
t34_cmp:
    ld a, (de)
    cp (hl)
    jr nz, t34_name_bad
    inc de
    inc hl
    djnz t34_cmp
    inc hl
    inc hl                      ; skip the mode and baud bytes
    pop bc
    djnz t34_ent
    ld a, (hl)
    or a
    jr nz, t34_fail             ; a fourth device
    ld hl, (t34_start)
    jr t34_names_ok
t34_name_bad:
    pop bc
    jr t34_fail
t34_names_ok:

    ; Walk to the terminator to prove the table parses: 6 name + 1 mode +
    ; 1 baud = 8 bytes per entry.
t34_walk:
    ld a, (hl)
    or a
    jr z, t34_ok               ; found the zero terminator
    ld de, 8
    add hl, de
    ; Bail out if we run past the top of memory.
    ld a, h
    or a
    jr nz, t34_walk
    jr t34_fail
t34_ok:
    ld de, msg_ok
    jr t34_print
t34_fail:
    ld de, msg_fail
t34_print:
    call verdict

    ; === Done ===
    ; Wait for a key before cleaning up: the smoke runner reads the
    ; KM_SET_KEY/KM_SET_EXPAND state this test deliberately leaves behind,
    ; then presses a key; a direct user run gets the same cleanup on the
    ; keypress that dismisses DONE.
    ld de, msg_failures
    ld c, 9
    call BDOS
    ld a, (failures)
    call print_dec
    ld de, msg_done
    ld c, 9
    call BDOS

.done_wait:
    ld c, 6                     ; direct console input
    ld e, 0xFF
    call BDOS
    or a
    jr z, .done_wait

    ; Undo the keyboard overrides and motor state this test leaves behind.
    call xt_cleanup

    ; Locomotive's KM_KT_PUT (test 17) types the tokens into the console, so
    ; read them back out before the CCP prompt would show them.
.drain_keys:
    ld c, 6                     ; direct console input
    ld e, 0xFF
    call BDOS
    or a
    jr nz, .drain_keys

    rst 0


; ============================================================
; xt_cleanup — undo the keyboard overrides and motor state
;   XTETEST changes live bank-6/bank-4 state that a warm boot does not
;   reset: the KM_SET_KEY entries from tests 19b/25, the KM_SET_EXPAND
;   slots from 20/26, and the motor state left by DD_SETUP's "never turn
;   off" edge value.  Restore them before returning to the CCP so a direct
;   run leaves normal typing and no spinning drive.
; ============================================================
xt_cleanup:
    ld hl, KM_SET_KEY
    ld (userf_dw), hl

    ; Key 1, if test 19 failed; key 2 CAPS (test 19b/25).
    ld bc, 0xFF01
    ld de, 0x0100
    call userf_trampoline
    ld bc, 0xFF02
    ld de, 0x0200
    call userf_trampoline
    ; Key 3 SYMB, key 4 EXTEND.
    ld bc, 0xFF03
    ld de, 0x0400
    call userf_trampoline
    ld bc, 0xFF04
    ld de, 0x0800
    call userf_trampoline
    ; Key 5 CAPS, SYMB and EXTEND.
    ld bc, 0xFF05
    ld de, 0x0200
    call userf_trampoline
    ld de, 0x0400
    call userf_trampoline
    ld de, 0x0800
    call userf_trampoline
    ; Key 6 CAPS and boundary key 39 CAPS.
    ld bc, 0xFF06
    ld de, 0x0200
    call userf_trampoline
    ld bc, 0xFF27
    ld de, 0x0200
    call userf_trampoline

    ; Empty the expansion slots tests 20 and 26 filled.
    ld hl, KM_SET_EXPAND
    ld (userf_dw), hl
    ld hl, 0xDD20
    ld bc, 0x8500
    call userf_trampoline
    ld hl, 0xDD20
    ld bc, 0x9E00
    call userf_trampoline

    ; The key repeat, the status line and the console mode.
    ld hl, KM_SET_SPEED
    ld (userf_dw), hl
    ld hl, 0x1903               ; 25 scans, then every 3
    call userf_trampoline
    ld hl, TE_STL_ON_OFF
    ld (userf_dw), hl
    ld a, (stl_was)
    call userf_trampoline
    ld de, (conmode_was)
    ld c, 109
    call BDOS

    ; Restore the disc timings, then stop the motor.  Test 30
    ; deliberately left motor-off = 0 ("never") for the smoke to read; if
    ; that stayed in memory, the first warm-boot disk access would arm a
    ; zero countdown and the drive would spin forever.
    ld hl, dd_setup_defaults
    ld de, 0xD600
    ld bc, 7
    ldir
    ld a, (ours)
    or a
    jr z, .timings
    ld a, 10                    ; this system starts with 1 second
    ld (0xD601), a
.timings:
    ld hl, DD_SETUP
    ld (userf_dw), hl
    ld hl, 0xD600
    call userf_trampoline

    ; Stop the drive motor.
    ld hl, DD_OFF_MOTOR
    ld (userf_dw), hl
    jp userf_trampoline


; ============================================================
; USERF trampoline — self-modifying code
; ============================================================
t33_put:
    ld e, a
    ld c, 2
    call BDOS
    ret

userf_trampoline:
    call 0                      ; Patched to USERF address (3 bytes)
userf_dw:
    dw 0                        ; Target address patched per call
    ret


; ============================================================
; Shared helpers
; ============================================================
; verdict - print the message DE and count it if it is msg_fail
verdict:
    ld hl, msg_fail
    or a
    sbc hl, de
    jr nz, .print
    ld hl, failures
    inc (hl)
.print:
    ld c, 9
    jp BDOS

; print_ask - the size and cursor test 2 was given
print_ask:
    ld a, (res_w)
    call print_dec
    ld e, 'x'
    ld c, 2
    call BDOS
    ld a, (res_h)
    call print_dec
    ld e, ' '
    ld c, 2
    call BDOS
    ld a, (res_cursor + 1)
    call print_dec
    ld e, ','
    ld c, 2
    call BDOS
    ld a, (res_cursor)
    call print_dec
    ld de, msg_crlf
    ld c, 9
    jp BDOS

; check_attr - has the last line printed attribute B?  How a colour is shown
; is the terminal's own choice, so this is checked on our system only.
;   Out: A = 1 yes, 0 no, 2 not checked
check_attr:
    ld a, (ours)
    or a
    ld a, 2
    ret z
    ld c, 1                     ; the line above the cursor
    call read_attr
    ld a, 1
    ret z
    xor a
    ret

; reset_attr - Out: A = 0 if the cursor's line has attribute B
reset_attr:
    ld c, 0
    call read_attr
    ld a, 0
    ret z
    inc a
    ret

; read_attr - compare the attribute of a cell with B.  The colour lines are
; 18 characters long and cover cell 8 at every width; the reset line is
; looked at in cell 1.
;   In: B = attribute, C = lines above the cursor
;   Out: Z = the same
read_attr:
    push bc
    ld hl, attr_code
    ld de, 0xD000
    ld bc, attr_code_end - attr_code
    ldir
    ld hl, TE_ASK
    ld (userf_dw), hl
    call userf_trampoline
    pop bc
    push bc
    ld a, h
    sub c
    ld l, a
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld de, 0x5801
    ld a, c
    or a
    jr z, .cell
    ld de, 0x5808
.cell:
    add hl, de
    ld de, SCR_RUN_ROUTINE
    ld (userf_dw), de
    ld bc, 0xD000
    call userf_trampoline       ; E = the attribute
    pop bc
    ld a, e
    cp b
    ret
attr_code:
    ld e, (hl)
    ret
attr_code_end:

; regs_kept - call HL with every register set; Z = all came back, carry too
regs_kept:
    ld (userf_dw), hl
    ld bc, 0x1234
    ld de, 0x5678
    ld hl, 0x9ABC
    ld a, 0x5A
    scf
    call userf_trampoline
    push hl
    push de
    push bc
    push af
    ld hl, 0
    add hl, sp
    ld a, (hl)                  ; F
    cpl
    and 1                       ; 0 if carry is still set
    ld c, a
    inc hl
    ld de, .want
    ld b, 7
.next:
    ld a, (de)
    xor (hl)
    or c
    ld c, a
    inc hl
    inc de
    djnz .next
    ld sp, hl                   ; past the four saved pairs
    or a
    ret
.want:
    db 0x5A, 0x34, 0x12, 0x78, 0x56, 0xBC, 0x9A

; seek_and_ask - DD_L_SEEK to track D, then a raw READ ID must name it
;   Out: Z = the head is there.  The motor must be on
seek_and_ask:
    push de
    ld hl, DD_L_SEEK
    ld (userf_dw), hl
    LD_BC_UNIT 0
    ld ix, 0xD200
    call userf_trampoline
    jr nc, .failed
    ld hl, lread_id_pb
    ld de, 0xD900
    ld bc, 8
    ldir
    ld hl, DD_L_READ
    ld (userf_dw), hl
    call raw_go
    jr nz, .failed
    inc hl                      ; ST1 -> ST2 -> C
    inc hl
    pop de
    ld a, (hl)
    cp d
    ret
.failed:
    pop de
    or 1
    ret

; raw_cmd - run the 15-byte parameter block HL with entry DE
; raw_go - run the block already at D900h with the entry already set
;   Out: Z = seven result bytes and no error in ST0/ST1; HL -> ST1
raw_cmd:
    ld (userf_dw), de
    ld de, 0xD900
    ld bc, 15
    ldir
raw_go:
    ld hl, 0xD900
    call userf_trampoline
    ld a, (hl)
    cp 7
    ret nz
    inc hl
    bit 7, (hl)                 ; ST0: not ready or invalid command
    ret nz
    inc hl
    ld a, (hl)
    and ST1_ERRORS
    ret

; sector_d300 - entry HL on logical track D, sector E, with D300h
;   DD_READ_SECTOR finds the buffer wiped.  Out: carry as the entry leaves it
sector_d300:
    ld (userf_dw), hl
    ld a, l
    cp DD_READ_SECTOR & 0xFF
    jr nz, .go
    push de
    call wipe_d300
    pop de
.go:
    LD_BC_UNIT 1
    ld hl, 0xD300
    ld ix, 0xD200
    jp userf_trampoline

; wipe_d300 - fill the sector buffer so a read that delivers nothing shows
; wipe - the same for BC bytes at HL
wipe_d300:
    ld hl, 0xD300
    ld bc, 512
wipe:
    ld (hl), WIPE
    inc hl
    dec bc
    ld a, b
    or c
    jr nz, wipe
    ret

; invert_d300 - complement the sector buffer
invert_d300:
    ld hl, 0xD300
    ld bc, 512
.next:
    ld a, (hl)
    cpl
    ld (hl), a
    inc hl
    dec bc
    ld a, b
    or c
    jr nz, .next
    ret

; same_e000, same_d300 - Z if D300h and E000h (or DE) hold the same sector
same_e000:
    ld de, 0xE000
same_d300:
    ld hl, 0xD300
    ld bc, 512
.next:
    ld a, (de)
    cp (hl)
    ret nz
    inc hl
    inc de
    dec bc
    ld a, b
    or c
    jr nz, .next
    ret

; is_filler - Z if the sector buffer is all FILLER
is_filler:
    ld hl, 0xD300
    ld bc, 512
.next:
    ld a, (hl)
    cp FILLER
    ret nz
    inc hl
    dec bc
    ld a, b
    or c
    jr nz, .next
    ret


; ============================================================
; logical_geom — physical cylinder and head for a logical track
;   In:  A = logical track, XDPB in D200h
;   Out: A = cylinder, B = head
;   Clobbers: AF, B
;
; XDPB sidedness byte at +17: 0 = single sided, 1 = alternating sides
; (head = track & 1, cylinder = track / 2).
; ============================================================
logical_geom:
    ld b, 0                     ; head 0 for a single-sided disk
    ld c, a                     ; keep the logical track
    ld a, (0xD200 + 17)
    or a
    ld a, c
    ret z
    ld b, a
    and 1
    ld b, a                     ; head = track & 1
    ld a, c
    srl a                       ; cylinder = track / 2
    ret


; ============================================================
; patch_pb — point a DD_L_READ/DD_L_WRITE parameter block at the
; physical geometry in t10_cyl / t10_head.
;   In:  HL = parameter block (1 count, 2 buffer, 2 length, 1 cmdlen,
;        then the FDC command bytes: opcode, unit/head, C, H, R, ...)
;   Out: nothing
;   Clobbers: AF, DE, HL
; ============================================================
patch_pb:
    ld de, 7
    add hl, de                  ; -> unit/head byte (count, buf, len, cmdlen, opcode)
    ld a, (t10_head)
    rlca
    rlca
    and 0x04                    ; HD in bit 2
    ld b, a
    ld a, (unit)
    or b                        ; US0/US1 = the drive under test
    ld (hl), a
    inc hl
    ld a, (t10_cyl)
    ld (hl), a                  ; C
    inc hl
    ld a, (t10_head)
    ld (hl), a                  ; H
    ret


; ============================================================
; patch_pb_units — put the drive under test into every raw command block
;   The blocks that patch_pb handles get it there too; the rest are only
;   patched here.  Clobbers: AF, B, DE, HL
; ============================================================
patch_pb_units:
    ld hl, pb_list
    ld b, pb_count
.next:
    ld e, (hl)
    inc hl
    ld d, (hl)
    inc hl
    push hl
    ex de, hl
    ld de, 7                    ; count, buffer, length, cmdlen, opcode
    add hl, de                  ; -> unit/head byte
    ld a, (unit)
    or (hl)
    ld (hl), a
    pop hl
    djnz .next
    ret

pb_list:
    dw lread_id_pb, lread_data_pb, lread_multi_pb, lread_one_pb
    dw lread_bank0_pb, lread_bad_pb, lwrite_bank0_pb, lwrite_data_pb
pb_count    equ 8

; ============================================================
; check_boot_spec — verify the AMSDOS disc spec in the D300h boot
; sector for one of the layouts this system builds.
;   In:  D300h = boot sector image
;   Out: Z = recognised layout, NZ = not
;   Clobbers: AF, HL
;
;   180K +3 SS:     00 00 28 09 02 01 03 02 2A 52
;   720K PCW DS/DD: 03 01 50 09 02 01 04 02 2A 52
; ============================================================
check_boot_spec:
    ld hl, 0xD303
    ld a, (hl)                  ; sectors per track
    cp 9
    jr nz, .cbs_bad
    inc hl
    ld a, (hl)                  ; sector size code (2 = 512)
    cp 2
    jr nz, .cbs_bad
    inc hl
    ld a, (hl)                  ; reserved tracks
    cp 1
    jr nz, .cbs_bad
    inc hl
    inc hl                      ; skip the block-size code
    ld a, (hl)                  ; directory blocks
    cp 2
    jr nz, .cbs_bad
    inc hl
    ld a, (hl)                  ; gap 2Ah
    cp 0x2A
    jr nz, .cbs_bad
    inc hl
    ld a, (hl)                  ; gap 52h
    cp 0x52
    jr nz, .cbs_bad
    ; The layouts differ in disc type, arrangement, tracks and block size.
    ld a, (0xD300)
    cp 0
    jr z, .cbs_type0
    cp 3
    jr nz, .cbs_bad
    ld a, (0xD301)
    cp 1                        ; alternating sides
    jr nz, .cbs_bad
    ld a, (0xD302)
    cp 80
    jr nz, .cbs_bad
    ld a, (0xD306)
    cp 4                        ; 2K blocks
    jr nz, .cbs_bad
    xor a                       ; Z = recognised
    ret
.cbs_type0:
    ld a, (0xD301)
    or a                        ; single sided
    jr nz, .cbs_bad
    ld a, (0xD302)
    cp 40
    jr nz, .cbs_bad
    ld a, (0xD306)
    cp 3                        ; 1K blocks
    jr nz, .cbs_bad
    xor a                       ; Z = recognised
    ret
.cbs_bad:
    or 1                        ; NZ
    ret


; ============================================================
; Test 7 font callbacks — exercise the copies without a third-party COM.
;   In:       userf_dw = SCR_RUN_ROUTINE
;   Out:      Z if a partial copy crossed the 32/51 boundary correctly
;   Clobbers: AF, BC, DE, HL, IX, IY, C000-D00F and E000-EFFF
test_font_callbacks:
    ld hl, .pair
    ld de, 0xD001
    ld bc, .pair_end - .pair
    ldir
    ld bc, 0xD001
    call userf_trampoline       ; read both fonts into C000-CFFF
    ld hl, 0xC000
    ld de, 0xE000
    ld bc, 4096
    ldir                        ; keep a copy for restoration

    ld hl, .partial
    ld de, 0xC000
    ld bc, .partial_end - .partial
    ldir
    ld hl, 0xE000
    ld de, 0xC080
    ld bc, 2064
    ldir
    ; Change the last wide byte, the first narrow byte and one beyond
    ; the requested range. Only the first two should be installed.
    ld hl, 0xC87F
    call .invert
    inc hl
    call .invert
    ld hl, 0xC888
    call .invert
    ld bc, 0xC000
    call userf_trampoline
    ld bc, 0xD001
    call userf_trampoline
    ld a, (0xE7FF)
    cpl
    ld hl, 0xC7FF
    cp (hl)
    jr nz, .restore
    ld a, (0xE800)
    cpl
    inc hl
    cp (hl)
    jr nz, .restore
    ld a, (0xE808)
    ld hl, 0xC808
    cp (hl)
.restore:
    push af
    ld hl, 0xE000
    ld de, 0xC000
    ld bc, 4096
    ldir
    xor a
    ld (0xD00B), a              ; NOP selects install
    ld bc, 0xD001
    call userf_trampoline
    pop af
    ret
.invert:
    ld a, (hl)
    cpl
    ld (hl), a
    ret

    ; SCR_RUN_ROUTINE fixtures at D001h and C000h respectively.
.pair:
    push bc
    ld bc, 4096
    ld de, 0x3000
    ld hl, 0xC000
    ex de, hl
    ldir
    pop bc
    ret
.pair_end:
.partial:
    ld bc, 2056
    ld de, 0x3000
    ld hl, 0xC080
    ldir
    ret
.partial_end:


; ============================================================
; srr_code — copied to D000h and run by SCR_RUN_ROUTINE
;   In:  DE=1111h, HL=2222h, IX=3333h, IY=4444h
;   Out: DE=1234h, HL=5678h, IX=9ABCh, IY=DEF0h
;   Writes 5Ah to the screen attribute at 5AFFh (bank 5) and 1 to
;   D100h when every input matched.  Only relative jumps are used, so
;   the block is position-independent.
; ============================================================
srr_code:
    ld a, e
    cp 0x11
    jr nz, .srr_ret
    ld a, d
    cp 0x11
    jr nz, .srr_ret
    ld a, l
    cp 0x22
    jr nz, .srr_ret
    ld a, h
    cp 0x22
    jr nz, .srr_ret
    push ix
    pop bc
    ld a, b
    cp 0x33
    jr nz, .srr_ret
    ld a, c
    cp 0x33
    jr nz, .srr_ret
    push iy
    pop bc
    ld a, b
    cp 0x44
    jr nz, .srr_ret
    ld a, c
    cp 0x44
    jr nz, .srr_ret
    ld a, 0x5A
    ld (0x5AFF), a             ; bottom-right attribute (bank 5)
    ld a, 1
    ld (0xD100), a
.srr_ret:
    ld de, 0x1234
    ld hl, 0x5678
    ld ix, 0x9ABC
    ld iy, 0xDEF0
    ret
srr_code_end:


; ============================================================
; print_dec — Print A as 2-digit decimal (0-99)
;   In:  A = value
;   Clobbers: AF, BC, DE
; ============================================================
print_dec:
    ld b, 0
.tens:
    cp 10
    jr c, .units
    sub 10
    inc b
    jr .tens
.units:
    push af
    ld a, b
    add a, '0'
    ld e, a
    ld c, 2
    call BDOS
    pop af
    add a, '0'
    ld e, a
    ld c, 2
    call BDOS
    ret


; ============================================================
; Result storage
; ============================================================
res_w: db 0
res_h: db 0
res_cursor: dw 0                ; column, row
stl_was: db 0                   ; the status line, FFh = on
conmode_was: dw 0
failures: db 0
fmt_signature: db "FMT!"
t13_formats: db 40, 0x01, 40, 0x41, 40, 0xC1, 80, 0x01
t32_calls: db DD_READ_SECTOR, DD_WRITE, DD_CHECK_SECTOR
; result (0 fail, 1 OK, 2 not checked) and label of the tests before the reset
early_results:
r_ask:   db 0
    dw msg_r2
r_ink:   db 0
    dw msg_r3
r_flash: db 0
    dw msg_r3b
r_stl:   db 0
    dw msg_r4
    db 0
    dw 0
unit:  db 0
ours:  db 0                     ; 1 = this is our CP/M 3
t8_ok: db 0
t9_ok: db 0
t14_ok: db 0
t15_ok: db 0
t10_cyl:  db 0
t10_head: db 0
t28_ok: db 0
dd_setup_defaults: db 10, 50, 175, 30, 12, 15, 3
dd_l_spec: db 0, 0, 40, 9, 2, 1, 3, 2, 42, 82

lread_id_pb:
    db 1
    dw 0xD300
    dw 0
    db 2
    db 0x4A, 0x00
lread_data_pb:
    db 1
    dw 0xD300
    dw 512
    db 9
    db 0x46, 0x00, 0x00, 0x00, 0x01, 0x02, 0x01, 0x2A, 0xFF
setup_pb_edge: db 10, 0, 175, 30, 0, 15, 0xFF
bad_specs:
    db 4, 0, 40, 9, 2, 1, 3, 2, 42, 82    ; bad disc type
    db 0, 3, 40, 9, 2, 1, 3, 2, 42, 82    ; bad arrangement
    db 0, 0, 0, 9, 2, 1, 3, 2, 42, 82     ; zero tracks
    db 0, 0, 40, 0, 2, 1, 3, 2, 42, 82    ; zero sectors
    db 0, 0, 40, 9, 3, 1, 3, 2, 42, 82    ; bad sector size
    db 0, 0, 40, 9, 2, 1, 8, 2, 42, 82    ; bad block size
    db 0, 0, 40, 9, 2, 1, 3, 0, 42, 82    ; zero directory blocks
    db 0, 0, 40, 9, 2, 1, 3, 17, 42, 82   ; too many directory blocks
lread_multi_pb:
    db 1
    dw 0xD400
    dw 1024
    db 9
    db 0x46, 0x00, 0x00, 0x00, 0x01, 0x02, 0x02, 0x2A, 0xFF
lread_one_pb:
    db 1
    dw 0xE000
    dw 512
    db 9
    db 0x46, 0x00, 0x00, 0x00, 0x02, 0x02, 0x02, 0x2A, 0xFF
lread_bank0_pb:
    db 0
    dw 0xD400
    dw 1024
    db 9
    db 0x46, 0x00, 0x00, 0x00, 0x01, 0x02, 0x02, 0x2A, 0xFF
lread_bad_pb:
    db 1
    dw 0xD400
    dw 0
    db 9
    db 0x46, 0x00, 0x00, 0x00, 0x14, 0x02, 0x14, 0x2A, 0xFF
lwrite_bank0_pb:
    db 0
    dw 0xD400
    dw 512
    db 9
    db 0x45, 0x00, 0x00, 0x00, 0x01, 0x02, 0x01, 0x2A, 0xFF
fmtwrite_multi_pb:
    db 1
    dw 0xC000
    dw 1024
    db 9
    db 0x45, 0x00, 0x26, 0x00, 0x01, 0x02, 0x02, 0x2A, 0xFF
fmtread1_pb:
    db 1
    dw 0xD300
    dw 512
    db 9
    db 0x46, 0x00, 0x26, 0x00, 0x01, 0x02, 0x01, 0x2A, 0xFF
fmtread2_pb:
    db 1
    dw 0xD300
    dw 512
    db 9
    db 0x46, 0x00, 0x26, 0x00, 0x02, 0x02, 0x02, 0x2A, 0xFF
lwrite_data_pb:
    db 1
    dw 0xD300
    dw 512
    db 9
    db 0x45, 0x00, 0x00, 0x00, 0x01, 0x02, 0x01, 0x2A, 0xFF


; ============================================================
; Messages
; ============================================================
msg_header: db "XTE-TEST", 0x0D, 0x0A, '$'
msg_unit:   db "Run XTETEST from A: or B:", 0x0D, 0x0A, '$'
msg_80:     db "Leave 24x80 first: SET24X80 OFF", 0x0D, 0x0A, '$'
msg_memory: db "Not enough memory", 0x0D, 0x0A, '$'
msg_failures: db 0x0D, 0x0A, "Failures: ", '$'
msg_r2:     db "2.TE_ASK..", '$'
msg_r3:     db "3.INK..", '$'
msg_r3b:    db "3b.FLASH..", '$'
msg_r4:     db "4.STL..", '$'
msg_skip:   db "SKIP", 0x0D, 0x0A, '$'
msg_t1:     db "1.BORDER red..", '$'
msg_t2:     db "2.TE_ASK:", '$'
msg_t3:     db "3.INK..", '$'
msg_t4:     db "4.STL_ASK:", '$'
msg_t5:     db 0x0D, 0x0A, "5.BORDER blue..", '$'
msg_t5b:    db "5b.SPEED..", '$'
msg_t6:     db "6.RESET..", '$'
msg_t7:     db "7.RUN..", '$'
msg_t8:     db 0x0D, 0x0A, "8.DISK..", '$'
msg_t9:     db 0x0D, 0x0A, "9.RW..", '$'
msg_t10:    db 0x0D, 0x0A, "10.FMT..", '$'
msg_t11:    db 0x0D, 0x0A, "11.SETUP..", '$'
msg_t12:    db 0x0D, 0x0A, "12.DPB..", '$'
msg_t13:    db 0x0D, 0x0A, "13.XDPB..", '$'
msg_t14:    db 0x0D, 0x0A, "14.LREAD..", '$'
msg_t15:    db 0x0D, 0x0A, "15.LWRITE..", '$'
msg_t16:    db 0x0D, 0x0A, "16.KMSPD..", '$'
msg_t17:    db 0x0D, 0x0A, "17.KTPUT..", '$'
msg_t18:    db 0x0D, 0x0A, "18.KTGET..", '$'
msg_t19:    db 0x0D, 0x0A, "Press Z"
msg_t19_ask equ $ - msg_t19
    db 0x0D, 0x0A, "19.KTAB..", '$'
msg_t19c:   db 0x0D, 0x0A, "Press CAPS+X", 0x0D, 0x0A, "19.CAPS..", '$'
msg_t20:    db 0x0D, 0x0A, "20.EXP..", '$'
msg_t21:    db 0x0D, 0x0A, "21.CDVER..", '$'
msg_t22:    db 0x0D, 0x0A, "22.CDINFO..", '$'
msg_t23:    db 0x0D, 0x0A, "23.DRIVESTAT..", '$'
msg_t24:    db 0x0D, 0x0A, "24.KTWRAP..", '$'
msg_t25:    db 0x0D, 0x0A, "25.SETKEY..", '$'
msg_t26:    db 0x0D, 0x0A, "26.EXPMAX..", '$'
msg_t27:    db 0x0D, 0x0A, "27.KMZERO..", '$'
msg_t28:    db 0x0D, 0x0A, "28.LREADX..", '$'
msg_t29:    db 0x0D, 0x0A, "29.BADSPEC..", '$'
msg_t30:    db 0x0D, 0x0A, "30.SETUPX..", '$'
msg_t31:    db 0x0D, 0x0A, "Hold A for a second"
msg_t31_ask equ $ - msg_t31
    db 0x0D, 0x0A, "31.KREPEAT..", '$'
msg_t31b:   db 0x0D, 0x0A, "Hold B for a second", 0x0D, 0x0A, "31.SLOWX..", '$'
msg_t31ok:  db 0x0D, 0x0A, "31.KREPEAT..OK", 0x0D, 0x0A, '$'
msg_t32:    db 0x0D, 0x0A, "32.FMTBAD..", '$'
msg_t33:    db 0x0D, 0x0A, "33.VIEWPORT..", '$'
msg_t34:    db 0x0D, 0x0A, "34.DEVTBL..", '$'
t22_fitted: db 0
t34_names:  db "CRT   LPT   SIO   "
t34_start:  dw 0
exp_string: db "HELLO"
exp31:      db "0123456789ABCDEFGHIJKLMNOPQRSTU"
msg_fail:   db "FAIL", 0x0D, 0x0A, '$'
msg_ok:     db "OK", 0x0D, 0x0A, '$'
msg_yellow: db "YELLOW TEXT", 0x0D, 0x0A, '$'
msg_flash:  db "3b.INK..FLASH TEXT", 0x0D, 0x0A, '$'
msg_crlf:   db 0x0D, 0x0A, '$'
msg_done:   db 0x0D, 0x0A, "DONE - press a key", 0x0D, 0x0A, '$'
