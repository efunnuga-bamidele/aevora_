#!/usr/bin/env bash
# Acceptance cases for tools/bump-app.sh: it moves one app's pin in apps.lock
# (version, url, sha256 of the downloaded RPM) and refreshes its files-expected
# copy. Runs against stand-ins; nothing touches the network or the real lock.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tool="${here}/../bump-app.sh"

# The tool honours its stand-ins only for non-root users.
if [[ "${EUID}" -eq 0 ]]; then
    echo "FAIL  must not run as root (the stand-ins are ignored for root)"
    echo "bump-app: 0 passed, 1 failed"
    exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

passed=0
failed=0

check() { # check <name> <true|false>
    if [[ "$2" == "true" ]]; then
        passed=$((passed + 1)); echo "ok    $1"
    else
        failed=$((failed + 1)); echo "FAIL  $1"
    fi
}

# Fixtures: the "release" bytes and the new files-expected text.
printf 'pretend rpm bytes for the bump test\n' > "${work}/fixture.rpm"
printf '0755 /usr/bin/novrin-vpn\n0644 /usr/share/novrin-vpn/new-file\n' > "${work}/fixture.files"
want_sha="$(sha256sum "${work}/fixture.rpm" | cut -d' ' -f1)"

# Fake fetch: `fetch URL OUTFILE`, logs the URL, copies fixture bytes.
cat > "${work}/fetch" <<'FETCH'
#!/usr/bin/env bash
printf '%s\n' "$1" >> "${FAKE_LOG}"
[[ -z "${FAKE_FAIL:-}" ]] || exit 22
case "$1" in *files-expected.txt) [[ -z "${FAKE_FAIL_FILES:-}" ]] || exit 22 ;; esac
case "$1" in
    *.rpm) cp "${FAKE_RPM}" "$2" ;;
    *files-expected.txt) cp "${FAKE_FILES}" "$2" ;;
    *) exit 22 ;;
esac
FETCH
chmod +x "${work}/fetch"

HEADER='# header line one
# header line two'
LINE_VPN='novrin-vpn 1.0.0 https://example.invalid/v1.0.0/novrin-vpn-1.0.0-1.noarch.rpm aaaa'
LINE_SHIELD='novrin-shield 1.0.0 https://example.invalid/v1.0.0/novrin-shield-1.0.0-1.noarch.rpm bbbb'

# fresh: new lock, files dir and log for one case; sets lock, files, log.
fresh() {
    local d="${work}/$1"
    mkdir -p "${d}/files"
    lock="${d}/apps.lock"
    files="${d}/files"
    log="${d}/fetch.log"
    : > "${log}"
    printf '%s\n%s\n%s\n' "${HEADER}" "${LINE_VPN}" "${LINE_SHIELD}" > "${lock}"
    printf 'old list\n' > "${files}/novrin-vpn.files-expected"
    printf 'old shield list\n' > "${files}/novrin-shield.files-expected"
    cp "${lock}" "${d}/lock.before"
    before="${d}/lock.before"
}

bump() { # bump <args...>; sets rc, out, err
    out="$(NOVRIN_BUMP_LOCK="${lock}" NOVRIN_BUMP_FILES_DIR="${files}" NOVRIN_BUMP_FETCH="${work}/fetch" \
        FAKE_LOG="${log}" FAKE_RPM="${work}/fixture.rpm" FAKE_FILES="${work}/fixture.files" \
        bash "${tool}" "$@" 2> "${work}/err")"
    rc=$?
    err="$(cat "${work}/err")"
}

url_new='https://github.com/efunnuga-bamidele/novrin-vpn/releases/download/v1.2.3/novrin-vpn-1.2.3-1.noarch.rpm'

# 1. Updates the named line.
fresh updates
bump novrin-vpn 1.2.3
if [[ "${rc}" -eq 0 ]]; then ok=true; else ok=false; fi
check "exits 0 on a good bump" "${ok}"
if grep -qxF "novrin-vpn 1.2.3 ${url_new} ${want_sha}" "${lock}"; then ok=true; else ok=false; fi
check "updates the named line with the new version, url and real sha256" "${ok}"

# 2. Leaves everything else byte-identical.
if [[ "$(sed -n '1,2p' "${lock}")" == "${HEADER}" && "$(sed -n '4p' "${lock}")" == "${LINE_SHIELD}" && "$(wc -l < "${lock}")" -eq 4 ]]; then ok=true; else ok=false; fi
check "leaves the header and the other app's line unchanged" "${ok}"

# 3. Refreshes the files-expected copy (and only that app's).
if cmp -s "${files}/novrin-vpn.files-expected" "${work}/fixture.files" && [[ "$(cat "${files}/novrin-shield.files-expected")" == "old shield list" ]]; then ok=true; else ok=false; fi
check "refreshes the app's files-expected copy only" "${ok}"

# 3b. Fetches the right URLs.
if grep -qxF "${url_new}" "${log}" && grep -qxF 'https://raw.githubusercontent.com/efunnuga-bamidele/novrin-vpn/v1.2.3/packaging/files-expected.txt' "${log}"; then ok=true; else ok=false; fi
check "fetches the release RPM and the tagged files-expected.txt" "${ok}"

# 3c. Says what changed.
if [[ "${out}" == *"1.0.0"* && "${out}" == *"1.2.3"* && "${out}" == *"${want_sha}"* ]]; then ok=true; else ok=false; fi
check "prints what changed" "${ok}"

# 4. Unknown name.
fresh unknown
bump novrin-nope 1.2.3
if [[ "${rc}" -eq 2 && -n "${err}" ]] && cmp -s "${lock}" "${before}" && [[ ! -s "${log}" ]]; then ok=true; else ok=false; fi
check "unknown name: exit 2, message, lock unchanged, nothing fetched" "${ok}"

# 5. Bad versions.
for v in 1.2 v1.2.3 1.2.3.4 1.2.x ""; do
    fresh "badver-${v:-empty}"
    bump novrin-vpn "${v}"
    if [[ "${rc}" -eq 2 ]] && cmp -s "${lock}" "${before}" && [[ ! -s "${log}" ]]; then ok=true; else ok=false; fi
    check "bad version '${v}': exit 2, lock unchanged" "${ok}"
done

# 5b. Usage errors.
fresh usage
bump novrin-vpn
if [[ "${rc}" -eq 2 ]]; then ok=true; else ok=false; fi
check "missing argument: exit 2" "${ok}"

# 6. Failed download.
fresh dlfail
FAKE_FAIL=1 bump novrin-vpn 1.2.3
if [[ "${rc}" -ne 0 && "${rc}" -ne 2 ]] && cmp -s "${lock}" "${before}" && [[ "$(cat "${files}/novrin-vpn.files-expected")" == "old list" ]]; then ok=true; else ok=false; fi
check "failed download: non-zero, lock and files-expected unchanged" "${ok}"

# 7. The lock keeps its mode.
fresh mode
chmod 0644 "${lock}"
bump novrin-vpn 1.2.3
if [[ "${rc}" -eq 0 && "$(stat -c %a "${lock}")" == 644 ]]; then ok=true; else ok=false; fi
check "lock mode 0644 is kept after a bump" "${ok}"

# 8. A name that is only a name after awk reads its escapes is refused.
fresh escname
bump 'novrin\055vpn' 1.2.3
if [[ "${rc}" -eq 2 && -n "${err}" ]] && cmp -s "${lock}" "${before}" && [[ ! -s "${log}" ]] \
    && [[ "$(cat "${files}/novrin-vpn.files-expected")" == "old list" ]]; then ok=true; else ok=false; fi
check "name with an escape (novrin\\055vpn): exit 2, lock and files-expected unchanged" "${ok}"

# 9. Only the files-expected download fails: nothing is written.
fresh filesfail
FAKE_FAIL_FILES=1 bump novrin-vpn 1.2.3
if [[ "${rc}" -ne 0 && "${rc}" -ne 2 ]] && cmp -s "${lock}" "${before}" && [[ "$(cat "${files}/novrin-vpn.files-expected")" == "old list" ]] \
    && [[ "$(find "$(dirname "${lock}")" -type f | wc -l)" -eq 5 ]]; then ok=true; else ok=false; fi
check "files-expected download fails alone: non-zero, lock and copy unchanged, no temp files left" "${ok}"

echo "bump-app: ${passed} passed, ${failed} failed"
[[ "${failed}" -eq 0 ]]
