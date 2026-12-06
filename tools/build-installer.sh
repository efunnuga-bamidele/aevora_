#!/usr/bin/env bash
# Build the Aevora installer (an Anaconda ISO) from a local Aevora image.
#
#   sudo bash tools/build-installer.sh [IMAGE] [OUTDIR]
#     IMAGE   container image to install (default localhost/aevora:dev)
#     OUTDIR  where the ISO is written (default /root/aevora-installer)
#
# The person installing chooses the disk on the stick, before the installer's screens: a text
# dialogue (desktop/installer/aevora-disk-guard, run from the kickstart %pre, see
# tools/installer-config.sh) lists the internal disks with none chosen, names any with
# Windows on it, and erases nothing until ERASE (or ERASE WINDOWS) is typed.
# Nothing in this script selects or wipes a disk.
# No user is created by the installer: Aevora's first-start setup (plasma-setup) asks for
# the account, as on the base image.
# Run as root (rootful podman), on Linux or in WSL, with the image already built.
set -euo pipefail

IMAGE="${1:-localhost/aevora:dev}"
OUT="${2:-/root/aevora-installer}"
# bootc-image-builder, pinned by digest (same build as the VM disk).
BIB="quay.io/centos-bootc/bootc-image-builder@sha256:851523884a476a8131415c07084bd73d8d7d9ed084e3d3faf210feda59b64332"

if [[ ${EUID} -ne 0 ]]; then
    echo "build-installer: run as root (bootc-image-builder needs rootful podman)" >&2
    exit 2
fi
if ! podman image exists "${IMAGE}"; then
    echo "build-installer: image ${IMAGE} not found; build it first" >&2
    exit 2
fi

# bootc-image-builder picks the installer's package repositories from the image's os-release
# ID. Aevora identifies as "aurora" (Fedora underneath), which it does not know, so the Fedora
# repositories for the same VERSION_ID are given explicitly. They are used only to assemble the
# installer environment; the installed system is the image itself, unchanged.
os_id="$(podman run --rm --network=none "${IMAGE}" sh -c '. /usr/lib/os-release && echo "$ID"')"
version_id="$(podman run --rm --network=none "${IMAGE}" sh -c '. /usr/lib/os-release && echo "$VERSION_ID"')"
repo_args=()
if [[ "${os_id}" != "fedora" && "${os_id}" != "centos" && "${os_id}" != "rhel" ]]; then
    [[ "${version_id}" =~ ^[0-9]+$ ]] || { echo "build-installer: VERSION_ID '${version_id}' is not a Fedora release" >&2; exit 1; }
    arch="$(uname -m)"
    repo_args=(
        --force-repo "https://dl.fedoraproject.org/pub/fedora/linux/releases/${version_id}/Everything/${arch}/os/"
        --force-repo "https://dl.fedoraproject.org/pub/fedora/linux/updates/${version_id}/Everything/${arch}/"
    )
    echo "build-installer: ${os_id} ${version_id}; using Fedora ${version_id} repositories for the installer"
fi

mkdir -p "${OUT}/output"
bash "$(dirname "$0")/installer-config.sh" > "${OUT}/config.toml"

rm -rf "${OUT}/output/bootiso"
podman run --rm --privileged --network=host \
    --security-opt label=type:unconfined_t \
    -v "${OUT}/config.toml:/config.toml:ro" \
    -v "${OUT}/output:/output" \
    -v /var/lib/containers/storage:/var/lib/containers/storage \
    "${BIB}" --type anaconda-iso --rootfs btrfs "${repo_args[@]}" "${IMAGE}"

iso="${OUT}/output/bootiso/install.iso"
if [[ ! -s "${iso}" ]]; then
    echo "build-installer: no ISO was produced" >&2
    exit 1
fi
(cd "$(dirname "${iso}")" && sha256sum install.iso > install.iso.sha256)
ls -lh "${iso}"
echo "checksum: $(cut -d' ' -f1 "${iso}.sha256")"
