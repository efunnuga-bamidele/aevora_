"""The window's side of the companion (E24): Settings, "hold", moods, and the kill switch (PySide6)."""
import json
import tempfile
import threading
import unittest
from pathlib import Path

try:
    from PySide6.QtCore import QCoreApplication
except ImportError:  # the CI runner has no PySide6; the image build imports the bridge
    QCoreApplication = None

from echo_core import catalogue
from echo_core.history import HistoryStore
from echo_core.library import ModelLibrary, Settings

COMPANIONS = Path(__file__).resolve().parents[1] / "companions"


class FakeEngine:
    running = False

    def cancel(self):
        pass

    def stop(self):
        pass


class FakeVoice:
    def available(self):
        return ""

    def stop_speaking(self):
        pass

    def abort(self):
        pass


@unittest.skipIf(QCoreApplication is None, "PySide6 not installed")
class BridgePetTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QCoreApplication.instance() or QCoreApplication([])

    def setUp(self):
        from echo_ui.bridge import EchoBridge
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        cat = catalogue.load(Path(__file__).resolve().parents[1] / "catalogue.json")
        self.settings = self.root / "settings.json"
        library = ModelLibrary(cat, self.root / "models", self.root / "staging", Settings(self.settings))
        self.history = HistoryStore(":memory:")
        self.addCleanup(self.history.close)
        self.bridge = EchoBridge(library=library, engine=FakeEngine(), history=self.history)
        self.bridge.attach_voice(FakeVoice())
        self.sent, self.started = [], []
        self.running = True  # whether a companion answers on pet.sock
        self.autostart = self.root / "autostart" / "org.aevora.echo-pet.desktop"
        self.bridge.attach_pet(self.settings, COMPANIONS, autostart=self.autostart,
                               push=self.push, start=lambda: self.started.append(True))
        self.composer = []
        self.bridge.transcribed.connect(self.composer.append)

    def push(self, state):
        self.sent.append(state)
        return self.running

    def wait(self):
        if self.bridge._pet_queue is not None:
            self.bridge._pet_queue.join()
        QCoreApplication.processEvents()

    def saved(self):
        return json.loads(self.settings.read_text())["pet"]

    def test_off_by_default_and_switching_on_starts_it_at_once_and_at_login(self):
        pet = self.bridge.pet
        self.assertFalse(pet["enabled"])
        self.assertEqual(len(pet["companions"]), 16)
        self.assertTrue(pet["companions"][0]["url"].startswith("file:///"))
        self.bridge.setPetEnabled(True)
        self.assertEqual(self.saved(), {"enabled": True, "companion": "dele-aevora", "held": False})
        self.assertTrue(self.autostart.is_file())
        self.assertEqual(self.started, [True])
        self.bridge.setPetEnabled(False)
        self.wait()
        self.assertFalse(self.saved()["enabled"])
        self.assertFalse(self.autostart.exists())
        self.assertEqual(self.sent, ["quit"])

    def test_choosing_a_companion_is_saved_and_the_running_one_told(self):
        self.bridge.setPetEnabled(True)
        self.bridge.choosePetCompanion("ember")
        self.wait()
        self.assertEqual(self.saved()["companion"], "ember")
        self.assertEqual(self.bridge.pet["companion"], "ember")
        self.assertEqual(self.sent, ["refresh"])
        self.bridge.choosePetCompanion("nobody")
        self.assertEqual(self.saved()["companion"], "ember")

    def test_hold_typed_hides_it_and_is_not_sent_to_the_model(self):
        self.bridge.setPetEnabled(True)
        self.bridge.send("Hold the pet.")
        self.wait()
        self.assertEqual(self.sent, ["hold"])
        self.assertTrue(self.saved()["held"])
        self.assertTrue(self.bridge.pet["held"])
        self.assertEqual(self.history.conversations(), [])

    def test_hold_spoken_hides_it_and_nothing_reaches_the_composer(self):
        self.bridge.setPetEnabled(True)
        self.bridge._on_heard("hide the companion", "")
        self.wait()
        self.assertIn("hold", self.sent)
        self.assertEqual(self.composer, [])

    def test_hold_with_the_companion_off_is_an_ordinary_message(self):
        self.bridge._on_heard("hold", "")
        self.wait()
        self.assertEqual(self.sent, [])
        self.assertEqual(self.composer, ["hold"])
        self.assertFalse(self.bridge._pet_hold_turn("hold"))

    def test_show_it_again_starts_it_when_it_is_not_running(self):
        self.bridge.setPetEnabled(True)
        self.bridge.holdPet()
        self.started.clear()
        self.running = False
        self.bridge.showPet()
        self.wait()
        self.assertFalse(self.saved()["held"])
        self.assertEqual(self.sent[-1], "show")
        self.assertEqual(self.started, [True])

    def test_moods_mirror_echo_once_each_and_only_while_on(self):
        self.bridge._set_busy(True)
        self.wait()
        self.assertEqual(self.sent, [])  # off: nothing sent
        self.bridge._set_busy(False)
        self.bridge.setPetEnabled(True)
        self.bridge._set_voice_state("listening")
        self.bridge._set_voice_state("transcribing")
        self.bridge._set_voice_state("")
        self.bridge._messages.append("assistant", "", pending=True)
        self.bridge._set_busy(True)
        self.bridge._piece.emit("Hel")
        self.bridge._piece.emit("lo")
        QCoreApplication.processEvents()
        self.bridge._set_busy(False)
        self.wait()
        self.assertEqual(self.sent, ["listening", "idle", "thinking", "speaking", "idle"])
        self.bridge.shutdown()
        self.assertEqual(self.sent[-1], "idle")

    def test_the_kill_switch_leaves_the_companion_alone(self):
        self.bridge.setPetEnabled(True)
        self.bridge._voice_state = "listening"
        self.bridge._voice_stop = threading.Event()
        self.bridge.stop()
        self.wait()
        self.assertFalse({"hold", "quit"} & set(self.sent), self.sent)
        self.assertEqual(self.saved(), {"enabled": True, "companion": "dele-aevora", "held": False})


if __name__ == "__main__":
    unittest.main()
