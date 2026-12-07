"""Quitting ECHO stops the mic and transcription; the camera uses only the runtime dir (PySide6)."""
import os
import subprocess
import sys
import tempfile
import stat
import unittest
from pathlib import Path

try:
    from PySide6.QtCore import QCoreApplication
except ImportError:  # the CI runner has no PySide6; the image build imports the bridge
    QCoreApplication = None

from echo_core import attachments as att
from echo_core import catalogue
from echo_core.history import HistoryStore
from echo_core.library import ModelLibrary, Settings

from tests.test_voice import FAKE_WHISPER, gone_within, kill_if_alive, write_fake

ECHO_ROOT = Path(__file__).resolve().parents[1]

# Records until signalled, like pw-record; says its pid first.
FAKE_RECORD = """
import os, signal, sys, time
pid = os.environ["FAKE_PID"]
with open(pid + ".tmp", "w") as f:
    f.write(str(os.getpid()))
os.rename(pid + ".tmp", pid)
def done(*_):
    sys.exit(0)
signal.signal(signal.SIGINT, done)
signal.signal(signal.SIGTERM, done)
with open(sys.argv[-1], "ab") as out:
    out.write(b"RIFF" + b"\\0" * 40)
    while True:
        out.write(b"\\0" * 320)
        out.flush()
        time.sleep(0.01)
"""

# ECHO, listening, then quitting (shutdown() and nothing after it) or killed outright.
ECHO = """
import os, signal, sys, time
from pathlib import Path
echo_root, root, mode, whisper = sys.argv[1], Path(sys.argv[2]), sys.argv[3], sys.argv[4]
sys.path.insert(0, echo_root)
from PySide6.QtCore import QCoreApplication
from echo_core import catalogue, voice
from echo_core.history import HistoryStore
from echo_core.library import ModelLibrary, Settings
from echo_ui.bridge import EchoBridge

class Engine:
    running = False
    def cancel(self): pass
    def stop(self): pass

app = QCoreApplication([])
cat = catalogue.load(Path(echo_root) / "catalogue.json")
library = ModelLibrary(cat, root / "models", root / "staging", Settings(root / "settings.json"))
library.models_dir.mkdir(parents=True, exist_ok=True)
with open(library.models_dir / cat.speech.file, "wb") as f:
    f.truncate(cat.speech.size)  # sparse, but "installed"
bridge = EchoBridge(library=library, engine=Engine(), history=HistoryStore(":memory:"))
bridge.attach_voice(voice.Voice(whisper_bin=whisper, directory=root / "runtime"))
bridge.startListening()
deadline = time.monotonic() + 10
while not Path(os.environ["FAKE_PID"]).exists() and time.monotonic() < deadline:
    time.sleep(0.02)
time.sleep(0.2)  # speaking
if mode == "quit":
    bridge.shutdown()
    os._exit(0)
os.kill(os.getpid(), signal.SIGKILL)
"""


@unittest.skipIf(QCoreApplication is None, "PySide6 not installed")
class QuitTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        bin_dir = self.tmp / "bin"
        bin_dir.mkdir()
        write_fake(bin_dir, "pw-record", FAKE_RECORD)
        self.whisper = write_fake(bin_dir, "whisper-cli", FAKE_WHISPER)
        self.pid_file = self.tmp / "pw-record.pid"
        self.env = dict(os.environ, PATH=f"{bin_dir}{os.pathsep}{os.environ.get('PATH', '')}",
                        FAKE_PID=str(self.pid_file), FAKE_LOG=str(self.tmp / "log.jsonl"),
                        QT_QPA_PLATFORM="offscreen")

    def run_echo(self, mode):
        done = subprocess.run([sys.executable, "-c", ECHO, str(ECHO_ROOT), str(self.tmp), mode,
                               str(self.whisper)], env=self.env, capture_output=True, timeout=60)
        self.assertTrue(self.pid_file.exists(), done.stderr.decode())
        pid = int(self.pid_file.read_text())
        self.addCleanup(kill_if_alive, pid)
        return done, pid

    def test_quitting_while_listening_stops_the_mic_and_deletes_the_recording(self):
        done, pid = self.run_echo("quit")
        self.assertEqual(done.returncode, 0, done.stderr.decode())
        self.assertTrue(gone_within(pid, 2), "pw-record still recording after ECHO quit")
        self.assertEqual(list((self.tmp / "runtime").glob("voice-*.wav")), [])

    def test_the_recorder_dies_with_echo_even_without_a_shutdown(self):
        done, pid = self.run_echo("killed")
        self.assertEqual(done.returncode, -9)
        self.assertTrue(gone_within(pid, 2), "pw-record outlived ECHO")


class FakeEngine:
    running = False

    def cancel(self):
        pass

    def stop(self):
        pass


@unittest.skipIf(QCoreApplication is None, "PySide6 not installed")
class CameraTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QCoreApplication.instance() or QCoreApplication([])

    def setUp(self):
        from echo_ui.bridge import EchoBridge
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        saved = os.environ.get("XDG_RUNTIME_DIR")
        self.addCleanup(lambda: os.environ.pop("XDG_RUNTIME_DIR", None) if saved is None
                        else os.environ.__setitem__("XDG_RUNTIME_DIR", saved))
        cat = catalogue.load(ECHO_ROOT / "catalogue.json")
        library = ModelLibrary(cat, self.tmp / "models", self.tmp / "staging",
                               Settings(self.tmp / "settings.json"))
        history = HistoryStore(":memory:")
        self.addCleanup(history.close)
        self.bridge = EchoBridge(library=library, engine=FakeEngine(), history=history)

    def test_without_a_runtime_dir_there_is_no_camera(self):
        for value in (None, "", "run/user/1000"):  # unset, empty, relative: the disk fallback
            if value is None:
                os.environ.pop("XDG_RUNTIME_DIR", None)
            else:
                os.environ["XDG_RUNTIME_DIR"] = value
            self.bridge.attach_vision(camera=True)
            self.assertFalse(self.bridge.cameraAvailable, value)
            self.assertEqual(self.bridge.cameraShotPath, "", value)

    def test_the_shot_goes_to_a_private_runtime_folder_that_exists(self):
        os.environ["XDG_RUNTIME_DIR"] = str(self.tmp)
        self.bridge.attach_vision(camera=True)
        self.assertTrue(self.bridge.cameraAvailable)
        shot = Path(self.bridge.cameraShotPath)
        self.assertEqual(shot.parent, self.tmp / "aevora-echo")
        self.assertTrue(shot.parent.is_dir())
        self.assertEqual(stat.S_IMODE(shot.parent.stat().st_mode), 0o700)

    def test_closing_the_camera_deletes_a_shot_nobody_attached(self):
        os.environ["XDG_RUNTIME_DIR"] = str(self.tmp)
        self.bridge.attach_vision(camera=True)
        shot = Path(self.bridge.cameraShotPath)
        shot.write_bytes(b"\xff\xd8\xff" + b"\0" * 10)
        self.bridge.cameraClosed()
        self.assertFalse(shot.exists())

    def test_only_the_last_eight_pictures_are_kept_in_memory(self):
        self.bridge.attach_vision(camera=False)
        photo = att.picture("p.png", b"\x89PNG\r\n\x1a\n" + b"\0" * 10)
        self.bridge._vision_keep(1, [photo] * 5)
        self.bridge._vision_keep(2, [photo] * 3)
        self.assertEqual(sorted(self.bridge._kept_pictures), [1, 2])  # 8: all kept
        self.bridge._vision_keep(3, [photo] * 2)
        self.assertEqual(sorted(self.bridge._kept_pictures), [2, 3])  # the oldest went
        self.bridge._vision_keep(4, [photo] * 9)  # the message just sent keeps all of its own
        self.assertEqual(sorted(self.bridge._kept_pictures), [4])


if __name__ == "__main__":
    unittest.main()
