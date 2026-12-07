"""Guardian: what ECHO may do on this computer (ARCHITECTURE section 9, INVENTORY section 6).

Every action a tool would take is a ToolPlan with a category and risk tier. Guardian decides
ALLOW, ASK_FIRST or BLOCK from the chosen preset and the floors, which no preset can lift:
purchases, banking and password apps, and secret-looking text are always blocked; tier 3 and up
is never allowed without asking. An action runs only with a grant: an HMAC-SHA256 token bound to
the tool name and the exact arguments, used once, valid for a few minutes, and void after the
kill switch. Every decision and outcome is one row in the audit log (audit.db); the log holds the
tool, its category and a short summary, never the conversation.
"""
import hashlib
import hmac
import json
import re
import secrets
import sqlite3
import threading
import time
from dataclasses import dataclass, field
from enum import Enum

from . import paths

GRANT_VERSION = "echo.guardian.action.v1"
GRANT_SECONDS = 300      # a grant (and a review card) is good for five minutes
SUMMARY_CHARS = 120      # audit summaries are cut to this length


class Decision(str, Enum):
    ALLOW = "allow"
    ASK_FIRST = "ask_first"
    BLOCK = "block"


class Category(Enum):
    """Action categories (Android guardian.ActionCategory); TIERS gives each one's risk tier."""
    COMPUTE = "compute"
    READ_MEMORY = "read_memory"
    OPEN = "open"
    DRAFT = "draft"
    CREATE_EVENT = "create_event"
    WRITE_MEMORY = "write_memory"
    RUN_ROUTINE = "run_routine"
    WEB = "web"
    TAP = "tap"
    TYPE_TEXT = "type_text"
    SEND = "send"
    POST = "post"
    SHARE = "share"
    CALL = "call"
    CHANGE_SETTING = "change_setting"
    INSTALL = "install"
    LOCATION_SHARE = "location_share"
    DELETE = "delete"
    PURCHASE = "purchase"

    @property
    def tier(self):
        return TIERS[self]


# 0 harmless … 5 never automated
TIERS = {
    Category.COMPUTE: 0,
    Category.READ_MEMORY: 1, Category.OPEN: 1, Category.DRAFT: 1,
    Category.CREATE_EVENT: 2, Category.WRITE_MEMORY: 2, Category.RUN_ROUTINE: 2, Category.WEB: 2,
    Category.TAP: 3, Category.TYPE_TEXT: 3, Category.SEND: 3, Category.POST: 3,
    Category.SHARE: 3, Category.CALL: 3,
    Category.CHANGE_SETTING: 4, Category.INSTALL: 4, Category.LOCATION_SHARE: 4,
    Category.DELETE: 4,
    Category.PURCHASE: 5,
}


@dataclass(frozen=True)
class Preset:
    id: str
    name: str
    description: str
    advanced: bool  # Operator and Autopilot: only after the explicit setting

    def decide(self, category):
        tier = category.tier
        if self.id == "conversation":
            return Decision.ALLOW if tier == 0 else Decision.BLOCK
        if self.id == "observer":
            if tier == 0:
                return Decision.ALLOW
            return Decision.ASK_FIRST if category is Category.READ_MEMORY else Decision.BLOCK
        if self.id == "operator":
            if tier <= 1 or category in (Category.TAP, Category.TYPE_TEXT):
                return Decision.ALLOW
            return Decision.ASK_FIRST
        if self.id == "autopilot":
            return Decision.ALLOW if tier <= 2 else Decision.ASK_FIRST
        # assistant (the default): sums run, everything else is reviewed first
        return Decision.ALLOW if tier == 0 else Decision.ASK_FIRST


PRESETS = (
    Preset("conversation", "Conversation", "ECHO only talks and works out sums. No actions.", False),
    Preset("observer", "Observer", "ECHO may ask to read what you saved. Nothing else.", False),
    Preset("assistant", "Assistant", "ECHO prepares timers, drafts and hand-offs; you approve "
           "each one.", False),
    Preset("operator", "Operator", "ECHO may open apps and draft without asking. Needs the "
           "advanced setting.", True),
    Preset("autopilot", "Autopilot", "Timers, events and routines run without asking. Needs the "
           "advanced setting.", True),
)
PRESETS_BY_ID = {p.id: p for p in PRESETS}
DEFAULT_PRESET = "assistant"


# --- floors --------------------------------------------------------------------------------
SENSITIVE_APP_IDS = frozenset({
    "org.kde.kwalletmanager", "org.kde.kwalletmanager5", "kwalletmanager5-kwalletd",
    "org.kde.kwalletd", "org.kde.ksecretd", "org.kde.ksshaskpass", "org.kde.secretprompter",
    "org.kde.polkit-kde-authentication-agent-1",
    "org.keepassxc.KeePassXC", "com.bitwarden.desktop", "bitwarden", "1password",
    "com.onepassword.OnePassword", "org.gnome.seahorse.Application", "org.gnome.World.Secrets",
    "com.authy.Authy", "proton-pass", "me.proton.Pass",
})
# Name heuristic (Android SensitiveApps.NAME_HEURISTIC, widened for desktop ids). "pay" only at
# the start of a word, so "display" and "playlist" stay ordinary.
SENSITIVE_APP_NAME = re.compile(
    r"bank|wallet|(?<![a-z])pay|authenticator|password|passwd|vault|keepass|bitwarden|"
    r"1password|secret|askpass|polkit|seahorse", re.I)
# System Settings pages that guard the computer itself.
SECURITY_KCM = re.compile(
    r"^kcm_(users|screenlocker|firewall|app-permissions|plasmalogin|sddm|kwallet\w*|kaccounts|"
    r"krdpserver|fingerprint|polkit\w*|secureboot)$", re.I)


def is_sensitive_app(app_id, name=""):
    """Password managers, banking and wallet apps, KWallet, System Settings security pages."""
    app_id = (app_id or "").removesuffix(".desktop")
    return (app_id in SENSITIVE_APP_IDS or bool(SECURITY_KCM.match(app_id))
            or bool(SENSITIVE_APP_NAME.search(app_id)) or bool(SENSITIVE_APP_NAME.search(name or "")))


CARD_SHAPE = re.compile(r"(?<!\d)(?:\d[ -]?){12,18}\d(?!\d)")
IBAN = re.compile(r"\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]{4}){2,7}(?: ?[A-Z0-9]{1,4})?\b")
SECRET_WORD = re.compile(
    r"\b(?:password|passcode|passwd|pin|otp|cvv|cvc|security code|one[- ]time code|"
    r"verification code)\b\s*(?:is|:|=)\s*\S+", re.I)
CREDENTIAL = re.compile(
    r"\bsk-[A-Za-z0-9_-]{16,}|\bghp_[A-Za-z0-9]{20,}|\bAIza[0-9A-Za-z_-]{20,}|"
    r"-----BEGIN [A-Z ]*PRIVATE KEY-----|\b(?:password|passwd|secret|token)\s*=\s*\S+", re.I)


def _luhn(digits):
    total = 0
    for i, d in enumerate(reversed(digits)):
        n = int(d) * (2 if i % 2 else 1)
        total += n - 9 if n > 9 else n
    return total % 10 == 0


def looks_secret(text):
    """Card numbers (Luhn-checked), IBANs, PINs and codes, API keys, private keys."""
    for m in CARD_SHAPE.finditer(text):
        digits = re.sub(r"\D", "", m.group())
        if 13 <= len(digits) <= 19 and _luhn(digits):
            return True
    return bool(IBAN.search(text) or SECRET_WORD.search(text) or CREDENTIAL.search(text))


def _strings(value):
    if isinstance(value, str):
        yield value
    elif isinstance(value, dict):
        for v in value.values():
            yield from _strings(v)
    elif isinstance(value, (list, tuple)):
        for v in value:
            yield from _strings(v)


# A phone number the person is texting or calling is a destination, not a secret: 13-15 digit
# international numbers (+234 …) pass the card check about one time in ten. The text still is checked.
DESTINATION_ARGS = {"phone.sms": ("number",), "phone.call": ("number",)}


def _floor_args(plan):
    skip = DESTINATION_ARGS.get(plan.tool, ())
    return {k: v for k, v in plan.args.items() if k not in skip}


def canonical_args(args):
    """The one byte string a set of arguments signs as: sorted keys, no spaces, UTF-8."""
    return json.dumps(args, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode()


# --- plans, verdicts, grants ---------------------------------------------------------------
@dataclass(frozen=True)
class ToolPlan:
    """One prepared action: what would run, in words a person can review."""
    tool: str
    args: dict
    summary: str
    category: Category
    target_app: str = ""  # the .desktop id the action opens, if any
    target_name: str = ""
    audit: str = ""  # generic words for audit.db: never what the person typed (summary has that)

    @property
    def tier(self):
        return self.category.tier


@dataclass(frozen=True)
class Verdict:
    decision: Decision
    reason: str
    epoch: int
    at: float


@dataclass(frozen=True)
class Grant:
    id: str
    tool: str
    args_sha256: str
    expires: float
    epoch: int
    mac: str = field(repr=False)


class GrantRefused(Exception):
    """A grant was missing, forged, replayed, for other arguments, expired or stopped."""


class PresetLocked(Exception):
    """Operator and Autopilot need the advanced setting in guardian.json."""


# --- audit ---------------------------------------------------------------------------------
class AuditLog:
    """One row per decision or outcome in $XDG_DATA_HOME/aevora/echo/audit.db."""

    def __init__(self, path, clock=time.time):
        self.clock = clock
        if str(path) != ":memory:":
            path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.Lock()
        self.db = sqlite3.connect(str(path), check_same_thread=False)  # tools finish on threads
        with self.db:
            self.db.executescript("""
                CREATE TABLE IF NOT EXISTS audit (
                    id INTEGER PRIMARY KEY, at REAL NOT NULL, event TEXT NOT NULL,
                    tool TEXT NOT NULL, category TEXT NOT NULL, tier INTEGER NOT NULL,
                    preset TEXT NOT NULL, reason TEXT NOT NULL, summary TEXT NOT NULL);
                PRAGMA user_version = 1;
            """)

    def record(self, event, tool="", category="", tier=0, preset="", reason="", summary=""):
        summary = summary if len(summary) <= SUMMARY_CHARS else summary[:SUMMARY_CHARS - 1] + "…"
        with self._lock, self.db:
            self.db.execute(
                "INSERT INTO audit (at, event, tool, category, tier, preset, reason, summary) "
                "VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                (self.clock(), event, tool, category, tier, preset, reason, summary))

    def recent(self, limit=50):
        with self._lock:
            rows = self.db.execute(
                "SELECT at, event, tool, category, tier, preset, reason, summary FROM audit "
                "ORDER BY id DESC LIMIT ?", (limit,)).fetchall()
        keys = ("at", "event", "tool", "category", "tier", "preset", "reason", "summary")
        return [dict(zip(keys, r)) for r in rows]

    def close(self):
        with self._lock:
            self.db.close()


# --- Guardian ------------------------------------------------------------------------------
def process_grant_key():
    """Phase 1: a random key per process, so grants never outlive the window.

    Seam for sealing (ARCHITECTURE section 8): replace with the HKDF sub-key of the Secret
    Service master key (info GRANT_VERSION) and pass it as Guardian(key=...).
    """
    return secrets.token_bytes(32)


class Guardian:
    def __init__(self, audit, settings=None, key=None, clock=time.time, grant_seconds=GRANT_SECONDS):
        self.audit = audit
        self.settings = settings  # library.Settings over guardian.json, or None (defaults)
        self._key = key or process_grant_key()
        self.clock = clock
        self.grant_seconds = grant_seconds
        self._epoch = 0
        self._outstanding = {}  # grant id -> Grant; redeeming removes it (single use)
        self._lock = threading.Lock()
        preset = self._setting("preset", DEFAULT_PRESET)
        if preset not in PRESETS_BY_ID or not self.preset_available(preset):
            preset = DEFAULT_PRESET
        self._preset = preset

    def _setting(self, key, default):
        return self.settings.get(key, default) if self.settings is not None else default

    # --- presets -----------------------------------------------------------------------
    @property
    def preset(self):
        return self._preset

    @property
    def epoch(self):
        return self._epoch

    def advanced_allowed(self):
        """Operator/Autopilot only when guardian.json says "allow_advanced_presets": true."""
        return self._setting("allow_advanced_presets", False) is True

    def preset_available(self, preset_id):
        preset = PRESETS_BY_ID.get(preset_id)
        return preset is not None and (not preset.advanced or self.advanced_allowed())

    def set_preset(self, preset_id):
        if preset_id not in PRESETS_BY_ID:
            raise ValueError(f"no preset called {preset_id!r}")
        if not self.preset_available(preset_id):
            raise PresetLocked(f"{PRESETS_BY_ID[preset_id].name} needs the advanced setting")
        self._preset = preset_id
        if self.settings is not None:
            self.settings.set(preset=preset_id)
        self.audit.record("preset", preset=preset_id, reason="preset changed")

    # --- decisions ---------------------------------------------------------------------
    def _judge(self, plan):
        if plan.category is Category.PURCHASE:
            return Decision.BLOCK, "Purchases are never automated."
        if plan.target_app and is_sensitive_app(plan.target_app, plan.target_name):
            return Decision.BLOCK, "Password, wallet, banking and security apps stay off-limits."
        if any(looks_secret(s) for s in _strings(_floor_args(plan))):
            return Decision.BLOCK, "This looks like a password, code or card number."
        decision = PRESETS_BY_ID[self._preset].decide(plan.category)
        if decision is Decision.ALLOW and plan.tier >= 3:
            return Decision.ASK_FIRST, "Actions others can see are always reviewed."
        reasons = {Decision.ALLOW: "Allowed by the preset.",
                   Decision.ASK_FIRST: "Waiting for your confirmation.",
                   Decision.BLOCK: f"The {PRESETS_BY_ID[self._preset].name} preset does not "
                                   "allow this."}
        return decision, reasons[decision]

    def _record(self, event, plan, reason):
        # audit.db is plain: only the generic description goes in, never the summary
        self.audit.record(event, plan.tool, plan.category.name, plan.tier, self._preset, reason,
                          plan.audit or plan.tool)

    def evaluate(self, plan):
        decision, reason = self._judge(plan)
        self._record(decision.value, plan, reason)
        return Verdict(decision, reason, self._epoch, self.clock())

    def _issue(self, plan):
        grant_id = secrets.token_hex(16)
        args_sha = hashlib.sha256(canonical_args(plan.args)).hexdigest()
        expires = self.clock() + self.grant_seconds
        mac = self._mac(grant_id, plan.tool, args_sha, expires, self._epoch)
        grant = Grant(grant_id, plan.tool, args_sha, expires, self._epoch, mac)
        self._outstanding[grant_id] = grant
        return grant

    def _mac(self, grant_id, tool, args_sha, expires, epoch):
        message = "\n".join((GRANT_VERSION, grant_id, tool, args_sha, repr(expires), str(epoch)))
        return hmac.new(self._key, message.encode(), hashlib.sha256).hexdigest()

    def allow(self, plan, verdict):
        """A grant for an action the preset allows outright (no card)."""
        with self._lock:
            if verdict.decision is not Decision.ALLOW or self._judge(plan)[0] is not Decision.ALLOW:
                raise GrantRefused("This action needs your review.")
            self._check_fresh(verdict)
            return self._issue(plan)

    def approve(self, plan, verdict):
        """The person approved the review card: a grant for exactly this plan."""
        with self._lock:
            try:
                if verdict.decision is Decision.BLOCK or self._judge(plan)[0] is Decision.BLOCK:
                    raise GrantRefused("Guardian blocks this action.")
                self._check_fresh(verdict)
            except GrantRefused as e:
                self._record("refused", plan, str(e))
                raise
            self._record("approved", plan, "You approved it.")
            return self._issue(plan)

    def reject(self, plan):
        self._record("rejected", plan, "You rejected it.")

    def _check_fresh(self, verdict):
        if verdict.epoch != self._epoch:
            raise GrantRefused("ECHO was stopped after this was prepared.")
        if self.clock() - verdict.at > self.grant_seconds:
            raise GrantRefused("The approval expired.")

    def redeem(self, grant, tool, args):
        """Spend a grant on tool(args). Raises GrantRefused unless it is valid for exactly that."""
        with self._lock:
            try:
                self._check_grant(grant, tool, args)
            except GrantRefused as e:
                self.audit.record("refused", tool, preset=self._preset, reason=str(e))
                raise

    def _check_grant(self, grant, tool, args):
        if grant is None:
            raise GrantRefused("No grant.")
        mac = self._mac(grant.id, grant.tool, grant.args_sha256, grant.expires, grant.epoch)
        if not hmac.compare_digest(mac, grant.mac):
            raise GrantRefused("The grant is not genuine.")
        if grant.tool != tool:
            raise GrantRefused("The grant is for another tool.")
        if not hmac.compare_digest(grant.args_sha256,
                                   hashlib.sha256(canonical_args(args)).hexdigest()):
            raise GrantRefused("The grant is for other details.")
        if grant.epoch != self._epoch:
            raise GrantRefused("ECHO was stopped after this was approved.")
        if self.clock() > grant.expires:
            raise GrantRefused("The approval expired.")
        if self._outstanding.pop(grant.id, None) is None:  # single use
            raise GrantRefused("This approval was already used.")

    def record_outcome(self, plan, ok, detail):
        # detail can echo what the person typed (a sum, a label, a command's stderr): not kept
        self._record("done" if ok else "failed", plan, "Done." if ok else "That did not work.")

    # --- kill switch -------------------------------------------------------------------
    def stop(self):
        """Stop everything: outstanding grants and open review cards become void."""
        with self._lock:
            self._epoch += 1
            self._outstanding.clear()
        self.audit.record("stop", preset=self._preset, reason="Stopped from ECHO.")

    def recent(self, limit=50):
        return self.audit.recent(limit)


def open_default(clock=time.time):
    """The Guardian for this person: audit.db in the data dir, guardian.json in the config dir."""
    from .library import Settings
    return Guardian(AuditLog(paths.data_dir() / "audit.db", clock=clock),
                    Settings(paths.config_dir() / "guardian.json"), clock=clock)
