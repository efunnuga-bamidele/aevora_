#!/usr/bin/env bash
# The Novrin Server Manual stays complete and current, without pandoc: every app in apps.tsv has a
# section in the server docs, docs/server/manual.sources.sha256 matches the sources (so the committed
# PDF is not stale), and no source line looks like a secret. The PDF itself is built by
# tools/build-server-manual.sh (the server-manual job in CI).
# Usage: bash tools/tests/test-server-manual.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "${HERE}/../.." && pwd)"
BUILD="${ROOT}/tools/build-server-manual.sh"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
bad() { echo "     $*"; }  # one offending item, printed above its FAIL line

# --- every app has a page -------------------------------------------------------------------------
gen=0; bash "${BUILD}" --generate "${WORK}/gen" 2>"${WORK}/gen.err" || gen=1
[[ "${gen}" -eq 0 ]] || while IFS= read -r l; do bad "${l}"; done < "${WORK}/gen.err"
result "every app in apps.tsv has a section in the server docs" "${gen}"

# An app without a page fails generation, naming it.
cp "${ROOT}/desktop/shell/runtime/server/apps.tsv" "${WORK}/apps.tsv"
printf 'zzfakeapp\tZz Fake App\tcore\toff\t~1 MB\t8999\t13999\tnovrin-zzfakeapp.service\t-\tNot a real app\n' >> "${WORK}/apps.tsv"
r=1; if ! NOVRIN_CATALOG="${WORK}/apps.tsv" bash "${BUILD}" --generate "${WORK}/fake" 2>"${WORK}/fake.err"; then
    grep -qx 'no documentation for zzfakeapp' "${WORK}/fake.err" && r=0
fi
result "an app with no section fails the build, naming the app" "${r}"

# --- the committed PDF is current -----------------------------------------------------------------
r=1
if [[ "${gen}" -eq 0 ]]; then
    bash "${BUILD}" --hashes "${WORK}/gen" > "${WORK}/now.sha256" &&
        diff -u "${ROOT}/docs/server/manual.sources.sha256" "${WORK}/now.sha256" > "${WORK}/hash.diff" && r=0
    if [[ "${r}" -ne 0 ]]; then
        grep -E '^[-+][0-9a-f]' "${WORK}/hash.diff" | sed 's/^[-+][0-9a-f]* *//' | sort -u | while IFS= read -r f; do bad "changed ${f}"; done
        bad "the manual is stale, run tools/build-server-manual.sh and commit the PDF and the hashes"
    fi
fi
[[ -f "${ROOT}/docs/server/Novrin-Server-Manual.pdf" ]] || { r=1; bad "docs/server/Novrin-Server-Manual.pdf is missing"; }
result "docs/server/manual.sources.sha256 matches the sources (run tools/build-server-manual.sh)" "${r}"

# --- no secrets -----------------------------------------------------------------------------------
# A long base64 or hex value right after PASSWORD=, TOKEN= or KEY= (any prefix). Placeholders such
# as <token>, ${VAR} or $(command) do not match.
r=0
while IFS= read -r rel; do
    while IFS= read -r hit; do r=1; bad "${rel} line ${hit%%:*}"; done \
        < <(grep -nEi '(PASSWORD|TOKEN|KEY)=["'"'"']?[A-Za-z0-9+/_=-]{20,}' "${ROOT}/${rel}")
done < <(bash "${BUILD}" --sources)
for g in apps-reference.md commands.md; do
    [[ -f "${WORK}/gen/${g}" ]] || continue
    while IFS= read -r hit; do r=1; bad "generated ${g} line ${hit%%:*}"; done \
        < <(grep -nEi '(PASSWORD|TOKEN|KEY)=["'"'"']?[A-Za-z0-9+/_=-]{20,}' "${WORK}/gen/${g}")
done
result "no line of the manual's sources looks like a secret" "${r}"

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
