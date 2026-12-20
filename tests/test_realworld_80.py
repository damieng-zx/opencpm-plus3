"""The real-world 24x80 variants and their package image base."""

from __future__ import annotations

import json
import unittest
from unittest.mock import Mock

from .layout import ROOT, source


class ChessPackage(unittest.TestCase):
    """The chess title must be a game that actually plays.

    The suite used to carry Sargon, which never got past its copy-protection
    check on the boot track, so the "chess" coverage was really only a
    known-issue note.  MSCP plays, so guard the things that keep its run
    deterministic and self-contained.
    """

    def setUp(self) -> None:
        manifest = json.loads(
            (ROOT / "tests" / "realworld" / "manifest.json").read_text(
                encoding="utf-8"))
        self.packages = {p["id"]: p for p in manifest["packages"]}

    def test_the_chess_package_is_not_a_known_issue(self):
        chess = [p for p in self.packages.values() if "chess" in p["title"]]
        self.assertTrue(chess, "no chess package in the manifest")
        for pkg in chess:
            self.assertNotIn("known_issue", pkg, pkg["id"])

    def test_mscp_ships_its_opening_book(self):
        pkg = self.packages["mscp"]
        members = [m.rsplit("/", 1)[-1].upper() for m in pkg["members"]]
        # BOOK.BIN is loaded at start-up; without it the engine still runs but
        # the run no longer covers the book search.
        self.assertEqual(sorted(members), ["BOOK.BIN", "MSCP.COM"])
        self.assertEqual(pkg["command"], "MSCP")

    def test_mscp_scripts_both_sides(self):
        """The book reply comes from a random seed, so `force` must come first.

        Without `force` the engine answers `e2e4` with a book move chosen from
        a per-boot random seed, so any `expect` naming that reply is flaky.
        """
        pkg = self.packages["mscp"]
        steps = pkg["steps"]
        self.assertEqual(steps[0]["text"], "force")
        self.assertTrue(any(s.get("text") == "e7e5" for s in steps),
                        "both sides must be scripted")
        self.assertTrue(any(s.get("text") == "quit" for s in steps))
        self.assertIn("A>", steps[-1]["expect"])

    def test_mscp_checks_move_rejection(self):
        """An illegal move must be reported, not silently accepted."""
        pkg = self.packages["mscp"]
        rejected = [s for s in pkg["steps"]
                    if any("no such move" in e for e in s.get("expect", []))]
        self.assertTrue(rejected, "no rejected-move step")


class RealWorld24x80(unittest.TestCase):
    def setUp(self) -> None:
        self.manifest = json.loads(
            (ROOT / "tests" / "realworld" / "manifest.json").read_text(
                encoding="utf-8"))
        self.packages = {p["id"]: p for p in self.manifest["packages"]}

    def test_base_carries_the_split_and_set24x80(self):
        files = self.manifest["base"]["files"]
        self.assertIn("build/CPM3.SYS", files)
        self.assertIn("build/CPM3C.SYS", files)
        self.assertIn("build/SET24X80.COM", files)

    def test_24x80_variants_run_set24x80_and_flip(self):
        for pid in ("wordstar30_80", "turbo3_80", "supercalc2_80",
                    "multiplan_80"):
            pkg = self.packages[pid]
            self.assertEqual(pkg["setup"], ["SET24X80"], pid)
            flips = [s for s in pkg.get("steps", [])
                     if s.get("key") == "shift+sym+enter"]
            self.assertTrue(flips, pid)
            self.assertTrue(any(s.get("expect") for s in flips), pid)

    def test_gallery_pairs_start_on_the_left_and_flip_right(self):
        gallery = source("docs/compatibility.md")
        for pid, pkg in self.packages.items():
            # DU54 enters 24x80 itself. Other programs use SET24X80.
            if pid != "du54" and "SET24X80" not in pkg.get("setup", []):
                continue
            with self.subTest(package=pid):
                steps = pkg["steps"]
                # The start command supplies the default left capture.
                left = max((i for i, step in enumerate(steps)
                            if step.get("screenshot")), default=-1)
                right = steps[left + 1]
                self.assertTrue(right["screenshot_right"])
                self.assertEqual(right["key"], "shift+sym+enter")
                self.assertTrue(right["expect"])
                if left + 2 < len(steps):
                    self.assertEqual(steps[left + 2]["key"], "shift+sym+enter")
                for suffix in ("", "-right"):
                    path = f"images/compat/{pid}{suffix}.png"
                    self.assertIn(path, gallery)
                    self.assertTrue((ROOT / "docs" / path).is_file(), path)

    def test_supercalc_installs_vt52_on_the_105_executable(self):
        pkg = self.packages["supercalc1"]
        self.assertEqual(pkg["command"], "INSTALL")
        self.assertTrue({"INSTALL.COM", "INSTALL.DAT", "INSTALL.OVL",
                         "SCHAZ15.COM", "SC.OVL"}.issubset(pkg["members"]))
        self.assertIn("A:SCHAZ15", [step.get("text") for step in pkg["steps"]])
        launch, = [s for s in pkg["steps"] if s.get("shell") == "SCHAZ15"]
        self.assertIn("VT - 52", launch["expect"])
        cell, = [s for s in pkg["steps"] if s.get("screenshot")]
        self.assertEqual(cell["text"], "123")
        self.assertIn("> B1", cell["expect"])

    def test_runner_supports_setup(self):
        runner = source("tools/zx84_realworld.py")
        self.assertIn('pkg.get("setup", [])', runner)
        self.assertIn('rw.wait_for(setup["expect"]', runner)

    def test_plan80_is_not_called_turbo_pascal(self):
        """PLAN80 is Sorcim PASCAL/M, not Turbo Pascal.

        An earlier note claimed it was a Turbo Pascal overlay-loader error.
        The binaries say otherwise: the loader names SORCIM, OV1 is the
        compiled program and OV2 is the PASCAL/M library.  Guard the docs
        against that mistake coming back.
        """
        text = source("docs/compatibility.md")
        section = text[text.index("## PLAN80 and PASCAL/M"):]
        section = section[:section.index("\n## ", 10)]
        self.assertIn("Sorcim", section)
        self.assertIn("PASCAL/M", section)
        self.assertIn("04/22/80", section)
        self.assertIn("VERSION 2.4", section)
        # The evidence that cleared our BDOS must stay recorded.
        self.assertIn("byte for byte", section)
        self.assertIn("File PLAN80.OVx not found", section)

        # ...and it must not be described as Turbo Pascal anywhere.
        for name in ("docs/compatibility.md", "docs/realworld-suite.md"):
            self.assertNotIn("Turbo Pascal overlay", source(name), name)

        pkg = self.packages["plan80"]
        self.assertTrue(pkg.get("known_issue"))
        self.assertIn("PASCAL/M", pkg["known_issue"])
        self.assertEqual(pkg["expect"], ["PLAN80 Graphic Analysis"])

    def test_manifest_fixtures_may_rename(self):
        """A fixture can be staged under a different on-disk name.

        C/80's compiler looks for its library by hard-coded names, so the
        fixture has to land as HELLO.C rather than C80HELLO.C; declaring
        the mapping beats a `REN` step that leaves the old name behind.
        """
        runner = source("tools/zx84_realworld.py")
        self.assertIn("fixture mapping must have one key", runner)
        self.assertIn('(name, staged_name), = entry.items()', runner)
        self.assertIn("dst = files_dir / staged_name", runner)

        c80 = self.packages["c80"]
        self.assertEqual(c80["fixtures"], [{"C80HELLO.C": "HELLO.C"}])
        # No REN workaround in the setup list.
        self.assertNotIn("REN", json.dumps(c80.get("setup", [])))

    def test_c80_stages_the_source_closure(self):
        """C/80 #includes its library source, so PRINTF.C must be present.

        Without it the compile stops with "Can't find file"; without
        CLIBRARY.ASM the assembler cannot resolve the library.  Both were
        confirmed by running the package with each file omitted.
        """
        c80 = self.packages["c80"]
        for member in ("C.COM", "AS.COM", "CLIBRARY.ASM", "PRINTF.C"):
            self.assertIn(member, c80["members"])
        self.assertEqual(c80["command"], "C HELLO")
        self.assertIn("Hi, sailor. New in town?", json.dumps(c80["steps"]))


    def test_sgr_is_asserted_at_run_time(self):
        """The docs claim SGR now takes effect for SuperCalc2.

        That claim used to be wrong in the other direction (the docs said
        SGR was ignored), so it is checked from both ends: the manifest
        asks for particular attribute values and the runner has the helper
        to verify them.
        """
        runner = source("tools/zx84_realworld.py")
        self.assertIn("def attribute_counts(", runner)
        self.assertIn("def expect_attrs(", runner)
        self.assertIn('step.get("expect_attrs")', runner)
        # 0x5800 is the Spectrum attribute file.
        self.assertIn("self.memory(5, 0x5800, 768)", runner)

        # The 51-column run is where both attribute values are on screen.
        sc2 = self.packages["supercalc2"]
        wanted = [s.get("expect_attrs") for s in sc2.get("steps", [])]
        wanted = [w for w in wanted if w]
        self.assertTrue(wanted, "supercalc2 must assert its SGR attributes")
        self.assertEqual(wanted[0].get("4F"), 64)   # bright column headers
        self.assertEqual(wanted[0].get("79"), 6)    # reversed cell marker

        # The 80-column run checks the marker before flipping to the right.
        sc2_80 = self.packages["supercalc2_80"]
        wanted80 = [s.get("expect_attrs") for s in sc2_80.get("steps", [])]
        wanted80 = [w for w in wanted80 if w]
        self.assertTrue(wanted80, "supercalc2_80 must assert its SGR attributes")
        self.assertEqual(wanted80[0].get("4F"), 64)
        self.assertEqual(wanted80[0].get("79"), 6)

    def test_docs_do_not_claim_sgr_is_ignored(self):
        for name in ("docs/compatibility.md", "docs/realworld-suite.md"):
            text = source(name)
            self.assertNotIn("SGR attribute switching is still ignored", text,
                             name)
            self.assertNotIn("SGR\n  attribute requests are still ignored",
                             text, name)
            self.assertNotIn("SGR, `ESC [ . m`) are still consumed", text, name)



class ScreenReaderModes(unittest.TestCase):
    """`RealWorld.screen()` must handle every width and the 24x80 window.

    The reader used to take the stride from `scr_cols` and read only
    `char_buffer`.  In 24x80 `scr_cols` is still the *physical* width, and
    `char_buffer` mirrors just the visible window, so columns past
    `lg_off + scr_cols` were invisible: SuperCalc2's right-hand columns
    could not be asserted on at all.
    """

    def setUp(self) -> None:
        # Import lazily: zx84_realworld pulls in the MCP client.
        import importlib
        self.rw = importlib.import_module("tools.zx84_realworld")

    def _reader(self):
        """A RealWorld with the emulator stubbed out by a memory dict."""

        rw = self.rw

        class Fake(rw.RealWorld):
            def __init__(self, cells, addr):
                self.cells = cells
                self.addr = addr
                self.cb = addr["char_buffer"]
                self.cb_bank = 6
                self.scr_cols = addr["scr_cols"]
                self.mode80 = addr["mode80"]
                self.lg_off = addr["lg_off"]
                self.lg_auto = addr["lg_auto"]
                self.lg_step = addr["lg_step"]
                self.lg_savecols = addr["lg_savecols"]
                self.stl_on = addr["stl_on"]
                self.vp_height = addr["vp_height"]
                self.vp_width = addr["vp_width"]
                self.lg_buf = addr["LG_BUF"]
                self.history = []

            def memory(self, bank, addr, length):
                cell = self.cells.get((bank, addr))
                if cell is None:
                    return b""
                return bytes(cell[:length])

        addr = dict(char_buffer=0xA000, scr_cols=0x0B7D, mode80=0xA8C1,
                    lg_off=0xA8C2, lg_auto=0xA8C3, lg_step=0xA8C4,
                    lg_savecols=0xA8C5, stl_on=0xA8C0, vp_height=0xA73C,
                    vp_width=0xA73D, LG_BUF=0x5B00)
        return Fake, addr

    @staticmethod
    def _bank(cells, bank, addr, data):
        cells[(bank, addr)] = bytearray(data)

    def test_narrow_modes_read_char_buffer(self):
        for cols in (32, 51, 64):
            Fake, addr = self._reader()
            cells = {}
            self._bank(cells, 4, addr["scr_cols"], [cols])
            self._bank(cells, 6, addr["mode80"], [0])
            self._bank(cells, 6, addr["stl_on"], [0])
            row = bytes(b"A>" + b"." * (cols - 2))
            self._bank(cells, 6, addr["char_buffer"], row * 24)
            r = Fake(cells, addr)
            line = r.screen()[0]
            self.assertTrue(line.startswith("A>"), cols)
            self.assertEqual(len(line), cols, "the full width must be read")

    def test_24x80_reads_the_logical_screen_not_the_window(self):
        Fake, addr = self._reader()
        cells = {}
        self._bank(cells, 4, addr["scr_cols"], [51])        # physical width
        self._bank(cells, 6, addr["mode80"], [1])
        self._bank(cells, 6, addr["lg_off"], [0])
        self._bank(cells, 6, addr["stl_on"], [0])
        # Logical line: 'L' for the left page, 'R' for the right page.
        logical = bytes(b"L" * 51 + b"R" * 29)
        self._bank(cells, 5, addr["LG_BUF"], logical * 24)
        # char_buffer only mirrors the left page.
        self._bank(cells, 6, addr["char_buffer"], b"L" * 51 * 24)
        r = Fake(cells, addr)

        line = r.screen()[0]
        self.assertEqual(len(line), 80)
        self.assertIn("R", line, "columns past the window must be visible")

    def test_window_slices_at_lg_off(self):
        Fake, addr = self._reader()
        cells = {}
        self._bank(cells, 4, addr["scr_cols"], [51])
        self._bank(cells, 6, addr["mode80"], [1])
        self._bank(cells, 6, addr["lg_off"], [29])
        self._bank(cells, 6, addr["stl_on"], [0])
        # Distinct character per column, so the slice is unambiguous even
        # though the 51-column window overlaps both pages.
        logical = bytes(0x41 + (c % 26) for c in range(80))
        self._bank(cells, 5, addr["LG_BUF"], logical * 24)
        self._bank(cells, 6, addr["char_buffer"], b"R" * 51 * 24)
        r = Fake(cells, addr)

        win = r.window()[0]
        self.assertEqual(len(win), 51)
        want = "".join(chr(0x41 + (c % 26)) for c in range(29, 80))
        self.assertEqual(win, want, "window must start at lg_off")

    def test_right_page_checks_the_window_even_without_screenshots(self):
        Fake, addr = self._reader()
        cells = {}
        self._bank(cells, 4, addr["scr_cols"], [51])
        self._bank(cells, 6, addr["mode80"], [1])
        self._bank(cells, 6, addr["lg_off"], [0])
        self._bank(cells, 5, addr["LG_BUF"], b"Left".ljust(70) + b"Score: 0/1"
                   + b" " * (80 * 23))
        r = Fake(cells, addr)
        r.mcp = Mock()
        r.shots = False
        r.fixed_waits = False
        step = {"key": "shift+sym+enter", "expect": ["Score: 0/1"],
                "screenshot_right": True}
        # The full logical buffer contains the score even if the flip failed.
        with self.assertRaisesRegex(self.rw.RunError, "expected the right page"):
            r.step(step)
        self._bank(cells, 6, addr["lg_off"], [29])
        r.mcp.call.assert_any_call("key", {"name": "shift+sym+enter"})
        r.step(dict(step, hold_frames=20))
        r.mcp.call.assert_any_call("key", {"name": "shift+sym+enter", "frames": 20})
        with self.assertRaisesRegex(self.rw.RunError, "missing"):
            r.step(dict(step, expect=["Left"]))

    def test_captures_keep_both_pages_and_reset_between_packages(self):
        from pathlib import Path

        r = self.rw.RealWorld.__new__(self.rw.RealWorld)
        r.mcp = Mock()
        r.mcp.call.return_value = "saved"
        r.shot_dir = Path("cache")
        r.captures = {}
        r.boot = r.command = Mock()
        r.fdc_errors = Mock(return_value=[])
        r.screenshot()
        r.screenshot("-right")
        self.assertNotEqual(r.captures[""], r.captures["-right"])
        self.rw.run_package(r, {"command": "NEXT"}, Path("next.dsk"), shots=True)
        self.assertEqual(list(r.captures), [""])

    def test_status_line_reduces_the_text_rows(self):
        Fake, addr = self._reader()
        cells = {}
        self._bank(cells, 4, addr["scr_cols"], [51])
        self._bank(cells, 6, addr["mode80"], [0])
        self._bank(cells, 6, addr["stl_on"], [1])       # status bar on
        self._bank(cells, 6, addr["char_buffer"], b"X" * 51 * 24)
        r = Fake(cells, addr)

        self.assertEqual(len(r.screen()), 23, "row 23 is the status bar")
        self.assertEqual(len(r.screen(24)), 24)
        self.assertIsNotNone(r.status_line())

    def test_status_line_reads_char_buffer_not_the_logical_screen(self):
        """The bar is drawn into char_buffer, so LG_BUF must be ignored."""
        Fake, addr = self._reader()
        cells = {}
        self._bank(cells, 4, addr["scr_cols"], [51])
        self._bank(cells, 6, addr["mode80"], [1])
        self._bank(cells, 6, addr["stl_on"], [1])
        # Logical screen row 23 says one thing ...
        self._bank(cells, 5, addr["LG_BUF"], b"L" * 80 * 24)
        # ... but the rendered bar (with the '>' page marker) is in char_buffer.
        bar = b" " * 50 + b">"
        self._bank(cells, 6, addr["char_buffer"], b"." * 51 * 23 + bar)
        r = Fake(cells, addr)
        self.assertEqual(r.status_line(), " " * 50 + ">")

    def test_status_line_reports_none_when_off(self):
        Fake, addr = self._reader()
        cells = {}
        self._bank(cells, 4, addr["scr_cols"], [51])
        self._bank(cells, 6, addr["mode80"], [0])
        self._bank(cells, 6, addr["stl_on"], [0])
        self._bank(cells, 6, addr["char_buffer"], b"X" * 51 * 24)
        r = Fake(cells, addr)
        self.assertIsNone(r.status_line())
        self.assertEqual(len(r.screen()), 24)

    def test_bank_offset_masking(self):
        """The MCP takes an offset within a 16K bank, not an absolute address."""
        runner = source("tools/zx84_realworld.py")
        self.assertIn("addr & 0x3FFF", runner)


if __name__ == "__main__":
    unittest.main()
