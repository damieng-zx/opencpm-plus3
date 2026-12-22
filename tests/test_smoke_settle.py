"""`Smoke.settle` treats a frame count as a budget.

It may stop early only when the BIOS is blocked on the keyboard with the drive
motor off.  These tests drive it against a fake machine, so no zx84 checkout or
build is needed.
"""

from __future__ import annotations

import importlib
import unittest

WAIT = 0x1A21                      # the HALT in kbd_getchar
MOTOR = 0xF6F2
BIOS = "76 CD 3B 1A 3A B3 A6 B7 "


class FakeMCP:
    """Busy until `busy_until`, then halted at `pc`."""

    def __init__(self, busy_until=0, pc=WAIT + 1, halted=True, motor_until=0,
                 mapped=BIOS):
        self.frames = 0
        self.busy_until, self.pc, self.halted = busy_until, pc, halted
        self.motor_until, self.mapped = motor_until, mapped

    def call(self, name, args):
        if name == "run":
            self.frames += args["frames"]
            return ""
        if name == "registers":
            busy = self.frames < self.busy_until
            pc = 0x0F00 if busy else self.pc
            halt = " HALT" if self.halted and not busy else ""
            return f"IX  080E  IY  9046   EI  IM1{halt}\nSP  FC03  PC  {pc:04X}   IR  0046"
        assert name == "read_memory"
        if args.get("bank") == 3:
            assert int(args["address"], 16) == MOTOR
            return f"Bank 3, offset {MOTOR:04X}:\n{MOTOR:04X}  " + (
                "01 " if self.frames < self.motor_until else "00 ")
        if args.get("bank") == 4:
            return f"Bank 4, offset {WAIT:04X}:\n{WAIT:04X}  {BIOS}"
        return f"{WAIT:04X}  {self.mapped}"


class Settle(unittest.TestCase):
    def settle(self, frames, fixed=False, **machine):
        smoke = importlib.import_module("tools.zx84_smoke")
        self.slack = smoke.IDLE_POLL * (smoke.IDLE_POLLS + 1)
        s = smoke.Smoke.__new__(smoke.Smoke)
        s.mcp = FakeMCP(**machine)
        s.key_wait, s.motor_flag, s.fixed_waits = WAIT, MOTOR, fixed
        s.settle(frames)
        return s.mcp.frames

    def test_stops_soon_after_the_key_wait(self):
        ran = self.settle(5000, busy_until=300)
        self.assertGreaterEqual(ran, 300)
        self.assertLessEqual(ran, 300 + self.slack)

    def test_waits_for_the_motor(self):
        self.assertGreaterEqual(self.settle(5000, motor_until=400), 400)

    def test_busy_machine_gets_the_whole_budget_and_no_more(self):
        self.assertEqual(self.settle(555, busy_until=10_000), 555)

    def test_program_polling_the_keyboard_is_not_idle(self):
        self.assertEqual(self.settle(500, halted=False), 500)

    def test_halt_elsewhere_is_not_idle(self):
        self.assertEqual(self.settle(500, pc=0x3000), 500)

    def test_same_address_in_the_tpa_is_not_idle(self):
        self.assertEqual(self.settle(500, mapped="00 " * 8), 500)

    def test_fixed_waits_runs_the_whole_budget(self):
        self.assertEqual(self.settle(500, fixed=True), 500)


if __name__ == "__main__":
    unittest.main()
