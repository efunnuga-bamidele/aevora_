"""Screen help (E21): sensitive windows, the portal's answer, the file deleted, the bridge's side."""
import json
import os
import struct
import sys
import tempfile
import threading
import types
import unittest
from pathlib import Path
from unittest import mock

try:
    from PySide6.QtCore import QCoreApplication
except ImportError:  # the CI runner has no PySide6
    QCoreApplication = None

from echo_core import catalogue, intents, screen
from echo_core.history import HistoryStore
from echo_core.library import ModelLibrary, Settings

PNG = b"\x89PNG\r\n\x1a\n" + b"\0" * 64
OTHER_PID = os.getpid() + 1


def window(app, title="", active=True, program="", pid=OTHER_PID, app_id="", shown=True,
           sizes=(), accessible=None):
    return screen.Window(app, program, title, active, pid, accessible, app_id, shown, sizes)


def png(width, height):
    return b"\x89PNG\r\n\x1a\n" + struct.pack(">I", 13) + b"IHDR" + struct.pack(">II", width, height)


KATE = window("org.kde.kate", "notes.txt — Kate", app_id="org.kde.kate", sizes=((800, 600),))
DOLPHIN = window("org.kde.dolphin", "Home — Dolphin", active=False, app_id="org.kde.dolphin",
                 sizes=((1920, 1066),))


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
                ("firefox", "Barclays – Log on — Mozilla Firefox"),
                ("firefox", "Log on to Internet Banking — Mozilla Firefox"),
                ("firefox", "Sign in to your account – Mozilla Firefox"),
                ("firefox", "Monzo — Mozilla Firefox"), ("firefox", "HSBC UK — Firefox"),
                ("firefox", "Lloyds Bank - Log on"), ("firefox", "NatWest Online"),
                ("firefox", "Santander UK"), ("firefox", "GTBank Internet Banking"),
                ("firefox", "Access Bank Plc"), ("firefox", "Zenith Bank — Firefox"),
                ("firefox", "FirstBank | First Bank of Nigeria"), ("firefox", "UBA Group"),
                ("firefox", "Kuda — Firefox"), ("firefox", "OPay"), ("firefox", "Moniepoint"),
                ("firefox", "Revolut — Firefox"), ("firefox", "Wise | Send money"),
                ("firefox", "Account summary – Wise"), ("firefox", "Chase Online — Firefox"),
                ("firefox", "PayPal: Summary"), ("firefox", "Vault — Bitwarden Web vault"),
                ("firefox", "1Password"), ("Proton Pass", ""), ("firefox", "KeePassXC"),
                ("org.kde.kate", "Wi-Fi & Networking — System Settings")]:
            with self.subTest(app_id=app_id, title=title):
                self.assertTrue(screen.is_sensitive(app_id, title))

    def test_ordinary_apps(self):
        for app_id, title in [("kate", "notes.txt — Kate"), ("org.kde.kate", ""),
                              ("firefox", "Wikipedia — Mozilla Firefox"), ("Firefox", ""),
                              ("dolphin", "Home — Dolphin"), ("org.kde.dolphin", ""),
                              ("konsole", "~ : bash — Konsole"), ("", ""),
                              ("kate", "wise words.txt — Kate"),
                              ("firefox", "The chase scene — YouTube — Mozilla Firefox"),
                              ("firefox", "Zenith angle - Wikipedia"),
                              ("firefox", "Access control lists — Firefox")]:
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

    def capture(self, windows=(KATE,), readable=(), **kw):
        """windows: KWin's list, or a list of lists for its answers one after another."""
        answers = [list(w) for w in windows] if windows and isinstance(windows[0], list) else None

        def kwin():
            return answers.pop(0) if answers is not None else list(windows)
        return screen.capture(self.portal(**kw), kwin, lambda: list(readable))

    def test_cancel_is_a_refusal_with_nothing_read(self):
        with self.assertRaises(screen.Cancelled) as got:
            self.capture(response=1)
        self.assertIn("cancelled", str(got.exception))
        self.assertTrue(self.file.exists())  # the portal made no file to read

    def test_other_portal_error(self):
        with self.assertRaises(screen.ScreenError):
            self.capture(response=2)

    def test_success_reads_the_bytes_and_deletes_the_file(self):
        shot = self.capture([KATE])
        self.assertEqual(shot.data, PNG)
        self.assertFalse(self.file.exists())
        self.assertIsNone(shot.window)  # not a picture of exactly one window

    def test_the_active_window_at_spi_reads_is_not_assumed_to_be_the_shot(self):
        readable = window("Kate", "notes.txt — Kate", accessible=object())
        shot = self.capture([KATE], readable=[readable])  # the shot's size is no window's
        self.assertIsNone(shot.window)

    def test_every_capture_asks_the_portal(self):
        self.capture([KATE])
        self.file.write_bytes(PNG)
        self.capture([KATE])
        self.assertEqual(self.calls, 2)

    def test_sensitive_window_is_refused_and_the_bytes_dropped(self):
        kept = []
        real = screen.take_file

        def take(uri):
            kept.append(real(uri))
            return kept[-1]

        screen.take_file, original = take, screen.take_file
        self.addCleanup(setattr, screen, "take_file", original)
        settings = window("systemsettings", "Users — System Settings")
        with self.assertRaises(screen.Refused) as got:
            self.capture([[KATE], [KATE, settings]])  # opened while KDE's dialog was up
        self.assertIn("System Settings", str(got.exception))
        self.assertFalse(self.file.exists())
        self.assertEqual(bytes(kept[0]), bytes(len(PNG)))  # zeroed, not kept

    def test_sensitive_window_beside_the_active_one_is_refused(self):
        with self.assertRaises(screen.Refused):
            self.capture([KATE, window("keepassxc", "Passwords.kdbx", active=False)])

    def test_a_banking_page_in_the_browser_is_refused_before_asking(self):
        firefox = window("firefox", "Barclays – Log on — Mozilla Firefox", active=False,
                         app_id="org.mozilla.firefox")
        with self.assertRaises(screen.Refused) as got:
            self.capture([KATE, firefox])
        self.assertIn("Barclays", str(got.exception))
        self.assertEqual(self.calls, 0)  # KDE's dialog never opened
        self.assertTrue(self.file.exists())

    def test_bitwarden_beside_the_active_kate_is_refused(self):
        bitwarden = window("Bitwarden", "Bitwarden", active=False, app_id="com.bitwarden.desktop",
                           program="bitwarden")
        with self.assertRaises(screen.Refused):
            self.capture([KATE, bitwarden])
        self.assertEqual(self.calls, 0)

    def test_an_electron_password_manager_known_only_by_its_app_id_is_refused(self):
        with self.assertRaises(screen.Refused):
            self.capture([KATE, window("electron", "", active=False,
                                       app_id="com.onepassword.1Password")])

    def test_a_sensitive_window_only_at_spi_sees_is_refused(self):
        with self.assertRaises(screen.Refused):
            self.capture([KATE], readable=[window("KeePassXC", "Passwords.kdbx - KeePassXC")])

    def test_hidden_sensitive_windows_do_not_count(self):
        shot = self.capture([KATE, window("Bitwarden", "Bitwarden", active=False, shown=False)])
        self.assertEqual(shot.data, PNG)

    def test_plain_kate_and_dolphin_are_allowed(self):
        shot = self.capture([KATE, DOLPHIN])
        self.assertEqual(shot.data, PNG)
        self.assertEqual(self.calls, 1)

    def test_when_the_window_list_fails_the_screenshot_is_refused(self):
        def broken():
            raise screen.ScreenError("KWin did not answer")

        for kwin in (broken, lambda: []):
            with self.subTest(kwin=kwin):
                with self.assertRaises(screen.Refused) as got:
                    screen.capture(self.portal(), kwin, lambda: [])
                self.assertEqual(str(got.exception), screen.CANT_CHECK)
                self.assertEqual(self.calls, 0)
                self.assertTrue(self.file.exists())

    def test_when_the_window_list_fails_after_the_shot_the_bytes_are_dropped(self):
        with self.assertRaises(screen.Refused) as got:
            self.capture([[KATE], []])
        self.assertEqual(str(got.exception), screen.CANT_CHECK)
        self.assertFalse(self.file.exists())

    def test_unlink_failure_empties_the_file(self):
        real_unlink = os.unlink
        tries = []

        def unlink(path, *a, **kw):
            tries.append(path)
            raise PermissionError(13, "Permission denied")

        with mock.patch.object(screen.os, "unlink", unlink):
            with self.assertRaises(screen.ScreenError) as got:
                self.capture([KATE])
        self.assertIn("could not delete", str(got.exception))
        self.assertGreaterEqual(len(tries), 2)  # deleted, then tried again after emptying
        self.assertEqual(self.file.read_bytes(), b"")
        real_unlink(self.file)


    def test_only_a_file_uri_is_read(self):
        with self.assertRaises(screen.ScreenError):
            self.capture(uri="https://example.com/shot.png")

    def test_a_link_is_neither_followed_nor_deleted(self):
        link = self.file.with_name("link.png")
        link.symlink_to(self.file)
        with self.assertRaises(screen.ScreenError):
            self.capture(uri=link.as_uri())
        self.assertTrue(link.is_symlink() and self.file.exists())

class IdentifyTest(unittest.TestCase):
    def kate_readable(self, title="notes.txt — Kate", pid=OTHER_PID):
        return window("Kate", title, pid=pid, accessible=object())

    def test_a_shot_of_exactly_one_window_that_at_spi_reads(self):
        readable = self.kate_readable()
        got = screen.identify([KATE, DOLPHIN], [readable], screen.image_size(png(800, 600)))
        self.assertIs(got, readable)

    def test_a_full_screen_or_region_shot_is_not_one_window(self):
        desktop = window("plasmashell", "", active=False, sizes=((1920, 1200),))
        for size in [(1920, 1200), (300, 200), None]:
            with self.subTest(size=size):
                self.assertIsNone(screen.identify([KATE, DOLPHIN, desktop],
                                                  [self.kate_readable()], size))

    def test_at_spi_must_read_that_same_window(self):
        for readable in [self.kate_readable("other.txt — Kate"),
                         self.kate_readable(pid=OTHER_PID + 1), window("Kate", "notes.txt — Kate")]:
            with self.subTest(readable=readable):
                self.assertIsNone(screen.identify([KATE], [readable], (800, 600)))

    def test_two_windows_of_that_size_is_not_one_window(self):
        twin = window("org.kde.kate", "todo.txt — Kate", active=False, sizes=((800, 600),))
        self.assertIsNone(screen.identify([KATE, twin], [self.kate_readable()], (800, 600)))

    def test_capture_identifies_the_window(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        shot_file = Path(tmp.name) / "shot.png"
        shot_file.write_bytes(png(800, 600))
        readable = self.kate_readable()
        shot = screen.capture(lambda c: (0, {"uri": shot_file.as_uri()}), lambda: [KATE, DOLPHIN],
                              lambda: [readable])
        self.assertIs(shot.window, readable)


# --- a fake python3-gobject: records every D-Bus call ------------------------------------------
class FakeGError(Exception):
    def __init__(self, message="failed"):
        super().__init__(message)
        self.message = message


class FakeVariant:
    def __init__(self, signature, value):
        self.signature, self.value = signature, value

    def unpack(self):
        return self.value


class FakeBus:
    """Answers the portal's Screenshot and KWin's Scripting like the real session does."""
    KWIN_OWNER = ":1.7"

    def __init__(self, report=None, reporter=None):
        self.calls, self.subscribers, self.objects = [], [], {}
        self.report = report
        self.reporter = reporter or self.KWIN_OWNER
        self.script = None

    def get_unique_name(self):
        return ":1.42"

    def signal_subscribe(self, sender, iface, member, path, arg0, flags, callback):
        self.subscribers.append(callback)
        return len(self.subscribers)

    def register_object(self, path, info, method_call, get_property, set_property):
        self.objects[path] = method_call
        return len(self.objects)

    def unregister_object(self, registration):
        self.objects.clear()

    def call_sync(self, name, path, iface, method, params, reply_type, flags, timeout, cancel):
        self.calls.append((name, path, iface, method, params))
        if method == "Screenshot":
            for callback in self.subscribers:
                callback(self, ":1.3", "/request", screen.REQUEST_IFACE, "Response",
                         FakeVariant("(ua{sv})", (0, {"uri": "file:///shot.png"})))
            return FakeVariant("(o)", ("/org/freedesktop/portal/desktop/request/1_42/x",))
        if method == "GetNameOwner":
            return FakeVariant("(s)", (self.KWIN_OWNER,))
        if method == "loadScript":
            self.script = Path(params.value[0])
            self.script_text = self.script.read_text()
            return FakeVariant("(i)", (3,))
        if method == "run" and self.report is not None:
            for object_path, method_call in list(self.objects.items()):
                method_call(self, self.reporter, object_path, screen.REPORT_IFACE, "Report",
                            FakeVariant("(s)", (self.report,)),
                            types.SimpleNamespace(return_value=lambda value: None))
            return None
        if method == "unloadScript":
            return FakeVariant("(b)", (True,))
        return None

    def close_sync(self, cancel):
        pass


def fake_gi(bus):
    context = types.SimpleNamespace(push_thread_default=lambda: None,
                                    pop_thread_default=lambda: None, iteration=lambda block: None)
    source = types.SimpleNamespace(set_callback=lambda cb: None, attach=lambda ctx: None,
                                   destroy=lambda: None)
    glib = types.SimpleNamespace(
        Error=FakeGError, Variant=FakeVariant, VariantType=lambda signature: signature,
        MainContext=types.SimpleNamespace(new=lambda: context),
        timeout_source_new=lambda ms: source)
    gio = types.SimpleNamespace(
        BusType=types.SimpleNamespace(SESSION=1),
        DBusConnectionFlags=types.SimpleNamespace(AUTHENTICATION_CLIENT=1,
                                                  MESSAGE_BUS_CONNECTION=8),
        DBusSignalFlags=types.SimpleNamespace(NONE=0), DBusCallFlags=types.SimpleNamespace(NONE=0),
        dbus_address_get_for_bus_sync=lambda bus_type, cancel: "unix:path=/fake",
        DBusConnection=types.SimpleNamespace(new_for_address_sync=lambda *a: bus),
        DBusNodeInfo=types.SimpleNamespace(
            new_for_xml=lambda xml: types.SimpleNamespace(interfaces=[xml])))
    repository = types.ModuleType("gi.repository")
    repository.Gio, repository.GLib = gio, glib
    gi = types.ModuleType("gi")
    gi.repository = repository
    return mock.patch.dict(sys.modules, {"gi": gi, "gi.repository": repository})


class PortalCallTest(unittest.TestCase):
    def test_every_request_is_interactive(self):
        bus = FakeBus()
        with fake_gi(bus):
            response, results = screen.portal_screenshot()
        self.assertEqual((response, results), (0, {"uri": "file:///shot.png"}))
        shots = [c for c in bus.calls if c[3] == "Screenshot"]
        self.assertEqual(len(shots), 1)
        name, path, iface, _method, params = shots[0]
        self.assertEqual((name, path, iface), (screen.PORTAL, screen.PORTAL_PATH,
                                               screen.SCREENSHOT_IFACE))
        options = params.value[1]
        self.assertIn("interactive", options)
        self.assertEqual((options["interactive"].signature, options["interactive"].value),
                         ("b", True))


class KWinWindowsTest(unittest.TestCase):
    REPORT = json.dumps([
        {"caption": "notes.txt — Kate", "resourceClass": "org.kde.kate",
         "desktopFileName": "org.kde.kate", "pid": 0, "active": True, "shown": True,
         "sizes": [[800, 600], [800, 566]], "scale": 1.25},
        {"caption": "Bitwarden", "resourceClass": "Bitwarden",
         "desktopFileName": "com.bitwarden.desktop", "pid": 0, "active": False, "shown": False,
         "sizes": [[1000, 700], [1000, 700]], "scale": 1}])

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name) / "aevora-echo"

    def test_the_list_comes_back_and_the_script_is_unloaded_and_deleted(self):
        bus = FakeBus(self.REPORT)
        with fake_gi(bus):
            found = screen.kwin_windows(timeout=0.05, directory=self.dir)
        self.assertEqual([(w.app, w.app_id, w.title, w.active, w.shown) for w in found],
                         [("org.kde.kate", "org.kde.kate", "notes.txt — Kate", True, True),
                          ("Bitwarden", "com.bitwarden.desktop", "Bitwarden", False, False)])
        self.assertEqual(found[0].sizes, ((1000, 750), (1000, 708)))  # in device pixels
        self.assertEqual([c[3] for c in bus.calls],
                         ["GetNameOwner", "loadScript", "run", "unloadScript"])
        self.assertFalse(bus.script.exists())
        self.assertEqual(self.dir.stat().st_mode & 0o777, 0o700)
        self.assertIn('callDBus(":1.42"', bus.script_text)
        self.assertNotIn("setMaximize", bus.script_text)

    def test_a_report_from_anyone_but_kwin_is_ignored(self):
        bus = FakeBus(self.REPORT, reporter=":1.99")
        with fake_gi(bus), self.assertRaises(screen.ScreenError) as got:
            screen.kwin_windows(timeout=0.05, directory=self.dir)
        self.assertEqual(str(got.exception), screen.CANT_CHECK)
        self.assertFalse(bus.script.exists())

    def test_no_report_or_a_broken_one_is_an_error(self):
        for report in (None, "", "not json", json.dumps([{"sizes": 3}])):
            with self.subTest(report=report):
                bus = FakeBus(report)
                with fake_gi(bus), self.assertRaises(screen.ScreenError):
                    screen.kwin_windows(timeout=0.05, directory=self.dir)
                self.assertIn("unloadScript", [c[3] for c in bus.calls])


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

    def run_capture(self, outcome, text="", read=None):
        done = threading.Event()
        read = [] if read is None else read

        def capture(cancelled):
            try:
                if isinstance(outcome, Exception):
                    raise outcome
                return outcome
            finally:
                done.set()

        self.bridge.attach_screen(capture, lambda w: read.append(w) or text)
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

    def test_without_add_on_a_shot_not_of_one_window_reads_no_text(self):
        read = []
        self.run_capture(screen.Shot(PNG, None), text="Secret", read=read)
        self.assertEqual(self.bridge.pendingAttachments, [])
        self.assertEqual(read, [])
        self.assertIn("picture add-on", self.bridge.status)

    def test_any_failure_ends_looking(self):
        self.run_capture(OSError(5, "Input/output error"))
        self.assertEqual(self.bridge.screenHelp, "ready")
        self.assertEqual(self.bridge.pendingAttachments, [])
        self.assertTrue(self.bridge.status)

    def blocked_capture(self, question=""):
        """Ask, and hold the capture until release is set (KDE's dialog answered)."""
        release, done = threading.Event(), threading.Event()

        def capture(cancelled):
            release.wait(5)
            done.set()
            return screen.Shot(PNG, window("kate", "notes.txt — Kate"))

        self.bridge.attach_screen(capture, lambda w: "Hello")
        self.bridge.askAboutScreen(question)
        return release, done

    def settle(self, done):
        self.assertTrue(done.wait(5))
        for _ in range(200):
            self.app.processEvents()
            if self.bridge.screenHelp == "ready":
                break
            threading.Event().wait(0.01)
        self.assertEqual(self.bridge.screenHelp, "ready")

    def test_stop_after_consent_drops_the_shot(self):
        release, done = self.blocked_capture()
        self.bridge.screenStop()
        release.set()
        self.settle(done)
        self.assertEqual(self.bridge.pendingAttachments, [])
        self.assertIn("cancelled", self.bridge.status)

    def test_a_chat_change_drops_the_shot(self):
        other = self.history.create_conversation("Other")
        release, done = self.blocked_capture()
        self.bridge.openChat(other)
        release.set()
        self.settle(done)
        self.assertEqual(self.bridge.pendingAttachments, [])

    def test_the_same_chat_gets_the_shot(self):
        release, done = self.blocked_capture()
        release.set()
        self.settle(done)
        self.assertEqual(len(self.bridge.pendingAttachments), 1)

    def test_a_second_request_while_waiting_says_so(self):
        release, done = self.blocked_capture()
        self.bridge.askAboutScreen("")
        self.assertEqual(self.bridge.status, "Already waiting for your screenshot permission.")
        release.set()
        self.settle(done)


if __name__ == "__main__":
    unittest.main()
