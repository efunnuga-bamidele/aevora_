"""One ECHO window per person: a second start hands its question to the window already open.

  aevora-echo-native                 open ECHO (or bring the open window forward)
  aevora-echo-native --ask TEXT      the same, with TEXT in the composer (Home, the browser's
                                     ECHO side panel); TEXT is one argument and only ever data

The first ECHO holds a lock file and listens on a Unix socket, both in the person's private
runtime folder ($XDG_RUNTIME_DIR/aevora-echo, mode 0700). A later start finds the lock taken,
sends {"ask": TEXT or null} as one JSON line and exits. No Qt here, so it is unit-tested alone.
"""
import fcntl
import json
import os
import socket
import threading
import time

from echo_core import paths

QUESTION_LIMIT = 2000  # characters, as aevora-home keeps from an aevora-echo: link
MESSAGE_LIMIT = 64 * 1024  # bytes read from one connection


def parse_args(argv):
    """The question in [--ask TEXT], None for no arguments; ValueError for anything else.

    Parsed by hand: TEXT may itself look like an option ("-n", "--help") and is taken whole.
    """
    if not argv:
        return None
    if len(argv) == 2 and argv[0] == "--ask":
        return argv[1][:QUESTION_LIMIT]
    raise ValueError("usage: aevora-echo-native [--ask TEXT]")


def _private_dir():
    directory = paths.runtime_dir()
    directory.mkdir(parents=True, exist_ok=True, mode=0o700)
    os.chmod(directory, 0o700)
    return directory


def lock_path():
    return _private_dir() / "window.lock"


def socket_path():
    return _private_dir() / "window.sock"


def claim(path):
    """The open lock file if this is the first ECHO (keep it open while running), else None."""
    fd = os.open(path, os.O_RDWR | os.O_CREAT | os.O_CLOEXEC, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        os.close(fd)
        return None
    return fd


def encode(question):
    return (json.dumps({"ask": question}) + "\n").encode("utf-8")


def decode(data):
    """The question in one message ("" to just bring the window forward), None if malformed."""
    try:
        message = json.loads(data.decode("utf-8"))
    except (UnicodeDecodeError, ValueError):
        return None
    if not isinstance(message, dict) or set(message) != {"ask"}:
        return None
    question = message["ask"]
    if question is None:
        return ""
    return question[:QUESTION_LIMIT] if isinstance(question, str) else None


def hand_over(path, question, wait=5.0):
    """Send the question to the ECHO already open. False if it did not answer within WAIT s
    (it may still be starting: the socket appears a moment after the lock)."""
    deadline = time.monotonic() + wait
    while True:
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                s.settimeout(max(deadline - time.monotonic(), 0.1))
                s.connect(str(path))
                s.sendall(encode(question))
                s.shutdown(socket.SHUT_WR)
                return s.recv(16) == b"ok\n"
        except OSError:
            if time.monotonic() >= deadline:
                return False
            time.sleep(0.1)


class Listener:
    """Accepts hand-overs on PATH and calls on_message(question) on its own thread.

    DECODE turns one message into what on_message gets (None: ignored); the companion's
    socket (E24, pet.py) passes its own."""

    def __init__(self, path, on_message, decode=decode):
        self.path = str(path)
        self.on_message = on_message
        self.decode = decode
        try:
            os.unlink(self.path)  # left by an ECHO that did not close cleanly; we hold the lock
        except FileNotFoundError:
            pass
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        old = os.umask(0o177)
        try:
            self.sock.bind(self.path)
        finally:
            os.umask(old)
        self.sock.listen(4)
        self.thread = threading.Thread(target=self._serve, daemon=True)
        self.thread.start()

    def _serve(self):
        while True:
            try:
                conn, _ = self.sock.accept()
            except OSError:
                return  # closed
            with conn:
                conn.settimeout(2)
                data = b""
                try:
                    while len(data) <= MESSAGE_LIMIT:
                        piece = conn.recv(4096)
                        if not piece:
                            break
                        data += piece
                except OSError:
                    continue
                question = self.decode(data) if len(data) <= MESSAGE_LIMIT else None
                if question is None:
                    continue
                try:
                    conn.sendall(b"ok\n")
                except OSError:
                    pass
                self.on_message(question)

    def close(self):
        try:
            self.sock.shutdown(socket.SHUT_RDWR)  # wakes the accept() on the other thread
        except OSError:
            pass
        self.sock.close()
        try:
            os.unlink(self.path)
        except FileNotFoundError:
            pass
