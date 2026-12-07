"""Phone hand-offs through KDE Connect (E23): argument lists without a shell, device parsing,
vCard lookup, and Guardian grants bound to device, number and text. A fake kdeconnect-cli on PATH
logs each argument on its own line; nothing is ever sent."""
import os
import tempfile
import unittest
import unittest.mock
from pathlib import Path

from echo_core import intents, phone
from echo_core.guardian import AuditLog, Decision, GrantRefused, Guardian
from echo_core.tools import ToolError, Toolbox

DEVICE = "afe59d95_7622_49ba_90f4_41d708f9995b"
# captured shape of `kdeconnect-cli -a --id-name-only` (the "N devices found" line is on stderr)
LISTING = f"{DEVICE} Pixel 7\n0123456789abcdef Old Tablet\n"
FAKE = """#!/bin/sh
for a in "$@"; do printf '%s\\n' "$a"; done >> "$FAKE_LOG"
printf -- '---\\n' >> "$FAKE_LOG"
case "$1" in --list-available) cat "$FAKE_DEVICES" ;; esac
exit 0
"""
CARDS = """BEGIN:VCARD\r
VERSION:3.0\r
FN:Mum\r
TEL;TYPE=HOME:+44 20 7946 0000\r
TEL;TYPE=CELL:+44 7700 900123\r
END:VCARD\r
BEGIN:VCARD\r
VERSION:2.1\r
FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:John Sm=C3=AFth\r
TEL;CELL:07700 900456\r
END:VCARD\r
BEGIN:VCARD\r
VERSION:3.0\r
FN:John\r
  Doe\r
item1.TEL:(0161) 496-0789\r
END:VCARD\r
BEGIN:VCARD\r
VERSION:3.0\r
FN:No Number\r
END:VCARD\r
"""


class PhoneTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        bin_dir = self.tmp / "bin"
        bin_dir.mkdir()
        (bin_dir / "kdeconnect-cli").write_text(FAKE)
        (bin_dir / "kdeconnect-cli").chmod(0o755)
        self.log = self.tmp / "calls.log"
        self.devices = self.tmp / "devices.txt"
        self.devices.write_text(LISTING)
        env = unittest.mock.patch.dict(os.environ, {
            "XDG_DATA_HOME": str(self.tmp / "data"), "FAKE_LOG": str(self.log),
            "FAKE_DEVICES": str(self.devices), "PATH": f"{bin_dir}:{os.environ.get('PATH', '')}"})
        env.start()
        self.addCleanup(env.stop)
        # KDE Connect writes the id without separators in some releases
        contacts = self.tmp / "data" / "kpeoplevcard" / "kdeconnect-afe59d95762249ba90f441d708f9995b"
        contacts.mkdir(parents=True)
        (contacts / "a.vcf").write_text(CARDS, newline="")
        self.audit = AuditLog(":memory:")
        self.addCleanup(self.audit.close)
        self.guardian = Guardian(self.audit)
        self.phone = phone.Phone()
        self.assertTrue(str(self.phone.contacts_root).startswith(str(self.tmp)))
        self.box = Toolbox(self.guardian, dirs=[], drafts_dir=self.tmp / "drafts", phone=self.phone)

    def calls(self):
        """Each kdeconnect-cli call as the exact argument list it received."""
        if not self.log.exists():
            return []
        out, cur = [], []
        for line in self.log.read_text().split("\n")[:-1]:
            if line == "---":
                out.append(cur)
                cur = []
            else:
                cur.append(line)
        return out

    def sends(self):
        return [c for c in self.calls() if c[:1] != ["--list-available"]]

    def approve(self, plan):
        verdict = self.guardian.evaluate(plan)
        self.assertIs(verdict.decision, Decision.ASK_FIRST)
        return self.guardian.approve(plan, verdict)

    # --- argument lists ----------------------------------------------------------------
    def test_sms_is_an_argument_list_and_a_leading_dash_stays_text(self):
        plan = self.box.plan(intents.parse("text 07700 900123 --ring -d other; rm -rf ~"))
        self.assertEqual(self.box.commands(plan), [[
            "kdeconnect-cli", f"--device={DEVICE}", "--destination=07700900123",
            "--send-sms=--ring -d other; rm -rf ~"]])
        result = self.box.execute(plan, self.approve(plan))
        self.assertTrue(result.ok, result.text)
        self.assertEqual(self.sends(), [[f"--device={DEVICE}", "--destination=07700900123",
                                         "--send-sms=--ring -d other; rm -rf ~"]])

    def test_call_shares_a_tel_url(self):
        plan = self.box.plan(intents.parse("call Mum"))
        self.assertEqual(plan.args, {"device": DEVICE, "number": "+447700900123"})
        self.assertIn("Mum (+447700900123)", plan.summary)
        self.assertIn("Pixel 7", plan.summary)
        self.box.execute(plan, self.approve(plan))
        self.assertEqual(self.sends(), [[f"--device={DEVICE}", "--share=tel:+447700900123"]])

    def test_plan_card_shows_name_number_and_exact_text(self):
        plan = self.box.plan(intents.parse("send a message to John Doe saying see you at 8"))
        self.assertEqual(plan.tool, "phone.sms")
        self.assertEqual(plan.args, {"device": DEVICE, "number": "01614960789", "text": "see you at 8"})
        self.assertEqual(plan.summary,
                         "Send a text from Pixel 7 to John Doe (01614960789): “see you at 8”")
        self.assertEqual(plan.category.tier, 3)
        self.assertNotIn("see you", plan.audit)  # audit.db never holds the text

    # --- devices -----------------------------------------------------------------------
    def test_device_parsing(self):
        self.assertEqual(phone.parse_devices(LISTING), [
            phone.Device(DEVICE, "Pixel 7"), phone.Device("0123456789abcdef", "Old Tablet")])
        self.assertEqual(phone.parse_devices(""), [])
        self.assertEqual(self.phone.status(), "Pixel 7, Old Tablet (connected)")
        self.assertEqual(self.calls(), [["--list-available", "--id-name-only"]] * 1)

    def test_no_phone_is_a_plain_message(self):
        self.devices.write_text("")
        with self.assertRaises(ToolError) as caught:
            self.box.plan(intents.parse("text Mum hello"))
        self.assertEqual(str(caught.exception), "No phone is connected through KDE Connect.")
        self.assertEqual(self.phone.status(), "No phone is connected through KDE Connect.")
        self.assertEqual(phone.Phone(run=lambda a: (_ for _ in ()).throw(FileNotFoundError())).devices(), [])

    def test_phone_gone_after_approval_sends_nothing(self):
        plan = self.box.plan(intents.parse("text Mum hello"))
        grant = self.approve(plan)
        self.devices.write_text("")
        result = self.box.execute(plan, grant)
        self.assertFalse(result.ok)
        self.assertEqual(self.sends(), [])

    # --- contacts ----------------------------------------------------------------------
    def test_vcard_lookup(self):
        device = phone.Device(DEVICE, "Pixel 7")
        self.assertEqual(self.phone.lookup(device, "mum"), phone.Contact("Mum", "+447700900123"))
        self.assertEqual(self.phone.lookup(device, "John Smïth").number, "07700900456")
        self.assertEqual(self.phone.lookup(device, "Doe").name, "John Doe")
        with self.assertRaises(phone.PhoneError):
            self.phone.lookup(device, "No Number")
        with self.assertRaises(phone.PhoneError):
            self.phone.lookup(device, "Nobody")

    def test_two_contacts_with_one_name_and_two_numbers_asks_which(self):
        (self.tmp / "data" / "kpeoplevcard" / "kdeconnect-afe59d95762249ba90f441d708f9995b"
         / "b.vcf").write_text("BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Mum\r\n"
                               "TEL;TYPE=CELL:07700 900999\r\nEND:VCARD\r\n", newline="")
        with self.assertRaises(ToolError) as caught:
            self.box.plan(intents.parse("text Mum I'm late"))
        self.assertIn("number ending 123", str(caught.exception))
        self.assertIn("number ending 999", str(caught.exception))
        self.assertEqual(self.sends(), [])

    def test_ambiguous_name_asks_which(self):
        with self.assertRaises(ToolError) as caught:
            self.box.plan(intents.parse("text John I'm late"))
        self.assertIn("“John Doe”", str(caught.exception))
        self.assertIn("“John Smïth”", str(caught.exception))
        self.assertEqual(self.sends(), [])

    # --- Guardian ----------------------------------------------------------------------
    def test_send_without_a_grant_is_refused(self):
        plan = self.box.plan(intents.parse("text Mum hello"))
        with self.assertRaises(GrantRefused):
            self.box.execute(plan, None)
        self.assertEqual(self.sends(), [])

    def test_grant_for_text_a_cannot_send_text_b(self):
        plan_a = self.box.plan(intents.parse("text Mum on my way"))
        plan_b = self.box.plan(intents.parse("text Mum I quit my job"))
        grant = self.approve(plan_a)
        with self.assertRaises(GrantRefused):
            self.box.execute(plan_b, grant)
        self.assertEqual(self.sends(), [])

    def test_grant_for_one_number_or_device_cannot_reach_another(self):
        plan = self.box.plan(intents.parse("text Mum on my way"))
        grant = self.approve(plan)
        for changed in (dict(plan.args, number="07700900456"), dict(plan.args, device="0123456789abcdef")):
            other = phone.ToolPlan(plan.tool, changed, plan.summary, plan.category, audit=plan.audit)
            with self.assertRaises(GrantRefused):
                self.box.execute(other, grant)
        self.assertEqual(self.sends(), [])

    def test_an_international_number_that_passes_luhn_is_not_a_card(self):
        # 2348031234561 passes the Luhn check; it is a Nigerian mobile, not a card
        for said in ("text +2348031234561 on my way", "call +2348031234561"):
            plan = self.box.plan(intents.parse(said))
            self.assertIs(self.guardian.evaluate(plan).decision, Decision.ASK_FIRST, said)
        card = self.box.plan(intents.parse("text Mum 4111 1111 1111 1111"))
        self.assertIs(self.guardian.evaluate(card).decision, Decision.BLOCK)

    def test_grant_is_single_use(self):
        plan = self.box.plan(intents.parse("text Mum on my way"))
        grant = self.approve(plan)
        self.assertTrue(self.box.execute(plan, grant).ok)
        with self.assertRaises(GrantRefused):
            self.box.execute(plan, grant)
        self.assertEqual(len(self.sends()), 1)

    def test_presets_never_allow_a_text_or_call_outright(self):
        plans = (self.box.plan(intents.parse("text Mum hi")), self.box.plan(intents.parse("call Mum")))
        for preset in ("assistant", "operator", "autopilot"):
            self.guardian._preset = preset
            for plan in plans:
                self.assertIs(self.guardian.evaluate(plan).decision, Decision.ASK_FIRST, preset)
                with self.assertRaises(GrantRefused):
                    self.guardian.allow(plan, self.guardian.evaluate(plan))
        self.guardian._preset = "conversation"
        self.assertIs(self.guardian.evaluate(plans[0]).decision, Decision.BLOCK)

    # --- intents -----------------------------------------------------------------------
    def test_intents(self):
        cases = {
            "text Mum I'm on my way": ("sms", {"to": "Mum", "text": "I'm on my way"}),
            "send a message to John saying see you at 8": (
                "sms", {"to": "John", "text": "see you at 8"}),
            "send a text to Mum that I am home": ("sms", {"to": "Mum", "text": "I am home"}),
            "call Mum": ("call", {"to": "Mum"}),
            "ring 07700 900123": ("call", {"to": "07700 900123"}),
        }
        for text, (tool, params) in cases.items():
            self.assertEqual(intents.parse(text), intents.Intent(tool, params), text)
        for text in ("Text summarisation is what?", "text me a joke", "call it a day",
                     "what do you call a group of crows"):
            self.assertIsNone(intents.parse(text), text)

    def test_sentences_about_texts_and_messages_are_questions(self):
        for text in ("Text summarisation is a task that compresses documents",
                     "Message passing is a technique that processes use to talk",
                     "Text messaging is a service that phones have: explain it"):
            self.assertIsNone(intents.parse(text), text)
        self.assertEqual(intents.parse("text my mum that I'm home"),
                         intents.Intent("sms", {"to": "mum", "text": "I'm home"}))

    def test_a_text_keeps_its_own_question_mark(self):
        self.assertEqual(intents.parse("text Mum are you home?"),
                         intents.Intent("sms", {"to": "Mum", "text": "are you home?"}))
        self.assertEqual(intents.parse("send a message to John saying see you at 8?"),
                         intents.Intent("sms", {"to": "John", "text": "see you at 8?"}))


if __name__ == "__main__":
    unittest.main()
