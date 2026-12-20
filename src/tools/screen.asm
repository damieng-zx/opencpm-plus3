; SCREEN.COM — show or set the screen width
;   SCREEN          show the current mode
;   SCREEN n        set 24x32, 24x51 or 24x64 (BIOS function 32)
;   SCREEN n file   install a 96- or 256-glyph CH8 font for that width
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
    ld e, 17                   ; one record beyond the largest valid font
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
    jp z, size_error           ; all 17 records read
    cp 1
    jp nz, file_error
    ld a, h                    ; records transferred before EOF
    ld bc, 256 * 8
    ld hl, font_buf + 32 * 8   ; printable sample in a full font
    cp 16
    jr z, .ready
    cp 6
    jp nz, size_error
    ld bc, 96 * 8
    ld hl, (move_dst)
    inc h                      ; first Spectrum glyph is 32 (offset 0100h)
    ld (move_dst), hl
    ld hl, font_buf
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

; pack64 — duplicate the source nibble so either screen column can use it
;   In:       HL = first row of code 32, move_len = staged byte count
;   Out:      font_buf in the renderer's two-nibble format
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
    ld hl, font_buf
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
            dw font_buf                 ; DE
move_dst:   dw 0                        ; HL
str_mode:   db "Mode: $"
str_cols:   db " columns", 0x0D, 0x0A, '$'
msg_usage:  db "Usage: SCREEN 32|51|64 [file]", 13, 10, '$'
msg_file:   db "Cannot read font", 13, 10, '$'
msg_size:   db "Font must be 768 or 2048 bytes", 13, 10, '$'
fcb:        ds 36, 0
font_buf:   equ $                       ; 17 records in the free TPA
