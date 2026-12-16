# shellcheck shell=bash
# novrin-server autoupdate: nightly container updates. podman-auto-update.timer runs "autoupdate run"
# at 04:00; apps that follow their tag are updated and rolled back if the new image does not start
# healthy, and ntfy gets one message. "pin <id>" takes an app out of it.
#:   novrin-server autoupdate status|now     container updates (04:00 nightly): next run, pinned apps; update now
UPDATE_SERVICE=podman-auto-update.service
UPDATE_TIMER=podman-auto-update.timer
update_report() {  # stdin: podman auto-update --format json; prints "<updated|rolled back|failed>\t<unit>" per unit
    python3 -I -c '
import json, sys
for e in json.load(sys.stdin) or []:
    state = str(e.get("Updated", "")).strip().lower()
    state = {"true": "updated", "rolled back": "rolled back", "rolledback": "rolled back", "failed": "failed"}.get(state)
    if state:
        print(state + "\t" + str(e.get("Unit") or e.get("Container") or "?"))
'
}
update_run() {
    local json="" rc=0 report="" updated="" rolled="" failed="" state unit msg="" prio=default
    json="$(podman auto-update --format json)" || rc=$?
    if ! report="$(update_report <<< "${json:-[]}" 2>/dev/null)"; then
        cmd_notify "Container updates failed" "podman auto-update gave no usable answer (exit ${rc}). See: journalctl -u ${UPDATE_SERVICE}" high
        return 1
    fi
    while IFS=$'\t' read -r state unit; do
        case "${state}" in
            updated) updated+="${unit}, " ;;
            "rolled back") rolled+="${unit}, " ;;
            failed) failed+="${unit}, " ;;
        esac
    done <<< "${report}"
    [[ -z "${updated}" ]] || msg+="Updated: ${updated%, }"$'\n'
    [[ -z "${rolled}" ]] || msg+="Rolled back (the new image did not start): ${rolled%, }"$'\n'
    [[ -z "${failed}" ]] || msg+="Failed: ${failed%, }"$'\n'
    if [[ -n "${rolled}${failed}" ]]; then prio=high; fi
    if [[ -n "${msg}" ]]; then cmd_notify "Container updates" "${msg%$'\n'}" "${prio}"; fi
    if [[ -n "${rolled}${failed}" ]]; then return 1; fi
    return "${rc}"
}
update_state() {  # UPDATE_NEXT_RUN, the next run; UPDATE_AUTO and UPDATE_PINNED, the apps that follow their tag / are pinned
    local id
    UPDATE_NEXT_RUN="$(systemctl list-timers "${UPDATE_TIMER}" --no-legend 2>/dev/null | awk 'NF { print $1, $2, $3 }' | head -n 1 || true)"
    UPDATE_AUTO="" UPDATE_PINNED=""
    for id in $(app_ids); do
        app "${id}"
        if [[ -f "${ETC}/pinned/${id}" ]]; then UPDATE_PINNED+="${id} "
        elif is_container && available && is_on && is_auto; then UPDATE_AUTO+="${id} "; fi
    done
    UPDATE_AUTO="${UPDATE_AUTO% }" UPDATE_PINNED="${UPDATE_PINNED% }"
}
update_status() {
    update_state
    echo "next_run=${UPDATE_NEXT_RUN}"
    echo "auto_update=${UPDATE_AUTO}"
    echo "pinned=${UPDATE_PINNED}"
}
cmd_main() {
    [[ $# -eq 1 ]] || usage
    case "$1" in
        run) update_run ;;
        status) update_status ;;
        now) need_root; systemctl start "${UPDATE_SERVICE}" ;;
        *) usage ;;
    esac
}
