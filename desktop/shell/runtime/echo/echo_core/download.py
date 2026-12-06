"""Model downloads: resumable, size- and SHA-256-checked, renamed into place only when correct."""
import hashlib
import os
import shutil
import urllib.request
from urllib.parse import urlsplit

ALLOWED_HOSTS = frozenset({"huggingface.co"})
CHUNK = 1 << 20


class DownloadError(Exception):
    """The download failed; a partial file is kept so the next attempt resumes."""


class ChecksumError(DownloadError):
    """The finished file does not match the catalogue; it has been deleted."""


class DownloadCancelled(DownloadError):
    """Stopped on request; the partial file is kept."""


def sha256_of(path, chunk=CHUNK):
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        while block := f.read(chunk):
            digest.update(block)
    return digest.hexdigest()


def staging_path(entry, staging_dir):
    # Named by the expected hash, so a partial file can only ever resume the same file.
    return staging_dir / f"{entry.sha256}.part"


def download(entry, models_dir, staging_dir, progress=None, cancelled=None,
             allowed_hosts=ALLOWED_HOSTS, allowed_schemes=("https",), timeout=30):
    """Fetch entry into models_dir and return its path.

    progress(done_bytes, total_bytes) is called as bytes arrive; cancelled() returning True
    stops the transfer (DownloadCancelled). The finished file must have exactly entry.size bytes
    and entry.sha256, otherwise it is deleted and ChecksumError raised.
    """
    final = models_dir / entry.file
    if final.is_file() and final.stat().st_size == entry.size:
        return final
    url = urlsplit(entry.url)
    if url.scheme not in allowed_schemes or url.hostname not in allowed_hosts:
        raise DownloadError(f"{url.hostname} is not an allowed download host")
    models_dir.mkdir(parents=True, exist_ok=True)
    staging_dir.mkdir(parents=True, exist_ok=True)
    part = staging_path(entry, staging_dir)
    have = part.stat().st_size if part.exists() else 0
    if have > entry.size:
        part.unlink()
        have = 0
    if have < entry.size:
        _fetch(entry, part, have, progress, cancelled, timeout)
    if part.stat().st_size != entry.size:
        raise DownloadError("the download ended early; it will resume next time")
    if sha256_of(part) != entry.sha256:
        part.unlink()
        raise ChecksumError(f"{entry.name} did not match its fingerprint and was deleted")
    _move_into_place(part, final)
    return final


def _fetch(entry, part, have, progress, cancelled, timeout):
    headers = {"User-Agent": "Aevora-ECHO"}
    if have:
        headers["Range"] = f"bytes={have}-"
    request = urllib.request.Request(entry.url, headers=headers)
    try:
        response = urllib.request.urlopen(request, timeout=timeout)
    except OSError as e:
        raise DownloadError(f"cannot download {entry.name}: {e}") from e
    with response:
        if have and response.status == 206:
            if not (response.headers.get("Content-Range") or "").startswith(f"bytes {have}-"):
                raise DownloadError("the server resumed from the wrong place")
            mode = "ab"
        elif response.status == 200:
            have, mode = 0, "wb"  # the server ignored the range: start again
        else:
            raise DownloadError(f"unexpected answer from the server (HTTP {response.status})")
        with open(part, mode) as f:
            if progress:
                progress(have, entry.size)
            while True:
                if cancelled and cancelled():
                    raise DownloadCancelled("download paused")
                try:
                    block = response.read(CHUNK)
                except OSError as e:
                    raise DownloadError(f"the connection dropped: {e}") from e
                if not block:
                    break
                have += len(block)
                if have > entry.size:
                    f.close()
                    part.unlink()
                    raise ChecksumError(f"{entry.name} is larger than expected and was deleted")
                f.write(block)
                if progress:
                    progress(have, entry.size)


def _move_into_place(part, final):
    try:
        os.replace(part, final)
    except OSError:
        # Cache and data on different file systems: copy beside the target, then rename.
        tmp = final.with_name(final.name + ".tmp")
        shutil.copyfile(part, tmp)
        os.replace(tmp, final)
        part.unlink()
