#!/usr/bin/env bash
# Acceptance cases for tools/check-parent-pin.sh (ADR-0001 test 2).
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
checker="${here}/../check-parent-pin.sh"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

D1="sha256:$(printf 'a%.0s' {1..64})"
D2="sha256:$(printf 'b%.0s' {1..64})"
REPO="ghcr.io/ublue-os/aurora"
passed=0
failed=0

# case <name> <expected: pass|fail> <containerfile text> <record text>
case_() {
    local name="$1" expect="$2" cf="$3" rec="$4" dir rc
    dir="${work}/${name// /_}"
    mkdir -p "${dir}"
    [[ "${cf}" == "__MISSING__" ]] || printf '%b' "${cf}" > "${dir}/Containerfile"
    [[ "${rec}" == "__MISSING__" ]] || printf '%b' "${rec}" > "${dir}/parent.lock"
    bash "${checker}" "${dir}" > /dev/null 2>&1
    rc=$?
    if { [[ "${expect}" == "pass" && "${rc}" -eq 0 ]] || [[ "${expect}" == "fail" && "${rc}" -ne 0 ]]; }; then
        passed=$((passed + 1)); echo "ok    ${name}"
    else
        failed=$((failed + 1)); echo "FAIL  ${name} (expected ${expect}, exit ${rc})"
    fi
}

GOOD_CF="FROM scratch AS ctx\nCOPY build_files /\n\nFROM ${REPO}@${D1}\nARG AEVORA_EDITION=personal\nRUN --mount=type=bind,from=ctx,source=/,target=/ctx \\\\\n    /ctx/build.sh\nRUN bootc container lint\n"
GOOD_REC="# record\nPARENT_REPOSITORY=${REPO}\nPARENT_DIGEST=${D1}\n"

case_ "baseline" pass "${GOOD_CF}" "${GOOD_REC}"
case_ "tag instead of digest" fail "FROM scratch AS ctx\nFROM ${REPO}:stable\n" "${GOOD_REC}"
case_ "repository mismatch in Containerfile" fail "FROM scratch AS ctx\nFROM ghcr.io/someone/aurora@${D1}\n" "${GOOD_REC}"
case_ "repository mismatch in record" fail "FROM scratch AS ctx\nFROM ghcr.io/someone/aurora@${D1}\n" "PARENT_REPOSITORY=ghcr.io/someone/aurora\nPARENT_DIGEST=${D1}\n"
case_ "digest differs from record" fail "FROM scratch AS ctx\nFROM ${REPO}@${D2}\n" "${GOOD_REC}"
case_ "conflicting record values" fail "${GOOD_CF}" "PARENT_REPOSITORY=${REPO}\nPARENT_DIGEST=${D1}\nPARENT_DIGEST=${D2}\n"
case_ "unknown record line" fail "${GOOD_CF}" "${GOOD_REC}NOTE=${D2}\n"
case_ "record digest malformed" fail "${GOOD_CF}" "PARENT_REPOSITORY=${REPO}\nPARENT_DIGEST=sha256:1234\n"
case_ "missing record" fail "${GOOD_CF}" "__MISSING__"
case_ "missing Containerfile" fail "__MISSING__" "${GOOD_REC}"
case_ "empty Containerfile" fail "" "${GOOD_REC}"
case_ "FROM split by continuation" fail "FROM scratch AS ctx\nFROM \\\\\n  ${REPO}@${D1}\n" "${GOOD_REC}"
case_ "keyword split by continuation" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nFR\\\\\nOM ghcr.io/someone/x@${D2}\n" "${GOOD_REC}"
case_ "lowercase from" fail "FROM scratch AS ctx\nfrom ${REPO}@${D1}\n" "${GOOD_REC}"
case_ "platform flag" fail "FROM scratch AS ctx\nFROM --platform=linux/amd64 ${REPO}@${D1}\n" "${GOOD_REC}"
case_ "stage alias on parent" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1} AS base\n" "${GOOD_REC}"
case_ "ARG before FROM" fail "ARG BASE=${REPO}@${D1}\nFROM scratch AS ctx\nFROM \${BASE}\n" "${GOOD_REC}"
case_ "third stage" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nFROM ghcr.io/someone/x@${D2}\n" "${GOOD_REC}"
case_ "missing context stage" fail "FROM ${REPO}@${D1}\n" "${GOOD_REC}"
case_ "context stage not scratch" fail "FROM ghcr.io/someone/x@${D2} AS ctx\nFROM ${REPO}@${D1}\n" "${GOOD_REC}"
case_ "COPY from external image" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nCOPY --from=ghcr.io/someone/x /a /a\n" "${GOOD_REC}"
case_ "mount from external image" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN --mount=type=bind,from=ghcr.io/someone/x,target=/x true\n" "${GOOD_REC}"
case_ "syntax directive" fail "# syntax=docker/dockerfile:1\nFROM scratch AS ctx\nFROM ${REPO}@${D1}\n" "${GOOD_REC}"
case_ "escape directive" fail "# escape=\`\nFROM scratch AS ctx\nFROM ${REPO}@${D1}\n" "${GOOD_REC}"
case_ "FROM inside heredoc" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN <<EOT\nFROM ghcr.io/someone/x@${D2}\nEOT\n" "${GOOD_REC}"
case_ "heredoc with ordinary text" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN <<EOT\necho hello\nEOT\n" "${GOOD_REC}"
case_ "comment inside continued RUN" pass "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN echo one \\\\\n    # a comment in the middle\n    && echo two\nRUN bootc container lint\n" "${GOOD_REC}"
case_ "comment ending in backslash before parent" pass "FROM scratch AS ctx\n# note about the parent \\\\\nFROM ${REPO}@${D1}\n" "${GOOD_REC}"
case_ "comment inside continued RUN then FROM text" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN echo one \\\\\n# comment\nFROM ghcr.io/someone/x@${D2}\n" "${GOOD_REC}"
case_ "external from= on a continuation line" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN \\\\\n    # comment\n    --mount=type=bind,from=ghcr.io/someone/x,target=/x true\n" "${GOOD_REC}"
case_ "blank line inside continued RUN" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN echo one \\\\\n\n    && echo two\n" "${GOOD_REC}"
case_ "incomplete instruction at end of file" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN echo one \\\\\n" "${GOOD_REC}"
case_ "incomplete instruction ending in comment" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN echo one \\\\\n# trailing comment\n" "${GOOD_REC}"
case_ "whitespace after trailing backslash" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN echo one \\\\ \n    && echo two\n" "${GOOD_REC}"
case_ "unsupported instruction" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nONBUILD RUN true\n" "${GOOD_REC}"
case_ "lowercase run" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nrun true\n" "${GOOD_REC}"
case_ "from= split across a continuation" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN --mount=type=bind,fro\\\\\nm=ghcr.io/someone/x,target=/x true\n" "${GOOD_REC}"
case_ "from= split across a continuation and a comment" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN --mount=type=bind,fr\\\\\n# comment\nom=ghcr.io/someone/x,target=/x true\n" "${GOOD_REC}"
case_ "value split after from=" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN --mount=type=bind,from=c\\\\\ntx2,target=/x true\n" "${GOOD_REC}"
case_ "from= ctx split across a continuation" pass "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN --mount=type=bind,fro\\\\\nm=ctx,source=/,target=/ctx /ctx/build.sh\n" "${GOOD_REC}"
case_ "spaced from = text in RUN (fail closed)" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN echo from = elsewhere\n" "${GOOD_REC}"
case_ "source value in different case (CTX)" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN --mount=type=bind,from=CTX,source=/,target=/ctx /ctx/build.sh\n" "${GOOD_REC}"
case_ "source value in mixed case split across a continuation" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN --mount=type=bind,from=C\\\\\ntx,source=/,target=/ctx /ctx/build.sh\n" "${GOOD_REC}"
case_ "COPY --from in different case" fail "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nCOPY --from=Ctx /a /a\n" "${GOOD_REC}"
case_ "option name in upper case with exact ctx value" pass "FROM scratch AS ctx\nFROM ${REPO}@${D1}\nRUN --mount=type=bind,FROM=ctx,source=/,target=/ctx /ctx/build.sh\n" "${GOOD_REC}"

echo "passed=${passed} failed=${failed}"
[[ "${failed}" -eq 0 ]]
