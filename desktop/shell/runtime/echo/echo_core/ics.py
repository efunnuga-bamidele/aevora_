"""Today's events from an iCalendar (.ics) text, for the morning briefing (E20).

Small on purpose: folded lines, VEVENT's DTSTART/DTEND/SUMMARY/LOCATION, all-day dates, TZID
through zoneinfo, UTC "Z" and floating times (taken in the given zone), RRULE FREQ=DAILY/WEEKLY
with BYDAY, INTERVAL, UNTIL and COUNT, EXDATE, moved occurrences (RECURRENCE-ID) and cancelled
events. Anything else (DURATION, MONTHLY/YEARLY rules, RDATE, VTODO …) is ignored: such an event
shows only at its DTSTART. An event that does not parse, or whose dates run past year 1 or 9999,
is skipped, never the whole calendar; a rule is followed for at most MAX_STEPS days.
"""
from dataclasses import dataclass
from datetime import date, datetime, time, timedelta, timezone
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

WEEKDAYS = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
MAX_STEPS = 10_000  # days walked per recurring event (COUNT from 1970 would walk ~20 000)


@dataclass(frozen=True)
class Event:
    summary: str
    start: date          # a datetime (in the briefing's zone) unless all_day
    end: date
    all_day: bool
    location: str = ""


def unfold(text):
    """Content lines with RFC 5545 folding undone (a line starting with a space continues)."""
    lines = []
    for raw in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        if raw[:1] in (" ", "\t") and lines:
            lines[-1] += raw[1:]
        elif raw:
            lines.append(raw)
    return lines


def _split(line):
    """NAME;PARAM=V;…:VALUE → (NAME, {PARAM: V}, VALUE); a colon inside quotes is not the split."""
    quoted = False
    for i, ch in enumerate(line):
        if ch == '"':
            quoted = not quoted
        elif ch == ":" and not quoted:
            break
    else:
        return None
    name, *params = line[:i].split(";")
    return name.upper(), {k.upper(): v.strip('"') for k, _, v in (p.partition("=") for p in params)}, line[i + 1:]


def _text(value):
    out, i = [], 0
    while i < len(value):
        if value[i] == "\\" and i + 1 < len(value):
            out.append("\n" if value[i + 1] in "nN" else value[i + 1])
            i += 2
        else:
            out.append(value[i])
            i += 1
    return "".join(out).strip()


def _when(value, params, tz):
    """A date (all-day) or an aware datetime: Z is UTC, TZID through zoneinfo, floating is tz."""
    value = value.strip()
    if params.get("VALUE", "").upper() == "DATE" or len(value) == 8:
        return date(int(value[:4]), int(value[4:6]), int(value[6:8]))
    moment = datetime.strptime(value[:15], "%Y%m%dT%H%M%S")
    if value.endswith("Z"):
        return moment.replace(tzinfo=timezone.utc)
    if params.get("TZID"):
        try:
            return moment.replace(tzinfo=ZoneInfo(params["TZID"]))
        except (ZoneInfoNotFoundError, ValueError):
            pass  # an unknown zone (Outlook's Windows names): taken as local time
    return moment.replace(tzinfo=tz)


def _day(moment):
    return moment.date() if isinstance(moment, datetime) else moment


def _on(moment, day):
    """The same wall-clock time (and zone) on another day."""
    if isinstance(moment, datetime):
        return moment.replace(year=day.year, month=day.month, day=day.day)
    return day


def _until(value, tz):
    return _when(value, {}, tz)


def _passed(start, until):
    if isinstance(until, datetime) and isinstance(start, datetime):
        return start > until
    return _day(start) > _day(until)


def _starts(start, rule, first_day, last_day, tz):
    """Occurrence starts of a DAILY or WEEKLY rule falling from first_day to last_day."""
    freq = rule.get("FREQ", "").upper()
    if freq not in ("DAILY", "WEEKLY"):
        return [start]
    interval = max(1, int(rule.get("INTERVAL") or 1))
    count = int(rule["COUNT"]) if rule.get("COUNT") else None
    until = _until(rule["UNTIL"], tz) if rule.get("UNTIL") else None
    byday = {WEEKDAYS.index(d.strip()[-2:].upper()) for d in rule.get("BYDAY", "").split(",")
             if d.strip()[-2:].upper() in WEEKDAYS}
    if freq == "WEEKLY" and not byday:
        byday = {_day(start).weekday()}
    first = _day(start)
    week0 = first - timedelta(days=first.weekday())
    # COUNT needs every occurrence from the first; without it, start near the window.
    day = first if count is not None else max(first, first_day - timedelta(days=7 * interval))
    found, seen = [], 0
    for _ in range(MAX_STEPS):
        if day > last_day:
            break
        if freq == "DAILY":
            hit = (day - first).days % interval == 0 and (not byday or day.weekday() in byday)
        else:
            hit = ((day - week0).days // 7) % interval == 0 and day.weekday() in byday
        if hit:
            moment = _on(start, day)
            if until is not None and _passed(moment, until):
                break
            seen += 1
            if count is not None and seen > count:
                break
            if day >= first_day:
                found.append(moment)
        day += timedelta(days=1)
    return found


def _components(lines):
    """The VEVENTs as lists of (name, params, value); VALARM and other inner parts left out."""
    events, stack, current = [], [], None
    for line in lines:
        parsed = _split(line)
        if parsed is None:
            continue
        name, params, value = parsed
        if name == "BEGIN":
            stack.append(value.strip().upper())
            if stack[-1] == "VEVENT":
                current = []
        elif name == "END":
            if stack and stack.pop() == "VEVENT" and current is not None:
                events.append(current)
                current = None
        elif current is not None and stack and stack[-1] == "VEVENT":
            current.append((name, params, value))
    return events


def today_events(text, day, tz):
    """Events of one day (a date, in tz), all-day ones first, then by start time."""
    day_start = datetime.combine(day, time(), tz)
    day_end = day_start + timedelta(days=1)
    masters, moved = [], set()
    for props in _components(unfold(text)):
        try:
            ev = {"EXDATE": set()}
            for name, params, value in props:
                if name in ("DTSTART", "DTEND", "RECURRENCE-ID"):
                    ev[name] = _when(value, params, tz)
                elif name == "EXDATE":
                    ev["EXDATE"].update(_when(v, params, tz) for v in value.split(",") if v.strip())
                elif name == "RRULE":
                    ev["RRULE"] = {k.upper(): v for k, _, v in (p.partition("=") for p in value.split(";"))}
                elif name in ("SUMMARY", "LOCATION", "UID", "STATUS"):
                    ev[name] = _text(value)
            if "DTSTART" not in ev:
                continue
            if "RECURRENCE-ID" in ev:
                moved.add((ev.get("UID"), ev["RECURRENCE-ID"]))
                ev.pop("RRULE", None)
            masters.append(ev)
        except (ValueError, IndexError, KeyError):
            continue
    found = []
    for ev in masters:
        if ev.get("STATUS", "").upper() == "CANCELLED":
            continue
        try:
            found += _occurrences(ev, day, day_start, day_end, moved, tz)
        except (ValueError, IndexError, OverflowError):  # e.g. 99991231 + 1 day: skip the event
            continue
    return sorted(found, key=lambda x: (not x.all_day, x.start if not x.all_day else day_start,
                                        x.summary))


def _occurrences(ev, day, day_start, day_end, moved, tz):
    """The Events of one parsed VEVENT that touch day."""
    found = []
    start = ev["DTSTART"]
    all_day = not isinstance(start, datetime)
    end = ev.get("DTEND") or (start + timedelta(days=1) if all_day else start)
    if isinstance(end, datetime) != isinstance(start, datetime):  # mixed: ignore DTEND
        end = start + timedelta(days=1) if all_day else start
    length = end - start
    span = max(length.days, 1) if all_day else 0
    try:
        if "RRULE" in ev:
            back = timedelta(days=span) if all_day else length
            starts = _starts(start, ev["RRULE"], day - back - timedelta(days=1), day, tz)
        else:
            starts = [start]
    except (ValueError, IndexError):
        starts = [start]
    for s in starts:
        if "RRULE" in ev and ((ev.get("UID"), s) in moved or s in ev["EXDATE"]
                              or _day(s) in ev["EXDATE"]):
            continue
        e = s + length
        if all_day:
            if s <= day < s + timedelta(days=span):
                found.append(Event(ev.get("SUMMARY", ""), s, s + timedelta(days=span), True,
                                   ev.get("LOCATION", "")))
        elif s < day_end and (e > day_start or s >= day_start):
            found.append(Event(ev.get("SUMMARY", ""), s.astimezone(tz), e.astimezone(tz), False,
                               ev.get("LOCATION", "")))
    return found
