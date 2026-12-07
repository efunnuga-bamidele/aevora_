"""ECHO's companion on the desktop (E24, ARCHITECTURE section 13 phase 4). No Qt here.

The companion is its own small process (aevora-echo-pet), so it never blocks the chat window.
ECHO tells it how it is doing over a second Unix socket in the same private runtime folder as the
one-window hand-over ($XDG_RUNTIME_DIR/aevora-echo, mode 0700): pet.sock, which the companion
listens on. One connection carries one JSON line {"state": NAME}; NAME is one of STATES and
nothing else, so no chat text can ever travel this way. The companion's own lock is pet.lock.

Its settings live in ECHO's settings.json under "pet": {"enabled", "companion", "held", "walk",
"size", "spot_x", "spot_y"}. Both processes write that key, each from a fresh read
(library.Settings.set reads the file first).

It moves like the phone's companion did (PetWalk, PetMotion): now and then it strolls along the
line it stands on, it can be dragged anywhere on its screen, and it remembers where it was put
as fractions of where it can go (0 the left or top edge, 1 the right or bottom one), so the spot
survives another resolution or size. The decisions are made here; the QML only animates them.
"""
import json
import math
import os
import random
import re
import shutil
from dataclasses import asdict, dataclass, fields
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


# --- moving about (the phone's PetWalk and PetMotion) -------------------------------------------
SIZES = (75, 100, 125, 150)  # the avatar's size, percent
EDGE = 24                    # pixels kept clear of the screen's edges where it starts and strolls
WALK_SPEED = 90.0            # pixels a second: a calm stroll
PAUSE = (8.0, 30.0)          # seconds it stays put between strolls
MIN_STROLL = 80.0            # pixels: anything shorter is not worth getting up for


def may_walk(walk, activity, menu_open=False, dragging=False):
    """Only while idle and awake, with walking on, its menu shut and nobody dragging it: it keeps
    still while ECHO listens, thinks or speaks."""
    return bool(walk) and activity == "idle" and not menu_open and not dragging


def pause(rng=random):
    """Seconds to stay put before the next stroll."""
    return rng.uniform(*PAUSE)


def _span(size, screen):
    """How far it can go along one axis and still be wholly on the screen."""
    return max(0.0, float(screen) - float(size))


def clamp(position, size, screen):
    """POSITION (its left or top edge) moved just enough to keep it wholly on the screen."""
    return min(max(float(position), 0.0), _span(size, screen))


def _reach(size, screen):
    """The (low, high) a stroll's target may take along one axis: EDGE pixels clear of the screen's
    edges, or the whole span when the margin does not fit."""
    low, high = EDGE, _span(size, screen) - EDGE
    return (low, high) if high >= low else (0.0, _span(size, screen))


STROLL_TRIES = 8  # draws for a target far enough away before giving up this time


def stroll(x, y, width, height, screen_width, screen_height, rng=random):
    """Where to wander next, anywhere on the screen, and how many seconds the walk takes:
    (target_x, target_y, seconds); None when no target at least MIN_STROLL away turns up (a screen
    with no room, or STROLL_TRIES unlucky draws). X, Y are its left and top edge."""
    x, y = clamp(x, width, screen_width), clamp(y, height, screen_height)
    (x_low, x_high), (y_low, y_high) = _reach(width, screen_width), _reach(height, screen_height)
    for _ in range(STROLL_TRIES):
        target_x = clamp(rng.uniform(x_low, x_high), width, screen_width)
        target_y = clamp(rng.uniform(y_low, y_high), height, screen_height)
        distance = math.hypot(target_x - x, target_y - y)
        if distance >= MIN_STROLL:
            return target_x, target_y, distance / WALK_SPEED
    return None


def to_fraction(position, size, screen):
    """A position as a fraction of where it can go: 0 at the left (top) edge, 1 at the right."""
    span = _span(size, screen)
    return 0.0 if span == 0 else _fraction(float(position) / span, 0.0)


def from_fraction(fraction, size, screen):
    return clamp(_fraction(fraction, 0.0) * _span(size, screen), size, screen)


def home(spot_x, spot_y, width, height, screen_width, screen_height):
    """Where it starts: the remembered spot, or bottom-right, EDGE pixels in from the edges."""
    if spot_x is None or spot_y is None:
        return (clamp(_span(width, screen_width) - EDGE, width, screen_width),
                clamp(_span(height, screen_height) - EDGE, height, screen_height))
    return (from_fraction(spot_x, width, screen_width),
            from_fraction(spot_y, height, screen_height))


def _fraction(value, default=None):
    """VALUE as a fraction from 0 to 1 (anything outside pulled in), else DEFAULT."""
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        return default
    return min(max(float(value), 0.0), 1.0)


@dataclass(frozen=True)
class PetSettings:
    enabled: bool = False  # off by default
    companion: str = DEFAULT_COMPANION
    held: bool = False
    walk: bool = True      # False: it stays put
    size: int = 100        # percent, one of SIZES
    spot_x: float | None = None  # where it was put (to_fraction); None: bottom-right
    spot_y: float | None = None


def load(settings_path, directory=None):
    """The saved settings, read afresh (the other process may have written them)."""
    return _from_saved(Settings(Path(settings_path)).get("pet"), directory)


def _from_saved(saved, directory=None):
    saved = saved or {}
    if not isinstance(saved, dict):
        saved = {}
    known = companions(directory)
    companion = saved.get("companion")
    if companion not in known:
        companion = DEFAULT_COMPANION if DEFAULT_COMPANION in known or not known else known[0]
    size = saved.get("size")
    spot_x, spot_y = _fraction(saved.get("spot_x")), _fraction(saved.get("spot_y"))
    if spot_x is None or spot_y is None:  # half a spot is no spot
        spot_x = spot_y = None
    return PetSettings(enabled=saved.get("enabled") is True, companion=companion,
                       held=saved.get("held") is True, walk=saved.get("walk") is not False,
                       size=size if size in SIZES and not isinstance(size, bool) else 100,
                       spot_x=spot_x, spot_y=spot_y)


def update(settings_path, directory=None, **changes):
    """Change some of the settings; ValueError for an unknown companion, size or spot."""
    if "companion" in changes and changes["companion"] not in companions(directory):
        raise ValueError(f"no such companion: {changes['companion']!r}")
    if "size" in changes and (changes["size"] not in SIZES or isinstance(changes["size"], bool)):
        raise ValueError(f"not a companion size: {changes['size']!r}")
    for key in ("spot_x", "spot_y"):
        if key in changes:
            changes[key] = _fraction(changes[key])
            if changes[key] is None:
                raise ValueError(f"not a spot on the screen: {key}")
    for key in ("enabled", "held", "walk"):
        if key in changes:
            changes[key] = bool(changes[key])
    unknown = set(changes) - {f.name for f in fields(PetSettings)}
    if unknown:
        raise ValueError(f"not a companion setting: {', '.join(sorted(unknown))}")
    # Read, merge and write under the settings lock: ECHO's window and the companion both write
    # this key, and a read outside the lock could put back the other's stale values.
    saved = Settings(Path(settings_path)).update(
        "pet", lambda on_disk: asdict(PetSettings(**(asdict(_from_saved(on_disk, directory)) | changes))))
    return PetSettings(**saved)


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
