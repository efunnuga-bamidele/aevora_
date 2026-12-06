#!/usr/bin/env bash
# ADR-0001 test 2: the runtime parent image must be the approved repository,
# pinned by digest, and identical to the structured parent record.
#
# Usage: tools/check-parent-pin.sh <image-directory>
#
# Supported Containerfile subset (anything else is rejected, fail closed):
#   - instructions: FROM, ARG, COPY, RUN, LABEL, written in upper case
#   - exactly two FROM instructions, each on one physical line, in this order:
#       FROM scratch AS ctx
#       FROM <approved repository>@sha256:<64 lowercase hex>
#   - no ARG before the first FROM; no parser directives (# syntax=, # escape=, # check=)
#   - line continuation (trailing backslash) only in RUN; comment lines inside a
#     continued RUN are skipped as the builder skips them; a blank line there, a
#     continuation line beginning with FROM, whitespace after the backslash, or
#     a file that ends inside a continued instruction is rejected
#   - no heredocs (<<) anywhere outside comments
#   - every "from=" option names the ctx stage. It is checked on the complete
#     logical instruction, joined the way the builder joins it (trailing backslash
#     and newline removed, comment lines skipped), and again with all whitespace
#     removed, so an option split across lines cannot hide (fail closed: an
#     unrelated "from =" text in a RUN command is also rejected). The option
#     name is matched in any case; the value must be exactly "ctx"
#
# Record: <image-directory>/parent.lock with exactly one PARENT_REPOSITORY and
# one PARENT_DIGEST line (comments and blank lines allowed, nothing else).
#
# Changing APPROVED_REPOSITORY is a change of parent: it needs an amendment to
# ADR-0001 under its section 7, and this file is a security path.
set -euo pipefail

readonly APPROVED_REPOSITORY="ghcr.io/ublue-os/aurora"
readonly CONTEXT_STAGE="FROM scratch AS ctx"
readonly DIGEST_RE='^sha256:[0-9a-f]{64}$'

fail() {
    echo "error: $*" >&2
    exit 1
}

dir="${1:-desktop/image}"
file="${dir}/Containerfile"
record="${dir}/parent.lock"

[[ -f "${file}" && -r "${file}" ]] || { echo "error: cannot read ${file}" >&2; exit 2; }
[[ -f "${record}" && -r "${record}" ]] || { echo "error: cannot read ${record}" >&2; exit 2; }
[[ -s "${file}" ]] || { echo "error: ${file} is empty" >&2; exit 2; }

# --- structured record ------------------------------------------------------
rec_repo=""
rec_digest=""
repo_lines=0
digest_lines=0
while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line%$'\r'}"
    [[ -z "${line}" || "${line}" == \#* ]] && continue
    case "${line}" in
        PARENT_REPOSITORY=*) rec_repo="${line#PARENT_REPOSITORY=}"; repo_lines=$((repo_lines + 1)) ;;
        PARENT_DIGEST=*) rec_digest="${line#PARENT_DIGEST=}"; digest_lines=$((digest_lines + 1)) ;;
        *) fail "${record}: unsupported line '${line}'" ;;
    esac
done < "${record}"

[[ "${repo_lines}" -eq 1 ]] || fail "${record}: expected exactly one PARENT_REPOSITORY line, found ${repo_lines}"
[[ "${digest_lines}" -eq 1 ]] || fail "${record}: expected exactly one PARENT_DIGEST line, found ${digest_lines}"
[[ "${rec_repo}" == "${APPROVED_REPOSITORY}" ]] || fail "${record}: repository '${rec_repo}' is not the approved parent '${APPROVED_REPOSITORY}'"
[[ "${rec_digest}" =~ ${DIGEST_RE} ]] || fail "${record}: PARENT_DIGEST is not sha256:<64 lowercase hex>"

# --- Containerfile ----------------------------------------------------------
# Logical instructions are assembled the way the builder does it, within the
# restricted subset: a continued instruction keeps going across comment lines;
# anything ambiguous is rejected instead of guessed.
from_lines=()
seen_instruction=0
in_continuation=0    # inside a logical instruction that has not ended yet
arg_before_from=0
lineno=0
logical=""           # the logical instruction assembled so far

# Option names are found case-insensitively; the source value is compared with
# "ctx" exactly as written, because the builder resolves stage names exactly.
scan_from() {
    local rest="${1}" lower prefix value
    lower="${rest,,}"
    while [[ "${lower}" == *from=* ]]; do
        prefix="${lower%%from=*}"
        rest="${rest:$(( ${#prefix} + 5 ))}"
        lower="${lower:$(( ${#prefix} + 5 ))}"
        value="${rest%%[[:space:],]*}"
        [[ "${value}" == "ctx" ]] || fail "${file}:${lineno}: 'from=${value}' in this instruction is not the ctx stage"
    done
}

# Check a complete logical instruction, as joined, and with whitespace removed.
check_logical() {
    local joined="${1}"
    scan_from "${joined}"
    scan_from "${joined//[[:space:]]/}"
}

while IFS= read -r line || [[ -n "${line}" ]]; do
    lineno=$((lineno + 1))
    line="${line%$'\r'}"
    trimmed="${line#"${line%%[![:space:]]*}"}"
    lower="${trimmed,,}"

    is_blank=0; is_comment=0; ends_backslash=0
    [[ -z "${trimmed}" ]] && is_blank=1
    [[ "${trimmed}" == \#* ]] && is_comment=1

    if [[ "${is_comment}" -eq 0 ]]; then
        # A backslash followed by trailing whitespace is ambiguous between builders.
        [[ "${line}" =~ \\[[:space:]]+$ ]] && fail "${file}:${lineno}: whitespace after a trailing backslash is not supported"
        [[ "${line}" == *\\ ]] && ends_backslash=1
        # Heredocs change where instructions begin and end; not part of the subset.
        [[ "${line}" == *"<<"* ]] && fail "${file}:${lineno}: heredoc syntax is not supported"
    fi

    if [[ "${in_continuation}" -eq 1 ]]; then
        # Comment lines inside a continued instruction are skipped by the builder
        # and do not end it. Blank lines there are deprecated and ambiguous.
        [[ "${is_comment}" -eq 1 ]] && continue
        [[ "${is_blank}" -eq 1 ]] && fail "${file}:${lineno}: blank line inside a continued instruction is not supported"
        [[ "${lower%%[[:space:]]*}" == "from" ]] && fail "${file}:${lineno}: a continuation line may not begin with FROM"
        if [[ "${ends_backslash}" -eq 1 ]]; then logical+="${line%\\}"; else logical+="${line}"; fi
        in_continuation="${ends_backslash}"
        [[ "${in_continuation}" -eq 0 ]] && check_logical "${logical}"
        continue
    fi

    # --- start of a new logical instruction (or a blank/comment line) ---
    [[ "${is_blank}" -eq 1 ]] && continue
    if [[ "${is_comment}" -eq 1 ]]; then
        # Parser directives are only honoured before the first instruction; reject them outright.
        if [[ "${seen_instruction}" -eq 0 && "${lower}" =~ ^#[[:space:]]*(syntax|escape|check)[[:space:]]*= ]]; then
            fail "${file}:${lineno}: parser directives are not supported ('${trimmed}')"
        fi
        continue
    fi

    seen_instruction=1
    keyword="${trimmed%%[[:space:]]*}"
    case "${keyword}" in
        FROM)
            [[ "${ends_backslash}" -eq 0 ]] || fail "${file}:${lineno}: FROM must be on one physical line"
            from_lines+=("${trimmed}")
            ;;
        ARG)
            [[ "${#from_lines[@]}" -gt 0 ]] || arg_before_from=1
            [[ "${ends_backslash}" -eq 0 ]] || fail "${file}:${lineno}: line continuation is supported only in RUN instructions"
            ;;
        COPY|LABEL)
            [[ "${ends_backslash}" -eq 0 ]] || fail "${file}:${lineno}: line continuation is supported only in RUN instructions"
            ;;
        RUN)
            in_continuation="${ends_backslash}"
            ;;
        *)
            fail "${file}:${lineno}: instruction '${keyword}' is not in the supported subset (FROM, ARG, COPY, RUN, LABEL; upper case)"
            ;;
    esac
    if [[ "${ends_backslash}" -eq 1 ]]; then logical="${line%\\}"; else logical="${line}"; fi
    [[ "${in_continuation}" -eq 0 ]] && check_logical "${logical}"
done < "${file}"

[[ "${in_continuation}" -eq 0 ]] || fail "${file}: incomplete logical instruction at end of file"

[[ "${arg_before_from}" -eq 0 ]] || fail "${file}: ARG before the first FROM is not supported"
[[ "${#from_lines[@]}" -eq 2 ]] || fail "${file}: expected exactly 2 FROM instructions (context stage, runtime parent), found ${#from_lines[@]}"
[[ "${from_lines[0]}" == "${CONTEXT_STAGE}" ]] || fail "${file}: first stage must be exactly '${CONTEXT_STAGE}', found '${from_lines[0]}'"

expected="FROM ${rec_repo}@${rec_digest}"
if [[ "${from_lines[1]}" != "${expected}" ]]; then
    fail "${file}: runtime parent '${from_lines[1]}' does not match the record '${expected}'"
fi

echo "ok: runtime parent ${rec_repo}@${rec_digest} matches ${record}"
