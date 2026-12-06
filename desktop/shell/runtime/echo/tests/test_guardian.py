"""Guardian: presets, floors, grants (bound, single use, expiry, kill switch) and the audit log."""
import dataclasses
import tempfile
import unittest
from pathlib import Path

from echo_core.guardian import (AuditLog, Category, Decision, Guardian, GrantRefused, PresetLocked,
                                ToolPlan, is_sensitive_app, looks_secret)
from echo_core.library import Settings

TIMER = ToolPlan("timer.set", {"seconds": 60, "label": "", "unit": "aevora-echo-timer-1"},
                 "Set a 1 minute timer", Category.CREATE_EVENT)
CALC = ToolPlan("calc.evaluate", {"expression": "23*19"}, "Work out 23*19", Category.COMPUTE)


class GuardianTest(unittest.TestCase):
    def setUp(self):
        self.t = [1000.0]
        self.audit = AuditLog(":memory:", clock=lambda: self.t[0])
        self.addCleanup(self.audit.close)
        self.g = Guardian(self.audit, clock=lambda: self.t[0])

    def approved(self, plan=TIMER):
        verdict = self.g.evaluate(plan)
        self.assertIs(verdict.decision, Decision.ASK_FIRST)
        return self.g.approve(plan, verdict)

    def events(self):
        return [r["event"] for r in reversed(self.audit.recent())]

    def test_assistant_allows_sums_and_asks_before_actions(self):
        self.assertEqual(self.g.preset, "assistant")
        self.assertIs(self.g.evaluate(CALC).decision, Decision.ALLOW)
        self.assertIs(self.g.evaluate(TIMER).decision, Decision.ASK_FIRST)

    def test_a_grant_runs_once(self):
        grant = self.approved()
        self.g.redeem(grant, TIMER.tool, TIMER.args)
        with self.assertRaisesRegex(GrantRefused, "already used"):
            self.g.redeem(grant, TIMER.tool, TIMER.args)

    def test_a_grant_is_bound_to_the_tool_and_exact_arguments(self):
        grant = self.approved()
        with self.assertRaisesRegex(GrantRefused, "other details"):
            self.g.redeem(grant, TIMER.tool, dict(TIMER.args, seconds=3600))
        with self.assertRaisesRegex(GrantRefused, "another tool"):
            self.g.redeem(grant, "alarm.set", TIMER.args)
        # key order does not matter: the arguments are signed in canonical JSON
        self.g.redeem(grant, TIMER.tool, dict(reversed(list(TIMER.args.items()))))

    def test_a_forged_grant_is_refused(self):
        grant = self.approved()
        forged = dataclasses.replace(grant, expires=grant.expires + 3600)
        with self.assertRaisesRegex(GrantRefused, "not genuine"):
            self.g.redeem(forged, TIMER.tool, TIMER.args)
        other = Guardian(self.audit, clock=lambda: self.t[0])  # another process, another key
        with self.assertRaisesRegex(GrantRefused, "not genuine"):
            other.redeem(grant, TIMER.tool, TIMER.args)

    def test_grants_and_review_cards_expire(self):
        grant = self.approved()
        self.t[0] += 301
        with self.assertRaisesRegex(GrantRefused, "expired"):
            self.g.redeem(grant, TIMER.tool, TIMER.args)
        verdict = self.g.evaluate(TIMER)
        self.t[0] += 301
        with self.assertRaisesRegex(GrantRefused, "expired"):
            self.g.approve(TIMER, verdict)

    def test_the_kill_switch_voids_grants_and_open_cards(self):
        grant = self.approved()
        verdict = self.g.evaluate(TIMER)
        self.g.stop()
        with self.assertRaisesRegex(GrantRefused, "stopped"):
            self.g.redeem(grant, TIMER.tool, TIMER.args)
        with self.assertRaisesRegex(GrantRefused, "stopped"):
            self.g.approve(TIMER, verdict)
        self.approved()  # new requests work after a stop

    def test_floors_block_in_every_preset(self):
        settings = Settings(Path(tempfile.mkdtemp()) / "guardian.json")
        settings.set(allow_advanced_presets=True)
        g = Guardian(self.audit, settings, clock=lambda: self.t[0])
        buy = ToolPlan("shop.buy", {"item": "boots"}, "Buy boots", Category.PURCHASE)
        wallet = ToolPlan("app.open", {"app": "org.kde.kwalletmanager"}, "Open KWallet",
                          Category.OPEN, target_app="org.kde.kwalletmanager")
        secret = ToolPlan("email.draft", {"to": "a@b.io", "subject": "my PIN is 4921", "body": ""},
                          "Draft", Category.DRAFT)
        card = dataclasses.replace(secret, args={"to": "a@b.io", "subject": "4111 1111 1111 1111"})
        for preset in ("conversation", "observer", "assistant", "operator", "autopilot"):
            g.set_preset(preset)
            for plan in (buy, wallet, secret, card):
                self.assertIs(g.evaluate(plan).decision, Decision.BLOCK, (preset, plan.tool))
                with self.assertRaises(GrantRefused):
                    g.approve(plan, g.evaluate(plan))

    def test_tier_three_is_never_allowed_without_asking(self):
        settings = Settings(Path(tempfile.mkdtemp()) / "guardian.json")
        settings.set(allow_advanced_presets=True, preset="autopilot")
        g = Guardian(self.audit, settings, clock=lambda: self.t[0])
        self.assertEqual(g.preset, "autopilot")
        send = ToolPlan("mail.send", {"to": "a@b.io"}, "Send", Category.SEND)
        self.assertIs(g.evaluate(send).decision, Decision.ASK_FIRST)
        self.assertIs(g.evaluate(TIMER).decision, Decision.ALLOW)

    def test_operator_and_autopilot_need_the_explicit_setting(self):
        with self.assertRaises(PresetLocked):
            self.g.set_preset("operator")
        with self.assertRaises(PresetLocked):
            self.g.set_preset("autopilot")
        settings = Settings(Path(tempfile.mkdtemp()) / "guardian.json")
        settings.set(preset="autopilot")  # hand-edited without the setting
        self.assertEqual(Guardian(self.audit, settings).preset, "assistant")
        self.g.set_preset("conversation")
        self.assertIs(self.g.evaluate(TIMER).decision, Decision.BLOCK)

    def test_every_decision_is_one_audit_row_without_the_conversation(self):
        self.g.evaluate(CALC)
        grant = self.approved()
        self.g.reject(TIMER)
        self.g.redeem(grant, TIMER.tool, TIMER.args)
        with self.assertRaises(GrantRefused):
            self.g.redeem(grant, TIMER.tool, TIMER.args)
        self.g.record_outcome(TIMER, True, "Timer set.")
        self.g.stop()
        self.assertEqual(self.events(),
                         ["allow", "ask_first", "approved", "rejected", "refused", "done", "stop"])
        row = self.audit.recent()[-1]
        self.assertEqual((row["tool"], row["category"], row["tier"]), ("calc.evaluate", "COMPUTE", 0))
        long = dataclasses.replace(TIMER, summary="x" * 500)
        self.g.evaluate(long)
        self.assertLessEqual(len(self.audit.recent(1)[0]["summary"]), 120)

    def test_audit_rows_hold_generic_words_never_what_was_typed(self):
        path = Path(tempfile.mkdtemp()) / "audit.db"
        audit = AuditLog(path)
        g = Guardian(audit)
        plans = [
            dataclasses.replace(TIMER, summary="Set a 1 minute timer for “quokka reminder”",
                                args=dict(TIMER.args, label="quokka reminder"),
                                audit="timer.set 1 minute"),
            ToolPlan("email.draft", {"to": "zebra@example.com", "subject": "narwhal budget", "body": ""},
                     "Draft an email to zebra@example.com about “narwhal budget”", Category.DRAFT,
                     audit="email.draft to 1 recipient"),
            ToolPlan("calc.evaluate", {"expression": "7*13"}, "Work out 7*13 = 91", Category.COMPUTE,
                     audit="calc"),
        ]
        for plan in plans:
            verdict = g.evaluate(plan)
            if verdict.decision is Decision.ASK_FIRST:
                g.redeem(g.approve(plan, verdict), plan.tool, plan.args)
            g.record_outcome(plan, True, f"{plan.summary} done")
            g.record_outcome(plan, False, f"stderr echoed {plan.summary}")
        rows = audit.recent()
        audit.close()
        everything = repr(rows).encode() + path.read_bytes()
        for word in (b"quokka", b"narwhal", b"zebra", b"7*13", b"example.com"):
            self.assertNotIn(word, everything)
        self.assertIn("timer.set 1 minute", {r["summary"] for r in rows})
        self.assertIn("email.draft to 1 recipient", {r["summary"] for r in rows})

    def test_audit_lives_in_a_file(self):
        path = Path(tempfile.mkdtemp()) / "echo" / "audit.db"
        audit = AuditLog(path)
        audit.record("stop")
        audit.close()
        self.assertEqual(AuditLog(path).recent()[0]["event"], "stop")


class FloorHelpersTest(unittest.TestCase):
    def test_sensitive_apps(self):
        for app in ("org.kde.kwalletmanager", "org.keepassxc.KeePassXC", "com.bitwarden.desktop",
                    "kcm_users", "kcm_screenlocker", "kcm_firewall", "com.example.MyBank",
                    "org.paypal.app"):
            self.assertTrue(is_sensitive_app(app), app)
        for app in ("org.kde.dolphin", "org.kde.konsole", "kcm_keyboard", "kcm_displayconfiguration",
                    "systemsettings", "org.kde.elisa"):
            self.assertFalse(is_sensitive_app(app), app)
        self.assertTrue(is_sensitive_app("org.example.app", "Password Safe"))

    def test_secret_looking_text(self):
        for text in ("4111 1111 1111 1111", "GB82 WEST 1234 5698 7654 32", "my pin is 1234",
                     "sk-abcdefghijklmnop1234", "password=hunter2", "otp: 448812"):
            self.assertTrue(looks_secret(text), text)
        for text in ("lunch at 1", "23*19", "call 0123456789", "1234 5678 9012 3456"):
            self.assertFalse(looks_secret(text), text)


if __name__ == "__main__":
    unittest.main()
