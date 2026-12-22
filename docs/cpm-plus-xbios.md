# XBIOS / TE Interface

This project implements the Amstrad +3 XBIOS terminal-emulator (TE)
extensions.  The entry point is **BIOS function 30 (`USERF`)**.  Unlike a
normal BIOS call, `USERF` takes the address of an extended-jumpblock entry
from a 16-bit word placed immediately after the `CALL`:

```asm
        ; TE_ASK takes no arguments
        call userf_entry          ; BIOS jump-table entry 30
        dw   0x00BF               ; extended jumpblock entry "TE ASK"
```

`userf_stub` (common memory) replaces the return address with the address
after the inline word, then dispatches to `xbios_handler` in bank 4.  The
caller's `HL`, `IX` and `IY` are passed through and returned; the TE
handlers document which of `AF`, `BC`, `DE` and `HL` they preserve.

## Important: the inline word is a jumpblock entry address

The real +3 extended BIOS jumpblock lives in bank 0 at `0x0080-0x00EC`.
`USERF` takes the address of one of those entries as its inline parameter:

```asm
        ; SCR_RUN_ROUTINE: BC = routine address, DE/HL/IX/IY = arguments
        ld   bc, routine
        ld   de, first_argument
        ld   hl, second_argument
        call userf_entry
        dw   0x00E9             ; extended jumpblock entry "SCR RUN ROUTINE"
```

The current stub reads only the **low byte** of that inline word, so the
dispatch key is `0x00..0xFF`; the high byte is ignored.  The documented
TE entries are `0x00BF` (`TE_ASK`), `0x00C2` (`TE_RESET`), `0x00C5`
(`TE_STL_ASK`), `0x00C8` (`TE_STL_ON_OFF`), `0x00CB` (`TE_SET_INK`),
`0x00CE` (`TE_SET_BORDER`), `0x00D1` (`TE_SET_SPEED`) and `0x00E9`
(`SCR_RUN_ROUTINE`).  `XTETEST.COM` uses those values.

## Supported function IDs

| ID | Name | Input | Output |
|----|------|-------|--------|
| `0x80` | `DD_INIT` | - | Reset the disc driver to defaults and turn the motor off. |
| `0x83` | `DD_SETUP` | HL = 7-byte parameter block in common memory | Applies the motor-off timeout (100 ms units, 0 = never) and sends the uPD765A SPECIFY command with the step/head timings.  The motor-on timeout and write-current-off time are stored in the block but not otherwise used. |
| `0x86` | `DD_READ_SECTOR` | B = CP/M bank, C = unit, D = logical track, E = sector from 0, HL = destination, IX = XDPB | Reads one 512-byte sector.  Carry set OK; carry clear + A = error.  Only bank 1 (TPA) is accepted, and C must be physical unit 0 or 1. |
| `0x89` | `DD_WRITE` | B = CP/M bank, C = unit, D = logical track, E = sector from 0, HL = source, IX = XDPB | Writes one 512-byte sector.  Carry set OK; carry clear + A = error (1 = write protected).  Only bank 1 (TPA) is accepted, and C must be physical unit 0 or 1. |
| `0x8C` | `DD_CHECK_SECTOR` | B = CP/M bank, C = unit, D = logical track, E = sector from 0, HL = compare buffer, IX = XDPB | Reads the sector and compares it with the buffer.  Carry set + Z set if equal, carry set + Z clear if different, carry clear + A = error.  Bank 1 only; C = 0 or 1. |
| `0x8F` | `DD_FORMAT` | B = CP/M bank, C = unit, D = logical track, E = filler, HL = header table (track, head, sector, size), IX = XDPB | Formats one track with the uPD765A FORMAT TRACK command.  Carry set OK; carry clear + A = error.  Only bank 1 (TPA) is accepted, and C must be physical unit 0 or 1.  The CHRN table is staged in the FDC deblock buffer, so up to 32 sectors per track are supported (the XDPB's sector count is clamped to 32). |
| `0x92` | `DD_LOGIN` | C = unit, IX = destination XDPB in common memory | Re-detects the format of unit C (0 or 1), copies that drive's XDPB, and returns carry set + A = disc type, DE = ALV size, HL = hash-table size; carry clear + A = error. |
| `0x95` | `DD_SEL_FORMAT` | A = format 0-3, IX = destination XDPB in common memory | Carry set + A = format, or carry clear + A = 6 (bad format).  Loads one of the four standard XDPB templates. |
| `0x98` | `DD_DRIVE_STATUS` | C = unit (bits 1-0), head (bit 2) | A = ST3.  Issues the controller's SENSE DRIVE STATUS and returns it, so bit 5 (Ready) follows the drive's READY line: set while a disc is in the drive, clear once it is removed.  Programs use that to notice a disc swap (DISCKIT polls it); the unit/head bits echo the request. |
| `0x9B` | `DD_READ_ID` | C = unit, D = logical track, IX = XDPB | C = unit (0 or 1).  Carry set + A = sector number, or carry clear + A = error (0 not ready, 2 seek, 3 data, 5 missing address mark); HL = `dd_results` (count + ST0 ST1 ST2 C H R N). |
| `0x9E` | `DD_L_DPB` | HL = 10-byte disc spec in common memory, IX = destination 17-byte DPB | Builds a standard DPB from the spec.  Carry set + A = disc type, or carry clear + A = 6 (bad format). |
| `0xA1` | `DD_L_XDPB` | HL = 10-byte disc spec in common memory, IX = destination 27-byte XDPB | Builds a standard XDPB (DPB plus Amstrad geometry extension) from the spec.  Carry set + A = disc type, or carry clear + A = 6 (bad format). |
| `0xA4` | `DD_L_ON_MOTOR` | - | Turn the motor on and wait for spin-up.  All registers and flags preserved. |
| `0xA7` | `DD_L_T_OFF_MOTOR` | - | Arm the motor-off timeout (about one second).  All registers and flags preserved. |
| `0xAA` | `DD_OFF_MOTOR` | - | Turn the motor off immediately. |
| `0xAD` | `DD_L_READ` | HL = parameter block in common memory: bank, buffer, byte count, command count, command bytes | Raw uPD765A read-type command driver: sends the command bytes, reads the data phase into the buffer and returns the result bytes in `dd_results`.  Only CP/M bank 1 (TPA) is supported. |
| `0xB0` | `DD_L_WRITE` | HL = parameter block in common memory: bank, buffer, byte count, command count, command bytes | Raw uPD765A write-type command driver: sends the command bytes, writes the data phase from the buffer and returns the result bytes.  Only CP/M bank 1 (TPA) is supported. |
| `0xB3` | `DD_L_SEEK` | C = unit (bits 0-1) + head (bit 2), D = physical track, IX = XDPB | Carry set on success, or carry clear + A = 0 (not ready) / 2 (seek fail).  The motor must already be running. |
| `0xBF` | `TE_ASK` | - | B = viewport top row, C = viewport left column, D = height - 1, E = width - 1, H = cursor row, L = cursor column.  The viewport is set by `ESC X` and defaults to the full screen (B = C = 0, D = 23, E = current columns - 1), or D = 22 while the status line is enabled; in 24x80 mode E = 79 and `H`/`L` are the logical 80-column cursor. |
| `0xC2` | `TE_RESET` | - | Re-initialise the terminal emulator: restore the default white-on-blue palette, wrapping and page mode, clear the screen and home the cursor.  The current screen width, status-line state and 24x80 mode are kept. |
| `0xC5` | `TE_STL_ASK` | - | A = `00h` with Zero set when the status line is disabled, A = `FFh` with Zero clear when it is enabled.  Zero is also set in 24x80 mode, while A still reports the true enabled state.  All other registers preserved. |
| `0xC8` | `TE_STL_ON_OFF` | A = `00h` disable / `FFh` enable | Enables or disables the status line (23 text rows while on) and returns the new state as `TE_STL_ASK` does.  F, BC, DE and HL may be corrupt, as the manual allows. |
| `0xCB` | `TE_SET_INK` | A = ink (0 = background/border, 1 = foreground), B = colour, C = flash colour | Sets the colours used by future characters.  Colour is 0-63: bits 0-1 blue, 2-3 red, 4-5 green, each pair `00` off, `01`/`10` normal, `11` high.  The cell is bright only when both inks are high.  If `C & 0x3F` differs from `B & 0x3F` the ink flashes; the hardware FLASH attribute is set only when both inks flash.  Inks above 1 are ignored. |
| `0xCE` | `TE_SET_BORDER` | B = colour (0-63) | Sets the border colour using the same encoding as `TE_SET_INK`; the bright and flash bits are ignored.  `TE_SET_INK` ink 0 also changes the border. |
| `0xD1` | `TE_SET_SPEED` | H = main flash time, L = alternate (50ths) | Accepted and ignored: the +3 flashes in hardware with a fixed rate. |
| `0xD4` | `KM_SET_EXPAND` | B = expansion token (`0x80`-`0x9E`), C = length, HL = string (TPA or common memory) | Stores the string in the token's bank-6 slot.  The string is copied byte by byte through the common stub, so a TPA address works.  Carry set on success, or carry clear if the token is invalid or the string is longer than 31 characters (nothing is changed).  AF BC DE HL corrupt. |
| `0xD7` | `KM_SET_KEY` | B = new translation, C = key number (0-39), D = table mask (bit 0 normal, 1 CAPS, 2 SYMB, 3 EXTEND) | Writes the translation into the 40-key × 4-shift override table in bank 6.  Invalid key numbers or a zero mask are ignored.  A translation of `0xFF` restores the built-in mapping.  AF and HL corrupt; all other registers preserved. |
| `0xDA` | `KM_KT_GET` | - | Removes the oldest key token.  Carry set + B = shift state + C = key number, or carry clear + B = current lock state (C undefined).  The token's lock bits (3-6) update the reported lock state. |
| `0xDD` | `KM_KT_PUT` | B = shift state, C = key number | Appends a key token to the 16-entry token queue (silently dropped when full).  All registers and flags preserved. |
| `0xE0` | `KM_SET_SPEED` | H = start-up delay, L = repeat speed (50 Hz scans; 0 = 256) | Sets the keyboard repeat timings.  AF corrupt; all other registers preserved. |
| `0xE3` | `CD_VERSION` | - | A = 3 (machine type), BC = `0x0009` (version 0.9; Locomotive's reports 1.0). |
| `0xE6` | `CD_INFO` | - | A = `0FFh` if a second drive is fitted (unit 1 reports Ready or Write Protect, or both Track 0 and Two-Sided for an empty emulated drive), else 0, B = 8 (16K banks), C = 0 (no serial), D = 0, E = `0x15` (D and E are corrupt on the +3 per the manual), HL = empty buffer table in common memory (single `0xFF` terminator). |
| `0xE9` | `SCR_RUN_ROUTINE` | BC = routine address, DE/HL/IX/IY = arguments | Runs the routine with the screen (bank 5) paged in at 4000h. Recognised PSF2AMS and SETFONT copies use the font slots described below.  Returns AF/DE/HL/IX/IY as the routine left them and BC corrupt.  The routine must live in common memory (`C000-F5FF`) and must not call BDOS/BIOS: those switch back to TPA/system mode and page the screen out. |
| other | - | - | A = `0xFF` (unknown). |

## Not implemented / limitations

All six documented TE operations (`TE_ASK`, `TE_RESET`, `TE_SET_INK`,
`TE_SET_BORDER`, `TE_SET_SPEED` and `SCR_RUN_ROUTINE`) have handlers, and
the disc calls above are implemented: phase 1 (`DD_INIT`, `DD_SETUP`,
`DD_SEL_FORMAT`, `DD_READ_ID`, `DD_L_ON_MOTOR`, `DD_L_T_OFF_MOTOR`,
`DD_OFF_MOTOR`, `DD_L_SEEK`) and phase 2 (`DD_LOGIN`, `DD_READ_SECTOR`,
`DD_WRITE`, `DD_CHECK_SECTOR`, `DD_FORMAT`, `DD_L_DPB`, `DD_L_XDPB`,
`DD_L_READ`, `DD_L_WRITE`).

`DD_READ_SECTOR`, `DD_WRITE` and `DD_CHECK_SECTOR` count whole 512-byte
sectors: E runs from 0 to the XDPB's sector count less one, and the driver
adds the XDPB's first sector number.  It is not a 128-byte record number.

Still unimplemented: the serial calls (`CD_SA_*`) and `FIND_FID`.  Unknown
IDs return `A = 0xFF`.

`DD_READ_SECTOR`, `DD_WRITE`, `DD_CHECK_SECTOR` and `DD_FORMAT` accept
only CP/M bank 1 (the TPA); other bank numbers return `A = 9`.  The
disc calls address physical FDC units 0 and 1. Units 2 and 3 return
`A = 0` (not ready). On a single-drive machine unit 0 accesses whichever
disc is inserted. Unit 1 remains absent. Only BIOS `SELDSK` and the file
calls above it provide [virtual B:](API.md#single-drive-selection).
Raw disc tools manage their own swaps.

The login probe reads the sector ID without assuming which sector the
head lands on: `01h`-`09h` means a +3/PCW disc (the boot sector's type
byte then picks SS or DS/DD), `41h`-`49h` is CPC System and `C1h`-`C9h`
is CPC Data.  For the 1-9 group the probe then rebuilds the XDPB from the
10-byte AMSDOS spec block at the start of the boot sector, so 10-sector
and 42-track layouts (HiForm, SuperMat, ...) log in as themselves instead
of falling back to the 9-sector template.  A disc reset (BDOS fn 13 or 37)
clears the BIOS's "format detected" flag (`fdc_detected`; the XDPB's own Freeze byte a program sees stays 0) so the next login probes the media again.
`DD_FORMAT` uses the XDPB's physical sector count, `PSH` size code and
format gap, and is destructive by definition.  The login probe's spec
build rejects a spec that does not produce a usable disk (bad type,
arrangement, track/sector count, size code, block shift or directory
size) and falls back to the standard template.  A data layout that
reserves no track has no spec block for it to read (CPC Data is identified
by its sector IDs instead).
`DD_LOGIN`'s probe falls
back to the standard type-0 template if the READ ID/boot-sector read
fails, so it does not yet propagate the 0/2/3/4/5 login error codes.

`KM_KT_PUT`/`KM_KT_GET` share a 16-entry token queue.  A key pressed on the
matrix becomes a token too: when the queue is empty, `KM_KT_GET` scans the
keyboard and returns the raw key number with the shift state (bit 0 = Caps
Shift, bit 1 = Symbol Shift), so programs that poll the call instead of
BDOS `CONIN` - DISCKIT does - see ordinary keystrokes.  Keys that have no
character, such as Symbol+W or EXTEND+1, are reported too; BDOS input skips
them.  The ASCII path
(`kbd_getchar`, and therefore BDOS/CCP input) does not consume the queue.
`KM_SET_EXPAND` still stores strings that nothing expands yet; keys map
straight to ASCII characters.

`SCR_RUN_ROUTINE` only supports routines in common memory (`C000-F5FF`).
The +3 memory map used here pages bank 5 (the screen) over `4000-7FFF` in
screen mode, so the rest of the TPA is not visible while the routine runs.
Routines that call BDOS or BIOS also leave screen mode and will not see the
screen afterwards, so keep the routine a leaf.

In the Locomotive screen environment the 32- and 51-column fonts occupy
`3000–37FF` and `3800–3FFF`. This range holds BDOS code here.
`SCR_RUN_ROUTINE` checks the entry address and instruction bytes of two
known font callbacks before calling them.

- At `C000`, PSF2AMS and SETFONT self-loaders copy from `C080` with the
  byte count at `C001`. The 16-row PSF2AMS variant ORs adjacent row pairs.
  A copy starts at code zero and can stop partway through either font.
  The handler ignores zero or excessive lengths and odd 16-row byte counts.
- At `D001`, SETFONT 1.02 transfers both fonts to or from a 4K buffer at
  `C000`. Its direction byte at `D00B` selects install or readback.

These transfers use `8800` for the wide font and `8000` for the narrow
one in bank 6. They preserve the selected width and the 64-column font.
Other routines execute normally. There is no general mapping of the
Locomotive font addresses, so custom loaders must use our font slots.

Screen control is otherwise available through the normal BIOS console/scroll
functions and the VT52-style escape sequences documented in
[API.md](API.md#6-terminal-screen--keyboard).  `XTETEST.COM` exercises every
implemented TE call; `7.RUN` checks the `SCR_RUN_ROUTINE` register
round-trip and leaves `5Ah` in the bottom-right attribute cell (bank 5,
`5AFFh`); later screen scrolling carries it elsewhere in the attribute
plane, so the smoke runner searches all of `5800h`-`5AFFh`.  `8.DISK` runs the phase-1 disc calls and verifies the standard
XDPB template, the motor/seek path and the `DD_READ_ID` result buffer.
`9.RW` exercises `DD_LOGIN`, `DD_READ_SECTOR`, `DD_WRITE` and
`DD_CHECK_SECTOR` against the boot sector (writing the same data back) and
the last sector of track 0 (changed, checked and put back).
`10.FMT` is an optional destructive `DD_FORMAT` test: it runs only when
the harness puts the signature `FMT!` at `DC00h`, formats track 39 and
checks the `0xA7` fill.  The smoke runner does this on a scratch image.  Tests 11-18
cover `DD_SETUP`, `DD_L_DPB`, `DD_L_XDPB`, `DD_L_READ`, `DD_L_WRITE`,
`KM_SET_SPEED`, `KM_KT_PUT` and `KM_KT_GET`.  Test 19 remaps the Z key to
`Q` with `KM_SET_KEY` and waits for the harness to press Z, so the whole
scanner-to-ASCII path is exercised end to end; it repeats the exercise on
the CAPS table (X remapped, harness presses CAPS+X).  Test 20 stores an
expansion string with `KM_SET_EXPAND` and checks the invalid-token and
over-long rejections.  Test 31 holds a key at delay 1/rate 1 and again at
delay 250, requiring several repeats in the first case and exactly one
character in the second, so the stored timings are proven to drive the
scanner.  Test 32 checks the argument guards of `DD_FORMAT` and the
three sector calls that return before any FDC access: a bank other than 1
and an XDPB below `C000h` (A=9), and unit 2 (A=0).
The destructive test 10 also writes two sectors with one `DD_L_WRITE`
WRITE DATA MULTIPLE command on the freshly formatted track and compares
both halves read back with `DD_L_READ`.

## Calling from a .COM program

The visible `USERF` entry is at `bios_visible + 3*30`.  Compute
`bios_visible` from the WBOOT vector at 0001h (`bios_visible = word[0001] -
3`) and place the jumpblock entry word immediately after the `CALL`.  `HL`,
`IX` and `IY` are passed through to the handler; preserve them if you use
them as arguments.  `src/test/xtetest.asm` contains a complete trampoline
that patches the `CALL` target at runtime.
