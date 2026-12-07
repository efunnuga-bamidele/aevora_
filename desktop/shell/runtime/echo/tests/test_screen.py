"""Screen help (E21): sensitive windows, the portal's answer, the file deleted, the bridge's side."""
import os
import tempfile
import threading
import unittest
from pathlib import Path

try:
    from PySide6.QtCore import QCoreApplication
except ImportError:  # the CI runner has no PySide6
    QCoreApplication = None

from echo_core import catalogue, intents, screen
from echo_core.history import HistoryStore
from echo_core.library import ModelLibrary, Settings

PNG = b"\x89PNG\r\n\x1a\n" + b"\0" * 64
OTHER_PID = os.getpid() + 1


def window(app, title="", active=True, program="", pid=OTHER_PID):
    return screen.Window(app, program, title, active, pid)


class SensitiveTest(unittest.TestCase):
    def test_sensitive_apps_and_titles(self):
        for app_id, title in [
                ("systemsettings", ""), ("org.kde.systemsettings", ""), ("System Settings", ""),
                ("kcmshell6", ""), ("kcm_users", ""), ("kwalletmanager5", ""),
                ("org.kde.kwalletmanager6", ""), ("keepassxc", ""), ("org.keepassxc.KeePassXC", ""),
                ("KeePass", ""), ("Bitwarden", ""), ("com.bitwarden.desktop", ""),
                ("1Password", ""), ("Proton Pass", ""), ("me.proton.Pass", ""), ("seahorse", ""),
                ("gnome-keyring", ""), ("polkit-kde-authentication-agent-1", ""),
                ("firefox", "Online Banking — Mozilla Firefox"),
                ("firefox", "Change your password - Mozilla Firefox"),
                ("org.kde.kate", "Wi-Fi & Networking — System Settings")]:
            with self.subTest(app_id=app_id, title=title):
                self.assertTrue(screen.is_sensitive(app_id, title))

    def test_ordinary_apps(self):
        for app_id, title in [("kate", "notes.txt — Kate"), ("org.kde.kate", ""),
                              ("firefox", "Wikipedia — Mozilla Firefox"), ("Firefox", ""),
                              ("dolphin", "Home — Dolphin"), ("org.kde.dolphin", ""),
                              ("konsole", "~ : bash — Konsole"), ("", "")]:
            with self.subTest(app_id=app_id, title=title):
                self.assertFalse(screen.is_sensitive(app_id, title))


class CaptureTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.file = Path(tmp.name) / "xdp-kde-screenshot-abc.png"
        self.file.write_bytes(PNG)
        self.calls = 0

    def portal(self, response=0, uri=None):
        def ask(cancelled):
            self.calls += 1
            return response, ({"uri": uri or self.file.as_uri()} if response == 0 else {})
        return ask

    def capture(self, windows=(), programs=(), **kw):
        return screen.capture(self.portal(**kw), lambda: list(windows), lambda: set(programs))

    def test_cancel_is_a_refusal_with_nothing_read(self):
        with self.assertRaises(screen.Cancelled) as got:
            self.capture(response=1)
        self.assertIn("cancelled", str(got.exception))
        self.assertTrue(self.file.exists())  # the portal made no file to read

    def test_other_portal_error(self):
        with self.assertRaises(screen.ScreenError):
            self.capture(response=2)

    def test_success_reads_the_bytes_and_deletes_the_file(self):
        shot = self.capture([window("kate", "notes.txt — Kate")])
        self.assertEqual(shot.data, PNG)
        self.assertFalse(self.file.exists())
        self.assertEqual(shot.window.app, "kate")

    def test_every_capture_asks_the_portal(self):
        self.capture([window("kate")])
        self.file.write_bytes(PNG)
        self.capture([window("kate")])
        self.assertEqual(self.calls, 2)

    def test_sensitive_window_is_refused_and_the_bytes_dropped(self):
        kept = []
        real = screen.take_file

        def take(uri):
            kept.append(real(uri))
            return kept[-1]

        screen.take_file, original = take, screen.take_file
        self.addCleanup(setattr, screen, "take_file", original)
        with self.assertRaises(screen.Refused) as got:
            self.capture([window("systemsettings", "Users — System Settings")])
        self.assertIn("System Settings", str(got.exception))
        self.assertFalse(self.file.exists())
        self.assertEqual(bytes(kept[0]), bytes(len(PNG)))  # zeroed, not kept

    def test_sensitive_window_beside_the_active_one_is_refused(self):
        with self.assertRaises(screen.Refused):
            self.capture([window("kate"), window("keepassxc", "Passwords.kdbx", active=False)])

    def test_unknown_window_with_a_sensitive_program_running_is_refused(self):
        with self.assertRaises(screen.Refused) as got:
            self.capture([], programs={"bash", "keepassxc"})
        self.assertIn("keepassxc", str(got.exception))
        self.assertFalse(self.file.exists())

    def test_echo_itself_in_front_does_not_count_as_knowing_the_window(self):
        with self.assertRaises(screen.Refused):
            self.capture([window("echo", pid=os.getpid())], programs={"systemsettings"})

    def test_unknown_window_without_sensitive_programs_is_used(self):
        shot = self.capture([], programs={"bash", "polkit-kde-auth", "plasmashell"})
        self.assertEqual(shot.data, PNG)
        self.assertIsNone(shot.window)

    def test_only_a_file_uri_is_read(self):
        with self.assertRaises(screen.ScreenError):
            self.capture(uri="https://example.com/shot.png")

    def test_a_link_is_neither_followed_nor_deleted(self):
        link = self.file.with_name("link.png")
        link.symlink_to(self.file)
        with self.assertRaises(screen.ScreenError):
            self.capture(uri=link.as_uri())
        self.assertTrue(link.is_symlink() and self.file.exists())


class FakeNode:
    def __init__(self, name, role="label", text="", children=()):
        self.name, self.role, self.text, self.children = name, role, text, list(children)

    def getRoleName(self):
        return self.role

    @property
    def childCount(self):
        return len(self.children)

    def getChildAtIndex(self, i):
        return self.children[i]

    def queryText(self):
        if not self.text:
            raise NotImplementedError
        node = self

        class Text:
            characterCount = len(node.text)

            def getText(self, start, end):
                return node.text[start:end]
        return Text()


class WindowTextTest(unittest.TestCase):
    def test_labels_and_text_without_password_fields(self):
        root = FakeNode("Sign up", "frame", children=[
            FakeNode("Name"), FakeNode("", "text", text="Ada"),
            FakeNode("Password", "password text", text="hunter2")])
        text = screen.window_text(screen.Window("app", "", "Sign up", True, 1, root))
        self.assertEqual(text.splitlines(), ["Sign up", "Name", "Ada"])
        self.assertNotIn("hunter2", text)

    def test_bounded(self):
        root = FakeNode("root", "frame", children=[FakeNode(f"label {i}") for i in range(5000)])
        text = screen.window_text(screen.Window("a", "", "", True, 1, root), max_chars=100)
        self.assertLessEqual(len(text), 100)
        self.assertEqual(screen.window_text(None), "")


class IntentTest(unittest.TestCase):
    def test_screen_phrases(self):
        for text in ["What's on my screen?", "help me with this window", "Explain this screen.",
                     "what is on my screen"]:
            with self.subTest(text=text):
                self.assertEqual(intents.parse(text).tool, "screen")
        self.assertIsNone(intents.parse("what is a screen protector"))


@unittest.skipIf(QCoreApplication is None, "PySide6 not installed")
class BridgeScreenTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QCoreApplication.instance() or QCoreApplication([])

    def setUp(self):
        from echo_ui.bridge import EchoBridge
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        cat = catalogue.load(Path(__file__).resolve().parents[1] / "catalogue.json")
        library = ModelLibrary(cat, root / "models", root / "staging", Settings(root / "settings.json"))
        self.history = HistoryStore(":memory:")
        self.addCleanup(self.history.close)
        self.bridge = EchoBridge(library=library, engine=None, history=self.history)
        self.result = None

    def run_capture(self, outcome, text=""):
        done = threading.Event()

        def capture(cancelled):
            try:
                if isinstance(outcome, Exception):
                    raise outcome
                return outcome
            finally:
                done.set()

        self.bridge.attach_screen(capture, lambda w: text)
        self.bridge.askAboutScreen("")
        self.assertEqual(self.bridge.screenHelp, "looking")
        self.assertTrue(done.wait(5))
        for _ in range(200):
            self.app.processEvents()
            if self.bridge.screenHelp == "ready":
                break
            threading.Event().wait(0.01)

    def test_refused_screen_attaches_nothing(self):
        self.run_capture(screen.Refused("ECHO will not look at “KeePassXC”."))
        self.assertEqual(self.bridge.pendingAttachments, [])
        self.assertIn("KeePassXC", self.bridge.status)

    def test_without_the_picture_add_on_the_window_text_is_attached(self):
        self.run_capture(screen.Shot(PNG, window("kate", "notes.txt — Kate")), text="Hello")
        self.assertEqual(self.bridge.pendingAttachments[0]["name"], "Screen text: notes.txt — Kate")

    def test_without_add_on_or_text_says_the_add_on_is_needed(self):
        self.run_capture(screen.Shot(PNG, None))
        self.assertEqual(self.bridge.pendingAttachments, [])
        self.assertIn("picture add-on", self.bridge.status)


if __name__ == "__main__":
    unittest.main()
