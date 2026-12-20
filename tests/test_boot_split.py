"""Boot image split: CPM3.SYS (head) + CPM3C.SYS (bank-5 code + common stub).

CPM3.SYS is loaded at C000 and is relocated by `init`, so it must fit the
16K bank-3 window.  The common stub used to live in the tail of the same
file, which capped the whole system at 16K; it is now a separate file.  That
file also carries the screen code that runs from bank 5: the loader stages
it in bank 5 at 62C0, where that code runs, and init copies the common stub
from behind it to F600.  These tests pin the split and the headroom.
"""

from __future__ import annotations

import sys
import unittest
from collections import namedtuple

from .layout import ROOT, labels, source

Label = namedtuple("Label", "name addr")


class BootSplit(unittest.TestCase):
    def test_built_files_reassemble(self):
        names = ("CPM3.SYS", "CPM3C.SYS", "bios.bin")
        if not all((ROOT / "build" / name).exists() for name in names):
            self.skipTest("build outputs missing; run build.cmd first")
        head = (ROOT / "build" / "CPM3.SYS").read_bytes()
        common = (ROOT / "build" / "CPM3C.SYS").read_bytes()
        blob = (ROOT / "build" / "bios.bin").read_bytes()
        self.assertTrue(head)
        self.assertTrue(common)
        self.assertEqual(head + common, blob)

    def test_head_and_common_fit_their_windows(self):
        table = labels()
        if not table:
            self.skipTest("build/bios.lst not present; run build.cmd first")
        head = table["screen5_image"].addr - 0xC000
        screen5 = table["common_image"].addr - table["screen5_image"].addr
        common = table["common_image_end"].addr - table["common_image"].addr
        self.assertGreater(head, 0)
        self.assertGreater(screen5, 0)
        self.assertGreater(common, 0)
        self.assertLessEqual(head, 0x10000 - 0xC000)
        self.assertLessEqual(common, 0xFE00 - 0xF600)
        # CPM3C.SYS fits the loader's bank-5 budget, cut to whole sectors.
        self.assertLessEqual(screen5 + common, (0x8000 - 0x62C0) & ~0x1FF)

    def test_bank5_code_sits_above_the_24x80_buffer(self):
        listing = ROOT / "build" / "bios.lst"
        if not listing.exists():
            self.skipTest("build/bios.lst not present; run build.cmd first")
        tools = str(ROOT / "tools")
        if tools not in sys.path:
            sys.path.insert(0, tools)
        import check_bank5  # type: ignore
        _, addrs, sections = check_bank5.parse(listing)
        table = {n: Label(n, addrs[n]) for n in addrs if sections[n] == "bank5"}
        self.assertRegex(source("src/bios/screen.zpa"), r"LG_BUF\s+equ 0x5B00")
        for name in ("_render_char", "_render_char_body", "_lg_flip_shift",
                     "_scroll_up_b5", "_clear_screen_b5"):
            self.assertIn(name, table)
            self.assertGreaterEqual(table[name].addr, 0x5B00 + 80 * 24, name)
            self.assertLess(table[name].addr, 0x8000, name)

    def test_loader_stages_the_common_boot_file(self):
        text = source("src/boot/loader.asm")
        self.assertIn('db "CPM3C   SYS"', text)
        self.assertRegex(text, r"SYS2_STAGE\s+equ 0x62C0")
        self.assertRegex(text, r"SYS2_BYTES\s+equ 0x8000 - SYS2_STAGE")

    def test_init_copies_from_the_staging_area(self):
        text = source("src/bios/bios.zpa")
        self.assertRegex(text, r"SCREEN5_BASE\s+equ 0x62C0")
        self.assertRegex(text, r"SYS2_STAGE\s+equ SCREEN5_BASE")
        # The common stub sits behind the bank-5 code in the staged file.
        self.assertRegex(text, r"ld hl, SYS2_STAGE \+ \(common_image - screen5_image\)")
        self.assertNotRegex(text, r"ld hl, common_image")
        # The bank-5 code is emitted between the head and the common stub.
        self.assertLess(text.index("screen5_image:"), text.index("common_image:"))
        self.assertGreater(text.index("screen5_image:"), text.index("system_image_end:"))


class Headroom(unittest.TestCase):
    """The BDOS directory/FCB block lives in bank 4, leaving the common stub room."""

    RELOCATED = ("find_free_block", "read_dir_entry", "write_dir_entry",
                 "dir_sector_to_bios", "search_next_entry", "match_fcb",
                 "bf_f15", "bf_f16", "bf_f17", "bf_f18", "close_dir_update")

    def test_directory_helpers_are_in_bank4(self):
        table = labels()
        if not table:
            self.skipTest("build/bios.lst not present; run build.cmd first")
        for name in self.RELOCATED:
            self.assertIn(name, table)
            self.assertLess(table[name].addr, 0x4000, name)

    def test_head_keeps_a_working_margin(self):
        table = labels()
        if not table:
            self.skipTest("build/bios.lst not present; run build.cmd first")
        head = table["screen5_image"].addr - 0xC000
        # The head is a static, load-time image: it never grows at runtime,
        # so this guard exists to catch runaway growth, not to leave room for
        # anything dynamic.  F152 Parse Filename (about 245 bytes) is the
        # largest single resident; the floor allows for it and keeps a margin
        # for small fixes, so the next large feature has to free space first
        # (docs/boot.md, "Image headroom and the growth plan").
        self.assertGreaterEqual(0x4000 - head, 64,
                                "head slack dropped below 64 bytes")

    def test_fixed_common_addresses_did_not_move(self):
        # RAMDISK.FID hardcodes the copy routines and miniccp.zpa the FCB;
        # the relocation is appended after these, so they must not shift.
        table = labels()
        if not table:
            self.skipTest("build/bios.lst not present; run build.cmd first")
        self.assertEqual(table["copy_record_to_tpa"].addr, 0xF97A)
        self.assertEqual(table["copy_record_from_tpa"].addr, 0xF980)
        self.assertEqual(table["ccp_fcb"].addr, 0xFB21)
        # Moved down by 36 bytes when the unused dd_reserved cushion was
        # removed; miniccp.zpa's CCP_RUN_PROG is kept in step by an assert.
        self.assertEqual(table["ccp_run_prog"].addr, 0xFCA4)

    def test_bios_jump_table_is_page_aligned(self):
        # WordStar 4.0 reaches BIOS entry n with LD HL,(0001h) / LD L,3*n /
        # JP (HL), so WBOOT must sit at xx03h.
        table = labels()
        if not table:
            self.skipTest("build/bios.lst not present; run build.cmd first")
        self.assertEqual(table["bios_visible"].addr & 0xFF, 0)
        self.assertEqual(table["bios_visible"].addr, 0xF700)

    def test_dphs_use_the_cpm3_layout(self):
        # A CP/M 3 DPH is 25 bytes (DPB at +12) behind the 10-byte XDPH
        # prefix; FSWP follows DRVTBL and reads the DPB pointer at DPH+12.
        table = labels()
        if not table:
            self.skipTest("build/bios.lst not present; run build.cmd first")
        self.assertEqual(table["xdph_b"].addr - table["xdph_a"].addr, 35)
        self.assertEqual(table["xdph_c"].addr - table["xdph_b"].addr, 35)
        self.assertEqual(table["xdpb_a"].addr - table["xdph_c"].addr, 25)
        text = source("src/bios/common.zpa")
        for drive in "abc":
            body = text.split(f"\nxdph_{drive}:", 1)[1].split("\n\n", 1)[0]
            self.assertIn(f"dw xdpb_{drive}                  ; +12", body)

    def test_floppy_copy_runs_from_common_memory(self):
        table = labels()
        if not table:
            self.skipTest("build/bios.lst not present; run build.cmd first")
        # The transfer must execute in common memory while the TPA is mapped.
        self.assertTrue(0xF600 <= table["deliver_fdc_data"].addr < 0xFE00)


if __name__ == "__main__":
    unittest.main()
