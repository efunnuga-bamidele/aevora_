#!/usr/bin/env bash
# Brand guard: no "aevora" (any case) in tracked file contents or paths outside tools/brand-allowlist.txt,
# every frozen update-script name is still present, and every frozen .upd still has its recorded Id.
# An "aevora" inside a protected token (a frozen file name or Id) is not counted.
# The rules live in tools/rebrand/brandlib.py, shared with the rename tool.
# Usage: bash tools/tests/test-brand-name.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "${HERE}/../.." && pwd)"
exec python3 -I "${ROOT}/tools/rebrand/brandlib.py" check "${ROOT}"
