# OpenCP/M +3

A brand-new CP/M Plus (CP/M 3.1) for the ZX Spectrum +3, written from scratch.

Boot the disc and you get the familiar `A>` prompt, a choice of 32, 51 or 64
column text, an 80-column virtual screen, a RAM disk, a full-screen editor and
a set of disc tools — and the classic CP/M software of the 1980s (WordStar,
dBASE II, Turbo Pascal, the Infocom adventures and plenty more) runs on it.

The BIOS, BDOS, command processor and utilities are original Z80 assembly,
written from the published CP/M 3 documentation and the +3's hardware manuals.

<p align="center">
  <img src="docs/images/boot.png" width="544"
       alt="The sign-on message, the RAM disk loading as C: and a DIR of the distribution disc in 51 columns">
</p>

## Getting started

Use `cpm3.dsk`, the 180K distribution disc:

- **In an emulator** — select a Spectrum +3, insert `cpm3.dsk` in drive A: and
  choose **Loader** from the start-up menu.
- **On a real +3** — write `cpm3.dsk` to a 3" disc (or put it on a Gotek or
  similar drive emulator) and choose **Loader**.

After a few seconds you are at the `A>` prompt. Type `DIR` to see what is on
the disc and `HELP` for the built-in commands.

To build the disc yourself, see [Building from source](#building-from-source).

## How it compares with Locomotive's CP/M Plus

OpenCP/M contains none of the original code. It adds 64-column text,
a full-screen editor and file recovery, but lacks serial and parallel
port support.

In the zx84 emulator, OpenCP/M drew characters in 51-column mode at
**2.36×** the speed of CP/M Plus 1.0 and scrolled at **1.41×**. On a
180K disc, it read a 16 KiB file at **1.46×** the speed and saved it
at **1.89×**.

[Compare features, compatibility and all benchmark results](docs/comparison.md).

## Using the system

### The screen

| Width | Font | Command |
|---|---|---|
| 32 columns | 8 pixels | `SCREEN 32` |
| 51 columns | 5 pixels | `SCREEN 51` (the default) |
| 64 columns | 4 pixels | `SCREEN 64` |
| 80 columns | current font | `SET24X80` |

<p align="center">
  <img src="docs/images/screen-32.png" width="32%" alt="DIR in 32 columns">
  <img src="docs/images/boot.png" width="32%" alt="DIR in 51 columns">
  <img src="docs/images/screen-64.png" width="32%" alt="DIR in 64 columns">
  <br><sub>The same <code>DIR</code> in 32, 51 and 64 columns</sub>
</p>

Try the included serif font with `SCREEN 32 SERIF32.CH8`. Use
`SCREEN 32 FONT32.BIN` to restore the default.

To load a custom font, give the filename after the width, as in
`SCREEN 51 MYFONT.CH8` or `SCREEN 64 B:SMALL.CH8`. Each width keeps its own
font until you replace it or cold boot. To restore a single font from the
boot disc, use its original file, for example `SCREEN 64 A:FONT64.BIN`.

Use a raw CH8 file with eight rows per character and one byte per row.
A 96-character file (768 bytes) replaces Spectrum codes 32–127 and leaves
the other characters alone. A 256-character file (2,048 bytes) replaces
the whole set.

- At **32 columns**, use all eight pixels.
- At **51 columns**, put the five pixels on the left.
- At **64 columns**, put the four pixels on either the left or the right.
  `SCREEN` detects the alignment once for the whole font.

For an uncompressed PC Screen Font, use the `.PSF` extension. `SCREEN`
reads PSF1 and PSF2 fonts up to eight pixels wide and either 8 or 16 rows
high. It combines adjacent rows of a 16-row font and uses the stored glyph
order, ignoring Unicode mappings. The same 96- and 256-character rules
apply. For a 512-glyph Spectrum +3 pair, `SCREEN 32 BOLD.PSF` selects
the first 256 glyphs and `SCREEN 51 BOLD.PSF` selects the second 256.

John Elliott’s self-loading PSF2AMS fonts can also be run directly.
For example, running `BOLD` from his [font collection](https://www.seasip.info/Unix/PSF/Amstrad/Setfont/)
installs both sizes without changing the current width. His SETFONT 1.02
can save both fonts with `SETFONT BACKUP.UDG /S` and restore them with
`SETFONT BACKUP.UDG`. These utilities leave the 64-column font alone.

The 80-column screen is a virtual one: the Spectrum shows part of it, and
**EXTEND+Enter** flips to the other half. `<` and `>` on the status line show
when text is hidden off either edge. `SET24X80 OFF` goes back to normal.

<p align="center">
  <img src="docs/images/24x80-left.png" width="49%"
       alt="The left half of an 80-column DIR, with > on the status line">
  <img src="docs/images/24x80-right.png" width="49%"
       alt="The right half of the same DIR after EXTEND+Enter">
  <br><sub>An 80-column <code>DIR</code>: the left half, then EXTEND+Enter for the right</sub>
</p>

The bottom line can show a status line with the time (`ESC 0` / `ESC 1` turn
it off and on).

### The keyboard

| Keys | Does |
|---|---|
| BREAK (Caps Shift+Space) | ESC |
| EXTEND (Caps Shift+Symbol Shift) then a letter | that control key |
| EXTEND+Enter | flip halves of the 80-column screen |
| Caps+5/6/7/8 | cursor keys |
| Caps+0 | delete |

### Typing commands

The command line is a proper line editor: **cursor up** (or EDIT) on an
empty line brings back the previous command, the cursor keys move along it,
typing inserts, Caps+0 and Caps+9 delete, and EXTEND+K / EXTEND+X delete to
the end or the start. The same editor works in any program that reads a line
of input from CP/M.

These commands are built in:

| Command | Does |
|---|---|
| `DIR [filespec]` | list files (`DIR *.COM`) |
| `DIRSYS` / `DIRS` | list the system (hidden) files |
| `ERA filespec` | delete files (asks first when there is a wildcard) |
| `REN new=old` | rename a file |
| `TYPE filespec` | show a text file, a screenful at a time |
| `USER n` | change user area (0-15) |
| `HELP` | list the built-ins |
| `A:` `B:` `C:` | change drive |

If the destination exists, `REN DST.TXT=SRC.TXT` asks `delete (Y/N)?`.
Answering `N` keeps both files. After `Y`, REN refuses the replacement if
either file is read-only. Otherwise it saves the destination under a free
name from `RENBAK00.TMP` through `RENBAK09.TMP` until the rename succeeds.
If all ten names are taken, both files stay in place. If REN prints
`Check backup`, inspect the named file before deleting it.

Anything else runs the program of that name, so `EDIT LETTER.TXT` runs
`EDIT.COM`. Type `NAME.SUB` to run a submit file when a program has the same
name; other file types are not programs. `DIR` and `ERA` take an option list too (`DIR [FULL]`,
`ERA *.BAK [CONFIRM]`), and several commands can go on one line separated by
`!` (`DIR!TYPE README.TXT`).

On a single-drive +3, use `A:` and `B:` for two different discs. Start with
A: in the drive. For example, `PIP B:=A:EDIT.COM[V]` copies and verifies the
editor. Each time the bottom row asks for a disc, insert the one named and
press a key. **Check the letter before pressing a key.** The system relies
on you to supply the right disc. The status line, when enabled, shows which
disc is in the drive. A second physical drive fitted at boot gets B: directly.

This applies to file commands. Raw disc tools use physical units. For a
whole disc on one drive, use `DISKCOPY A: A:` and follow its own prompts.

`C:` is a 16K RAM disk: quick, but emptied when the machine is switched off.

The CCP loads [GENCOM programs with attached resident extensions](docs/API.md#com-file-header-rsx-enabled-programs),
including P3GIF and P3BMP. Extensions share the available program memory.
If one leaves too little room for a utility's fixed buffers (for example,
EDIT's 48 KiB text area), the utility prints `Not enough TPA` and exits.

## What's on the disc

### Everyday programs

| Program | What it is for |
|---|---|
| `EDIT` | full-screen text editor |
| `PIP` | copy, join, verify and back up files |
| `DIR` | directory listings with sizes, attributes and sorting |
| `ERASE` | delete files, asking about each one |
| `STAT` | free space, file sizes, and read-only / system attributes |
| `TYPE`, `DUMP` | show a file as text or as hex |
| `DATE` | show or set the date and time |
| `SUBMIT` | run a batch file of commands |

### Disc tools

| Program | What it is for |
|---|---|
| `FORMAT` | format a disc in one of seven layouts |
| `DISKCOPY` | copy a whole disc, on one drive or two |
| `SYSGEN` | make a formatted disc bootable |
| `UNDELETE` | get back a file you deleted |
| `CRC` | checksum files, to check a copy is good |
| `SHOWXDPB` | show a disc's format |

### Setting things up

| Program | What it is for |
|---|---|
| `SCREEN` | Show the width or select 32, 51 or 64 columns with an optional CH8 or PSF font |
| `SET24X80` | the 80-column virtual screen on or off |
| `SETKEYS` | redefine keys from a key-definition file |
| `SETDEF` | where to look for programs, and screen paging |
| `DEVICE` | show and assign the printer and auxiliary devices |

### Optional extras

Builds made with the third-party programs present (see
[Building from source](#building-from-source)) also carry Digital Research's
`ED`, `SET` and `SHOW`, and R.T. Russell's
**BBC BASIC**.

## Program guide

### PIP

Put the destination first. Run `PIP` alone to enter several commands at the
`*` prompt, omitting the word `PIP`. A blank line returns to the CCP.

| Command | Result |
|---|---|
| `PIP C:=A:EDIT.COM` | Copy the editor to the RAM disc |
| `PIP B:EDIT.COM=A:` | Keep the name and copy from A: to B: |
| `PIP BACKUP.TXT=NOTES.TXT` | Make a second copy on the same drive |
| `PIP B:=A:*.COM[CV]` | Ask about each matching file and verify each copy |
| `PIP A:[G3]=A:NOTE?.TXT[G1]` | Copy matching files from user 1 to user 3 |
| `PIP BOOK.TXT=ONE.TXT,TWO.TXT` | Join two text files |
| `PIP BOTH.BIN=ONE.BIN[O],TWO.BIN[O]` | Join whole binary records |
| `PIP NOTE.TXT=CON:` | Type a file, ending with Ctrl-Z (Extend+Z) |
| `PIP CON:=NOTE.TXT` | Display a text file |
| `PIP LST:=NOTE.TXT` | Send text to the list device selected with `DEVICE` |

A plain file copy preserves every 128-byte record, including embedded Ctrl-Z
bytes, and carries the read-only and system attributes. Text joins, device
transfers and echo stop at Ctrl-Z in each input. PIP pads a partial final
record with Ctrl-Z. Use a drive alone as the destination for wildcards.

On a single-drive +3, `PIP B:=A:FILE.BIN[V]` reads up to **72 KiB** before
asking for B:. Verification happens while B: is still inserted. This uses
the normal full TPA and the free data area of an empty C: with the supplied
`RAMDISK.FID`. Even a zero-length file in another user area keeps C: out of
the copy. With C: occupied or unavailable, a single file fits up to 58,496
bytes with verification or 59,008 bytes without it.

`PIP B:=A:*.COM[V]` can put several files in one batch. The name list and
resident extensions reduce the space available. Confirmation and archive
copies handle each file separately. Joins, echo and device transfers use
smaller streaming buffers.

Combine options in brackets after a source. Only `[Gn]` also goes on a
destination. User numbers run from 0 to 15.

| Option | Effect |
|---|---|
| `V` | Flush, read back and compare each batch before installing the file |
| `C` | Ask before each output file |
| `R` | Include system files |
| `W` | Replace a read-only destination without asking |
| `Gn` | Select user area n for this operand |
| `O` | Keep all records of this file even after Ctrl-Z |
| `E` | Echo this input to the console |
| `A` | With a wildcard, copy only unarchived files and mark each source archived after success |

For an incremental backup, run `PIP B:=A:*.*[AV]` each time. Writing to any
extent or shortening a file makes it eligible again. The archive flag belongs
to the source, so changing backup discs does not reset it.

Allow space for the complete new file and its directory entries alongside
any existing destination. PIP stages the copy as `PIPTMP0?.TMP` and holds
the old file as `PIPBAK0?.TMP` during replacement. A failed transfer leaves
the old file in place. After a directory I/O error during rename, check
the backup name before trying again. PIP rejects self-copies and reports
a read error if a hole stops a sequential copy early.

### EDIT

`EDIT [file]` opens the file, or an empty page. You get 23 rows of text and a
status line showing the file name, the cursor's `line:col` and the modes in
use, at any screen width including 80 columns.

The cursor keys move, typing inserts (or overwrites), Caps+0 deletes
backwards and Caps+4 types a tab. Commands are EXTEND or BREAK followed by a
letter — or press BREAK on its own, or hold EXTEND for a second, to see the
menu:

<p align="center">
  <img src="docs/images/edit.png" width="544"
       alt="EDIT with a text file open, its BREAK menu of commands and the status line">
</p>

| Key | Command | Key | Command |
|---|---|---|---|
| `O` | open a file | `S` | save |
| `N` | new, empty file | `Q` | quit |
| `F` | find | `R` | replace (`Y`/`N`/`A`ll/`Q`uit at each match) |
| `V` | show spaces and tabs | `W` | word wrap on/off |
| `I` | insert/overwrite | `Z` | undo |
| `D` | delete the character under the cursor | `L` | redraw the screen |
| `H` | help | | |

EXTEND+C in the find and replace prompts switches between matching case
(`[Aa]`) and ignoring it (`[aa]`). EDIT asks before throwing away unsaved
changes. It reads and writes up to 2 KiB at a time and closes the temporary
file before replacing the old file, so a full disc leaves the original intact.

EDIT holds up to 48 KiB (49,152 bytes) of text plus an optional final Ctrl-Z.
If you see `File too large`, press a key to dismiss it. Open keeps your
current document. If you started EDIT with that filename, you get an empty,
unnamed page and Save asks for a filename. If a save fails, for example
because the file or disc is read-only, your text stays open so you can save
it elsewhere.

### DIR

`DIR` with an option list in square brackets. Options can be shortened as
long as they stay unambiguous:

| Option | Shows |
|---|---|
| `FULL` | name, size, records and attributes, then totals (the default) |
| `SIZE` | names and sizes, several to a line |
| `ATT` | also the user attributes F1-F4 |
| `DIR` / `SYS` | only ordinary / only system files |
| `RO` / `RW` | only read-only / only read-write files |
| `DRIVE=ALL`, `d` or `(d,d)` | other drives |
| `USER=ALL`, `n` or `(n,n)` | other user areas |
| `EXCLUDE` | the files that do **not** match |
| `NOSORT` | directory order instead of alphabetical |
| `NOPAGE` | no pause when the screen fills |

Several filespecs may be given: `DIR *.COM *.SUB [SIZE]`.

### ERASE

`ERA filespec [CONFIRM]` asks `A:NAME.TYP (Y/N)?` for each matching file.

### STAT

`STAT` shows each drive's free space (`A: 59K free of 175K`). `STAT filespec`
lists matching files with their size and attributes, and
`STAT filespec $R/O`, `$R/W` or `$SYS` changes one attribute and keeps the
others.

### FORMAT

`FORMAT A:` or `FORMAT B:` asks you to put in the disc, then for a layout:

| # | Layout | Notes |
|---|---|---|
| 1 | 180K +3 / PCW | the standard +3 disc |
| 2 | 720K PCW | double-sided, 80 tracks |
| 3 | CPC System | |
| 4 | CPC Data | |
| 5 | HiForm 203 | 203K on a standard disc |
| 6 | SuperMat 192 | 192K on a standard disc |
| 7 | CPC IBM | |

Each track is formatted and then read back to check it, with a progress line
as it goes. `FORMAT A: /Q` skips the read-back for about a third off the
time. Making the result bootable is `SYSGEN B:` afterwards.

<p align="center">
  <img src="docs/images/format.png" width="544"
       alt="FORMAT B: choosing the 720K layout, with every track formatted and verified">
</p>

### DISKCOPY

`DISKCOPY A: B:` copies a whole disc between two physical drives. With
one drive, use `DISKCOPY A: A:` and follow the prompts to swap discs.
DISKCOPY formats each target track to match the source, writes it and
reads it back to check the data. **This overwrites the target disc.**

In `DISKCOPY A: A:`, disk A: is the source and disk B: is the target.
Insert both in turn in **drive A:**. For `DISKCOPY B: B:` the source is
disk B: and the target is disk A:, both in drive B:.

After you insert the source and confirm the warning, DISKCOPY displays
the detected format. The progress line shows the physical track, side
(on double-sided disks only), current operation and overall percentage.
Each sector read, written or verified counts towards progress, as does
each track formatted. Track and side numbers start at zero.

A failed sector transfer reports the sector number, starting at one.
An error during the track ID scan or formatting applies to the whole
track, so the message omits the sector number.

```text
Copying A: (180K SS 40T 9 * 512 bytes) to B:

Disk B:  Track 16                               42%

Insert disk A: and press any key.
```

On one drive, DISKCOPY can use the bottom 16 screen rows as a hidden
4 KiB buffer. It temporarily sets ink to match paper and pauses the
status clock while those rows hold data. It clears the pixels before
restoring the colours and clock, including on a disc error. In 24x80
mode the screen stays available for the virtual display.

When all 512 bytes of a sector match, DISKCOPY saves the fill byte in
the sector table. It reconstructs the full sector for both writing and
verification. This works for any byte value, including `E5h` on freshly
formatted discs. A mostly blank disc can take just one swap.

Each pass ends on a whole track. On double-sided media each side of a
cylinder counts as a separate track. The table shows a standard 180 KiB
+3 disc with no repeated-byte sectors or resident extensions. Disc
changes count from the first source insertion.

| Display | C: | Data per full pass | Tracks per pass | Disc changes |
|---|---|---:|---|---:|
| 32, 51 or 64 columns | Empty | 76.5 KiB | 17, 17, 6 | 5 |
| 32, 51 or 64 columns | In use or unavailable | 63 KiB | 14, 14, 12 | 5 |
| 24x80 | Empty | 72 KiB | 16, 16, 8 | 5 |
| 24x80 | In use or unavailable | 58.5 KiB | 13, 13, 13, 1 | 7 |

Even an empty file in another user area keeps C: off limits. DISKCOPY
uses whole tracks, so other disc formats and resident extensions can
change the number of passes.

### SYSGEN

`SYSGEN B:` (or `SYSGEN A:`) copies the system from the disc in A: onto
another formatted disc so it can boot. Other files on the target are kept,
and everything written is read back to check it. With one drive it asks you
to swap discs.

### UNDELETE

`UNDELETE` lists deleted directory entries. Use `UNDELETE B:` or
`UNDELETE *.TXT` to narrow the list. `UNDELETE LETTER.TXT R` restores
the file into user area 0. If that area already contains `LETTER.TXT`,
UNDELETE refuses the restore. Use `UNDELETE LETTER.TXT R U=3` to recover
the old copy separately if the name is free in user area 3.

UNDELETE also refuses recovery if a live file uses any of the deleted
file's blocks, or if the file was deleted more than once, because nothing
on the disc shows which version is newest. Check the recovered contents before relying on them.
UNDELETE works on A: and B: with standard +3 formats (not 720K discs).

### CRC

`CRC filespec` prints each matching file's CRC-32 (`CRC *.COM` does a whole
set). It is the same CRC-32 that `zip`, 7-Zip and `crc32` use on a PC, so you
can check a file survived a copy to or from the +3.

### And the rest

- `DATE` shows the date and time, `DATE S` sets them and `DATE C` keeps the
  display running until you press a key. At the default `DD/MM/YY` prompt,
  enter `18/12/26` for 18 December 2026. Two-digit years cover 1978–2077.
  Enter a 24-hour time such as `12:34` or `12:34:56`. Omitted seconds start
  at zero. Press Return at either prompt to keep that part of the clock.
  Invalid input leaves both settings unchanged.
- `DUMP file` shows a file in hex and ASCII, sized to the screen width. From
  64K on, the offset has five digits.
- `SUBMIT file [args]` runs a `.SUB` file of commands, with `$1`..`$9`
  replaced by the arguments. A line starting with `<` is typed into the
  running program instead, so a script can drive `PIP`.
- `SETDEF` shows the settings; `SETDEF [PAGE]` / `[NOPAGE]` turn the
  screenful pause on and off, and `SETDEF A:,B:` sets where programs are
  looked for.
- `SETKEYS [file]` loads a key-definition file of up to 16K (`SETKEYS.KEY` by
  default). Expansion strings hold up to 31 characters.
- `DEVICE` shows the devices; `DEVICE LST:=NULL` and similar reassign them,
  and `DEVICE CONSOLE [PAGE | LINES=n | COLUMNS=n]` sets up the screen.
- `SHOWXDPB` shows the format of each drive's disc.

## Running CP/M software

Dozens of classic packages have been tested from their original files:

- **Word processing and business** — WordStar, WordMaster, VEDIT Plus,
  dBASE II, SuperCalc and Multiplan.
- **Programming** — Turbo Pascal, BASIC-80, BBC BASIC, M80/L80, FORTRAN-80,
  the BASIC Compiler, Aztec C, Pascal/Z and the Z80ASM assembler.
- **Adventures** — Zork I-III, Hitchhiker's Guide, Planetfall, Starcross and
  Colossal Cave, including saving and restoring games.
- **Games** — Pac-Man 95, Ladder, STAR, Hunt, Othello and MSCP chess.

<p align="center">
  <img src="docs/images/bbcbasic.png" width="544"
       alt="BBC BASIC (Z80) running a short program that prints a table of squares and square roots">
</p>

Programs written for an 80-column terminal (WordStar, SuperCalc2, Multiplan,
Turbo Pascal) want `SET24X80` first; Turbo Pascal also works in `SCREEN 64`
once installed for 64 columns. Discs in the CP/M 3 16-bit block format and
PCW 720K discs can be read as well as the standard +3 format.

The full list, with what was checked for each, is in the
[compatibility tables](docs/compatibility.md).

## Building from source

You need [sjasmplus](https://github.com/z00m128/sjasmplus) and Python 3.

```bash
build.cmd        # Windows
./build.sh       # Linux, macOS
build.cmd --add FILE ...   # put extra files on the discs
```

That makes:

| Image | What it is |
|---|---|
| `build/cpm3.dsk` | the 180K distribution disc for real hardware, including our `PIP.COM` and the optional `SERIF32.CH8` font |
| `build/cpm3-dist720.dsk` | the same files on a 720K PCW disc, with more free space |
| `build/cpm3-test.dsk` | the 720K disc plus the test programs |

To include the optional extras, put `ED.COM`, `SET.COM`,
`SHOW.COM`, `TYPE.COM` and `BBCBASIC.COM` in `references/binaries/` before
building. They are copyrighted by their authors and are not part of this
repository.

How the system works inside — memory banking, the boot sequence, the BDOS
and extended BIOS calls — and how it is tested are covered in the
documentation:

- [Boot, Paging and Common Memory](docs/boot.md)
- [CP/M 3.1 BDOS API Reference](docs/API.md)
- [XBIOS/TE Interface](docs/cpm-plus-xbios.md)
- [Filesystem Layout](docs/filesystem.md)
- [CP/M Software Compatibility](docs/compatibility.md)
- [Real-world CP/M Suite](docs/realworld-suite.md)
- [zx84 MCP Smoke Test](docs/mcp-smoke-test.md)
- [Screen Rendering Benchmark](docs/screen-benchmark.md)
- [CI with zx84](docs/ci.md)

## Credits and licences

OpenCP/M +3 is released under the [MIT License](LICENSE).

The optional Digital Research programs (`ED`, `SET`, `SHOW`, `TYPE`)
are © 1982 Digital Research and may be redistributed under the
[CP/M licence](http://www.cpm.z80.de/license.html).

[BBC BASIC (Z80)](https://github.com/rtrussell/BBCZ80) is © R.T. Russell,
who makes it available free of charge.
