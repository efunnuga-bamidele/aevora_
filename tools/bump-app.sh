#!/usr/bin/env bash
# Move one app's pin in desktop/image/build_files/apps.lock.
#
# Usage: tools/bump-app.sh NAME VERSION     (for example: novrin-vpn 1.0.1)
#
# Downloads the app's release RPM, rewrites only that app's line with the new
# version, url and SHA-256, and refreshes build_files/apps/NAME.files-expected
# from the app repository's tag. Nothing is written until both downloads work.
#
# Test stand-ins, honoured only when EUID != 0:
#   NOVRIN_BUMP_LOCK       path of the lock file
#   NOVRIN_BUMP_FILES_DIR  folder holding the files-expected copies
#   NOVRIN_BUMP_FETCH      command run as `"$NOVRIN_BUMP_FETCH" URL OUTFILE` instead of curl
set -euo pipefail

usage() {
    echo "usage: $0 NAME VERSION" >&2
    exit 2
}

[[ $# -eq 2 ]] || usage
name="$1"
version="$2"

# The name goes into file names, URLs and awk: only a plain app name is accepted, before any use.
if [[ ! "${name}" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
    echo "bump-app: NAME must be lower-case letters, digits and hyphens, got '${name}'" >&2
    exit 2
fi

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
lock="${here}/../desktop/image/build_files/apps.lock"
files_dir="${here}/../desktop/image/build_files/apps"
fetch=""
if [[ "${EUID}" -ne 0 ]]; then
    lock="${NOVRIN_BUMP_LOCK:-${lock}}"
    files_dir="${NOVRIN_BUMP_FILES_DIR:-${files_dir}}"
    fetch="${NOVRIN_BUMP_FETCH:-}"
fi

if [[ ! "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "bump-app: version must look like 1.2.3, got '${version}'" >&2
    exit 2
fi

[[ -f "${lock}" ]] || { echo "bump-app: no lock file at ${lock}" >&2; exit 1; }

old_line="$(NAME="${name}" awk '$1 == ENVIRON["NAME"] && $1 !~ /^#/ { print; exit }' "${lock}")"
if [[ -z "${old_line}" ]]; then
    echo "bump-app: '${name}' is not in ${lock}; only an existing app can be moved" >&2
    exit 2
fi
read -r _ old_version _ old_sha <<< "${old_line}"

download() { # download URL OUTFILE
    if [[ -n "${fetch}" ]]; then
        "${fetch}" "$1" "$2"
    else
        curl -fsSL --retry 3 -o "$2" "$1"
    fi
}

tmp="$(mktemp -d)"
newlock=""
newfiles=""
trap 'rm -rf "${tmp}" "${newlock}" "${newfiles}"' EXIT

url="https://github.com/efunnuga-bamidele/${name}/releases/download/v${version}/${name}-${version}-1.noarch.rpm"
files_url="https://raw.githubusercontent.com/efunnuga-bamidele/${name}/v${version}/packaging/files-expected.txt"

download "${url}" "${tmp}/app.rpm"
download "${files_url}" "${tmp}/files-expected"
sha="$(sha256sum "${tmp}/app.rpm" | cut -d' ' -f1)"
files_copy="${files_dir}/${name}.files-expected"

# Both new files are made complete beside the old ones first; only then are the two put in place.
# Everything that can fail (the copy, the awk, the chmod) happens before the first mv, so neither
# file changes unless both are ready. The two mv are renames inside one folder each and are
# not expected to fail; if the second did, the lock (the pin the build trusts) would still be
# the one left to re-run: bump-app again rewrites both. So the copy goes first and the lock last.
newlock="$(mktemp "${lock}.XXXXXX")"
newfiles="$(mktemp "${files_copy}.XXXXXX")"
NAME="${name}" awk -v v="${version}" -v u="${url}" -v s="${sha}" \
    '$1 == ENVIRON["NAME"] && $1 !~ /^#/ { print $1 " " v " " u " " s; next } { print }' "${lock}" > "${newlock}"
cp "${tmp}/files-expected" "${newfiles}"
chmod --reference="${lock}" "${newlock}"
if [[ -e "${files_copy}" ]]; then
    chmod --reference="${files_copy}" "${newfiles}"
else
    chmod 0644 "${newfiles}"
fi
mv "${newfiles}" "${files_copy}"
mv "${newlock}" "${lock}"

echo "bump-app: ${name} ${old_version} -> ${version}"
echo "  url:    ${url}"
echo "  sha256: ${old_sha} -> ${sha}"
echo "  refreshed ${files_dir}/${name}.files-expected"
