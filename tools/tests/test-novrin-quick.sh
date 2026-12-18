#!/usr/bin/env bash
# Acceptance cases for novrin-quick (the Control Centre helper), with stand-ins for the
# system tools it calls. Usage: bash tools/tests/test-novrin-quick.sh [path-to-novrin-quick]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${1:-${HERE}/../../desktop/shell/runtime/bin/novrin-quick}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
mkdir -p "${WORK}/bin" "${WORK}/home"
LOG="${WORK}/calls.log"
fake() {  # fake NAME < body: a stand-in that logs its arguments, then runs the body
    { echo '#!/usr/bin/bash'; echo "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
fake kreadconfig6 <<'BODY'
case "$*" in
    *AnimationDurationFactor*)   # kdeglobals: animation speed; an unset key reads as --default
        if [[ -e "${FAKEROOT}/factor-unreadable" ]]; then :   # the timed read failed: prints nothing
        elif [[ -e "${FAKEROOT}/factor" ]]; then cat "${FAKEROOT}/factor"
        elif [[ "$*" == *"--default "* ]]; then a="$*"; a="${a##*--default }"; echo "${a%% *}"
        fi ;;
    *kvantum.kvconfig*) cat "${FAKEROOT}/kvtheme" 2>/dev/null ;;   # Kvantum: [General] theme
    *--file*) cat "${FAKEROOT}/widgetstyle" 2>/dev/null ;;   # kdeglobals: [KDE] widgetStyle
    *) cat "${FAKEROOT}/lnf" 2>/dev/null ;;
esac
BODY
fake kwriteconfig6 <<'BODY'
# Kvantum's theme is written through, as the real tool does, for the next read to see it.
[[ "$*" == *kvantum.kvconfig*"--key theme "* ]] && printf '%s' "${@: -1}" > "${FAKEROOT}/kvtheme"
# So is novrinrc's [Lucent] Icons (the icon mode), for "icons" with no value to read back.
if [[ "$1 $3 $4 $5 $6" == "--file --group Lucent --key Icons" && "$2" == */novrinrc ]]; then
    mkdir -p "${2%/*}"; touch "$2"
    awk -v v="${@: -1}" '
        /^\[/ { if (g && !done) { print "Icons=" v; done = 1 }; g = ($0 == "[Lucent]") }
        g && /^Icons=/ { next }
        { print }
        END { if (!done) { if (!g) print "[Lucent]"; print "Icons=" v } }' "$2" > "$2.new" && mv "$2.new" "$2"
fi
exit 0
BODY
# plasma-plasmashell.service is in the state ${FAKEROOT}/shell names (absent: inactive, not run by
# systemd), and was active once if ${FAKEROOT}/shell-ran holds a timestamp; with
# ${FAKEROOT}/restart-fails a try-restart leaves it failed, as start-limit-hit did, and
# ${FAKEROOT}/look-during-restart becomes the look while the shell restarts.
fake systemctl <<'BODY'
case "$*" in
    *is-active*plasma-plasmashell*)
        s="$(cat "${FAKEROOT}/shell" 2>/dev/null)"; [[ "$*" == *--quiet* ]] || echo "${s:-inactive}"
        [[ "${s}" == active ]]; exit ;;
    *show*ActiveEnterTimestampMonotonic*plasma-plasmashell*) cat "${FAKEROOT}/shell-ran" 2>/dev/null || echo 0 ;;
    *try-restart*plasma-plasmashell*)
        [[ -e "${FAKEROOT}/look-during-restart" ]] && mv "${FAKEROOT}/look-during-restart" "${FAKEROOT}/lnf"
        if [[ -e "${FAKEROOT}/restart-fails" ]]; then echo failed > "${FAKEROOT}/shell"; exit 1; fi ;;
    *" start plasma-plasmashell"*) echo active > "${FAKEROOT}/shell" ;;
esac
exit 0
BODY
fake gdbus <<< 'exit 0'
fake plasma-apply-lookandfeel <<'BODY'
printf '%s' "$2" > "${FAKEROOT}/lnf"
BODY
for t in nmcli wpctl qdbus-qt6 bluetoothctl; do fake "$t" <<< 'exit 1'; done
mkdir -p "${WORK}/run"
export PATH="${WORK}/bin:${PATH}" HOME="${WORK}/home" XDG_CONFIG_HOME="${WORK}/home/.config" XDG_RUNTIME_DIR="${WORK}/run" CALLS="${LOG}" FAKEROOT="${WORK}"

printf 'org.novrin.ember.desktop' > "${WORK}/lnf"
out="$(bash "${SCRIPT}" status)"
grep -qx 'theme=ember' <<< "${out}"; result "status reports the active Novrin theme" $?

printf 'org.kde.breeze.desktop' > "${WORK}/lnf"
out="$(bash "${SCRIPT}" status)"
grep -qx 'theme=dawn' <<< "${out}"; result "a non-Novrin theme reads as dawn" $?

: > "${LOG}"; printf 'org.novrin.ember.desktop' > "${WORK}/lnf"
bash "${SCRIPT}" sync-style
grep -q -- "kwriteconfig6 --file ${WORK}/home/.config/Kvantum/kvantum.kvconfig --group General --key theme NovrinEmberDark$" "${LOG}"
result "sync-style points Kvantum at the Ember dark theme, named in full" $?

: > "${LOG}"; printf 'org.novrin.dusk.desktop' > "${WORK}/lnf"
bash "${SCRIPT}" sync-style
grep -q -- "--key theme NovrinDark$" "${LOG}"; result "Dusk names NovrinDark in full (widgetStyle is kvantum)" $?
printf 'org.novrin.dawn.desktop' > "${WORK}/lnf"; : > "${LOG}"
bash "${SCRIPT}" sync-style
grep -q -- "--key theme Novrin$" "${LOG}"; result "Dawn names Novrin" $?

# R7-1: kdeglobals without [KDE] widgetStyle made Qt fall back to kvantum-dark (white, unstyled menus).
KG="--file ${WORK}/home/.config/kdeglobals --group KDE --key widgetStyle kvantum"
: > "${LOG}"; rm -f "${WORK}/widgetstyle"
bash "${SCRIPT}" sync-style
grep -qx "kwriteconfig6 ${KG}" "${LOG}"; result "sync-style writes widgetStyle=kvantum into kdeglobals when it is absent" $?
: > "${LOG}"; echo kvantum-dark > "${WORK}/widgetstyle"
bash "${SCRIPT}" sync-style
grep -qx "kwriteconfig6 ${KG}" "${LOG}"; result "sync-style replaces a different widgetStyle (kvantum-dark)" $?
: > "${LOG}"; echo kvantum > "${WORK}/widgetstyle"
bash "${SCRIPT}" sync-style
! grep -q "^kwriteconfig6 .*--key widgetStyle" "${LOG}"; result "sync-style leaves widgetStyle=kvantum alone" $?
rm -f "${WORK}/widgetstyle"

# R22: GTK 3 apps get Breeze on light looks and Breeze-Dark on dark ones (gtk-theme-name was empty).
for pair in dawn:Breeze coast:Breeze sage:Breeze mac:Breeze eleven:Breeze dusk:Breeze-Dark ember:Breeze-Dark graphite:Breeze-Dark macdusk:Breeze-Dark \
    glass-navy:Breeze-Dark glass-violet:Breeze-Dark glass-emerald:Breeze-Dark glass-ember:Breeze-Dark; do
    : > "${LOG}"; printf 'org.novrin.%s.desktop' "${pair%%:*}" > "${WORK}/lnf"
    bash "${SCRIPT}" sync-style
    grep -qx "kwriteconfig6 --file ${WORK}/home/.config/gtk-3.0/settings.ini --group Settings --key gtk-theme-name ${pair#*:}" "${LOG}"
    result "sync-style sets GTK theme ${pair#*:} for ${pair%%:*}" $?
done

# R5 looks that are not Control Centre dots keep their own Kvantum theme (widgetStyle=kvantum).
for pair in mac:NovrinMacDawn macdusk:NovrinMacDusk eleven:NovrinElevenDawn; do
    : > "${LOG}"; printf 'org.novrin.%s.desktop' "${pair%%:*}" > "${WORK}/lnf"
    bash "${SCRIPT}" sync-style
    grep -q -- "--group General --key theme ${pair#*:}$" "${LOG}"
    result "sync-style keeps the ${pair%%:*} look's Kvantum theme ${pair#*:}" $?
done
printf 'org.novrin.macdusk.desktop' > "${WORK}/lnf"
out="$(bash "${SCRIPT}" status)"
grep -qx 'theme=macdusk' <<< "${out}"; result "status reports a Mac look as itself, not dawn" $?
bash "${SCRIPT}" theme mac 2>/dev/null; rc=$?
if [[ ${rc} -eq 2 ]]; then ok=0; else ok=1; fi; result "theme mac is not a picker choice (refused)" "${ok}"

# R39: the Novrin Glass looks are the Control Centre's second row of dots: status reports each one,
# theme applies it, and sync-style names its own Kvantum theme NovrinGlass<Style> in full.
for pair in glass-navy:NovrinGlassNavy glass-violet:NovrinGlassViolet glass-emerald:NovrinGlassEmerald glass-ember:NovrinGlassEmber; do
    look="${pair%%:*}"; kv="${pair#*:}"
    printf 'org.novrin.%s.desktop' "${look}" > "${WORK}/lnf"
    out="$(bash "${SCRIPT}" status)"
    grep -qx "theme=${look}" <<< "${out}"; result "status reports the ${look} look as itself, not dawn" $?
    : > "${LOG}"; printf 'org.novrin.dawn.desktop' > "${WORK}/lnf"
    bash "${SCRIPT}" theme "${look}" 2>/dev/null
    bash "${SCRIPT}" sync-style
    { grep -q "^plasma-apply-lookandfeel -a org.novrin.${look}.desktop$" "${LOG}" \
        && grep -q -- "--group General --key theme ${kv}$" "${LOG}"; }
    result "theme ${look} applies its Global Theme and Kvantum ${kv}" $?
done
rm -f "${WORK}/kvtheme"

: > "${LOG}"
bash "${SCRIPT}" theme graphite
bash "${SCRIPT}" sync-style   # what novrin-style-sync.service, started by theme, runs
{ grep -q "plasma-apply-lookandfeel -a org.novrin.graphite.desktop" "${LOG}" \
    && grep -q '^systemctl --user start --no-block novrin-style-sync.service$' "${LOG}" && grep -q -- "--key theme NovrinGraphiteDark$" "${LOG}"; }
result "theme graphite applies the Global Theme and the style service matches the style" $?

: > "${LOG}"
bash "${SCRIPT}" theme neon 2>/dev/null; rc=$?
{ [[ ${rc} -eq 2 ]] && ! grep -q plasma-apply "${LOG}"; }; result "an unknown theme is refused and nothing changes" $?

# R7-5: animation speed Instant (AnimationDurationFactor=0) switches Release five's motion off;
# the Control Centre shows a hint tile that sets it back to 1, and never changes it by itself.
for pair in 0:off 0.0:off 1:on 0.5:on :on; do
    printf '%s' "${pair%%:*}" > "${WORK}/factor"
    out="$(bash "${SCRIPT}" status)"
    grep -qx "animations=${pair#*:}" <<< "${out}"; result "animation factor '${pair%%:*}' reads as animations=${pair#*:}" $?
done
rm -f "${WORK}/factor"
: > "${LOG}"
bash "${SCRIPT}" animations on
grep -qx "kwriteconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor --notify 1" "${LOG}"
result "animations on with no motion style picked sets Fluid's speed (1), notifying KWin and Plasma" $?
: > "${LOG}"
bash "${SCRIPT}" animations off 2>/dev/null; rc=$?
{ [[ ${rc} -eq 2 ]] && ! grep -q kwriteconfig6 "${LOG}"; }; result "animations off is refused (the person's choice is left alone)" $?

# R39-3: motion styles. Each writes its KWin effects (user kwinrc [Plugins]), its speed
# (kdeglobals AnimationDurationFactor, the tokens' factor) and ~/.config/novrinrc [Motion] Style,
# then asks KWin to reconfigure.
NRC="${WORK}/home/.config/novrinrc"
motion_set() {  # motion_set STYLE: novrinrc holds STYLE, as kwriteconfig6 would leave it
    mkdir -p "${WORK}/home/.config"; printf '[Motion]\nStyle=%s\n' "$1" > "${NRC}"
}
for spec in \
    "fluid:1:scale=true fade=false magiclamp=true squash=false slide=true fadedesktop=false slidingpopups=true fadingpopups=true maximize=true morphingpopups=true windowaperture=true fullscreen=true" \
    "calm:1.4:scale=true fade=false magiclamp=true squash=false slide=true fadedesktop=false slidingpopups=true fadingpopups=true maximize=true morphingpopups=true windowaperture=true fullscreen=true" \
    "snappy:0.6:scale=true fade=false magiclamp=false squash=true slide=true fadedesktop=false slidingpopups=true fadingpopups=true maximize=true morphingpopups=true windowaperture=true fullscreen=true" \
    "minimal:0.5:scale=false fade=true magiclamp=false squash=false slide=false fadedesktop=true slidingpopups=false fadingpopups=true maximize=false morphingpopups=false windowaperture=false fullscreen=false"; do
    style="${spec%%:*}"; rest="${spec#*:}"; factor="${rest%%:*}"; effects="${rest#*:}"
    : > "${LOG}"; rm -f "${NRC}" "${WORK}/factor"
    bash "${SCRIPT}" motion "${style}"; rc=$?
    ok=0
    for e in ${effects}; do
        grep -qx "kwriteconfig6 --file kwinrc --group Plugins --key ${e%%=*}Enabled ${e#*=}" "${LOG}" || { ok=1; echo "  missing ${e}" >&2; }
    done
    { [[ ${rc} -eq 0 && ${ok} -eq 0 ]] \
        && grep -qx "kwriteconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor --notify ${factor}" "${LOG}" \
        && grep -qx "kwriteconfig6 --file ${NRC} --group Motion --key Style ${style}" "${LOG}" \
        && grep -qx "qdbus-qt6 org.kde.KWin /KWin reconfigure" "${LOG}"; }
    result "motion ${style}: KWin effects, speed ${factor}, novrinrc Style=${style}, KWin reconfigured" $?
    motion_set "${style}"
    out="$(bash "${SCRIPT}" status)"
    grep -qx "motion=${style}" <<< "${out}"; result "status reports motion=${style} from novrinrc" $?
    : > "${LOG}"; printf '0' > "${WORK}/factor"
    bash "${SCRIPT}" animations on
    grep -qx "kwriteconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor --notify ${factor}" "${LOG}"
    result "animations on restores the ${style} speed (${factor}), not always 1" $?
done
# Live loading (R39-3): reconfigure alone leaves a running effect as it was, so each effect is
# loaded or unloaded through KWin's Effects interface.
live() {  # live STYLE EXPECTED...: the qdbus log after "motion STYLE" holds each expected line
    local style="$1"; shift; : > "${LOG}"; rm -f "${NRC}" "${WORK}/factor"
    bash "${SCRIPT}" motion "${style}"
    local e ok=0
    for e in "$@"; do
        grep -qx "qdbus-qt6 org.kde.KWin /Effects org.kde.kwin.Effects.${e}" "${LOG}" || { ok=1; echo "  missing ${e}" >&2; }
    done
    return ${ok}
}
live snappy "unloadEffect magiclamp" "loadEffect squash"; result "motion snappy unloads magiclamp and loads squash live" $?
live minimal "unloadEffect scale" "loadEffect fade" "unloadEffect maximize" "unloadEffect morphingpopups" \
    "unloadEffect windowaperture" "unloadEffect fullscreen"
result "motion minimal unloads scale, maximize, morphingpopups, windowaperture and fullscreen and loads fade" $?
live fluid "loadEffect maximize" "loadEffect morphingpopups" "loadEffect windowaperture" "loadEffect fullscreen" "loadEffect magiclamp"
result "motion fluid loads the maximize, popup, aperture and full-screen effects back" $?
# An unreadable animation speed (empty answer) is unknown: the speed is not written.
: > "${LOG}"; touch "${WORK}/factor-unreadable"
bash "${SCRIPT}" motion fluid
{ ! grep '^kwriteconfig6' "${LOG}" | grep -q AnimationDurationFactor \
    && grep -qx "kwriteconfig6 --file ${NRC} --group Motion --key Style fluid" "${LOG}"; }
result "motion fluid with an unreadable animation speed does not write AnimationDurationFactor" $?
rm -f "${WORK}/factor-unreadable" "${NRC}"
: > "${LOG}"; printf '0' > "${WORK}/factor"; rm -f "${NRC}"
bash "${SCRIPT}" motion calm
{ ! grep -q "AnimationDurationFactor" <<< "$(grep '^kwriteconfig6' "${LOG}")" \
    && grep -qx "kwriteconfig6 --file ${NRC} --group Motion --key Style calm" "${LOG}"; }
result "motion with animations off (Instant) keeps them off and still records the style" $?
out="$(bash "${SCRIPT}" status)"
{ grep -qx 'animations=off' <<< "${out}"; }; result "status keeps animations=off at Instant whatever the motion style" $?
rm -f "${WORK}/factor" "${NRC}"
out="$(bash "${SCRIPT}" status)"
grep -qx 'motion=fluid' <<< "${out}"; result "no novrinrc (a new user) reads as motion=fluid" $?
motion_set bouncy
out="$(bash "${SCRIPT}" status)"
grep -qx 'motion=fluid' <<< "${out}"; result "an unknown novrinrc Style reads as motion=fluid" $?
rm -f "${NRC}"
for bad in bouncy "" "fluid; rm -rf x"; do
    : > "${LOG}"
    bash "${SCRIPT}" motion "${bad}" 2>/dev/null; rc=$?
    { [[ ${rc} -eq 2 ]] && ! grep -q -e kwriteconfig6 -e reconfigure "${LOG}"; }
    result "motion '${bad}' is refused and nothing changes" $?
done

bash "${SCRIPT}" volume 101 2>/dev/null; rc=$?
if [[ ${rc} -eq 2 ]]; then ok=0; else ok=1; fi; result "volume above 100 is refused" "${ok}"

# Phone tile: shown and opened only where KDE Connect is installed.
fake kdeconnect-app <<< 'exit 0'
out="$(bash "${SCRIPT}" status)"
grep -qx 'phone=yes' <<< "${out}"; result "status reports KDE Connect for the Phone tile" $?
fake kdeconnect-cli <<< 'echo 0123abcd'
out="$(bash "${SCRIPT}" status)"
grep -qx 'phone=connected' <<< "${out}"; result "a paired phone in reach reads as connected (green tile)" $?
fake kdeconnect-cli <<< 'echo "No devices found" >&2'
out="$(bash "${SCRIPT}" status)"
grep -qx 'phone=yes' <<< "${out}"; result "no phone in reach leaves the Phone tile off" $?
: > "${LOG}"
bash "${SCRIPT}" phone
grep -qx 'kdeconnect-app ' "${LOG}"; result "phone opens Novrin Link (kdeconnect-app)" $?
mkdir -p "${WORK}/bare"
for t in kreadconfig6 nmcli wpctl qdbus-qt6; do ln -sf "${WORK}/bin/${t}" "${WORK}/bare/${t}"; done
for t in timeout sed head awk; do ln -sf "$(command -v "${t}")" "${WORK}/bare/${t}"; done
out="$(PATH="${WORK}/bare" "$(command -v bash)" "${SCRIPT}" status)"
grep -qx 'phone=' <<< "${out}"; result "without KDE Connect the Phone tile is hidden" $?
PATH="${WORK}/bare" "$(command -v bash)" "${SCRIPT}" phone; rc=$?
if [[ ${rc} -eq 1 ]]; then ok=0; else ok=1; fi; result "phone without KDE Connect fails cleanly" "${ok}"

# R7-9: running apps keep the Kvantum theme they started with. When sync-style changes the theme it
# bounces widgetStyle through Fusion and back to kvantum, a KGlobalSettings StyleChanged signal each.
SIG='^gdbus emit --session --object-path /KGlobalSettings --signal org.kde.KGlobalSettings.notifyChange 2 0$'
: > "${LOG}"; printf 'org.novrin.dusk.desktop' > "${WORK}/lnf"; printf 'Novrin' > "${WORK}/kvtheme"; printf 'kvantum' > "${WORK}/widgetstyle"
echo active > "${WORK}/shell"
bash "${SCRIPT}" sync-style
{ grep -q '^kwriteconfig6 .*--key widgetStyle Fusion$' "${LOG}" && [[ "$(grep -c "${SIG}" "${LOG}")" == 2 ]] \
    && [[ "$(grep 'widgetStyle' "${LOG}" | tail -1)" == *" widgetStyle kvantum" ]] && [[ ! -e "${WORK}/run/novrin-style-bounce" ]]; }
result "sync-style: a changed Kvantum theme is bounced through Fusion and back into running apps" $?
grep -q '^systemctl --user try-restart plasma-plasmashell.service' "${LOG}"
result "sync-style: a changed Kvantum theme restarts plasmashell so its own menus follow (R14-1)" $?
: > "${LOG}"; printf 'NovrinDark' > "${WORK}/kvtheme"
bash "${SCRIPT}" sync-style
! grep -q '^gdbus\|widgetStyle Fusion' "${LOG}"; result "sync-style: an unchanged theme is not bounced" $?
! grep -q 'plasma-plasmashell' "${LOG}"; result "sync-style: an unchanged theme leaves plasmashell running" $?
: > "${LOG}"; printf 'Novrin' > "${WORK}/kvtheme"; : > "${WORK}/run/novrin-style-bounce"
bash "${SCRIPT}" sync-style
! grep -q '^kwriteconfig6' "${LOG}"; result "sync-style: steps aside while a bounce holds the lock (path unit re-entry)" $?
rm -f "${WORK}/run/novrin-style-bounce" "${WORK}/kvtheme" "${WORK}/widgetstyle"

# R23: three looks in 30 s restarted plasmashell three times; systemd refused the third
# (start-limit-hit) and the desktop stayed black until a reboot.
KDEG="${WORK}/home/.config/kdeglobals"; RESTART='^systemctl --user try-restart plasma-plasmashell.service'
# Two cases wait out the 30 s restart gap: they run in the background, each with its own fake root,
# runtime directory, home and copy of the stand-ins, and are judged at the end.
iso() {  # iso NAME: a running shell, Kvantum on Novrin, Dusk chosen
    local d="${WORK}/iso-$1"
    mkdir -p "${d}/run" "${d}/home/.config"; cp -r "${WORK}/bin" "${d}/bin"
    echo active > "${d}/shell"; printf 'Novrin' > "${d}/kvtheme"; printf 'kvantum' > "${d}/widgetstyle"
    printf 'org.novrin.dusk.desktop' > "${d}/lnf"
}
iso_run() {  # iso_run NAME COMMAND...: COMMAND in that case's own world
    local d="${WORK}/iso-$1"; shift
    PATH="${d}/bin:${PATH}" FAKEROOT="${d}" CALLS="${d}/calls.log" XDG_RUNTIME_DIR="${d}/run" \
        HOME="${d}/home" XDG_CONFIG_HOME="${d}/home/.config" "$@"
}
# The look changes while the shell restarts; the path unit does not start the service again then.
iso during; printf 'org.novrin.ember.desktop' > "${WORK}/iso-during/look-during-restart"
iso_run during timeout 70 bash "${SCRIPT}" sync-style 2>/dev/null & during_pid=$!
# The last restart is stamped an hour ahead: the clock stepped back since.
iso clamp; touch -d '+1 hour' "${WORK}/iso-clamp/run/novrin-shell-restart"
iso_run clamp timeout 45 bash "${SCRIPT}" sync-style 2>/dev/null & clamp_pid=$!; clamp_start=$(date +%s)
shell_case() {  # a running shell, no recent restart, Kvantum on Novrin, kdeglobals long quiet
    : > "${LOG}"; echo active > "${WORK}/shell"; rm -f "${WORK}/run/novrin-shell-restart" "${WORK}/restart-fails"
    printf 'Novrin' > "${WORK}/kvtheme"; printf 'kvantum' > "${WORK}/widgetstyle"
    mkdir -p "${WORK}/home/.config"; touch -d '-1 minute' "${KDEG}"
}
shell_case; burst=()
for look in dusk ember graphite; do   # each switch rewrites kdeglobals and starts the path unit
    printf 'org.novrin.%s.desktop' "${look}" > "${WORK}/lnf"; touch "${KDEG}"
    bash "${SCRIPT}" sync-style & burst+=($!)
    sleep 1
done
wait "${burst[@]}"
{ [[ "$(grep -c "${RESTART}" "${LOG}")" == 1 ]] && [[ "$(grep -c 'widgetStyle Fusion$' "${LOG}")" == 1 ]] \
    && grep -q -- '--key theme NovrinGraphiteDark$' "${LOG}" && ! grep -q -- '--key theme NovrinDark$' "${LOG}"; }
result "sync-style: three looks in quick succession make one bounce and one shell restart, on the last look" $?
# The restart may rewrite kdeglobals and start the path unit again: the theme is unchanged by then.
: > "${LOG}"; printf 'NovrinGraphiteDark' > "${WORK}/kvtheme"; touch -d '-5 seconds' "${KDEG}"
bash "${SCRIPT}" sync-style
! grep -q "${RESTART}" "${LOG}"; result "sync-style: a kdeglobals write after the restart restarts nothing (no loop)" $?

shell_case; touch -d '-28 seconds' "${WORK}/run/novrin-shell-restart"
printf 'org.novrin.dusk.desktop' > "${WORK}/lnf"
start=$(date +%s)
bash "${SCRIPT}" sync-style & gap_pid=$!
sleep 0.5; printf 'org.novrin.ember.desktop' > "${WORK}/lnf"; touch -d '-5 seconds' "${KDEG}"
bash "${SCRIPT}" sync-style   # the run waiting out the gap takes this change over
wait "${gap_pid}"; took=$(( $(date +%s) - start ))
{ [[ "$(grep -c "${RESTART}" "${LOG}")" == 1 ]] && (( took >= 2 )) \
    && [[ "$(grep -- '--group General --key theme' "${LOG}" | tail -1)" == *" theme NovrinEmberDark" ]]; }
result "sync-style: a restart within 30 s of the last waits for the gap, then restarts once on the newest look (${took} s)" $?

shell_case; touch "${WORK}/restart-fails"; printf 'org.novrin.dusk.desktop' > "${WORK}/lnf"
bash "${SCRIPT}" sync-style 2>/dev/null
{ grep -q '^systemctl --user reset-failed plasma-plasmashell.service$' "${LOG}" \
    && grep -q '^systemctl --user start plasma-plasmashell.service$' "${LOG}" && [[ "$(cat "${WORK}/shell")" == active ]]; }
result "sync-style: a shell left failed by the restart is reset and started again" $?
shell_case; rm -f "${WORK}/shell"; printf 'org.novrin.dusk.desktop' > "${WORK}/lnf"
bash "${SCRIPT}" sync-style
! grep -Ev ' (is-active|show) ' "${LOG}" | grep -q 'plasma-plasmashell'
result "sync-style: a shell systemd does not run is neither restarted nor started" $?
shell_case; echo failed > "${WORK}/shell"; printf 'org.novrin.dusk.desktop' > "${WORK}/lnf"
bash "${SCRIPT}" sync-style 2>/dev/null
! grep -Ev ' (is-active|show) ' "${LOG}" | grep -q 'plasma-plasmashell'
result "sync-style: a failed shell systemd never ran is not started" $?
shell_case; echo failed > "${WORK}/shell"; echo 81234567 > "${WORK}/shell-ran"; printf 'org.novrin.dusk.desktop' > "${WORK}/lnf"
bash "${SCRIPT}" sync-style 2>/dev/null
{ grep -q '^systemctl --user start plasma-plasmashell.service$' "${LOG}" && [[ "$(cat "${WORK}/shell")" == active ]]; }
result "sync-style: a shell that ran and is now failed is started again" $?
rm -f "${WORK}/shell-ran"
# is-active fails while the shell is still starting: it is waited for and restarted, not skipped.
shell_case; echo activating > "${WORK}/shell"; printf 'org.novrin.dusk.desktop' > "${WORK}/lnf"
( sleep 2; echo active > "${WORK}/shell" ) & act_pid=$!
bash "${SCRIPT}" sync-style
wait "${act_pid}"
grep -q "${RESTART}" "${LOG}"; result "sync-style: a shell still activating is waited for, then restarted" $?

# The Control Centre runs novrin-quick inside plasmashell's cgroup, where a restart kills the run
# before its recovery: the shell stayed dead. Such a run leaves the restart to the service.
CG="${WORK}/cgroup"; echo '0::/user.slice/user-1000.slice/user@1000.service/session.slice/plasma-plasmashell.service' > "${CG}"
shell_case; printf 'org.novrin.dusk.desktop' > "${WORK}/lnf"
NOVRIN_QUICK_CGROUP="${CG}" bash "${SCRIPT}" sync-style
{ ! grep -q "${RESTART}" "${LOG}" && grep -q '^systemctl --user start --no-block novrin-style-sync.service$' "${LOG}" \
    && [[ -e "${WORK}/run/novrin-shell-restart.pending" ]]; }
result "sync-style: inside plasmashell's cgroup the shell is not restarted; the service is started for it" $?
: > "${LOG}"; bash "${SCRIPT}" sync-style   # the service's run: the theme is set, the restart is owed
{ [[ "$(grep -c "${RESTART}" "${LOG}")" == 1 ]] && [[ ! -e "${WORK}/run/novrin-shell-restart.pending" ]]; }
result "sync-style: the service makes the restart a run inside the shell's cgroup left to it" $?
shell_case; printf 'org.novrin.coast.desktop' > "${WORK}/lnf"
bash "${SCRIPT}" theme dusk 2>/dev/null
{ ! grep -q 'plasma-plasmashell' "${LOG}" && grep -q '^systemctl --user start --no-block novrin-style-sync.service$' "${LOG}" \
    && [[ -e "${WORK}/run/novrin-style-sync.dirty" ]]; }
result "theme: never restarts the shell itself; it marks the style dirty and starts novrin-style-sync.service" $?
rm -f "${WORK}/shell" "${WORK}/kvtheme" "${WORK}/widgetstyle" "${KDEG}" "${WORK}/run/novrin-shell-restart" "${WORK}/run/novrin-style-sync.dirty"

# R8-2: workspace pills switch desktops through KWin's D-Bus property, by desktop id only.
: > "${LOG}"
bash "${SCRIPT}" desktop c6a3aa9f-f360-4012-8844-1c4fed25b41f
grep -q "^gdbus call --session --dest org.kde.KWin --object-path /VirtualDesktopManager --method org.freedesktop.DBus.Properties.Set org.kde.KWin.VirtualDesktopManager current <'c6a3aa9f-f360-4012-8844-1c4fed25b41f'>$" "${LOG}"
result "desktop <id>: sets KWin's current desktop over D-Bus" $?
: > "${LOG}"
bash "${SCRIPT}" desktop "1; rm -rf x" 2>/dev/null; rc=$?
[[ ${rc} -eq 2 ]] && ! grep -q gdbus "${LOG}"; result "desktop: anything but a desktop id is refused before any command runs" $?

# Release A: Novrin Lucent. theme lucent|lucent-dark snapshots the person's own kwinrc values of
# Lucent's keys (absent ones as absent), writes Lucent's, and leaving Lucent puts them back exactly.
export XDG_STATE_HOME="${WORK}/home/.local/state" NOVRIN_KVANTUM_DIR="${WORK}/kvsys"
SNAP="${XDG_STATE_HOME}/novrin/lucent-restore.ini"; KWRC="${WORK}/home/.config/kwinrc"; KVU="${WORK}/home/.config/Kvantum"
for t in NovrinLucent NovrinLucentDark; do
    mkdir -p "${WORK}/kvsys/${t}"; printf '<svg/>' > "${WORK}/kvsys/${t}/${t}.svg"
    printf '[%%General]\nauthor=Novrin\nreduce_menu_opacity=0\ncomposite=true\nreduce_window_opacity=0\n\n[GeneralColors]\nwindow.color=#FFFFFF\n' \
        > "${WORK}/kvsys/${t}/${t}.kvconfig"
done
mkdir -p "${WORK}/home/.config"
printf '[Effect-blur]\nBlurStrength=8\n\n[Round-Corners]\nSize=14\n\n[org.kde.kdecoration2]\nButtonsOnLeft=\ntheme=x\n' > "${KWRC}"
section() { awk -v g="[$2]" '/^\[/ { s = ($0 == g); next } s' "$1"; }   # section FILE GROUP: its lines
kv_has() {  # kv_has THEME WINDOW MENU: the per-user Kvantum theme has these opacity reductions
    local f="${KVU}/$1/$1.kvconfig"
    [[ "$(section "${f}" %General | grep -c '^reduce_window_opacity=')" == 1 && "$(section "${f}" %General | grep -c '^reduce_menu_opacity=')" == 1 ]] \
        && section "${f}" %General | grep -qx "reduce_window_opacity=$2" && section "${f}" %General | grep -qx "reduce_menu_opacity=$3" \
        && section "${f}" %General | grep -qx "translucent_windows=$([[ $2 -gt 0 ]] && echo true || echo false)" \
        && [[ "$(section "${f}" %General | grep -c '^translucent_windows=')" == 1 ]] && section "${f}" %General | grep -qx 'blurring=true' \
        && grep -qx 'window.color=#FFFFFF' "${f}" && [[ "$(readlink "${KVU}/$1/$1.svg")" == "${WORK}/kvsys/$1/$1.svg" ]]
}
rm -f "${NRC}" "${SNAP}"; : > "${LOG}"; printf 'org.novrin.glass-navy.desktop' > "${WORK}/lnf"
bash "${SCRIPT}" theme lucent 2>/dev/null; rc=$?
{ [[ ${rc} -eq 0 ]] && grep -q '^plasma-apply-lookandfeel -a org.novrin.lucent.desktop$' "${LOG}" \
    && [[ "$(section "${SNAP}" Values | LC_ALL=C sort | tr '\n' ' ')" == "Effect-blur/BlurStrength=8 Round-Corners/Size=14 org.kde.kdecoration2/ButtonsOnLeft= " ]] \
    && [[ "$(section "${SNAP}" Absent | LC_ALL=C sort | tr '\n' ' ')" == "Effect-diminactive/DimByGroup=true Effect-diminactive/DimDesktop=true Effect-diminactive/DimKeepAbove=true Effect-diminactive/DimPanels=true Effect-diminactive/Strength=true Plugins/diminactiveEnabled=true Round-Corners/InactiveCornerRadius=true org.kde.kdecoration2/ButtonsOnRight=true " ]]; }
result "theme lucent: snapshots the person's kwinrc values, and the keys it lacks as absent" $?
ok=0
for w in "Round-Corners --key Size 16" "Round-Corners --key InactiveCornerRadius 16" "Effect-blur --key BlurStrength 10" \
    "Plugins --key diminactiveEnabled true" "Effect-diminactive --key Strength 18" "Effect-diminactive --key DimPanels false" \
    "Effect-diminactive --key DimDesktop false" "Effect-diminactive --key DimKeepAbove false" "Effect-diminactive --key DimByGroup true" \
    "org.kde.kdecoration2 --key ButtonsOnLeft " "org.kde.kdecoration2 --key ButtonsOnRight IAX"; do
    grep -qx "kwriteconfig6 --file kwinrc --group ${w}" "${LOG}" || { ok=1; echo "  missing ${w}" >&2; }
done
{ [[ ${ok} -eq 0 ]] && grep -qx 'qdbus-qt6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect diminactive' "${LOG}" \
    && [[ "$(grep -n 'loadEffect diminactive\|/KWin reconfigure' "${LOG}" | tail -1)" == *reconfigure ]]; }
result "theme lucent: corners 16, blur 10 (Glass 60), dim background windows, buttons IAX on the right; diminactive loaded, KWin reconfigured" $?
kv_has NovrinLucent 13 21 && kv_has NovrinLucentDark 13 21
result "theme lucent: per-user Lucent Kvantum themes see-through at Glass 60 (window 13, menu 21), SVG linked" $?
# What KWin's kwinrc holds now is Lucent's; a second Lucent look must not snapshot it.
cp "${SNAP}" "${WORK}/snap-first"
printf '[Effect-blur]\nBlurStrength=10\n\n[Round-Corners]\nSize=16\nInactiveCornerRadius=16\n\n[org.kde.kdecoration2]\nButtonsOnLeft=\nButtonsOnRight=IAX\n\n[Plugins]\ndiminactiveEnabled=true\n' > "${KWRC}"
: > "${LOG}"
bash "${SCRIPT}" theme lucent-dark 2>/dev/null; rc=$?
{ [[ ${rc} -eq 0 ]] && cmp -s "${SNAP}" "${WORK}/snap-first" && grep -q '^plasma-apply-lookandfeel -a org.novrin.lucent-dark.desktop$' "${LOG}" \
    && grep -qx 'kwriteconfig6 --file kwinrc --group Round-Corners --key Size 16' "${LOG}"; }
result "theme lucent -> lucent-dark keeps the first snapshot (the person's values, not Lucent's)" $?
: > "${LOG}"
bash "${SCRIPT}" theme glass-navy 2>/dev/null; rc=$?
ok=0
for w in "Round-Corners --key Size 14" "Effect-blur --key BlurStrength 8" "org.kde.kdecoration2 --key ButtonsOnLeft " \
    "Round-Corners --key InactiveCornerRadius --delete" "Plugins --key diminactiveEnabled --delete" "Effect-diminactive --key Strength --delete" \
    "Effect-diminactive --key DimPanels --delete" "Effect-diminactive --key DimDesktop --delete" "Effect-diminactive --key DimKeepAbove --delete" \
    "Effect-diminactive --key DimByGroup --delete" "org.kde.kdecoration2 --key ButtonsOnRight --delete"; do
    grep -qx "kwriteconfig6 --file kwinrc --group ${w}" "${LOG}" || { ok=1; echo "  missing ${w}" >&2; }
done
{ [[ ${rc} -eq 0 && ${ok} -eq 0 ]] && [[ "$(grep -c '^kwriteconfig6 --file kwinrc' "${LOG}")" == 11 ]]; }
result "theme lucent-dark -> glass-navy restores every key exactly (values written back, absent keys deleted)" $?
{ [[ ! -e "${SNAP}" ]] && grep -qx 'qdbus-qt6 org.kde.KWin /Effects org.kde.kwin.Effects.unloadEffect diminactive' "${LOG}" \
    && grep -qx 'qdbus-qt6 org.kde.KWin /KWin reconfigure' "${LOG}" && [[ ! -e "${KVU}/NovrinLucent" && ! -e "${KVU}/NovrinLucentDark" ]]; }
result "leaving Lucent: snapshot removed, diminactive unloaded (it was off), KWin reconfigured, Kvantum overrides removed" $?
: > "${LOG}"; printf 'org.novrin.dawn.desktop' > "${WORK}/lnf"
bash "${SCRIPT}" theme coast 2>/dev/null
! grep -q -e '--file kwinrc' -e diminactive "${LOG}"; result "theme between two non-Lucent looks leaves kwinrc alone" $?
# Leaving Lucent without a snapshot: Lucent's keys are deleted so the image's defaults apply.
: > "${LOG}"; printf 'org.novrin.lucent.desktop' > "${WORK}/lnf"; rm -f "${SNAP}"
err="$(bash "${SCRIPT}" theme dawn 2>&1 >/dev/null)"
{ [[ "$(grep -c -- '^kwriteconfig6 --file kwinrc .* --delete$' "${LOG}")" == 11 ]] && grep -q 'no Lucent snapshot' <<< "${err}"; }
result "leaving Lucent with no snapshot deletes Lucent's keys and says so on stderr" $?
# The Glass value: novrinrc [Lucent] Glass; applied at once only while a Lucent look is active.
printf 'org.novrin.lucent.desktop' > "${WORK}/lnf"
for spec in 0:3:0:0 60:10:13:21 100:15:22:35; do
    IFS=: read -r g blur win menu <<< "${spec}"
    : > "${LOG}"
    bash "${SCRIPT}" glass "${g}"; rc=$?
    { [[ ${rc} -eq 0 ]] && grep -qx "kwriteconfig6 --file ${NRC} --group Lucent --key Glass ${g}" "${LOG}" \
        && grep -qx "kwriteconfig6 --file kwinrc --group Effect-blur --key BlurStrength ${blur}" "${LOG}" \
        && grep -qx 'qdbus-qt6 org.kde.KWin /KWin reconfigure' "${LOG}" && kv_has NovrinLucent "${win}" "${menu}" && kv_has NovrinLucentDark "${win}" "${menu}"; }
    result "glass ${g} on Lucent: blur ${blur}, Kvantum window ${win} and menu ${menu}" $?
done
for bad in abc -1 101 "60; rm -rf x" 1.5; do
    : > "${LOG}"
    bash "${SCRIPT}" glass "${bad}" 2>/dev/null; rc=$?
    { [[ ${rc} -eq 2 ]] && ! grep -q -e kwriteconfig6 -e qdbus "${LOG}"; }; result "glass '${bad}' is refused and nothing changes" $?
done
rm -rf "${KVU}/NovrinLucent" "${KVU}/NovrinLucentDark"; : > "${LOG}"; printf 'org.novrin.glass-navy.desktop' > "${WORK}/lnf"
bash "${SCRIPT}" glass 30; rc=$?
{ [[ ${rc} -eq 0 ]] && grep -qx "kwriteconfig6 --file ${NRC} --group Lucent --key Glass 30" "${LOG}" \
    && ! grep -q -e "--file kwinrc" -e qdbus "${LOG}" && [[ ! -e "${KVU}/NovrinLucent" ]]; }
result "glass while not on Lucent only stores the value" $?
rm -f "${NRC}"
[[ "$(bash "${SCRIPT}" glass)" == 60 ]]; result "glass with no value prints the default, 60" $?
printf '[Motion]\nStyle=calm\n\n[Lucent]\nGlass=100\n' > "${NRC}"
[[ "$(bash "${SCRIPT}" glass)" == 100 ]]; result "glass with no value prints the stored value" $?
out="$(bash "${SCRIPT}" status)"
grep -qx 'glass=100' <<< "${out}"; result "status reports glass= for the Control Centre's Glass slider" $?
: > "${LOG}"; rm -f "${SNAP}"
bash "${SCRIPT}" theme lucent 2>/dev/null
{ grep -qx 'kwriteconfig6 --file kwinrc --group Effect-blur --key BlurStrength 15' "${LOG}" && kv_has NovrinLucent 22 35; }
result "switching to Lucent applies the stored Glass (100: blur 15, Kvantum 22/35)" $?
out="$(bash "${SCRIPT}" status)"
grep -qx 'theme=lucent' <<< "${out}"; result "status reports the lucent look as itself, not dawn" $?
for pair in lucent:NovrinLucent:Breeze lucent-dark:NovrinLucentDark:Breeze-Dark; do
    IFS=: read -r look kv gtk <<< "${pair}"
    : > "${LOG}"; printf 'org.novrin.%s.desktop' "${look}" > "${WORK}/lnf"
    bash "${SCRIPT}" sync-style
    { grep -q -- "--group General --key theme ${kv}$" "${LOG}" && grep -q -- "--key gtk-theme-name ${gtk}$" "${LOG}"; }
    result "sync-style: ${look} uses Kvantum ${kv} and GTK ${gtk}" $?
done
# Release B: the icon modes, novrinrc [Lucent] Icons; applied at once only while a Lucent look is
# active (light dark tinted clear: the four Golden Gate themes; auto: the look's own).
fake plasma-changeicons <<< 'exit 0'
fake plasma-changeicons-fails <<< 'exit 1'
export NOVRIN_CHANGEICONS="${WORK}/bin/plasma-changeicons"
rm -f "${NRC}"; printf 'org.novrin.glass-navy.desktop' > "${WORK}/lnf"
[[ "$(bash "${SCRIPT}" icons)" == auto ]]; result "icons with no value prints the default, auto" $?
for m in light dark tinted clear auto clear; do
    : > "${LOG}"; bash "${SCRIPT}" icons "${m}"; rc=$?
    { [[ ${rc} -eq 0 ]] && grep -qx "kwriteconfig6 --file ${NRC} --group Lucent --key Icons ${m}" "${LOG}" \
        && [[ "$(bash "${SCRIPT}" icons)" == "${m}" ]]; }
    result "icons ${m} is stored in novrinrc and read back" $?
done
! grep -q -e plasma-changeicons -e '--group Icons' "${LOG}"; result "icons while not on Lucent only stores the mode" $?
for bad in bogus Light 'light dark' 50; do
    : > "${LOG}"; err="$(bash "${SCRIPT}" icons "${bad}" 2>&1 >/dev/null)"; rc=$?
    { [[ ${rc} -eq 2 ]] && grep -q '^icons: expected one of: auto light dark tinted clear$' <<< "${err}" \
        && ! grep -q -e kwriteconfig6 -e plasma-changeicons "${LOG}" && [[ "$(bash "${SCRIPT}" icons)" == clear ]]; }
    result "icons '${bad}' is refused on stderr and nothing is stored" $?
done
grep -qx 'icons=clear' <<< "$(bash "${SCRIPT}" status)"; result "status reports icons= for the Control Centre's Icons pills" $?
printf 'org.novrin.lucent.desktop' > "${WORK}/lnf"
for spec in light:NovrinGoldenGate dark:NovrinGoldenGate-Dark tinted:NovrinGoldenGate-Tinted clear:NovrinGoldenGate-Clear auto:NovrinGoldenGate; do
    IFS=: read -r m th <<< "${spec}"
    : > "${LOG}"; bash "${SCRIPT}" icons "${m}"; rc=$?
    { [[ ${rc} -eq 0 ]] && [[ "$(grep -c '^plasma-changeicons ' "${LOG}")" == 1 ]] && grep -qx "plasma-changeicons ${th}" "${LOG}" \
        && ! grep -q -- '--group Icons' "${LOG}"; }
    result "icons ${m} on Lucent applies ${th} with plasma-changeicons" $?
done
printf 'org.novrin.lucent-dark.desktop' > "${WORK}/lnf"
: > "${LOG}"; bash "${SCRIPT}" icons auto
grep -qx 'plasma-changeicons NovrinGoldenGate-Dark' "${LOG}"; result "icons auto on Lucent Dark applies NovrinGoldenGate-Dark" $?
: > "${LOG}"; NOVRIN_CHANGEICONS="${WORK}/no-such-changeicons" bash "${SCRIPT}" icons tinted
grep -qx 'kwriteconfig6 --file kdeglobals --group Icons --key Theme --notify NovrinGoldenGate-Tinted' "${LOG}"
result "icons tinted on Lucent without plasma-changeicons writes kdeglobals [Icons] Theme" $?
: > "${LOG}"; NOVRIN_CHANGEICONS="${WORK}/bin/plasma-changeicons-fails" bash "${SCRIPT}" icons clear
{ grep -qx 'plasma-changeicons-fails NovrinGoldenGate-Clear' "${LOG}" \
    && grep -qx 'kwriteconfig6 --file kdeglobals --group Icons --key Theme --notify NovrinGoldenGate-Clear' "${LOG}"; }
result "icons clear on Lucent falls back to kdeglobals when plasma-changeicons fails" $?
# Picking a Lucent look applies the stored mode after the look and Lucent's KWin and Glass steps.
: > "${LOG}"; bash "${SCRIPT}" theme glass-navy 2>/dev/null
! grep -q -e plasma-changeicons -e '--group Icons' "${LOG}"; result "leaving Lucent leaves the icons to the new look's package" $?
: > "${LOG}"; bash "${SCRIPT}" theme lucent-dark 2>/dev/null; rc=$?
{ [[ ${rc} -eq 0 ]] && [[ "$(grep -c '^plasma-changeicons ' "${LOG}")" == 1 ]] \
    && awk '/^plasma-apply-lookandfeel -a org.novrin.lucent-dark.desktop$/ { a = NR } /--key BlurStrength / { b = NR }
            /^plasma-changeicons NovrinGoldenGate-Clear$/ { c = NR } END { exit !(a && b && c > a && c > b) }' "${LOG}"; }
result "theme lucent-dark with icons clear applies NovrinGoldenGate-Clear after the look and its blur" $?
bash "${SCRIPT}" theme glass-navy 2>/dev/null; bash "${SCRIPT}" icons auto
: > "${LOG}"; bash "${SCRIPT}" theme lucent-dark 2>/dev/null; rc=$?
{ [[ ${rc} -eq 0 ]] && grep -q '^plasma-apply-lookandfeel -a org.novrin.lucent-dark.desktop$' "${LOG}" \
    && ! grep -q -e plasma-changeicons -e '--group Icons' "${LOG}"; }
result "theme lucent-dark with icons auto keeps the look's own icons (NovrinGoldenGate-Dark), no override" $?
bash "${SCRIPT}" theme glass-navy 2>/dev/null
# R48-1: a Lucent look picked in System Settings > Global Theme never runs "theme": the
# style-sync run that follows every look change (sync-style) snapshots, applies and restores.
lucent_kwrc() {  # kwinrc as Lucent leaves it, Glass 60
    printf '[Effect-blur]\nBlurStrength=10\n\n[Round-Corners]\nSize=16\nInactiveCornerRadius=16\n\n[org.kde.kdecoration2]\nButtonsOnLeft=\nButtonsOnRight=IAX\n\n[Plugins]\ndiminactiveEnabled=true\n\n[Effect-diminactive]\nStrength=18\nDimPanels=false\nDimDesktop=false\nDimKeepAbove=false\nDimByGroup=true\n' > "${KWRC}"
}
sync_quiet() { rm -f "${WORK}/run/novrin-shell-restart" "${WORK}/run/novrin-style-bounce"; printf '%s' "$1" > "${WORK}/kvtheme"; bash "${SCRIPT}" sync-style 2>/dev/null; }
rm -f "${NRC}" "${SNAP}"; rm -rf "${KVU}/NovrinLucent" "${KVU}/NovrinLucentDark"
printf '[Effect-blur]\nBlurStrength=8\n\n[Round-Corners]\nSize=14\n' > "${KWRC}"
printf 'org.novrin.lucent-dark.desktop' > "${WORK}/lnf"; : > "${LOG}"
sync_quiet NovrinLucentDark
{ [[ "$(section "${SNAP}" Values | LC_ALL=C sort | tr '\n' ' ')" == "Effect-blur/BlurStrength=8 Round-Corners/Size=14 " ]] \
    && grep -qx 'kwriteconfig6 --file kwinrc --group Plugins --key diminactiveEnabled true' "${LOG}" \
    && grep -qx 'kwriteconfig6 --file kwinrc --group org.kde.kdecoration2 --key ButtonsOnRight IAX' "${LOG}" \
    && grep -qx 'kwriteconfig6 --file kwinrc --group Effect-blur --key BlurStrength 10' "${LOG}" \
    && grep -qx 'qdbus-qt6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect diminactive' "${LOG}" \
    && kv_has NovrinLucentDark 13 21; }
result "sync-style after Lucent Dark from System Settings: snapshots, then dimming, blur, buttons and Glass are applied" $?
lucent_kwrc; : > "${LOG}"
sync_quiet NovrinLucentDark
! grep -q -e '--file kwinrc' -e plasma-changeicons -e loadEffect "${LOG}"
result "sync-style with Lucent already in place writes nothing (plasma-changeicons would start it again)" $?
printf '[Lucent]\nIcons=tinted\n' > "${NRC}"; printf '[Icons]\nTheme=NovrinGoldenGate-Dark\n' > "${WORK}/home/.config/kdeglobals"; : > "${LOG}"
sync_quiet NovrinLucentDark
grep -qx 'plasma-changeicons NovrinGoldenGate-Tinted' "${LOG}"
result "sync-style on Lucent applies the stored icon mode the look package does not carry" $?
printf '[Icons]\nTheme=NovrinGoldenGate-Tinted\n' > "${WORK}/home/.config/kdeglobals"; : > "${LOG}"
sync_quiet NovrinLucentDark
! grep -q plasma-changeicons "${LOG}"; result "sync-style leaves an icon mode already in place alone" $?
rm -f "${WORK}/home/.config/kdeglobals" "${NRC}"
printf 'org.novrin.dawn.desktop' > "${WORK}/lnf"; : > "${LOG}"
sync_quiet NovrinDawn
{ [[ ! -e "${SNAP}" ]] && grep -qx 'kwriteconfig6 --file kwinrc --group Round-Corners --key Size 14' "${LOG}" \
    && grep -qx 'kwriteconfig6 --file kwinrc --group Plugins --key diminactiveEnabled --delete' "${LOG}" \
    && [[ ! -e "${KVU}/NovrinLucentDark/NovrinLucentDark.kvconfig" ]]; }
result "sync-style after leaving Lucent in System Settings restores the snapshot and drops it" $?

unset NOVRIN_CHANGEICONS
rm -f "${NRC}" "${SNAP}" "${KWRC}" "${WORK}/kvtheme" "${WORK}/run/novrin-style-sync.dirty" "${WORK}/run/novrin-shell-restart"; rm -rf "${KVU}"
unset XDG_STATE_HOME NOVRIN_KVANTUM_DIR

for t in nmcli wpctl qdbus-qt6 kreadconfig6 kdeconnect-cli; do fake "$t" <<< 'sleep 30'; done
start=$(date +%s); bash "${SCRIPT}" status >/dev/null; took=$(( $(date +%s) - start ))
if [[ ${took} -le 8 ]]; then ok=0; else ok=1; fi
result "status returns within 8 s even when every service hangs (${took} s)" "${ok}"

# Release seven: a look change restarts the KDE portal so open file pickers take the new colours.
: > "${LOG}"; bash "${SCRIPT}" theme dawn >/dev/null 2>&1
grep -q '^systemctl --user try-restart plasma-xdg-desktop-portal-kde.service' "${LOG}"
result "theme: restarts the desktop portal so open dialogs follow the look" $?

wait "${during_pid}"; rc=$?
{ [[ ${rc} -eq 0 ]] && [[ "$(cat "${WORK}/iso-during/kvtheme")" == NovrinEmberDark ]] \
    && [[ "$(grep -c "${RESTART}" "${WORK}/iso-during/calls.log")" == 2 ]]; }
result "sync-style: a look chosen while the shell restarts is synced after it (Kvantum on the last look)" $?
wait "${clamp_pid}"; rc=$?; took=$(( $(date +%s) - clamp_start ))
{ [[ ${rc} -eq 0 ]] && grep -q "${RESTART}" "${WORK}/iso-clamp/calls.log"; }
result "sync-style: a restart stamp in the future waits 30 s at most, then restarts (${took} s)" $?

echo "novrin-quick: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
