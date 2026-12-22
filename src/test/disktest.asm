; DISKTEST.COM — BDOS disk function tester
;
; Tests the disk BDOS functions. Each test prints PASS, FAIL or SKIP, and
; the last line gives the number of failures.
;
; DISKTEST runs everything, DISKTEST n runs one test. T4 and T5 use the file
; T3 leaves, T8 the one from T7, T9 the one from T8 and T13 the one from T12.
;
; The drive it is run from is the one tested (T30 uses B:, T21 and T28 use
; C:). It needs CPM3.SYS and SMOKE.TXT there in user 0, and room for a 25K
; file. Scratch files left by an interrupted run are deleted at the start.
;
; Build: sjasmplus --raw=build/disktest.com src/test/disktest.asm

    ORG 0100h

BDOS    EQU 0005h
FCB1    EQU 005Ch
DMA     EQU 0080h
; 16K scratch buffer for the F44 test, addressed absolutely so it costs no
; image space.  The program ends well below 8000h, so 8000h..BFFFh is free TPA.
t44_buf EQU 8000h

start:
    ; The drive under test is the one this is run from, not always A:.
    ld c, 25                   ; F25: current disc
    call BDOS
    ld (home), a
    ld e, 0xFF                 ; the files under test are in user 0
    ld c, 32
    call BDOS
    ld (start_user), a
    ld e, 0
    ld c, 32
    call BDOS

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

    ; Is there a C:?  F14 returns FFh for a drive that does not exist once
    ; F45 stops the error from ending the program.
    ld e, 0xFF
    ld c, 45
    call BDOS
    ld e, 2
    ld c, 14
    call BDOS
    inc a
    ld (have_c), a             ; 0 = no C:
    call reselect_home
    ld e, 0
    ld c, 45
    call BDOS

    ; Print header
    ld de, msg_hdr
    ld c, 9
    call BDOS

    ; Parse optional test number from command tail (0x0080)
    ; If no arg or 0, run all tests. Otherwise run only that test.
    ld a, (0x0080)             ; Tail length
    or a
    jp z, .run_all             ; No args → run all

    ; Skip leading spaces in tail
    ld hl, 0x0081
.skip_sp:
    ld a, (hl)
    cp ' '
    jr nz, .got_digit
    inc hl
    jr .skip_sp

.got_digit:
    ; Parse 1-2 digit decimal number
    sub '0'
    cp 10
    jp nc, .run_all            ; Not a digit → run all
    ld b, a                    ; B = first digit
    inc hl
    ld a, (hl)
    sub '0'
    cp 10
    jr nc, .single_digit       ; Only one digit
    ; Two digits: B*10 + A
    ld c, a                    ; C = second digit
    ld a, b
    add a, a                   ; ×2
    add a, a                   ; ×4
    add a, b                   ; ×5
    add a, a                   ; ×10
    add a, c                   ; + second digit
    ld b, a
    inc hl
    ld a, (hl)
    sub '0'
    cp 10
    jp c, .run_all             ; three digits: out of range
.single_digit:
    ; B = test number (1-31)
    ld a, b
    or a
    jp z, .run_all
    cp 32
    jp nc, .run_all            ; Out of range → run all
    ; Jump to the specific test via table
    dec a                      ; 0-based index
    add a, a                   ; ×2 (word offsets)
    ld l, a
    ld h, 0
    ld de, .test_table
    add hl, de
    ld a, (hl)
    inc hl
    ld h, (hl)
    ld l, a                    ; HL = test address
    jp (hl)

.test_table:
    dw .run_t1, .run_t2, .run_t3, .run_t4, .run_t5, .run_t6
    dw .run_t7, .run_t8, .run_t9, .run_t10, .run_t11, .run_t12, .run_t13
    dw .run_t14, .run_t15, .run_t16, .run_t17
    dw .run_t18, .run_t19, .run_t20, .run_t21, .run_t22
    dw .run_t23, .run_t24, .run_t25, .run_t26, .run_t27, .run_t28
    dw .run_t29, .run_t30, .run_t31

    ; Single-test runners: run the test then exit
.run_t1:  call test1
    jp done
.run_t2:  call test2
    jp done
.run_t3:  call test3
    jp done
.run_t4:  call test4
    jp done
.run_t5:  call test5
    jp done
.run_t6:  call test6
    jp done
.run_t7:  call test7
    jp done
.run_t8:  call test8
    jp done
.run_t9:  call test9
    jp done
.run_t10: call test10
    jp done
.run_t11: call test11
    jp done
.run_t12: call test12
    jp done
.run_t13: call test13
    jp done
.run_t14: call test14
    jp done
.run_t15: call test15
    jp done
.run_t16: call test16
    jp done
.run_t17: call test17
    jp done
.run_t18: call test18
    jp done
.run_t19: call test19
    jp done
.run_t20: call test20
    jp done
.run_t21: call test21
    jp done
.run_t22: call test22
    jp done
.run_t23: call test23
    jp done
.run_t24: call test24
    jp done
.run_t25: call test25
    jp done
.run_t26: call test26
    jp done
.run_t27: call test27
    jp done
.run_t28: call test28
    jp done
.run_t29: call test29
    jp done
.run_t30: call test30
    jp done
.run_t31: call test31
    jp done

.run_all:
    call wipe_all
    call test1
    call test2
    call test3
    call test4
    call test5
    call test6
    call test7
    call test8
    call test9
    call test10
    call test11
    call test12
    call test13
    call test14
    call test15
    call test16
    call test17
    call test18
    call test19
    call test20
    call test21
    call test22
    call test23
    call test24
    call test25
    call test26
    call test27
    call test28
    call test29
    call test30
    call test31
    jp done

test1:
    ; === T1: Search for CPM3.SYS ===
    ld de, msg_t1
    ld c, 9
    call BDOS

    ; Set up FCB with CPM3.SYS
    call clear_fcb
    ld hl, fn_cpm3
    ld de, FCB1 + 1
    ld bc, 11
    ldir

    ; Reset DMA
    ld de, DMA
    ld c, 26
    call BDOS

    ; Search first
    ld de, FCB1
    ld c, 17
    call BDOS

    ; A = 0-3 if found, 0xFF if not
    cp 0xFF
    jr z, .t1_fail
    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t1_fail:
    jp fail

test2:
    ; === T2: Open SMOKE.TXT and read ===
    ld de, msg_t2
    ld c, 9
    call BDOS

    call clear_fcb
    ld hl, fn_smoke
    ld de, FCB1 + 1
    ld bc, 11
    ldir

    ; Open
    ld de, FCB1
    ld c, 15
    call BDOS
    cp 0xFF
    jr z, .t2_fail

    ; Reset DMA and read
    ld de, DMA
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 20
    call BDOS
    or a
    jr nz, .t2_fail

    ; Check first byte = 'S' (SMOKE OK)
    ld a, (DMA)
    cp 'S'
    jr nz, .t2_fail

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t2_fail:
    jp fail

test3:
    ; === T3: Make, write, close TEST.TMP ===
    ld de, msg_t3
    ld c, 9
    call BDOS

    ld hl, fn_test             ; no leftover, whatever its attributes
    call wipe_name
    ld hl, fn_test
    call set_fcb

    ; Make
    ld de, FCB1
    ld c, 22
    call BDOS
    cp 0xFF
    jr z, .t3_fail

    ; Fill DMA with 'X'
    ld hl, DMA
    ld b, 128
.t3_fill:
    ld (hl), 'X'
    inc hl
    djnz .t3_fill

    ; Set DMA
    ld de, DMA
    ld c, 26
    call BDOS

    ; Write
    ld de, FCB1
    ld c, 21
    call BDOS
    or a
    jr nz, .t3_fail

    ; Close
    ld de, FCB1
    ld c, 16
    call BDOS
    cp 0xFF
    jr z, .t3_fail

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t3_fail:
    jp fail

test4:
    ; === T4: Reopen TEST.TMP and verify ===
    ld de, msg_t4
    ld c, 9
    call BDOS

    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir

    ; Open
    ld de, FCB1
    ld c, 15
    call BDOS
    cp 0xFF
    jr z, .t4_fail

    ; Clear DMA
    ld hl, DMA
    ld b, 128
.t4_clr:
    ld (hl), 0
    inc hl
    djnz .t4_clr

    ; Set DMA and read
    ld de, DMA
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 20
    call BDOS
    or a
    jr nz, .t4_fail

    ; Check data
    ld a, (DMA)
    cp 'X'
    jr nz, .t4_fail
    ld a, (DMA + 127)
    cp 'X'
    jr nz, .t4_fail

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t4_fail:
    jp fail

test5:
    ; === T5: Delete TEST.TMP ===
    ld de, msg_t5
    ld c, 9
    call BDOS

    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir

    ld de, FCB1
    ld c, 19
    call BDOS
    cp 0xFF
    jr z, .t5_fail

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t5_fail:
    jp fail

test6:
    ; === T6: Verify originals still searchable ===
    ld de, msg_t6
    ld c, 9
    call BDOS

    call clear_fcb
    ld hl, fn_cpm3
    ld de, FCB1 + 1
    ld bc, 11
    ldir

    ld de, DMA
    ld c, 26
    call BDOS

    ld de, FCB1
    ld c, 17
    call BDOS
    cp 0xFF
    jr z, .t6_fail

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t6_fail:
    jp fail

test7:
    ; === T7: Make file, write 3 records, close, check file size ===
    ld de, msg_t7
    ld c, 9
    call BDOS

    ; Create TEST.TMP with 3 records
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir

    ; Delete old copy (ignore error)
    ld de, FCB1
    ld c, 19
    call BDOS

    ; Make
    ld de, FCB1
    ld c, 22
    call BDOS
    cp 0xFF
    jp z, .t7_fail

    ; Fill DMA
    ld hl, DMA
    ld b, 128
.t7_f:
    ld (hl), 'Z'
    inc hl
    djnz .t7_f

    ; Write 3 records
    ld de, DMA
    ld c, 26
    call BDOS

    ld b, 3
.t7_wr:
    push bc
    ld de, FCB1
    ld c, 21
    call BDOS
    pop bc
    or a
    jp nz, .t7_fail
    djnz .t7_wr

    ; Close
    ld de, FCB1
    ld c, 16
    call BDOS
    cp 0xFF
    jp z, .t7_fail

    ; Now check file size: F35 sets R0/R1/R2 in FCB to record count
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir

    ld de, FCB1
    ld c, 35               ; F35: Compute File Size
    call BDOS

    ; R0 (FCB+33) should be 3, R1 (FCB+34) should be 0
    ld a, (FCB1 + 33)      ; R0 = low byte of record count
    cp 3
    jp nz, .t7_fail
    ld a, (FCB1 + 34)      ; R1 = high byte
    or a
    jp nz, .t7_fail

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t7_fail:
    jp fail

test8:
    ; === T8: Rename TEST.TMP → TEST2.TMP, verify findable ===
    ld de, msg_t8
    ld c, 9
    call BDOS

    ; F23 rename: FCB byte 0 = drive, bytes 1-11 = old name,
    ;             bytes 17-27 = new name (16 bytes into FCB)
    call clear_fcb
    ; Old name at FCB+1
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ; New name at FCB+17
    ld hl, fn_test2
    ld de, FCB1 + 17
    ld bc, 11
    ldir

    ld de, FCB1
    ld c, 23               ; F23: Rename
    call BDOS
    cp 0xFF
    jr z, .t8_fail

    ; Search for new name — should be found
    call clear_fcb
    ld hl, fn_test2
    ld de, FCB1 + 1
    ld bc, 11
    ldir

    ld de, DMA
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 17
    call BDOS
    cp 0xFF
    jr z, .t8_fail

    ; Search for old name — should NOT be found
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir

    ld de, FCB1
    ld c, 17
    call BDOS
    cp 0xFF
    jr nz, .t8_fail         ; Old name should be gone

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t8_fail:
    jp fail

test9:
    ; === T9: Clean up — delete TEST2.TMP ===
    ld de, msg_t9
    ld c, 9
    call BDOS

    call clear_fcb
    ld hl, fn_test2
    ld de, FCB1 + 1
    ld bc, 11
    ldir

    ld de, FCB1
    ld c, 19
    call BDOS
    cp 0xFF
    jr z, .t9_fail

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t9_fail:
    jp fail

test10:
    ; === T10: F46 Get Free Space ===
    ; The count must be non-zero, drop by one block (8 records) after
    ; writing eight records, and return to the original value after the
    ; file is deleted.
    ld de, msg_t10
    ld c, 9
    call BDOS

    ld de, DMA
    ld c, 26
    call BDOS

    ld hl, fn_test
    call delete_name

    ld a, (home)
    ld e, a                    ; the drive under test
    ld c, 46
    call BDOS
    or a
    jp nz, .t10_fail
    ld hl, (DMA)
    ld (t10_before), hl
    ld a, h
    or l
    jp z, .t10_fail            ; free space must be non-zero

    ; Create TEST.TMP and write one data block's worth of records.  The
    ; block size depends on the format (8 records on a 1K-block +3 disk,
    ; 16 on a 2K-block 720K disk), so take 1 << BSH from the DPB rather
    ; than assuming 8.
    call get_bsh
    ld hl, 1
    ld b, a
.t10_blk:
    add hl, hl
    djnz .t10_blk
    ld a, l
    ld (t10_recs), a
    ld (t10_recs + 1), a

    ld hl, fn_test
    call set_fcb
    ld de, FCB1
    ld c, 22                   ; make
    call BDOS
    cp 0xFF
    jp z, .t10_fail

    ld de, DMA
    ld c, 26
    call BDOS
    ld a, (t10_recs)
    ld b, a
.t10_wr:
    push bc
    ld hl, DMA
    ld (hl), 0x5A
    ld de, FCB1
    ld c, 21                   ; write sequential
    call BDOS
    pop bc
    or a
    jp nz, .t10_fail
    djnz .t10_wr

    ld de, FCB1
    ld c, 16                   ; close
    call BDOS

    ld de, DMA
    ld c, 26
    call BDOS
    ld a, (home)
    ld e, a
    ld c, 46
    call BDOS
    or a
    jp nz, .t10_fail
    ld hl, (t10_before)
    ld a, (t10_recs)
    ld e, a
    ld d, 0
    or a
    sbc hl, de
    ld de, (DMA)
    ld a, h
    cp d
    jp nz, .t10_fail
    ld a, l
    cp e
    jp nz, .t10_fail

    ; Delete it and expect the original count back.
    ld hl, fn_test
    call delete_name
    ld de, DMA
    ld c, 26
    call BDOS
    ld a, (home)
    ld e, a
    ld c, 46
    call BDOS
    or a
    jp nz, .t10_fail
    ld hl, (t10_before)
    ld de, (DMA)
    ld a, h
    cp d
    jp nz, .t10_fail
    ld a, l
    cp e
    jp nz, .t10_fail

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t10_fail:
    ld hl, fn_test
    call delete_name
    jp fail

test11:
    ; === T11: Random write + random read ===
    ; Create TEST.TMP, write record 5 with 'A', record 0 with 'B',
    ; then random-read record 5 (expect 'A'), record 0 (expect 'B')
    ld de, msg_t11
    ld c, 9
    call BDOS

    ld hl, fn_test             ; no leftover, whatever its attributes
    call wipe_name

    ; Make
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ld de, FCB1
    ld c, 22
    call BDOS
    cp 0xFF
    jp z, .t11_fail

    ; --- Write record 5 with 'A' ---
    ; Fill DMA with 'A'
    ld hl, DMA
    ld b, 128
.t11_fa:
    ld (hl), 'A'
    inc hl
    djnz .t11_fa

    ld de, DMA
    ld c, 26
    call BDOS

    ; Set random record to 5: FCB[33]=5, FCB[34]=0, FCB[35]=0
    ld a, 5
    ld (FCB1 + 33), a
    xor a
    ld (FCB1 + 34), a
    ld (FCB1 + 35), a

    ; F34: Write Random
    ld de, FCB1
    ld c, 34
    call BDOS
    or a
    jp nz, .t11_fail

    ; --- Write record 0 with 'B' ---
    ld hl, DMA
    ld b, 128
.t11_fb:
    ld (hl), 'B'
    inc hl
    djnz .t11_fb

    ld de, DMA
    ld c, 26
    call BDOS

    ; Set random record to 0
    xor a
    ld (FCB1 + 33), a
    ld (FCB1 + 34), a
    ld (FCB1 + 35), a

    ld de, FCB1
    ld c, 34
    call BDOS
    or a
    jp nz, .t11_fail

    ; --- Write record 200 with 'C' (second extent, EX=1 CR=72) ---
    ld hl, DMA
    ld b, 128
.t11_fc:
    ld (hl), 'C'
    inc hl
    djnz .t11_fc

    ld de, DMA
    ld c, 26
    call BDOS

    ; R = 200 = EX 1, CR 72.  This must create the EX=1 extent; the old
    ; code wrote into the EX=0 allocation map and lost the record.
    ld a, 200
    ld (FCB1 + 33), a
    xor a
    ld (FCB1 + 34), a
    ld (FCB1 + 35), a

    ld de, FCB1
    ld c, 34                ; F34: Write Random
    call BDOS
    or a
    jp nz, .t11_fail

    ; Close
    ld de, FCB1
    ld c, 16
    call BDOS

    ; --- Reopen and read back ---
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir

    ld de, FCB1
    ld c, 15
    call BDOS
    cp 0xFF
    jp z, .t11_fail

    ; Clear DMA
    ld hl, DMA
    ld b, 128
.t11_clr1:
    ld (hl), 0
    inc hl
    djnz .t11_clr1

    ; Set DMA
    ld de, DMA
    ld c, 26
    call BDOS

    ; Read record 5: expect 'A'
    ld a, 5
    ld (FCB1 + 33), a
    xor a
    ld (FCB1 + 34), a
    ld (FCB1 + 35), a

    ld de, FCB1
    ld c, 33                ; F33: Read Random
    call BDOS
    or a
    jp nz, .t11_fail

    ld a, (DMA)
    cp 'A'
    jp nz, .t11_fail
    ld a, (DMA + 127)
    cp 'A'
    jp nz, .t11_fail

    ; Clear DMA again
    ld hl, DMA
    ld b, 128
.t11_clr2:
    ld (hl), 0
    inc hl
    djnz .t11_clr2

    ld de, DMA
    ld c, 26
    call BDOS

    ; Read record 0: expect 'B'
    xor a
    ld (FCB1 + 33), a
    ld (FCB1 + 34), a
    ld (FCB1 + 35), a

    ld de, FCB1
    ld c, 33
    call BDOS
    or a
    jp nz, .t11_fail

    ld a, (DMA)
    cp 'B'
    jp nz, .t11_fail

    ; Clear DMA and read record 200: expect 'C'
    ld hl, DMA
    ld b, 128
.t11_clr3:
    ld (hl), 0
    inc hl
    djnz .t11_clr3

    ld de, DMA
    ld c, 26
    call BDOS

    ld a, 200
    ld (FCB1 + 33), a
    xor a
    ld (FCB1 + 34), a
    ld (FCB1 + 35), a

    ld de, FCB1
    ld c, 33                ; F33: Read Random
    call BDOS
    or a
    jp nz, .t11_fail

    ld a, (DMA)
    cp 'C'
    jp nz, .t11_fail
    ld a, (DMA + 127)
    cp 'C'
    jp nz, .t11_fail

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t11_fail:
    jp fail

test12:
    ; === T12: Multi-extent write + read (136 records = 17K, 2 extents) ===
    ld de, msg_t12
    ld c, 9
    call BDOS

    ld hl, fn_test             ; no leftover, whatever its attributes
    call wipe_name

    ; Make
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ld de, FCB1
    ld c, 22
    call BDOS
    cp 0xFF
    jp z, .t12_fail

    ; Write 136 records sequentially
    ; Each record: byte 0 = record number (0-135), rest = 0
    ld de, DMA
    ld c, 26
    call BDOS

    ld a, 0
    ld (rec_counter), a

.t12_wr_loop:
    ; Fill DMA: byte 0 = record number, bytes 1-127 = record number
    ld a, (rec_counter)
    ld hl, DMA
    ld b, 128
.t12_fill:
    ld (hl), a
    inc hl
    djnz .t12_fill

    ; Write sequential
    ld de, FCB1
    ld c, 21
    call BDOS
    or a
    jp nz, .t12_fail

    ; Increment and check
    ld a, (rec_counter)
    inc a
    ld (rec_counter), a
    cp 136                  ; 136 records = 17K (2 extents)
    jr c, .t12_wr_loop

    ; Close
    ld de, FCB1
    ld c, 16
    call BDOS
    cp 0xFF
    jp z, .t12_fail

    ; Check file size — should be 136 records
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ld de, FCB1
    ld c, 35                ; F35: Compute File Size
    call BDOS
    ld a, (FCB1 + 33)      ; R0
    cp 136
    jp nz, .t12_fail
    ld a, (FCB1 + 34)      ; R1
    or a
    jp nz, .t12_fail

    ; Reopen and read back, verify each record
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ld de, FCB1
    ld c, 15
    call BDOS
    cp 0xFF
    jp z, .t12_fail

    ld de, DMA
    ld c, 26
    call BDOS

    ld a, 0
    ld (rec_counter), a

.t12_rd_loop:
    ; Clear DMA
    ld hl, DMA
    ld b, 128
    ld a, 0xFF
.t12_clr:
    ld (hl), a
    inc hl
    djnz .t12_clr

    ; Read sequential
    ld de, DMA
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 20
    call BDOS
    or a
    jp nz, .t12_fail

    ; Verify: DMA[0] should equal record number
    ld a, (rec_counter)
    ld b, a
    ld a, (DMA)
    cp b
    jp nz, .t12_fail

    ; Also check DMA[127]
    ld a, (rec_counter)
    ld b, a
    ld a, (DMA + 127)
    cp b
    jp nz, .t12_fail

    ld a, (rec_counter)
    inc a
    ld (rec_counter), a
    cp 136
    jr c, .t12_rd_loop

    ; --- Attribute-bit extent test -------------------------------------
    ; Close, set R/O on all extents, reopen and read across EX=0/EX=1.
    ; The FCB then carries bit 7 in its type bytes; F20/F33 must mask it.
    ld de, FCB1
    ld c, 16
    call BDOS

    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ld a, (FCB1 + 9)
    or 0x80
    ld (FCB1 + 9), a
    ld de, FCB1
    ld c, 30                ; F30: Set File Attributes (R/O)
    call BDOS
    cp 0xFF
    jp z, .t12_fail

    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ld de, FCB1
    ld c, 15                ; F15: Open
    call BDOS
    cp 0xFF
    jp z, .t12_fail

    ld de, DMA
    ld c, 26
    call BDOS
    xor a
    ld (rec_counter), a
.t12_attr_loop:
    ld de, FCB1
    ld c, 20                ; F20: crosses EX=1 at record 128
    call BDOS
    or a
    jp nz, .t12_fail
    ld a, (rec_counter)
    ld b, a
    ld a, (DMA)
    cp b
    jp nz, .t12_fail
    ld a, (rec_counter)
    inc a
    ld (rec_counter), a
    cp 136
    jr c, .t12_attr_loop

    ; Random read record 135 with the R/O FCB (F33 path)
    ld a, 135
    ld (FCB1 + 33), a
    xor a
    ld (FCB1 + 34), a
    ld (FCB1 + 35), a
    ld (DMA), a             ; the loop above left record 135 here
    ld de, FCB1
    ld c, 33                ; F33: Read Random
    call BDOS
    or a
    jp nz, .t12_fail
    ld a, (DMA)
    cp 135
    jp nz, .t12_fail

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t12_fail:
    ; Print which record failed
    ld de, msg_rec
    ld c, 9
    call BDOS
    ld a, (rec_counter)
    call print_hex_a
    jp fail

test13:
    ; === T13: a read-only file is protected ===
    ; T12 leaves TEST.TMP read-only with extents 0 and 1. Delete, rename
    ; and random writes must leave its directory entries unchanged.
    ld de, msg_t13
    ld c, 9
    call BDOS

    ; F45 = FFh returns errors without aborting the test.
    ld e, 0xFF
    ld c, 45
    call BDOS

    ; --- Delete must be refused ---------------------------------------
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ld de, FCB1
    ld c, 19                ; F19: Delete
    call BDOS
    cp 0xFF
    jp nz, .t13_fail        ; R/O file must not be deleted

    ; --- Rename must be refused ---------------------------------------
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ld hl, fn_test2
    ld de, FCB1 + 17
    ld bc, 11
    ldir
    ld de, FCB1
    ld c, 23                ; F23: Rename
    call BDOS
    cp 0xFF
    jp nz, .t13_fail        ; R/O file must not be renamed

    ; --- The file is still there and still read-only -------------------
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ld de, FCB1
    ld c, 15                ; F15: Open
    call BDOS
    cp 0xFF
    jp z, .t13_fail         ; it must still exist

    ; Both random write calls must refuse a missing extent before creating
    ; its directory entry. F17 finds even an empty extent with RC = 0.
    ld hl, 256              ; first record of EX=2
    ld (FCB1 + 33), hl
    ld de, FCB1
    ld c, 34                ; F34: Write Random
    call BDOS
    cp 2
    jp nz, .t13_fail
    ld hl, 384              ; first record of EX=3
    ld (FCB1 + 33), hl
    ld de, FCB1
    ld c, 40                ; F40: Write Random with Zero Fill
    call BDOS
    cp 2
    jp nz, .t13_fail

    ld a, 2
.check_absent:
    ld (FCB1 + 12), a
    ld de, FCB1
    ld c, 17                ; F17: Search First for this exact extent
    call BDOS
    cp 0xFF
    jp nz, .t13_fail
    ld a, (FCB1 + 12)
    inc a
    cp 4
    jr c, .check_absent

    ; --- Clear R/O, then delete succeeds -------------------------------
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ld de, FCB1
    ld c, 30                ; F30: Set File Attributes (R/W)
    call BDOS
    cp 0xFF
    jp z, .t13_fail

    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ld de, FCB1
    ld c, 19                ; F19: Delete
    call BDOS
    cp 0xFF
    jp z, .t13_fail

    ; Restore the normal error mode.
    ld e, 0
    ld c, 45
    call BDOS

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t13_fail:
    ld e, 0
    ld c, 45                ; restore the normal error mode
    call BDOS
    ld hl, fn_test          ; it is still read-only
    call wipe_name
    jp fail

test14:
    ; === T14: F31 tracks the drive selected by F14 ===
    ; F31 must follow F14, not the last drive a file operation used.
    ld de, msg_t14
    ld c, 9
    call BDOS
    ld a, (have_c)
    or a
    jr nz, .t14_here
    ld de, msg_skip
    ld c, 9
    call BDOS
    ret
.t14_here:

    ; Save current drive
    ld c, 25
    call BDOS
    ld (save_drive14), a

    ; F14(A:), F31 -> DPB A
    xor a
    ld e, a
    ld c, 14
    call BDOS
    ld c, 31
    call BDOS
    ld (dpb_a14), hl

    ; F14(C:), F31 -> DPB C
    ld a, 2
    ld e, a
    ld c, 14
    call BDOS
    ld c, 31
    call BDOS
    ld (dpb_c14), hl

    ; C: must exist and differ from A:
    ld a, h
    or l
    jr z, .t14_fail
    ld de, (dpb_a14)
    or a
    sbc hl, de
    jr z, .t14_fail

    ld a, (save_drive14)
    ld e, a
    ld c, 14
    call BDOS
    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t14_fail:
    ld a, (save_drive14)
    ld e, a
    ld c, 14
    call BDOS
    jp fail

test15:
    ld hl, fn_ro
    call wipe_name             ; a file already there would also give FFh

    ; F45 = FEh first: the error is returned and also displayed, so the
    ; system's message lands before T15's own line.
    ld e, 0xFE
    call t15_try
    ld (t15_fe), hl

    ; === T15: F28 write-protect is enforced; F45 return mode ===
    ld de, msg_t15
    ld c, 9
    call BDOS

    ld e, 0xFF                 ; F45 = FFh: the same without the message
    call t15_try

    ; Both must fail with A = FFh, and not because the file exists (H = 8).
    call .t15_refused
    jr nz, .t15_fail
    ld hl, (t15_fe)            ; the FEh half, run before the label
    call .t15_refused
    jr nz, .t15_fail

    ; F13 has cleared the bit, so the same Make succeeds now.  That also
    ; shows that a full directory was not what stopped it.
    ld hl, fn_ro
    call set_fcb
    ld de, FCB1
    ld c, 22
    call BDOS
    inc a
    jr z, .t15_fail
    ld de, FCB1
    ld c, 19
    call BDOS
    inc a
    jr z, .t15_fail
    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t15_fail:
    ld hl, fn_ro
    call wipe_name
    jp fail

; .t15_refused - HL = t15_try's result.  Z = refused.
.t15_refused:
    ld a, h
    cp 8
    jr z, .t15_exists
    inc l
    ret
.t15_exists:
    or a
    ret

; t15_try - F22 on the write-protected drive under test
;   In:       E = F45 error mode
;   Out:      H = F22's extended error, L = its A; mode 0, drive writable
;   Clobbers: AF, BC, DE
t15_try:
    ld c, 45
    call BDOS
    ld c, 28                   ; F28: write-protect the current drive
    call BDOS
    ld hl, fn_ro
    call set_fcb
    ld de, FCB1
    ld c, 22                   ; F22: Make
    call BDOS
    ld l, a
    push hl
    ld c, 13                   ; F13: the drive is writable again
    call BDOS
    call reselect_home         ; F13 leaves A: selected
    ld e, 0
    ld c, 45
    call BDOS
    pop hl
    ret

test16:
    ; === T16: SCB writes do not reset unrelated BDOS state ===
    ld de, msg_t16
    ld c, 9
    call BDOS

    ; F45 = FFh: return errors
    ld e, 0xFF
    ld c, 45
    call BDOS

    ; User 3 and DMA 0x0200 (both intentionally left stale in the SCB)
    ld e, 3
    ld c, 32
    call BDOS
    ld de, 0x0200
    ld c, 26
    call BDOS

    ; F49 set tempdrv (offset 0x34, op 0xFE, value 0)
    ld hl, scb_pb
    ld (hl), 0x34
    inc hl
    ld (hl), 0xFE
    inc hl
    ld (hl), 0
    ld de, scb_pb
    ld c, 49
    call BDOS

    ; User must still be 3
    ld e, 0xFF
    ld c, 32
    call BDOS
    cp 3
    jr nz, .t16_fail

    ; DMA must still be 0x0200: F49 get offset 0x3C
    ld hl, scb_pb
    ld (hl), 0x3C
    inc hl
    ld (hl), 0
    ld de, scb_pb
    ld c, 49
    call BDOS
    ld a, h
    cp 2
    jr nz, .t16_fail
    ld a, l
    or a
    jr nz, .t16_fail

    ; Restore user 0, DMA 0x0080, error mode 0
    ld e, 0
    ld c, 32
    call BDOS
    ld de, 0x0080
    ld c, 26
    call BDOS
    ld e, 0
    ld c, 45
    call BDOS
    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t16_fail:
    ld e, 0
    ld c, 32
    call BDOS
    ld de, 0x0080
    ld c, 26
    call BDOS
    ld e, 0
    ld c, 45
    call BDOS
    jp fail

test17:
    ; === T17: F30 respects the current user area ===
    ld de, msg_t17
    ld c, 9
    call BDOS

    ; Create TEST.TMP in user 0
    ld e, 0
    ld c, 32
    call BDOS
    ld hl, fn_test
    call wipe_name           ; delete stale
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ld de, FCB1
    ld c, 22
    call BDOS
    cp 0xFF
    jp z, .t17_fail

    ; Switch to user 1 and try to set R/O on the user-0 file
    ld e, 1
    ld c, 32
    call BDOS
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ld a, (FCB1 + 9)
    or 0x80
    ld (FCB1 + 9), a
    ld de, FCB1
    ld c, 30
    call BDOS
    cp 0xFF
    jr nz, .t17_fail         ; must not find it in user 1

    ; Back to user 0: the attribute must still be clear
    ld e, 0
    ld c, 32
    call BDOS
    call clear_fcb
    ld hl, fn_test
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ld de, FCB1
    ld c, 15
    call BDOS
    cp 0xFF
    jp z, .t17_fail
    ld a, (FCB1 + 9)
    and 0x80
    jr nz, .t17_fail

    ; Close and delete
    ld de, FCB1
    ld c, 16
    call BDOS
    ld de, FCB1
    ld c, 19
    call BDOS
    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t17_fail:
    ld e, 0
    ld c, 32
    call BDOS
    ld hl, fn_test
    call wipe_name           ; F30 may have made it read-only
    jp fail

test18:
    ; === T18: extended BDOS info functions ===
    ld de, msg_t18
    ld c, 9
    call BDOS

    ; The settings the failure path puts back
    ld de, 0xFFFF
    ld c, 109
    call BDOS
    ld (save_mode), hl
    ld a, (ours)
    or a
    jr z, .t18_saved
    ld c, 120
    call BDOS
    ld (save_order), a
    ld de, path_save
    ld c, 122
    call BDOS
.t18_saved:

    ; F36: R = (S2*32 + EX)*128 + CR
    call clear_fcb
    ld a, 1
    ld (FCB1 + 12), a          ; EX = 1
    ld (FCB1 + 14), a          ; S2 = 1
    ld a, 10
    ld (FCB1 + 32), a          ; CR = 10
    ld de, FCB1
    ld c, 36
    call BDOS
    ld hl, (FCB1 + 33)
    ld de, (32 + 1) * 128 + 10
    or a
    sbc hl, de
    jp nz, .t18_fail
    ld a, (FCB1 + 35)
    or a
    jp nz, .t18_fail

    ; F48 flush buffers -> A=0
    ld c, 48
    call BDOS
    or a
    jp nz, .t18_fail

    ; F49 get conwidth (offset 0x1A) -> columns-1: 31, 50, 63 or 79 (24x80),
    ; or 49 (Locomotive's CP/M Plus counts its console as 50 columns).
    ; DISKTEST must work at any supported screen width, so accept them all.
    ld hl, scb_pb
    ld (hl), 0x1A
    inc hl
    ld (hl), 0
    ld de, scb_pb
    ld c, 49
    call BDOS
    ld (t18_conwidth), a
    cp 50
    jr z, .t18_width_ok
    cp 49
    jr z, .t18_width_ok
    cp 31
    jr z, .t18_width_ok
    cp 63
    jr z, .t18_width_ok
    cp 79
    jr z, .t18_width_ok
    ; Report the value we got: it is the only width-dependent check here.
    ld de, msg_t18_cw
    ld c, 9
    call BDOS
    ld a, (t18_conwidth)
    call print_hex_a
    jp .t18_fail
.t18_width_ok:

    ; F49 offsets run 0-99: 62h is the top of the TPA, the address in 0006h.
    ; Offset 63h, the last SCB byte, must be accepted too (it was refused as
    ; "would run past the SCB"); what it holds is the system's own business,
    ; but it is not the 0FFh of an invalid offset.
    ld hl, scb_pb
    ld (hl), 0x62
    inc hl
    ld (hl), 0
    ld de, scb_pb
    ld c, 49
    call BDOS
    ld de, (0x0006)
    or a
    sbc hl, de                 ; HL = the word at 62h, which is (0006)
    jp nz, .t18_fail
    ld hl, scb_pb
    ld (hl), 0x63
    ld de, scb_pb
    ld c, 49
    call BDOS
    cp 0xFF
    jp z, .t18_fail

.t18_f109:
    ; F109 get/set/restore console mode
    ld de, 0xFFFF
    ld c, 109
    call BDOS
    ld (save_mode), hl
    ld de, 1
    ld c, 109
    call BDOS
    ld de, 0xFFFF
    ld c, 109
    call BDOS
    ld a, l
    cp 1
    jp nz, .t18_fail
    ld de, (save_mode)
    ld c, 109
    call BDOS

    ; F110 get default '$'
    ld de, 0xFFFF
    ld c, 110
    call BDOS
    cp '$'
    jp nz, .t18_fail

    ; F120-F123 are our private SETDEF functions: any other CP/M 3 has none.
    ld a, (ours)
    or a
    jp z, .t18_f50
    ; F120/F121 SETDEF order
    ld c, 120
    call BDOS
    ld (save_order), a
    ld e, 1
    ld c, 121
    call BDOS
    ld c, 120
    call BDOS
    cp 1
    jp nz, .t18_fail
    ld a, (save_order)
    ld e, a
    ld c, 121
    call BDOS

    ; F122/F123 SETDEF search path
    ld de, path_save
    ld c, 122
    call BDOS
    ld hl, path_set
    ld de, path_buf
    ld bc, 4
    ldir
    ld de, path_buf
    ld c, 123
    call BDOS
    ld de, path_get
    ld c, 122
    call BDOS
    ld a, (path_get)
    cp 1
    jp nz, .t18_fail
    ld hl, path_save
    ld de, path_buf
    ld bc, 4
    ldir
    ld de, path_buf
    ld c, 123
    call BDOS

.t18_f50:
    ; F50 direct BIOS call: DEVTBL (fn 20) -> HL != 0
    ld hl, f50_pb
    ld b, 8
    xor a
.t18_clr:
    ld (hl), a
    inc hl
    djnz .t18_clr
    ld a, 20
    ld (f50_pb), a
    ld de, f50_pb
    ld c, 50
    call BDOS
    ld a, h
    or l
    jp z, .t18_fail

    ; F50 fn 27 (SELMEM) is intercepted: the Programmer's Guide says it
    ; returns A = 0, and the memory map is left alone (a program may not
    ; switch banks behind the BDOS), so the BDOS calls that follow still work
    ; whatever bank was asked for.  Locomotive's returns A = 1Bh, not 0, so
    ; the value is only checked here.
    ld hl, f50_pb
    ld b, 8
    xor a
.t18_clr2:
    ld (hl), a
    inc hl
    djnz .t18_clr2
    ld a, 27
    ld (f50_pb), a
    ld a, 0x0F
    ld (f50_pb + 1), a         ; A = bank
    ld de, f50_pb
    ld c, 50
    call BDOS
    ld b, a
    ld a, (ours)
    or a
    jr z, .t18_selmem_ok
    ld a, b
    or a
    jp nz, .t18_fail
.t18_selmem_ok:

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t18_fail:
    ld de, (save_mode)
    ld c, 109
    call BDOS
    ld a, (ours)
    or a
    jp z, fail                 ; F121 and F123 are ours
    ld a, (save_order)
    ld e, a
    ld c, 121
    call BDOS
    ld hl, path_save
    ld de, path_buf
    ld bc, 4
    ldir
    ld de, path_buf
    ld c, 123
    call BDOS
    jp fail

test19:
    ; === T19: file functions reject an invalid drive ===
    ld de, msg_t19
    ld c, 9
    call BDOS

    ; A bad drive is a BDOS error: ask for the code back (F45 = FFh), as the
    ; default on CP/M 3 is to print "Invalid Drive" and end the program.
    ld e, 0xFF
    ld c, 45
    call BDOS

    ; D:CPM3.SYS (FCB drive code 4; 1=A, 2=B, 3=C, 4=D)
    ld hl, fn_cpm3
    call set_fcb
    ld a, 4
    ld (FCB1), a

    ; F99 and F40 take a record number: the one set_fcb leaves, 0, is valid.
    ld hl, t19_table
.t19_next:
    ld a, (hl)                 ; the function, 0 at the end
    or a
    jr z, .t19_end
    ld (t19_step), a
    inc hl
    push hl
    ld c, a
    ld de, FCB1
    cp 46
    jr nz, .t19_call
    ld e, 3                    ; F46 takes the drive in E
.t19_call:
    call BDOS
    pop hl
    ld b, (hl)                 ; FFh = A must be FFh, 0 = not zero
    inc hl
    or a
    jr z, .t19_fail
    inc b
    jr nz, .t19_next
    inc a
    jr z, .t19_next
    jr .t19_fail

.t19_end:
    ld e, 0                  ; the normal error mode again
    ld c, 45
    call BDOS
    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t19_fail:
    ld e, 0
    ld c, 45
    call BDOS
    ld de, msg_t19_f
    ld c, 9
    call BDOS
    ld a, (t19_step)
    call print_hex_a
    jp fail

; Function, then FFh if A must be FFh or 0 if any non-zero A will do.
t19_table:
    db 15, 0xFF, 16, 0xFF, 17, 0xFF, 19, 0xFF, 20, 0, 21, 0
    db 22, 0xFF, 23, 0xFF, 30, 0xFF, 33, 0, 34, 0, 35, 0xFF
    db 40, 0, 46, 0xFF, 99, 0xFF
    db 0

; reselect_home - F14 to the drive under test (F13 selects A: again)
reselect_home:
    ld a, (home)
    ld e, a
    ld c, 14
    jp BDOS

test20:
    ; === T20: directory full ===
    ld de, msg_t20
    ld c, 9
    call BDOS

    ; Remove leftovers from an interrupted run
    ld hl, fn_fill_all
    call delete_name

    ; Count the free entries: DRM + 1 less those in use.  A '?' drive byte
    ; makes F17/F18 return every entry, whatever its user or state.
    ld de, DMA
    ld c, 26
    call BDOS
    ld c, 31
    call BDOS
    ld de, 7
    add hl, de                 ; DRM
    ld e, (hl)
    inc hl
    ld d, (hl)
    inc de
    ld (t20_free), de
    call clear_fcb
    ld a, '?'
    ld (FCB1), a
    ld de, FCB1
    ld c, 17
.t20_scan:
    call BDOS
    cp 0xFF
    jr z, .t20_counted
    rrca
    rrca
    rrca                       ; index x 32
    ld l, a
    ld h, 0
    ld de, DMA
    add hl, de
    ld a, (hl)
    cp 0xE5
    jr z, .t20_deleted
    ld hl, (t20_free)
    dec hl
    ld (t20_free), hl
.t20_deleted:
    ld c, 18
    jr .t20_scan
.t20_counted:

    xor a
    ld (fill_i), a
    ld (fill_count), a

.t20_loop:
    ld hl, fn_fill
    call set_fcb
    ld a, (fill_i)
    ld b, a
    rrca
    rrca
    rrca
    rrca
    and 0x0F
    call nibble_to_ascii
    ld (FCB1 + 5), a
    ld a, b
    and 0x0F
    call nibble_to_ascii
    ld (FCB1 + 6), a

    ld de, FCB1
    ld c, 22                 ; F22 make
    call BDOS
    cp 0xFF
    jp z, .t20_full

    ld a, (fill_count)
    inc a
    ld (fill_count), a
    ld a, (fill_i)
    inc a
    ld (fill_i), a
    ; 256 names (FILL00..FILLFF) is more than the directories of the discs
    ; this runs on have entries (64 on the 180K layout, 128 on 720K), so the
    ; loop must have taken the full-directory branch above if it gets here.
    or a
    jp nz, .t20_loop
    jp .t20_fail

.t20_full:
    ; H = 0 is a full directory (8 would be a name that exists, 1 or 2 a
    ; disc error), and every free entry must have been used first.
    ld a, h
    or a
    jp nz, .t20_fail
    ld a, (fill_count)
    ld e, a
    ld d, 0
    ld hl, (t20_free)
    sbc hl, de
    jp nz, .t20_fail

    ; Delete every FILLxx.TMP and confirm the wildcard search is empty
    ld hl, fn_fill_all
    call delete_name
    ld hl, fn_fill_all
    call set_fcb
    ld de, FCB1
    ld c, 17
    call BDOS
    cp 0xFF
    jp nz, .t20_fail

    ; The original directory must still be usable
    ld hl, fn_cpm3
    call set_fcb
    ld de, FCB1
    ld c, 15
    call BDOS
    cp 0xFF
    jp z, .t20_fail
    ld de, FCB1
    ld c, 16
    call BDOS

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t20_fail:
    ld hl, fn_fill_all
    call delete_name
    jp fail

test21:
    ; === T21: C: ramdisk file I/O ===
    ld de, msg_t21
    ld c, 9
    call BDOS

    ld c, 25
    call BDOS
    ld (save_drive), a

    ld a, (have_c)
    or a
    jp z, .t21_skip
    ld e, 2
    ld c, 14                 ; select C:
    call BDOS

    ld hl, fn_ram
    call delete_name

    ld hl, fn_ram
    call set_fcb
    ld de, FCB1
    ld c, 22                 ; make
    call BDOS
    cp 0xFF
    jp z, .t21_fail

    ld hl, DMA
    ld b, 128
.t21_fill:
    ld (hl), 'R'
    inc hl
    djnz .t21_fill

    ld de, DMA
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 21                 ; write record 0
    call BDOS
    or a
    jp nz, .t21_fail
    ld de, FCB1
    ld c, 16                 ; close
    call BDOS

    ld hl, fn_ram
    call set_fcb
    ld de, FCB1
    ld c, 15                 ; reopen
    call BDOS
    cp 0xFF
    jp z, .t21_fail

    ld hl, DMA
    ld b, 128
.t21_clr:
    ld (hl), 0
    inc hl
    djnz .t21_clr
    ld de, DMA
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 20                 ; read record 0
    call BDOS
    or a
    jp nz, .t21_fail
    ld a, (DMA)
    cp 'R'
    jp nz, .t21_fail
    ld a, (DMA + 127)
    cp 'R'
    jp nz, .t21_fail

    ld de, FCB1
    ld c, 19                 ; delete
    call BDOS

    ld a, (save_drive)
    ld e, a
    ld c, 14
    call BDOS
    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t21_skip:
    ld de, msg_skip
    ld c, 9
    call BDOS
    ret

.t21_fail:
    ; Best-effort cleanup on C:, then restore the saved drive
    ld e, 2
    ld c, 14
    call BDOS
    ld hl, fn_ram
    call delete_name
    ld a, (save_drive)
    ld e, a
    ld c, 14
    call BDOS
    jp fail

test22:
    ; === T22: F40 random write with zero fill ===
    ld de, msg_t22
    ld c, 9
    call BDOS
    ; F40 zero fill: Locomotive's leaves the stale block contents.
    ld a, (ours)
    or a
    jr nz, .t22_here
    ld de, msg_skip_ours
    ld c, 9
    call BDOS
    ret
.t22_here:

    ; --- 1. A fresh block: F40 zeroes the records around the target.
    ld hl, fn_test3
    call delete_name
    ld a, 3
    ld (t22_rec), a
    ld hl, fn_test3
    call t22_new
    jp z, .t22_fail
    ld a, 'Q'
    call t22_fill_dma
    ld c, 40                 ; write random with zero fill, record 3
    call t22_rand_write
    jp nz, .t22_fail
    call t22_close

    ld hl, fn_test3
    call t22_open
    jp z, .t22_fail
    ld a, 3
    call t22_read
    jp nz, .t22_fail
    ld a, (DMA)
    cp 'Q'
    jp nz, .t22_fail
    ld a, (DMA + 127)
    cp 'Q'
    jp nz, .t22_fail
    xor a                    ; records 0-2 must read back as zeros
    call t22_gap
    jp nz, .t22_fail

    ld de, FCB1
    ld c, 19                 ; delete: the block is free again
    call BDOS

    ; --- 2. A reused block: the stale bytes must become zeros.  The
    ; record written is the last of the block, so every sector is checked.
    call get_bsh
    ld b, a
    ld a, 1
.t22_blk:
    add a, a
    djnz .t22_blk
    ld (t22_rpb), a          ; records in a block
    dec a
    ld (t22_rec), a
    ld hl, fn_test2
    call delete_name
    ld hl, fn_test2
    call t22_new
    jp z, .t22_fail
    ld a, 0xAA
    call t22_fill_dma
    ld a, (t22_rpb)          ; one block of 0xAA
    ld b, a
.t22_aa_wr:
    push bc
    ld de, FCB1
    ld c, 21
    call BDOS
    pop bc
    or a
    jp nz, .t22_fail
    djnz .t22_aa_wr
    call t22_close
    ld de, FCB1
    ld c, 19
    call BDOS

    ld hl, fn_test3
    call t22_new
    jp z, .t22_fail
    ld a, 'Q'
    call t22_fill_dma
    ld c, 40
    call t22_rand_write
    jp nz, .t22_fail
    call t22_close
    ld hl, fn_test3
    call t22_open
    jp z, .t22_fail
    xor a                    ; the records before it are zero, not 0xAA
    call t22_gap
    jp nz, .t22_fail
    ld a, (t22_rec)
    call t22_read
    jp nz, .t22_fail
    ld a, (DMA)
    cp 'Q'
    jp nz, .t22_fail
    ld de, FCB1
    ld c, 19
    call BDOS

    ; --- 3. F34 does not zero fill: the stale 0xAA must survive.
    ld hl, fn_test2
    call t22_new
    jp z, .t22_fail
    ld a, 0xAA
    call t22_fill_dma
    ld a, (t22_rpb)
    ld b, a
.t22_aa_wr2:
    push bc
    ld de, FCB1
    ld c, 21
    call BDOS
    pop bc
    or a
    jp nz, .t22_fail
    djnz .t22_aa_wr2
    call t22_close
    ld de, FCB1
    ld c, 19
    call BDOS

    ld hl, fn_test3
    call t22_new
    jp z, .t22_fail
    ld a, 'Q'
    call t22_fill_dma
    ld c, 34                 ; write random (no zero fill)
    call t22_rand_write
    jp nz, .t22_fail
    call t22_close
    ld hl, fn_test3
    call t22_open
    jp z, .t22_fail
    ld a, 0xAA               ; F34 left the previous contents in place
    call t22_gap
    jp nz, .t22_fail
    ld de, FCB1
    ld c, 19
    call BDOS

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t22_fail:
    ld hl, fn_test3
    call delete_name
    ld hl, fn_test2
    call delete_name
    jp fail

; t22_new: HL = 11-byte name; create it.  NZ = success.
t22_new:
    call set_fcb
    ld de, FCB1
    ld c, 22
    call BDOS
    cp 0xFF
    ret

; t22_open: HL = 11-byte name; reopen it.  NZ = success.
t22_open:
    call set_fcb
    ld de, FCB1
    ld c, 15
    call BDOS
    cp 0xFF
    ret

; t22_close: close FCB1.
t22_close:
    ld de, FCB1
    ld c, 16
    jp BDOS

; t22_fill_dma: A = byte to repeat across the 128-byte DMA buffer.
t22_fill_dma:
    ld hl, DMA
    ld b, 128
.t22_fill_loop:
    ld (hl), a
    inc hl
    djnz .t22_fill_loop
    ld de, DMA
    ld c, 26
    jp BDOS

; t22_rand_write: write record (t22_rec) via the BDOS function in C.
;   Out: A = BDOS result (Z = success).
t22_rand_write:
    ld a, (t22_rec)
    ld (FCB1 + 33), a
    xor a
    ld (FCB1 + 34), a
    ld (FCB1 + 35), a
    ld de, FCB1
    call BDOS
    or a
    ret

; t22_read: A = random record number; read it into DMA via F33.  The DMA
; is filled with 55h first, so a read that delivers nothing is noticed.
;   Out: A = BDOS result (Z = success).
t22_read:
    push af
    ld a, 0x55
    call t22_fill_dma
    pop af
    ld (FCB1 + 33), a
    xor a
    ld (FCB1 + 34), a
    ld (FCB1 + 35), a
    ld de, FCB1
    ld c, 33
    call BDOS
    or a
    ret

; t22_gap: A = byte; require all of records 0..(t22_rec)-1 to hold it.
;   Out: Z = they do.
t22_gap:
    ld (t22_want), a
    ld a, (t22_rec)
.t22_gap_rec:
    dec a
    ld (t22_n), a
    call t22_read
    ret nz
    ld hl, DMA
    ld b, 128
    ld a, (t22_want)
.t22_gap_byte:
    cp (hl)
    ret nz
    inc hl
    djnz .t22_gap_byte
    ld a, (t22_n)
    or a
    jr nz, .t22_gap_rec
    ret

; --- T23-T26: CP/M 3 extended BDOS functions ---

test23:
    ; === T23: F44 multi-sector count / multi-record read ===
    ld de, msg_t23
    ld c, 9
    call BDOS

    ; The whole range is 1..128 (128 is a full 16K buffer, the count PIP
    ; asks for).  0 and 129 are rejected and reset the count to 1.
    ld e, 0
    call .t23_bad
    jp nz, .t23_fail
    ld e, 129
    call .t23_bad
    jp nz, .t23_fail
    ld e, 127
    ld c, 44
    call BDOS
    or a
    jp nz, .t23_fail
    ld e, 128
    ld c, 44
    call BDOS
    or a
    jp nz, .t23_fail

    ; Set four records.
    ld e, 4
    ld c, 44
    call BDOS
    or a
    jp nz, .t23_fail

    ; Read four records of CPM3.SYS in one F20.
    ld hl, fn_cpm3
    call set_fcb
    ld de, FCB1
    ld c, 15                   ; open
    call BDOS
    cp 0xFF
    jp z, .t23_fail
    ld de, t23_buf             ; 512-byte buffer: keep clear of 0100h
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 20                   ; read sequential (multi)
    call BDOS
    or a
    jp nz, .t23_fail
    ; H is the error field: zero on success (CP/M 3 gives the number of
    ; records moved only when the call fails).  The data compared below
    ; shows that all four moved.
    ld a, h
    or a
    jp nz, .t23_fail

    ; Back to one record; reopen and read the same four records separately.
    ld e, 1
    ld c, 44
    call BDOS
    or a
    jp nz, .t23_fail
    ld de, FCB1
    ld c, 16
    call BDOS
    ld hl, fn_cpm3
    call set_fcb
    ld de, FCB1
    ld c, 15
    call BDOS
    cp 0xFF
    jp z, .t23_fail
    ld hl, t27_buf
    ld (t23_ptr), hl
    ld b, 4
.t23_single:
    push bc
    ld de, (t23_ptr)
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 20
    call BDOS
    pop bc
    or a
    jp nz, .t23_fail
    ld hl, (t23_ptr)
    ld de, 128
    add hl, de
    ld (t23_ptr), hl
    djnz .t23_single

    ; The multi read and the four single reads must agree.
    ld hl, t23_buf
    ld de, t27_buf
    ld bc, 512
.t23_cmp:
    ld a, (de)
    cp (hl)
    jp nz, .t23_fail
    inc hl
    inc de
    dec bc
    ld a, b
    or c
    jr nz, .t23_cmp

    ld de, FCB1
    ld c, 16
    call BDOS
    ld de, DMA
    ld c, 26
    call BDOS

    ; --- a count of 128 moves the whole remaining file in one call -------
    ; 128 is a full 16K buffer and the largest CP/M 3 allows.  CPM3.SYS is
    ; over 100 records, so one F20 must transfer it all and leave nothing
    ; for a second call.
    ld hl, fn_cpm3
    call set_fcb
    ld de, FCB1
    ld c, 35                     ; F35: how many records that is
    call BDOS
    ld hl, (FCB1 + 33)
    ld (t23_recs), hl
    ld hl, t44_buf               ; an earlier run may have left it here
    ld de, t44_buf + 1
    ld bc, 0x3FFF
    ld (hl), 0
    ldir
    ld e, 128
    ld c, 44
    call BDOS
    or a
    jp nz, .t23_fail
    ld hl, fn_cpm3
    call set_fcb
    ld de, FCB1
    ld c, 15
    call BDOS
    cp 0xFF
    jp z, .t23_fail
    ld de, t44_buf
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 20                     ; F20 with a count of 128
    call BDOS
    ; CPM3.SYS fills at most the 16K window, 128 records: once it is over
    ; 16,256 bytes the count moves the whole file and the read succeeds.
    or a
    jr z, .t23_whole
    cp 1                         ; the file ended inside the count
    jp nz, .t23_fail
    ld a, (t23_recs)
    cp h                         ; H = the records moved: all of them
    jp nz, .t23_fail
.t23_whole:
    ; Nothing may be left: a further read returns EOF with no records.
    ld de, FCB1
    ld c, 20
    call BDOS
    cp 1
    jp nz, .t23_fail
    ld a, h
    or a
    jp nz, .t23_fail

    ; The first and the last record must match single-record reads.
    ld de, FCB1
    ld c, 16
    call BDOS
    ld e, 1
    ld c, 44
    call BDOS
    ld hl, fn_cpm3
    call set_fcb
    ld de, FCB1
    ld c, 15
    call BDOS
    cp 0xFF
    jp z, .t23_fail
    ld de, t23_buf
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 20
    call BDOS
    or a
    jp nz, .t23_fail
    ld hl, t44_buf
    call .t23_same
    jp nz, .t23_fail
    ld hl, (t23_recs)
    dec hl
    ld (FCB1 + 33), hl
    xor a
    ld (FCB1 + 35), a
    ld de, FCB1
    ld c, 33                     ; F33: the last record, into t23_buf
    call BDOS
    or a
    jp nz, .t23_fail
    ld hl, (t23_recs)
    dec hl
    ld h, l                      ; L x 128
    ld l, 0
    srl h
    rr l
    ld de, t44_buf
    add hl, de
    call .t23_same
    jp nz, .t23_fail
    ld de, FCB1
    ld c, 16
    call BDOS
    ld de, DMA
    ld c, 26
    call BDOS

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t23_fail:
    ld e, 1
    ld c, 44
    call BDOS
    jp fail

; .t23_same - compare the 128 bytes at HL with t23_buf.  Z = the same.
.t23_same:
    ld de, t23_buf
    ld b, 128
.t23_big_cmp:
    ld a, (de)
    cp (hl)
    ret nz
    inc hl
    inc de
    djnz .t23_big_cmp
    ret

; .t23_bad - F44 with the invalid count E must return FFh, and on this
; system it resets the count in the SCB from 4 to 1.  Z = as expected.
.t23_bad:
    push de
    ld e, 4
    ld c, 44
    call BDOS
    pop de
    ld c, 44
    call BDOS
    cp 0xFF
    ret nz
    ld a, (ours)
    or a
    ret z
    ld hl, 0x004A                ; F49 get, offset 4Ah: the count
    ld (scb_pb), hl
    ld de, scb_pb
    ld c, 49
    call BDOS
    cp 1
    ret

test24:
    ; === T24: F108 program return code ===
    ld de, msg_t24
    ld c, 9
    call BDOS
    ; F108: what a set returns is our BDOS's own.
    ld a, (ours)
    or a
    jr nz, .t24_here
    ld de, msg_skip_ours
    ld c, 9
    call BDOS
    ret
.t24_here:

    ld de, 0x1234
    ld c, 108
    call BDOS
    ld a, h
    cp 0x12
    jp nz, .t24_fail
    ld a, l
    cp 0x34
    jp nz, .t24_fail

    ld de, 0xFFFF              ; read back
    ld c, 108
    call BDOS
    ld a, h
    cp 0x12
    jp nz, .t24_fail
    ld a, l
    cp 0x34
    jp nz, .t24_fail

    ld de, 0                   ; leave it clear
    ld c, 108
    call BDOS

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t24_fail:
    ld de, 0
    ld c, 108
    call BDOS
    jp fail

test25:
    ; === T25: F111 send block to console ===
    ld de, msg_t25
    ld c, 9
    call BDOS

    ld de, t25_cb
    ld c, 111
    call BDOS
    or a
    jp nz, .t25_fail

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t25_fail:
    jp fail

test26:
    ; === T26: F59 load overlay ===
    ld de, msg_t26
    ld c, 9
    call BDOS
    ; F59: the loader's calling convention differs.
    ld a, (ours)
    or a
    jr nz, .t26_here
    ld de, msg_skip_ours
    ld c, 9
    call BDOS
    ret
.t26_here:

    ld hl, fn_smoke
    call set_fcb
    ld de, FCB1
    ld c, 15                   ; open
    call BDOS
    cp 0xFF
    jp z, .t26_fail

    ld hl, t26_buf
    ld (FCB1 + 33), hl         ; load address at FCB+21h
    ld de, FCB1
    ld c, 59
    call BDOS
    or a
    jp nz, .t26_fail

    ld hl, t26_buf
    ld a, (hl)
    cp 'S'
    jp nz, .t26_fail
    inc hl
    ld a, (hl)
    cp 'M'
    jp nz, .t26_fail
    inc hl
    ld a, (hl)
    cp 'O'
    jp nz, .t26_fail

    ld de, FCB1
    ld c, 16
    call BDOS
    ld de, DMA
    ld c, 26
    call BDOS

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t26_fail:
    ld de, DMA
    ld c, 26
    call BDOS
    jp fail

test27:
    ; === T27: multi-sector write round trip ===
    ; Cross both 1K and 2K block boundaries with a one-record tail. Read back
    ; one record at a time and check that each record holds its own marker byte.
    ld de, msg_t27
    ld c, 9
    call BDOS

    ld hl, fn_test4
    call delete_name

    ld hl, fn_test4
    call set_fcb
    ld de, FCB1
    ld c, 22                   ; make
    call BDOS
    cp 0xFF
    jp z, .t27_fail

    ; Fill t44_buf with 21 x 128 bytes: record N filled with 'A'+N
    ld hl, t44_buf
    ld b, 21
    ld c, 'A'
.t27_fill:
    push bc
    ld b, 128
.t27_fill_in:
    ld (hl), c
    inc hl
    djnz .t27_fill_in
    pop bc
    inc c
    djnz .t27_fill

    ld e, 21
    ld c, 44
    call BDOS
    or a
    jp nz, .t27_fail

    ld de, t44_buf
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 21                   ; write sequential (multi, count = 21)
    call BDOS
    or a
    jp nz, .t27_fail
    ; H is the error field: zero on success (CP/M 3 gives the number of
    ; records moved only when the call fails).  The data compared below
    ; shows that all 21 moved.
    ld a, h
    or a
    jp nz, .t27_fail
    ld a, (FCB1 + 32)         ; CR points past the entire group
    cp 21
    jp nz, .t27_fail
    ld a, (FCB1 + 15)         ; RC includes all 21 records
    cp 21
    jp nz, .t27_fail

    ; Read a short final sector. Force RC=7 on the open FCB only and
    ; keep a sentinel where a speculative eighth record would land.
    xor a
    ld (FCB1 + 32), a
    ld a, 7
    ld (FCB1 + 15), a
    ld hl, t44_buf
    ld de, t44_buf + 1
    ld bc, 21 * 128 - 1
    ld (hl), 0
    ldir
    ld de, t44_buf
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 20
    call BDOS
    cp 1
    jp nz, .t27_fail
    ld a, h
    cp 7
    jp nz, .t27_fail
    ld a, (FCB1 + 32)
    cp 7
    jp nz, .t27_fail
    ld a, (t44_buf + 7 * 128 - 1)
    cp 'G'
    jp nz, .t27_fail
    ld a, (t44_buf + 7 * 128)
    or a
    jp nz, .t27_fail
    ld a, 21
    ld (FCB1 + 15), a
    ld e, 1
    ld c, 44
    call BDOS
    ld de, FCB1
    ld c, 16                   ; close
    call BDOS

    ; Reopen and read each record individually.
    ld hl, fn_test4
    call set_fcb
    ld de, FCB1
    ld c, 15
    call BDOS
    cp 0xFF
    jp z, .t27_fail

    ld b, 21
    ld c, 'A'
.t27_check:
    push bc
    ld de, t27_chk
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 20
    call BDOS
    pop bc
    or a
    jp nz, .t27_fail
    ld hl, t27_chk
    ld e, 128
.t27_byte:
    ld a, (hl)
    cp c
    jp nz, .t27_fail
    inc hl
    dec e
    jr nz, .t27_byte
    inc c
    djnz .t27_check

    ld de, FCB1
    ld c, 16
    call BDOS
    ld hl, fn_test4
    call delete_name
    ld de, DMA
    ld c, 26
    call BDOS

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t27_fail:
    ld e, 1
    ld c, 44
    call BDOS
    ld hl, fn_test4
    call delete_name
    ld de, DMA
    ld c, 26
    call BDOS
    jp fail

test28:
    ; === T28: multi-sector write round trip on C: (ramdisk) ====
    ; Write four records with the F44 count set to four, then read them back
    ; one at a time and check that each record holds its own marker byte.
    ld de, msg_t28
    ld c, 9
    call BDOS
    ld a, (have_c)
    or a
    jr nz, .t28_here
    ld de, msg_skip
    ld c, 9
    call BDOS
    ret
.t28_here:

    call t28_delete

    ld hl, fn_test5
    call set_fcb
    ld a, 3
    ld (FCB1), a
    ld de, FCB1
    ld c, 22                   ; make
    call BDOS
    cp 0xFF
    jp z, .t28_fail

    ; Fill t28_buf with 4 x 128 bytes: record N filled with 'A'+N
    ld hl, t28_buf
    ld b, 4
    ld c, 'A'
.t28_fill:
    push bc
    ld b, 128
.t28_fill_in:
    ld (hl), c
    inc hl
    djnz .t28_fill_in
    pop bc
    inc c
    djnz .t28_fill

    ld e, 4
    ld c, 44
    call BDOS
    or a
    jp nz, .t28_fail

    ld de, t28_buf
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 21                   ; write sequential (multi, count = 4)
    call BDOS
    or a
    jp nz, .t28_fail
    ; H is the error field: zero on success (CP/M 3 gives the number of
    ; records moved only when the call fails).  The data compared below
    ; shows that all four moved.
    ld a, h
    or a
    jp nz, .t28_fail

    ld e, 1
    ld c, 44
    call BDOS
    ld de, FCB1
    ld c, 16                   ; close
    call BDOS

    ; Reopen and read each record individually.
    ld hl, fn_test5
    call set_fcb
    ld a, 3
    ld (FCB1), a
    ld de, FCB1
    ld c, 15
    call BDOS
    cp 0xFF
    jp z, .t28_fail

    ld b, 4
    ld c, 'A'
.t28_check:
    push bc
    ld de, t28_chk
    ld c, 26
    call BDOS
    ld de, FCB1
    ld c, 20
    call BDOS
    pop bc
    or a
    jp nz, .t28_fail
    ld a, (t28_chk)
    cp c
    jp nz, .t28_fail
    ld a, (t28_chk + 127)
    cp c
    jp nz, .t28_fail
    inc c
    djnz .t28_check

    ld de, FCB1
    ld c, 16
    call BDOS
    call t28_delete
    ld de, DMA
    ld c, 26
    call BDOS

    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t28_fail:
    ld e, 1
    ld c, 44
    call BDOS
    call t28_delete
    ld de, DMA
    ld c, 26
    call BDOS
    jp fail

; t28_delete - delete C:TEST5.TMP
;   Clobbers: AF, BC, DE, HL
t28_delete:
    ld hl, fn_test5
    call set_fcb
    ld a, 3
    ld (FCB1), a
    ld de, FCB1
    ld c, 19
    jp BDOS

test29:
    ; === T29: F99 truncate file ===
    ; F99 sets the file's LAST record to the random record number R in the
    ; FCB (so the new size is R + 1), needs the file closed, and fails
    ; (FFh) when R is not below the current size.
    ; Write 40 records and close; R = 100 and R = 40 are refused; R = 19
    ; leaves 20 records (check the size, the free space and that records
    ; 0..19 survive); R = 0 leaves one; deleting it returns the disk to its
    ; original free space.
    ld de, msg_t29
    ld c, 9
    call BDOS

    ld hl, fn_test6
    call delete_name

    ld de, DMA
    ld c, 26
    call BDOS
    ld a, (home)
    ld e, a                    ; F46 for the drive under test
    ld c, 46
    call BDOS
    or a
    jp nz, .t29_fail
    ld hl, (DMA)
    ld (t29_before), hl

    ; Create the file and write 40 records.
    ld hl, fn_test6
    call set_fcb
    ld de, FCB1
    ld c, 22                   ; make
    call BDOS
    cp 0xFF
    jp z, .t29_fail

    ld b, 40                   ; record n is filled with 80h + n
.t29_write:
    push bc
    ld a, 0x80 + 40
    sub b
    call t22_fill_dma
    ld de, FCB1
    ld c, 21                   ; write sequential
    call BDOS
    pop bc
    or a
    jp nz, .t29_fail
    djnz .t29_write

    ld de, FCB1
    ld c, 16                   ; close
    call BDOS

    ld de, DMA
    ld c, 26
    call BDOS
    ld a, (home)
    ld e, a                    ; F46 for the drive under test
    ld c, 46
    call BDOS
    or a
    jp nz, .t29_fail
    ld hl, (DMA)
    ld (t29_written), hl

    ; F13 makes the next login count the blocks from the directory again:
    ; the total must agree with the one kept up while writing.
    ld a, 0x10
    ld (t29_step), a
    ld c, 13
    call BDOS
    call reselect_home
    ld a, (home)
    ld e, a
    ld c, 46
    call BDOS
    or a
    jp nz, .t29_fail
    ld hl, (t29_written)
    ld de, (DMA)
    sbc hl, de
    jp nz, .t29_fail

    ld a, 1
    ld (t29_step), a
    ; Reject an attempt to extend the file: record 100 is beyond the end,
    ; and record 40 is one past the last (the file's size is 40, so the
    ; last record is 39).  The file is closed.
    ld a, 100
    call t29_f99
    cp 0xFF
    jp nz, .t29_fail
    ld a, 40
    call t29_f99
    cp 0xFF
    jp nz, .t29_fail

    ld a, 2
    ld (t29_step), a
    ; Last record 19: the file keeps 20 records.
    ld a, 19
    call t29_f99
    or a
    jp nz, .t29_fail

    ld a, 3
    ld (t29_step), a
    ; F35 must now report 20 records (the FCB is a fresh one: those that
    ; named the file before F99 are not valid after it).
    ld hl, fn_test6
    call set_fcb
    ld de, FCB1
    ld c, 35
    call BDOS
    ld a, (FCB1 + 33)
    cp 20
    jp nz, .t29_fail
    ld a, (FCB1 + 34)
    or a
    jp nz, .t29_fail
    ld a, (FCB1 + 35)
    or a
    jp nz, .t29_fail

    ld a, 4
    ld (t29_step), a
    ; Free space must have grown by two blocks (16 records).
    ld de, DMA
    ld c, 26
    call BDOS
    ld a, (home)
    ld e, a                    ; F46 for the drive under test
    ld c, 46
    call BDOS
    or a
    jp nz, .t29_fail
    ld hl, (t29_written)
    ld de, 16
    add hl, de
    ld de, (DMA)
    ld a, h
    cp d
    jp nz, .t29_fail
    ld a, l
    cp e
    jp nz, .t29_fail

    ld a, 5
    ld (t29_step), a
    ; Records 0..19 read back, record 20 is EOF.
    ld hl, fn_test6
    call set_fcb
    ld de, FCB1
    ld c, 15
    call BDOS
    cp 0xFF
    jp z, .t29_fail
    ld de, DMA
    ld c, 26
    call BDOS
    ld b, 20
.t29_read:
    push bc
    ld a, 0x55
    call t22_fill_dma
    ld de, FCB1
    ld c, 20
    call BDOS
    pop bc
    or a
    jp nz, .t29_fail
    ld a, 0x80 + 20
    sub b
    call dma_is
    jp nz, .t29_fail
    djnz .t29_read
    ld a, 6
    ld (t29_step), a
    ld de, FCB1
    ld c, 20
    call BDOS
    cp 1                       ; EOF
    jp nz, .t29_fail

    ld a, 7
    ld (t29_step), a
    ; Close the read FCB (F99 wants the file closed), then last record 0:
    ; the file keeps one record.
    ld de, FCB1
    ld c, 16
    call BDOS
    xor a
    call t29_f99
    or a
    jp nz, .t29_fail

    ld a, 8
    ld (t29_step), a
    ld hl, fn_test6
    call set_fcb
    ld de, FCB1
    ld c, 35
    call BDOS
    ld a, (FCB1 + 33)
    cp 1
    jp nz, .t29_fail
    ld a, (FCB1 + 34)
    or a
    jp nz, .t29_fail

    ld a, 9
    ld (t29_step), a
    ; Delete it: all blocks are back.
    ld hl, fn_test6
    call delete_name
    ld de, DMA
    ld c, 26
    call BDOS
    ld a, (home)
    ld e, a                    ; F46 for the drive under test
    ld c, 46
    call BDOS
    or a
    jp nz, .t29_fail
    ld hl, (t29_before)
    ld de, (DMA)
    ld a, h
    cp d
    jp nz, .t29_fail
    ld a, l
    cp e
    jp nz, .t29_fail

    ld hl, fn_test6
    call delete_name
    ld de, DMA
    ld c, 26
    call BDOS
    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t29_fail:
    ld hl, fn_test6
    call delete_name
    ld de, DMA
    ld c, 26
    call BDOS
    ld de, msg_step
    ld c, 9
    call BDOS
    ld a, (t29_step)
    call print_hex_a
    jp fail

; t29_f99 - F99 on fn_test6 with a fresh FCB and R = A (R1 = R2 = 0)
;   In:       A = R0
;   Out:      A = F99's return code
;   Clobbers: AF, BC, DE, HL
t29_f99:
    push af
    ld hl, fn_test6
    call set_fcb
    pop af
    ld (FCB1 + 33), a
    xor a
    ld (FCB1 + 34), a
    ld (FCB1 + 35), a
    ld de, FCB1
    ld c, 99
    jp BDOS

test30:
    ; === T30: 16-bit block numbers (2K-block B: image) ===
    ld de, msg_t30
    ld c, 9
    call BDOS
    ; Remember the default drive and select B:.  Only run when B: is a
    ; 2K-block disk with 16-bit block numbers (DSM > 255); otherwise skip.
    ld c, 25                   ; F25: current default drive
    call BDOS
    ld (t30_save_drive), a
    ld e, 1                    ; F14: select B:
    ld c, 14
    call BDOS
    inc a
    jp z, .t30_skip            ; 0xFF: no B:
    ld c, 31                   ; F31: DPB of the selected drive
    call BDOS
    ld a, h
    or l
    jp z, .t30_skip
    ld de, 2
    add hl, de
    ld a, (hl)                 ; BSH
    cp 4                       ; 2K blocks -> 16 records per block
    jp nz, .t30_skip
    ld de, 4
    add hl, de
    ld a, (hl)                 ; DSM high byte
    or a                       ; > 255 blocks -> 16-bit block numbers
    jp z, .t30_skip

    ; --- 16-bit block test -----------------------------------------
    ld de, DMA
    ld c, 26                   ; DMA = 0x0080
    call BDOS

    ld hl, fn_b16
    call set_fcb
    ld a, 2
    ld (FCB1), a               ; B:
    ld de, FCB1
    ld c, 19                   ; delete any stale copy
    call BDOS

    ld a, 1
    ld (t30_step), a
    call .t30_free
    jp c, .t30_fail
    ld (t30_before), hl

    ld hl, fn_b16
    call set_fcb
    ld a, 2
    ld (FCB1), a
    ld de, FCB1
    ld c, 22                   ; make
    call BDOS
    cp 0xFF
    jp z, .t30_fail_make

    ld a, 3
    ld (t30_step), a
    ld b, 20                   ; record n is filled with 80h + n
.t30_write:
    push bc
    ld a, 0x80 + 20
    sub b
    call t22_fill_dma
    ld de, FCB1
    ld c, 21                   ; write sequential
    call BDOS
    pop bc
    or a
    jp nz, .t30_fail
    djnz .t30_write

    ld de, FCB1
    ld c, 16                   ; close
    call BDOS

    ld de, FCB1
    ld c, 15                   ; open
    call BDOS
    cp 0xFF
    jp z, .t30_fail_open

    ld de, FCB1
    ld c, 35                   ; file size
    call BDOS
    ld a, (FCB1 + 33)
    cp 20
    jp nz, .t30_fail_size
    ld a, (FCB1 + 34)
    or a
    jp nz, .t30_fail_size
    ld a, (FCB1 + 35)
    or a
    jp nz, .t30_fail_size

    ld a, 6
    ld (t30_step), a
    call .t30_free
    jp c, .t30_fail
    ld de, (t30_before)
    ld a, h
    cp d
    jr nz, .t30_delta
    ld a, l
    cp e
    jp nz, .t30_delta
    jp .t30_fail               ; free space did not change
.t30_delta:
    ; expect before - 32 (two 2K blocks = 32 records)
    ld a, e
    sub 32
    ld e, a
    ld a, d
    sbc a, 0
    ld d, a
    ld a, h
    cp d
    jp nz, .t30_fail
    ld a, l
    cp e
    jp nz, .t30_fail

    ld a, 7
    ld (t30_step), a
    ; BDOS has B: cached. An intervening BIOS SELDSK of A: must not
    ; redirect a sequential read from the open B: file.
    call .t30_select_a
    jp z, .t30_fail
    ld de, FCB1
    ld c, 20
    call BDOS
    or a
    jp nz, .t30_fail
    ld a, 0x80
    call dma_is
    jp nz, .t30_fail
    xor a
    call .t30_read
    jp nz, .t30_fail
    ld a, 0x80
    call dma_is
    jp nz, .t30_fail
    ld a, 19
    call .t30_read
    jp nz, .t30_fail
    ld a, 0x80 + 19
    call dma_is
    jp nz, .t30_fail

    ld a, 8
    ld (t30_step), a
    ld de, FCB1
    ld c, 16                   ; F99 wants the file closed
    call BDOS
    call .t30_fcb
    ld a, 4                    ; the last record is 4: 5 records remain
    ld (FCB1 + 33), a
    ld de, FCB1
    ld c, 99
    call BDOS
    or a
    jp nz, .t30_fail

    ld a, 9
    ld (t30_step), a
    call .t30_fcb              ; a fresh FCB: F99 invalidates the old ones
    ld de, FCB1
    ld c, 35
    call BDOS
    ld a, (FCB1 + 33)
    cp 5
    jp nz, .t30_fail
    ld a, (FCB1 + 34)
    or a
    jp nz, .t30_fail
    ld a, (FCB1 + 35)
    or a
    jp nz, .t30_fail

    ld a, 10
    ld (t30_step), a
    call .t30_free
    jp c, .t30_fail
    ld de, (t30_before)
    ld a, e
    sub 16                     ; one 2K block still allocated
    ld e, a
    ld a, d
    sbc a, 0
    ld d, a
    ld a, h
    cp d
    jp nz, .t30_fail
    ld a, l
    cp e
    jp nz, .t30_fail

    ld a, 11
    ld (t30_step), a
    call .t30_fcb
    ld de, FCB1
    ld c, 15                   ; reopen after F99
    call BDOS
    cp 0xFF
    jp z, .t30_fail_open
    ld a, 4
    call .t30_read
    jp nz, .t30_fail
    ld a, 0x80 + 4
    call dma_is
    jp nz, .t30_fail
    ld a, 100                  ; past the new EOF
    call .t30_read
    cp 1
    jp nz, .t30_fail

    ; Delete and check the space is back.
    ld hl, fn_b16
    call set_fcb
    ld a, 2
    ld (FCB1), a
    ld de, FCB1
    ld c, 19
    call BDOS

    ld a, 12
    ld (t30_step), a
    call .t30_free
    jp c, .t30_fail
    ld de, (t30_before)
    ld a, h
    cp d
    jp nz, .t30_fail
    ld a, l
    cp e
    jp nz, .t30_fail

    ; The '?' drive scan returns consecutive entries, so the first two
    ; results must deliver the same 128-byte directory record from B:.
    ld a, 13
    ld (t30_step), a
    call clear_fcb
    ld a, '?'
    ld (FCB1), a
    ld de, FCB1
    ld c, 17
    call BDOS
    or a
    jp nz, .t30_fail
    ld hl, DMA
    ld de, t44_buf
    ld bc, 128
    ldir
    call .t30_select_a
    jp z, .t30_fail
    ld c, 18
    call BDOS
    cp 1
    jp nz, .t30_fail
    ld hl, DMA
    ld de, t44_buf
    ld b, 128
.t30_compare:
    ld a, (de)
    cp (hl)
    jp nz, .t30_fail
    inc hl
    inc de
    djnz .t30_compare

    ld a, (t30_save_drive)
    ld e, a
    ld c, 14
    call BDOS
    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t30_skip:
    ld a, (t30_save_drive)
    ld e, a
    ld c, 14
    call BDOS
    ld de, msg_skip
    ld c, 9
    call BDOS
    ret

.t30_fail_make:
    ld a, 2
    ld (t30_step), a
    jp .t30_fail
.t30_fail_open:
    ld a, 4
    ld (t30_step), a
    jp .t30_fail
.t30_fail_size:
    ld a, 5
    ld (t30_step), a
    jp .t30_fail

.t30_fail:
    ld hl, fn_b16
    call delete_name           ; best effort on the selected drive (B:)
    ld de, DMA
    ld c, 26
    call BDOS
    ld de, msg_step
    ld c, 9
    call BDOS
    ld a, (t30_step)
    call print_hex_a
    ld a, (t30_save_drive)
    ld e, a
    ld c, 14
    call BDOS
    jp fail

; .t30_select_a - BIOS SELDSK via F50, leaving the BDOS default at B:.
;   In:       none
;   Out:      HL = DPH, Z on failure
;   Clobbers: AF, BC, DE
.t30_select_a:
    ld de, .t30_select_pb
    ld c, 50
    call BDOS
    ld a, h
    or l
    ret
.t30_select_pb:
    db 9, 0, 0, 0, 1, 0, 0, 0  ; C=0 (A:), E=1 (already logged in)

; .t30_free - B: free records (128-byte units) in HL; carry = error.
.t30_free:
    ld e, 1
    ld c, 46
    call BDOS
    or a
    jr nz, .t30_free_bad
    ld hl, (DMA)
    or a
    ret
.t30_free_bad:
    scf
    ret

.t30_fcb:                      ; FCB1 = fn_b16 on B:, nothing else set
    ld hl, fn_b16
    call set_fcb
    ld a, 2
    ld (FCB1), a
    ret

.t30_read equ t22_read         ; random record A of FCB1; Z = success

test31:
    ; === T31: F99 across extents, and what it refuses ===
    ; 200 records make extents 0 and 1.  A cut inside extent 1 keeps it, a
    ; cut inside extent 0 removes it.  A read-only and a missing file are
    ; refused.
    ld de, msg_t31
    ld c, 9
    call BDOS

    ld hl, fn_test6
    call wipe_name
    ld hl, fn_test6
    call set_fcb
    ld de, FCB1
    ld c, 22                   ; make
    call BDOS
    ld b, 1
    inc a
    jp z, .t31_fail
    xor a
.t31_write:
    ld (rec_counter), a        ; record n is filled with n
    call t22_fill_dma
    ld de, FCB1
    ld c, 21
    call BDOS
    ld b, 2
    or a
    jp nz, .t31_fail
    ld a, (rec_counter)
    inc a
    cp 200
    jr nz, .t31_write
    ld de, FCB1
    ld c, 16
    call BDOS

    ; Read-only: refused, and the size is unchanged.
    ld e, 0xFF
    ld c, 45
    call BDOS
    ld a, 0x80
    call .t31_attr
    ld a, 149
    call t29_f99
    ld b, 3
    inc a
    jp nz, .t31_fail
    ld a, 200
    call .t31_size
    ld b, 4
    jp nz, .t31_fail
    xor a
    call .t31_attr

    ld a, 149                  ; inside extent 1
    call t29_f99
    ld b, 5
    or a
    jp nz, .t31_fail
    ld a, 150
    call .t31_check
    ld b, 6
    jp nz, .t31_fail

    ld a, 100                  ; inside extent 0
    call t29_f99
    ld b, 7
    or a
    jp nz, .t31_fail
    ld a, 101
    call .t31_check
    ld b, 8
    jp nz, .t31_fail
    ld hl, fn_test6            ; extent 1 has no entry any more
    call set_fcb
    ld a, 1
    ld (FCB1 + 12), a
    ld de, FCB1
    ld c, 17
    call BDOS
    ld b, 9
    inc a
    jp nz, .t31_fail

    ld hl, fn_test6
    call delete_name
    xor a                      ; a file that is not there
    call t29_f99
    ld b, 10
    inc a
    jp nz, .t31_fail

    ld e, 0
    ld c, 45
    call BDOS
    ld de, msg_pass
    ld c, 9
    call BDOS
    ret

.t31_fail:
    push bc
    ld hl, fn_test6
    call wipe_name             ; also restores the error mode
    ld de, msg_step
    ld c, 9
    call BDOS
    pop af
    call print_hex_a
    jp fail

; .t31_attr - F30 on fn_test6 with A (0 or 80h) as its R/O bit.
.t31_attr:
    push af
    ld hl, fn_test6
    call set_fcb
    pop af
    ld hl, FCB1 + 9
    or (hl)
    ld (hl), a
    ld de, FCB1
    ld c, 30
    jp BDOS

; .t31_size - F35 must give fn_test6 A records (R1 = 0).  Z = it does.
.t31_size:
    push af
    ld hl, fn_test6
    call set_fcb
    ld de, FCB1
    ld c, 35
    call BDOS
    pop bc
    ld hl, (FCB1 + 33)
    ld a, h
    or a
    ret nz
    ld a, l
    cp b
    ret

; .t31_check - fn_test6 has exactly A records: the size, the last record
; and the one behind it.  Z = as expected.
.t31_check:
    ld (rec_counter), a
    call .t31_size
    ret nz
    ld hl, fn_test6
    call set_fcb
    ld de, FCB1
    ld c, 15
    call BDOS
    inc a
    jr z, .t31_no
    ld a, (rec_counter)
    dec a
    call t22_read
    ret nz
    ld a, (rec_counter)
    dec a
    call dma_is
    ret nz
    ld a, (rec_counter)
    call t22_read              ; 1 or 4: nothing there
    jr z, .t31_no
    xor a
    ret
.t31_no:
    or 1
    ret

; --- shared helpers ---
; dma_is: A = byte.  Z = the record in the DMA buffer starts and ends with
; it.  Clobbers: F, C
dma_is:
    ld c, a
    ld a, (DMA)
    cp c
    ret nz
    ld a, (DMA + 127)
    cp c
    ret

; wipe_name: HL = 11-byte name; delete it from the current drive even if it
; is read-only.  Leaves the normal error mode.
;   Clobbers: AF, BC, DE, HL
wipe_name:
    push hl
    ld e, 0xFF                 ; return errors: the file may not exist
    ld c, 45
    call BDOS
    pop hl
    push hl
    call set_fcb               ; no attribute bits set
    ld de, FCB1
    ld c, 30
    call BDOS
    pop hl
    call delete_name
    ld e, 0
    ld c, 45
    jp BDOS

; wipe_all: delete every scratch file an interrupted run can leave on the
; drive under test.  T20, T21, T28 and T30 look after their own.
;   Clobbers: AF, BC, DE, HL
wipe_all:
    ld hl, scratch_names
.wipe_next:
    ld a, (hl)
    or a
    ret z
    push hl
    call wipe_name
    pop hl
    ld de, 11
    add hl, de
    jr .wipe_next

; get_bsh: A = BSH of the currently selected drive, from its XDPB (F31).
;   Clobbers: AF, BC, DE, HL
get_bsh:
    ld e, 0
    ld c, 31
    call BDOS                  ; HL = DPB address, A = 0
    inc hl
    inc hl                     ; skip SPT
    ld a, (hl)                 ; BSH
    ret

; set_fcb: HL = 11-byte name; clear FCB1 and copy the name to FCB1+1.
set_fcb:
    push hl
    call clear_fcb
    pop hl
    ld de, FCB1 + 1
    ld bc, 11
    ldir
    ret

; delete_name: HL = 11-byte name; delete the file on the current drive.
delete_name:
    call set_fcb
    ld de, FCB1
    ld c, 19
    call BDOS
    ret

; nibble_to_ascii: A = 0..15 -> '0'..'9','A'..'F'.
nibble_to_ascii:
    add a, '0'
    cp '9' + 1
    ret c
    add a, 7
    ret

; fail: print " FAIL" and count it.  The tests leave through here.
fail:
    ld hl, failures
    inc (hl)
    ld de, msg_fail
    ld c, 9
    jp BDOS

done:
    ld a, (start_user)
    ld e, a
    ld c, 32
    call BDOS
    ld de, msg_end
    ld c, 9
    call BDOS
    ld a, (failures)
    or a
    jr z, .exit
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
.exit:
    rst 0

; print_hex_a — Print A as 2 hex digits
print_hex_a:
    push af
    rrca
    rrca
    rrca
    rrca
    call .nib
    pop af
.nib:
    and 0x0F
    add a, '0'
    cp '9'+1
    jr c, .ok
    add a, 7
.ok:
    ld e, a
    ld c, 2
    call BDOS
    ret

; Clear 36-byte FCB at FCB1
clear_fcb:
    ld hl, FCB1
    ld b, 36
.cl:
    ld (hl), 0
    inc hl
    djnz .cl
    ret

; Filenames (8+3 padded with spaces)
rec_counter: db 0
save_drive14: db 0
dpb_a14: dw 0
dpb_c14: dw 0
scb_pb: ds 4
save_mode: dw 0
save_order: db 0
save_drive: db 0
t19_step: db 0
t18_conwidth: db 0
fill_i: db 0
fill_count: db 0
t20_free: dw 0
path_save: ds 4
path_set: db 1, 0, 0, 0
path_get: ds 4
path_buf: ds 4
f50_pb: ds 8

scratch_names:                 ; ends with a 0
fn_test:  db "TEST    TMP"
fn_test2: db "TEST2   TMP"
fn_ro:    db "TEST    RO "
fn_test3: db "TEST3   TMP"
fn_test4: db "TEST4   TMP"
fn_test6: db "TEST6   TMP"
          db 0
fn_cpm3:  db "CPM3    SYS"
fn_smoke: db "SMOKE   TXT"
fn_fill:  db "FILL00  TMP"
fn_fill_all: db "FILL????TMP"
fn_ram:   db "RAMTEST TMP"
fn_test5: db "TEST5   TMP"
fn_b16:   db "B16A    TMP"
t10_before: dw 0
home: db 0                    ; the drive under test
start_user: db 0              ; the user number to go back to
have_c: db 0                  ; 0 = there is no C:
failures: db 0
ours: db 0                    ; 1 = this is our CP/M 3
t10_recs: dw 0
t22_rec: db 0                 ; the record written
t22_rpb: db 0                 ; records in a block
t22_want: db 0
t22_n: db 0
t25_cb:   dw t25_text
          dw t25_end - t25_text
t25_text: db ' [BLOCKIO OK]'
t25_end:
t26_buf:  ds 128
t23_buf:  ds 512
t27_buf:  ds 512
t27_chk:  ds 128
t28_buf:  ds 512
t28_chk:  ds 128
t23_ptr:  dw 0
t23_recs: dw 0
t29_before: dw 0
t29_written: dw 0
t29_step: db 0
t30_before: dw 0
t30_step: db 0
t30_save_drive: db 0

msg_hdr:  db "DISKTEST v8", 13, 10, "$"
msg_pass: db " PASS", 13, 10, "$"
msg_fail: db " FAIL", 13, 10, "$"
msg_skip_ours: db " SKIP (this system only)", 13, 10, "$"
msg_end:  db "All tests done.", 13, 10, "$"
msg_failures: db "Failures: $"
msg_t1:   db "T1 Search$"
msg_t2:   db "T2 Open+Read$"
msg_t3:   db "T3 Make+Write+Close$"
msg_t4:   db "T4 Reopen+Verify$"
msg_t5:   db "T5 Delete$"
msg_t6:   db "T6 Originals intact$"
msg_t7:   db "T7 FileSize (3 recs)$"
msg_t8:   db "T8 Rename$"
msg_t9:   db "T9 Cleanup$"
msg_t10:  db "T10 F46 free space$"
msg_t11:  db "T11 RandomR/W$"
msg_t12:  db "T12 MultiExtent 17K$"
msg_rec:  db " rec=$"
msg_t13:  db "T13 R/O file$"
msg_t14:  db "T14 F31 tracks drive$"
msg_t15:  db "T15 R/O protect+F45$"
t15_fe:   dw 0
msg_t16:  db "T16 SCB write isolation$"
msg_t17:  db "T17 F30 user area$"
msg_t18:  db "T18 Extended BDOS$"
msg_t18_cw: db " conwidth=0x$"
msg_t19:  db "T19 Invalid drives$"
msg_t19_f: db " fn=0x$"
msg_t20:  db "T20 Directory full$"
msg_t21:  db "T21 C: ramdisk$"
msg_t22:  db "T22 F40 zero fill$"
msg_t23:  db "T23 F44 multi-sector$"
msg_t24:  db "T24 F108 return code$"
msg_t25:  db "T25 F111 write block$"
msg_t26:  db "T26 F59 load overlay$"
msg_t27:  db "T27 F44 multi write$"
msg_t28:  db "T28 F44 multi write C:$"
msg_t29:  db "T29 F99 truncate$"
msg_t30:  db "T30 B16 16-bit blocks$"
msg_t31:  db "T31 F99 extents$"
msg_step: db " step=0x$"
msg_skip: db " SKIP", 13, 10, "$"
