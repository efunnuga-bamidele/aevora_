#!/bin/bash
# Checks the file operations behind Novrin Files (desktop/shell/runtime/bin/novrin-files) in a
# throwaway HOME: copy never overwrites, move into itself is refused, names with quotes, spaces
# and shell characters survive, rename refuses a taken name, mkdir numbers duplicates, recent
# items are read from recently-used.xbel. `novrin-files open` (the desktop entry's Exec) hands a
# folder, a file:// URL, ~, a file (its folder, file selected) or a missing path (Home, with a note)
# to plasmawindowed as the plasmoid's start arguments; FilesView's openStart() starts at that folder
# (run in node); build.sh installs and asserts the wiring.
# Needs python3 (Trash steps need gio, the openStart() run node; each skipped otherwise).
# Usage: bash tools/tests/test-novrin-files.sh
set -uo pipefail
here="${NOVRIN_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
tool="${here}/desktop/shell/runtime/bin/novrin-files"
rt="${here}/desktop/shell/runtime"
build="${here}/desktop/image/build_files/build.sh"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
export HOME="${work}/home"
mkdir -p "${HOME}/a" "${HOME}/b" "${HOME}/.local/share"
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}

# --- file operations --------------------------------------------------------------------------
name="it's \$(touch PWNED); \`x\` & y"
odd="${HOME}/a/${name}.txt"
printf 'one' > "${odd}"
printf 'two' > "${HOME}/b/${name}.txt"
python3 "${tool}" copy "${HOME}/b" "${odd}"
[[ "$(cat "${HOME}/b/${name}.txt")" == two ]]
result "copy keeps the existing file" $?
[[ "$(cat "${HOME}/b/${name} (copy).txt")" == one ]]
result "copy adds (copy) to the new one" $?
[[ ! -e PWNED && ! -e "${HOME}/PWNED" ]]
result "no shell ran from a file name" $?

python3 "${tool}" mkdir "${HOME}/a" "New folder" >/dev/null
python3 "${tool}" mkdir "${HOME}/a" "New folder" >/dev/null
[[ -d "${HOME}/a/New folder" && -d "${HOME}/a/New folder 2" ]]
result "mkdir numbers a taken name" $?

! python3 "${tool}" move "${HOME}/a/New folder" "${HOME}/a" 2>/dev/null && [[ -d "${HOME}/a" ]]
result "a folder can't move into itself" $?

python3 "${tool}" move "${HOME}/b" "${HOME}/a/New folder 2"
[[ -d "${HOME}/b/New folder 2" && ! -e "${HOME}/a/New folder 2" ]]
result "move puts the folder in the destination" $?

! python3 "${tool}" rename "${HOME}/a/New folder" "../escape" 2>/dev/null && [[ -d "${HOME}/a/New folder" ]]
result "rename refuses a slash in the name" $?
! python3 "${tool}" rename "${HOME}/b/New folder 2" "${name}.txt" 2>/dev/null && [[ -d "${HOME}/b/New folder 2" ]]
result "rename refuses a taken name" $?
python3 "${tool}" rename "${HOME}/b/New folder 2" "Site photos"
[[ -d "${HOME}/b/Site photos" ]]
result "rename works" $?

! python3 "${tool}" copy relative/path "${odd}" 2>/dev/null
result "relative paths are refused" $?

cat > "${HOME}/.local/share/recently-used.xbel" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<xbel version="1.0">
 <bookmark href="file://${HOME}/a/it's%20%24(touch%20PWNED)%3B%20%60x%60%20%26%20y.txt" visited="2026-12-03T09:00:00Z"/>
 <bookmark href="file://${HOME}/missing.txt" visited="2026-12-04T09:00:00Z"/>
 <bookmark href="https://example.com/" visited="2026-12-04T10:00:00Z"/>
</xbel>
EOF
out="$(python3 "${tool}" recent 5)"
[[ "$(printf '%s\n' "${out}" | wc -l)" -eq 1 ]] && grep -q "03 Dec 2026" <<<"${out}"
result "recent lists existing local files only" $?

if command -v gio >/dev/null; then
    printf 'x' > "${HOME}/a/bin me.txt"
    python3 "${tool}" trash "${HOME}/a/bin me.txt" && [[ ! -e "${HOME}/a/bin me.txt" ]]
    result "trash removes the file from its folder" $?
else
    echo "skip trash (no gio)"
fi

# --- opening a folder: novrin-files open -> plasmawindowed org.novrin.files ARGS ----------------
# A stand-in plasmawindowed records its arguments, one per line.
mkdir -p "${work}/bin" "${HOME}/My Files #1"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s/launched"\n' "${work}" > "${work}/bin/plasmawindowed"
chmod +x "${work}/bin/plasmawindowed"
opened() {  # opened ARG...: what `novrin-files open ARG...` (run in HOME) passed to plasmawindowed
    rm -f "${work}/launched"
    (cd "${HOME}" && PATH="${work}/bin:${PATH}" python3 "${tool}" open "$@") >/dev/null 2>&1
    cat "${work}/launched" 2>/dev/null
}
launched() {  # launched ARG...: the plasmawindowed command line expected, one argument per line
    printf '%s\n' org.novrin.files "$@"
}
[[ "$(opened "${HOME}/a")" == "$(launched "${HOME}/a")" ]]
result "open FOLDER starts Files at that folder" $?
[[ "$(opened "file://${HOME}/My%20Files%20%231/")" == "$(launched "${HOME}/My Files #1")" ]]
result "open file:// URL decodes it to the folder" $?
# shellcheck disable=SC2088  # a literal ~, as another program may hand it over
[[ "$(opened "~/a")" == "$(launched "${HOME}/a")" ]]
result "open ~/FOLDER expands the home folder" $?
[[ "$(opened "a/../a")" == "$(launched "${HOME}/a")" ]]
result "open a relative path resolves it" $?
[[ "$(opened "${odd}")" == "$(launched "${HOME}/a" "select:${odd}")" ]]
result "open FILE starts at its folder with the file selected" $?
[[ "$(opened "${HOME}/gone")" == "$(launched "missing:${HOME}/gone")" ]]
result "open a missing path shows Home with a note" $?
[[ "$(opened "smb://server/share")" == "$(launched "missing:smb://server/share")" ]]
result "open a non-local URL shows Home with a note" $?
[[ "$(opened)" == "$(launched)" ]]
result "open with nothing starts at the Home overview" $?
! { opened "${HOME}/a"; opened "${odd}"; opened "-x"; } | grep -q '^-'
result "open never passes an argument plasmawindowed reads as an option" $?

entry="${rt}/applications/org.novrin.files.desktop"
grep -qxF 'Exec=novrin-files open %u' "${entry}"
result "desktop entry opens the folder it is given (%u)" $?
! grep -q '^MimeType=.*inode/directory' "${entry}"
result "desktop entry does not take inode/directory while Dolphin is the file manager" $?

main="${rt}/plasmoids/org.novrin.files/contents/ui/main.qml"
files_view="${rt}/plasmoids/org.novrin.files/contents/ui/FilesView.qml"
grep -qF 'onExternalData: (mimetype, data) => startArgs = Array.isArray(data) ? data : [data]' "${main}" \
    && grep -qF 'startArgs: root.startArgs' "${main}"
result "plasmoid keeps its start arguments (externalData) and gives them to FilesView" $?
grep -qF 'onStartArgsChanged: openStart(startArgs)' "${files_view}" \
    && grep -qF 'Component.onCompleted: { refreshRecent(); openStart(startArgs); }' "${files_view}"
result "FilesView reads its start arguments whichever arrives first" $?
if command -v node >/dev/null; then
    # FilesView's own openStart() run against a stand-in view: folder shown, history, selection, note.
    js="$(node - "${files_view}" 2>/dev/null <<'JS'
const src = require("fs").readFileSync(process.argv[2], "utf8");
const grab = name => {
    const m = src.match(new RegExp("    function " + name + "\\([^)]*\\) \\{[^\\n]*\\}\\n|    function " + name + "\\([^)]*\\) \\{[\\s\\S]*?\\n    \\}\\n"));
    return m ? m[0] : "";
};
const body = ["openStart", "toPath", "parentOf", "tr"].map(grab).join("\n");
const run = args => {
    const v = { current: "", history: [""], historyAt: 0, selectedPath: "", selectedIsDir: true, message: "",
                show(p) { this.current = p; this.selectedPath = ""; } };
    new Function("view", "with (view) {" + body + "; view.openStart = openStart; }")(v);
    v.openStart(args);
    return [v.current, v.history.join(","), v.historyAt, v.selectedPath, v.message].join("|");
};
console.log(run(["/srv/data"]));
console.log(run(["/srv/data/", "select:/srv/data/a.txt"]));
console.log(run(["missing:/gone"]));
console.log(run(["file:///srv/My%20data"]));
console.log(run([]));
JS
)"
    [[ "$(sed -n 1p <<<"${js}")" == "/srv/data|/srv/data|0||" ]]
    result "FilesView starts at the folder, as the only history page" $?
    [[ "$(sed -n 2p <<<"${js}")" == "/srv/data|/srv/data|0|/srv/data/a.txt|" ]]
    result "FilesView selects the file it was opened with" $?
    [[ "$(sed -n 3p <<<"${js}")" == "||0||Couldn't open /gone, showing Home instead." ]]
    result "FilesView shows Home with a note for a missing path" $?
    [[ "$(sed -n 4p <<<"${js}")" == "/srv/My data|/srv/My data|0||" ]]
    result "FilesView takes a file:// URL typed after plasmawindowed" $?
    [[ "$(sed -n 5p <<<"${js}")" == "||0||" ]]
    result "FilesView without start arguments stays on the Home overview" $?
else
    echo "skip openStart() run (no node)"
fi

# --- build.sh installs it and asserts the wiring in the image ---------------------------------
# shellcheck disable=SC2016  # build.sh's own lines, quoted as they are written there
grep -qxF 'put_exec "${RUNTIME}/bin/novrin-files" /usr/bin/novrin-files' "${build}" \
    && grep -qxF 'put "${RUNTIME}/applications/org.novrin.files.desktop" /usr/share/applications/org.novrin.files.desktop' "${build}"
result "build.sh installs the helper and the desktop entry" $?
grep -qxF "assert_line /usr/share/applications/org.novrin.files.desktop 'Exec=novrin-files open %u'" "${build}"
result "build.sh asserts the entry opens a folder" $?
grep -qF "grep -q '^def open_args' /usr/bin/novrin-files" "${build}" \
    && grep -qF "grep -q 'onExternalData:' /usr/share/plasma/plasmoids/org.novrin.files/contents/ui/main.qml" "${build}"
result "build.sh asserts the helper and the plasmoid take the folder" $?

# R21: the window opened by plasmawindowed says it is org.kde.plasmawindowed, so without a rule the
# dock shows "Plasma Windowed". A KWin desktop-file rule (installed as /etc/xdg/kwinrulesrc) gives it
# this app's entry: class org.kde.plasmawindowed exactly, title exactly the plasmoid's name (which
# plasmawindowed sets as the window title), Force. Every plasmawindowed rule matches an exact title,
# so no other plasmoid's window is renamed.
python3 - "${rt}/kwinrulesrc" "${rt}/plasmoids/org.novrin.files/metadata.json" "${rt}/applications/org.novrin.files.desktop" files <<'PY'
import configparser, json, pathlib, sys
rules, meta, entry, app = sys.argv[1:5]
c = configparser.ConfigParser(interpolation=None)
c.optionxform = str
c.read(rules)
name = json.loads(pathlib.Path(meta).read_text())["KPlugin"]["Name"]
want = {"wmclass": "org.kde.plasmawindowed", "wmclassmatch": "1", "title": name, "titlematch": "1",
        "desktopfile": f"org.novrin.{app}", "desktopfilerule": "2"}
mine = [g for g in c.sections() if all(c[g].get(k) == v for k, v in want.items())]
pw = [g for g in c.sections() if c[g].get("wmclass") == "org.kde.plasmawindowed"]
narrow = all(c[g].get("titlematch") == "1" and c[g].get("title") and c[g].get("wmclassmatch") == "1" for g in pw)
ok = len(mine) == 1 and narrow and pathlib.Path(entry).is_file() and pathlib.Path(entry).stem == f"org.novrin.{app}"
sys.exit(0 if ok else 1)
PY
result "R21: KWin gives the plasmawindowed window titled with the plasmoid's name the org.novrin.files entry (dock icon and name)" $?
grep -qF 'os.execvp("plasmawindowed", ["plasmawindowed", "org.novrin.files"]' "${tool}" \
    && grep -qxF 'Exec=novrin-files open %u' "${rt}/applications/org.novrin.files.desktop"
result "R21: the Novrin Files entry opens the plasmawindowed org.novrin.files window the rule names" $?
! grep -qE 'Plasmoid\.title|^\s*title:' "${rt}/plasmoids/org.novrin.files/contents/ui/main.qml"
result "R21: main.qml leaves the window title at the plasmoid's name, which the KWin rule matches" $?
grep -qxF "put \"\${RUNTIME}/kwinrulesrc\" /etc/xdg/kwinrulesrc" "${build}" \
    && grep -qF "Shield's, VPN's, Storage's, Files' or Memory Guard's window would show as Plasma Windowed in the dock" "${build}" \
    && grep -qF 'for app in ("shield", "vpn", "storage", "files", "memoryguard"):' "${build}"
result "R21: build.sh installs the window rules as /etc/xdg/kwinrulesrc and checks this app's rule" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
