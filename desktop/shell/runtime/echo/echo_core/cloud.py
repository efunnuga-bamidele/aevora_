"""Cloud providers (E25, ARCHITECTURE sections 10 and 13, Phase 5).

Off by default. A question leaves this computer only when a provider is turned on in Settings,
the person's own key for it is saved in the wallet, and the person approved the review card,
which shows the provider, the model, the exact text that leaves and the most it can cost. The
approval is a single-use Guardian grant bound to provider, model and text (category SHARE,
tier 3, so no preset sends by itself). Only the reviewed question is sent: never the chat
history, never memory (so never a NEVER_LEAVES item). Refused before any network call: more
than 1,600 characters, text that looks like a password, key or card number, and a request
that could take the month past the spending cap. Requests go through netgate.NetGate (HTTPS,
TLS verified, 60 s). Keys live in the Secret Service, never in settings.json or the audit log;
the month's spend is sealed with the wallet key in cloud-spend.sealed.
"""
import json
import os
import threading
import time
import uuid
from dataclasses import dataclass

from . import keys as keyring
from .guardian import Category, ToolPlan, looks_secret
from .netgate import NetError, NetGate, NetRefused, urllib_transport
from .seal import SealError, seal, unseal

TOOL = "cloud.ask"
MAX_CHARS = 1600
MAX_OUTPUT_TOKENS = 1024
DEFAULT_CAP_USD = 5.0
CAP_MAX_USD = 1000.0
KEY_PURPOSE = "cloud-key-v1"
SPEND_AAD = b"aevora.echo/cloud-spend"


@dataclass(frozen=True)
class Provider:
    id: str
    name: str
    host: str
    default_model: str  # providers rename models: Settings can change it


PROVIDERS = (
    Provider("openai", "OpenAI", "api.openai.com", "gpt-6.1-terra"),
    Provider("gemini", "Google Gemini", "generativelanguage.googleapis.com", "gemini-4-hydrogen"),
    Provider("anthropic", "Anthropic", "api.anthropic.com", "claude-haiku-5-5"),
)
BY_ID = {p.id: p for p in PROVIDERS}

# USD per 1M tokens (input, output). ESTIMATES, check your provider's pricing: edit here when
# a provider changes its prices. They only size the review card's estimate and the monthly cap.
PRICES = {
    "openai": (2.50, 15.00),
    "gemini": (2.00, 12.00),
    "anthropic": (1.00, 5.00),
}


class CloudError(Exception):
    """The provider could not answer (network, refused key, bad answer)."""


class CloudRefused(CloudError):
    """ECHO will not send this; nothing left the computer."""


@dataclass(frozen=True)
class Answer:
    text: str
    input_tokens: int
    output_tokens: int
    metered: bool = True  # False: the answer did not say how many tokens it used


# --- the three APIs ---------------------------------------------------------------------
def build_request(provider_id, model, key, text, max_tokens=MAX_OUTPUT_TOKENS):
    """(url, headers, body bytes) for one user question, nothing else."""
    if provider_id == "openai":
        url = "https://api.openai.com/v1/chat/completions"
        headers = {"Authorization": f"Bearer {key}"}
        body = {"model": model, "messages": [{"role": "user", "content": text}],
                "max_completion_tokens": max_tokens}
    elif provider_id == "gemini":
        url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
        headers = {"x-goog-api-key": key}
        body = {"contents": [{"role": "user", "parts": [{"text": text}]}],
                "generationConfig": {"maxOutputTokens": max_tokens}}
    elif provider_id == "anthropic":
        url = "https://api.anthropic.com/v1/messages"
        headers = {"x-api-key": key, "anthropic-version": "2023-06-01"}
        body = {"model": model, "max_tokens": max_tokens,
                "messages": [{"role": "user", "content": text}]}
    else:
        raise CloudRefused(f"no provider called {provider_id!r}")
    headers = dict(headers, **{"Content-Type": "application/json", "User-Agent": "Aevora-ECHO"})
    return url, headers, json.dumps(body, ensure_ascii=False).encode("utf-8")


def _int(value):
    return value if isinstance(value, int) and not isinstance(value, bool) and value >= 0 else 0


def _metered(usage, *names):
    return isinstance(usage, dict) and all(_int(usage.get(n)) is usage.get(n) for n in names)


def parse_response(provider_id, data):
    """The answer text and token counts from a provider's JSON; CloudError if it has none."""
    try:
        if provider_id == "openai":
            text = data["choices"][0]["message"]["content"] or ""
            usage = data.get("usage") or {}
            tokens = _int(usage.get("prompt_tokens")), _int(usage.get("completion_tokens"))
            metered = _metered(usage, "prompt_tokens", "completion_tokens")
        elif provider_id == "gemini":
            parts = data["candidates"][0]["content"].get("parts") or []
            text = "".join(p.get("text", "") for p in parts if not p.get("thought"))
            usage = data.get("usageMetadata") or {}
            tokens = (_int(usage.get("promptTokenCount")),  # thinking is billed as output
                      _int(usage.get("candidatesTokenCount")) + _int(usage.get("thoughtsTokenCount")))
            metered = _metered(usage, "promptTokenCount", "candidatesTokenCount")
        elif provider_id == "anthropic":
            text = "".join(b.get("text", "") for b in data["content"] if b.get("type") == "text")
            usage = data.get("usage") or {}
            tokens = _int(usage.get("input_tokens")), _int(usage.get("output_tokens"))
            metered = _metered(usage, "input_tokens", "output_tokens")
        else:
            raise CloudError(f"no provider called {provider_id!r}")
    except (KeyError, IndexError, TypeError, AttributeError) as e:
        raise CloudError("the provider's answer was not in the expected shape") from e
    if not isinstance(text, str) or not text.strip():
        raise CloudError("the provider sent an empty answer")
    return Answer(text, *tokens, metered=metered)


# --- money --------------------------------------------------------------------------------
def cost(provider_id, input_tokens, output_tokens):
    price_in, price_out = PRICES[provider_id]
    return (input_tokens * price_in + output_tokens * price_out) / 1_000_000


def estimate(provider_id, text, max_tokens=MAX_OUTPUT_TOKENS):
    """The most one question can cost: about a token per 3 characters in, the whole answer out."""
    return cost(provider_id, len(text) // 3 + 16, max_tokens)


def month_of(at):
    return time.strftime("%Y-%m", time.localtime(at))


class SpendLedger:
    """This calendar month's spend in USD, sealed with the wallet key; a new month starts at 0."""

    def __init__(self, path, keys, clock=time.time):
        self.path, self._key, self.clock = path, keys.seal_key, clock
        # One lock over the cap check, the hold and the record: two questions approved at once
        # cannot both pass the cap, and no spend is lost to a second read-modify-write.
        self._lock = threading.RLock()
        self._held = 0.0  # the worst cases of questions on their way, counted against the cap

    def _read(self):
        try:
            blob = self.path.read_bytes()
        except FileNotFoundError:
            return {"month": "", "usd": 0.0}
        try:
            saved = json.loads(unseal(self._key, blob, SPEND_AAD))
            return {"month": str(saved["month"]), "usd": float(saved["usd"])}
        except (SealError, ValueError, KeyError, TypeError) as e:
            raise CloudRefused("ECHO cannot read this month's cloud spending, so the cloud is "
                               "paused.") from e

    def total(self):
        saved = self._read()
        return saved["usd"] if saved["month"] == month_of(self.clock()) else 0.0

    def add(self, usd):
        with self._lock:
            total = self.total() + max(0.0, usd)
            self.path.parent.mkdir(parents=True, exist_ok=True)
            tmp = self.path.with_name(f"{self.path.name}.{os.getpid()}.{uuid.uuid4().hex}.tmp")
            try:
                tmp.write_bytes(seal(self._key, json.dumps(
                    {"month": month_of(self.clock()), "usd": total}).encode(), SPEND_AAD))
                tmp.replace(self.path)
            finally:
                tmp.unlink(missing_ok=True)
            return total

    def hold(self, most, cap):
        """Count most against the cap until settle(): CloudRefused if it could pass it."""
        with self._lock:
            check_cap(self.total() + self._held, cap, most)
            self._held += most

    def settle(self, most, usd):
        """Release a hold and record what was spent (0 when nothing was billed)."""
        with self._lock:
            self._held = max(0.0, self._held - most)
            return self.add(usd) if usd > 0 else self.total()


# --- keys in the wallet -------------------------------------------------------------------
class MemoryKeyStore:
    """Keys held in memory (tests)."""

    def __init__(self):
        self._keys = {}

    def get(self, provider_id):
        return self._keys.get(provider_id, "")

    def set(self, provider_id, key):
        self._keys[provider_id] = key

    def delete(self, provider_id):
        self._keys.pop(provider_id, None)


class SecretServiceKeyStore:
    """One Secret Service item per provider (application org.aevora.echo, purpose cloud-key-v1)."""

    def _collection(self):
        try:
            import secretstorage
        except ImportError as e:
            raise keyring.LockedError("python3-secretstorage is missing.") from e
        try:
            collection = secretstorage.get_default_collection(secretstorage.dbus_init())
            if collection.is_locked():
                collection.unlock()
            if collection.is_locked():
                raise keyring.LockedError("The wallet is locked.")
            return collection
        except keyring.LockedError:
            raise
        except Exception as e:  # secretstorage and D-Bus errors: the wallet cannot be used
            raise keyring.LockedError(f"The wallet did not answer ({type(e).__name__}).") from None

    @staticmethod
    def _attributes(provider_id):
        return {"application": keyring.APPLICATION, "purpose": KEY_PURPOSE, "provider": provider_id}

    def get(self, provider_id):
        collection = self._collection()
        try:
            for item in collection.search_items(self._attributes(provider_id)):
                return bytes(item.get_secret()).decode("utf-8", "replace")
        except Exception as e:  # secretstorage and D-Bus errors: the wallet cannot be used
            raise keyring.LockedError(f"The wallet did not answer ({type(e).__name__}).") from None
        return ""

    def set(self, provider_id, key):
        self._collection().create_item(f"ECHO cloud key ({BY_ID[provider_id].name})",
                                       self._attributes(provider_id), key.encode("utf-8"),
                                       replace=True)

    def delete(self, provider_id):
        for item in self._collection().search_items(self._attributes(provider_id)):
            item.delete()


# --- checks -------------------------------------------------------------------------------
def check_text(text):
    """What may leave: 1 to 1,600 characters, nothing that looks like a secret."""
    if not text.strip():
        raise CloudRefused("There is no question to send.")
    if len(text) > MAX_CHARS:
        raise CloudRefused(f"That is {len(text):,} characters; at most {MAX_CHARS:,} may leave "
                           "this computer. Shorten it and try again.")
    if looks_secret(text):
        raise CloudRefused("This looks like it holds a password, key, code or card number, so it "
                           "stays on this computer. Remove it and try again.")
    return text


def check_cap(spent, cap, most):
    """Refuse when this month's cap is reached or this question could go past it."""
    if spent >= cap:
        raise CloudRefused(f"This month's cloud spending cap (${cap:.2f}) is reached. Nothing "
                           "was sent. Raise the cap in Settings or wait for next month.")
    if spent + most > cap:
        raise CloudRefused(f"This question could cost up to ${most:.4f}, which would pass this "
                           f"month's cap (${cap:.2f}; ${spent:.4f} spent). Nothing was sent.")


SUGGEST_CHARS = 600
_COMPLEX = ("step by step", "in detail", "compare", "analyse", "analyze", "prove", "explain why",
            "write a program", "write code", "debug", "translate")


def worth_suggesting(question, local_busy=False, local_absent=False):
    """Whether to offer "Ask <provider> instead?": the local model is busy or absent, or the
    question is long or looks involved. Only an offer: nothing is ever sent by itself."""
    q = question.strip()
    if not q:
        return False
    if local_busy or local_absent or len(q) >= SUGGEST_CHARS:
        return True
    lowered = q.casefold()
    return any(word in lowered for word in _COMPLEX) and len(q) >= 120


# --- the service --------------------------------------------------------------------------
def last4(key):
    return "••••" + key[-4:] if len(key) >= 8 else "••••"


class Cloud:
    def __init__(self, settings, keystore, ledger, guardian, transport=urllib_transport,
                 paused=""):
        self.settings = settings  # library.Settings over settings.json: switches, models, cap
        self.keystore = keystore
        self.ledger = ledger      # None while the wallet is locked: the cloud is paused
        self.guardian = guardian
        self.paused = paused
        self.gate = NetGate(guardian.audit if guardian else None, transport, self.enabled_hosts)
        self._key_hint = {}       # provider id -> "••••1234" ("" none); never the key

    # settings.json "cloud": {"providers": {id: {"enabled", "model"}}, "cap_usd"}
    def _saved(self):
        saved = self.settings.get("cloud") or {}
        return saved if isinstance(saved, dict) else {}

    def _provider_saved(self, provider_id):
        found = (self._saved().get("providers") or {}).get(provider_id) or {}
        return found if isinstance(found, dict) else {}

    def _store(self, provider_id=None, **values):
        saved = dict(self._saved())
        if provider_id is None:
            saved.update(values)
        else:
            providers = dict(saved.get("providers") or {})
            providers[provider_id] = dict(self._provider_saved(provider_id), **values)
            saved["providers"] = providers
        self.settings.set(cloud=saved)

    def enabled(self, provider_id):
        return self._provider_saved(provider_id).get("enabled") is True

    def model(self, provider_id):
        model = self._provider_saved(provider_id).get("model")
        return model if isinstance(model, str) and model else BY_ID[provider_id].default_model

    def cap(self):
        cap = self._saved().get("cap_usd", DEFAULT_CAP_USD)
        ok = isinstance(cap, (int, float)) and not isinstance(cap, bool) and 0 <= cap <= CAP_MAX_USD
        return float(cap) if ok else DEFAULT_CAP_USD

    def enabled_hosts(self):
        return frozenset(p.host for p in PROVIDERS if self.enabled(p.id))

    def key_hint(self, provider_id):
        if provider_id not in self._key_hint:
            try:
                key = self.keystore.get(provider_id)
            except keyring.LockedError:
                key = ""  # remembered too: no Secret Service call on every redraw
            self._key_hint[provider_id] = last4(key) if key else ""
        return self._key_hint[provider_id]

    def refresh(self):
        """Ask the wallet again next time (Settings opened; the wallet may be unlocked now)."""
        self._key_hint.clear()

    def ready(self):
        """Providers that are on and have a key: the ones "Ask cloud" can offer."""
        if self.ledger is None:
            return []
        return [p.id for p in PROVIDERS if self.enabled(p.id) and self.key_hint(p.id)]

    def spent(self):
        try:
            return self.ledger.total() if self.ledger is not None else 0.0
        except CloudRefused:
            return 0.0

    def state(self):
        return {"available": self.ledger is not None, "paused": self.paused,
                "cap": self.cap(), "spent": round(self.spent(), 4), "ready": self.ready(),
                "providers": [{"id": p.id, "name": p.name, "enabled": self.enabled(p.id),
                               "model": self.model(p.id), "defaultModel": p.default_model,
                               "key": self.key_hint(p.id)} for p in PROVIDERS]}

    # --- Settings: the person's own acts, no grant ---------------------------------------
    def _known(self, provider_id):
        if provider_id not in BY_ID:
            raise ValueError(f"no provider called {provider_id!r}")

    def set_enabled(self, provider_id, on):
        self._known(provider_id)
        self._store(provider_id, enabled=bool(on))

    def set_model(self, provider_id, model):
        self._known(provider_id)
        model = model.strip()
        if not model:
            model = BY_ID[provider_id].default_model
        if len(model) > 100 or not all(c.isalnum() or c in "-._" for c in model):
            raise ValueError("A model name has only letters, digits, dots, dashes and underscores.")
        self._store(provider_id, model=model)

    def set_cap(self, usd):
        if isinstance(usd, bool) or not isinstance(usd, (int, float)) or not 0 <= usd <= CAP_MAX_USD:
            raise ValueError(f"The monthly cap must be from $0 to ${CAP_MAX_USD:,.0f}.")
        self._store(cap_usd=round(float(usd), 2))

    def save_key(self, provider_id, key):
        self._known(provider_id)
        key = key.strip()
        if not 8 <= len(key) <= 512 or any(c.isspace() for c in key) or not key.isprintable():
            raise ValueError("That does not look like an API key.")
        self.keystore.set(provider_id, key)  # LockedError: the wallet refused, nothing saved
        self.refresh()  # the wallet answered: other providers' keys may be readable now
        self._key_hint[provider_id] = last4(key)

    def forget_key(self, provider_id):
        self._known(provider_id)
        self.keystore.delete(provider_id)
        self.refresh()
        self._key_hint[provider_id] = ""

    # --- asking ---------------------------------------------------------------------------
    def _check(self, provider_id, model, text):
        """Everything that refuses before a byte leaves; returns the worst-case cost."""
        if provider_id not in BY_ID:
            raise CloudRefused(f"no provider called {provider_id!r}")
        if self.ledger is None:
            raise CloudRefused(f"The cloud is paused: {self.paused or 'the wallet is locked.'}")
        name = BY_ID[provider_id].name
        if not self.enabled(provider_id):
            raise CloudRefused(f"{name} is turned off in Settings.")
        if model != self.model(provider_id):
            raise CloudRefused(f"The {name} model was changed after this was prepared.")
        check_text(text)
        most = estimate(provider_id, text)
        check_cap(self.ledger.total(), self.cap(), most)
        return most

    def plan(self, provider_id, text):
        """A review card's plan for sending text to a provider (CloudRefused if it may not)."""
        model = self.model(provider_id) if provider_id in BY_ID else ""
        most = self._check(provider_id, model, text)
        name = BY_ID[provider_id].name
        if not self.key_hint(provider_id):
            raise CloudRefused(f"Save your {name} key in Settings first.")
        return ToolPlan(TOOL, {"provider": provider_id, "model": model, "text": text},
                        f"Send this question to {name} ({model}). It could cost up to "
                        f"${most:.4f} (an estimate).", Category.SHARE,
                        audit=f"cloud {provider_id} {model} {len(text)} chars, up to ${most:.4f}")

    def execute(self, plan, grant):
        """Send an approved plan once: (Answer, USD). GrantRefused, CloudRefused or CloudError."""
        self.guardian.redeem(grant, plan.tool, plan.args)
        a = plan.args
        try:
            most = self._check(a["provider"], a["model"], a["text"])  # the month may have moved
            key = self.keystore.get(a["provider"])
            if not key:
                raise CloudRefused(f"No {BY_ID[a['provider']].name} key is saved.")
            url, headers, body = build_request(a["provider"], a["model"], key, a["text"])
            self.ledger.hold(most, self.cap())  # with every other question on its way
        except keyring.LockedError as e:
            self.guardian.record_outcome(plan, False, "")
            raise CloudRefused(f"The wallet is locked: {e}") from None
        except CloudError:
            self.guardian.record_outcome(plan, False, "")
            raise
        usd, answer = 0.0, None
        try:
            try:
                status, data = self.gate.request("POST", url, headers, body)
            except (NetRefused, NetError) as e:
                raise CloudError(str(e)) from None
            if status != 200:
                raise CloudError(_status_text(status))
            usd = most  # a 200 is billed: the worst case until the answer counts its tokens
            try:
                answer = parse_response(a["provider"], json.loads(data))
            except (ValueError, RecursionError):
                raise CloudError("the provider's answer was not JSON") from None
            usd = cost(a["provider"], answer.input_tokens, answer.output_tokens)
            if not answer.metered:
                usd = max(usd, most)
        except CloudError:
            self.guardian.record_outcome(plan, False, "")
            raise
        finally:
            self.ledger.settle(most, usd)
            if usd:
                counted = (f"{answer.input_tokens} in, {answer.output_tokens} out"
                           if answer is not None and answer.metered
                           else "usage not reported, counted at the most it could cost")
                self.guardian.audit.record("spent", TOOL, Category.SHARE.name,
                                           Category.SHARE.tier, self.guardian.preset,
                                           reason="usage from the answer",
                                           summary=f"cloud {a['provider']} {a['model']} "
                                                   f"{counted}, ${usd:.4f}")
        self.guardian.record_outcome(plan, True, "")
        return answer, usd


def _status_text(status):
    # Never the provider's own message: some repeat part of the key.
    if status in (401, 403):
        return "the provider refused the key (check it in Settings)"
    if status == 404:
        return "the provider does not know that model (check its name in Settings)"
    if status == 429:
        return "the provider says too many requests, or the account is out of credit"
    return f"the provider answered HTTP {status}"
