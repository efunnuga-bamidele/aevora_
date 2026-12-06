"""Encrypted memory backup (.echomem): header b"ECHOMEM\\x01" | 12-byte nonce | AES-256-GCM(JSON).

The recovery key is 32 random bytes, shown once as base64url without padding; it is the AES key
itself and is never stored. The header is the associated data. Payload at most 8 MiB, as on
Android. NOTE: the Android key derivation and JSON layout are not documented in INVENTORY or
ARCHITECTURE, so this is Aevora's own layout; a phone backup may not import until checked
against a real file (ARCHITECTURE section 13, Phase 1 acceptance 8).
"""
import base64
import binascii
import json
import os

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

HEADER = b"ECHOMEM\x01"
NONCE_BYTES = 12
PAYLOAD_LIMIT = 8 * 1024 * 1024
FORMAT = "aevora-echo-memory"


class BackupError(Exception):
    """The backup cannot be made or opened; the message is for the person."""


def export(store, path):
    """Write the backup and return the recovery key (show it once, keep it nowhere)."""
    payload = json.dumps({"format": FORMAT, "version": 1, **store.snapshot()},
                         ensure_ascii=False).encode("utf-8")
    if len(payload) > PAYLOAD_LIMIT:
        raise BackupError("Memory is larger than 8 MB; forget some documents first.")
    key = os.urandom(32)
    nonce = os.urandom(NONCE_BYTES)
    data = HEADER + nonce + AESGCM(key).encrypt(nonce, payload, HEADER)
    tmp = f"{path}.part"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(data)
    os.replace(tmp, path)
    return base64.urlsafe_b64encode(key).rstrip(b"=").decode("ascii")


def restore(store, path, recovery_key):
    """Merge a backup into the store; returns how many items were added."""
    try:
        key = base64.urlsafe_b64decode(recovery_key.strip() + "=" * (-len(recovery_key.strip()) % 4))
    except (binascii.Error, ValueError) as e:
        raise BackupError("That recovery key is not valid.") from e
    if len(key) != 32:
        raise BackupError("That recovery key is not valid.")
    try:
        with open(path, "rb") as f:
            data = f.read(len(HEADER) + NONCE_BYTES + PAYLOAD_LIMIT + 17)
    except OSError as e:
        raise BackupError(f"Cannot read that backup: {e.strerror or e}") from e
    if not data.startswith(HEADER) or len(data) < len(HEADER) + NONCE_BYTES + 16:
        raise BackupError("That file is not an ECHO memory backup.")
    nonce = data[len(HEADER):len(HEADER) + NONCE_BYTES]
    try:
        payload = AESGCM(key).decrypt(nonce, data[len(HEADER) + NONCE_BYTES:], HEADER)
    except InvalidTag as e:
        raise BackupError("The recovery key does not open this backup.") from e
    try:
        snapshot = json.loads(payload)
    except ValueError as e:
        raise BackupError("The backup is damaged.") from e
    if snapshot.get("format") != FORMAT:
        raise BackupError("This backup was made in a format ECHO for Aevora cannot read yet.")
    return store.merge(snapshot)
