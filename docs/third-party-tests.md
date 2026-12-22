# Third-party application tests

The +3 CP/M utilities are separate programs with their own copyright.  They
are **not** part of this repository and are never redistributed with the
built image.

## DISCKIT

`DISCKIT` is Copyright 1988 Locomotive Software Ltd.  The licence is still
enforced, so this project does not ship or embed it.  If you own a legal
copy, put it at:

```text
references/binaries/DISCKIT.COMx
```

`references/` is git-ignored.  Then run:

```text
python tools/zx84_diskit.py
python tools/zx84_diskit.py --bin /path/to/your/tools
```

The tool copies the **built** image to `build/disckit-test.dsk`, adds your
local `DISCKIT.COM` to that disposable copy, boots it and checks that the
Locomotive banner appears.  It then follows the first prompt - press a key,
remove the disc, press a key again - and requires the main menu (Format /
Verify) to appear, which covers `DD_DRIVE_STATUS` reporting a disc removal
through SENSE DRIVE STATUS and `KM_KT_GET` delivering ordinary keypresses.
Every menu box must also be a complete rectangle: `_check_menu_boxes` reads
`char_buffer` raw (the text screen maps non-ASCII bytes to `.`) and walks
each top-left corner along its horizontal run to the top-right corner, down
the right edge to the bottom-right corner, back along the bottom edge to the
bottom-left corner and up the left edge, requiring at least four complete
boxes.  This pins BS as a pure cursor motion: the menu draws each box
right-to-left with BC (backspace) between glyphs, so a destructive BS eats
the glyphs it has just written and loses every box's bottom and left edges.
Finally it verifies the scratch disc from the menu and requires the
controller's log to show a read of every sector, 1 to 9 on all 40 tracks:
DISCKIT cannot tell if `DD_READ_SECTOR` hands it the wrong one.
Nothing is written back to `references/` and nothing is committed.  Without
a local copy the tool prints the notice and exits 0, so CI does not need the
binary.

The same rule applies to any other utility you drop into that folder: the
test harness may use it locally, but do not add it to the repository, the
DSK images or a release.

## PIP

The Digital Research version of `PIP` is Copyright Digital Research. It is
not included or redistributed. The harness reads your own copy from
`references/binaries/PIP.COM` (git-ignored) or `--bin DIR`.  Then run:

```text
python tools/zx84_pip.py
python tools/zx84_pip.py --bin /path/to/your/cpm/tools
```

The tool copies the built image to `build/pip-test.dsk`, replaces the
source-built `PIP.COM` there with your DRI copy, boots it, runs the interactive copy
`A:COPY.TXT=A:SMOKE.TXT`, exits with a blank line and types the copy back,
requiring `SMOKE OK`.  PIP is a real F44 multi-sector caller, so this also
checks the BDOS read/write path with a third-party program.  Without a
local copy the tool prints the notice and exits 0.

## DRI CP/M 3 utilities

The DRI utilities (`SHOW`, `ED`, `SET`, `PIP`, ...) are Copyright
Digital Research and are not included or redistributed.  The harness reads
your own copies from `references/binaries/` (git-ignored) or `--bin DIR`:

```text
python tools/zx84_dri.py
python tools/zx84_dri.py --bin /path/to/your/cpm/tools
```

It builds a clean `build/dri-test.dsk` from the boot/system files and the
local copies (the shipped image is packed with the smoke-test programs), then
checks:

* `SHOW` prints the drive status and free space (`A: RW, Space: ...`).
* `ED SMOKE.TXT` appends and types a line (`SMOKE OK`), then quits with
  `Q` and `Y`.
* `ED NEW.TXT` inserts a line, saves it with `E` (END) and reads it back
  with `TYPE NEW.TXT`; this covers ED's save path end to end.
* `SET` reports `ERROR: No options specified.` with no arguments, and
  `SET RO.TXT [RO]` prints `Read Only (RO)`.  DRI's SET takes its options
  in square brackets.
* The R/O attribute is then enforced: `ERA RO.TXT` and
  `REN NEW.TXT=RO.TXT` print `Bdos Err: R/O` and the file stays put.
  `SET RO.TXT [RW]` clears the attribute and `ERA` deletes it.
* `SETKEYS RESET.KEY` parses the key file and programs the +3 key override
  table (XBIOS `KM_SET_KEY`); the harness snapshots the table before and
  after and fails if nothing changed.  This exercises **our own**
  `src/tools/setkeys.asm`; `RESET.KEY` itself is plain data and is taken from
  your `references/binaries/`, so the test is skipped when it is absent.

Three DRI behaviours this harness depends on, all provided by the system:

* **FCB write-back stops before R0/R1/R2.**  ED keeps its record-buffer base
  at `FCB+21h`, i.e. right after a 33-byte FCB, so `writeback_fcb` copies bytes
  0-32 only; F35 (file size) and F36 (set random record) write the
  random-record bytes too.  Without this ED builds its records at address 0 and
  destroys page zero.
* **The CCP pushes a warm-boot return address.**  A program that ends with
  `RET` returns to the CCP, so the entry stack is `SP = TPA_TOP - 2` with
  `(SP) = 0000h`.
* **SET uses the CP/M 3 COM header.** The CCP loads the declared module
  from file offset `0100h` to address `0100h`. The DIRLBL descriptor is
  marked nonbanked-only, so the +3 skips it.

Without the binaries the tool prints the notice and exits 0, so CI never
needs them.

## PMAUTOAE / PMARC / PMEXT

`PMAUTOAE.COM` is a self-dissolving PMARC archive by Yoshihiko Mino
(PMsfx 2.00, 1990).  It is third-party software, so it is not committed:
fetch it into the git-ignored `references/` tree with

```text
python tools/fetch_pmautoae.py
```

The tool checks the size and CRC-32 of the downloaded copy and writes

```text
references/binaries/PMAUTOAE.COM
```

`build.cmd`/`build.sh` then add it to the **720K test image** only (never the
distribution image).  The smoke runner extracts it once inside CP/M and
checks the whole toolkit:

* `PMAUTOAE` prints its banner and reports `Extracting OK` for all ten
  members (`PMARC`, `PMEXE2`, `PMSFX2`, `PMCAT`, `PMSET`, `READ.ME`,
  `PMARCEXT.DOC`, `PMCHGMX.MAC`, `PMEXT`, `ADDENDUM.DOC`).
* `PMARC TEST.PMA SMOKE.TXT` compresses the fixture into an archive.
* `PMEXT TEST SMOKE.TXT=COPY.TXT` extracts it under a new name and
  `TYPE COPY.TXT` prints `SMOKE OK`.

Without a local copy the extraction check prints a notice and is skipped, so
CI never needs the binary.

This is why the test image is a 720K disk: the 180K distribution image has
roughly 57K free, and the archive plus its ten extracted files need about
82K.

## Other local utilities

`references/binaries/` may also contain tools with different provenance
(for example a host-generated `FORMAT.COMx`); the DISCKIT harness only
targets `DISCKIT.COMx` and only reads the disc, never a destructive action.
