#!/usr/bin/env bash
# Brand guard: no "aevora" (any case) in tracked file contents or paths outside tools/brand-allowlist.txt,
# and every frozen update-script name is still present. Usage: bash tools/tests/test-brand-name.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "${HERE}/../.." && pwd)"
ALLOW="${ROOT}/tools/brand-allowlist.txt"
cd "${ROOT}" || exit 1

globs=()
frozen=()
in_frozen=0
while IFS= read -r line || [[ -n "${line}" ]]; do
    case "${line}" in
        "# frozen"*) in_frozen=1; continue ;;
        "# end frozen"*) in_frozen=0; continue ;;
        ''|'#'*) continue ;;
    esac
    if [[ "${in_frozen}" -eq 1 ]]; then frozen+=("${line}")   # exempts the path only
    else globs+=("${line}"); fi                               # exempts path and content
done < "${ALLOW}"

allowed() {  # allowed PATH GLOBS...: true when a glob matches the full path ("*" crosses "/", as in fnmatch)
    local g p="$1"; shift
    for g in "$@"; do
        # shellcheck disable=SC2254  # the glob is meant to be a pattern
        case "${p}" in $g) return 0 ;; esac
    done
    return 1
}

fail=0
tracked="$(git ls-files)"

missing=0
for f in "${frozen[@]}"; do
    if ! grep -Fxq -- "${f}" <<< "${tracked}"; then
        echo "FAIL frozen name missing: ${f}"; missing=$((missing+1))
    fi
done
[[ "${#frozen[@]}" -gt 0 ]] || { echo "FAIL no frozen names listed in ${ALLOW}"; missing=$((missing+1)); }
[[ "${missing}" -eq 0 ]] && echo "ok   frozen update-script names present (${#frozen[@]})"
fail=$((fail+missing))

left=0
while IFS= read -r p; do
    allowed "${p}" "${globs[@]}" "${frozen[@]}" && continue
    echo "aevora left: ${p}"; left=$((left+1))
done < <(grep -i aevora <<< "${tracked}")
while IFS=: read -r p n _; do
    allowed "${p}" "${globs[@]}" && continue
    echo "aevora left: ${p}:${n}"; left=$((left+1))
done < <(git grep -Iin --no-color -e aevora)

echo "brand: ${left} left"
fail=$((fail+left))
[[ "${fail}" -eq 0 ]]
