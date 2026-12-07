"""Screen help (E21): a question about one window the person picks (ARCHITECTURE section 13, phase 4).

Every capture goes through xdg-desktop-portal's Screenshot with interactive=true, so KDE asks
"Allow ECHO to take a screenshot?" each time; consent is never cached and nothing bypasses the
portal. The portal hands back a file: ECHO opens it, deletes it at once and keeps the bytes in
memory only.

Which windows are showing comes from KWin itself: a one-off, read-only KWin script lists every
window (caption, resourceClass, desktopFileName, minimised, desktop and activity) and hands the
list back over D-Bus to a one-shot object of ECHO's, which only takes it from KWin's own bus name.
A full-screen or region shot can include any window that is showing, so ECHO refuses the shot
(the bytes are zeroed) when any visible, non-minimised window on the current desktop is
sensitive: System Settings, password managers, KWallet, polkit prompts, banking or password pages
(ARCHITECTURE section 9). When KWin's list cannot be had, ECHO refuses: nothing found is never a
pass. AT-SPI's windows (only listed while the session's accessibility switch is on) are checked
too, and the text of a window is read only when the shot is exactly that one window.

python3-gobject (Gio) and pyatspi are imported only when used: the tests and CI need neither.
"""
import json
import os
import re
import secrets
import stat
import struct
import time
from contextlib import contextmanager
from dataclasses import dataclass, field
from pathlib import Path
from urllib.parse import unquote, urlparse

from . import paths
from .guardian import is_sensitive_app

PORTAL = "org.freedesktop.portal.Desktop"
PORTAL_PATH = "/org/freedesktop/portal/desktop"
SCREENSHOT_IFACE = "org.freedesktop.portal.Screenshot"
REQUEST_IFACE = "org.freedesktop.portal.Request"
PORTAL_TIMEOUT = 300.0      # seconds the person has to answer KDE's dialog
SHOT_LIMIT = 64_000_000     # bytes of a screenshot file (a 4K PNG is well under)
SUCCESS, CANCELLED = 0, 1   # org.freedesktop.portal.Request::Response codes (2 = other error)
KWIN = "org.kde.KWin"
REPORT_IFACE = "org.aevora.EchoWindows"
REPORT_XML = (f'<node><interface name="{REPORT_IFACE}"><method name="Report">'
              '<arg type="s" name="windows" direction="in"/></method></interface></node>')
LIST_TIMEOUT = 3.0          # seconds KWin has to report its windows

# Programs and app ids ECHO never looks at (searched in the AT-SPI application name, KWin's
# resourceClass and desktopFileName, and the process name), on top of Guardian's sensitive apps.
SENSITIVE_APPS = re.compile(
    r"system ?settings|\bkcm|kinfocenter|kwallet|keepass|bitwarden|1password|onepassword|"
    r"proton[ ._-]?pass|seahorse|gnome-keyring|gcr-prompter|polkit|ksshaskpass|secretprompter",
    re.I)
# Window titles that look like banking, payment or password pages, or System Settings itself.
# Bank names that are also ordinary words (Wise, Chase, Zenith, Access) need a bank-like context.
SENSITIVE_TITLES = re.compile(
    r"\bbank(?:s|ing)?\b|\bpasswords?\b|\bpasskeys?\b|\bpassphrase\b|\bpin code\b|two[- ]factor|"
    r"\b2fa\b|one[- ]time (?:code|password)|verification code|credit card|card details|"
    r"\bwallet\b|\bvault\b|keepass|bitwarden|1password|proton ?pass|system settings|"
    r"authentication required|unlock (?:the )?keyring|"
    r"\b(?:log ?on|log ?in|sign ?in|sign ?on)\b.{0,40}\b(?:bank\w*|accounts?|cards?|savings|"
    r"credit|finance|money)\b|"
    r"\b(?:paypal|monzo|barclays|hsbc|lloyds|natwest|santander|halifax|starling|nationwide|"
    r"gtbank|gtco|uba|kuda|opay|moniepoint|palmpay|revolut|transferwise|jpmorgan|"
    r"wells fargo|citibank)\b|"
    r"\bwise\.com\b|\bwise\s*[|–—-]|[|–—-]\s*wise\b|\bchase(?:\.com| online| bank)\b|"
    r"\b(?:zenith|access|first|guaranty trust|union) ?bank\b|zenithbank|accessbankplc|firstbanknigeria",
    re.I)
TEXT_CHARS, TEXT_NODES, TEXT_DEPTH, TEXT_SECONDS = 6000, 2000, 30, 2.0
REFUSED = ("ECHO does not look at System Settings, password managers, KWallet or banking and "
           "password pages, so the screenshot was thrown away.")
CANT_CHECK = "ECHO can't check which windows are showing, so it won't take the screenshot."


class ScreenError(Exception):
    """The screen cannot be looked at; the message says why in plain words."""


class Cancelled(ScreenError):
    """The person said no in KDE's dialog (or pressed Stop): nothing was captured."""


class Refused(ScreenError):
    """A sensitive window was on screen, or ECHO could not tell: the screenshot was thrown away."""


@dataclass(frozen=True)
class Window:
    """A top-level window, from KWin or AT-SPI: its application, process name and title.

    KWin's also say whether they are shown (not minimised, on the current desktop and activity),
    whether they are ordinary windows, and the pixel sizes a shot of just that window can have."""
    app: str
    program: str
    title: str
    active: bool
    pid: int = 0
    accessible: object = field(default=None, compare=False, repr=False)
    app_id: str = ""
    shown: bool = True
    sizes: tuple = ()


@dataclass(frozen=True)
class Shot:
    data: bytes
    window: object = None  # the AT-SPI Window the shot is exactly of, or None when unknown


def is_sensitive(app_id, title=""):
    """True for System Settings and its modules, password managers, KWallet, keyrings, polkit
    agents (by app id or program name), and titles that look like banking or password pages."""
    app_id = app_id or ""
    return (bool(SENSITIVE_APPS.search(app_id)) or is_sensitive_app(app_id)
            or bool(SENSITIVE_TITLES.search(title or "")))


def refusal(windows, readable=()):
    """The plain sentence refusing a shot, or "" when it may be used.

    windows: KWin's windows; readable: AT-SPI's. Every shown one counts: a full-screen or region
    shot can include any of them, whichever is in front."""
    for w in [*windows, *readable]:
        if not w.shown:
            continue
        if is_sensitive(w.app, w.title) or is_sensitive(w.app_id) or is_sensitive(w.program):
            what = w.title or w.app or w.app_id or w.program
            return f"ECHO will not look at “{what}”. {REFUSED}"
    return ""


def image_size(data):
    """(width, height) of a PNG, or None for anything else."""
    if bytes(data[:8]) != b"\x89PNG\r\n\x1a\n" or bytes(data[12:16]) != b"IHDR":
        return None
    return struct.unpack(">II", bytes(data[16:24]))


def identify(windows, readable, size, own_pid=None):
    """The AT-SPI window a shot of this size is exactly of, or None.

    Only when one shown KWin window (not ECHO's) has the shot's size, and AT-SPI reads that same
    window (same process and title): a full-screen or region shot is never "one window"."""
    if size is None:
        return None
    own = os.getpid() if own_pid is None else own_pid
    matches = [w for w in windows if w.shown and any(
        abs(width - size[0]) <= 1 and abs(height - size[1]) <= 1 for width, height in w.sizes)]
    if len(matches) != 1 or matches[0].pid == own:
        return None
    picked = matches[0]
    same = [r for r in readable if r.accessible is not None and r.pid == picked.pid
            and r.title == picked.title]
    return same[0] if len(same) == 1 else None


def _scrub(path, info):
    """The portal's file could not be deleted: overwrite it with zeros and empty it, so the
    picture does not stay on disk, then try deleting it again."""
    try:
        fd = os.open(path, os.O_WRONLY | os.O_NOFOLLOW | os.O_CLOEXEC | os.O_NONBLOCK)
    except OSError:
        return
    try:
        now = os.fstat(fd)
        if (now.st_dev, now.st_ino) != (info.st_dev, info.st_ino):
            return  # not the file that was read
        left, zeros = now.st_size, bytes(65536)
        while left > 0:
            left -= os.write(fd, zeros[:min(left, len(zeros))]) or left
        os.fsync(fd)
        os.ftruncate(fd, 0)
    except OSError:
        pass
    finally:
        os.close(fd)
    try:
        os.unlink(path)
    except OSError:
        pass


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
        try:
            os.unlink(path)  # gone from the disk now; the open descriptor still reads it
        except OSError:
            _scrub(path, info)
            raise ScreenError("ECHO could not delete the screenshot file, so it emptied it and "
                              "did not use it.") from None
        if info.st_size > limit:
            raise ScreenError("The screenshot is too large.")
        data = bytearray(info.st_size)
        with os.fdopen(fd, "rb", closefd=False) as f:
            got = f.readinto(data)
        return data[:got] if got != len(data) else data
    finally:
        os.close(fd)


def _listed(kwin):
    """KWin's windows, or Refused when they cannot be had (an empty list included)."""
    try:
        found = list(kwin())
    except Exception:  # noqa: BLE001  whatever went wrong, ECHO cannot tell what is showing
        found = []
    if not found:
        raise Refused(CANT_CHECK)
    return found


def capture(portal=None, kwin=None, atspi=None, cancelled=lambda: False):
    """Ask KDE for a screenshot (the person picks and allows it each time) and return a Shot.

    Raises Cancelled, Refused or ScreenError. portal, kwin and atspi are the D-Bus, KWin and
    AT-SPI lookups, replaced in tests."""
    portal = portal or portal_screenshot
    kwin = kwin or kwin_windows
    atspi = atspi or visible_windows
    reason = refusal(_listed(kwin), atspi())  # no dialog for a shot that would be refused
    if reason:
        raise Refused(reason)
    response, results = portal(cancelled)
    if response == CANCELLED:
        raise Cancelled("Screen help cancelled: nothing was captured.")
    if response != SUCCESS:
        raise ScreenError("The screenshot did not work.")
    data = take_file(results.get("uri", ""))
    try:
        shown, readable = _listed(kwin), atspi()  # what was showing when the shot was taken
        reason = refusal(shown, readable)
    except BaseException:
        data[:] = bytes(len(data))
        raise
    if reason:
        data[:] = bytes(len(data))  # the picture is dropped, not kept for later
        raise Refused(reason)
    return Shot(bytes(data), identify(shown, readable, image_size(data)))


# --- the session: D-Bus portal, KWin, AT-SPI, /proc ----------------------------------------------
@contextmanager
def _session_bus():
    """(Gio, GLib, a private session-bus connection, a main context of this (worker) thread)."""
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
        yield Gio, GLib, bus, context
    finally:
        if bus is not None:
            try:
                bus.close_sync(None)
            except GLib.Error:
                pass
        context.pop_thread_default()


def _wait(GLib, context, done, deadline, stop=lambda: False):
    """Run context until done() or stop() or the deadline; True when done."""
    tick = GLib.timeout_source_new(100)  # wake up to notice Stop and the time limit
    tick.set_callback(lambda *_: True)
    tick.attach(context)
    try:
        while not done():
            if stop() or time.monotonic() > deadline:
                return False
            context.iteration(True)
        return True
    finally:
        tick.destroy()


def portal_screenshot(cancelled=lambda: False, timeout=PORTAL_TIMEOUT):
    """(response, results) of one interactive org.freedesktop.portal.Screenshot request, on a
    private session-bus connection and a main context of this (worker) thread."""
    with _session_bus() as (Gio, GLib, bus, context):
        try:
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
            if not _wait(GLib, context, lambda: got, time.monotonic() + timeout, cancelled):
                try:
                    bus.call_sync(PORTAL, handle, REQUEST_IFACE, "Close", None, None,
                                  Gio.DBusCallFlags.NONE, 5_000, None)
                except GLib.Error:
                    pass
                return CANCELLED, {}
            response, results = got[0]
            return response, dict(results)
        except GLib.Error as e:
            raise ScreenError(f"The screenshot portal did not answer: {e.message}") from None


# Read-only: it lists windows and calls ECHO back; it changes nothing in KWin.
WINDOW_SCRIPT = r"""(function () {
  var out = "";
  try {
    var desk = workspace.currentDesktop, activity = workspace.currentActivity, list = [];
    var all = workspace.windowList();
    for (var i = 0; i < all.length; i++) {
      var w = all[i], acts = w.activities || [], desks = w.desktops || [], here = w.onAllDesktops;
      for (var j = 0; !here && j < desks.length; j++) here = desks[j].id === desk.id;
      var frame = w.frameGeometry, client = w.clientGeometry;
      list.push({caption: w.caption || "", resourceClass: w.resourceClass || "",
                 desktopFileName: w.desktopFileName || "", pid: w.pid || 0, active: !!w.active,
                 shown: !w.minimized && !w.hidden && !w.deleted && !!here
                        && (acts.length === 0 || acts.indexOf(activity) >= 0),
                 sizes: [[frame.width, frame.height], [client.width, client.height]],
                 scale: (w.output && w.output.devicePixelRatio) || 1});
    }
    out = JSON.stringify(list);
  } catch (e) {
    out = "";
  }
  callDBus(%(service)s, %(path)s, %(iface)s, "Report", out);
})();
"""


def _parse_windows(report):
    """KWin's JSON report as Windows; ScreenError when it is not one."""
    try:
        items = json.loads(report)
        found = []
        for item in items:
            scale = float(item.get("scale") or 1)
            sizes = tuple((round(float(w) * scale), round(float(h) * scale))
                          for w, h in item.get("sizes", ()))
            pid = int(item.get("pid") or 0)
            found.append(Window(str(item.get("resourceClass", "")), _program(pid) if pid else "",
                                str(item.get("caption", "")), bool(item.get("active")), pid,
                                None, str(item.get("desktopFileName", "")),
                                bool(item.get("shown")), sizes))
        return found
    except (ValueError, TypeError, AttributeError):
        raise ScreenError(CANT_CHECK) from None


def kwin_windows(timeout=LIST_TIMEOUT, directory=None):
    """Every window KWin manages, from a one-off read-only KWin script (loaded from ECHO's 0700
    runtime folder, run, unloaded and deleted) that calls a one-shot D-Bus object of ECHO's back;
    a report from anyone but KWin is ignored. ScreenError when the list cannot be had."""
    directory = directory or paths.session_runtime_dir()
    if directory is None:
        raise ScreenError(CANT_CHECK)
    with _session_bus() as (Gio, GLib, bus, context):
        token = secrets.token_hex(8)
        object_path = f"/org/aevora/echo/windows_{token}"
        plugin = f"aevora-echo-windows-{token}"
        script = Path(directory) / f"windows-{token}.js"
        got = []

        def report(connection, sender, path, iface, method, params, invocation):
            got.append((sender, params.unpack()[0]))
            invocation.return_value(None)

        def call(name, path, iface, method, args, reply):
            result = bus.call_sync(name, path, iface, method, args,
                                   GLib.VariantType(reply) if reply else None,
                                   Gio.DBusCallFlags.NONE, 5_000, None)
            return result.unpack() if reply else None

        loaded = registration = None
        try:
            owner = call("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                         "GetNameOwner", GLib.Variant("(s)", (KWIN,)), "(s)")[0]
            info = Gio.DBusNodeInfo.new_for_xml(REPORT_XML).interfaces[0]
            registration = bus.register_object(object_path, info, report, None, None)
            Path(directory).mkdir(parents=True, exist_ok=True, mode=0o700)
            os.chmod(directory, 0o700)
            fd = os.open(script, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW
                         | os.O_CLOEXEC, 0o600)
            with os.fdopen(fd, "w") as f:
                f.write(WINDOW_SCRIPT % {"service": json.dumps(bus.get_unique_name()),
                                         "path": json.dumps(object_path),
                                         "iface": json.dumps(REPORT_IFACE)})
            script_id = call(KWIN, "/Scripting", "org.kde.kwin.Scripting", "loadScript",
                             GLib.Variant("(ss)", (str(script), plugin)), "(i)")[0]
            if script_id < 0:
                raise ScreenError(CANT_CHECK)
            loaded = plugin
            call(KWIN, f"/Scripting/Script{script_id}", "org.kde.kwin.Script", "run", None, None)
            _wait(GLib, context, lambda: any(s == owner for s, _ in got),
                  time.monotonic() + timeout)
        except (GLib.Error, OSError):
            raise ScreenError(CANT_CHECK) from None
        finally:
            if loaded is not None:
                try:
                    call(KWIN, "/Scripting", "org.kde.kwin.Scripting", "unloadScript",
                         GLib.Variant("(s)", (loaded,)), "(b)")
                except GLib.Error:
                    pass
            try:
                script.unlink()
            except OSError:
                pass
            if registration is not None:
                bus.unregister_object(registration)
        reports = [data for sender, data in got if sender == owner]
        if not reports or not reports[0]:
            raise ScreenError(CANT_CHECK)
        return _parse_windows(reports[0])


def _program(pid):
    try:
        return Path(f"/proc/{int(pid)}/comm").read_text().strip()
    except (OSError, ValueError):
        return ""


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
