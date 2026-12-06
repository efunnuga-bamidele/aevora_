"""Engine options kept in settings.json under "engine" (ARCHITECTURE section 7).

Only what the engine already uses: llama-server's context size (-c) and thread count (-t), and
the temperature sent with each question (None: the model's own default).
"""
from dataclasses import asdict, dataclass

CONTEXT_MIN, CONTEXT_MAX = 1024, 131072
THREADS_MAX = 256
TEMPERATURE_MAX = 2.0


@dataclass(frozen=True)
class EngineOptions:
    context: int = 4096
    threads: int = 0                  # 0: one per physical core (engine.physical_cores)
    temperature: float | None = None  # None: the model's default


def _valid(context, threads, temperature):
    if isinstance(context, bool) or not isinstance(context, int) or not CONTEXT_MIN <= context <= CONTEXT_MAX:
        raise ValueError(f"context size must be a whole number from {CONTEXT_MIN} to {CONTEXT_MAX}")
    if isinstance(threads, bool) or not isinstance(threads, int) or not 0 <= threads <= THREADS_MAX:
        raise ValueError(f"threads must be a whole number from 0 (automatic) to {THREADS_MAX}")
    if temperature is not None:
        if isinstance(temperature, bool) or not isinstance(temperature, (int, float)) \
                or not 0.0 <= temperature <= TEMPERATURE_MAX:
            raise ValueError(f"temperature must be from 0 to {TEMPERATURE_MAX:g}")
        temperature = float(temperature)
    return EngineOptions(context, threads, temperature)


def load(settings):
    """The saved options; any value that is missing or out of range falls back to its default."""
    saved = settings.get("engine") or {}
    if not isinstance(saved, dict):
        saved = {}
    default = EngineOptions()
    values = {}
    for field in ("context", "threads", "temperature"):
        candidate = asdict(default) | {field: saved.get(field, getattr(default, field))}
        try:
            _valid(**candidate)
            values[field] = candidate[field]
        except ValueError:
            values[field] = getattr(default, field)
    return _valid(**values)


def save(settings, context, threads, temperature):
    """Check and store the options (ValueError if one is out of range); returns them."""
    options = _valid(context, threads, temperature)
    settings.set(engine=asdict(options))
    return options
