"""The window's side of voice (E16): transcripts go to the composer, "stop ECHO" is Stop (PySide6)."""
import json
import tempfile
import unittest
from pathlib import Path

try:
    from PySide6.QtCore import QCoreApplication
except ImportError:  # the CI runner has no PySide6; the image build imports the bridge
    QCoreApplication = None

from echo_core import catalogue
from echo_core.history import HistoryStore
from echo_core.library import ModelLibrary, Settings


class FakeEngine:
    running = False

    def __init__(self):
        self.cancelled = 0

    def cancel(self):
        self.cancelled += 1


class FakeVoice:
    def __init__(self):
        self.said, self.stopped, self.aborted = [], 0, 0

    def available(self):
        return ""

    def say(self, text):
        self.said.append(text)

    def stop_speaking(self):
        self.stopped += 1

    def abort(self):
        self.aborted += 1


@unittest.skipIf(QCoreApplication is None, "PySide6 not installed")
class BridgeVoiceTest(unittest.TestCase):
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
        self.engine = FakeEngine()
        self.bridge = EchoBridge(library=library, engine=self.engine, history=self.history)
        self.voice = FakeVoice()
        self.bridge.attach_voice(self.voice)
        self.composer = []
        self.bridge.transcribed.connect(self.composer.append)

    def test_spoken_stop_echo_presses_stop_and_sends_nothing(self):
        self.bridge._on_heard("Stop ECHO.", "")
        self.assertEqual(self.engine.cancelled, 1)
        self.assertEqual(self.voice.stopped, 1)
        self.assertEqual(self.composer, [])
        self.assertEqual(self.history.conversations(), [])

    def test_a_transcript_goes_to_the_composer_and_is_not_sent(self):
        self.bridge._on_heard("Stop the timer at six", "")
        self.assertEqual(self.composer, ["Stop the timer at six"])
        self.assertEqual(self.engine.cancelled, 0)
        self.assertEqual(self.history.conversations(), [])

    def test_stop_while_listening_throws_the_recording_away(self):
        self.bridge._voice_state = "listening"
        import threading
        self.bridge._voice_stop = threading.Event()
        self.bridge.stop()
        self.assertTrue(self.bridge._voice_stop.is_set())
        self.bridge._on_heard("half a sentence", "")
        self.assertEqual(self.composer, [])

    def test_stop_during_transcription_ends_it_now(self):
        import threading
        self.bridge._voice_stop = threading.Event()
        self.bridge._voice_state = "transcribing"
        self.bridge.voiceStop()
        self.assertEqual(self.voice.aborted, 1)  # whisper-cli is killed, not left to run 120 s
        self.assertEqual(self.bridge.voiceState, "")

    def test_read_answers_aloud_is_a_saved_setting(self):
        self.assertFalse(self.bridge.readAnswersAloud)
        self.bridge._voice_answered("Hello.")
        self.assertEqual(self.voice.said, [])
        self.bridge.setReadAnswersAloud(True)
        self.bridge._voice_answered("Hello.")
        self.assertEqual(self.voice.said, ["Hello."])
        saved = json.loads(self.bridge.library.settings.path.read_text())
        self.assertEqual(saved["voice"], {"read_aloud": True})


if __name__ == "__main__":
    unittest.main()
