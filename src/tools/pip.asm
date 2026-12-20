; PIP.COM - CP/M Plus file and character transfers.
; Parse the whole line before touching the directory. Expand wildcard names
; before opening anything (other BDOS file calls disturb F17/F18 state).
; A replacement is written under a fresh name in the destination user,
; then closed and optionally verified before the old name is moved aside.
    org 0100h
BDOS        equ 5
; The 127-byte line can contain at most 64 one-character operands.
; Each operand has an explicit drive, 11-byte name, user, option mask,
; device (0=file, 2=CON, 5=LST), and wildcard flag. IX walks the sources.
USER_NO     equ 12
OPT_MASK    equ 13
DEVICE_NO   equ 14
WILDCARD    equ 15
; Bit positions follow the order in options.
OPT_V       equ 1
OPT_A       equ 8
OPT_E       equ 64
dest        equ 2000h
sources     equ dest+16
line        equ 2500h
parsed      equ 2600h
dir_dma     equ 2700h
input       equ 2800h
output      equ 2840h
target      equ 2880h
backup      equ 28C0h
ren_fcb     equ 2900h
names       equ 3000h              ; 256 names of 11 bytes each
inbuf       equ 4000h
outbuf      equ 5000h
checkbuf    equ 6000h
WORK_END    equ 7000h
RECORDS     equ 32                 ; 4K, divides a 16K extent

; In: CCP command tail.
; Out: returns to CCP.
; Clobbers: AF, BC, DE, HL, IX
start:
    include "tpa.inc"
    ld (entry_sp),sp
    ld e,0FFh
    ld c,32
    call BDOS
    ld (home),a
    ld c,25
    call BDOS
    inc a
    ld (drive),a
    ld de,error_scb
    ld c,49
    call BDOS
    ld (saved_mode),a
    ld e,0FFh
    ld c,45
    call BDOS
    ld a,(80h)
    ld (once),a
    or a
    jr z,prompt
    ld c,a
    ld b,0
    ld hl,81h
    ld de,line+2
    ldir
    ex de,hl
    jr run_line

; In: none.
; Out: edited command or exit on empty line.
; Clobbers: AF, BC, DE, HL, IX
prompt:
    ld e,'*'
    ld c,2
    call BDOS
    ld a,127
    ld (line),a
    ld de,line
    ld c,10
    call BDOS
    ld a,(line+1)
    or a
    jp z,leave
    ld e,a
    ld d,0
    ld hl,line+2
    add hl,de

; In: HL past last character.
; Out: none.
; Clobbers: AF, BC, DE, HL, IX
run_line:
    ld (hl),0
    ld hl,line+2
.upper:
    ld a,(hl)
    or a
    jr z,.ready
    cp ';'                         ; no password support
    jp z,syntax
    cp 'a'
    jr c,.next
    cp 'z'+1
    jr nc,.next
    sub 32
    ld (hl),a
.next:
    inc hl
    jr .upper
.ready:
    call parse_line
    call execute

; Errors also come here, unwinding the current command.
; In: none.
; Out: restored user, DMA and transfer count.
; Clobbers: AF, BC, DE, HL, IX
finish:
    ld sp,(entry_sp)
    ld a,(home)
    call set_user
    ld e,1
    ld c,44
    call BDOS
    ld de,80h
    call dma
    ld a,(once)
    or a
    jp z,prompt

; In: saved error mode.
; Out: CCP return.
; Clobbers: AF, BC, DE, HL
leave:
    ld a,(saved_mode)
    ld e,a
    ld c,45
    jp BDOS

; In: HL in command.
; Out: HL at nonblank, A = character.
; Clobbers: AF, HL
spaces:
    ld a,(hl)
    cp ' '
    jr z,.skip
    cp 9
    ret nz
.skip:
    inc hl
    jr spaces

; In: line.
; Out: operands, end_src, combined flags.
; Clobbers: AF, BC, DE, HL, IX
parse_line:
    xor a
    ld (flags),a
    ld ix,dest
    ld hl,line+2
    push ix
    call operand
    pop ix
    cp '='
    jp nz,syntax
    ld a,(dest+WILDCARD)
    or a
    jp nz,syntax
.more:
    inc hl
    ld de,16
    add ix,de
    push ix
    call operand
    pop ix
    cp ','
    jr z,.more
    or a
    jp nz,syntax
    ld de,16
    add ix,de
    ld (end_src),ix
    xor a
    ld (join),a
    ld hl,(end_src)
    ld de,sources+16
    sbc hl,de
    jr z,.single
    ld a,1
    ld (join),a
    ld a,(dest+1)
    cp ' '
    jp z,syntax
.single:
    ld ix,sources
    ld a,(dest+DEVICE_NO)
    or a
    jr z,.validate
    ld a,(flags)                   ; no verify or archive to a device
    and OPT_V+OPT_A
    jp nz,syntax
.validate:
    ld a,(ix+DEVICE_NO)
    cp 5
    jp z,syntax
    or a
    jr nz,.named
    ld a,(ix+1)
    cp ' '
    jr nz,.named
    ld a,(join)
    or a
    jp nz,syntax
    ld a,(dest+DEVICE_NO)
    or a
    jp nz,syntax
    ld a,(dest+1)
    cp ' '
    jp z,syntax
    ld hl,dest+1
    ld de,sources+1
    ld bc,11
    ldir
.named:
    ld a,(ix+WILDCARD)
    or a
    jr z,.exact
    ld a,(dest+1)                  ; wildcard requires a destination drive
    cp ' '
    jp nz,syntax
.exact:
    ld a,(ix+OPT_MASK)
    and OPT_A                      ; [A] requires a wildcard
    jr z,.ok
    ld a,(ix+WILDCARD)
    or a
    jp z,syntax
.ok:
    call next_source
    jr nz,.validate
    ld a,(sources+DEVICE_NO)
    or a
    ret z
    ld a,(dest+1)
    cp ' '
    jp z,syntax
    ret

; In: HL string, IX operand.
; Out: HL, A at separator.
; Clobbers: AF, BC, DE, HL, IX
operand:
    ld a,(home)
    ld (ix+USER_NO),a
    xor a
    ld (ix+OPT_MASK),a
    ld (ix+DEVICE_NO),a
    ld (ix+WILDCARD),a
    call spaces
    ld de,console
    ld a,2
    call device
    jr z,.opts
    ld de,printer
    ld a,5
    call device
    jr z,.opts
    ld (pfcb),hl
    ld de,pfcb
    ld c,152
    call BDOS
    inc hl
    ld a,h
    or l
    jp z,syntax
    dec hl
    ld a,h
    or l
    jr nz,.delimiter
    ld hl,zero
.delimiter:
    push hl
    ld hl,parsed
    ld a,(hl)
    cp 4
    jp nc,syntax
    or a
    jr nz,.copy
    ld a,(parsed+1)
    cp ' '
    jp z,syntax
    ld a,(drive)
    ld (hl),a
.copy:
    ld a,(parsed+1)
    cp ' '
    jr nz,.valid
    ld a,(parsed+9)
    cp ' '
    jp nz,syntax
.valid:
    push ix
    pop de
    ld bc,12
    ldir
    ld hl,parsed+1
    ld bc,11
    ld a,'?'
    cpir
    pop hl
    jr nz,.opts
    ld (ix+WILDCARD),1
.opts:
    call spaces
    cp '['
    ret nz
    inc hl
    call spaces
    cp ']'
    jp z,syntax
.option:
    call spaces
    cp ']'
    jr z,.done
    cp 'G'
    jr z,.user
    push ix
    pop de
    ld a,d
    cp dest >> 8
    jr nz,.source
    ld a,e
    or a
    jp z,syntax                    ; only [Gn] on destination
.source:
    ld de,options
    ld b,1
.match:
    ld a,(de)
    or a
    jp z,syntax
    cp (hl)
    jr z,.set
    inc de
    sla b
    jr .match
.set:
    ld a,(ix+OPT_MASK)
    or b
    ld (ix+OPT_MASK),a
    ld a,(flags)
    or b
    ld (flags),a
    inc hl
    jr .option
.user:
    ld a,(ix+DEVICE_NO)
    or a
    jp nz,syntax
    inc hl
    ld a,(hl)
    sub '0'
    cp 10
    jp nc,syntax
    ld b,a
    inc hl
    ld a,(hl)
    sub '0'
    cp 10
    jr nc,.number
    ld c,a
    ld a,b
    cp 2
    jp nc,syntax
    add a,a
    add a,a
    add a,b
    add a,a
    add a,c
    cp 16
    jp nc,syntax
    ld b,a
    inc hl
.number:
    ld (ix+USER_NO),b
    jr .option
.done:
    inc hl
    jp spaces

; In: A device, DE spelling, HL text.
; Out: Z matched, HL past device
; or NZ and HL unchanged.
; Clobbers: AF, BC, DE
device:
    ld c,a
    ld b,4
    push hl
.loop:
    ld a,(de)
    cp (hl)
    jr nz,.no
    inc de
    inc hl
    djnz .loop
    pop de
    ld (ix+DEVICE_NO),c
    ld (ix+1),0                    ; device has no filename
    ret
.no:
    pop hl
    ret

; In: IX operand.
; Out: Z after last. Advances IX.
; Clobbers: AF, DE, HL, IX
next_source:
    ld de,16
    add ix,de
    push ix
    pop hl
    ld de,(end_src)
    or a
    sbc hl,de
    ret

; In: parsed operands.
; Out: none.
; Clobbers: AF, BC, DE, HL, IX
execute:
    ld ix,sources
    ld a,(ix+WILDCARD)
    or a
    jp z,transfer
    ld a,(ix+USER_NO)
    call set_user
    ld hl,sources
    ld de,input
    ld bc,12
    ldir
    xor a
    ld (input+12),a
    ld (input+14),a
    ld hl,names
    ld (limit),hl
    ld de,input
    call first
.collect:
    jr c,.ready
    bit 7,(hl)                     ; HL at type byte 2 (SYS)
    jr z,.take
    bit 2,(ix+OPT_MASK)            ; [R]
    jr z,.next
.take:
    ld de,-9
    add hl,de
    ld de,(limit)
    ld a,d
    cp (names+256*11) >> 8
    jp nc,too_many
    ld b,11
.name:
    ld a,(hl)
    and 7Fh
    ld (de),a
    inc de
    inc hl
    djnz .name
    ld (limit),de
.next:
    call following
    jr .collect
.ready:
    ld hl,names
    ld de,(limit)
    or a
    sbc hl,de
    jp z,missing
    ld hl,names
.each:
    ld de,sources+1
    ld bc,11
    ldir
    ld (current),hl
    call transfer
    xor a
    ld hl,(current)
    ld de,(limit)
    sbc hl,de
    ret z
    ld hl,(current)
    jr .each

; In: DE FCB, selected user.
; Out: carry if absent, else HL at T2.
; Clobbers: AF, BC, DE, HL
first:
    push de
    ld de,dir_dma
    call dma
    pop de
    ld c,17
    jr search

; In: live search.
; Out: carry if absent, else HL at T2.
; Clobbers: AF, BC, HL
following:
    ld c,18
; In: C = F17 or F18, DE = search FCB for F17.
; Out: carry if absent, else HL at T2.
; Clobbers: AF, BC, HL
search:
    call BDOS
    cp 0FFh
    scf
    ret z
    add a,a
    add a,a
    add a,a
    add a,a
    add a,a
    add a,10
    ld l,a
    ld h,dir_dma >> 8
    or a
    ret

; In: A user.
; Out: none.
; Clobbers: AF, BC, DE, HL
set_user:
    ld e,a
    ld c,32
    jp BDOS

; In: none.
; Out: destination user selected.
; Clobbers: AF, BC, DE, HL
dest_user:
    ld a,(dest+USER_NO)
    jp set_user

; In: DE buffer.
; Out: none.
; Clobbers: AF, BC, HL
dma:
    ld c,26
    jp BDOS

; In: sources (one expanded name or a list).
; Out: one completed transaction
; or a declined prompt.
; Clobbers: AF, BC, DE, HL, IX
transfer:
    ld ix,sources
    xor a
    ld (attrs),a
    ld (old_ro),a
    ld (exists),a
    ld hl,outbuf
    ld (write_ptr),hl
    ld a,(dest+DEVICE_NO)
    or a
    jr nz,.validate
    ld hl,dest
    ld de,target
    ld bc,12
    ldir
    ld a,(target+1)
    cp ' '
    jr nz,.validate
    ld hl,sources+1
    ld de,target+1
    ld bc,11
    ldir
.validate:
    ld a,(ix+DEVICE_NO)
    or a
    jr nz,.next
    ld a,(ix+USER_NO)
    call set_user
    push ix
    pop hl
    ld de,input
    ld bc,12
    ldir
    ld a,(dest+DEVICE_NO)
    or a
    jr nz,.lookup
    ld a,(dest+USER_NO)
    cp (ix+USER_NO)
    jr nz,.lookup
    ld hl,input
    call same_target
    jp z,self_copy
.lookup:
    ; Search explicitly in this user area. F15 by itself also falls
    ; back to user 0 SYS files, which may be the destination.
    xor a
    ld (input+12),a
    ld (input+14),a
    ld de,input
    call first
    jp c,missing
    bit 7,(hl)
    jr z,.attributes
    bit 2,(ix+OPT_MASK)            ; [R]
    jp z,missing
.attributes:
    ld a,(join)
    or a
    jr nz,.next
    ld a,(hl)
    and 80h
    dec hl
    rrca
    bit 7,(hl)
    jr z,.save
    or 80h
.save:
    ld (attrs),a                   ; bit 7 RO, bit 6 SYS
    bit 3,(ix+OPT_MASK)            ; [A]
    jr z,.next
    ; Any changed extent requires a fresh backup, even an in-place
    ; rewrite beyond 16K that leaves extent zero untouched.
    ld a,'?'
    ld (input+12),a
    ld de,input
    call first
.check:
    ret c                          ; every extent is archived
    inc hl
    bit 7,(hl)
    jr z,.next
    call following
    jr .check
.next:
    call next_source
    jr nz,.validate
    ld a,(flags)
    bit 1,a                        ; [C]
    jr z,.accepted
    ld a,(sources+DEVICE_NO)
    or a
    ld hl,sources+1
    call z,show_name
    ld de,ask_copy
    call confirm
    ret nz
.accepted:
    ld a,(dest+DEVICE_NO)
    or a
    jr nz,.begin
    call dest_user
    ld a,'?'
    ld (target+12),a
    ld de,target
    call first
.inspect:
    jr c,.create
    ld a,1
    ld (exists),a
    dec hl
    bit 7,(hl)
    jr z,.more
    ld (old_ro),a
.more:
    call following
    jr .inspect
.create:
    ld a,(old_ro)
    or a
    jr z,.go
    ld a,(flags)
    bit 4,a                        ; [W]
    jr nz,.go
    ld hl,target+1
    call show_name
    ld de,ask_ro
    call confirm
    ret nz
.go:
    ld hl,temp_name
    ld de,output
    call unused
    ld de,output
    ld c,22
    call BDOS
    or a
    jp nz,create_error
    ld a,1
    ld (pending),a
.begin:
    ld ix,sources
.source:
    call copy_source
    call next_source
    jr nz,.source
    ld a,(dest+DEVICE_NO)
    or a
    ret nz
    call pad_text
    call flush
    call close_output
    call commit
    ld a,(sources+OPT_MASK)
    bit 3,a
    ret z
    ld a,(sources+USER_NO)
    call set_user
    ld hl,input+11
    set 7,(hl)
    ld de,input
    jp attributes

; In: HL drive/name.
; Out: Z if target.
; Clobbers: AF, BC, DE, HL
same_target:
    ld de,target
    ld b,12
.loop:
    ld a,(de)
    cp (hl)
    ret nz
    inc hl
    inc de
    djnz .loop
    ret

; In: HL template, DE scratch FCB.
; Out: unused name.
; Clobbers: AF, BC, DE, HL, IX
unused:
    ld (candidate),de
    ld a,(target)
    ld (de),a
    inc de
    ld bc,11
    ldir
    ld a,'?'
    ld (de),a
.try:
    ld hl,(candidate)
    call same_target
    jr z,.next
    ld de,(candidate)
    call first
    ret c
.next:
    ld hl,(candidate)
    ld de,8
    add hl,de
    inc (hl)
    ld a,(hl)
    cp '9'+1
    jr c,.try
    jp create_error

; In: IX source.
; Out: stream appended.
; Clobbers: AF, BC, DE, HL, IX
copy_source:
    ld a,(ix+DEVICE_NO)
    or a
    jp nz,keyboard
    ld a,(ix+USER_NO)
    call set_user
    push ix
    pop hl
    ld de,input
    ld bc,12
    ldir
    xor a
    ld (input+12),a
    ld de,input
    ld c,15
    call BDOS
    cp 0FFh
    jp z,missing
    ; F20 can report EOF at a hole in a sparse file. Do not silently
    ; install a shorter file or mark it archived. F35 counts records
    ; to the highest extent, independent of the sequential read path.
    ld de,input
    ld c,35
    call BDOS
    or a
    jp nz,read_error
    ld hl,(input+33)
    ld (remaining),hl
    ; Plain disk copies always move whole records. Character processing
    ; and joining use ^Z unless this particular source specifies [O].
    ld a,(dest+DEVICE_NO)
    ld b,a
    ld a,(join)
    or b
    ld b,a
    ld a,(ix+OPT_MASK)
    and OPT_E                      ; [E]
    or b
    bit 5,(ix+OPT_MASK)            ; [O]
    jr z,.mode
    xor a
.mode:
    ld (text_end),a
.read:
    ld a,(ix+USER_NO)
    call set_user
    ld de,inbuf
    ld a,RECORDS
    call batch
    ld de,input
    ld c,20
    call BDOS
    or a
    jr z,.full
    cp 1
    jp nz,read_error
    ld a,h
    jr .count
.full:
    ld a,RECORDS
.count:
    ld (received),a
    ld e,a
    ld d,0
    ld hl,(remaining)
    or a
    sbc hl,de
    jp c,read_error
    ld (remaining),hl
    cp RECORDS
    jr z,.bytes
    ld a,h
    or l
    jp nz,read_error
    ld a,e
    or a
    ret z
.bytes:
    call byte_count
    ld hl,inbuf
    ld a,(text_end)
    or a
    jr nz,.chars
    ld a,(dest+DEVICE_NO)
    or a
    jr nz,.chars
    bit 6,(ix+OPT_MASK)            ; [E]
    jr nz,.chars
    ; Fast path for aligned raw transfers, including binary joins.
    ld a,(join)
    or a
    jr z,.aligned
    ld a,(received)
    cp RECORDS
    jr nz,.chars                   ; keep partial batches until final flush
.aligned:
    ld de,(write_ptr)
    ld a,d
    cp outbuf >> 8
    jr nz,.chars
    ld a,e
    or a
    jr nz,.chars
    ldir
    ld (write_ptr),de
    call flush
    jr .next
.chars:
    ld a,(text_end)
    or a
    ld a,(hl)
    jr z,.emit
    cp 1Ah
    ret z
.emit:
    push bc
    push hl
    call emit
    pop hl
    pop bc
    inc hl
    dec bc
    ld a,b
    or c
    jr nz,.chars
.next:
    ld a,(received)
    cp RECORDS
    jp z,.read
    ret

; In: IX console operand.
; Out: text through ^Z, CR expanded to CRLF.
; Clobbers: AF, BC, DE, HL, IX
keyboard:
.loop:
    ld c,1
    call BDOS
    cp 1Ah
    ret z
    cp 13
    jr z,.newline
    call emit
    jr .loop
.newline:
    call emit
    ld e,10
    ld c,2
    call BDOS
    ld a,10
    call emit
    jr .loop

; In: A byte, IX source.
; Out: none.
; Clobbers: AF, BC, DE, HL, IX
emit:
    ld e,a
    bit 6,(ix+OPT_MASK)            ; [E]
    jr z,.route
    ld c,2
    call BDOS
.route:
    ld a,(dest+DEVICE_NO)
    or a
    ld c,a
    jp nz,BDOS
    ld hl,(write_ptr)
    ld (hl),e
    inc hl
    ld (write_ptr),hl
    ld a,h
    cp checkbuf >> 8
    ret nz
    jp flush

; In: stream end.
; Out: whole records only.
; Clobbers: AF, HL
pad_text:
    ld hl,(write_ptr)
.pad:
    ld a,l
    and 127
    jr z,.done
    ld (hl),1Ah
    inc hl
    jr .pad
.done:
    ld (write_ptr),hl
    ret

; In: A record count.
; Out: BC bytes.
; Clobbers: AF, BC
byte_count:
    ld b,a
    ld c,0
    srl b
    rr c
    ret

; In: A records, DE buffer.
; Out: DMA and F44 set.
; Clobbers: AF, BC, DE, HL
batch:
    push af
    call dma
    pop af
    ld e,a
    ld c,44
    jp BDOS

; In: output FCB.
; Out: closed and flushed.
; Clobbers: AF, BC, DE, HL, IX
close_output:
    ld de,output
    ld c,16
    call BDOS
    or a
    jp nz,write_error
    ret

; In: outbuf to write_ptr, record aligned.
; Out: empty buffer.
; Clobbers: AF, BC, DE, HL, IX
flush:
    ld hl,(write_ptr)
    ld de,outbuf
    or a
    sbc hl,de
    ret z
    add hl,hl
    ld a,h
    ld (written),a
    call dest_user
    ld a,(written)
    ld de,outbuf
    call batch
    ld de,output
    ld c,21
    call BDOS
    or a
    jp nz,write_error
    ld a,(flags)
    bit 0,a                        ; [V]
    jr z,.done
    ; Every flush except the last is exactly 32 records. No batch
    ; straddles an extent, so replay using the updated allocation map.
    call close_output
    ld c,48                        ; do not verify against a cached write
    call BDOS
    or a
    jp nz,write_error
    ld a,(written)
    ld b,a
    ld a,(output+32)
    sub b
    jp c,verify_error
    ld (output+32),a
    ld a,(written)
    ld de,checkbuf
    call batch
    ld de,output
    ld c,20
    call BDOS
    or a
    jp nz,verify_error
    ld a,(written)
    call byte_count
    ld hl,outbuf
    ld de,checkbuf
.compare:
    ld a,(de)
    cp (hl)
    jp nz,verify_error
    inc hl
    inc de
    dec bc
    ld a,b
    or c
    jr nz,.compare
.done:
    ld hl,outbuf
    ld (write_ptr),hl
    ret

; In: closed output, target metadata.
; Out: replacement installed.
; Clobbers: AF, BC, DE, HL, IX
commit:
    ld a,(exists)
    or a
    jr z,.install
    ld hl,backup_name
    ld de,backup
    call unused
    ld a,(old_ro)
    or a
    jr z,.move
    call load_attrs
    ld hl,target+9
    res 7,(hl)
    ld de,target
    call attributes
.move:
    ld hl,target
    ld de,backup
    call rename
    jr nz,.restore
.install:
    ld hl,output
    ld de,target
    call rename
    jr nz,.restore
    xor a
    ld (pending),a
    ld a,(exists)
    or a
    jr z,.attrs
    ld de,backup
    ld c,19
    call BDOS
    or a
    jp nz,rename_error
.attrs:
    ld hl,target+9
    res 7,(hl)
    inc hl
    res 7,(hl)
    inc hl
    res 7,(hl)
    ld a,(attrs)
    or a
    ret z
    dec hl
    bit 6,a
    jr z,.permission
    set 7,(hl)
.permission:
    dec hl
    bit 7,a
    jr z,.apply
    set 7,(hl)
.apply:
    ld de,target
    jp attributes
.restore:
    ; F23 can fail mid-rename. Never delete backup extents on error.
    ld a,(exists)
    or a
    jp z,rename_error
    ld hl,backup
    ld de,target
    call rename
    ld a,(old_ro)
    or a
    jp z,rename_error
    ld hl,target+9
    set 7,(hl)
    ld de,target
    call attributes
    jp rename_error

; In: target.
; Out: original type attributes on target.
; Clobbers: AF, BC, DE, HL, IX
load_attrs:
    ld de,target
    call first
    jp c,rename_error
    dec hl
    ld de,target+9
    ld bc,3
    ldir
    ret

; In: HL old FCB, DE new.
; Out: Z on success.
; Clobbers: AF, BC, DE, HL
rename:
    push de
    ld de,ren_fcb
    ld bc,12
    ldir
    pop hl
    ld de,ren_fcb+16
    ld bc,12
    ldir
    ld de,ren_fcb
    ld c,23
    call BDOS
    or a
    ret

; In: DE FCB.
; Out: none.
; Clobbers: AF, BC, DE, HL, IX
attributes:
    ld c,30
    call BDOS
    or a
    jp nz,attr_error
    ret

; In: HL at name.
; Out: printed 8.3 name.
; Clobbers: AF, BC, DE, HL
show_name:
    ld b,11
.loop:
    ld a,(hl)
    and 7Fh
    cp ' '
    jr z,.next
    push hl
    push bc
    ld e,a
    ld a,b
    cp 3
    jr nz,.put
    push de
    ld e,'.'
    ld c,2
    call BDOS
    pop de
.put:
    ld c,2
    call BDOS
    pop bc
    pop hl
.next:
    inc hl
    djnz .loop
    ret

; In: DE prompt.
; Out: Z for yes.
; Clobbers: AF, BC, DE, HL
confirm:
    ld c,9
    call BDOS
    ld c,1
    call BDOS
    push af
    ld de,newline
    ld c,9
    call BDOS
    pop af
    and 5Fh
    cp 'Y'
    ret

; Shared error entries. Each selects a message and jumps to fail.
; In: failure branch.
; Out: discard only a file created by this transfer.
; Clobbers: AF, BC, DE, HL, IX
syntax:
    ld de,msg_syntax
    jr fail
missing:
    ld de,msg_missing
    jr fail
too_many:
    ld de,msg_many
    jr fail
self_copy:
    ld de,msg_self
    jr fail
create_error:
    ld de,msg_create
    jr fail
read_error:
    ld de,msg_read
    jr fail
write_error:
    ld de,msg_write
    jr fail
verify_error:
    ld de,msg_verify
    jr fail
attr_error:
    ld de,msg_attr
    jr fail
rename_error:
    ld de,msg_rename
; In: DE message, pending indicates ownership of output.
; Out: abort to command boundary.
; Clobbers: AF, BC, DE, HL, IX
fail:
    ld c,9
    call BDOS
    ld a,(pending)
    or a
    jp z,finish
    xor a
    ld (pending),a
    call dest_user
    ld de,output
    ld c,19
    call BDOS
    or a
    jp z,finish
    ld de,msg_cleanup
    ld c,9
    call BDOS
    jp finish

console:     db "CON:"
printer:     db "LST:"
options:     db "VCRAWOE",0
temp_name:   db "PIPTMP00TMP"
backup_name: db "PIPBAK00TMP"
ask_copy:    db " copy (Y/N)? $"
ask_ro:      db " read-only, replace (Y/N)? $"
newline:     db 13,10,"$"
msg_syntax:  db "PIP destination=source[,source...] [VCROEAWGn]",13,10,"$"
msg_missing: db "No source file",13,10,"$"
msg_many:    db "Too many files",13,10,"$"
msg_self:    db "Same file",13,10,"$"
msg_create:  db "Cannot create temporary file",13,10,"$"
msg_read:    db "Read error",13,10,"$"
msg_write:   db "Write error or disk full",13,10,"$"
msg_verify:  db "Verify error",13,10,"$"
msg_attr:    db "Attribute error",13,10,"$"
msg_rename:  db "Rename error - check PIPBAK0?.TMP",13,10,"$"
msg_cleanup: db "Check PIPTMP0?.TMP",13,10,"$"

error_scb:   db 4Bh,0,0,0
saved_mode:  db 0
entry_sp:    dw 0
pfcb:        dw 0,parsed
end_src:     dw 0
limit:       dw 0
current:     dw 0
candidate:   dw 0
write_ptr:   dw 0
zero:        db 0
drive:       db 0
home:        db 0
once:        db 0
flags:       db 0
join:        db 0
exists:      db 0
old_ro:      db 0
attrs:       db 0
pending:     db 0
text_end:    db 0
remaining:   dw 0
received:    db 0
written:     db 0
    assert $ <= dest
