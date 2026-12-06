#!/usr/bin/env bash
# VM check for aevora-disk-guard against real (virtual) disks. Files only: every disk is an
# image file in WORKDIR, inside a rootless container, attached to a QEMU guest. Nothing on
# the host's own disks is read or written.
#
#   bash tools/vm-test-installer-guard.sh WORKDIR CLOUD_QCOW2
#     WORKDIR      scratch folder (gitignored) for the disk images and the transcript
#     CLOUD_QCOW2  a Fedora Cloud Base Generic qcow2 (used read-only, through an overlay)
#
# Guest disks: the cloud image (virtio), a "Windows" SATA disk (GPT: an EFI partition holding
# EFI/Microsoft/Boot/bootmgfw.efi, a Microsoft reserved partition, an NTFS partition), a blank
# SATA disk and a USB stick. The guard runs on the serial console; expect types the answers:
# ERASE (refused for the Windows disk), then ERASE WINDOWS, then prints the kickstart.
# Transcript: WORKDIR/transcript.log. Needs /dev/kvm and podman.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"

if [[ "${1:-}" != --inner ]]; then
    WORK="$(cd "$1" && pwd)"; CLOUD="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
    cp "${HERE}/../desktop/installer/aevora-disk-guard" "${WORK}/aevora-disk-guard"
    cp "$0" "${WORK}/vm-test.sh"
    podman build -q -t localhost/aevora-guard-vm - > /dev/null <<'EOF'
FROM registry.fedoraproject.org/fedora:45
RUN dnf -y install --setopt=install_weak_deps=False qemu-system-x86-core qemu-img gdisk \
        dosfstools mtools ntfsprogs xorriso expect edk2-ovmf && dnf clean all
EOF
    podman run --rm --privileged --device /dev/kvm --security-opt label=disable \
        -v "${WORK}:/work" -v "${CLOUD}:/cloud.qcow2:ro" localhost/aevora-guard-vm \
        bash /work/vm-test.sh --inner
    exit $?
fi

cd /work
rm -f win.raw blank.raw usb.raw overlay.qcow2 seed.iso esp.img ntfs.img
# The "Windows" disk: 1 MiB-aligned partitions, filesystems made in files and copied in
# (the rest of the 40 GB stays unwritten).
truncate -s 40G win.raw    # sparse; the guard offers only disks of 32 GB or more
sgdisk -n1:2048:+100M -t1:ef00 -c1:"EFI system partition" -n2:0:+16M -t2:0c01 \
    -n3:0:+800M -t3:0700 -c3:"Basic data partition" win.raw > /dev/null
start() { sgdisk -i "$1" win.raw | sed -n 's/^First sector: \([0-9]*\).*/\1/p'; }
sectors() { sgdisk -i "$1" win.raw | sed -n 's/^Partition size: \([0-9]*\) sectors.*/\1/p'; }
mkfs.vfat -C -F 32 -n SYSTEM esp.img $(( $(sectors 1) / 2 )) > /dev/null
printf 'MZ fake bootmgfw' > bootmgfw.efi
mmd -i esp.img ::EFI ::EFI/Microsoft ::EFI/Microsoft/Boot
mcopy -i esp.img bootmgfw.efi ::EFI/Microsoft/Boot/bootmgfw.efi
dd if=esp.img of=win.raw bs=512 seek="$(start 1)" conv=notrunc status=none
truncate -s $(( $(sectors 3) * 512 )) ntfs.img
mkntfs -q -F -Q -L Windows ntfs.img
dd if=ntfs.img of=win.raw bs=512 seek="$(start 3)" conv=notrunc status=none
truncate -s 40G blank.raw
truncate -s 64M usb.raw
qemu-img create -q -f qcow2 -F qcow2 -b /cloud.qcow2 overlay.qcow2 8G
cp /usr/share/edk2/ovmf/OVMF_VARS.fd vars.fd

# cloud-init: a root password for the serial console and the guard at /root.
mkdir -p seed
cat > seed/meta-data <<EOF
instance-id: aevora-guard-vm
local-hostname: guardvm
EOF
cat > seed/user-data <<EOF
#cloud-config
disable_root: false
ssh_pwauth: false
chpasswd:
  expire: false
  users:
    - {name: root, password: aevora-vm, type: text}
write_files:
  - path: /root/aevora-disk-guard
    permissions: '0755'
    encoding: b64
    content: $(base64 -w0 aevora-disk-guard)
EOF
xorriso -as mkisofs -quiet -o seed.iso -V cidata -J -r seed/user-data seed/meta-data

cat > drive.exp <<'EOF'
set timeout 600
log_file -noappend /work/transcript.log
spawn qemu-system-x86_64 -enable-kvm -machine q35 -m 2048 -smp 2 -nographic -nic none \
    -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/ovmf/OVMF_CODE.fd \
    -drive if=pflash,format=raw,file=/work/vars.fd \
    -drive file=/work/overlay.qcow2,if=virtio \
    -drive file=/work/seed.iso,if=virtio,media=cdrom,readonly=on \
    -device ahci,id=ahci \
    -drive if=none,id=win,file=/work/win.raw,format=raw \
    {-device} {ide-hd,drive=win,bus=ahci.0,model=Samsung SSD 870 EVO} \
    -drive if=none,id=blank,file=/work/blank.raw,format=raw \
    {-device} {ide-hd,drive=blank,bus=ahci.1,model=Blank Test Disk} \
    -device qemu-xhci -drive if=none,id=usb,file=/work/usb.raw,format=raw \
    -device usb-storage,drive=usb
expect "finished at"; send "\r"; expect "login:"
send "root\r"; expect "Password:"; send "aevora-vm\r"
expect "# "
send "export PS1='VM# '; lsblk -o NAME,TRAN,SIZE,MODEL,FSTYPE,PARTTYPENAME\r"
expect "VM# "
send "AEVORA_GUARD_REBOOT=true AEVORA_GUARD_PAUSE=0 bash /root/aevora-disk-guard\r"
expect -re {\n +([0-9]+) +Samsung SSD 870 EVO[^\n]*has Windows on it}
set win $expect_out(1,string)
expect "> "; send "$win\r"
expect "type ERASE WINDOWS"; expect "> "; send "ERASE\r"
expect "ERASE alone is not enough"
expect "> "; send "$win\r"
expect "> "; send "ERASE WINDOWS\r"
expect "Aevora will be installed on"
expect "VM# "; send "echo guard-rc=\$?; cat /tmp/aevora-storage.ks; findmnt -rn -o TARGET | grep -c aevora-esp\r"
expect "VM# "; send "poweroff\r"
expect eof
EOF
expect drive.exp > /dev/null
rm -f win.raw blank.raw usb.raw overlay.qcow2 vars.fd seed.iso esp.img ntfs.img bootmgfw.efi drive.exp
rm -rf seed
echo "transcript: transcript.log"
