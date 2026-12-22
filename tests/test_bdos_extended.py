"""CP/M 3 extended BDOS functions: F44/F46/F47/F59/F98/F107/F108/F111/F112."""

from __future__ import annotations

import unittest

from .layout import labels, source


class ExtendedDispatch(unittest.TestCase):
    def test_low_table_entries(self):
        text = source("src/bdos/bdos.zpa")
        table = text[text.index("dispatch_low:"):text.index("dispatch_ext:")]
        for fn in ("bf_f44", "bf_f45", "bf_f46", "bf_f47", "bf_f48", "bf_f49", "bf_f50"):
            self.assertIn(fn, table, f"{fn} missing from dispatch_low")

    def test_ext_table_entries(self):
        text = source("src/bdos/bdos.zpa")
        table = text[text.index("dispatch_ext:"):text.index("; @proc bdos_ret")]
        for fn in ("bf_f107", "bf_f108", "bf_f111"):
            self.assertIn(fn, table, f"{fn} missing from dispatch_ext")
        # F112 prints to LST:, and no printer is fitted.
        self.assertRegex(table, r"dw bdos_eok +; 112 ")

    def test_load_overlay_and_rsx(self):
        text = source("src/bdos/bdos.zpa")
        mid = text[text.index(".mid:"):text.index(".low:")]
        self.assertIn("jp z, bf_f59", mid)
        self.assertIn("jp z, bdos_efail", mid)      # F60: no extension claimed the call
        self.assertIn("jp bdos_eok", mid)           # F98 has nothing to clean up
        self.assertIn("F98", mid)


class RecordMapping(unittest.TestCase):
    """F20/F21/F33 share the block-to-track/sector conversion (map_record)."""

    def test_helper_exists_and_is_annotated(self):
        text = source("src/bdos/bdos.zpa")
        self.assertIn("; @proc map_record", text)
        body = text[text.index("map_record:"):text.index("abs_to_bios:")]
        self.assertIn("(ix + 32)", body)      # CR
        self.assertIn("cached_blm", body)
        self.assertIn("call shl_bsh", body)
        shift = text[text.index("shl_bsh:"):text.index("; @proc put_fcb_block")]
        self.assertIn("cached_bsh", shift)
        self.assertIn("call abs_to_bios", body)
        self.assertIn("set_dma", body)

    def test_abs_to_bios_is_shared(self):
        text = source("src/bdos/bdos.zpa")
        self.assertIn("; @proc abs_to_bios", text)
        body = text[text.index("abs_to_bios:"):text.index("common_image")                      if "common_image" in text else len(text)]
        self.assertIn("cached_spt", body)
        self.assertIn("cached_off", body)
        self.assertIn("call set_trk", body)
        self.assertIn("set_sec", body)
        # The F40 zero-fill walker uses it too, instead of repeating the
        # division and track/sector setup.
        zero = text[text.index("zero_fill_block:"):text.index("bf_f22:")]
        self.assertIn("call abs_to_bios", zero)

    def test_each_file_path_calls_it(self):
        text = source("src/bdos/bdos.zpa")

        read = text[text.index("f20_body:"):text.index("bf_f21:")]
        self.assertIn("call map_record", read)

        write = text[text.index("bf_f21_core:"):text.index("bf_f22:")]
        self.assertIn("call map_record", write)

        rand = text[text.index("bf_f33:"):text.index("bf_f34:")]
        self.assertIn("call map_record", rand)

    def test_the_old_inline_conversion_is_gone(self):
        # The block->record->track/sector/DMA sequence used to be written out
        # in each path; only abs_to_bios should carry the division now.  The
        # directory helpers at the end (dir_sector_to_bios) are separate.
        text = source("src/bdos/bdos.zpa")
        text = text[:text.index("; BDOS directory and FCB helpers")]
        self.assertEqual(text.count("call div_hl_bc"), 1)


class MultiSectorCount(unittest.TestCase):
    def setUp(self):
        text = source("src/bdos/bdos.zpa")
        self.text = text
        # F20 and F21 share one loop, which gets the record body in HL.
        self.loop = text[text.index("multi_run:"):text.index("; f21_body - ")]

    def test_reads_transfer_the_full_count(self):
        # F20 applies F44's count: the loop moves up to ms_left records,
        # advances the DMA and reports H = records moved.
        f20 = self.text[self.text.index("bf_f20:"):self.text.index("; f20_body - ")]
        self.assertRegex(f20, r"ld hl, f20_body\s+jp multi_run")
        self.assertIn("call multi_record_done", self.loop)
        self.assertIn("jr c, .loop", self.loop)
        # CP/M 3: H is the error field, 0 when the call succeeded.
        self.assertRegex(self.loop, r"jr c, \.loop\s+jp bdos_eok")
        done = self.text[self.text.index("multi_record_done:"):
                         self.text.index("; Paging support")]
        self.assertIn("ld hl, (bdos_dma)", done)
        self.assertIn("ld de, 128", done)
        self.assertIn("call set_user_dma", done)
        dma = self.text[self.text.index("set_user_dma:"):
                        self.text.index("; @proc fill_mem")]
        self.assertIn("ld (bdos_dma), hl", dma)
        self.assertIn("ld (scb_dma), hl", dma)
        # The DMA only advances for a true multi-sector call.
        self.assertIn("ms_adv", done)
        self.assertIn(".mrd_no_dma", done)

    def test_read_eof_reports_status_in_l(self):
        # A short final read must report EOF in L (dcnt) as well as A, because
        # callers read L: PIP does "retcodes(diskrd(...))" then "if dcnt <> 0"
        # and treats 1 as end of file.  With L = 0 on a short read PIP kept
        # reading past EOF and built an oversized file, so its [V] verify
        # compared records that were never written.
        stop = self.loop[self.loop.index(".stop:"):]
        # L is always the body's status, H the records moved before it.
        self.assertRegex(stop, r"ld l, a\s+ld a, \(ms_done\)\s+ld h, a\s+jp bdos_ret\b")
        body = self.text[self.text.index("f20_body:"):self.text.index("bf_f21:")]
        self.assertRegex(body, r"\.eof:\s+ld a, 1\s")

    def test_writes_transfer_the_full_count(self):
        # F21 applies the same count as F20, through the same loop.
        f21 = self.text[self.text.index("bf_f21:"):self.text.index("multi_run:")]
        self.assertIn("ld hl, f21_body", f21)
        self.assertIn("; fall through", f21)
        # The range is 1..128 (128 is PIP's full 16K buffer); only 0 and
        # 129+ are rejected, and then the count falls back to one record.
        f44 = self.text[self.text.index("bf_f44:"):
                        self.text.index("; F45: Set BDOS Error Mode")]
        self.assertIn("cp 129", f44)
        bad = f44[f44.index(".f44_bad:"):]
        self.assertIn("ld (scb_multi), a", bad)
        # The on-disk tests expect four records in one call each way.
        tester = source("src/test/disktest.asm")
        self.assertEqual(tester.count("H is the error field: zero on success"), 3)
        self.assertIn(".t23_cmp", tester)

    def test_f44_validates_and_stores(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f44:"):text.index("; F45: Set BDOS Error Mode")]
        self.assertIn("ld (scb_multi), a", body)
        self.assertIn("cp 129", body)            # 1..128; 128 is PIP's 16K buffer
        self.assertIn(".f44_bad", body)

    def test_warm_boot_resets_count(self):
        text = source("src/bios/bios.zpa")
        start = text.index("warm_boot:")
        body = text[start:start + 1200]
        self.assertIn("ld (scb_multi), a", body)

    def test_count_is_seeded_from_the_scb(self):
        seed = self.loop[:self.loop.index(".loop:")]
        self.assertIn("(scb_multi)", seed)
        self.assertIn("ld (ms_left), a", seed)
        self.assertIn("ld (ms_done), a", seed)
        # A corrupt zero count is treated as one, never as 256.
        self.assertRegex(seed, r"jr nz, \.count_ok[^\n]*\s+inc a")


class ChainAndReturnCode(unittest.TestCase):
    def test_schema_has_chain_and_rc_fields(self):
        table = labels()
        if not table:
            self.skipTest("build/bios.lst not present; run build.cmd first")
        self.assertEqual(table["scb_chain"].addr, 0xF607)
        self.assertEqual(table["scb_rc"].addr, 0xF608)

    def test_f47_sets_flag_and_warm_boots(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f47:"):text.index("; F48: Flush Buffers")]
        self.assertIn("ld (scb_chain), a", body)
        self.assertIn("jp fn_wboot", body)

    def test_f47_restores_the_ccp_drive_and_user_unless_told_to_adopt(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f47:"):text.index("; F48: Flush Buffers")]
        self.assertRegex(body, r"inc e\s+jr z, \.adopt")
        restore = body[body.index("jr z, .adopt"):body.index(".adopt:")]
        for line in ("ld a, (scb_ccpdu)", "ld (cur_disk), a", "ld (cur_user), a"):
            self.assertIn(line, restore)
        # Kept current at every prompt and at every warm boot.
        ccp = source("src/ccp/miniccp.zpa")
        self.assertIn("CCP_DU_ADDR    equ 0xF60F", ccp)
        prompt = ccp[ccp.index("print_prompt:"):ccp.index("; parse_cmd")]
        self.assertIn("ld (CCP_DU_ADDR), a", prompt)
        common = source("src/bios/common.zpa")
        start = common[common.index("\nstart_tpa:"):]
        self.assertIn("ld (scb_ccpdu), a", start)
        self.assertIn("assert scb_ccpdu == 0xF60F", common)

    def test_ccp_reads_a_null_terminated_line_not_a_length_byte(self):
        """CP/M 3: the chained line is a string in the DMA buffer, no length byte."""
        text = source("src/ccp/miniccp.zpa")
        body = text[text.index("ld (CCP_CHAIN_ADDR), a"):text.index(".no_chain:")]
        self.assertRegex(body, r"ld hl, DMA\s")             # from 0080h itself
        self.assertNotIn("DMA + 1", body)                   # not past a length byte
        self.assertNotIn("ld a, (DMA)", body)               # and no length byte read
        self.assertIn("jr z, .chain_end", body)             # the NUL ends the line
        self.assertIn("cp 126", body)                       # cmd_buf's limit

    def test_chaintst_sends_a_plain_string(self):
        text = source("src/test/chaintest.asm")
        self.assertIn('chain_cmd:  db "SCREEN", 0', text)
        self.assertIn('chain_arg:  db "DIR SMOKE.TXT", 0', text)

    def test_ccp_consumes_chain_flag(self):
        text = source("src/ccp/miniccp.zpa")
        self.assertIn("CCP_CHAIN_ADDR equ 0xF607", text)
        self.assertIn("ld a, (CCP_CHAIN_ADDR)", text)
        self.assertIn("ld (CCP_CHAIN_ADDR), a", text)


class TruncateFile(unittest.TestCase):
    def test_f99_is_dispatched(self):
        text = source("src/bdos/bdos.zpa")
        table = text[text.index("dispatch_ext:"):text.index("; @proc bdos_ret")]
        self.assertIn("bf_f99", table)

    def test_f99_frees_blocks_and_cuts_rc(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f99:"):text.index("; F120: Get SETDEF order byte")]
        self.assertIn("call clear_alloc_bit", body)     # via f99_free_from
        self.assertIn("call write_dir_entry", body)
        self.assertIn("ld (hl), 0xE5", body)            # drop whole extents
        self.assertIn("call find_fcb_extent", body)     # re-sync the FCB
        self.assertIn(".f99_err", body)

    def test_disktest_covers_f99(self):
        text = source("src/test/disktest.asm")
        body = text[text.index("test29:"):text.index("; --- shared helpers")]
        self.assertIn("ld c, 99", body)                 # F99
        self.assertIn("ld c, 35", body)                 # F35 size check
        self.assertIn("ld c, 46", body)                 # F46 free-space check
        self.assertIn("cp 0xFF", body)                  # extension rejected

    def test_f99_r_is_the_last_record_so_the_length_is_r_plus_one(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f99:"):text.index("; F120: Get SETDEF order byte")]
        head = body[:body.index("; --- pass 1")]
        self.assertIn("ld hl, (fcb_buf + 33)", head)
        self.assertIn("inc hl", head)                   # target = R + 1
        self.assertIn("ld (f99_target), hl", head)
        self.assertIn("record plus one", head)

    def test_disktest_f99_closes_first_and_runs_everywhere(self):
        text = source("src/test/disktest.asm")
        t29 = text[text.index("test29:"):text.index("test30:")]
        t30 = text[text.index("test30:"):text.index("; --- shared helpers")]
        for name, body in (("T29", t29), ("T30", t30)):
            self.assertNotIn("msg_skip_ours", body, name)   # not ours-only
            self.assertIn("ld c, 99", body, name)
        self.assertIn("call t29_f99", t29)
        self.assertIn("ld a, 40", t29)                  # R = size is refused
        self.assertIn("ld a, 19", t29)                  # R = 19 keeps 20
        self.assertIn("F99 wants the file closed", t30)


class LoadOverlay(unittest.TestCase):
    def test_f59_reads_load_address_from_fcb(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f59:"):text.index("; F124: submit-file")]
        self.assertIn("f59_dest", body)
        self.assertIn("call f20_body", body)
        self.assertIn("ld a, 0xFE", body)

    def test_bdostest_loads_a_real_overlay(self):
        tester = source("src/test/bdostest.asm")
        body = tester[tester.index("tst_f59:"):tester.index("tst_f104:")]
        self.assertIn("ld c, 59", body)
        self.assertIn("0x005C + 33", body)
        self.assertIn("0xE000", body)
        # run_bdostest takes its expected lines from these labels.
        self.assertRegex(tester, r'DB "F59 LOADOVL')


class PrintBlock(unittest.TestCase):
    def test_f111_prints_from_a_control_block(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f111:"):text.index("; F99: Truncate File")]
        self.assertIn("f111_addr", body)
        self.assertIn("f111_len", body)
        self.assertIn("bdos_con_out", body)

        tester = source("src/test/bdostest.asm")
        self.assertIn("ld c, 111", tester)
        self.assertIn("F111OK", tester)
        smoke = source("tools/zx84_smoke.py")
        self.assertRegex(tester, r'DB "F111 PRTBLK')
        self.assertIn('111: "F111OK"', smoke)


class DiskTestScreenWidth(unittest.TestCase):
    def test_t18_accepts_every_supported_width(self):
        # conwidth is columns - 1, so 31/50/63 for the 32/51/64 modes and
        # 79 in 24x80.  The suite must not fail just because the screen is
        # not 51 columns.
        text = source("src/test/disktest.asm")
        body = text[text.index("test18:"):text.index("test19:")]
        for value in ("cp 31", "cp 50", "cp 63", "cp 79"):
            self.assertIn(value, body)
        self.assertIn("t18_conwidth", body)
        self.assertIn("msg_t18_cw", text)


if __name__ == "__main__":
    unittest.main()
