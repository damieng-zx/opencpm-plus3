#!/usr/bin/env python3
"""Exercise the source-built PIP in zx84. Run after build.cmd or build.sh.

Read directory entries and file records from the live floppy controller,
independently of BDOS, TYPE, DIR, and the input images on the host.
"""
from __future__ import annotations

import argparse
from pathlib import Path
import re
import tempfile
import unittest

import mkdsk
from zx84_smoke import MCP, ROOT, Smoke, find_zx84, label_address

BUILD = ROOT / "build"
ZX84 = None
# Deliberately include ^Z, NUL, high bits and different data in each record.
BINARY = bytes((i * 37 + i // 128) & 255 for i in range(259 * 128))


def padded(data):
    return data + b"\x1a" * (-len(data) % 128)


class LiveDisk(mkdsk.DSKImage):
    """Use mkdsk's extent decoder with live, per-inspection sector reads."""

    def __init__(self, mcp, drive, fmt):
        super().__init__(fmt)
        self.mcp, self.drive = mcp, drive
        self.cache = {}

    def _read_record(self, record):
        track, sector, offset = self._record_loc(record)
        return self.read_sector(track, sector)[offset:offset + 128]

    def read_sector(self, track, sector):
        key = track, sector
        if key not in self.cache:
            dump = self.mcp.call("sector_read", {
                "drive": self.drive, "track": track // self.sides,
                "side": track % self.sides, "sector": sector + 1})
            rows = re.findall(r"^[0-9A-F]{4}\s+((?:[0-9A-F]{2} ){16})", dump, re.M)
            data = bytes.fromhex("".join(rows))
            if len(data) != 512:
                raise AssertionError(f"Bad sector {key}: {dump}")
            self.cache[key] = data
        return self.cache[key]

    def entries(self, name, user=0):
        wanted = b"".join(self._parse_cpm_filename(name))
        return [e for i in range(self.dir_entries)
                if (e := self._read_dir_entry(i))[0] == user
                and bytes(c & 127 for c in e[1:12]) == wanted]


class Pip(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mcp = MCP(find_zx84(ZX84), "zx128kplus3")
        cls.addClassCleanup(cls.mcp.close)

    def boot(self, *, full=False, directory=False, profile=False, sparse=False):
        image = mkdsk.DSKImage().load(BUILD / "cpm3-test.dsk")
        other = mkdsk.DSKImage("180k")
        other.set_disc_spec()
        for name, data, user in [
            ("BIG.BIN", BINARY, 0), ("ZERO.BIN", b"", 0),
            ("ONE.DAT", b"one", 0), ("TWO.DAT", b"two", 0),
            ("HIDE.DAT", b"secret", 0), ("ONE.DAT", b"user three", 3),
            ("OLD.TXT", b"original", 0), ("LOCK.TXT", b"protected", 0),
            ("PIPTMP00.TMP", b"existing temp", 0),
            ("PIPBAK00.TMP", b"existing backup", 0),
            ("START.TXT", b"a" * 4095 + b"\x1aignored", 0),
            ("END.TXT", b"b" * 129, 0),
            # Set R0 in the CCP FCB (005Ch), clear R1/R2, call F34 with
            # default DMA or F99. Each fixture modifies ONLY its named file.
            ("CHANGE.COM", self.probe(34, 130), 0),
            ("CUT.COM", self.probe(99, 127), 0),
        ]:
            slot = image._find_free_dir_entry()
            self.assertTrue(image.add_cpm_file(name, data, user=user))
            if name in ("HIDE.DAT", "LOCK.TXT"):
                entry = bytearray(image._read_dir_entry(slot))
                entry[9] |= 128
                if name == "HIDE.DAT":
                    entry[10] |= 128
                image._write_dir_entry(slot, entry)
        if sparse:
            # Leave an extent with records after a missing allocation block.
            slot = image._find_free_dir_entry()
            self.assertTrue(image.add_cpm_file("HOLE.BIN", BINARY[:8192]))
            entry = bytearray(image._read_dir_entry(slot))
            entry[20:22] = bytes(2)
            image._write_dir_entry(slot, entry)
        if profile:
            self.assertTrue(image.add_cpm_file("PROFILE.SUB",
                b"PIP\r\n<C:=ONE.DAT\r\n<BACK.TXT=C:ONE.DAT\r\n<\r\nTYPE BACK.TXT\r\n"))
        self.assertTrue(other.add_cpm_file("OLD.TXT", b"keep"))
        if full:
            self.assertTrue(other.add_cpm_file("FILL.DAT", bytes(168 * 1024)))
        if directory:
            for i in range(other.dir_entries - 1):
                self.assertTrue(other.add_cpm_file(f"FILE{i}.DAT", b""))
        self.mount(image, other)

    def mount(self, image, other):
        tmp = tempfile.TemporaryDirectory(dir=BUILD)
        self.addCleanup(tmp.cleanup)
        a, b = Path(tmp.name) / "a.dsk", Path(tmp.name) / "b.dsk"
        self.formats = image.format_name, other.format_name
        image.save(a)
        other.save(b)
        self.smoke = Smoke(self.mcp, a)
        self.smoke.boot()
        self.mcp.call("load", {"file": str(b), "drive": "B"})

    @staticmethod
    def probe(function, record):
        # LD HL,record / LD (007Dh),HL / XOR A / LD (007Fh),A /
        # LD DE,005Ch / LD C,function / JP 5
        return bytes([0x21, record, 0, 0x22, 0x7d, 0, 0xaf, 0x32, 0x7f, 0,
                      0x11, 0x5c, 0, 0x0e, function, 0xc3, 5, 0])

    def command(self, text, expect=None, frames=650):
        self.smoke.command(text, frames)
        for _ in range(12):
            if self.smoke.prompt_line() == "A>":
                break
            self.mcp.call("run", {"frames": 500})
        screen = self.smoke.since(text)
        self.assertEqual(self.smoke.prompt_line(), "A>", screen)
        if expect:
            self.assertIn(expect, screen)
        else:
            self.assertNotRegex(screen, r"error|Cannot create|Same file|No source|PIP destination")
        return screen

    def disk(self, drive=0):
        return LiveDisk(self.mcp, drive, self.formats[drive])

    def check(self, name, data, drive=0, user=0):
        disk = self.disk(drive)
        actual = disk.read_cpm_file(name, user)
        expected = padded(data)
        self.assertEqual(len(actual), len(expected), name)
        if actual != expected:
            i = next(i for i, (a, b) in enumerate(zip(actual, expected)) if a != b)
            self.fail(f"{name} offset {i}: {actual[i]:02X} != {expected[i]:02X}")
        self.assertEqual(len(disk.entries(name, user)), max(1, (len(data) + 16383) // 16384))

    def clean(self, drive=0):
        files = [(n, u) for n, _, u in self.disk(drive).list_files()
                 if re.fullmatch(r"PIP(TMP|BAK)\d\d\.TMP", n)]
        self.assertEqual(sorted(files), [] if drive else
                         [("PIPBAK00.TMP", 0), ("PIPTMP00.TMP", 0)])
        if not drive:
            self.check("PIPBAK00.TMP", b"existing backup")
            self.check("PIPTMP00.TMP", b"existing temp")

    def boot_single(self, status=0x11, large=False, source=BINARY[:9344], fid=True, files=()):
        """zx84 MCP fits two drives. Supply absent-unit ST3 at cold boot."""
        tmp = tempfile.TemporaryDirectory(dir=BUILD)
        self.addCleanup(tmp.cleanup)
        self.media = {}
        self.inserted = "A"
        for letter in "AB":
            path = Path(tmp.name) / (letter + ".dsk")
            if letter == "A":
                disk = mkdsk.DSKImage().load(BUILD / "cpm3-test.dsk")
                if not fid:
                    disk.delete_cpm_file("RAMDISK.FID")
                self.assertTrue(disk.add_cpm_file("SOURCE.BIN", source))
                self.assertTrue(disk.add_cpm_file("ZERO.BIN", b""))
                self.assertTrue(disk.add_cpm_file("FILL.BIN", self.records(120)))
                for name, data in files:
                    self.assertTrue(disk.add_cpm_file(name, data))
                self.assertTrue(disk.add_cpm_file("SWAP.SUB",
                    b"DIR B:OTHER.TXT\r\nTYPE A:SMOKE.TXT\r\n"))
                # LD C,1 / LD D,17 / CALL USERF / DW DD_L_SEEK / RET
                userf = label_address("bios_visible") + 3 * 30
                seek = bytes([0x0e, 1, 0x16, 17, 0xcd, userf & 255, userf >> 8,
                              0xb3, 0, 0xc9])
                self.assertTrue(disk.add_cpm_file("SEEK.COM", seek))
            elif large:
                disk = mkdsk.DSKImage().load(BUILD / "cpm3_720.dsk")
            else:
                disk = mkdsk.DSKImage("180k")
                disk.set_disc_spec()
                self.assertTrue(disk.add_cpm_file("OTHER.TXT", b"destination"))
            disk.save(path)
            self.media[letter] = path
        self.smoke = Smoke(self.mcp, self.media["A"])
        self.mcp.call("disk_boot", {"file": str(self.media["A"])})
        pc = f"{label_address('ci_status'):04X}"
        # Wait for CPM3.SYS first. The loader executes at low addresses too.
        for address in ("C000", pc):
            self.mcp.call("breakpoint", {"address": address})
            try:
                stop = self.mcp.call("run", {"frames": 1000})
                self.assertIn("Breakpoint at " + address, stop)
            finally:
                self.mcp.call("delete_breakpoint", {})
        self.assertIn("LD B,A", stop)
        self.mcp.call("set_register", {"register": "A", "value": hex(status)})
        self.mcp.call("run", {"frames": 1000})
        self.smoke.expect_prompt("cold boot", "A>")
        self.assertEqual(self.smoke.memory(4, label_address("mounted_drive"), 1), b"\0")
        self.mcp.call("fdc_log", {"clear": True})

    def persist(self):
        """Reinsert the modified medium on later swaps, including open files."""
        self.smoke.check_fdc()
        log = self.mcp.call("fdc_log", {})
        self.assertNotIn("Unit=1", log)
        path = self.media[self.inserted]
        image = mkdsk.DSKImage().load(path)
        live = LiveDisk(self.mcp, 0, image.format_name)
        writes = re.findall(r"CMD: WRITE_DATA.*\n.*?Unit=0.*?C=(\d+) H=(\d+) R=(\d+)", log)
        for cyl, side, sector in set(writes):
            track = int(cyl) * image.sides + int(side)
            index = int(sector) - 1
            live.read_sector(track, index)
        if self.inserted == "B":
            # A 72K pass can overflow the controller log. Persist the full
            # live directory and allocated data, including the pending temp.
            for name, _, user in live.list_files():
                live.read_cpm_file(name, user)
        for (track, index), data in live.cache.items():
            image.tracks[track][index][:] = data
        if live.cache:
            image.save(path)
        self.mcp.call("fdc_log", {"clear": True})

    def swap(self, letter):
        self.assertNotEqual(letter, self.inserted)
        self.assertIn(f"Insert disc {letter}: and press a key", self.smoke.screen()[23])
        self.assertEqual(self.smoke.memory(3, label_address("motor_flag"), 1), b"\0")
        self.persist()
        self.mcp.call("load", {"file": str(self.media[letter]), "drive": "A"})
        self.inserted = letter
        self.smoke.key("space", 500)

    def copy_with_swaps(self, data, expected, command="PIP B:=A:SOURCE.BIN[V]"):
        self.smoke.command(command, 450)
        changes = ""
        for _ in range(60):
            row = self.smoke.screen()[23]
            prompt = re.search(r"Insert disc ([AB]):", row)
            if prompt:
                changes += prompt[1]
                self.assertTrue(expected.startswith(changes), (changes, expected))
                self.swap(prompt[1])
            elif self.smoke.prompt_line() == "A>":
                break
            else:
                self.mcp.call("run", {"frames": 400})
        self.assertEqual(self.smoke.prompt_line(), "A>", self.smoke.text())
        self.assertEqual(changes, expected, self.smoke.text())
        self.assertNotIn("error", self.smoke.text().lower())
        self.persist()
        for letter in "AB":
            disk = mkdsk.DSKImage().load(self.media[letter])
            actual = disk.read_cpm_file("SOURCE.BIN")
            self.assertEqual(len(actual), len(data), letter)
            self.assertTrue(actual == data, f"data mismatch on {letter}")
        self.assertEqual(disk.read_cpm_file("OTHER.TXT"), padded(b"destination"))
        self.assertEqual(sorted(n for n, _, _ in disk.list_files()), ["OTHER.TXT", "SOURCE.BIN"])

    @staticmethod
    def records(count):
        # Identify swapped/duplicated records, even more than 256 apart.
        return b"".join(i.to_bytes(2, "little") * 64 for i in range(count))

    def ram_bank(self):
        bank = self.smoke.memory(7, 0x4000, 16384)
        self.assertEqual(len(bank), 16384)
        return bank

    def test_single_drive_copy(self):
        self.boot_single()
        self.copy_with_swaps(BINARY[:9344], "B")

    def test_single_drive_72k(self):
        data = self.records(576)
        self.boot_single(source=data)
        before = self.ram_bank()
        self.copy_with_swaps(data, "B")
        after = self.ram_bank()
        self.assertEqual(after[:1024], before[:1024])
        self.assertTrue(after[1024:-128] == data[457 * 128:])
        self.assertEqual(after[-128:], before[-128:])

    def test_single_drive_multiple_passes(self):
        data = self.records(2 * 576 + 1)
        self.boot_single(source=data)
        self.copy_with_swaps(data, "BABAB")

    def test_single_drive_busy_ram(self):
        data = self.records(458)
        self.boot_single(source=data)
        self.command("PIP C:KEEP.BIN[G7]=A:SMOKE.TXT[V]")
        before = self.ram_bank()
        self.copy_with_swaps(data, "BAB")
        self.assertTrue(self.ram_bank() == before, "occupied C: changed")

    def test_single_drive_tpa_limit(self):
        data = self.records(457)
        self.boot_single(source=data, fid=False)
        before = self.ram_bank()
        self.copy_with_swaps(data, "B")
        self.assertTrue(self.ram_bank() == before, "bank 7 changed without a FID")

    def test_single_drive_zero_length_in_another_user(self):
        data = self.records(458)
        self.boot_single(source=data)
        self.command("PIP C:KEEP.BIN[G15]=A:ZERO.BIN")
        before = self.ram_bank()
        self.copy_with_swaps(data, "BAB")
        self.assertTrue(self.ram_bank() == before, "empty file must count as occupied")

    def test_single_drive_unverified_tpa(self):
        # Four additional records use the otherwise idle sector scratch.
        data = self.records(461)
        self.boot_single(source=data)
        self.command("PIP C:KEEP.BIN=A:SMOKE.TXT")
        before = self.ram_bank()
        self.copy_with_swaps(data, "B", "PIP B:=A:SOURCE.BIN")
        self.assertTrue(self.ram_bank() == before, "unverified copy touched C:")

    def test_single_drive_missing_fid(self):
        data = self.records(462)
        self.boot_single(source=data, fid=False)
        before = self.ram_bank()
        self.copy_with_swaps(data, "BAB", "PIP B:=A:SOURCE.BIN")
        self.assertTrue(self.ram_bank() == before, "bank 7 changed without a FID")

    def test_single_drive_reuse_after_erase(self):
        data = self.records(576)
        self.boot_single(source=data)
        self.command("PIP C:=A:FILL.BIN[V]")
        self.assertTrue(self.ram_bank()[1024:] == self.records(120))
        self.command("ERA C:FILL.BIN")
        before = self.ram_bank()
        self.copy_with_swaps(data, "B")
        after = self.ram_bank()
        self.assertEqual(after[:1024], before[:1024])
        self.assertEqual(after[-128:], before[-128:])

    def test_single_drive_unknown_ram_layout(self):
        data = self.records(458)
        self.boot_single(source=data)
        # A live C: with a different end address must stay untouched.
        self.mcp.call("write_memory", {"bank": 6, "address": "9039", "hex_bytes": "00"})
        before = self.ram_bank()
        self.copy_with_swaps(data, "BAB")
        self.assertTrue(self.ram_bank() == before)

    def test_single_drive_full_on_second_pass(self):
        data = self.records(577)
        self.boot_single(source=data)
        disk = mkdsk.DSKImage().load(self.media["B"])
        self.assertTrue(disk.add_cpm_file("SOURCE.BIN", b"original"))
        # Of 173K available, OTHER.TXT and the old destination use 1K
        # each. Leave exactly 72K for the temp, then fail on record 577.
        self.assertTrue(disk.add_cpm_file("FILL.DAT", bytes(99 * 1024)))
        disk.save(self.media["B"])
        self.smoke.command("PIP B:=A:SOURCE.BIN[V]")
        for letter in "BAB":
            self.smoke.wait_for([f"Insert disc {letter}:"], frames=300, attempts=12)
            self.swap(letter)
        self.smoke.expect("late write failure", "disk full")
        self.smoke.expect_prompt("late failure", "A>")
        live = LiveDisk(self.mcp, 0, "180k")
        self.assertEqual(live.read_cpm_file("SOURCE.BIN"), padded(b"original"))
        self.assertEqual(sorted(n for n, _, _ in live.list_files()),
                         ["FILL.DAT", "OTHER.TXT", "SOURCE.BIN"])
        self.assertTrue(mkdsk.DSKImage().load(self.media["A"]).read_cpm_file(
            "SOURCE.BIN") == data)

    def test_single_drive_rsx(self):
        # Installing the fixture moves the ceiling from F600 to F400,
        # reducing a 576-record batch to 572. The extension must survive.
        data = self.records(573)
        self.boot_single(source=data)
        self.command("RSXTEST", "RSX dispatch PASS")
        self.assertEqual(self.smoke.memory(0, 6, 2), b"\x06\xf4")
        self.copy_with_swaps(data, "BAB")
        self.smoke.command("RSXNEXT")
        self.swap("A")
        self.smoke.expect("resident chain survived", "RSX removal PASS")

    def copy_group(self, files, changes):
        self.boot_single(files=files)
        disk = mkdsk.DSKImage().load(self.media["B"])
        self.assertTrue(disk.add_cpm_file("ONE.GRP", b"old destination"))
        disk.save(self.media["B"])
        self.smoke.command("PIP B:=A:*.GRP[V]")
        for letter in changes:
            self.smoke.wait_for([f"Insert disc {letter}:"], frames=300, attempts=12)
            self.swap(letter)
        for _ in range(10):
            if self.smoke.prompt_line() == "A>":
                break
            self.mcp.call("run", {"frames": 300})
        self.smoke.expect_prompt("group finished", "A>")
        self.persist()
        disk = mkdsk.DSKImage().load(self.media["B"])
        for name, data in files:
            self.assertTrue(disk.read_cpm_file(name) == data, name)
        self.assertEqual(sorted(n for n, _, _ in disk.list_files()),
                         sorted(["OTHER.TXT"] + [n for n, _ in files]))

    def test_single_drive_wildcard_batch(self):
        # Four 16-byte descriptors round up to one record. Queue the
        # first three files, use bank 7 for the tail of the fourth.
        files = [("ONE.GRP", self.records(192)), ("ZERO.GRP", b""),
                 ("TWO.GRP", b"B" * (192 * 128)), ("LAST.GRP", self.records(191))]
        self.copy_group(files, "B")

    def test_single_drive_wildcard_continuation(self):
        # A partial final file must resume from its FCB with the entire
        # TPA available again. The following file starts a fresh group.
        files = [("ONE.GRP", self.records(440)), ("TWO.GRP", self.records(150)),
                 ("LAST.GRP", self.records(1))]
        self.copy_group(files, "BABAB")

    def test_single_drive_short_spill(self):
        # Wildcard names consume one record of TPA. Only the last
        # record of the first file needs bank 7. Copy B: back to A:.
        self.boot_single()
        data = self.records(457)
        disk = mkdsk.DSKImage().load(self.media["B"])
        self.assertTrue(disk.add_cpm_file("FIRST.DAT", data))
        self.assertTrue(disk.add_cpm_file("LAST.DAT", b"last"))
        disk.save(self.media["B"])
        self.smoke.command("PIP A:=B:*.DAT[V]")
        for letter in "BABA":
            self.smoke.wait_for([f"Insert disc {letter}:"], frames=300, attempts=10)
            self.swap(letter)
        self.smoke.expect_prompt("reverse wildcard copy", "A>")
        live = LiveDisk(self.mcp, 0, "720k")
        self.assertTrue(live.read_cpm_file("FIRST.DAT") == data)
        self.assertEqual(live.read_cpm_file("LAST.DAT"), padded(b"last"))
        self.assertEqual(self.ram_bank()[1024:1152], data[-128:])

    def test_single_drive_selection(self):
        self.boot_single(status=0x09)  # bit 3 alone cannot identify a drive
        self.smoke.command("SCREEN 32")
        self.smoke.esc("1")
        self.smoke.finish_prompt()
        self.assertIn("Drive is A:", self.smoke.screen()[23])
        self.smoke.command("DIR B:OTHER.TXT")
        self.swap("B")
        self.smoke.expect("B directory", "B: OTHER", "Drive is B:")
        for cmd in ("DIR B:OTHER.TXT", "DIR C:", "DIR B:OTHER.TXT"):
            self.smoke.command(cmd)
            self.assertIn("Drive is B:", self.smoke.screen()[23])
        self.smoke.command("DIR A:SOURCE.BIN")
        self.swap("A")
        self.smoke.expect("A directory", "A: SOURCE", "Drive is A:")
        self.persist()

    def test_single_drive_submit(self):
        self.boot_single()
        self.smoke.command("SUBMIT SWAP", 1200)
        self.swap("B")
        self.smoke.expect("script accessed virtual B", "B: OTHER")
        # An active queue, unlike an idle prompt, needs the A: disc back.
        self.swap("A")
        self.smoke.expect("continued script", "TYPE A:SMOKE.TXT", "SMOKE OK")
        self.smoke.expect_prompt("submit finished", "A>")
        self.persist()

    def test_single_drive_direct_bios(self):
        self.boot_single(large=True)
        self.smoke.command("DISKTEST 30", 800)
        # F50 selects A: twice while BDOS is using B:. F20 and F18 must
        # each reselect B: even though its DPB was already cached.
        for letter in "BABAB":
            self.swap(letter)
        self.smoke.expect("direct BIOS selection", "T30 B16 16-bit blocks PASS")
        self.smoke.expect_prompt("warm boot", "A>")
        self.persist()

    def test_single_drive_raw_unit(self):
        self.boot_single()
        self.command("SEEK")
        log = self.mcp.call("fdc_log", {})
        self.assertIn("Unit=1 seeking to cylinder 17", log)
        self.mcp.call("fdc_log", {"clear": True})
        self.smoke.command("DIR B:OTHER.TXT")
        self.swap("B")
        self.smoke.expect("logical unit after DD_L_SEEK", "B: OTHER")
        self.persist()

    def test_records_extents_and_replace(self):
        self.boot()
        self.command("PIP B:=A:BIG.BIN[V]", frames=2400)
        self.check("BIG.BIN", BINARY, 1)
        self.command("PIP BIG.BIN=B:[V]", frames=2400)
        self.check("BIG.BIN", BINARY)
        self.command("PIP B:BIG.BIN=ZERO.BIN[V]")
        self.check("BIG.BIN", b"", 1)
        self.command("PIP OLD.TXT=BIG.BIN", frames=2000)
        self.check("OLD.TXT", BINARY)
        self.command("PIP OLD.TXT=ONE.DAT")
        self.check("OLD.TXT", b"one")
        self.clean()
        self.clean(1)

    def test_16_bit_blocks_and_s2(self):
        # A 33rd extent needs S2. Both ends of this transfer must use
        # allocation blocks above 255. Keep each record distinguishable.
        image = mkdsk.DSKImage().load(BUILD / "cpm3-dist720.dsk")
        for name, _, _ in image.list_files():
            if name not in {"CPM3.SYS", "CPM3C.SYS", "CCP.COM", "PIP.COM",
                            "FONT32.BIN", "FONT51.BIN", "FONT64.BIN", "RAMDISK.FID"}:
                image.delete_cpm_file(name)
        other = mkdsk.DSKImage("720k")
        other.set_disc_spec()
        data = b"".join(i.to_bytes(2, "little") * 64 for i in range(4097))
        self.assertTrue(other.add_cpm_file("LARGE.BIN", data))
        self.mount(image, other)
        self.smoke.command("PIP A:=B:LARGE.BIN[V]", 2000)
        for _ in range(80):
            if self.smoke.prompt_line() == "A>":
                break
            self.mcp.call("run", {"frames": 1000})
        self.assertEqual(self.smoke.prompt_line(), "A>", self.smoke.text())
        self.check("LARGE.BIN", data)
        self.assertTrue(any(e[14] & 1 for e in self.disk().entries("LARGE.BIN")))

    def test_archive_and_truncate(self):
        self.boot()
        self.command("PIP B:=BIG*.BIN[AV]", frames=2400)
        self.check("BIG.BIN", BINARY, 1)
        self.assertEqual([e[11] >> 7 for e in self.disk().entries("BIG.BIN")], [1, 1, 1])
        self.command("ERA B:BIG.BIN")
        self.command("PIP B:=BIG*.BIN[A]")
        self.assertFalse(self.disk(1).entries("BIG.BIN"))
        self.command("CHANGE BIG.BIN")
        self.assertEqual([e[11] >> 7 for e in self.disk().entries("BIG.BIN")], [1, 0, 1])
        changed = self.disk().read_cpm_file("BIG.BIN")
        self.assertNotEqual(changed[130*128:131*128], BINARY[130*128:131*128])
        self.command("PIP B:=BIG*.BIN[A]", frames=2000)
        self.check("BIG.BIN", changed, 1)
        self.command("CUT BIG.BIN")
        self.check("BIG.BIN", changed[:16384])
        self.assertFalse(self.disk().entries("BIG.BIN")[0][11] & 128)
        self.command("PIP B:=BIG*.BIN[A]", frames=1500)
        self.check("BIG.BIN", changed[:16384], 1)
        self.clean(1)

    def test_wildcards_users_and_attributes(self):
        self.boot()
        self.command("PIP B:=A:*.DAT[V]")
        self.check("ONE.DAT", b"one", 1)
        self.check("TWO.DAT", b"two", 1)
        self.assertFalse(self.disk(1).entries("HIDE.DAT"))
        self.command("PIP B:=HIDE.DAT", "No source file")
        self.command("PIP B:[G15]=A:H?DE.DAT[R]")
        self.check("HIDE.DAT", b"secret", 1, 15)
        entry = self.disk(1).entries("HIDE.DAT", 15)[0]
        self.assertEqual((entry[9] >> 7, entry[10] >> 7), (1, 1))
        self.command("PIP A:[G12]=A:ONE.DAT[G3V]")
        self.check("ONE.DAT", b"user three", user=12)
        self.check("ONE.DAT", b"one")
        self.command("PIP A:[G3]=A:ONE.DAT[G3]", "Same file")
        self.check("ONE.DAT", b"user three", user=3)
        self.clean()

    def test_text_and_object_joins(self):
        self.boot()
        self.command("PIP MIX.TXT=START.TXT,END.TXT[V]")
        self.check("MIX.TXT", b"a" * 4095 + b"b" * 129)
        self.command("PIP OBJ.BIN=ONE.DAT[O],BIG.BIN[OV]", frames=2400)
        self.check("OBJ.BIN", padded(b"one") + BINARY)
        self.command("PIP E.TXT=ONE.DAT[E],TWO.DAT[E]", "onetwo")
        self.check("E.TXT", b"onetwo")
        self.command("PIP CON:=ONE.DAT", "one")
        self.clean()

    def test_syntax_and_source_failures(self):
        self.boot()
        before = self.disk().list_files()
        for tail in ("A:OLD.TXT", "OLD.TXT=", "B:=A:", "OLD.TXT=*.DAT",
                     "OLD.TXT=ONE.DAT,", "OLD.TXT=ONE.DAT[Z]", "OLD.TXT=ONE.DAT[G16]",
                     "OLD.TXT=ONE.DAT[V", "OLD.TXT=ONE.DAT[]", "D:=ONE.DAT", "CON:=A:",
                     "OLD.TXT=ONE.DAT,BADTOOLONG.DAT", "OLD.TXT=ONE.DAT,*.BIN",
                     "OLD.TXT[V]=ONE.DAT", "OLD.TXT=ONE.DAT[A]"):
            with self.subTest(tail=tail):
                self.command("PIP " + tail, "PIP destination")
        self.command("PIP OLD.TXT=ONE.DAT,MISSING", "No source file")
        self.command("PIP B:=NO*.XYZ", "No source file")
        self.command("PIP OLD.TXT=A:OLD.TXT", "Same file")
        self.command("PIP OLD.TXT=ONE.DAT,OLD.TXT", "Same file")
        self.assertEqual(self.disk().list_files(), before)
        self.check("OLD.TXT", b"original")
        self.clean()

    def test_read_only_and_confirmation(self):
        self.boot()
        self.smoke.command("PIP LOCK.TXT=ONE.DAT")
        self.assertIn("read-only", self.smoke.prompt_line())
        self.smoke.key("n", 450)
        self.check("LOCK.TXT", b"protected")
        self.assertTrue(self.disk().entries("LOCK.TXT")[0][9] & 128)
        self.command("PIP LOCK.TXT=ONE.DAT[W]")
        self.check("LOCK.TXT", b"one")
        self.assertFalse(self.disk().entries("LOCK.TXT")[0][9] & 128)
        self.smoke.command("PIP B:=*.DAT[C]")
        self.assertIn("ONE.DAT copy", self.smoke.prompt_line())
        self.smoke.key("n", 300)
        self.assertIn("TWO.DAT copy", self.smoke.prompt_line())
        self.smoke.key("y", 700)
        self.assertFalse(self.disk(1).entries("ONE.DAT"))
        self.check("TWO.DAT", b"two", 1)
        self.clean()

    def test_premature_eof(self):
        self.boot(sparse=True)
        self.command("PIP OLD.TXT=HOLE.BIN[V]", "Read error")
        self.check("OLD.TXT", b"original")
        self.command("PIP B:=HOLE*.BIN[A]", "Read error")
        self.assertFalse(self.disk(1).entries("HOLE.BIN"))
        self.assertFalse(self.disk().entries("HOLE.BIN")[0][11] & 128)
        self.clean()
        self.clean(1)

    def test_rename_rollback(self):
        self.boot()
        # The first F23 moves LOCK.TXT to a backup. Force a name collision
        # for the second F23 by changing its destination after LDIR. The
        # third rename must restore the old name and read-only bit.
        self.mcp.call("type", {"text": "PIP LOCK.TXT=ONE.DAT[W]"})
        self.mcp.call("memory_watchpoint", {
            "address": "0EDF", "mode": "write", "length": 1})
        try:
            self.mcp.call("key", {"name": "enter"})
            for _ in range(2):
                hit = self.mcp.call("continue", {"max_frames": 1500})
                self.assertIn("Memory watchpoint", hit)
            self.assertEqual(self.smoke.memory(0, 0x0ed5, 11), b"LOCK    TXT")
            self.mcp.call("write_memory", {
                "bank": 0, "address": "0ED5", "hex_bytes": b"PIPBAK00TMP".hex()})
        finally:
            self.mcp.call("delete_memory_watchpoint", {})
        self.mcp.call("run", {"frames": 700})
        self.smoke.expect("Replacement refused", "Rename error")
        self.check("LOCK.TXT", b"protected")
        self.assertTrue(self.disk().entries("LOCK.TXT")[0][9] & 128)
        self.clean()

    def test_verify_reads_physical_sector(self):
        self.boot()
        # One record fits entirely in the deblocking cache. The new file
        # follows OLD.TXT on B:, with its first sector in block 3.
        self.mcp.call("fdc_log", {"clear": True})
        self.command("PIP B:=ONE.DAT[V]")
        log = self.mcp.call("fdc_log", {})
        ops = re.findall(
            r"CMD: (READ_DATA|WRITE_DATA).*\n.*?Unit=(\d+).*?C=(\d+) H=(\d+) R=(\d+)",
            log)
        data = [op for op, unit, track, head, sector in ops
                if (unit, track, head, sector) == ("1", "1", "0", "7")]
        self.assertIn("WRITE_DATA", data)
        self.assertIn("READ_DATA", data[data.index("WRITE_DATA") + 1:])
        self.check("ONE.DAT", b"one", 1)

    def test_verify_mismatch(self):
        self.boot()
        # Stop on the first comparison, then corrupt the next byte of
        # the readback buffer. Both the old file and source must survive.
        self.mcp.call("type", {"text": "PIP OLD.TXT=ONE.DAT[V]"})
        self.mcp.call("memory_watchpoint", {
            "address": "0F00", "mode": "read", "length": 1})
        try:
            self.mcp.call("key", {"name": "enter"})
            # The CCP's own code reaches this address before PIP is loaded.
            for _ in range(200):
                hit = self.mcp.call("continue", {"max_frames": 1500})
                self.assertIn("Memory watchpoint", hit)
                if self.smoke.memory(0, 0x0f00, 3) == b"one":
                    break
            self.assertEqual(self.smoke.memory(0, 0x0f00, 3), b"one")
            self.mcp.call("write_memory", {
                "bank": 0, "address": "0F01", "hex_bytes": "FF"})
        finally:
            self.mcp.call("delete_memory_watchpoint", {})
        self.mcp.call("run", {"frames": 650})
        self.smoke.expect("Verify mismatch", "Verify error")
        self.assertEqual(self.smoke.prompt_line(), "A>")
        self.check("OLD.TXT", b"original")
        self.check("ONE.DAT", b"one")
        self.clean()

    def test_ram_drive_and_archive_failure(self):
        self.boot()
        self.command("PIP C:=ONE.DAT[V]")
        self.command("PIP FROMC.DAT=C:ONE.DAT[V]")
        self.check("FROMC.DAT", b"one")
        self.command("PIP C:=BIG*.BIN[AV]", "disk full", frames=1100)
        self.assertFalse(any(e[11] & 128 for e in self.disk().entries("BIG.BIN")))
        self.command("PIP C:=TWO.DAT")
        self.command("PIP FROMC.DAT=C:TWO.DAT")
        self.check("FROMC.DAT", b"two")
        self.clean()

    def test_disk_full(self):
        self.boot(full=True)
        self.command("PIP B:OLD.TXT=BIG.BIN[V]", "disk full")
        self.check("OLD.TXT", b"keep", 1)
        self.check("BIG.BIN", BINARY)
        self.clean(1)
        self.command("PIP B:=ONE.DAT")
        self.check("ONE.DAT", b"one", 1)

    def test_directory_full(self):
        self.boot(directory=True)
        self.command("PIP B:OLD.TXT=ONE.DAT", "Cannot create")
        self.check("OLD.TXT", b"keep", 1)
        self.clean(1)

    def test_submit_and_interactive(self):
        self.boot(profile=True)
        self.smoke.wait_for(["TYPE BACK.TXT", "one"], frames=500, attempts=10)
        self.check("BACK.TXT", b"one")
        self.smoke.command("PIP")
        self.assertEqual(self.smoke.prompt_line(), "*")
        self.smoke.command("bad")
        self.assertEqual(self.smoke.prompt_line(), "*")
        self.smoke.command("result.txt = two.dat [v]")
        self.assertEqual(self.smoke.prompt_line(), "*")
        self.smoke.key("enter", 400)
        self.assertEqual(self.smoke.prompt_line(), "A>")
        self.check("RESULT.TXT", b"two")
        self.smoke.command("PIP KEYS.TXT=CON:")
        self.smoke.command("ABC", 180)
        self.smoke.key("shift+sym+z", 700)
        self.check("KEYS.TXT", b"ABC\r\n")
        self.clean()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--zx84")
    args, rest = parser.parse_known_args()
    ZX84 = args.zx84
    unittest.main(argv=[__file__, *rest], verbosity=2)
