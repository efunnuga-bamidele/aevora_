"""Files attached to a question: plain text, Markdown, source code and PDF text (INVENTORY section 3).

The text goes into the prompt as a DATA block with the file name (echo_core.prompt). Photos
(PNG, JPEG, WebP up to 8 MB, E17) come back as a Picture, sent to the model as an image; audio
and video are still refused (ARCHITECTURE section 13, phase 2).
"""
import mimetypes
import subprocess
from dataclasses import dataclass
from pathlib import Path

TEXT_LIMIT = 200_000    # bytes of a text file, and characters kept from a PDF's text
PDF_LIMIT = 5_000_000   # bytes of a PDF file (the Android app's limit)
PDF_TIMEOUT = 20.0      # seconds for pdftotext
PDFTOTEXT = "pdftotext"

PICTURE_LIMIT = 8_000_000  # bytes of a photo (E17)
READS = "ECHO reads text, Markdown, source code and PDF files, and PNG, JPEG and WebP photos."
# E17: photo types by their first bytes (the name alone is not trusted).
PICTURE_TYPES = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".webp": "image/webp"}


class AttachmentError(Exception):
    """The file cannot be attached; the message says why in plain words."""


@dataclass(frozen=True)
class Extracted:
    name: str
    text: str
    truncated: bool = False


@dataclass(frozen=True)
class Picture:
    """A photo for the vision model (E17): its bytes stay in memory and are never saved."""
    name: str
    mime: str
    data: bytes


def picture_mime(data):
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if data.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    return ""


def picture(name, data):
    """Check a photo's size and type (also for camera shots and scaled copies)."""
    if len(data) > PICTURE_LIMIT:
        _picture_too_big(name)
    mime = picture_mime(data)
    if not mime:
        raise AttachmentError(f"{name} is not a PNG, JPEG or WebP photo.")
    return Picture(name, mime, data)


def _picture_too_big(name):
    raise AttachmentError(f"{name} is larger than {_limit_text(PICTURE_LIMIT)}; "
                          f"ECHO looks at photos up to {_limit_text(PICTURE_LIMIT)}.")


def _limit_text(size):
    return f"{size // 1000} KB" if size < 1_000_000 else f"{size // 1_000_000} MB"


def extract(path, pdftotext=PDFTOTEXT, timeout=PDF_TIMEOUT):
    """Read path and return its text, or raise AttachmentError."""
    path = Path(path).absolute()  # absolute, so the name can never read as a pdftotext option
    name = path.name
    if not path.is_file():
        raise AttachmentError(f"{name}: no such file.")
    mime = mimetypes.guess_type(name)[0] or ""
    size = path.stat().st_size
    if path.suffix.lower() in PICTURE_TYPES:  # E17
        if size > PICTURE_LIMIT:
            _picture_too_big(name)  # refused before reading it
        return picture(name, path.read_bytes())
    if mime.split("/")[0] in ("image", "audio", "video"):
        raise AttachmentError(f"{name}: audio, video and this kind of picture come in a later "
                              f"ECHO update. {READS}")
    if path.suffix.lower() == ".pdf" or mime == "application/pdf":
        if size > PDF_LIMIT:
            raise AttachmentError(f"{name} is larger than {_limit_text(PDF_LIMIT)}; "
                                  f"ECHO reads PDFs up to {_limit_text(PDF_LIMIT)}.")
        return _pdf(path, pdftotext, timeout)
    if size > TEXT_LIMIT:
        raise AttachmentError(f"{name} is larger than {_limit_text(TEXT_LIMIT)}; "
                              f"ECHO reads text files up to {_limit_text(TEXT_LIMIT)}.")
    data = path.read_bytes()
    if b"\0" in data:
        raise AttachmentError(f"{name} is not a text file. {READS}")
    text = data.decode("utf-8-sig", errors="replace")
    if not text.strip():
        raise AttachmentError(f"{name} is empty.")
    return Extracted(name, text)


def _pdf(path, pdftotext, timeout):
    name = path.name
    try:
        done = subprocess.run([pdftotext, "-layout", str(path), "-"], stdin=subprocess.DEVNULL,
                              capture_output=True, timeout=timeout, check=False)
    except FileNotFoundError:
        raise AttachmentError("Reading PDFs needs pdftotext (poppler-utils), "
                              "which is not installed.") from None
    except subprocess.TimeoutExpired:
        raise AttachmentError(f"{name} took too long to read.") from None
    errors = done.stderr.decode("utf-8", "replace").lower()
    # pdftotext exit codes: 1 cannot open (a password is one reason), 3 copying not allowed.
    if done.returncode == 3 or (done.returncode == 1 and "password" in errors):
        raise AttachmentError(f"{name} is password-protected or locked against copying; "
                              "ECHO cannot read it.")
    if done.returncode != 0:
        raise AttachmentError(f"{name} cannot be read as a PDF.")
    text = done.stdout.decode("utf-8", "replace")
    if not text.strip():
        raise AttachmentError(f"{name} has no readable text layer (a scanned page?).")
    if len(text) > TEXT_LIMIT:
        return Extracted(name, text[:TEXT_LIMIT], truncated=True)
    return Extracted(name, text)
