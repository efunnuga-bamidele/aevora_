"""llama-server as a child process (docs/echo-native/ARCHITECTURE.md section 3).

The server listens on 127.0.0.1 on a free port and accepts only requests carrying a key made
for this run. The key is passed in a private file, not on the command line, so other local
users cannot read it from the process list.
"""
import glob
import http.client
import json
import os
import secrets
import socket
import subprocess
import threading
import time
from pathlib import Path

from . import paths
from .sse import chunk_text, iter_chat_chunks

SERVER_BIN = "/usr/libexec/aevora/echo-llama-server"
HOST = "127.0.0.1"


class EngineError(Exception):
    """The engine could not start or answer."""


def physical_cores():
    """Physical cores (llama.cpp runs best with one thread per core, not per hyper-thread)."""
    cores = {Path(p).read_text().strip()
             for p in glob.glob("/sys/devices/system/cpu/cpu[0-9]*/topology/core_cpus_list")}
    return len(cores) or max(1, (os.cpu_count() or 2) // 2)


def free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind((HOST, 0))
        return s.getsockname()[1]


class Engine:
    """One resident model, started on demand and stopped on request or after idling."""

    def __init__(self, server_bin=None, context=4096, threads=None, health_timeout=180.0,
                 stop_grace=2.0, idle_seconds=600.0, log_path=None, clock=time.monotonic,
                 free_after=3.0):
        self.server_bin = server_bin or os.environ.get("AEVORA_ECHO_SERVER", SERVER_BIN)
        self.context = context
        self.threads = threads or physical_cores()
        self.health_timeout = health_timeout
        self.stop_grace = stop_grace
        self.idle_seconds = idle_seconds
        self.log_path = log_path
        self.clock = clock
        self.free_after = free_after  # E18: seconds after Stop before a still-busy server is restarted
        self.model_path = None
        self.mmproj_path = None  # E17: the picture add-on (multimodal projector), if loaded
        self.port = None
        self.last_timings = None
        self.last_used = None
        self._token = None
        self._key_file = None
        self._proc = None
        self._lock = threading.RLock()
        self._conn = None
        self._cancelled = threading.Event()
        self._generation = 0  # E18: counts answers, so a Stop's late restart spares the next one

    # --- lifecycle ---------------------------------------------------------------------
    @property
    def running(self):
        return self._proc is not None and self._proc.poll() is None

    def start(self, model_path, mmproj=None):
        """Start the server for model_path, with the picture add-on mmproj if given (E17).

        A no-op if it already serves that model with that add-on."""
        model_path = str(model_path)
        mmproj = str(mmproj) if mmproj else None
        with self._lock:
            if self.running and self.model_path == model_path and self.mmproj_path == mmproj:
                return
            self.stop()
            self._token = secrets.token_urlsafe(32)
            self._key_file = self._write_key(self._token)
            self.port = free_port()
            args = [self.server_bin, "-m", model_path, "--host", HOST, "--port", str(self.port),
                    "--api-key-file", str(self._key_file), "-c", str(self.context),
                    "-t", str(self.threads), "--no-webui", "--offline"]
            if mmproj:
                args += ["--mmproj", mmproj]
            log = open(self.log_path, "ab") if self.log_path else subprocess.DEVNULL
            try:
                self._proc = subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=log,
                                              stderr=log, start_new_session=True)
            except OSError as e:
                self._remove_key()
                raise EngineError(f"cannot start the engine: {e}") from e
            finally:
                if log is not subprocess.DEVNULL:
                    log.close()
            self.model_path, self.mmproj_path = model_path, mmproj
            try:
                self._wait_healthy()
            except EngineError:
                self.stop()
                raise
            self.last_used = self.clock()

    def _write_key(self, token):
        directory = paths.runtime_dir()
        directory.mkdir(parents=True, exist_ok=True, mode=0o700)
        os.chmod(directory, 0o700)
        key_file = directory / f"engine-{os.getpid()}.key"
        fd = os.open(key_file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write(token + "\n")
        return key_file

    def _remove_key(self):
        if self._key_file is not None:
            try:
                self._key_file.unlink()
            except FileNotFoundError:
                pass
            self._key_file = None

    def _wait_healthy(self):
        deadline = time.monotonic() + self.health_timeout
        while time.monotonic() < deadline:
            code = self._proc.poll()
            if code is not None:
                raise EngineError(f"the engine stopped while loading the model (exit code {code})")
            try:
                status, _ = self._request("GET", "/health", timeout=2)
                if status == 200:
                    return
            except OSError:
                pass  # not listening yet
            time.sleep(0.1)
        raise EngineError("the engine did not become ready in time")

    def stop(self):
        """Cancel any answer, ask the server to exit, and kill it after the grace period."""
        with self._lock:
            self.cancel()
            proc, self._proc = self._proc, None
            if proc is not None and proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(self.stop_grace)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
            self._remove_key()
            self.model_path = self.mmproj_path = None
            self.port = None
            self._token = None

    def stop_if_idle(self):
        """Give the model's memory back after idle_seconds without a question. True if stopped."""
        with self._lock:
            if self.running and self._conn is None and self.last_used is not None \
                    and self.clock() - self.last_used >= self.idle_seconds:
                self.stop()
                return True
            return False

    # --- requests ----------------------------------------------------------------------
    def _request(self, method, path, timeout, headers=None):
        conn = http.client.HTTPConnection(HOST, self.port, timeout=timeout)
        try:
            conn.request(method, path, headers=headers or {})
            response = conn.getresponse()
            return response.status, response.read()
        finally:
            conn.close()

    def stream_chat(self, messages, max_tokens=None, temperature=None):
        """Yield the answer's text pieces as they arrive. Ends quietly after cancel()."""
        with self._lock:  # never between a Stop's busy check and its restart
            if not self.running:
                raise EngineError("the engine is not running")
            self._generation += 1
        body = {"messages": messages, "stream": True}
        if max_tokens is not None:
            body["max_tokens"] = max_tokens
        if temperature is not None:
            body["temperature"] = temperature
        self._cancelled.clear()
        self.last_timings = None
        conn = http.client.HTTPConnection(HOST, self.port, timeout=300)
        self._conn = conn
        try:
            try:
                conn.request("POST", "/v1/chat/completions", body=json.dumps(body).encode(),
                             headers={"Content-Type": "application/json",
                                      "Accept": "text/event-stream",
                                      "Authorization": f"Bearer {self._token}"})
                response = conn.getresponse()
                if response.status != 200:
                    detail = response.read(2000).decode("utf-8", "replace")
                    raise EngineError(f"the engine refused the question (HTTP {response.status}): {detail}")
                for chunk in iter_chat_chunks(response):
                    if "timings" in chunk:
                        self.last_timings = chunk["timings"]
                    text = chunk_text(chunk)
                    if text:
                        yield text
            except (OSError, http.client.HTTPException, ValueError):
                if self._cancelled.is_set():
                    return
                raise
        finally:
            self._conn = None
            conn.close()
            self.last_used = self.clock()

    def cancel(self):
        """Stop the current answer: closing the stream makes llama-server stop generating."""
        conn = self._conn
        if conn is not None:
            self._cancelled.set()
            sock = conn.sock
            if sock is not None:
                try:
                    sock.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass
            # E18: Stop frees the engine within 3 s: a server still generating then is restarted.
            # A newer answer started meanwhile keeps the server: its own work makes /slots busy.
            threading.Thread(target=self._free_after_cancel, args=(self._proc, self._generation),
                             daemon=True).start()

    def _free_after_cancel(self, proc, generation):
        time.sleep(self.free_after)
        with self._lock:
            if proc is None or self._proc is not proc or not self.running \
                    or self._generation != generation or not self._busy():
                return
            model, mmproj = self.model_path, self.mmproj_path
            self.stop()
            try:
                self.start(model, mmproj)
            except EngineError:
                pass  # the next question starts it again and reports the error

    def _busy(self):
        """True while llama-server still works on a request (its /slots page), or cannot say."""
        try:
            status, body = self._request("GET", "/slots", timeout=1,
                                         headers={"Authorization": f"Bearer {self._token}"})
        except OSError:
            return True  # too busy to answer
        if status != 200:
            return False  # slots page turned off: nothing to go on
        try:
            return any(slot.get("is_processing") for slot in json.loads(body))
        except (ValueError, AttributeError):
            return False
