"""Screen help (E21): a question about one window the person picks (ARCHITECTURE section 13, phase 4).

Every capture goes through xdg-desktop-portal's Screenshot with interactive=true, so KDE asks
"Allow ECHO to take a screenshot?" each time; consent is never cached and nothing bypasses the
portal. The portal hands back a file: ECHO opens it, deletes it at once and keeps the bytes in
memory only. Then it asks AT-SPI which windows are on screen and refuses the shot (the bytes are
zeroed) when one is sensitive: System Settings, password managers, KWallet, polkit prompts,
banking or password pages (ARCHITECTURE section 9). AT-SPI only lists Qt windows while the
session's accessibility switch is on; when ECHO cannot tell which window was picked, it refuses
while a sensitive program is running at all.

python3-gobject (Gio) and pyatspi are imported only when used: the tests and CI need neither.
"""
import os
import re
import secrets
import stat
import time
from dataclasses import dataclass, field
from pathlib import Path
from urllib.parse import unquote, urlparse

from .guardian import is_sensitive_app

PORTAL = "org.freedesktop.portal.Desktop"
PORTAL_PATH = "/org/freedesktop/portal/desktop"
SCREENSHOT_IFACE = "org.freedesktop.portal.Screenshot"
REQUEST_IFACE = "org.freedesktop.portal.Request"
PORTAL_TIMEOUT = 300.0      # seconds the person has to answer KDE's dialog
SHOT_LIMIT = 64_000_000     # bytes of a screenshot file (a 4K PNG is well under)
SUCCESS, CANCELLED = 0, 1   # org.freedesktop.portal.Request::Response codes (2 = other error)

# Programs and app ids ECHO never looks at (searched in the AT-SPI application name, the
# process name and the .desktop id), on top of Guardian's sensitive apps (guardian.py).
SENSITIVE_APPS = re.compile(
    r"system ?settings|\bkcm|kinfocenter|kwallet|keepass|bitwarden|1password|onepassword|"
    r"proton[ ._-]?pass|seahorse|gnome-keyring|gcr-prompter|polkit|ksshaskpass|secretprompter",
    re.I)
# Window titles that look like banking or password pages, or System Settings itself.
SENSITIVE_TITLES = re.compile(
    r"\bbank(?:ing)?\b|\bpasswords?\b|\bpasskeys?\b|\bpassphrase\b|\bpin code\b|two[- ]factor|"
    r"\b2fa\b|one[- ]time (?:code|password)|verification code|credit card|card details|"
    r"\bpaypal\b|\bwallet\b|\bvault\b|keepass|bitwarden|1password|proton pass|system settings|"
    r"authentication required|unlock (?:the )?keyring",
    re.I)
# Process names (/proc/<pid>/comm, 15 characters at most) of sensitive programs with a window.
# Polkit agents and keyring daemons run all session long without one, so they are not here.
SENSITIVE_PROGRAMS = frozenset({
    "systemsettings", "kcmshell6", "kcmshell5", "kinfocenter", "kwalletmanager5",
    "kwalletmanager6", "keepassxc", "keepass", "keepass2", "bitwarden", "1password",
    "proton-pass", "proton pass", "seahorse", "gcr-prompter", "ksecretprompter",
})
TEXT_CHARS, TEXT_NODES, TEXT_DEPTH, TEXT_SECONDS = 6000, 2000, 30, 2.0
REFUSED = ("ECHO does not look at System Settings, password managers, KWallet or banking and "
           "password pages, so the screenshot was thrown away.")


class ScreenError(Exception):
    """The screen cannot be looked at; the message says why in plain words."""


class Cancelled(ScreenError):
    """The person said no in KDE's dialog (or pressed Stop): nothing was captured."""


class Refused(ScreenError):
    """A sensitive window was on screen: the screenshot was thrown away."""


@dataclass(frozen=True)
class Window:
    """A top-level window AT-SPI shows: its application, process name and title."""
    app: str
    program: str
    title: str
    active: bool
    pid: int = 0
    accessible: object = field(default=None, compare=False, repr=False)


@dataclass(frozen=True)
class Shot:
    data: bytes
    window: object = None  # the active Window (not ECHO's own), or None when unknown


def is_sensitive(app_id, title=""):
    """True for System Settings and its modules, password managers, KWallet, keyrings, polkit
    agents (by app id or program name), and titles that look like banking or password pages."""
    app_id = app_id or ""
    return (bool(SENSITIVE_APPS.search(app_id)) or is_sensitive_app(app_id)
            or bool(SENSITIVE_TITLES.search(title or "")))


def refusal(windows, programs, own_pid=None):
    """The plain sentence refusing a shot, or "" when it may be used.

    windows: Window list from AT-SPI; programs: process names running now."""
    own_pid = os.getpid() if own_pid is None else own_pid
    for w in windows:
        if is_sensitive(w.app, w.title) or is_sensitive(w.program):
            what = w.title or w.app or w.program
            return f"ECHO will not look at “{what}”. {REFUSED}"
    if not any(w.active and w.pid != own_pid for w in windows):
        # Which window was picked is unknown (AT-SPI off, or ECHO itself in front): refuse
        # while any sensitive program is running, since it may be in the picture.
        for name in sorted(programs):
            if name.lower() in SENSITIVE_PROGRAMS:
                return (f"ECHO cannot tell which window you picked, and {name} is open. "
                        f"Close it and ask again. {REFUSED}")
    return ""


def take_file(uri, limit=SHOT_LIMIT):
    """Open the portal's file, delete it at once and return its bytes (a bytearray, so a refused
    shot can be zeroed). Only a regular file of this user is read or deleted, never a link."""
    parsed = urlparse(uri or "")
    if parsed.scheme != "file" or parsed.netloc not in ("", "localhost"):
        raise ScreenError("The screenshot portal did not hand back a file.")
    path = unquote(parsed.path)
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC | os.O_NONBLOCK)
    except OSError as e:
        raise ScreenError(f"cannot read the screenshot: {e.strerror or e}") from None
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid():
            raise ScreenError("The screenshot portal handed back something that is not a picture.")
        os.unlink(path)  # gone from the disk now; the open descriptor still reads it
        if info.st_size > limit:
            raise ScreenError("The screenshot is too large.")
        data = bytearray(info.st_size)
        with os.fdopen(fd, "rb", closefd=False) as f:
            got = f.readinto(data)
        return data[:got] if got != len(data) else data
    finally:
        os.close(fd)


def capture(portal=None, windows=None, programs=None, cancelled=lambda: False):
    """Ask KDE for a screenshot (the person picks and allows it each time) and return a Shot.

    Raises Cancelled, Refused or ScreenError. portal, windows and programs are the D-Bus,
    AT-SPI and /proc lookups, replaced in tests."""
    portal = portal or portal_screenshot
    windows = windows or visible_windows
    programs = programs or running_programs
    response, results = portal(cancelled)
    if response == CANCELLED:
        raise Cancelled("Screen help cancelled: nothing was captured.")
    if response != SUCCESS:
        raise ScreenError("The screenshot did not work.")
    data = take_file(results.get("uri", ""))
    try:
        seen = windows()
        reason = refusal(seen, programs())
    except Exception:
        data[:] = bytes(len(data))
        raise
    if reason:
        data[:] = bytes(len(data))  # the picture is dropped, not kept for later
        raise Refused(reason)
    own = os.getpid()
    window = next((w for w in seen if w.active and w.pid != own), None)
    return Shot(bytes(data), window)


# --- the session: D-Bus portal, AT-SPI, /proc ----------------------------------------------------
def portal_screenshot(cancelled=lambda: False, timeout=PORTAL_TIMEOUT):
    """(response, results) of one interactive org.freedesktop.portal.Screenshot request, on a
    private session-bus connection and a main context of this (worker) thread."""
    try:
        from gi.repository import Gio, GLib
    except ImportError:
        raise ScreenError("Screen help needs python3-gobject, which is not installed.") from None
    context = GLib.MainContext.new()
    context.push_thread_default()
    bus = None
    try:
        address = Gio.dbus_address_get_for_bus_sync(Gio.BusType.SESSION, None)
        bus = Gio.DBusConnection.new_for_address_sync(
            address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT
            | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
        token = "echo_" + secrets.token_hex(8)
        sender = bus.get_unique_name().lstrip(":").replace(".", "_")
        handle = f"{PORTAL_PATH}/request/{sender}/{token}"
        got = []

        def subscribe(path):  # before the call, so a quick answer is not missed
            return bus.signal_subscribe(PORTAL, REQUEST_IFACE, "Response", path, None,
                                        Gio.DBusSignalFlags.NONE,
                                        lambda *args: got.append(args[5].unpack()))

        subscribe(handle)
        options = {"handle_token": GLib.Variant("s", token),
                   "interactive": GLib.Variant("b", True), "modal": GLib.Variant("b", True)}
        reply = bus.call_sync(PORTAL, PORTAL_PATH, SCREENSHOT_IFACE, "Screenshot",
                              GLib.Variant("(sa{sv})", ("", options)), GLib.VariantType("(o)"),
                              Gio.DBusCallFlags.NONE, 30_000, None)
        if reply.unpack()[0] != handle:  # an older portal chose its own path
            handle = reply.unpack()[0]
            subscribe(handle)
        tick = GLib.timeout_source_new(250)  # wake up to notice Stop and the time limit
        tick.set_callback(lambda *_: True)
        tick.attach(context)
        deadline = time.monotonic() + timeout
        try:
            while not got:
                if cancelled() or time.monotonic() > deadline:
                    try:
                        bus.call_sync(PORTAL, handle, REQUEST_IFACE, "Close", None, None,
                                      Gio.DBusCallFlags.NONE, 5_000, None)
                    except GLib.Error:
                        pass
                    return CANCELLED, {}
                context.iteration(True)
        finally:
            tick.destroy()
        response, results = got[0]
        return response, dict(results)
    except GLib.Error as e:
        raise ScreenError(f"The screenshot portal did not answer: {e.message}") from None
    finally:
        if bus is not None:
            try:
                bus.close_sync(None)
            except GLib.Error:
                pass
        context.pop_thread_default()


def _program(pid):
    try:
        return Path(f"/proc/{int(pid)}/comm").read_text().strip()
    except (OSError, ValueError):
        return ""


def running_programs():
    """Process names of everything running now."""
    names = set()
    for entry in os.scandir("/proc"):
        if entry.name.isdigit() and (name := _program(entry.name)):
            names.add(name)
    return names


def visible_windows():
    """Top-level windows AT-SPI reports as showing ([] without pyatspi or the a11y bus)."""
    try:
        import pyatspi
    except ImportError:
        return []
    found = []
    try:
        apps = list(pyatspi.Registry.getDesktop(0))
    except Exception:  # noqa: BLE001  no accessibility bus: nothing identified
        return []
    for app in apps:
        try:
            if app is None:
                continue
            pid = app.get_process_id()
            app_name, program = app.name or "", _program(pid)
            for frame in app:
                if frame is None:
                    continue
                state = frame.getState()
                if not state.contains(pyatspi.STATE_SHOWING):
                    continue
                found.append(Window(app_name, program, frame.name or "",
                                    state.contains(pyatspi.STATE_ACTIVE), pid, frame))
        except Exception:  # noqa: BLE001  an application that quit while being listed
            continue
    return found


def window_text(window, max_chars=TEXT_CHARS, max_nodes=TEXT_NODES, max_depth=TEXT_DEPTH,
                seconds=TEXT_SECONDS, clock=time.monotonic):
    """Labels and text in window's accessible tree, for a model without the picture add-on:
    bounded in characters, nodes, depth and time; password fields are skipped."""
    root = getattr(window, "accessible", None)
    if root is None:
        return ""
    deadline = clock() + seconds
    lines, size, visited = [], 0, 0
    stack = [(root, 0)]
    while stack and size < max_chars and visited < max_nodes and clock() < deadline:
        node, depth = stack.pop()
        visited += 1
        try:
            if node.getRoleName() == "password text":
                continue
            for text in (node.name or "", _text_of(node)):
                text = " ".join(text.split())
                if text and (not lines or lines[-1] != text):
                    lines.append(text)
                    size += len(text) + 1
            if depth < max_depth:
                children = [node.getChildAtIndex(i) for i in range(min(node.childCount, max_nodes))]
                stack.extend((c, depth + 1) for c in reversed(children) if c is not None)
        except Exception:  # noqa: BLE001  a node that went away while being read
            continue
    return "\n".join(lines)[:max_chars]


def _text_of(node):
    try:
        text = node.queryText()
    except (NotImplementedError, AttributeError):
        return ""
    return text.getText(0, min(text.characterCount, TEXT_CHARS)) or ""
