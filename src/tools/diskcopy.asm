; DISKCOPY.COM - copy one disc to another, track by track
;
; Usage:  DISKCOPY A: B:        (any pair of A: and B:, including the same
;                                drive twice: A: A: or B: B:)
;
; The source layout is detected with DD_LOGIN (the login probe reads the
; boot sector's AMSDOS spec, or the sector-ID group for CPC discs), and the
; copy uses the source's XDPB for both drives.
;
; Each pass reads whole logical tracks into the available TPA, with up
; to 29 extra sectors in an empty RAM disc. When both roles are on one
; drive the user is asked to swap the discs between the two halves of the
; pass; with two drives each track is read and written straight away.
;
; The target does not have to be formatted: before a track's data is
; written, the target track is formatted with the source track's own ID
; layout.  The layout is captured while reading (repeated DD_READ_ID walks
; the IDs in physical order), so the interleave and skew are preserved
; instead of being re-chosen, and format+write happen in one visit to the
; cylinder instead of two sweeps.
;
; Keep geometry on row 1, the live disk position and percentage on row 3,
; and a temporary prompt on row 5. A: A: labels the media A: and B: while
; both sets of DD_* calls still address physical unit 0 (likewise for B: B:).
;
; Every target track is read back with DD_CHECK_SECTOR straight after it is
; written, so a write that silently failed is caught while the data is still
; in the buffer.
;
; Build: sjasmplus --raw=build/diskcopy.com src/tools/diskcopy.asm

    org 0x0100

BDOS           equ 0x0005
F_CONOUT       equ 2
F_DIRECT       equ 6            ; direct console I/O (E=FF: read without echo)
F_PSTR         equ 9
F_RESET        equ 13

ESC            equ 27
LG_SAVECOLS    equ 0xA8C5       ; bank 6 physical width saved on entering 24x80
TAIL           equ 0x0080
USERF_OFFSET   equ 90           ; USERF = bios_visible + 3*30

; XBIOS extended jumpblock entries
DD_INIT         equ 0x0080
DD_READ_SECTOR  equ 0x0086
DD_WRITE        equ 0x0089
DD_CHECK_SECTOR equ 0x008C
DD_FORMAT       equ 0x008F
DD_LOGIN        equ 0x0092
DD_READ_ID      equ 0x009B

SECTOR_SIZE    equ 512

; Reserve the last page below BDOS/RSXs for the common XDPB and stack.
; Each captured CHRN takes four bytes, including sectors held in bank 7.
; The first 1K of startup code can hold two extra sectors without C:.
; With C: the first 512 bytes stage bank moves instead.
sector         equ 0x0100
LOCAL_SECTORS  equ 2
BUF            equ 0x0F00
TPA_MAX        equ (0xF500 - BUF) / SECTOR_SIZE
RAM_SECTORS    equ (RAM_END - RAM_START) / SECTOR_SIZE
LAYOUT         equ BUF - (TPA_MAX + RAM_SECTORS) * 4
    assert BUF + TPA_MAX * SECTOR_SIZE == 0xF500
    assert (TPA_MAX + RAM_SECTORS) * SECTOR_SIZE == 72 * 1024

; XDPB field offsets
XDPB_PSH       equ 15
XDPB_SIDES     equ 17
XDPB_TRACKS    equ 18
XDPB_SECTS     equ 19
XDPB_SSIZE     equ 21

; ==========================================================================
; Entry
; ==========================================================================
WORK_END equ 0xC000             ; XDPB must be in bank 3 (C000 or above)
start:
    include "tpa.inc"
    ; USERF address, from the WBOOT vector in page zero.
    ld hl, (0x0001)
    dec hl
    dec hl
    dec hl
    ld de, USERF_OFFSET
    add hl, de
    ld (userf_call + 1), hl

    ; ---- Command tail: two unit letters, "A:" and "B:" ----
    ld hl, TAIL
    ld a, (hl)
    or a
    jp z, usage
    inc hl
    call skip_spaces
    call parse_unit
    jp c, usage
    ld (src_unit), a
    call skip_spaces
    call parse_unit
    jp c, usage
    ld (dst_unit), a
    call tail_end_ok
    jp nz, usage                  ; lint: ignore - Z flag is the result

    ; Label the source after its unit and the target after the other
    ; letter. Only src_unit and dst_unit ever go to the disc driver.
    ld a, (src_unit)
    xor 1
    ld (target_label), a
    ld b, a
    ld a, (dst_unit)
    xor b
    ld (same_drive), a

    ; Select compact fields on a 32-column console. ESC Y takes column+32.
    ld de, width_pb
    ld c, 49                    ; SCB console width minus one
    call BDOS
    inc a
    cp 80
    jr nz, .physical
    ; Keep the percentage on the visible page in virtual 80-column mode.
    ld hl, columns
    ld de, LG_SAVECOLS
    ld bc, 1
    xor a
    call bank_move
    ld a, (columns)
.physical:
    ld (columns), a
    add a, 32 - 4
    ld (pct_col), a

    ; No media access before the user has put the source in the drive.
    call prompt_for_source
    call disk_changed

    ld a, (7)                    ; high byte of BDOS entry or first RSX
    cp 0xF6                      ; cap at the size of the CHRN table
    jr c, .ceiling
    ld a, 0xF6
.ceiling:
    dec a
    ld h, a
    ld l, 0
    ld (xdpb_ptr), hl
    sub BUF >> 8
    srl a                        ; whole sectors, rounded down
    ld (tpa_sectors), a
    add a, a
    add a, BUF >> 8
    ld (buf_limit), a            ; high byte of first byte past TPA data

    ld hl, DD_LOGIN
    ld (userf_dw), hl
    ld a, (src_unit)
    ld c, a
    ld ix, (xdpb_ptr)
    call userf_call
    jp nc, bad_geometry

    ; ---- Geometry checks ----
    ld ix, (xdpb_ptr)
    ld a, (ix + XDPB_SSIZE)
    or a
    jp nz, bad_sector_size
    ld a, (ix + XDPB_SSIZE + 1)
    cp 2
    jp nz, bad_sector_size       ; 512 = 0x0200

    ld a, (ix + XDPB_TRACKS)
    or a
    jp z, bad_geometry
    ld (tracks), a
    ld a, (ix + XDPB_SIDES)
    cp 2
    jp nc, bad_geometry
    ld (sides), a

    ; Wide DS adds "  Side n" (eight columns). Compact DS replaces
    ; "  Sector " with " Side n S", keeping the number at column 15.
    ld a, (columns)
    cp 32
    ld a, 32 + 15
    jr z, .cols
    ld a, (sides)
    rlca
    rlca
    rlca
    add a, 32 + 26
.cols:
    ld (sector_col), a
    add a, 3
    ld (action_col), a

    ld a, (ix + XDPB_SECTS)
    or a
    jp z, bad_geometry
    cp 33
    jp nc, bad_geometry
    ld (sectors), a
    ld b, a
    ld a, (ix + XDPB_PSH)
    cp 4
    jp nc, bad_geometry
    ld (psh), a
    ; The XBIOS takes a 128-byte record number in E, so
    ; sectors << psh has to stay inside a byte.
    ld c, a
    ld a, b
.psh_scale:
    dec c
    jp m, .psh_done
    sla a
    jp c, bad_geometry
    jr .psh_scale
.psh_done:
    or a
    jp z, bad_geometry

    ; total logical tracks = tracks per side << sides
    ld a, (tracks)
    ld b, a
    ld a, (sides)
    or a
    jr z, .total_ready
    ld a, b
    add a, a
    jp c, bad_geometry
    ld b, a
.total_ready:
    ld a, b
    or a
    jp z, bad_geometry
    ld (total_tracks), a

    ; One operation per read, write and check, plus one format per track.
    ; At most 255 * (3 * 32 + 1) = 24735. Count in sectors, not bytes.
    ld a, (sectors)
    ld e, a
    ld d, 0
    ld hl, 0
    ld a, (total_tracks)
    ld b, a
.size:
    add hl, de
    djnz .size
    push hl
    ld d, h
    ld e, l
    add hl, hl
    add hl, de
    ld e, a
    ld d, 0
    add hl, de
    ld (work_total), hl
    pop hl
    srl h                       ; two 512-byte sectors per KiB
    rr l
    push hl
    call title
    ld de, msg_geometry
    call pstr
    pop hl
    call print_number
    ld a, (sides)
    or a
    ld de, msg_ss
    jr z, .side
    ld de, msg_ds
.side:
    call pstr
    ld a, (tracks)
    call print_dec
    ld de, msg_tracks_line
    call pstr
    ld a, (sectors)
    call print_dec
    ld a, (columns)
    cp 32
    ld de, msg_sectors_line
    jr nz, .size_label
    ld de, msg_short_size
.size_label:
    call pstr
    call destination
    call draw_percent

    jp plan_pass

; ==========================================================================
; Command tail
; ==========================================================================
; parse_unit - read "A:" / "B:" and return the unit number
;   In:       HL = pointer into the tail
;   Out:      A = 0 or 1, HL advanced; carry set on a bad or missing unit
;   Clobbers: AF, B, HL
parse_unit:
    ld a, (hl)
    or a
    jr z, .bad
    cp 0x0D
    jr z, .bad
    and 0xDF
    cp 'A'
    jr c, .bad
    cp 'B' + 1
    jr nc, .bad
    sub 'A'
    ld b, a
    inc hl
    ld a, (hl)
    cp ':'
    jr nz, .done
    inc hl
.done:
    ld a, b
    and a                        ; clear carry
    ret
.bad:
    scf
    ret

; skip_spaces - advance HL past spaces and tabs
;   Clobbers: AF, HL
skip_spaces:
    ld a, (hl)
    cp ' '
    jr z, .next
    cp 9
    ret nz
.next:
    inc hl
    jr skip_spaces

; tail_end_ok - Z set when only spaces remain
;   In:       HL = tail pointer
;   Clobbers: AF, HL
tail_end_ok:
    ld a, (hl)
    or a
    ret z
    cp 0x0D
    ret z
    cp ' '
    jr nz, .junk
    inc hl
    jr tail_end_ok
.junk:
    or a
    ret

; title - clear the screen and start the copy heading.
;   In: src_unit, columns
;   Out: source disk printed
;   Clobbers: AF, BC, DE, HL
title:
    ld de, msg_clear
    call pstr
    ld a, (columns)
    cp 32
    jr z, .unit
    ld de, msg_title
    call pstr
.unit:
    ld a, (src_unit)
    jp print_unit

; destination - finish the heading with the target disk.
;   In: target_label
;   Out: target printed
;   Clobbers: AF, BC, DE, HL
destination:
    ld de, msg_to
    call pstr
    ld a, (target_label)
    jp print_unit

; prompt_for_source - distinguish media labels from physical drives.
;   In: src_unit, target_label, same_drive
;   Out: user confirmed the reformat warning
;   Clobbers: AF, BC, DE, HL
prompt_for_source:
    call title
    call destination
    ld a, (same_drive)
    or a
    jr z, .warn
    ld de, msg_one_drive
    call pstr
    ld a, (src_unit)
    call print_unit
.warn:
    ld de, msg_row3
    call pstr
    ld a, (target_label)
    call print_unit
    ld de, msg_target_wiped
    call pstr
    ld a, (same_drive)
    or a
    jr z, .separate
    ld a, (columns)
    cp 32
    ld de, msg_inline
    jr nz, .insert
.separate:
    ld de, msg_separate
.insert:
    call pstr
    ld a, (src_unit)
    call print_unit
    ld a, (same_drive)
    or a
    jr nz, .wait
    ld de, msg_and
    call pstr
    ld a, (target_label)
    call print_unit
.wait:
    ld de, msg_start_key
    call pstr
    jp wait_key

; ==========================================================================
; Failures
; ==========================================================================
bad_geometry:
    ld de, msg_bad_geometry
    call pstr
    ld c, F_RESET
    call BDOS
    rst 0

bad_sector_size:
    ld de, msg_bad_sector_size
    call pstr
    rst 0

usage:
    ld de, msg_usage
    call pstr
    rst 0

width_pb:         db 0x1A, 0, 0, 0
msg_clear:        db ESC, '*', '$'
msg_title:        db "Copying ", '$'
msg_to:           db " to ", '$'
msg_one_drive:    db "  Use only drive ", '$'
msg_target_wiped: db " will be reformatted.", '$'
msg_inline:       db " Insert ", '$'
msg_separate:     db 13, 10, 13, 10, "Insert ", '$'
msg_and:          db " & ", '$'
msg_geometry:     db " (", '$'
msg_ss:           db "K SS ", '$'
msg_ds:           db "K DS ", '$'
msg_tracks_line:  db "T ", '$'
msg_sectors_line: db " * 512 bytes)", '$'
msg_short_size:   db "*512)", '$'

msg_bad_geometry:
    db 13, 10, "Unreadable or unsupported source disk.", 13, 10, '$'
msg_bad_sector_size:
    db 13, 10, "Requires 512-byte sectors.", 13, 10, '$'

; The copy loop never returns to the startup routines and messages.
msg_usage:
    db "DISKCOPY source: target:", 13, 10
    db "  Two drives: A: B:", 13, 10
    db "  One drive:  A: A: or B: B:", 13, 10
    db "Target formatted and verified.", 13, 10, '$'

    assert $ >= sector + SECTOR_SIZE, "startup scratch overlaps live code"

    include "ram7.inc"
    ; A TPA-only copy can also overwrite the RAM disc checks.
    assert $ >= sector + LOCAL_SECTORS * SECTOR_SIZE, "local sectors overlap copy loop"

; plan_pass - compute capacity in sectors without a 16-bit byte overflow.
;   In: validated geometry and available TPA
;   Out: per_pass in whole tracks, falls through to the copy loop
;   Clobbers: AF, BC, DE, HL, IX, IY ; lint: ignore
plan_pass:
    ld a, (same_drive)
    or a
    jr z, .per_pass_one
    call ram7_empty
    ld hl, BUF                   ; bank 7 drains into the start of BUF
    ld b, RAM_SECTORS
    jr z, .capacity
    ld hl, sector                ; local overflow lives in startup itself
    ld b, LOCAL_SECTORS
.capacity:
    ld (wrap_to), hl
    ld a, (tpa_sectors)
    add a, b
    ld l, a
    ld h, 0
    ld a, (sectors)
    ld c, a
    call div_hl_c
    ld a, l
    jr .per_pass_ready
.per_pass_one:
    ld a, 1
.per_pass_ready:
    ld b, a
    ld a, (total_tracks)
    cp b
    jr nc, .per_pass_ok
    ld b, a
.per_pass_ok:
    ld a, b
    ld (per_pass), a

    ; ---- Copy ----
    xor a
    ld (cur_track), a
.pass_loop:
    ld hl, RAM_START
    ld (ram_ptr), hl
    ; chunk = min(per_pass, total - cur_track)
    ld a, (per_pass)
    ld b, a
    ld a, (total_tracks)
    ld c, a
    ld a, (cur_track)
    ld d, a
    ld a, c
    sub d
    cp b
    jr nc, .chunk_ok
    ld b, a
.chunk_ok:
    ld a, b
    ld (chunk), a

    ; Read the chunk from the source.
    xor a
    ld (xfer_op), a
    call do_chunk

    ; Same drive: swap the target in before writing.
    ld a, (same_drive)
    or a
    jr z, .write_now
    ld a, (target_label)
    call prompt_swap
    call disk_changed
.write_now:
    ld a, 1
    ld (xfer_op), a
    call do_chunk

    ; Advance past the chunk.
    ld a, (cur_track)
    ld b, a
    ld a, (chunk)
    add a, b
    ld (cur_track), a
    ld b, a
    ld a, (total_tracks)
    cp b
    jr z, .copied

    ; Same drive: the source has to go back for the next pass.
    ld a, (same_drive)
    or a
    jr z, .pass_loop
    ld a, (src_unit)
    call prompt_swap
    call disk_changed
    jr .pass_loop

.copied:
    ld de, msg_clear_status
    call pstr
    ld a, (columns)
    cp 32
    ld de, msg_done
    jr nz, .wide
    ld de, msg_short_done
.wide:
    call pstr
    ld a, (total_tracks)
    call print_dec
    ld de, msg_done_tracks
    call pstr
    ld a, 100
    ld (percent), a
    call draw_percent
    call crlf

    ; Let the BDOS probe the drives again (the target changed).
    ld c, F_RESET
    call BDOS
    rst 0

; ==========================================================================
; Copy engine
; ==========================================================================
; do_chunk - transfer `chunk` logical tracks between the drives
;   In:       cur_track, chunk, xfer_op (0 = read source, 1 = write target)
;   Out:      buffer filled/emptied, layout tables built/used
;   Clobbers: everything ; lint: ignore
do_chunk:
    ld hl, BUF
    ld (buf_ptr), hl
    ld hl, LAYOUT
    ld (layout_ptr), hl
    ld (layout_fill), hl
    ld a, (cur_track)
    ld (t_track), a
    ld a, (chunk)
    ld (t_left), a
.track_loop:
    call set_track_geom
    call show_track

    ld a, (xfer_op)
    or a
    jr nz, .write_track

    ; --- Read: capture the source track's ID layout, then its data ---
    ld de, st_read
    call show_action
    ld de, msg_read_fail
    ld (fail_msg), de
    call collect_ids
    jr nc, .failed
    call transfer_sectors
    jr nc, .failed
    jr .next_track

    ; --- Write: format the target track as the source has it, then data ---
.write_track:
    ld hl, (buf_ptr)
    ld (track_buf), hl
    ld de, st_format
    call show_action
    ld de, msg_format_fail
    ld (fail_msg), de
    call format_track
    jr nc, .failed
    call advance_progress
    ld de, st_write
    call show_action
    ld de, msg_write_fail
    ld (fail_msg), de
    call transfer_sectors
    jr nc, .failed

    ; Read the target track back and compare it with what we wrote.
    ld de, st_verify
    call show_action
    ld de, msg_verify_fail
    ld (fail_msg), de
    call verify_track
    jr nc, .failed

.next_track:
    ld a, (t_track)
    inc a
    ld (t_track), a
    ld a, (t_left)
    dec a
    ld (t_left), a
    jp nz, .track_loop
    ret

.failed:
    ld (last_error), a
    call crlf
    ld de, (fail_msg)
    call pstr
    jp report_track

; collect_ids - copy the source track's sector IDs in physical order
;   In:       t_track, sectors, src_unit, cur_cyl, cur_side
;   Out:      *layout_fill = sectors * 4 bytes (C, H, R, N);
;             carry set OK, or carry clear + A = error
;   Clobbers: everything ; lint: ignore
;
; Repeated READ ID returns the IDs in the order they come round the track
; (which is how the ROM discovers a layout).  C and H are replaced with the
; target's cylinder and head; R and N are kept, so the target is laid out
; exactly as the source was, interleave and skew included.
collect_ids:
    ld a, (sectors)
    ld (t_ids), a
.loop:
    ld hl, DD_READ_ID
    ld (userf_dw), hl
    ld a, (src_unit)
    ld c, a
    ld a, (t_track)
    ld d, a
    ld ix, (xdpb_ptr)
    call userf_call
    jr nc, .fail
    ; HL = dd_results: count, ST0, ST1, ST2, C, H, R, N
    ld de, (layout_fill)
    ld a, (cur_cyl)
    ld (de), a
    inc de
    ld a, (cur_side)
    ld (de), a
    inc de
    ld a, 6
    add a, l
    ld l, a
    jr nc, .no_carry
    inc h
.no_carry:
    ld a, (hl)                    ; R
    ld (de), a
    inc de
    inc hl
    ld a, (hl)                    ; N
    ld (de), a
    inc de
    ld (layout_fill), de
    ld a, (t_ids)
    dec a
    ld (t_ids), a
    jr nz, .loop
    scf
    ret
.fail:
    or a
    ret

; format_track - lay down the target track with the captured layout
;   In:       t_track, dst_unit, layout_ptr, XDPB (gaps, sector size)
;   Out:      carry set OK, or carry clear + A = error;
;             layout_ptr advanced past this track's table
;   Clobbers: everything ; lint: ignore
format_track:
    ld hl, DD_FORMAT
    ld (userf_dw), hl
    ld a, (t_track)
    ld d, a
    ld e, 0xE5                    ; filler
    ld b, 1                       ; CP/M bank 1 (TPA)
    ld a, (dst_unit)
    ld c, a
    ld hl, (layout_ptr)
    ld ix, (xdpb_ptr)
    call userf_call
    ret nc
    ; Advance to the next track's table: sectors * 4 bytes.
    ld a, (sectors)
    add a, a
    add a, a
    ld e, a
    ld d, 0
    ld hl, (layout_ptr)
    add hl, de
    ld (layout_ptr), hl
    scf
    ret

; transfer_sectors - move this track's data sectors
;   In:       t_track, xfer_op (0 read / 1 write), buf_ptr
;   Out:      carry set OK, or carry clear + A = error
;   Clobbers: everything ; lint: ignore
transfer_sectors:
    xor a
    ld (s_idx), a
.loop:
    call show_sector
    ; At the limit, switch to the two local sectors, or stage each
    ; read for bank 7 and unpack that tail at BUF once on the way out.
    ld hl, (buf_ptr)
    ld a, (buf_limit)
    cp h
    jr nz, .ready
    ld hl, (wrap_to)
    ld a, h
    cp sector >> 8
    jr nz, .banked
    ld (buf_ptr), hl
    jr .ready
.banked:
    ld a, (xfer_op)
    or a
    ld hl, sector
    call nz, restore_tail
.ready:
    push hl
    ; E = sector index << PSH
    ld a, (s_idx)
    ld b, a
    ld a, (psh)
    or a
    jr z, .have_e
    ld c, a
    ld a, b
.shift:
    sla a
    dec c
    jr nz, .shift
.have_e:
    ld e, a

    ; Entry and unit for this direction.
    ld a, (xfer_op)
    or a
    ld hl, DD_READ_SECTOR
    ld a, (src_unit)
    jr z, .op_ready
    ld hl, DD_WRITE
    ld a, (dst_unit)
.op_ready:
    ld (userf_dw), hl
    ld c, a
    ld a, (t_track)
    ld d, a
    ld b, 1                       ; CP/M bank 1 (TPA)
    pop hl
    ld ix, (xdpb_ptr)
    call userf_call
    ret nc
    ld hl, (buf_ptr)
    ld a, (buf_limit)
    cp h
    jr nz, .advance
    ; Keep buf_ptr at the limit while staging source sectors in bank 7.
    ld hl, (ram_ptr)
    ld de, sector
    ld bc, SECTOR_SIZE
    ld a, 1
    call bank_move
    ld hl, (ram_ptr)
    inc h
    inc h
    ld (ram_ptr), hl
    jr .next
.advance:
    inc h
    inc h
    ld (buf_ptr), hl
.next:
    call advance_progress
    ld a, (s_idx)
    inc a
    ld (s_idx), a
    ld b, a
    ld a, (sectors)
    cp b
    jp nz, .loop
    scf
    ret

; restore_tail - copy the bank-7 sectors over the start of the drained TPA.
;   In: ram_ptr past at least one saved sector
;   Out: HL and buf_ptr reset to BUF
;   Clobbers: AF, BC, DE
restore_tail:
    ld hl, (ram_ptr)
    ld de, RAM_START
    or a
    sbc hl, de
    ld b, h
    ld c, l
    ld hl, BUF
    xor a
    call bank_move
    ld hl, BUF
    ld (buf_ptr), hl
    ret

; verify_track - read the target track back and compare it with the buffer
;   In:       t_track, dst_unit, track_buf, sectors, psh
;   Out:      carry set OK, or carry clear + A = error (0xFF = different)
;   Clobbers: everything ; lint: ignore
verify_track:
    ld hl, (track_buf)
    ld (cmp_ptr), hl
    xor a
    ld (s_idx), a
.loop:
    call show_sector
    ; E = sector index << PSH
    ld a, (s_idx)
    ld b, a
    ld a, (psh)
    or a
    jr z, .have_e
    ld c, a
    ld a, b
.shift:
    sla a
    dec c
    jr nz, .shift
.have_e:
    ld e, a

    ld hl, DD_CHECK_SECTOR
    ld (userf_dw), hl
    ld a, (dst_unit)
    ld c, a
    ld a, (t_track)
    ld d, a
    ld b, 1                       ; CP/M bank 1 (TPA)
    ; A track can straddle the two buffers. Follow the same wrap as the
    ; write, keeping the unverified end of the TPA intact.
    ld hl, (cmp_ptr)
    ld a, (buf_limit)
    cp h
    jr nz, .compare
    ld hl, (wrap_to)
    ld (cmp_ptr), hl
.compare:
    ld ix, (xdpb_ptr)
    call userf_call
    jr nc, .error
    jr nz, .different

    ld hl, (cmp_ptr)
    ld de, SECTOR_SIZE
    add hl, de
    ld (cmp_ptr), hl
    call advance_progress
    ld a, (s_idx)
    inc a
    ld (s_idx), a
    ld b, a
    ld a, (sectors)
    cp b
    jr nz, .loop
    scf
    ret
.error:
    or a
    ret
.different:
    ld a, 0xFF
    or a
    ret

; report_track - error line, after the "Read/Format/Write/Verify error: track "
;   In:       cur_cyl, cur_side, last_error
;   Clobbers: everything ; lint: ignore
report_track:
    ld a, (cur_cyl)
    call print_dec
    ld de, msg_side_line
    call pstr
    ld a, (cur_side)
    add a, '0'
    call cout
    ld a, '('
    call cout
    ld a, (last_error)
    call print_hex
    ld a, ')'
    call cout

    ld a, (last_error)
    cp 1
    jr nz, .not_wp
    ld de, msg_write_protect
    call pstr
    jr .stop
.not_wp:
    cp 0xFF
    jr nz, .damaged
    ld de, msg_verify_mismatch
    call pstr
    jr .stop
.damaged:
    ld de, msg_check_target
    call pstr
.stop:
    call crlf
    ld c, F_RESET
    call BDOS
    rst 0

; set_track_geom - cylinder and head for the logical track in t_track
;   Out:      cur_cyl, cur_side
;   Clobbers: AF, B
set_track_geom:
    ld a, (t_track)
    ld b, a
    ld a, (sides)
    or a
    jr z, .single
    ld a, b
    and 1
    ld (cur_side), a
    ld a, b
    srl a
    ld (cur_cyl), a
    ret
.single:
    xor a
    ld (cur_side), a
    ld a, b
    ld (cur_cyl), a
    ret

; show_track - update the disk label, physical track and side once per track.
;   In: xfer_op, cur_cyl, cur_side
;   Out: ready for a sector number, or "-" during DD_FORMAT
;   Clobbers: AF, BC, DE, HL
show_track:
    ld de, msg_row3
    call pstr
    ld a, (columns)
    cp 32
    jr z, .disk
    ld de, msg_disk
    call pstr
.disk:
    ld a, (xfer_op)
    ld b, a
    ld a, (src_unit)
    xor b                        ; target_label = src_unit XOR 1
    call print_unit
    ld a, (columns)
    cp 32
    ld de, msg_track
    jr nz, .track
    ld de, msg_short_track
.track:
    call pstr
    ld a, (cur_cyl)
    cp 10
    jr nc, .number
    ld a, '0'
    call cout
.number:
    ld a, (cur_cyl)
    call print_dec
    ld a, (xfer_op)
    or a
    ld a, '1'                    ; first read follows the ID scan
    jr z, .first
    ld a, '-'                    ; format covers the entire track
.first:
    ld (first_sector), a
    ld (first_short), a
    ld de, msg_sector
    ld a, (sides)
    or a
    jr z, .digits
    ld a, (cur_side)
    add a, '0'
    ld (side_number), a
    ld (short_side_number), a
    ld a, (columns)
    cp 32
    ld de, msg_short_side
    jr z, .digits
    ld de, msg_side
.digits:
    ld a, (cur_cyl)
    cp 100
    jr c, .suffix
    inc de                       ; keep sector and action columns fixed
.suffix:
    jp pstr

; show_sector - change only the number between sector transfers.
;   In: s_idx = zero-based sector within this track
;   Out: one-based number displayed
;   Clobbers: AF, BC, DE, HL
show_sector:
    ld de, sector_pos
    call pstr
    ld a, (s_idx)
    inc a
    cp 10
    jp nc, print_dec
    add a, '0'
    cp '1'
    jp nz, cout
    call cout
    ld a, ' '                    ; erase any second digit from the last phase
    jp cout

; show_action - fixed width so a shorter verb erases the previous one.
;   In: DE = padded verb
;   Out: verb displayed on row 3
;   Clobbers: AF, BC, DE, HL
show_action:
    push de
    ld de, action_pos
    call pstr
    pop de
    jp pstr

; advance_progress - accumulate 100 / work_total for each successful
; operation, keeping the remainder across tracks and swaps. Do not show
; 100% until the completion message has replaced the disk position.
;   In: work_total > 0
;   Out: fraction and percent advanced
;   Clobbers: AF, BC, DE, HL
advance_progress:
    ld hl, (fraction)
    ld de, 100
    add hl, de
    ld de, (work_total)
    ld b, 0
.loop:
    or a
    sbc hl, de
    jr c, .done
    inc b
    jr .loop
.done:
    add hl, de
    ld (fraction), hl
    ld a, b
    or a
    ret z
    ld hl, percent
    add a, (hl)
    cp 100
    ret nc
    ld (hl), a
    jp draw_percent

; draw_percent - right-align the counter at the edge of the console.
;   In: percent = 0..100
;   Out: percentage displayed
;   Clobbers: AF, BC, DE, HL
draw_percent:
    ld de, pct_pos
    call pstr
    ld a, (percent)
    cp 100
    jr nc, .number
    ld a, ' '
    call cout
    ld a, (percent)
    cp 10
    jr nc, .number
    ld a, ' '
    call cout
.number:
    ld a, (percent)
    call print_dec
    ld a, '%'
    jp cout

; prompt_swap - retain position and progress, hide the operation while
; waiting, and clear row 5 before any further disk I/O.
;   In: A = label of disk to insert
;   Out: user confirmed
;   Clobbers: AF, BC, DE, HL
prompt_swap:
    push af
    ld de, st_blank
    call show_action
    ld de, msg_insert
    call pstr
    pop af
    call print_unit
    ld a, (columns)
    cp 32
    ld de, msg_key
    jr nz, .wait
    ld de, msg_start_key
.wait:
    call pstr
    call wait_key
    ld de, clear_prompt
    jp pstr

; disk_changed - reset the disc driver after a disc swap
;   Clobbers: AF, BC, DE, HL, IX, IY ; lint: ignore - tail call
disk_changed:
    ld hl, DD_INIT
    ld (userf_dw), hl
    jp userf_call

; ==========================================================================
; Console and numbers
; ==========================================================================
; wait_key - wait for one keypress, without echoing it
;   Out:      A = character
;   Clobbers: AF, BC, DE ; lint: ignore
wait_key:
    ld e, 0xFF
    ld c, F_DIRECT
    call BDOS
    or a
    jr z, wait_key
    ret

; cout - write A to the console
;   In:       A = character
;   Clobbers: AF, BC, DE ; lint: ignore
cout:
    ld e, a
    ld c, F_CONOUT
    jp BDOS

; pstr - print a '$'-terminated string
;   In:       DE = string
;   Clobbers: AF, BC, DE ; lint: ignore
pstr:
    ld c, F_PSTR
    jp BDOS

; crlf - end the current line
;   Clobbers: AF, BC, DE ; lint: ignore
crlf:
    ld de, msg_crlf
    jp pstr

; print_unit - print a unit number as "A:" / "B:"
;   In:       A = unit (0 or 1)
;   Clobbers: AF, BC, DE ; lint: ignore
print_unit:
    add a, 'A'
    call cout
    ld a, ':'
    jp cout

; print_dec - print an unsigned byte without leading zeroes.
;   In: A = value
;   Out: decimal number displayed
;   Clobbers: AF, BC, DE, HL
print_dec:
    ld l, a
    ld h, 0
    jp print_number

; print_number - print a capacity (maximum 4080 KiB), track or counter.
;   In: HL = value below 10000
;   Out: decimal number displayed
;   Clobbers: AF, BC, DE, HL
print_number:
    ld c, 0
    ld de, 1000
    call .digit
    ld de, 100
    call .digit
    ld de, 10
    call .digit
    ld a, l
    add a, '0'
    jp cout
.digit:
    ld b, '0' - 1
.sub:
    inc b
    or a
    sbc hl, de
    jr nc, .sub
    add hl, de
    ld a, b
    cp '0'
    jr nz, .emit
    ld a, c
    or a
    ret z
.emit:
    ld a, b
    push hl
    call cout
    pop hl
    ld c, 1
    ret

; print_hex - print A as two hex digits
;   In:       A = value
;   Clobbers: AF, C, E ; lint: ignore
print_hex:
    push af
    rrca
    rrca
    rrca
    rrca
    call .nibble
    pop af
    jp .nibble
.nibble:
    and 0x0F
    add a, '0'
    cp '9' + 1
    jr c, .digit
    add a, 7
.digit:
    jp cout

; div_hl_c - HL = HL / C
;   In:       HL = dividend, C = divisor
;   Out:      HL = quotient
;   Clobbers: AF, B, HL
div_hl_c:
    xor a
    ld b, 16
.loop:
    add hl, hl
    rla
    jr c, .subtract
    cp c
    jr c, .next
.subtract:
    sub c
    inc l
.next:
    djnz .loop
    ret

; ==========================================================================
; USERF trampoline (patched at start)
; ==========================================================================
userf_call:
    call 0                      ; patched to the USERF jumpblock entry
userf_dw:
    dw 0                        ; extended jumpblock entry for this call
    ret

; ==========================================================================
; Data
; ==========================================================================
src_unit:      db 0
dst_unit:      db 0
same_drive:    db 0
tracks:        db 0
sides:         db 0
sectors:       db 0
psh:           db 0
total_tracks:  db 0
xdpb_ptr:      dw 0
tpa_sectors:   db 0
buf_limit:     db 0
wrap_to:       dw 0
ram_ptr:       dw 0
per_pass:      db 0
chunk:         db 0
cur_track:     db 0
t_track:       db 0
t_left:        db 0
cur_cyl:       db 0
cur_side:      db 0
s_idx:         db 0
columns:       db 0
target_label:  db 0
work_total:    dw 0
fraction:      dw 0
percent:       db 0
xfer_op:       db 0
t_ids:         db 0
layout_ptr:    dw 0
layout_fill:   dw 0
fail_msg:      dw 0
buf_ptr:       dw 0
track_buf:     dw 0
cmp_ptr:       dw 0
last_error:    db 0

msg_crlf:      db 13, 10, '$'
msg_row3:      db ESC, 'Y', 34, 32, '$'
msg_clear_status: db ESC, 'Y', 34, 32, ESC, 'K', '$'
sector_pos:    db ESC, 'Y', 34
sector_col:    db 0, '$'
action_pos:    db ESC, 'Y', 34
action_col:    db 0, '$'
pct_pos:       db ESC, 'Y', 34
pct_col:       db 0, '$'

st_read:       db "Reading   ", '$'
st_format:     db "Formatting", '$'
st_write:      db "Writing   ", '$'
st_verify:     db "Verifying ", '$'
st_blank:      db "          ", '$'

msg_disk:      db "Disk ", '$'
msg_track:     db "  Track ", '$'
msg_short_track: db " T", '$'
msg_short_side: db " Side "
short_side_number: db "0 S"
first_short:   db "-  ", '$'
msg_side:      db "  Side "
side_number:   db "0"               ; continues into msg_sector
msg_sector:    db "  Sector "
first_sector:  db "-  ", '$'
; ESC Y cannot encode row 5 in a BDOS F9 string (32 + 4 is '$').
; Position at row 4 and advance one line instead.
msg_insert:    db ESC, 'Y', 35, 32, 10, "Insert disk ", '$'
msg_start_key: db " and press a key.", '$'
msg_key:       db " and press any key.", '$'
clear_prompt:  db ESC, 'Y', 35, 32, 10, ESC, 'K', '$'
msg_done:      db "Copy complete. All ", '$'
msg_short_done: db "All ", '$'
msg_done_tracks: db " tracks verified.", '$'

msg_read_fail:    db "Read error: track ", '$'
msg_format_fail:  db "Format error: track ", '$'
msg_write_fail:   db "Write error: track ", '$'
msg_verify_fail:  db "Verify error: track ", '$'
msg_side_line:    db " side ", '$'
msg_write_protect: db " - the TARGET disc is write-protected.", 0x0D, 0x0A, '$'
msg_verify_mismatch: db " - the data read back does not match.", 0x0D, 0x0A, '$'
msg_check_target: db " - the TARGET disc may be damaged.", 0x0D, 0x0A, '$'
    assert $ <= LAYOUT, "DISKCOPY overlaps CHRN tables"
