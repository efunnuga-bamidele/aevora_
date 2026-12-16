#!/usr/bin/env bash
# Checks the boot splash steps of the image build (FIXES H4) without building the image: the
# Novrin mark goes to every Plymouth and initramfs location Aurora's logo used, the initramfs is
# rebuilt in its own step after build.sh, the rebuild is compared with the parent's initramfs,
# and the checks look inside it. The comparison functions are taken from initramfs.sh and run
# against small lsinitrd listings.
# Usage: bash tools/tests/test-boot-logo.sh
# shellcheck disable=SC2016  # the quoted strings are build source text to find, not expansions
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
IMAGE="${HERE}/../../desktop/image"
BUILD="${IMAGE}/build_files/build.sh"
INITRAMFS="${IMAGE}/build_files/initramfs.sh"
fail=0
ok()   { echo "ok  $1"; }
bad()  { echo "FAIL $1"; fail=1; }
has()  { grep -qF -- "$1" "${2:-${BUILD}}"; }
line_of() { grep -n -m1 -F -- "$1" "$2" | cut -d: -f1; }

# 1. Every location Aurora used: the spinner theme's watermarks (found, not listed, so a new
#    copy is covered too) and the white system logo that dracut copies.
if has "find /usr/share/plymouth/themes -name '*watermark*.png'" \
    && has 'install -m 0644 /tmp/novrin-watermark.png "${f}"' \
    && has 'BOOT_LOGO=/usr/share/pixmaps/system-logo-white.png' \
    && has 'put "${ART}/logos/novrin-boot-white-256.png" "${BOOT_LOGO}"'; then
    ok "Novrin mark installed to the Plymouth watermarks and system-logo-white.png"
else
    bad "build.sh does not replace every Plymouth/initramfs logo Aurora set"
fi
if grep -qF '"logos/novrin-boot-white-256.png": ("png", (256, 256))' \
    "${IMAGE}/build_files/validate-artwork.py"; then
    ok "boot mark comes from the validated artwork"
else
    bad "boot mark not in the artwork manifest"
fi

# 2. Order: build.sh (logos and every other change), then initramfs.sh in its own step, then
#    the bootc lint. build.sh itself does not run dracut.
build_step=$(line_of '/ctx/build.sh' "${IMAGE}/Containerfile")
initrd_step=$(line_of '    /ctx/initramfs.sh' "${IMAGE}/Containerfile")
lint_step=$(line_of 'RUN bootc container lint' "${IMAGE}/Containerfile")
if [[ -n "${build_step}" && -n "${initrd_step}" && -n "${lint_step}" ]] \
    && (( build_step < initrd_step && initrd_step < lint_step )) \
    && [[ -x "${INITRAMFS}" ]] && ! grep -q 'dracut' <(grep -v '^[[:space:]]*#' "${BUILD}"); then
    ok "initramfs rebuilt in its own step after build.sh, before the lint"
else
    bad "initramfs step missing or out of order (build.sh ${build_step:-none}, initramfs.sh ${initrd_step:-none}, lint ${lint_step:-none})"
fi
before=$(line_of 'lsinitrd "${INITRD}" > /tmp/initrd-before' "${INITRAMFS}")
rebuild=$(line_of 'DRACUT_NO_XATTR=1 dracut --kver "${KVER}" --reproducible --remove "${DRACUT_REMOVE}" --force "${INITRD}"' "${INITRAMFS}")
parity=$(line_of 'initrd_parity /tmp/initrd-before /tmp/initrd-after "${BOOT_LOGOS[@]#/}" || exit 1' "${INITRAMFS}")
if has '[[ ${#KVERS[@]} -eq 1 ]]' "${INITRAMFS}" && [[ -n "${before}" && -n "${rebuild}" && -n "${parity}" ]] \
    && (( before < rebuild && rebuild < parity )) \
    && has "--reproducible --remove '\${DRACUT_REMOVE}'\" ]]" "${INITRAMFS}"; then
    ok "one kernel; rebuild uses the parent's reviewed dracut arguments and is compared with it"
else
    bad "rebuild not checked against the parent's initramfs"
fi

# 3. The checks look inside the rebuilt initramfs: Novrin files present, no Aurora logo left.
checks_text="$(sed -n "${parity:-1},\$p" "${INITRAMFS}")"
if grep -qF 'lsinitrd --unpack "${INITRD}"' <<< "${checks_text}" \
    && grep -qF "is not the image's (Novrin) file" <<< "${checks_text}" \
    && grep -qF 'AURORA_BOOT_SUMS' <<< "${checks_text}" \
    && grep -qF 'assert_plymouth_theme' <<< "$(sed -n '/^# --- Positive checks on the result/,$p' "${BUILD}")"; then
    ok "checks compare the initramfs logos and reject Aurora's"
else
    bad "the checks do not inspect the initramfs logos"
fi

# 4. The parity check itself, run against lsinitrd listings shaped like the parent's.
# shellcheck source=/dev/null
source <(sed -n '/^# >>> initrd parity/,/^# <<< initrd parity/p' "${INITRAMFS}")
FIX="$(mktemp -d)"
trap 'rm -rf "${FIX}"' EXIT
LOGOS=(usr/share/pixmaps/system-logo-white.png usr/share/plymouth/themes/spinner/watermark.png)
entry() { printf '%s   1 root     root     %8s Jan  1  1970 %s\n' "$@"; }
listing() {  # number of filler files
    printf 'Image: initramfs.img: 240M\n%s\n' '========================================================================'
    printf "Arguments: --kver 'k' --reproducible --remove 'x'\n\ndracut modules:\nbash\nsystemd\nostree\nbootc\n"
    printf '%s\n' '========================================================================'
    entry drwxr-xr-x 0 .
    printf 'lrwxrwxrwx   1 root     root            7 Jan  1  1970 bin -> usr/bin\n'
    entry -rwsr-xr-x 48776 usr/bin/mount
    entry -rwsr-xr-x 36424 usr/bin/umount
    entry -rw-r--r-- 601 usr/lib/initrd-release
    entry -rw-r--r-- 19130 usr/share/pixmaps/system-logo-white.png
    entry -rw-r--r-- 4755 usr/share/plymouth/themes/spinner/watermark.png
    for ((i = 0; i < $1; i++)); do entry -rw-r--r-- 100 "usr/lib/f${i}"; done
}
listing 4100 > "${FIX}/parent"
# expect pass|fail, description, sed program applied to the parent listing for "after"
# (optionally a second one for "before")
expect() {
    local want="$1" what="$2" after_sed="$3" before_sed="${4:-}" got
    sed -e "${before_sed}" "${FIX}/parent" > "${FIX}/before"
    sed -e "${after_sed}" "${FIX}/parent" > "${FIX}/after"
    if (initrd_parity "${FIX}/before" "${FIX}/after" "${LOGOS[@]}") > /dev/null 2>&1; then got=pass; else got=fail; fi
    if [[ "${got}" == "${want}" ]]; then ok "parity: ${what} -> ${want}"; else bad "parity: ${what} -> ${got}, expected ${want}"; fi
}
expect pass "identical listings" ''
expect pass "allowed: logo and initrd-release sizes, setuid lost on mount and umount" \
    's/ 19130 / 23000 /; s/ 4755 / 1800 /; s/ 601 / 737 /; /usr\/bin\/u\{0,1\}mount$/s/-rwsr-xr-x/-rwxr-xr-x/'
expect fail "extra file" '$a -rw-r--r--   1 root     root          100 Jan  1  1970 usr/lib/extra'
expect pass "allowed: the image's own sysctl drop-in, which dracut copies in (R7-8)" \
    '$a -rw-r--r--   1 root     root          424 Jan  1  1970 usr/lib/sysctl.d/60-novrin-inotify.conf'
expect pass "allowed: the Server edition's sysctl drop-in, which dracut copies in (R38-10)" \
    '$a -rw-r--r--   1 root     root          449 Jan  1  1970 usr/lib/sysctl.d/60-novrin-server.conf'
expect pass "allowed: Server drops Sunshine's modules-load file with the package (R42-4)" '' \
    '$a -rw-r--r--   1 root     root           67 Jan  1  1970 usr/lib/modules-load.d/60-sunshine.conf'
expect fail "another modules-load file dropped" '' \
    '$a -rw-r--r--   1 root     root           10 Jan  1  1970 usr/lib/modules-load.d/99-other.conf'
expect fail "another sysctl drop-in" '$a -rw-r--r--   1 root     root          100 Jan  1  1970 usr/lib/sysctl.d/99-other.conf'
expect fail "NordVPN's ld.so.conf.d entry is no longer allowed (R37: NordVPN removed)" \
    '$a -rw-r--r--   1 root     root           17 Jan  1  1970 etc/ld.so.conf.d/nordvpn.conf'
expect fail "another ld.so.conf.d entry" '$a -rw-r--r--   1 root     root           17 Jan  1  1970 etc/ld.so.conf.d/other.conf'
expect fail "missing file" '/ usr\/lib\/f7$/d'
expect fail "mode change on a file not allowed to differ" '/ usr\/lib\/f7$/s/-rw-r--r--/-rwxr-xr-x/'
expect fail "setuid lost on a file other than mount and umount" '/ usr\/lib\/f7$/s/-rw-r--r--/-rwxr-xr-x/' \
    '/ usr\/lib\/f7$/s/-rw-r--r--/-rwsr-xr-x/'
expect fail "mount mode changed other than losing setuid" '/usr\/bin\/mount$/s/-rwsr-xr-x/-rwxrwxrwx/'
expect fail "owner change" '/ usr\/lib\/f7$/s/root     root/nobody   root/'
expect fail "size change on a file not allowed to differ" '/ usr\/lib\/f7$/s/ 100 / 101 /'
expect fail "symlink target change" 's/bin -> usr\/bin/bin -> usr\/sbin/'
expect fail "logo mode change" '/system-logo-white.png$/s/-rw-r--r--/-rwxr-xr-x/'
expect fail "logo missing" '/system-logo-white.png$/d'
expect fail "initrd-release missing" '/initrd-release$/d'
expect fail "dracut arguments differ" "s/--remove 'x'/--remove 'y'/"
expect fail "dracut modules differ" '/^systemd$/d'
expect fail "bootc module missing on both sides" '/^bootc$/d' '/^bootc$/d'
expect fail "no dracut arguments on both sides" '/^Arguments: /d' '/^Arguments: /d'
expect fail "4000 or fewer entries on both sides" '/ usr\/lib\/f[0-9]\{3\}$/d' '/ usr\/lib\/f[0-9]\{3\}$/d'
expect fail "unparseable entry on both sides" \
    '$a crw-r--r--   1 root     root       5,   1 Jan  1  1970 dev/console' \
    '$a crw-r--r--   1 root     root       5,   1 Jan  1  1970 dev/console'
: > "${FIX}/empty"
if (initrd_parity "${FIX}/empty" "${FIX}/empty" "${LOGOS[@]}") > /dev/null 2>&1; then
    bad "parity: empty listings -> pass, expected fail"
else
    ok "parity: empty listings -> fail"
fi

if bash -n "${BUILD}" && bash -n "${INITRAMFS}"; then ok "build.sh and initramfs.sh parse"; else bad "syntax"; fi
[[ "${fail}" -eq 0 ]]
