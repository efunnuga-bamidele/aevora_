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
cat "${F}/${LSBLK:-lsblk}"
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

# Choices: leading zeros are fine; a huge number (2^64 + 1 wraps to 1 in shell arithmetic) is not.
guard '001\nERASE\n'
{ [[ "${rc}" -eq 0 ]] && grep -qx 'ignoredisk --only-use=sda' "${OUT}"; }; result "leading zeros choose the disk (001 is disk 1)" $?
guard '18446744073709551617\nERASE\n'
{ [[ ! -e "${OUT}" ]] && grep -q '"18446744073709551617" is not one of the disk numbers' <<< "${out}"; }
result "a number longer than three digits is refused (no wrap-around to disk 1)" $?

# A failed save of the storage kickstart is a cancel, not an install.
AEVORA_GUARD_OUT="${WORK}/no-such-folder/aevora-storage.ks" guard '1\nERASE\n'
{ [[ "${rc}" -eq 3 && -e "${WORK}/rebooted" ]] && ! grep -q 'Aevora will be installed' <<< "${out}"; }
result "a storage kickstart that cannot be written cancels and restarts" $?
mkdir -p "${WORK}/failing-mv"; printf '#!/usr/bin/bash\nexit 1\n' > "${WORK}/failing-mv/mv"; chmod +x "${WORK}/failing-mv/mv"
PATH="${WORK}/failing-mv:${PATH}" guard '1\nERASE\n'
{ [[ "${rc}" -eq 3 && -e "${WORK}/rebooted" && ! -e "${OUT}" ]] && ! ls "${OUT}".tmp.* > /dev/null 2>&1; }
result "a storage kickstart that cannot be moved into place cancels and restarts" $?

# num NAME: the number the list gives disk NAME; line NAME: its line in the list.
num() { sed -nE "s/^ +([0-9]+) +.*\(${1}\)( .*)?$/\1/p" <<< "${out}" | head -n 1; }
line() { grep -E "\(${1}\)( |$)" <<< "${out}"; }

# Windows in other forms. Every disk is 64 GB; partition types and file systems as Windows
# leaves them. sdh and sdi are an Intel RST mirror (NTFS inside /dev/md126); sdj and sdk a
# Linux RAID mirror with ext4; sdl a Linux disk.
cat > "${WORK}/fake/lsblk-windows" <<'EOF'
NAME="/dev/sda" TYPE="disk" SIZE="64000000000" MODEL="BitLocker Disk" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sda1" TYPE="part" SIZE="63000000000" MODEL="" TRAN="" RM="0" PKNAME="/dev/sda" FSTYPE="BitLocker" PARTTYPE="ebd0a0a2-b9e5-4433-87c0-68b6b72699c7" MOUNTPOINT=""
NAME="/dev/sdb" TYPE="disk" SIZE="64000000000" MODEL="MSR Disk" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdb1" TYPE="part" SIZE="16777216" MODEL="" TRAN="" RM="0" PKNAME="/dev/sdb" FSTYPE="" PARTTYPE="e3c9e316-0b5c-4db8-817d-f92df00215ae" MOUNTPOINT=""
NAME="/dev/sdc" TYPE="disk" SIZE="64000000000" MODEL="WinRE Disk" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdc1" TYPE="part" SIZE="700000000" MODEL="" TRAN="" RM="0" PKNAME="/dev/sdc" FSTYPE="" PARTTYPE="de94bba4-06d1-4d40-a16a-bfd50179d6ac" MOUNTPOINT=""
NAME="/dev/sdd" TYPE="disk" SIZE="64000000000" MODEL="Dynamic Meta Disk" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdd1" TYPE="part" SIZE="1048576" MODEL="" TRAN="" RM="0" PKNAME="/dev/sdd" FSTYPE="" PARTTYPE="5808C8AA-7E8F-42E0-85D2-E1E90434CFB3" MOUNTPOINT=""
NAME="/dev/sde" TYPE="disk" SIZE="64000000000" MODEL="Dynamic Data Disk" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sde1" TYPE="part" SIZE="63000000000" MODEL="" TRAN="" RM="0" PKNAME="/dev/sde" FSTYPE="" PARTTYPE="af9b60a0-1431-4f62-bc68-3311714a69ad" MOUNTPOINT=""
NAME="/dev/sdf" TYPE="disk" SIZE="64000000000" MODEL="Dynamic MBR Disk" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdf1" TYPE="part" SIZE="63000000000" MODEL="" TRAN="" RM="0" PKNAME="/dev/sdf" FSTYPE="" PARTTYPE="0x42" MOUNTPOINT=""
NAME="/dev/sdg" TYPE="disk" SIZE="64000000000" MODEL="Spaces Disk" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdg1" TYPE="part" SIZE="63000000000" MODEL="" TRAN="" RM="0" PKNAME="/dev/sdg" FSTYPE="" PARTTYPE="e75caf8f-f680-4cee-afa3-b001e56efc2d" MOUNTPOINT=""
NAME="/dev/sdh" TYPE="disk" SIZE="64000000000" MODEL="RST Disk A" TRAN="sata" RM="0" PKNAME="" FSTYPE="isw_raid_member" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/md126" TYPE="raid1" SIZE="63000000000" MODEL="" TRAN="" RM="0" PKNAME="/dev/sdh" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/md126p1" TYPE="part" SIZE="62000000000" MODEL="" TRAN="" RM="0" PKNAME="/dev/md126" FSTYPE="ntfs" PARTTYPE="ebd0a0a2-b9e5-4433-87c0-68b6b72699c7" MOUNTPOINT=""
NAME="/dev/sdi" TYPE="disk" SIZE="64000000000" MODEL="RST Disk B" TRAN="sata" RM="0" PKNAME="" FSTYPE="isw_raid_member" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/md126" TYPE="raid1" SIZE="63000000000" MODEL="" TRAN="" RM="0" PKNAME="/dev/sdi" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/md126p1" TYPE="part" SIZE="62000000000" MODEL="" TRAN="" RM="0" PKNAME="/dev/md126" FSTYPE="ntfs" PARTTYPE="ebd0a0a2-b9e5-4433-87c0-68b6b72699c7" MOUNTPOINT=""
NAME="/dev/sdj" TYPE="disk" SIZE="64000000000" MODEL="Linux RAID A" TRAN="sata" RM="0" PKNAME="" FSTYPE="linux_raid_member" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/md127" TYPE="raid1" SIZE="63000000000" MODEL="" TRAN="" RM="0" PKNAME="/dev/sdj" FSTYPE="ext4" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdk" TYPE="disk" SIZE="64000000000" MODEL="Linux RAID B" TRAN="sata" RM="0" PKNAME="" FSTYPE="linux_raid_member" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/md127" TYPE="raid1" SIZE="63000000000" MODEL="" TRAN="" RM="0" PKNAME="/dev/sdk" FSTYPE="ext4" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdl" TYPE="disk" SIZE="64000000000" MODEL="Linux Disk" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdl1" TYPE="part" SIZE="63000000000" MODEL="" TRAN="" RM="0" PKNAME="/dev/sdl" FSTYPE="ext4" PARTTYPE="0fc63daf-8483-4772-8e79-3d69d8477de4" MOUNTPOINT=""
EOF
export LSBLK=lsblk-windows
guard ''
for d in "sda:a BitLocker partition" "sdb:a Microsoft reserved partition" "sdc:a Windows recovery partition" \
         "sdd:a dynamic-disk metadata partition" "sde:a dynamic-disk data partition" \
         "sdf:an MBR dynamic-disk partition (0x42)" "sdg:a Storage Spaces partition" \
         "sdh:NTFS inside an Intel RST set (first member)" "sdi:NTFS inside an Intel RST set (second member)"; do
    grep -q -- '- has Windows on it' <<< "$(line "${d%%:*}")"; result "${d#*:} marks the disk as having Windows" $?
done
{ [[ -n "$(line sdl)" ]] && ! grep -q -- ' - ' <<< "$(line sdl)"; }; result "a Linux disk is not marked" $?
! grep -q 'md12[67]' <<< "${out}"; result "RAID devices themselves are not offered" $?
{ grep -q -- '- part of a RAID set$' <<< "$(line sdj)" && grep -q -- '- part of a RAID set$' <<< "$(line sdk)" \
  && ! grep -q Windows <<< "$(line sdj)"; }
result "Linux RAID members are marked as part of a RAID set" $?
for d in sdd sdh; do
    guard "$(num "${d}")\nERASE\n"
    { [[ ! -e "${OUT}" ]] && grep -q 'ERASE alone is not enough' <<< "${out}"; }; result "ERASE is refused for ${d} (Windows found)" $?
done
guard ''; n="$(num sdj)"; guard "${n}\nERASE\n"
{ [[ ! -e "${OUT}" ]] && grep -q '^This disk is part of a RAID set' <<< "${out}" \
  && grep -q 'part of a RAID set: ERASE alone is not enough, it takes ERASE WINDOWS' <<< "${out}"; }
result "ERASE is refused for a RAID member, with a plain note" $?
guard "${n}\nERASE WINDOWS\n"
{ [[ "${rc}" -eq 0 ]] && grep -qx 'ignoredisk --only-use=sdj' "${OUT}"; }; result "ERASE WINDOWS is accepted for a RAID member" $?

# Disks not offered, small disks, and model names that carry control characters.
# sdb holds the installer as a whole disk (no partition table), sdc holds it on a partition;
# both are SATA, not USB. sdd is removable (RM=1) on SATA.
cat > "${WORK}/fake/lsblk-other" <<'EOF'
NAME="/dev/sda" TYPE="disk" SIZE="64000000000" MODEL="Plain Disk" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdb" TYPE="disk" SIZE="64000000000" MODEL="Installer Whole Disk" TRAN="sata" RM="0" PKNAME="" FSTYPE="iso9660" PARTTYPE="" MOUNTPOINT="/run/install/repo"
NAME="/dev/sdc" TYPE="disk" SIZE="64000000000" MODEL="Installer Part Disk" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdc1" TYPE="part" SIZE="63000000000" MODEL="" TRAN="" RM="0" PKNAME="/dev/sdc" FSTYPE="ext4" PARTTYPE="0fc63daf-8483-4772-8e79-3d69d8477de4" MOUNTPOINT="/run/install/isodir"
NAME="/dev/sdd" TYPE="disk" SIZE="64000000000" MODEL="Removable Sata" TRAN="sata" RM="1" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/mmcblk0" TYPE="disk" SIZE="64000000000" MODEL="" TRAN="" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/mmcblk0boot0" TYPE="disk" SIZE="4194304" MODEL="" TRAN="" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/mmcblk0boot1" TYPE="disk" SIZE="4194304" MODEL="" TRAN="" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/mmcblk0rpmb" TYPE="disk" SIZE="4194304" MODEL="" TRAN="" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/loop0" TYPE="loop" SIZE="64000000000" MODEL="" TRAN="" RM="0" PKNAME="" FSTYPE="squashfs" PARTTYPE="" MOUNTPOINT="/run/rootfsbase"
NAME="/dev/loop1" TYPE="disk" SIZE="64000000000" MODEL="" TRAN="" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/zram0" TYPE="disk" SIZE="64000000000" MODEL="" TRAN="" RM="0" PKNAME="" FSTYPE="swap" PARTTYPE="" MOUNTPOINT="[SWAP]"
NAME="/dev/sde" TYPE="disk" SIZE="16013942784" MODEL="Small SSD" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdf" TYPE="disk" SIZE="512000000" MODEL="Tiny Disk" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdg" TYPE="disk" SIZE="64000000000" MODEL="Evil\x0aclearpart --all" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
NAME="/dev/sdh" TYPE="disk" SIZE="64000000000" MODEL="Bad\x1b[2JDisk\x07" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
EOF
export LSBLK=lsblk-other
guard ''
[[ -n "$(num sda)" && -n "$(num mmcblk0)" ]]; s=$?; result "a plain SATA disk and an eMMC disk are offered" "${s}"
! grep -q 'sdb' <<< "${out}"; result "the installer written to a whole (non-USB) disk is not offered" $?
! grep -q 'sdc' <<< "${out}"; result "a non-USB disk holding the installer on a partition is not offered" $?
! grep -q 'sdd' <<< "${out}"; result "a removable (RM=1) SATA disk is not offered" $?
! grep -qE 'boot[01]|rpmb' <<< "${out}"; result "eMMC boot and RPMB areas are not offered" $?
! grep -qE 'loop|zram' <<< "${out}"; result "loop devices and zram are not offered" $?
grep -q 'Small SSD, 16 GB (sde)   - too small$' <<< "$(line sde)"; result "a 16 GB disk is listed as too small" $?
grep -q 'Tiny Disk, 512 MB (sdf)   - too small$' <<< "$(line sdf)"; result "a disk under 1 GB is sized in MB" $?
guard "$(num sde)\nERASE\n"
{ [[ ! -e "${OUT}" ]] && grep -q "^Disk $(num sde) is too small: Aevora needs at least 32 GB. Nothing was changed.$" <<< "${out}" \
  && ! grep -q '^You chose' <<< "${out}"; }
result "a too-small disk's number is refused, with the reason" $?
grep -q '^ *[0-9]* *Evilclearpart --all, 64 GB (sdg)$' <<< "$(line sdg)"; result "a model name's newline is not printed" $?
! grep -q $'\e\|\a' <<< "${out}"; result "a model name's escape and bell characters are not printed" $?
guard "$(num sdg)\nERASE\n"
printf '%s\n' '# Written by aevora-disk-guard: the person chose sdg and typed ERASE.' 'ignoredisk --only-use=sdg' \
    'zerombr' 'clearpart --all --initlabel --disklabel=gpt --drives=sdg' 'autopart --nohome --type=btrfs' > "${WORK}/expected.ks"
cmp -s "${WORK}/expected.ks" "${OUT}"; result "a model name cannot add lines to the storage kickstart" $?

cat > "${WORK}/fake/lsblk-small" <<'EOF'
NAME="/dev/sda" TYPE="disk" SIZE="16013942784" MODEL="Small SSD" TRAN="sata" RM="0" PKNAME="" FSTYPE="" PARTTYPE="" MOUNTPOINT=""
EOF
export LSBLK=lsblk-small
guard ''
{ [[ "${rc}" -eq 3 && -e "${WORK}/rebooted" && ! -e "${OUT}" ]] && grep -q '^No disk is big enough for Aevora: it needs at least 32 GB.$' <<< "${out}"; }
result "with no disk big enough, it says so and restarts" $?
export LSBLK=lsblk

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
