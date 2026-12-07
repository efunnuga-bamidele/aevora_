#!/usr/bin/env bash
# Release thirteen: text must not sit on the edge of a pop-up, tooltip, card or page.
#   (a) Plasma styles: pop-up (dialogs/background), desktop widget and tooltip content margins
#       (hint-*-margin) meet the minimums in every style and variant.
#   (b) Our plasmoids: no layout, text or list item fills its parent (anchors.fill: parent) with no
#       margin, unless it is on the allowlist below with a reason.
#   (c) ECHO: every page sets a page padding of at least 16 px, or insets its list rows by 16 px;
#       cards pad their content by at least 12 px.
# Usage: bash tools/tests/test-padding.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
pass=0
fail=0
result() {
    if [[ "$2" == ok ]]; then
        echo "ok   $1"; pass=$((pass + 1))
    else
        echo "FAIL $1"; fail=$((fail + 1))
    fi
}
check() {  # check DESCRIPTION python-check-name
    local out
    if out="$(python3 - "${RUNTIME}" "$2" <<'PY'
import pathlib, re, sys
import xml.etree.ElementTree as ET
rt = pathlib.Path(sys.argv[1])
which = sys.argv[2]
fails = []
# Kirigami.Units at the default scale (smallSpacing 4, largeSpacing 8, gridUnit 18).
UNITS = {"smallSpacing": 4, "largeSpacing": 8, "gridUnit": 18}


def px(expr):
    """Pixel value of a margin expression such as 'Kirigami.Units.largeSpacing * 1.5'."""
    expr = expr.split("//")[0].strip()
    expr = re.sub(r"Kirigami\.Units\.(\w+)", lambda m: str(UNITS[m.group(1)]), expr)
    if not re.fullmatch(r"[\d.\s*+/()-]+", expr):
        return None
    return eval(expr)  # digits and operators only, checked above


if which == "theme":
    MIN = {"dialogs/background.svg": 14, "widgets/background.svg": 14, "widgets/tooltip.svg": 10}
    for style in ("aevora", "aevora-mac", "aevora-eleven"):
        for variant in ("", "translucent", "solid"):
            for rel, least in MIN.items():
                svg = rt / "desktoptheme" / style / variant / rel
                els = {e.get("id"): e for e in ET.fromstring(svg.read_bytes()).iter() if e.get("id")}
                for side in ("top", "bottom", "left", "right"):
                    el = els.get(f"hint-{side}-margin")
                    if el is None:
                        fails.append(f"{svg.relative_to(rt)} has no hint-{side}-margin")
                        continue
                    r = next(c for c in el if c.tag.endswith("rect"))
                    size = float(r.get("width" if side in ("left", "right") else "height"))
                    if size < least:
                        fails.append(f"{svg.relative_to(rt)} {side} margin {size:g} px < {least} px")

elif which == "plasmoids":
    # Items that hold text or lists. Backgrounds (Rectangle), MouseArea, FocusScope, Icon and
    # Image may fill their parent: they draw no text.
    TEXTY = {"Text", "Label", "QQC2.Label", "PC3.Label", "PlasmaComponents3.Label", "ColumnLayout",
             "RowLayout", "GridLayout", "Column", "Row", "Flow", "ListView", "GridView", "ScrollView",
             "QQC2.ScrollView", "PlasmaComponents3.ScrollView", "Kirigami.Heading"}
    # file: line text of the type opening the block -> reason it may fill its parent.
    ALLOW = {
        ("org.aevora.start/contents/ui/main.qml", "ColumnLayout"):
            "the Start pop-up's root column; every child sets Layout.margins root.pad (24 px)",
        ("org.aevora.files/contents/ui/FilesView.qml", "RowLayout"):
            "the Files split (places | content); each side pads its own content",
        ("org.aevora.files/contents/ui/FilesView.qml", "GridView"):
            "the file grid sits in the content column's 8 px margins; cells inset and centre their labels",
        ("org.aevora.files/contents/ui/FilesView.qml", "ListView"):
            "the file list sits in the content column's 8 px margins; ItemRow pads 8 px each side",
    }
    PLASMOIDS = ["controlcentre", "home", "files", "workspaces", "start", "dock"]
    for name in PLASMOIDS:
        for qml in sorted((rt / "plasmoids" / f"org.aevora.{name}").rglob("*.qml")):
            rel = str(qml.relative_to(rt / "plasmoids"))
            lines = qml.read_text(encoding="utf-8").splitlines()
            stack = []  # [type, has_fill, has_margin, start line]; None for a code block
            for no, line in enumerate(lines, 1):
                code = line.split("//")[0]
                opener = re.match(r"\s*(?:[\w.]+\s*:\s*)?([A-Z][\w.]*)\s*\{", code)
                rest = code
                if opener:
                    stack.append([opener.group(1), False, False, no])
                    rest = code[opener.end():]
                owner = next((e for e in reversed(stack) if e is not None), None)
                if owner is not None:
                    if re.search(r"\banchors\.fill\s*:\s*parent\b|\banchors\s*\{[^}]*\bfill\s*:\s*parent", code):
                        owner[1] = True
                    m = re.search(r"\banchors\.(?:margins|leftMargin|rightMargin)\s*:\s*([^;}]+)", code)
                    # A margin from a property (root.pad) counts; a literal one must be >= 4 px.
                    if m and (px(m.group(1)) is None or px(m.group(1)) >= 4):
                        owner[2] = True
                for ch in rest:
                    if ch == "{":
                        stack.append(None)
                    elif ch == "}" and stack:
                        el = stack.pop()
                        if el is None:
                            continue
                        kind, filled, margin, start = el
                        if filled and not margin and kind in TEXTY and (rel, kind) not in ALLOW:
                            fails.append(f"{rel}:{start} {kind} fills its parent with no margin")

elif which == "echo":
    qml = rt / "echo/echo_ui/qml"
    # ChatPage sets padding 0 on purpose: its message list runs edge to edge (scrollbar at the
    # window edge) and every row and the composer set 16 px Layout margins themselves.
    ALLOW = {"ChatPage.qml"}
    for page in sorted(qml.glob("*Page.qml")):
        if page.name in ALLOW:
            continue
        text = page.read_text(encoding="utf-8")
        pad = re.search(r"^    padding\s*:\s*(.+)$", text, re.M)
        inset = re.search(r"^            x\s*:\s*(.+)$", text, re.M)  # list delegate inset
        best = max(px(pad.group(1)) or 0 if pad else 0, px(inset.group(1)) or 0 if inset else 0)
        if best < 16:
            fails.append(f"{page.name}: page padding / list inset is {best:g} px, under 16 px")
    # Cards: the model card in the Library and the chat bubble pad their text by >= 12 px at the sides.
    for name, pattern in (("LibraryPage.qml", r"anchors\.margins\s*:\s*(.+)"),
                          ("MessageBubble.qml", r"anchors\.leftMargin\s*:\s*(.+)"),
                          ("MessageBubble.qml", r"anchors\.rightMargin\s*:\s*(.+)")):
        m = re.search(pattern, (qml / name).read_text(encoding="utf-8"))
        if not m or (px(m.group(1)) or 0) < 12:
            fails.append(f"{name}: card padding {m.group(1).strip() if m else 'missing'} is under 12 px")

for line in fails:
    print(line)
sys.exit(1 if fails else 0)
PY
)"; then
        result "$1" ok
    else
        result "$1" fail
        printf '     %s\n' "${out//$'\n'/$'\n'     }"
    fi
}
check "Plasma styles: pop-up and widget margins >= 14 px, tooltip margins >= 10 px" theme
check "plasmoids: no text or list fills its parent without a margin" plasmoids
check "ECHO: pages padded >= 16 px, cards >= 12 px" echo
echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
