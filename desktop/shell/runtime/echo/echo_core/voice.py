"""Voice (E16): push-to-talk speech to text and read aloud, Qt-free.

Recording is PipeWire's pw-record (16 kHz mono WAV in the private runtime directory, 0600, at
most 30 s), the transcript comes from whisper.cpp's whisper-cli (built into the image, CPU only,
offline) and is deleted with the recording. Reading aloud is speech-dispatcher's spd-say. Every
program runs from an argv list, never through a shell, and with a time limit. pw-record and
whisper-cli end with ECHO: abort() on quit, and the kernel's parent-death signal if ECHO dies.
"""
import ctypes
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
RATE = 16000
TRANSCRIBE_TIMEOUT = 120
SPEAK_LIMIT = 20000  # characters read aloud from one answer
STOP_PHRASES = frozenset({"stop", "stop echo"})
_NOISE = re.compile(r"\[[^\]]*\]|\([^)]*\)")  # whisper's [BLANK_AUDIO], (music) and the like
STOPPED = "Listening was stopped."
_PR_SET_PDEATHSIG = 1
try:  # resolved here: the child, between fork and exec, only makes the call
    _prctl = ctypes.CDLL(None, use_errno=True).prctl
except (OSError, AttributeError):  # not Linux
    _prctl = None


def _die_with_echo():
    """preexec_fn: SIGTERM the program when ECHO (the thread that started it) dies (Linux)."""
    if _prctl is not None:
        _prctl(_PR_SET_PDEATHSIG, signal.SIGTERM)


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
        # The listening under way, for abort(): its stop event, recording and programs.
        self._aborted = False
        self._stop = self._wav = self._recorder = self._whisper = None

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
        with self._lock:
            self._aborted, self._stop, self._wav = False, stop_event, wav
        try:
            self._record(wav, stop_event)
            if wav.stat().st_size <= 44:  # a WAV header and no sound
                return ""
            return self.transcribe(wav, model)
        finally:
            with self._lock:
                self._stop = self._wav = None
            wav.unlink(missing_ok=True)

    def _record(self, wav, stop_event):
        # --sample-count: pw-record stops by itself at the limit, even if ECHO cannot stop it.
        argv = [self.record_bin, "--rate", str(RATE), "--channels", "1", "--format", "s16",
                "--sample-count", str(int(RATE * self.max_seconds)), str(wav)]
        with self._lock:
            if self._aborted:
                raise VoiceError(STOPPED)
            try:
                proc = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                        stderr=subprocess.PIPE, start_new_session=True,
                                        preexec_fn=_die_with_echo)
            except OSError as e:
                raise VoiceError(f"cannot record: {e}") from e
            self._recorder = proc
        try:
            stop_event.wait(self.max_seconds)
            if proc.poll() is None:
                proc.send_signal(signal.SIGINT)  # pw-record finishes the WAV header on SIGINT
                try:
                    proc.wait(3)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
            elif proc.returncode != 0 and not self._aborted:
                raise VoiceError(f"recording failed: {proc.stderr.read(500).decode('utf-8', 'replace').strip()}")
        finally:
            proc.stderr.close()
            with self._lock:
                self._recorder = None
        if self._aborted:
            raise VoiceError(STOPPED)

    def transcribe(self, wav, model):
        argv = [self.whisper_bin, "-m", str(model), "-f", str(wav), "-l", "auto", "-t", str(self.threads),
                "-nt", "-np"]
        with self._lock:
            if self._aborted:
                raise VoiceError(STOPPED)
            try:
                proc = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                        stderr=subprocess.PIPE, preexec_fn=_die_with_echo)
            except OSError as e:
                raise VoiceError(f"cannot run speech to text: {e}") from e
            self._whisper = proc
        try:
            out, _ = proc.communicate(timeout=TRANSCRIBE_TIMEOUT)
        except subprocess.TimeoutExpired as e:
            proc.kill()
            proc.communicate()
            raise VoiceError("speech to text took too long") from e
        finally:
            with self._lock:
                self._whisper = None
        if self._aborted:
            raise VoiceError(STOPPED)
        if proc.returncode != 0:
            raise VoiceError(f"speech to text failed (exit code {proc.returncode})")
        return clean_transcript(out.decode("utf-8", "replace"))

    def abort(self):
        """Quit or Stop: end the recording and the transcription now and delete the recording."""
        with self._lock:
            self._aborted = True
            stop, recorder, whisper, wav = self._stop, self._recorder, self._whisper, self._wav
        if stop is not None:
            stop.set()
        if recorder is not None and recorder.poll() is None:
            recorder.send_signal(signal.SIGINT)
            try:
                recorder.wait(1)
            except subprocess.TimeoutExpired:
                recorder.kill()
                recorder.wait()
        if whisper is not None and whisper.poll() is None:
            whisper.kill()
            whisper.wait()
        if wav is not None:
            wav.unlink(missing_ok=True)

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
