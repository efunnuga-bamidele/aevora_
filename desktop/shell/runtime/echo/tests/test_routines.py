"""Persistent reminders and routines (E19): grant first, no text in unit files, Persistent=true,
cancel removes the units, firing opens the sealed text (generic while the wallet is locked).
Runs against a temp XDG_CONFIG_HOME and fake systemctl/notify-send on PATH."""
import os
import tempfile
import unittest
import unittest.mock
from datetime import datetime
from pathlib import Path

from echo_core import intents, routines
from echo_core.guardian import AuditLog, GrantRefused, Guardian
from echo_core.keys import Keys, LockedKeyProvider, StaticKeyProvider
from echo_core.tools import Toolbox

NOW = datetime(2026, 12, 6, 15, 30)
KEY = bytes(range(32))
SECRET = "collect the quokka parcel"
FAKE = '#!/bin/sh\nprintf "%s\\n" "$(basename "$0") $*" >> "$FAKE_LOG"\n'


class RoutinesTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        bin_dir = self.tmp / "bin"
        bin_dir.mkdir()
        for name in ("systemctl", "systemd-run", "notify-send"):
            (bin_dir / name).write_text(FAKE)
            (bin_dir / name).chmod(0o755)
        self.log = self.tmp / "calls.log"
        env = unittest.mock.patch.dict(os.environ, {
            "XDG_CONFIG_HOME": str(self.tmp / "config"), "XDG_DATA_HOME": str(self.tmp / "data"),
            "PATH": f"{bin_dir}:{os.environ.get('PATH', '')}", "FAKE_LOG": str(self.log)})
        env.start()
        self.addCleanup(env.stop)
        self.units = routines.unit_dir()
        self.assertTrue(str(self.units).startswith(str(self.tmp)))  # never the real ~/.config
        self.audit = AuditLog(":memory:")
        self.addCleanup(self.audit.close)
        self.guardian = Guardian(self.audit)
        self.db = self.tmp / "data" / "aevora" / "echo" / "routines.db"
        self.store = routines.RoutineStore(self.db, Keys(KEY))
        self.addCleanup(self.store.close)
        inner = Toolbox(self.guardian, now=lambda: NOW, dirs=[], drafts_dir=self.tmp / "drafts")
        self.box = routines.Routines(self.guardian, inner, self.store, token=lambda: "0123abcd")

    def calls(self):
        return self.log.read_text().splitlines() if self.log.exists() else []

    def set_reminder(self, text="remind me at 7pm to " + SECRET):
        plan = self.box.plan(intents.parse(text, now=NOW))
        grant = self.guardian.approve(plan, self.guardian.evaluate(plan))
        return plan, self.box.execute(plan, grant)

    def unit_files(self):
        return sorted(self.units.glob("aevora-echo-*")) if self.units.exists() else []

    def test_unit_files_hold_no_reminder_text(self):
        _, result = self.set_reminder()
        self.assertTrue(result.ok, result.text)
        files = self.unit_files()
        self.assertEqual([f.name for f in files], ["aevora-echo-0123abcd.service", "aevora-echo-0123abcd.timer"])
        for f in files:
            self.assertNotIn("quokka", f.read_text())
        self.assertNotIn(b"quokka", self.db.read_bytes())  # sealed in routines.db too
        self.assertIn("--fire 0123abcd", files[0].read_text())
        self.assertIn("systemctl --user enable --now aevora-echo-0123abcd.timer", self.calls())

    def test_timer_is_persistent_for_catch_up(self):
        self.set_reminder()
        timer = (self.units / "aevora-echo-0123abcd.timer").read_text()
        self.assertIn("\nPersistent=true\n", timer)
        self.assertIn("\nOnCalendar=2026-12-06 19:00:00\n", timer)

    def test_routine_repeats_on_weekdays(self):
        plan = self.box.plan(intents.parse("every weekday at 8 remind me to stretch", now=NOW))
        self.assertEqual((plan.tool, plan.args["calendar"]), ("routine.set", "Mon..Fri *-*-* 08:00:00"))
        self.box.execute(plan, self.guardian.approve(plan, self.guardian.evaluate(plan)))
        self.assertTrue((self.units / "aevora-echo-0123abcd.timer").exists())

    def test_no_reminder_without_a_grant(self):
        plan = self.box.plan(intents.parse("remind me at 7pm to " + SECRET, now=NOW))
        with self.assertRaises(GrantRefused):
            self.box.execute(plan, None)
        self.assertEqual(self.unit_files(), [])
        self.assertEqual(self.store.all(), [])

    def test_cancel_removes_units_and_text(self):
        self.set_reminder()
        plan = self.box.plan(intents.parse("cancel reminder quokka", now=NOW))
        result = self.box.execute(plan, self.guardian.approve(plan, self.guardian.evaluate(plan)))
        self.assertTrue(result.ok)
        self.assertEqual(self.unit_files(), [])
        self.assertEqual(self.store.all(), [])

    def test_list(self):
        self.set_reminder()
        plan = self.box.plan(intents.parse("list my reminders", now=NOW))
        result = self.box.execute(plan, self.guardian.allow(plan, self.guardian.evaluate(plan)))
        self.assertIn(SECRET, result.text)

    def test_fire_shows_text_and_one_shot_cleans_up(self):
        self.set_reminder()
        self.assertEqual(routines.fire("0123abcd", StaticKeyProvider(KEY)), 0)
        self.assertTrue(any(c.startswith("notify-send") and c.endswith(SECRET) for c in self.calls()))
        self.assertEqual(self.unit_files(), [])
        self.assertEqual(self.store.all(), [])

    def test_fire_while_locked_is_generic_and_keeps_the_text(self):
        self.set_reminder()
        routines.fire("0123abcd", LockedKeyProvider())
        notes = [c for c in self.calls() if c.startswith("notify-send")]
        self.assertTrue(notes[-1].endswith(routines.LOCKED_TEXT))
        self.assertFalse(any("quokka" in c for c in notes))
        self.assertEqual(self.unit_files(), [])
        self.assertEqual(self.store.all()[0]["text"], SECRET)  # for "list my reminders"

    def test_kind_of_a_missing_store_creates_nothing(self):
        missing = self.tmp / "routines.db"
        self.assertIsNone(routines.kind_of(missing, "0123abcd"))
        self.assertFalse(missing.exists())

    def test_locked_wallet_refuses_to_plan(self):
        box = routines.Routines(self.guardian, self.box.inner, None, paused="locked")
        from echo_core.tools import ToolError
        with self.assertRaises(ToolError):
            box.plan(intents.parse("remind me at 7pm to " + SECRET, now=NOW))


if __name__ == "__main__":
    unittest.main()
