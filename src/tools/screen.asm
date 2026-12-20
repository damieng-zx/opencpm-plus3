; SCREEN.COM — show or set the screen width
;   SCREEN          show the current mode
;   SCREEN n        set 24x32, 24x51 or 24x64 (BIOS function 32)
;   SCREEN n file   install a raw CH8 or PSF font for that width
;
; 64 columns is our extension: the +3 manual's ESC 3 only defines 32, 51
; and 80.  At the prompt the mode can also be changed with BREAK (ESC) 3 0
; or 3 1, which the screen driver handles directly.
;
; This lives outside the CCP: changing the screen width is a once-a-session
; operation, so it does not deserve resident bytes next to DIR/TYPE/ERA.
;
; Build: sjasmplus --raw=build/screen.com src/tools/screen.asm

    org 0x0100

BDOS    equ 0x0005
F_COUT  equ 2
F_PSTR  equ 9
F_OPEN  equ 15
F_READ  equ 20
F_DMA   equ 26
F_MULTI equ 44
F_SCB   equ 49
F_BIOS  equ 50
F_PARSE equ 152
TAIL    equ 0x0080

; ==========================================================================
; start — parse the width and optional font, or query the mode
; @proc start
; @clobbers af,bc,de,hl
; @end
start:
    ld hl, TAIL + 1
    call skip_spaces
    jr z, .query

.parse:
    cp '3'
    jr z, .tens3
    cp '5'
    jr z, .tens5
    cp '6'
    jr z, .tens6
    jp usage
.tens3:
    inc hl
    ld a, (hl)
    cp '2'
    jp nz, usage
    ld de, 0x8800              ; bank 6 FONT32
    ld a, 32
    jr .set
.tens5:
    inc hl
    ld a, (hl)
    cp '1'
    jp nz, usage
    ld de, 0x8000              ; bank 6 FONT51
    ld a, 51
    jr .set
.tens6:
    inc hl
    ld a, (hl)
    cp '4'
    jp nz, usage
    ld de, 0x9400              ; bank 6 FONT64
    ld a, 64
.set:
    ld (bios_pb + 1), a
    ld (move_dst), de
    inc hl
    ld a, (hl)
    or a
    jr z, .switch
    cp 13
    jr z, .switch
    cp ' '                     ; require a separator after the two digits
    jr z, .file
    cp 9
    jp nz, usage
.file:
    call skip_spaces
    call nz, load_font
.switch:
    ld de, bios_pb
    ld c, F_BIOS
    call BDOS                  ; fn 32 clears the screen and returns
    rst 0                      ; warm boot: reload the CCP

.query:
    ld de, query_pb
    ld c, F_SCB
    call BDOS
    inc a                      ; conwidth + 1 = columns
    push af
    ld de, str_mode
    ld c, F_PSTR
    call BDOS
    pop af
    call print_decimal_a
    ld de, str_cols
    ld c, F_PSTR
    call BDOS
    rst 0                      ; warm boot: reload the CCP

; ==========================================================================
; skip_spaces — skip blanks and tabs in the command tail
;   In:       HL = tail pointer
;   Out:      HL at first nonblank, A = character, Z on NUL or CR
;   Clobbers: F
skip_spaces:
    ld a, (hl)
    cp ' '
    jr z, .next
    cp 9
    jr nz, .end
.next:
    inc hl
    jr skip_spaces
.end:
    or a
    ret z
    cp 13
    ret

; load_font — stage and validate the whole file before changing bank 6
;   In:       HL = filename, bios_pb and move_dst set for the chosen width
;   Out:      font installed, or diagnostic and warm boot on error
;   Clobbers: AF, BC, DE, HL
load_font:
    ld (parse_pb), hl
    ld de, parse_pb
    ld c, F_PARSE
    call BDOS
    ld a, h
    or l                       ; reject parse errors and extra arguments
    jp nz, usage
    ld hl, fcb + 1
    ld a, (hl)
    cp ' '
    jp z, usage
    ld a, '?'
    ld bc, 11
    cpir
    jp z, usage

    ld de, fcb
    ld c, F_OPEN
    call BDOS
    cp 0xFF
    jp z, file_error
    ld de, font_buf
    ld c, F_DMA
    call BDOS
    ld e, 65                   ; PSF header plus up to 512 * 16 rows
    ld c, F_MULTI
    call BDOS
    ld de, fcb
    ld c, F_READ
    call BDOS
    push af
    push hl
    ld e, 1
    ld c, F_MULTI
    call BDOS
    pop hl
    pop af
    or a
    jr nz, .short
    ld h, 65                   ; full buffer, possibly more Unicode data
    jr .format
.short:
    cp 1                       ; EOF, H = records transferred
    jp nz, file_error
.format:
    ; Select by extension so arbitrary CH8 pixels can't mimic PSF magic.
    ld a, (fcb + 9)
    and 0x7F
    cp 'P'
    jr nz, .raw
    ld a, (fcb + 10)
    and 0x7F
    cp 'S'
    jr nz, .raw
    ld a, (fcb + 11)
    and 0x7F
    cp 'F'
    jr nz, .raw
    ld a, h
    call parse_psf
    jr .install
.raw:
    ld a, h
.install:
    ld bc, 256 * 8
    ld hl, (move_src)
    inc h                      ; printable sample in a full font
    cp 16
    jr z, .ready
    cp 6
    jp nz, size_error
    ld bc, 96 * 8
    ld hl, (move_dst)
    inc h                      ; first Spectrum glyph is 32 (offset 0100h)
    ld (move_dst), hl
    ld hl, (move_src)
.ready:
    ld (move_len), bc
    ld a, (bios_pb + 1)
    cp 64
    call z, pack64

    ld de, xmove_pb            ; next MOVE copies TPA to system memory
    ld c, F_BIOS
    call BDOS
    ld de, move_pb
    ld c, F_BIOS
    jp BDOS

; parse_psf — accept a bitmap wholly present in the staged records.
;   In:       A = records read (up to 65)
;   Out:      A = equivalent CH8 record count (6 or 16), move_src = rows
;   Clobbers: F, BC, DE, HL
parse_psf:
    or a
    jp z, psf_error
    ld (psf_records), a
    ld hl, (font_buf)
    ld de, 0x0436              ; PSF1
    or a
    sbc hl, de
    jr nz, .psf2
    ld a, (font_buf + 3)
    ld (psf_height), a
    ld hl, font_buf + 4
    ld (move_src), hl
    ld a, (font_buf + 2)
    cp 6                       ; valid PSF1 modes 0..5
    jp nc, psf_error
    and 1
    inc a                      ; 256 or 512 glyphs
    ld d, a
    ld e, 0
    jr .count
.psf2:
    ld hl, (font_buf)
    ld de, 0xB572
    or a
    sbc hl, de
    jp nz, psf_error
    ld hl, (font_buf + 2)
    ld de, 0x864A
    or a
    sbc hl, de
    jp nz, psf_error
    ld hl, font_buf + 4
    call psf_byte              ; version
    or a
    jp nz, psf_error
    call psf_byte              ; header must fit in the first CP/M record
    cp 32
    jp c, psf_error
    cp 129
    jp nc, psf_error
    ld de, font_buf
    add a, e
    ld e, a
    jr nc, .offset
    inc d
.offset:
    ld (move_src), de
    call psf_byte              ; optional trailing Unicode table is ignored
    cp 2
    jp nc, psf_error
    call psf_word
    ld (psf_count), de
    call psf_byte              ; bytes per glyph
    ld (psf_height), a
    call psf_byte              ; height must match (one byte per row)
    ld b, a
    ld a, (psf_height)
    cp b
    jp nz, psf_error
    call psf_byte              ; width 1..8
    dec a
    cp 8
    jp nc, psf_error
    ld de, (psf_count)
.count:
    ld bc, 96 * 8
    ld a, d
    or a
    jr nz, .large
    ld a, e
    cp 96
    jp nz, psf_error
    jr .height
.large:
    ld a, e
    or a
    jp nz, psf_error
    ld a, d
    cp 3
    jp nc, psf_error
    rlca
    rlca
    rlca
    ld b, a                    ; 08h or 10h pages of 8-row glyphs
    ld c, 0
.height:
    ld a, (psf_height)
    cp 8
    jr z, .length
    cp 16
    jp nz, psf_error
    sla b                      ; all supported sizes are whole pages
.length:
    ; Each bitmap is a multiple of 128 bytes plus one header record.
    ld a, b
    add a, a
    ld hl, psf_records
    cp (hl)
    jp nc, psf_error
    ld hl, (move_src)
    ld a, d
    cp 2
    jr nz, .selected
    ; Paired +3 fonts use the second 256 glyphs for 51 columns.
    srl b
    ld a, (bios_pb + 1)
    cp 51
    jr nz, .selected
    add hl, bc
.selected:
    ld a, (psf_height)
    cp 8
    jr z, .rows
    srl b                      ; 16 rows: OR adjacent lines into 8
    ld de, short_rows
    push bc
.shrink:
    ld a, (hl)
    inc hl
    or (hl)
    inc hl
    ld (de), a
    inc de
    dec bc
    ld a, b
    or c
    jr nz, .shrink
    pop bc
    ld hl, short_rows
.rows:
    ld (move_src), hl
    ld a, b
    add a, a
    ret

; psf_byte / psf_word — range-check a little-endian PSF2 dword
;   In:       HL = field
;   Out:      HL advanced four bytes, A = byte or DE = word
;   Clobbers: AF, DE
psf_byte:
    call psf_word
    ld a, d
    or a
    jp nz, psf_error
    ld a, e
    ret
psf_word:
    ld e, (hl)
    inc hl
    ld d, (hl)
    inc hl
    ld a, (hl)
    inc hl
    or (hl)
    inc hl
    jp nz, psf_error
    ret

; pack64 — duplicate the source nibble so either screen column can use it
;   In:       HL = first row of code 32, move_len = staged byte count
;   Out:      staged rows in the renderer's two-nibble format
;   Clobbers: AF, BC, DE, HL
pack64:
    ; Vote once per nonblank half-row across codes 32..127. This ignores
    ; control and graphics glyphs that might use a different alignment.
    ld de, 0                   ; left votes minus right votes
    ld bc, 96 * 8
.sample:
    ld a, (hl)
    and 0xF0
    jr z, .right
    inc de
.right:
    ld a, (hl)
    and 0x0F
    jr z, .next
    dec de
.next:
    inc hl
    dec bc
    ld a, b
    or c
    jr nz, .sample

    ld a, 0xF0                 ; prefer left on a tie, including mirrored fonts
    bit 7, d
    jr z, .mask
    ld a, 0x0F
.mask:
    ld d, a
    ld hl, (move_src)
    ld bc, (move_len)
.row:
    ld a, (hl)
    and d
    ld e, a
    rlca
    rlca
    rlca
    rlca
    or e
    ld (hl), a
    inc hl
    dec bc
    ld a, b
    or c
    jr nz, .row
    ret

; ==========================================================================
; print_decimal_a — print A (0-255) as decimal
; @proc print_decimal_a
; @param %value:u8 a
; @clobbers af,bc,de
; @end
print_decimal_a:
    ld b, 0
.div:
    cp 10
    jr c, .units
    sub 10
    inc b
    jr .div
.units:
    ld c, a
    ld a, b
    or a
    jr z, .last
    add a, '0'
    ld e, a
    push bc
    ld c, F_COUT
    call BDOS
    pop bc
.last:
    ld a, c
    add a, '0'
    ld e, a
    ld c, F_COUT
    jp BDOS

; Report a bad command, unreadable file or invalid font size.
;   In:       none
;   Out:      warm boot
;   Clobbers: DE before entering report
psf_error:
    ld de, msg_psf
    jr report
file_error:
    ld de, msg_file
    jr report
size_error:
    ld de, msg_size
    jr report
usage:
    ld de, msg_usage

; report — print the error and return to the CCP
;   In:       DE = message
;   Out:      warm boot
;   Clobbers: AF, BC, DE, HL
report:
    ld c, F_PSTR
    call BDOS
    rst 0

; --- Data ---
bios_pb:    db 32, 0, 0, 0, 0, 0, 0, 0  ; BIOS fn 32, A = columns (patched)
query_pb:   db 0x1A, 0, 0, 0            ; SCB offset 0x1A (conwidth), get
parse_pb:   dw 0, fcb
xmove_pb:   db 29, 0, 1, 0, 0, 0, 0, 0  ; C = TPA, B = system
move_pb:    db 25, 0
move_len:   dw 0                        ; BC
move_src:   dw font_buf                 ; DE
move_dst:   dw 0                        ; HL
str_mode:   db "Mode: $"
str_cols:   db " columns", 0x0D, 0x0A, '$'
msg_usage:  db "Usage: SCREEN 32|51|64 [file]", 13, 10, '$'
msg_file:   db "Cannot read font", 13, 10, '$'
msg_size:   db "Font must be 768 or 2048 bytes", 13, 10, '$'
fcb:        ds 36, 0
msg_psf:    db "Invalid or unsupported PSF", 13, 10, '$'
psf_records: equ $
psf_height:  equ $ + 1
psf_count:   equ $ + 2
font_buf:    equ $ + 4                 ; 65 records in the free TPA
short_rows:  equ font_buf + 65 * 128   ; 2K for converted 16-row glyphs
