"""16-bit block-number support (CP/M 3, DSM > 255).

A 720K PCW DS/DD disk has 2K blocks and 352 blocks, so the directory and
FCB allocation maps hold eight 16-bit block numbers, low byte first.
These checks pin the BDOS accessors and the mkdsk 720K builder.
"""

from __future__ import annotations

import re
import sys
import tempfile
import unittest
from pathlib import Path

from .layout import ROOT, source

sys.path.insert(0, str(ROOT / "tools"))
import mkdsk  # noqa: E402


class BlockAccessors(unittest.TestCase):
    def test_drive_select_caches_the_map_width(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("select_drive:"):text.index("; @proc open_rw")]
        # The DPB and DPH fields are copied in blocks, so the cache has to
        # keep their order.  The width flag is the high byte of DSM.
        self.assertIn("ld de, cached_spt", body)
        self.assertIn("ld de, cached_dpb", body)
        self.assertIn("cached_blk16: equ cached_dsm + 1", text)
        at = {name: int(addr, 16) for name, addr in
              re.findall(r"^cached_(\w+): equ 0x([0-9A-F]{4})", text, re.M)}
        base = at["spt"]
        self.assertEqual(
            [at[n] - base for n in ("spt", "bsh", "blm", "dsm", "drm", "off")],
            [0, 2, 3, 4, 6, 8])
        self.assertEqual([at[n] - at["dpb"] for n in ("dpb", "csv", "alv")],
                         [0, 2, 4])

    def test_16bit_drives_are_not_rejected(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("select_fcb_drive:"):text.index("; @proc fcb_drive")]
        self.assertNotIn("scf", body)

    def test_map_slot_count(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("map_count:"):text.index("map_block_addr:")]
        self.assertIn("cached_blk16", body)
        self.assertIn("ld a, 16", body)
        self.assertRegex(body, r"ld a, 16\s+ret z\s+rrca")     # 16 or 8

    def test_fcb_and_dir_reads_are_low_byte_first(self):
        text = source("src/bdos/bdos.zpa")
        # get_fcb_block points at the FCB and falls into get_dir_block.
        fcb = text[text.index("get_fcb_block:"):text.index("get_dir_block:")]
        self.assertIn("ld hl, fcb_buf", fcb)
        self.assertIn("; fall through", fcb)
        body = text[text.index("get_dir_block:"):text.index("; @proc shr_hl_3")]
        self.assertRegex(body, r"ld a, \(hl\)[^\n]*\s+inc hl\s+ld h, \(hl\)")
        self.assertIn("ld l, a", body)

    def test_fcb_store_is_low_byte_first(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("put_fcb_block:"):text.index("get_dir_block:")]
        self.assertIn("ld (hl), e", body)
        self.assertIn("ld (hl), d", body)
        self.assertLess(body.index("ld (hl), e"), body.index("ld (hl), d"))

    def test_a_block_above_255_is_stored_low_byte_first(self):
        """Block 0x0143 is bytes 43 01.  Read the other way round it is block
        0x4301, far off the end of a 720K disc; that is the 'Track 200,
        sector 2 missing address mark' Locomotive's CP/M reported."""
        dsk = mkdsk.DSKImage("720k")
        entry = bytearray(32)
        dsk._set_entry_blocks(entry, [0x0143, 0x0002])
        self.assertEqual(bytes(entry[16:20]), bytes([0x43, 0x01, 0x02, 0x00]))
        self.assertEqual(dsk._entry_blocks(entry), [0x0143, 0x0002])

    def test_alloc_vector_ops_take_16bit_blocks(self):
        text = source("src/bdos/bdos.zpa")
        for name in ("set_alloc_bit:", "clear_alloc_bit:"):
            body = text[text.index(name):text.index("; @proc ", text.index(name) + 1)]
            self.assertIn("call alv_bit_addr", body, name)
        # The shared lookup divides the whole 16-bit block number by 8.
        body = text[text.index("alv_bit_addr:"):text.index("; @proc set_alloc_bit")]
        self.assertIn("call shr_hl_3", body)
        shift = text[text.index("shr_hl_3:"):text.index("; @proc alv_bit_addr")]
        self.assertEqual(shift.count("srl h"), 3)
        self.assertEqual(shift.count("rr l"), 3)

    def test_find_free_block_returns_hl(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("find_free_block:"):
                    text.index("read_dir_entry:", text.index("find_free_block:"))]
        self.assertIn("ld hl, 0", body)
        self.assertIn("inc hl", body)
        self.assertIn("(cached_dsm)", body)

    def test_alv_is_cleared_for_every_format(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("build_alv:"):text.index(".mark_dir:")]
        self.assertNotIn("all_used", body)
        self.assertIn("inc a                      ; A = 0: every block free\n"
                      "    call .fill_alv", body)


class MkDsk720k(unittest.TestCase):
    def test_format_geometry(self):
        fmt = mkdsk.FORMATS["720k"]
        self.assertEqual(fmt["cylinders"], 80)
        self.assertEqual(fmt["sides"], 2)
        self.assertEqual(fmt["block_size"], 2048)
        self.assertEqual(fmt["dsm"], 351)
        self.assertEqual(fmt["disc_type"], 3)

    def test_image_and_directory_entry(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "test720.dsk"
            dsk = mkdsk.DSKImage("720k")
            dsk.set_disc_spec()
            payload = bytes(range(128)) * 8           # 8 records = 1 block
            self.assertTrue(dsk.add_cpm_file("B16.TXT", payload))
            dsk.save(path)

            data = path.read_bytes()
            self.assertEqual(data[0x30], 80)          # cylinders
            self.assertEqual(data[0x31], 2)           # sides

            loaded = mkdsk.DSKImage().load(path)
            self.assertEqual(loaded.block_bits, 16)
            entry = loaded._read_dir_entry(0)
            self.assertEqual(entry[1:12], b"B16     TXT")
            self.assertEqual(entry[15], 8)            # RC
            # Little-endian block number in the first slot (block 2).
            self.assertEqual((entry[16], entry[17]), (0x02, 0x00))
            self.assertEqual(loaded._entry_blocks(entry), [2])

    def test_multiple_blocks_and_extent_entries(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "big.dsk"
            dsk = mkdsk.DSKImage("720k")
            payload = b"Z" * (128 * 20)               # 20 records = 2 blocks
            self.assertTrue(dsk.add_cpm_file("BIG.TXT", payload))
            entry = dsk._read_dir_entry(0)
            self.assertEqual(dsk._entry_blocks(entry), [2, 3])


class TestTool(unittest.TestCase):
    def test_disktest_t30_covers_the_16bit_operations(self):
        text = source("src/test/disktest.asm")
        body = text[text.index("test30:"):text.index("; --- shared helpers")]
        for fn in ("ld c, 22", "ld c, 21", "ld c, 35", "ld c, 46",
                   "ld c, 33", "ld c, 99"):
            self.assertIn(fn, body)
        self.assertIn('db "B16A    TMP"', text)
        self.assertIn('db "T30 B16 16-bit blocks$"', text)
        # It must not run on a plain 8-bit-block B:.
        self.assertIn("cp 4", body)          # BSH = 4 (2K blocks)
        self.assertIn("msg_skip", body)


if __name__ == "__main__":
    unittest.main()
