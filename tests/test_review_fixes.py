"""One regression test class per review finding.

The issue numbering follows the original review set (the checklist itself
has been retired; it remains in git history).
"""

from __future__ import annotations

import re
import unittest

from .layout import ROOT, labels, source


class Issue01TpaStackTop(unittest.TestCase):
    """Use the first reserved page as the exclusive stack ceiling."""

    def test_ccp_sets_sp_to_tpa_top(self):
        text = source("src/ccp/miniccp.zpa")
        self.assertIn("TPA_TOP equ 0xF600", text)
        text = source("src/ccp/rsx.zpa").split("rx_start:")[1].split("rx_read:")[0]
        self.assertIn("ld a, (RX_PENDING+1)", text)
        self.assertIn("ld l, 0", text)
        self.assertIn("ld sp, hl", text)
        self.assertNotRegex(text, r"ld sp,\s*\(0x0006\)")

    def test_bios_patches_scb_tpa_with_tpa_top(self):
        text = source("src/bios/bios.zpa")
        self.assertRegex(text, r"TPA_TOP\s+equ COMMON_BASE")
        self.assertRegex(text, r"ld hl, TPA_TOP\s*\n\s*ld \(scb_tpa\), hl")
        self.assertIn("TPA_KB equ (TPA_TOP - 0x0100) / 1024", text)

    def test_listing_places_common_at_f600(self):
        table = labels()
        if not table:
            self.skipTest("build/bios.lst not present; run build.cmd first")
        self.assertEqual(table["scb_base"].addr, 0xF600)
        self.assertGreater(table["bdos_stub"].addr, 0xF600)
        # The BDOS entry may sit after the SCB, but never below it.
        self.assertGreaterEqual(table["bdos_stub"].addr, table["scb_base"].addr)


class Issue02IsrVector(unittest.TestCase):
    """The bank-4 BIOS jump table must not overlap the IM 1 vector at 0038h."""

    def test_jump_table_starts_after_vector(self):
        text = source("src/bios/bios.zpa")
        self.assertIn("BIOS4_BASE  equ 0x0040", text)
        self.assertIn("assert $ <= 0x0038", text)
        self.assertIn("block BIOS4_BASE - $, 0", text)

    def test_listing_entries_do_not_cover_0038(self):
        table = labels()
        if not table:
            self.skipTest("build/bios.lst not present; run build.cmd first")
        self.assertEqual(table["bios_base"].addr, 0x0040)
        for name, lbl in table.items():
            if not name.startswith("fn_"):
                continue
            self.assertFalse(
                lbl.addr <= 0x0038 < lbl.addr + 3,
                f"{name} at 0x{lbl.addr:04X} overlaps the IM1 vector at 0038h")

    def test_trampoline_block_covers_fn32(self):
        text = source("src/bios/common.zpa")
        self.assertIn("dup 31", text)
        self.assertIn("31 * 3", text)


class Issue03DeblockCache(unittest.TestCase):
    """The deblock cache key must only be published after a successful read."""

    def test_publish_happens_after_read(self):
        text = source("src/bios/fdc765.zpa")
        body = text[text.index("ensure_sector:"):text.index(".already_buffered:")]
        read = body.index("call fdc_read_sector")
        publish = body.rindex("ld (deblock_drv), a")
        self.assertLess(read, publish)
        # A failed read/seek must invalidate, not advertise, the cache.
        self.assertIn("ld a, 0xFF\n    ld (deblock_drv), a", body)
        self.assertLess(body.index("ld a, 0xFF"), read)

    def test_flush_error_is_propagated(self):
        text = source("src/bios/fdc765.zpa")
        start = text.index("ensure_sector:")
        body = text[start:text.index("call select_sector_buffer", start)]
        self.assertRegex(body, r"call flush_deblock_body[^\n]*\n\s*or a\s*\n\s*ret nz")


class Issue04RandomExtent(unittest.TestCase):
    """F34/F40 must resolve the target extent, not reuse the current map."""

    def test_random_write_looks_up_or_creates_extent(self):
        text = source("src/bdos/bdos.zpa")
        f34 = text[text.index("wr_random:"):text.index("; F35:")]
        f40 = text[text.index("bf_f40:"):text.index("; @proc div_hl_bc")]
        self.assertIn("jp wr_random", f40)
        for body in (f34,):
            self.assertIn("call find_fcb_extent", body)
            self.assertIn("call create_fcb_extent", body)
            self.assertLess(body.index("call find_fcb_extent"),
                            body.index("call bf_f21_core"))

    def test_random_test_covers_second_extent(self):
        text = source("src/test/disktest.asm")
        self.assertIn("; --- Write record 200 with 'C'", text)
        self.assertIn("ld a, 200", text)
        self.assertIn("; Clear DMA and read record 200: expect 'C'", text)


class Issue05SelectDriveErrors(unittest.TestCase):
    """File functions must not continue after a failed drive select."""

    def test_every_select_fcb_drive_checks_carry(self):
        text = source("src/bdos/bdos.zpa")
        calls = list(re.finditer(
            r"call (?:select_fcb_drive|setup_select_fcb\(de\))[^\n]*\n((?:.*\n){0,3})",
            text))
        self.assertGreaterEqual(len(calls), 7)
        for m in calls:
            self.assertRegex(
                m.group(1), r"\b(jp|jr|ret)\s+c\b",
                "select_fcb_drive call is not followed by a carry check")

    def test_old_duplicated_select_blocks_are_gone(self):
        text = source("src/bdos/bdos.zpa")
        for label in ("f16_drv", "del_drv", "f20_drv", "f21_drv",
                      "mk_drv", "ren_drv", "f33_drv", "fsz_drv"):
            self.assertNotIn(label, text)


class Issue06GetDpb(unittest.TestCase):
    """F31/F27 must refresh cached_* for the current drive."""

    def test_f31_and_f27_select_current_drive(self):
        text = source("src/bdos/bdos.zpa")
        bodies = [
            text[text.index("bf_f27:"):text.index("; F28:")],
            text[text.index("bf_f31:"):text.index("; F32:")],
        ]
        for body in bodies:
            self.assertIn("call select_cur_drive", body)
        helper = text[text.index("select_cur_drive:"):
                      text.index("; @proc is_fcb_readonly")]
        self.assertRegex(helper, r"ld a, \(cur_disk\)\s+j[pr] select_drive\b")

    def test_showxdpb_test_covers_a_and_c(self):
        text = source("src/test/disktest.asm")
        self.assertIn("T14 F31 tracks drive", text)
        self.assertIn("ld (dpb_c14), hl", text)


class Issue07WriteProtect(unittest.TestCase):
    """F28 must actually block writes and F45 must select return/abort."""

    def test_write_functions_check_readonly(self):
        # Most go through open_rw, which selects the drive and then checks.
        text = source("src/bdos/bdos.zpa")
        helper = text[text.index("open_rw:"):text.index("; @proc setup_select_fcb")]
        self.assertIn("call is_fcb_readonly", helper)
        for start, end in (
            ("close_dir_update:", "ldir                       ; FCB RC"),
            ("bf_f19:", "; F20:"),
            ("bf_f21:", "; F22:"),
            ("bf_f22:", "; F23:"),
            ("bf_f23:", "; =========================================================================="),
            ("bf_f30:", "; F31:"),
        ):
            body = text[text.index(start):text.index(end, text.index(start))]
            self.assertRegex(body, r"call (?:is_fcb_readonly|open_rw)\b", start)

    def test_ro_error_honours_error_mode(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("ro_error:"):text.index("msg_ro:")]
        self.assertIn("ld a, (error_mode)", body)
        self.assertIn("jp nz, warm_boot", body)

    def test_disktest_has_ro_case(self):
        self.assertIn("T15 R/O protect+F45", source("src/test/disktest.asm"))


class Issue08AlvSize(unittest.TestCase):
    """DSM > 255 must not be handled with 8-bit arithmetic."""

    def test_alv_size_uses_16bit_dsm(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("build_alv:"):text.index("; Internal: Allocation vector")]
        self.assertRegex(body, r"ld hl, \(cached_dsm\)\s+call shr_hl_3")
        # The old "mark every block used" fallback is gone.
        self.assertNotIn("all_used", body)

    def test_16bit_drives_are_supported(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("select_fcb_drive:"):text.index("; @proc fcb_drive")]
        self.assertRegex(body, r"(?:call|j[pr]) select_drive\b")
        # DSM > 255 no longer rejects the drive; the map width is cached.
        self.assertNotIn("scf", body)
        self.assertIn("cached_blk16", text)

    def test_readme_qualifies_pcw(self):
        text = source("README.md")
        self.assertIn("16-bit block", text)


class Issue09BiosMove(unittest.TestCase):
    """BIOS MOVE uses HL=dst, DE=src; HL must survive bios_call_bank4."""

    def test_bios_move_uses_hl_dst_de_src(self):
        # interbank_move reads (DE) and writes (HL), as MOVE specifies.
        text = source("src/bios/common.zpa")
        body = text[text.index("interbank_move:"):text.index("; Disk parameter structures")]
        self.assertIn("ld a, (%src)", body)
        self.assertIn("ld (%dst), a", body)

    def test_bios_call_bank4_preserves_hl(self):
        text = source("src/bios/common.zpa")
        body = text[text.index("bios_call_bank4:"):text.index(".jp_ix:")]
        # Nothing on the way in or out touches HL.
        code = re.sub(r";[^\n]*", "", body)
        self.assertNotRegex(code, r"\bhl\b|\b[hl],")
        self.assertIn("ld ix, (_bc4_target)", body)

    def test_systest_checks_move(self):
        self.assertIn("MOVE OK", source("src/test/systest.asm"))


class Issue10LoaderScan(unittest.TestCase):
    """The loader's 16-entry scan counter must survive LD DE,32."""

    def test_counter_is_in_memory_not_d(self):
        text = source("src/boot/loader.asm")
        body = text[text.index("find_extent:"):text.index("; load_file")]
        self.assertIn("ld (entry_count), a", body)
        self.assertNotIn("dec d", body)
        self.assertIn("entry_count:  db 0", text)


class Issue11SubDma(unittest.TestCase):
    """try_sub must restore DMA and look on the current drive."""

    def test_try_sub_restores_dma(self):
        text = source("src/ccp/miniccp.zpa")
        body = text[text.index("try_sub:"):text.index("echo_sub_line:")]
        # Every exit goes through sub_exit, which restores the DMA (and user).
        self.assertIn("call sub_exit", body)
        self.assertIn("jp sub_exit", body)
        tail = body[body.index("sub_exit:"):]
        self.assertIn("call restore_dma", tail)
        self.assertIn("ld de, 0x0080", text)

    def test_try_sub_uses_current_drive(self):
        text = source("src/ccp/miniccp.zpa")
        body = text[text.index("try_sub:"):text.index(".opened:")]
        self.assertIn("ld c, 25", body)
        self.assertIn("ld (sub_fcb), a", body)


class Issue12TpaClock(unittest.TestCase):
    """The tick ISR must run in TPA mode so the clock does not freeze."""

    def test_start_tpa_installs_real_isr(self):
        text = source("src/bios/common.zpa")
        body = text[text.index("start_tpa:"):text.index("common_end", text.index("start_tpa:"))]
        self.assertIn("ld hl, isr_handler", body)
        self.assertIn("(0x0038)", body)
        self.assertNotIn("0xFB", body)

    def test_systest_checks_clock(self):
        self.assertIn("CLOCK OK", source("src/test/systest.asm"))
        self.assertIn("(0xF63A)", source("src/test/systest.asm"))


class Issue13SubEcho(unittest.TestCase):
    def test_echo_uses_display_bit(self):
        text = source("src/ccp/miniccp.zpa")
        body = text[text.index(".no_pending:"):text.index(".read_console:")]
        self.assertIn("and CON_MODE_DISPLAY", body)
        self.assertNotIn("xor a\n    call nz, echo_sub_line", body)

    def test_a_submit_line_is_echoed_once_after_the_prompt(self):
        """try_sub only loads the line; echoing it there too printed it twice."""
        text = source("src/ccp/miniccp.zpa")
        body = text[text.index("try_sub:\n"):text.index("; echo_sub_line")]
        self.assertNotIn("echo_sub_line", body)
        self.assertNotIn("CON_MODE_DISPLAY", body)


class Issue14ComFcb(unittest.TestCase):
    """The COM loader FCB must live in common memory, not the TPA top."""

    def test_ccp_uses_common_fcb(self):
        text = source("src/ccp/miniccp.zpa")
        self.assertIn("CCP_FCB_ADDR equ 0xFB21", text)
        self.assertIn("ld de, CCP_FCB_ADDR", text)
        self.assertNotIn("0xF600 - 36", text)

    def test_common_reserves_fcb(self):
        text = source("src/bios/common.zpa")
        self.assertIn("ccp_fcb: ds 36", text)
        self.assertIn("ccp_fcb == 0xFB21", text)


class Issue15FdcTimeouts(unittest.TestCase):
    """FDC polling must be bounded; the data loop must not race EXM."""

    @staticmethod
    def exec_loops():
        # The loops run from common memory (bank 3), which is never
        # contended; each ends at its second "timed out" jump.
        text = source("src/bios/common.zpa")
        read = text[text.index("fdc_exec_rd:"):text.index("; @proc fdc_exec_wr")]
        write = text[text.index("fdc_exec_wr:"):]
        write = write[:write.index("timed out")]
        return read, write

    def test_transfer_loops_have_poll_timeouts(self):
        text = source("src/bios/fdc765.zpa")
        body = text[text.index("fdc_transfer:"):text.index("fdc_result:")]
        # EXM can be clear during the command phase. Count two pages of
        # 256 bytes and test RQM before each transfer instead.
        self.assertNotIn("bit 5, a", body)
        self.assertIn("ld de, 0x0200", body)
        for label, loop in zip(("fdc_exec_rd", "fdc_exec_wr"), self.exec_loops()):
            with self.subTest(loop=label):
                fast, wait = loop.split(".wait:")
                self.assertRegex(fast, r"in a, \(c\)\s+jp p, \.wait")
                self.assertNotIn("fdc_poll", fast)
                # Bounded: rounds of 256 samples counted in A.  IN F,(C)
                # samples RQM without touching A, so no sample reads or
                # writes memory; only the outer count does, once a round.
                self.assertRegex(wait, r"ld a, FDC_WAIT_OUTER\s+\.outer:\s+ld \(fdc_poll\), a\s+xor a")
                self.assertRegex(wait, r"in f, \(c\)[^\n]*\s+jp m, \.ready\s+dec a\s+jr nz, \.poll")
                self.assertRegex(wait, r"ld a, \(fdc_poll\)\s+dec a\s+jr nz, \.outer")

    def test_first_byte_wait_outlasts_two_revolutions(self):
        # A sector can be a whole turn away, and one that is missing ends
        # the command at the second index pulse: 2 x 200 ms at 300 rpm.
        # Each sample is IN F,(C) 12 + JP M 10 + DEC A 4 + JR NZ 12 = 38 T.
        m = re.search(r"FDC_WAIT_OUTER equ (\d+)", source("src/bios/common.zpa"))
        outer = int(m.group(1)) or 256
        self.assertGreaterEqual(outer * 256 * 38, 0.400 * 3_546_900)

    def test_exec_loops_are_in_common_memory(self):
        # Fetched from contended bank 4 they overrun on a real +3.
        self.assertNotIn("fdc_exec_rd:", source("src/bios/fdc765.zpa"))
        self.assertNotIn("fdc_exec_wr:", source("src/bios/fdc765.zpa"))
        for loop in self.exec_loops():
            self.assertIn("jp fdc_result", loop)

    def test_data_port_accounts_for_block_io_decrement(self):
        # INI reads BC before decrementing B. OUTI writes BC afterwards.
        read, write = self.exec_loops()
        self.assertRegex(read, r"ld b, high PORT_FDC_DT\s+ini\b")
        self.assertRegex(write, r"ld b, \(high PORT_FDC_DT\) \+ 1\s+outi\b")
        for loop in (read, write):
            self.assertIn("ld b, high PORT_FDC_ST", loop)

    def test_command_and_seek_polls_have_timeouts(self):
        text = source("src/bios/fdc765.zpa")
        self.assertGreaterEqual(text.count("(fdc_poll), a"), 2)
        self.assertIn("fdc_seek_timeout", text)
        self.assertIn("0x2000", text)

    def test_loader_checks_exm(self):
        self.assertIn("bit 5, a", source("src/boot/loader.asm"))


class Issue16MotorSpinup(unittest.TestCase):
    def test_isr_clears_common_motor_flag(self):
        text = source("src/bios/common.zpa")
        body = text[text.index("isr_handler:"):text.index("start_tpa:")]
        self.assertIn("ld (motor_running), a", body)
        self.assertIn("motor_running: db 0", text)

    def test_motor_on_uses_common_flag(self):
        text = source("src/bios/fdc765.zpa")
        self.assertIn("ld a, (motor_running)", text)
        self.assertNotIn("fdc_motor_on", text)


class Issue17AttributeExtent(unittest.TestCase):
    """F20/F33 extent comparisons must mask the FCB attribute bit too."""

    def test_extent_match_masks_both_sides(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index(".cmp_loop:"):text.index(".cmp_next:")]
        # One mask after the XOR covers the entry and the FCB.
        self.assertRegex(body, r"xor \(hl\)[^\n]*\s+and 0x7F")

    def test_f20_and_f33_use_the_shared_extent_lookup(self):
        text = source("src/bdos/bdos.zpa")
        f20 = text[text.index(".next_extent:"):text.index(".eof:")]
        f33 = text[text.index("bf_f33:"):text.index("; @proc find_fcb_extent")]
        lookup = text[text.index("find_fcb_entry:"):text.index("; @proc find_name")]
        self.assertIn("call find_fcb_extent", f20)
        self.assertIn("call find_fcb_extent", f33)
        self.assertIn("call match_fcb", lookup)

    def test_disktest_covers_attr_extents(self):
        self.assertIn("Attribute-bit extent test",
                      source("src/test/disktest.asm"))


class Issue18ScbWrite(unittest.TestCase):
    """Writing one SCB field must not reset cur_disk/cur_user/DMA."""

    def test_only_the_written_field_is_pulled_back(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("scb_write_field:"):text.index("; F50: Direct BIOS Call")]
        # Sync every dynamic field, store the byte, then read them all back:
        # only the field that was written can differ.
        self.assertRegex(body, r"call scb_field\s+ld \(hl\), e\s")
        sync = text[text.index("scb_field:"):text.index("; @proc scb_write_field")]
        for scb, state in (("scb_dma", "bdos_dma"), ("scb_curdsk", "cur_disk"),
                           ("scb_user", "cur_user"), ("scb_errmode", "error_mode")):
            self.assertRegex(sync, rf"ld (hl|a), \({state}\)\s+ld \({scb}\), \1")
            self.assertRegex(body, rf"ld (hl|a), \({scb}\)\s+ld \({state}\), \1")

    def test_disktest_covers_scb_isolation(self):
        self.assertIn("T16 SCB write isolation", source("src/test/disktest.asm"))


class Issue19F30User(unittest.TestCase):
    def test_f30_checks_directory_user(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f30:"):text.index("; F31:")]
        self.assertIn("ld a, (cur_user)", body)
        self.assertIn("cp (hl)", body)

    def test_disktest_covers_user_area(self):
        self.assertIn("T17 F30 user area", source("src/test/disktest.asm"))


class Issue20BshZero(unittest.TestCase):
    """BSH=0 must not shift 256 times, and no IXH/IXL opcodes."""

    def test_every_bsh_shift_is_zero_safe(self):
        text = source("src/bdos/bdos.zpa")
        # Every shift goes through shr_bsh or shl_bsh, which enter their loop
        # at the DJNZ with B = BSH + 1.
        code = re.sub(r";[^\n]*", "", text)
        self.assertEqual(len(re.findall(r"\bcached_bsh\b", code)), 3)   # equ + two
        for start, end in (("shr_bsh:", "; @proc shl_bsh"),
                           ("shl_bsh:", "; @proc put_fcb_block")):
            helper = text[text.index(start):text.index(end)]
            self.assertIn("cached_bsh", helper)
            self.assertRegex(helper, r"inc b\s+jr \.test\s")
            self.assertRegex(helper, r"\.test:\s+djnz \.shift")

    def test_no_undocumented_ixh_ixl(self):
        text = source("src/bdos/bdos.zpa")
        self.assertNotIn("ixh", text.lower())
        self.assertNotIn("ixl", text.lower())


class VerificationDirCacheKey(unittest.TestCase):
    """The directory sector number must survive the BIOS call.

    Regression found by DISKTEST T4: the sector was read from BC after
    set_dma/disk_read had already replaced BC with the dirbuf address, so
    write_dir_entry wrote the directory to track 7 and file creation was
    silently lost.
    """

    def test_sector_is_saved_before_bios_calls(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("dir_entry_ptr:"):text.index("write_dir_entry:")]
        self.assertRegex(
            body, r"\.need_read:\s*\n\s*ld a, b\s*\n\s*push af")
        self.assertRegex(
            body,
            r"call disk_read\s+or a\s+pop bc[^\n]*\n\s*jr nz, \.read_error")
        self.assertRegex(body, r"ld a, b\s+ld \(last_dir_sec\), a")
        self.assertIn("ld a, (disk_drive)\n    ld (last_dir_drv), a", body)
        # The BIOS DMA is pointed at dirbuf without touching the program's.
        self.assertNotIn("(bdos_dma)", body)

    def test_error_path_pops_the_saved_sector(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("dir_entry_ptr:"):text.index("write_dir_entry:")]
        # The sector is popped before the branch, the entry number after it.
        self.assertLess(body.index("pop bc"), body.index("jr nz, .read_error"))
        self.assertRegex(body[body.index(".read_error:"):], r"pop af[^\n]*\s+scf\s+ret")


class VerificationExtentFlush(unittest.TestCase):
    """F21 must persist RC/allocation after every write.

    Regression found by DISKTEST T11: writing records in EX=0 and then a
    record in EX=1 left EX=0's directory entry at RC=0/allocation=0,
    because only the final extent was flushed by close.
    """

    def test_write_flushes_current_extent(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index(".wseq_no_rc:"):text.index(".wseq_alloc:")]
        # The directory commit must succeed before either the caller's
        # FCB or the multi-record completion count advances.
        commit = body.index("call close_dir_update")
        failure = body.index("jr nz, .wseq_error", commit)
        self.assertLess(failure, body.index("call multi_record_done"))
        self.assertLess(failure, body.index("call writeback_fcb()"))
        # A later data-sector error is reported after publishing the
        # committed prefix, including its last record in the count.
        publish = body[body.index("call writeback_fcb()"):]
        self.assertLess(publish.index("ld a, (ms_result)"), publish.index("ret z"))
        self.assertLess(publish.index("call multi_record_done"), publish.index("jr .wseq_error"))

    def test_f34_still_uses_the_random_write_path(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f34:"):text.index("; F35:")]
        self.assertIn("call bf_f21_core", body)


class VerificationStackTestMath(unittest.TestCase):
    """SYSTEST's BIOS entry calculation must use 3 bytes per entry."""

    def test_compute_bios_entry_is_three_times_fn(self):
        text = source("src/test/systest.asm")
        body = text[text.index("compute_bios_entry:"):text.index("call_bios_ent:")]
        self.assertRegex(
            body,
            r"ld e, l[^\n]*\n\s*ld d, h[^\n]*\n\s*add hl, hl[^\n]*\n\s*add hl, de")

    def test_move_selects_tpa_banks_with_xmove(self):
        text = source("src/test/systest.asm")
        self.assertIn("ld a, 29", text)
        # CP/M 3's numbering (0 = system, 1 = TPA) on every system.
        self.assertIn("ld bc, 0x0101                 ; B = dest bank 1 (TPA)", text)
        self.assertNotIn("ours: bank 0 is the TPA", text)


class BankNumbering(unittest.TestCase):
    """CP/M 3 numbers the banks 0 = system, 1 = TPA; the core counts the
    other way (bank_sel: 0 = TPA), so the program entry points convert."""

    def test_selmem_entry_converts(self):
        bios = source("src/bios/bios.zpa")
        common = source("src/bios/common.zpa")
        self.assertIn("jp bank_sel_cpm", bios)
        self.assertIn("jp bank_sel_cpm", common)
        body = common[common.index("bank_sel_cpm:"):common.index("; Character device table")]
        # bank 0 -> the system bank (bank_sel non-zero), else the TPA (0).
        body = re.sub(r";[^\n]*", "", body)
        self.assertRegex(body, r"sub 1\s+sbc a, a\s+call bank_sel\b")

    def test_xmove_and_setbnk_convert(self):
        text = source("src/bios/bios.zpa")
        cpm = text[text.index("cpm_bank:"):text.index("set_bnk:")]
        cpm = re.sub(r";[^\n]*", "", cpm)
        self.assertRegex(cpm, r"or a\s+ld a, 1\s+ret z\s+xor a\s+ret")
        setb = text[text.index("set_bnk:"):text.index("; Block Move")]
        self.assertIn("call cpm_bank", setb)
        xm = text[text.index("bios_xmove:"):text.index("; Time")]
        self.assertEqual(xm.count("call cpm_bank"), 2)

    def test_internal_callers_keep_the_core_numbering(self):
        common = source("src/bios/common.zpa")
        ibm = common[common.index("interbank_move:"):
                     common.index("; Disk parameter structures")]
        self.assertRegex(ibm, r"jr nz, \.loop\s+call page_sys")
        core = common[common.index("bank_sel:\n"):common.index("write_1ffd:\n")]
        self.assertIn("jr z, page_tpa", core)          # 0 = TPA
        self.assertIn("or BANK1_1FFD", core)           # else fall into page_sys

    def test_biostest_moves_from_the_system_bank(self):
        text = source("src/test/biostest.asm")
        self.assertIn("ld bc, 0x0100              ; B = destination 1 (TPA)", text)
        self.assertNotIn("(ours)", text[text.index("t_b29:"):text.index("t_b25:")])


class VerificationF46FreeSpace(unittest.TestCase):
    """F46 is implemented: free records at the DMA address, and the count
    must move by one block when a file is written and deleted."""

    def test_disktest_checks_free_space(self):
        text = source("src/test/disktest.asm")
        body = text[text.index("test10:"):text.index("test11:")]
        self.assertIn("ld c, 46", body)      # F46
        self.assertIn("t10_before", body)    # baseline saved
        self.assertIn("sbc hl, de", body)    # compare before/after
        self.assertIn("T10 F46 free space", text)

    def test_bdos_writes_three_bytes_at_dma(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f46:"):text.index("; F47: Chain to Program")]
        self.assertIn("cached_alv", body)
        self.assertRegex(body, r"ld de, \(bdos_dma\)\s+ld bc, 3\s+call copy_to_user")
        self.assertIn("f46_err", body)


class P2WriteReturnCodes(unittest.TestCase):
    """F21/F34/F40 distinguish directory-full from disk-full."""

    def test_f21_disk_full_returns_2(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index(".wseq_alloc:"):text.index(".wseq_new_extent:")]
        self.assertRegex(body, r"j[pr] c, \.wseq_diskfull")
        disk = body[body.index(".wseq_diskfull:"):body.index(".wseq_stop:")]
        self.assertIn("ld a, 2", disk)

    def test_f21_directory_full_returns_1(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index(".wseq_full:"):text.index(".wseq_diskfull:")]
        self.assertIn("ld a, 1", body)

    def test_f34_f40_directory_full_returns_5(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("wr_random:"):text.index("; F35:")]
        full = body[body.index("call create_fcb_extent"):body.index(".wrrand_write:")]
        self.assertIn("ld a, 5", full)
        self.assertIn("jp wr_random", text[text.index("bf_f40:"):text.index("; @proc div_hl_bc")])

    def test_write_error_uses_shared_fail_stub(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index(".wseq_error:"):text.index(".wseq_new_extent:")]
        self.assertIn("jp io_error", body)
        self.assertIn("ld a, 0xFF", text[text.rindex("\nio_error:"):])


class P2F36Returns(unittest.TestCase):
    """F36 must leave a defined success result in A/HL."""

    def test_f36_returns_eok(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f36:"):text.index("; F40:")]
        self.assertIn("ld (fcb_buf + 33), hl", body)
        self.assertIn("ld (ix + 35), 0", body)
        self.assertIn("jp bdos_eok", body)
        self.assertNotIn("jp bdos_ret", body)


class P2F49Bounds(unittest.TestCase):
    """F49 must not read or write past the 100-byte SCB."""

    def test_offsets_are_bounded(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f49:"):text.index("scb_read_field:")]
        # Offsets 0-99 are valid (99 = the last byte), 100+ are not.
        self.assertIn("cp 100", body)
        self.assertRegex(body, r"cp 100\s+jp nc, bdos_efail")

    def test_f50_intercepts_selmem(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f50:"):text.index("; F104: Set Date and Time")]
        self.assertRegex(body, r"cp 27\s+jr z, \.f50_bad")
        self.assertIn("jp bdos_eok", body[body.index(".f50_bad:"):])
        tester = source("src/test/disktest.asm")
        self.assertIn("ld a, 27", tester)

    def test_offset_99_is_one_byte_wide(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f49:"):text.index("scb_read_field:")]
        get = body[body.index(".scb_get:"):body.index(".scb_setword:")]
        self.assertIn("cp 99", get)             # the get masks H at offset 99
        self.assertIn("ld h, 0", get)
        word = body[body.index(".scb_setword:"):]
        self.assertIn("cp 100", word)           # no high-byte write at 99
        self.assertIn(".scb_no_high:", word)

    def test_disktest_reads_scb_offsets_62_and_63(self):
        tester = source("src/test/disktest.asm")
        self.assertIn("ld (hl), 0x63", tester)
        self.assertIn("ld de, (0x0006)", tester)
        self.assertIn("ld (hl), 0x62", tester)

    def test_f48_and_unknown_f49_use_eok(self):
        text = source("src/bdos/bdos.zpa")
        f48 = text[text.index("bf_f48:"):text.index("; F49:")]
        self.assertIn("jp bdos_eok", f48)
        f49 = text[text.index("bf_f49:"):text.index(".scb_get:")]
        self.assertIn("jp nz, bdos_eok", f49)


class P2FdcSt1Mask(unittest.TestCase):
    """ST1 error mask must include ND (0x08) and exclude reserved bit 2."""

    def test_st1_mask(self):
        text = source("src/bios/fdc765.zpa")
        self.assertGreaterEqual(text.count("and 0x3B"), 2)
        self.assertNotIn("and 0x37", text)


class P2TabExpansion(unittest.TestCase):
    """Console TAB must pad to the next 8-column stop."""

    def test_screen_driver_expands_tab(self):
        text = source("src/bios/screen.zpa")
        self.assertIn("cp 0x09", text)
        self.assertIn("jp z, _do_tab", text)
        body = text[text.index("_do_tab:"):text.index("_do_lf:")]
        self.assertIn("call scr_putchar", body)
        self.assertIn("and 0x07", body)
        self.assertIn("jr nz, _do_tab", body)

    def test_systest_tab(self):
        text = source("src/test/systest.asm")
        self.assertIn("ld e, 9", text)
        self.assertIn("ld e, 'B'", text)


class P2F6Pagination(unittest.TestCase):
    """F6 direct console output must bypass BDOS paging."""

    def test_f6_output_uses_raw_conout(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f06:"):text.index("; F7:")]
        self.assertIn("call con_out", body)
        self.assertNotIn("call bdos_con_out", body)


class P2BdosDispatchTable(unittest.TestCase):
    """BDOS function dispatch uses compact tables, not a linear chain."""

    def test_tables_cover_low_and_extended_ranges(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bdos_entry:"):text.index("; @proc bdos_ret")]
        self.assertIn("dispatch_low:", body)
        self.assertIn("dispatch_ext:", body)
        self.assertIn("cp 51", body)
        self.assertIn("cp 99", body)
        self.assertIn("cp 126 - 99", body)
        self.assertIn("jp (hl)", body)
        self.assertIn("dw fn_wboot, bf_f01", body)
        self.assertIn("dw bf_f120, bf_f121, bf_f122, bf_f123", body)


class P2F110Delimiter(unittest.TestCase):
    """F110 sets/gets the F9 output delimiter."""

    def test_f110_handler(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f110:"):text.index("bf_f120:")]
        self.assertIn("ld (out_delim), a", body)
        self.assertIn("ld a, (out_delim)", body)
        self.assertIn("dw bf_f110", text)

    def test_f9_uses_the_delimiter(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f09:"):text.index("bf_f10:")]
        self.assertIn("ld a, (out_delim)", body)
        self.assertNotIn("cp '$'", body)

    def test_systest_delimiter(self):
        text = source("src/test/systest.asm")
        self.assertIn("ld c, 110", text)
        self.assertIn("DELIM PASS", text)
        # Both the success and failure paths must restore '$'.
        self.assertEqual(text.count("ld e, '$'"), 2)

    def test_warm_boot_resets_delimiter(self):
        text = source("src/bios/bios.zpa")
        body = text[text.index("warm_boot:"):text.index("; Console I/O")]
        self.assertIn("ld a, '$'", body)
        self.assertIn("ld (out_delim), a", body)


class P2PageZeroBytes(unittest.TestCase):
    """Page zero 0004 (user/drive) is the CCP's; 0003 is reserved."""

    def test_start_tpa_initializes_page_zero(self):
        text = source("src/bios/common.zpa")
        body = text[text.index("start_tpa:"):]
        # One word: L = 0 for the reserved byte, H = user and drive for 0004.
        self.assertRegex(body, r"ld h, a\s+ld l, 0\s")
        self.assertIn("ld (0x0003), hl", body)
        self.assertNotIn("iobyte", body)

    def test_f7_f8_are_aux_status_not_iobyte(self):
        """CP/M 3: F7/F8 are auxiliary input/output status (FFh/00h)."""
        text = source("src/bdos/bdos.zpa")
        self.assertNotIn("iobyte", text)
        f7 = text[text.index("bf_f07:"):text.index("; F8:")]
        self.assertIn("call aux_in_status", f7)
        f8 = text[text.index("bf_f08:"):text.index("; @proc bf_f09")]
        self.assertIn("call aux_out_status", f8)
        self.assertNotIn("write_user_byte", f8)
        self.assertNotIn("0x0003", f8)

    def test_bdostest_checks_aux_status(self):
        text = source("src/test/bdostest.asm")
        self.assertIn("AUX_IST", text)
        self.assertIn("AUX_OST", text)
        self.assertNotIn("GET_IOB", text)

    def test_bdos_leaves_page_zero_to_the_ccp(self):
        text = source("src/bdos/bdos.zpa")
        self.assertNotIn("sync_page0_du", text)
        self.assertNotIn("0x0004", text)
        f14 = text[text.index("bf_f14:"):text.index("; F24:")]
        self.assertNotIn("write_user_byte", f14)
        f32 = text[text.index("bf_f32:"):text.index("; F37:")]
        self.assertNotIn("write_user_byte", f32)

    def test_ccp_writes_page_zero_at_the_prompt(self):
        text = source("src/ccp/miniccp.zpa")
        body = text[text.index("print_prompt:"):text.index("; parse_cmd")]
        self.assertIn("ld c, 25", body)             # F25 drive
        self.assertIn("call f_user", body)          # F32 user
        self.assertIn("ld (0x0004), a", body)
        self.assertEqual(body.count("add a, a"), 4)  # user << 4

    def test_systest_page_zero(self):
        text = source("src/test/systest.asm")
        self.assertIn("P0 PASS", text)
        self.assertNotIn("ld a, (0x0003)", text)
        self.assertIn("ld a, (0x0004)", text)
        self.assertIn("p0_before", text)


class P2WriteProtectDetection(unittest.TestCase):
    """A write-protected disk must report read-only instead of retrying."""

    def test_fdc_maps_nw_to_readonly(self):
        text = source("src/bios/fdc765.zpa")
        body = text[text.index("fdc_write_sector:"):text.index("fdc_send_byte:")]
        self.assertIn("bit 1, b", body)
        self.assertIn("ld a, 2", body)

    def test_bdos_propagates_readonly(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index(".wseq_error:"):text.index(".wseq_new_extent:")]
        self.assertIn("jp io_error", body)
        self.assertRegex(text[text.rindex("\nio_error:"):], r"cp 2\s+ret z")


class P2DiskChangeInvalidation(unittest.TestCase):
    """F13 must drop directory/deblock caches, not just cached_drive."""

    def test_f13_invalidates_all_caches(self):
        text = source("src/bdos/bdos.zpa")
        body = text[text.index("bf_f13:"):text.index("; F14:")]
        self.assertIn("call flush_deblock", body)
        self.assertIn("ld (cached_drive), a", body)
        self.assertIn("call deblock_invalidate", body)   # and the directory's

    def test_deblock_invalidate_drops_both_sectors_and_dirbuf(self):
        text = source("src/bios/fdc765.zpa")
        body = text[text.index("deblock_invalidate:"):text.index("; flush_deblock —")]
        self.assertIn("ld a, 0xFF\n    ld (deblock_drv), a", body)
        self.assertIn("ld (other_drv), a", body)
        self.assertIn("ld (last_dir_drv), a", body)
        self.assertIn("ld (deblock_dirty), a", body)


class P2XbiosDocs(unittest.TestCase):
    """The XBIOS/TE interface must be documented and linked."""

    def test_xbios_doc_exists_and_is_linked(self):
        from pathlib import Path
        doc = Path(__file__).resolve().parent.parent / "docs" / "cpm-plus-xbios.md"
        self.assertTrue(doc.exists())
        text = doc.read_text(encoding="utf-8")
        for ident in ("0x98", "0xC5", "0xC8", "0xE3", "0xE6"):
            self.assertIn(ident, text)
        self.assertIn("cpm-plus-xbios.md", source("README.md"))
        self.assertIn("cpm-plus-xbios.md", source("docs/API.md"))


if __name__ == "__main__":
    unittest.main()
