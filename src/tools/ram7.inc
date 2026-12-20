; Shared by PIP and DISKCOPY. The caller supplies BDOS and a 512-byte
; TPA work area named sector. Both programs run synchronously and only
; borrow the range while copying between floppy discs.
RAM_START   equ 4400h              ; bank 7 above the 1K directory
RAM_END     equ 7F80h              ; leave final record with FID signature

; In: no live command tail, DMA or directory search.
; Out: Z only if the FID offers the expected range and C: is empty.
; F46 retires the loader directory, then checks free blocks. Check
; all directory slots too, including empty files in other user areas.
; Clobbers: AF, BC, DE, HL
ram7_empty:
    ld de,0080h
    ld c,26
    call BDOS
    ld e,2
    ld c,46
    call BDOS
    or a
    ret nz
    ld hl,(0080h)
    ld de,120
    sbc hl,de
    ret nz
    ; The resident FID must explicitly offer this exact scratch range.
    ; An older driver or different memory layout gets a TPA-only copy.
    ld de,9000h+51                 ; RAMDISK.FID header in system bank
    ld bc,8
    call .fetch
    ld de,.magic
    ld b,8
.magic_byte:
    ld a,(de)
    cp (hl)
    ret nz
    inc hl
    inc de
    djnz .magic_byte
    ld de,4000h
    call .half
    ret nz
    ld de,4200h
.half:
    ld bc,512
    call .fetch
    ld de,32
    ld b,16
.slot:
    ld a,(hl)
    cp 0E5h
    ret nz
    add hl,de
    djnz .slot
    xor a
    ret
.fetch:
    ld hl,sector
    xor a
    call bank_move
    ld hl,sector
    ret
.magic:
    db "RAM7"
    dw RAM_START,RAM_END

; In: A = source bank (0 system, 1 TPA), BC length, DE source, HL target.
; Out: bytes transferred via BIOS XMOVE and MOVE.
; Clobbers: AF, BC, DE, HL
bank_move:
    ld (move_len),bc
    ld (move_src),de
    ld (move_dst),hl
    ld (xmove_pb+2),a
    xor 1
    ld (xmove_pb+3),a
    ld de,xmove_pb
    ld c,50
    call BDOS
    ld de,move_pb
    ld c,50
    jp BDOS

xmove_pb:    db 29,0,0,0,0,0,0,0
move_pb:     db 25,0
move_len:    dw 0
move_src:    dw 0
move_dst:    dw 0
