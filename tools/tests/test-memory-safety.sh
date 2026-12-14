#!/usr/bin/env bash
# R28 memory safety net: the PC froze until the power button was held, because memory ran out and
# systemd-oomd waited for 80% pressure over 20 s before closing anything. Checks that:
#  1. the user's apps are closed at 50% pressure, after Fedora's 80% drop-in is read (later wins);
#  2. oomd reacts after 10 s, and closes the biggest app group when zram is nearly full;
#  3. zram compresses with zstd;
#  4. build.sh installs each file where systemd and zram-generator read it, and asserts them.
# Usage: bash tools/tests/test-memory-safety.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="${HERE}/../.."
RT="${REPO}/desktop/shell/runtime/systemd"
BUILD="${REPO}/desktop/image/build_files/build.sh"
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
# Last value of KEY across files given in the order systemd reads them (later files win).
effective() { local key="$1"; shift; cat "$@" 2>/dev/null | sed -n "s/^${key}=//p" | tail -1; }

TMP="$(mktemp -d)"; trap 'rm -rf "${TMP}"' EXIT
# Fedora 45's systemd-oomd-defaults drop-in, as shipped (user/slice.d/10-oomd-per-slice-defaults.conf).
mkdir -p "${TMP}/slice.d"
printf '[Slice]\nManagedOOMMemoryPressure=kill\nManagedOOMMemoryPressureLimit=80%%\n' \
    > "${TMP}/slice.d/10-oomd-per-slice-defaults.conf"
cp "${RT}/novrin-oomd-user-slice.conf" "${TMP}/slice.d/60-novrin-oomd.conf"
mapfile -t order < <(find "${TMP}/slice.d" -name '*.conf' | LC_ALL=C sort)

# --- 1. user apps -------------------------------------------------------------------------------
[[ "$(effective ManagedOOMMemoryPressureLimit "${order[@]}")" == 50% ]]
result "user slices: oomd limit is 50% once Fedora's 80% drop-in and ours are both read" $?
[[ "$(effective ManagedOOMMemoryPressure "${order[@]}")" == kill ]]
result "user slices: oomd may close an app group under pressure" $?

# --- 2. timing and swap -------------------------------------------------------------------------
grep -qxF '[OOM]' "${RT}/novrin-oomd.conf" \
    && [[ "$(effective DefaultMemoryPressureDurationSec "${RT}/novrin-oomd.conf")" == 10s ]]
result "oomd reacts after 10 s of pressure, in an [OOM] section" $?
grep -qxF '[Slice]' "${RT}/novrin-oomd-root-slice.conf" \
    && [[ "$(effective ManagedOOMSwap "${RT}/novrin-oomd-root-slice.conf")" == kill ]]
result "root slice: oomd closes the biggest app group when zram swap is nearly full" $?

# --- 3. zram ------------------------------------------------------------------------------------
grep -qxF '[zram0]' "${RT}/novrin-zram.conf" \
    && grep -qxF 'compression-algorithm = zstd' "${RT}/novrin-zram.conf"
result "zram0 compresses with zstd" $?

# --- 4. build.sh --------------------------------------------------------------------------------
for pair in \
    'novrin-oomd.conf /usr/lib/systemd/oomd.conf.d/60-novrin.conf' \
    'novrin-oomd-user-slice.conf /usr/lib/systemd/user/slice.d/60-novrin-oomd.conf' \
    'novrin-oomd-root-slice.conf "/usr/lib/systemd/system/-.slice.d/60-novrin-oomd.conf"' \
    'novrin-zram.conf /usr/lib/systemd/zram-generator.conf.d/60-novrin.conf'; do
    src="${pair%% *}"; dst="${pair#* }"
    grep -qxF "put \"\${RUNTIME}/systemd/${src}\" ${dst}" "${BUILD}"
    result "build.sh installs ${src} at ${dst}" $?
done
for line in "'DefaultMemoryPressureDurationSec=10s'" "'ManagedOOMMemoryPressureLimit=50%'" \
            "'ManagedOOMSwap=kill'" "'compression-algorithm = zstd'"; do
    grep -qE "^assert_line .* ${line}\$" "${BUILD}"
    result "build.sh asserts ${line} in the image" $?
done
grep -qF '60-novrin-oomd.conf and would override the 50% oomd limit' "${BUILD}"
result "build.sh fails if a later drop-in would override the 50% limit" $?

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 && "${pass}" -gt 0 ]]
