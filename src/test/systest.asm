; ==========================================================================
; SYSTEST.COM — combined system/console regression checks
; ==========================================================================
; Runs on this system and on Locomotive's CP/M Plus.  Run it from the disc
; it is on; it changes nothing on disc.
;
; Runs:
;   1. TPA stack top / bios_visible path / deep stack / BDOS and BIOS calls
;      with the stack in each bank of the TPA
;   2. BIOS MOVE direction (XMOVE TPA->TPA)
;   3. Clock ticking in TPA mode without BDOS calls
;   4. BDOS F14/F32 leave page-zero 0004h (user/drive) to the CCP
;   5. Console TAB expansion (visual: "A       B")
;   6. F110 output delimiter / F9 termination
;
; Prints STACK OK/BAD, MOVE OK/BAD, CLOCK OK/BAD, P0 PASS/BAD, a TAB
; line, and DELIM PASS/BAD.  A stack failure stops the run (continuing
; with a broken stack would be unsafe); other failures continue.
; ==========================================================================

    org 0x0100

BDOS        equ 0x0005
BIOS_CONOUT equ 4
F_ORDER     equ 120           ; our private SETDEF order byte: 0-3 here, 0xFF on
                              ; any other CP/M 3 (Locomotive's answers it as an
                              ; unknown function)

start:
    ; lint-exempt: stack  ; the deep-stack test deliberately changes SP
    ld (entry_sp), sp

    ; --- 1. Initial SP: the CCP enters a transient with 0000h (warm boot)
    ;        pushed on the stack, so a program can exit with RET.  The stack
    ;        starts just under the BDOS: the TPA top is the high byte of the
    ;        BDOS entry at 0006h (F600h here, F400h on Locomotive's CP/M
    ;        Plus), and SP = top - 2. -------------------------------------
    ld hl, (0x0006)
    ld l, 0
    ld (tpa_top), hl
    dec hl
    dec hl
    ex de, hl                     ; DE = TPA top - 2
    ld hl, (entry_sp)
    or a
    sbc hl, de
    jr nz, .sp_bad
    ld hl, (entry_sp)             ; and the pushed word must be 0000h
    ld a, (hl)
    inc hl
    or (hl)
    jr z, .sp_ok
.sp_bad:
    ld de, msg_stack_bad
    jp fail

.sp_ok:
    ; Is this our CP/M 3?  (See F_ORDER above.)  Three things below are about
    ; this system only, or differ between the two.
    ld e, 0
    ld c, F_ORDER
    call BDOS
    cp 4
    ld a, 0
    jr nc, .foreign
    inc a
.foreign:
    ld (ours), a

    ; --- 2. BDOS calls first (this is what used to corrupt bv_shim) ------
    ld e, 'A'
    ld c, 2
    call BDOS
    ld e, 'B'
    ld c, 2
    call BDOS

    ; Direct BIOS CONOUT via the visible table: BIOS base = (0001h) - 3.
    call bios_conout_x

    ; --- 3. BDOS and BIOS calls on a deep stack, which must come back whole
    ld bc, 0x0200                 ; 512 words = 1K
.deep:
    push bc
    dec bc
    ld a, b
    or c
    jr nz, .deep

    call bios_conout_y
    ld c, 12
    call BDOS                     ; F12: no output

    ld bc, 1                      ; pushed last
.shallow:
    pop hl
    or a
    sbc hl, bc
    jr nz, .sp_bad
    inc bc
    ld a, b
    cp 0x02                       ; 0200h was pushed first
    jr nz, .shallow
    pop hl
    or a
    sbc hl, bc
    jr nz, .sp_bad

    ; The system bank maps other memory over the whole TPA below C000h, so
    ; a stack in any of its banks has to survive the switch.
    ld hl, 0x3000                 ; bank 0
    call stack_at
    jr nz, .sp_bad
    ld hl, 0x6000                 ; bank 1, under the RAM disk and the screen
    call stack_at
    jr nz, .sp_bad
    ld hl, 0xA000                 ; bank 2, under the system's buffers
    call stack_at
    jr nz, .sp_bad

    ld de, msg_stack_ok
    call print

    ; --- 4. BIOS MOVE (fn 25): HL=dst, DE=src, BC=count -----------------
    ; MOVE works in the bank selected by XMOVE (fn 29).  Select TPA->TPA
    ; so the source and destination addresses below COMMON_BASE resolve
    ; to our own memory rather than the system bank.
    ; CP/M 3 numbers the banks 0 = system, 1 = TPA, here and on Locomotive's.
    ld a, 29
    call compute_bios_entry
    ld bc, 0x0101                 ; B = dest bank 1 (TPA), C = src bank 1
    call call_bios_ent

    ld hl, src_txt
    ld de, src_buf
    ld bc, 8
    ldir                          ; initialise the source

    ld a, 25
    call compute_bios_entry
    ld hl, dst_buf                ; HL = destination
    ld de, src_buf                ; DE = source
    ld bc, 8
    call call_bios_ent

    ld hl, src_buf
    ld de, dst_buf
    ld b, 8
.cmp_move:
    ld a, (de)
    cp (hl)
    jr nz, .move_bad
    inc hl
    inc de
    djnz .cmp_move
    ld de, msg_move_ok
    jr .print_move
.move_bad:
    ld de, msg_move_bad
.print_move:
    call print

    ; --- 5. Clock ticks in TPA mode without any BDOS calls ---------------
    ; This guards our banked ISR, and it reads our SCB straight out of common
    ; memory, so it only means something on this system.
    ld a, (ours)
    or a
    jr nz, .clock_here
    ld de, msg_clock_skip
    call print
    jp p0_test
.clock_here:
    ld hl, (0xF63A)               ; SCB base (patched by cold_boot)
    ld de, 0x5C
    add hl, de                    ; HL = &scb_sec
    ld a, (hl)
    ld c, a                       ; initial seconds
    ld b, 4                       ; ~2s timeout (4 x 65535 inner loops)
.clock_outer:
    ld de, 0xFFFF
.clock_inner:
    ld a, (hl)
    cp c
    jr nz, .clock_ok
    dec de
    ld a, d
    or e
    jr nz, .clock_inner
    dec b
    jr nz, .clock_outer
    ld de, msg_clock_bad
    jr .print_clock
.clock_ok:
    ld de, msg_clock_ok
.print_clock:
    call print
    jp p0_test

fail:
    ld de, msg_stack_bad
    call print
    jp sys_exit

; ==========================================================================
; P0: page-zero IOBYTE / user-drive bytes
; ==========================================================================
p0_test:
    ; Page-zero 0004h (user << 4 | drive) belongs to the CCP in CP/M 3: BDOS
    ; F14 and F32 must leave it alone.  The CCP wrote it at the last prompt,
    ; so a user and a drive change made here may not show up in it.
    ld a, (0x0004)
    ld (p0_before), a
    ld a, (p0_before)
    and 0xF0
    cp 0x50
    ld e, 5
    jr nz, .p0_user
    ld e, 6                       ; already in user 5: use another
.p0_user:
    ld c, 32
    call BDOS                     ; F32: set a different user

    ld c, 25
    call BDOS
    ld (p0_drive), a
    ld e, a
    ld a, (ours)
    or a
    jr z, .p0_same                ; elsewhere F14 may log the drive in
    ld a, e
    or a
    ld e, 0                       ; A:, or C: when A: is current
    jr nz, .p0_same
    ld e, 2
.p0_same:
    ld c, 14
    call BDOS                     ; F14: select a different drive

    ld a, (0x0004)
    ld b, a
    ld a, (p0_before)
    cp b
    push af                       ; Z = unchanged
    ld a, (p0_drive)
    ld e, a
    ld c, 14
    call BDOS                     ; put the drive back
    ld a, (p0_before)
    rrca
    rrca
    rrca
    rrca
    and 0x0F
    ld e, a
    ld c, 32
    call BDOS                     ; put the user back
    pop af
    ld de, msg_p0_ok
    jr z, .p0_print
    ld de, msg_p0_bad
.p0_print:
    call print

; ==========================================================================
; TAB: visual check — A at column 0, B at column 8
; ==========================================================================
tab_test:
    ld de, msg_tab
    call print
    ld e, 'A'
    ld c, 2
    call BDOS
    ld e, 9
    ld c, 2
    call BDOS
    ld e, 'B'
    ld c, 2
    call BDOS
    ld e, 13
    ld c, 2
    call BDOS
    ld e, 10
    ld c, 2
    call BDOS

; ==========================================================================
; F110: output delimiter / F9 termination
; ==========================================================================
delim_test:
    ld e, '#'
    ld c, 110
    call BDOS                     ; set delimiter '#'
    ld de, 0xFFFF
    ld c, 110
    call BDOS                     ; get it back
    cp '#'
    jr nz, .delim_bad

    ld de, msg_delim_pass       ; "DELIM PASS\r\n#" — prints only the text
    ld c, 9
    call BDOS

    ld e, '$'
    ld c, 110
    call BDOS                     ; restore '$' before returning
    jp sys_exit

.delim_bad:
    ld e, '$'
    ld c, 110
    call BDOS
    ld de, msg_delim_bad
    ld c, 9
    call BDOS
    jp sys_exit

sys_exit:
    jp 0                          ; warm boot

; ==========================================================================
; Helpers
; ==========================================================================
print:
    ld c, 9
    call BDOS
    ret

; stack_at — BDOS and BIOS calls with SP = HL.  Out: Z = the word on that
; stack and SP itself came back unchanged.
stack_at:
    ; lint-exempt: stack  ; borrows another stack
    ld (caller_sp), sp
    ld (test_sp), hl
    ld sp, hl
    ld de, 0x55AA
    push de
    ld c, 12
    call BDOS
    ld a, 2
    call compute_bios_entry
    call call_bios_ent            ; CONST
    pop de
    ld hl, 0
    add hl, sp
    ld sp, (caller_sp)
    ld bc, (test_sp)
    or a
    sbc hl, bc
    ret nz
    ld hl, 0x55AA
    sbc hl, de
    ret

; compute_bios_entry — A = function number; store its bank-4 entry in
; (bios_ent).  BIOS base = word at 0001h - 3.
compute_bios_entry:
    ld l, a
    ld h, 0
    ld e, l
    ld d, h
    add hl, hl                    ; 2*fn
    add hl, de                    ; 3*fn
    ex de, hl
    ld hl, (0x0001)               ; WBOOT entry = bios_visible + 3
    dec hl
    dec hl
    dec hl                        ; HL = bios_visible (BIOS base)
    add hl, de
    ld (bios_ent), hl
    ret

; call_bios_ent — call (bios_ent) with HL/DE/BC as arguments.
call_bios_ent:
    ; lint-exempt: stack  ; indirect jump to the visible BIOS entry
    ld iy, (bios_ent)
    call .jp_iy
    ret
.jp_iy:
    jp (iy)

; Call BIOS CONOUT with C='X'/'Y'.  Uses the visible jump table; if bv_shim
; was corrupted by the first BDOS call this will jump somewhere else.
bios_conout_x:
    ld c, 'X'
    jr bios_conout

bios_conout_y:
    ld c, 'Y'
bios_conout:
    ; lint-exempt: stack  ; indirect jump to the visible BIOS entry
    ld hl, (0x0001)               ; WBOOT entry = bios_visible + 3
    dec hl
    dec hl
    dec hl                        ; HL = bios_visible (BIOS base)
    ld de, BIOS_CONOUT * 3
    add hl, de
    jp (hl)                       ; BIOS CONOUT returns to our caller

; ==========================================================================
; Data
; ==========================================================================
entry_sp:      dw 0
tpa_top:       dw 0
caller_sp:     dw 0
test_sp:       dw 0
ours:          db 0           ; 1 = this is our CP/M 3
bios_ent:      dw 0
src_txt:       db 'MOVE1234'
src_buf:       ds 8
dst_buf:       ds 8

msg_stack_ok:  db 13, 10, 'STACK OK', 13, 10, '$'
msg_stack_bad: db 13, 10, 'STACK BAD', 13, 10, '$'
msg_move_ok:   db 13, 10, 'MOVE OK', 13, 10, '$'
msg_move_bad:  db 13, 10, 'MOVE BAD', 13, 10, '$'
msg_clock_ok:  db 13, 10, 'CLOCK OK', 13, 10, '$'
msg_clock_bad: db 13, 10, 'CLOCK BAD', 13, 10, '$'
msg_clock_skip: db 13, 10, 'CLOCK SKIP (not this system)', 13, 10, '$'
msg_p0_ok:     db 13, 10, 'P0 PASS', 13, 10, '$'
msg_p0_bad:    db 13, 10, 'P0 BAD', 13, 10, '$'
p0_before:     db 0
p0_drive:      db 0
msg_tab:       db 13, 10, 'TAB:', 13, 10, '$'
msg_delim_pass: db 13, 10, 'DELIM PASS', 13, 10, '#'
msg_delim_bad: db 13, 10, 'DELIM BAD', 13, 10, '$'
