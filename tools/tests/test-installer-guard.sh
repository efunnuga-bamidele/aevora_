#!/usr/bin/env bash
# Acceptance cases for aevora-disk-guard (installer disk choice, FIXES I1-I3), with stand-ins
# for lsblk, blkid, mount, umount and chvt: no real disk is read or touched.
# Usage: bash tools/tests/test-installer-guard.sh [path-to-aevora-disk-guard]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${1:-${HERE}/../../desktop/installer/aevora-disk-guard}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
mkdir -p "${WORK}/bin" "${WORK}/fake" "${WORK}/tmp"
LOG="${WORK}/calls.log"
fake() {  # fake NAME < body: a stand-in that logs its arguments, then runs the body
    { echo '#!/usr/bin/bash'; echo "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
fake lsblk <<'BODY'
cat "${F}/lsblk"
BODY
# blkid -p -o value -s TYPE DEVICE: the type from fake/blkid-NAME, if there is one.
fake blkid <<'BODY'
dev="${*: -1}"; cat "${F}/blkid-${dev##*/}" 2>/dev/null
BODY
# mount ... DEVICE DIR: an EFI partition listed in fake/windows-esps shows a Microsoft folder.
fake mount <<'BODY'
dev="${*: -2:1}"; dir="${*: -1}"
grep -qx "${dev}" "${F}/windows-esps" 2>/dev/null && mkdir -p "${dir}/EFI/Microsoft/Boot"
exit 0
BODY
fake umount <<'BODY'
case "$1" in "${WORK}"/*) rm -rf -- "$1/EFI" ;; esac
BODY
fake chvt <<'BODY'
BODY

# The computer: a blank 1 TB disk, a disk with an NTFS partition, the USB stick the installer
# runs from, an NVMe disk whose EFI partition holds Microsoft/Boot (its type found by blkid,
# as when udev has not probed it), and zram swap.
cat > "${WORK}/fake/lsblk" <<'EOF'
NAME="/dev/sda" TYPE="disk" SIZE="1000204886016" MODEL="WDC WD10EZEX-08W" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdb" TYPE="disk" SIZE="250059350016" MODEL="Crucial MX500   " TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdb1" TYPE="part" SIZE="250058301440" MODEL="" TRAN="" RM="0" PKNAME="/dev/sdb" FSTYPE="ntfs" PARTTYPE="ebd0a0a2-b9e5-4433-87c0-68b6b72699c7" MOUNTPOINT=""
NAME="/dev/sdc" TYPE="disk" SIZE="31004295168" MODEL="SanDisk Ultra" TRAN="usb" RM="1" PKNAME="" FSTYPE="iso9660" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdc1" TYPE="part" SIZE="3221225472" MODEL="" TRAN="" RM="1" PKNAME="/dev/sdc" FSTYPE="iso9660" PARTTYPE="0x0" MOUNTPOINT="/run/install/repo"
NAME="/dev/nvme0n1" TYPE="disk" SIZE="512110190592" MODEL="Samsung SSD 970 EVO Plus 500GB" TRAN="nvme" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/nvme0n1p1" TYPE="part" SIZE="104857600" MODEL="" TRAN="nvme" RM="0" PKNAME="/dev/nvme0n1" FSTYPE="" PARTTYPE="c12a7328-f81f-11d2-ba4b-00a0c93ec93b" MOUNTPOINT=""
NAME="/dev/nvme0n1p2" TYPE="part" SIZE="511000000000" MODEL="" TRAN="nvme" RM="0" PKNAME="/dev/nvme0n1" FSTYPE="ext4" PARTTYPE="0fc63daf-8483-4772-8e79-3d69d8477de4" MOUNTPOINT=""
NAME="/dev/zram0" TYPE="disk" SIZE="8589934592" MODEL="" TRAN="" RM="0" PKNAME="" FSTYPE="swap" PARTTYPE="" MOUNTPOINT="[SWAP]"
EOF
echo vfat > "${WORK}/fake/blkid-nvme0n1p1"
echo /dev/nvme0n1p1 > "${WORK}/fake/windows-esps"

OUT="${WORK}/aevora-storage.ks"
export PATH="${WORK}/bin:${PATH}" CALLS="${LOG}" F="${WORK}/fake" WORK TMPDIR="${WORK}/tmp" \
    AEVORA_GUARD_OUT="${OUT}" AEVORA_GUARD_REBOOT="touch ${WORK}/rebooted" AEVORA_GUARD_PAUSE=0
rc=0
guard() {  # guard INPUT: run the dialogue with these typed lines; output in $out, status in $rc
    rm -f "${WORK}/rebooted"; : > "${LOG}"
    out="$(printf '%b' "$1" | bash "${SCRIPT}" 2>&1)"; rc=$?
}
listed() { grep -E "^ +$1 +$2" <<< "${out}"; }

# I1: the list, nothing chosen in advance.
guard ''
{ listed 1 'WDC WD10EZEX-08W, 1.0 TB \(sda\)$' && listed 2 'Crucial MX500, 250 GB \(sdb\)' \
  && listed 3 'Samsung SSD 970 EVO Plus 500GB, 512 GB \(nvme0n1\)'; } > /dev/null
result "lists the three internal disks by number, model and size" $?
! grep -qE 'SanDisk|sdc|zram' <<< "${out}"; result "the USB stick and zram are not offered" $?
listed 2 '.*- has Windows on it$' > /dev/null; result "an NTFS partition marks the disk as having Windows" $?
listed 3 '.*- has Windows on it$' > /dev/null; result "a Microsoft/Boot folder on the EFI partition marks the disk as having Windows" $?
! listed 1 '.*Windows' > /dev/null; result "the blank disk is not marked" $?
grep -q '^mount -t vfat -o ro,noexec,nosuid,nodev /dev/nvme0n1p1 ' "${LOG}"; result "the EFI partition is only mounted read-only" $?
! grep -q '^mount.*sdb' "${LOG}"; result "no other partition is mounted" $?
{ [[ ! -e "${OUT}" && "${rc}" -ne 0 && -e "${WORK}/rebooted" ]]; }
s=$?; result "no answer: no disk chosen, no storage kickstart, restart" "${s}"

guard '\n'
{ grep -q '"" is not one of the disk numbers' <<< "${out}" && [[ ! -e "${OUT}" ]]; }
result "pressing Enter chooses nothing (no default disk)" $?
guard '4\n0\nsda\n'
{ [[ $(grep -c 'is not one of the disk numbers' <<< "${out}") -eq 3 ]] && [[ ! -e "${OUT}" ]]; }
s=$?; result "a number outside the list, 0 or a device name is refused" "${s}"

# I3: plain summary; I2: typed confirmation.
guard '1\nyes\n'
{ grep -q '^You chose disk 1: WDC WD10EZEX-08W, 1.0 TB (sda).$' <<< "${out}" \
  && grep -q '^This disk will be completely erased: every file on it.$' <<< "${out}" \
  && grep -q '^To go ahead, type ERASE and press Enter' <<< "${out}"; }
result "summary names the disk, its size and what will be erased" $?
{ [[ ! -e "${OUT}" ]] && grep -q 'Nothing was changed. Back to the list.' <<< "${out}"; }
result "a wrong word is refused and goes back to the list" $?
guard '1\nerase\n'
[[ ! -e "${OUT}" ]]; s=$?; result "lower-case erase is refused" "${s}"

guard '3\nERASE\n'
{ grep -q '^This disk will be completely erased: Windows and every file on it.$' <<< "${out}" \
  && grep -q '^To go ahead, type ERASE WINDOWS and press Enter' <<< "${out}"; }
result "a Windows disk's summary says Windows will be erased and asks for ERASE WINDOWS" $?
{ [[ ! -e "${OUT}" ]] && grep -q 'ERASE alone is not enough' <<< "${out}"; }
result "ERASE is refused for a disk with Windows on it" $?
guard '2\nERASE\n'
[[ ! -e "${OUT}" ]]; s=$?; result "ERASE is refused for the NTFS disk too" "${s}"

guard '3\nERASE\n3\nERASE WINDOWS\n'
[[ "${rc}" -eq 0 && -s "${OUT}" && ! -e "${WORK}/rebooted" ]]; s=$?; result "ERASE WINDOWS is accepted (after a refusal)" "${s}"
ks="$(grep -v '^#' "${OUT}")"
{ grep -qx 'ignoredisk --only-use=nvme0n1' <<< "${ks}" \
  && grep -qx 'clearpart --all --initlabel --disklabel=gpt --drives=nvme0n1' <<< "${ks}" \
  && grep -qx 'autopart --nohome --type=btrfs' <<< "${ks}" \
  && ! grep -qE 'sda|sdb|sdc' <<< "${ks}"; }
result "the kickstart names only the chosen disk" $?

guard '1\nERASE\n'
{ [[ "${rc}" -eq 0 ]] && grep -qx 'ignoredisk --only-use=sda' "${OUT}" && grep -q -- '--drives=sda$' "${OUT}"; }
result "ERASE is accepted for a disk without Windows" $?

# Cancel: no storage kickstart (a stale one is removed), and the computer restarts.
echo stale > "${OUT}"
guard 'c\n'
[[ ! -e "${OUT}" && -e "${WORK}/rebooted" && "${rc}" -eq 3 ]]; s=$?; result "cancel writes no storage kickstart and restarts" "${s}"
echo stale > "${OUT}"
guard '2\nERASE\nC\n'
[[ ! -e "${OUT}" && -e "${WORK}/rebooted" ]]; s=$?; result "cancel after a refusal writes nothing" "${s}"

# The installer's bootc-image-builder config carries the guard, unchanged, in the kickstart.
CONFIG="${HERE}/../installer-config.sh"
bash "${CONFIG}" > "${WORK}/config.toml"; result "installer-config.sh prints a config" $?
python3 - "${WORK}/config.toml" "${WORK}/contents.ks" <<'PY'
import sys, tomllib
c = tomllib.load(open(sys.argv[1], "rb"))
m = c["customizations"]["installer"]["modules"]
assert m["disable"] == ["org.fedoraproject.Anaconda.Modules.Users"], m
open(sys.argv[2], "w").write(c["customizations"]["installer"]["kickstart"]["contents"])
PY
result "the config is TOML with the installer modules and kickstart contents" $?
# The kickstart outside the inlined guard.
ks="$(sed "/^cat > \/tmp\/aevora-disk-guard <<'AEVORA_GUARD_END'$/,/^AEVORA_GUARD_END$/d" "${WORK}/contents.ks" 2>/dev/null)"
{ grep -qx '%pre --interpreter=/usr/bin/bash --erroronfail' <<< "${ks}" \
  && grep -qx 'bash /tmp/aevora-disk-guard --console' <<< "${ks}" && [[ $(wc -l <<< "${ks}") -eq 4 ]] \
  && grep -qx '%include /tmp/aevora-storage.ks' <<< "${ks}" \
  && ! grep -qE '^(clearpart|autopart|part|ignoredisk|ostreecontainer)' <<< "${ks}"; }
result "the kickstart runs the guard in %pre and includes only its storage choice" $?
sed -n "/^cat > \/tmp\/aevora-disk-guard <<'AEVORA_GUARD_END'$/,/^AEVORA_GUARD_END$/p" "${WORK}/contents.ks" \
    | sed '1d;$d' > "${WORK}/inlined-guard"
cmp -s "${WORK}/inlined-guard" "${SCRIPT}"; result "the guard inlined in %pre is the script, byte for byte" $?

echo "aevora-disk-guard: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
