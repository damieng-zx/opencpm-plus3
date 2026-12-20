; Entry check for utilities with fixed TPA workspaces.
; In: (0006) = BDOS entry, WORK_END = first byte above workspace.
; Out: at least one page of stack, or report and return. Clobbers: AF.
    ld a, (7)
    cp ((WORK_END + 255) >> 8) + 1
    jr nc, .room
    ld de, .too_small
    ld c, 9
    jp 5
.too_small: db "Not enough TPA",13,10,"$"
.room:
