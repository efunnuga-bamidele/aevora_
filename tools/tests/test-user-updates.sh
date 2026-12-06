#!/usr/bin/env bash
# Tests for libexec/aevora-user-updates (R8-8): Aevora's kconf_update files are handed to
# kconf_update by name at login, because KDE's own login pass skips files with mtime 0.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
SCRIPT="${ROOT}/desktop/shell/runtime/libexec/aevora-user-updates"
UNIT="${ROOT}/desktop/shell/runtime/systemd/aevora-user-updates.service"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }

# A stand-in kconf_update that records its arguments, one per line.
cat > "${WORK}/kconf_update" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$@" > "${KCU_LOG}"
SH
chmod +x "${WORK}/kconf_update"
run() { env -i PATH="${PATH}" KCU_LOG="${WORK}/args" AEVORA_KCONF_UPDATE="${1}" AEVORA_UPD_DIR="${WORK}/upd" \
            bash "${SCRIPT}"; }

mkdir -p "${WORK}/upd"
: > "${WORK}/upd/aevora-motion-shortcuts.upd"; : > "${WORK}/upd/aevora-echo-native-launcher.upd"
: > "${WORK}/upd/plasma6.0-remove-old-shortcuts.upd"; : > "${WORK}/upd/aevora-notes.py"
touch -d @0 "${WORK}"/upd/*   # as in an ostree image
rm -f "${WORK}/args"; run "${WORK}/kconf_update"; rc=$?
{ [[ ${rc} -eq 0 ]] \
  && [[ "$(sort "${WORK}/args")" == "$(printf '%s\n' "${WORK}/upd/aevora-echo-native-launcher.upd" "${WORK}/upd/aevora-motion-shortcuts.upd")" ]]; }
result "every Aevora .upd is named to kconf_update, and nothing else" $?

rm -f "${WORK}"/upd/aevora-*.upd "${WORK}/args"; run "${WORK}/kconf_update"; rc=$?
{ [[ ${rc} -eq 0 && ! -e "${WORK}/args" ]]; }
result "no Aevora .upd: kconf_update is not run" $?

: > "${WORK}/upd/aevora-motion-shortcuts.upd"
out="$(run "${WORK}/missing" 2>&1)"; rc=$?
{ [[ ${rc} -ne 0 ]] && grep -q "not found" <<< "${out}"; }
result "kconf_update missing: fails and says so" $?

grep -qx 'Before=plasma-plasmashell.service plasma-kwin_wayland.service plasma-kglobalaccel.service' "${UNIT}" \
    && grep -qx 'WantedBy=plasma-workspace.target' "${UNIT}" \
    && grep -qx 'ExecStart=/usr/libexec/aevora/aevora-user-updates' "${UNIT}"
result "the unit runs at login, before the shell, KWin and shortcuts start" $?

grep -qF "put_exec \"\${RUNTIME}/libexec/aevora-user-updates\" /usr/libexec/aevora/aevora-user-updates" "${BUILD}" \
    && grep -qxF 'systemctl --global enable aevora-user-updates.service' "${BUILD}" \
    && grep -qF 'plasma-workspace.target.wants/aevora-user-updates.service' "${BUILD}"
result "build.sh installs, enables and asserts the login updates" $?

echo "user updates: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
