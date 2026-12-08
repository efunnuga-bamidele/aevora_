#!/usr/bin/env bash
# Workflow files stay valid YAML in the way that broke release thirteen's first push: a plain
# (unquoted) step name or run line containing ": " is read as a nested mapping, and GitHub then
# rejects the whole workflow before any job starts. Run locally before pushing; when the file is
# broken this check cannot run in CI at all. Usage: bash tools/tests/test-workflows.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
bad=0
for f in "${HERE}"/../../.github/workflows/*.yml; do
    while IFS= read -r hit; do
        echo "FAIL $(basename "$f"):${hit}"; bad=1
    done < <(grep -nE '^\s*(- )?(name|run): [^"'"'"'|>].*: ' "$f")
done
[[ ${bad} -eq 0 ]] && echo "workflows: plain step names and run lines carry no ': '"
exit "${bad}"
