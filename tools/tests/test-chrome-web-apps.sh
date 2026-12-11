#!/usr/bin/env bash
# R20: launchers for sites in their own window made with Chromium (flatpak run ... --app=ADDRESS)
# open in Google Chrome, once per person (kconf_update/aevora-chrome-web-apps.py). Run against a
# scratch home: rewritten, left alone, already done, and quoting kept.
# Usage: bash tools/tests/test-chrome-web-apps.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RT="${ROOT}/desktop/shell/runtime"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
SCRIPT="${RT}/kconf_update/aevora-chrome-web-apps.py"
UPD="${RT}/kconf_update/aevora-chrome-web-apps.upd"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
has() { grep -qxF -- "$2" "$1"; }
builds() { grep -qF -- "$1" "${BUILD}"; }

H="${WORK}/home"
APPS="${H}/data/applications"
STAMP="${H}/state/aevora/chrome-web-apps-migrated"
migrate() {  # migrate: run the update as kconf_update would, against the scratch home
    env -i PATH="${PATH}" HOME="${H}" XDG_DATA_HOME="${H}/data" XDG_STATE_HOME="${H}/state" python3 -I "${SCRIPT}"
}
fresh() { rm -rf "${H}"; mkdir -p "${APPS}"; }
entry() {  # entry NAME EXEC-VALUE [EXTRA-LINE...]: a launcher in the scratch applications folder
    local name="$1" exec="$2"; shift 2
    { printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s\n' "${name}" "${exec}"; printf '%s\n' "$@"; } > "${APPS}/${name}.desktop"
}
FLATPAK='/usr/bin/flatpak run --branch=stable --arch=x86_64 --command=/app/bin/chromium org.chromium.Chromium'

# --- Rewritten ---------------------------------------------------------------------------
fresh
entry gemini "${FLATPAK} --app=https://gemini.google.com/" 'TryExec=/var/lib/flatpak/exports/bin/org.chromium.Chromium' \
    'Icon=gemini' '' '[Desktop Action new]' 'Name=New' "Exec=flatpak run org.chromium.Chromium --app=https://gemini.google.com/app %U"
chmod 0600 "${APPS}/gemini.desktop"
migrate; st=$?
want="$(printf '[Desktop Entry]\nType=Application\nName=gemini\nExec=google-chrome-stable --app=https://gemini.google.com/\nTryExec=google-chrome-stable\nIcon=gemini\n\n[Desktop Action new]\nName=New\nExec=google-chrome-stable --app=https://gemini.google.com/app')"
[[ "${st}" -eq 0 && "$(cat "${APPS}/gemini.desktop")" == "${want}" ]]
result "a Chromium --app launcher opens in Chrome (main and action Exec, TryExec follows, the rest kept)" $?
[[ "$(stat -c %a "${APPS}/gemini.desktop")" == 600 && -f "${STAMP}" ]]
result "its mode is kept and the stamp is written" $?

# --- Quoting -----------------------------------------------------------------------------
fresh
entry spaced '"/usr/bin/flatpak" run "org.chromium.Chromium" "--app=https://example.org/a b?x=1&y=2"'
entry percent "flatpak run org.chromium.Chromium --app=https://example.org/%%20x"
entry escaped 'flatpak run org.chromium.Chromium "--app=https://example.org/?q=\"a b\"&c=d" %U'
migrate
has "${APPS}/spaced.desktop" 'Exec=google-chrome-stable "--app=https://example.org/a b?x=1&y=2"' \
    && has "${APPS}/percent.desktop" 'Exec=google-chrome-stable --app=https://example.org/%%20x' \
    && has "${APPS}/escaped.desktop" 'Exec=google-chrome-stable "--app=https://example.org/?q=\"a b\"&c=d"'
result "quoted program and id are recognised; the --app argument keeps its quotes, escapes and %%" $?

# --- Left alone --------------------------------------------------------------------------
fresh
entry pwa "${FLATPAK} --profile-directory=Default --app-id=abcdefghijklmnopabcdefghijklmnop"
entry both "${FLATPAK} --app=https://example.org/ --app-id=abcdefghijklmnopabcdefghijklmnop"
entry brave 'flatpak run com.brave.Browser --app=https://example.org/'
entry plain 'chromium-browser --app=https://example.org/'
entry noapp "${FLATPAK} https://example.org/"
entry empty "${FLATPAK} --app="
entry mentions 'aevora-open-web https://example.org/?org.chromium.Chromium&--app=x'
printf '%s\n' '[Desktop Entry]' "Exec=${FLATPAK} --app=https://example.org/" > "${WORK}/target.desktop"
ln -s "${WORK}/target.desktop" "${APPS}/link.desktop"
printf '[Desktop Entry]\nExec=%s --app=https://example.org/\nName=\xff\n' "${FLATPAK}" > "${APPS}/latin1.desktop"
printf 'Exec=%s --app=https://example.org/\n' "${FLATPAK}" > "${APPS}/notes.txt"
cp -a "${APPS}" "${WORK}/before"
cp "${WORK}/target.desktop" "${WORK}/target.before"
migrate && diff -r --no-dereference "${WORK}/before" "${APPS}" >/dev/null && cmp -s "${WORK}/target.before" "${WORK}/target.desktop"
result "installed web apps (--app-id=), other browsers, no --app, links, non-UTF-8 files and non-launchers are left alone" $?

# --- Already done ------------------------------------------------------------------------
fresh
entry chrome 'google-chrome-stable --app=https://example.org/'
cp "${APPS}/chrome.desktop" "${WORK}/chrome.before"
migrate && cmp -s "${WORK}/chrome.before" "${APPS}/chrome.desktop"
result "a launcher already opening in Chrome is unchanged" $?
entry later "${FLATPAK} --app=https://example.org/"
cp "${APPS}/later.desktop" "${WORK}/later.before"
migrate && cmp -s "${WORK}/later.before" "${APPS}/later.desktop"
result "runs once: with the stamp written, a later Chromium launcher is left alone" $?
fresh; rm -rf "${H}/data"
migrate && [[ -f "${STAMP}" && ! -e "${H}/data" ]]
result "no applications folder: nothing is created but the stamp" $?

# --- Incognito and profiles --------------------------------------------------------------
fresh
entry incog "${FLATPAK} --incognito --app=https://example.org/"
entry udd "${FLATPAK} --user-data-dir=/tmp/x --app=https://example.org/"
entry prof "${FLATPAK} --profile-directory=Work --app=https://example.org/"
entry plainapp "${FLATPAK} --app=https://example.org/"
rm -rf "${WORK}/before"; cp -a "${APPS}" "${WORK}/before"
migrate 2>"${WORK}/err"; st=$?
for n in incog udd prof; do cmp -s "${WORK}/before/${n}.desktop" "${APPS}/${n}.desktop" || st=1; done
has "${APPS}/plainapp.desktop" 'Exec=google-chrome-stable --app=https://example.org/' \
    && grep -qF 'incog.desktop' "${WORK}/err" && grep -qF 'prof.desktop' "${WORK}/err" && grep -qF 'udd.desktop' "${WORK}/err"
result "launchers with --incognito, --user-data-dir= or --profile-directory= stay on Chromium and are logged (status ${st})" $((st + $?))

# --- A failure is not recorded -----------------------------------------------------------
fresh
entry site "${FLATPAK} --app=https://example.org/"
chmod 0555 "${APPS}"
migrate 2>/dev/null; st=$?
chmod 0755 "${APPS}"
[[ "${st}" -ne 0 && ! -e "${STAMP}" ]] && grep -qF -- '--command=/app/bin/chromium' "${APPS}/site.desktop"
result "a read-only applications folder: exit non-zero, no stamp, launcher untouched" $?
migrate && has "${APPS}/site.desktop" 'Exec=google-chrome-stable --app=https://example.org/' && [[ -f "${STAMP}" ]]
result "after the folder is writable again the next run migrates and stamps" $?

# --- Installed and run once per person ---------------------------------------------------
has "${UPD}" 'Id=aevora-2026-12-chrome-web-apps' && has "${UPD}" 'Script=aevora-chrome-web-apps.py,python3' \
    && has "${UPD}" 'Version=6'
result "the kconf_update file names the script (run once per person by aevora-user-updates)" $?
builds "put \"\${RUNTIME}/kconf_update/aevora-chrome-web-apps.upd\" /usr/share/kconf_update/aevora-chrome-web-apps.upd" \
    && builds "put \"\${RUNTIME}/kconf_update/aevora-chrome-web-apps.py\" /usr/share/kconf_update/aevora-chrome-web-apps.py" \
    && builds 'echo "one-time Chrome web-app update missing"'
result "build.sh installs and asserts the update" $?

echo "chrome-web-apps: ${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
