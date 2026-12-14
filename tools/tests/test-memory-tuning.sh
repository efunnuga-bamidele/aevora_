#!/usr/bin/env bash
# R29 memory tuning: the desktop stays responsive under memory pressure on a 15 GB laptop. Checks:
#  1. MGLRU keeps the last second's working set (min_ttl_ms 1000, written at boot by tmpfiles);
#  2. no per-app MemoryHigh ceilings: under R28's oomd their reclaim stall would get the app killed;
#  3. uresourced reserves 1G for the desktop's session.slice and every ancestor (MemoryLow);
#  4. Chrome's Memory Saver is on by managed policy;
#  5. build.sh installs and asserts each of them.
# Usage: bash tools/tests/test-memory-tuning.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="${HERE}/../.."
RT="${REPO}/desktop/shell/runtime"
SD="${RT}/systemd"
BUILD="${REPO}/desktop/image/build_files/build.sh"
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
effective() { local key="$1"; shift; cat "$@" 2>/dev/null | sed -n "s/^${key}=//p" | tail -1; }

# --- 1. MGLRU -----------------------------------------------------------------------------------
grep -qxF 'w /sys/kernel/mm/lru_gen/min_ttl_ms - - - - 1000' "${SD}/novrin-mglru.tmpfiles.conf"
result "MGLRU: tmpfiles writes 1000 to /sys/kernel/mm/lru_gen/min_ttl_ms at boot" $?

# --- 2. no app ceilings ------------------------------------------------------------------------
! ls "${SD}"/novrin-memory-*.conf >/dev/null 2>&1 && ! grep -qE '^put .*60-novrin-memory\.conf' "${BUILD}"
result "no per-app MemoryHigh ceilings (R28's oomd would kill the throttled app)" $?
grep -qF 'an app memory ceiling is installed' "${BUILD}"
result "build.sh fails if an app memory ceiling is installed" $?

# --- 3. desktop reserve -------------------------------------------------------------------------
TMP="$(mktemp -d)"; trap 'rm -rf "${TMP}"' EXIT
# Fedora 45's /etc/uresourced.conf settings (comments left out), merged as build.sh does.
printf '[Global]\nMaxMemoryMin=10%%\n\n[ActiveUser]\nMemoryMin=250M\nIOWeight=500\nCPUWeight=500\n\n[SessionSlice]\n\n[AppBoost]\nActiveCPUWeight=300\n' \
    > "${TMP}/uresourced.conf"
python3 -I "${REPO}/desktop/image/build_files/merge-ini.py" "${TMP}/uresourced.conf" "${SD}/novrin-uresourced.conf" 2>/dev/null
python3 -I - "${TMP}/uresourced.conf" <<'PY'
import configparser, sys
c = configparser.ConfigParser(interpolation=None, strict=False, delimiters=("=",))
c.optionxform = str
c.read(sys.argv[1], encoding="utf-8")
g = lambda s, k: c.get(s, k, fallback="")
sys.exit(0 if (g("Global", "MaxMemoryLow"), g("ActiveUser", "MemoryLow"), g("SessionSlice", "MemoryLow")) == ("1G",) * 3
         and (g("ActiveUser", "MemoryMin"), g("Global", "MaxMemoryMin"), g("AppBoost", "ActiveCPUWeight")) == ("250M", "10%", "300") else 1)
PY
result "uresourced: 1G MemoryLow for the active user's chain and session.slice, Fedora's other values kept" $?
grep -qxF "python3 /ctx/merge-ini.py /etc/uresourced.conf \"\${RUNTIME}/systemd/novrin-uresourced.conf\"" "${BUILD}"
result "build.sh merges novrin-uresourced.conf into /etc/uresourced.conf" $?
! grep -q 'session\.slice\.d' "${BUILD}"
result "no session.slice drop-in of ours (uresourced's 99-uresourced.conf would override it)" $?

# --- 4. Chrome Memory Saver ---------------------------------------------------------------------
POLICY="${RT}/browser/chrome/policies/managed/novrin-memory.json"
python3 -I -c 'import json, sys; sys.exit(0 if json.load(open(sys.argv[1], encoding="utf-8")) == {"HighEfficiencyModeEnabled": True} else 1)' \
    "${POLICY}" 2>/dev/null
result "Chrome policy: valid JSON turning Memory Saver on (HighEfficiencyModeEnabled)" $?
grep -qxF "put \"\${RUNTIME}/browser/chrome/policies/managed/novrin-memory.json\" \"\${CHROME_POLICIES}/managed/novrin-memory.json\"" "${BUILD}"
result "build.sh installs it in Chrome's managed policies" $?
grep -qF '"managed/novrin-memory.json"}' "${BUILD}" && grep -qF 'p["managed/novrin-memory.json"] != {"HighEfficiencyModeEnabled": True}' "${BUILD}"
result "build.sh's Chrome policy check expects and verifies it" $?

# --- 5. build.sh ------------------------------------------------------------------------------
grep -qxF "put \"\${RUNTIME}/systemd/novrin-mglru.tmpfiles.conf\" /usr/lib/tmpfiles.d/novrin-mglru.conf" "${BUILD}"
result "build.sh installs the MGLRU tmpfiles line" $?
for line in "'w /sys/kernel/mm/lru_gen/min_ttl_ms - - - - 1000'" "'MaxMemoryLow=1G'" "'MemoryLow=1G'"; do
    grep -qE "^assert_line .* ${line}\$" "${BUILD}"
    result "build.sh asserts ${line} in the image" $?
done
grep -qF 'systemctl is-enabled uresourced.service' "${BUILD}"
result "build.sh fails on a disabled uresourced" $?

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 && "${pass}" -gt 0 ]]
