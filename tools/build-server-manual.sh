#!/usr/bin/env bash
# Builds the Novrin Server Manual, docs/server/Novrin-Server-Manual.pdf, from the docs that ship in
# the image (desktop/shell/runtime/server/docs, its README, docs/EDITIONS.md) in the order
# docs/server/manual.md gives, plus two chapters generated here: the App reference (one section per
# app in apps.tsv) and the Command reference (novrin-server help and the commands.d usage lines).
# An app with no section in the server docs fails the build with "no documentation for <id>".
#
# Usage:
#   bash tools/build-server-manual.sh                the PDF and docs/server/manual.sources.sha256
#                                                    (needs pandoc and weasyprint)
#   bash tools/build-server-manual.sh --generate DIR only the generated chapters, into DIR (no pandoc)
#   bash tools/build-server-manual.sh --hashes DIR   the sha256 lines of the sources, with the
#                                                    generated chapters read from DIR
#   bash tools/build-server-manual.sh --sources      the source files, one per line
# Environment: NOVRIN_CATALOG (another apps.tsv, for tests), PANDOC and WEASYPRINT (the programs).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRV_REL=desktop/shell/runtime/server
SRV="${ROOT}/${SRV_REL}"
CATALOG="${NOVRIN_CATALOG:-${SRV}/apps.tsv}"
OUT_REL=docs/server
MANUAL_REL="${OUT_REL}/manual.md"
GENERATED=(apps-reference.md commands.md)
PANDOC="${PANDOC:-pandoc}"
WEASYPRINT="${WEASYPRINT:-weasyprint}"
declare -A ANCHOR=()  # "<file>:<line>" of a heading that documents an app -> the anchor it gets

die() { echo "build-server-manual: $*" >&2; exit 1; }

includes() {  # the manual's include lines, as "<path> <shift>" (shift may be empty)
    sed -nE 's/^<!-- include: ([^ ]+)( shift=([0-9]))? -->$/\1 \3/p' "${ROOT}/${MANUAL_REL}"
}
is_generated() { local g; for g in "${GENERATED[@]}"; do [[ "$1" == "${OUT_REL}/${g}" ]] && return 0; done; return 1; }
server_docs() {  # the included server docs, in the manual's order: the places an app's section may be
    local rel _s
    while read -r rel _s; do [[ "${rel}" == "${SRV_REL}/docs/"* ]] && echo "${rel}"; done < <(includes)
}

headings() {  # headings FILE: "<line>\t<heading>" for each heading outside fenced code blocks
    awk '/^(```|~~~)/ { f = !f; next } !f && /^#{1,6} / { print NR "\t" $0 }' "$1"
}
find_doc() {  # find_doc ID NAME: "<file>\t<line>\t<heading>" of the section that documents the app
    # A heading that starts with the app's name (without its "(...)") or id wins; else one that
    # contains either. The first in the manual's order wins in each pass.
    local id="$1" short="${2%% (*}" pass rel hit
    short="${short,,}"
    for pass in start any; do
        for rel in "${DOCS[@]}"; do
            hit="$(headings "${ROOT}/${rel}" | awk -F'\t' -v id="${id}" -v s="${short}" -v pass="${pass}" '{
                t = tolower($2); sub(/^#+ +/, "", t)
                if (pass == "start")
                    ok = (index(t, s) == 1) || (index(t, id) == 1 && substr(t, length(id) + 1, 1) !~ /[a-z0-9]/)
                else
                    ok = (index(t, s) > 0) || (t ~ ("(^|[^a-z0-9])" id "([^a-z0-9]|$)"))
                if (ok) { print; exit }
            }')"
            if [[ -n "${hit}" ]]; then printf '%s\t%s\n' "${rel}" "${hit}"; return 0; fi
        done
    done
    return 1
}
heading_text() { local t="${1#"${1%%[!#]*}"}"; t="${t# }"; t="${t%% \{#*}"; printf '%s' "${t}"; }
chapter_of() { headings "$1" | awk -F'\t' '$2 ~ /^# / { sub(/^# +/, "", $2); sub(/ *\{#.*$/, "", $2); print $2; exit }'; }
md() { local s="${1//\~/\\~}"; printf '%s' "${s//|/\\|}"; }  # a catalog value, safe in a table cell

address_and_port() {  # sets ADDR and PORT for one catalog row, the way novrin-server's url_of does
    local n='<host>.local'
    ADDR="" PORT="-"
    case "${A_PORT}" in
        -) ;;
        public) ADDR='https://<your public name>/'; PORT="443 on your public name (through Caddy)" ;;
        443) ADDR="https://${n}/"; PORT="443 (HTTPS through Caddy)" ;;
        direct:9090) ADDR="https://${n}:9090/"; PORT="9090 (direct)" ;;
        direct:445) ADDR="smb://${n}/novrin"; PORT="445 (direct)" ;;
        direct:1883) ADDR="mqtt://${n}:1883"; PORT="1883 (direct)" ;;
        direct:21116) ADDR="${n} (RustDesk ID server)"; PORT="21116 (direct)" ;;
        direct:51820) PORT="51820 (direct)" ;;
        direct:*) ADDR="http://${n}:${A_PORT#direct:}/"; PORT="${A_PORT#direct:} (direct)" ;;
        *) ADDR="https://${n}:${A_PORT}/"; PORT="${A_PORT} (HTTPS through Caddy)" ;;
    esac
    if [[ -z "${ADDR}" && "${A_INTERNAL}" == 127.0.0.1:* ]]; then
        ADDR="${A_INTERNAL} (this machine only)"; PORT="${A_INTERNAL#127.0.0.1:} (this machine only)"
    fi
}
is_container() {  # a novrin-* unit that is a quadlet, not a plain unit shipped in systemd/ (as the CLI)
    local u="${A_UNITS%%,*}"
    [[ "${u}" == novrin-*.service && ! -f "${SRV}/systemd/${u}" ]]
}

app_section() {  # one App reference section, from the A_* fields of a catalog row
    local id="${A_ID}" units="" deps="" d data hit rel line heading anchor chapter
    address_and_port
    for d in ${A_UNITS//,/ }; do units+="${units:+, }\`${d}\`"; done
    for d in ${A_DEPS//,/ }; do [[ "${d}" == - ]] || deps+="${deps:+, }[${d}](#app-${d})"; done
    if [[ "${A_UNITS%%,*}" == novrin-*.service ]]; then data="\`/var/lib/novrin-server/${id}\`"; else data="See its chapter"; fi
    hit="$(find_doc "${id}" "${A_NAME}")" || return 1
    IFS=$'\t' read -r rel line heading <<<"${hit}"
    if [[ "${heading}" =~ \{#([^}]+)\}[[:space:]]*$ ]]; then anchor="${BASH_REMATCH[1]}"
    elif [[ -n "${ANCHOR["${rel}:${line}"]:-}" ]]; then anchor="${ANCHOR["${rel}:${line}"]}"
    else anchor="doc-${id}"; ANCHOR["${rel}:${line}"]="${anchor}"; fi
    chapter="$(chapter_of "${ROOT}/${rel}")"

    printf '## %s {#app-%s}\n\n%s.\n\n' "$(md "${A_NAME}")" "${id}" "$(md "${A_DESC}")"
    echo "| Item | Value |"
    echo "|------|-------|"
    echo "| Id | \`${id}\` |"
    echo "| Default | $([[ "${A_DEFAULT}" == on ]] && echo "on (part of the core)" || echo off) |"
    echo "| Address | $([[ -n "${ADDR}" ]] && echo "\`${ADDR}\`" || echo -) |"
    echo "| Port | ${PORT} |"
    echo "| RAM | $(md "${A_RAM}") |"
    echo "| Units | ${units} |"
    echo "| Needs | ${deps:-nothing else} |"
    echo "| Data | ${data} |"
    echo
    echo "Turn it on and off:"
    echo
    echo "    novrin-server enable ${id}      # on now and after a restart$([[ -n "${deps}" ]] && echo ", its needs first")"
    echo "    novrin-server disable ${id}     # off; its data stays"
    if is_container; then
        echo "    novrin-server pin ${id}         # stay on the image Novrin Server shipped"
        echo "    novrin-server unpin ${id}       # follow its image tag (nightly updates)"
    fi
    echo
    case "${A_PORT}" in
        public) echo "Security: public on your public name, through Caddy." ;;
        direct:*) echo "Security: answers on port ${A_PORT#direct:} itself, not through Caddy." ;;
        -) if [[ "${A_INTERNAL}" == 127.0.0.1:* ]]; then echo "Security: reachable from this machine only."; fi ;;
        *) echo "Security: HTTPS through Caddy on the LAN and, with \`novrin-server remote on\`, the tailnet;" \
                "the app itself listens on 127.0.0.1 only. Not public unless you run \`novrin-server funnel on ${id}\`." ;;
    esac
    echo
    if [[ "${data}" == \`* ]]; then
        echo "Backup and restore: \`/var/lib/novrin-server/${id}\` is in the nightly backups;" \
             "\`sudo novrin-server restore ${id}\` shows what a restore brings back, and \`--yes\` does it."
        echo
    fi
    echo "First run, backup details and security: [$(heading_text "${heading}")](#${anchor}), in the chapter \"${chapter}\"."
    echo
}

apps_reference() {  # the App reference chapter, on stdout; returns 1 when an app has no documentation
    local missing=0
    echo "# App reference"
    echo
    echo "One section per app in the catalog (\`/usr/share/novrin-server/apps.tsv\`), in its order."
    echo "\`<host>\` is this machine's name; \`novrin-server list\` shows the real addresses."
    echo "Generated by \`tools/build-server-manual.sh\`; edit the catalog or the chapters, not this file."
    echo
    while IFS=$'\t' read -r A_ID A_NAME _cat A_DEFAULT A_RAM A_PORT A_INTERNAL A_UNITS A_DEPS A_DESC; do
        [[ "${A_ID}" == id || -z "${A_ID}" ]] && continue
        app_section || { echo "no documentation for ${A_ID}" >&2; missing=1; }
    done < "${CATALOG}"
    return "${missing}"
}

commands_reference() {  # the Command reference chapter, on stdout
    local root help
    root="$(mktemp -d)"
    # An empty NOVRIN_SERVER_ROOT: help must not pick up an installed copy's commands.d.
    help="$(NOVRIN_SERVER_ROOT="${root}" bash "${SRV}/bin/novrin-server" help 2>&1 || true)"
    rmdir "${root}"
    [[ "${help}" == novrin-server:* ]] || die "novrin-server help printed something unexpected"
    echo "# Command reference"
    echo
    echo "Every \`novrin-server\` command, as \`novrin-server help\` prints it. Commands that change"
    echo "something ask for the administrator password. Generated by \`tools/build-server-manual.sh\`."
    echo
    echo '```text'
    printf '%s\n' "${help}"
    echo '```'
    echo
    echo "## Commands added by features"
    echo
    echo "Each comes from a file in \`/usr/share/novrin-server/commands.d\`."
    echo
    echo '```text'
    local f
    for f in "${SRV}"/commands.d/*.sh; do sed -n 's/^#: \{0,1\}//p' "${f}"; done
    echo '```'
}

generate() {  # generate DIR: the generated chapters, into DIR
    local f rel
    for f in "${SRV}"/docs/*.md; do
        rel="${SRV_REL}/docs/${f##*/}"
        printf '%s\n' "${DOCS[@]}" | grep -qxF "${rel}" || die "${rel} is not included in ${MANUAL_REL}"
    done
    apps_reference > "$1/apps-reference.md" || die "every app needs a section in ${SRV_REL}/docs (a heading with its name or id)"
    commands_reference > "$1/commands.md"
}

sources() {  # every input of the manual, repository-relative, sorted
    local rel _s f
    {
        echo "${MANUAL_REL}"; echo "${OUT_REL}/manual.css"; echo tools/build-server-manual.sh
        echo "${SRV_REL}/apps.tsv"; echo "${SRV_REL}/bin/novrin-server"
        for f in "${SRV}"/commands.d/*.sh; do echo "${SRV_REL}/commands.d/${f##*/}"; done
        while read -r rel _s; do is_generated "${rel}" || echo "${rel}"; done < <(includes)
    } | LC_ALL=C sort -u
}
hashes() {  # hashes DIR: "<sha256>  <path>" for each source and generated chapter (read from DIR)
    local rel g
    {
        while read -r rel; do printf '%s  %s\n' "$(sha256sum < "${ROOT}/${rel}" | cut -d' ' -f1)" "${rel}"; done < <(sources)
        for g in "${GENERATED[@]}"; do printf '%s  %s\n' "$(sha256sum < "$1/${g}" | cut -d' ' -f1)" "${OUT_REL}/${g}"; done
    } | LC_ALL=C sort -k2
}

first_id() {  # first_id REL: the id the first heading of an included file ends up with
    local first line heading
    first="$(headings "$1" | head -n 1)"
    IFS=$'\t' read -r line heading <<<"${first}"
    if [[ "${heading}" =~ \{#([^}]+)\}[[:space:]]*$ ]]; then echo "${BASH_REMATCH[1]}"
    elif [[ -n "${ANCHOR["$2:${line}"]:-}" ]]; then echo "${ANCHOR["$2:${line}"]}"
    else echo "file-$(basename "$2" .md)"; fi
}
assemble() {  # assemble DIR: the whole manual as one Markdown file, generated chapters from DIR
    local line rel shift src anchors links="" k _s
    srcpath() { if is_generated "$2"; then echo "$1/${2##*/}"; else echo "${ROOT}/$2"; fi; }
    while read -r rel _s; do
        src="$(srcpath "$1" "${rel}")"
        [[ -f "${src}" ]] || die "${MANUAL_REL} includes ${rel}, which does not exist"
        links+="$(basename "${rel}" .md)=$(first_id "${src}" "${rel}");"
    done < <(includes)
    while IFS= read -r line; do
        if [[ "${line}" =~ ^'<!-- include: '([^ ]+)(' shift='([0-9]))?' -->'$ ]]; then
            rel="${BASH_REMATCH[1]}"; shift="${BASH_REMATCH[3]:-0}"; src="$(srcpath "$1" "${rel}")"
            anchors=""
            for k in "${!ANCHOR[@]}"; do [[ "${k%:*}" == "${rel}" ]] && anchors+="${k##*:}=${ANCHOR[${k}]};"; done
            # Headings that document an app get their anchor, a file's first heading otherwise gets
            # "file-<name>", headings move down by shift, and a link to an included .md file points at
            # that file's first heading. Plain POSIX awk (mawk on the CI runner).
            awk -v shift="${shift}" -v anchors="${anchors}" -v links="${links}" -v fname="$(basename "${rel}" .md)" '
                function split_map(str, m,   n, i, a, p) { n = split(str, a, ";"); for (i = 1; i <= n; i++) if (a[i] != "") { split(a[i], p, "="); m[p[1]] = p[2] } }
                function relink(s,   out, m, name) {
                    out = ""
                    while (match(s, /\]\((\.\.\/|[A-Za-z0-9_.\/-]*\/)?[A-Za-z0-9_-]+\.md\)/)) {
                        m = substr(s, RSTART, RLENGTH); name = m
                        sub(/\.md\)$/, "", name); sub(/^.*[\/(]/, "", name)
                        out = out substr(s, 1, RSTART - 1) ((name in link) ? "](#" link[name] ")" : m)
                        s = substr(s, RSTART + RLENGTH)
                    }
                    return out s
                }
                BEGIN { split_map(anchors, id); split_map(links, link); hashes = ""; for (i = 0; i < shift; i++) hashes = hashes "#" }
                /^(```|~~~)/ { f = !f; print; next }
                !f && /^#{1,6} / {
                    if ((NR in id) && $0 !~ /\{#/) $0 = $0 " {#" id[NR] "}"
                    if (!first++ && $0 !~ /\{#/) $0 = $0 " {#file-" fname "}"
                    $0 = hashes $0
                }
                !f { $0 = relink($0) }
                { print }' "${src}"
            echo
        else
            printf '%s\n' "${line}"
        fi
    done < "${ROOT}/${MANUAL_REL}"
}

mapfile -t DOCS < <(server_docs)
case "${1:-}" in
    --generate) [[ -n "${2:-}" ]] || die "--generate needs a directory"; mkdir -p "$2"; generate "$2" ;;
    --hashes) [[ -n "${2:-}" ]] || die "--hashes needs a directory"; hashes "$2" ;;
    --sources) sources ;;
    "")
        command -v "${PANDOC}" >/dev/null || die "pandoc is missing (or set PANDOC)"
        command -v "${WEASYPRINT}" >/dev/null || die "weasyprint is missing (or set WEASYPRINT)"
        OUT="${ROOT}/${OUT_REL}"
        generate "${OUT}"
        WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
        assemble "${OUT}" > "${WORK}/manual.md"
        "${PANDOC}" -f markdown -t html5 -s --toc --toc-depth=2 --metadata toc-title=Contents \
            --css "${OUT}/manual.css" -o "${WORK}/manual.html" "${WORK}/manual.md"
        "${WEASYPRINT}" "${WORK}/manual.html" "${OUT}/Novrin-Server-Manual.pdf"
        hashes "${OUT}" > "${OUT}/manual.sources.sha256"
        echo "built ${OUT_REL}/Novrin-Server-Manual.pdf" ;;
    *) die "unknown option $1 (see the top of this file)" ;;
esac
