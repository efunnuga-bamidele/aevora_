"""ECHO's companion on the desktop (E24, ARCHITECTURE section 13 phase 4). No Qt here.

The companion is its own small process (aevora-echo-pet), so it never blocks the chat window.
ECHO tells it how it is doing over a second Unix socket in the same private runtime folder as the
one-window hand-over ($XDG_RUNTIME_DIR/aevora-echo, mode 0700): pet.sock, which the companion
listens on. One connection carries one JSON line {"state": NAME}; NAME is one of STATES and
nothing else, so no chat text can ever travel this way. The companion's own lock is pet.lock.

Its settings live in ECHO's settings.json under "pet": {"enabled", "companion", "held"}. Both
processes write that key, each from a fresh read (library.Settings.set reads the file first).
"""
import json
import os
import re
import shutil
from dataclasses import asdict, dataclass
from pathlib import Path

from . import handoff, paths
from .library import Settings

MOODS = ("idle", "listening", "thinking", "speaking")  # ECHO's own state, mirrored
COMMANDS = ("hold", "show", "refresh", "quit")         # refresh: read settings.json again
STATES = MOODS + COMMANDS
SLEEP_AFTER = 10 * 60  # seconds of idle before the companion falls asleep
DEFAULT_COMPANION = "dele-aevora"  # ECHO's avatar (its icon is made from it)
SHEETS = frozenset({"pet", "pet-activities", "pet-role-activities"})  # not characters
INSTALLED_COMPANIONS = Path("/usr/share/aevora/echo/companions")
AUTOSTART_NAME = "org.aevora.echo-pet.desktop"
AUTOSTART_MARK = "X-Aevora-Echo-Pet=true"  # only a file with this line is ours to remove
PROGRAM = "aevora-echo-pet"


# --- the socket ------------------------------------------------------------------------------
def socket_path():
    return handoff._private_dir() / "pet.sock"


def lock_path():
    return handoff._private_dir() / "pet.lock"


def encode(state):
    if state not in STATES:
        raise ValueError(f"not a companion state: {state!r}")
    return (json.dumps({"state": state}) + "\n").encode("utf-8")


def decode(data):
    """The state in one message, None for anything else (unknown names, extra keys, text)."""
    try:
        message = json.loads(data.decode("utf-8"))
    except (UnicodeDecodeError, ValueError):
        return None
    if not isinstance(message, dict) or set(message) != {"state"}:
        return None
    state = message["state"]
    return state if isinstance(state, str) and state in STATES else None


def push(state, path=None, timeout=0.5):
    """Tell the companion STATE. False when it is not running (nothing listens): not an error."""
    import socket
    data = encode(state)
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(timeout)
            s.connect(str(path or socket_path()))
            s.sendall(data)
            s.shutdown(socket.SHUT_WR)
            return s.recv(16) == b"ok\n"
    except OSError:
        return False


def listen(on_state, path=None):
    """The companion's listener: on_state(STATE) on its own thread for every valid message."""
    return handoff.Listener(path or socket_path(), on_state, decode=decode)


# --- what the companion is doing --------------------------------------------------------------
class Activity:
    """ECHO's mood, or "sleeping" once it has been idle for SLEEP_AFTER seconds."""

    def __init__(self, now):
        self.mood, self.since = "idle", now

    def apply(self, mood, now):
        if mood not in MOODS:
            raise ValueError(f"not a mood: {mood!r}")
        self.mood, self.since = mood, now

    def current(self, now):
        return "sleeping" if self.mood == "idle" and now - self.since >= SLEEP_AFTER else self.mood


# --- companions and settings ------------------------------------------------------------------
def companions_dir():
    """The repository's art when run from it, else the installed copy (build.sh)."""
    source = Path(__file__).resolve().parents[1] / "companions"
    return source if source.is_dir() else INSTALLED_COMPANIONS


def companions(directory=None):
    """The characters' names (file names without .png), sorted; the pet sheets are left out."""
    directory = Path(directory or companions_dir())
    try:
        names = [p.stem for p in directory.iterdir() if p.suffix == ".png" and p.is_file()]
    except FileNotFoundError:
        return []
    return sorted(n for n in names if n not in SHEETS)


def label(name):
    return name.replace("-", " ").title()


@dataclass(frozen=True)
class PetSettings:
    enabled: bool = False  # off by default
    companion: str = DEFAULT_COMPANION
    held: bool = False


def load(settings_path, directory=None):
    """The saved settings, read afresh (the other process may have written them)."""
    saved = Settings(Path(settings_path)).get("pet") or {}
    if not isinstance(saved, dict):
        saved = {}
    known = companions(directory)
    companion = saved.get("companion")
    if companion not in known:
        companion = DEFAULT_COMPANION if DEFAULT_COMPANION in known or not known else known[0]
    return PetSettings(enabled=saved.get("enabled") is True, companion=companion,
                       held=saved.get("held") is True)


def update(settings_path, directory=None, **changes):
    """Change some of enabled, companion, held; ValueError for an unknown companion."""
    if "companion" in changes and changes["companion"] not in companions(directory):
        raise ValueError(f"no such companion: {changes['companion']!r}")
    for key in ("enabled", "held"):
        if key in changes:
            changes[key] = bool(changes[key])
    current = asdict(load(settings_path, directory))
    unknown = set(changes) - set(current)
    if unknown:
        raise ValueError(f"not a companion setting: {', '.join(sorted(unknown))}")
    settings = Settings(Path(settings_path))
    new = PetSettings(**(current | changes))
    settings.set(pet=asdict(new))
    return new


# --- starting it, and at login ------------------------------------------------------------------
def launch_command(program=PROGRAM, which=shutil.which):
    """In its own systemd scope when systemd-run is there, so it outlives ECHO's window."""
    if which("systemd-run"):
        return ["systemd-run", "--user", "--scope", "--quiet", "--collect", program]
    return [program]


def autostart_path():
    value = os.environ.get("XDG_CONFIG_HOME", "")
    base = Path(value) if os.path.isabs(value) else Path.home() / ".config"
    return base / "autostart" / AUTOSTART_NAME


AUTOSTART = f"""[Desktop Entry]
Type=Application
Name=ECHO companion
Comment=ECHO's companion on the desktop. Turn it off in ECHO, Settings.
Exec={PROGRAM}
Icon=org.aevora.echo
NoDisplay=true
X-KDE-autostart-phase=2
{AUTOSTART_MARK}
"""


def write_autostart(path=None):
    path = Path(path or autostart_path())
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(AUTOSTART, encoding="utf-8")
    os.replace(tmp, path)
    return path


def remove_autostart(path=None):
    """Remove ECHO's autostart entry; a file the person wrote under that name is left alone."""
    path = Path(path or autostart_path())
    try:
        if AUTOSTART_MARK in path.read_text(encoding="utf-8").splitlines():
            path.unlink()
            return True
    except (FileNotFoundError, UnicodeDecodeError):
        pass
    return False


# --- "hold", typed or spoken ------------------------------------------------------------------
_TARGET = r"(?: (?:the |my |your )?(?:pet|companion))"
_HOLD = re.compile(r"(?:please )?(?:"
                   r"(?:(?:echo|pet|companion),? )?hold" + _TARGET + r"?"
                   r"|hide" + _TARGET +
                   r")(?: please)?")


def is_hold_command(text):
    """True for "hold", "pet hold", "hold the pet", "hide the pet", "hide the companion" and the
    like (any case, punctuation around it ignored); "hold on, …" is an ordinary message."""
    t = re.sub(r"\s+", " ", text.strip().lower()).strip(" .!?")
    return bool(_HOLD.fullmatch(t))
