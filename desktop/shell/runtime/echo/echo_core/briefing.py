"""Morning briefing (E20, ARCHITECTURE section 13, Phase 3).

Settings has a switch (off by default), a time (08:00) and a calendar source: an https:// .ics
address or a file on this computer. Turning it on is the person's own act in Settings, so no
Guardian grant: it writes aevora-echo-briefing.timer (OnCalendar=*-*-* HH:MM:00,
Persistent=true, so a morning the computer was off is caught up at the next start) and .service
to ~/.config/systemd/user, as reminders do (routines.py). The source is sealed in routines.db.
The service runs `aevora-echo-daemon --briefing`: with the wallet locked it shows a generic
notification and reads nothing; otherwise it reads the calendar (15 s, https only), lists
today's events and reminders, shows a short notification and keeps the whole briefing in a
sealed chat titled "Morning briefing".
"""
import http.client
import re
import time
import urllib.error
import urllib.request
from datetime import datetime
from pathlib import Path

from . import ics, paths, routines, vault
from . import keys as keyring
from .seal import SealError
from .tools import ICON

TOKEN = "briefing"  # aevora-echo-briefing.timer/.service; never a reminder token (hex)
LOCKED_TEXT = "ECHO briefing ready — unlock your wallet"
TITLE = "Morning briefing"
TIMEOUT = 15
MAX_BYTES = 8 * 1024 * 1024
WEEKDAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]


def timer_text(at):
    return (f"[Unit]\nDescription=ECHO morning briefing\n\n[Timer]\nOnCalendar=*-*-* {at}:00\n"
            f"Persistent=true\nAccuracySec=1s\n\n[Install]\nWantedBy=timers.target\n")


def service_text(helper=routines.HELPER):
    return (f"[Unit]\nDescription=ECHO morning briefing\n\n[Service]\nType=oneshot\n"
            f"ExecStart={helper} --briefing\n")


def check_time(at):
    if not re.fullmatch(r"([01]\d|2[0-3]):[0-5]\d", at or ""):
        raise ValueError("Give the time as HH:MM, for example 08:00.")
    return at


def check_source(source):
    """An https:// address or an absolute file path (~ allowed); ValueError otherwise."""
    source = source.strip()
    if "://" in source or source.lower().startswith(("http:", "https:", "webcal:")):
        if not source.lower().startswith("https://"):
            raise ValueError("Use an https:// calendar address, or a calendar file on this computer.")
        return source
    path = Path(source).expanduser()
    if not path.is_absolute():
        raise ValueError("Give the full path of the calendar file, for example ~/calendar.ics.")
    return str(path)


def hint(source):
    """What Settings shows of a saved source: the host or the file name, never a URL's token."""
    if not source:
        return ""
    if source.lower().startswith("https://"):
        return source[8:].split("/", 1)[0]
    return Path(source).name


class Briefing:
    """The Settings side: show and change the switch, time and source; write or remove units."""

    def __init__(self, store, paused="", run=routines._run, directory=None, helper=routines.HELPER):
        self.store, self.paused, self.run, self.helper = store, paused, run, helper
        self.directory = Path(directory) if directory else routines.unit_dir()

    def state(self):
        if self.store is None:
            return {"available": False, "paused": self.paused, "enabled": False, "time": "08:00",
                    "source": ""}
        saved = self.store.briefing()
        return {"available": True, "paused": "", "enabled": saved["enabled"], "time": saved["at"],
                "source": hint(saved["source"])}

    def save(self, enabled, at, source=""):
        """source "" keeps the saved one. Returns "" or what was wrong."""
        if self.store is None:
            return f"Your wallet is locked, so the briefing cannot be changed. {self.paused}".strip()
        try:
            at = check_time(at)
            source = check_source(source) if source.strip() else self.store.briefing()["source"]
        except ValueError as e:
            return str(e)
        if not enabled:
            routines.remove_units(TOKEN, self.run, self.directory)
            self.store.set_briefing(False, at, source)
            return ""
        name = routines.unit_name(TOKEN)
        self.directory.mkdir(parents=True, exist_ok=True)
        (self.directory / f"{name}.service").write_text(service_text(self.helper))
        (self.directory / f"{name}.timer").write_text(timer_text(at))
        for argv in (["systemctl", "--user", "daemon-reload"],
                     ["systemctl", "--user", "enable", f"{name}.timer"],
                     ["systemctl", "--user", "restart", f"{name}.timer"]):  # a new time applies now
            if self.run(argv).returncode != 0:
                routines.remove_units(TOKEN, self.run, self.directory)
                self.store.set_briefing(False, at, source)
                return "systemd refused the briefing timer."
        self.store.set_briefing(True, at, source)
        return ""


# --- the timer's side: aevora-echo-daemon --briefing ---------------------------------------
class _HttpsOnly(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not newurl.lower().startswith("https://"):
            raise urllib.error.HTTPError(req.full_url, code, "redirect away from https", headers, fp)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def read_source(source):
    """The calendar's text: an https:// address (15 s in all) or a local file."""
    if source.lower().startswith("https://"):
        deadline = time.monotonic() + TIMEOUT  # the socket timeout alone is per read
        opener = urllib.request.build_opener(_HttpsOnly)
        with opener.open(urllib.request.Request(source, headers={"User-Agent": "ECHO"}),
                         timeout=TIMEOUT) as response:
            data = b""
            while len(data) <= MAX_BYTES:
                if time.monotonic() > deadline:
                    raise TimeoutError("the calendar took too long")
                chunk = response.read1(64 * 1024)
                if not chunk:
                    break
                data += chunk
    elif "://" in source:
        raise ValueError("not an https:// address")
    else:
        with open(source, "rb") as f:
            data = f.read(MAX_BYTES + 1)
    if len(data) > MAX_BYTES:
        raise ValueError("the calendar is too large")
    return data.decode("utf-8", "replace")


def _runs_on(spec, day):
    """Does a routine's OnCalendar day part ("", "Mon..Fri", "Sat,Sun", "Mon") include day?"""
    if not spec:
        return True
    for part in spec.split(","):
        first, _, last = part.partition("..")
        lo = WEEKDAYS.index(first)
        hi = WEEKDAYS.index(last) if last else lo
        if lo <= day.weekday() <= hi:
            return True
    return False


def todays_reminders(rows, day):
    """(HH:MM, text) of the reminders still to come up today, by time."""
    found = []
    for r in rows:
        if r["fired"] is not None:
            continue
        parts = r["calendar"].split()
        try:
            if r["kind"] == "once":
                due = parts[0] == day.isoformat()
            else:
                due = _runs_on(parts[0] if len(parts) == 3 else "", day)
        except (ValueError, IndexError):
            continue
        if due:
            found.append((parts[-1][:5], r["text"] or "reminder"))
    return sorted(found)


def _event_line(e, day):
    where = f" ({e.location})" if e.location else ""
    if e.all_day:
        return f"- All day: {e.summary or 'busy'}{where}"
    if e.start.date() < day:  # began before today
        when = f"Until {e.end:%H:%M}" if e.end.date() == day else "All day"
    elif e.end.date() == day and e.end > e.start:
        when = f"{e.start:%H:%M}–{e.end:%H:%M}"
    else:
        when = f"{e.start:%H:%M}"
    return f"- {when} {e.summary or 'busy'}{where}"


def compose(day, events, reminders, calendar_note=""):
    """(the whole briefing, a one-line summary for the notification)."""
    lines = [f"Good morning. Here is {day.strftime('%A')} {day.day} {day.strftime('%B')}.", "",
             "Calendar:"]
    if calendar_note:
        lines.append(calendar_note)
    elif events:
        lines += [_event_line(e, day) for e in events]
    else:
        lines.append("Nothing on your calendar today.")
    lines += ["", "Reminders:"]
    lines += [f"- {at} {text}" for at, text in reminders] or ["No reminders today."]
    n, m = len(events), len(reminders)
    summary = (f"{n} event{'s' * (n != 1)} and {m} reminder{'s' * (m != 1)} today."
               if n or m else "Nothing on your calendar today.")
    if calendar_note:
        summary = f"{calendar_note} {m} reminder{'s' * (m != 1)} today."
    timed = [e for e in events if not e.all_day and e.start.date() == day]
    if timed:
        summary += f" First: {timed[0].start:%H:%M} {timed[0].summary}"
    return "\n".join(lines), summary


def notify(text, run=routines._run):
    return run(["notify-send", "--app-name=ECHO", f"--icon={ICON}", "--", TITLE, text])


def run_briefing(provider=None, run=routines._run, data_dir=None, fetch=read_source, now=None):
    """The briefing service. Locked wallet: a generic notification, nothing read or fetched."""
    data_dir = Path(data_dir or paths.data_dir())
    provider = provider or keyring.SecretServiceKeyProvider(unlock=False)
    try:
        master = provider.master_key()
        store = routines.RoutineStore(data_dir / "routines.db", keyring.Keys(master))
        try:
            saved, rows = store.briefing(), store.all()
        finally:
            store.close()
    except (keyring.LockedError, SealError, RuntimeError):
        notify(LOCKED_TEXT, run)
        return 0
    if not saved["enabled"]:  # a timer left behind after the switch went off
        return 0
    now = now or datetime.now().astimezone()
    day = now.date()
    events, note = [], ""
    if not saved["source"]:
        note = "No calendar is set; add one in ECHO's Settings."
    else:
        try:
            events = ics.today_events(fetch(saved["source"]), day, now.tzinfo)
        except (OSError, ValueError, OverflowError, http.client.HTTPException):
            note = "I could not read your calendar this morning."  # no URL: it carries a token
    text, summary = compose(day, events, todays_reminders(rows, day), note)
    stores = vault.open_stores(data_dir, keyring.StaticKeyProvider(master))
    try:
        stores.history.add_message(stores.history.create_conversation(TITLE), "assistant", text)
    finally:
        stores.history.close()
        if stores.memory is not None:
            stores.memory.close()
    notify(summary, run)
    return 0
