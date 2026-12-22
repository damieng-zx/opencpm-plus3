"""Regression checks for bugs found reading the BDOS, BIOS and CCP."""
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def body(text: str, start: str, end: str) -> str:
    a = text.index(start)
    return text[a:text.index(end, a + len(start))]


class BuildAlv(unittest.TestCase):
    def setUp(self):
        self.b = body(read("src/bdos/bdos.zpa"), ".dir_scan:", ".dir_next:")

    def test_only_file_entries_own_blocks(self):
        # Labels (20h), date stamps (21h), XFCBs and garbage hold no map.
        self.assertIn("cp 16\n    jr nc, .dir_next", self.b)
        self.assertLess(self.b.index("cp 16"), self.b.index("call walk_map"))

    def test_directory_bound_includes_metadata_and_other_users(self):
        # E5h is reusable. Every other slot counts even if it owns no blocks.
        self.assertIn("cp 0xE5\n    jr z, .dir_next", self.b)
        bound = self.b.index("ld (dir_end), de")
        self.assertLess(self.b.index("inc de"), self.b.index("cp 0xE5"))
        self.assertLess(self.b.index("cp 0xE5"), bound)
        self.assertLess(bound, self.b.index("cp 16"))

    def test_blocks_past_dsm_are_ignored(self):
        self.assertIn("ld de, set_alloc_bit\n    call walk_map", self.b)
        walk = body(read("src/bdos/bdos.zpa"), "walk_map_from:", "; @proc map_count")
        self.assertIn("ld hl, (cached_dsm)", walk)
        self.assertIn("call nc, 0", walk)       # patched with the visitor


class Delete(unittest.TestCase):
    def setUp(self):
        self.b = body(read("src/bdos/bdos.zpa"), "bf_f19:", ".del_ro_err")

    def test_scan_index_survives_ro_check(self):
        ro = self.b[self.b.index("ld de, 9"):]
        self.assertLess(self.b.rindex("push de", 0, self.b.index("ld de, 9")),
                        self.b.index("ld de, 9"))
        self.assertIn("pop de", ro[:ro.index("bit 7, a")])

    def test_every_extent_deleted(self):
        self.assertIn("ld (ix + 12), '?'", self.b)


class ExtentMatch(unittest.TestCase):
    def test_match_fcb_compares_ex(self):
        b = body(read("src/bdos/bdos.zpa"), "match_fcb_user:", ".done:")
        self.assertIn("xor (hl)\n    and 0x1F", b)

    def test_stat_asks_for_every_extent(self):
        self.assertIn("ld (FCB1 + 12), a", read("src/tools/stat.asm"))


class GetDateTime(unittest.TestCase):
    def test_f105_writes_the_dat_at_de(self):
        b = body(read("src/bdos/bdos.zpa"), "bf_f105:", "jp bdos_ret")
        self.assertNotIn("bdos_dma", b)
        self.assertIn("ld bc, 4\n    call copy_to_user", b)



class TruncateReadOnly(unittest.TestCase):
    def test_f99_reads_the_attribute_from_the_directory(self):
        b = body(read("src/bdos/bdos.zpa"), "bf_f99:", "\nbf_f")
        self.assertIn("jp nz, bf_f19.del_ro_err", b)


class ViewportLines(unittest.TestCase):
    def test_line_moves_stay_inside_the_viewport_columns(self):
        text = read("src/bios/screen.zpa")
        for start in ("_insert_line:", "_delete_line:"):
            b = text[text.index(start):]
            self.assertIn("_vp_row_copy", b[:b.index("_blank_and_redraw")])


class SectorNumbers(unittest.TestCase):
    """XBIOS DD_READ_SECTOR, DD_WRITE and DD_CHECK_SECTOR take whole sectors."""

    def test_tools_pass_sector_numbers(self):
        for name in ("diskcopy", "format", "sysgen", "undelete"):
            text = read(f"src/tools/{name}.asm")
            self.assertNotIn("<< PSH", text, name)
        self.assertIn("ld a, (s_idx)\n    ld e, a",
                      read("src/tools/diskcopy.asm"))
        self.assertIn("ld a, (XDPB + XDPB_SECTS)",
                      body(read("src/tools/undelete.asm"),
                           "dir_track_sector:", "ret\n"))


class DiscTestsAreSafe(unittest.TestCase):
    def test_biostest_writes_only_what_it_read(self):
        b = body(read("src/test/biostest.asm"), "t_b14:", "; .verify")
        self.assertLess(b.index("call is_wiped"), b.index("call .write"))

    def test_xtetest_needs_a_signature_to_format(self):
        text = read("src/test/xtetest.asm")
        self.assertIn('fmt_signature: db "FMT!"', text)
        self.assertIn("ld (hl), 0                  ; one run only", text)


class Xbios(unittest.TestCase):
    def setUp(self):
        self.text = read("src/bios/bios.zpa")

    def test_not_ready_stops_the_caller(self):
        b = body(self.text, ".ddp_not_ready:", "ret")
        self.assertIn("or a", b)
        self.assertNotIn("xor a", b)

    def test_dispatcher_restores_disk_drive(self):
        b = body(self.text, "xbios_handler:", ".xb_bad:")
        self.assertIn("call 0", b)
        self.assertIn("ld (.xb_drive + 1), a", b)
        self.assertIn("ld (disk_drive), a", b)


class Ccp(unittest.TestCase):
    def test_wildcard_command_rejected(self):
        b = body(read("src/ccp/miniccp.zpa"), ".do_load_com:", ".com_use_setdef_path")
        self.assertIn("call _fcb_wild\n    jp z, .com_unknown", b)


class ExtentReuse(unittest.TestCase):
    def setUp(self):
        self.text = read("src/bdos/bdos.zpa")

    def test_f21_reuses_an_existing_extent(self):
        b = body(self.text, ".wseq_new_extent:", "; @proc wseq_close_cur")
        self.assertIn("call next_extent", b)
        self.assertLess(b.index("call find_fcb_extent"),
                        b.index("call create_fcb_extent"))

    def test_extents_carry_into_s2(self):
        b = body(self.text, "next_extent:", "; F33: Read Random")
        self.assertIn("inc (ix + 14)", b)
        self.assertIn("ld (ix + 14), a", body(self.text, "rand_to_seq:", ".rand_overflow:"))
        self.assertIn("and 0x3F", body(self.text, "match_fcb_user:", ".done:"))


class RandomIo(unittest.TestCase):
    def setUp(self):
        self.text = read("src/bdos/bdos.zpa")

    def test_f33_checks_rc(self):
        b = body(self.text, "bf_f33:", ".rdrand_read_err:")
        self.assertIn("cp (ix + 15)", b)

    def test_random_write_keeps_cr(self):
        b = body(self.text, ".wseq_no_rc:", ".wseq_no_adv:")
        self.assertIn("and WR_RANDOM", b)
        self.assertIn("ld a, WR_RANDOM", body(self.text, "bf_f34:", "wr_random:"))


class CloseAndNames(unittest.TestCase):
    def setUp(self):
        self.text = read("src/bdos/bdos.zpa")

    def test_close_writes_only_changes(self):
        b = body(self.text, "close_dir_update:", ".cl_changed:")
        self.assertIn(".cl_cmp:", b)
        self.assertNotIn("call write_dir_entry", b)

    def test_make_and_rename_refuse_existing_names(self):
        self.assertIn(".exists:\n    ld hl, 0x08FF",
                      body(self.text, "bf_f22:", ".mk_scan:"))
        self.assertIn("jr z, bf_f22.exists",
                      body(self.text, "bf_f23:", "; Random access helpers"))

    def test_rename_keeps_attributes(self):
        b = body(self.text, ".ren_copy:", "djnz .ren_copy")
        self.assertEqual(b.count("xor (hl)"), 2)

    def test_f35_masks_the_fcb(self):
        self.assertIn("call match_file", body(self.text, "file_size:", "bf_f36:"))
        self.assertIn("xor (hl)\n    and 0x7F",
                      body(self.text, "match_file:", "djnz .loop"))

    def test_delete_checks_before_deleting(self):
        b = body(self.text, "bf_f19:", ".del_ro_err:")
        self.assertIn(".del_counted:", b)
        self.assertIn("ld bc, 1", b)

    def test_f37_clears_read_only(self):
        self.assertIn("ld hl, ro_vec", body(self.text, "bf_f37:", ".f37_clear:"))

    def test_f14_refuses_missing_drive(self):
        b = body(self.text, "bf_f14:", "; F24:")
        self.assertIn("drive_table", b)
        self.assertIn("ld hl, 0x04FF", b)

    def test_open_falls_back_to_user_0_system_files(self):
        b = body(self.text, "bf_f15:", "; F16: Close File")
        self.assertIn("set 7, (ix + 8)", b)
        self.assertIn("set 7, (ix + 9)", b)
        self.assertIn("call fcb_user", body(self.text, "find_fcb_entry:", "; @proc fcb_user"))

    def test_dir_sector_uses_the_high_byte(self):
        b = body(self.text, "read_dir_entry:", ".need_read:")
        self.assertEqual(b.count("srl d"), 2)

    def test_ctl_c_only_on_an_empty_line(self):
        b = body(self.text, ".ctlc:", "jp fn_wboot")
        self.assertIn("ld a, (f10_len)", b)


class CcpParsing(unittest.TestCase):
    def setUp(self):
        self.text = read("src/ccp/miniccp.zpa")

    def test_type_rest_is_skipped(self):
        # '*' fills the field, then the rest up to a delimiter is stepped over.
        b = body(self.text, ".star_fill:", "; is_delim")
        self.assertIn(".skip:", b)
        self.assertIn("call is_delim", b)

    def test_cpm3_delimiters(self):
        self.assertIn('"=,;<>[]|/"', self.text)
        self.assertIn("call is_delim", body(self.text, ".com_skip_space2:", ".com_parse_arg2:"))

    def test_program_size_checked(self):
        b = body(self.text, ".com_opened:", ".stub_src:")
        self.assertIn("ld c, 35", b)
        self.assertIn("jp RSX_LOAD", b)
        helper = read("src/ccp/rsx.zpa")
        b = body(helper, "rx_start:", "rx_read:")
        self.assertIn("ld bc, (rx_records)", b)
        self.assertIn("sbc hl, bc", b)
        self.assertIn("jp c, rx_big", b)
        self.assertIn("jp z, rx_big", b)  # leave a stack record

    def test_submit_location_kept(self):
        b = body(self.text, "try_sub:", ".opened:")
        self.assertIn("CCP_SUB_ADDR", b)
        self.assertIn("CCP_SUBU_ADDR", b)
        self.assertIn("scb_subdrv == 0xF60B", read("src/bios/common.zpa"))

    def test_invalid_drive_reported(self):
        b = body(self.text, ".do_drive_switch:", ".check_builtins:")
        self.assertIn("jp .com_unknown", b)

    def test_fixtest_on_test_image(self):
        self.assertIn("fixtest.com src", read("build.cmd"))
        self.assertIn("run_fixtest", read("tools/zx84_smoke.py"))


class BiosMemory(unittest.TestCase):
    def test_move_without_xmove_stays_in_the_tpa(self):
        b = body(read("src/bios/bios.zpa"), "bios_move:", "; @proc bios_xmove")
        self.assertIn("ld (xmove_src), a", b)
        self.assertIn("jp interbank_move", b)
        self.assertNotIn("ldir", b)

    def test_interbank_move_keeps_interrupts_off(self):
        b = body(read("src/bios/common.zpa"), "interbank_move:", "; Disk parameter structures")
        self.assertIn("ld a, i", b)
        self.assertIn("di", b)
        self.assertIn("ret po", b)

    def test_selmem_preserves_bc(self):
        b = body(read("src/bios/common.zpa"), "bank_sel_cpm:", "; deliver_fdc_data")
        self.assertIn("push bc", b)
        self.assertIn("pop bc", b)

    def test_motor_timer_armed_before_flag(self):
        b = body(read("src/bios/fdc765.zpa"), "motor_on:", ".already_on:")
        self.assertLess(b.index("ld (motor_countdown), a"),
                        b.index("ld (motor_flag), a"))

    def test_seek_timeout_is_an_error(self):
        # Callers test Z, not carry; A is 0 when the count runs out.
        b = body(read("src/bios/fdc765.zpa"), "fdc_wait_seek:", ".done:")
        self.assertRegex(b, r"jr nz, \.poll\n    inc a[^\n]*\n    ret")


class BiosDetails(unittest.TestCase):
    def test_exm_is_halved_only_for_16bit_blocks(self):
        # DEC does not set Z from the DSM byte loaded after it.
        b = read("src/bios/bios.zpa")
        end = b.index("jr z, .ddb_exm_store")
        self.assertIn("ld a, (dd_xdpb_buf + 6)\n    or a", b[end - 120:end])

    def test_key_token_matches_the_latched_character(self):
        # A second key pressed before the call must not supply the number.
        b = body(read("src/bios/bios.zpa"), ".kget_empty:", ".kget_none:")
        self.assertIn("ld a, (kbd_key_raw)", b)
        self.assertNotIn("kbd_last_raw", b)


if __name__ == "__main__":
    unittest.main()
