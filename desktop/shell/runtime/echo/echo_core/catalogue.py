"""The model catalogue (/usr/share/aevora/echo/catalogue.json): pinned URL, size, SHA-256, licence."""
import json
import re
from dataclasses import dataclass
from pathlib import Path

CATALOGUE_PATH = Path("/usr/share/aevora/echo/catalogue.json")
_SHA256 = re.compile(r"[0-9a-f]{64}")
_FILE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*\.gguf")
_SPEECH_FILE = re.compile(r"ggml-[A-Za-z0-9._-]+\.bin")  # E16: whisper.cpp's model format
# E26: licences that need no prompt; any other licence must carry requires_acceptance and its links.
OPEN_LICENCES = frozenset({"Apache-2.0", "MIT"})
_LICENCE_TERMS = ("licence_url", "acceptable_use_url", "requires_acceptance", "licence_summary")


@dataclass(frozen=True)
class ModelEntry:
    id: str
    name: str
    role: str
    description: str
    file: str
    url: str
    size: int
    sha256: str
    licence: str
    projector: object = None  # E17: Projector, the picture add-on, when the model has one
    # E26: a licence the person accepts once (stored in settings.json) before the first download
    licence_url: str = ""
    acceptable_use_url: str = ""
    requires_acceptance: bool = False
    licence_summary: str = ""  # the licence dialog's plain-words text, for a model that asks first


@dataclass(frozen=True)
class Projector:
    """A model's multimodal projector (llama-server --mmproj), fetched like a model."""
    name: str
    file: str
    url: str
    size: int
    sha256: str


def _well_formed(entry):
    return _SHA256.fullmatch(entry.sha256) and _FILE.fullmatch(entry.file) \
        and entry.url.startswith("https://") and entry.size > 0


def _licence_well_formed(entry):
    """E26: a licence other than Apache-2.0/MIT needs requires_acceptance, both https links and
    the short summary the licence dialog shows."""
    if not isinstance(entry.requires_acceptance, bool):
        return False
    if entry.requires_acceptance:
        return all(isinstance(u, str) and u.startswith("https://")
                   for u in (entry.licence_url, entry.acceptable_use_url)) \
            and isinstance(entry.licence_summary, str) and entry.licence_summary.strip() != ""
    return entry.licence in OPEN_LICENCES


@dataclass(frozen=True)
class Catalogue:
    models: tuple
    default: str
    fallback: str
    fallback_below_tps: float
    speech: ModelEntry | None = None  # E16: the speech-to-text model, not a chat model

    def get(self, model_id):
        for entry in self.models:
            if entry.id == model_id:
                return entry
        raise KeyError(model_id)


def _fields(item):
    """The entry's fields from the JSON: the required ones must be there, the licence terms may (E26)."""
    return {k: item[k] for k in ModelEntry.__dataclass_fields__
            if k != "projector" and (k not in _LICENCE_TERMS or k in item)}


def _entry(item, file_pattern):
    entry = ModelEntry(**_fields(item))
    if not _SHA256.fullmatch(entry.sha256) or not file_pattern.fullmatch(entry.file) \
            or not entry.url.startswith("https://") or entry.size <= 0:
        raise ValueError(f"catalogue entry {entry.id!r} is malformed")
    return entry


def load(path=CATALOGUE_PATH):
    raw = json.loads(Path(path).read_text(encoding="utf-8"))
    models = []
    for item in raw["models"]:
        entry = ModelEntry(**_fields(item))
        if "projector" in item:  # E17
            raw_p = item["projector"]
            projector = Projector(f"{entry.name} picture add-on",
                                  **{k: raw_p[k] for k in ("file", "url", "size", "sha256")})
            if not _well_formed(projector):
                raise ValueError(f"catalogue entry {entry.id!r} has a malformed projector")
            entry = ModelEntry(**{**entry.__dict__, "projector": projector})
        if not _well_formed(entry):
            raise ValueError(f"catalogue entry {entry.id!r} is malformed")
        if not _licence_well_formed(entry):
            raise ValueError(f"catalogue entry {entry.id!r} has licence terms but no acceptance, links and summary")
        models.append(entry)
    speech = _entry(raw["speech"], _SPEECH_FILE) if "speech" in raw else None
    catalogue = Catalogue(tuple(models), raw["default"], raw["fallback"],
                          float(raw["fallback_below_tokens_per_second"]), speech)
    catalogue.get(catalogue.default)
    catalogue.get(catalogue.fallback)
    return catalogue
