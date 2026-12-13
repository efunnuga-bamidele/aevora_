# distrobox-app.sh: what Novrin's vendor desktop apps share (sourced, not run). Each app that
# its maker builds only for Ubuntu or Debian (Claude Desktop, ChatGPT) runs in its own Ubuntu
# 24.04 container (Distrobox, rootless podman, no password), so vendors' repositories are
# never mixed. The helper in /usr/bin sets the variables below, defines # install_app, then calls
# app_main "$@". This file:
#   - asks first, then creates the container from Ubuntu 24.04 pinned by digest, repairs dpkg,
#     updates apt and installs curl and gnupg; install_app does the vendor's part;
#   - exports the vendor's launcher to the host (it carries the icon and the sign-in link
#     handler), and hides it from the menu and from window matching (NoDisplay=true, no
#     StartupWMClass) when Novrin's own launcher is installed;
#   - opens the app; later clicks only open it, and at most once a day an apt upgrade runs in
#     the background, with a notification when the app itself was updated.
# Setup stops with a plain message, before changing anything, when there's no internet
# connection or when a container of the same name exists that isn't the Ubuntu one.
#
# Set by the helper:
#   NAME       the helper's name, for the log           TITLE     the app's name, for people
#   BOX        the container's name, or empty for this: NEW_BOX, or the container made before the
#              rename when only that one exists (choose_box)
#   NEW_BOX    the container's Novrin name                STATE     file name stem in STATE_DIR
#   APP_ID     the package's desktop entry, no .desktop  PACKAGE   the package, for its version
#   COMMAND    the app's command in the container        LAUNCHER  Novrin's launcher, in the image
#   REACH      command that checks the vendor's server is reachable (on the host)
#   REACH_HOST the server, for people                    SETUP_QUESTION, SETUP_NOTICE, READY_TEXT
#   MIME_TYPES (optional) the exported entry's MimeType=, replacing the vendor's
#   VENDOR     the maker, for people
# For the vendor's apt repository in the container (check_repo_key, below):
#   KEY        the keyring apt trusts for it            KEY_FINGERPRINT  the key it must hold
#   REPO_FILES the repository's files, removed with the keyring when the key isn't that one
# shellcheck shell=bash

# The image is pinned by digest. To refresh it, take the new digest from
#   skopeo inspect --format '{{.Digest}}' docker://docker.io/library/ubuntu:24.04
# and put it in IMAGE_DIGEST. Containers made earlier from the bare tag still count as ours:
# they are compared by repository name (IMAGE_REPO), whatever the tag or digest.
IMAGE_REPO="docker.io/library/ubuntu"
IMAGE_DIGEST="sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391"
IMAGE="${IMAGE_REPO}:24.04@${IMAGE_DIGEST}"
STATE_DIR="${XDG_STATE_HOME:-${HOME}/.local/state}/novrin"
LOG="${STATE_DIR}/${STATE}.log"
READY="${STATE_DIR}/${STATE}.ready"       # setup finished; holds the container name
CHECKED="${STATE_DIR}/${STATE}.checked"   # last update check, seconds since 1970
UPDATE_EVERY=86400
# The prefix containers had before the Novrin rename (compat/), in place of "novrin-".
OLD_BOX_PREFIX="${NOVRIN_COMPAT_DIR:-/usr/share/novrin/compat}/distrobox-old-prefix"
EXPORTED=""   # set with BOX (choose_box)
# An interrupted apt or dpkg leaves dpkg half-configured, and every later apt-get fails.
DPKG_REPAIR=(env DEBIAN_FRONTEND=noninteractive dpkg --configure -a
             --force-confdef --force-confold)
APT_NONINTERACTIVE=(env DEBIAN_FRONTEND=noninteractive apt-get -y
                    -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)

log() {
    printf '%s %s: %s\n' "$(date '+%F %T')" "${NAME}" "$*" >> "${LOG}"
}

notice() {  # notice TITLE BODY
    notify-send --app-name=Novrin --icon=novrin "$1" "$2" >/dev/null 2>&1 9>&- || true
}

problem() {  # problem MESSAGE: tell the person, then stop
    log "stopped: $1"
    kdialog --title "${TITLE}" --error "$1" >/dev/null 2>&1 9>&- || notice "${TITLE}" "$1"
    exit 1
}

ask() {  # ask YES-LABEL NO-LABEL TEXT: 0 when the person says yes
    kdialog --title "${TITLE}" --yes-label "$1" --no-label "$2" --yesno "$3" >/dev/null 2>&1 9>&-
}

in_box() {  # in_box COMMAND...: run in the container. Starting it leaves podman's monitor
            # running, so it must not inherit the lock.
    distrobox enter --name "${BOX}" -- "$@" < /dev/null 9>&-
}

step() {  # step MESSAGE COMMAND...: run in the container; MESSAGE when it fails
    local message="$1"
    shift
    log "in ${BOX}: $*"
    in_box "$@" >> "${LOG}" 2>&1 || problem "${message} Details are in ${LOG}"
}

box_image() {  # box_image [NAME]: the image the container NAME (default ${BOX}) was made from;
               # empty when there is none
    # awk reads all of the list: stopping early would kill distrobox with SIGPIPE, and
    # pipefail would turn that into a failure of the whole script.
    distrobox list --no-color 2>> "${LOG}" 9>&- | awk -F'|' -v box="${1:-${BOX}}" '
        NR > 1 { for (i = 2; i <= 4; i++) gsub(/^[ \t]+|[ \t]+$/, "", $i)
                 if ($2 == box && !found) { print $4; found = 1 } }'
}

choose_box() {  # BOX, unless the helper's override set it: NEW_BOX, or the container made before
                # the rename when only that one exists, so it isn't set up (downloaded) again
    if [[ -z "${BOX}" ]]; then
        BOX="${NEW_BOX}"
        local prefix="" old
        [[ -r "${OLD_BOX_PREFIX}" ]] && prefix="$(grep -v -e '^#' -e '^$' "${OLD_BOX_PREFIX}" | head -n 1 || true)"
        old="${prefix}${NEW_BOX#novrin-}"
        if [[ -n "${prefix}" && "${old}" != "${NEW_BOX}" && -z "$(box_image "${NEW_BOX}")" \
            && -n "$(box_image "${old}")" ]]; then
            log "using ${old}, the container from before the rename"
            BOX="${old}"
        fi
    fi
    # distrobox-export writes into the host home it is given (DISTROBOX_HOST_HOME), else $HOME.
    EXPORTED="${DISTROBOX_HOST_HOME:-${HOME}}/.local/share/applications/${BOX}-${APP_ID}.desktop"
}

box_exists() {
    [[ -n "$(box_image)" ]]
}

ready() {
    [[ "$(cat "${READY}" 2>/dev/null)" == "${BOX}" ]] && box_exists
}

key_has_fingerprint() {  # key_has_fingerprint FILE FINGERPRINT: FILE (in the container) holds
                         # exactly one primary key, and it has FINGERPRINT
    local listing primaries   # returns 2 when FILE couldn't be listed, 1 when its fingerprint differs
    # A throwaway gpg home: the container shares the person's home, and ~/.gnupg is theirs.
    # shellcheck disable=SC2016  # $d and $1 are expanded by the inner sh, inside the container
    listing="$(in_box sh -c 'd="$(mktemp -d)" || exit 1
        gpg --homedir "$d" --batch --with-colons --show-keys "$1"; rc=$?; rm -rf "$d"; exit "$rc"' \
        sh "$1" 2>> "${LOG}")" || return 2
    primaries="$(awk -F: '$1 == "pub" { want = 1; next } $1 == "fpr" && want { print $10; want = 0 }' \
        <<< "${listing}")"
    log "signing key fingerprint(s): ${primaries//$'\n'/ }"
    [[ "${primaries}" == "$2" ]]
}

remove_repository() {  # the vendor's repository and its key out of apt's reach
    in_box sudo rm -f "${KEY}" "${REPO_FILES[@]}" >> "${LOG}" 2>&1 \
        || { log "couldn't remove ${VENDOR}'s repository and key from ${BOX}"; return 1; }
}

check_repo_key() {  # before every apt-get update, and after every install or upgrade (whether it
                    # worked or not: the package's scripts write the key): 0 when apt can trust
                    # the vendor's repository as it is, its key having the pinned fingerprint, or
                    # when there is no repository and no key. Otherwise both are removed: 1, or 2
                    # when they couldn't be, and apt must not run.
    [[ -n "${KEY:-}" ]] || return 0
    local rc=0
    # shellcheck disable=SC2016  # $f is expanded by the inner sh, inside the container
    in_box sh -c 'for f; do [ -e "$f" ] && exit 0; done; exit 3' sh "${KEY}" "${REPO_FILES[@]}" \
        2>> "${LOG}" || rc=$?
    (( rc == 3 )) && return 0
    local listed=0
    key_has_fingerprint "${KEY}" "${KEY_FINGERPRINT}" || listed=$?
    (( listed == 0 )) && return 0
    if (( listed == 2 )); then   # the key couldn't be read: not a wrong key, so nothing is removed
        log "couldn't read the key in ${KEY}: leaving ${VENDOR}'s repository as it is"
        return 0
    fi
    log "the key in ${KEY} isn't ${VENDOR}'s pinned key: removing ${VENDOR}'s repository"
    remove_repository || return 2
    return 1
}

apt_update() {  # apt_update MESSAGE: apt-get update in the container (a step), the key checked first
    local key=0
    check_repo_key || key=$?
    (( key < 2 )) || problem "${VENDOR}'s software source has a signing key that isn't ${VENDOR}'s known key, and Novrin couldn't remove it, so nothing more was done. Details are in ${LOG}"
    step "$1" sudo apt-get update
}

novrin_launcher_installed() {
    local dir dirs
    IFS=: read -ra dirs <<< "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
    for dir in "${dirs[@]}"; do
        [[ -f "${dir}/applications/${LAUNCHER}" ]] && return 0
    done
    return 1
}

export_entry() {  # the exported entry: there, and hidden when Novrin's launcher is the visible one
    if [[ ! -f "${EXPORTED}" ]]; then
        log "in ${BOX}: exporting ${APP_ID}.desktop"
        in_box distrobox-export --app "/usr/share/applications/${APP_ID}.desktop" --export-label none \
            >> "${LOG}" 2>&1 || return 1
        [[ -f "${EXPORTED}" ]] || return 1
    fi
    if [[ -n "${MIME_TYPES:-}" ]] && grep -q '^MimeType=' "${EXPORTED}" \
        && ! grep -qxF "MimeType=${MIME_TYPES}" "${EXPORTED}"; then
        # The vendor's list can claim web links and documents; the host keeps its own choices.
        sed -i "s|^MimeType=.*|MimeType=${MIME_TYPES}|" "${EXPORTED}"
        update-desktop-database "${EXPORTED%/*}" >/dev/null 2>&1 9>&- || true
    fi
    novrin_launcher_installed || return 0
    if grep -q '^NoDisplay=' "${EXPORTED}"; then
        grep -qx 'NoDisplay=true' "${EXPORTED}" || sed -i 's/^NoDisplay=.*/NoDisplay=true/' "${EXPORTED}"
    else
        sed -i '0,/^\[Desktop Entry\]$/s//[Desktop Entry]\nNoDisplay=true/' "${EXPORTED}"
    fi
    # A hidden entry must not claim the app's window either: the task manager matches windows by
    # StartupWMClass, and a window that matches the export gets the vendor's icon as a second
    # dock icon instead of grouping under Novrin's launcher (which names the window class).
    sed -i '/^StartupWMClass=/d' "${EXPORTED}"
}

set_up() {
    local image
    image="$(box_image)"
    local repo="${image%%@*}"   # the repository: no digest, no tag
    repo="${repo%:*}"
    if [[ -n "${image}" && "${repo}" != "${IMAGE_REPO}" ]]; then
        problem "There's already a container called ${BOX}, made from ${image}, not from Ubuntu 24.04. Novrin left it alone. Remove or rename it, then open ${TITLE} again."
    fi
    ask "Set up" "Not now" "${SETUP_QUESTION}" || exit 0
    log "setting up ${BOX} from ${IMAGE}"
    "${REACH[@]}" >> "${LOG}" 2>&1 9>&- \
        || problem "${TITLE} needs an internet connection to set up, and ${REACH_HOST} can't be reached. Nothing was changed. Connect to the internet, then open ${TITLE} again."
    notice "Setting up ${TITLE}" "${SETUP_NOTICE}"
    if [[ -z "${image}" ]]; then
        distrobox create --yes --no-entry --name "${BOX}" --image "${IMAGE}" \
            >> "${LOG}" 2>&1 < /dev/null 9>&- \
            || problem "The Ubuntu container for ${TITLE} couldn't be created. Check the internet connection and try again. Details are in ${LOG}"
    fi
    # The first command in a new container also prepares it (a few hundred MB from Ubuntu).
    step "The Ubuntu container couldn't be made ready for installing. Check the internet connection and try again." \
        sudo "${DPKG_REPAIR[@]}"
    apt_update "The Ubuntu container couldn't reach Ubuntu's software sources. Check the internet connection and try again."
    step "The Ubuntu container couldn't install its download tools. Check the internet connection and try again." \
        sudo "${APT_NONINTERACTIVE[@]}" install curl gnupg ca-certificates
    install_app
    export_entry || problem "${TITLE} was installed but couldn't be added to the app menu. Open ${TITLE} again to try again. Details are in ${LOG}"
    date +%s > "${CHECKED}"   # just installed: no update check today
    printf '%s\n' "${BOX}" > "${READY}"
    log "set up"
    notice "${TITLE} is ready" "${READY_TEXT}"
}

installed_version() {
    in_box dpkg-query -W -f="\${Version}" "${PACKAGE}" 2>> "${LOG}" || true
}

update_due() {
    local last
    last="$(cat "${CHECKED}" 2>/dev/null || true)"
    [[ "${last}" =~ ^[0-9]+$ ]] || last=0
    (( $(date +%s) - last >= UPDATE_EVERY ))
}

update_in_background() {  # apt in the container, as the vendors' guides say to update
    local before after key=0 key_after=0 updated=1
    before="$(installed_version)"
    check_repo_key || key=$?
    if (( key < 2 )) && in_box sudo "${DPKG_REPAIR[@]}" && in_box sudo apt-get update \
        && in_box sudo "${APT_NONINTERACTIVE[@]}" upgrade --with-new-pkgs; then
        updated=0
    fi
    # Whether or not the upgrade worked: the package's scripts may have written another key.
    check_repo_key || key_after=$?
    if (( key != 0 || key_after != 0 )); then
        notice "${TITLE} updates stopped" "${VENDOR}'s software source had a signing key that isn't ${VENDOR}'s known key, so Novrin removed it. Details are in ${LOG}"
    fi
    if (( updated != 0 )); then
        log "update check failed; trying again next time"
        rm -f "${CHECKED}"
        return 0
    fi
    after="$(installed_version)"
    log "update check done: ${PACKAGE} ${before:-?} -> ${after:-?}"
    if (( key == 0 && key_after == 0 )) && [[ -n "${after}" && "${after}" != "${before}" ]]; then
        notice "${TITLE} updated" "Version ${after} is installed. Quit ${TITLE} and open it again to use it."
    fi
}

app_main() {
    mkdir -p "${STATE_DIR}"
    # One at a time: a second click during setup must not start a second setup.
    exec 9> "${STATE_DIR}/${STATE}.lock"
    if ! flock -n 9; then
        notice "${TITLE} is getting ready" "It opens by itself when it's ready."
        exit 0
    fi
    command -v distrobox >/dev/null 2>&1 \
        || problem "${TITLE} needs Distrobox, which isn't on this computer."
    choose_box
    if ready; then
        export_entry || log "couldn't export the entry; trying again next time"
    else
        set_up
    fi
    # Let go of the lock before starting anything that outlives this script: the update check
    # and the app itself would otherwise keep every later click waiting.
    exec 9>&-
    if update_due; then
        date +%s > "${CHECKED}"
        log "checking for updates in the background"
        update_in_background >> "${LOG}" 2>&1 < /dev/null &
        disown
    fi
    log "opening ${TITLE}"
    exec distrobox enter --name "${BOX}" -- "${COMMAND}" "$@"
}
