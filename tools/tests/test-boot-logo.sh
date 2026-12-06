#!/usr/bin/env bash
# Checks the boot splash steps of build.sh (FIXES H4) without building the image: the Aevora
# mark goes to every Plymouth and initramfs location Aurora's logo used, the initramfs is
# rebuilt after every other change and before the checks, and the checks look inside it.
# Usage: bash tools/tests/test-boot-logo.sh
# shellcheck disable=SC2016  # the quoted strings are build.sh source text to find, not expansions
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
fail=0
ok()   { echo "ok  $1"; }
bad()  { echo "FAIL $1"; fail=1; }
line_of() { grep -n -m1 -F -- "$1" "${BUILD}" | cut -d: -f1; }
has()  { grep -qF -- "$1" "${BUILD}"; }

# 1. Every location Aurora used: the spinner theme's watermarks (found, not listed, so a new
#    copy is covered too) and the white system logo that dracut copies.
if has "find /usr/share/plymouth/themes -name '*watermark*.png'" \
    && has 'install -m 0644 /tmp/aevora-watermark.png "${f}"' \
    && has 'BOOT_LOGO=/usr/share/pixmaps/system-logo-white.png' \
    && has 'put "${ART}/logos/aevora-boot-white-256.png" "${BOOT_LOGO}"'; then
    ok "Aevora mark installed to the Plymouth watermarks and system-logo-white.png"
else
    bad "build.sh does not replace every Plymouth/initramfs logo Aurora set"
fi
if grep -qF '"logos/aevora-boot-white-256.png": ("png", (256, 256))' \
    "${HERE}/../../desktop/image/build_files/validate-artwork.py"; then
    ok "boot mark comes from the validated artwork"
else
    bad "boot mark not in the artwork manifest"
fi

# 2. Order: logos replaced, then every other change, then dracut, then the checks.
replace=$(line_of 'put "${ART}/logos/aevora-boot-white-256.png" "${BOOT_LOGO}"')
dracut=$(line_of 'DRACUT_NO_XATTR=1 dracut --kver "${KVER}"')
checks=$(line_of '# --- Positive checks on the result')
last_change=$(awk -v stop="${checks:-0}" 'NR < stop && /^[[:space:]]*(put|put_exec|install|dnf|rm|ln|sed -i|cp|authselect|systemctl) / && !/ \/tmp\// {n = NR} END {print n + 0}' "${BUILD}")
if [[ -n "${replace}" && -n "${dracut}" && -n "${checks}" ]] \
    && (( replace < dracut && dracut < checks && last_change < dracut )); then
    ok "initramfs rebuilt after the logos and every other change, before the checks"
else
    bad "initramfs rebuild missing or out of order (logos ${replace:-none}, last change ${last_change}, dracut ${dracut:-none}, checks ${checks:-none})"
fi
if has '[[ ${#KVERS[@]} -eq 1 ]]'; then ok "exactly one kernel asserted"; else bad "kernel count not asserted"; fi
if has 'for part in initrd_args initrd_modules initrd_paths; do' && has "--reproducible --remove '\${DRACUT_REMOVE}'"; then
    ok "rebuild keeps the parent's dracut arguments, modules and file list"
else
    bad "rebuild not compared with the parent's initramfs"
fi

# 3. The checks look inside the rebuilt initramfs: Aevora files present, no Aurora logo left.
checks_text="$(sed -n "${checks:-1},\$p" "${BUILD}")"
if grep -qF 'lsinitrd --unpack "${INITRD}"' <<< "${checks_text}" \
    && grep -qF 'is not the Aevora file' <<< "${checks_text}" \
    && grep -qF 'AURORA_BOOT_SUMS' <<< "${checks_text}" \
    && grep -qF 'assert_plymouth_theme' <<< "${checks_text}"; then
    ok "checks compare the initramfs logos and reject Aurora's"
else
    bad "build.sh checks do not inspect the initramfs logos"
fi

if bash -n "${BUILD}"; then ok "build.sh parses"; else bad "build.sh syntax"; fi
[[ "${fail}" -eq 0 ]]
