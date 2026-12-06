#!/bin/bash
# Checks the file operations behind Aevora Files (desktop/shell/runtime/bin/aevora-files) in a
# throwaway HOME: copy never overwrites, move into itself is refused, names with quotes, spaces
# and shell characters survive, rename refuses a taken name, mkdir numbers duplicates, recent
# items are read from recently-used.xbel. Needs python3 only (Trash steps need gio, skipped otherwise).
set -euo pipefail
here="${AEVORA_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
tool="${here}/desktop/shell/runtime/bin/aevora-files"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
export HOME="${work}/home"
mkdir -p "${HOME}/a" "${HOME}/b" "${HOME}/.local/share"
fails=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }

odd="${HOME}/a/it's \$(touch PWNED); \`x\` & y.txt"
printf 'one' > "${odd}"
printf 'two' > "${HOME}/b/it's \$(touch PWNED); \`x\` & y.txt"
python3 "${tool}" copy "${HOME}/b" "${odd}"
check "copy keeps the existing file" '[ "$(cat "${HOME}/b/it'"'"'s \$(touch PWNED); \`x\` & y.txt")" = two ]'
check "copy adds (copy) to the new one" '[ "$(cat "${HOME}/b/it'"'"'s \$(touch PWNED); \`x\` & y (copy).txt")" = one ]'
check "no shell ran from a file name" '[ ! -e PWNED ] && [ ! -e "${HOME}/PWNED" ]'

python3 "${tool}" mkdir "${HOME}/a" "New folder" >/dev/null
python3 "${tool}" mkdir "${HOME}/a" "New folder" >/dev/null
check "mkdir numbers a taken name" '[ -d "${HOME}/a/New folder" ] && [ -d "${HOME}/a/New folder 2" ]'

if python3 "${tool}" move "${HOME}/a/New folder" "${HOME}/a" 2>/dev/null; then r=0; else r=1; fi
check "a folder can't move into itself" '[ ${r} -eq 1 ] && [ -d "${HOME}/a" ]'

python3 "${tool}" move "${HOME}/b" "${HOME}/a/New folder 2"
check "move puts the folder in the destination" '[ -d "${HOME}/b/New folder 2" ] && [ ! -e "${HOME}/a/New folder 2" ]'

if python3 "${tool}" rename "${HOME}/a/New folder" "../escape" 2>/dev/null; then r=0; else r=1; fi
check "rename refuses a slash in the name" '[ ${r} -eq 1 ] && [ -d "${HOME}/a/New folder" ]'
if python3 "${tool}" rename "${HOME}/b/New folder 2" "it's \$(touch PWNED); \`x\` & y.txt" 2>/dev/null; then r=0; else r=1; fi
check "rename refuses a taken name" '[ ${r} -eq 1 ] && [ -d "${HOME}/b/New folder 2" ]'
python3 "${tool}" rename "${HOME}/b/New folder 2" "Site photos"
check "rename works" '[ -d "${HOME}/b/Site photos" ]'

if python3 "${tool}" copy relative/path "${odd}" 2>/dev/null; then r=0; else r=1; fi
check "relative paths are refused" '[ ${r} -eq 1 ]'

cat > "${HOME}/.local/share/recently-used.xbel" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<xbel version="1.0">
 <bookmark href="file://${HOME}/a/it's%20%24(touch%20PWNED)%3B%20%60x%60%20%26%20y.txt" visited="2026-12-03T09:00:00Z"/>
 <bookmark href="file://${HOME}/missing.txt" visited="2026-12-04T09:00:00Z"/>
 <bookmark href="https://example.com/" visited="2026-12-04T10:00:00Z"/>
</xbel>
EOF
out="$(python3 "${tool}" recent 5)"
check "recent lists existing local files only" '[ "$(printf "%s\n" "${out}" | wc -l)" -eq 1 ] && printf "%s" "${out}" | grep -q "03 Dec 2026"'

if command -v gio >/dev/null; then
    printf 'x' > "${HOME}/a/bin me.txt"
    python3 "${tool}" trash "${HOME}/a/bin me.txt" && check "trash removes the file from its folder" '[ ! -e "${HOME}/a/bin me.txt" ]'
else
    echo "skip trash (no gio)"
fi

[ ${fails} -eq 0 ] && echo "aevora-files: all checks passed" || { echo "aevora-files: ${fails} failed"; exit 1; }
