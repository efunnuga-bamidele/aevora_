"""Where ECHO keeps its files (XDG base directories, docs/echo-native/ARCHITECTURE.md section 7)."""
import os
from pathlib import Path


def _xdg(variable, fallback):
    value = os.environ.get(variable, "")
    # The XDG spec says relative paths are invalid and must be ignored.
    return Path(value) if os.path.isabs(value) else Path.home() / fallback


def models_dir():
    """Shared with other Aevora tools: $XDG_DATA_HOME/aevora/models."""
    return _xdg("XDG_DATA_HOME", ".local/share") / "aevora" / "models"


def data_dir():
    return _xdg("XDG_DATA_HOME", ".local/share") / "aevora" / "echo"


def config_dir():
    return _xdg("XDG_CONFIG_HOME", ".config") / "aevora" / "echo"


def cache_dir():
    return _xdg("XDG_CACHE_HOME", ".cache") / "aevora" / "echo"


def state_dir():
    return _xdg("XDG_STATE_HOME", ".local/state") / "aevora" / "echo"


def runtime_dir():
    """Private per-session directory for the engine's key file."""
    value = os.environ.get("XDG_RUNTIME_DIR", "")
    base = Path(value) if os.path.isabs(value) else cache_dir()
    return base / "aevora-echo"


def session_runtime_dir():
    """$XDG_RUNTIME_DIR/aevora-echo (memory, gone at logout), or None without a valid
    XDG_RUNTIME_DIR: unlike runtime_dir() it never falls back to the disk."""
    value = os.environ.get("XDG_RUNTIME_DIR", "")
    return Path(value) / "aevora-echo" if os.path.isabs(value) else None
