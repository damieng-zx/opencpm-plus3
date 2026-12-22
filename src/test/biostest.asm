; ==========================================================================
; BIOSTEST.COM - direct BIOS jump-table checks
; ==========================================================================
; Calls the visible BIOS entries through the common-memory wrappers instead
; of going through the BDOS, so the jump-table order and the bank-4 entry
; points are covered directly.  BOOT/WBOOT, CONIN (blocking), BNKSEL (it
; would leave the TPA) and the XBIOS USERF entry (XTETEST) are skipped.
;
; The disc checks read records of tracks 0 and 1 of the drive it is run from.
; WRITE changes the last record of track 0, which no boot code uses, and puts
; it back; nothing is written unless it could be read first.
;
; Runs on this system and on Locomotive's CP/M Plus.  Here the printer and the
; serial port are null devices that take every character; elsewhere there may
; be nothing attached and the call would wait for ever, so those tests ask the
; device's status first and show SKIP if it is not ready.
;
; The number of failures is printed at the end, if there were any.
;
; Build: sjasmplus --raw=build/biostest.com src/test/biostest.asm

    ORG 0100h

BDOS        equ 0005h
F_PSTR      equ 9
F_CONOUT    equ 2

; BIOS entries we call
B_CONST     equ 2
B_CONOUT    equ 4
B_LIST      equ 5
B_AUXOUT    equ 6
B_AUXIN     equ 7
B_HOME      equ 8
B_SELDSK    equ 9
B_SETTRK    equ 10
B_SETSEC    equ 11
B_SETDMA    equ 12
B_READ      equ 13
B_WRITE     equ 14
B_LISTST    equ 15
B_SECTRN    equ 16
B_CONOST    equ 17
B_AUXIST    equ 18
B_AUXOST    equ 19
B_DEVTBL    equ 20
B_DEVINIT   equ 21
B_DRVTBL    equ 22
B_MULTIO    equ 23
B_FLUSH     equ 24
B_MOVE      equ 25
B_TIME      equ 26
B_SETBNK    equ 28
B_XMOVE     equ 29

; Disc buffers above the program.  512 bytes each: READ delivers a 128-byte
; record here, but a whole sector on a BIOS that leaves deblocking to the BDOS.
buf0        equ 4000h           ; track 0, first sector
buf1        equ 4200h           ; track 1, first sector
buf2        equ 4400h
buf3        equ 4600h
SENTINEL    equ 0E6h
F10_HIST    equ 0BF00h          ; our bank 6: the previous command line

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

    ; The disc checks work on the drive this was run from, not always A:.
    ld c, 25                    ; F25: current disc
    call BDOS
    ld (drive), a

    ld de, msg_header
    call print

    call t_b02
    call t_b04
    call t_b05
    call t_b06
    call t_b07
    call t_b08
    call t_b09
    call t_b10
    call t_b11
    call t_b12
    call t_b13
    call t_b14
    call t_b15
    call t_b16
    call t_b17
    call t_b18
    call t_b19
    call t_b20
    call t_b21
    call t_b22
    call t_b23
    call t_b24
    call t_b29                  ; XMOVE system->TPA, then a plain MOVE below
    call t_b25
    call t_b26
    call t_b28

    ld a, (failures)
    or a
    jr z, .done
    ld b, a
    xor a
.decimal:
    add a, 1
    daa
    djnz .decimal
    ld hl, msg_count
    call .digit                 ; the tens, then the units
    call .digit
    ld de, msg_failures
    call print
.done:
    ld de, msg_done
    call print
    rst 0
.digit:
    rlca
    rlca
    rlca
    rlca
    push af
    and 0Fh
    add a, '0'
    ld (hl), a
    inc hl
    pop af
    ret

; --------------------------------------------------------------------------
; B02 CONST - A = 00h (no key) or FFh (key ready)
; --------------------------------------------------------------------------
t_b02:
    ld de, lbl_02
    call print
    ld a, B_CONST
    call compute_bios_entry
    call call_bios_ent
    or a
    jp z, bpass
    cp 0FFh
    jp nz, bfail
    jp bpass

; --------------------------------------------------------------------------
; B04 CONOUT - print a marker character
; --------------------------------------------------------------------------
t_b04:
    ld de, lbl_04
    call print
    ld a, B_CONOUT
    call compute_bios_entry
    ld c, '.'
    call call_bios_ent
    jp bpass

; --------------------------------------------------------------------------
; B05 LIST, B06 AUXOUT - both are write-only stubs
; --------------------------------------------------------------------------
t_b05:
    ld de, lbl_05
    call print
    ld a, B_LISTST
    call device_ready
    jp z, bskip
    ld a, B_LIST
    call compute_bios_entry
    ld c, 'X'
    call call_bios_ent
    jp bpass

t_b06:
    ld de, lbl_06
    call print
    ld a, B_AUXOST
    call device_ready
    jp z, bskip
    ld a, B_AUXOUT
    call compute_bios_entry
    ld c, 'X'
    call call_bios_ent
    jp bpass

; --------------------------------------------------------------------------
; B07 AUXIN - no serial device, so returns EOF (1Ah)
; --------------------------------------------------------------------------
t_b07:
    ld de, lbl_07
    call print
    ld a, (ours)
    or a
    jr nz, .here
    ; Elsewhere AUXIN waits for a character, and what an idle port returns is
    ; up to the hardware; it is ours that reports end-of-file.
    ld de, msg_skip
    jp bskip_msg
.here:
    ld a, B_AUXIN
    call compute_bios_entry
    call call_bios_ent
    cp 1Ah
    jp nz, bfail
    jp bpass

; --------------------------------------------------------------------------
; B08-B13 - each entry must have its own effect on what READ delivers
; --------------------------------------------------------------------------
t_b08:
    ld de, lbl_08
    call print
    ; HOME acts on the selected drive, and CP/M 3 wants a SELDSK first: the
    ; drive the CCP last selected may not be the one under test.
    call select_drive
    ld bc, 0                   ; the first sectors of tracks 0 and 1
    ld de, 0
    ld hl, buf0
    call read_at
    jp nz, bfail
    ld bc, 1
    ld de, 0
    ld hl, buf1
    call read_at
    jp nz, bfail
    ld hl, buf0                ; they differ on any disc with a system or a
    ld de, buf1                ; directory, so the track can be told
    call same
    jp z, bfail
    ld a, B_HOME               ; the head is on track 1
    call compute_bios_entry
    call call_bios_ent
    ld hl, buf2
    call wipe
    ld a, B_SETDMA
    call compute_bios_entry
    ld bc, buf2
    call call_bios_ent
    ld a, B_READ
    call compute_bios_entry
    call call_bios_ent
    or a
    jp nz, bfail
    ld hl, buf2
    ld de, buf0
    call same
    jp nz, bfail
    jp bpass

t_b09:
    ld de, lbl_09
    call print
    call select_drive
    ld a, h
    or l
    jp z, bfail
    ld (dph), hl
    ld a, (ours)
    or a
    jp z, bpass
    ld a, B_SELDSK             ; there is no drive P:
    call compute_bios_entry
    ld c, 15
    ld e, 0
    call call_bios_ent
    ld a, h
    or l
    jp nz, bfail
    call select_drive
    jp bpass

t_b10:
    ld de, lbl_10
    call print
    ld hl, buf0                ; from t_b08: two tracks, two contents
    ld de, buf1
    call same
    jp z, bfail
    ld bc, 1                   ; there and back, sector 0 each time
    ld de, buf1
    call .track
    jp nz, bfail
    ld bc, 0
    ld de, buf0
    call .track
    jp nz, bfail
    jp bpass
.track:
    push de
    ld de, 0
    ld hl, buf2
    call read_at
    pop de
    ret nz
    ld hl, buf2
    jp same

t_b11:
    ld de, lbl_11
    call print
    ld bc, 0                   ; the next sector holds something else
    ld de, 1
    ld hl, buf2
    call read_at
    jp nz, bfail
    ld hl, buf2
    ld de, buf0
    call same
    jp z, bfail
    ld bc, 0                   ; and the first is still itself
    ld de, 0
    ld hl, buf3
    call read_at
    jp nz, bfail
    ld hl, buf3
    ld de, buf0
    call same
    jp nz, bfail
    jp bpass

t_b12:
    ld de, lbl_12
    call print
    ld bc, 0
    ld de, 0
    ld hl, buf3
    call read_at
    jp nz, bfail
    ld hl, buf3
    call wipe
    ld bc, 0                   ; same sector, another address
    ld de, 0
    ld hl, buf2
    call read_at
    jp nz, bfail
    ld hl, buf2
    ld de, buf0
    call same
    jp nz, bfail
    ld hl, buf2
    call is_wiped
    jp z, bfail
    ld hl, buf3                ; and nothing at the old one
    call is_wiped
    jp nz, bfail
    jp bpass

; --------------------------------------------------------------------------
; B13 READ - the whole record must arrive
; --------------------------------------------------------------------------
t_b13:
    ld de, lbl_13
    call print
    ld hl, buf0                ; the first read of all, in t_b08
    call is_wiped
    jp z, bfail
    ld hl, buf1
    call is_wiped
    jp z, bfail
    ld bc, 0
    ld de, 0
    ld hl, buf2
    call read_at
    jp nz, bfail
    ld hl, buf2
    ld de, buf0
    call same
    jp nz, bfail
    jp bpass

; --------------------------------------------------------------------------
; B14 WRITE - complement the last record of track 0, see that it reached the
; disc, and put it back.  Reading a sector of track 1 in between empties a
; one-sector deblocking buffer, so the read-back comes from the disc.
; --------------------------------------------------------------------------
t_b14:
    ld de, lbl_14
    call print
    ld hl, buf2                ; what is there now
    call .read
    jp nz, bfail
    ld hl, buf2                ; never write what READ did not deliver
    call is_wiped
    jp z, bfail
    ld hl, buf2
    ld de, buf3
    ld bc, 512
.invert:
    ld a, (hl)
    cpl
    ld (de), a
    inc hl
    inc de
    dec bc
    ld a, b
    or c
    jr nz, .invert

    ld hl, buf3
    call .write
    push af
    call .verify               ; against buf3
    push af
    ld hl, buf2                ; put it back whatever happened
    ld de, buf3
    ld bc, 512
    ldir
    ld hl, buf3
    call .write
    push af
    call .verify
    pop bc
    or b
    pop bc
    or b
    pop bc
    or b
    jp nz, bfail
    jp bpass

; .verify - does the disc hold buf3?  Out: A = 0 if so
.verify:
    ld bc, 1
    ld de, 0
    ld hl, buf1
    call read_at
    ret nz
    ld hl, disk_buf
    call .read
    ret nz
    ld hl, disk_buf
    ld de, buf3
    call same
    ld a, 1
    ret nz
    dec a
    ret

; .read - the record under test into HL.  Out: A = READ's result, Z = 0
.read:
    call .where
    jp read_at

; .write - HL to the record under test.  Out: A = WRITE's result
.write:
    call .where
    call set_up
    ld a, B_WRITE
    call compute_bios_entry
    xor a                      ; write type 0 (normal)
    ld c, a
    jp call_bios_ent

; .where - BC = track 0, DE = its last record (ours) or sector (elsewhere)
.where:
    ld bc, 0
    ld de, 35
    ld a, (ours)
    or a
    ret nz
    ld e, 8
    ret

; --------------------------------------------------------------------------
; B15-B19 status calls
; Here a device is ready to take output only while its redirection vector
; names the console (DEVICE LST:=CRT); a null device reports 0.
; --------------------------------------------------------------------------
t_b15:
    ld de, lbl_15
    call print
    ld a, (ours)
    or a
    jp z, bskip_ours
    ld a, 02Ah             ; LOVEC
    call vector_ready
    push af
    ld a, B_LISTST
    call compute_bios_entry
    call call_bios_ent
    pop bc
    cp b
    jp nz, bfail
    jp bpass

t_b16:
    ld de, lbl_16
    call print
    ld a, (ours)               ; with no translation table the answer is up to the
    or a                       ; BIOS: ours hands the sector back unchanged,
    jp z, bskip_ours           ; Locomotive's does not
    ld a, B_SECTRN
    call compute_bios_entry
    ld bc, 5                   ; sector
    ld de, 0                   ; no translation table
    call call_bios_ent
    ld a, h
    or a
    jp nz, bfail
    ld a, l
    cp 5
    jp nz, bfail
    jp bpass

t_b17:
    ld de, lbl_17
    call print
    ld a, B_CONOST
    call compute_bios_entry
    call call_bios_ent
    cp 0FFh
    jp nz, bfail
    jp bpass

t_b18:
    ld de, lbl_18
    call print
    ld a, B_AUXIST
    call compute_bios_entry
    call call_bios_ent
    or a
    jp nz, bfail
    jp bpass

t_b19:
    ld de, lbl_19
    call print
    ld a, (ours)
    or a
    jp z, bskip_ours
    ld a, 028h             ; AOVEC
    call vector_ready
    push af
    ld a, B_AUXOST
    call compute_bios_entry
    call call_bios_ent
    pop bc
    cp b
    jp nz, bfail
    jp bpass

; --------------------------------------------------------------------------
; B20 DEVTBL, B22 DRVTBL - return table addresses
; --------------------------------------------------------------------------
t_b20:
    ld de, lbl_20
    call print
    ld a, B_DEVTBL
    call compute_bios_entry
    call call_bios_ent
    ld a, h
    or l
    jp z, bfail
    jp bpass

t_b21:
    ld de, lbl_21
    call print
    ld a, B_DEVINIT
    call compute_bios_entry
    ld c, 0                    ; device 0, the first in the table (the console)
    call call_bios_ent
    jp bpass

t_b22:
    ld de, lbl_22
    call print
    ld a, B_DRVTBL
    call compute_bios_entry
    call call_bios_ent
    ld a, h
    or l
    jp z, bfail
    ld a, (ours)               ; ours is in common memory, so look inside:
    or a                       ; the drive's entry is the DPH SELDSK gave
    jp z, bpass
    ld a, (drive)
    add a, a
    ld e, a
    ld d, 0
    add hl, de
    ld e, (hl)
    inc hl
    ld d, (hl)
    ld hl, (dph)
    or a
    sbc hl, de
    jp nz, bfail
    jp bpass

; --------------------------------------------------------------------------
; B23 MULTIO, B24 FLUSH
; --------------------------------------------------------------------------
t_b23:
    ld de, lbl_23
    call print
    ld a, B_MULTIO
    call compute_bios_entry
    ld a, 1
    call call_bios_ent
    jp bpass

t_b24:
    ld de, lbl_24
    call print
    ld a, (ours)               ; the return code for "nothing to flush" is the
    or a                       ; BIOS's own
    jp z, bskip_ours
    ld a, B_FLUSH
    call compute_bios_entry
    call call_bios_ent
    or a
    jp nz, bfail
    jp bpass

; --------------------------------------------------------------------------
; B29 XMOVE (system -> TPA, and here the other way), then B25 MOVE
; --------------------------------------------------------------------------
t_b29:
    ld de, lbl_29
    call print
    ; CP/M 3 numbers the banks: 0 = system, 1 = TPA.  Move from the system
    ; bank to the TPA first: the 64 bytes at 0000h there are the system's
    ; own, not page zero, so they must differ from what the TPA holds.
    ld hl, move_big
    ld b, 64
.fill:
    ld (hl), SENTINEL
    inc hl
    djnz .fill
    ld a, B_XMOVE
    call compute_bios_entry
    ld bc, 0x0100              ; B = destination 1 (TPA), C = source 0 (system)
    call call_bios_ent
    ld a, B_MOVE
    call compute_bios_entry
    ld hl, move_big            ; destination, in the TPA
    ld de, 0                   ; source, in the system bank
    ld bc, 64
    call call_bios_ent
    ld hl, move_big + 63       ; all 64 must have been written
    ld b, 64
.arrived:
    ld a, (hl)
    cp SENTINEL
    jr nz, .moved
    dec hl
    djnz .arrived
    jp bfail                   ; nothing came
.moved:
    ld hl, move_big
    ld de, 0                   ; the TPA's page zero
    ld b, 64
.sysdiff:
    ld a, (de)
    cp (hl)
    jr nz, .differs
    inc hl
    inc de
    djnz .sysdiff
    jp bfail                   ; identical: bank 0 was the TPA
.differs:
    call xmove_round
    jp nz, bfail
    ; XMOVE lasts one MOVE, so t_b25's MOVE (no XMOVE) is within the TPA.
    jp bpass

t_b25:
    ld de, lbl_25
    call print
    ld hl, move_junk
    ld de, move_dst
    ld bc, 8
    ldir                       ; seed the destination with junk first
    ld a, B_MOVE
    call compute_bios_entry
    ld hl, move_dst
    ld de, move_src
    ld bc, 8
    call call_bios_ent
    push de                    ; both come back past the last byte
    ld de, move_dst + 8
    or a
    sbc hl, de
    pop hl
    jp nz, bfail
    ld de, move_src + 8
    or a
    sbc hl, de
    jp nz, bfail
    ld hl, move_src
    ld de, move_dst
    ld b, 8
.cmp:
    ld a, (de)
    cp (hl)
    jp nz, bfail
    inc hl
    inc de
    djnz .cmp
    jp bpass

; --------------------------------------------------------------------------
; B26 TIME, B28 SETBNK - stubs with no observable result
; --------------------------------------------------------------------------
t_b26:
    ld de, lbl_26
    call print
    ld a, B_TIME
    call compute_bios_entry
    ld c, 0
    call call_bios_ent
    jp bpass

t_b28:
    ld de, lbl_28
    call print
    ld a, B_SETBNK
    call compute_bios_entry
    ld a, 1                    ; DMA bank 1 (the TPA, CP/M 3 numbering)
    call call_bios_ent
    jp bpass

; xmove_round - TPA to the system bank and back, on our system only: 64
; bytes of the saved command line in bank 6, which are put back.
;   Out: Z = the bytes came back (or another system)
xmove_round:
    ld a, (ours)
    or a
    jr z, .skip
    ld bc, 0x0100              ; system -> TPA: keep what is there
    ld hl, buf2
    ld de, F10_HIST
    call .move
    ld bc, 0x0001              ; TPA -> system
    ld hl, F10_HIST
    ld de, .pattern
    call .move
    ld hl, buf3
    call wipe
    ld bc, 0x0100              ; and back
    ld hl, buf3
    ld de, F10_HIST
    call .move
    ld bc, 0x0001              ; put the line back
    ld hl, F10_HIST
    ld de, buf2
    call .move
    ld hl, buf3
    ld de, .pattern
    ld b, 64
    jp same.next
.skip:
    xor a
    ret
; .move - XMOVE with BC, then 64 bytes from DE to HL
.move:
    push hl
    push de
    push bc
    ld a, B_XMOVE
    call compute_bios_entry
    pop bc
    call call_bios_ent
    ld a, B_MOVE
    call compute_bios_entry
    pop de
    pop hl
    ld bc, 64
    jp call_bios_ent
.pattern:
    db "0123456789ABCDEF0123456789abcdefGHIJKLMNOPQRSTUVghijklmnopqrstuv"

; --------------------------------------------------------------------------
; Helpers
; --------------------------------------------------------------------------

; set_up - SETTRK BC, SETSEC DE, SETDMA HL
set_up:
    push hl
    push de
    ld a, B_SETTRK
    call entry_keep_bc
    call call_bios_ent
    ld a, B_SETSEC
    pop bc
    call entry_keep_bc
    call call_bios_ent
    ld a, B_SETDMA
    pop bc
    call entry_keep_bc
    jp call_bios_ent

entry_keep_bc:
    push bc
    call compute_bios_entry
    pop bc
    ret

; read_at - wipe the buffer HL, then READ track BC, sector DE into it
;   Out: A = READ's result, Z = success
read_at:
    push bc
    push de
    push hl
    call wipe
    pop hl
    pop de
    pop bc
    call set_up
    ld a, B_READ
    call compute_bios_entry
    call call_bios_ent
    or a
    ret

; wipe - fill the first 128 bytes at HL with SENTINEL
wipe:
    ld b, 128
.next:
    ld (hl), SENTINEL
    inc hl
    djnz .next
    ret

; is_wiped - Z if the 128 bytes at HL are all still SENTINEL
is_wiped:
    ld b, 128
    ld a, SENTINEL
.next:
    cp (hl)
    ret nz
    inc hl
    djnz .next
    ret

; same - Z if the 128 bytes at HL and DE are equal
same:
    ld b, 128
.next:
    ld a, (de)
    cp (hl)
    ret nz
    inc hl
    inc de
    djnz .next
    ret

; vector_ready - A = FFh if the redirection vector at SCB offset A names the
; console (bit 15), else 0
vector_ready:
    ld l, a
    ld h, 0                    ; operation 0: get
    ld (scb_pb), hl
    ld de, scb_pb
    ld c, 49
    call BDOS
    ld a, h
    rla
    sbc a, a
    ret

; compute_bios_entry - A = function number; store its bank-4 entry
;   BIOS base = word at 0001h - 3 (0001h points at WBOOT, entry 1).
compute_bios_entry:
    ld l, a
    ld h, 0
    ld e, l
    ld d, h
    add hl, hl
    add hl, de                 ; HL = 3 * function
    ex de, hl
    ld hl, (0x0001)
    dec hl
    dec hl
    dec hl
    add hl, de
    ld (bios_ent), hl
    ret

; call_bios_ent - call the visible BIOS entry with the current registers.
call_bios_ent:
    ; lint-exempt: stack  ; indirect jump to the visible BIOS entry
    ld iy, (bios_ent)
    call .jp_iy
    ret
.jp_iy:
    jp (iy)

print:
    ld c, F_PSTR
    call BDOS
    ret

print_crlf:
    ld de, crlf
    ld c, F_PSTR
    jp BDOS

bpass:
    ld de, msg_pass
    ld c, F_PSTR
    call BDOS
    jp print_crlf

bfail:
    ld hl, failures
    inc (hl)
    ld de, msg_fail
    ld c, F_PSTR
    call BDOS
    jp print_crlf

; select_drive - BIOS SELDSK for the drive under test.  Out: HL = its DPH
;   Ours: E = 0, the first select, which probes the format (as it always did).
;   Elsewhere the drive is the one the CCP is running from and is already
;   logged in; a BDOS selects such a drive with E = 1, and forcing a second
;   login under a live BDOS can hang Locomotive's BIOS.
select_drive:
    ld a, B_SELDSK
    call compute_bios_entry
    ld a, (drive)
    ld c, a
    ld e, 0
    ld a, (ours)
    or a
    jr nz, .go
    ld e, 1
.go:
    jp call_bios_ent

bskip_ours:
    ld de, msg_skip_ours
    jr bskip_msg
bskip:
    ld de, msg_skip
bskip_msg:
    ld c, F_PSTR
    call BDOS
    jp print_crlf

; device_ready - is the BIOS status call A ready?  Ours always are (null
; devices).  Out: NZ = ready.  Clobbers AF, BC, DE, HL, IY
device_ready:
    ld b, a
    ld a, (ours)
    or a
    ret nz                     ; NZ: ready (ours)
    ld a, b
    call compute_bios_entry
    call call_bios_ent         ; A = 0 not ready, FFh ready
    or a
    ret

; --------------------------------------------------------------------------
; Data
; --------------------------------------------------------------------------
msg_header: db 0Dh, 0Ah, "BIOS jump table", 0Dh, 0Ah, '$'
msg_done:   db 0Dh, 0Ah, "BIOS DONE", 0Dh, 0Ah, '$'
msg_pass:   db "PASS$"
msg_fail:   db "FAIL$"
msg_skip:   db "SKIP (device not ready)$"
msg_skip_ours: db "SKIP (result is this system's own)$"
ours:       db 0                ; 1 = this is our CP/M 3
drive:      db 0                ; the drive the disc checks use
failures:   db 0
dph:        dw 0                ; what SELDSK gave for it
scb_pb:     dw 0, 0
msg_failures: db 0Dh, 0Ah, "Failures: "
msg_count:  db "00$"
crlf:       db 0Dh, 0Ah, '$'

lbl_02:  db "B02 CONST   : $"
lbl_04:  db "B04 CONOUT  : $"
lbl_05:  db "B05 LIST    : $"
lbl_06:  db "B06 AUXOUT  : $"
lbl_07:  db "B07 AUXIN   : $"
lbl_08:  db "B08 HOME    : $"
lbl_09:  db "B09 SELDSK  : $"
lbl_10:  db "B10 SETTRK  : $"
lbl_11:  db "B11 SETSEC  : $"
lbl_12:  db "B12 SETDMA  : $"
lbl_13:  db "B13 READ    : $"
lbl_14:  db "B14 WRITE   : $"
lbl_15:  db "B15 LISTST  : $"
lbl_16:  db "B16 SECTRN  : $"
lbl_17:  db "B17 CONOST  : $"
lbl_18:  db "B18 AUXIST  : $"
lbl_19:  db "B19 AUXOST  : $"
lbl_20:  db "B20 DEVTBL  : $"
lbl_21:  db "B21 DEVINIT : $"
lbl_22:  db "B22 DRVTBL  : $"
lbl_23:  db "B23 MULTIO  : $"
lbl_24:  db "B24 FLUSH   : $"
lbl_25:  db "B25 MOVE    : $"
lbl_26:  db "B26 TIME    : $"
lbl_28:  db "B28 SETBNK  : $"
lbl_29:  db "B29 XMOVE   : $"

move_src:   db "BIOSMOVE"
move_junk:  db "XXXXXXXX"
move_dst:   ds 8
move_big:   ds 64

bios_ent:   dw 0
disk_buf:   ds 512              ; the record read back
