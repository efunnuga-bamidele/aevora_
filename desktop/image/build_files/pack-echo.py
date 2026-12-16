#!/usr/bin/env python3
"""Pack the ECHO side-panel extension for the Novrin browser and write the policies naming it.

  pack-echo.py SOURCE-DIR CHROMIUM-DIR      prints the extension id on standard output
  pack-echo.py --no-echo CHROMIUM-DIR       the Server edition: no ECHO, so only the policy file,
                                            its forcelist naming uBlock Origin Lite alone

CHROMIUM-DIR is /usr/share/novrin/chromium in the image, seen by Flathub's Chromium as
/app/chromium/policies/novrin (docs/NOVRIN-BROWSER.md). Written there:
  echo/echo.crx                       the extension, a signed CRX3 file
  echo/update.xml                     the update manifest pointing at it (file://)
  policies/managed/novrin-echo.json   ExtensionInstallForcelist (install it from update.xml,
                                      and uBlock Origin Lite from the Chrome Web Store) and
                                      AutoLaunchProtocolsFromOrigins (novrin-echo: links open
                                      without a prompt from this extension's origin only)

uBlock Origin Lite is in the same list because Chromium takes a policy from one file only: with
two files in policies/managed naming ExtensionInstallForcelist, the last one by name wins
(components/policy/core/common/config_dir_policy_loader.cc), so one list must name both.

The signing key is generated here (openssl) and deleted before the script exits: no private
key is kept in the repository or the image. The extension id is derived from the public key,
so every image build gives ECHO a new id and these files name the new one; Chromium removes
the old copy when its id leaves the force-install list.

CRX3 layout (Chromium components/crx_file): "Cr24", version 3, header length, header
(protobuf CrxFileHeader), then the zip. The header carries the RSA public key, a SHA-256
PKCS#1 v1.5 signature and the signed data (the 16-byte crx id). The signature covers
"CRX3 SignedData\\0", the signed data's length (4 bytes, little-endian), the signed data and
the zip.
"""
import hashlib
import io
import json
import os
import pathlib
import struct
import subprocess
import sys
import tempfile
import zipfile

SANDBOX_DIR = "/app/chromium/policies/novrin"  # CHROMIUM-DIR as the sandbox sees it
# Ad and tracker blocking: uBlock Origin Lite (open source, Manifest V3), id from its own project
# page (github.com/uBlockOrigin/uBOL-home, "Chrome Web Store" link), installed and updated from the
# Web Store's update service. Force-installed: the person cannot remove it, but can turn
# filtering off for any site in its own panel.
UBLOCK_LITE = "ddkjiahejlhfcafbddmgiahcphecmpfh;https://clients2.google.com/service/update2/crx"


def varint(n):
    out = bytearray()
    while True:
        byte = n & 0x7F
        n >>= 7
        if n:
            out.append(byte | 0x80)
        else:
            out.append(byte)
            return bytes(out)


def field(number, payload):  # a length-delimited protobuf field
    return varint(number << 3 | 2) + varint(len(payload)) + payload


def zip_folder(src):
    paths = sorted(src.rglob("*"))
    if any(p.is_symlink() or not (p.is_file() or p.is_dir()) for p in paths):
        sys.exit(f"pack-echo: {src} holds a link or a special file")
    files = [p for p in paths if p.is_file()]
    if not files:
        sys.exit(f"pack-echo: {src} has no files")
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        for path in files:
            info = zipfile.ZipInfo(path.relative_to(src).as_posix(), date_time=(2026, 1, 1, 0, 0, 0))
            info.external_attr = 0o644 << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(info, path.read_bytes())
    return buf.getvalue()


def openssl(*args, data=None):
    return subprocess.run(["openssl", *args], input=data, stdout=subprocess.PIPE, check=True).stdout


def pack(archive):
    """Sign ARCHIVE with a fresh key; return (extension id, CRX3 bytes)."""
    with tempfile.TemporaryDirectory() as tmp:
        key = os.path.join(tmp, "key.pem")
        openssl("genpkey", "-quiet", "-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:2048", "-out", key)
        public_der = openssl("pkey", "-in", key, "-pubout", "-outform", "DER")
        crx_id = hashlib.sha256(public_der).digest()[:16]
        signed_data = field(1, crx_id)
        message = b"CRX3 SignedData\x00" + struct.pack("<I", len(signed_data)) + signed_data + archive
        signature = openssl("dgst", "-sha256", "-sign", key, data=message)
    header = field(2, field(1, public_der) + field(2, signature)) + field(10000, signed_data)
    ext_id = crx_id.hex().translate(str.maketrans("0123456789abcdef", "abcdefghijklmnop"))
    return ext_id, b"Cr24" + struct.pack("<II", 3, len(header)) + header + archive


def main(argv):
    if len(argv) == 2 and argv[0] == "--no-echo":  # Server: no CRX, no update manifest, no ECHO id
        dest = pathlib.Path(argv[1])
        (dest / "policies" / "managed").mkdir(parents=True, exist_ok=True)
        (dest / "policies" / "managed" / "novrin-echo.json").write_text(
            json.dumps({"ExtensionInstallForcelist": [UBLOCK_LITE]}, indent=2) + "\n", encoding="utf-8")
        return
    if len(argv) != 2:
        sys.exit("usage: pack-echo.py SOURCE-DIR CHROMIUM-DIR | pack-echo.py --no-echo CHROMIUM-DIR")
    src, dest = pathlib.Path(argv[0]), pathlib.Path(argv[1])
    version = json.loads((src / "manifest.json").read_text(encoding="utf-8"))["version"]
    ext_id, crx = pack(zip_folder(src))
    (dest / "echo").mkdir(parents=True, exist_ok=True)
    (dest / "policies" / "managed").mkdir(parents=True, exist_ok=True)
    (dest / "echo" / "echo.crx").write_bytes(crx)
    (dest / "echo" / "update.xml").write_text(
        "<?xml version='1.0' encoding='UTF-8'?>\n"
        "<gupdate xmlns='http://www.google.com/update2/response' protocol='2.0'>\n"
        f"  <app appid='{ext_id}'>\n"
        f"    <updatecheck codebase='file://{SANDBOX_DIR}/echo/echo.crx' version='{version}' />\n"
        "  </app>\n"
        "</gupdate>\n", encoding="utf-8")
    policy = {
        "ExtensionInstallForcelist": [f"{ext_id};file://{SANDBOX_DIR}/echo/update.xml", UBLOCK_LITE],
        "AutoLaunchProtocolsFromOrigins": [
            {"protocol": "novrin-echo", "allowed_origins": [f"chrome-extension://{ext_id}"]},
        ],
    }
    (dest / "policies" / "managed" / "novrin-echo.json").write_text(
        json.dumps(policy, indent=2) + "\n", encoding="utf-8")
    print(ext_id)


if __name__ == "__main__":
    main(sys.argv[1:])
