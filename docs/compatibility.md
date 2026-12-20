# CP/M software compatibility

Compatibility of third-party CP/M software with this CP/M 3.1 implementation
on the ZX Spectrum +3.

- **Tested:** booted through the zx84 MCP server from a 40-track +3 DSK built
  with `tools/zx84_realworld.py` (or the stated manual method).
- **Works:** the listed program starts and the checked behavior is present.
- **Doesn't work:** the observed failure is described below.
- **Not yet tested:** candidate software; no claim either way.

Results verified on 2026-10-28 through the zx84 MCP server, the language
and business packages re-checked on 2026-11-07, and the whole suite re-run
on 2026-12-20 at 64 columns (the 24x80 variants from 51), when the
[screenshots](#screenshots) were taken.  See [boot.md](boot.md#image-headroom-and-the-growth-plan)
for the current image sizes.

## ✅ Works

| Title | Version | What was checked | Notes |
|---|---|---|---|
| **Zork I** | Revision 88 | Boots, prints the Zork banner, reaches “West of House” | Large `.DAT` file, random reads |
| **Zork II** | Release 48 | Banner, “Inside the Barrow”, inventory, `save` writes `ZORK2.SAV`, `quit` returns to `A>` | Large `.DAT` reads plus a save-file write |
| **Zork III** | Release 17 | Paged intro (one More prompt), save and quit | Same engine as Zork I/II |
| **Infocom save/restore** | Hitchhiker's, Planetfall, Starcross | Check the score on the right page after `inventory` in 24x80. Save, take two turns, overwrite the save and quit. `DIR [SIZE]` shows one new directory entry and no extra blocks from the overwrite. Restoring in a fresh session returns to the second save's turn count. | Covers F19 (per-extent delete), F21 (block reuse), F22 (refuse an existing name) and F16 (close). Each 11–15K save fits in one 16K extent. |
| **ZSID** | 1.4 | Loads a `.COM`, `D100` dumps memory, `G0` warm-boots | Debugger file load and console output |
| **SuperCalc** | 1.05 | Install DEC VT52 on `SCHAZ15.COM`, enter `123` in A1, check B1 and columns G/H, quit with `/Q` and `Y` | 24x80. Use the [installer sequence](realworld-suite.md#supercalc-105) on a scratch disk. Saving a `.CAL` file fails the program diskette check |
| **WordMaster** | 1.07A | Banner, edit, `BREAK` (Caps+Space = ESC) to leave insert mode, `E` saves, `TYPE` shows the text | Uses the official +3 BREAK mapping |
| **dBASE II** | 2.43 | Starts, date prompt, dot prompt, `QUIT` returns to `A>` | FCB random I/O, overlays |
| **Multiplan** | 1.05 | Banner, command bar, 80-column grid; the 24x80 variant flips to the right half | Needs the `MP80` data overlay; terminal escapes leave artifacts |
| **VEDIT Plus** | 2.33 | CRT installer selects VT-52 and writes `VPLUS.COM`; opens `SMOKE.TXT` and shows the `LINE:`/`FILE:` status line | The installer is interactive; the manifest drives it |
| **Microsoft COBOL-80** | 4.65 | `COBOL` compiles `=HELLO`, `L80` links it, `HELLO` prints `HELLO, WORLD` | Full chain on a 720K image: the set does not fit the 174 KB data area of a 180K disc. Use `mscobol.zip`, which carries `CRTDRV.REL` |
| **PSF2AMS self-loading fonts** | PSF Tools 1.1.3 | Ran 8- and 16-row loaders, including a partial second font. Elliott’s `BOLD.COM` installed both sizes | [32 and 51 columns](#screen-fonts). Tested the generated CP/M programs |
| **SETFONT** | 1.02 | Saved and restored the 4K font pair, loaded `BOLD.UDG` and ran a self-loading COM created with `/S /Z` | [Load and restore](#screen-fonts). The 64-column font stays intact |
| **3CLCK** | 2.10 | Extractor writes `CLOCK.FID`/`CLOCK.F64`/`CLOCK.DOC`/`CLOCKCLR.COM`; CLOCKCLR reports the FID state | The clock FID is not loaded at boot; see below |
| **BDS C** | 1.60 | `CC HELLO.C` compiles to `HELLO.CRL`, `CLINK HELLO` links it, and `HELLO` prints `HELLO, WORLD` | Full chain. `DEFF2.CRL` (the part-II library) must be on the disk or `CLINK` stops at `Missing function(s): PUTCHAR` |
| **SuperCalc2** | 1.00 | Banner, grid, bright header, reversed cell and right-page columns G/H | The [VT-100 subset](ansi-subset.md) positions the grid. In 24x80 the help prompt fits, but a page flip changes the background brightness and loses the cell highlight |
| **Microsoft BASIC-80** | 5.21 | Banner, `Ok` prompt, runs `HELLO.BAS` and prints `REAL OK` | Needs the page-zero memory ceiling at `0006h` to point at the TPA top |
| **Turbo Pascal** | 3.0A | Banner, `Include error messages (Y/N)?`, loads `TURBO.MSG`, IDE menu and Work file prompt | 80-column IDE wraps on the 51-column screen; TINST+`SCREEN 64` or `turbo3_80` (24x80) fit it, though Kaypro escapes leave stray `1` characters |
| **WordStar** | 3.0 | Banner and no-file menu appear; `INSTALL` patches terminals and writes `WS.COM` | 80-column layout wraps on the 51-column screen by default; `wordstar30_80` runs it under `SET24X80`, where the menu and right half are readable (Visual 200 escape artifacts remain) |
| **BBC BASIC** | — | Exercised from the disk image | Visual/interactive test; see the smoke-test notes |
| **PIP** | reference binary | `PIP C:=A:DATE.COM`, then `DIR C:`; local harness copies `SMOKE.TXT` interactively | Covered by the automated smoke test; `tools/zx84_pip.py` runs a local copy end to end (F44 caller) |
| **Microsoft M80 + L80** | MACRO-80 / Link-80 3.44 | `M80 =HELLO` assembles and links to `HELLO.COM`, which prints `HELLO, WORLD` | Exercises REL output, the linker's random I/O and the FCB command line |
| **Microsoft FORTRAN-80** | 3.44 | `F80 CHELLO=CHELLO` compiles, `L80 CHELLO,FORLIB,CHELLO/N/E` links, `CHELLO` prints `HELLO, WORLD` | Library search, larger REL files |
| **Microsoft BASIC Compiler** | 5.3 | `BASCOM =CHELLO/O` compiles, `L80 CHELLO,OBSLIB,CHELLO/N/E` links, `CHELLO` prints `HELLO, WORLD` | Stand-alone `/O` output links the 48 KB OBSLIB runtime. Use `BASCOM.ZIP`; `BASCOM53.ZIP` is an OEM build that probes banked memory and exits |
| **Aztec C** | 1.06D | `CC CHELLO`, `AS CHELLO`, `LN CHELLO.O C.LIB`, then `CHELLO` prints `HELLO, WORLD` | Compiler, assembler, linker and C.LIB. Keep `LIBC.REL` off the image: with it the disk is too full for the `.O` file |
| **Pascal/Z** | 4.0 | `PASCAL54 HELLO`, `ASMBL MAIN,HELLO/REL`, `LINK /N:A:HELLO A:HELLO /G` prints `HELLO, WORLD` | Overlaying 54K compiler with PAS254, assembler, linker and LIB.REL. The source needs the `{$i+ }` I/O-check directive |
| **muLISP-80** | 10/06/80 | `MULISP`, `(PLUS 2 3)` → `5`, `(TIMES 6 7)` → `42` | The Soft Warehouse LISP read-eval-print loop at the `$` prompt |
| **APL/Z** | 1.1 | `APL`, date `010180`, `2+2` → `4`, `1 2 3 + 4 5 6` → `5 7 9` | Start-up asks for `mmddyy`; 30 KB workspace |
| **SUBMIT** (our build) | — | Explicit `SUBMIT SMOKE.SUB`, implicit `SMOKE`, `$1`/`$2` substitution, missing-file/missing-parameter paths | Project tool, not third-party |
| **SHOW** | DRI CP/M 3 | Prints `A: RW, Space: ...` | Local-only harness `tools/zx84_dri.py` |
| **ED** | DRI CP/M 3 | Appends/types a line, inserts text, `E` (END) saves and the text reads back with `TYPE`, `Q`/`Y` quits | Local-only harness; FCB write-back rules in [DRI ED, SET and SETKEYS](#dri-ed-set-and-setkeys) |
| **SET** | DRI CP/M 3 | Reports `ERROR: No options specified.` and applies a bracketed attribute (`SET FILE [RO]` prints `Read Only (RO)`) | Local-only harness; options go in `[...]` |
| **SETKEYS** | ours (`src/tools/setkeys.asm`) | Applies a key file: parses `RESET.KEY` and programs the +3 key table through XBIOS `KM_SET_KEY`/`KM_SET_EXPAND`.  Amstrad's original is Locomotive code and is not shipped or needed | DRI harness builds a scratch image and checks the table changed |
| **MSCP** | 1.4 | Chess board and prompt; `force` makes it play neither side, `e2e4`/`e7e5`/`g1f3`/`b8c6` are accepted and shown on the board, `bd` dumps the position, `quit` returns to `A>` | Marcel van Kervinck's engine, SDCC-built for CP/M 2.x. It loads `BOOK.BIN`, and its book choice is seeded randomly per boot, so the automated run scripts both sides with `force` |
| **Microsoft BASIC-85** | 5.29 | Banner, `Ok`, a typed `FOR`/`NEXT` program with `SQR`, `SYSTEM`, then `MBASIC HELLO` prints `REAL OK` | `mbasic.zip` is imploded; the runner unpacks it with 7z |
| **Tiny-C** | 1.0 | `.r A:PPS.TC` and `.g` start the PPS shell, which loads `FACT.TC`; `.test 5` prints `factorial of  5 is  120` | File names need a drive (`A:FACT.TC`): without one, its drive routine tests the Z flag after F25, which CP/M does not define |
| **FTL Modula-2** | 1.30 | The bundled `USQ` unsqueezes the libraries, `M2 HITHERE.MOD` compiles, `ML HITHERE` links, `HITHERE` prints `Hi There` | 720K image. The source name needs its `.MOD` type |
| **JRT Pascal** | 3.0 | `EXEC VERIFY` runs `VERIFY.INT` and prints the sector counts and checksums `READTHIS` lists | Runtime only: the compiler cannot be tested from `JRTPAS30.ZIP`, see [below](#-doesnt-work-yet) |
| **Sargon** | 2.1 | Options, board, `E2-E4`, Sargon's reply and the redrawn board | Its redraws are runs of line feeds, so the BDOS page pause stops them; RETURN continues |
| **CatChum** | 5.13 | Press `1` to start. The left page shows the maze and moving cats. The right page shows the score, level and remaining cats. | 24x80. The Microbee settings in `CATCHUM.DAT` use ADM-3A cursor addressing. The console ignores the `^Z` clear, leaving parts of the title and high scores behind the scoreboard. |
| **Nemesis** | 1.2 | `TERMDEF` installs its built-in VT-52 entry; `NEMESIS ARAGORN` shows the castle menu and the character sheet and enters the dungeon | 720K image (35 files, the manual left out). DELETE is Caps+0 |
| **Creative Computing games** | — | `MBASIC AMAZING` draws a maze; `RUN "MENU"` chains to the menu, which runs Hamurabi for a year | BASIC sources run under MBASIC 5.21 |
| **Adventure** (Manygame) | `ADVENTUR.COM` | The bundled USQ 1.5 unsqueezes `ADVENTUR.MQG`; seed, `in`, `take lamp`, `inventory` | Same Goetz port as `advent`. USQ is a BDS C program, whose `bdos()` reads the result from A and B (CP/M 3 returns `B = H`) |
| **dBASE II** | 2.4 (1 April 1983) | `CREATE` with two fields, `APPEND BLANK`/`REPLACE`, `DISPLAY STRUCTURE`, `LIST`; a second session reopens the file and `LIST FOR AGE > 40` finds the record | `Dbase41.zip`, a different build from the 2.43 above |
| **Friday!** | 1.0 | Drive and date set-up, main menu, a two-field file designed, two records added and paged back | dBASE II run-time application. 24x80, 720K image (192K of modules). EXTEND+Q ends form input |
| **Condor Jr** (Condor Series 20/rDBMS) | 2.09 | `TERM LEAR`, then `DEFINE PHONE` chains to `FORMAT.DBM`, which asks to create a form and opens the form editor in Rep Mode | 720K image (the DBM set does not fit 180K). `DEFINE` finds `FORMAT.DBM` with F17 on an FCB inside its own code whose S2 byte is `CDh`; F17 clears S2 before matching, as CP/M does |
| **T/Maker** | 4.03 | `TMODIFY` installs the “Victor” terminal (the VT52 set), `TMAKER` shows its banner and the HELP menu, `END`/`STOP` leave | 24x80, 720K image. The ANSI and Kaypro entries do not fit this console: ANSI needs `ESC[L/M/@/P`, and the Kaypro insert line ends in `ESC E`, which clears the screen here |
| **MicroStat** | 3.0 | Main menu; `L`, `A`, `C` computes C(10,3) = 120 | 720K image. It chains programs named `A/MAIN.002` and so on, which the archive spells with `-`; MBASIC `NAME` restores them (the CCP's REN stops a name at the `/`) |
| **WHATSIT?** | Model CP-1 | `WHATSNEW` creates a database; `WHATSIT` stores `BOB'S PHONE'S 555-1212` and answers `WHO'S BOB?` | CBASIC program run by `CRUN` 1.03 |
| **CardFile** | 1.2 | Searches the shipped `CF.DAT` by recipe and lists the card | PL/I-80, run under `SET24X80` |
| **DU** (`DU54`) | 5.04 | Unpack with `PMEXT`, press `2` to show the A:/B: drive picker, check both pages and exit to `A>` | DU enters 24x80 itself on the 720K test disk. The console ignores `ESC p` and `ESC q`, so the current selection has no highlight. The test cancels before formatting. |
| **FSWP** | 0.1 | Extract both archives, identify A: through `FS_CPM.PRL`, check the file counts and open command help with `?` | On the 720K image FSWP follows `DRVTBL` and reads the DPB pointer at DPH+12. |
| **P3CPM** | 22/08/95 | `M3` returns to `A>` with no Multiface press pending; `PLUS3DOS` drops to the +3 opening menu | |
| **3SAVR** | SAVER 1.01 | Extractor; `SETSAVER` reports `SAVER.FID is not loaded` | The savers are Locomotive-ABI FIDs, as with 3CLCK |
| **P3GIF** | 1.5 | P3GRAF draws the colour bars and circle in `P3LINE.GIF`. Enter returns to `A>` | Use non-interlaced GIFs. The same pixels in interlaced `P3TEST.GIF` display in bands |
| **P3BMP** | 1.5 | P3GRAF draws `P3TEST.BMP` at the lower left. Enter returns to `A>` | The image is 128×96 pixels |
| **CRT+** | 1.00 | Extractor; `ISCRTP` runs | `CRTPLUS.3` is a Locomotive-ABI FID and is not loaded, so CRT+'s effects are unavailable |
| **SuperWriter** | 1.02 | `INSW` installs DEC VT52; `SW` creates `TEST.TXT`, ESC S saves, `QUIT`, and `TYPE` shows the text | Shipped installed for a Microbee. 24x80. The installer takes Y/N as a single key |
| **DataStar** | 1.101 | The ORDER form in ADD mode; `12315` fills the date as `12/31/85` | Shipped installed for the Osborne-1. 24x80 for the 80-column form. A few non-ASCII bytes in the form draw as stray glyphs |
| **Perfect Writer** | 1.03 | `PWCONFIG` installs the VT-52 terminal and a 32-page swap file; `PW` opens `TEST.MSS` with its mode line | Editing is not checked: the archive lacks `FUNCTS.TXT`/`FUNCTS.DSC`, so no key bindings can be built and the first key typed jumps to `0000h`. `PWCONFIG` needs page mode off (`SETDEF [NOPAGE]`) or the page pause takes its single-key answers. 24x80 |
| **WordStar** | 4.0 | Install DEC VT52 with `WINSTALL`, edit `TEST.DOC` in 24x80, check the block and save commands on the right page, save with `^KD` and exit with `X` | WordStar uses `LD HL,(0001h)` / `LD L,3*n` / `JP (HL)` to call the page-aligned BIOS table at `F700h`. REVIEW, TW and MOVEPRN use the same idiom. WordStar sets bit 7 on some characters, so `TYPE` shows `HELL. WORLD`. |
| **WordStar** | 3.3 (Kaypro) | `D TEST.TXT`, text typed, ^KD saves, `X` exits, `TYPE` shows the text | The display is scrambled: the Kaypro '84 video codes `ESC B 0/1` and `ESC C 0/1` (highlight on/off) are taken as VT52 cursor moves and the digit is printed, and `^Z` (clear screen) is ignored. This OEM build's `WINSTALL` refuses to change the terminal. SpellStar 3.30 runs from its menu (checked by hand: `SAMPLE.TXT`, 422 words, 28 misspelled) |
| **PeachText 5000** | 2.11 (Epson QX-10) | `PT` draws the document menu; `ED` opens `EDIT.COM` | No installer in the archive. 24x80. `EDIT.COM` draws its status screen over the menu with stray characters: its screen codes are not ones this console implements |

## ❌ Doesn’t work yet

| Title | Observed behavior | Investigation so far |
|---|---|---|
| **WordStar 3.0 display** | The default run wraps at 51 columns, but `wordstar30_80` enters `SET24X80` first: the no-file menu fits 80 columns and EXTEND+Enter shows the right half. Visual 200 escape codes leave artifacts at the line starts. | 24x80 solves the width. Remaining work: the Visual 200 escape set. |
| **Turbo Pascal display** | The default run wraps; `turbo3_80` fits the IDE in 80 columns. Kaypro terminal escapes leave stray `1` characters in the buffer. | 24x80 solves the width; the remaining work is the Kaypro terminal escape set. |
| **3CLCK clock display** | `CLOCKCLR` says `CLOCK.FID is not loaded`; the clock never appears on the status line. | The FID is not loaded, and is not a gap to close: `CLOCK.FID` and `SERIAL.FID` are built for Locomotive's private common-memory ABI (they `CALL` fixed addresses such as `FF04`/`FF05`/`FF08`/`FF09`, which land inside this system's own common stub) and carry a different header format, so loading them would mean reserving those addresses and reimplementing an undocumented interface. The status line shows `HH:MM` natively instead (see `docs/API.md`, *Status line*), from the `scb_date`/`scb_minute`/`scb_sec` the ISR maintains. |
| **ZSID / SID / DDT breakpoints** | `G` with a stop address (and `T`/`U` tracing) stops at a random address inside the program instead of at the breakpoint, and a long ZSID command such as a large `F` fill is cut short the same way. Loading, short dumps and `G0` work. | Not fixable without breaking +3 compatibility; see [Debuggers and RST 7](#debuggers-and-rst-7). Automated as `zsid_break` (known issue). |
| **PLAN80 (PASCAL/M)** | `PLAN80` prints `! Non-existent Proc/Seg called; At PC= D736h SP= CC94h` and returns to the prompt; no title screen. | Not a Turbo Pascal program: it is **Sorcim PASCAL/M** P-code. `PLAN80.COM` is the loader, `PLAN80.OV1` the compiled program (`&PLAN80 VERSION 2.4 (C) 1982`) and `PLAN80.OV2` the runtime library (`Sorcim PASCAL/M Library`, dated 04/22/80). The overlays are found and read correctly - a test probe read all 37,888 bytes of OV1 and 9,728 of OV2 and both matched the archive byte for byte, and removing either makes the loader say `File PLAN80.OVx not found` instead. Fragmentation, the 180K/720K layout and floppy vs RAM disk all make no difference, and the only BDOS calls it makes (F1, F2, F11, F15, F16, F20, F22, F26) are all implemented. The Proc/Seg error is the runtime failing to find a segment the program asks for, and the two files are two years apart: most likely a PASCAL/M library/program version mismatch in the archive itself. See [PLAN80 and PASCAL/M](#plan80-and-pascalm). |
| **ZCHESS** (Manygame) | Unreadable: every character appears as one of the font's upper glyphs. | It sends all output with bit 7 set, and the console draws codes 80h-FFh from the 256-glyph font. With bit 7 masked the screen holds a working game (board, `E2-E4`, a reply). Automated as `zchess` (known issue). |
| **Money Maestro** 1.1 | After the date, the payee list message ends at `Error #`. The main menu never appears. | Its interpreter writes `33h 36h` to `F6C6h–F6C7h`, above the TPA. These bytes overwrite part of the `LD DE` instruction in the common BIOS shim `bv_shim`. Automated as `moneymaestro` (known issue). |
| **NEWDRV2** | Not runnable on its own. | A FID: it calls Locomotive's `SVC_D_HOOK` at `FF05h` and the BIOS drive table at `FA42h`, the same private ABI as the 3CLCK FIDs. |
| **JRT Pascal 3.0 compiler** | `JRTPAS3` crashes while loading `PASCAL0.INT`. | The archive is damaged: `PASCAL0/1/2/4.INT` and `PASCAL.LIB` fail the checksums `READTHIS` gives (the sum of signed 16-bit words), and `PASCAL0.INT` ends in text from another program. Its relocation table has no `FFFF` terminator, so the loader writes over the common stub. The runtime is good (see the works table). |

## Screenshots

The screenshots show selected steps from the automated tests and
[manual font checks](realworld-suite.md#amstrad-fonts). For 24x80
programs the thumbnail shows the left page. Select **Right page** to see
the other end of the same screen, just as you would with EXTEND+Enter.
The pages overlap. CatChum keeps moving between captures.
See [the harness instructions](realworld-suite.md#running-it)
to reproduce the screenshots.

### Languages and development tools

| | | |
|---|---|---|
| <img src="images/compat/mbasic.png" width="272" alt="Microsoft BASIC-80 5.21"><br>Microsoft BASIC-80 5.21 | <img src="images/compat/mbasic529.png" width="272" alt="Microsoft BASIC-85 5.29"><br>Microsoft BASIC-85 5.29 | <img src="images/compat/bascom53.png" width="272" alt="BASIC Compiler 5.3"><br>BASIC Compiler 5.3 |
| <img src="images/compat/m80l80.png" width="272" alt="M80 + L80"><br>M80 + L80 | <img src="images/compat/f80344.png" width="272" alt="FORTRAN-80 3.44"><br>FORTRAN-80 3.44 | <img src="images/compat/cobol80.png" width="272" alt="COBOL-80 4.65"><br>COBOL-80 4.65 |
| <img src="images/compat/turbo3_80.png" width="272" alt="Turbo Pascal 3.0 (24x80, left page)"><br>Turbo Pascal 3.0 (24x80)<br>[Right page](images/compat/turbo3_80-right.png) | <img src="images/compat/pascalz.png" width="272" alt="Pascal/Z 4.0"><br>Pascal/Z 4.0 | <img src="images/compat/ftlmodula2.png" width="272" alt="FTL Modula-2 1.30"><br>FTL Modula-2 1.30 |
| <img src="images/compat/aztec106.png" width="272" alt="Aztec C 1.06D"><br>Aztec C 1.06D | <img src="images/compat/bdsc.png" width="272" alt="BDS C 1.60"><br>BDS C 1.60 | <img src="images/compat/c80.png" width="272" alt="C/80 3.1"><br>C/80 3.1 |
| <img src="images/compat/tinyc.png" width="272" alt="Tiny-C 1.0"><br>Tiny-C 1.0 | <img src="images/compat/jrtpascal.png" width="272" alt="JRT Pascal 3.0 (runtime)"><br>JRT Pascal 3.0 (runtime) | <img src="images/compat/z80asm.png" width="272" alt="SLR Z80ASM 1.32"><br>SLR Z80ASM 1.32 |
| <img src="images/compat/mulisp.png" width="272" alt="muLISP-80"><br>muLISP-80 | <img src="images/compat/aplz.png" width="272" alt="APL/Z 1.1"><br>APL/Z 1.1 | <img src="images/compat/zsid.png" width="272" alt="ZSID 1.4"><br>ZSID 1.4 |

### Text, spreadsheets, business and databases

| | | |
|---|---|---|
| <img src="images/compat/wordstar30_80.png" width="272" alt="WordStar 3.0 (24x80, left page)"><br>WordStar 3.0 (24x80)<br>[Right page](images/compat/wordstar30_80-right.png) | <img src="images/compat/wordmaster.png" width="272" alt="WordMaster 1.07A"><br>WordMaster 1.07A | <img src="images/compat/vedit.png" width="272" alt="VEDIT Plus 2.33"><br>VEDIT Plus 2.33 |
| <img src="images/compat/magicwand.png" width="272" alt="Magic Wand 1.1"><br>Magic Wand 1.1 | <img src="images/compat/tmaker.png" width="272" alt="T/Maker 4.03 (24x80, left page)"><br>T/Maker 4.03 (24x80)<br>[Right page](images/compat/tmaker-right.png) | <img src="images/compat/supercalc2_80.png" width="272" alt="SuperCalc2 1.00 (24x80, left page)"><br>SuperCalc2 1.00 (24x80)<br>[Right page](images/compat/supercalc2_80-right.png) |
| <img src="images/compat/supercalc1.png" width="272" alt="SuperCalc 1.05 VT52 (24x80, left page)"><br>SuperCalc 1.05 VT52 (24x80)<br>[Right page](images/compat/supercalc1-right.png) | <img src="images/compat/multiplan_80.png" width="272" alt="Multiplan 1.05 (24x80, left page)"><br>Multiplan 1.05 (24x80)<br>[Right page](images/compat/multiplan_80-right.png) | <img src="images/compat/microstat.png" width="272" alt="MicroStat 3.0"><br>MicroStat 3.0 |
| <img src="images/compat/dbase2.png" width="272" alt="dBASE II 2.43"><br>dBASE II 2.43 | <img src="images/compat/dbase24.png" width="272" alt="dBASE II 2.4"><br>dBASE II 2.4 | <img src="images/compat/friday.png" width="272" alt="Friday! 1.0 (24x80, left page)"><br>Friday! 1.0 (24x80)<br>[Right page](images/compat/friday-right.png) |
| <img src="images/compat/cardfile.png" width="272" alt="CardFile 1.2 (24x80, left page)"><br>CardFile 1.2 (24x80)<br>[Right page](images/compat/cardfile-right.png) | <img src="images/compat/whatsit.png" width="272" alt="WHATSIT?"><br>WHATSIT? | <img src="images/compat/superwriter.png" width="272" alt="SuperWriter 1.02 (24x80, left page)"><br>SuperWriter 1.02 (24x80)<br>[Right page](images/compat/superwriter-right.png) |
| <img src="images/compat/datastar.png" width="272" alt="DataStar 1.101 (24x80, left page)"><br>DataStar 1.101 (24x80)<br>[Right page](images/compat/datastar-right.png) | <img src="images/compat/perfectwriter.png" width="272" alt="Perfect Writer 1.03 (24x80, left page)"><br>Perfect Writer 1.03 (24x80)<br>[Right page](images/compat/perfectwriter-right.png) | <img src="images/compat/peachtext.png" width="272" alt="PeachText 5000 2.11 (24x80, left page)"><br>PeachText 5000 2.11 (24x80)<br>[Right page](images/compat/peachtext-right.png) |
| <img src="images/compat/wordstar33.png" width="272" alt="WordStar 3.3 Kaypro (24x80, left page)"><br>WordStar 3.3 Kaypro (24x80)<br>[Right page](images/compat/wordstar33-right.png) | <img src="images/compat/wordstar40.png" width="272" alt="WordStar 4.0 VT52 (24x80, editing TEST.DOC)"><br>WordStar 4.0 VT52 (24x80)<br>[Right page](images/compat/wordstar40-right.png) | <img src="images/compat/condorjr.png" width="272" alt="Condor Jr 2.09"><br>Condor Jr 2.09 |

### Games

| | | |
|---|---|---|
| <img src="images/compat/zork1.png" width="272" alt="Zork I"><br>Zork I | <img src="images/compat/zork2.png" width="272" alt="Zork II"><br>Zork II | <img src="images/compat/zork3.png" width="272" alt="Zork III"><br>Zork III |
| <img src="images/compat/hitchhiker.png" width="272" alt="Hitchhiker's Guide (24x80, left page)"><br>Hitchhiker's Guide (24x80)<br>[Right page](images/compat/hitchhiker-right.png) | <img src="images/compat/planetfall.png" width="272" alt="Planetfall (24x80, left page)"><br>Planetfall (24x80)<br>[Right page](images/compat/planetfall-right.png) | <img src="images/compat/starcross.png" width="272" alt="Starcross (24x80, left page)"><br>Starcross (24x80)<br>[Right page](images/compat/starcross-right.png) |
| <img src="images/compat/advent.png" width="272" alt="Colossal Cave Adventure"><br>Colossal Cave Adventure | <img src="images/compat/adventur80.png" width="272" alt="Adventure (Manygame)"><br>Adventure (Manygame) | <img src="images/compat/nemesis12.png" width="272" alt="Nemesis 1.2"><br>Nemesis 1.2 |
| <img src="images/compat/mscp.png" width="272" alt="MSCP 1.4"><br>MSCP 1.4 | <img src="images/compat/sargon21.png" width="272" alt="Sargon 2.1"><br>Sargon 2.1 | <img src="images/compat/othello.png" width="272" alt="Othello"><br>Othello |
| <img src="images/compat/star.png" width="272" alt="STAR"><br>STAR | <img src="images/compat/hunt.png" width="272" alt="Hunt"><br>Hunt | <img src="images/compat/ccgames_mb.png" width="272" alt="Creative Computing (Hamurabi)"><br>Creative Computing (Hamurabi) |
| <img src="images/compat/pacman95.png" width="272" alt="Pac-Man 95"><br>Pac-Man 95 | <img src="images/compat/ladder.png" width="272" alt="Ladder"><br>Ladder | <img src="images/compat/catchum513.png" width="272" alt="CatChum 5.13 (24x80, maze)"><br>CatChum 5.13 (24x80)<br>[Right page](images/compat/catchum513-right.png) |

### +3 and system utilities

| | | |
|---|---|---|
| <img src="images/compat/du54.png" width="272" alt="DU54 v5.04 (24x80, drive picker)"><br>DU54 v5.04 (24x80)<br>[Right page](images/compat/du54-right.png) | <img src="images/compat/salvage.png" width="272" alt="SALVAGE 1.00"><br>SALVAGE 1.00 | <img src="images/compat/dskwrite.png" width="272" alt="DSKWRITE"><br>DSKWRITE |
| <img src="images/compat/tapedisc.png" width="272" alt="TAPEDISC"><br>TAPEDISC | <img src="images/compat/p3cpm.png" width="272" alt="P3CPM (PLUS3DOS)"><br>P3CPM (PLUS3DOS) | <img src="images/compat/clck3.png" width="272" alt="3CLCK extractor"><br>3CLCK extractor |
| <img src="images/compat/savr3.png" width="272" alt="3SAVR extractor"><br>3SAVR extractor | <img src="images/compat/crtplus.png" width="272" alt="CRT+ extractor"><br>CRT+ extractor | <img src="images/compat/fswp.png" width="272" alt="FSWP 0.1 disk summary and command help"><br>FSWP 0.1 |
| <img src="images/compat/p3gif.png" width="272" alt="P3GIF displaying colour bars and a yellow circle"><br>P3GIF 1.5 (non-interlaced GIF) | <img src="images/compat/p3bmp.png" width="272" alt="P3BMP displaying a 128×96 test pattern at the lower left"><br>P3BMP 1.5 |  |

### Screen fonts

The first two screens show the same text before and after running
`BOLD.COM`. SETFONT can also save the original pair and restore it
without rebooting. [Reproduce these checks](realworld-suite.md#amstrad-fonts).

| PSF2AMS · 32 columns | PSF2AMS · 51 columns | SETFONT 1.02 · 51 columns |
|---|---|---|
| <img src="images/compat/psf2ams32.png" width="272" alt="32-column text before and after BOLD"> | <img src="images/compat/psf2ams51.png" width="272" alt="51-column text before and after BOLD"> | <img src="images/compat/setfont.png" width="272" alt="SETFONT saves the original font pair, loads Bold and restores the original"> |

## DRI ED, SET and SETKEYS

Three DRI tools need specific loader and BDOS behaviour, all of which the
system now provides:

- **FCB write-back stops before R0/R1/R2.**  ED keeps its record-buffer base
  at `FCB+21h` (a 33-byte FCB), so a full 36-byte write-back would zero it.
  `writeback_fcb` copies bytes 0-32 only (drive, name, type, EX, S1, S2, RC,
  allocation map and CR); F35 (file size) and F36 (set random record) write the
  random-record bytes at 33-35 as well.
- **The CCP pushes a warm-boot return address.**  A program that ends with
  `RET` returns to the CCP, so `SP = TPA_TOP - 2` with `(SP) = 0000h` on
  entry.
- **GENCOM loading.** The CCP loads SET's declared host at `0100h`.
  The attached DIRLBL extension is marked nonbanked-only, so the +3
  skips it. The P3GRAF attachments in P3GIF and P3BMP run on the +3.
- **SET options need brackets:** `SET FILE [RO]`.
- **The R/O attribute is enforced.**  F19 (delete) and F23 (rename) refuse an
  entry whose filetype byte has bit 7 set, returning 0xFF in F45's return
  mode (FFh silent, FEh with the message) or printing `Bdos Err: R/O` and
  warm booting; the F21/F34/F40 write core refuses to write through an FCB
  opened from such an entry.  `DISKTEST` T13 covers delete, rename, clearing
  the attribute and deleting.

## Multi-sector file I/O

F20 and F21 apply the F44 multi-sector count (1-128) to both sequential
directions and report the records moved in H.  A caller such as SLR Z80ASM
1.32, which sets a count of 8 and issues one F20 for its whole source block,
therefore gets the full buffer.  PIP's 128-record (full 16K buffer) request is
accepted outright, and its `[V]` verify works: a short final read reports EOF
in L as well as A, which is what PIP reads as `dcnt`.

## ANSI output from third-party software

VT-100 output is parsed by the [CSI subset](ansi-subset.md) rather than
appearing in the character buffer as text.  SuperCalc2 1.00 emits `ESC[?3h`,
`ESC[2J`, `ESC[H` and `ESC[row;colH`, so its banner and grid are positioned by
the escapes.  Its SGR requests (`ESC[0m`, `ESC[1m`, `ESC[7m`) set the Spectrum
attribute: the 51-column run draws 64 bright cells (the column headers) and 6
reversed ones (the current-column marker in row 1, columns 2-7) instead of 768
identical `0F` cells. Both the [51-column run](images/compat/supercalc2.png)
and the 24x80 run check those attributes on the initial grid. In 24x80
the page redraw uses a single attribute, so flipping back loses the reversed
marker.


## Debuggers and RST 7

The system tick is an IM 1 interrupt, so every 50 Hz frame the Z80 executes
the equivalent of `RST 38h`: in TPA mode it jumps through page-zero `0038h`,
where `start_tpa` installs `JP isr_handler`.  CP/M reserves `0008h-003Ah`
for restarts 1-7 (CP/M 3 Programmer's Guide, Table 2-11), and DRI's
debuggers use RST 7 (`0038h`) for breakpoints: ZSID replaces our jump with
one to its own handler when it loads, and it enables interrupts when `G`
starts the program.  The first tick after that enters ZSID's handler, which
reports it as a breakpoint at whatever address was running.  Making the
BDOS leave interrupts off while `0038h` is not ours does not help, because
ZSID turns them back on itself.

Locomotive's own +3 CP/M Plus behaves identically: it also runs IM 1 with
`JP FB75` at `0038h`, ZSID overwrites it with `JP E086`, and `G100,10C` on
a three-second loop stops at `*0105`.  Programs written for that system may
rely on the IM 1 call through `0038h`, so this implementation keeps it.
Moving the tick to IM 2 would free RST 7 for debuggers, at the cost of that
compatibility and of relying on the +3 data bus reading `FFh` during the
interrupt acknowledge.

What the suite shows still working under ZSID: loading a file, a short `D`
dump and `G0`.  Anything that runs for longer than about a frame with
interrupts on is exposed, including ZSID's own commands: `F100,CFFF,0` was
cut short with `*E517`, an address inside ZSID.  Warm boot restores our
vector, so leaving the debugger returns the system to normal.

## PLAN80 and PASCAL/M

PLAN80 (Business Planning Systems, 1982) is compiled with **Sorcim
PASCAL/M**, not Turbo Pascal.  It is a P-code system: the `.COM` is a
loader, `PLAN80.OV1` holds the compiled program and `PLAN80.OV2` is the
runtime library, and segments are loaded from those files on demand.  The
strings say so plainly:

| File | Size | Contents |
|---|---|---|
| `PLAN80.COM` | 12,800 | loader; a SORCIM copyright and `PASCAL/M version NOT compatible with OS.` |
| `PLAN80.OV1` | 37,888 | `&PLAN80 VERSION 2.4  COPYRIGHT (C) 1982`, plus a segment table naming `ABS, ACOS, AMORT, ASIN, ATAN, AVG, COS, EXP, IRR, LN, LOG, LOOKUP, MAX, MIN, NPV, SIN, SL, SOD, SQRT, SUM, TAN` |
| `PLAN80.OV2` | 9,728 | `Sorcim PASCAL/M Library`, dated `04/22/80`, holding the error text and the `PRINTERR`/`INITIALISE` entries |

It stops with `! Non-existent Proc/Seg called; At PC= D736h SP= CC94h`,
which is the runtime's own P-code error.  What ruled our side out:

- **The overlays load.** Removing `PLAN80.OV1` or `PLAN80.OV2` changes the
  message to `File PLAN80.OVx not found`; with both present the runtime
  gets far enough to raise its own error.
- **They load correctly.** A probe that opens an FCB the CCP filled in and
  reads each file sequentially into the TPA reads all 37,888 bytes of OV1
  and all 9,728 bytes of OV2 byte for byte.
- **Not fragmentation**, not the disc layout (the 720K PCW image fails the
  same way), and not floppy versus RAM disk.
- **Not a missing BDOS function.** PLAN80 calls only F1, F2, F11, F15, F16,
  F20, F22 and F26, all of which this BDOS implements.
- Supplying the `.TRM` terminal files, under their own names or as
  `TERMINAL.TRM`, changes nothing.

So the segment the program asks for is not in its library.  The two files
are two years apart (`04/22/80` library, `1982` program), which points at a
version mismatch inside the archive rather than at this system.  Reaching a
firm conclusion would mean a PASCAL/M segment dump, which the archive does
not document; the package is therefore recorded as a known issue rather than
automated.

## How CP/M deletes a file, and what UNDELETE relies on

Deleting is **one byte**. `F19` walks the directory, and for every entry that
matches it clears the entry's block bits in the in-memory allocation vector
and writes `0E5h` over the entry's first byte (the user number).  The 31 bytes
that follow — name, file type, extent, S2, record count, the 16 block
pointers — are left exactly as they were.  `0E5h` is not a separate "deleted"
marker: it is the same filler byte a freshly formatted disc is full of, and
because it is outside the legal user range (0-15) the BDOS can never match it,
so the entry is simply invisible.  That is also why allocating a new file can
reuse the slot: it is the same test, "first byte is E5h, therefore free".

So `F17`/`F18` skip such entries and no BDOS call can list them again, but the
contents are still addressable at the sector level — which is what
`UNDELETE.COM` does with `DD_READ_SECTOR`.  Restoring is writing a user number
back over the `E5h`.

Three consequences the tool has to handle, all of them properties of CP/M
rather than of this implementation:

- **The user number is gone.** `E5h` replaced it, so the tool asks (default 0)
  and offers `U=n`.
- **The blocks may have been reused.** The delete freed them in the allocation
  vector, so anything written afterwards can own them; restoring would then
  produce a file whose data is someone else's. The tool therefore scans every
  live entry for a block conflict and refuses.
- **All extents or none.** A file is several directory entries; restoring some
  of them returns a truncated file, so the tool restores every matching entry
  together.

`?` is the other thing that looks like it belongs here and does not: in an FCB
it is the wildcard, and F19 is given `EX = '?'` so a delete sweeps every
extent.  Nothing about `?` is written to the disc.

This system makes one part easier than on real hardware: the allocation vector
is **in memory only**, rebuilt by `build_alv` from the directory on every
login, so after the raw sector write the tool only has to call `F13` to drop
the BDOS's cached directory sector and have the ALV recomputed.  There is no
on-disc bitmap to keep in step.  The cache is also the hazard: a pending
deblocked write must not land after the raw write, which is why `F13` comes
last and flushes first.

## WordStar 3.0 display width

WordStar 3.0 stores its screen size in two bytes at `0248h` (rows) and
`0249h` (columns) of the installed `WS.COM`; `INSTALL` patches them per
terminal. Reading the patch table out of `INSTALL.COM` (and confirming at
runtime by breaking on WordStar's memory check at `3CA8h`):

| Terminal | Rows x Cols | Output path |
|---|---|---|
| default (ADM-3A, Hazeltine, Televideo, Visual 200, ...) | 24 x 80 | escape sequences |
| SWTPC CT-82 | 20 x 82 | escape sequences |
| Compucolor 8001G | 48 x 80 | escape sequences |
| Processor Tech SOL / VDM | 16 x **64** | memory-mapped VDM at `CC00h`, port `FEh` |
| Flashwriter I/II ("mindless") | 24 x **64** | memory-mapped video RAM at `F000h` |
| (one further entry) | 50 x 96 | - |

Both 64-column configurations are memory-mapped terminal drivers, not
escape-sequence terminals, so they cannot drive our console. Every
escape-based WordStar 3.0 terminal is 80 columns wide (or 82/96), which is
why WordStar needs an 80-column screen mode here: 80 characters at a 3-pixel
pitch is 240 of the 256 available pixels, so it fits without a horizontal
scrolling/tab-flip trick.

`SCREEN 64` (4-pixel "Compression" font) does not help WordStar, whose
80-column layout is unchanged; it fits Turbo Pascal's IDE once TINST installs
the editor for 64 columns.

## Not yet tested

### Word processing and text

- [x] WordStar 3.3 - edit and save work (`wordstar33`); the Kaypro display
  codes scramble the screen
- [x] WordStar 4.0 - `WINSTALL` installs VT52, then edit and save work
  under 24x80 (`wordstar40`)
- [x] WordMaster - works, saves with BREAK/ESC (automated)
- [x] Perfect Writer 1.03 - install and open a file (`perfectwriter`); the
  archive lacks the key-binding files, so editing is untested
- [x] SpellStar 3.30 - checked by hand from WordStar 3.3 (needs both
  archives on one disc, which the runner cannot stage yet)
- [x] SuperWriter 1.02 - automated as `superwriter` (VT52, 24x80)
- [x] T/Maker 4.03 - automated as `tmaker` (24x80, 720K): Victor terminal, banner, HELP menu
- [x] Magic Wand - automated as `magicwand`: menu, then the 80-column status
  screen (`Line Width: 80`, tab ruler, character counts)
- [x] DataStar 1.101 - automated as `datastar` (24x80)
- [x] VEDIT Plus 2.33 - works (automated: CRT installer + editor)
- [x] PeachText 5000 2.11 - menu and editor start (`peachtext`); the QX-10
  build's editor codes are not all understood

### Languages and development tools

- [x] Microsoft BASIC compiler 5.3 (BASCOM) - works (automated, uses the generic BASCOM.ZIP build)
- [x] Microsoft BASIC 5.29 - automated as `mbasic529`
- [x] Microsoft FORTRAN-80 3.44 - works (automated)
- [x] Microsoft COBOL-80 4.65 - works end to end on a 720K image (automated as `cobol80`)
- [x] Aztec C 1.06D - works (automated)
- [x] BDS C 1.60 - works end to end (automated as `bdsc`)
- [x] Software Toolworks C80 3.1 - works end to end (automated as `c80`);
  the compiler `#include`s its library source, so `PRINTF.C` and
  `CLIBRARY.ASM` must be on the disk.  The repo fixture is a separate
  `C80HELLO.C` so the package can stage it as `HELLO.C` without disturbing
  the shared one.
- [x] Tiny C - automated as `tinyc` (file names need a drive)
- [ ] JRT Pascal 3.0 - the runtime works (`jrtpascal`); the compiler files in
  `JRTPAS30.ZIP` are damaged
- [x] Pascal/Z 4.0 - works (automated as `pascalz`)
- [x] FTL Modula-2 1.30 - works end to end on a 720K image (automated as `ftlmodula2`)
- [x] APL/Z 1.1 - works (automated as `aplz`)
- [x] LISP/80 - automated as `mulisp` (muLISP-80)
- [x] Microsoft M80 / L80 - works (automated)
- [x] Microsoft MACRO-80 package - same binaries as M80 / L80 (automated)
- [x] SLR Z80 assembler - works (multi-sector F20; automated)
- [x] ZSID debugger - loads, dumps and exits (automated as `zsid`); breakpoints
  do not work, as on Locomotive's +3 CP/M (`zsid_break`, known issue)

### Spreadsheets, business and databases

- [x] SuperCalc 1.05 - VT52, 24x80, cell entry and quit (`supercalc1`). The disk check blocks .CAL saves
- [x] Microsoft Multiplan 1.05 - works (automated; 24x80 variant too)
- [ ] Plan-80 - investigated, see [PLAN80 and PASCAL/M](#plan80-and-pascalm);
  the PASCAL/M segment loader reports a missing Proc/Seg even though both
  overlays load byte for byte correctly
- [x] MicroStat 3.0 - automated as `microstat` (720K)
- [ ] Money Maestro 1.1 - writes into common memory after the date prompt
  (`moneymaestro`, known issue)
- [x] dBASE II 2.4 - automated as `dbase24` (create, append, reopen, `LIST FOR`)
- [x] Friday! 1.0 - automated as `friday` (24x80, 720K)
- [x] Condor Jr 2.09 - automated as `condorjr` (720K)
- [x] CardFile 1.2 - automated as `cardfile` (24x80)
- [x] What’sit - automated as `whatsit`

### Games and entertainment

- [x] Pac-Man 95 - automated as `pacman95`; the maze is drawn over the
  instructions page, which is not cleared
- [x] STAR (Star Trek) - automated as `star`
- [x] Hunt - automated as `hunt`
- [x] Ladder - automated as `ladder`; the title and high-score screen is
  scrambled by its terminal codes, the play screen is readable
- [x] Othello - automated as `othello`
- [x] Colossal Cave Adventure - automated as `advent`
- [x] The Hitchhiker's Guide to the Galaxy - automated as `hitchhiker`
- [x] Planetfall - automated as `planetfall`
- [x] Starcross - automated as `starcross`
- [x] MSCP chess - automated as `mscp`
- [x] Creative Computing games - automated as `ccgames_mb` (under MBASIC 5.21)
- [x] Nemesis 1.2 - automated as `nemesis12` (720K)
- [x] CatChum 5.13 - automated as `catchum513` (24x80)
- [x] Manygame collection - `ADVENTUR.COM` automated as `adventur80`; `ZCHESS`
  sends bit-7 text (`zchess`, known issue)
- [x] Sargon 2.1 (chess) - automated as `sargon21`

### Bundles and machine-specific software

- [ ] Kaypro 2X application bundle
- [ ] Mallard BASIC / LocoScript CP/M suite
- [x] +3 3CLCK clock - extractor/CLOCKCLR work; the FID itself needs
  Locomotive's private ABI, but the status line shows the time natively
- [x] +3 3SAVR screensaver - extractor and `SETSAVER` work (`savr3`); the
  savers are Locomotive-ABI FIDs
- [x] +3 P3CPM utilities - automated as `p3cpm`
- [x] +3 P3GIF viewer (`p3gif`, non-interlaced GIFs)
- [x] +3 P3BMP viewer (`p3bmp`)
- [x] +3 TDISC tape reader - automated as `tapedisc`: the cassette shows up
  as drive T: and the tool waits for a tape
- [x] +3 SALVAGE - automated as `salvage`: self-extracts, then draws its
  drive picker from the raw sector reader
- [x] +3 DSKWRITE - automated as `dskwrite`: two-stage self-extract, then
  the tool's usage text
- [x] +3 CRT+ screen driver - extractor and `ISCRTP` work (`crtplus`); the
  driver is a Locomotive-ABI FID
- [x] +3 FSWP file sweep - identifies the disc through `DRVTBL` and the DPH
  (`fswp`)
- [ ] +3 NEWDRV2 - a Locomotive-ABI FID, not runnable on its own
- [x] +3 PSF2AMS self-loading fonts - [32- and 51-column examples](#screen-fonts)
- [x] +3 SETFONT 1.02 - [font transfer checks](realworld-suite.md#amstrad-fonts)
- [ ] ZPM3 / ZCCP - not tested: they replace the BDOS and CCP, so they would
  test themselves rather than this system
- [x] DU54 disk utility - drive picker on both pages (`du54`, 24x80, 720K)

## Reproducing

```bash
python3 tools/zx84_realworld.py --list
python3 tools/zx84_realworld.py --package zork1 dbase2 supercalc2
python3 tools/zx84_realworld.py --package catchum513 du54 fswp wordstar40 --screenshots docs/images/compat
python3 tools/zx84_realworld.py --package supercalc1 supercalc2_80 hitchhiker planetfall starcross --screenshots docs/images/compat
python3 tools/zx84_realworld.py --package mbasic turbo3 wordstar30
```

`tools/zx84_realworld.py` reports `PASS`, `KNOWN`, or `FAIL`. Known issues are
recorded in `tests/realworld/manifest.json`. The broader source catalog and
format/conversion notes are in [realworld-suite.md](realworld-suite.md).
