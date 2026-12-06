#!/usr/bin/env python3
"""Fail-closed validation of the inert artwork tree before the privileged install (039 P1).

Usage: validate-artwork.py <artwork-root>

Every file under the root must be listed in MANIFEST below, and every listed file must exist.
For each file:
  * the path must resolve beneath the fixed root with no symbolic link in any component,
    and every component must be a real directory or (last) a regular file;
  * the content must pass a format-aware allowlist:
      png   - signature, every chunk CRC, allowlisted chunk types only, exact expected size,
              and the exact reviewed bytes (SHA-256 pin);
      svg   - well-formed XML, no DOCTYPE/entities/processing instructions, SVG namespace only,
              allowlisted elements and attributes, value grammars for every attribute;
      meta  - wallpaper metadata.json matching a fixed data-only schema;
      text  - UTF-8 text without control characters (the licence notice).
Any error, including an unreadable file, rejects the whole tree (exit 1).
"""
import hashlib
import json
import os
import re
import stat
import struct
import sys
import xml.etree.ElementTree as ET
import zlib

MANIFEST = {
    "LICENSE.md": ("text", None),
    "logos/aevora-logo-256.png": ("png", (256, 256)),
    "logos/aevora-boot-white-256.png": ("png", (256, 256)),
    "logos/aevora-mark.svg": ("svg", None),
    "logos/aevora-launcher-symbolic.svg": ("svg", None),
    "wallpapers/Aevora/metadata.json": ("meta", None),
    "wallpapers/Aevora/contents/images/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/Aevora/contents/images/5120x2880.png": ("png", (5120, 2880)),
    "wallpapers/Aevora/contents/images_dark/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/Aevora/contents/images_dark/5120x2880.png": ("png", (5120, 2880)),
}
MAX_BYTES = 64 * 1024 * 1024
# 041 (Codex): the PNG checks below bound the container format, not the image decoder.
# The approved PNG bytes are therefore pinned here; a changed PNG is rejected until the
# new hash is reviewed and committed with this file.
PNG_SHA256 = {
    "logos/aevora-boot-white-256.png": "7806608e6bf12e0db88188ae6d742a0399c1b994f53c0c9eff3a01bf7e6d09ad",
    "logos/aevora-logo-256.png": "639a9c0f0d75e7a14f9317952a281f46ceaaede6b8151d6771c3f7d57d2618a1",
    "wallpapers/Aevora/contents/images/3840x2160.png": "7614c08cdc43e0b5f61a29f1880d022a17f89d14db4ae57e4b72211a725335cf",
    "wallpapers/Aevora/contents/images/5120x2880.png": "00b89b402025604a236cd5507ccfb8f7fdf65ac4ecbd33c40a589601f1d13068",
    "wallpapers/Aevora/contents/images_dark/3840x2160.png": "caaed6b3efadb18deacbbeb9ad744960ab468233beec58815b733ac9d2007f15",
    "wallpapers/Aevora/contents/images_dark/5120x2880.png": "9425181914440fa603eeb35674bc1f1fc94719c5d87106d6c1062f8023777ff9",
}


class Reject(Exception):
    pass


# --- paths ---------------------------------------------------------------------------
def walk_tree(root):
    """Return the set of file paths (relative) under root; reject anything that is not a
    real directory or a regular file, and any symbolic link."""
    found = set()
    for dirpath, dirnames, filenames in os.walk(root, followlinks=False, onerror=raise_walk):
        for name in dirnames + filenames:
            full = os.path.join(dirpath, name)
            st = os.lstat(full)
            rel = os.path.relpath(full, root)
            if stat.S_ISLNK(st.st_mode):
                raise Reject(f"{rel}: symbolic link")
            if name in filenames:
                if not stat.S_ISREG(st.st_mode):
                    raise Reject(f"{rel}: not a regular file")
                found.add(rel.replace(os.sep, "/"))
            elif not stat.S_ISDIR(st.st_mode):
                raise Reject(f"{rel}: not a directory")
    return found


def raise_walk(err):
    raise Reject(f"cannot read directory: {err}")


def checked_path(root, rel):
    """Walk each component from the root with lstat; no links, no escapes."""
    if rel.startswith("/") or "\\" in rel or any(p in ("", ".", "..") for p in rel.split("/")):
        raise Reject(f"{rel}: not a plain relative path")
    path = root
    parts = rel.split("/")
    for i, part in enumerate(parts):
        path = os.path.join(path, part)
        st = os.lstat(path)
        last = i == len(parts) - 1
        if stat.S_ISLNK(st.st_mode):
            raise Reject(f"{rel}: symbolic link in path")
        if last and not stat.S_ISREG(st.st_mode):
            raise Reject(f"{rel}: not a regular file")
        if not last and not stat.S_ISDIR(st.st_mode):
            raise Reject(f"{rel}: parent component is not a directory")
    real_root = os.path.realpath(root)
    if os.path.commonpath([os.path.realpath(path), real_root]) != real_root:
        raise Reject(f"{rel}: resolves outside the artwork root")
    if st.st_size > MAX_BYTES:
        raise Reject(f"{rel}: larger than {MAX_BYTES} bytes")
    return path


def read(path):
    with open(path, "rb") as fh:
        return fh.read(MAX_BYTES + 1)


# --- PNG -----------------------------------------------------------------------------
PNG_SIG = b"\x89PNG\r\n\x1a\n"
PNG_CHUNKS = {b"IHDR", b"PLTE", b"IDAT", b"IEND", b"tRNS", b"gAMA", b"cHRM", b"sRGB",
              b"iCCP", b"sBIT", b"pHYs", b"bKGD"}


def check_png(rel, data, size):
    if not data.startswith(PNG_SIG):
        raise Reject(f"{rel}: not a PNG")
    pos, first, ended = len(PNG_SIG), True, False
    while pos < len(data):
        if ended:
            raise Reject(f"{rel}: data after IEND")
        if pos + 8 > len(data):
            raise Reject(f"{rel}: truncated chunk header")
        length, ctype = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        crc_at = pos + 8 + length
        if len(body) != length or crc_at + 4 > len(data):
            raise Reject(f"{rel}: truncated chunk")
        (crc,) = struct.unpack(">I", data[crc_at:crc_at + 4])
        if zlib.crc32(ctype + body) & 0xFFFFFFFF != crc:
            raise Reject(f"{rel}: bad CRC in {ctype!r}")
        if ctype not in PNG_CHUNKS:
            raise Reject(f"{rel}: chunk {ctype!r} not allowed")
        if first:
            if ctype != b"IHDR" or length != 13:
                raise Reject(f"{rel}: IHDR must come first")
            width, height = struct.unpack(">II", body[:8])
            if (width, height) != size:
                raise Reject(f"{rel}: size {width}x{height}, expected {size[0]}x{size[1]}")
            first = False
        ended = ctype == b"IEND"
        pos = crc_at + 4
    if not ended:
        raise Reject(f"{rel}: no IEND")


# --- SVG -----------------------------------------------------------------------------
SVG_NS = "{http://www.w3.org/2000/svg}"
NUM = r"-?(?:\d+\.?\d*|\.\d+)"
COLOUR = re.compile(r"#[0-9A-Fa-f]{6}|#[0-9A-Fa-f]{3}|currentColor|none")
PATH_D = re.compile(r"[MmLlHhVvCcSsQqTtAaZz0-9.,\s\-]+")
LENGTH = re.compile(NUM)
VIEWBOX = re.compile(rf"{NUM}[\s,]+{NUM}[\s,]+{NUM}[\s,]+{NUM}")
PLAIN_TEXT = re.compile(r"[\w .,'()\-]*")
SVG_ALLOWED = {
    "svg": {"width": LENGTH, "height": LENGTH, "viewBox": VIEWBOX, "role": re.compile("img")},
    "title": {},
    "desc": {},
    "g": {"fill": COLOUR},
    "path": {"d": PATH_D, "fill": COLOUR, "fill-rule": re.compile("nonzero|evenodd"),
             "opacity": re.compile(NUM)},
}


def check_svg(rel, data):
    text = data.decode("utf-8")
    lowered = text.lower()
    for banned in ("<!doctype", "<!entity", "<?xml-stylesheet", "<![cdata["):
        if banned in lowered:
            raise Reject(f"{rel}: '{banned}' not allowed")
    if re.search(r"<\?(?!xml\s)", text):
        raise Reject(f"{rel}: processing instruction not allowed")
    root = ET.fromstring(text)
    if root.tag != SVG_NS + "svg":
        raise Reject(f"{rel}: root element is not <svg>")
    for el in root.iter():
        if not isinstance(el.tag, str) or not el.tag.startswith(SVG_NS):
            raise Reject(f"{rel}: element outside the SVG namespace: {el.tag}")
        name = el.tag[len(SVG_NS):]
        if name not in SVG_ALLOWED:
            raise Reject(f"{rel}: element <{name}> not allowed")
        for attr, value in el.attrib.items():
            grammar = SVG_ALLOWED[name].get(attr)
            if grammar is None or not grammar.fullmatch(value.strip()):
                raise Reject(f"{rel}: attribute {attr}={value!r} on <{name}> not allowed")
        body = (el.text or "").strip()
        if name in ("title", "desc"):
            if len(el) or not PLAIN_TEXT.fullmatch(body):
                raise Reject(f"{rel}: <{name}> must hold plain text only")
        elif body:
            raise Reject(f"{rel}: text content in <{name}> not allowed")
        if (el.tail or "").strip():
            raise Reject(f"{rel}: stray text after <{name}>")


# --- wallpaper metadata and text ------------------------------------------------------
SAFE_STRING = re.compile(r"[A-Za-z0-9 .,()\-]{1,80}")


def check_meta(rel, data):
    meta = json.loads(data.decode("utf-8"))
    if set(meta) != {"KPlugin"}:
        raise Reject(f"{rel}: only the KPlugin object is allowed")
    k = meta["KPlugin"]
    if not isinstance(k, dict) or set(k) != {"Authors", "Id", "License", "Name"}:
        raise Reject(f"{rel}: KPlugin keys must be Authors, Id, License, Name")
    if k["Id"] != "Aevora" or k["License"] != "CC-BY-4.0":
        raise Reject(f"{rel}: Id must be Aevora and License CC-BY-4.0")
    if not isinstance(k["Name"], str) or not SAFE_STRING.fullmatch(k["Name"]):
        raise Reject(f"{rel}: Name must be a short plain string")
    authors = k["Authors"]
    if not isinstance(authors, list) or not 1 <= len(authors) <= 4:
        raise Reject(f"{rel}: Authors must be a list of 1 to 4 entries")
    for a in authors:
        if not isinstance(a, dict) or set(a) != {"Name"} or not isinstance(a["Name"], str) \
                or not SAFE_STRING.fullmatch(a["Name"]):
            raise Reject(f"{rel}: each author is {{'Name': plain string}}")


def check_text(rel, data):
    text = data.decode("utf-8")
    if re.search(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]", text):
        raise Reject(f"{rel}: control characters not allowed")


def validate(root):
    if not os.path.isdir(root) or os.path.islink(root):
        raise Reject(f"{root}: artwork root is not a real directory")
    present = walk_tree(root)
    extra = sorted(present - set(MANIFEST))
    missing = sorted(set(MANIFEST) - present)
    if extra:
        raise Reject(f"unexpected files: {', '.join(extra)}")
    if missing:
        raise Reject(f"missing files: {', '.join(missing)}")
    for rel, (kind, size) in sorted(MANIFEST.items()):
        data = read(checked_path(root, rel))
        if len(data) > MAX_BYTES:
            raise Reject(f"{rel}: too large")
        if kind == "png":
            check_png(rel, data, size)
            if hashlib.sha256(data).hexdigest() != PNG_SHA256.get(rel):
                raise Reject(f"{rel}: not the reviewed PNG (SHA-256 pin)")
        elif kind == "svg":
            check_svg(rel, data)
        elif kind == "meta":
            check_meta(rel, data)
        else:
            check_text(rel, data)
        print(f"ok  {kind:<4} {rel}")


def main(argv):
    if len(argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        validate(argv[1])
    except Exception as exc:  # fail closed on any error, including unreadable input
        print(f"artwork rejected: {exc}", file=sys.stderr)
        return 1
    print("artwork accepted")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
