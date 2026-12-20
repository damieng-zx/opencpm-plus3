"""The real-world runner treats a step's `frames` as a budget.

`RealWorld.run_until` runs the emulator in chunks and stops once the step's
expectation holds and the screen has settled, instead of always running the
whole budget.  These tests drive it against a fake emulator whose screen
changes at a chosen frame, so no zx84 checkout is needed.
"""

from __future__ import annotations

import importlib
import unittest


class FakeMCP:
    """Counts frames and answers `run`; the screen is a function of frames."""

    def __init__(self, script):
        self.frames = 0
        self.script = script          # list of (from_frame, screen text)
        self.motor_until = 0

    def call(self, name, args):
        if name == "run":
            self.frames += args["frames"]
        return ""

    def screen(self) -> str:
        text = ""
        for start, screen in self.script:
            if self.frames >= start:
                text = screen
        return text


class RunUntil(unittest.TestCase):
    def setUp(self) -> None:
        rw = importlib.import_module("tools.zx84_realworld")
        self.rw = rw

        class Fake(rw.RealWorld):
            def __init__(self, mcp):
                self.mcp = mcp
                self.history = []
                self.fixed_waits = False

            def screen(self, rows=None):
                return self.mcp.screen().split("\n")

            def disc_active(self):
                return self.mcp.frames < self.mcp.motor_until

            def attribute_counts(self):
                return {"0F": 768}

        self.Fake = Fake

    def test_stops_soon_after_the_text_appears(self):
        mcp = FakeMCP([(0, "A>WS"), (300, "A>WS\nO P E N I N G   M E N U")])
        self.Fake(mcp).run_until(5000, ["O P E N I N G   M E N U"])
        self.assertGreaterEqual(mcp.frames, 300)
        self.assertLess(mcp.frames, 300 + 3 * self.rw.POLL_FRAMES)

    def test_text_already_on_screen_runs_the_whole_budget(self):
        mcp = FakeMCP([(0, "MENU")])
        self.Fake(mcp).run_until(2000, ["MENU"], already=True)
        self.assertEqual(mcp.frames, 2000)

    def test_no_expectation_runs_the_whole_budget(self):
        mcp = FakeMCP([(0, "A>")])
        self.Fake(mcp).run_until(900)
        self.assertEqual(mcp.frames, 900)

    def test_fixed_waits_runs_the_whole_budget(self):
        mcp = FakeMCP([(0, "MENU")])
        fake = self.Fake(mcp)
        fake.fixed_waits = True
        fake.run_until(1500, ["MENU"])
        self.assertEqual(mcp.frames, 1500)

    def test_waits_for_a_changing_screen_to_settle(self):
        # The needle appears at 100 but the program keeps printing to 400.
        script = [(0, "")] + [(f, f"READY\nline {f}") for f in range(100, 401, 50)]
        mcp = FakeMCP(script)
        self.Fake(mcp).run_until(5000, ["READY"])
        self.assertGreater(mcp.frames, 400)
        self.assertLess(mcp.frames, 400 + 3 * self.rw.SETTLE_FRAMES)

    def test_waits_for_the_disc_motor(self):
        mcp = FakeMCP([(0, ""), (100, "Extracting OK")])
        mcp.motor_until = 600
        self.Fake(mcp).run_until(5000, ["Extracting OK"])
        self.assertGreaterEqual(mcp.frames, 600)

    def test_prompt_needs_a_bare_prompt_on_the_last_line(self):
        # An old "A>" line is on screen from the start; only the new prompt
        # after the tool's last line ends the step.
        mcp = FakeMCP([(0, "A>PMEXT\nfile 1 OK"),
                       (200, "A>PMEXT\nfile 1 OK\nfile 2 OK"),
                       (500, "A>PMEXT\nfile 1 OK\nfile 2 OK\nA>")])
        fake = self.Fake(mcp)
        self.assertFalse(fake.at_prompt("A>"))
        fake.run_until(5000, ["file 1 OK"], prompt="A>")
        self.assertGreaterEqual(mcp.frames, 500)
        self.assertTrue(fake.at_prompt("A>"))


if __name__ == "__main__":
    unittest.main()
