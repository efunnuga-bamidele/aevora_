"""Tools: calculator, exact command lists (no shell), grants required, sensitive apps refused;
and the chat intent parser."""
import subprocess
import tempfile
import unittest
import unittest.mock
from datetime import datetime
from fractions import Fraction
from pathlib import Path

from echo_core import intents
from echo_core.guardian import AuditLog, Decision, GrantRefused, Guardian
from echo_core.tools import CalcError, ToolError, Toolbox, calculate, format_number

NOW = datetime(2026, 12, 6, 15, 30)  # a Sunday


class CalculatorTest(unittest.TestCase):
    def test_arithmetic(self):
        cases = {"23*19": "437", "2+2": "4", "1 + 2 * 3": "7", "(1+2)*3": "9", "7/2": "3.5",
                 "2^10": "1024", "2**-1": "0.5", "-3 - -4": "1", "10 ÷ 4": "2.5", "6 x 7": "42",
                 "1,000 * 3": "3000", "50% * 80": "40", "0.1 + 0.2": "0.3", "1/3": "0.333333333333",
                 "-2^2": "-4"}
        for text, want in cases.items():
            self.assertEqual(format_number(calculate(text)), want, text)
        self.assertEqual(calculate("0.1+0.2"), Fraction(3, 10))  # exact, not floating point

    def test_refuses_anything_but_arithmetic(self):
        for text in ("__import__('os').system('true')", "2+a", "", "()", "2+", "(2+3", "2 3",
                     "1/0", "9^9^9", "open('x')", "2**0.5", "lunch"):
            with self.assertRaises(CalcError, msg=text):
                calculate(text)


class ToolboxTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        apps = self.tmp / "applications"
        apps.mkdir()
        for app_id, name in (("org.kde.dolphin", "Dolphin"), ("org.kde.kwalletmanager", "KWallet Manager"),
                             ("kcm_users", "Users")):
            (apps / f"{app_id}.desktop").write_text(
                f"[Desktop Entry]\nType=Application\nName={name}\nExec={app_id}\n")
        self.audit = AuditLog(":memory:")
        self.addCleanup(self.audit.close)
        self.guardian = Guardian(self.audit)
        self.ran = []

        def run(argv):
            self.assertIsInstance(argv, list)
            self.ran.append(argv)
            return subprocess.CompletedProcess(argv, 0, "[]", "")

        self.box = Toolbox(self.guardian, run=run, now=lambda: NOW, dirs=[apps],
                           drafts_dir=self.tmp / "drafts", which=lambda c: f"/usr/bin/{c}",
                           token=lambda: "abcd1234")

    def approve_and_run(self, plan):
        verdict = self.guardian.evaluate(plan)
        self.assertIs(verdict.decision, Decision.ASK_FIRST)
        return self.box.execute(plan, self.guardian.approve(plan, verdict))

    def test_timer_command_is_an_exact_argument_list(self):
        plan = self.box.plan_timer(60)
        self.assertEqual(plan.summary, "Set a 1 minute timer")
        self.assertEqual(self.box.commands(plan), [[
            "systemd-run", "--user", "--expand-environment=no", "--unit=aevora-echo-timer-abcd1234",
            "--description=ECHO timer: 1 minute", "--on-active=60s",
            "--timer-property=AccuracySec=1s", "--",
            "notify-send", "--app-name=ECHO", "--icon=org.aevora.echo", "--urgency=critical",
            "--hint=string:sound-name:alarm-clock-elapsed", "--", "Timer", "1 minute is up."]])
        self.assertEqual(self.ran, [])  # nothing runs at planning time
        self.assertEqual(self.approve_and_run(plan).text, "Timer set for 1 minute.")
        self.assertEqual(self.ran, self.box.commands(plan))

    def test_alarm_list_and_cancel_commands(self):
        plan = self.box.plan_alarm(datetime(2026, 12, 7, 7, 0), "call mum")
        argv = self.box.commands(plan)[0]
        self.assertIn("--on-calendar=2026-12-07 07:00:00", argv)
        self.assertEqual(argv[-2:], ["Reminder", "call mum"])
        self.assertEqual(self.box.commands(self.box.plan_timer_list()),
                         [["systemctl", "--user", "list-timers", "--all", "--output=json",
                           "aevora-echo-timer-*.timer", "aevora-echo-alarm-*.timer"]])
        cancel = self.box.commands(self.box.plan_timer_cancel())
        self.assertEqual(cancel, [["systemctl", "--user", "stop", "aevora-echo-timer-*.timer",
                                   "aevora-echo-alarm-*.timer"]])
        # cancelling timers never touches reminders or the briefing (E19, E20)
        from fnmatch import fnmatch
        for unit in ("aevora-echo-briefing.timer", "aevora-echo-0123456789abcdef.timer"):
            self.assertFalse(any(fnmatch(unit, pat) for pat in cancel[0][3:]), unit)
        with self.assertRaises(ToolError):
            self.box.plan_alarm(datetime(2026, 12, 6, 7, 0))  # already passed

    def test_reminder_text_is_never_read_as_options_or_expanded(self):
        label = "--help ${USER}"
        for plan in (self.box.plan_alarm(datetime(2026, 12, 7, 7, 0), label),
                     self.box.plan_timer(60, "-u low")):
            argv = self.box.commands(plan)[0]
            self.assertIn("--expand-environment=no", argv)
            self.assertLess(argv.index("--expand-environment=no"), argv.index("notify-send"))
            notify = argv[argv.index("notify-send"):]
            self.assertIn("--", notify)
            self.assertEqual(notify[-3], "--")
            self.assertEqual(notify[-1], plan.args["label"])  # verbatim, after the "--"
        self.assertEqual(label, self.box.commands(self.box.plan_alarm(datetime(2026, 12, 7, 7, 0), label))[0][-1])

    def test_nothing_runs_without_a_valid_grant(self):
        plan = self.box.plan_timer(60)
        with self.assertRaises(GrantRefused):
            self.box.execute(plan, None)
        grant = self.guardian.approve(plan, self.guardian.evaluate(plan))
        other = self.box.plan_timer(3600)
        with self.assertRaises(GrantRefused):
            self.box.execute(other, grant)
        self.assertEqual(self.ran, [])

    def test_open_app_by_name_and_sensitive_apps_refused(self):
        plan = self.box.plan_open_app("dolphin")
        self.assertEqual((plan.args, plan.summary), ({"app": "org.kde.dolphin"}, "Open Dolphin"))
        self.assertEqual(self.box.commands(plan), [["gtk-launch", "org.kde.dolphin"]])
        self.approve_and_run(plan)
        for name in ("KWallet Manager", "org.kde.kwalletmanager", "kcm_users"):
            sensitive = self.box.plan_open_app(name)
            self.assertIs(self.guardian.evaluate(sensitive).decision, Decision.BLOCK, name)
            with self.assertRaises(GrantRefused):
                self.guardian.approve(sensitive, self.guardian.evaluate(sensitive))
        with self.assertRaises(ToolError):
            self.box.plan_open_app("no such thing")
        box = Toolbox(self.guardian, run=self.box.run, dirs=self.box.dirs, which=lambda c: None)
        self.assertEqual(box.commands(plan)[0][:2], ["kioclient", "exec"])

    def test_sensitive_app_refused_at_run_time_even_with_a_grant(self):
        safe = self.box.plan_open_app("dolphin")
        grant = self.guardian.approve(safe, self.guardian.evaluate(safe))
        import dataclasses
        sneaky = dataclasses.replace(safe, target_app="org.kde.kwalletmanager")
        result = self.box.execute(sneaky, grant)
        self.assertFalse(result.ok)
        self.assertEqual(self.ran, [])

    def test_audit_descriptions_hold_none_of_the_typed_text(self):
        plans = [self.box.plan_timer(900, "quokka reminder"),
                 self.box.plan_alarm(datetime(2026, 12, 7, 7, 0), "quokka call"),
                 self.box.plan_email("zebra@example.com", "narwhal budget", "body words"),
                 self.box.plan_calendar("Quokka lunch", datetime(2026, 12, 7, 13, 0)),
                 self.box.plan_map("quokka island"), self.box.plan_calc("7*13"),
                 self.box.plan_open_app("dolphin")]
        self.assertEqual([p.audit for p in plans],
                         ["timer.set 15 minutes", "alarm.set", "email.draft to 1 recipient",
                          "calendar.draft 1 event", "map.search", "calc",
                          "app.open org.kde.dolphin"])

    def test_calendar_drafts_live_privately_in_the_runtime_dir_and_stale_ones_go(self):
        import os
        runtime = self.tmp / "run"
        runtime.mkdir()
        with unittest.mock.patch.dict(os.environ, {"XDG_RUNTIME_DIR": str(runtime)}):
            stale = runtime / "aevora-echo" / "drafts" / "echo-old.ics"
            stale.parent.mkdir(parents=True)
            stale.write_text("x")
            fresh = stale.with_name("echo-new.ics")
            fresh.write_text("x")
            other = stale.with_name("keep.txt")
            other.write_text("x")
            os.utime(stale, (1, 1))
            os.utime(other, (1, 1))
            box = Toolbox(self.guardian, run=self.box.run, dirs=[], token=lambda: "abcd1234")
            self.assertFalse(stale.exists())
            self.assertTrue(fresh.exists() and other.exists())  # only old echo-*.ics go
            plan = box.plan_calendar("Lunch", datetime(2026, 12, 7, 13, 0))
            verdict = self.guardian.evaluate(plan)
            box.execute(plan, self.guardian.approve(plan, verdict))
        ics = Path(self.ran[-1][1])
        self.assertEqual(ics.parent, runtime / "aevora-echo" / "drafts")
        self.assertEqual(ics.stat().st_mode & 0o777, 0o600)
        self.assertEqual(ics.parent.stat().st_mode & 0o777, 0o700)

    def test_email_map_and_calendar_hand_offs(self):
        mail = self.box.plan_email("bob@example.com", "lunch & a chat")
        self.assertEqual(self.box.commands(mail),
                         [["xdg-open", "mailto:bob@example.com?subject=lunch%20%26%20a%20chat"]])
        osm = self.box.plan_map("Lagos, Nigeria")
        self.assertEqual(self.box.commands(osm), [[
            "xdg-open", "https://www.openstreetmap.org/search?query=Lagos%2C%20Nigeria"]])
        event = self.box.plan_calendar("Lunch; Ade", datetime(2026, 12, 7, 13, 0))
        self.approve_and_run(event)
        ics = Path(self.ran[-1][1])
        self.assertEqual(self.ran[-1][0], "xdg-open")
        text = ics.read_text()
        self.assertIn("DTSTART:20261207T130000", text)
        self.assertIn("DTEND:20261207T140000", text)
        self.assertIn("SUMMARY:Lunch\\; Ade", text)
        with self.assertRaises(ToolError):
            self.box.plan_email("not-an-address")

    def test_calculator_runs_without_a_card(self):
        plan = self.box.plan_calc("23*19")
        verdict = self.guardian.evaluate(plan)
        self.assertIs(verdict.decision, Decision.ALLOW)
        result = self.box.execute(plan, self.guardian.allow(plan, verdict))
        self.assertEqual(result.text, "23*19 = 437")
        with self.assertRaises(CalcError):
            self.box.plan_calc("2+a")


class IntentTest(unittest.TestCase):
    def test_tool_phrases(self):
        cases = {
            "set a timer for 1 minute": ("timer", {"seconds": 60}),
            "Set a timer for 1 hour and 30 minutes": ("timer", {"seconds": 5400}),
            "/timer 10 min": ("timer", {"seconds": 600}),
            "remind me at 7am": ("reminder", {"when": datetime(2026, 12, 7, 7, 0), "label": ""}),
            "remind me to call mum at 6:15 pm": (
                "reminder", {"when": datetime(2026, 12, 6, 18, 15), "label": "call mum"}),
            "set an alarm for 7:30 tomorrow": (
                "alarm", {"when": datetime(2026, 12, 7, 7, 30), "label": ""}),
            "what is 23*19": ("calc", {"expression": "23*19"}),
            "What is 2+2?": ("calc", {"expression": "2+2"}),
            "12 / 4": ("calc", {"expression": "12 / 4"}),
            "open Dolphin": ("open_app", {"name": "Dolphin"}),
            "email bob@example.com about lunch": (
                "email", {"to": "bob@example.com", "subject": "lunch"}),
            "show Lagos on a map": ("map", {"query": "Lagos"}),
            "add lunch with Ade to my calendar tomorrow at 1pm": (
                "calendar", {"title": "lunch with Ade", "start": datetime(2026, 12, 7, 13, 0)}),
            "cancel my timers": ("timer_cancel", {}),
            "list my timers": ("timer_list", {}),
        }
        for text, (tool, params) in cases.items():
            intent = intents.parse(text, NOW)
            self.assertIsNotNone(intent, text)
            self.assertEqual((intent.tool, intent.params), (tool, params), text)

    def test_ordinary_questions_go_to_the_model(self):
        for text in ("what is the capital of Nigeria?", "why does the burner trip?",
                     "how do I set a timer in KDE?", "what is 2", "open the pod bay doors for me now",
                     "tell me about email etiquette", "set a timer"):
            self.assertIsNone(intents.parse(text, NOW), text)


if __name__ == "__main__":
    unittest.main()
