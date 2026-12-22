"""The R/O attribute is enforced on delete, rename and writes."""

from __future__ import annotations

import unittest

from .layout import source


def body(text: str, start: str, end: str) -> str:
    begin = text.index(start)
    return text[begin:text.index(end, begin)]


class ErrorMode(unittest.TestCase):
    """F45: FFh returns the code, FEh returns and displays, else abort."""

    def test_ro_error_distinguishes_ffh_and_feh(self):
        text = source("src/bdos/bdos.zpa")
        ro = body(text, "ro_error:", "msg_ro:")
        self.assertIn("inc a", ro)            # error_mode == FFh
        self.assertIn("cp 0xFE", ro)          # error_mode == FEh
        self.assertIn("call print_str", ro)
        self.assertIn("jp nz, warm_boot", ro)
        # The old rule treated any odd value as "return".
        self.assertNotIn("and 1", ro)

    def test_ffh_returns_before_the_message(self):
        ro = body(source("src/bdos/bdos.zpa"), "ro_error:", "msg_ro:")
        self.assertLess(ro.index("jr z, .ro_ret"), ro.index("call print_str"))
        # Callers test the zero flag after the call: it must come back NZ.
        self.assertRegex(ro, r"\.ro_ret:\s+ld a, c\s+or a\s+ret")

    def test_disktest_runs_both_return_modes(self):
        t15 = body(source("src/test/disktest.asm"), "test15:", "test16:")
        self.assertIn("ld e, 0xFE", t15)
        self.assertIn("ld e, 0xFF", t15)
        self.assertIn("t15_fe", t15)


class ReadOnlyDelete(unittest.TestCase):
    def test_f19_checks_the_filetype_attribute_bit(self):
        f19 = body(source("src/bdos/bdos.zpa"), "bf_f19:", "bf_f20:")
        # Match, then entry[9] bit 7 (the R/O attribute) must bail out.
        self.assertIn("ld de, 9", f19)
        self.assertIn("bit 7, a", f19)
        self.assertRegex(f19, r"j[pr] nz, \.del_ro_err")
        self.assertIn(".del_ro_err:", f19)
        # Error mode decides between a return and the classic message.
        self.assertIn("call ro_error", f19)
        self.assertIn("ld a, 0xFF", f19)

    def test_f23_checks_the_filetype_attribute_bit(self):
        f23 = body(source("src/bdos/bdos.zpa"), "bf_f23:", "Random access helpers")
        self.assertIn("ld de, 9", f23)
        self.assertIn("bit 7, a", f23)
        self.assertRegex(f23, r"j[pr] nz, \.ren_ro_err")
        # The refusal is F19's, which goes through ro_error.
        self.assertRegex(f23, r"\.ren_ro_err:\s+jp bf_f19\.del_ro_err")

    def test_the_error_path_goes_through_ro_error(self):
        text = source("src/bdos/bdos.zpa")
        ro = body(text, "ro_error:", "msg_ro:")
        self.assertIn("error_mode", ro)
        self.assertIn("call print_str", ro)
        self.assertIn("jp nz, warm_boot", ro)

    def test_writes_refuse_the_file_attribute(self):
        text = source("src/bdos/bdos.zpa")
        check = body(text, "check_write_access:", "; @proc wseq_close_cur")
        self.assertIn("call is_fcb_readonly", check)
        self.assertIn("bit 7, (ix + 9)", check)
        self.assertIn("jp ro_error", check)
        core = body(text, "bf_f21_core:", ".wseq_do:")
        self.assertIn("call check_write_access", core)

    def test_random_writes_check_access_before_creating_an_extent(self):
        text = source("src/bdos/bdos.zpa")
        random = body(text, "wr_random:", "call create_fcb_extent")
        self.assertRegex(random, r"call check_write_access\s+j[pr] nz, \.wrrand_ret")

    def test_disktest_covers_ro_delete_and_rename(self):
        text = source("src/test/disktest.asm")
        t13 = body(text, "test13:", "test14:")
        self.assertIn("F19: Delete", t13)
        self.assertIn("F23: Rename", t13)
        self.assertIn("F30: Set File Attributes", t13)
        self.assertIn("cp 0xFF", t13)
        # F45 error mode must be restored on both paths.
        self.assertGreaterEqual(t13.count("ld c, 45"), 2)
        self.assertGreaterEqual(t13.count("ld e, 0"), 1)

    def test_dri_harness_exercises_the_refusal(self):
        tool = source("tools/zx84_dri.py")
        self.assertIn("ERA RO.TXT", tool)
        self.assertIn("REN NEW.TXT=RO.TXT", tool)
        self.assertIn("Bdos Err: R/O", tool)
        self.assertIn("SET RO.TXT [RW]", tool)

    def test_docs_describe_the_enforcement(self):
        api = source("docs/API.md")
        self.assertIn("R/O attribute", api)
        compat = source("docs/compatibility.md")
        self.assertIn("F19 (delete) and F23", compat)
        self.assertIn("write", compat.lower())


if __name__ == "__main__":
    unittest.main()
