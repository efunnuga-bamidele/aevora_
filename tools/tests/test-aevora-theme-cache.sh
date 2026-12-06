#!/usr/bin/env bash
# Tests for libexec/aevora-theme-cache: caches go once per image build, nothing else is touched.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${HERE}/../../desktop/shell/runtime/libexec/aevora-theme-cache"
UNIT="${HERE}/../../desktop/shell/runtime/systemd/aevora-theme-cache.service"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
run() { env -i PATH="${PATH}" HOME="${WORK}/home" XDG_CACHE_HOME="${WORK}/cache" \
            AEVORA_BUILD_ID_FILE="${WORK}/build-id" bash "${SCRIPT}"; }
caches() {
    mkdir -p "${WORK}/cache/plasmashell" "${WORK}/cache/aevora"
    for f in plasma_theme_aevora_v0.1.kcache plasma-svgelements ksvg-elements-aevora icon-cache.kcache plasmashell/keep.txt other.kcache; do
        : > "${WORK}/cache/${f}"
    done
}
gone() { for f in plasma_theme_aevora_v0.1.kcache plasma-svgelements ksvg-elements-aevora icon-cache.kcache; do [[ ! -e "${WORK}/cache/${f}" ]] || return 1; done; }
kept() { [[ -e "${WORK}/cache/plasmashell/keep.txt" && -e "${WORK}/cache/other.kcache" ]]; }

caches; echo build-1 > "${WORK}/build-id"; run
{ gone && kept && [[ "$(cat "${WORK}/cache/aevora/theme-cache-build-id")" == build-1 ]]; }
result "first login on a build: theme and icon caches go, other caches stay, the build is noted" $?

caches; run
{ ! gone && kept; }
result "next login on the same build: nothing is removed" $?

echo build-2 > "${WORK}/build-id"; run
{ gone && kept && [[ "$(cat "${WORK}/cache/aevora/theme-cache-build-id")" == build-2 ]]; }
result "first login after an update: the caches go again" $?

caches; rm -f "${WORK}/build-id"; run; rc=$?
{ [[ ${rc} -eq 0 ]] && ! gone; }
result "no build id (not an Aevora image): nothing is removed" $?

grep -qx 'Before=plasma-plasmashell.service plasma-kwin_wayland.service' "${UNIT}" \
    && grep -qx 'WantedBy=plasma-workspace.target' "${UNIT}"
result "the unit runs before the desktop starts" $?

echo "aevora-theme-cache: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
