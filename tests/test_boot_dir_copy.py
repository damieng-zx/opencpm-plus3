"""The loader's directory copy in bank 7, which the BIOS reads during boot."""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def body(text: str, start: str, end: str) -> str:
    a = text.index(start)
    return text[a:text.index(end, a + len(start))]


def equ(text: str, name: str) -> int:
    m = re.search(rf"^{name}\s+equ\s+(0x[0-9A-Fa-f]+|\d+)", text, re.M)
    if not m:
        raise AssertionError(f"{name} is not defined")
    return int(m.group(1), 0)


CLEARS = re.compile(r"xor a\s+ld \(LF_DIR_CNT\), a")


class Agreement(unittest.TestCase):
    """The loader and the BIOS are assembled apart, so each states the
    hand-off itself; the two must name the same bytes."""

    def setUp(self):
        self.loader = read("src/boot/loader.asm")
        self.bios = read("src/bios/bios.zpa")

    def test_both_sides_name_the_same_addresses(self):
        for name in ("LF_CCP_LEN", "LF_DIR_TRK", "LF_DIR_SEC", "LF_DIR_CNT", "BOOT_DIR"):
            self.assertEqual(equ(self.loader, name), equ(self.bios, name), name)

    def test_hand_off_follows_the_ccp_length_word(self):
        # LF_CCP_LEN is a word, so the next free byte is two on.
        self.assertEqual(equ(self.bios, "LF_DIR_TRK"), equ(self.bios, "LF_CCP_LEN") + 2)

    def test_loader_copies_in_the_bios_system_mode(self):
        # Bank 7 is at 4000 only in special mode 3 (banks 4,7,6,3), the mode
        # the BIOS runs in, and the motor must stay on for the next read.
        system = equ(self.bios, "BANK1_1FFD") | equ(self.bios, "MOTOR_BIT")
        self.assertEqual(equ(self.loader, "PAGING_M3"), system)
        copy = body(self.loader, "hand_over_directory:", "    ret")
        self.assertIn("ld a, PAGING_M3", copy)
        self.assertIn("ld a, PAGING_M2", copy, "the loader must go back to mode 2")


class RamDiscLayout(unittest.TestCase):
    """The copy borrows C:'s data blocks; it must miss the parts of bank 7
    that RAMDISK.FID writes when it starts."""

    def setUp(self):
        rd = read("src/fid/ramdisk.asm")
        self.base = equ(rd, "RAMDISK_BASE")
        self.dir_end = self.base + equ(rd, "DIR_BLOCK_SIZE")
        self.magic = self.base + equ(rd, "RAMDISK_SIZE") - 8
        self.boot_dir = equ(read("src/bios/bios.zpa"), "BOOT_DIR")

    def test_copy_starts_after_cs_directory_block(self):
        self.assertGreaterEqual(self.boot_dir, self.dir_end)

    def test_largest_directory_ends_below_the_signature(self):
        # 720K: 128 entries of 32 bytes.
        self.assertLessEqual(self.boot_dir + 128 * 32, self.magic)

    def test_copy_is_sector_aligned(self):
        # boot_dir_hit turns a sector index into a page with no low byte.
        self.assertEqual(self.boot_dir & 0x1FF, 0)


class EndOfBoot(unittest.TestCase):
    """Every way the disc or bank 7 can change ends the copy."""

    def setUp(self):
        self.bios = read("src/bios/bios.zpa")
        self.fdc = read("src/bios/fdc765.zpa")

    def test_console_input_ends_it(self):
        self.assertRegex(body(self.bios, "con_in:", ".keyboard"), CLEARS)

    def test_any_xbios_call_ends_it(self):
        self.assertRegex(body(self.bios, "xbios_handler:", "sub 0x80"), CLEARS)

    def test_a_write_ends_it(self):
        self.assertRegex(body(self.fdc, "flush_deblock_body:", "; Re-derive"), CLEARS)

    def test_selecting_c_ends_it(self):
        self.assertRegex(body(self.bios, ".sel_c:", ".bad_drive:\n"), CLEARS)

    def test_a_hit_does_not_start_the_motor(self):
        ensure = body(self.fdc, "ensure_sector:", ".do_seek:")
        self.assertLess(ensure.index("call boot_dir_hit"), ensure.index("call motor_on"))


if __name__ == "__main__":
    unittest.main()
