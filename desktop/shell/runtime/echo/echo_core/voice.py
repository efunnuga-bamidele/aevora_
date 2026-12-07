"""Voice (E16): push-to-talk speech to text and read aloud, Qt-free.

Recording is PipeWire's pw-record (16 kHz mono WAV in the private runtime directory, 0600, at
most 30 s), the transcript comes from whisper.cpp's whisper-cli (built into the image, CPU only,
offline) and is deleted with the recording. Reading aloud is speech-dispatcher's spd-say. Every
program runs from an argv list, never through a shell, and with a time limit.
"""
import os
import re
import shutil
import signal
import subprocess
import threading
import uuid

from . import paths

RECORD_BIN = "pw-record"
WHISPER_BIN = "/usr/libexec/aevora/echo-whisper-cli"
SAY_BIN = "spd-say"
MAX_SECONDS = 30
TRANSCRIBE_TIMEOUT = 120
SPEAK_LIMIT = 20000  # characters read aloud from one answer
STOP_PHRASES = frozenset({"stop", "stop echo"})
_NOISE = re.compile(r"\[[^\]]*\]|\([^)]*\)")  # whisper's [BLANK_AUDIO], (music) and the like


class VoiceError(Exception):
    """Recording, transcribing or speaking failed; the message is shown as it is."""


def is_stop_command(transcript):
    """True when everything said was "stop" or "stop ECHO" (any case, punctuation ignored)."""
    words = re.sub(r"[^\w\s]", " ", transcript.lower()).split()
    return " ".join(words) in STOP_PHRASES


def clean_transcript(text):
    return " ".join(_NOISE.sub(" ", text).split())


def speakable(text):
    """Markdown answer as plain text for the speech synthesiser."""
    text = re.sub(r"```.*?```", " ", text, flags=re.S)
    text = re.sub(r"[*_`#>|]+", " ", text)
    return " ".join(text.split())[:SPEAK_LIMIT]


class Voice:
    def __init__(self, record_bin=RECORD_BIN, whisper_bin=None, say_bin=SAY_BIN, threads=4,
                 max_seconds=MAX_SECONDS, directory=None):
        self.record_bin = record_bin
        self.whisper_bin = whisper_bin or os.environ.get("AEVORA_ECHO_WHISPER", WHISPER_BIN)
        self.say_bin = say_bin
        self.threads = threads
        self.max_seconds = max_seconds
        self.directory = directory
        self._say = None
        self._lock = threading.Lock()

    def available(self):
        """What is missing for push-to-talk ("" when nothing is)."""
        if not shutil.which(self.record_bin):
            return "Recording needs pw-record (PipeWire)."
        if not (os.path.isfile(self.whisper_bin) and os.access(self.whisper_bin, os.X_OK)):
            return "Speech to text is not installed (echo-whisper-cli)."
        return ""

    # --- speech to text ----------------------------------------------------------------
    def _new_wav(self):
        directory = self.directory or paths.runtime_dir()
        directory.mkdir(parents=True, exist_ok=True, mode=0o700)
        os.chmod(directory, 0o700)
        wav = directory / f"voice-{uuid.uuid4().hex}.wav"
        os.close(os.open(wav, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600))
        return wav

    def listen(self, model, stop_event):
        """Record until stop_event is set (or max_seconds pass), then return the transcript.

        The recording is deleted whatever happens.
        """
        wav = self._new_wav()
        try:
            self._record(wav, stop_event)
            if wav.stat().st_size <= 44:  # a WAV header and no sound
                return ""
            return self.transcribe(wav, model)
        finally:
            wav.unlink(missing_ok=True)

    def _record(self, wav, stop_event):
        argv = [self.record_bin, "--rate", "16000", "--channels", "1", "--format", "s16", str(wav)]
        try:
            proc = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                    stderr=subprocess.PIPE, start_new_session=True)
        except OSError as e:
            raise VoiceError(f"cannot record: {e}") from e
        stop_event.wait(self.max_seconds)
        if proc.poll() is None:
            proc.send_signal(signal.SIGINT)  # pw-record finishes the WAV header on SIGINT
            try:
                proc.wait(3)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
        elif proc.returncode != 0:
            raise VoiceError(f"recording failed: {proc.stderr.read(500).decode('utf-8', 'replace').strip()}")
        proc.stderr.close()

    def transcribe(self, wav, model):
        argv = [self.whisper_bin, "-m", str(model), "-f", str(wav), "-l", "auto", "-t", str(self.threads),
                "-nt", "-np"]
        try:
            done = subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True,
                                  timeout=TRANSCRIBE_TIMEOUT)
        except subprocess.TimeoutExpired as e:
            raise VoiceError("speech to text took too long") from e
        except OSError as e:
            raise VoiceError(f"cannot run speech to text: {e}") from e
        if done.returncode != 0:
            raise VoiceError(f"speech to text failed (exit code {done.returncode})")
        return clean_transcript(done.stdout.decode("utf-8", "replace"))

    # --- read aloud --------------------------------------------------------------------
    @property
    def speaking(self):
        return self._say is not None and self._say.poll() is None

    def say(self, text):
        """Start reading text aloud (replacing anything ECHO is reading); returns at once."""
        text = speakable(text)
        if not text:
            return
        self.stop_speaking()
        # "--": an answer that starts with "-" is read, never taken as an option.
        argv = [self.say_bin, "-w", "--", text]
        with self._lock:
            try:
                self._say = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                             stderr=subprocess.DEVNULL, start_new_session=True)
            except OSError as e:
                raise VoiceError(f"cannot read aloud (speech-dispatcher): {e}") from e

    def stop_speaking(self):
        """Stop ECHO's reading: end its spd-say and cancel what speech-dispatcher still has."""
        with self._lock:
            proc, self._say = self._say, None
        if proc is None or proc.poll() is not None:
            return
        proc.terminate()
        try:
            proc.wait(2)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
        try:
            subprocess.run([self.say_bin, "-C"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL, timeout=5, check=False)
        except (OSError, subprocess.TimeoutExpired):
            pass
