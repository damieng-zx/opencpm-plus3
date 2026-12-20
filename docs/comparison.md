# OpenCP/M +3 and Locomotive CP/M Plus 1.0

Both systems run CP/M 3.1 software on the ZX Spectrum +3 and provide the
+3 extended BIOS. OpenCP/M is an independent implementation in Z80 assembly.
It contains no code from Locomotive Software.

OpenCP/M offers a 64-column font and a full-screen editor. Locomotive
supports printers and modems on the +3's parallel and serial ports.
In the zx84 emulator, OpenCP/M used fewer Z80 cycles in all eight
[screen tests](#screen-output) and all eight [floppy tests](#floppy-reads-and-saves).

## Features

The tables compare the programs supplied with each system. A dash means
the disc has no built-in command or bundled utility for that job.

| Screen and keyboard | Locomotive CP/M Plus 1.0 | OpenCP/M +3 |
|---|---|---|
| Text widths | 32 and 51 columns | 32, 51 (default) and 64 columns |
| Load a screen font | — | [`SCREEN`](../README.md#the-screen) loads raw CH8, PSF1 and PSF2 fonts for the selected width |
| Virtual 80-column screen | 51 columns visible | 51 or 64 columns across two pages, or 32 across three |
| Text editor | `ED` line editor | [`EDIT`](../README.md#edit) full-screen editor, optional `ED` |
| Recall the last command | — | Cursor up or EDIT on an empty line |
| Key definitions | `SETKEYS` and `RESET.KEY` | OpenCP/M's `SETKEYS` accepts the original `RESET.KEY` unchanged |

For an 80-column application, run `SCREEN 64` followed by `SET24X80`.
Press **EXTEND+Enter** to switch between columns 1–64 and 17–80.
The [software compatibility tables](compatibility.md) cover WordStar,
Turbo Pascal and other programs tested on OpenCP/M.

| Discs and files | Locomotive CP/M Plus 1.0 | OpenCP/M +3 |
|---|---|---|
| Format a disc | `DISCKIT` | [`FORMAT`](../README.md#format) offers seven layouts and verifies each track by default |
| Copy a disc | `DISCKIT` | [`DISKCOPY`](../README.md#diskcopy) formats and verifies each track on one or two drives |
| Recover deleted files | — | [`UNDELETE`](../README.md#undelete) on A: or B: with 8-bit block numbers, excluding 720K discs |
| File checksums | — | [`CRC`](../README.md#crc) computes CRC-32 over the stored 128-byte records |
| RAM disk | `RAMDISC.FID` | `RAMDISK.FID` provides a 16K C: drive |

| Devices and software | Locomotive CP/M Plus 1.0 | OpenCP/M +3 |
|---|---|---|
| Serial and parallel ports | Supported | Unsupported |
| BASIC | Mallard BASIC | [BBC BASIC](../README.md#optional-extras) (optional) |

## Compatibility

The [cross-system tests](mcp-smoke-test.md#running-them-on-locomotives-cpm-plus)
show where programs can observe differences. `SYSTEST`, `XTETEST`, `BDOSTEST`
and `DISKTEST` pass on both systems with system-specific checks skipped
on Locomotive.

| Interface | Locomotive CP/M Plus 1.0 | OpenCP/M +3 |
|---|---|---|
| Console width reported in the system control block at 51 columns | 49 | 50 |
| [PSF2AMS and SETFONT](compatibility.md#screen-fonts) via `SCR_RUN_ROUTINE` | The 32- and 51-column fonts occupy `3000h–3FFFh` | Recognised callbacks access the two fonts in bank 6. The 64-column font stays separate |
| `KM_KT_PUT` | Sends tokens to the console | Queues tokens for `KM_KT_GET` |
| Buffer bank for `DD_FORMAT`, `DD_L_READ` and `DD_L_WRITE` | Accepts bank 0 | Requires bank 1 (program memory) |
| Random write with zero fill (BDOS F40) | Leaves preceding records in a newly allocated block uncleared | Zeroes those records |

Locomotive's `CLOCK.FID` and `SERIAL.FID` depend on private system entry
points and cannot run on OpenCP/M. OpenCP/M displays the time on its own
status line. See the [extended BIOS reference](cpm-plus-xbios.md) for the
supported calls and their limits.

## Performance

Both systems booted from drive A in the zx84 emulator and ran the same
programs from drive B. Times are **Z80 T-states** rounded to whole cycles.
Lower times are better. **Speedup** is Locomotive time divided by OpenCP/M
time, so 2× means OpenCP/M took half as long. Physical +3 timings may differ.

### Screen output

Both systems ran the same copy of `SCREENBM.COM`. The first six rows
show its average time per operation. The last two rows show separate
tests that print six lines of text in a single call.

| Operation | Locomotive | OpenCP/M | Speedup |
|---|---:|---:|---:|
| Draw one character in 51 columns | 8,488 | 3,592 | 2.36× |
| Scroll one row | 283,610 | 200,674 | 1.41× |
| Clear the viewport | 327,236 | 254,623 | 1.29× |
| Position the cursor | 17,727 | 5,128 | 3.46× |
| Erase one row | 33,943 | 15,417 | 2.20× |
| 24×80 row with automatic paging (F2) | 1,203,984 | 617,885 | 1.95× |
| 24×80 string, six lines (F9) | 4,533,312 | 1,552,882 | 2.92× |
| 24×80 block, six lines (F111) | 4,567,658 | 1,583,258 | 2.88× |

**Automatic paging.** F2 sends one character at a time. The test prints
51 characters and one more to trigger a page change. OpenCP/M updates
the display immediately, while Locomotive can defer the change. The
1.95× result covers only the work done during the output calls. It
cannot tell us how quickly each system completes a page flip.

**String and block output.** F9 and F111 each start at the top left with
automatic paging enabled and print six 76-character lines, each followed
by CR/LF. OpenCP/M combines page changes within the call. On each system
the two calls produced identical bitmaps.

The [screen benchmark report](screen-benchmark.md)
gives the full phase totals and uses the inverse ratio (relative cost).

### Floppy reads and saves

Each test started with a fresh disc in drive B containing only the
benchmark and its source file.
Each transfer used one multi-record request. A save includes creating the
file, writing it, closing it and flushing buffered data.

| Drive B: and operation | Locomotive | OpenCP/M | Speedup |
|---|---:|---:|---:|
| 180K · 512 B read | 72,040 | 64,550 | 1.12× |
| 180K · 512 B save | 434,200 | 223,487 | 1.94× |
| 180K · 16 KiB read | 2,831,769 | 1,939,752 | 1.46× |
| 180K · 16 KiB save | 4,639,877 | 2,454,074 | 1.89× |
| 720K · 512 B read | 252,572 | 66,936 | 3.77× |
| 720K · 512 B save | 8,768,282 | 224,143 | 39.12× |
| 720K · 16 KiB read | 2,507,941 | 1,950,679 | 1.29× |
| 720K · 16 KiB save | 11,681,210 | 2,451,216 | 4.77× |

Both systems wrote three sectors per 512-byte save and 34 per 16 KiB save
on both formats. The benchmark checked the source data and reopened each
saved file for a byte-for-byte check. All checks passed. Verification time
is excluded.

**Why 39.12× on a 720K disc?** Locomotive spent about 4.25 million T-states
creating the file and about as many closing and flushing it. Controller
traces showed a recalibration in each interval. That overhead accounts for
most of the small save and a smaller share of the 16 KiB save. The zx84
controller also usually reports ready immediately for each byte. A physical
drive may spend longer waiting.

### Directory occupancy

To measure how a fuller directory affects a 512-byte save on a 180K disc,
the test filled consecutive directory slots with one-record files.
The times cover the entire save. The read count covers only the OpenCP/M
create call (BDOS F22).

| Slots used out of 64 | OpenCP/M F22 sector reads | Locomotive | OpenCP/M | Speedup |
|---:|---:|---:|---:|---:|
| 2 | 0 | 434,200 | 223,487 | 1.94× |
| 16 | 1 | 1,139,510 | 298,769 | 3.81× |
| 32 | 2 | 1,457,483 | 389,065 | 3.75× |
| 60 | 3 | 2,054,052 | 505,375 | 4.06× |

With two slots occupied, OpenCP/M already had the first directory sector
in memory and could skip the unused tail. At 60 slots it read three more
sectors. Both systems still wrote three sectors per save. Adding files
also changes where the data lands on disc, so the timings include that
effect too.
