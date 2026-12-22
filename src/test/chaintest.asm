; ==========================================================================
; CHAINTST.COM - BDOS F47 chain-to-program
; ==========================================================================
; F47 sets the CCP's chain flag and warm-boots; the CCP then runs the
; command tail already sitting at 0080h instead of prompting.  Here the
; chain target is SCREEN with no argument, so the next output is
; "Mode: N columns".  Nothing after the F47 call may run.  "CHAINTST ARG"
; chains to a command that has an argument ("DIR SMOKE.TXT") instead, so the
; line is also checked past its first word.
;
; "CHAINTST KEEP" and "CHAINTST DROP" select C: and user 3 and chain to
; "DIR A:SMOKE.TXT", a file of user 0.  KEEP sets F47's flag to FFh, so the CCP
; must adopt C: and user 3: no file is found and the prompt is "3C>".  DROP
; leaves the flag 0, so the CCP must be back on its own drive and user.
;
; Build: sjasmplus --raw=build/chaintst.com src/test/chaintest.asm

    ORG 0100h

BDOS    equ 0005h
F_PSTR  equ 9
F_SELECT equ 14
F_USER  equ 32
F_CHAIN equ 47
DMA     equ 0080h

start:
    ld de, msg_start
    ld c, F_PSTR
    call BDOS

    ; The command line for the next program at 0080h: a null-terminated
    ; string, with no length byte, as CP/M 3 defines it.
    ld hl, chain_cmd
    ld bc, chain_len
    ld a, (0080h)               ; our own command tail: any argument at all
    or a
    jr z, .copy
    ld a, (0082h)               ; past the leading space
    cp 'K'
    jr z, .keep
    cp 'D'
    jr z, .drive
    ld hl, chain_arg
    ld bc, chain_arg_len
    jr .copy
.keep:
    ld a, 0xFF
    ld (chain_flag), a
.drive:
    ld e, 2
    ld c, F_SELECT
    call BDOS
    ld e, 3
    ld c, F_USER
    call BDOS
    ld hl, chain_drive
    ld bc, chain_drive_len
.copy:
    ld de, DMA
    ldir

    ld a, (chain_flag)          ; FFh: the CCP adopts our drive and user
    ld e, a
    ld c, F_CHAIN
    call BDOS                   ; never returns: warm boot + CCP chain

    ; Getting here means F47 behaved as a normal returning call.
    ld de, msg_returned
    ld c, F_PSTR
    call BDOS
    rst 0

msg_start:    db "CHAINTEST START", 0Dh, 0Ah, '$'
msg_returned:  db "CHAINTEST RETURNED", 0Dh, 0Ah, '$'

chain_cmd:  db "SCREEN", 0
chain_len   equ $ - chain_cmd
chain_arg:  db "DIR SMOKE.TXT", 0
chain_arg_len equ $ - chain_arg
chain_drive: db "DIR A:SMOKE.TXT", 0
chain_drive_len equ $ - chain_drive
chain_flag: db 0
