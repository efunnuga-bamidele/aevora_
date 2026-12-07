"""ECHO's Phase 1 tools (INVENTORY section 7): calculator, timer, alarm, open app, email draft,
calendar draft, map hand-off; texts and dialling through KDE Connect (E23, phone.py).

Each planner returns a guardian.ToolPlan (tool, args, summary, category); Toolbox.execute runs a
plan only after Guardian redeems a grant for exactly that tool and those arguments. Commands are
argument lists run without a shell. Timers and alarms are ECHO-owned transient systemd user
timers named aevora-echo-*, so `systemctl --user list-timers` shows them and stopping removes them.
"""
import json
import os
import re
import secrets
import shutil
import subprocess
import time
from dataclasses import dataclass
from datetime import datetime, timedelta
from fractions import Fraction
from pathlib import Path
from urllib.parse import quote

from . import paths
from .guardian import Category, ToolPlan, is_sensitive_app

UNIT_PREFIX = "aevora-echo-"
TRANSIENT_TIMERS = (f"{UNIT_PREFIX}timer-*.timer", f"{UNIT_PREFIX}alarm-*.timer")
ICON = "org.aevora.echo"
DRAFT_MAX_AGE = 3600  # seconds a calendar draft may linger


class ToolError(Exception):
    """The request cannot become a plan (bad sum, unknown app, sensitive app …)."""


@dataclass(frozen=True)
class ToolResult:
    ok: bool
    text: str


# --- calculator ----------------------------------------------------------------------------
class CalcError(ToolError):
    pass


_TOKEN = re.compile(r"\s*(?:(\d+(?:\.\d*)?|\.\d+)|(\*\*|[-+*/^()%×÷x]))")
MAX_DIGITS = 400


def _tokens(text):
    text = re.sub(r"(?<=\d),(?=\d{3}\b)", "", text.strip())  # 1,000 -> 1000
    pos, out = 0, []
    while pos < len(text):
        m = _TOKEN.match(text, pos)
        if not m or m.end() == pos:
            if text[pos:].strip() == "":
                break
            raise CalcError("That is not a sum I can work out.")
        out.append(("n", Fraction(m.group(1))) if m.group(1) else ("o", m.group(2)))
        pos = m.end()
    return out


def calculate(text):
    """Exact arithmetic: + - * / × ÷ x, ^ or ** (whole powers), %, brackets. Never eval()."""
    toks = _tokens(text)
    if not toks or not any(k == "o" and v not in "()" for k, v in toks):
        raise CalcError("That is not a sum I can work out.")
    i = 0

    def peek():
        return toks[i][1] if i < len(toks) and toks[i][0] == "o" else None

    def take():
        nonlocal i
        i += 1
        return toks[i - 1]

    def check(value):
        if abs(value.numerator) > 10 ** MAX_DIGITS or value.denominator > 10 ** MAX_DIGITS:
            raise CalcError("That number is too large.")
        return value

    def expr():
        value = term()
        while peek() in ("+", "-"):
            op = take()[1]
            value = check(value + term() if op == "+" else value - term())
        return value

    def term():
        value = unary()
        while peek() in ("*", "/", "×", "÷", "x"):
            op = take()[1]
            rhs = unary()
            if op in ("/", "÷"):
                if rhs == 0:
                    raise CalcError("You cannot divide by zero.")
                value = value / rhs
            else:
                value = value * rhs
            check(value)
        return value

    def unary():
        if peek() in ("+", "-"):
            return -unary() if take()[1] == "-" else unary()
        return power()

    def power():
        base = postfix()
        if peek() in ("^", "**"):
            take()
            exponent = unary()
            if exponent.denominator != 1 or abs(exponent) > 10000:
                raise CalcError("I only work out whole powers.")
            if base == 0 and exponent < 0:
                raise CalcError("You cannot divide by zero.")
            if abs(base) > 1 and abs(exponent) * len(str(abs(base.numerator))) > MAX_DIGITS:
                raise CalcError("That number is too large.")
            return check(base ** int(exponent))
        return base

    def postfix():
        value = atom()
        while peek() == "%":
            take()
            value = value / 100
        return value

    def atom():
        if i >= len(toks):
            raise CalcError("The sum is incomplete.")
        kind, value = take()
        if kind == "n":
            return value
        if value == "(":
            inner = expr()
            if peek() != ")":
                raise CalcError("A bracket is not closed.")
            take()
            return inner
        raise CalcError("That is not a sum I can work out.")

    result = expr()
    if i != len(toks):
        raise CalcError("That is not a sum I can work out.")
    return result


def format_number(value):
    if value.denominator == 1:
        return str(value.numerator)
    text = f"{float(value):.12g}"
    return text if "e" in text else text.rstrip("0").rstrip(".")


# --- helpers -------------------------------------------------------------------------------
def duration_text(seconds):
    parts = []
    for size, name in ((3600, "hour"), (60, "minute"), (1, "second")):
        n, seconds = divmod(seconds, size)
        if n:
            parts.append(f"{n} {name}{'s' if n != 1 else ''}")
    return " ".join(parts) or "0 seconds"


def _run(argv):
    return subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                          timeout=20, check=False)


def app_dirs():
    """applications/ under XDG_DATA_HOME and XDG_DATA_DIRS, most personal first."""
    home = os.environ.get("XDG_DATA_HOME") or str(Path.home() / ".local/share")
    dirs = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    return [Path(d) / "applications" for d in [home, *dirs.split(":")] if d]


def _desktop_entry(path):
    fields, in_entry = {}, False
    try:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return {}
    for line in lines:
        line = line.strip()
        if line.startswith("["):
            in_entry = line == "[Desktop Entry]"
        elif in_entry and "=" in line:
            key, value = line.split("=", 1)
            fields.setdefault(key.strip(), value.strip())
    return fields


def find_app(name, dirs):
    """(desktop id, display name, path) for an installed app called name, or None."""
    wanted = name.strip().lower().removesuffix(".desktop")
    for directory in dirs:
        for path in sorted(directory.rglob("*.desktop")) if directory.is_dir() else []:
            app_id = str(path.relative_to(directory)).removesuffix(".desktop").replace("/", "-")
            entry = _desktop_entry(path)
            if not entry or entry.get("Hidden") == "true" or entry.get("Type", "Application") != "Application":
                continue
            names = {app_id.lower(), app_id.lower().rsplit(".", 1)[-1], entry.get("Name", "").lower(),
                     entry.get("GenericName", "").lower()}
            if wanted in names:
                return app_id, entry.get("Name", app_id), path
    return None


# --- the toolbox ---------------------------------------------------------------------------
class Toolbox:
    def __init__(self, guardian, run=_run, now=datetime.now, dirs=None, drafts_dir=None,
                 which=shutil.which, token=lambda: secrets.token_hex(4), phone=None):
        self.guardian = guardian
        if phone is None:  # E23: texts and dialling through KDE Connect
            from .phone import Phone
            phone = Phone()
        self.phone = phone
        self.run = run
        self.now = now
        self.dirs = dirs if dirs is not None else app_dirs()
        # drafts hold what the person typed: the per-session runtime dir, not the cache
        self.drafts_dir = Path(drafts_dir) if drafts_dir else paths.runtime_dir() / "drafts"
        self.which = which
        self.token = token
        self._sweep_drafts()

    def _sweep_drafts(self):
        """Leftover echo-*.ics drafts older than an hour are deleted."""
        cutoff = time.time() - DRAFT_MAX_AGE
        try:
            for path in self.drafts_dir.glob("echo-*.ics"):
                try:
                    if path.stat().st_mtime < cutoff:
                        path.unlink()
                except OSError:
                    pass
        except OSError:
            pass

    # --- planners ----------------------------------------------------------------------
    def plan_calc(self, expression):
        result = format_number(calculate(expression))  # a bad sum fails here, before review
        return ToolPlan("calc.evaluate", {"expression": expression.strip()},
                        f"Work out {expression.strip()} = {result}", Category.COMPUTE, audit="calc")

    def plan_timer(self, seconds, label=""):
        if not 1 <= seconds <= 7 * 24 * 3600:
            raise ToolError("Timers run from one second to one week.")
        args = {"seconds": int(seconds), "label": label, "unit": f"{UNIT_PREFIX}timer-{self.token()}"}
        what = f" for “{label}”" if label else ""
        return ToolPlan("timer.set", args, f"Set a {duration_text(int(seconds))} timer{what}",
                        Category.CREATE_EVENT, audit=f"timer.set {duration_text(int(seconds))}")

    def plan_alarm(self, when, label=""):
        if when <= self.now():
            raise ToolError("That time has already passed.")
        args = {"at": when.strftime("%Y-%m-%d %H:%M:%S"), "label": label,
                "unit": f"{UNIT_PREFIX}alarm-{self.token()}"}
        what = f": {label}" if label else ""
        return ToolPlan("alarm.set", args, f"Remind you {when.strftime('%a %d %b at %H:%M')}{what}",
                        Category.CREATE_EVENT, audit="alarm.set")

    def plan_timer_list(self):
        return ToolPlan("timer.list", {}, "List ECHO's timers and alarms", Category.COMPUTE,
                        audit="timer.list")

    def plan_timer_cancel(self):
        return ToolPlan("timer.cancel", {}, "Cancel all of ECHO's timers and alarms",
                        Category.CREATE_EVENT, audit="timer.cancel")

    def plan_open_app(self, name):
        found = find_app(name, self.dirs)
        if found is None:
            raise ToolError(f"I could not find an app called “{name}” on this computer.")
        app_id, display, _ = found
        return ToolPlan("app.open", {"app": app_id}, f"Open {display}", Category.OPEN,
                        target_app=app_id, target_name=display,
                        audit=f"app.open {app_id}")

    def plan_email(self, to, subject="", body=""):
        if not re.fullmatch(r"[^@\s,;<>]+@[^@\s,;<>]+\.[A-Za-z]{2,}", to):
            raise ToolError(f"“{to}” is not an email address.")
        about = f" about “{subject}”" if subject else ""
        return ToolPlan("email.draft", {"to": to, "subject": subject, "body": body},
                        f"Draft an email to {to}{about} in your mail app (you send it)",
                        Category.DRAFT, audit="email.draft to 1 recipient")

    def plan_calendar(self, title, start, minutes=60):
        args = {"title": title, "start": start.strftime("%Y-%m-%dT%H:%M"), "minutes": int(minutes),
                "uid": f"{self.token()}{self.token()}@echo.aevora"}
        return ToolPlan("calendar.draft", args,
                        f"Draft “{title}” on {start.strftime('%a %d %b at %H:%M')} in your "
                        "calendar app (you save it)", Category.DRAFT, audit="calendar.draft 1 event")

    def plan_map(self, query):
        return ToolPlan("map.search", {"query": query},
                        f"Search OpenStreetMap for “{query}” in your browser (the search goes "
                        "to openstreetmap.org)", Category.WEB, audit="map.search")

    def plan_sms(self, to, text):  # E23
        return self.phone.plan_sms(to, text)

    def plan_call(self, to):  # E23
        return self.phone.plan_call(to)

    def plan(self, intent):
        """intents.Intent -> ToolPlan."""
        return getattr(self, f"plan_{intent.tool}")(**intent.params)

    # --- what would run ----------------------------------------------------------------
    def commands(self, plan):
        """The exact argument lists a plan runs, in order."""
        a = plan.args
        notify = ["notify-send", f"--app-name=ECHO", f"--icon={ICON}", "--urgency=critical",
                  "--hint=string:sound-name:alarm-clock-elapsed", "--"]  # then summary and body, never options
        if plan.tool == "timer.set":
            text = a["label"] or f"{duration_text(a['seconds'])} is up."
            return [["systemd-run", "--user", "--expand-environment=no", f"--unit={a['unit']}",
                     f"--description=ECHO timer: {duration_text(a['seconds'])}",
                     f"--on-active={a['seconds']}s", "--timer-property=AccuracySec=1s", "--",
                     *notify, "Timer", text]]
        if plan.tool == "alarm.set":
            return [["systemd-run", "--user", "--expand-environment=no", f"--unit={a['unit']}",
                     f"--description=ECHO reminder: {a['at']}", f"--on-calendar={a['at']}",
                     "--timer-property=AccuracySec=1s", "--",
                     *notify, "Reminder", a["label"] or "It is time."]]
        if plan.tool == "timer.list":
            return [["systemctl", "--user", "list-timers", "--all", "--output=json",
                     *TRANSIENT_TIMERS]]
        if plan.tool == "timer.cancel":
            # only the transient timers and alarms: reminders and the briefing (E19, E20) are
            # aevora-echo-<token> / aevora-echo-briefing and have their own cancel
            return [["systemctl", "--user", "stop", *TRANSIENT_TIMERS]]
        if plan.tool == "app.open":
            if self.which("gtk-launch"):
                return [["gtk-launch", a["app"]]]
            found = find_app(a["app"], self.dirs)
            return [["kioclient", "exec", str(found[2]) if found else a["app"]]]
        if plan.tool == "email.draft":
            query = "&".join(f"{k}={quote(a[k], safe='')}" for k in ("subject", "body") if a[k])
            return [["xdg-open", f"mailto:{quote(a['to'], safe='@')}" + (f"?{query}" if query else "")]]
        if plan.tool == "calendar.draft":
            return [["xdg-open", str(self._ics_path(a))]]
        if plan.tool == "map.search":
            return [["xdg-open", "https://www.openstreetmap.org/search?query=" + quote(a["query"], safe="")]]
        if plan.tool.startswith("phone."):  # E23
            return [self.phone.command(plan)]
        return []

    def _ics_path(self, a):
        return self.drafts_dir / f"echo-{a['uid'].split('@')[0]}.ics"

    @staticmethod
    def ics_text(a):
        start = datetime.strptime(a["start"], "%Y-%m-%dT%H:%M")
        end = start + timedelta(minutes=a["minutes"])
        title = re.sub(r"([,;\\])", r"\\\1", a["title"]).replace("\n", " ")
        stamp = time.strftime("%Y%m%dT%H%M%SZ", time.gmtime())
        return "\r\n".join([
            "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Aevora//ECHO//EN", "BEGIN:VEVENT",
            f"UID:{a['uid']}", f"DTSTAMP:{stamp}", f"DTSTART:{start:%Y%m%dT%H%M%S}",
            f"DTEND:{end:%Y%m%dT%H%M%S}", f"SUMMARY:{title}", "END:VEVENT", "END:VCALENDAR", ""])

    # --- execution ---------------------------------------------------------------------
    def execute(self, plan, grant):
        """Run plan if grant is valid for exactly it (raises guardian.GrantRefused otherwise)."""
        self.guardian.redeem(grant, plan.tool, plan.args)
        try:
            result = self._execute(plan)
        except (OSError, subprocess.SubprocessError, ToolError) as e:
            result = ToolResult(False, f"That did not work: {e}")
        self.guardian.record_outcome(plan, result.ok, result.text)
        return result

    def _execute(self, plan):
        a = plan.args
        if plan.tool == "calc.evaluate":
            return ToolResult(True, f"{a['expression']} = {format_number(calculate(a['expression']))}")
        if plan.tool.startswith("phone."):  # E23: after the grant was redeemed in execute()
            return ToolResult(*self.phone.execute(plan))
        if plan.tool == "app.open" and is_sensitive_app(plan.target_app, plan.target_name):
            raise ToolError("Guardian keeps that app off-limits.")  # even with a grant
        if plan.tool == "calendar.draft":
            self.drafts_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
            os.chmod(self.drafts_dir, 0o700)
            fd = os.open(self._ics_path(a), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8", newline="") as f:
                f.write(self.ics_text(a))
            os.chmod(self._ics_path(a), 0o600)
        outputs = []
        for argv in self.commands(plan):
            done = self.run(argv)
            if done.returncode != 0:
                detail = (done.stderr or "").strip().splitlines()[-1:] or [f"exit {done.returncode}"]
                return ToolResult(False, f"That did not work: {detail[0]}")
            outputs.append(done.stdout or "")
        if plan.tool == "timer.list":
            return ToolResult(True, self._timer_list_text(outputs[0]))
        done_text = {"timer.set": f"Timer set for {duration_text(a.get('seconds', 0))}.",
                     "alarm.set": f"Reminder set for {a.get('at', '')[:16]}.",
                     "timer.cancel": "All of ECHO's timers and alarms are cancelled.",
                     "app.open": f"Opened {plan.target_name or a.get('app')}.",
                     "email.draft": "The draft is open in your mail app.",
                     "calendar.draft": "The event is open in your calendar app to save.",
                     "map.search": "OpenStreetMap is open in your browser."}
        return ToolResult(True, done_text[plan.tool])

    def _timer_list_text(self, output):
        try:
            rows = json.loads(output or "[]")
        except ValueError:
            rows = []
        lines = []
        for row in rows:
            when = datetime.fromtimestamp(row.get("next", 0) / 1e6).strftime("%a %H:%M:%S")
            lines.append(f"- {row.get('unit', '').removesuffix('.timer')}: next at {when}")
        return "\n".join(["ECHO's timers and alarms:", *lines]) if lines else \
            "ECHO has no timers or reminders set."
