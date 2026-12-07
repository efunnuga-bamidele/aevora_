"""Notification digest (E22): hiding codes, sorting, the ring, the watcher, nothing on disk."""
import json
import os
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

try:
    from PySide6.QtCore import QCoreApplication
except ImportError:  # the CI runner has no PySide6
    QCoreApplication = None

from echo_core import intents, notices
from echo_core.history import HistoryStore
from echo_core.library import Settings
from echo_core.notices import HIDDEN, Notice, hide_secrets, make_notice, rule_classify

# Captured from `busctl --user monitor --json=short --match <notices.MATCH>` on Plasma 6 while
# `notify-send -a "Test E22" Mum "Are you coming tonight?"` and a critical one with quotes,
# a newline and non-ASCII text ran. The other lines: a code, ECHO's own timer, another member.
CAPTURED = [
    '{"type":"method_call","endian":"l","flags":0,"version":1,"cookie":9,"timestamp-realtime":1796623533008450,"sender":":1.159","destination":":1.20","path":"/org/freedesktop/Notifications","interface":"org.freedesktop.Notifications","member":"Notify","payload":{"type":"susssasa{sv}i","data":["Test E22",0,"","Mum","Are you coming tonight?",[],{"urgency":{"type":"y","data":1},"sender-pid":{"type":"x","data":9811}},-1]}}',
    '{"type":"method_call","endian":"l","flags":0,"version":1,"cookie":9,"timestamp-realtime":1796623533064158,"sender":":1.160","destination":":1.20","path":"/org/freedesktop/Notifications","interface":"org.freedesktop.Notifications","member":"Notify","payload":{"type":"susssasa{sv}i","data":["Test E22",0,"","Line \\"quoted\\" one","Second line\\nwith newline and émoji ☕ and a backslash  end",[],{"image-path":{"type":"s","data":"dialog-information"},"urgency":{"type":"y","data":2},"sender-pid":{"type":"x","data":9815}},-1]}}',
    '{"type":"method_call","timestamp-realtime":1796623540000000,"interface":"org.freedesktop.Notifications","member":"Notify","payload":{"type":"susssasa{sv}i","data":["Messages",0,"","Bank","Your code is 482913. Do not share it.",[],{},-1]}}',
    '{"type":"method_call","timestamp-realtime":1796623541000000,"interface":"org.freedesktop.Notifications","member":"Notify","payload":{"type":"susssasa{sv}i","data":["ECHO",0,"org.aevora.echo","Timer","1 minute is up.",[],{},-1]}}',
    '{"type":"method_call","interface":"org.freedesktop.Notifications","member":"CloseNotification","payload":{"type":"u","data":[7]}}',
    'not json at all',
]

# Prints its arguments, one per line, then waits to be stopped (like busctl monitor).
FAKE_BUSCTL = ("import sys, time\n"
               "for line in sys.argv[1:]:\n    print(line, flush=True)\n"
               "time.sleep(60)\n")


def notice(app, summary, body="", urgency=1):
    return make_notice(app, summary, body, 0, urgency)


class HideSecretsTest(unittest.TestCase):
    CODES = [
        ("Your code is 482913", "482913"),
        ("G-123456 is your Google verification code", "123456"),
        ("Use 7781 to sign in", "7781"),
        ("Your PIN: 4421", "4421"),
        ("OTP 55 12 is wrong", None),  # not a code shape: left alone below
        ("Login code 381-552 expires soon", "381-552"),
        ("Your temporary password is Xk2#pq9!", "Xk2#pq9!"),
        ("Magic link https://example.com/login?token=abcDEF123&x=1", "abcDEF123"),
        ("api key: sk-live-4f9a8b7c6d5e4f3a2b1c0d", "sk-live-4f9a8b7c6d5e4f3a2b1c0d"),
    ]

    def test_codes_and_passwords_are_replaced(self):
        for text, secret in self.CODES:
            if secret is None:
                continue
            with self.subTest(text=text):
                out = hide_secrets(text)
                self.assertNotIn(secret, out)
                self.assertIn(HIDDEN, out)

    def test_ordinary_numbers_stay(self):
        for text in ["Meeting at 3pm in room 204", "PR #12345 needs a code review",
                     "Call me at 3 about the 2026 budget", "Battery at 9%", "OTP 55 12 is wrong",
                     "Order 12 of 40 shipped"]:
            with self.subTest(text=text):
                self.assertEqual(hide_secrets(text), text)

    def test_a_notice_with_a_code_is_hidden(self):
        n = notice("Messages", "Google", "G-123456 is your Google verification code")
        self.assertTrue(n.hidden)
        self.assertNotIn("123456", n.summary + n.body)
        self.assertFalse(notice("Signal", "Mum", "Are you coming tonight?").hidden)

    def test_the_prompt_never_holds_a_hidden_notice(self):
        found = [notice("Messages", "Bank", "Your code is 482913"),
                 notice("Signal", "Mum", "Are you coming tonight?")]
        prompt = json.dumps(notices.digest_messages(found))
        self.assertIn("Are you coming tonight?", prompt)
        self.assertNotIn("Bank", prompt)
        self.assertNotIn("482913", prompt)
        self.assertNotIn("Your code is", prompt)
        self.assertIn("1 notification(s) held a code", prompt)


class ClassifyTest(unittest.TestCase):
    TABLE = [
        ("urgent", notice("KClock", "Alarm", "Wake up")),
        ("urgent", notice("Merkuro Calendar", "Team meeting", "Starts in 10 minutes")),
        ("urgent", notice("PowerDevil", "Battery critical", "Plug in now (4%)")),
        ("urgent", notice("Google", "Security alert", "New sign-in on Linux")),
        ("urgent", notice("Test", "Disk", "Almost full", urgency=2)),
        ("reply", notice("notify-send", "Mum", "Are you coming tonight?")),
        ("reply", notice("Signal", "Tunde", "Can you send me the file")),
        ("reply", notice("Slack", "#general", "sam: @ebamidele look at this", ), ),
        ("reply", notice("Thunderbird", "Dinner Friday", "Let me know if 7 works")),
        ("noise", notice("Discover", "Updates available", "12 packages can be updated")),
        ("noise", notice("Shop", "Weekend sale", "30% off everything, want a deal?")),
        ("noise", notice("Firefox", "Download complete", "report.pdf")),
        ("noise", notice("Merkuro Calendar", "Team meeting", "Starts in 2 hours")),
    ]

    def test_rules_alone_sort_the_table(self):
        for want, n in self.TABLE:
            with self.subTest(summary=n.summary):
                self.assertEqual(rule_classify(n, names=("ebamidele",)), want)


class IntentTest(unittest.TestCase):
    def test_digest_phrases(self):
        for text in ["what did I miss", "What did I miss?", "summarise my notifications",
                     "Summarize my notifications please", "notification digest"]:
            with self.subTest(text=text):
                self.assertTrue(intents.digest_request(text))
                self.assertIsNone(intents.parse(text))  # never a Guardian tool
        for text in ["what did I miss in the film", "turn off notifications", "set a timer for 1 minute"]:
            self.assertFalse(intents.digest_request(text))


class ParseAndRingTest(unittest.TestCase):
    def test_captured_lines(self):
        parsed = [notices.parse_line(line) for line in CAPTURED]
        mum, quoted, code = parsed[:3]
        self.assertEqual((mum.app, mum.summary, mum.body, mum.urgency), ("Test E22", "Mum", "Are you coming tonight?", 1))
        self.assertAlmostEqual(mum.time, 1796623533.00845)
        self.assertEqual(quoted.summary, 'Line "quoted" one')
        self.assertEqual(quoted.body, "Second line\nwith newline and émoji ☕ and a backslash  end")
        self.assertEqual(quoted.urgency, 2)
        self.assertTrue(code.hidden)
        self.assertEqual(parsed[3:], [None, None, None])  # ECHO's own, another member, garbage

    def test_the_ring_drops_the_oldest(self):
        monitor = notices.Monitor(ring=3)
        for i in range(5):
            monitor.add(Notice("App", f"n{i}", "", i))
        self.assertEqual([n.summary for n in monitor.notices()], ["n2", "n3", "n4"])
        self.assertEqual(notices.RING, 200)


class MonitorTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        env = {"HOME": str(self.home), "XDG_DATA_HOME": str(self.home / "data"),
               "XDG_CONFIG_HOME": str(self.home / "config"), "XDG_CACHE_HOME": str(self.home / "cache"),
               "XDG_STATE_HOME": str(self.home / "state")}
        patcher = mock.patch.dict(os.environ, env)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.cwd = os.getcwd()
        os.chdir(self.home)
        self.addCleanup(os.chdir, self.cwd)

    def wait_for(self, check, seconds=10):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            if QCoreApplication is not None and QCoreApplication.instance() is not None:
                QCoreApplication.processEvents()
            if check():
                return True
            time.sleep(0.02)
        return False

    def files(self):
        return sorted(str(p.relative_to(self.home)) for p in self.home.rglob("*") if p.is_file())

    def test_new_notices_in_memory_until_stopped_and_no_file_written(self):
        monitor = notices.Monitor(command=[sys.executable, "-c", FAKE_BUSCTL, *CAPTURED])
        self.assertEqual(monitor.start(), "")
        self.addCleanup(monitor.stop)
        self.assertTrue(self.wait_for(lambda: len(monitor.notices()) == 3))
        self.assertTrue(monitor.running)
        monitor.stop()
        self.assertEqual(monitor.notices(), [])
        self.assertFalse(monitor.running)
        self.assertEqual(self.files(), [])

    def test_a_missing_watcher_is_said_not_raised(self):
        monitor = notices.Monitor(command=[str(self.home / "no-busctl")])
        self.assertIn("Cannot watch notifications", monitor.start())
        self.assertFalse(monitor.running)

    @unittest.skipIf(QCoreApplication is None, "PySide6 not installed")
    def test_bridge_switch_digest_and_prompt_and_only_settings_on_disk(self):
        from echo_ui.bridge import EchoBridge
        QCoreApplication.instance() or QCoreApplication([])
        engine = FakeEngine()
        library = FakeLibrary(Settings(self.home / "settings.json"))
        history = HistoryStore(":memory:")
        self.addCleanup(history.close)
        bridge = EchoBridge(library=library, engine=engine, history=history)
        monitor = notices.Monitor(command=[sys.executable, "-c", FAKE_BUSCTL, *CAPTURED])
        bridge.attach_digest(monitor, names=("ebamidele",))
        self.addCleanup(bridge.shutdown)
        self.assertFalse(monitor.running)  # off by default

        bridge.send("what did I miss")  # off: says so, without the model
        self.assertIn("digest is off", history.messages(bridge.currentConversation)[-1].text)
        self.assertEqual(engine.contexts, [])

        bridge.setDigestEnabled(True)
        self.assertIs(library.settings.get("notification_digest"), True)
        self.assertTrue(self.wait_for(lambda: len(bridge.digest["items"]) == 3))
        d = bridge.digest
        mum = next(i for i in d["items"] if i["summary"] == "Mum")
        self.assertEqual(mum["class"], "reply")
        code = next(i for i in d["items"] if i["hidden"])
        self.assertEqual(code["body"], "")
        self.assertEqual(d["counts"], {"urgent": 1, "reply": 1, "noise": 1})

        bridge.newChat()
        bridge.send("Summarise my notifications")
        self.assertTrue(self.wait_for(lambda: not bridge.busy))
        prompt = json.dumps(engine.contexts[-1])
        self.assertIn("Are you coming tonight?", prompt)
        self.assertNotIn("482913", prompt)
        self.assertNotIn("Your code is", prompt)
        kept = " ".join(m.text for c in history.conversations() for m in history.messages(c.id))
        self.assertIn("Urgent: nothing.", kept)  # only the answer is kept, in the chat
        self.assertNotIn("Are you coming tonight?", kept)

        bridge.setDigestEnabled(False)
        self.assertEqual(bridge.digest["items"], [])
        self.assertIs(json.loads((self.home / "settings.json").read_text())["notification_digest"], False)
        self.assertEqual(self.files(), ["settings.json", "settings.json.lock"])  # the lock is empty


class FakeLibrary:
    def __init__(self, settings):
        self.settings = settings

    def active_id(self):
        return "fake"

    def path(self, model_id):
        return Path("/nonexistent/fake.gguf")


class FakeEngine:
    running = True

    def __init__(self):
        self.contexts = []

    def start(self, path, mmproj=None):
        pass

    def stream_chat(self, context, temperature=None, **kwargs):
        self.contexts.append(context)
        yield "Urgent: nothing."

    def cancel(self):
        pass

    def stop(self):
        pass


if __name__ == "__main__":
    unittest.main()
