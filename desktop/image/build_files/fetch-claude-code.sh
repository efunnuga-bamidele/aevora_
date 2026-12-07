#!/usr/bin/bash
# Put Claude Code in the image (FIXES P3): Anthropic's native Linux build from its release
# server, the "stable" channel, checked against the SHA-256 in that version's manifest (the
# same check Anthropic's own install.sh makes) before it is installed. Stops the build on any
# mismatch or download failure; nothing unverified is installed.
#   fetch-claude-code.sh DEST_DIR      installs DEST_DIR/claude and DEST_DIR/VERSION
# CLAUDE_CODE_BASE (tests only) replaces the release server's address.
set -euo pipefail
DEST="${1:?usage: fetch-claude-code.sh DEST_DIR}"
BASE="${CLAUDE_CODE_BASE:-https://downloads.claude.ai/claude-code-releases}"
PLATFORM=linux-x64
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT
fetch() { curl -fsSL --retry 3 --retry-delay 5 -o "$2" "$1"; }

fetch "${BASE}/stable" "${TMP}/version"
version="$(tr -d '[:space:]' < "${TMP}/version")"
[[ "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Claude Code: not a version: ${version:0:40}" >&2; exit 1; }
fetch "${BASE}/${version}/manifest.json" "${TMP}/manifest.json"
checksum="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["platforms"][sys.argv[2]]["checksum"])' \
    "${TMP}/manifest.json" "${PLATFORM}")"
[[ "${checksum}" =~ ^[a-f0-9]{64}$ ]] || { echo "Claude Code: no ${PLATFORM} checksum in the manifest" >&2; exit 1; }
fetch "${BASE}/${version}/${PLATFORM}/claude" "${TMP}/claude"
actual="$(sha256sum "${TMP}/claude" | cut -d' ' -f1)"
[[ "${actual}" == "${checksum}" ]] || { echo "Claude Code ${version}: checksum mismatch (${actual})" >&2; exit 1; }
install -D -m 0755 "${TMP}/claude" "${DEST}/claude"
printf '%s\n' "${version}" > "${DEST}/VERSION"
echo "Claude Code ${version} installed in ${DEST}"
