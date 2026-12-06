"""ECHO's master key and the sub-keys derived from it (ARCHITECTURE section 8).

One random 256-bit master key per user lives in the Secret Service (KWallet on Plasma) under
application=org.aevora.echo, purpose=memory-v1. HKDF-SHA256 derives separate keys for field
sealing (AES-256-GCM), the blind search index (HMAC-SHA256) and action grants. A locked or
missing wallet raises LockedError: there is no plaintext fallback.
"""
import os

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

APPLICATION = "org.aevora.echo"
PURPOSE = "memory-v1"
KEY_BYTES = 32


class LockedError(Exception):
    """The master key cannot be had: the wallet is locked, dismissed or not running."""


class StaticKeyProvider:
    """A fixed key (tests, and anything that already holds the key)."""

    def __init__(self, key):
        self._key = key

    def master_key(self):
        return self._key


class LockedKeyProvider:
    """Behaves like a locked wallet (tests)."""

    def __init__(self, message="The wallet is locked."):
        self.message = message

    def master_key(self):
        raise LockedError(self.message)


class SecretServiceKeyProvider:
    """The master key from org.freedesktop.secrets, created on first use."""

    LABEL = "ECHO memory key"

    def __init__(self, unlock=True):
        self.unlock = unlock  # ask the wallet to unlock (KWallet shows its own prompt)

    def master_key(self):
        try:
            import secretstorage
            from secretstorage import exceptions as ss
        except ImportError as e:
            raise LockedError("ECHO cannot reach the wallet: python3-secretstorage is missing.") from e
        attributes = {"application": APPLICATION, "purpose": PURPOSE}
        try:
            connection = secretstorage.dbus_init()
            collection = secretstorage.get_default_collection(connection)
            if collection.is_locked() and self.unlock:
                collection.unlock()
            if collection.is_locked():
                raise LockedError("The wallet is locked.")
            for item in collection.search_items(attributes):
                secret = item.get_secret()
                if len(secret) != KEY_BYTES:
                    raise LockedError("ECHO's key in the wallet is damaged.")
                return bytes(secret)
            key = os.urandom(KEY_BYTES)
            collection.create_item(self.LABEL, attributes, key, content_type="application/octet-stream")
            return key
        except ss.SecretServiceNotAvailableException as e:
            raise LockedError("No wallet is running (Secret Service not available).") from e
        except (ss.LockedException, ss.PromptDismissedException) as e:
            raise LockedError("The wallet is locked.") from e
        except ss.SecretStorageException as e:
            raise LockedError(f"The wallet did not answer: {e}") from e
        except (OSError, ConnectionError) as e:  # no session bus at all
            raise LockedError("No session bus, so no wallet.") from e


class Keys:
    """Sub-keys for one master key. Never stored; derived on every start."""

    def __init__(self, master):
        if len(master) != KEY_BYTES:
            raise ValueError("the master key must be 32 bytes")
        self.seal_key = _derive(master, b"aevora.echo.v1/seal")
        self.index_key = _derive(master, b"aevora.echo.v1/index")
        self.grant_key = _derive(master, b"aevora.echo.v1/grants")


def _derive(master, info):
    return HKDF(algorithm=hashes.SHA256(), length=KEY_BYTES, salt=None, info=info).derive(master)


def load(provider):
    """Keys from a provider; LockedError when it cannot give the master key."""
    return Keys(provider.master_key())
