#!/usr/bin/env bash
# One-release compatibility shims for the Aevora names (Novrin rename, Task 5).
# Every /usr/bin command build.sh installs as novrin-X has an aevora-X shim that prints
# "aevora-X is now novrin-X" once per login session, then execs novrin-X with the same stdin,
# arguments and exit status. Every user-launchable org.novrin.* / novrin-* desktop file has a
# hidden org.aevora.* / aevora-* alias with the same Exec= and Icon=, so old dock pins still work.
# Usage: bash tools/tests/test-compat-shims.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
COMPAT="${RUNTIME}/compat"
APPS="${HERE}/../../desktop/image/build_files/apps"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}

# --- commands: every novrin-X that build.sh puts in /usr/bin ---------------------------------
# Commands that first shipped after the Aevora-to-Novrin rename never had an aevora- name, so they
# get no shim (R32: Novrin Memory Guard).
NEW_SINCE_RENAME=(novrin-memory-guard)
mapfile -t CMDS < <({
    sed -n 's|^put_exec "\${RUNTIME}/bin/\(novrin-[A-Za-z0-9-]*\)" /usr/bin/\1$|\1|p' "${BUILD}"
    sed -n 's|^ln -sf /usr/libexec/\(novrin-[A-Za-z0-9-]*\) /usr/bin/\1$|\1|p' "${BUILD}"
    # and the commands of the app RPMs build.sh installs (Plan 4), from their file lists
    sed -n 's|^[0-7]* /usr/bin/\(novrin-[A-Za-z0-9-]*\)$|\1|p; s|^link /usr/bin/\(novrin-[A-Za-z0-9-]*\) -> .*|\1|p' "${APPS}"/*.files-expected
} | grep -vxF -f <(printf '%s\n' "${NEW_SINCE_RENAME[@]}") | sort -u)
[[ ${#CMDS[@]} -ge 26 ]]; result "build.sh installs at least 26 novrin commands (found ${#CMDS[@]})" $?

mkdir -p "${WORK}/bin" "${WORK}/run"
for new in "${CMDS[@]}"; do
    old="aevora-${new#novrin-}"
    shim="${COMPAT}/bin/${old}"
    [[ -f "${shim}" && -x "${shim}" ]]; result "${old}: shim exists and is executable" $?
    bash -n "${shim}" 2>/dev/null; result "${old}: shim parses" $?
    grep -qE "^exec ${new} \"\\\$@\"\$" "${shim}" 2>/dev/null; result "${old}: shim ends in exec ${new} \"\$@\"" $?
    # Stub novrin-X: prints its arguments and stdin, exits with the status in STUB_STATUS.
    cat > "${WORK}/bin/${new}" <<'STUB'
#!/usr/bin/bash
printf 'args:'; printf '[%s]' "$@"; echo
printf 'stdin:%s\n' "$(cat)"
echo "stub-stderr" >&2
exit "${STUB_STATUS:-0}"
STUB
    chmod +x "${WORK}/bin/${new}"
    rm -rf "${WORK}/run/"*
    out="$(printf 'piped' | env -i PATH="${WORK}/bin:/usr/bin:/bin" XDG_RUNTIME_DIR="${WORK}/run" STUB_STATUS=7 \
        "${shim}" "a b" "--flag=c d" "" 2>"${WORK}/err1")"; rc=$?
    [[ "${rc}" -eq 7 ]]; result "${old}: exit status passes through" $?
    [[ "${out}" == $'args:[a b][--flag=c d][]\nstdin:piped' ]]; result "${old}: arguments with spaces and stdin pass through" $?
    [[ "$(grep -c "^${old} is now ${new}\$" "${WORK}/err1")" -eq 1 ]] && grep -qx stub-stderr "${WORK}/err1"
    result "${old}: first run prints the notice once and keeps the command's stderr" $?
    printf 'x' | env -i PATH="${WORK}/bin:/usr/bin:/bin" XDG_RUNTIME_DIR="${WORK}/run" "${shim}" 2>"${WORK}/err2" >/dev/null
    ! grep -q "is now" "${WORK}/err2"; result "${old}: second run in the same session is silent" $?
    # No XDG_RUNTIME_DIR: the notice every time, and no failure.
    for _ in 1 2; do
        printf 'x' | env -i PATH="${WORK}/bin:/usr/bin:/bin" "${shim}" 2>"${WORK}/err3" >/dev/null; rc=$?
        [[ "${rc}" -eq 0 ]] && grep -qx "${old} is now ${new}" "${WORK}/err3"
        result "${old}: without XDG_RUNTIME_DIR it prints every time and does not fail" $?
    done
    rm -f "${WORK}/bin/${new}"
done
# Nothing but shims for those commands in compat/bin.
for f in "${COMPAT}"/bin/*; do
    n="${f##*/}"; found=1
    for new in "${CMDS[@]}"; do [[ "${n}" == "aevora-${new#novrin-}" ]] && found=0; done
    result "compat/bin/${n} belongs to an installed command" "${found}"
done

# --- desktop aliases ---------------------------------------------------------------------------
value() { sed -n "s/^$1=//p" "$2" | head -n 1; }
n_alias=0
for twin in "${RUNTIME}"/applications/*.desktop "${RUNTIME}"/ai/applications/*.desktop; do
    t="${twin##*/}"
    [[ "${t}" == org.novrin.welcome-autostart.desktop ]] && continue  # autostart only, no ID to pin
    [[ -n "$(value Exec "${twin}")" ]] || continue
    alias_file="${COMPAT}/applications/${t//novrin/aevora}"
    n_alias=$((n_alias+1))
    [[ -f "${alias_file}" ]]; result "${t}: alias ${alias_file##*/} exists" $?
    [[ -f "${alias_file}" ]] || continue
    [[ "$(value NoDisplay "${alias_file}")" == true ]]; result "${alias_file##*/}: NoDisplay=true" $?
    [[ "$(value Exec "${alias_file}")" == "$(value Exec "${twin}")" ]]; result "${alias_file##*/}: Exec matches the twin" $?
    [[ "$(value Icon "${alias_file}")" == "$(value Icon "${twin}")" ]]; result "${alias_file##*/}: Icon matches the twin" $?
    [[ "$(value Name "${alias_file}")" == "$(value Name "${twin}")" ]]; result "${alias_file##*/}: Name matches the twin" $?
    [[ "$(value Type "${alias_file}")" == Application ]]; result "${alias_file##*/}: Type=Application" $?
    ! grep -qE '^(MimeType|X-GNOME-Autostart|OnlyShowIn|NotShowIn|Hidden|Categories|Keywords)' "${alias_file}"
    result "${alias_file##*/}: no MIME types, autostart or menu keys" $?
done
[[ "${n_alias}" -ge 20 ]]; result "at least 20 desktop aliases checked (${n_alias})" $?
for f in "${COMPAT}"/applications/*.desktop; do
    n="${f##*/}"
    # An app RPM's entry (Plan 4) is the twin too; build.sh compares the installed pair.
    [[ -f "${RUNTIME}/applications/${n//aevora/novrin}" || -f "${RUNTIME}/ai/applications/${n//aevora/novrin}" ]] \
        || grep -qx "0644 /usr/share/applications/${n//aevora/novrin}" "${APPS}"/*.files-expected
    result "compat/applications/${n} has a Novrin twin" $?
done

# --- build.sh installs them, and still installs the two data files as data --------------------
grep -qxF 'for shim in "${RUNTIME}"/compat/bin/*; do put_exec "${shim}" "/usr/bin/${shim##*/}"; done' "${BUILD}"
result "build.sh installs compat/bin/* to /usr/bin" $?
grep -qxF 'for alias in "${RUNTIME}"/compat/applications/*.desktop; do put "${alias}" "/usr/share/applications/${alias##*/}"; done' "${BUILD}"
result "build.sh installs compat/applications/*.desktop to /usr/share/applications" $?
for data in claude-code-old-source distrobox-old-prefix; do
    grep -qxF "put \"\${RUNTIME}/compat/${data}\" /usr/share/novrin/compat/${data}" "${BUILD}"
    result "build.sh still installs compat/${data} as data" $?
done

echo "compat shims: ${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
