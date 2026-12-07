"""Phone hand-offs through KDE Connect (E23, ARCHITECTURE section 13 Phase 5): send a text, or put
a number in the phone's dialler.

Everything goes through `kdeconnect-cli` as an argument list, never a shell, with each value glued
to its option (`--send-sms=<text>`), so a text that starts with "-" stays text; Qt's parser takes
everything after the first "=" as the value. kdeconnect-cli has no dial verb: like KDE Connect's own
tel: handler (kdeconnect-handler, "Device to call %1 with:"), ECHO shares a tel: URL, which the
phone opens in its dialler; the person presses call there.

Names are looked up in the contacts KDE Connect syncs as vCards under
$XDG_DATA_HOME/kpeoplevcard/kdeconnect-<device id>/, read when needed and kept only in memory.
Sending and dialling are guardian.Category.SEND and CALL (tier 3): always a review card, and the
grant is bound to the device, the number and the exact text.
"""
import os
import quopri
import re
import subprocess
from dataclasses import dataclass
from pathlib import Path

from .guardian import Category, ToolPlan
from .tools import ToolError

CLI = "kdeconnect-cli"
TIMEOUT = 10  # seconds for one kdeconnect-cli call
NO_PHONE = "No phone is connected through KDE Connect."
NUMBER = re.compile(r"\+?\d{3,15}")


class PhoneError(ToolError):
    """No phone, no such contact, more than one contact by that name …"""


@dataclass(frozen=True)
class Device:
    id: str
    name: str


@dataclass(frozen=True)
class Contact:
    name: str
    number: str


def _run(argv):
    return subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                          timeout=TIMEOUT, check=False)


def normalise_number(text):
    """"+44 7700 900-123" -> "+447700900123", or None if it is not a phone number."""
    text = re.sub(r"^tel:", "", (text or "").strip(), flags=re.I)
    number = re.sub(r"[\s().\-/]", "", text)
    return number if NUMBER.fullmatch(number) else None


def parse_devices(output):
    """Devices from `kdeconnect-cli -a --id-name-only`: one "<id> <name>" per line on stdout."""
    devices = []
    for line in (output or "").splitlines():
        device_id, _, name = line.strip().partition(" ")
        if device_id:
            devices.append(Device(device_id, name.strip() or device_id))
    return devices


# --- vCards --------------------------------------------------------------------------------
def _unfold(text):
    """vCard lines with folded continuations joined (RFC 6350 3.2; 2.1 soft line breaks too)."""
    lines = []
    for raw in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        if raw[:1] in (" ", "\t") and lines:
            lines[-1] += raw[1:]
        elif lines and lines[-1].endswith("=") and "QUOTED-PRINTABLE" in lines[-1].upper():
            lines[-1] = lines[-1][:-1] + raw
        else:
            lines.append(raw)
    return lines


def _value(params, value):
    params = [p.upper() for p in params]
    if "ENCODING=QUOTED-PRINTABLE" in params or "QUOTED-PRINTABLE" in params:
        charset = next((p.split("=", 1)[1] for p in params if p.startswith("CHARSET=")), "UTF-8")
        try:
            value = quopri.decodestring(value.encode("ascii", "replace")).decode(charset, "replace")
        except LookupError:
            value = quopri.decodestring(value.encode("ascii", "replace")).decode("utf-8", "replace")
    return re.sub(r"\\([,;\\])", r"\1", value).replace("\\n", " ").strip()


def parse_vcards(text):
    """[(name, [(number, is_mobile)])] for each card that has a name and at least one number."""
    cards, name, numbers = [], "", []
    for line in _unfold(text):
        key, sep, value = line.partition(":")
        if not sep:
            continue
        prop, *params = key.split(";")
        prop = prop.rsplit(".", 1)[-1].upper()  # item1.TEL -> TEL
        if prop == "BEGIN":
            name, numbers = "", []
        elif prop == "FN":
            name = _value(params, value)
        elif prop == "N" and not name:
            parts = [p for p in _value(params, value).split(";") if p]
            name = " ".join(reversed(parts[:2]))
        elif prop == "TEL":
            number = normalise_number(_value(params, value))
            mobile = any(re.search(r"CELL|MOBILE", p, re.I) for p in params)
            if number:
                numbers.append((number, mobile))
        elif prop == "END" and name and numbers:
            cards.append((name, numbers))
    return cards


def _key(device_id):
    return re.sub(r"[^0-9a-z]", "", device_id.lower())


class Phone:
    def __init__(self, run=_run, contacts_root=None):
        self.run = run
        home = os.environ.get("XDG_DATA_HOME", "")
        base = Path(home) if os.path.isabs(home) else Path.home() / ".local/share"
        self.contacts_root = Path(contacts_root) if contacts_root else base / "kpeoplevcard"

    # --- devices -------------------------------------------------------------------------
    def devices(self):
        """Paired phones KDE Connect can reach now (none if KDE Connect is missing or fails)."""
        try:
            done = self.run([CLI, "--list-available", "--id-name-only"])
        except (OSError, subprocess.SubprocessError):
            return []
        return parse_devices(done.stdout) if done.returncode == 0 else []

    def device(self):
        """The phone to use: the first reachable one (the review card names it)."""
        found = self.devices()
        if not found:
            raise PhoneError(NO_PHONE)
        return found[0]

    def status(self):
        """One line for Settings: the connected phone's name, or why there is none."""
        found = self.devices()
        if not found:
            return NO_PHONE
        names = ", ".join(d.name for d in found)
        return f"{names} (connected)"

    # --- contacts ------------------------------------------------------------------------
    def _contact_dir(self, device):
        exact = self.contacts_root / f"kdeconnect-{device.id}"
        if exact.is_dir():
            return exact
        try:  # ids are written with and without separators in different releases
            for path in self.contacts_root.glob("kdeconnect-*"):
                if path.is_dir() and _key(path.name[len("kdeconnect-"):]) == _key(device.id):
                    return path
        except OSError:
            pass
        return None

    def contacts(self, device):
        directory = self._contact_dir(device)
        if directory is None:
            return []
        out = []
        for path in sorted(directory.glob("*.vcf")):
            try:
                text = path.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            for name, numbers in parse_vcards(text):
                mobiles = [n for n, mobile in numbers if mobile]
                out.append(Contact(name, (mobiles or [numbers[0][0]])[0]))
        return out

    def lookup(self, device, name):
        """The one contact called name: an exact name first, else every word of name in it."""
        wanted = name.casefold().split()
        everyone = self.contacts(device)
        exact = [c for c in everyone if c.name.casefold().split() == wanted]
        found = exact or [c for c in everyone if set(wanted) <= set(c.name.casefold().split())]
        unique = {(c.name, c.number): c for c in found}
        if not unique:
            raise PhoneError(f"I could not find “{name}” in the contacts {device.name} shares "
                             "through KDE Connect.")
        if len({c.number for c in unique.values()}) > 1:  # two "Mum"s with two numbers too
            listed = ", ".join(f"“{c.name}” (number ending {c.number[-3:]})"
                               for c in sorted(unique.values(), key=lambda c: (c.name, c.number))[:5])
            raise PhoneError(f"Which {name} do you mean: {listed}? Say the full name or the number, "
                             f"for example “text {min(c.name for c in unique.values())} saying …”.")
        return next(iter(unique.values()))

    def recipient(self, device, who):
        """(name, number) for a contact name or a number someone said."""
        number = normalise_number(who)
        if number:
            return number, number
        contact = self.lookup(device, who)
        return contact.name, contact.number

    # --- plans ---------------------------------------------------------------------------
    def plan_sms(self, to, text):
        text = text.strip()
        if not text:
            raise PhoneError("What should the text say?")
        device = self.device()
        name, number = self.recipient(device, to)
        who = name if name == number else f"{name} ({number})"
        return ToolPlan("phone.sms", {"device": device.id, "number": number, "text": text},
                        f"Send a text from {device.name} to {who}: “{text}”", Category.SEND,
                        audit="phone.sms to 1 recipient")

    def plan_call(self, to):
        device = self.device()
        name, number = self.recipient(device, to)
        who = name if name == number else f"{name} ({number})"
        return ToolPlan("phone.call", {"device": device.id, "number": number},
                        f"Put {who} in the dialler on {device.name} (you press call on the phone)",
                        Category.CALL, audit="phone.call 1 number")

    # --- what runs -----------------------------------------------------------------------
    @staticmethod
    def command(plan):
        """The exact argument list: every value glued to its option, so none can be an option."""
        a = plan.args
        if plan.tool == "phone.sms":
            return [CLI, f"--device={a['device']}", f"--destination={a['number']}",
                    f"--send-sms={a['text']}"]
        if plan.tool == "phone.call":
            return [CLI, f"--device={a['device']}", f"--share=tel:{a['number']}"]
        raise PhoneError(f"unknown phone tool {plan.tool}")

    def execute(self, plan):
        """Run an approved plan (the Toolbox redeems the grant first). Returns (ok, text)."""
        if not NUMBER.fullmatch(plan.args.get("number", "")):
            raise PhoneError("That is not a phone number.")
        if plan.args["device"] not in {d.id for d in self.devices()}:
            return False, "Your phone is no longer connected through KDE Connect. Nothing was sent."
        done = self.run(self.command(plan))
        if done.returncode != 0:
            detail = (done.stderr or "").strip().splitlines()[-1:] or [f"exit {done.returncode}"]
            return False, f"That did not work: {detail[0]}"
        if plan.tool == "phone.sms":
            return True, "Your phone is sending the text."
        return True, "The number is in your phone's dialler. Press call there."
