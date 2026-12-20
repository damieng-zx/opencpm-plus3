; Original GENCOM fixtures. File offsets equal addresses through host_end.
; Assemble with NEXT for the ordinary COM, BAD for a truncated attachment.
    IFNDEF NEXT
    org 0
    db 0xC9
    dw host_end - host
    jp init
    ds 15-$,0
    db 8
    dw first, first_end - first
    db 0,0,"FIRST   ",0,0
    DUP 6, n
    dw skipped+n*32,27
    db 0xFF,0,"SKIP   ",48+n,0,0
    EDUP
    assert $ == 128
    dw second
    IFDEF BAD
    dw 0x4000
    ELSE
    dw second_end - second
    ENDIF
    db 0,0,"SECOND  ",0,0
; In: header mapped at 0100h. Out: marker in page zero. Clobbers: AF.
    phase 0x0190
init:
    ld a, 0x42
    ld (0x50), a
    ret
    dephase
    ds 256-$,0
    ELSE
    org 0x100
    ENDIF

; In: program entry. Out: test report. Clobbers: AF, BC, DE, HL.
host:
    ld hl, (6)
    IFDEF NEXT
    ld de, 0xF406
    ELSE
    ld de, 0xF306
    ENDIF
    or a
    sbc hl, de
    jp nz, failed
    IFNDEF NEXT
    ld a, (0x50)
    cp 0x42
    jp nz, failed
    ld a, (host_end)
    or a
    jp nz, failed
    ld hl, (0xF40C)
    ld de, 0xF306
    or a
    sbc hl, de
    jp nz, failed
    ENDIF
    ld c, 60
    ld de, request
    call 5
    cp 0x31
    jp nz, failed
    ld c, 60
    ld de, unknown
    call 5
    cp 0xFF
    jp nz, failed
    IFDEF NEXT
    ld a, 0xFF
    ld (0xF40E), a
    ld de, ok
    ld c, 9
    call 5
    ld c, 0
    jp 5
ok: db "RSX removal PASS",13,10,"$"
request: db 0x7A,0
    ELSE
    ; Move the stack below both overlay destinations before probing F59.
    ld sp, 0x900
    ld hl, 0xF280
    call overlay
    or a
    jr nz, failed
    ld a, (0xF280)
    cp 'S'
    jr nz, failed
    ld hl, 0xF281
    call overlay
    cp 0xFE
    jr nz, failed
    ld de, ok
    ld c, 9
    call 5
    ld sp, 0xF300
    ld hl, 0
    push hl
    ret
; In: HL = destination. Out: A = F59 result. Clobbers: AF, BC, DE, HL.
overlay:
    ld (fcb+33), hl
    xor a
    ld (fcb+32), a
    ld de, fcb
    ld c, 15
    call 5
    ld de, fcb
    ld c, 59
    jp 5
fcb: db 0,"SMOKE   TXT"
    ds 24,0
ok: db "RSX dispatch PASS",13,10,"$"
request: db 0x79,0
    ENDIF
unknown: db 0x78,0
; In: assertion failed. Out: report and warm boot. Clobbers: AF, BC, DE, HL.
failed:
    ld de, error
    ld c, 9
    call 5
    jp 0
error: db "RSX FAIL",13,10,"$"
    IFNDEF NEXT
    ds 0x1FD-$,0
host_end:
first:
    phase 0x100
    ds 6,0x55
    jp old_entry
old_next: jp 0
    dw 0
    db 0,0,"FIRST   ",0,0,0
; In: C = BDOS function, DE = block. Out: F12 for request 7A. Clobbers: AF, BC, DE, HL.
old_entry:
    ld a,c
    cp 60
    jr nz, old_next
    ld a,(de)
    cp 0x7A
    jr nz, old_next
    ld c,12
    ds 0x12E-$,0
    call old_next
    ret
    dephase
first_end:
    db 0,0x80,0,0,0,0,0x80   ; high bytes at 8 and 48
skipped:
    ds 6*32,0
second:
    phase 0x100
    ds 6,0
    jp new_entry
new_next: jp 0
    dw 0
    db 0xFF,0,"SECOND  ",0,0,0
; In: C = BDOS function, DE = block. Out: request 79 becomes 7A. Clobbers: AF.
new_entry:
    ld a,c
    cp 60
    jr nz, new_next
    ld a,(de)
    cp 0x79
    jr nz, new_next
    inc a
    ld (de),a
    jr new_next
    dephase
second_end:
    db 0,0x80,0,0,0,0
    ENDIF
