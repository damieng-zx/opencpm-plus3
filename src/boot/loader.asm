; ==========================================================================
; CP/M 3.1 Stage 2 Loader — File-based system loader
; ==========================================================================
; Loaded by boot sector to 0x0000 (bank 4) in mode 2 (4,5,6,3).
; Reads the CP/M directory from disk, finds CPM3.SYS, and loads
; it to C000h (common memory, bank 3).
;
; The system file is a regular CP/M file on the disk containing
; the complete BIOS+BDOS+CCP. This removes the system track size
; limit — the OS can be as large as needed.
;
; Two disc layouts are supported from this one source.  Both keep the
; +3 sector IDs 1-9 and one reserved track, so only the block map, the
; directory size and the head selection differ:
;
;   +3 180K (default)  40 tracks, 1 side, 9 sectors, 1K blocks,
;                      8-bit block numbers, 64 directory entries.
;   720K PCW DS/DD     80 tracks, 2 sides, 9 sectors, 2K blocks,
;                      16-bit block numbers, 128 directory entries.
;
; Assemble with -DDS720 for the 720K variant.
; ==========================================================================

    device zxspectrum128
    org 0x0000

PORT_FDC_ST equ 0x2FFD
PORT_FDC_DT equ 0x3FFD
PORT_1FFD   equ 0x1FFD
PORT_ULA    equ 0xFE

PAGING_M2   equ 0x0D          ; Special mode 2 + motor on
PAGING_M3   equ 0x0F          ; Special mode 3 (bank 7 at 4000) + motor on

; DPB values
DPB_OFF     equ 1             ; 1 reserved track
DPB_SPT     equ 9             ; physical sectors per track

BIOS_ADDR   equ 0xC000        ; Where to load the system file

    IFDEF DS720
BLK_SECTORS equ 4             ; 512-byte sectors per 2K block
DIR_SECTORS equ 8             ; 128 directory entries
BLK16       equ 1             ; 16-bit block numbers, low byte first
SIDED       equ 1             ; alternating sides
    ELSE
BLK_SECTORS equ 2             ; 512-byte sectors per 1K block
DIR_SECTORS equ 4             ; 64 directory entries
BLK16       equ 0             ; 8-bit block numbers
SIDED       equ 0             ; single sided
    ENDIF
    IF BLK16
SLOT_BYTES  equ 2             ; bytes per block-map slot
    ELSE
SLOT_BYTES  equ 1
    ENDIF

; ==========================================================================
; Entry point
; ==========================================================================

    ; We're in mode 2 (4,5,6,3), executing from bank 4 at 0000.
    ; Motor should still be on from boot sector.

    ; Yellow border = loading system
    ld a, 6
    out (PORT_ULA), a

    ; Keep the loader stack clear of both the CPM3.SYS load range
    ; (C000-FFFF), the bank-6 font/CCP staging (8000-BFFF) and the
    ; loader's own variables.  0800 is free bank-4 RAM and is overwritten
    ; only when init copies the system image down; the directory cache
    ; (DIR_CACHE) starts there and grows up, away from the stack.
    ld sp, 0x0800
    ; lint-exempt: 1ffd  ; no shadow exists yet - CPM3.SYS is not loaded

    ; Ensure motor on
    ld bc, PORT_1FFD
    ld a, PAGING_M2
    out (c), a

    ; The sector data loop runs from bank 3 (see xfer_image).
    ld hl, xfer_image
    ld de, XFER_ADDR
    ld bc, xfer_image_end - xfer_image
    ldir
    call read_directory

    ; No fonts/CCP/FID found yet.  These flags live in bank 6 at A860 so
    ; they survive the system-image copy into bank 4.
    xor a
    ld (LF_FLAGS), a
    ld (LF_CCP_LEN), a
    ld (LF_CCP_LEN + 1), a
    ld (cur_head), a

    ; --- Screen row-address table → bank 6 at A890 ---
    ; Pure data, so it lives here instead of in the 16K CPM3.SYS window.
    ld hl, row_scr_tbl_data
    ld de, 0xA890
    ld bc, 48
    ldir

    ; --- Fonts → bank 6 ---
    ld ix, font_table
    ld b, FONT_COUNT
.font_loop:
    push bc
    push ix
    ld l, (ix + 0)
    ld h, (ix + 1)
    ld e, (ix + 2)
    ld d, (ix + 3)
    ld c, (ix + 4)
    ld b, (ix + 5)             ; BC = byte budget (font size)
    call load_file
    pop ix
    jr nz, .font_next
    ld a, (LF_FLAGS)
    or (ix + 6)
    ld (LF_FLAGS), a
.font_next:
    ld bc, 7
    add ix, bc
    pop bc
    djnz .font_loop

    ; --- CCP.COM → bank 6 at B000 ---
    ld hl, NAME_CCP
    ld de, 0xB000
    ld bc, 4096
    call load_file
    jr nz, .no_ccp
    ; DE = first byte past the staged image
    ex de, hl
    ld bc, 0 - 0xB000
    add hl, bc
    ld (LF_CCP_LEN), hl
    ld a, (LF_FLAGS)
    or 0x08
    ld (LF_FLAGS), a
.no_ccp:

    ; --- CPM3C.SYS → bank 5 at 62C0 ---
    ; The bank-5 screen code and the common stub are a separate file so
    ; CPM3.SYS (loaded at C000) can use the whole bank-3 window.  The screen
    ; code stays where it lands; init copies the common stub to F600.
    ld hl, NAME_SYS2
    ld de, SYS2_STAGE
    ld bc, SYS2_BYTES
    call load_file
    jp nz, load_error

    ; --- RAMDISK.FID first block → bank 6 at 9000 ---
    ld hl, NAME_FID
    ld de, 0x9000
    ld bc, 1024
    call load_file
    jr nz, .no_fid
    ld a, (LF_FLAGS)
    or 0x04
    ld (LF_FLAGS), a
.no_fid:

    ; --- CPM3.SYS → C000 ---
    ; Green border = loading system file
    ld a, 4
    out (PORT_ULA), a
    ld hl, NAME_SYS
    ld de, BIOS_ADDR
    ld bc, 0x4000
    call load_file
    jp nz, load_error

    call hand_over_directory

    ; Cyan border = done, jumping to BIOS
    ld a, 5
    out (PORT_ULA), a
    jp BIOS_ADDR


; ==========================================================================
; read_directory — read the whole directory into DIR_CACHE, once
;   Out: returns only on success (a failed read goes to load_error)
;   Clobbers: AF, BC, DE, HL
;
; Every file lookup scans the directory.  Reading it once, with one
; command, saves each file a seek back to the directory track and a
; revolution or more.  The directory is the first DIR_SECTORS sectors of
; the first data track.
; ==========================================================================
DIR_CACHE equ 0x0800           ; bank 4 above the stack; free until init
                               ; copies the system image into bank 4
    assert DIR_SECTORS <= DPB_SPT, "the directory must fit on one track"
    assert DIR_CACHE + DIR_SECTORS * 512 <= 0x4000, "directory cache must stay in bank 4"

read_directory:
    ld a, DPB_OFF
    call seek_logical          ; the directory starts on the first data track
    ld a, DIR_SECTORS
    ld (run_len), a
    ld a, 1                    ; from sector 1
    ld de, DIR_CACHE
    call fdc_read_to_de
    jp nz, load_error
    ret


; ==========================================================================
; hand_over_directory — leave the directory in bank 7 for the BIOS
;   Clobbers: AF, BC, DE, HL
;
; While the BDOS logs A: in and the CCP starts, the BIOS reads the
; directory three times, a sector at a time and a revolution per sector.
; It serves those reads from this copy instead (boot_dir_hit in
; fdc765.zpa).  Bank 7 is the C: RAM disc, which holds nothing before
; boot: the copy goes after C:'s directory block, which rd_init writes
; fresh, and in front of the signature at its top.
; ==========================================================================
BOOT_DIR equ 0x4400            ; bank 7 in mode 3; must match bios.zpa
    assert BOOT_DIR + DIR_SECTORS * 512 <= 0x8000 - 8, "directory copy overlaps C:'s signature"

hand_over_directory:
    ; lint-exempt: 1ffd  ; no shadow exists yet - the BIOS has not started
    ld bc, PORT_1FFD
    ld a, PAGING_M3            ; bank 7 at 4000 for the copy
    out (c), a
    ld hl, DIR_CACHE
    ld de, BOOT_DIR
    ld bc, DIR_SECTORS * 512
    ldir
    ld bc, PORT_1FFD
    ld a, PAGING_M2
    out (c), a
    ld a, DPB_OFF
    ld (LF_DIR_TRK), a
    ld a, 1                    ; read from sector 1 (read_directory)
    ld (LF_DIR_SEC), a
    ld a, DIR_SECTORS
    ld (LF_DIR_CNT), a
    ret


; ==========================================================================
; find_extent — find the directory entry for one extent of a file
;   In:  (name_ptr) = 11-byte name, (want_ext) / (want_s2) = extent
;   Out: HL = 32-byte entry in DIR_CACHE, Z = found; NZ = no more
;   Clobbers: AF, BC, DE, HL
;
; A file bigger than one extent's block map (16 slots on the 180K
; layout, 8 on the 720K one) continues in further directory entries with
; EX/S2 incremented, so the loader walks them in turn.
; ==========================================================================
find_extent:
    ld hl, DIR_CACHE
    ld a, DIR_SECTORS * 16     ; 16 entries per sector
    ld (entry_count), a
.fe_entry:
    ld (entry_ptr), hl
    ld a, (hl)
    cp 0xE5
    jr z, .fe_next
    or a                       ; user 0 only
    jr nz, .fe_next
    ; name match
    inc hl
    ld de, (name_ptr)
    ld b, 11
.fe_cmp:
    ld a, (de)
    ld c, a
    ld a, (hl)
    and 0x7F
    cp c
    jr nz, .fe_next
    inc hl
    inc de
    djnz .fe_cmp
    ; extent match: EX holds the low five bits of the logical extent and
    ; S2 the rest (mkdsk writes extent & 0x1F / extent >> 5).
    ld a, (want_ext)
    and 0x1F
    cp (hl)
    jr nz, .fe_next
    inc hl
    inc hl
    ld a, (hl)                 ; S2
    and 0x3F
    ld c, a
    ld a, (want_ext)
    rrca
    rrca
    rrca
    rrca
    rrca
    and 0x3F
    cp c
    jr nz, .fe_next
    ld hl, (entry_ptr)
    xor a                      ; Z = found
    ret
.fe_next:
    ld hl, (entry_ptr)
    ld de, 32
    add hl, de
    ld a, (entry_count)
    dec a
    ld (entry_count), a
    jr nz, .fe_entry
    or 1                       ; NZ = no more extents
    ret


; ==========================================================================
; load_file — find a file and load up to BC bytes of it
;   In:  HL = 11-byte name, DE = destination, BC = byte budget
;   Out: Z + DE = first byte past the loaded data; NZ = not found
;   Clobbers: AF, BC, DE, HL, IX
;
; The block map ends at the first zero slot and the file ends after its
; last extent, so a short file stops early.  The budget caps the transfer
; where a staging area is smaller than a whole block (a font, or the
; top of bank 5 for CPM3C.SYS); it is truncated down to whole 512-byte sectors so a
; partial sector is never read past the target.
; ==========================================================================
load_file:
    ld (name_ptr), hl
    ld (load_dest), de
    ; Byte budget, rounded down to whole 512-byte sectors: clearing the low
    ; byte and bit 0 of the high byte drops the low nine bits of BC, so a
    ; partial sector is never read past the staging area it was given.
    ld a, b
    and 0xFE
    ld b, a
    ld c, 0
    ld (budget), bc
    xor a
    ld (want_ext), a

    call find_extent
    jp nz, .lf_missing
    push hl
    pop ix                     ; IX = directory entry

.lf_block:
    ld hl, (budget)
    ld a, h
    or l
    jp z, .lf_done             ; budget exhausted
    call block_number          ; DE = block number (0 = end of file)
    ld a, d
    or e
    jr z, .lf_next_extent      ; end of this extent's map
    ; DE * BLK_SECTORS = first absolute data-area sector of the block
    ex de, hl
    inc hl
    ld (run_next), hl          ; the block that would continue this run
    dec hl
    add hl, hl
    IF BLK_SECTORS == 4
    add hl, hl
    ENDIF
    ld (sector_num), hl
    ld a, BLK_SECTORS
    ld (sect_left), a

    ; A file is usually written in block order, so take every following
    ; slot that holds the next block into the same run: read_run can then
    ; read a whole track with one command.
.lf_extend:
    push ix
    pop hl
    ld de, (entry_ptr)
    or a
    sbc hl, de                 ; L = this slot's offset in the block map
    ld a, l
    cp 16 - SLOT_BYTES
    jr nc, .lf_run             ; no slot after this one
    ld bc, SLOT_BYTES
    add ix, bc
    call block_number          ; DE = the next slot's block
    ld hl, (run_next)
    ld a, l
    cp e
    jr nz, .lf_unstep          ; not the next block, or the end of the map
    ld a, h
    cp d
    jr nz, .lf_unstep
    inc de
    ld (run_next), de
    ld a, (sect_left)
    add a, BLK_SECTORS
    ld (sect_left), a
    jr .lf_extend
.lf_unstep:
    ld bc, 0 - SLOT_BYTES
    add ix, bc                 ; back to the run's last slot

.lf_run:
    call read_run              ; A = sectors read
    jp nz, load_error
    ld b, a
    ; 512 bytes of the budget per sector.  The budget is whole sectors, so
    ; its low byte stays zero and the high byte drops by two per sector.
    ld a, (budget + 1)
    sub b
    sub b
    ld (budget + 1), a
    jr z, .lf_done
    ld a, (sect_left)
    sub b
    ld (sect_left), a
    jr nz, .lf_run

    ; advance to the next block-number slot; the map has 16 bytes
    ld bc, SLOT_BYTES
    add ix, bc
    push ix
    pop hl
    ld de, (entry_ptr)
    or a
    sbc hl, de
    ld a, l
    cp 16
    jp c, .lf_block
    ; a full map: go on to the next extent

.lf_next_extent:
    ; The map ran out of blocks.  Those blocks must hold every record the
    ; extent's RC claims, or the map was cut short and the file is
    ; truncated: report it as missing rather than boot on a partial CCP or
    ; common stub.  Each map byte is 8 records on both layouts (one 1K
    ; block, or half of a 16-bit 2K block number).
    push ix
    pop hl
    ld de, (entry_ptr)
    or a
    sbc hl, de                 ; L = map bytes used (at most 16)
    ld a, l
    add a, a
    add a, a
    add a, a                   ; A = records the map covers (at most 128)
    ex de, hl
    ld de, 15
    add hl, de                 ; HL -> RC
    cp (hl)
    jr c, .lf_missing          ; fewer records than RC: truncated
    ; The file continues in the next extent, unless that entry does not
    ; exist (then the file simply ended here).
    ld a, (want_ext)
    inc a
    ld (want_ext), a
    call find_extent
    jr nz, .lf_done
    push hl
    pop ix
    jp .lf_block

.lf_done:
    ld de, (load_dest)
    xor a                      ; Z = found
    ret
.lf_missing:
    or 1                       ; NZ = not found
    ret


; ==========================================================================
; block_number — read the block number in the current directory slot
;   In:  IX = directory entry with the slot pointer in +16
;   Out: DE = block number (0 = end of file)
;   Clobbers: AF, DE
; ==========================================================================
block_number:
    IF BLK16
    ld e, (ix + 16)
    ld d, (ix + 17)            ; 16-bit block numbers are low byte first
    ELSE
    ld e, (ix + 16)
    ld d, 0
    ENDIF
    ret


NAME_SYS:   db "CPM3    SYS"
NAME_SYS2:  db "CPM3C   SYS"
NAME_CCP:   db "CCP     COM"
NAME_FID:   db "RAMDISK FID"
NAME_51:    db "FONT51  BIN"
NAME_32:    db "FONT32  BIN"
NAME_64:    db "FONT64  BIN"

; Staged to bank 6 at A890 (see screen.zpa _row_scr_tbl).
row_scr_tbl_data:
    dw 0x4000, 0x4020, 0x4040, 0x4060, 0x4080, 0x40A0, 0x40C0, 0x40E0
    dw 0x4800, 0x4820, 0x4840, 0x4860, 0x4880, 0x48A0, 0x48C0, 0x48E0
    dw 0x5000, 0x5020, 0x5040, 0x5060, 0x5080, 0x50A0, 0x50C0, 0x50E0

FONT_COUNT  equ 3
font_table:
    dw NAME_51, 0x8000
    db 2048 & 0xFF, 2048 >> 8, 0x01
    dw NAME_32, 0x8800
    db 2048 & 0xFF, 2048 >> 8, 0x02
    dw NAME_64, 0x9400
    db 2048 & 0xFF, 2048 >> 8, 0x10

; Hand-off block for the OS: bank 6, outside the image.
LF_FLAGS    equ 0xA860         ; bit 0=font51, 1=font32, 2=fid, 3=ccp, 4=font64
LF_CCP_LEN  equ 0xA861         ; word: bytes staged at B000 (0 = no CCP)
LF_DIR_TRK  equ 0xA863         ; logical track of the directory copy in bank 7
LF_DIR_SEC  equ 0xA864         ; its first sector ID
LF_DIR_CNT  equ 0xA865         ; its sectors (must match bios.zpa)
; Bank-5 staging for CPM3C.SYS (the bank-5 screen code, then the common
; stub).  Must match SYS2_STAGE in bios.zpa: the screen code runs where it
; lands, just above the 24x80 buffer (5B00-62BF), and the budget runs to
; the top of bank 5 (mapped at 4000-7FFF in this mode).
SYS2_STAGE  equ 0x62C0
SYS2_BYTES  equ 0x8000 - SYS2_STAGE


; ==========================================================================
; seek_logical — seek to a logical track, selecting the head
;   In:  A = logical track
;   Out: nothing
;   Clobbers: AF, BC
; ==========================================================================
seek_logical:
    IF SIDED
    ld b, a
    and 1
    ld (cur_head), a           ; alternating sides: head = track & 1
    ld a, b
    srl a                      ; cylinder = track / 2
    ENDIF
    jp fdc_seek


; ==========================================================================
; div_hl_c — divide HL by C
;   In:  HL = dividend, C = divisor
;   Out: A = quotient, C = remainder
;   Clobbers: AF, B, HL
; ==========================================================================
div_hl_c:
    ld b, 0
.dh_loop:
    ld a, h
    or a
    jr nz, .dh_sub             ; more than 255 left: definitely >= C
    ld a, l
    cp c
    jr c, .dh_done
.dh_sub:
    ld a, l
    sub c
    ld l, a
    jr nc, .dh_no_borrow
    dec h
.dh_no_borrow:
    inc b
    jr .dh_loop
.dh_done:
    ld c, l                    ; C = remainder
    ld a, b                    ; A = quotient
    ret


; read_run — read the next sectors of a run with one READ DATA
;   In:  sector_num = first absolute data-area sector, sect_left = sectors
;        left in the run, budget = bytes left, load_dest = destination
;   Out: Z = success, A = sectors read, sector_num and load_dest moved past
;        them; NZ = error
;   Clobbers: AF, BC, DE, HL
;
; One command per sector misses the next sector on a 1:1 disc: the CPU
; work between commands outlasts the 3 ms gap, and each sector then costs
; a revolution.  One command for the rest of the track reads it all in
; one turn.  The count stops at the end of the track, at the end of the
; budget, and before the sector that would reach xfer_read at XFER_ADDR,
; which fdc_read_common then reads on its own and bounces.
read_run:
    ld hl, (sector_num)
    ld c, DPB_SPT
    call div_hl_c              ; A = track offset, C = sector within track
    add a, DPB_OFF             ; A = logical track
    push bc                    ; Save C (sector) — fdc_seek clobbers BC  ; lint: ignore
    call seek_logical
    pop bc
    ld a, DPB_SPT
    sub c
    ld b, a                    ; B = sectors to the end of the track
    ld a, (sect_left)
    cp b
    jr nc, .track
    ld b, a
.track:
    ld a, (budget + 1)
    srl a                      ; whole sectors left in the budget
    cp b
    jr nc, .budget
    ld b, a
.budget:
    ld hl, XFER_ADDR
    ld de, (load_dest)
    or a
    sbc hl, de                 ; bytes from the destination up to xfer_read
    ld a, h
    srl a                      ; whole sectors that fit below it
    jr nz, .room
    inc a                      ; none: one sector, bounced
.room:
    cp b
    jr nc, .count
    ld b, a
.count:
    ld a, b
    ld (run_len), a
    ld a, c
    inc a                      ; R = first sector ID (1-based)
    ld de, (load_dest)
    call fdc_read_to_de
    ret nz                     ; Error
    ld a, (run_len)
    ld c, a
    ld b, 0
    ld hl, (sector_num)
    add hl, bc
    ld (sector_num), hl
    ld hl, (load_dest)
    add a, a
    add a, h                   ; + 512 bytes per sector
    ld h, a
    ld (load_dest), hl
    ld a, c                    ; A = sectors read
    cp a                       ; Z = success
    ret

load_dest:    dw 0
budget:       dw 0
sector_num:   dw 0
name_ptr:     dw 0
entry_ptr:    dw 0
sect_left:    db 0
entry_count:  db 0
want_ext:     db 0
cur_head:     db 0

load_error:
    ld a, 2                    ; Red border
    out (PORT_ULA), a
    jr $


; ==========================================================================
; FDC routines (minimal, for loader use only)
; ==========================================================================

; fdc_seek — Seek to cylinder A, keeping the selected head
;   In: A = cylinder
;   Clobbers: AF, BC
fdc_seek:
    ld (cur_track), a          ; Cache cylinder for READ commands
    push af
    ld a, 0x0F                 ; SEEK
    call fdc_send
    ld a, (cur_head)
    rlca
    rlca                       ; HD in bit 2, US=0
    call fdc_send
    pop af
    call fdc_send              ; NCN = cylinder
    ; Wait for seek complete
.sense:
    ld a, 0x08                 ; SENSE INTERRUPT STATUS
    call fdc_send
    call fdc_recv              ; ST0
    push af                    ; Save ST0 (fdc_recv clobbers BC)
    call fdc_recv              ; PCN (discard)
    pop af                     ; A = ST0
    bit 5, a                   ; Seek End?
    jr z, .sense
    ret


; fdc_read_to_de — Read run_len sectors from one track to address in DE
;   In: A = first sector ID, DE = destination, run_len = sectors (only one
;       when the run would reach XFER_ADDR)
;   Out: Z = success, NZ = error
;   Clobbers: AF, BC, DE, HL
fdc_read_to_de:
    ex de, hl                  ; HL = destination
    ; Fall through

fdc_read_common:
    push hl                    ; Save destination
    push af                    ; Save sector ID

    ld a, 0x46                 ; READ DATA (MFM)
    call fdc_send
    ld a, (cur_head)
    rlca
    rlca                       ; HD in bit 2, US=0
    call fdc_send
    ld a, (cur_track)
    call fdc_send              ; C = cylinder
    ld a, (cur_head)
    call fdc_send              ; H = head
    pop af                     ; Sector ID
    push af
    call fdc_send              ; R = sector ID
    ld a, 2
    call fdc_send              ; N = 512
    pop af
    ld hl, run_len
    add a, (hl)
    dec a
    call fdc_send              ; EOT = the run's last sector
    ld a, 0x2A
    call fdc_send              ; GPL
    ld a, 0xFF
    call fdc_send              ; DTL

    ; Read the run with the loop in bank 3.  A sector bound for the top of
    ; bank 3 would overwrite that loop, so it goes through bounce_buffer and is
    ; copied up once the read is over (see XFER_ADDR); read_run sends such a
    ; sector on its own.
    pop hl                     ; Destination
    ld de, 0                   ; no copy afterwards
    push hl
    ld bc, 0 - (XFER_ADDR - 511)
    add hl, bc                 ; C: the sector would reach XFER_ADDR
    pop hl
    jr nc, .direct
    ex de, hl                  ; DE = destination to copy to afterwards
    ld hl, bounce_buffer
.direct:
    ld (bounce_dest), de       ; 0 = read in place
    ld a, (run_len)
    add a, a
    ld d, a                    ; D = 256-byte pages, two per sector
    call XFER_ADDR

    ; Read 7 result bytes — save ST0/ST1 before fdc_recv clobbers BC
    call fdc_recv              ; ST0
    push af
    call fdc_recv              ; ST1
    push af
    call fdc_recv              ; ST2
    call fdc_recv              ; C
    call fdc_recv              ; H
    call fdc_recv              ; R
    call fdc_recv              ; N
    pop bc                     ; B = ST1
    pop af                     ; A = ST0
    and 0xC0
    cp 0x80
    jr nc, .read_err
    ld a, b                    ; ST1
    and 0x37
    ret nz                     ; NZ = error
    ld de, (bounce_dest)
    ld a, d
    or e
    ret z                      ; read in place: Z = no errors
    ld hl, bounce_buffer
    ld bc, 512
    ldir                       ; overwrites the bank-3 loop (see XFER_ADDR)
    xor a                      ; Z = no errors
    ret
.read_err:
    or 1                       ; NZ = error
    ret

; xfer_read — the data phase of one READ DATA, run from bank 3
;   In:       HL = destination, D = 256-byte pages to read
;   Out:      HL = first byte past the data read
;   Clobbers: AF, BC, DE, HL
;
; The loader runs from bank 4, which the ULA contends on the +2A/+3.
; While the screen is being drawn, a polled loop there takes longer per
; byte than the 32 us between bytes from the disc, and the read overruns.
; Bank 3 is never contended, so this loop is copied to XFER_ADDR at the top
; of it and runs from there.
;
; XFER_ADDR sits above everything the loader stages except the last sector
; of CPM3.SYS (FE00-FFFF).  fdc_read_common reads that sector into
; bounce_buffer and copies it up after the result phase.  It is always
; the last read: it uses up the final 512 bytes of the 16K budget, so
; load_file stops there, and CPM3.SYS is the last file loaded.  The copy overwriting this loop is therefore
; harmless.
XFER_ADDR equ 0xFF80

xfer_image:
    PHASE XFER_ADDR
xfer_read:
    ld bc, PORT_FDC_ST
    ld e, 0                    ; E wraps after 256 bytes
.byte:
    in a, (c)
    jp p, .byte                ; RQM = 0: not yet
    and 0x20                   ; EXM = 0: the command left execution phase
    ret z
    ld b, high PORT_FDC_DT
    ini                        ; reads BC before decrementing B
    ld b, high PORT_FDC_ST
    dec e
    jr nz, .byte
    dec d
    jr nz, .byte
    ret
    DEPHASE
xfer_image_end:
    assert xfer_image_end - xfer_image <= 0x10000 - XFER_ADDR, "xfer_read does not fit above XFER_ADDR"


; fdc_send — Send byte in A to FDC
;   Clobbers: AF, BC
fdc_send:
    push af
    ld bc, PORT_FDC_ST
.wait:
    in a, (c)
    jp p, .wait
    pop af
    ld bc, PORT_FDC_DT
    out (c), a
    ret

; fdc_recv — Read byte from FDC
;   Out: A = byte
;   Clobbers: BC
fdc_recv:
    ld bc, PORT_FDC_ST
.wait:
    in a, (c)
    jp p, .wait
    ld bc, PORT_FDC_DT
    in a, (c)
    ret


; Variables
cur_track: db 0xFF             ; Cached cylinder position
bounce_dest: dw 0              ; where a bounced sector goes (0 = none)
run_len:   db 1                ; sectors in the current READ DATA
run_next:  dw 0                ; block that would extend the current run

; A sector that would overwrite xfer_read is read here first
bounce_buffer: ds 512
