"""Field sealing (AES-256-GCM) and the blind-index token hasher (ARCHITECTURE section 8).

A sealed field is: version byte (1) | 12-byte random nonce | ciphertext and 16-byte tag.
The associated data names where the field lives, so a field moved to another store will not
open. Search tokens are HMAC-SHA256 of the casefolded word, truncated to 16 bytes.
"""
import hashlib
import hmac
import os
import re

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

VERSION = 1
NONCE_BYTES = 12
TOKEN_BYTES = 16
_WORD = re.compile(r"\w+", re.UNICODE)


class SealError(Exception):
    """A sealed field did not open: wrong key, damaged, or from somewhere else."""


def seal(key, plaintext, aad=b""):
    nonce = os.urandom(NONCE_BYTES)
    return bytes([VERSION]) + nonce + AESGCM(key).encrypt(nonce, plaintext, aad)


def unseal(key, blob, aad=b""):
    blob = bytes(blob)
    if len(blob) < 1 + NONCE_BYTES + 16 or blob[0] != VERSION:
        raise SealError("not a sealed field ECHO knows")
    try:
        return AESGCM(key).decrypt(blob[1:1 + NONCE_BYTES], blob[1 + NONCE_BYTES:], aad)
    except InvalidTag as e:
        raise SealError("the sealed field does not open with this key") from e


class Sealer:
    """Seals text for one place (the associated data), e.g. b"echo/chats"."""

    def __init__(self, key, aad):
        self._key, self._aad = key, aad

    def seal_text(self, text):
        return seal(self._key, text.encode("utf-8"), self._aad)

    def open_text(self, blob):
        return unseal(self._key, blob, self._aad).decode("utf-8")


class SealedCodec:
    """The chat history codec (history.HistoryStore) that seals every text column."""

    name = "sealed-v1"

    def __init__(self, keys):
        self._sealer = Sealer(keys.seal_key, b"aevora.echo/chats")

    def seal(self, text):
        return self._sealer.seal_text(text)

    def open(self, blob):
        return self._sealer.open_text(blob)


def words(text):
    """The words of a text, casefolded, as the index sees them."""
    return [w.casefold() for w in _WORD.findall(text)]


class TokenHasher:
    def __init__(self, key):
        self._key = key

    def token(self, word):
        return hmac.new(self._key, word.casefold().encode("utf-8"), hashlib.sha256).digest()[:TOKEN_BYTES]
