"""Model library: which catalogue models are on disk, which one is active, the speed check."""
import contextlib
import datetime
import fcntl
import json
import os
import tempfile
import time

from . import download as dl

BENCH_PROMPT = "Explain how a bicycle crank turns the rear wheel. Use plain English."
BENCH_TOKENS = 48


class LicenceNotAccepted(dl.DownloadError):
    """E26: the model's licence has not been accepted here; nothing was fetched."""


class Settings:
    """A small JSON settings file, written atomically."""

    def __init__(self, path):
        self.path = path
        try:
            self._data = json.loads(path.read_text(encoding="utf-8"))
        except (FileNotFoundError, ValueError):
            self._data = {}

    def get(self, key, default=None):
        return self._data.get(key, default)

    def set(self, **values):
        self._write(lambda data: data.update(values))

    def update(self, key, change):
        """Replace KEY with change(its value on disk), read and written under the one lock, so
        a writer in the other process cannot slip in between the read and the write."""
        new = {}
        def apply(data):
            new["value"] = change(data.get(key))
            data[key] = new["value"]
        self._write(apply)
        return new["value"]

    def _write(self, change):
        # E24: the companion (aevora-echo-pet) writes its own key in the same file, so start
        # from what is on disk, not from what this process read at start. The read, the change
        # and the replace happen under a lock on settings.json.lock (both processes, and any
        # thread, take it), and each write goes through its own temporary file.
        self.path.parent.mkdir(parents=True, exist_ok=True)
        with open(self.path.with_name(self.path.name + ".lock"), "a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            try:
                self._data = json.loads(self.path.read_text(encoding="utf-8"))
            except (FileNotFoundError, ValueError):
                pass
            change(self._data)
            fd, tmp = tempfile.mkstemp(dir=self.path.parent, prefix=self.path.name + ".", suffix=".tmp")
            try:
                with os.fdopen(fd, "w", encoding="utf-8") as f:
                    f.write(json.dumps(self._data, indent=2, sort_keys=True))
                os.replace(tmp, self.path)
            except BaseException:
                with contextlib.suppress(OSError):
                    os.unlink(tmp)
                raise


def measure_tokens_per_second(engine, model_path, clock=time.monotonic):
    """Answer a fixed question with a 48-token cap and return the generation speed.

    Uses llama-server's own timing when it sends one; otherwise counts streamed pieces from the
    first one on (the wait for the first piece is prompt processing, not generation).
    """
    engine.start(model_path)
    pieces, first = 0, None
    for _ in engine.stream_chat([{"role": "user", "content": BENCH_PROMPT}],
                                max_tokens=BENCH_TOKENS, temperature=0):
        if first is None:
            first = clock()
        pieces += 1
    timings = engine.last_timings or {}
    if timings.get("predicted_per_second"):
        return float(timings["predicted_per_second"])
    if first is None or pieces < 2:
        return 0.0
    elapsed = clock() - first
    return (pieces - 1) / elapsed if elapsed > 0 else 0.0


def choose_model(catalogue, tokens_per_second):
    """The default model if it is fast enough here, else the lighter fallback."""
    if tokens_per_second >= catalogue.fallback_below_tps:
        return catalogue.default
    return catalogue.fallback


class ModelLibrary:
    def __init__(self, catalogue, models_dir, staging_dir, settings):
        self.catalogue = catalogue
        self.models_dir = models_dir
        self.staging_dir = staging_dir
        self.settings = settings

    def path(self, model_id):
        return self.models_dir / self.catalogue.get(model_id).file

    def is_installed(self, model_id):
        entry = self.catalogue.get(model_id)
        p = self.models_dir / entry.file
        return p.is_file() and p.stat().st_size == entry.size

    def partial_bytes(self, model_id):
        p = dl.staging_path(self.catalogue.get(model_id), self.staging_dir)
        return p.stat().st_size if p.exists() else 0

    def active_id(self):
        model_id = self.settings.get("active_model")
        try:
            return model_id if model_id and self.is_installed(model_id) else None
        except KeyError:
            return None  # no longer in the catalogue

    def needs_first_run(self):
        return self.active_id() is None

    def activate(self, model_id):
        if not self.is_installed(model_id):
            raise ValueError(f"{model_id} is not downloaded")
        self.settings.set(active_model=model_id)

    def download(self, model_id, progress=None, cancelled=None, **kwargs):
        self._require_licence(model_id)
        return dl.download(self.catalogue.get(model_id), self.models_dir, self.staging_dir,
                           progress=progress, cancelled=cancelled, **kwargs)

    # --- E26: a licence accepted once per model id and licence address -----------------------
    def licence_accepted(self, model_id):
        """True for a model that needs no acceptance, or one accepted under its current licence."""
        entry = self.catalogue.get(model_id)
        if not entry.requires_acceptance:
            return True
        accepted = (self.settings.get("accepted_licences") or {}).get(model_id) or {}
        return accepted.get("licence_url") == entry.licence_url

    def accept_licence(self, model_id, now=None):
        """Record that the person accepted model_id's licence (settings.json, with the time)."""
        entry = self.catalogue.get(model_id)
        if not entry.requires_acceptance:
            return
        now = now or datetime.datetime.now(datetime.timezone.utc)
        accepted = dict(self.settings.get("accepted_licences") or {})
        accepted[model_id] = {"licence": entry.licence, "licence_url": entry.licence_url,
                              "accepted_at": now.isoformat(timespec="seconds")}
        self.settings.set(accepted_licences=accepted)

    def _require_licence(self, model_id):
        if not self.licence_accepted(model_id):
            raise LicenceNotAccepted(
                f"accept the {self.catalogue.get(model_id).licence} before downloading this model")

    # --- E17: the picture add-on (multimodal projector) ------------------------------------
    def projector_path(self, model_id):
        """Where model_id's picture add-on lives, or None if the model has none."""
        projector = self.catalogue.get(model_id).projector
        return None if projector is None else self.models_dir / projector.file

    def projector_installed(self, model_id):
        p, projector = self.projector_path(model_id), self.catalogue.get(model_id).projector
        return p is not None and p.is_file() and p.stat().st_size == projector.size

    def download_projector(self, model_id, progress=None, cancelled=None, **kwargs):
        """Fetch model_id's add-on with the same size and SHA-256 checks as a model."""
        projector = self.catalogue.get(model_id).projector
        if projector is None:
            raise ValueError(f"{model_id} cannot look at pictures")
        self._require_licence(model_id)
        return dl.download(projector, self.models_dir, self.staging_dir,
                           progress=progress, cancelled=cancelled, **kwargs)

    def entries(self):
        active = self.active_id()
        return [{"id": e.id, "name": e.name, "role": e.role, "description": e.description,
                 "size": e.size, "licence": e.licence, "installed": self.is_installed(e.id),
                 "partial": self.partial_bytes(e.id), "active": e.id == active,
                 "isDefault": e.id == self.catalogue.default,
                 "requiresAcceptance": e.requires_acceptance, "licenceUrl": e.licence_url,
                 "acceptableUseUrl": e.acceptable_use_url, "licenceSummary": e.licence_summary,
                 "licenceAccepted": self.licence_accepted(e.id)}
                for e in self.catalogue.models]

    def benchmark_default(self, engine, clock=time.monotonic):
        """Speed-check the installed default model once; record and return (chosen id, tokens/s).

        The chosen model is activated when it is on disk; otherwise the caller downloads it
        (the fallback) and activates it afterwards.
        """
        default = self.catalogue.default
        tps = measure_tokens_per_second(engine, self.path(default), clock=clock)
        chosen = choose_model(self.catalogue, tps)
        self.settings.set(benchmark={"model": default, "tokens_per_second": round(tps, 2),
                                     "chosen": chosen})
        if self.is_installed(chosen):
            self.activate(chosen)
        return chosen, tps
