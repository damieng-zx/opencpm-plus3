# Screen rendering benchmark

`SCREENBM.COM` (`src/test/screenbm.asm`) is a screen-rendering benchmark that
runs unchanged on this system and on Locomotive's CP/M Plus for the +3, so the
two can be compared on identical work.  `tools/screen_bench.py` boots a disk,
runs the benchmark and reports the Z80 T-states each phase costs.

```bash
python3 tools/screen_bench.py                            # this build
python3 tools/screen_bench.py --dsk build/cpm3.dsk
python3 tools/screen_bench.py --compare /path/to/locomotive.dsk
python3 tools/screen_bench.py --compare ... --json results.json
```

`references/` is git-ignored, so a Locomotive image is never committed.  Point
`--compare` at your own copy.

## Why it is measured from outside

The benchmark carries no clock: a program clock is one more thing the two
systems could disagree about.  Each phase writes a marker byte to `3F00h`
before and after its work, and the harness arms a memory-write watchpoint on
that byte and reads the CPU's T-state counter at each stop.  Only the
benchmark writes that address, so unlike a PC breakpoint the watchpoint cannot
fire on CCP or BDOS code that happens to sit at a similar address.

The escape sequences are the ones Appendix III of the +3 CP/M manual defines,
so both systems implement them: `ESC E` (clear the viewport), `ESC H` (home),
`ESC Y` (absolute cursor), `ESC K` (erase to end of line), `ESC 3 2` (24x80)
and `ESC 5 n` (automatic paging).  Output goes through BDOS function 2 only.

Every phase first normalises the terminal with `ESC 0` (status line off, so
the viewport is the full 24 rows) and `ESC 3 1` (24x51, viewport reset and
cleared), outside the timed region.  Locomotive switches the status line on at
boot, so without this the same workload would not be doing the same work.

## Phases

| # | Phase | Work |
|---|-------|------|
| 1 | `glyphs` | 9384 glyphs (8 pages of 23x51), no scrolling |
| 2 | `scroll` | 640 line feeds from the bottom row |
| 3 | `clear` | 40 x `ESC E` (clear the viewport) |
| 4 | `cursor` | 2000 x `ESC Y` to row 20, column 5 |
| 5 | `page` | 4 full screens of 23x51 glyphs, wrapping at the right edge |
| 6 | `call` | 2000 x BDOS function 2 with `01h`, an ignored control code |
| 7 | `noflip` | 25 x 51-character rows in 24x80, automatic paging off |
| 8 | `flip` | the same, paging on, plus the character that pages the display |
| 9 | `erase` | 1000 x `ESC K` from column 0 (a whole row of cells) |

Phase 6 isolates the per-call cost from the per-glyph cost.  Phase 8 minus
phase 7 (and one glyph) estimates the extra cost of automatic paging
during single-character output. F9 and F111 can combine page changes
within a string or block. These phases use F2, so OpenCP/M displays
each page change immediately.

## Results

Both columns come from `tools/screen_bench.py` in zx84 and the same
`SCREENBM.COM`. The OpenCP/M +3 column is the default run, booting
`build/cpm3-test.dsk`. The Locomotive column is CP/M Plus 1.0 and was
measured separately; the timed loops in `src/test/screenbm.asm` have not
changed since, so it still runs the same workload. Relative cost is OpenCP/M T-states divided
by Locomotive T-states.

| Phase | OpenCP/M +3 | Locomotive | Relative |
|-------|------------:|-----------:|---------:|
| `glyphs` | 33,675,418 | 79,649,484 | **0.42x** |
| `scroll` | 128,391,354 | 181,510,689 | **0.71x** |
| `clear` | 10,190,536 | 13,089,420 | **0.78x** |
| `cursor` | 10,447,715 | 35,454,124 | **0.29x** |
| `page` | 16,833,156 | 39,875,847 | **0.42x** |
| `call` | 2,137,254 | 9,299,088 | **0.23x** |
| `noflip` | 12,188,316 | 29,430,039 | **0.41x** |
| `flip` | 15,455,998 | 30,099,588 | **0.51x** |
| `erase` | 15,415,661 | 33,943,021 | **0.45x** |

## What the numbers say

- **Character output** costs 3,589 T-states per glyph in 51 columns,
  including the BDOS call. An ignored control character costs
  1,069 T-states. The renderer walks eight font bytes in sequence
  and merges the pixels under masks selected by the column.
- **Scrolling** costs 200,612 T-states per line feed at the bottom row.
  Both scroll directions copy each 32-byte scan line with a fixed sequence
  of `LDI` instructions.
- **Erasing** costs 254,763 T-states per viewport and 15,416 per row.
  `ESC E` and `ESC K` clear whole rows directly through `_blank_row_direct`.
- **Automatic paging** adds about 127,119 T-states per row on OpenCP/M
  and 18,294 on Locomotive in this workload. The estimate subtracts
  phase 7 from phase 8, divides by 25 and subtracts one phase 1 glyph.
  The comparison ratio printed by `screen_bench.py` includes that extra glyph.
  Locomotive can leave the left page visible during output, so the
  difference measures the cost during the calls. It does not establish
  how long a physical page change takes on Locomotive.

The flip benchmark fills only one row. A full-window flip skips rows
containing 80 spaces because both windows are blank there. For each other
row it shifts the bitmap, updates `char_buffer` and draws the non-space
characters in the exposed strip. A populated screen therefore costs more
to flip. The attribute fills cover the entire viewport in either case.

## Adding a phase

Add a `begin_N` / `end_N` marker pair (and the phase body) to
`src/test/screenbm.asm`, add it to `phase_table` and `run_all`, then add the
matching entry to `PHASES` and `PHASE_OPS` in `tools/screen_bench.py`.  The
harness reads the marker values, not addresses, so no listing maintenance is
needed beyond keeping the numbers in step.

## FONTTEST page draws

`tools/fonttest_bench.py` times how long `FONTTEST.COM` takes to draw each of
its seven pages at 32, 51 and 64 columns.  The program writes 1 to `0x3F00`
as a draw starts and 2 when it ends, and the tool reads the emulator's
T-state counter at each write, the same way `screen_bench.py` does.

The table gives T-states for all seven pages. The shipped program uses
function 111. For the single-byte comparison, a temporary build sends
each `putc` byte through function 2 and makes `flush` return immediately.

| Output method | 32 col | 51 col | 64 col |
|---|---:|---:|---:|
| One BDOS function 2 call per byte | 15,913,502 | 20,728,367 | 19,428,670 |
| One BDOS function 111 call per page | 14,863,679 | 19,559,671 | 18,215,103 |

Buffering saves about 6% across the three widths. The BIOS renders the same
glyphs with either output method.
