"""The model catalogue (/usr/share/aevora/echo/catalogue.json): pinned URL, size, SHA-256, licence."""
import json
import re
from dataclasses import dataclass
from pathlib import Path

CATALOGUE_PATH = Path("/usr/share/aevora/echo/catalogue.json")
_SHA256 = re.compile(r"[0-9a-f]{64}")
_FILE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*\.gguf")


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

    def get(self, model_id):
        for entry in self.models:
            if entry.id == model_id:
                return entry
        raise KeyError(model_id)


def load(path=CATALOGUE_PATH):
    raw = json.loads(Path(path).read_text(encoding="utf-8"))
    models = []
    for item in raw["models"]:
        entry = ModelEntry(**{k: item[k] for k in ModelEntry.__dataclass_fields__})
        if not _SHA256.fullmatch(entry.sha256) or not _FILE.fullmatch(entry.file) \
                or not entry.url.startswith("https://") or entry.size <= 0:
            raise ValueError(f"catalogue entry {entry.id!r} is malformed")
        models.append(entry)
    catalogue = Catalogue(tuple(models), raw["default"], raw["fallback"],
                          float(raw["fallback_below_tokens_per_second"]))
    catalogue.get(catalogue.default)
    catalogue.get(catalogue.fallback)
    return catalogue
