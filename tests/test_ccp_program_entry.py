"""Transient-program entry conventions: COM header, FCB write-back width."""

from __future__ import annotations

import struct
import unittest

from .layout import ROOT, labels, source


class ComHeaderLoader(unittest.TestCase):
    def test_ccp_constant_matches_the_common_helper(self):
        text = source("src/ccp/miniccp.zpa")
        self.assertIn("CCP_RUN_PROG", text)
        # The CCP is assembled before the BIOS, so the address is a constant
        # that common.zpa asserts against.  Check the built label agrees.
        lbl = labels().get("ccp_run_prog")
        if lbl is not None:
            self.assertEqual(lbl.addr, 0xFCA4)
        self.assertIn('assert ccp_run_prog == 0xFCA4', source("src/bios/common.zpa"))

    def test_classify_once_before_loading_the_host(self):
        helper = source("src/ccp/rsx.zpa")
        self.assertIn("cp 0xC9", helper)
        self.assertIn("ld a, (RX_HEADER+3)", helper)
        self.assertIn("ld de, RX_HEADER+128", helper)
        self.assertIn("ld hl, (RX_HEADER+1)", helper)
        self.assertIn("ld a, 2\n    ld (RX_MAIN+32), a", helper)
        stub = source("src/ccp/miniccp.zpa").split(".stub_src:")[1]
        self.assertIn("jp nz, 0x0000", stub.split("jp CCP_RUN_PROG")[0])
        entry = source("src/bios/common.zpa").split("ccp_run_prog:")[1]
        self.assertNotIn("cp 0xC9", entry.split("jp 0x0100")[0])

    def test_entry_stack_pushes_warm_boot(self):
        body = source("src/bios/common.zpa")
        body = body[body.index("ccp_run_prog:"):]
        self.assertIn("push hl", body)
        self.assertIn("jp 0x0100", body)

    def test_stub_cannot_reach_the_interrupt_vector(self):
        text = source("src/ccp/miniccp.zpa")
        self.assertIn("overruns the IM 1 vector", text)
        self.assertIn('jp CCP_RUN_PROG', text)


class GencomImages(unittest.TestCase):
    def built(self, filename):
        path = ROOT / "build" / filename
        if not path.is_file():
            self.skipTest(f"build {filename} first")
        return path.read_bytes()

    def test_helper_is_the_exact_staged_payload(self):
        payload = self.built("rsx.bin")
        table = labels()
        offset = table["screen5_image_end"].addr - table["screen5_image"].addr
        self.assertEqual(table["common_image"].addr - table["rsx_image"].addr,
                         len(payload))
        self.assertEqual(self.built("CPM3C.SYS")[offset:offset + len(payload)], payload)
        self.assertLessEqual(len(payload), 0x2000 - 0x1800)
        self.assertLessEqual(table["system_helpers_end"].addr, 0x38)

    @staticmethod
    def decode(data):
        """Read file-relative descriptors independently of the Z80 loader."""
        end = 256 + int.from_bytes(data[1:3], "little")
        hooks = []
        for n in range(data[15]):
            offset, size, flag, name = struct.unpack_from("<HHBx8s", data, 16 * (n + 1))
            if offset < end:
                raise ValueError("overlapping attachment")
            end = offset + size + (size + 7) // 8
            if end > len(data):
                raise ValueError("short attachment")
            if flag == 0xFF:
                continue
            bits = data[offset + size:end]
            marked = [i for i in range(size) if bits[i // 8] & (128 >> (i % 8))]
            hooks.append((name.rstrip(), data[offset:offset + size], marked))
        return hooks

    def test_fixture_covers_both_records_and_partial_bitmap(self):
        data = self.built("rsxtest.com")
        self.assertEqual(data[15], 8)
        first, second = self.decode(data)
        self.assertEqual((first[0], first[2]), (b"FIRST", [8, 48]))
        self.assertEqual((second[0], second[2]), (b"SECOND", [8]))
        for _, code, _ in (first, second):
            self.assertEqual(code[6:9], bytes.fromhex("C3 1B 01"))
            self.assertNotEqual(len(code) % 8, 0)
        self.assertEqual(first[1][46:49], bytes.fromhex("CD 09 01"))
        self.assertEqual((first[1][14], second[1][14]), (0, 255))

    def test_bad_fixture_reaches_a_truncated_attachment(self):
        with self.assertRaisesRegex(ValueError, "short attachment"):
            self.decode(self.built("rsxbad.com"))


class FcbWriteback(unittest.TestCase):
    def test_sequential_writeback_stops_at_byte_32(self):
        common = source("src/bios/common.zpa")
        body = common[common.index("writeback_fcb:"):]
        body = body[:body.index("ret")]
        self.assertIn("ld bc, 33", body)

    def test_random_record_calls_write_all_36(self):
        bdos = source("src/bdos/bdos.zpa")
        # F35 (file size) and F36 (set random record) publish R0/R1/R2.
        self.assertIn("writeback_fcb_rrr:", bdos)
        store = bdos[bdos.index("store_random:"):bdos.index("; writeback_fcb_rrr")]
        self.assertIn("call writeback_fcb_rrr", store)
        f35 = bdos[bdos.index("bf_f35:"):bdos.index("; @proc file_size")]
        self.assertIn("jr store_random", f35)
        f36 = bdos[bdos.index("bf_f36:"):bdos.index("; @proc store_random")]
        self.assertIn("; fall through", f36)

    def test_rrr_helper_targets_the_user_fcb(self):
        bdos = source("src/bdos/bdos.zpa")
        body = bdos[bdos.index("writeback_fcb_rrr:"):]
        # writeback_fcb leaves DE at byte 33 of the caller's FCB.
        self.assertRegex(body, r"call writeback_fcb\(\)[^\n]*\s+ld hl, fcb_buf \+ 33"
                               r"\s+ld bc, 3\s+jp copy_to_user")

    def test_docs_record_the_convention(self):
        api = source("docs/API.md")
        self.assertIn("SP** = 0xF5FE", api)
        self.assertIn("COM file header", api)
        tests = source("docs/third-party-tests.md")
        self.assertIn("FCB+21h", tests)
        self.assertTrue((ROOT / "tools" / "zx84_dri.py").exists())


if __name__ == "__main__":
    unittest.main()
