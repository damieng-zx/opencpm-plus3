#!/usr/bin/env python3
"""Edge cases that need crafted discs, simulated faults or odd key sequences.

Run after build.cmd or build.sh.  File contents are read from the live floppy
controller, independently of the BDOS and the tools under test.
"""
from __future__ import annotations

import argparse
from pathlib import Path
import re
import tempfile
import unittest
import zlib

import mkdsk
from zx84_pip_test import LiveDisk, padded
from zx84_smoke import MCP, ROOT, Smoke, find_zx84, label_address

BUILD = ROOT / "build"
ZX84 = None
ESC = b"\x1b"

# EXTEND is Caps+Symbol; the cursor keys are Caps+5/6/7/8 and DELETE Caps+0.
DOWN, UP, BACKSPACE = "shift+6", "shift+7", "shift+0"


def extend(letter):
    return "shift+sym+" + letter


def viewport(top, left, height, width):
    return ESC + b"X" + bytes([32 + top, 32 + left, 31 + height, 31 + width])


def printer(text):
    """A .COM that sends text through BDOS F6, waits for a key and exits."""
    assert b"\xff" not in text
    code = bytes.fromhex(
        "211E01"            # LD HL,011Eh
        "7E FE FF 28 0A"    # .loop: LD A,(HL) / CP FFh / JR Z,.end
        "E5 5F 0E 06 CD 05 00 E1"  # PUSH HL / LD E,A / LD C,6 / CALL 5 / POP HL
        "23 18 F0"          # INC HL / JR .loop
        "0E 01 CD 05 00"    # .end: LD C,1 / CALL 5
        "C3 00 00")         # JP 0
    return code.ljust(0x1E, b"\0") + text + b"\xff"


def appender(record):
    """A .COM that opens its argument, writes one random record and closes."""
    return bytes([
        0x11, 0x5C, 0, 0x0E, 15, 0xCD, 5, 0,        # F15
        0x21, record, 0, 0x22, 0x7D, 0,             # LD (R0),record
        0x11, 0x5C, 0, 0x0E, 34, 0xCD, 5, 0,        # F34
        0x11, 0x5C, 0, 0x0E, 16, 0xC3, 5, 0])       # F16


class Edge(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mcp = MCP(find_zx84(ZX84), "zx128kplus3")
        cls.addClassCleanup(cls.mcp.close)

    # ---- helpers -----------------------------------------------------

    def boot(self, files=(), *, image=None, other=None, attributes=()):
        """Boot the test image with extra (name, data[, user]) files."""
        image = image or mkdsk.DSKImage().load(BUILD / "cpm3-test.dsk")
        for name, data, *user in files:
            self.assertTrue(image.add_cpm_file(name, data, user=user[0] if user else 0))
        for name, user, byte in attributes:
            wanted = b"".join(image._parse_cpm_filename(name))
            for i in range(image.dir_entries):
                entry = bytearray(image._read_dir_entry(i))
                if entry[0] == user and bytes(entry[1:12]) == wanted:
                    entry[byte] |= 0x80
                    image._write_dir_entry(i, entry)
        tmp = tempfile.TemporaryDirectory(dir=BUILD)
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.formats = [image.format_name, other.format_name if other else None]
        image.save(self.dir / "a.dsk")
        self.smoke = Smoke(self.mcp, self.dir / "a.dsk")
        self.smoke.boot()
        if other:
            other.save(self.dir / "b.dsk")
            self.mcp.call("load", {"file": str(self.dir / "b.dsk"), "drive": "B"})

    def command(self, text, expect=None, frames=650, prompt="A>"):
        self.smoke.command(text, frames)
        for _ in range(12):
            if self.smoke.prompt_line() == prompt:
                break
            self.mcp.call("run", {"frames": 500})
        screen = self.smoke.since(text)
        self.assertEqual(self.smoke.prompt_line(), prompt, screen)
        if expect is not None:
            self.assertIn(expect, screen)
        return screen

    def disk(self, drive=0):
        return LiveDisk(self.mcp, drive, self.formats[drive])

    def content(self, name, drive=0, user=0):
        return self.disk(drive).read_cpm_file(name, user)

    def names(self, drive=0):
        return {(n, u) for n, _, u in self.disk(drive).list_files()}

    def type(self, text):
        self.mcp.call("type", {"text": text})
        self.mcp.call("run", {"frames": 200})

    def edit(self, name, *keys):
        """Open name in EDIT and press keys; longer strings are typed."""
        self.smoke.command("EDIT " + name, 1200)
        for key in keys:
            if "+" in key or len(key) == 1:
                self.smoke.key(key, 150)
            else:
                self.type(key)

    def save_and_quit(self, prompt="A>"):
        self.smoke.key(extend("s"), 1500)
        self.assertIn("Saved.", self.smoke.text())
        self.smoke.key(extend("q"), 600)
        self.assertEqual(self.smoke.prompt_line(), prompt)

    def patch(self, bank, address, data):
        self.mcp.call("write_memory", {"address": f"{address:04X}", "bank": bank,
                                       "hex_bytes": data.hex(" ")})

    # ---- terminal ----------------------------------------------------

    def show(self, name, text):
        """Run a printer .COM and check that it left the system alone."""
        code = self.smoke.memory(4, 0x0100, 0xA00)
        self.smoke.command(name, 400)
        self.assertEqual(self.smoke.memory(4, 0x0100, 0xA00), code,
                         "the terminal wrote over bank-4 code")
        self.screen = self.smoke.screen()

    def test_terminal(self):
        cases = {
            # Past the last tab stop with wrapping off, a TAB has nowhere to go.
            "TAB": ESC + b"H" + ESC + b"w" + ESC + b"Y\x20\x51\tEND" + ESC + b"v",
            # The status line must not leave an offset viewport 24 rows high.
            "VIEW": (viewport(10, 0, 14, 51) + ESC + b"1" + ESC + b"Y\x36\x20"
                     + b"LAST\r\n\n\nNEXT" + ESC + b"0"),
            "TALL": ESC + b"1" + viewport(0, 0, 24, 51) + ESC + b"Y\x37\x20LOW" + ESC + b"0",
            # A position saved on row 23 is outside a 23-row viewport.
            "SAVED": (ESC + b"0" + ESC + b"Y\x37\x20" + ESC + b"j" + ESC + b"1"
                      + ESC + b"k\r\nBELOW"),
            # Turning off a status line that is off changes nothing.
            "REDUNDNT": ESC + b"0" + ESC + b"Y\x37\x20BOTTOM" + ESC + b"0" + ESC + b"H",
            # An unknown escape prints its letter, in 24x80 as well.
            "WIDE": ESC + b"32" + ESC + b"HAB" + ESC + b"ZCD",
        }
        self.boot([(name + ".COM", printer(text)) for name, text in cases.items()])
        self.show("TAB", cases["TAB"])
        self.assertTrue(self.screen[0].rstrip().endswith("D"), self.screen[0])
        self.smoke.key("space", 400)
        for name in ("VIEW", "TALL", "SAVED"):
            self.show(name, cases[name])
            self.smoke.key("space", 400)
        self.show("REDUNDNT", cases["REDUNDNT"])
        self.assertEqual(self.screen[23], "BOTTOM")
        self.smoke.key("space", 400)
        self.show("WIDE", cases["WIDE"])
        self.assertEqual(self.smoke.memory(5, label_address("LG_BUF"), 5), b"ABZCD")

    def test_missing_font_keeps_24x80(self):
        image = mkdsk.DSKImage().load(BUILD / "cpm3-test.dsk")
        self.assertTrue(image.delete_cpm_file("FONT32.BIN"))
        self.boot([("NOFONT.COM", printer(ESC + b"32" + ESC + b"30" + b"AB"))],
                  image=image)
        self.smoke.command("NOFONT", 400)
        self.assertEqual(self.smoke.memory(6, label_address("mode80"), 1), b"\1")
        self.assertEqual(self.smoke.memory(5, label_address("LG_BUF"), 2), b"AB")

    def test_key_tokens_without_a_character(self):
        userf = label_address("bios_visible") + 3 * 30
        tokens = bytes([
            0x21, 0x00, 0x30,                       # LD HL,3000h
            0xE5, 0xCD, userf & 255, userf >> 8,    # .loop: PUSH HL / CALL USERF
            0xDA, 0x00, 0xE1, 0x30, 0xF7,           # DW KM_KT_GET / POP HL / JR NC,.loop
            0x70, 0x23, 0x71, 0x23,                 # store B (shift), C (key)
            0x79, 0xFE, 30, 0x20, 0xEE,             # until ENTER
            0xC3, 0, 0])
        self.boot([("TOKENS.COM", tokens)])
        self.smoke.command("TOKENS", 400)
        for key in ("sym+w", "a", "shift+sym+1", "enter"):
            self.smoke.key(key, 150)
        self.assertEqual(self.smoke.memory(0, 0x3000, 8),
                         bytes([2, 11, 0, 5, 3, 15, 0, 30]))
        # BDOS input still waits for a key that has a character.
        self.smoke.key("sym+w", 150)
        self.command("DUMP", "Usage: DUMP")

    def test_dump_past_64k(self):
        data = bytes(65536) + b"past the first 64K"
        self.boot([("LONG.DAT", data)])
        self.command("SETDEF [NOPAGE]")
        self.smoke.command("DUMP LONG.DAT", 5000)
        for _ in range(60):
            if self.smoke.prompt_line() == "A>":
                break
            self.mcp.call("run", {"frames": 5000})
        screen = self.smoke.text()
        # Ten bytes a line at 51 columns: 0FFFA + 10 = 10004.
        self.assertIn("FFFA: 00 00 00 00 00 00 70 61 73 74", screen)
        self.assertIn("10004:20 74 68 65 20 66 69 72 73 74   the first", screen)

    # ---- disc faults -------------------------------------------------

    def test_delete_that_cannot_be_written(self):
        big = bytes([1]) * 20480
        self.boot([("BIG.DAT", big)])
        before = self.command("STAT", "A:").splitlines()
        # Every deferred write now reports "write-protected" (2).
        address = label_address("flush_deblock_body") + 5
        original = self.smoke.memory(4, address, 4)
        self.patch(4, address, bytes([0x3E, 0x02, 0xB7, 0xC9]))
        self.command("ERA BIG.DAT", "Write error")
        self.patch(4, address, original)
        self.assertEqual(self.content("BIG.DAT"), big)
        after = self.command("STAT", "A:").splitlines()
        free = [[l for l in lines if l.lstrip().startswith("A:")][-1]
                for lines in (before, after)]
        self.assertEqual(free[0], free[1])
        self.command("ERA BIG.DAT")
        self.assertNotIn(("BIG.DAT", 0), self.names())

    def test_unreadable_directory_sector(self):
        other = mkdsk.DSKImage("180k")
        other.set_disc_spec()
        for i in range(20):
            self.assertTrue(other.add_cpm_file(f"F{i}.DAT", bytes([i]) * 1024))
        self.boot([("GROW.COM", appender(8))], other=other)
        # Entries 16-31 are in the directory's second sector.  Give it an ID
        # the controller will not find.
        path = self.dir / "b.dsk"
        data = bytearray(path.read_bytes())
        track = 0x100 + int.from_bytes(data[0x32:0x34], "little")
        if data.startswith(b"EXTENDED"):
            track = 0x100 + data[0x34] * 256
        ids = [data[track + 0x18 + 8 * n + 2] for n in range(9)]
        second = sorted(ids)[1]
        data[track + 0x18 + 8 * ids.index(second) + 2] = 0x63
        path.write_bytes(data)
        self.mcp.call("load", {"file": str(path), "drive": "B"})
        self.command("CRC B:F0.DAT", "%08X" % zlib.crc32(bytes(1024)))
        # Nothing may be allocated: the blocks of F16-F19 are unknown.
        self.command("GROW B:F0.DAT")
        live = self.disk(1)
        for track in range(1, 10):
            for sector in range(9):
                if (track, sector) != (1, 1):
                    self.assertEqual(live.read_sector(track, sector),
                                     other.tracks[track][sector], (track, sector))

    # ---- CCP ---------------------------------------------------------

    def test_command_names_and_options(self):
        self.boot([("DATE.SUB", b"USER 0\r\n"), ("DATA.DAT", b"USER 7\r\n"),
                   ("DATA.SUB", b"USER 0\r\n"),
                   ("ONE.BAK", b"1"), ("TWO.BAK", b"2")])
        self.command("DATE.SUB", "A>USER 0", 1500)
        self.command("DATE.COM", "/")
        self.command("DATA.DAT", "DATA.DAT?")
        self.command("DATE.XYZ", "DATE.XYZ?")
        self.smoke.command("ERASE[CONFIRM] *.BAK", 700)
        self.assertIn("ONE.BAK (Y/N)?", self.smoke.text())
        self.smoke.key("n", 300)
        self.smoke.key("y", 700)
        self.assertEqual({n for n, _ in self.names() if n.endswith(".BAK")}, {"ONE.BAK"})
        self.command("DIR[SIZE] *.BAK", "Total Bytes")
        self.smoke.command("ERA ONE.BAK [CONFIRM", 700)
        self.assertIn("ONE.BAK (Y/N)?", self.smoke.text())
        self.smoke.key("n", 500)

    def test_submit_input_that_does_not_fit(self):
        lines = b"".join(b"<P%02d.TMP=A:SMALL.DAT\r\n" % i for i in range(30))
        self.boot([("SMALL.DAT", b"hello"),
                   ("MANY.SUB", b"PIP\r\n" + lines + b"<\r\n"),
                   ("LONG.SUB", b"REM" + b"x" * 257 + b"\r\n")])
        self.command("SUBMIT MANY", "SUBMIT input too long", 2500)
        self.assertFalse([n for n, _ in self.names() if re.match(r"P\d\d\.TMP", n)])
        self.assertNotIn("$$$.SUB", {n for n, _ in self.names()})
        self.command("SUBMIT LONG", "line too long")

    # ---- small tools -------------------------------------------------

    def test_crc_wildcard_in_the_last_column(self):
        data = bytes(range(256)) * 4
        self.boot([("HASH.TXT", data), ("ABCDEFGH.TXT", data)])
        value = "%08X" % zlib.crc32(data)
        self.command("CRC HASH.TX*", "HASH.TXT " + value)
        self.command("CRC ABCDEFG*.TXT", "ABCDEFGH.TXT " + value)

    def test_stat_attributes_and_extents(self):
        image = mkdsk.DSKImage().load(BUILD / "cpm3-test.dsk")
        self.assertTrue(image.add_cpm_file("SPLIT.DAT", bytes(20480)))
        self.assertTrue(image.add_cpm_file("TINY.DAT", b"x"))
        slots = [i for i in range(image.dir_entries)
                 if (e := image._read_dir_entry(i))[0] == 0
                 and bytes(e[9:12]) == b"DAT"][-3:]
        entries = [bytes(image._read_dir_entry(i)) for i in slots]
        # Put TINY.DAT between the two extents of SPLIT.DAT.
        for slot, entry in zip(slots, (entries[0], entries[2], entries[1])):
            image._write_dir_entry(slot, entry)
        self.boot(image=image)
        screen = self.command("STAT *.DAT")
        self.assertRegex(screen, r"SPLIT\.DAT\s+20K")
        self.assertEqual(screen.count("SPLIT.DAT"), 1)
        self.command("STAT SPLIT.DAT $R/O", "R/O")
        self.command("STAT SPLIT.DAT $SYS", "SYS")
        screen = self.command("STAT SPLIT.DAT", "1 file(s), 20K")
        self.assertRegex(screen, r"SPLIT\.DAT\s+20K R/O SYS")

    def test_setkeys_files(self):
        self.boot([("K.KEY", b'10 C "z"\r\n'),
                   ("LATE.KEY", b'20 C "a"      \r\n' * 80 + b'10 C "y"\r\n'),
                   ("STRING.KEY", b'E #80 "' + b"q" * 40 + b'"\r\n'),
                   ("HUGE.KEY", b'20 C "a"\r\n' * 1700)])
        table = label_address("KMTAB") + 10 * 4
        self.assertNotIn("No key file", self.command("SETKEYS A:K.KEY"))
        self.assertIn(ord("z"), self.smoke.memory(6, table, 4))
        self.command("SETKEYS LATE.KEY")
        self.assertIn(ord("y"), self.smoke.memory(6, table, 4))
        self.command("SETKEYS STRING.KEY", "Bad string.")
        self.command("SETKEYS HUGE.KEY", "too large")

    def test_pip_joins_into_another_user(self):
        record = bytes(range(128)) * 32
        self.boot([("E1.TXT", b""), ("E2.TXT", b""),
                   ("A4.BIN", record), ("B4.BIN", record[::-1])])
        for text in ("PIP X.TXT[G3]=E1.TXT,E2.TXT",
                     "PIP BOTH.BIN[G2]=A4.BIN[O],B4.BIN[O]"):
            self.assertNotIn("error", self.command(text, frames=2500))
        self.assertIn(("X.TXT", 3), self.names())
        self.assertEqual(self.content("BOTH.BIN", user=2), record + record[::-1])

    # ---- disc tools --------------------------------------------------

    def test_sysgen_keeps_the_target_files(self):
        """The target is fuller than the source, so their maps differ."""
        source = mkdsk.DSKImage().load(BUILD / "cpm3.dsk")
        for name in ("BBCBASIC.COM", "ED.COM", "SET.COM", "SHOW.COM"):
            source.delete_cpm_file(name)
        target = mkdsk.DSKImage("180k")
        target.set_disc_spec()
        files = {f"DATA{i}.TXT": (b"file %d data ...\r\n" % i * 2000)[:25 * 1024]
                 for i in range(1, 6)}
        for name, data in files.items():
            self.assertTrue(target.add_cpm_file(name, data))
        self.boot(image=source)
        target.save(self.dir / "target.dsk")
        self.smoke.command("SYSGEN A:", 400)
        self.smoke.key("enter", 300)
        self.smoke.wait_for(["TARGET disc in A:"], frames=400, attempts=20)
        self.mcp.call("eject", {"target": "disk", "drive": "A"})
        self.mcp.call("load", {"file": str(self.dir / "target.dsk"), "drive": "A"})
        self.smoke.key("enter", 300)
        self.smoke.wait_for(["Done - the target disc is bootable."],
                            frames=600, attempts=30)
        for name, data in files.items():
            self.assertEqual(self.content(name), padded(data), name)

    def test_sysgen_from_another_user(self):
        target = mkdsk.DSKImage("180k")
        target.set_disc_spec()
        source = mkdsk.DSKImage().load(BUILD / "cpm3.dsk")
        system = ("CPM3.SYS", "CPM3C.SYS", "CCP.COM")
        self.boot(image=source, other=target,
                  attributes=[(n, 0, 10) for n in system + ("SYSGEN.COM",)])
        self.command("USER 1", prompt="1A>")
        self.smoke.command("SYSGEN B:", 400)
        self.smoke.key("enter", 300)
        self.smoke.wait_for(["Done - the target disc is bootable."],
                            frames=600, attempts=30)
        self.assertEqual(self.smoke.prompt_line(), "1A>")
        self.assertEqual(self.names(1), {(n, 0) for n in system})

    def test_undelete_versions(self):
        target = mkdsk.DSKImage("180k")
        target.set_disc_spec()
        for text in (b"old", b"new"):
            self.assertTrue(target.add_cpm_file("TWICE.TXT", text))
            slot = next(i for i in range(target.dir_entries)
                        if target._read_dir_entry(i)[0] == 0)
            entry = bytearray(target._read_dir_entry(slot))
            entry[0] = 0xE5
            target._write_dir_entry(slot + 8 if text == b"old" else slot, entry)
            if text == b"old":
                target._write_dir_entry(slot, bytes([0xE5]) * 32)
        self.boot(other=target)
        self.command("UNDELETE B:TWICE.TXT R", "deleted more")
        self.assertEqual(self.names(1), set())

    # ---- EDIT --------------------------------------------------------

    def test_edit_changes(self):
        """Each case is (text, keys, text after saving)."""
        cases = {
            "OVER.TXT": (b"abcd\r\n", [extend("i"), "xy"], b"xycd\r\n"),
            "UNDO.TXT": (b"AB\r\nCD", [DOWN, BACKSPACE, extend("z")], b"AB\r\nCD"),
            "BLANK.TXT": (b"AB\r\n\r\nX", [DOWN, DOWN, UP, "zz"], b"AB\r\nzz\r\nX"),
            "FIRST.TXT": (b"\r\nX", [DOWN, UP, "zz"], b"zz\r\nX"),
        }
        self.boot([(n, text + b"\x1a") for n, (text, _, _) in cases.items()]
                  + [("REPL.TXT", b"foo foo\x1a")])
        for name, (_, keys, expected) in cases.items():
            with self.subTest(name):
                self.edit(name, *keys)
                self.save_and_quit()
                self.assertEqual(self.content(name).split(b"\x1a")[0], expected)
        self.edit("REPL.TXT", extend("r"))
        self.smoke.command("foo", 200)
        self.smoke.command("bar", 200)
        self.smoke.key("a", 300)
        self.save_and_quit()
        self.assertEqual(self.content("REPL.TXT").split(b"\x1a")[0], b"bar bar")

    def test_edit_view(self):
        self.boot([
            ("LINES.TXT", b"".join(b"line %d\r\n" % i for i in range(1, 259))
             + b"target\r\n\x1a"),
            ("WRAP.TXT", b"x" * 49 + b"\r\nsecond\r\nthird\r\n\x1a")])
        self.edit("LINES.TXT", extend("f"))
        self.smoke.command("target", 500)
        row = self.smoke.memory(self.smoke.cb_bank, self.smoke.cursor_row, 1)[0]
        self.assertEqual(self.smoke.screen()[row][1:], "arget")
        self.smoke.key(extend("q"), 600)
        self.edit("WRAP.TXT", extend("w"), *"abc")
        self.assertEqual(self.smoke.screen()[1:4], ["xx", "second", "third"])
        self.smoke.key(extend("q"), 400)
        self.smoke.key("n", 500)

    def test_edit_failed_saves_keep_the_text(self):
        self.boot([("LOCK.TXT", b"locked\r\n\x1a"), ("FILE1.TXT", b"one\x1a"),
                   ("FILE2.TXT", b"two\x1a")], attributes=[("LOCK.TXT", 0, 9)])
        before = self.names()
        self.edit("LOCK.TXT", "zz")
        self.smoke.key(extend("s"), 1500)
        self.assertIn("Write error", self.smoke.text())
        self.assertIn("ocked", self.smoke.screen()[0])
        self.assertEqual(self.names(), before)
        self.smoke.key("space", 300)       # dismiss the message
        self.smoke.key(extend("n"), 300)
        self.smoke.key("n", 300)
        self.type("zz")
        self.smoke.key(extend("s"), 300)
        self.smoke.command("FILE?.TXT", 1000)
        self.assertIn("Bad file name", self.smoke.text())
        self.assertEqual(self.names(), before)

    def test_edit_ignores_user_0_when_saving(self):
        self.boot([("NOTE.TXT", b"zero\x1a"), ("NOTE.TXT", b"one\x1a", 1)],
                  attributes=[("NOTE.TXT", 0, 10), ("EDIT.COM", 0, 10)])
        self.command("USER 1", prompt="1A>")
        self.edit("NOTE.TXT", "zz")
        self.save_and_quit("1A>")
        self.assertEqual(self.content("NOTE.TXT", user=1).split(b"\x1a")[0], b"zzone")
        self.assertEqual(self.content("NOTE.TXT").split(b"\x1a")[0], b"zero")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--zx84")
    args, rest = parser.parse_known_args()
    ZX84 = args.zx84
    unittest.main(argv=[__file__, *rest], verbosity=2)
