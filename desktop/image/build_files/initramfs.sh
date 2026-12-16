#!/bin/bash
# Novrin initramfs rebuild (FIXES H4): early boot shows the Novrin mark that build.sh put in
# place. Runs as its own Containerfile step after build.sh, so it sees every file dracut copies
# in its final form, and so the 240 MB initramfs is a layer of its own: with the timestamps kept
# and dracut --reproducible, the layer comes out byte-identical when nothing dracut reads has
# changed, and an update does not download it again.
set -ouex pipefail

# >>> initrd parity (sourced by tools/tests/test-boot-logo.sh)
# An lsinitrd listing has one line per archive entry: mode, links, owner, group, size, three
# date fields, the path, and for a symlink "->" and its target. initrd_entries prints each entry
# as "path mode owner group size [-> target]", sorted by path; a line of any other shape is
# printed as "BAD ..." so that initrd_parity rejects it.
initrd_entries() {
    awk '$1 ~ /^[-dlbcps][-rwxsStT]{9}$/ {
        if (NF == 9) print $9, $1, $3, $4, $5
        else if (NF == 11 && $10 == "->") print $9, $1, $3, $4, $5, "->", $11
        else print "BAD", $0
    }' "$1" | LC_ALL=C sort
}
initrd_args() { sed -n 's/^Arguments: //p' "$1"; }
initrd_modules() { sed -n '/^dracut modules:$/,/^=\+$/p' "$1"; }
# The differences the rebuild is allowed to make, and no others (stdin: initrd_entries lines;
# arguments: the logo paths):
#  - the logo paths: Aurora's mark becomes the Novrin mark, so the size changes;
#  - usr/lib/initrd-release: dracut writes it from the image's os-release (Novrin), and it
#    differs even when the parent's own initramfs is rebuilt unchanged (601 bytes, then 737);
#  - usr/bin/mount and usr/bin/umount lose setuid (-rwsr-xr-x becomes -rwxr-xr-x). dracut's
#    copies lose the bit in a rootless build (podman here, and CI's rootless publish build),
#    though the image's own files keep it. Harmless in the initramfs, where everything runs as
#    root; the image's /usr/bin/mount and umount, used after boot, are not touched.
#  - INITRD_MAY_ADD: files of Novrin's own that dracut copies into the initramfs because they
#    live where it looks (sysctl.d, R7-8). The parent has none of them, so they are left out of
#    both listings; everything else is still compared entry by entry.
#    The Shield hardening sysctl file (R15) and the memory one (R18) are the same case as inotify,
#    and so is the Server edition's non-local-bind file (R38-10); Normal never has it.
#  - INITRD_MAY_DROP: parent files the Server edition removes along with their package. Aurora's
#    Sunshine RPM ships modules-load.d/60-sunshine.conf (uhid), which dracut copies in; Server
#    removes Sunshine (R42-4), so the rebuild lacks it. Left out of both listings, like the above.
# Those sizes are blanked and that mode is normalised on both sides; path, mode, owner and group
# of the other allowed entries are still compared.
INITRD_MAY_ADD="usr/lib/sysctl.d/53-brave.conf usr/lib/sysctl.d/60-novrin-inotify.conf usr/lib/sysctl.d/60-novrin-hardening.conf usr/lib/sysctl.d/61-novrin-memory.conf usr/lib/sysctl.d/60-novrin-server.conf"
INITRD_MAY_DROP="usr/lib/modules-load.d/60-sunshine.conf"
initrd_allowed() {
    awk -v allowed="usr/lib/initrd-release $*" -v may_add="${INITRD_MAY_ADD} ${INITRD_MAY_DROP}" '
        BEGIN { n = split(allowed, a, " "); for (i = 1; i <= n; i++) size_may_change[a[i]] = 1
                n = split(may_add, m, " "); for (i = 1; i <= n; i++) added[m[i]] = 1 }
        added[$1] { next }
        size_may_change[$1] { $5 = "*" }
        ($1 == "usr/bin/mount" || $1 == "usr/bin/umount") && $2 == "-rwsr-xr-x" { $2 = "-rwxr-xr-x" }
        { print }'
}
# initrd_parity BEFORE AFTER LOGO...: BEFORE and AFTER are lsinitrd listings of the parent's
# initramfs and the rebuilt one. They must have the same dracut arguments, the same dracut
# modules (ostree and bootc among them) and the same entries, more than 4000 of them, with the
# same mode, owner, group, size and link target, apart from initrd_allowed. The module and
# entry minimums stop an empty or reshaped listing from passing by being equally empty.
initrd_parity() {
    local before="$1" after="$2" side
    shift 2
    for side in "${before}" "${after}"; do
        [[ -n "$(initrd_args "${side}")" ]] || { echo "${side}: no dracut arguments listed" >&2; return 1; }
        if ! grep -qx ostree <<< "$(initrd_modules "${side}")" || ! grep -qx bootc <<< "$(initrd_modules "${side}")"; then
            echo "${side}: dracut modules ostree and bootc not listed" >&2; return 1
        fi
        (( $(initrd_entries "${side}" | wc -l) > 4000 )) \
            || { echo "${side}: 4000 or fewer entries listed" >&2; return 1; }
        if initrd_entries "${side}" | grep '^BAD '; then
            echo "${side}: lines above not understood" >&2; return 1
        fi
    done
    if ! cmp -s <(initrd_args "${before}") <(initrd_args "${after}") \
        || ! cmp -s <(initrd_modules "${before}") <(initrd_modules "${after}") \
        || ! cmp -s <(initrd_entries "${before}" | initrd_allowed "$@") <(initrd_entries "${after}" | initrd_allowed "$@"); then
        echo "rebuilt initramfs differs from the parent's:" >&2
        diff <(initrd_args "${before}"; initrd_modules "${before}"; initrd_entries "${before}" | initrd_allowed "$@") \
            <(initrd_args "${after}"; initrd_modules "${after}"; initrd_entries "${after}" | initrd_allowed "$@") >&2
        return 1
    fi
}
# <<< initrd parity

sha256_of() { sha256sum < "$1" | cut -d' ' -f1; }
mapfile -t KVERS < <(find /usr/lib/modules -mindepth 1 -maxdepth 1 -type d -printf '%f\n')
[[ ${#KVERS[@]} -eq 1 ]] || { echo "expected exactly one kernel in /usr/lib/modules, found: ${KVERS[*]}" >&2; exit 1; }
KVER="${KVERS[0]}"
INITRD="/usr/lib/modules/${KVER}/initramfs.img"
DRACUT_REMOVE="/lib/modules/${KVER}/extra/v4l2loopback/v4l2loopback.ko.xz"
# The logos build.sh replaced: the spinner theme's watermarks and the white system logo.
BOOT_LOGOS=(/usr/share/pixmaps/system-logo-white.png)
while IFS= read -r -d '' f; do
    BOOT_LOGOS+=("${f}")
done < <(find /usr/share/plymouth/themes -name '*watermark*.png' -print0 | sort -z)
[[ " ${BOOT_LOGOS[*]} " == *" /usr/share/plymouth/themes/spinner/watermark.png "* ]] \
    || { echo "Plymouth spinner watermark not found: review H4" >&2; exit 1; }

# The parent's initramfs: its dracut arguments must be the reviewed ones, and its logos (Aurora's)
# are recorded, so the checks can prove none is left.
lsinitrd "${INITRD}" > /tmp/initrd-before
[[ "$(initrd_args /tmp/initrd-before)" == "--kver '${KVER}' --reproducible --remove '${DRACUT_REMOVE}'" ]] || {
    echo "the parent built its initramfs with other arguments: review H4 before rebuilding" >&2
    initrd_args /tmp/initrd-before >&2; exit 1; }
INITRD_VIEW="$(mktemp -d)"
# Unpacked rather than read with "lsinitrd -f": the watermark copies are hard links, and the
# archive stores the data under one name only.
(cd "${INITRD_VIEW}" && lsinitrd --unpack "${INITRD}" 'usr/share/plymouth/*' 'usr/share/pixmaps/*')
AURORA_BOOT_SUMS="$(for f in "${BOOT_LOGOS[@]}"; do sha256_of "${INITRD_VIEW}${f}"; done | sort -u)"
rm -rf "${INITRD_VIEW}"

# Same arguments, same configuration. The layer records the file and every folder above it; the
# file and its folder get the parent's time back, and /usr and /usr/lib, which carry the time
# build.sh ran, get that time too, so no timestamp makes an otherwise identical layer differ.
# (ostree stores no times, so the booted system is unaffected.) The Containerfile step keeps
# /var/tmp, where dracut works, out of the layer.
INITRD_MTIME="$(stat -c %Y "${INITRD}")"
DRACUT_NO_XATTR=1 dracut --kver "${KVER}" --reproducible --remove "${DRACUT_REMOVE}" --force "${INITRD}"
touch -d "@${INITRD_MTIME}" "${INITRD}" "${INITRD%/*}" /usr/lib/modules /usr/lib /usr
lsinitrd "${INITRD}" > /tmp/initrd-after
initrd_parity /tmp/initrd-before /tmp/initrd-after "${BOOT_LOGOS[@]#/}" || exit 1

# The rebuilt initramfs carries the image's logos (build.sh checked they are Novrin's), and no
# file in its Plymouth or pixmaps folders is one of Aurora's logos.
INITRD_VIEW="$(mktemp -d)"
(cd "${INITRD_VIEW}" && lsinitrd --unpack "${INITRD}" 'usr/share/plymouth/*' 'usr/share/pixmaps/*')
for f in "${BOOT_LOGOS[@]}"; do
    [[ -f "${INITRD_VIEW}${f}" && "$(sha256_of "${INITRD_VIEW}${f}")" == "$(sha256_of "${f}")" ]] \
        || { echo "initramfs: ${f} is not the image's (Novrin) file" >&2; exit 1; }
done
while IFS= read -r -d '' f; do
    if grep -qxF "$(sha256_of "${f}")" <<< "${AURORA_BOOT_SUMS}"; then
        echo "initramfs still carries an Aurora logo: ${f#"${INITRD_VIEW}"}" >&2; exit 1
    fi
done < <(find "${INITRD_VIEW}" -type f -print0)
rm -rf "${INITRD_VIEW}"
if initrd_entries /tmp/initrd-after | cut -d' ' -f1 | grep -i 'aurora'; then
    echo "initramfs has files named after Aurora" >&2; exit 1
fi
rm -f /tmp/initrd-before /tmp/initrd-after
echo "Novrin initramfs verified"
