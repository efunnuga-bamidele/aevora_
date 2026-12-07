"""The model catalogue (/usr/share/aevora/echo/catalogue.json): pinned URL, size, SHA-256, licence."""
import json
import re
from dataclasses import dataclass
from pathlib import Path

CATALOGUE_PATH = Path("/usr/share/aevora/echo/catalogue.json")
_SHA256 = re.compile(r"[0-9a-f]{64}")
_FILE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*\.gguf")
_SPEECH_FILE = re.compile(r"ggml-[A-Za-z0-9._-]+\.bin")  # E16: whisper.cpp's model format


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


def _entry(item, file_pattern):
    entry = ModelEntry(**{k: item[k] for k in ModelEntry.__dataclass_fields__})
    if not _SHA256.fullmatch(entry.sha256) or not file_pattern.fullmatch(entry.file) \
            or not entry.url.startswith("https://") or entry.size <= 0:
        raise ValueError(f"catalogue entry {entry.id!r} is malformed")
    return entry


def load(path=CATALOGUE_PATH):
    raw = json.loads(Path(path).read_text(encoding="utf-8"))
    models = [_entry(item, _FILE) for item in raw["models"]]
    speech = _entry(raw["speech"], _SPEECH_FILE) if "speech" in raw else None
    catalogue = Catalogue(tuple(models), raw["default"], raw["fallback"],
                          float(raw["fallback_below_tokens_per_second"]), speech)
    catalogue.get(catalogue.default)
    catalogue.get(catalogue.fallback)
    return catalogue
