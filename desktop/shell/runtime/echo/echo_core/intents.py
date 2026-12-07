"""Tool intents from chat text, found by a small deterministic parser.

Phase 1 choice: engine.stream_chat does not pass OpenAI `tools` to llama-server, and a small
model's function calls would need their own checking. Clear phrases ("set a timer for 1 minute",
"remind me at 7am", "what is 23*19", "open Dolphin", "email bob@example.com about lunch", "show
Lagos on a map") are matched here instead: same text, same plan, every time, and nothing the
model writes can start an action. Anything else goes to the model as a normal question.
"""
import re
from dataclasses import dataclass, field
from datetime import datetime, timedelta


@dataclass(frozen=True)
class Intent:
    tool: str            # Toolbox.plan_<tool>
    params: dict = field(default_factory=dict)


NUMBER_WORDS = {"a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6,
                "ten": 10, "fifteen": 15, "twenty": 20, "thirty": 30, "half an": 0.5, "half a": 0.5}
UNITS = {"s": 1, "sec": 1, "secs": 1, "second": 1, "seconds": 1, "m": 60, "min": 60, "mins": 60,
         "minute": 60, "minutes": 60, "h": 3600, "hr": 3600, "hrs": 3600, "hour": 3600, "hours": 3600}
_AMOUNT = r"(\d+(?:\.\d+)?|half an?|an?|one|two|three|four|five|six|ten|fifteen|twenty|thirty)"
_UNIT = r"(seconds?|secs?|minutes?|mins?|hours?|hrs?|[smh])"
_DURATION = re.compile(_AMOUNT + r"\s*" + _UNIT + r"\b", re.I)
_TIME = r"(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)?"
_DAY = r"(today|tonight|tomorrow|on\s+(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday))"
_ARITH = r"[\d\s.,+\-*/×÷x^%()]+"
_NOT_NAMES = {"me", "it", "him", "her", "them", "us", "you", "this", "that", "someone", "somebody"}
WEEKDAYS = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]


def _seconds(text):
    total, pos = 0.0, 0
    for m in _DURATION.finditer(text):
        if text[pos:m.start()].strip(" ,and") != "":
            return None
        amount = m.group(1).lower()
        total += (NUMBER_WORDS[amount] if amount in NUMBER_WORDS else float(amount)) \
            * UNITS[m.group(2).lower()]
        pos = m.end()
    return int(total) if total and text[pos:].strip(" .!") == "" else None


def _when(now, day, hour, minute, meridiem):
    hour, minute = int(hour), int(minute or 0)
    meridiem = (meridiem or "").replace(".", "").lower()
    if meridiem == "pm" and hour < 12:
        hour += 12
    elif meridiem == "am" and hour == 12:
        hour = 0
    if hour > 23 or minute > 59:
        return None
    base = now.replace(hour=hour, minute=minute, second=0, microsecond=0)
    day = (day or "").lower()
    if day == "tomorrow":
        return base + timedelta(days=1)
    if day.startswith("on "):
        ahead = (WEEKDAYS.index(day.split()[-1]) - now.weekday()) % 7 or 7
        return base + timedelta(days=ahead)
    return base if base > now or day in ("today", "tonight") else base + timedelta(days=1)


def _who(who, strict):
    """A phone number, or a name of up to four words (capitalised when strict), else None."""
    who = who.strip()
    if re.fullmatch(r"\+?\d[\d ()-]*\d", who):
        return who
    words = who.split()
    if not 1 <= len(words) <= 4 or words[0].lower() in _NOT_NAMES or not words[0][0].isalpha():
        return None
    return None if strict and not words[0][0].isupper() else who


_RELATIONS = {"mum", "mom", "mam", "mother", "dad", "father", "wife", "husband", "partner",
              "sister", "brother", "son", "daughter", "boss", "girlfriend", "boyfriend", "grandma",
              "gran", "granny", "grandad", "grandpa", "nan", "aunt", "auntie", "uncle", "cousin"}


def _contact(who):
    """A recipient that looks like a contact: a number, "my <relation>" (sent as the relation),
    or a name of one to three capitalised words; else None."""
    who = who.strip()
    words = who.split()
    if len(words) == 2 and words[0].lower() == "my" and words[1].lower() in _RELATIONS:
        return words[1]
    found = _who(who, strict=True)
    if found is None or re.fullmatch(r"\+?\d[\d ()-]*\d", found):
        return found
    return found if len(words) <= 3 and all(w[0].isupper() for w in words) else None


def parse(text, now=None):
    """Intent for text, or None when it is an ordinary question for the model."""
    now = now or datetime.now()
    said = re.sub(r"\s+", " ", text.strip())  # a text message keeps the person's own "?" or "."
    t = said.rstrip("?!. ")
    low = t.lower()

    m = re.fullmatch(r"(?:/timer|(?:please )?(?:set|start)(?: me)? (?:a |an )?timer(?: for)?|"
                     r"timer for) (.+)", t, re.I)
    if m and (seconds := _seconds(m.group(1))):
        return Intent("timer", {"seconds": seconds})

    m = re.fullmatch(r"(?:remind me|set (?:an? )?(?:alarm|reminder)|wake me(?: up)?)(?: to (.+?))?"
                     r" (?:at|for) " + _TIME + r"(?: " + _DAY + r")?(?: to (.+))?", t, re.I)
    if m:
        when = _when(now, m.group(5), m.group(2), m.group(3), m.group(4))
        if when:
            label = (m.group(1) or m.group(6) or "").strip()
            # E19: reminders are persistent user timers (routines.py); alarms stay transient
            persistent = re.match(r"remind me|set (?:a )?reminder", low)
            return Intent("reminder" if persistent else "alarm", {"when": when, "label": label})

    # E19 routines: "every weekday at 8 remind me to …", "remind me every monday at 9 to …"
    days = r"(?:every|each) (day|weekday|weekend|" + "|".join(WEEKDAYS) + r")"
    m = re.fullmatch(days + " at " + _TIME + r",? remind me(?: to)? (.+)", t, re.I) \
        or re.fullmatch(r"remind me(?: to)? (.+?) " + days + " at " + _TIME, t, re.I)
    if m:
        g = m.groups()
        label, g = (g[4], g[:4]) if m.re.pattern.startswith("(?:every") else (g[0], g[1:])
        hour, minute = int(g[1]), int(g[2] or 0)
        meridiem = (g[3] or "").replace(".", "").lower()
        hour = hour + 12 if meridiem == "pm" and hour < 12 else 0 if meridiem == "am" and hour == 12 else hour
        return Intent("routine", {"days": g[0].lower(), "hour": hour, "minute": minute,
                                  "label": label.strip()})
    m = re.fullmatch(r"(?:cancel|delete|remove|stop) (?:my |the |all |all my )?reminders?"
                     r"(?: (?:about|to|for|called) | )?(.*)", low)
    if m:
        return Intent("reminder_cancel", {"query": m.group(1).strip()})
    if re.fullmatch(r"(?:list|show)(?: me)? (?:all )?(?:my )?reminders|what reminders "
                    r"(?:do i have|are set)", low):
        return Intent("reminder_list")

    if re.fullmatch(r"(?:cancel|stop|delete|clear) (?:my |all |all my |the )?(?:timers?|alarms?)", low):
        return Intent("timer_cancel")
    if re.fullmatch(r"(?:list|show)(?: me)? (?:my )?(?:timers|alarms)|what (?:timers|"
                    r"alarms) (?:do i have|are set)", low):
        return Intent("timer_list")

    m = re.fullmatch(r"(?:what(?:'s| is)|calculate|calc|compute|/calc|work out) (" + _ARITH + ")", t, re.I) \
        or re.fullmatch(r"(" + _ARITH + r")\s*=?", t)
    if m and re.search(r"\d", m.group(1)) and re.search(r"\d\s*[-+*/×÷x^%]|\)\s*[-+*/×÷x^]", m.group(1)):
        return Intent("calc", {"expression": m.group(1).strip()})

    m = re.fullmatch(r"(?:draft |write |send )?(?:an? )?e-?mail(?: to)? (\S+@\S+?)(?: (?:about|re|"
                     r"regarding|saying) (.+))?", t, re.I)
    if m:
        return Intent("email", {"to": m.group(1), "subject": (m.group(2) or "").strip()})

    m = re.fullmatch(r"(?:show|find|locate|where is) (.+?) on (?:a |the )?map|(?:map of|"
                     r"open ?street ?map) (.+)", t, re.I)
    if m:
        return Intent("map", {"query": (m.group(1) or m.group(2)).strip()})

    m = re.fullmatch(r"(?:add|put|schedule|create|draft)(?: an? (?:event|meeting))? (.+?)"
                     r"(?: (?:to|in|on) (?:my |the )?calendar)? " + _DAY + " at " + _TIME, t, re.I)
    if m and ("calendar" in low or low.startswith("schedule")):
        when = _when(now, m.group(2), m.group(3), m.group(4), m.group(5))
        if when:
            return Intent("calendar", {"title": m.group(1).strip(), "start": when})

    # E23 phone (phone.py): the text is exactly what was said, its own punctuation included; a
    # card shows it before sending. The recipient must look like a contact (a number, "my mum",
    # or one to three capitalised words), so "Text summarisation is a task that …" and "Message
    # passing is a technique that …" stay questions for the model.
    m = re.fullmatch(r"(?:please )?(?:send )?(?:an? )?(?:text message|text|sms|message)(?: to)? (.+?)"
                     r"(?: saying| that says| to say| that|:) (.+)", said, re.I)
    if m and (who := _contact(m.group(1))):
        return Intent("sms", {"to": who, "text": m.group(2).strip()})
    m = re.fullmatch(r"(?:text|sms) (\+?\d[\d ()-]*\d|\S+) (.+)", said, re.I)
    if m and (who := _who(m.group(1), strict=True)):
        return Intent("sms", {"to": who, "text": m.group(2).strip()})
    m = re.fullmatch(r"(?:please )?(?:call|ring|phone|dial)(?: up)? (.+?)"
                     r"(?: (?:on|from|with) (?:my|the) phone)?", t, re.I)
    if m and (who := _who(m.group(1), strict=True)) and len(who.split()) <= 3:
        return Intent("call", {"to": who})
    # E21 screen help: KDE's portal asks the person each time (echo_core/screen.py)
    if re.fullmatch(r"(?:(?:can you |please )?(?:what(?:'s| is) on my screen|help me with this "
                    r"(?:window|screen|app)|explain (?:this|my) (?:screen|window))|look at my screen)",
                    low):
        return Intent("screen", {"question": t})

    m = re.fullmatch(r"(?:open|launch) (?:the )?(.+?)(?: app)?", t, re.I)
    if m and len(m.group(1).split()) <= 3:
        return Intent("open_app", {"name": m.group(1).strip()})
    return None


# --- digest (E22): asks for the notification digest; not a tool, so parse() never returns it ---
_DIGEST = re.compile(r"(?:what (?:did|have) i miss(?:ed)?|what'?s new|(?:summari[sz]e|sum up|show|"
                     r"read)(?: me)? (?:my |the )?(?:recent )?notifications|(?:my |the )?notification "
                     r"(?:digest|summary))(?: please)?", re.I)


def digest_request(text):
    """True when text asks for the notification digest ("what did I miss")."""
    t = re.sub(r"\s+", " ", text.strip()).rstrip("?!. ")
    return _DIGEST.fullmatch(t) is not None
