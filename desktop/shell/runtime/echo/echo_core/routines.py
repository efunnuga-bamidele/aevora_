"""Persistent reminders and routines (E19, ARCHITECTURE section 13, Phase 3).

A reminder is a pair of user units in ~/.config/systemd/user, aevora-echo-<token>.timer and
.service, written only after Guardian redeems a grant. The timer has OnCalendar= and
Persistent=true, so a run missed while the computer was off fires at the next start. The unit
files never hold what the person typed: the text is sealed in routines.db (AES-256-GCM, the
wallet key, as chats) and the service runs `aevora-echo-daemon --fire <token>`, which opens it
and shows the notification; with the wallet locked it shows a generic one. One-shot reminders
remove their units after firing; routines ("every weekday at 8") stay until cancelled.
"""
import os
import re
import secrets
import sqlite3
import subprocess
import time
from pathlib import Path

from . import keys as keyring
from . import paths
from .guardian import Category, ToolPlan
from .seal import Sealer, SealError
from .tools import ICON, UNIT_PREFIX, ToolError, ToolResult

HELPER = "/usr/libexec/aevora/aevora-echo-daemon"
LOCKED_TEXT = "ECHO reminder (unlock wallet to read)"
DAYS = {"day": "", "weekday": "Mon..Fri", "weekend": "Sat,Sun", "monday": "Mon", "tuesday": "Tue",
        "wednesday": "Wed", "thursday": "Thu", "friday": "Fri", "saturday": "Sat", "sunday": "Sun"}
TOOLS = {"reminder", "routine", "reminder_list", "reminder_cancel"}


def unit_dir():
    return paths._xdg("XDG_CONFIG_HOME", ".config") / "systemd" / "user"


def _run(argv):
    return subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                          timeout=20, check=False)


class RoutineStore:
    """routines.db: token, kind, OnCalendar spec and plain description; the text sealed."""

    def __init__(self, path, keys):
        if str(path) != ":memory:":
            Path(path).parent.mkdir(parents=True, exist_ok=True)
        self.sealer = Sealer(keys.seal_key, b"aevora.echo/routines")
        self.db = sqlite3.connect(str(path))
        with self.db:
            self.db.execute("CREATE TABLE IF NOT EXISTS reminders (token TEXT PRIMARY KEY, "
                            "kind TEXT NOT NULL, calendar TEXT NOT NULL, about TEXT NOT NULL, "
                            "text BLOB NOT NULL, created REAL NOT NULL, fired REAL)")
            # --- briefing (E20): one row; the calendar source is sealed (a private .ics URL
            # carries a token), the switch and the time are plain like the reminders' calendar.
            self.db.execute("CREATE TABLE IF NOT EXISTS briefing (id INTEGER PRIMARY KEY "
                            "CHECK (id = 1), enabled INTEGER NOT NULL, at TEXT NOT NULL, "
                            "source BLOB)")
        self.source_sealer = Sealer(keys.seal_key, b"aevora.echo/briefing")

    def add(self, token, kind, calendar, about, text):
        with self.db:
            self.db.execute("INSERT INTO reminders VALUES (?, ?, ?, ?, ?, ?, NULL)",
                            (token, kind, calendar, about, self.sealer.seal_text(text), time.time()))

    def get(self, token):
        row = self.db.execute("SELECT token, kind, calendar, about, text, fired FROM reminders "
                              "WHERE token = ?", (token,)).fetchone()
        return None if row is None else self._row(row)

    def all(self):
        return [self._row(r) for r in self.db.execute(
            "SELECT token, kind, calendar, about, text, fired FROM reminders ORDER BY created")]

    def _row(self, r):
        return {"token": r[0], "kind": r[1], "calendar": r[2], "about": r[3],
                "text": self.sealer.open_text(r[4]), "fired": r[5]}

    def remove(self, token):
        with self.db:
            self.db.execute("DELETE FROM reminders WHERE token = ?", (token,))

    # --- briefing (E20) ----------------------------------------------------------------
    def briefing(self):
        """{"enabled", "at" ("HH:MM"), "source" ("" when none)}; off at 08:00 until set."""
        row = self.db.execute("SELECT enabled, at, source FROM briefing WHERE id = 1").fetchone()
        if row is None:
            return {"enabled": False, "at": "08:00", "source": ""}
        return {"enabled": bool(row[0]), "at": row[1],
                "source": self.source_sealer.open_text(row[2]) if row[2] is not None else ""}

    def set_briefing(self, enabled, at, source):
        with self.db:
            self.db.execute("INSERT OR REPLACE INTO briefing VALUES (1, ?, ?, ?)",
                            (int(bool(enabled)), at,
                             self.source_sealer.seal_text(source) if source else None))
    # --- end briefing (E20) ------------------------------------------------------------

    def close(self):
        self.db.close()


def kind_of(path, token):
    """kind of a reminder without the key (the column is plain), or None. Read-only: a missing
    routines.db stays missing."""
    try:
        db = sqlite3.connect(f"{Path(path).absolute().as_uri()}?mode=ro", uri=True)
    except sqlite3.Error:
        return None
    try:
        row = db.execute("SELECT kind FROM reminders WHERE token = ?", (token,)).fetchone()
    except sqlite3.Error:
        row = None
    finally:
        db.close()
    return row[0] if row else None


def timer_text(token, calendar):
    return (f"[Unit]\nDescription=ECHO reminder\n\n[Timer]\nOnCalendar={calendar}\n"
            f"Persistent=true\nAccuracySec=1s\n\n[Install]\nWantedBy=timers.target\n")


def service_text(token, helper=HELPER):
    return (f"[Unit]\nDescription=ECHO reminder\n\n[Service]\nType=oneshot\n"
            f"ExecStart={helper} --fire {token}\n")


def unit_name(token):
    return f"{UNIT_PREFIX}{token}"


def remove_units(token, run=_run, directory=None):
    directory = Path(directory or unit_dir())
    name = unit_name(token)
    run(["systemctl", "--user", "disable", "--now", f"{name}.timer"])
    for suffix in (".timer", ".service"):
        try:
            (directory / f"{name}{suffix}").unlink()
        except FileNotFoundError:
            pass
    run(["systemctl", "--user", "daemon-reload"])


class Routines:
    """Wraps the Toolbox: reminder intents and plans here, everything else to the inner one."""

    def __init__(self, guardian, inner, store=None, paused="", run=_run, directory=None,
                 token=lambda: secrets.token_hex(8), helper=HELPER):
        self.guardian, self.inner, self.store, self.paused = guardian, inner, store, paused
        self.run, self.token, self.helper = run, token, helper
        self.directory = Path(directory) if directory else unit_dir()

    def __getattr__(self, name):  # commands(), plan_timer() … stay the inner Toolbox's
        return getattr(self.inner, name)

    def _need_store(self):
        if self.store is None:
            raise ToolError("Your wallet is locked, so ECHO cannot keep reminders. "
                            f"Unlock it and restart ECHO. {self.paused}".strip())

    # --- planners ----------------------------------------------------------------------
    def plan(self, intent):
        if intent.tool not in TOOLS:
            return self.inner.plan(intent)
        self._need_store()
        return getattr(self, f"plan_{intent.tool}")(**intent.params)

    def plan_reminder(self, when, label=""):
        if when <= self.inner.now():
            raise ToolError("That time has already passed.")
        at = when.strftime("%Y-%m-%d %H:%M:00")
        what = f": {label}" if label else ""
        return ToolPlan("reminder.set", {"token": self.token(), "calendar": at, "text": label,
                                         "kind": "once", "about": when.strftime("%a %d %b at %H:%M")},
                        f"Remind you {when.strftime('%a %d %b at %H:%M')}{what} (kept across restarts)",
                        Category.CREATE_EVENT, audit="reminder.set")

    def plan_routine(self, days, hour, minute, label):
        if days not in DAYS or not 0 <= hour <= 23 or not 0 <= minute <= 59:
            raise ToolError("I did not understand when that should repeat.")
        spec = f"{DAYS[days]} *-*-* {hour:02d}:{minute:02d}:00".strip()
        about = f"every {days} at {hour:02d}:{minute:02d}"
        return ToolPlan("routine.set", {"token": self.token(), "calendar": spec, "text": label,
                                        "kind": "routine", "about": about},
                        f"Remind you {about}: {label}", Category.RUN_ROUTINE, audit="routine.set")

    def plan_reminder_list(self):
        return ToolPlan("reminder.list", {}, "List your reminders", Category.COMPUTE,
                        audit="reminder.list")

    def plan_reminder_cancel(self, query=""):
        rows = [r for r in self.store.all() if r["fired"] is None
                and query.casefold() in r["text"].casefold()]
        if not rows:
            raise ToolError("You have no reminder like that.")
        names = "; ".join(f"“{r['text'] or 'reminder'}” ({r['about']})" for r in rows)
        return ToolPlan("reminder.cancel", {"tokens": [r["token"] for r in rows]},
                        f"Cancel {names}", Category.CREATE_EVENT,
                        audit=f"reminder.cancel {len(rows)}")

    # --- execution ---------------------------------------------------------------------
    def execute(self, plan, grant):
        if not plan.tool.startswith(("reminder.", "routine.")):
            return self.inner.execute(plan, grant)
        self.guardian.redeem(grant, plan.tool, plan.args)
        try:
            result = self._execute(plan)
        except (OSError, subprocess.SubprocessError, sqlite3.Error, ToolError) as e:
            result = ToolResult(False, f"That did not work: {e}")
        self.guardian.record_outcome(plan, result.ok, result.text)
        return result

    def _execute(self, plan):
        a = plan.args
        if plan.tool in ("reminder.set", "routine.set"):
            self._need_store()
            self.store.add(a["token"], a["kind"], a["calendar"], a["about"], a["text"])
            self.directory.mkdir(parents=True, exist_ok=True)
            name = unit_name(a["token"])
            (self.directory / f"{name}.service").write_text(service_text(a["token"], self.helper))
            (self.directory / f"{name}.timer").write_text(timer_text(a["token"], a["calendar"]))
            for argv in (["systemctl", "--user", "daemon-reload"],
                         ["systemctl", "--user", "enable", "--now", f"{name}.timer"]):
                done = self.run(argv)
                if done.returncode != 0:
                    self.store.remove(a["token"])
                    remove_units(a["token"], self.run, self.directory)
                    return ToolResult(False, "That did not work: systemd refused the timer.")
            return ToolResult(True, f"I will remind you {a['about']}.")
        if plan.tool == "reminder.list":
            self._need_store()
            rows = self.store.all()
            lines = [f"- {r['about']}: {r['text'] or 'reminder'}" for r in rows if r["fired"] is None]
            missed = [f"- {r['about']}: {r['text'] or 'reminder'}" for r in rows if r["fired"]]
            for r in rows:
                if r["fired"]:
                    self.store.remove(r["token"])  # shown now, as the locked notification promised
            text = "\n".join(["Your reminders:", *lines]) if lines else "You have no reminders set."
            if missed:
                text += "\n" + "\n".join(["Shown while your wallet was locked:", *missed])
            return ToolResult(True, text)
        if plan.tool == "reminder.cancel":
            for token in a["tokens"]:
                remove_units(token, self.run, self.directory)
                self.store.remove(token)
            return ToolResult(True, f"Cancelled {len(a['tokens'])} reminder(s).")
        raise ToolError(f"unknown routine tool {plan.tool}")


def notify(text, run=_run, title="Reminder"):
    return run(["notify-send", "--app-name=ECHO", f"--icon={ICON}", "--urgency=critical",
                "--hint=string:sound-name:alarm-clock-elapsed", "--", title, text])


def fire(token, provider=None, run=_run, data_dir=None, directory=None):
    """The timer's service: show the reminder (generic while locked); one-shots clean up."""
    if not re.fullmatch(r"[0-9a-f]{8,32}", token):
        return 2
    db_path = Path(data_dir or paths.data_dir()) / "routines.db"
    kind = kind_of(db_path, token)
    if kind is None:  # cancelled or unknown: nothing to show, nothing to keep
        remove_units(token, run, directory)
        return 0
    provider = provider or keyring.SecretServiceKeyProvider(unlock=False)
    try:
        store = RoutineStore(db_path, keyring.load(provider))
        try:
            row = store.get(token)
            notify(row["text"] or "It is time.", run)
            if kind == "once":
                store.remove(token)
        finally:
            store.close()
    except (keyring.LockedError, SealError, RuntimeError):
        notify(LOCKED_TEXT, run)
        if kind == "once":
            db = sqlite3.connect(str(db_path))
            with db:
                db.execute("UPDATE reminders SET fired = ? WHERE token = ?", (time.time(), token))
            db.close()
    if kind == "once":
        remove_units(token, run, directory)
    return 0
