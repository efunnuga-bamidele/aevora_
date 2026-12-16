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
      text  - UTF-8 text without control characters (the licence notice, the GRUB theme file).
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
    "logos/novrin-logo-256.png": ("png", (256, 256)),
    "logos/novrin-boot-white-256.png": ("png", (256, 256)),
    "logos/novrin-mark.svg": ("svg", None),
    "logos/novrin-launcher-symbolic.svg": ("svg", None),
    "wallpapers/Novrin/metadata.json": ("meta", None),
    "grub/novrin/theme.txt": ("text", None),
    "grub/novrin/background.png": ("png", (1920, 1080)),
    "grub/novrin/logo.png": ("png", (96, 96)),
    "grub/novrin/select_nw.png": ("png", (14, 14)),
    "grub/novrin/select_n.png": ("png", (1, 14)),
    "grub/novrin/select_ne.png": ("png", (14, 14)),
    "grub/novrin/select_w.png": ("png", (14, 1)),
    "grub/novrin/select_c.png": ("png", (1, 1)),
    "grub/novrin/select_e.png": ("png", (14, 1)),
    "grub/novrin/select_sw.png": ("png", (14, 14)),
    "grub/novrin/select_s.png": ("png", (1, 14)),
    "grub/novrin/select_se.png": ("png", (14, 14)),
    "grub/novrin/menu_nw.png": ("png", (22, 22)),
    "grub/novrin/menu_n.png": ("png", (1, 22)),
    "grub/novrin/menu_ne.png": ("png", (22, 22)),
    "grub/novrin/menu_w.png": ("png", (22, 1)),
    "grub/novrin/menu_c.png": ("png", (1, 1)),
    "grub/novrin/menu_e.png": ("png", (22, 1)),
    "grub/novrin/menu_sw.png": ("png", (22, 22)),
    "grub/novrin/menu_s.png": ("png", (1, 22)),
    "grub/novrin/menu_se.png": ("png", (22, 22)),
    "wallpapers/Novrin/contents/images/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/Novrin/contents/images/5120x2880.png": ("png", (5120, 2880)),
    "wallpapers/Novrin/contents/images_dark/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/Novrin/contents/images_dark/5120x2880.png": ("png", (5120, 2880)),
    "wallpapers/NovrinCoast/metadata.json": ("meta", None),
    "wallpapers/NovrinCoast/contents/images/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/NovrinCoast/contents/images/5120x2880.png": ("png", (5120, 2880)),
    "wallpapers/NovrinCoast/contents/images_dark/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/NovrinCoast/contents/images_dark/5120x2880.png": ("png", (5120, 2880)),
    "wallpapers/NovrinSage/metadata.json": ("meta", None),
    "wallpapers/NovrinSage/contents/images/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/NovrinSage/contents/images/5120x2880.png": ("png", (5120, 2880)),
    "wallpapers/NovrinSage/contents/images_dark/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/NovrinSage/contents/images_dark/5120x2880.png": ("png", (5120, 2880)),
    "wallpapers/NovrinEmber/metadata.json": ("meta", None),
    "wallpapers/NovrinEmber/contents/images/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/NovrinEmber/contents/images/5120x2880.png": ("png", (5120, 2880)),
    "wallpapers/NovrinEmber/contents/images_dark/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/NovrinEmber/contents/images_dark/5120x2880.png": ("png", (5120, 2880)),
    "wallpapers/NovrinGraphite/metadata.json": ("meta", None),
    "wallpapers/NovrinGraphite/contents/images/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/NovrinGraphite/contents/images/5120x2880.png": ("png", (5120, 2880)),
    "wallpapers/NovrinGraphite/contents/images_dark/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/NovrinGraphite/contents/images_dark/5120x2880.png": ("png", (5120, 2880)),
    # R39: Novrin Glass (tools/make-glass-wallpapers.py); dark only, so images/ alone.
    "wallpapers/NovrinGlassNavy/metadata.json": ("meta", None),
    "wallpapers/NovrinGlassNavy/contents/images/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/NovrinGlassViolet/metadata.json": ("meta", None),
    "wallpapers/NovrinGlassViolet/contents/images/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/NovrinGlassEmerald/metadata.json": ("meta", None),
    "wallpapers/NovrinGlassEmerald/contents/images/3840x2160.png": ("png", (3840, 2160)),
    "wallpapers/NovrinGlassEmber/metadata.json": ("meta", None),
    "wallpapers/NovrinGlassEmber/contents/images/3840x2160.png": ("png", (3840, 2160)),
}
MAX_BYTES = 64 * 1024 * 1024
# 041 (Codex): the PNG checks below bound the container format, not the image decoder.
# The approved PNG bytes are therefore pinned here; a changed PNG is rejected until the
# new hash is reviewed and committed with this file.
PNG_SHA256 = {
    "grub/novrin/background.png": "6161f2e0033ebeb74cfead599de64ab95e0165b34582a35942806fa184e3467a",
    "grub/novrin/logo.png": "c6a334e181e9b2fae21cdd45e265d2174cedab5f304d118a04355bb000416f34",
    "grub/novrin/select_nw.png": "de6422284430c513102da7f6c66ed85052de5cb4b1be2f5f6d827d198e4e71b1",
    "grub/novrin/select_n.png": "8341ff4435ac97a2e2e9c885cef2479c814d9f4c77eb7cf2644f650d82922827",
    "grub/novrin/select_ne.png": "e62ebf25f2e14670b16558f9b72ed02443d6b3c767bc8e9d03be643600812080",
    "grub/novrin/select_w.png": "1d77fa6f81a2d8318cb9257d97e8a9fb22153010218816f7de5a2f4266a77826",
    "grub/novrin/select_c.png": "781faa46f6d4b93803c63815a19918feace5c6d0d1d470376db3856e9b1a3982",
    "grub/novrin/select_e.png": "d00146a734f075dc854d608b0f937b8a988362f5e87456456b2cc4e7d14d52f3",
    "grub/novrin/select_sw.png": "3c1635278cfb061c8d7092ec98cba9445c4037b710d5172a51354d0878088dcc",
    "grub/novrin/select_s.png": "6828fa19b5dec40b1618b1e112f1b9847ec05c699b4228641d716de936bf7793",
    "grub/novrin/select_se.png": "a1cf68bc1ab83a598bba8157df24cbca85669a6afa2339b540fdc0f43ab46ee9",
    "grub/novrin/menu_nw.png": "8e1535268e4024dae47e0dd91b97cc88653c1e5d775da329165d9f1d5c6d03bf",
    "grub/novrin/menu_n.png": "16b08a15c9bd2849d2c51c22fddf571fe0d15eee3ceb72ad2f805590914fccc2",
    "grub/novrin/menu_ne.png": "7dae299081cdc30f6685a6854fe64f4efecf4371a92f37a88d1dabf093803caf",
    "grub/novrin/menu_w.png": "27649b9b40c48b9449ba08b7316af23414a3b2872555f35bbdd833b157db6a20",
    "grub/novrin/menu_c.png": "8a029bc3ce252cffd550daf87d3011a14e368e67391be1065a24f731926e35a6",
    "grub/novrin/menu_e.png": "0a60f3c0d796d646ff39df28b7321f3aac4592380a39084e39380d94786a7688",
    "grub/novrin/menu_sw.png": "bb8da6de977c591d5f4dda247b8c771d80d8f90a36b6332b1d89126922117bc2",
    "grub/novrin/menu_s.png": "e33c57945e6af9fb1a8ac2a0b1a29747c4076285a03b80bc56970eafbb402ae9",
    "grub/novrin/menu_se.png": "d124252deddd3aa3fbf64979d0632fbfdaea81b30b3fbef67668e1214156e9a6",
    "logos/novrin-boot-white-256.png": "09d708242055a5c866e187f85c688f97455401e265a62a430b6e8266964c1114",
    "logos/novrin-logo-256.png": "370b50389e666b0af56c1e5a4ee1126bbfd71d87ee3b26ff0e9c03ff19426c37",
    "wallpapers/Novrin/contents/images/3840x2160.png": "7614c08cdc43e0b5f61a29f1880d022a17f89d14db4ae57e4b72211a725335cf",
    "wallpapers/Novrin/contents/images/5120x2880.png": "00b89b402025604a236cd5507ccfb8f7fdf65ac4ecbd33c40a589601f1d13068",
    "wallpapers/Novrin/contents/images_dark/3840x2160.png": "caaed6b3efadb18deacbbeb9ad744960ab468233beec58815b733ac9d2007f15",
    "wallpapers/Novrin/contents/images_dark/5120x2880.png": "9425181914440fa603eeb35674bc1f1fc94719c5d87106d6c1062f8023777ff9",
    "wallpapers/NovrinCoast/contents/images/3840x2160.png": "2992acbfbda74b9e8b1fce84a0b9f28188971576bb49e4f9d2233927f02a5401",
    "wallpapers/NovrinCoast/contents/images/5120x2880.png": "08d7492f6bdc065e2cd96f1d9c50b4acfca4553fc910fde2ff57d91c3fcda6c9",
    "wallpapers/NovrinCoast/contents/images_dark/3840x2160.png": "9b760b6eecf1ca490d6f61eb3afe3d098f2821741da74d653815f93ad8d54b7e",
    "wallpapers/NovrinCoast/contents/images_dark/5120x2880.png": "9464bc47b666f693443c684173c9da21f97681a033a887b043a3057cf922e7ff",
    "wallpapers/NovrinSage/contents/images/3840x2160.png": "b5e4da89f2496543d38c86dc603b553120e0e3e9c4f2cca274854ad7db0a43c8",
    "wallpapers/NovrinSage/contents/images/5120x2880.png": "259012ae8a4a7872a9ba1038de85024e7e69bbee93059022f3630095da49ffa2",
    "wallpapers/NovrinSage/contents/images_dark/3840x2160.png": "ca8482530619ad7776118988912303692368ab2ecaec9f6a2a0c9767711bbc19",
    "wallpapers/NovrinSage/contents/images_dark/5120x2880.png": "9e21d1fcc2fa752f7dfbce1360c3de43f54447f1fd7a3132515eb7d8aa1643d7",
    "wallpapers/NovrinEmber/contents/images/3840x2160.png": "b64c3207850844a9888e535caecacdd1ef9187ec842f30c2fe528135a261a0df",
    "wallpapers/NovrinEmber/contents/images/5120x2880.png": "7eb479c50f757bf75ce838f431bba755fb24283abdb327b01750b49edd2bd35e",
    "wallpapers/NovrinEmber/contents/images_dark/3840x2160.png": "70d21ae26ba974563ff6300e58f04e2f7983cba2ccf275e5a9e26bc8ea90129a",
    "wallpapers/NovrinEmber/contents/images_dark/5120x2880.png": "a0d119321cfa31ba90e125ce699feec315a1c8735cc8a608c2e315e4ae485515",
    "wallpapers/NovrinGraphite/contents/images/3840x2160.png": "bd80cad862660268496edccb5449da31d36987083f13bd6bd7c072e0ea9b3248",
    "wallpapers/NovrinGraphite/contents/images/5120x2880.png": "0d4b96379bbb7ce2ce7f0deb66e14891b61bf89efd0174a3991a804c9a719996",
    "wallpapers/NovrinGraphite/contents/images_dark/3840x2160.png": "1c84e7fafc7ec923b1c81a5d93c2687f40745d1fbf7d37a79ce5fb30fd0b779f",
    "wallpapers/NovrinGraphite/contents/images_dark/5120x2880.png": "8b71a8b93b0e4a881fa020f6c3ef055253d59686f989e64317aaf9fd600e195f",
    "wallpapers/NovrinGlassNavy/contents/images/3840x2160.png": "ad9db823983625e04050c769844de7bcc0d038cb59e4e542e7fa1272de755cf8",
    "wallpapers/NovrinGlassViolet/contents/images/3840x2160.png": "5d23a7325e8697faa17a24fad1c6863aa86fb28d3b1fbc11c38538af255322ec",
    "wallpapers/NovrinGlassEmerald/contents/images/3840x2160.png": "b408e2d36e943e0741f2f6553adb2d51f486d2ccf60319f179fc263a270cdc06",
    "wallpapers/NovrinGlassEmber/contents/images/3840x2160.png": "1d31baba08708337188eac4da3b52a2dc6ab639844be0229a7e10ba7f014c81e",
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
    # L7: each wallpaper package's Id is its folder's name (Novrin, NovrinCoast, ...).
    if k["Id"] != rel.split("/")[1] or k["License"] != "CC-BY-4.0":
        raise Reject(f"{rel}: Id must be the folder's name and License CC-BY-4.0")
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
