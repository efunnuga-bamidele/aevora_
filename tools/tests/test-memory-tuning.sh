#!/usr/bin/env bash
# R29 memory tuning: the desktop stays responsive under memory pressure on a 15 GB laptop. Checks:
#  1. MGLRU keeps the last second's working set (min_ttl_ms 1000, written at boot by tmpfiles);
#  2. Chrome (5G), the Claude app (4G) and podman containers (4G) get soft ceilings (MemoryHigh,
#     never MemoryMax) in drop-in folders whose names systemd reads for the observed unit names;
#  3. uresourced reserves 1G for the desktop's session.slice and every ancestor (MemoryLow);
#  4. Chrome's Memory Saver is on by managed policy;
#  5. baloo skips build and cache folders without losing its own default filters;
#  6. build.sh installs and asserts each of them.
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

# Drop-in folders systemd reads for a unit name (systemd.unit(5)): the unit's own, for an instance
# also its template's, and for each name every prefix cut after a dash ("foo-bar-.scope.d").
dropin_dirs() {
    local unit="$1" type="${1##*.}" names=("$1") n base
    [[ "${unit}" == *@*.* ]] && names+=("${unit%%@*}@.${type}")
    for n in "${names[@]}"; do
        echo "${n}.d"
        base="${n%."${type}"}"
        while [[ "${base}" == *-* ]]; do
            base="${base%-*}"
            echo "${base}-.${type}.d"
            [[ "${base}" == *-* ]] || break
        done
    done
}
# The build.sh `put` destination folder (under /usr/lib/systemd/user/) of a runtime source file.
put_dir() {
    grep -F "put \"\${RUNTIME}/systemd/$1\" " "${BUILD}" | sed -e "s#^put \"\${RUNTIME}/systemd/$1\" ##" -e "s#^'##" -e "s#'\$##" \
        | sed -n 's#^/usr/lib/systemd/user/\([^/]*\)/60-novrin-memory\.conf$#\1#p'
}

# --- 1. MGLRU -----------------------------------------------------------------------------------
grep -qxF 'w /sys/kernel/mm/lru_gen/min_ttl_ms - - - - 1000' "${SD}/novrin-mglru.tmpfiles.conf"
result "MGLRU: tmpfiles writes 1000 to /sys/kernel/mm/lru_gen/min_ttl_ms at boot" $?

# --- 2. app ceilings ----------------------------------------------------------------------------
# Unit names seen on the live system on 14 Dec 2026 (systemd-escaped as systemd names them).
check_app() {  # source, section, value, unit name
    local src="$1" section="$2" value="$3" unit="$4" dir
    grep -qxF "[${section}]" "${SD}/${src}" && [[ "$(effective MemoryHigh "${SD}/${src}")" == "${value}" ]] \
        && ! grep -q '^MemoryMax=' "${SD}/${src}"
    result "${src}: [${section}] MemoryHigh=${value}, no MemoryMax" $?
    dir="$(put_dir "${src}")"
    [[ -n "${dir}" ]] && dropin_dirs "${unit}" | grep -qxF "${dir}"
    result "${src}: build.sh's folder '${dir}' is read by systemd for ${unit}" $?
}
check_app novrin-memory-chrome.scope.conf Scope 5G 'app-com.google.Chrome-4756.scope'
check_app novrin-memory-chrome.service.conf Service 5G 'app-com.google.Chrome@f8e26755ace84e768843532ca9a7684a.service'
check_app novrin-memory-claude.scope.conf Scope 4G 'app-com.anthropic.Claude-6574.scope'
check_app novrin-memory-claude.service.conf Service 4G 'app-org.novrin.claude\x2ddesktop@4e1b88273d124b4398243c945ee41836.service'
check_app novrin-memory-containers.scope.conf Scope 4G 'libpod-e8d32ce49f762897395c5b00594861dc7bd3ba21a3b09ad258a8f1cf0e659432.scope'
! dropin_dirs 'podman-pause-80d72022.scope' | grep -qxF "$(put_dir novrin-memory-containers.scope.conf)"
result "containers: podman's pause scope is not capped" $?
! dropin_dirs 'app-org.kde.dolphin@f30853b5a3a8426cbb5a03d72c074b13.service' | grep -qxF "$(put_dir novrin-memory-chrome.service.conf)"
result "Chrome's ceiling does not reach other apps (Dolphin)" $?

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

# --- 5. baloo -----------------------------------------------------------------------------------
BALOO="${RT}/baloofilerc"
grep -qxF "exclude folders[\$e]=\$HOME/.gradle/,\$HOME/Android/,\$HOME/.cache/,\$HOME/.local/share/containers/" "${BALOO}"
result "baloo: ~/.gradle, ~/Android, ~/.cache and ~/.local/share/containers excluded (\$HOME expanded)" $?
python3 -I - "${BALOO}" <<'PY'
import sys
lines = [l for l in open(sys.argv[1], encoding="utf-8") if not l.startswith("#")]
if lines[0].strip() != "[General]":
    sys.exit(1)
f = [l.split("=", 1)[1].strip().split(",") for l in lines if l.startswith("exclude filters=")]
# A sample of baloo 6.32's defaults (fileexcludefilters.cpp): replacing the list must keep them.
keep = {"node_modules", ".git", "CMakeFiles", "__pycache__", "*.o", "*.so", "*.swp", ".venv", "lost+found", ".snapshots"}
sys.exit(0 if len(f) == 1 and "build" in f[0] and keep <= set(f[0]) and len(f[0]) == len(set(f[0])) >= 100 else 1)
PY
result "baloo: exclude filters keep baloo's defaults (node_modules among them) and add build" $?
grep -qxF "put \"\${RUNTIME}/baloofilerc\" /etc/xdg/baloofilerc" "${BUILD}"
result "build.sh installs the excludes as the system default (/etc/xdg/baloofilerc)" $?

# --- 6. build.sh ------------------------------------------------------------------------------
grep -qxF "put \"\${RUNTIME}/systemd/novrin-mglru.tmpfiles.conf\" /usr/lib/tmpfiles.d/novrin-mglru.conf" "${BUILD}"
result "build.sh installs the MGLRU tmpfiles line" $?
for line in "'w /sys/kernel/mm/lru_gen/min_ttl_ms - - - - 1000'" "'MemoryHigh=5G'" "'MemoryHigh=4G'" \
            "'MaxMemoryLow=1G'" "'MemoryLow=1G'"; do
    grep -qE "^assert_line .* ${line}\$" "${BUILD}"
    result "build.sh asserts ${line} in the image" $?
done
[[ "$(grep -cE "^assert_line .*60-novrin-memory\.conf'? 'MemoryHigh=" "${BUILD}")" -eq 5 ]]
result "build.sh asserts all five app ceilings" $?
grep -qxF "assert_line /etc/xdg/baloofilerc \"exclude folders[\\\$e]=\\\$HOME/.gradle/,\\\$HOME/Android/,\\\$HOME/.cache/,\\\$HOME/.local/share/containers/\"" "${BUILD}"
result "build.sh asserts baloo's excluded folders in the image" $?
grep -qF "an app ceiling uses MemoryMax" "${BUILD}" && grep -qF 'systemctl is-enabled uresourced.service' "${BUILD}"
result "build.sh fails on a MemoryMax ceiling or a disabled uresourced" $?

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 && "${pass}" -gt 0 ]]
