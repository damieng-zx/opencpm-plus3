# Boot, Paging & Common Memory — Quick Reference

A human-friendly map of how Open CP/M +3 gets from "ROM hands us PC=FE10" to
"CCP prompt at A>". Every time something breaks, check the labels and stage
boundaries here first. Source files referenced inline.

---

## 1. Banking modes (port `0x1FFD`)

The +3 has four 16K slots: `0000-3FFF`, `4000-7FFF`, `8000-BFFF`, `C000-FFFF`.
"Special paging" (1FFD bit 0 = 1, bits 2:1 = mode) selects a fixed bank quartet.
Bit 3 is the disk motor — we OR it in via `motor_flag` on every write.

| Mode | 1FFD val | 0000-3FFF | 4000-7FFF | 8000-BFFF | C000-FFFF | Used for |
|------|----------|-----------|-----------|-----------|-----------|----------|
| 0    | `0x01`   | bank 0    | bank 1    | bank 2    | **bank 3** | TPA — user/CCP code runs here |
| 2    | `0x05`   | bank 4    | bank 5    | bank 6    | **bank 3** | Boot loader; screen RAM access |
| 3    | `0x07`   | bank 4    | bank 7    | bank 6    | **bank 3** | System — BIOS, BDOS, drivers |

**Bank 3 (`C000-FFFF`) is always mapped.** That's why every page-switching
helper, the BDOS dispatcher, the ISR, FCB buffers, and the BDOS stack live in
bank 3 at `F600-FDFF` (the "common memory stub"). If you put writable code or
data anywhere else and try to bank-switch, you lose access mid-instruction.

`BANK0_1FFD = 0x01`, `BANK1_1FFD = 0x07`, `MOTOR_BIT = 0x08` — see
`src/bios/bios.zpa`.

---

## 2. Boot sequence — stage by stage

```
ROM ──> boot sector ──> loader ──> CPM3.SYS init ──> cold_boot ──> warm_boot ──> CCP
       (FE00, 512B)    (0000)     (C000)            (bank 4)      (bank 4)     (TPA)
```

### Stage 0 — +3 ROM

`DOS_BOOT` reads logical sector 0 (512 bytes), checks `sum mod 256 == 3`, copies
it to `0xFE00` in **mode 2** (banks 4-5-6-3), and jumps to `0xFE10`. PC=FE10,
DI not yet asserted.

### Stage 1 — boot sector (`src/boot/bootsect.asm`)

- `org 0xFE00`. Bytes 0-15 are a header: the first ten are the AMSDOS disc
  spec the BIOS login reads back later, so they must describe the image the
  sector lives on.  Entry at `0xFE10`.
- The build assembles it twice: `build/bootsect.bin` declares the 180K
  single-sided +3 layout (type 0, 40 tracks, 1K blocks) and
  `build/bootsect720.bin` (`-DDS720`) declares the 720K PCW DS/DD layout
  (type 3, alternating sides, 80 tracks, 2K blocks).  Both are checksum-
  patched to sum to 3.
- `di`; `ld sp, 0xFE00`; turn motor on (`1FFD = 0x0D` = mode 2 + motor).
- Reads track 0 sectors 2-9 (4KB) into `0x0000` via direct uPD765A I/O.
- `jp 0x0000`.

### Stage 2 — loader (`src/boot/loader.asm`)

- `org 0x0000`. Still in mode 2. Stack moved to `0x0800` (free bank-4 RAM)
  so neither the 16K system image (`C000-FFFF`) nor the bank-6 staging
  (`8000-BFFF`) can trample it.
- One source builds both disc layouts; `-DDS720` selects 2K blocks, 16-bit
  little-endian block numbers, 128 directory entries and alternating sides for
  `build/loader720.bin`, used by the 720K test image.
- Reads the whole directory once, with one command, into bank 4 at `0800`
  (`DIR_CACHE`, free until init copies the system image in), and looks up
  every file there.  Before jumping to the BIOS it copies the directory to
  bank 7 at `4400` (`hand_over_directory`), where the BIOS reads it during
  boot instead of the disc.
- Loads each file in turn: `FONT51.BIN` to `8000`,
  `FONT32.BIN` to `8800`, `FONT64.BIN` to `9400`, `CCP.COM` to `B000`
  (max 4K) and `RAMDISK.FID`'s first block to `9000`.  Missing optional
  files are skipped.  It also copies the built-in 48-byte screen
  row-address table to `A890`; that pure data would otherwise cost image
  space.
- Walks further directory extents when a file runs past one extent's block
  map (a 2K-block disk holds only eight block numbers per entry, so
  `CPM3.SYS` needs more than one).
- Treats a file as missing when an extent's block map ends before the
  records its RC byte claims, so a truncated `CCP.COM` or `CPM3C.SYS` is
  reported instead of booting on whatever its first block holds.
- Stages `CPM3C.SYS` in bank 5 at `62C0` (max 7K, to the top of bank 5).
  The file contains the screen code, the GENCOM helper and the common
  stub. The screen code runs above the 24x80 buffer (`5B00-62BF`).
  Warm boot copies the helper into the TPA. Init copies the stub to `F600`.
  This file is **required**: a missing `CPM3C.SYS` stops the boot.  The
  transfer is capped in bytes and truncated down to whole 512-byte sectors,
  so the last sector can never spill into bank 6 at `8000`.
- Records what it staged in `LF_FLAGS`/`LF_CCP_LEN` in bank 6 (`A860h`),
  which survive the system-image copy into bank 4, and where the directory
  copy came from in `LF_DIR_TRK`/`LF_DIR_SEC`/`LF_DIR_CNT` (`A863h`-`A865h`).
- Reads a file in runs: consecutive blocks in its map join one run, and
  each run is one READ DATA to the end of its track (`read_run`).
- Reads every sector with a data loop (`xfer_read`) copied to `FF80` in
  bank 3 at start-up.  The loader itself runs from bank 4, which is
  contended: fetched from there while the screen is drawn, a polled loop
  is slower per byte than the 32 µs the disc allows, and the read overruns.
  The last sector of `CPM3.SYS` (`FE00-FFFF`) would overwrite the loop,
  so it is read into `bounce_buffer` and copied up after the result phase; it
  is always the final read of the boot.
- Finally finds `CPM3    SYS`, walks its allocation map to `BIOS_ADDR`, and
  jumps there.  The common stub is a separate file, so the head can use the
  whole `C000-FFFF` window (see *Image headroom* below).

The head lands in **bank 3** at `C000-FFFF` because that's what mode 2 maps
there; the common stub waits in bank 5 behind the screen code.

### Stage 3 — CPM3.SYS init (`src/bios/bios.zpa`)

Runs at `C000` in bank 3. **One-shot setup** — its job is to relocate the
real code into the right banks before jumping into bank 4.

```
   C000 --init--+
                +--> LDIR  system_image                --> 0000 (bank 4 @ 0000-3FFF, mode 2)
                +--> LDIR  SYS2_STAGE + screen5 size   --> F600 (bank 3)
                +--> jp cold_boot                         (bank 4)
```

`SYS2_STAGE` (`62C0`, bank 5) is where the loader put `CPM3C.SYS`.  Its
first part is the bank-5 screen code, assembled for that address, so it
needs no copy. The common stub follows the GENCOM helper.  Bank 5 and bank 3 never
overlap, so both copies are plain `LDIR`s with no direction or ordering
constraints.  The system copy must still come first: it overwrites the
loader in bank 4, so nothing may need the loader afterwards.

After init, **bank 3 still holds the loaded `CPM3.SYS` head from `C000` up
to the image end, but nothing references it again** — it's just whatever
the loader deposited there. Common memory at F600+ is the live copy.

### Image headroom and the growth plan

`CPM3.SYS` (init + the bank-4 image) is loaded linearly at `C000`, so it
must fit the 16K `C000-FFFF` window. The common stub is a **separate boot
file**, `CPM3C.SYS`, staged in bank 5 behind the bank-5 screen code and
copied to `F600` by `init`. The stub has a 2,048-byte window at `F600-FDFF`.
The floppy driver uses `FE00-FFFF` for its data sector once boot has finished.
The screen code has `62C0-7FFF`. `tools/check_layout.py` enforces both and
`tools/split_sys.py` cuts the two files out of the raw assembly output.
The assembly uses `device none` because the raw blob (head + common) can
run past `0xFFFF`; `build_memory_map.py` unwraps the listing's 16-bit
addresses before computing the file offsets.

| Region                  | Used   | Window               | Slack |
|-------------------------|--------|----------------------|-------|
| `CPM3.SYS` head         | 14,577 | 16,384 (`C000-FFFF`) | 1,807 |
| common stub             | 1,836  | 2,048 (`F600-FDFF`)  | 212   |
| bank-5 screen code      | 3,872  | 7,488 (`62C0-7FFF`)  | 3,616 |
| GENCOM helper           | 867    | 2,048 (`1800-1FFF`)  | 1,181 |
| `CPM3C.SYS` (combined)  | 6,575  | 7,168 (staging)      | 593   |
| `CCP.COM` before history | 3,347 | 3,840 (`B000-BEFF`)  | 493   |
| loader (180K)           | 1,605  | 8,704 (17 sectors)   | 7,099 |
| loader (720K, `-DDS720`)| 1,616  | 8,704 (17 sectors)   | 7,088 |

After init copies the common stub to bank 3, its staging copy in bank 5
provides 352 bytes for the single-drive swap prompt. The BIOS saves the
bottom row's 256 bitmap bytes, 32 attributes and up to 64 text cells
there. The adjacent GENCOM helper stays intact.

The build prints these budgets on every run (`tools/check_layout.py`); the
table is a snapshot.

The stub's slack is the free space at its end. The padding in front of its
pinned addresses holds another 87 bytes: 56 before `copy_record_to_tpa`, 16
before `ccp_fcb` and 15 before `ccp_run_prog`. Code moved into a gap leaves
every pinned address where it is.

Total code capacity is `16,384 + 2,048 = 18,432` bytes plus whatever
screen code runs from bank 5.

The **bank-5 screen code** (`src/bios/screen5.zpa`) is every screen routine,
or routine tail, that runs with the screen paged in: glyph rendering, the
scroll and clear fast paths, the 24x80 buffer edits and the page flip.  Bank 4
keeps the entry points as short stubs (`call _page_in / jp X_b5`), so callers
see ordinary routines, and the escape parser and cursor logic, which run paged
out, stay in bank 4.  It costs no speed: banks 4-7 are all contended on the
+2A/+3, so instruction fetches cost the same in either bank, and the stubs keep
the single page-in/page-out pair each operation already had.  Two rules keep
it safe, and `tools/check_bank5.py` fails the build on either: bank-4 code may
only name a bank-5 label after `call _page_in`, and bank-5 code may only leave
with a final `jp _page_out`, never by calling something that switches banks.
The smoke test checks that bank 5 still matches `CPM3C.SYS` byte for byte after
the application tests.  Programs that page bank 5 in themselves
(`SCR_RUN_ROUTINE` callers) must not write above `5AFF`, which is where the
24x80 buffer starts. `src/bios/fontcopy.zpa` also runs in bank 5,
while `SCR_RUN_ROUTINE` has the screen mapped. It recognises the
[PSF2AMS and SETFONT callbacks](cpm-plus-xbios.md) and transfers their
font data directly between common memory and bank 6.

The floppy driver's data loops, `fdc_exec_rd` and `fdc_exec_wr`, are the
exception: they are in the common stub, because there the cost of a fetch
*does* matter.  The disc delivers a byte every 32 µs (113 T-states), and a
polled loop fetched from a contended bank misses that while the screen is
drawn.  Bank 3 is never contended.  The rest of the driver stays in bank 4
and reaches them through the patched jump at `fdc_exec`.  Their wait for
the first byte is bounded at about 0.7 s, longer than the two revolutions
the controller takes to report a missing sector.

The BDOS directory/FCB block (`find_free_block`, `read_dir_entry`,
`write_dir_entry`, `dir_sector_to_bios`, `search_next_entry`, `match_fcb`,
`bf_f15`-`bf_f18` and `close_dir_update`) is at the end of `src/bdos/bdos.zpa`,
below `4000h` (`tests/test_boot_split.py` checks this).  It belongs in bank 4
rather than the common stub because common memory is the scarce one: it is the
only place for code that must run while the banks change, so its slack is kept
for that.  The screen colour/maths helpers (`_decode_colour` to
`_cancel_paging`) live at the end of `src/bios/screen.zpa` for the same reason;
bank 4 is mapped in screen mode too, so the bank-5 callers of `_mul80` still
reach it.

Size is kept down by four rules, each enforced by a tool:

- every `jp` whose target is in range is a `jr`, and `tools/jp2jr.py --check`
  fails the build if one appears (`--fix` rewrites them);
- `call X / ret` is `jp X`, and `z80lint` check 8 keeps it that way
  (`; keep call` marks an exception);
- the XBIOS compare chain is a jump table;
- repeated sequences are shared helpers: `fdc_send_cmd_hdus`,
  `fdc_read_result`, `deblock_invalidate`, `setup_select_fcb`, `alv_bit_addr`,
  `_row_buf_addr`, `_lg_row_addr`, `_clear_char_row`, shared escape-state exits,
  and `scr_init` finishing through `_clear_screen`. In the BDOS, `open_rw`,
  `walk_map`, `record_block`, `shr_bsh`/`shl_bsh`, `file_size`, `multi_run`,
  `read_pb`, `fill_mem` and the `bdos_eok`/`bdos_efail`/`bdos_ret_a` exits; in
  the CCP, `f_type`, `f_sub`, `f_user`, `end_line`, `skip_spaces` and `pline`.

Remaining strategies, in order:

0. **Bank-4 low memory.** `stage_rsx` and `overlay_dma` occupy
   `0004-0037`. They are ordinary call targets. The IM 1 vector at
   `0038` and BIOS jump table at `0040` must remain clear of both.

1. **Loader staging for pure data.** Anything that is only `db`/`dw` (fonts,
   the screen row table at `A890`, message strings, `xdpb_std_table`) can be
   built into the loader and copied to its fixed bank-6 address at boot.
   Bank 6 is mapped for the whole system lifetime, so no call site changes.
   Cost: loader space only (7.4K spare).
2. **Pack the two boot files if *disk* space runs out.** Note that packing
   cannot buy code space: the head is decompressed into the same 16K
   `C000-FFFF` window.  A ZX0-style container (literal runs, gamma-coded
   lengths and offsets, reuse of the last offset) shrinks code like this to
   about 74% (measured on an 18.2K head and stub), and the decoder
   fits in the loader.  It also costs one extra disk block today because the
   1K-block split would move `CPM3C.SYS` past 2K.
3. **Use bank 5 for screen work.** Bank 5 is only mapped while the screen
   is paged in and has `5B00-7FFF` (9,472 bytes) free after the
   bitmap/attributes.  The 24×80 virtual buffer (1,920 bytes) lives there,
   and so does the paged-in screen code (from `62C0`). The GENCOM helper and common stub share the staging budget.
   New screen code that runs paged in belongs in `screen5.zpa`.

The status line, the 24×80 virtual screen and the fast page flip cost about
1,850 bytes.  The 24×80 buffer lives in bank 5 (`5B00-62BF`), not in the
image.  A flip shifts each scan line and draws only the non-blank cells of
the exposed strip.

### Stage 4 — `cold_boot` (`src/bios/bios.zpa`, runs in bank 4)

```
di
ld sp, bdos_stack       ; common-memory stack (F600+ region)
call scr_init           ; clear screen, set attrs
call kbd_init           ; reset keyboard state
call fdc_init           ; recalibrate FDC (motor off)
call load_fid           ; optional: validate the loader-staged RAMDISK.FID
print signon
halt with a diagnostic if CCP.COM was not found
patch SCB:              scb_common = scb_base; scb_tpa = TPA_TOP
install ISR vector at 0x0038 (system bank's bank 4 page zero)
fall through ──> warm_boot
```

### Stage 5 — `warm_boot` (`src/bios/bios.zpa`)

```
di
ld sp, bdos_stack
copy_to_user(CCP_STAGE -> 0x0100, LF_CCP_LEN)
                                ; cross-bank copy: bank 6 → bank 0
                                ; (staged by the loader; no disk access here)
stage_rsx                       ; copy_xfer: bank 5 → bank 0 at 1800h
ld (disk_dma), 0x0080
clear xmove_active, dma_bank, multi_count
jp start_tpa            ; in common memory — never returns
```

### Stage 6 — `start_tpa` (`src/bios/common.zpa`)

Runs in common memory because it switches *out* of bank 4.

```
1FFD ←── motor_flag | BANK0_1FFD     ; mode 0 (TPA banks)
0000: JP bios_visible+3              ; WBOOT vector (F703) — programs read 0001
0005: JP bdos_vector                 ; BDOS vector — programs read 0006
0038: JP isr_handler                ; common tick/motor ISR (Mallard may override)
im 1; ei
jp 0x0100                            ; CCP entry
```

That's the boot. From this point, the CPU is running in mode 0 with the CCP
mapped at `0x0100`, and only the `F600-FDFF` common stub bridges it back to
bank 4 when the user calls BDOS or BIOS.

---

## 3. Memory map after boot

### Mode 0 (TPA — what user programs see)

| Range       | Contents                                                  |
|-------------|-----------------------------------------------------------|
| `0000-00FF` | Page zero. JP at 0000 → WBOOT, JP at 0005 → BDOS vector or RSX.    |
| `0100-`     | CCP (copied from the bank-6 staging area on every boot).  |
| up to TPA top | TPA proper — programs load and run here.                |
| `F600-FDFF` | SCB, BIOS jump table, **bdos_stub**, BDOS stack, dirbuf, drive table, XDPHs/XDPBs. |
| `FE00-FFFF` | Floppy data sector in bank 3. |

The unextended TPA ends at `TPA_TOP = 0xF600` (`COMMON_BASE`). At
CCP entry the helper at `1800` rebuilds the RSX chain before the first
BDOS call. It uses the live count and page in common memory at `FCA7`,
the pending pair at `FCA9` and the deferred removal count at `FCAB`.
With extensions installed, `F500` holds the LOADER prefix and a bounded
list of pages at `F520`. The lowest resident page sets the exclusive
stack and allocation limit in `scb_tpa`. Page zero points six bytes
into that page. With no chain both addresses revert to `F600`.

The helper reads headers and attachment records at `2000-21FF`. The
lowest possible RSX base is `2300`, leaving a stack page above scratch.
The final loop at `0008` uses the common FCB at `FB21` to load the
program over the CCP and helper. Only a complete read reaches
`ccp_run_prog` at `FCA4` and publishes the pending chain. See the
[COM header contract](API.md#com-file-header-rsx-enabled-programs).

### Mode 3 (System — BDOS/BIOS bank)

| Range       | Contents                                                  |
|-------------|-----------------------------------------------------------|
| `0000-3FFF` | Bank 4. BIOS jump table at 0000, then state, drivers, font/CCP/FID loaders, BDOS. Asserted ≤ 16K (`system_end <= 0x4000`). |
| `0038`      | ISR vector — JP isr_handler (in common memory).           |
| `4000-7FFF` | Bank 7. C: RAM disk (16K) when RAMDISK.FID is loaded. Until boot is over, the loader's copy of the boot disc's directory sits at `4400`, after C:'s directory block. |
| `8000-BFFF` | Bank 6. FONT51 at `8000`, FONT32 at `8800`, RAMDISK.FID at `9000` if loaded, FONT64 at `9400`, FDC login probes and raw transfers at `9C00`, directory sector at `9E00` (shared with `DD_CHECK_SECTOR` and F10); text/scroll buffers at `A000-A5FF`; BIOS/BDOS scratch at `A600-A6FF` and `A82D-A83C`; row-address table at `A700`, CSV/ALV at `A740-A82C`; screen cursor/ESC scratch at `A730-A739` and viewport scratch at `A73A-A73F`; loader-staged screen row table at `A890-A8BF`; status-line flag at `A8C0`, 24x80 state at `A8C1-A8DF`, status-line clock state at `A8E0-A8E6`; `KM_SET_KEY` translation table at
`A900-A99F`, `KM_SET_EXPAND` slots at `A9A0-AD7F`, FCB shadow at `AD80-ADA3`, loader hand-off at `A860-A865`; staged `CCP.COM` at
`B000-BFFF`. |
| `F600-FFFF` | Bank 3. Common stub at `F600-FDFF` and floppy data sector at `FE00-FFFF`. |

### Mode 2 (screen access — banks 4,5,6,3)

| Range       | Contents                                                  |
|-------------|-----------------------------------------------------------|
| `0000-3FFF` | Bank 4, as in mode 3.                                     |
| `4000-5AFF` | Bank 5. Screen bitmap and attributes.                     |
| `5B00-62BF` | Bank 5. 24x80 logical screen (`LG_BUF`).                  |
| `62C0-`     | Bank 5. Screen code that runs paged in (`screen5.zpa`), staged in place by the loader as the head of `CPM3C.SYS`; the immutable GENCOM helper and boot copy of the common stub follow it. |
| `8000-BFFF` | Bank 6, as in mode 3.                                     |
| `F600-FFFF` | Bank 3. Common stub at `F600-FDFF` and floppy data sector at `FE00-FFFF`. |

Screen routines enter mode 2 through `_page_in` and return through
`_page_out`, preserving the motor bit. Warm boot also selects mode 2 as
the source mapping for `copy_xfer` while staging the GENCOM helper.

---

## 4. Common memory layout (bank 3, `F600-FFFF`)

This is the most fragile region. **Order matters.** The TPA stack grows down
from `TPA_TOP` (F600) into the TPA, so the common stub must start at F600 and
must not place anything below it. Source: `src/bios/common.zpa`.

```
F600  scb_base            ┐
F600  jp bdos_stub        │  bdos_vector (page zero 0006h)
F603  ds 2                │  (rest of the 5 reserved SCB bytes)
F605  scb_version (0x31)  │
F60D  scb_datefmt (1)     │
F61A  scb_conwidth        │  100-byte SCB
F634  scb_tempdrv         │  (offsets are publicly documented;
F63A  scb_common ←patch   │   programs read these directly)
F63C  scb_dma  (=0x0080)  │
F644  scb_user            │
F662  scb_tpa  ←patch     │
F664  ───────────────────┘
      bv_tramp (93 B)        Trampoline — 31 × `call bv_shim`.
      bv_shim                Recovers fn# from return addr → bios_call_bank4.
      setup_fcb / writeback_fcb
      saved_sp, motor_flag, motor_countdown, fdc_busy, last_1ffd,
      _bc4_sp, _bc4_target, tpa_ie
      isr_tick (F6FB, pinned), isr_frac, isr_installed
F700  bios_visible        ┐
      33 × 3 = 99 bytes   │  Visible BIOS jump table, page-aligned.
      (entry 1 = WBOOT)   │  Programs derive BIOS base from word at 0001.
      ────────────────────┘
      bdos_stub  ◄═══════════ BDOS entry via the fixed F600 vector.
      ────────────────────    TPA_TOP = F600 is the SCB base; the TPA stack
                              grows DOWN from F600, so every label in this
                              diagram is outside the stack's path.
      bios_call_bank4        BIOS calls, on the idle BDOS stack
      userf_stub             XBIOS fn 30 dispatcher
      warm_boot_stub         Entry from JP 0x0000
      isr_handler            IM 1 ISR (motor-off, tick, BCD time)
      bank_sel, page_sys, page_tpa
      write_1ffd             1FFD writer + last_1ffd shadow
      read_user_byte / write_user_byte
      copy_from_user / copy_to_user                 (chunked staging)
      tpa_in, tpa_out
      bank_sel_cpm           BIOS fn 27
      deliver_fdc_data, char_dev_table
      padding      ( 56 B)   keeps copy_record_to_tpa at F97A
      copy_record_to_tpa / copy_record_from_tpa     ◄ pinned addresses
      interbank_move         BIOS fn 25/29 path
      drive_table            16 × DPH ptr (A:, B:, C:, ...)
      XDPH prefixes + xdph_a, xdph_b, xdph_c   (25-byte CP/M 3 DPHs)
      xdpb_a, xdpb_b, xdpb_c (27 bytes each)
      dirbuf       (128 B)   FDC deblock destination, BDOS dir buffer
      fcb_user_addr (2 B)    (fcb_buf itself is in bank 6 at AD80h)
      padding      ( 16 B)   keeps ccp_fcb at FB21
      ccp_fcb      ( 36 B)   CCP COM-loader FCB (pinned in miniccp.zpa)
      start_tpa              Mode 0 + page zero setup + jp CCP
      bdos_stack_base
      bdos_stack equ bdos_stack_base + 128   ◄ SP loads point HERE (top)
      f40_zero equ bdos_stack                ◄ 128-byte scratch record
      xfer_staging equ f40_zero              ◄ inter-bank copies
      xbios_arg_af (xbios_arg_a is its high byte) / xbios_ret_ix /
      xbios_ret_iy / xbios_tmp_hl / dd_results / cd_buf_tab
                                             USERF, TE and disc state
      padding      ( 15 B)   keeps ccp_run_prog at FCA4
      ccp_run_prog, rsx_state, rsx_commit    ◄ pinned addresses
      fdc_exec_rd / fdc_exec_wr  FDC execution phase (bank 3 is uncontended)
FE00  data_sector_buf      512-byte runtime sector, outside CPM3C.SYS
FFFF  ────────────────────  end of bank 3
```

While the BDOS logs A: in and the CCP starts and runs `PROFILE.SUB`, the
directory is read three times, a sector at a time.  The BDOS's work between
sectors outlasts the gap before the next one, so on a real drive each of
those reads waits most of a revolution.  `ensure_sector` asks
`boot_dir_hit` first, which copies the sector from the loader's directory
copy in bank 7 if `LF_DIR_CNT` says it holds it.  Nothing is on C: before
boot (a reset clears RAM and `rd_init` writes a fresh directory), so the
copy borrows its data blocks.  The copy stays good until the disc can
change or C: is used: console input (the first prompt, or a program asking
for another disc), any XBIOS call, any write and selecting C: each clear
`LF_DIR_CNT`, and nothing sets it again until the next boot.

For single-drive copies, `RAMDISK.FID` advertises a scratch range in
header bytes 51–58 at `9033h`. The four bytes `RAM7` precede two
little-endian words, start `4400h` and exclusive end `7F80h`. This
leaves the directory block and final record containing the initialisation
signature untouched. The descriptor lives in the driver because a file
using the last block can overwrite the signature on the medium.

PIP and DISKCOPY require this descriptor, 120 free records (F46) and
all 32 directory entries deleted. Selecting C: for F46 retires the boot
directory copy before either utility uses XMOVE/MOVE.

With no resident extensions, a verified PIP copy of one file has
457 records in the TPA (`1100h–F57Fh`) and can borrow 119 more, for
576 records or 72 KiB. Without readback or
bank moves the 512-byte sector buffer at `0F00h` can hold four extra
records of a single file. PIP leaves the final 128 bytes below the first
reserved page for the stack.

DISKCOPY reads the console width with F49. In virtual 80-column mode it
reads `lg_savecols` at `A8C5h` in bank 6 via XMOVE/MOVE so the percentage
fits on the first physical page without changing the screen mode.

DISKCOPY keeps the XDPB, 128 shared bytes for the expanded CHRN
table or screen callback, and the stack in the page below BDOS or the
first RSX. That page must be at or above `C000h`. After startup, error
messages reuse the command tail and RAM disc probe code at `0080h`.

Each pair in the table at `09A0h` records a physical ID relative to
`XDPB_FIRST` and a fill byte. The ID list preserves rotational order.
Bit 7 of each entry flags a uniform sector at the corresponding
**logical** position, independently of the physical ID. Write and
verify each walk the same descriptors, regenerating flagged sectors
and advancing the payload pointer only for unflagged sectors.

The initial 176 pairs leave `0B00h–F4FFh` for 117 raw sectors without
RSXs. DISKCOPY grows the table into the payload area in 512-byte
steps, using spare slots after rounding to whole tracks or space
saved by fills. It moves the payload at most once per pass, before
any spill to the screen or bank 7. Each additional track must fit
even if every sector on it needs a full slot.

During exclusive raw I/O the floppy data cache is invalid and the
XBIOS uses `9C00h` and `9E00h` in bank 6. DISKCOPY uses the idle
`FE00h–FFFFh` sector to stage bank 7 transfers and expand fills.
Without bank 7 it can hold the final raw sector of a pass with no
fills. No BDOS file access may intervene before the drive reset.

Outside 24x80, if the upper 4 KiB of the data buffer lies in bank 3,
DISKCOPY can store eight extra sectors in bank 5. On overflow it
suspends the status clock and calls `SCR_RUN_ROUTINE` to match ink to
paper at `5900h–5AFFh` and copy those 4 KiB to `4800h–57FFh`. It
refills the vacated space before spilling to bank 7. On output it moves
the refill to the already verified start of the buffer and retrieves
the original 4 KiB. It clears the bitmap before restoring attributes
and clock, including on errors. The remaining bank 7 data follows
the refill in the TPA. Write and verify wrap at the same sector,
even within a track.

The floppy data sector stays visible in both TPA and system mode.
`deliver_fdc_data` pages the TPA in once for a 128-byte record or an aligned
512-byte sector and restores the system mapping and interrupt state after
the copy. A DMA at or above `C000` needs no bank change.

Transfers between banked buffers stage up to 128 bytes at a time.
F40 clears the staging record before filling a new block.
Both the floppy and RAM disk drivers
copy a common-memory DMA buffer directly, so the fill never stages a
transfer over its own zero record.

### Pinned addresses (don't move these without coordinated changes)

| Address  | What                          | Why pinned                                                       |
|----------|-------------------------------|------------------------------------------------------------------|
| `0xF60E` | `scb_swap_drive` | CCP hint for the idle submit check, pinned by `CCP_SWAP_ADDR`. |
| `0xF60F` | `scb_ccpdu` | The CCP's drive and user, for F47; pinned by `CCP_DU_ADDR`. |
| `0xF6FB` | `isr_tick`                    | edit.asm `ISR_TICK` (BREAK-prefix timeout); assert at common.zpa. |
| `0xF700` | `bios_visible`                | BIOS jump table on a page boundary: programs build an entry address with `LD L,3*n` on the page of (0001h) (WordStar 4.0). Assert at common.zpa. |
| `0xF97A` | `copy_record_to_tpa`          | RAMDISK.FID hardcodes it; assert at common.zpa.              |
| `0xF980` | `copy_record_from_tpa`        | Same - assert at common.zpa.                                 |
| `0xFB21` | `ccp_fcb`                     | miniccp.zpa `CCP_FCB_ADDR`; assert at common.zpa.            |
| `0xFCA4` | `ccp_run_prog`                | miniccp.zpa `CCP_RUN_PROG`; `rsx.zpa` uses the state words at `FCA7`, `FCA9` and `FCAB`. Asserts at common.zpa. |
| `bdos_vector` (F600) | itself            | Page zero 0005h/0006h target; (0006h) is the TPA memory ceiling. |
| SCB offsets `0x05, 0x1A, 0x3A, 0x3C, 0x3E, 0x44, 0x58-0x5C, 0x62` | DRI documented | Programs index off scb_base.    |

If common memory grows past these offsets, FID modules break with no error
message — just silent garbage on disk I/O. The asserts are your tripwire.

---

## 5. Stacks — three of them

| Stack             | Lives in          | Used when                                         | Loaded with                       |
|-------------------|-------------------|---------------------------------------------------|------------------------------------|
| Boot loader stack | (transient) FE00, then C000 | While loader.asm executes (stage 2)     | `ld sp, 0xC000`                   |
| TPA / user stack  | TPA (bank 0), grows down from `scb_tpa` | Whenever mode 0 is active   | Saved/restored as `saved_sp`     |
| BDOS stack        | Common memory (`bdos_stack`)              | Inside `bdos_stub`, `warm_boot_stub`, ISR, BIOS calls | `ld sp, bdos_stack` (top), 128 B |

**Why a BIOS call cannot stay on the user's stack:** it may be in bank 1
(`4000-7FFF`), which becomes bank 7 after switching to system mode. A push
mid-switch would land in the wrong physical RAM. The BDOS stack is in
bank 3 (always visible) and idle whenever a program calls the BIOS, so
`bios_call_bank4` runs the call there, from `bdos_stack - 16` down, and
keeps the caller's SP in `_bc4_sp`.

The BDOS stack is also in common memory for the same reason — `bdos_stub` is
itself called from TPA mode and switches banks before invoking the real BDOS.
See the dance in `common.zpa`.

---

## 6. The BDOS dispatch — what happens at `CALL 0x0005`

```
TPA mode 0          common stub (bank 3)               system mode 3
─────────             ──────────────                    ────────────
JP bdos_stub  ────►   bdos_stub:
                        di
                        save SP → saved_sp
                        SP ← bdos_stack
                        push BC                    ; preserve fn (DE is kept)
                        write_1ffd(motor|BANK1_1FFD) ; ─ now in mode 3
                        ei                                              ──►
                        pop BC
                        call bdos_entry        ──►  real BDOS in bank 4 runs here
                                                    (fn handler, may call BIOS)
                                                                         ◄──
                        di
                        push AF                        ; save the result (HL is kept)
                        write_1ffd(motor|BANK0_1FFD)   ; ─ back to mode 0
                        pop AF
                        SP ← saved_sp
                        ei
                        ret  ────────────►  user
```

Important: the system bank's `0x0000` is the BIOS jump table (33 × `JP`), so
when bank 4 is mapped, address 0 gives you `JP cold_boot`. That's why the
TPA's page zero (in bank 0) has to be reconstructed each time we drop back —
luckily we don't, because mode 0 maps a *different* bank 0 with the JPs we
wrote in `start_tpa`.

---

## 7. Common breakage modes — what to look at first

| Symptom                                        | Most likely cause                                                         | Where to look |
|------------------------------------------------|---------------------------------------------------------------------------|---------------|
| Hang at red border immediately after ROM       | Stage 1 FDC read failed (motor not on, head load, sector mismatch)         | `bootsect.asm` |
| Red border after green flicker                 | Loader couldn't find `CPM3    SYS` in directory                            | `loader.asm:.dir_sector` |
| Loader runs, jump to C000, then hang           | CPM3.SYS image truncated or built without proper end pad                   | check `system_end <= 0x4000`, build/cpm3.sys size |
| Boots but garbage after first BDOS call        | Common stub didn't land at F600 (PHASE wrong / size mismatch)              | `bios.zpa`, `common_end` assert |
| RAMDISK.FID disk I/O reads garbage             | `copy_record_*_tpa` moved off pinned addrs                                 | asserts at `common.zpa` |
| TPA program crashes randomly                   | Writable var placed before `bdos_stub` in common; TPA stack overran it     | assert at `common.zpa`, `saved_sp > bdos_stub` |
| Hang on first SELDSK                           | `fdc_detected` stuck set with stale geometry                               | `fdc_detected`, `fdc_login` |
| ISR fires but motor never spins down           | `fdc_busy` left non-zero by a driver path                                  | `isr_handler` motor-off block, `common.zpa` |
| Inter-bank `MOVE` returns wrong data           | xmove banks set with `xmove_active=0`, or the bank immediates in `interbank_move` patched wrongly | `bios_xmove`, `interbank_move` |
| Mallard BASIC hangs probing XBIOS              | Unknown XBIOS ID returns 0xFF; TE IDs are handled                           | `xbios_handler` in `bios.zpa` |
| `SCR_RUN_ROUTINE` does nothing or crashes      | Routine is outside common memory; screen mode pages the TPA out             | put the routine in `C000-F5FF` |
| Red border after green flicker (boot dies)     | `CPM3C.SYS` missing, or `SYS2_STAGE` != loader's `0x62C0`                    | `loader.asm` `SYS2_STAGE`, `bios.zpa` `SYS2_STAGE`, disk directory |
| Boots but the prompt never appears             | Common stub not copied, or copied from the wrong offset in the staged file   | `init` copy source (`SYS2_STAGE + (common_image - screen5_image)`) |
| Screen output crashes or corrupts drive C:     | Bank-5 code reached with bank 7 mapped, or it paged itself out mid-call     | `tools/check_bank5.py`, the `_b5` stubs in `screen.zpa` |

---

## 8. Where the labels actually live (one-line cheat sheet)

| Label                  | File                       | Notes                          |
|------------------------|----------------------------|--------------------------------|
| `boot_entry`           | `src/boot/bootsect.asm`    | ROM jumps here at FE10          |
| stage 2 entry (`org 0`)| `src/boot/loader.asm`      | Loaded by stage 1 to 0000       |
| `init`                 | `src/bios/bios.zpa`        | Runs at C000 once               |
| `cold_boot` / `warm_boot` | `src/bios/bios.zpa`     | Bank 4, after init relocates    |
| `bdos_stub`            | `src/bios/common.zpa`      | Dispatcher behind the BDOS vector |
| `bios_visible`, `bv_tramp`, `bv_shim` | `src/bios/common.zpa` | BIOS dispatch in common      |
| `bios_call_bank4`      | `src/bios/common.zpa`      | The mode-3 / mode-0 dance       |
| `start_tpa`            | `src/bios/common.zpa`      | Final hop into the CCP          |
| `isr_handler`          | `src/bios/common.zpa`      | IM 1 vector body                |
| `bdos_entry`           | `src/bdos/bdos.zpa`        | Real BDOS, runs in bank 4       |
| `bdos_stack`           | `src/bios/common.zpa`      | 128 B at the top of common      |

Memory map dump after a build: `build/memory.map` (regenerated by
`tools/build_memory_map.py`).
