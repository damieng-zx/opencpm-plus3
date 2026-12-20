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
OPT_C       equ 2
OPT_A       equ 8
OPT_E       equ 64
; Ordinary file copies keep their FCBs and operands below the bulk buffer.
; The line and parse scratch are dead after parse_line. Backup/rename
; scratch is needed only after the final batch has been written.
dir_dma     equ 0080h
input       equ 0E14h
output      equ input+36
target      equ output+36
dest        equ 0E80h
sources     equ dest+16
sector      equ 0F00h              ; 512 bytes, fast path only (no joins)
names       equ 1100h              ; 16 bytes per wildcard match, then file data
MAX_NAMES   equ 256
AFTER_NAMES equ names + MAX_NAMES*16
line        equ 2500h
parsed      equ 2600h
backup      equ sources+16         ; overlay join operands after the last input
ren_fcb     equ backup+36
; Joins, echo and devices keep the streaming buffers. Extra operands
; may overlap sector and names, neither of which is used for joins.
inbuf       equ 4000h
outbuf      equ 5000h
checkbuf    equ 6000h
WORK_END    equ 7000h
RECORDS     equ 32                 ; stream batch, divides a 16K extent
SWAP_DRIVE  equ 0F60Eh             ; Open CP/M SCB, 0 on a two-drive machine
RAM_START   equ 4400h              ; bank 7 above the 1K directory
RAM_END     equ 7F80h              ; leave final record with FID signature
RAM_RECORDS equ (RAM_END - RAM_START) / 128
    assert sector + 512 == names
    assert AFTER_NAMES + RAM_RECORDS*128 <= WORK_END
    assert target + 36 <= dest
    assert ren_fcb + 36 <= sector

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
    cp dest & 255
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
    ld hl,names
    ld (limit),hl
    ld (next_free),hl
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
    cp AFTER_NAMES >> 8
    jp nc,too_many
    ld b,11
.name:
    ld a,(hl)
    and 7Fh
    ld (de),a
    inc de
    inc hl
    djnz .name
    ld hl,5                        ; room for attributes, base and count
    add hl,de
    ld (limit),hl
.next:
    call following
    jr .collect
.ready:
    ld hl,names
    ld de,(limit)
    or a
    sbc hl,de
    jp z,missing
    ld (next_free),de
    ld hl,names
    ld (queued),hl
.each:
    ld de,sources+1
    ld bc,11
    ldir
    ld bc,5
    add hl,bc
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
    add a,10 + (dir_dma & 255)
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
    ld a,(join)
    or a
    jr nz,.stream
    ld a,(sources+DEVICE_NO)
    or a
    jr nz,.stream
    ld a,(sources+OPT_MASK)
    and OPT_E
    jr nz,.stream

    ; Stay on the source until the first buffer is full. In particular
    ; a small A: to B: copy needs only the destination prompt.
    ld ix,sources
    call open_source
.bulk:
    call plan_buffer
    call fill_buffer
    ld a,(pending)
    or a
    jr nz,.drain
    call pack_files
    ret nz
    call create_output
    ret nz
.drain:
    call drain_buffer
    ld hl,(remaining)
    ld a,h
    or l
    jr nz,.bulk
    jr .complete
.stream:
    call create_output
    ret nz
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
.complete:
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

; In: first batch of a file, still on the source disc.
; Out: NZ if queued for later. Z to finish this file normally.
; Clobbers: AF, BC, DE, HL, IX
pack_files:
    ld a,(sources+WILDCARD)
    or a
    ret z
    ld a,(flags)
    and OPT_A+OPT_C                ; archive and confirmation are per file
    jr nz,.single
    call swapping
    jr nz,.single

    ; Each complete file occupies a slice of the TPA. Only the last
    ; file of a group may spill to bank 7 or continue on another pass.
    ld hl,(current)
    ld de,-5
    add hl,de
    ex de,hl
    ld hl,attrs
    ld bc,5
    ldir
    ld hl,(limit)
    or a
    sbc hl,de
    jr z,.flush
    ld hl,(remaining)
    ld a,(spilled)
    or h
    or l
    jr nz,.flush
    ld hl,(cursor)
    ld (next_free),hl
    or 1
    ret
.flush:
    ld hl,(limit)
    ld (next_free),hl
.write:
    ld hl,(queued)
    ld de,target+1
    ld bc,11
    ldir
    ld de,attrs
    ld bc,5
    ldir
    ld (queued),hl
    ld de,(current)
    or a
    sbc hl,de
    ret z                          ; last file may still have unread records
    call create_output
    jr nz,.write
    ld hl,(buffered)
    call write_span
    call close_output
    call commit
    jr .write
.single:
    xor a
    ret

; In: target, flags.
; Out: Z if created, NZ if replacement declined.
; Clobbers: AF, BC, DE, HL, IX
create_output:
    xor a
    ld (old_ro),a
    ld (exists),a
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
    xor a
    ret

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
; Out: input FCB open, remaining = F35 record count.
; Clobbers: AF, BC, DE, HL, IX
open_source:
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
    ld a,(input+35)
    or a
    jp nz,read_error               ; record counts on our drives fit in 16 bits
    ld hl,(input+33)
    ld (remaining),hl
    ret

; In: limit = end of wildcard names, (0006) = BDOS or lowest RSX.
; Out: bulk base and capacity in records. Leave 128 bytes below the
; first reserved page for the return address, calls and interrupts.
; Clobbers: AF, BC, DE, HL
plan_buffer:
    ld hl,sector
    ld (verify_dma),hl
    ld hl,(next_free)
    ld de,127
    add hl,de
    ld a,l
    and 80h
    ld l,a
    ld (base),hl
    ex de,hl
    ld a,(7)                       ; first page of the RSX chain or common
    ld h,a
    ld l,0
    or a
    sbc hl,de
    ; Shift the byte count right seven places via a nine-bit left shift.
    ld a,l
    add a,a
    ld l,h
    ld h,0
    adc hl,hl
    dec hl
    ld (capacity),hl
    xor a
    ld (borrow),a
    ld de,(remaining)
    sbc hl,de
    ret nc                         ; no need to inspect C: for a small file
    call ram_available
    jr nz,.tpa_only
    ld a,1
    ld (borrow),a
    ret
.tpa_only:
    ; With no bank moves or readback the sector scratch can hold four
    ; more records, unless the wildcard list follows it.
    ld a,(flags)
    and OPT_V
    ret nz
    ld a,(sources+WILDCARD)
    or a
    ret nz
    ld hl,sector
    ld (base),hl
    ld hl,(capacity)
    ld de,4
    add hl,de
    ld (capacity),hl
    ret

; In: remaining = unread records.
; Out: buffered in TPA, spilled in bank 7.
; Clobbers: AF, BC, DE, HL, IX
fill_buffer:
    ld a,(sources+USER_NO)
    call set_user
    ld hl,(remaining)
    ld de,(capacity)
    xor a
    sbc hl,de
    jr nc,.full
    add hl,de
    ex de,hl
    ld hl,0
.full:
    ld (remaining),hl
    ld (buffered),de
    ld (span),de
    ld hl,(base)
    ld (cursor),hl
.read:
    ld a,128
    call take_records
    jr z,.tail
    ld de,(cursor)
    call read_batch
    call advance
    jr .read
.tail:
    xor a
    ld (spilled),a
    ld hl,(remaining)
    ld a,h
    or l
    ret z
    ld a,(borrow)
    or a
    ret z

    ; Keep the directory (4000-43FF) and the last record containing
    ; the RAMDISK.FID signature intact, even if the copy is interrupted.
    ld hl,(remaining)
    ld (span),hl
    ld a,RAM_RECORDS
    call take_records
    ld (spilled),a
    ld hl,(span)
    ld (remaining),hl
    ld l,a
    ld h,0
    ld (span),hl
    ld hl,RAM_START
    ld (cursor),hl
.spill:
    ld a,4
    call take_records
    ret z
    ld de,sector
    call read_batch
    ld a,(chunk)
    call byte_count
    ld hl,(cursor)
    ld de,sector
    ld a,1                         ; TPA to system
    call bank_move
    call advance
    jr .spill

; In: DE buffer, A records, source user selected.
; Out: entire request read. F35 included any holes, so a short read fails.
; Clobbers: AF, BC, DE, HL, IX
read_batch:
    call batch
    ld de,input
    ld c,20
    call BDOS
    or a
    jp nz,read_error
    ret

; In: buffered and spilled.
; Out: output extended by one complete batch.
; Clobbers: AF, BC, DE, HL, IX
drain_buffer:
    ld hl,(buffered)
    call write_span
    ld a,(spilled)
    or a
    ret z
    call byte_count
    ; Earlier wildcard files can leave less than 15K at the end of the
    ; TPA. The entire data area is free once those files have drained.
    ld hl,AFTER_NAMES
    ld (base),hl
    ld de,RAM_START
    xor a                           ; system to TPA, reusing drained space
    call bank_move
    ld a,(spilled)
    ld l,a
    ld h,0
    ; fall through

; In: HL records at base.
; Out: written in extent-bounded requests so
; [V] can rewind CR within the current allocation map.
; Clobbers: AF, BC, DE, HL, IX
write_span:
    ld (span),hl
    ld hl,(base)
    ld (cursor),hl
.loop:
    ld a,(output+32)
    and 127
    ld b,a
    ld a,128
    sub b
    call take_records
    ret z
    call write_batch
    call advance
    jr .loop

; In: A maximum, span available.
; Out: A = chunk, Z if empty, span reduced.
; Clobbers: BC, DE, HL, F
take_records:
    ld hl,(span)
    ld e,a
    ld d,0
    or a
    sbc hl,de
    jr nc,.done
    add hl,de
    ld a,l
    ld hl,0
.done:
    ld (span),hl
    ld (chunk),a
    or a
    ret

; In: chunk in records.
; Out: cursor advanced by chunk bytes.
; Clobbers: AF, BC, HL
advance:
    ld a,(chunk)
    call byte_count
    ld hl,(cursor)
    add hl,bc
    ld (cursor),hl
    ret

; In: validated file endpoints, source larger than the TPA buffer.
; Out: Z only for an empty C:.
; F46 both selects the FID (retiring the loader directory) and checks
; free blocks. Check all directory slots for zero-length files too.
; Clobbers: AF, BC, DE, HL
ram_available:
    call swapping
    ret nz
    ld de,dir_dma
    call dma
    ld e,2
    ld c,46
    call BDOS
    or a
    ret nz
    ld hl,(dir_dma)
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

; In: parsed file endpoints.
; Out: Z for a copy between the two logical floppies on one drive.
; Clobbers: AF, B
swapping:
    ld a,(SWAP_DRIVE)
    or a
    jr z,.busy                     ; no swaps to save on a two-drive system
    ld a,(sources)
    cp 3
    jr nc,.busy
    ld b,a
    ld a,(dest)
    cp 3
    jr nc,.busy
    cp b
    jr z,.busy
    xor a
    ret
.busy:
    ld a,1
    or a
    ret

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

; In: IX source.
; Out: stream appended.
; Clobbers: AF, BC, DE, HL, IX
copy_source:
    ld a,(ix+DEVICE_NO)
    or a
    jp nz,keyboard
    push ix
    call open_source
    pop ix
    ; Character processing and joins use ^Z unless [O] was specified.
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
    ; Fast path for aligned binary joins.
    ld a,(received)
    cp RECORDS
    jr nz,.chars                   ; keep partial batches until final flush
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
; Out: empty stream buffer.
; Clobbers: AF, BC, DE, HL, IX
flush:
    ld hl,(write_ptr)
    ld de,outbuf
    or a
    sbc hl,de
    ret z
    add hl,hl
    ld (cursor),de
    ld a,h
    ld hl,checkbuf
    ld (verify_dma),hl
    call write_batch
    ld hl,outbuf
    ld (write_ptr),hl
    ret

; In: A records from cursor, within one output extent.
; Out: records written and optionally verified from physical media.
; Clobbers: AF, BC, DE, HL, IX
write_batch:
    ld (written),a
    call dest_user
    ld a,(written)
    ld de,(cursor)
    call batch
    ld de,output
    ld c,21
    call BDOS
    or a
    jp nz,write_error
    ld a,(flags)
    bit 0,a                        ; [V] rewind and check one sector at a time
    ret z
    call close_output
    ld c,48
    call BDOS
    or a
    jp nz,write_error
    ld a,(written)
    ld b,a
    ld a,(output+32)
    sub b
    jp c,verify_error
    ld (output+32),a
    ld hl,(cursor)
.verify:
    push hl
    ld a,(written)
    cp 5
    jr c,.short
    ld a,4
.short:
    push af
    ld de,(verify_dma)
    call batch
    ld de,output
    ld c,20
    call BDOS
    or a
    jp nz,verify_error
    pop af
    call byte_count
    pop hl
    ld de,(verify_dma)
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
    ld a,(written)
    sub 4
    ret c                          ; short final sector
    ld (written),a
    jr nz,.verify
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
pending:     db 0
text_end:    db 0
remaining:   dw 0
received:    db 0
written:     db 0
queued:      dw 0
next_free:   dw 0
attrs:       db 0                  ; contiguous five-byte wildcard descriptor
base:        dw 0
buffered:    dw 0
capacity:    dw 0
borrow:      db 0
spilled:     db 0
span:        dw 0
chunk:       db 0
cursor:      dw 0
verify_dma:  dw 0
xmove_pb:    db 29,0,0,0,0,0,0,0
move_pb:     db 25,0
move_len:    dw 0
move_src:    dw 0
move_dst:    dw 0
    assert $ <= input
