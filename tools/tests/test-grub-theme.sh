#!/usr/bin/env bash
# Tests for the Aevora boot menu theme (FIXES L9): theme.txt uses only property names from the
# GRUB 2.12 manual ("Theme file format"), every file it names exists and is a PNG GRUB can read,
# its fonts are the ones build.sh makes, and libexec/aevora-grub-theme run against a fake /boot
# installs once, is idempotent, keeps the person's own custom.cfg, updates, opts out and fails
# safe. No root needed.
# Usage: bash tools/tests/test-grub-theme.sh
# shellcheck disable=SC2016  # quoted strings are GRUB script text to find, not expansions
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="${HERE}/../.."
THEME="${REPO}/desktop/shell/artwork/grub/aevora"
SCRIPT="${REPO}/desktop/shell/runtime/libexec/aevora-grub-theme"
UNIT="${REPO}/desktop/shell/runtime/systemd/aevora-grub-theme.service"
BUILD="${REPO}/desktop/image/build_files/build.sh"
WORK="$(mktemp -d)"; trap 'chmod -R u+rwx "${WORK}" 2>/dev/null; rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }

# --- 1. theme.txt: property names, referenced files, PNGs, fonts ---------------------------
python3 - "${THEME}" "${BUILD}" <<'PY'
import os, re, struct, sys
theme_dir, build = sys.argv[1], sys.argv[2]
# Allow-list: GRUB 2.12 manual, 7.3.3 (global), 7.3.5 (components), 7.3.6 (common).
GLOBAL = {"title-text", "title-font", "title-color", "message-font", "message-color",
          "message-bg-color", "desktop-image", "desktop-image-scale-method",
          "desktop-image-h-align", "desktop-image-v-align", "desktop-color", "terminal-box",
          "terminal-border", "terminal-left", "terminal-top", "terminal-width",
          "terminal-height", "terminal-font"}
COMMON = {"left", "top", "width", "height", "id"}
COMPONENTS = {
    "label": {"text", "font", "color", "align", "visible"},
    "image": {"file"},
    "progress_bar": {"fg_color", "bg_color", "border_color", "text_color", "bar_style",
                     "highlight_style", "highlight_overlay", "font", "text"},
    "circular_progress": {"center_bitmap", "tick_bitmap", "num_ticks", "ticks_disappear",
                          "start_angle"},
    "boot_menu": {"item_font", "selected_item_font", "item_color", "selected_item_color",
                  "icon_width", "icon_height", "item_height", "item_padding", "item_icon_space",
                  "item_spacing", "menu_pixmap_style", "item_pixmap_style",
                  "selected_item_pixmap_style", "scrollbar", "scrollbar_frame", "scrollbar_thumb",
                  "scrollbar_thumb_overlay", "scrollbar_slice", "scrollbar_left_pad",
                  "scrollbar_right_pad", "scrollbar_top_pad", "scrollbar_bottom_pad", "visible"},
    "canvas": set(), "hbox": set(), "vbox": set(),
}
SLICES = ("nw", "n", "ne", "w", "c", "e", "sw", "s", "se")
errors, files, fonts, seen = [], set(), set(), set()
text = open(os.path.join(theme_dir, "theme.txt"), encoding="utf-8").read()
block = None
for n, raw in enumerate(text.splitlines(), 1):
    line = raw.strip()
    if not line or line.startswith("#"):
        continue
    if block is None:
        m = re.fullmatch(r"\+\s*(\w+)\s*\{", line)
        if m:
            block = m.group(1)
            seen.add(block)
            if block not in COMPONENTS:
                errors.append(f"line {n}: unknown component {block}")
            continue
        m = re.fullmatch(r'([a-z-]+)\s*:\s*"([^"]*)"', line)
        if not m:
            errors.append(f"line {n}: not a quoted global property: {line}")
            continue
        name, value = m.groups()
        if name not in GLOBAL:
            errors.append(f"line {n}: unknown global property {name}")
    else:
        if line == "}":
            block = None
            continue
        m = re.fullmatch(r'(\w+)\s*=\s*("([^"]*)"|[^\s"]+)', line)
        if not m:
            errors.append(f"line {n}: not a component property: {line}")
            continue
        name, value = m.group(1), m.group(3) if m.group(3) is not None else m.group(2)
        if name not in COMMON | COMPONENTS.get(block, set()):
            errors.append(f"line {n}: {block} has no property {name}")
    if name in ("desktop-image", "file", "center_bitmap", "tick_bitmap"):
        files.add(value)
    elif name.endswith("pixmap_style") or name in ("terminal-box", "bar_style", "highlight_style",
                                                    "scrollbar_frame", "scrollbar_thumb"):
        files.update(value.replace("*", s) for s in SLICES)
    elif name.endswith("font"):
        fonts.add(value)
if block is not None:
    errors.append("unclosed component")
if not {"boot_menu", "image", "label", "progress_bar"} <= seen:
    errors.append("expected a boot_menu, the logo image, labels and the countdown bar")
if "__timeout__" not in text:
    errors.append("no __timeout__ countdown")
for f in sorted(files):
    p = os.path.join(theme_dir, f)
    if "/" in f or not os.path.isfile(p):
        errors.append(f"referenced file missing (or not in the theme dir): {f}")
        continue
pngs = sorted(f for f in os.listdir(theme_dir) if f.endswith(".png"))
for f in pngs:
    data = open(os.path.join(theme_dir, f), "rb").read()
    if data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR" or not data.endswith(b"IEND\xaeB`\x82"):
        errors.append(f"{f}: not a whole PNG")
        continue
    w, h, depth, ctype, _, _, interlace = struct.unpack(">IIBBBBB", data[16:29])
    if depth != 8 or ctype not in (2, 6) or interlace != 0:
        errors.append(f"{f}: GRUB reads 8-bit non-interlaced RGB/RGBA (got depth {depth}, type {ctype}, interlace {interlace})")
    if f == "background.png" and (w, h) != (1920, 1080):
        errors.append(f"background.png is {w}x{h}, expected 1920x1080")
unused = set(pngs) - files
if unused:
    errors.append(f"PNGs not used by theme.txt: {sorted(unused)}")
made = set(re.findall(r'"([^"]+ \d+)"', re.search(r"want = \{(.*?)\}", open(build).read(), re.S).group(1)))
if not fonts or fonts - made:
    errors.append(f"fonts not made by build.sh: {sorted(fonts - made)}")
sizes = {int(f.rsplit(" ", 1)[1]) for f in fonts}
if not all(16 <= s <= 28 for s in sizes):
    errors.append(f"font sizes outside 16-28: {sorted(sizes)}")
for e in errors:
    print("     " + e)
sys.exit(1 if errors else 0)
PY
result "theme.txt: manual property names, files present, PNGs GRUB can read, fonts made by build.sh" $?

# build.sh ships every theme file the theme names and makes the fonts the install script loads.
missing=0
grep -qF 'for f in theme.txt background.png logo.png; do' "${BUILD}" && grep -qF 'for box in select menu; do' "${BUILD}" \
    && grep -qF 'for part in nw n ne w c e sw s se; do' "${BUILD}" || missing=1
for f in "${THEME}"/*; do
    case "$(basename "${f}")" in
        theme.txt|background.png|logo.png|select_[nsewc]*.png|menu_[nsewc]*.png) ;;
        *) echo "     not installed by build.sh: ${f}"; missing=1 ;;
    esac
done
read -r -a script_fonts <<< "$(sed -n 's/^FONTS=(\(.*\))$/\1/p' "${SCRIPT}")"
for f in "${script_fonts[@]}"; do
    grep -qF -- "-o \"\${GRUB_THEME}/${f}\"" "${BUILD}" || missing=1
done
grep -qF 'command -v grub2-mkfont' "${BUILD}" && grep -qF 'systemctl enable aevora-grub-theme.service' "${BUILD}" || missing=1
result "build.sh installs the theme, makes the fonts the script loads, enables the unit" "${missing}"

grep -qx 'PrivateMounts=yes' "${UNIT}" && grep -qx 'WantedBy=multi-user.target' "${UNIT}" \
    && grep -qx 'Type=oneshot' "${UNIT}" && grep -qx 'ExecStart=/usr/libexec/aevora/aevora-grub-theme' "${UNIT}"
result "unit: root oneshot in its own mount namespace, wanted by multi-user.target" $?

# --- 2. the install script against a fake /boot ----------------------------------------------
SRC="${WORK}/src"; BOOTDIR="${WORK}/boot"; OPT="${WORK}/grub-theme.disabled"
mkdir -p "${SRC}" "${BOOTDIR}/grub2/loader-stand-in"
cp "${THEME}"/* "${SRC}/"
for f in inter-medium-24.pf2 inter-regular-18.pf2 inter-regular-16.pf2 mono-18.pf2; do printf 'PFF2 %s' "${f}" > "${SRC}/${f}"; done
printf 'set timeout=1\n' > "${BOOTDIR}/grub2/grub.cfg"
printf 'saved_entry=x\n' > "${BOOTDIR}/grub2/grubenv"
CUSTOM="${BOOTDIR}/grub2/custom.cfg"
printf 'menuentry "Mine" {\n  true\n}\n# keep me' > "${CUSTOM}"   # no final newline on purpose
run() { env -i PATH="${PATH}" AEVORA_GRUB_BOOT="${BOOTDIR}" AEVORA_GRUB_THEME_SRC="${SRC}" AEVORA_GRUB_OPTOUT="${OPT}" bash "${SCRIPT}"; }
snapshot() { (cd "${BOOTDIR}" && find . -print0 | LC_ALL=C sort -z | xargs -0 -I{} sh -c 'if [ -f "{}" ]; then sha256sum "{}"; else echo "dir {}"; fi'); }
blocks() { grep -c '^# BEGIN aevora-theme' "${CUSTOM}"; }
mine() { [[ "$(head -c "$(printf 'menuentry "Mine" {\n  true\n}\n# keep me' | wc -c)" "${CUSTOM}")" == "$(printf 'menuentry "Mine" {\n  true\n}\n# keep me')" ]]; }
untouched() { [[ "$(cat "${BOOTDIR}/grub2/grub.cfg")" == 'set timeout=1' && "$(cat "${BOOTDIR}/grub2/grubenv")" == 'saved_entry=x' ]]; }

run > "${WORK}/out1"; rc=$?
{ [[ ${rc} -eq 0 ]] && [[ -f "${BOOTDIR}/grub2/themes/aevora/theme.txt" && -f "${BOOTDIR}/grub2/themes/aevora/select_c.png" \
    && -f "${BOOTDIR}/grub2/themes/aevora/mono-18.pf2" && -s "${BOOTDIR}/grub2/themes/aevora/.source-sha256" \
    && -f "${BOOTDIR}/grub2/aevora-theme.cfg" ]] && [[ "$(blocks)" -eq 1 ]] && grep -qF 'source $prefix/aevora-theme.cfg' "${CUSTOM}"; }
result "first run: theme copied, aevora-theme.cfg written, one block in custom.cfg" $?
{ mine && grep -qx '# keep me' "${CUSTOM}" && untouched && [[ -z "$(find "${BOOTDIR}" -name '*.aevora-*' -o -name '.aevora-new')" ]]; }
result "first run: the person's custom.cfg kept, grub.cfg and grubenv untouched, no temporary files left" $?

before="$(snapshot)"
run > "${WORK}/out2"; rc=$?
{ [[ ${rc} -eq 0 ]] && [[ "$(snapshot)" == "${before}" ]] && [[ "$(blocks)" -eq 1 ]] && grep -q 'up to date' "${WORK}/out2"; }
result "second run: idempotent (nothing changes, still one block)" $?

printf '\n# added later\n' >> "${CUSTOM}"
run > /dev/null; rc=$?
{ [[ ${rc} -eq 0 && "$(blocks)" -eq 1 ]] && mine && grep -qx '# added later' "${CUSTOM}"; }
result "a line the person adds after the block is kept; still one block" $?

echo "# changed" >> "${SRC}/theme.txt"
run > /dev/null; rc=$?
{ [[ ${rc} -eq 0 ]] && grep -qx '# changed' "${BOOTDIR}/grub2/themes/aevora/theme.txt" && [[ "$(blocks)" -eq 1 ]]; }
result "a new shipped theme is copied over the old one" $?

# Fallback guards in aevora-theme.cfg: fonts first, then modules, then the graphics terminal;
# the theme is set only once gfxterm is on.
cfg="${BOOTDIR}/grub2/aevora-theme.cfg"
python3 - "${cfg}" <<'PY'
import re, sys
lines = [l.strip() for l in open(sys.argv[1]) if l.strip() and not l.strip().startswith("#")]
opens = sum(1 for l in lines if l.startswith("if "))
closes = sum(1 for l in lines if l == "fi")
fonts = [i for i, l in enumerate(lines) if re.fullmatch(r"if loadfont \$prefix/themes/aevora/[\w.-]+\.pf2; then", l)]
term = lines.index("if terminal_output gfxterm; then")
theme = lines.index("set theme=$prefix/themes/aevora/theme.txt")
gfxmode = lines.index("set gfxmode=auto")
ok = (opens == closes and len(fonts) == 4 and max(fonts) < gfxmode < term < theme
      and lines[0] == "if [ -f $prefix/themes/aevora/theme.txt ]; then"
      and "export theme" in lines and not any("terminal_output" in l for l in lines[:term]))
sys.exit(0 if ok else 1)
PY
result "aevora-theme.cfg: theme set only after every font loads and gfxterm starts (else text menu)" $?
if command -v grub2-script-check >/dev/null; then
    grub2-script-check "${cfg}" && grub2-script-check "${CUSTOM}"
    result "grub2-script-check accepts aevora-theme.cfg and custom.cfg" $?
fi

# Fails safe: a broken shipped theme (font missing) and an unwritable /boot change nothing.
before="$(snapshot)"
echo "# newer" >> "${SRC}/theme.txt"; mv "${SRC}/mono-18.pf2" "${WORK}/mono-18.pf2"
run > /dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && [[ "$(snapshot)" == "${before}" ]]; }
result "shipped font missing: exits non-zero, /boot unchanged" $?
mv "${WORK}/mono-18.pf2" "${SRC}/mono-18.pf2"
# A failure mid-way: the new theme directory is swapped in (themes/ is writable), then the cfg
# (which needs rewriting) cannot be written in grub2/; the theme swap must be undone.
echo "# edited by hand" >> "${cfg}"
before="$(snapshot)"
chmod a-w "${BOOTDIR}/grub2"
run > /dev/null 2>&1; rc=$?
chmod u+w "${BOOTDIR}/grub2"
{ [[ ${rc} -ne 0 ]] && [[ "$(snapshot)" == "${before}" ]] && ! grep -qx '# newer' "${BOOTDIR}/grub2/themes/aevora/theme.txt"; }
result "write fails after the theme swap: exits non-zero, swap undone, /boot unchanged, no temporary files" $?
run > /dev/null; rc=$?
{ [[ ${rc} -eq 0 ]] && grep -qx '# newer' "${BOOTDIR}/grub2/themes/aevora/theme.txt" && ! grep -q 'edited by hand' "${cfg}"; }
result "next run completes the update and restores aevora-theme.cfg" $?

: > "${OPT}"
run > /dev/null; rc=$?
{ [[ ${rc} -eq 0 ]] && [[ ! -e "${BOOTDIR}/grub2/themes/aevora" && ! -e "${cfg}" ]] && ! grep -q 'aevora-theme' "${CUSTOM}" \
    && mine && grep -qx '# added later' "${CUSTOM}" && untouched; }
result "opt-out: block, cfg and theme removed; the person's custom.cfg kept" $?
before="$(snapshot)"; run > /dev/null; rc=$?
{ [[ ${rc} -eq 0 ]] && [[ "$(snapshot)" == "${before}" ]]; }
result "opt-out again: nothing to do" $?
rm -f "${OPT}" "${CUSTOM}"
run > /dev/null && : > "${OPT}" && run > /dev/null
[[ ! -e "${CUSTOM}" ]]
result "opt-out removes a custom.cfg that held only the block" $?

rm -f "${OPT}"
printf 'menuentry "Mine" {\n  true\n}\n# BEGIN aevora-theme (edited by hand)\nset timeout=3\n# after the broken block\n' > "${CUSTOM}"
before="$(snapshot)"; run > /dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && [[ "$(snapshot)" == "${before}" ]] && grep -qx '# after the broken block' "${CUSTOM}"; }
result "a begin marker with no end marker: refuses, changes nothing, keeps the lines after it" $?
! grep -q 'remount,ro' "${SCRIPT}"
result "never remounts /boot read-only (would flip the shared superblock under bootupd)" $?

echo "aevora-grub-theme: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]] && echo "all passed"
