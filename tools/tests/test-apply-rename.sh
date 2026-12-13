#!/usr/bin/env bash
# Rename tool (tools/rebrand/apply-rename.py) and the brand guard it shares tools/rebrand/brandlib.py with,
# run against throwaway git repos. The real tree is never touched. Usage: bash tools/tests/test-apply-rename.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "${HERE}/../.." && pwd)"
TOOL="${ROOT}/tools/rebrand/apply-rename.py"
LIB="${ROOT}/tools/rebrand/brandlib.py"
# No GIT_* from a hook or the caller may point git at another repository.
while IFS= read -r v; do unset "${v}"; done < <(compgen -e | grep '^GIT_')
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
g() { git -c user.name=t -c user.email=t@t -c core.hooksPath=/dev/null -c commit.gpgsign=false "$@"; }

make_fixture() {  # make_fixture DIR: a small committed repo shaped like the real one
    local d="$1"
    mkdir -p "${d}"
    g -C "${d}" init -q || return 1
    # Never write unless git sees exactly this temp directory as the repository.
    [[ "$(g -C "${d}" rev-parse --show-toplevel)" == "${d}" && "${d}" == "${WORK}"/* ]] || {
        echo "FAIL fixture repo ${d} is not its own repository inside ${WORK}"; exit 1; }
    mkdir -p "${d}/tools" "${d}/plasma-updates" "${d}/kconf_update" "${d}/runtime/bin" "${d}/icons/aevora-mac" \
        "${d}/docs" "${d}/art" "${d}/notes"
    cat > "${d}/tools/brand-allowlist.txt" <<'EOT'
# frozen
plasma-updates/aevora-2026-12-dock.js
kconf_update/aevora-motion-shortcuts.upd
kconf_update/aevora-motion-shortcuts.py
kconf_update/aevora-echo-native-launcher.py
kconf_update/aevora-echo-android-cleanup.py
# end frozen

# frozen ids
kconf_update/aevora-motion-shortcuts.upd Id=aevora-2026-12-meta-tab-overview-2
# end frozen ids

docs/HISTORY.md
icons/aevora-mac/LEGACY-aevora.txt
tools/brand-allowlist.txt
EOT
    printf '// Aevora dock\nvar id = "org.aevora.dock";\n' > "${d}/plasma-updates/aevora-2026-12-dock.js"
    printf '# Aevora R5-motion: Meta+Tab opens Overview.\nVersion=6\nId=aevora-2026-12-meta-tab-overview-2\nScript=aevora-motion-shortcuts.py,python3\n' \
        > "${d}/kconf_update/aevora-motion-shortcuts.upd"
    printf 'STATE = "~/.local/state/aevora"\n' > "${d}/kconf_update/aevora-motion-shortcuts.py"
    printf 'pass\n' > "${d}/kconf_update/aevora-echo-native-launcher.py"
    printf 'pass\n' > "${d}/kconf_update/aevora-echo-android-cleanup.py"
    cat > "${d}/build.sh" <<'EOT'
put "${RUNTIME}/kconf_update/aevora-motion-shortcuts.py" /usr/share/kconf_update/aevora-motion-shortcuts.py
put "${RUNTIME}/bin/aevora-quick" /usr/bin/aevora-quick
test -s "${U}/aevora-2026-12-dock.js" && echo aevora-2026-12-meta-tab-overview-2
for f in aevora-echo-native-launcher aevora-echo-android-cleanup; do put ${f}.upd; done
EOT
    printf 'DOCK=org.aevora.dock\nLOOK=AevoraDawn\nAEVORA_DOCK_TO=bottom\n' > "${d}/config.sh"
    printf '#!/bin/sh\necho aevora-quick\n' > "${d}/runtime/bin/aevora-quick"
    printf '<svg><title>Aevora</title></svg>\n' > "${d}/icons/aevora-mac/aevora.svg"
    printf 'aevora stays here\n' > "${d}/icons/aevora-mac/LEGACY-aevora.txt"
    printf 'Aevora was the old name.\n' > "${d}/docs/HISTORY.md"
    printf '\x89PNG\r\n\x1a\n\x00\x00aevora\x00Aevora\n' > "${d}/art/aevora-logo.png"
    printf '\x89PNG\r\n\x1a\n\x00\x00aevora\x00\n' > "${d}/art/plain.png"
    printf 'aevora\n' > "${d}/notes/a:b aevora ü.txt"
    g -C "${d}" add -A && g -C "${d}" commit -qm fixture
}
snapshot() {  # snapshot DIR: index, status and every file's bytes
    (cd "$1" && g ls-files -s -z | sha256sum && g status --porcelain -z | sha256sum \
        && find . -path ./.git -prune -o -type f -print0 | sort -z | xargs -0 sha256sum)
}
guard() { python3 -I "${LIB}" check "$1"; }

# --- the guard before the rename ---
F="${WORK}/guard"
make_fixture "${F}"
out="$(guard "${F}")"; st=$?
result "guard fails on a tree with aevora left" "$(( st == 1 ? 0 : 1 ))"
grep -qxF 'aevora left: art/aevora-logo.png' <<< "${out}"; result "guard reports a binary file's path" $?
! grep -qF 'art/plain.png' <<< "${out}"; result "guard skips a binary file's contents" $?
grep -qxF 'aevora left: notes/a:b aevora ü.txt' <<< "${out}" \
    && grep -qxF 'aevora left: notes/a:b aevora ü.txt:1' <<< "${out}"
result "guard reads paths with ':' and non-ASCII whole" $?
! grep -qE '^aevora left: build\.sh:(1|3|4)$' <<< "${out}" && grep -qxF 'aevora left: build.sh:2' <<< "${out}"
result "guard ignores aevora inside protected tokens only" $?
grep -qxF 'aevora left: plasma-updates/aevora-2026-12-dock.js:1' <<< "${out}" \
    && ! grep -qxF 'aevora left: plasma-updates/aevora-2026-12-dock.js' <<< "${out}"
result "guard: a frozen file's name is exempt, its contents are not" $?
grep -qxF 'aevora left: kconf_update/aevora-motion-shortcuts.upd:1' <<< "${out}" \
    && ! grep -qE '^aevora left: kconf_update/aevora-motion-shortcuts\.upd:(3|4)$' <<< "${out}"
result "guard skips the frozen Id= and Script= lines" $?
! grep -qE 'docs/HISTORY|LEGACY' <<< "${out}"; result "guard skips allowlisted files" $?
grep -qxF 'brand: 15 left' <<< "${out}"; result "guard counts every hit (brand: 15 left)" $?

# --- dry run ---
D="${WORK}/dry"
make_fixture "${D}"
before="$(snapshot "${D}")"
dry="$(python3 -I "${TOOL}" --dry-run "${D}")"; st=$?
result "dry run exits 0" "${st}"
[[ "$(snapshot "${D}")" == "${before}" ]]; result "--dry-run changes nothing" $?
grep -qxF 'renamed 4 paths, rewrote 8 files' <<< "${dry}"; result "dry run reports what it would do" $?

# --- the rename ---
R="${WORK}/real"
make_fixture "${R}"
cp "${R}/art/aevora-logo.png" "${WORK}/logo.orig"
cp "${R}/art/plain.png" "${WORK}/plain.orig"
run="$(python3 -I "${TOOL}" "${R}")"; st=$?
result "apply-rename exits 0" "${st}"
grep -qxF 'renamed 4 paths, rewrote 8 files' <<< "${run}"; result "prints renamed N paths, rewrote M files" $?
grep -qxF 'DOCK=org.novrin.dock' "${R}/config.sh"; result "org.aevora.dock becomes org.novrin.dock" $?
grep -qxF 'LOOK=NovrinDawn' "${R}/config.sh"; result "AevoraDawn becomes NovrinDawn" $?
grep -qxF 'NOVRIN_DOCK_TO=bottom' "${R}/config.sh"; result "AEVORA_DOCK_TO becomes NOVRIN_DOCK_TO" $?
tracked="$(g -C "${R}" -c core.quotePath=false ls-files)"
[[ ! -e "${R}/runtime/bin/aevora-quick" ]] && grep -qxF 'runtime/bin/novrin-quick' <<< "${tracked}" \
    && grep -qxF 'echo novrin-quick' "${R}/runtime/bin/novrin-quick"
result "runtime/bin/aevora-quick becomes runtime/bin/novrin-quick" $?
grep -qxF 'icons/novrin-mac/novrin.svg' <<< "${tracked}" && [[ -f "${R}/icons/novrin-mac/novrin.svg" ]] \
    && [[ ! -e "${R}/icons/aevora-mac/aevora.svg" ]]
result "icons/aevora-mac/aevora.svg becomes icons/novrin-mac/novrin.svg" $?
grep -qxF 'icons/aevora-mac/LEGACY-aevora.txt' <<< "${tracked}" && grep -qxF 'aevora stays here' "${R}/icons/aevora-mac/LEGACY-aevora.txt" \
    && grep -qxF 'Aevora was the old name.' "${R}/docs/HISTORY.md"
result "allowlisted files keep their names and contents" $?
grep -qxF 'plasma-updates/aevora-2026-12-dock.js' <<< "${tracked}" \
    && grep -qxF '// Novrin dock' "${R}/plasma-updates/aevora-2026-12-dock.js" \
    && grep -qxF 'var id = "org.novrin.dock";' "${R}/plasma-updates/aevora-2026-12-dock.js"
result "frozen aevora-2026-12-dock.js keeps its name, its contents are rewritten" $?
cmp -s "${WORK}/logo.orig" "${R}/art/novrin-logo.png" && cmp -s "${WORK}/plain.orig" "${R}/art/plain.png"
result "PNGs are byte-identical (a binary's path is still renamed)" $?
grep -qxF 'notes/a:b novrin ü.txt' <<< "${tracked}" && grep -qxF 'novrin' "${R}/notes/a:b novrin ü.txt"
result "paths with ':' and non-ASCII are renamed" $?
# shellcheck disable=SC2016  # the ${...} are literal text expected in build.sh
[[ "$(sed -n 1p "${R}/build.sh")" == 'put "${RUNTIME}/kconf_update/aevora-motion-shortcuts.py" /usr/share/kconf_update/aevora-motion-shortcuts.py' ]] \
    && [[ "$(sed -n 2p "${R}/build.sh")" == 'put "${RUNTIME}/bin/novrin-quick" /usr/bin/novrin-quick' ]] \
    && [[ "$(sed -n 3p "${R}/build.sh")" == 'test -s "${U}/aevora-2026-12-dock.js" && echo aevora-2026-12-meta-tab-overview-2' ]]
result "protected tokens stay intact in build.sh put lines, the rest is renamed" $?
# shellcheck disable=SC2016  # literal ${f} expected in build.sh
[[ "$(sed -n 4p "${R}/build.sh")" == 'for f in aevora-echo-native-launcher aevora-echo-android-cleanup; do put ${f}.upd; done' ]]
result "frozen stems stay intact in a build.sh loop that appends .upd" $?
[[ "$(cat "${R}/kconf_update/aevora-motion-shortcuts.upd")" == \
    "$(printf '# Novrin R5-motion: Meta+Tab opens Overview.\nVersion=6\nId=aevora-2026-12-meta-tab-overview-2\nScript=aevora-motion-shortcuts.py,python3')" ]]
result "frozen .upd keeps its Id= and Script= lines, other lines are renamed" $?
grep -qxF 'STATE = "~/.local/state/novrin"' "${R}/kconf_update/aevora-motion-shortcuts.py"
result "frozen .py contents are rewritten" $?

# --- the guard after the rename ---
out="$(guard "${R}")"; st=$?
[[ "${st}" -eq 0 ]] && grep -qxF 'brand: 0 left' <<< "${out}"; result "guard passes on the renamed tree" $?
sed -i 's/^Id=aevora-2026-12-meta-tab-overview-2$/Id=novrin-2026-12-meta-tab-overview-2/' "${R}/kconf_update/aevora-motion-shortcuts.upd"
out="$(guard "${R}")"; st=$?
[[ "${st}" -eq 1 ]] && grep -qxF 'FAIL frozen id changed: kconf_update/aevora-motion-shortcuts.upd' <<< "${out}"
result "guard reports a changed frozen Id" $?
sed -i 's/^Id=novrin-2026-12-meta-tab-overview-2$/Id=aevora-2026-12-meta-tab-overview-2/' "${R}/kconf_update/aevora-motion-shortcuts.upd"
g -C "${R}" rm -q --cached plasma-updates/aevora-2026-12-dock.js
out="$(guard "${R}")"; st=$?
[[ "${st}" -eq 1 ]] && grep -qxF 'FAIL frozen name missing: plasma-updates/aevora-2026-12-dock.js' <<< "${out}"
result "guard reports a missing frozen name" $?

echo "apply-rename: ${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
