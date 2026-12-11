#!/usr/bin/env bash
# Acceptance cases for aevora-shield's antivirus commands, in a throwaway HOME with stand-ins for
# clamscan, clamdscan, notify-send, systemctl, nice and ionice. The stand-in scanners report an
# EICAR test string as a threat and only ever read files inside this test's own folder.
# Usage: bash tools/tests/test-aevora-shield-av.sh [path-to-aevora-shield]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${1:-${HERE}/../../desktop/shell/runtime/bin/aevora-shield}"
WORK="$(mktemp -d)"
trap 'chmod -R u+rwx "${WORK}" 2>/dev/null; rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
mkdir -p "${WORK}/bin" "${WORK}/home" "${WORK}/db"
LOG="${WORK}/calls.log"
fake() {  # fake NAME < body: a stand-in that logs its arguments, then runs the body
    { echo '#!/usr/bin/bash'; echo "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
cat > "${WORK}/scanner" <<'BODY'
[[ "$1" == --version ]] && { echo "ClamAV 1.4.1/27480/Wed Dec 10 09:00:00 2026"; exit 0; }
found=0; n=0
for arg in "$@"; do
    [[ "${arg}" == "${WORK}"/* ]] || continue
    while IFS= read -r -d "" f; do
        n=$((n+1))
        if grep -q "EICAR-STANDARD-ANTIVIRUS-TEST-FILE" "${f}" 2>/dev/null; then
            echo "${f}: Eicar-Test-Signature FOUND"; found=$((found+1))
        fi
    done < <(find "${arg}" -type f -perm -u=r -print0)
done
[[ -f "${WORK}/extra-found" ]] && cat "${WORK}/extra-found"  # a verdict line a test plants
printf "\n----------- SCAN SUMMARY -----------\nScanned files: %s\nInfected files: %s\n" "${n}" "${found}"
(( found == 0 )) || exit 1
BODY
fake clamscan < "${WORK}/scanner"
fake clamdscan < "${WORK}/scanner"
fake notify-send <<< 'exit 0'
fake nice <<'BODY'
[[ "$1" == -n ]] && shift 2
exec "$@"
BODY
fake ionice <<'BODY'
[[ "$1" == -c* ]] && { [[ "$1" == -c ]] && shift 2 || shift; }
exec "$@"
BODY
fake systemctl <<'BODY'
case "$*" in
    "is-active --quiet clamd@scan.service") [[ -e "${WORK}/clamd-running" ]] ;;
    "--user is-enabled aevora-shield-scan.timer") echo enabled ;;
    "--user is-enabled "*) echo disabled; exit 1 ;;
    *) exit 0 ;;
esac
BODY
export PATH="${WORK}/bin:${PATH}" HOME="${WORK}/home" CALLS="${LOG}" WORK
export AEVORA_SHIELD_DB_DIR="${WORK}/db"
unset XDG_STATE_HOME XDG_DATA_HOME TMPDIR
shield() { bash "${SCRIPT}" "$@"; }
STATE="${HOME}/.local/state/aevora-shield"
Q="${HOME}/.local/share/aevora-shield/quarantine"
EICAR="X5O!P%@AP[4\\PZX54(P^)7CC)7}\$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!\$H+H*"
mkdir -p "${HOME}/Downloads" "${HOME}/Desktop" "${HOME}/Documents"

# --- av-status ----------------------------------------------------------------------------
touch -d '2026-12-09 08:00:00 UTC' "${WORK}/db/daily.cld"
out="$(shield av-status)"
missing=""
for key in engine engine_version signatures signatures_updated signatures_age_days clamd last_scan \
    last_scan_result quarantine_count realtime scheduled_scan; do
    grep -q "^${key}=" <<< "${out}" || missing+=" ${key}"
done
[[ -z "${missing}" ]]; result "av-status prints every key (missing:${missing:- none})" $?
grep -qx 'engine=installed' <<< "${out}" && grep -qx 'engine_version=ClamAV 1.4.1' <<< "${out}"
result "av-status reports the engine and its version" $?
grep -qx 'signatures_updated=2026-12-09T08:00:00Z' <<< "${out}" && grep -qE '^signatures_age_days=[0-9]+$' <<< "${out}"
result "av-status dates the signatures from the newest database file" $?
grep -qx 'last_scan_result=none' <<< "${out}" && grep -qx 'quarantine_count=0' <<< "${out}"
result "av-status before any scan: no result, empty quarantine" $?
grep -qx 'realtime=off' <<< "${out}" && grep -qx 'scheduled_scan=on' <<< "${out}"
result "av-status reads real-time and weekly scan from their user units" $?

# --- a clean file stays where it is ---------------------------------------------------------
echo "my notes" > "${HOME}/Documents/notes.txt"
: > "${LOG}"
shield scan "${HOME}/Documents/notes.txt" >/dev/null; rc=$?
[[ "${rc}" -eq 0 && -f "${HOME}/Documents/notes.txt" ]]; result "a clean file: exit 0 and left in place" $?
grep -qx 'result=clean' "${STATE}/last-scan"; result "a clean scan writes result=clean to the summary" $?
! grep -q '^notify-send' "${LOG}"; result "a clean scan sends no notification" $?
grep -q "^nice -n 19 ionice -c3 clamscan .*${HOME}/Documents/notes.txt" "${LOG}"
result "the scan runs as nice -n 19 ionice -c3 clamscan" $?
[[ -s "${STATE}/last-scan.log" ]]; result "the scan writes a log" $?

# --- a threat moves to quarantine -----------------------------------------------------------
printf '%s' "${EICAR}" > "${HOME}/Downloads/eicar.com"
chmod 0640 "${HOME}/Downloads/eicar.com"
: > "${LOG}"
shield scan "${HOME}/Downloads" >/dev/null; rc=$?
[[ "${rc}" -eq 1 ]]; result "a threat found: exit 1" $?
[[ ! -e "${HOME}/Downloads/eicar.com" ]]; result "the infected file is gone from Downloads" $?
metas=("${Q}"/*.meta)
[[ ${#metas[@]} -eq 1 && -f "${metas[0]}" ]]; result "one quarantine entry with metadata" $?
ID1="$(basename "${metas[0]}" .meta)"
grep -qx "path=${HOME}/Downloads/eicar.com" "${metas[0]}" && grep -qx 'threat=Eicar-Test-Signature' "${metas[0]}" \
    && grep -qE '^date=[0-9]{4}-[0-9]{2}-[0-9]{2}T' "${metas[0]}"
result "metadata has the original path, threat name and date" $?
[[ "$(stat -c %a "${Q}/${ID1}.quarantined")" == 0 && "$(stat -c %a "${Q}")" == 700 ]]
result "the quarantined file is renamed, mode 000, in a 0700 folder" $?
grep -q '^notify-send --app-name=Aevora Shield ' "${LOG}"; result "a threat found sends an Aevora Shield notification" $?
grep -qx 'result=infected' "${STATE}/last-scan" && grep -qx 'quarantined=1' "${STATE}/last-scan"
result "the summary records the threat and the quarantine" $?
out="$(shield av-status)"
grep -qx 'quarantine_count=1' <<< "${out}" && grep -qx 'last_scan_result=infected' <<< "${out}"
result "av-status shows the quarantine count and last result" $?
shield quarantine list | grep -qP "^${ID1}\t.*\tEicar-Test-Signature\t${HOME}/Downloads/eicar.com$"
result "quarantine list shows id, threat and original path" $?

# --- restore --------------------------------------------------------------------------------
shield quarantine restore "${ID1}" >/dev/null; rc=$?
[[ "${rc}" -eq 0 && "$(cat "${HOME}/Downloads/eicar.com")" == "${EICAR}" ]]
result "restore puts the file back with its content" $?
[[ "$(stat -c %a "${HOME}/Downloads/eicar.com")" == 640 && ! -e "${Q}/${ID1}.meta" ]]
result "restore brings back the file's mode and empties the entry" $?

# --- delete ---------------------------------------------------------------------------------
printf '%s' "${EICAR}" > "${HOME}/Desktop/second.com"
shield scan "${HOME}/Downloads" >/dev/null
shield scan "${HOME}/Desktop" >/dev/null
mapfile -t ids < <(shield quarantine list | cut -f1)
[[ ${#ids[@]} -eq 2 ]]; result "two entries in quarantine" $?
shield quarantine delete >/dev/null 2>&1; rc=$?
[[ "${rc}" -ne 0 && "$(shield quarantine list | wc -l)" -eq 2 ]]; result "delete without an id refuses and removes nothing" $?
shield quarantine delete '../quarantine' >/dev/null 2>&1; rc=$?
[[ "${rc}" -ne 0 && -d "${Q}" && "$(shield quarantine list | wc -l)" -eq 2 ]]
result "delete refuses an id that is not an entry" $?
shield quarantine delete "${ids[0]}" >/dev/null; rc=$?
[[ "${rc}" -eq 0 && ! -e "${Q}/${ids[0]}.quarantined" && ! -e "${Q}/${ids[0]}.meta" ]]
result "delete ID removes that entry" $?
[[ -f "${Q}/${ids[1]}.quarantined" && -f "${Q}/${ids[1]}.meta" ]]; result "delete ID leaves the other entry" $?
printf 'mine' > "${WORK}/occupied"
path="$(sed -n 's/^path=//p' "${Q}/${ids[1]}.meta")"
cp "${WORK}/occupied" "${path}"
shield quarantine restore "${ids[1]}" >/dev/null 2>&1; rc=$?
[[ "${rc}" -ne 0 && "$(cat "${path}")" == mine && -f "${Q}/${ids[1]}.meta" ]]
result "restore will not overwrite a file now at the original path" $?
rm -f "${path}"

# --- quick and full scans -------------------------------------------------------------------
: > "${LOG}"
shield scan quick >/dev/null
line="$(grep '^nice .*clamscan' "${LOG}")"
[[ "${line}" == *" ${HOME}/Downloads"* && "${line}" == *" ${HOME}/Desktop"* && "${line}" == *" ${HOME}/Documents"* \
    && "${line}" == *" /tmp"* ]]
result "quick scans Downloads, Desktop, Documents and /tmp" $?
grep -qx 'kind=quick' "${STATE}/last-scan"; result "the summary names the quick scan" $?
: > "${LOG}"
shield scan full >/dev/null
grep -q "^nice -n 19 ionice -c3 clamscan .* -- ${HOME}$" "${LOG}"; result "full scans the home folder" $?

# --- clamd running: clamdscan ---------------------------------------------------------------
touch "${WORK}/clamd-running"; : > "${LOG}"
shield scan "${HOME}/Documents" >/dev/null
grep -q '^nice -n 19 ionice -c3 clamdscan --fdpass ' "${LOG}" && ! grep -q '^clamscan ' "${LOG}"
result "with clamd running, the scan uses clamdscan --fdpass at low priority" $?
rm -f "${WORK}/clamd-running"

# --- real-time ------------------------------------------------------------------------------
: > "${LOG}"
shield realtime on; rc1=$?
shield realtime off; rc2=$?
[[ "${rc1}" -eq 0 && "${rc2}" -eq 0 ]] \
    && grep -qx 'systemctl --user enable --now aevora-shield-realtime.path' "${LOG}" \
    && grep -qx 'systemctl --user disable --now aevora-shield-realtime.path' "${LOG}"
result "realtime on|off enables and disables the user path unit" $?
! shield realtime maybe >/dev/null 2>&1; result "realtime refuses anything but on or off" $?

rm -rf "${HOME}/Downloads"; mkdir -p "${HOME}/Downloads"
echo old > "${HOME}/Downloads/old.txt"
sleep 1; mkdir -p "${STATE}"; touch "${STATE}/realtime.stamp"; sleep 1
printf '%s' "${EICAR}" > "${HOME}/Downloads/new.exe"
printf '%s' "${EICAR}" > "${HOME}/Downloads/still.part"
before="$(shield quarantine list | wc -l)"
: > "${LOG}"
shield scan-new >/dev/null
[[ ! -e "${HOME}/Downloads/new.exe" && "$(shield quarantine list | wc -l)" -eq $((before + 1)) ]]
result "scan-new quarantines a new infected download" $?
grep -q '^notify-send --app-name=Aevora Shield ' "${LOG}"; result "scan-new notifies about it" $?
line="$(grep '^nice .*clamscan' "${LOG}")"
[[ "${line}" != *old.txt* && "${line}" != *still.part* ]]; result "scan-new skips old files and partial downloads" $?
grep -q '^nice -n 19 ionice -c3 clamscan ' "${LOG}"; result "scan-new scans at low priority" $?
: > "${LOG}"
shield scan-new >/dev/null
! grep -q 'clamscan' "${LOG}"; result "scan-new with nothing new runs no scan" $?

# --- a restored file is not quarantined again by real-time protection -------------------------
rid="$(shield quarantine list | awk -F'\t' -v p="${HOME}/Downloads/new.exe" '$4 == p {print $1}')"
shield quarantine restore "${rid}" >/dev/null
grep -qP "^\d+\t\d+\t${HOME}/Downloads/new.exe$" "${STATE}/allowlist"
result "restore records the path, size and mtime in the allowlist" $?
: > "${LOG}"
shield scan-new >/dev/null
[[ -f "${HOME}/Downloads/new.exe" ]] && ! grep -q 'clamscan' "${LOG}"
result "scan-new skips a restored file while its size and mtime are unchanged" $?
sleep 1; printf '%s' "${EICAR}" >> "${HOME}/Downloads/new.exe"
: > "${LOG}"
shield scan-new >/dev/null
[[ ! -e "${HOME}/Downloads/new.exe" ]] && grep -q "clamscan .*${HOME}/Downloads/new.exe" "${LOG}"
result "scan-new scans a restored file again once it is modified" $?

# --- a crafted file name cannot get another file quarantined ----------------------------------
# A folder named "x<line break>" holding <HOME>/Documents/thesis.pdf: the scanner's verdict on the
# infected file there prints as "...x" then "<HOME>/Documents/thesis.pdf: ... FOUND".
echo "my thesis" > "${HOME}/Documents/thesis.pdf"
DROP="${WORK}/drop"
mkdir -p "${DROP}/x"$'\n'"${HOME}/Documents"
printf '%s' "${EICAR}" > "${DROP}/x"$'\n'"${HOME}/Documents/thesis.pdf"
before="$(shield quarantine list | wc -l)"
shield scan "${DROP}" "${HOME}/Documents" >/dev/null
grep -qx "${HOME}/Documents/thesis.pdf: Eicar-Test-Signature FOUND" "${STATE}/last-scan.log"
result "the stand-in scanner prints the crafted two-line verdict" $?
[[ "$(cat "${HOME}/Documents/thesis.pdf")" == "my thesis" && "$(shield quarantine list | wc -l)" -eq "${before}" ]]
result "a crafted name's second line does not quarantine the file it names" $?
[[ -f "${DROP}/x"$'\n'"${HOME}/Documents/thesis.pdf" ]] && grep -q '^suspicious file name' "${STATE}/last-scan.log" \
    && grep -qx 'suspicious_names=1' "${STATE}/last-scan"
result "a name with a line break is reported as suspicious and not quarantined" $?
rm -rf "${DROP}"

printf '%s' "${EICAR}" > "${HOME}/Desktop/elsewhere.com"
echo "${HOME}/Desktop/elsewhere.com: Eicar-Test-Signature FOUND" > "${WORK}/extra-found"
before="$(shield quarantine list | wc -l)"
shield scan "${HOME}/Documents" >/dev/null
[[ -f "${HOME}/Desktop/elsewhere.com" && "$(shield quarantine list | wc -l)" -eq "${before}" ]] \
    && grep -qx 'not_acted_on=1' "${STATE}/last-scan"
result "a verdict on a file outside what was scanned is ignored" $?
rm -f "${WORK}/extra-found" "${HOME}/Desktop/elsewhere.com"

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
