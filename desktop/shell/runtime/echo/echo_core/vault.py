"""Opens the sealed stores, or explains why they are paused (ARCHITECTURE section 8).

With the key: chats.db (sealed; a plain one is sealed once on the way) and memory.db. Without it
(wallet locked, dismissed, not running, or a key that does not open the files): chats live in
memory only for this session, memory is off, and `paused` says so. No plaintext fallback.
"""
from dataclasses import dataclass

from echo_core import keys as keyring
from echo_core.history import HistoryStore
from echo_core.memory import MemoryStore
from echo_core.seal import SealedCodec, SealError

PAUSED = ("Your wallet is locked, so saved chats and memory are paused. ECHO still answers; "
          "this chat will not be kept. Unlock the wallet and restart ECHO. ({})")


@dataclass
class Stores:
    history: HistoryStore
    memory: MemoryStore = None
    paused: str = ""


def open_stores(data_dir, provider):
    try:
        keys = keyring.load(provider)
        history = HistoryStore(data_dir / "chats.db", codec=SealedCodec(keys))
    except (keyring.LockedError, SealError, RuntimeError) as e:
        return Stores(HistoryStore(":memory:"), None, PAUSED.format(e))
    try:
        memory = MemoryStore(data_dir / "memory.db", keys)
    except (SealError, RuntimeError) as e:
        return Stores(history, None, f"Memory is paused: {e}")
    return Stores(history, memory, "")
