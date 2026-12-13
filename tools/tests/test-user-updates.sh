#!/usr/bin/env bash
# Tests for libexec/novrin-user-updates (R8-8): Novrin's kconf_update files are handed to
# kconf_update by name at login, because KDE's own login pass skips files with mtime 0.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
SCRIPT="${ROOT}/desktop/shell/runtime/libexec/novrin-user-updates"
UNIT="${ROOT}/desktop/shell/runtime/systemd/novrin-user-updates.service"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
COMPAT="${ROOT}/desktop/shell/runtime/compat"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }

# A stand-in kconf_update that records its arguments, one per line.
cat > "${WORK}/kconf_update" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$@" > "${KCU_LOG}"
SH
chmod +x "${WORK}/kconf_update"
run() { env -i PATH="${PATH}" KCU_LOG="${WORK}/args" NOVRIN_KCONF_UPDATE="${1}" NOVRIN_UPD_DIR="${WORK}/upd" \
            NOVRIN_COMPAT_DIR="${COMPAT}" bash "${SCRIPT}"; }

# Two update files frozen under their pre-rename names, one named after the rename, and two that are
# not Novrin's updates.
mkdir -p "${WORK}/upd"
: > "${WORK}/upd/aevora-motion-shortcuts.upd"; : > "${WORK}/upd/aevora-echo-native-launcher.upd"
: > "${WORK}/upd/novrin-notes.upd"
: > "${WORK}/upd/plasma6.0-remove-old-shortcuts.upd"; : > "${WORK}/upd/novrin-notes.py"
touch -d @0 "${WORK}"/upd/*   # as in an ostree image
rm -f "${WORK}/args"; run "${WORK}/kconf_update"; rc=$?
{ [[ ${rc} -eq 0 ]] \
  && [[ "$(cat "${WORK}/args")" == "$(printf '%s\n' "${WORK}/upd/aevora-echo-native-launcher.upd" \
        "${WORK}/upd/aevora-motion-shortcuts.upd" "${WORK}/upd/novrin-notes.upd")" ]]; }
result "every Novrin .upd, frozen pre-rename names first, is named to kconf_update, and nothing else" $?

rm -f "${WORK}/args"; env -i PATH="${PATH}" KCU_LOG="${WORK}/args" NOVRIN_KCONF_UPDATE="${WORK}/kconf_update" \
    NOVRIN_UPD_DIR="${WORK}/upd" NOVRIN_COMPAT_DIR="${WORK}/no-compat" bash "${SCRIPT}"; rc=$?
{ [[ ${rc} -eq 0 && "$(cat "${WORK}/args")" == "${WORK}/upd/novrin-notes.upd" ]]; }
result "without the compat globs file only novrin-*.upd runs" $?

rm -f "${WORK}"/upd/*.upd "${WORK}/args"; : > "${WORK}/upd/plasma6.0-remove-old-shortcuts.upd"
run "${WORK}/kconf_update"; rc=$?
{ [[ ${rc} -eq 0 && ! -e "${WORK}/args" ]]; }
result "no Novrin .upd: kconf_update is not run" $?

: > "${WORK}/upd/novrin-notes.upd"
out="$(run "${WORK}/missing" 2>&1)"; rc=$?
{ [[ ${rc} -ne 0 ]] && grep -q "not found" <<< "${out}"; }
result "kconf_update missing: fails and says so" $?

grep -qx 'Before=plasma-plasmashell.service plasma-kwin_wayland.service plasma-kglobalaccel.service' "${UNIT}" \
    && grep -qx 'WantedBy=plasma-workspace.target' "${UNIT}" \
    && grep -qx 'ExecStart=/usr/libexec/novrin/novrin-user-updates' "${UNIT}"
result "the unit runs at login, before the shell, KWin and shortcuts start" $?

grep -qF "put_exec \"\${RUNTIME}/libexec/novrin-user-updates\" /usr/libexec/novrin/novrin-user-updates" "${BUILD}" \
    && grep -qxF "put \"\${RUNTIME}/compat/user-updates-old-glob\" /usr/share/novrin/compat/user-updates-old-glob" "${BUILD}" \
    && grep -qxF 'systemctl --global enable novrin-user-updates.service' "${BUILD}" \
    && grep -qF 'plasma-workspace.target.wants/novrin-user-updates.service' "${BUILD}"
result "build.sh installs, enables and asserts the login updates" $?

echo "user updates: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
