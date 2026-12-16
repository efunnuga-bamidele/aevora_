#!/usr/bin/env bash
# Acceptance cases for desktop/image/build_files/validate-artwork.py (039 P1, 040 item 1).
# Builds a valid artwork tree from generated fixtures, then breaks it one way per case.
# Usage: bash tools/tests/test-validate-artwork.sh [real-artwork-dir]
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
VALIDATOR="${HERE}/../../desktop/image/build_files/validate-artwork.py"
REAL="${1:-${HERE}/../../desktop/shell/artwork}"
WORK="$(mktemp -d)"
trap 'chmod -R u+rwx "${WORK}" 2>/dev/null; rm -rf "${WORK}"' EXIT
pass=0
fail=0

make_tree() {
    python3 - "$1" "${REAL}" <<'PY'
import os, struct, sys, zlib
root = sys.argv[1]
def png(w, h):
    def chunk(t, b):
        return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b) & 0xFFFFFFFF)
    raw = zlib.compress(b"\x00" * (w * 3 + 1) * h, 9)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) \
        + chunk(b"IDAT", raw) + chunk(b"IEND", b"")
svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16" role="img">\n'
       '  <title>Test mark</title>\n  <path fill="currentColor" d="M2 12.8 6.75 2.7Z"/>\n</svg>\n')
files = {
    "LICENSE.md": b"# Artwork licences\n\nCC BY 4.0 for wallpapers.\n",
    "logos/novrin-logo-256.png": png(256, 256),
    "logos/novrin-boot-white-256.png": png(256, 256),
    "logos/novrin-mark.svg": svg.encode(),
    "logos/novrin-launcher-symbolic.svg": svg.encode(),
    "wallpapers/Novrin/metadata.json":
        b'{"KPlugin": {"Authors": [{"Name": "Novrin project"}], "Id": "Novrin", '
        b'"License": "CC-BY-4.0", "Name": "Novrin Dawn and Dusk"}}',
}
files["grub/novrin/theme.txt"] = b'desktop-image: "background.png"\n'
for n in ["background", "logo"] + [f"{b}_{p}" for b in ("select", "menu")
                                   for p in ("nw", "n", "ne", "w", "c", "e", "sw", "s", "se")]:
    files[f"grub/novrin/{n}.png"] = b""  # replaced by the committed PNG below
for t, name in (("Coast", "Novrin Coast"), ("Sage", "Novrin Sage"), ("Ember", "Novrin Ember"),
                ("Graphite", "Novrin Graphite")):
    files[f"wallpapers/Novrin{t}/metadata.json"] = (
        '{"KPlugin": {"Authors": [{"Name": "Novrin project"}], "Id": "Novrin%s", '
        '"License": "CC-BY-4.0", "Name": "%s"}}' % (t, name)).encode()
for t in ("Navy", "Violet", "Emerald", "Ember"):  # R39: Novrin Glass, images/ only
    files[f"wallpapers/NovrinGlass{t}/metadata.json"] = (
        '{"KPlugin": {"Authors": [{"Name": "Novrin project"}], "Id": "NovrinGlass%s", '
        '"License": "CC-BY-4.0", "Name": "Novrin Glass %s"}}' % (t, t)).encode()
    files[f"wallpapers/NovrinGlass{t}/contents/images/3840x2160.png"] = png(3840, 2160)
for wp in ("Novrin", "NovrinCoast", "NovrinSage", "NovrinEmber", "NovrinGraphite"):
    for d in ("images", "images_dark"):
        for w, h in ((3840, 2160), (5120, 2880)):
            files[f"wallpapers/{wp}/contents/{d}/{w}x{h}.png"] = png(w, h)
# The reviewed PNGs are pinned by hash, so the valid tree uses the committed PNGs.
real = sys.argv[2]
for rel in list(files):
    if rel.endswith(".png"):
        with open(os.path.join(real, rel), "rb") as fh:
            files[rel] = fh.read()
for rel, data in files.items():
    p = os.path.join(root, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "wb") as fh:
        fh.write(data)
PY
}

# A well-formed 256x256 PNG that is not the reviewed file.
plain_png() {
    python3 - "$1" <<'PY'
import struct, sys, zlib
w = h = 256
def chunk(t, b):
    return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b) & 0xFFFFFFFF)
data = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(b"\x00" * (w * 3 + 1) * h)) + chunk(b"IEND", b""))
open(sys.argv[1], "wb").write(data)
PY
}

# case NAME EXPECT(accept|reject) MUTATION...
case_() {
    local name="$1" expect="$2"
    shift 2
    local tree="${WORK}/${name}"
    mkdir -p "${tree}"
    make_tree "${tree}"
    if ! (cd "${tree}" && eval "$*"); then
        fail=$((fail + 1)); echo "FAIL ${name}: the mutation itself failed"; return
    fi
    local want_reason=""
    if [[ -e "${tree}/.expect-pin" ]]; then rm "${tree}/.expect-pin"; want_reason="SHA-256 pin"; fi
    if python3 "${VALIDATOR}" "${tree}" >/dev/null 2>"${WORK}/err"; then got=accept; else got=reject; fi
    if [[ -n "${want_reason}" ]] && ! grep -q "${want_reason}" "${WORK}/err"; then
        got="reject for another reason: $(cat "${WORK}/err")"
    fi
    if [[ "${got}" == "${expect}" ]]; then
        pass=$((pass + 1)); echo "PASS ${name} (${got})"
    else
        fail=$((fail + 1)); echo "FAIL ${name}: expected ${expect}, got ${got}: $(cat "${WORK}/err")"
    fi
}

M=logos/novrin-mark.svg
case_ valid-tree accept true
case_ extra-file reject 'echo x > logos/extra.png'
case_ missing-file reject 'rm logos/novrin-logo-256.png'
case_ symlink-file reject 'rm logos/novrin-logo-256.png && ln -s novrin-boot-white-256.png logos/novrin-logo-256.png'
case_ symlink-outside reject 'rm LICENSE.md && ln -s /etc/hostname LICENSE.md'
# shellcheck disable=SC2016  # expanded by eval inside the case
case_ symlink-parent reject 'mv wallpapers ../wp-${RANDOM} && ln -s "$(ls -d ../wp-* | head -1)" wallpapers'
case_ fifo reject 'rm LICENSE.md && mkfifo LICENSE.md'
case_ dir-in-place-of-file reject 'rm LICENSE.md && mkdir LICENSE.md'
case_ svg-script reject "sed -i 's#</svg>#<script>alert(1)</script></svg>#' ${M}"
case_ svg-foreignobject reject "sed -i 's#</svg>#<foreignObject/></svg>#' ${M}"
case_ svg-href reject "sed -i 's#<path #<path href=\"http://x/\" #' ${M}"
case_ svg-xlink reject "sed -i 's|<svg |<svg xmlns:xlink=\"http://www.w3.org/1999/xlink\" |; s|<path |<path xlink:href=\"#a\" |' ${M}"
case_ svg-style-url reject "sed -i 's#<path #<path style=\"fill:url(http://x)\" #' ${M}"
case_ svg-fill-url reject "sed -i 's#fill=\"currentColor\"#fill=\"url(\\#g)\"#' ${M}"
case_ svg-doctype reject "sed -i '1i <!DOCTYPE svg [<!ENTITY x \"y\">]>' ${M}"
case_ svg-pi reject "sed -i '1i <?xml-stylesheet href=\"a.css\"?>' ${M}"
case_ svg-onload reject "sed -i 's#<svg #<svg onload=\"x()\" #' ${M}"
case_ svg-image reject "sed -i 's#</svg>#<image/></svg>#' ${M}"
case_ svg-other-namespace reject "sed -i 's#</svg>#<x:a xmlns:x=\"urn:x\"/></svg>#' ${M}"
case_ svg-malformed reject "sed -i 's#</svg>##' ${M}"
case_ svg-not-utf8 reject "printf '\\xff\\xfe' >> ${M}"
case_ png-valid-but-unreviewed reject 'plain_png logos/novrin-logo-256.png && touch .expect-pin'
case_ png-bad-crc reject 'printf "\x00" | dd of=logos/novrin-logo-256.png bs=1 seek=30 conv=notrunc 2>/dev/null'
case_ png-wrong-size reject 'cp logos/novrin-logo-256.png wallpapers/Novrin/contents/images/3840x2160.png'
case_ png-trailing-data reject 'echo junk >> logos/novrin-logo-256.png'
case_ png-not-png reject 'echo "<svg/>" > logos/novrin-logo-256.png'
case_ png-text-chunk reject "python3 -c \"
import struct,zlib;p='logos/novrin-logo-256.png';d=open(p,'rb').read();b=b'Comment\x00hi';c=struct.pack('>I',len(b))+b'tEXt'+b+struct.pack('>I',zlib.crc32(b'tEXt'+b)&0xFFFFFFFF);open(p,'wb').write(d[:33]+c+d[33:])\""
case_ meta-extra-key reject "sed -i 's#\"Name\": \"Novrin Dawn and Dusk\"#\"Name\": \"Novrin Dawn and Dusk\", \"X-Exec\": \"sh\"#' wallpapers/Novrin/metadata.json"
case_ meta-id-not-folder reject "sed -i 's#\"Id\": \"NovrinSage\"#\"Id\": \"Novrin\"#' wallpapers/NovrinSage/metadata.json"
case_ meta-wrong-licence reject "sed -i 's#CC-BY-4.0#MIT#' wallpapers/Novrin/metadata.json"
case_ meta-not-json reject 'echo "{" > wallpapers/Novrin/metadata.json'
case_ text-control-chars reject "printf '\\x1b[31m' >> LICENSE.md"
if [[ "$(id -u)" != 0 ]]; then
    case_ unreadable-file reject 'chmod 000 logos/novrin-mark.svg'
    case_ unreadable-dir reject 'chmod 000 wallpapers/Novrin/contents/images_dark'
else
    echo "SKIP unreadable-file, unreadable-dir (running as root)"
fi

[[ -d "${REAL}/logos" ]] || { echo "committed artwork not found at ${REAL}" >&2; exit 1; }
if true; then
    if python3 "${VALIDATOR}" "${REAL}" >/dev/null 2>"${WORK}/err"; then
        pass=$((pass + 1)); echo "PASS committed-artwork (accept)"
    else
        fail=$((fail + 1)); echo "FAIL committed-artwork: $(cat "${WORK}/err")"
    fi
fi

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
