# AGENT instructions

This file provides guidance to OpenCode, Claude Code and other AI agents when working with code in this repository.

## Project

Clean-room CP/M 3.1 for the ZX Spectrum +3. All code is original Z80 assembly. The BIOS, BDOS, CCP, drivers and tools are written from scratch, and none of Locomotive's CP/M Plus is included or linked against. Third-party CP/M software that is merely *tested* against this system lives in the git-ignored `references/` tree and is never redistributed.

## Build

```bash
build.cmd                    # Build all four images
build.cmd --add FILE ...     # Build with extra CP/M files on every +3 image
```

Three +3 images are produced from the same system files, plus a data image:

- `build/cpm3.dsk` — **distribution** (180K single-sided): system, the
  alternative 32-column font `SERIF32.CH8`, the
  utilities we build
  (`PIP`, `SUBMIT`, `SCREEN`, `SET24X80`, `SETDEF`, `DATE`, `SHOWXDPB`, `DUMP`,
  `FORMAT`, `DISKCOPY`, `DIR`, `ERASE`, `DEVICE`, `EDIT`, `STAT`, `SYSGEN`,
  `CRC`, `UNDELETE`, `SETKEYS`) and the local `references/binaries/`
  utilities (BBC BASIC, ED, SET, SHOW, TYPE, ...).  No test programs.
- `build/cpm3-dist720.dsk` — the same CP/M files on a **720K** PCW DS/DD
  disc, booted by the `-DDS720` boot sector and loader.  Nothing extra yet;
  it exists for the ~570K free it leaves a larger tool set.  No test
  programs and no `PMAUTOAE.COM`.
- `build/cpm3-test.dsk` — the distribution files **plus** the `*TEST.COM`
  programs, their fixtures and (when fetched) `PMAUTOAE.COM`, on the same
  720K layout; the smoke and the other on-disk test runners boot this one.

A 720K disc is not readable by an unmodified +3, so `cpm3.dsk` stays the
image for real hardware.

`build/cpm3_720.dsk` is a PCW 720K data image for the 16-bit block tests.

Requires: `sjasmplus` (Z80 assembler at C:\Apps\sjasmplus.exe), `python3`.

Build chain: ZPA preprocessing → CCP → BIOS (BDOS, drivers, font loader) → loader → boot sector → DSK images. The BIOS head is stored as `CPM3.SYS` and the bank-5 screen code, GENCOM helper and common stub as `CPM3C.SYS` on the CP/M filesystem, loaded by a small stage-2 loader in track 0. The CCP is a separate file, `CCP.COM`, staged by the stage-2 loader during cold boot (see Boot Chain).

`CPM3.SYS` must fit the 16K `C000-FFFF` window, the common stub the
`F600-FDFF` window and the bank-5 screen code `62C0-7FFF` (with the helper and stub
behind it, `CPM3C.SYS` must fit the loader's 7K bank-5 staging budget).
The runtime floppy data sector occupies `FE00-FFFF` in bank 3. The
build prints the budgets, and `tools/build_memory_map.py` writes
`build/memory.map` (from `build/bios.lst`) listing every region.  Before
adding a large feature, read `docs/boot.md` § *Image headroom and the growth
plan*.

`references/binaries/` is optional third-party software added to all three +3
images (that is how BBC BASIC gets onto the distribution disks).  Excluded:
`PIP.COM`, `SUBMIT.COM` and `RENAME.COM` (we build PIP and SUBMIT and the CCP has a built-in
REN), `NULU11.COM` (an LBR library manager), `PROFILE.SUB` (Amstrad's
start-up script: it works, but auto-running it copies ~10K into the 16K C:
RAM disk at every cold boot), and `SETKEYS.COM`/`RESET.KEY` (Locomotive code,
which a clean-room system must not ship; the DRI harness copies both into its
own scratch image instead).  The smoke runner adds `RENAME.COM` to a scratch
copy so a real third-party F23 caller is still covered, and on a 180K image
drops the big optional utilities it never runs (`BBCBASIC.COM`, `NULU11.COM`)
to leave room for DISKTEST's 17K file.

### ZPA Preprocessing

Source files use the `.zpa` extension (`src/bios/*.zpa`, `src/bdos/*.zpa`,
`src/ccp/*.zpa`, `src/util/*.zpa`). `tools/zpa.py` expands them into
`build/zpa/*.asm` and the assembler only ever sees that output. **Always edit
the `.zpa` files** — `build/zpa/` is generated and not checked in.

ZPA adds pinned-register annotations and call-site checking on top of plain
Z80:

```asm
; @proc read_user_byte
; @param %addr:u16  de           ; address in the TPA, pinned to DE
; @out   a                       ; byte read
; @clobbers bc
; @end
read_user_byte:
    ...
    ld a, (%addr)                  ; %addr is substituted with DE
```

- Declarations go in a structured comment block immediately before the label.
  Types are `u8`/`i8`/`flag` (8-bit) and `u16`/`i16` (16-bit).
- `%name` anywhere in an operand is replaced by the pinned register.
- `call proc(%a, %b)` expands to the argument moves plus `call`;
  `call proc(%a) -> %out` captures an output. Both forms are type-checked
  against the callee's `@param` list and cross-checked across all files.
- `call proc(%a) preserving %var, ...` emits push/pop for every pinned
  register the callee clobbers, and warns if an active `%var` is clobbered
  without being preserved.
- `@extern` declares a routine whose body is raw assembly in another file.
- `; zpa: ignore` on a call line suppresses clobber warnings for that call.

The generated `build/bios.lst` is the authoritative symbol map: the memory-map
checker, layout checker (`check_layout.py`), CCP size check and the smoke
runner all read labels and `equ` values from it.

### Linting

`tools/z80lint.py` is a parser-based linter (instruction table plus
control-flow analysis, not regex). The build runs it with
`--gate-annotations`, so any finding fails the build; run it directly while
editing:

```bash
python3 tools/z80lint.py                  # all checks
python3 tools/z80lint.py --suggest-anno   # print computed effects as paste-ready lines
```

Checks:

1. **Stack balance** — every `RET` must be reached with net push/pop depth 0
   along every path (CFG with a fixed-point solver). `ld sp, …` is a stack
   rebase; `inc sp`/`dec sp`/`jp (hl/ix/iy)` need `; lint-exempt: stack`.
   Labels named in a `dw` table inside the routine are entry points at
   depth 0 too, so handlers reached only through a jump table (the XBIOS
   dispatcher) are still checked.
2. **Register clobber after CALL** — reading a register a preceding call
   clobbered without restoring it.
3. **Dead stores** — writes between `push` and `pop` that the pop discards.
4. **Clobber annotations** — the declared `Clobbers:`/`Out:` set must cover
   what the routine (including its callees, by actual effect) leaves changed,
   and every `Out:` register must really be produced. `; lint: ignore` on the
   `Clobbers:` line skips a routine; the transient tools use it heavily.
5. **DI/EI balance** — every `RET` leaves the interrupt-enable flag as it
   found it; primitives that deliberately change it carry
   `; lint-exempt: ie`.
6. **1FFD write discipline** — port `1FFD` may only be written through
   `write_1ffd` (which maintains the `last_1ffd` shadow the ISR motor timer
   needs); pre-shadow/ISR contexts carry `; lint-exempt: 1ffd`.
7. **Duplicate labels** — a non-local label defined twice in the same binary
   makes call resolution ambiguous.
8. **Tail calls** — `call X` followed directly by an unlabelled `ret` must be
   `jp X` (a byte and 17 T-states shorter).  The two differ only when `X`
   reads or drops its own return address, or pages out the memory holding
   the `ret`; mark such a call (or its `ret`, since ZPA drops comments on
   `call proc(args)` lines) `; keep call`.

`jp` that could be `jr` is checked after assembly by `tools/jp2jr.py`
(it needs real addresses), and also fails the build.

The bank-5 paging rules (see `src/bios/screen5.zpa`) are checked the same
way by `tools/check_bank5.py`, which also fails the build.

Every routine documents In/Out/Clobbers (see Conventions). In `.zpa` sources
the machine-readable form is the `@param`/`@out`/`@clobbers` block, which ZPA
carries into the generated assembly for the linter to verify.

**Never commit broken code.** Test in the emulator first.

## Testing

The zx84 MCP emulator (default `F:\src\zx\zx84`, else `--zx84` or `ZX84_DIR`)
provides debugging tools. Key workflow:
- `model zx128kplus3` (that is the name the tools pass) → `load build/cpm3-test.dsk`
  → `disk_boot` → `run 1000`
  (use `build/cpm3.dsk` for the distribution image; it has no test programs)
- Snapshots are supported: `save build/prompt.szx` and later `load build/prompt.szx`
  to resume from a known-good prompt state without rebooting the DSK.
- Read screen via `char_buffer` in bank 6 (its `equ` value in `build/bios.lst`;
  currently `0xA000`)
- `fdc_log` shows all FDC operations (retries = bug)
- `registers`, `memory`, `disassemble` for debugging
- `type "text"` + `key enter` to send commands (`.` requires sym+m fix in emulator)

`tools/zx84_smoke.py` is the automated version of all of this; prefer running
it over driving the emulator by hand.  OCR does not work with our custom 5px
font, so read the screen through `char_buffer`.

## Architecture

### Boot Chain
1. Boot sector (512B at FE00h) → loads loader from track 0
2. Loader (~1.2K) → stages fonts + `CCP.COM` + FID in bank 6 and `CPM3C.SYS` in bank 5 at 62C0h, then loads CPM3.SYS to C000h
3. Init code at C000h → copies system to bank 4, common stub from behind the bank-5 screen code to F600h (the screen code stays where the loader put it)
4. Cold boot in bank 4 → init screen/kbd/FDC, validate the staged FID
5. `warm_boot` → copy the staged CCP (bank 6, B000h) to 0100h and GENCOM helper (bank 5) to 1800h
6. start_tpa (common) → switch to TPA mode, set page zero, JP 0100h

The CCP calls the helper before its first BDOS request to prune removable
RSXs and publish the live chain. The helper reads GENCOM headers, installs
banked attachments below the LOADER page at F500h and sets SP to the
first reserved page (F600h with no chain). The final stub at 0008h reads
the host over the CCP. Keep it below the IM 1 vector at 0038h.
`ccp_run_prog` publishes the chain, pushes 0000h and jumps to 0100h.

The CCP is **not** part of CPM3.SYS: `CCP.COM` (the MiniCCP PRL) is read from
the boot disk into bank 6 at B000h by the stage-2 loader and copied to
0100h on every warm boot, so a normal exit never touches the disk. A cold
boot without `CCP.COM` prints a diagnostic and halts.  The common stub is
also split out (as `CPM3C.SYS`, behind the bank-5 screen code) so `CPM3.SYS`
can use the whole bank-3 window; a missing `CPM3C.SYS` stops the boot at the
loader.

### Memory Layout (Banked)
**TPA mode (mode 0: banks 0,1,2,3)**:
- **0000-00FF**: Page zero — JP warm_boot_stub, JP bdos_vector or first RSX, JP isr_handler
- **0100-F5FF**: TPA (~61K maximum, reduced by active RSXs)
- **F600-FDFF**: Common memory stub (bank 3, always visible)
- **FE00-FFFF**: Floppy data sector (bank 3)

**System mode (mode 3: banks 4,7,6,3)**:
- **0000-3FFF**: Bank 4 — BIOS, BDOS, screen/kbd/FDC drivers
- **4000-7FFF**: Bank 7 — C: RAM disk (16K, owned by `RAMDISK.FID`)
- **8000-BFFF**: Bank 6 — fonts, buffers, loader hand-off and the staged CCP
  (see the table below)
- **F600-FDFF**: Common memory stub (bank 3, always visible)
- **FE00-FFFF**: Floppy data sector (bank 3)

Bank 6 is mapped for the whole system lifetime, so everything in it has a
fixed address.  These are `equ` constants in the sources; nothing checks the
table for overlap, so a new buffer must be placed by hand and every user of a
moved address updated.

| Address | Contents |
|---|---|
| `8000` | `FONT51.BIN` (8px, 32/51-column) |
| `8800` | `FONT32.BIN` |
| `9000` | `RAMDISK.FID` when loaded |
| `9400` | `FONT64.BIN` (4px) |
| `9C00` | FDC login probes and raw transfers |
| `9E00` | FDC directory sector, shared with `DD_CHECK_SECTOR` and F10 |
| `A000-A5FF` | runtime screen and scroll buffers (`char_buffer` is `A000`) |
| `A600-A6FF` | BIOS/BDOS scratch |
| `A700` | screen row-address table |
| `A730-A73F` | screen cursor/ESC and viewport scratch |
| `A740-A82C` | CSV and ALV |
| `A82D-A83C` | more BIOS/BDOS scratch |
| `A890-A8BF` | loader-staged screen row table |
| `A8C0` | status-line flag |
| `A8C1-A8DF` | 24x80 state |
| `A900-A99F` | `KM_SET_KEY` translation table |
| `A9A0-AD7F` | `KM_SET_EXPAND` slots |
| `AD80-ADA3` | FCB shadow (`fcb_buf`) |
| `ADA4-AFA3` | submit-file input buffer |
| `B000-BEFF` | staged `CCP.COM` (must end below `BF00`) |
| `BF00-BFFF` | `F10_HIST`, the previous command line (^W recall) |

**Screen access (mode 2: banks 4,5,6,3)**:
- **4000-7FFF**: Bank 5 — Screen RAM (paged in temporarily by `_page_in`/`_page_out`)
- **5B00-62BF**: Bank 5 — 80x24 logical screen for 24x80 mode (`LG_BUF`), outside the bitmap/attributes
- **62C0-7FFF**: Bank 5 — screen code that only runs paged in (`src/bios/screen5.zpa`, staged in place by the loader); the immutable GENCOM helper and boot copy of the common stub follow it

### Banking (port 1FFD)
- Mode 0 (`BANK0_1FFD=0x01`): banks 0,1,2,3 — TPA execution
- Mode 3 (`BANK1_1FFD=0x07`): banks 4,7,6,3 — system execution
- Mode 2 (`PAGING_SCREEN=0x05`): banks 4,5,6,3 — screen access (temporary)
- `MOTOR_BIT=0x08`: OR into 1FFD value for disk motor

### Common Memory Stub (F600-FDFF)
The common stub bridges TPA and system banks:
- `bios_visible` — the BIOS jump table, pinned on a page boundary at `F700h`
  (WordStar 4.0 builds entry addresses with `LD L,3*n`); the SCB is at `F600h`
- DPHs `xdph_a`/`xdph_b`/`xdph_c` — 25-byte CP/M 3 layout (DPB at +12),
  each behind a 10-byte Amstrad XDPH prefix
- `bdos_stub` — saves user SP, switches to system, calls bdos_entry, switches back
- `warm_boot_stub` — switches to system, jumps to warm_boot
- `isr_handler` — IM 1 interrupt handler (tick counter)
- `start_tpa` — sets up page zero, switches to TPA, starts CCP
- `bank_sel` — BIOS function 27 (must be in common since it switches banks)
- Inter-bank copy routines: `copy_record_to_tpa`, `copy_record_from_tpa`
- User memory helpers: `read_user_byte`, `write_user_byte`, `copy_from_user`, `copy_to_user`
- FCB shadowing: `setup_fcb`, `writeback_fcb` (the buffer itself, `fcb_buf`, is
  in bank 6 at `AD80h`)
- Buffers: `dirbuf` (128B), `xfer_staging` (128B shared with `f40_zero`), `bdos_stack` (128B)

### BDOS Banking Model
The BDOS runs in system mode (bank 4) and reaches user memory (FCBs, strings,
buffers) through common-memory helpers, which page the TPA in for the access:
- **FCB access**: `setup_fcb` copies the 36-byte FCB from TPA to `fcb_buf`
  (bank 6).  BDOS works with `fcb_buf` via IX. `writeback_fcb` copies bytes
  0-32 back on success; the random-record bytes are written by F35/F36.
- **String/buffer access**: `read_user_byte`/`write_user_byte` switch banks per byte.
- **Interrupts**: `bdos_stub` enters with interrupts off, then enables them once
  the stack and bank are stable, so the BDOS body runs with interrupts on.  The
  per-access `tpa_in`/`tpa_out` (used by `read_user_byte`, `write_user_byte`,
  `copy_xfer` and `deliver_fdc_data`) turn them off while the TPA is paged in,
  so a tick never vectors
  through a program's `0038h` mid-BDOS (ZSID/SID/DDT keep their RST 7
  breakpoint handler there).
- **DMA transfers**: `deliver_fdc_data` copies 128 or 512 bytes from the
  common floppy data sector directly to the TPA. Directory reads from bank 6
  use the staging buffer for a banked DMA. F20 retains the shadow FCB for
  the records in each extent of the request.
- **Directory→DMA**: `copy_to_user` for search result delivery.

### Key Ports
- `0xFE`: ULA (border + keyboard matrix)
- `0x1FFD`: +3 paging + motor
- `0x2FFD`: FDC status (read)
- `0x3FFD`: FDC data (read/write)

## Source Structure

- `src/boot/bootsect.asm` — Boot sector (checksum must be 3 mod 256)
- `src/boot/loader.asm` — Stage 2: stages fonts/CCP/FID in bank 6 and `CPM3C.SYS` in bank 5, then loads the `CPM3.SYS` head
- `src/bios/bios.zpa` — Init + BIOS (PHASE 0000 for bank 4) + bank-5 screen code (PHASE 62C0) + GENCOM helper + common stub (PHASE F600)
- `src/bios/common.zpa` — Common memory stub: BDOS dispatch, bank switching, inter-bank copy
- `src/bios/screen.zpa` — 32/51/64-column text display (8px, 5px and 4px fonts)
- `src/bios/screen5.zpa` — the screen routines that only run with the screen
  paged in (glyph rendering, scrolling, the 24x80 page flip, LG_BUF edits),
  assembled for and run from bank 5 at `62C0`.  Bank-4 code enters them
  through `call _page_in / jp X_b5` stubs or while already paged in; they
  leave with a final `jp _page_out` and never call anything that switches
  banks (`tools/check_bank5.py` fails the build otherwise)
- `src/bios/keyboard.zpa` — 8×5 matrix scan, ASCII mapping, debounce/repeat
- On a single-drive +3, BIOS `sel_disk` prompts for A: or B: in unit 0.
  `disk_drive` stays logical for BDOS, caches and geometry. Only `fdc_unit`
  maps the physical head and controller commands. Raw XBIOS calls always
  take physical units. `swap_disc_b5` saves row 23 over the spent bank-5
  staging copy of the common stub. The CCP uses SCB offset 0Eh to avoid
  requesting a swap just to check for `$$$.SUB`.
- `src/bios/fdc765.zpa` — uPD765A driver with sector deblocking (512→128 byte);
  login detects the format from the sector-ID group and, for the 1-9 group,
  rebuilds the XDPB from the boot sector's 10-byte AMSDOS spec (so 10-sector
  42-track layouts work)
- `src/fid/ramdisk.asm` — `RAMDISK.FID`, the 16K C: RAM disk driver.
  The RAM7 descriptor at header offset 51 advertises the data range
  available for copying when the disc is empty.
- `src/bios/fontcopy.zpa` — bank-5 compatibility for PSF2AMS and SETFONT.
  `SCR_RUN_ROUTINE` redirects their recognised font transfers to the two
  bank-6 slots. The Locomotive destination at 3000h overlaps our BDOS.
- `src/bios/font51.bin` — 256×8 byte font (incbin, not generated asm)
- `src/bios/font32.bin` — 8-pixel font for 32-column mode (incbin)
- `src/bios/font64.bin` — 4-pixel font for 64-column mode, generated from `src/bios/font64.ch8` (all 256 glyphs) by `tools/mkfont64.py`, which writes each row into both nibbles (`0xA0` -> `0xAA`) so the renderer merges a glyph into either half of a screen byte with one mask and no shift
- `src/bdos/bdos.zpa` — Z80-native BDOS (console + file I/O), including the
  directory/FCB helpers at its end (`find_free_block`, `read_dir_entry`,
  `write_dir_entry`, `dir_sector_to_bios`, `search_next_entry`, `match_fcb`,
  `bf_f15`-`bf_f18`, `close_dir_update`); they live in bank 4 to leave the
  common stub room; see `docs/boot.md`
- `src/ccp/rsx.zpa` — GENCOM loader and warm-start chain repair, built as
  `rsx.bin` and embedded between screen code and common stub. Uses
  1800-21FF in the TPA until the final record loop takes over.
- `src/tools/tpa.inc` — entry check for utilities with fixed buffers.
  Set WORK_END to the exclusive upper bound before including it.
- `src/ccp/miniccp.zpa` — CCP with the CP/M 3 built-ins DIR, DIRSYS, ERASE, RENAME, TYPE and USER (and their short forms DIRS, ERA, REN, TYP, USE) plus HELP, `cmd1!cmd2` chaining (the rest of the line is kept by private BDOS F125) and `.COM` loading; built as `CCP.COM`.  Its work buffers are `equ` addresses above the image, so they do not count against the 4K staging window.  On a cold start it submits `PROFILE.SUB` from the default drive — the SCB byte at `0x0A` (`scb_coldboot`) marks a cold boot and the CCP clears it, so a warm boot does not run the profile again.  Lines of a submit file that begin with `<` are queued for the running program (BDOS F124, a private CCP helper) and served by `con_in`/`con_status` as console input
  For a confirmed replacement, REN checks both files for read-only
  extents and keeps the destination under a free `RENBAK0?.TMP` name
  until F23 succeeds. On failure it attempts to restore the original name.
- `src/tools/pip.asm` — `PIP.COM`, file copies, joins, CON: and LST: transfers
  and interactive input. F152 parses operands, F17/F18 collect wildcard names
  before file I/O, and F44 transfers up to 128 records per call. On a
  single drive, PIP packs ordinary wildcard files into the TPA and can
  borrow 119 records in bank 7 after checking the RAM7 descriptor, free
  space and all C: directory slots. F48 drops cached sectors before
  verification. Replacements use fresh PIPTMP0?.TMP and PIPBAK0?.TMP names.
  `python3 tools/zx84_pip_test.py` checks live sectors on scratch images.
  `tools/zx84_pip.py` separately tests a local DRI binary on a scratch image.
- `src/tools/dir.asm` — `DIR.COM`, the option form of DIR that the CCP's
  built-in hands over (`FULL`, `SIZE`, `ATT`, `DIR`/`SYS`/`RO`/`RW`,
  `DRIVE=`, `USER=`, `EXCLUDE`, `NOSORT`, `LENGTH=`, `MESSAGE`, `NOPAGE`/`FF`,
  `DATE`).  Reads each drive's whole directory in one pass (`?` in the FCB's
  drive byte matches every user, so no user number is switched), applies the
  filespecs, user list and filters itself, merges extents by name and user,
  sorts through a pointer table and prints
- `src/tools/erase.asm` — `ERASE.COM`: `[CONFIRM]` for ERA/ERASE (collects
  every match first, because a delete disturbs the search state)
- `src/tools/device.asm` — `DEVICE.COM`: reads the BIOS character device table
  (BIOS fn 20 through F50) and assigns logical devices by writing the SCB
  redirection vectors (F49); the BIOS honours `LSTVEC`/`AUXOVEC` only
- `src/tools/edit.asm` — `EDIT.COM`, the full-screen text editor.  23 text
  rows plus an inverted status row, width-aware for 32/51/64/80 columns.
  EXTEND (Caps+Symbol) chords: O open, S save, N new, Q quit, F find,
  R replace, V whitespace, W word wrap, I insert/overwrite, Z undo,
  D delete, L redraw, H help; holding EXTEND alone for ~1 s opens the
  framed help panel.  Raw key tokens come from XBIOS `KM_KT_GET`
  (0x00DA), so EXTEND+letter and the physical cursor keys
  (Caps+5/6/7/8) stay distinct.  Text lives in a gap buffer at
  `3000-F000`.  F35 checks the 48 KiB limit before replacing the current
  document. F33 checks for a separate final `^Z` record at the limit.
  A final `^Z` is preserved on save. EDIT transfers up to 16 records per
  F20 or F21 through `2800-2FFF` and resets F44 after each transfer.
- `src/tools/screen.asm` — `SCREEN.COM`, the screen-width utility (BIOS fn 32).
  `SCREEN n file` stages CH8 or PSF1/PSF2 data in the TPA. It selects one
  half of a 512-glyph +3 pair, folds 16 rows to eight and uses XMOVE/MOVE to
  replace codes 32–127 or all 256 glyphs in the selected bank-6 font.
  For 64 columns it detects the source nibble and copies it into both halves
  of every row.
- `src/tools/set24x80.asm` — `SET24X80.COM`, enter/leave the virtual 80x24 screen
- `src/util/date.zpa` — `DATE.COM`, CP/M 3.1 date and time utility
  with four-digit year display. `DATE S` accepts two-digit years (1978–2077)
  and `HH:MM` or `HH:MM:SS`. Input and display use the same Gregorian
  calendar routines and `scb_datefmt` field order (default day first).
- `src/tools/dump.asm` — `DUMP.COM`, hex/ASCII file viewer; bytes-per-line
  adapts to the console width (6 at 32 columns up to 16 in 24x80)
- `src/tools/setdef.asm` — `SETDEF.COM`, configure system defaults:
  `[ORDER=(COM,SUB)]` search order, default drive/user and search path
- `src/tools/showxdpb.asm` — `SHOWXDPB.COM`, display each drive's XDPB with
  interpreted values
- `src/tools/submit.asm` — `SUBMIT.COM`, writes the CP/M 2.2 `$$$.SUB` queue
  the CCP drains (not DRI's `SYSINnn.$$$`); `$1`-`$9` substitution, no nesting
- `src/tools/setkeys.asm` — `SETKEYS.COM`, apply a +3 key-definition file
  through XBIOS `KM_SET_KEY`/`KM_SET_EXPAND` (replaces Amstrad's Locomotive
  build, which is never shipped)
- `src/tools/sysgen.asm` — `SYSGEN.COM`: reads the system from A: (track 0
  via `DD_READ_SECTOR` and the three system files via the BDOS) into memory,
  checks the target's geometry with `DD_LOGIN`, then writes the boot track
  (`DD_WRITE`) and the files, reading every file back to verify it; the
  buffers live in the TPA so the target may be the same drive
- `src/tools/stat.asm` — `STAT.COM`: per-drive free space (F46) and capacity
  (F31/DPB), file sizes and attributes from directory searches (F17/F18),
  and `$R/O`/`$R/W`/`$SYS` attribute changes (F30)
- `src/tools/undelete.asm` — `UNDELETE.COM`, recovering a file the BDOS
  deleted. CP/M's delete writes `0E5h` over the first byte of each directory
  entry, so the name, extents and block pointers survive but F17/F18 skip
  them; the tool reads the directory sectors with `DD_LOGIN` /
  `DD_READ_SECTOR` and refuses recovery if the target user area already
  contains the name or a live entry owns any of the file's blocks.
  It restores the byte, writes back with `DD_WRITE` and verifies with
  `DD_CHECK_SECTOR`, then calls F13 to drop the BDOS's cached directory
  sector.  8-bit block layouts only (a 720K disc is refused), A:/B: only
- `src/tools/crc.asm` — `CRC.COM`, per-file CRC-32. The standard reflected
  CRC (poly `EDB88320h`, init/final `FFFFFFFF`), byte-table driven, so the
  value matches `zlib.crc32` and friends on a host. F17/F18 collect the
  matching names first and the files are hashed afterwards: F15/F20 reset the
  BDOS's cached drive and directory state, so a search paused for file I/O
  does not resume correctly. The value covers `RC * 128` bytes, the records
  CP/M actually holds
- `src/tools/diskcopy.asm` — `DISKCOPY.COM`, raw sector copy between A:/B:
  (including the same drive twice): `DD_LOGIN` detects the source layout,
  `DD_READ_ID` captures each source track's ID order, then `DD_FORMAT` plus
  `DD_READ_SECTOR`/`DD_WRITE` copy track by track (formatting each target
  track just before its data, so the target needs no pre-format and the
  interleave/skew are preserved) and `DD_CHECK_SECTOR` reads every written
  track back. On one drive each pass admits whole tracks. A sector of
  512 identical bytes takes one fill byte in the sector table. Rebuild
  it for both write and verify. The idle `FE00h` sector is scratch only
  during raw I/O. An empty C: supplies 29 sectors. Outside 24x80 the
  bottom 16 bitmap rows hold eight more with ink equal to paper and
  the clock suspended. Clear pixels before restoring colours and clock
  on success and error. Without fills or RSXs a standard pass holds
  17 tracks with C: empty or 14 otherwise (16 or 13 in 24x80).
  The display labels the media separately from the physical units. Row 1
  shows the source layout, row 3 shows cylinder, side (DS only), operation
  and overall progress, and row 5 prompts for disk changes. Update progress
  after each sector and each track format. Show the one-based sector number
  only on a read, write or verification failure during a sector transfer.
- `src/tools/ram7.inc` checks the RAM7 descriptor, free blocks and every
  directory slot for PIP and DISKCOPY and provides their XMOVE/MOVE helper.
- `src/tools/format.asm` — `FORMAT.COM`, the disc formatter (XBIOS `DD_L_XDPB`,
  `DD_FORMAT`, `DD_CHECK_SECTOR`, `DD_WRITE`): `FORMAT A:`/`FORMAT B:`;
  180K SS/40, 720K DS/80, CPC System, CPC Data, HiForm 203 (42T/10),
  SuperMat 192 (40T/10) and CPC IBM (8 sector).
  One track is formatted then verified, a live progress line shows
  percentage/track/side/phase, the CHRN table is built with interleave and
  skew, and the AMSDOS disc spec is written into the boot sector of the
  layouts that reserve one
- `tools/mkdsk.py` — DSK image builder (`--format 180k` or `720k`); the
  720K layout uses 2K blocks, 128 directory entries and 16-bit block
  numbers, and the build writes it as `build/cpm3_720.dsk`
- `tools/zpa.py` — ZPA preprocessor (see **ZPA Preprocessing**)
- `tools/patchsum.py` — Boot sector checksum patcher (sum=3)
- `tools/build_memory_map.py` — Emits `build/memory.map` from `build/bios.lst`
- `tools/check_layout.py` — Verifies the init copy source, the head/common
  budgets and the bank-5 staging budget
- `tools/check_ccp.py` — Fails the build if `CCP.COM` does not fit the bank-6 staging window
- `tools/split_sys.py` — Splits the raw BIOS blob into `CPM3.SYS` (head) and `CPM3C.SYS` (bank-5 screen code + GENCOM helper + common stub)
- `tools/check_bank5.py` — Fails the build if bank-4/common code names a
  bank-5 label without `call _page_in` first in the same routine (`; paged`
  marks an exception), or if bank-5 code calls anything that reaches
  `write_1ffd`
- `tools/mkfont64.py` — Builds `font64.bin` from `font64.ch8` (`--check` verifies the committed binary)
- `tools/z80lint.py` — Parser-based Z80 linter (see **Linting**)
- `tools/jp2jr.py` — Lists every `jp` in `CPM3.SYS`/`CPM3C.SYS` whose target
  is within `jr` range (from `build/bios.lst`); `--fix` rewrites them in the
  `.zpa` sources.  The build runs it with `--check`, so any candidate fails
  the build; after `--fix`, rebuild and rerun until clean, since shrinking
  code brings more targets into range.  It skips the BIOS
  jump table, self-modified jumps, pinned common memory before
  `ccp_run_prog`, and lines marked `; keep jp`
- `src/test/*.asm` — the on-disk test programs (`SYSTEST`, `XTETEST`,
  `TERMTEST`, `DISKTEST`, `BDOSTEST`, `BIOSTEST`, `CHAINTST`, `FONTTEST`,
  `REGTEST`, `INPTEST`, `FIXTEST`, `RSXTEST`, `RSXBAD`, `RSXNEXT`, `CKBENCH`, `SCREENBM`) built onto
  `build/cpm3-test.dsk` only. The three builds of `rsxtest.asm` check
  relocation, F59/F60, failed installation, persistence and removal.
  `XTETEST` T7 checks a PSF2AMS partial load across the font boundary
  and SETFONT readback and restore through `SCR_RUN_ROUTINE`.
  `FIXTEST` X1 checks F22 duplicate detection
  beyond a deleted directory slot. X13 to X15 cover records above 32767
  and sparse files. The smoke runner checks both directions of
  the `TERMTEST` 24x80 flip across all rows, including a lone glyph in
  logical column 79. `TERMTEST` checks F9 and F111 page crossings,
  overlapping windows and the last text row with the status line off.
  The runner checks that `DISKTEST` T7 reuses both
  sectors across three individual record writes. T13 checks that rejected F34/F40
  writes to a read-only file leave no new directory extents. T27 checks
  a 21-record write across allocation blocks, CR and RC, a seven-record
  short read and all 2,688 bytes on disk. The smoke runner checks for one
  extent update and a pre-read only for the partial sector. T30 checks
  that F20 and F18 still access B: after a BIOS SELDSK of A:. T31 checks
  F99 across extents and its refusal of read-only and missing files.
  `XTETEST` formats tracks only when the runner has put `FMT!` at DC00h.
  `XTETEST` and `BIOSTEST` change sectors of track 0 and put them back; the
  runner compares the track before and after.
- `tools/zx84_edge_test.py` — emulator cases that need crafted discs,
  simulated disc faults or key sequences (`SYSGEN`, `UNDELETE`, `STAT`,
  `SETKEYS`, `EDIT`, the terminal and failed deletes)
- `tests/test_*.py` — the host-side suite (no emulator needed).  Run it with
  `python3 -m unittest discover -s tests -t .`; CI runs the same command.
  Several tests read the docs and assert on their text, so a doc edit can
  break the build (see **Documentation**)

## Conventions

### Register Documentation
Every routine MUST document In/Out/Clobbers:
```asm
; routine_name — Description
;   In:       A = param
;   Out:      HL = result
;   Clobbers: AF, BC, DE
```
`z80lint.py` validates both the clobber list and stack balance across all return paths.
It also verifies the annotations themselves: every register a routine (or its callees,
by actual effect) leaves changed must appear in `Clobbers:` or `Out:`, and every `Out:`
register must actually be produced. The build runs the linter with
`--gate-annotations`, so a finding fails the build.
`Out` registers are return values, not clobbers. `; Stack: …` comments are free-form
documentation and do not affect the linter. To suppress the stack-balance check on a routine
that intentionally leaves SP non-zero (e.g. a jp-based shim), add `; lint-exempt: stack`.
Add `; lint: ignore` to a `Clobbers:` line to skip annotation verification for that routine.

### Screen Paging
Screen writes require `_page_in` (switches to mode 2 for bank 5 access) then `_page_out` (restores mode 3). Both preserve the motor bit via `motor_flag` in common memory.

### BDOS Stack
The common stub (`bdos_stub`) switches to `bdos_stack` in common memory before entering the BDOS. The user's stack is in TPA (banks 0/1/2) which becomes inaccessible in system mode. `bdos_ret` resets SP to `bdos_stack - 2` and RETs to the stub.

### FDC Result Handling
`fdc_read_byte`/`fdc_recv` clobber BC. Save ST0/ST1 with `push af` BEFORE reading remaining result bytes. ST0=0x40 (abnormal termination) with ST1 bit 7 (EN) is normal for single-sector reads — only ST0 >= 0x80 is a real error.

### LDIR/LDDR Overlap
When copying memory blocks with LDIR (forward) or LDDR (backward), source and destination ranges must not overlap in the direction of copy:
- **LDIR** (forward, HL→HL+BC to DE→DE+BC): safe only if `DE >= HL + BC` or `HL >= DE + BC`
- **LDDR** (backward, HL down to HL-BC to DE down to DE-BC): safe even with overlap

The init code copies `system_image` to bank 4 first because that copy overwrites the loader; nothing may need the loader afterwards. The common stub does not overlap it: it comes from behind the bank-5 screen code in the staged `CPM3C.SYS` (`SYS2_STAGE + (common_image - screen5_image)`, bank 5) and is a plain LDIR to F600h, since bank 5 and bank 3 are different banks. `tools/check_layout.py` verifies the init copy source from `build/bios.lst` and the head/common size budgets.

## Standard +3 Disk Format (DPB)
```
SPT=36  BSH=3  BLM=7  EXM=0  DSM=174  DRM=63
AL0=C0h  AL1=00h  CKS=16  OFF=1  PSH=2  PHM=3
```
One reserved track. 9 sectors/track, 512 bytes/sector, 1K blocks.

## Documentation

The docs are **current reference**, not a changelog.  Describe how the system
behaves now: no "was broken and is now fixed", no "used to", no narrative of
how a decision was reached.  Rationale belongs in a sentence only where it
stops someone making the same mistake (a pinned address, a compatibility
edge); git history holds everything else.

### Which doc to update when

| Change | Update |
|---|---|
| BDOS function behaviour, error returns, FCB rules | `docs/API.md` (its `Fnn` entry) and the matching `src/bdos/bdos.zpa` header |
| Escape sequence, cursor/erase/SGR, screen mode | `docs/API.md` § Escape Sequences; `docs/ansi-subset.md` for anything reached through `ESC [` |
| Keyboard map, XBIOS `KM_*` | `docs/API.md` § Keyboard; `docs/cpm-plus-xbios.md` |
| A new or changed XBIOS/TE call | `docs/cpm-plus-xbios.md` (function table + limitations) |
| Banking, boot stages, memory map, pinned addresses, image budgets | `docs/boot.md`; the budget table there is a snapshot, refresh it after a size change |
| On-disk structures, DPB, extents, AMSDOS/PLUS3DOS headers | `docs/filesystem.md` |
| Any user-visible utility (`DIR`, `ERASE`, `EDIT`, `FORMAT`, ...) | `README.md` § the tool's command; `AGENTS.md` Source Structure for the file |
| A new distribution file, or a changed `build/` image set | `AGENTS.md` § Build; `README.md` § the image table |
| A third-party package that now passes, fails differently, or needs staging steps | `docs/compatibility.md` (works / doesn't-work tables) and `docs/realworld-suite.md` (package notes) |
| A new or changed real-world package in the harness | `docs/realworld-suite.md`; `tests/realworld/manifest.json` |
| A test program's coverage, or a new `*TEST.COM` | `docs/mcp-smoke-test.md`; `AGENTS.md` Source Structure |
| Screen benchmark phases or figures | `docs/screen-benchmark.md` — re-run `tools/screen_bench.py`; never hand-edit the table |
| Lint rule, build gate, or CI job | `AGENTS.md` § Linting / Build; `docs/ci.md` for the workflow |

### Rules

- **Re-measure, don't re-quote.**  Any table of byte sizes, T-states or free
  space drifts on every build.  Re-run the tool that produced it; if you
  cannot, say where the number came from rather than adjusting it by hand.
- **Several tests assert on doc text.**  `tests/test_bdos_readonly.py`,
  `test_ccp_program_entry.py`, `test_dri_harness.py`, `test_realworld_80.py`
  and `test_third_party.py` read `docs/*.md` and `README.md` and fail if a
  required fact disappears, and some forbid a claim that is no longer true.
  Run `python3 -m unittest discover -s tests -t .` after editing a doc.
- **Keep anchors working.**  Cross-doc links use `file.md#heading-slug`; if
  you rename a heading, `grep` for it and fix the links.
- **`README.md` is for users** — what the disc does and how to drive it.  No
  internals; those belong in `docs/`.

## Debugging

Gather evidence before theorising: use breakpoints, watchpoints, traps,
`fdc_log` and `char_buffer` dumps rather than reasoning from the source alone.
Do not go down long rabbit holes without a solid reason.

## Build Number
Stored in `build/buildnum` (ignored by git) and incremented by the build
scripts. It is passed to the assembler as `BUILD_NUM` and displays on the
signon line for verification. Delete `build/buildnum` to restart at 1.
