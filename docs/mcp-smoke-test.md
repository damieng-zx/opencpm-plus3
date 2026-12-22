# zx84 MCP Smoke Test

Manual pre-commit smoke test for the built **test** image
(`build/cpm3-test.dsk`) using the zx84 MCP emulator.  The distribution image
(`build/cpm3.dsk`) carries the system and the utilities but none of the
`*TEST.COM` programs, so the smoke boots the test image; the one check that
needs the distribution image (BBC BASIC) boots a scratch copy of it at the
end.

The test image is a **720K PCW DS/DD disc** (80 cylinders, two alternating
sides, 9 sectors, 2K blocks, 128 directory entries) built from its own
`-DDS720` boot sector and stage-2 loader.  The distribution image stays a
180K single-sided +3 disc.  The extra room is what lets third-party toolkits
such as `PMAUTOAE.COM` sit on the same disc as the system: the archive alone
is 31K and it extracts ten more files (~51K), which does not fit in the 57K
a 180K image has free.

## Automated runner

`tools/zx84_smoke.py` boots the built image through the zx84 MCP server,
checks that the stage-2 loader staged the three fonts and `RAMDISK.FID`
byte-for-byte in bank 6 (plus `LF_FLAGS`/`LF_CCP_LEN`), fills the remaining
free bank-6 gaps with a sentinel and verifies they survive the app runs,
then runs
`SYSTEST`, `XTETEST`, `TERMTEST`, `DISKTEST`, `BDOSTEST` (including an end-to-end
`F59` overlay load and an `F111` print-block check), `BIOSTEST`, `CHAINTST`, `FONTTEST` (every printable code at 32, 51 and 64 columns,
including the 64-column frame pixels),
and the main CCP flows, and asserts the 51x24 character buffer plus an empty
FDC retry log:

`XTETEST` covers the XBIOS TE calls: `TE_ASK` geometry (including a set
`ESC X` viewport and the 23-row status-line viewport), `TE_RESET`,
`TE_STL_ASK`/`TE_STL_ON_OFF` (the full status-line toggle and 23-row
scroll are covered by `TERMTEST` below),
`TE_SET_INK` (including FLASH), `TE_SET_BORDER`, `TE_SET_SPEED` and
`SCR_RUN_ROUTINE`, plus the disc calls (`DD_INIT`, `DD_SETUP`,
`DD_LOGIN`, `DD_SEL_FORMAT`, `DD_READ_ID`, `DD_READ_SECTOR`, `DD_WRITE`,
`DD_CHECK_SECTOR`, `DD_FORMAT`, motor on/off/timeout, `DD_L_SEEK`).  The
runner requires an `OK` line for every test, `Failures: 00`, the `5Ah`
marker somewhere in the screen attribute plane (bank 5, `5800h`-`5AFFh`)
and the `D100h` input-pass-through flag.  It also checks
that `DD_SETUP` produced the defaults `motor_off_ticks=250`,
`fdc_spec1=4Fh`, `fdc_spec2=05h` and then the edge values below.  After the
program ends, the fonts, key table, key timings, disc timings, console mode
and track 0 of the disc must be what they were before it.  The runner then
boots a scratch copy, puts the signature `FMT!` at `DC00h`, runs `XTETEST`
again, requires `10.FMT..OK` and checks all nine sectors of the formatted
track with `sector_read`.

It then formats a disc for every `FORMAT` layout.  A 180K SS/40-track disc
on A: is formatted from a scratch copy of the test image with the target
hot-swapped in at the "put the disc in" prompt, which exercises both
disc-change prompts; `FORMAT`, `FORMAT A: /X` (a junk switch must not start
a format), `FORMAT C:` and ESC-cancel are checked first.
The disc swap reboots the machine, because the FDC login remembers a drive's
format after the first detect and the 720K system disc must not keep the
formatted disc's geometry.  The rest run on B: with a scratch copy of
`build/cpm3_720.dsk` mounted there: 720K DS/80, CPC System, CPC Data, HiForm
203 (42 tracks, 10 sectors), SuperMat 192 and CPC IBM, and finally a
180K `/Q` run that must show no `VERIFY` phase and report
`Every track formatted; not verified (/Q).`

The checks require the `percentage / Track / Side / FORMAT|VERIFY` progress
line, the layout-named summary, `E5` on the last track, the boot-sector
spec (`00 00 28 09 ...` for 180K, `03 01 50 09 ...` for 720K, `01 00 28 09
02 02 ...` for CPC System, `00 00 2A 0A 02 01 03 02 0C 16` for HiForm,
`00 00 28 0A 02 01 03 03 ...` for SuperMat, `00 00 28 08 02 01 03 02 ...`
for CPC IBM), and the physical ID order from `track_geometry` (HiForm
`1 8 5 2 9 6 3 10 7 4`, SuperMat `1..10`, CPC IBM `1 5 2 6 3 7 4 8`, and
  `SHOWXDPB` must show
the detected geometry for the layouts with a boot sector (42 tracks x 10
sectors, `DSM=204` / `DSM=194`, the CPC `First=41h`/`C1h`), which proves the
login re-probed the disc and rebuilt the XDPB from the spec block.  CPC
Data reserves no track: its first sector stays filler and its IDs
identify it.  The
emulator keeps disc writes in memory rather than writing the `.dsk` back,
so sectors are read back through the FDC with `sector_read`.

`DISKTEST` T13 uses the read-only `TEST.TMP` left by T12 with extents 0
and 1. With F45 set to FFh, F34 at record 256 and F40 at record 384 must
each return 2. F17 then checks that neither extent 2 nor extent 3 exists,
including empty entries that would leave the allocated size unchanged.

`RSXTEST` checks a GENCOM initialisation jump, a partial host record,
six skipped nonbanked descriptors and a second hook in header record two.
Two relocated hooks handle F60 in sequence and call F12 through the next
link. An unclaimed F60 returns FFh. F59 accepts a final complete record
and rejects a one-byte overrun. RET removes only the temporary hook.
`RSXBAD` exercises rollback of a truncated second installation.
`RSXNEXT` calls the survivor from a plain COM, marks it for removal and
exits via F0. The runner checks 0006h, SCB+62h and the bank-5 helper.
A scratch disk also covers a plain RET, a header whose host starts with RET,
a LOADER-only request, an empty host that defers removal through one warm
start, Ctrl-C, a gap above a survivor, refusal of a COM that would consume
the entry stack and final reclamation via JP 0.

`FIXTEST` X1 creates two files and deletes the first. F22 must still find
the second name beyond the free slot and return FFh with H=8. X13 to X15
cover record numbers above 32767 (F33 to F36) and a sequential read of a
sparse file.

`STAT` is checked next: the drive summary (`A:`, `K free of`, `C:`), a file
listing with sizes (`STAT *.TXT` reports `2 file(s)`), setting and clearing
the R/O attribute (`$R/O` shows `R/O` in the listing, `$R/W` clears it), the
wildcard refusal for attribute changes, and the usage text for a bad option.

`PROFILE.SUB` is checked twice, on scratch images.  The first profile turns
page mode off, so after boot `SETDEF` must report `Page mode: OFF`; the check
then turns page mode back on, runs a program (which warm-boots) and requires
it to stay on — proving the profile ran at the cold boot only.  The second
profile runs `INPTEST` (a test program that reads a line with F10 and prints
it back) followed by a `<` line and then `STAT`: the program must print
`GOT: HELLO FROM PROFILE`, and `STAT` must still run afterwards, which covers
program input from a submit file and the return to the CCP.

`EDIT.COM` saves a change on a scratch disc and preserves the original when
the disc is full. On a 720K scratch disc, opening a 51,300-byte `BIG.TXT`
at startup must report `File too large` and leave an unnamed page. Save
must prompt for a name. The runner cancels the prompt and checks the
original file's CRC on the mounted disc. Open accepts 48 KiB of text with
or without a separate Ctrl-Z record. One more text byte must trigger the
warning and leave the previous document open.

`INPTEST EDIT` checks the F10 line editor directly: `ABC` + BACKSPACE + `D`
must echo and return `GOT1: ABD`, a five-character buffer fed `ABCDEFGH`
must stop at `GOT2: ABCDE`, and a second run must return to the `A>` prompt
when Caps+Sym+C (Ctrl-C) is pressed, with `^C` on the screen.

`SYSGEN` is checked twice.  With the distribution image in B:, `SYSGEN B:`
must copy track 0 (every sector is compared byte for byte through
`sector_read`) and the three system files, report `Checking ... ok` for
each after reading it back, and leave the target's other files in place
(`STAT B:FORMAT.COM`).  `SYSGEN A:` buffers the system, asks for the target
disc in A:, and writes it after the swap; its boot track must match too.
The usage paths (`SYSGEN`, `SYSGEN C:`) are checked first.

The DISKCOPY tests check missing arguments and rejection of `C:`.
`DISKCOPY A: B:` copies the 180K source to a 720K target. The harness
checks the resulting 9-sector layout, samples sectors across the disc
and checks the verification report. A HiForm source on B: (42 tracks,
10 sectors, interleave 3) is copied to A:. The target's first track must
have 10 sectors, gap 16h and the same sector cycle, allowing any rotation.

For single-drive copies the harness swaps images at each prompt, checks
all 512 bytes of every sector and saves the target between passes because
zx84 discards writes on eject. It checks that the next track is untouched
and the controller reads back the final track of each pass.

The harness compares the warning, detected format, physical disk position,
swap prompt and completion screen. At each swap it checks the right-aligned
percentage against the number of sectors read, written and verified plus
one format per logical track. It samples all four actions in 51 columns
without a sector field and checks the change from 0% to 1% while reading
track 01. The action disappears during a swap and the prompt clears
afterwards. A missing sector on cylinder 1, side 1 must report sector 7.
An invalid ID on the same track must leave the sector number out.
The occupied C: test uses bright colours in 32 columns. The ejected
target test checks a sector 1 verification error in 64 columns with
the clock enabled. The missing driver test uses 64 physical columns
in virtual 80-column mode.

- With no uniform sectors, `DISKCOPY A: A:` with C: empty takes 17, 17
  and 6 tracks. Bank 7 must contain only the expected overflow data.
  A file in user 7 on C: gives 14, 14 and 12 tracks with bank 7 intact.
- Three fills per track give 25 and 15 tracks with C: empty. Near
  misses differ at byte 0, 255, 256 or 511. A filled tail starting
  after 15 full tracks fits in one pass, as does a disc exercising
  every fill byte with a valid boot sector and deleted directory.
- `DISKCOPY B: B:` copies a 720K double-sided image with a resident RSX.
  Nine passes of 17 logical tracks and one of 7 put successive swaps
  on alternate heads. The fill case takes all 160 tracks in one pass.
  RSXNEXT checks that the extension still runs.
- The harness compares all 4096 hidden bytes and all 512 attributes
  at swaps and checks that the bitmap is clear after writing. Ejecting
  the target with the clock enabled tests cleanup and clock restoration
  on error.
- In virtual 80-column mode the bitmap stays clear. Empty C: gives 16,
  16 and 8 tracks. A missing RAMDISK.FID gives 13, 13, 13 and 1
  with raw data or 18, 18 and 4 with three fills per track.

```text
python3 tools/zx84_smoke.py
python3 tools/zx84_smoke.py --zx84 /path/to/zx84 --dsk build/cpm3-test.dsk
python3 tools/zx84_smoke.py --quick     # skip the destructive format tests
```

`--quick` runs everything except the scratch-image `DD_FORMAT` and `FORMAT`
tests, which are the parts that reboot other images.

The CCP checks cover `DIR`, `TYPE SMOKE.TXT`, `HELP`, the `SCREEN` utility
(`SCREEN 32`/`SCREEN 51`),
the short names (`TYP`, `DIRS`, `ERASE`, `USE`), `DIRSYS` with and without a
SYS file (made with `STAT $SYS`, also with `[FULL]`/`[SIZE,RO]` options),
the `NOSUCH?` echo and a `DIRSYS!SETDEF!TYP`
chain across a program,
`ERA` (the `Enter filename:` prompt, `No File`, the `ERASE spec (Y/N)?` guard
for any wildcard and a real delete), `REN`
(the `Enter New Name:` prompt, `No File`, a real rename, corresponding
wildcards, the mismatch message and the existing-target question), `USER`
(the `Enter User# :` prompt, `USER 3`/`USE 10` and the `3A>` prompt, range and
junk rejection, restore to 0),
`DATE`, invalid `D:`, and the C: prompt. The DATE checks compare known day
counts against the displayed calendar, including leap day, March 1, 2100
and both limits of the 16-bit counter. `DATE S` must store the expected
day and minute, accept optional seconds, preserve skipped fields and
reject invalid dates and times without changing the clock settings.

A scratch image checks that answering
`Y` to REN preserves both files and every directory byte when either file is
read-only. A successful replacement must preserve an existing `RENBAK00.TMP`
and remove its own temporary backup.

The checks also verify that `CCP.COM` is
on the disk and staged byte-for-byte at `CCP_STAGE` (bank 6, B000h), and that
`CPM3.SYS` does not embed the CCP image. `CPM3C.SYS` is staged at `SYS2_STAGE` (bank 5, 62C0h):
the bank-5 screen code must match the file byte for byte both after boot
and after the application tests (nothing may write into it), and `init`
copies the common stub behind it to F600h. `SCREEN 64` is checked against the
font binary pixel-for-pixel (two 4-pixel glyphs per attribute cell) and `DIR`
must switch to four entries per line. On a scratch disc, `run_screen_fonts`
loads the bundled `SERIF32.CH8` and CH8, PSF1 and PSF2 test fonts, then
compares all three bank-6 fonts after each command. It checks the prompt
pixels at 64 columns for both nibble alignments and the original mirrored
font. Short fonts must preserve codes outside 32–127. The PSF checks cover
both halves of a 512-glyph 16-row pair, an extended PSF2 header and a
Unicode table. Invalid widths, truncated files, missing files and extra
arguments must leave the fonts and width unchanged.

The runner also runs `SUBMIT SMOKE.SUB`, the
implicit `SMOKE` -> `SUBMIT SMOKE.SUB` chain, the missing-file path,
`$1`/`$2` substitution via `SUBMIT PARAM SMOKE.TXT *.TXT`, and the
missing-parameter error. The C: PIP/DATE flow runs on every build. A local
third-party `RENAME` is checked on a scratch copy with wildcard `DIR`.

Run `python3 tools/zx84_edge_test.py` for cases that need crafted discs,
simulated faults or key sequences. A patched write path makes `ERA` fail,
and the file and its blocks must survive. A disc with an unreadable
directory sector must take no new data. `SYSGEN` runs onto a target whose
files occupy other blocks than the source's, and every file must read back
unchanged. Terminal programs check that no escape sequence writes over
bank-4 code. `KM_KT_GET` must report keys that have no character, and `DUMP`
offsets must continue past 64K. `EDIT` cases compare the saved file with the expected text.

Run `python3 tools/zx84_pip_test.py` for PIP-specific checks. The runner
reads live 180K and 720K sectors to compare file contents, extent counts,
user areas and attributes, including a 4,097-record copy across the S2
boundary. It checks RAM disc round trips, text and binary joins, scripted
and keyboard input, archive changes, and failed copies. The FDC log must
show a physical read after a verified write. Watchpoints inject a readback
mismatch and a name collision during installation. Both must preserve the
old file.

For single-drive tests the runner supplies an absent unit 1 status byte
at the cold-boot probe. It exchanges 720K and 180K images in unit 0 at
the BIOS prompts and saves changed sectors before each eject. It checks
the status line, C: access, warm starts, resuming a submit script on A:,
and direct BIOS selections during `DISKTEST 30`. A raw `DD_L_SEEK` must
still reach physical unit 1 in zx84.

The PIP tests count actual prompts for a 72 KiB verified copy, two full
batches plus one record, wildcard groups and a reduced TPA with an RSX.
They compare the whole of bank 7 when C: is occupied or unavailable,
including a zero-length file in user 15. They also exercise reusing C:
after a full disc is cleared, a different driver layout, a reverse copy
and a destination that fills on the second pass.

`ERASE.COM`, `DIR.COM` and `DEVICE.COM` have their own checks (`run_erase_confirm`,
`run_dir_options`, `run_device`).  `ERA EC?.TXT [CONFIRM]` must ask about each
file in turn (Y erases, N keeps), `[C]` must do for a single name, a missing
name must say `No File` and a bad option must erase nothing.  `DIR` with
options is checked for `[FULL]` (heading, row, totals, `Used/Max Dir Entries`),
`[SIZE]`, abbreviations, several filespecs, the ambiguous/unknown/second-list
rejections, `[DATE]`, `[NOSORT]` against the default sort, `[LENGTH=n]`
repeating the heading, `[NOPAGE]` leaving no pause behind for the next command,
`[DRIVE=]`/`[USER=]` lists with `[MESSAGE]`, and the
`[RO]`/`[RW]`/`[SYS]`/`[DIR]` filters and their combinations (a scratch file
made R/O then SYS with `STAT`) and `[EXCLUDE]`.  `DEVICE` is checked for the
`NAMES`/`VALUES` displays, `LST:=CRT` (a `PIP LST:=SMOKE.TXT` must then reach
the screen), `LST:=NULL` (it must not), the direction and console refusals, the
serial-option refusal, `CONSOLE [LINES=n]`/`[PAGE]` and its range errors, and
the bare command's prompt.

Pagination is checked with `SETDEF [PAGE]` and the 30-line `PAGE.TXT`
fixture: `TYPE PAGE.TXT` must stop at `LINE 24` with the pager prompt shown
and `LINE 25`..`LINE 30` withheld, RETURN must resume and erase the prompt,
and `SETDEF [NOPAGE]` must print the whole file with no prompt and no key.

The rest of `SETDEF` is checked on a scratch image with a `TWIN.COM` and a
`TWIN.SUB` (plus `ONLYCOM.COM`/`ONLYSUB.SUB`).  `[ORDER=(SUB,COM)]` and
`[ORDER=(COM,SUB)]` choose which extension `TWIN` runs; `[ORDER=(COM)]`
rejects `ONLYSUB`; `[ORDER=(SUB)]` rejects `ONLYCOM` but still runs
`ONLYSUB` (`SUBMIT.COM` is loaded even though the order excludes `.COM`).
That last check is run last, because `SETDEF.COM` itself is a `.COM` and
cannot restore the order afterwards; the next boot resets the BDOS byte.
`[NO DISPLAY]`/`[DISPLAY]` are checked through the echo of a submitted
`DIR` line, `[TEMPORARY=C:]`/`[TEMPORARY=0:]` through the bare `SETDEF`
summary, and `[TEMPORARY=Q:]`, `[ORDER=(COM,COM)]`, `[ORDER=(SUB,XYZ)]`
and `[BOGUS]` must all report `SETDEF: syntax error`.  Finally the program
search path is set to `B:,A:` with a `PATHTEST.COM` that exists only on
the mounted B: image, then narrowed to `A:` so the same command prints
`?`; the bare `SETDEF` summary reports `Search path: B:,A:` and `A:`.

`DUMP.COM` is checked next: `DUMP` without an argument prints
`Usage: DUMP filename.ext`, `DUMP NOSUCH.TXT` prints `File not found`, and
`DUMP SMOKE.TXT` dumps the fixture (9 bytes with LF, 10 with CRLF,
depending on the checkout) plus its 1Ah record padding at 10, 6 and 14
bytes per line for the 51-, 32- and 64-column modes.  The checks look for
the first `0000:` line up to the line terminator, the `SMOKE OK..` ASCII
gutter, the line boundary at `0006:`/`007E:` or `0078:`, and the all-1Ah
record tail, then restore 51 columns.

`UNDELETE.COM` is checked last, because it boots a 180K scratch image.  On
the 720K test image it must refuse the layout (`16-bit block numbers`,
`only the 8-bit`), since it will not half-support a directory it cannot
safely scan for block conflicts. On the 180K scratch image, three copies of
`DUP.TXT` occupy separate blocks. After deleting the first copy in user 3,
restores into user 0 (default) and user 7 (read-only copy) must both report
`file already exists` and leave all four directory sectors unchanged.
`UNDELETE DUP.TXT R U=3` must recover the deleted copy. `TYPE DUP.TXT`
must then show `old` in user 3 and `current` in user 0.

On the same scratch image `DUMP.COM` is
erased, then `UNDELETE` must list it (`A: DUMP.COM`, `extent 0`, a record
count); `UNDELETE *.COM R` must refuse a wildcard and `UNDELETE NOSUCH.COM R`
must report no match.  `UNDELETE DUMP.COM R` plus `Y` must report
`Restored DUMP.COM` and `DIR` must list it again; the restored file is then
*run* with `DUMP DUMP.COM` and must actually dump its own code, which proves
the executable survived the round trip rather than just the directory entry.

`CRC.COM` is checked against the host, not against itself: every value it
prints must equal `zlib.crc32` of the file's `RC * 128` bytes as
they sit on the image, so the tool and the standard are cross-checked rather
than agreeing by construction. `CRC SMOKE.TXT` is a single record and
`CRC DISKTEST.COM` is longer than the tool's 8K buffer. `CRC *.COM` must hash
every match (every line left on the screen is compared, and `CRC.COM`,
`DUMP.COM` and `STAT.COM` must be among them), and a bare `CRC` must
print its usage. The strongest check is incidental: `PMAUTOAE.COM`'s line
reads `45EB98C6`, which is the CRC-32 `tools/fetch_pmautoae.py` verifies the
download against, so a real 31 KB third-party binary agrees with an
independently-recorded value.

16-bit block numbers are checked with the PCW DS/DD image built as`build/cpm3_720.dsk` (80 cylinders x 2 sides, 2K blocks, DSM=351).  The
runner mounts it on B: after boot, lists and types `HELLO16.TXT`, then runs
`DISKTEST 30` (T30 is the 16-bit block test, skipped when B: is not a
2K-block/16-bit-block disk).  T30 creates a file, writes 20 records, checks
F35, the F46 free-space delta (two blocks = 32 records), reads records back,
truncates with F99 to last record 4 (one block comes back) and deletes it, requiring
`T30 B16 16-bit blocks PASS`. T30 also selects A: with BIOS `SELDSK`
through F50 while BDOS has B: cached. F20 must still read the test file's
data from B:. When the same BIOS call falls between F17 and F18 in a
`'?'` drive scan, the first two entries must return the same 128-byte
directory record from B:.

`tools/zx84_negative.py` builds corrupted copies of the image and requires
that they do **not** reach `A>`:

```text
python3 tools/zx84_negative.py
```

Cases: missing/deleted `CPM3.SYS`, truncated allocation map, block number
past the end of the disk, deleted `CPM3C.SYS` (bank-5 screen code + common stub), corrupted
boot-sector checksum, deleted `CCP.COM` (boots, prints `CCP.COM missing`,
no prompt), an empty `CCP.COM` allocation map (same diagnostic), and no
disk in drive A:.  A `CCP.COM` that keeps only its first 1K block is
treated as missing (the loader checks the block map against the record
count) and gets the same diagnostic.  A `CPM3C.SYS` that keeps only its
first block, or either file whose first allocation block is past the end
of the disk, may print the signon but must not reach `A>`.

Optional-file cases (the boot must still reach `A>`): deleted `FONT64.BIN`
(and `SCREEN 64` is refused, width stays 51), deleted `FONT32.BIN` (and
`SCREEN 32` is refused, width stays 51), deleted `FONT51.BIN`, deleted
`RAMDISK.FID`, and a corrupted `OCFID` magic.  The two FID cases also check
that `drive_table_c_slot` stays zero, i.e. C: is not registered.

Both scripts exit 0 on success and 1 on a failed assertion. Set `ZX84_DIR`
or pass `--zx84` when the emulator checkout is not next to this repository.
The manual flow below remains useful for interactive debugging.

Run this after:

- `python3 tools/z80lint.py`
- `build.cmd`

The goal is to catch:

- boot regressions
- CCP command regressions
- BBC BASIC launch/exit regressions
- file operation regressions (`TYPE`, `ERA`, `REN`, `USER`, wildcard `DIR`)
- disk-performance regressions (extra retries or materially higher cycle counts)

## Test programs

`build/cpm3-test.dsk` carries these in addition to the distribution files; the
distribution image deliberately leaves them out.

| Program | Covers |
|---|---|
| `BDOSTEST` | BDOS functions F1-F37, F98, F104/F105, F107, F111/F112 and F152, one line of output per call; blocking console calls are skipped unless input is pending |
| `BIOSTEST` | Direct calls through the visible BIOS jump table (fn 2, 4-26, 28-29), each judged by its effect: `HOME`, `SETTRK`, `SETSEC` and `SETDMA` by what the next `READ` delivers, `WRITE` by changing a record and reading it back, `XMOVE` in both directions |
| `CHAINTST` | BDOS F47 chains to `SCREEN` through the command tail at 0080h; the program must not return.  `CHAINTST ARG` chains to a command with an argument, `CHAINTST KEEP` hands over drive C: and user 3 with F47's flag and `CHAINTST DROP` leaves the CCP on its own |
| `SYSTEST` | Stack balance, `MOVE`, the clock, page zero, TAB stops and F110 delimiters |
| `DISKTEST` | File, directory, extent and SCB behaviour, T1-T31; T30 is the 16-bit block test and only runs on a 2K-block disk |
| `REGTEST` | BDOS result registers: B = H across F12, F2, F25, F13 and F15 with D (the high byte of DE), IX and IY preserved; then A = L, B = H, for 8-bit results H = 0, and C, DE, IX and IY preserved, across 41 functions from F2 to F152 |
| `XTETEST` | The XBIOS terminal, disc and keyboard calls through `USERF`, including ink/border/speed, `SCR_RUN_ROUTINE`, `DD_*` and `KM_*` |
| `TERMTEST` | All screen modes and terminal escapes: cursor/erase/edit sequences, 32/51-column glyph rendering, status line and the 24x80 page flip (self-checked; the bitmaps are checked by the runner) |
| `FONTTEST` | Interactive character-set proof sheet: ASCII, line drawing (full-screen frame, single/double junction tables, T pieces, stubs), accented words, symbols, maths and control codes; `N`/`P`/`1`-`6`/`W`/`R`/`Q`, and the same pages at 32, 51 and 64 columns (every printable code 20-FF at each width) |
| `INPTEST` | Reads a line with F10 and prints it back (proves a submit file can drive a program); `INPTEST EDIT` checks backspace, buffer-full truncation and Ctrl-C |

The smoke runner exercises all of these except `REGTEST`: `REGTEST`
has its own harness, `tools/zx84_regtest.py`.  `INPTEST` is driven by the
profile and submit-file checks rather than directly.

When `references/binaries/PMAUTOAE.COM` is present (see
`tools/fetch_pmautoae.py` and `docs/third-party-tests.md`), the runner also
self-extracts the PMARC toolkit on the test image and does a compression
round trip: `PMAUTOAE` must report `Extracting OK` for all ten members,
`PMARC TEST.PMA SMOKE.TXT` must build the archive and
`PMEXT TEST SMOKE.TXT=COPY.TXT` followed by `TYPE COPY.TXT` must print
`SMOKE OK`.  The check removes what it wrote, because a later `STAT *.TXT`
counts files.  Without the local copy it is skipped.

### Running them on Locomotive's CP/M Plus

The programs also run on Locomotive's CP/M Plus v1.0, the system a real +3
boots, which is how to tell what is CP/M 3 behaviour from what is ours.  Boot
Locomotive's disc and run them from the test disc, which must be in the drive
you run from: they act on the drive they are started from (`B:` if you
`B:` first), not on `A:`.  They create, delete, format and rewrite things
there, so use a scratch copy of the disc.

| Program | On Locomotive's |
|---|---|
| `SYSTEST`, `XTETEST`, `BDOSTEST`, `DISKTEST` | Pass; the checks that are about this system only show `SKIP` |
| `BIOSTEST` | Does not run there yet: it calls every BIOS function through the jump table, which CP/M 3 supports only for console and list calls (the rest must go through `F50`) |
| `CHAINTST` | Runs `SCREEN` |
| `FONTTEST` | Works; `W` does nothing there (no 32 or 64 columns) |
| `INPTEST` | Reads and prints a line |
| `REGTEST` | Not yet run there with its result-register checks.  CP/M 3 specifies `BA = HL`, so `B` and `L` should show `+`; `D`, `X` and `Y` may show `-`, because DE, IX and IY are kept only by this BDOS |
| `TERMTEST` | Says it cannot run there and stops: it reads this system's character buffer |

Each of the five detects our system once, with `F120` (our private SETDEF
order byte: 0-3 here, `FFh` on any other CP/M 3), and prints `SKIP` for what
is ours.  The skips and why:

- **Not CP/M 3 behaviour.**  `F59`, `F107`'s serial number, our private
  `F120`-`F123`, the clock check that reads our SCB
  from common memory, `KM_KT_GET` as a queue that gives back what
  `KM_KT_PUT` put in (on Locomotive's the tokens are typed into the console),
  and the string limits of `KM_SET_EXPAND`.
- **Locomotive's differs and ours is kept.**  `F40` zero fill (records
  before the target in a fresh block are not zeroed there), what `F108`
  returns after a set (a CP/M 3 free choice), `F50` function 27 (the
  manual says A = 0; Locomotive's returns 1Bh) and the `SECTRN` result with
  no table (CP/M 3 allows the logical sector).
- **Things only we restrict.**  A bank other than 1 in `DD_FORMAT`,
  `DD_L_READ`/`DD_L_WRITE`; a bad spec in `DD_L_XDPB`/`DD_L_DPB`; an XDPB
  below `C000h`.  Locomotive accepts bank 0 as a real bank, so the call
  succeeds and writes: `XTETEST` must not make it there.
- **Needs a person.**  `KM_SET_KEY` and key repeat need a key pressed or
  held; `BDOSTEST` asks for a `K` at `F6` `FDh`.
- **No device.**  `F4`, `F5`, `F112`, and `BIOSTEST`'s `LIST`, `AUXOUT` and
  `AUXIN` ask the BIOS for status and show `SKIP (device not ready)`: with
  nothing attached the real calls wait for ever.

Where our OS differs from Locomotive's in ways a program could see:

| | Ours | Locomotive's |
|---|---|---|
| `KM_KT_PUT` | private token queue | types into the console |
| Console width in the SCB (`conwidth`) | 50 for 51 columns | 49 (it calls it 50 columns) |
| `DD_FORMAT`/`DD_L_READ` bank 0 | refused | accepted |

The other differences found by running these on Locomotive's have been
fixed in ours: `F47`'s NUL-terminated line, `F7`/`F8` as AUX status, page-zero
`0004h` kept by the CCP, `F45`'s `FFh`/`FEh` modes, `F99`'s last-record
argument, `H` = 0 after a successful multi-sector call, the `CRT`/`LPT`/`SIO`
device names, `F49` offset 99, `F50` function 27, the bank numbers (0 =
system, 1 = TPA) in `SELMEM`/`SETBNK`/`XMOVE`, the XDPB's Flags `60h` and
Freeze 0, and `CD_INFO`'s second-drive flag.

## Setup

Start the emulator and boot the image:

```text
model +3
load build/cpm3-test.dsk
disk_boot
run 1000
```

After the initial boot reaches a clean `A>` prompt, save a reusable baseline:

```text
save build/prompt.szx
```

For individual command checks, reload that snapshot instead of rebooting the
disk image:

```text
load build/prompt.szx
```

Find the screen buffer address from the BIOS listing:

```text
rg "char_buffer" build/bios.lst
```

`char_buffer` is an `equ` constant (currently `0xA000`) in **bank 6**.
Use that address with the emulator's memory viewer and select bank 6.
OCR is not reliable with the 5px font, so prefer the character buffer over OCR.

## Performance Notes

At each disk-heavy step below:

- inspect `fdc_log`
- confirm there are no retries
- note the cycle counts for comparison with previous runs

Treat retries as a bug. Treat a noticeable cycle-count increase across the same
workflow as a regression to investigate before committing.

The automated runner does a small version of this: after boot it measures
`TYPE SMOKE.TXT` and `DIR` from the prompt to the next prompt using the
emulator's T-state counter and fails above 25,000,000 and 15,000,000 cycles
respectively.  Those numbers include the fixed typing delay (the `type` tool
runs frames while pressing keys); the current measurements are about 10.4M
and 6.2M, so the budgets are roughly 2x headroom rather than a tight bound.

## Test Flow

## Fast Regression Gate

Use this shorter gate whenever boot/common/BDOS layout changes:

```text
model +3
load build/cpm3-test.dsk
disk_boot
run 1000
```

Read `char_buffer` (bank 6, address from `build/bios.lst`) and require:

- the signon line contains `Open CP/M +3`
- the signon line reports the expected TPA size
- a later row contains `A>`

Then run:

```text
type "DUMP RPED.SUB`enter`"
run 2000
```

Read `char_buffer` again and require:

- the command line contains `A>DUMP RPED.SUB`
- output contains `0000:`
- execution is not spinning in common-memory copy code

`RAMDISK.FID` is included in the default disk image, so the boot path
already exercises `load_fid` on every build. Watch for `A>` to appear —
if the boot hangs after `Open CP/M +3`, suspect a FID/layout regression
in page-zero setup, the BDOS stack, or the bank-4 system image.

### Invalid drive

Run:

```text
DIR D:
```

Require `No File` and no directory listing from the previous drive.  An
invalid drive must return "not found" instead of searching the last cached
drive.

### System / console regression suite

Run:

```text
type "SYSTEST`enter`"
run 2500
```

Require all of:

- `STACK OK`, `MOVE OK`, `CLOCK OK`
- `P0 PASS`
- `TAB:` followed by `A       B` (`A` in column 0, `B` in column 8)
- `DELIM PASS`

`SYSTEST` covers the stack, page-zero, tab and delimiter checks.
A stack failure stops the run; the other checks continue after a failure.

Then run `DIR`: the listing must be normal.  A garbled/run-on listing means
the F110 delimiter leaked into the CCP's `$`-terminated messages instead of
being reset at warm boot.

### XBIOS TE regression suite

Run:

```text
type "XTETEST`enter`"
run 1200
```

Press the keys it asks for: Z, CAPS+X, then A and B held for a second each.
Require `Failures: 00` and `DONE`, with no `FAIL`.  It refuses to run in
24x80 or with less than a full TPA (it uses memory up to `EFFFh`).
`XTETEST` calls every implemented TE entry through `USERF`: `TE_ASK`
reports `51x24`, `TE_RESET` clears, the ink/border tests change the
palette, and `TE_SET_SPEED` is accepted.  Test 4 disables then enables the
status line with `TE_STL_ON_OFF`, checks `TE_STL_ASK`'s A/Zero contract
and that `TE_ASK` drops to 23 rows, then disables it again and checks that
24 rows come back.  Test 7 stages a routine at
`D000h`, runs it via `SCR_RUN_ROUTINE`, checks DE/HL/IX/IY pass-through
and leaves:

- `5Ah` in the screen attribute plane (bank 5, `5800h`-`5AFFh`); it is
  written to the bottom-right cell (`1AFFh`/`5AFFh`) and may scroll
- `01h` in the common-memory flag at `D100h`

On OpenCP/M, test 7 also saves both fonts via a SETFONT-style callback,
copies 2,056 bytes through the PSF2AMS interface and checks the last wide
byte, the first narrow byte and a byte beyond the requested range. It
restores the saved pair. The runner compares all 4K against the initial
fonts before sending the keyboard input for test 19.

Test 8 runs the phase-1 disc calls: it loads the standard XDPB template to
`D200h`, spins the motor up, seeks track 0, reads the first sector ID and
checks the result buffer, then stops the motor.  `DD_L_SEEK` goes out to
track 5 and back, and a raw READ ID must name the track each time.  It also
verifies that `DD_L_ON_MOTOR` and `DD_L_T_OFF_MOTOR` preserve every
register.

Test 9 runs `DD_LOGIN` (checking the returned disc type, ALV and hash
sizes), reads the boot sector with `DD_READ_SECTOR`, writes it back
unchanged with `DD_WRITE`, and checks `DD_CHECK_SECTOR` reports both equal
and different buffers correctly.  It then complements the last sector of
track 0, which no boot code uses, reads it back and restores it; sector 1,
read in between, must differ from sector 0.  Buffers are wiped before each
read, so a call that transfers nothing cannot pass.  It also confirms
`DD_FORMAT` rejects an unsupported bank without formatting.

Test 10 is the destructive format check.  It only runs when the harness
puts the signature `FMT!` at `DC00h`, which the program clears at once so
that a second run cannot format.  It builds a standard 9-sector header table
at `D500h`, formats track 39 with filler `A7h`, reads the track back and
checks the data area, then reads the sector ID.  It then copies the XDPB,
sets 8 sectors/track, formats track 38 with an 8-entry header at `D520h`,
checks `READ ID` never reports sector 9, asks for the missing ninth sector
and requires that read to fail instead of wrapping onto sector 1, then reads
the eighth sector back.  The probe stays
on the freshly formatted track inside the normal 42/80-track geometry; it
never seeks past the disc.  The smoke runner clears the FDC log after this
scratch test so the deliberate error is not mistaken for a real retry.
It then fills a 1K buffer at `C000h` (`AAh` then `55h`) and writes sectors
1-2 of track 38 with one `DD_L_WRITE` WRITE DATA MULTIPLE command (EOT=2),
then reads each sector back with `DD_L_READ` and compares the halves.  The
smoke runner does this on a scratch copy and uses `sector_read` to confirm
the filler.

Test 11 applies the default `DD_SETUP` parameter block at `D600h`.  The
smoke runner then checks the translated fields: `motor_off_ticks=250`
(50 × 100 ms in 50 Hz frames), `fdc_spec1=4Fh` (SRT 4 = 12 ms step, HUT
15) and `fdc_spec2=05h` (HLT 2 = 4 ms head load, non-DMA).

Test 12 builds a standard +3 10-byte disc specification at `D700h`, calls
`DD_L_DPB` and checks the 17-byte DPB at `D800h`: SPT=36, BSH=3, BLM=7,
EXM=0, DSM=174, DRM=63, AL0=C0h, AL1=00h, CKS=16, OFF=1, PSH=2, PHM=3.

Test 13 runs `DD_L_XDPB` with the same spec and checks the 27-byte XDPB at
`D820h`, including the extension: sides=0, tracks=40, sectors=9, first
sector=1, sector size=512, gap1=42, gap2=82, flags=60h, freeze=00h.
It also checks the track count and first sector number of the four
`DD_SEL_FORMAT` templates.

Test 14 drives `DD_L_READ` directly: a READ ID command returns seven
result bytes with a valid R, and a READ DATA command reads the boot sector
into `D300h` and returns a clean result phase.  Sector 2 read this way must
match `DD_READ_SECTOR` with E = 1.

Test 15 uses `DD_L_WRITE` with WRITE DATA to complement sector 9 of track
0, re-reads it with `DD_L_READ`, compares it and puts it back.

Test 16 calls `KM_SET_SPEED` with H=10, L=5 (exercising the setter), then
test 27 sets 0/0: the runner checks both stored words are 256 scans, the
documented meaning of zero.  The repeat path itself reads those variables
(`_kbd_scan`).

Test 31 proves the timings actually drive auto-repeat.  It sets delay 1 /
rate 1, the runner holds a key for 60 frames, and the test counts the
characters until 2000 empty reads (at least three must arrive).  It then
sets delay 250, holds another key for the same 60 frames and requires
exactly one character: the start-up delay outlasts the hold, so a repeat
that ignored the stored timings would fail the second half.  It leaves 0/0
in place so the test-27 read-back still sees 256.

Test 28 reads two sectors with one raw READ DATA command, checks that bank 0
transfers nothing, and asks for a sector that is not on the track: the raw
call must still return its result bytes and `DD_READ_SECTOR` must report
error 3.  The runner allows for that one
sector ID in the FDC log.

Test 32 checks the argument guards of `DD_FORMAT`, `DD_READ_SECTOR`,
`DD_WRITE` and `DD_CHECK_SECTOR`.  All return before any FDC access, so
the boot disk is untouched: A=9 with carry clear for an XDPB below `C000h`
or a bank other than 1, A=0 for unit 2 (units 0 and 1 are the two FDC drives
the disc calls address).  An unknown entry must return `FFh`.

Test 17 calls `KM_KT_PUT` twice (shift 08h/key 2Bh, then 00h/1Fh) and
verifies BC survives.  Test 18 then drains both with `KM_KT_GET`, checks
the returned shift/key pairs, that an empty queue returns carry clear, and
that DE/HL survive the call.

Test 19 remaps the Z key (raw key 1) to `Q` in the normal translation table
with `KM_SET_KEY`, prints `19.KTAB..` and polls the keyboard without echo
until a key arrives.  The runner waits for that marker, presses Z and then
waits for `19.KTAB..OK`; the test restores the built-in mapping afterwards
and the runner checks `KMTAB[4]` is `FFh`.

It then repeats the exercise on the CAPS table: X (raw key 2) is remapped to
`Q`, the runner presses CAPS+X (`shift+x` in the MCP) and waits for
`19.CAPS..OK`, which proves the CAPS-shift index and mask work through the
real scanner, not just the setter.  Short polling steps are used because the
run races on to tests 20-30 once the key arrives.

Test 20 stores `HELLO` under expansion token `85h` with `KM_SET_EXPAND`,
checks that token `7Fh` and a 32-character string are rejected, and the
runner reads back the slot at `A9A0h + 5*32` (length 5 plus `HELLO`).

Tests 21-23 cover the remaining dispatched IDs: `CD_VERSION` (machine 3,
version 0.9; 1.0 on Locomotive's), `CD_INFO` (A = `FFh` or 0 as unit 1's drive status says,
8 banks) and
`DD_DRIVE_STATUS` (unit 0 ready/track 0 with the head bit, unit 1 not
fitted, B/DE preserved).  Test 24 fills the key queue to 16, checks the
17th token is dropped, drains it in order, then runs 20 put/get cycles to
exercise head/tail wrap; the runner checks count 0 and that head and tail
have moved on by 38 places, 6 round the 16-entry ring.

Test 25 sets `KM_SET_KEY` entries in the CAPS, SYMB and EXTEND tables
(single and combined masks), then checks that an invalid key number (40)
and a zero mask leave the entry unchanged.  The runner reads the table
back, then restores those entries so later upper-case typing is unaffected.

Test 26 exercises `KM_SET_EXPAND` boundaries: token `80h` with length 0
(no-op copy), the same token with an over-long 32-byte string (rejected,
slot stays empty), token `9Eh` with the maximum 31 bytes, and invalid
token `9Fh`.  The runner checks the empty slot and the full 31-byte slot
at `A9A0h + 30*32`.

Test 33 parks the cursor with `ESC Y`, sets a 4x10 viewport at (2,3) with
`ESC X`, and calls `TE_ASK`: it must report `B=2 C=3 D=3 E=9` with the
cursor clamped into the rectangle (`H=L=0`).  It restores the
full-screen viewport with `ESC X 0 0 23 50` before it judges or prints
anything.
The viewport state lives in bank 6 (`A73A-A73F`), and the loader stages
the screen row-address table at `A890` so it costs no image space.

### Screen suite (`TERMTEST`) and `SET24X80`

Run:

```text
type "TERMTEST`enter`"
run 1200
```

`TERMTEST` is the single screen-driver regression.  It checks the cursor
sequences (`ESC Y`, `ESC H`, `ESC A/B/C/D` including clamping, `ESC j/k`),
the widths (`ESC 3 0/1/2`, `ESC y`), page mode (`ESC 4`, and `ESC 3`
cancelling it), the status line (`ESC 0/1`, `TE_STL_ASK` and the 23-row
viewport; the row's `HH:MM` clock is checked by the runner, below),
wrapping (`ESC v/w`), the erase/edit sequences (`ESC E`, `J`,
`K`, `d`, `l`, `o`, `L`, `M`, `N`, `I`; `L`, `M` and a line feed on the last
row also inside a narrow viewport) and 24x80 (`ESC x/y`, `TE_ASK`
width 80, `LG_BUF` writes, auto-flip and the visible-window mapping).
An F9 string crosses the right edge and returns to column zero. An F111
block backs up into the overlap after crossing the edge. The checks cover
the final page, the hidden text, and the last visible row with the status
line off.

Screen contents are read back by a small position-independent reader that
the program copies to `D000h` and runs through `SCR_RUN_ROUTINE`
(XBIOS `0x00E9`): it reads `char_buffer` (`A000h`, bank 6) and `LG_BUF`
(`5B00h`, bank 5) with the screen banks paged in, so the erase/edit checks
compare real cells rather than asking a human.  Each test prints
`<name>..OK`; a mismatch prints `TERMTEST..FAIL <name>` and waits for a
key so the screen can be read before the warm boot.

The last three phases leave the screen on a known state and block on a
key, so the runner can compare the bitmap:

| phase | screen | reference |
|---|---|---|
| `VIS32` | 32 columns, a 32-character line on row 0 | `font32.bin`, byte-aligned |
| `VIS51` | 51 columns, a 51-character line on row 0 | `font51.bin`, 5px pitch |
| `TERMTEST..OK` | 24x80 page 29 (`W` at col 29, `Q` at 51, `Z` alone at row 16 column 79) | `LG_BUF`, 5px pitch, offset 29 |

`tools/zx84_smoke.py` renders each reference itself from the character
buffer (the 24x80 case uses `LG_BUF` and the page offset at `A8C2h`) and
requires an exact match for all eight scan lines of each checked row.
For 24x80 it checks all 24 rows of both the bitmap and `char_buffer`,
including empty rows and the row with only its last logical cell occupied.
It sends EXTEND+Enter to flip back to page 0 and repeats the checks,
presses a key to let `TERMTEST` leave 24x80, and
verifies the 51-column prompt, the 24x80 flag (`A8C1h`) and `scr_cols`
are restored.  A wrong shift direction, a bad exposed-column source, a
missing 51-column clip or a stale byte on either side of the shift fails
here.

The runner then exercises `SET24X80.COM` from the prompt: no argument and
`ON` must enter 24x80, `OFF` must leave it, the prompt must still appear,
and `SET24X80 JUNK` must print `SET24X80 [ON|OFF]`.  After each switch it
reads `mode80` (bank 6, `A8C1h`) and requires the expected state.

The status-line clock is checked by the runner as part of the escape group,
not by `TERMTEST`: `scb_minute` (bank 3) is written through `write_memory`,
the keyboard is polled so `_clk_tick` runs, and row 23 of `char_buffer` must
show `HH:MM` for minutes 0, 59, 60, 725 and 1439 — right-aligned, and one
cell short of the edge so 24x80's `>` marker still lands in the last column.
In 24x80 the runner then flips to the right page and back with EXTEND+Enter:
the row must show `<` in the first cell and then `>` in the last, and all 32
attribute cells of row 23 (bank 5, `5AE0h`) must hold `scr_attr`.  The flip
redraws the row while the page is hidden with ink = paper, so a marker drawn
in that form is in `char_buffer` but invisible on screen.
The row is then read back at 32, 51 and 64 columns and in 24x80, and must be
blank once `ESC 0` disables the line.

The wide-tool pass then checks that the tools actually use the 80 columns.
Before entering 24x80 it reads `lg_auto` (bank 6, `A8C3h`) and requires 0, so
auto-flip is off at cold boot; after `SET24X80 ON` it runs `DIR` and requires
`lg_off` (`A8C2h`) to still be 0, so output past the window did not move the
page.  It then reads `LG_BUF` (bank 5, `5B00h`) and requires `DIR` to lay out
five entries per line (four ` : ` separators) with no line longer than 79
characters, and `DUMP SMOKE.TXT` to show 16 bytes per line: the needle
`0000: 53 4D 4F 4B 45 20 4F 4B` and a full `0070:` row of 16 `1A` bytes must
both appear.  `SCREEN` must report 80 columns, and `SET24X80 OFF` must
restore the F49 console width to 51.

### BDOS file regression suite

Run:

```text
type "DISKTEST`enter`"
run 3000
```

Require every line from `T1 Search PASS` through `T31 F99 extents PASS`
(`T30` shows `SKIP` unless B: has 2K blocks) and `All tests done.` in `char_buffer`.  T10 (`F46 free space`) is a real
accounting check, not a stub: the count is non-zero, drops by 8 records
after writing one 1K block, and returns to its original value once the
file is deleted.

T31 cuts a file of 200 records with F99 inside its second extent and then
inside its first, which must remove the second extent's directory entry.  A
read-only file and a missing one are refused.

T23/T27/T28 cover the F44 multi-sector path: T23 reads four records of
`CPM3.SYS` in one `F20` (count 4, H=0) and compares them with four
single-record reads. T27 writes 21 records to A: in one `F21`, checks
CR and RC and compares every byte after reopening the file. It also limits
the open FCB to seven records for a short read, checks the count on EOF
and verifies that the eighth record's sentinel survives. T28 writes four
records to C: and reads each marker back.

The smoke runner repeats T7 in isolation and checks the FDC log. Its three
individual record writes alternate between the same data and directory
sectors. After the first data write, neither sector needs another read
through the last directory update. T5 removes the test file.

The runner repeats T27 in isolation and checks for nine physical writes.
The sequence is entry creation, five full sectors, one partial sector,
one directory update and deletion. The 21 records span three 1K blocks
or two 2K blocks. Only the partial sector needs a pre-read. The directory
sector must stay cached between entry creation and the update. The EDIT test also
checks a saved file by CRC across an extent boundary and a short final group.

`F17 SEARCH1` also searches with S2 (FCB+14) set to `0CDh`, which must still
find the file because the search clears S2 unless EX is `'?'`.
`F152 PARSE : PASS` parses `  b:foo.Txt;pw` (drive, case folding, type and
password; HL = 0), `*.C=X` (`?` fill; HL at the `=`), `Q:X` and a
nine-character name (both HL = 0FFFFh).

`BDOSTEST` also reports the four calls that have no on-disk program of their
own: `F37 RESETDRV : PASS` checks that resetting A: clears its login bit
and that a subsequent F31 logs it in again, `F98 CLEANUP : PASS` checks the
no-op clean-up contract, `F107 SERIAL : PASS` compares the six bytes written
to the TPA buffer with `OPNCP3`, and `F112 PRTBLK : PASS` checks that the
printer control block is accepted and discarded (the printer is not fitted).
The smoke runner requires all four `PASS` lines, and the `F17` and `F152`
ones.

`BIOSTEST` calls the BIOS entries directly through the common-memory
`bios_visible` wrappers rather than the BDOS: `CONST`, `CONOUT`, `LIST`,
`AUXOUT`/`AUXIN`, `HOME`, `SELDSK`, `SETTRK`/`SETSEC`/`SETDMA`, `READ`,
`WRITE`, the status stubs, `SECTRN`, `DEVTBL`/`DEVINIT`/`DRVTBL`, `MULTIO`,
`FLUSH`, `MOVE`/`XMOVE` and `SETBNK`.  The disc test complements the last
record of track 0, which no boot code uses, reads it back and restores it;
nothing is written unless it could be read first.  The runner compares the
whole track before and after.  `BOOT`/`WBOOT`, blocking
`CONIN`, `BNKSEL` and the XBIOS `USERF` entry are deliberately not called.
The runner requires every `Bnn name : PASS` line and `BIOS DONE`.

`CHAINTST` calls BDOS F47 after putting `SCREEN` in the command tail at
0080h.  F47 sets the CCP chain flag and warm-boots; the CCP must run the
tail instead of prompting, so `CHAINTEST START` is followed by
`Mode: 51 columns` and a fresh `A>` without `CHAINTEST RETURNED`.

The runner reads `fdc_log` after every group of checks and fails on a sector
that was not found, a refused write or an invalid command.  Retries show as
repeated "not found" lines; `fdc_log` must stay free of them.  A `FAIL` on T4 usually means the directory
cache key/sector was corrupted; a `FAIL` on T11 means an extent's RC/alloc
was not flushed.

### 1. Boot and initial directory

At the CCP prompt, run:

```text
DIR
```

Check:

- the screen buffer shows the signon line and a directory listing
- `fdc_log` shows normal reads with no retries

### 2. Launch BBC BASIC and run a program

At the CCP prompt, run:

```text
BBCBASIC
```

Then type:

```text
10 PRINT "Hello"
RUN
```

Check:

- the screen buffer shows the BBC BASIC banner or prompt
- after `RUN`, the screen buffer contains `Hello`
- `fdc_log` does not show retries during launch

Exit BBC BASIC:

```text
QUIT
```

Check:

- control returns to the CCP prompt cleanly

### 3. Directory again

Run:

```text
DIR
```

Check:

- the CCP prompt and directory listing still render correctly
- `fdc_log` remains retry-free

### 4. TYPE a SUB file

Run:

```text
TYPE RPED.SUB
```

Check:

- file contents display in the screen buffer
- `fdc_log` remains retry-free

### 5. Rename the SUB file

`miniccp` has a built-in `REN`, which takes `NEW=OLD` or `NEW OLD` (both in
RENAME.COM's new-then-old order). `RENAME.COM` itself is not bundled; the
scripted smoke test adds it to a scratch copy of the DSK when the reference
binaries are present.

Run:

```text
REN TEST.SUB=RPED.SUB
DIR A:*.SUB
```

Check:

- the wildcard directory shows `TEST.SUB`
- `RPED.SUB` no longer appears
- `fdc_log` remains retry-free

### 6. Optional cleanup

To restore the original filename before finishing:

```text
REN RPED.SUB=TEST.SUB
DIR A:*.SUB
```

Check:

- `RPED.SUB` is present again

### 7. C: ramdisk — copy a COM and execute from it

Requires the build to have included `RAMDISK.FID` (rebuild with
`build.cmd --add build\RAMDISK.FID` if it isn't already on the disk).

At the CCP prompt:

```text
DIR C:
PIP C:=A:DATE.COM
DIR C:
C:
DATE
A:
```

Check:

- the first `DIR C:` shows an empty directory (`No file` or similar) — proves
  C: is registered and the FID's `rd_init` zeroed block 0
- `PIP` completes without error; `fdc_log` shows reads of `DATE.COM` from A:
  but **no FDC writes** (C: writes go through `rd_write` into bank 7)
- the second `DIR C:` lists `DATE.COM`
- `C:` switches the prompt to `C>`
- `DATE` runs from C: and prints the current date/time — proves the FID's
  `rd_read` deblocked the COM correctly into the TPA via `copy_record_to_tpa`
- returning to `A:` works

If `DIR C:` reports an invalid drive, `load_fid` either didn't find
`RAMDISK.FID` or the magic check failed — check `_fid_block` and the FID
header at `0x9000` in bank 6.

## Suggested MCP Input Pattern

When driving the emulator interactively, the typical pattern is:

```text
type "DIR"
key enter
```

Repeat that for each command (`BBCBASIC`, `RUN`, `QUIT`, etc.). After each
step, inspect:

- screen contents via `char_buffer`
- disk behaviour via `fdc_log`

## Commit Gate

Before committing, this smoke test should pass with:

- successful boot
- correct screen-buffer contents at each checkpoint
- BBC BASIC launch, `RUN`, and `QUIT` working
- successful `TYPE`, `ERA`, `REN`, and wildcard `DIR`
- no FDC retries
- no unexplained cycle-count regression
