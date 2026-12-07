"""Voice (E16): pw-record, whisper-cli and spd-say replaced by fake programs on PATH."""
import json
import os
import signal
import stat
import sys
import tempfile
import textwrap
import threading
import time
import unittest
from pathlib import Path

from echo_core import catalogue, voice

FAKE_RECORD = """
import json, os, signal, sys, time
log = os.environ["FAKE_LOG"]
with open(log, "a") as f:
    f.write(json.dumps({"bin": "pw-record", "argv": sys.argv[1:], "pid": os.getpid()}) + "\\n")
out = sys.argv[-1]
def done(*_):
    with open(out, "ab") as w:
        w.write(b"RIFF" + b"\\0" * 4000)
    sys.exit(0)
signal.signal(signal.SIGINT, done)
signal.signal(signal.SIGTERM, done)
while True:
    time.sleep(0.05)
"""
FAKE_WHISPER = """
import json, os, sys
with open(os.environ["FAKE_LOG"], "a") as f:
    f.write(json.dumps({"bin": "whisper-cli", "argv": sys.argv[1:],
                        "wav_exists": os.path.exists(sys.argv[sys.argv.index("-f") + 1])}) + "\\n")
print(os.environ.get("FAKE_TRANSCRIPT", ""))
sys.exit(int(os.environ.get("FAKE_EXIT", "0")))
"""
FAKE_SLOW_WHISPER = """
import json, os, sys, time
with open(os.environ["FAKE_LOG"], "a") as f:
    f.write(json.dumps({"bin": "whisper-cli", "argv": sys.argv[1:], "pid": os.getpid()}) + "\\n")
time.sleep(60)
"""
FAKE_SAY = """
import json, os, sys, time
with open(os.environ["FAKE_LOG"], "a") as f:
    f.write(json.dumps({"bin": "spd-say", "argv": sys.argv[1:]}) + "\\n")
if "-w" in sys.argv:
    time.sleep(30)
"""


def alive(pid):
    """Running (a zombie waiting for its parent counts as gone)."""
    try:
        with open(f"/proc/{pid}/stat") as f:
            return f.read().rsplit(")", 1)[1].split()[0] != "Z"
    except FileNotFoundError:
        return False


def gone_within(pid, seconds):
    deadline = time.monotonic() + seconds
    while alive(pid):
        if time.monotonic() > deadline:
            return False
        time.sleep(0.02)
    return True


def kill_if_alive(pid):
    try:
        os.kill(pid, signal.SIGKILL)
    except ProcessLookupError:
        pass


def write_fake(directory, name, body):
    path = Path(directory) / name
    path.write_text(f"#!{sys.executable}\n" + textwrap.dedent(body))
    path.chmod(path.stat().st_mode | stat.S_IXUSR)
    return path


class FakeVoiceTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.bin = self.tmp / "bin"
        self.bin.mkdir()
        self.runtime = self.tmp / "runtime"
        self.log = self.tmp / "log.jsonl"
        write_fake(self.bin, "pw-record", FAKE_RECORD)
        write_fake(self.bin, "spd-say", FAKE_SAY)
        self.whisper = write_fake(self.bin, "whisper-cli", FAKE_WHISPER)
        self.model = self.tmp / "ggml-base.bin"
        self.model.write_bytes(b"model")
        saved = {k: os.environ.get(k) for k in ("PATH", "FAKE_LOG", "FAKE_TRANSCRIPT", "FAKE_EXIT")}
        self.addCleanup(lambda: [os.environ.pop(k, None) if v is None else os.environ.__setitem__(k, v)
                                 for k, v in saved.items()])
        os.environ["PATH"] = f"{self.bin}{os.pathsep}{os.environ.get('PATH', '')}"
        os.environ["FAKE_LOG"] = str(self.log)
        self.voice = voice.Voice(whisper_bin=str(self.whisper), threads=2, directory=self.runtime)
        self.addCleanup(self.voice.stop_speaking)

    def calls(self, name):
        if not self.log.exists():
            return []
        rows = [json.loads(line) for line in self.log.read_text().splitlines()]
        return [r for r in rows if r["bin"] == name]


class ListenTest(FakeVoiceTest):
    def test_push_to_talk_records_16khz_mono_and_returns_the_transcript(self):
        os.environ["FAKE_TRANSCRIPT"] = " [BLANK_AUDIO]\n What is the weather?\n"
        stop = threading.Event()
        threading.Timer(0.3, stop.set).start()
        self.assertEqual(self.voice.listen(self.model, stop), "What is the weather?")
        record = self.calls("pw-record")[0]["argv"]
        self.assertEqual(record[:6], ["--rate", "16000", "--channels", "1", "--format", "s16"])
        self.assertEqual(Path(record[-1]).parent, self.runtime)
        whisper = self.calls("whisper-cli")[0]
        self.assertTrue(whisper["wav_exists"])
        self.assertEqual(whisper["argv"][:4], ["-m", str(self.model), "-f", record[-1]])

    def test_the_recording_is_private_and_deleted_afterwards(self):
        seen = {}
        original = self.voice.transcribe

        def look(wav, model):
            seen["mode"] = stat.S_IMODE(os.stat(wav).st_mode)
            seen["dir"] = stat.S_IMODE(os.stat(wav.parent).st_mode)
            return original(wav, model)

        self.voice.transcribe = look
        stop = threading.Event()
        threading.Timer(0.3, stop.set).start()  # after the recorder is up
        self.voice.listen(self.model, stop)
        self.assertEqual(seen, {"mode": 0o600, "dir": 0o700})
        self.assertEqual(list(self.runtime.iterdir()), [])

    def test_recording_stops_by_itself_after_the_limit(self):
        self.voice.max_seconds = 0.3
        started = time.monotonic()
        self.voice.listen(self.model, threading.Event())  # never set
        self.assertLess(time.monotonic() - started, 5)
        self.assertEqual(voice.MAX_SECONDS, 30)

    def test_a_failed_transcription_still_deletes_the_recording(self):
        os.environ["FAKE_EXIT"] = "3"
        stop = threading.Event()
        threading.Timer(0.3, stop.set).start()  # after the recorder is up
        with self.assertRaises(voice.VoiceError):
            self.voice.listen(self.model, stop)
        self.assertEqual(list(self.runtime.iterdir()), [])

    def test_missing_programs_are_reported(self):
        self.assertEqual(self.voice.available(), "")
        self.assertIn("pw-record", voice.Voice(record_bin="aevora-no-such-recorder",
                                                whisper_bin=str(self.whisper)).available())
        self.assertIn("echo-whisper-cli", voice.Voice(whisper_bin=str(self.tmp / "nope")).available())


class AbortTest(FakeVoiceTest):
    """Quit or Stop: the mic and a transcription stop at once and the recording is deleted."""

    def listen_in_background(self, stop):
        result = {}

        def work():
            try:
                result["text"] = self.voice.listen(self.model, stop)
            except voice.VoiceError as e:
                result["error"] = str(e)

        thread = threading.Thread(target=work, daemon=True)
        thread.start()
        return thread, result

    def wait_for(self, name):
        deadline = time.monotonic() + 5
        while not self.calls(name) and time.monotonic() < deadline:
            time.sleep(0.02)
        pid = self.calls(name)[0]["pid"]
        self.addCleanup(kill_if_alive, pid)
        return pid

    def test_abort_while_listening_stops_the_recorder_and_deletes_the_recording(self):
        thread, result = self.listen_in_background(threading.Event())  # never set
        pid = self.wait_for("pw-record")
        argv = self.calls("pw-record")[0]["argv"]  # pw-record's own 30 s limit, too
        self.assertEqual(argv[argv.index("--sample-count") + 1], str(16000 * 30))
        self.voice.abort()
        self.assertTrue(gone_within(pid, 2))
        self.assertEqual(list(self.runtime.glob("voice-*.wav")), [])
        thread.join(5)
        self.assertEqual(result, {"error": voice.STOPPED})
        self.assertEqual(self.calls("whisper-cli"), [])  # nothing transcribed

    def test_abort_during_transcription_kills_whisper_and_deletes_the_recording(self):
        self.voice.whisper_bin = str(write_fake(self.bin, "slow-whisper", FAKE_SLOW_WHISPER))
        stop = threading.Event()
        thread, result = self.listen_in_background(stop)
        self.wait_for("pw-record")
        time.sleep(0.2)
        stop.set()
        pid = self.wait_for("whisper-cli")
        started = time.monotonic()
        self.voice.abort()
        self.assertTrue(gone_within(pid, 2))
        self.assertEqual(list(self.runtime.glob("voice-*.wav")), [])
        thread.join(5)
        self.assertLess(time.monotonic() - started, 5)
        self.assertEqual(result, {"error": voice.STOPPED})


class SpeakTest(FakeVoiceTest):
    def wait_for(self, name, count=1):
        deadline = time.monotonic() + 5
        while len(self.calls(name)) < count and time.monotonic() < deadline:
            time.sleep(0.02)
        return self.calls(name)

    def test_an_answer_that_looks_like_an_option_is_read_not_parsed(self):
        self.voice.say("-C --cancel everything **now**")
        argv = self.wait_for("spd-say")[0]["argv"]
        self.assertEqual(argv[-2:], ["--", "-C --cancel everything now"])
        self.assertEqual(argv.index("--"), len(argv) - 2)
        self.assertIn("-w", argv[:argv.index("--")])

    def test_stop_ends_the_reading_and_cancels_speech_dispatcher(self):
        self.voice.say("A long answer.")
        self.wait_for("spd-say")
        self.assertTrue(self.voice.speaking)
        self.voice.stop_speaking()
        self.assertFalse(self.voice.speaking)
        self.assertEqual(self.calls("spd-say")[-1]["argv"], ["-C"])


class StopPhraseTest(unittest.TestCase):
    def test_only_stop_or_stop_echo_on_its_own(self):
        for said in ("stop", "Stop.", "STOP ECHO!", " stop, echo "):
            self.assertTrue(voice.is_stop_command(said), said)
        for said in ("stop the timer", "don't stop", "echo", "", "stop echo please"):
            self.assertFalse(voice.is_stop_command(said), said)


class SpeechCatalogueTest(unittest.TestCase):
    def test_the_shipped_catalogue_pins_the_whisper_model(self):
        path = Path(__file__).resolve().parents[1] / "catalogue.json"
        speech = catalogue.load(path).speech
        self.assertEqual(speech.file, "ggml-base.bin")
        self.assertEqual(speech.licence, "MIT")
        self.assertTrue(speech.url.startswith("https://huggingface.co/ggerganov/whisper.cpp/resolve/"))
        self.assertEqual(len(speech.sha256), 64)


if __name__ == "__main__":
    unittest.main()
