#!/usr/bin/env python3
"""Generate the Novrin Golden Gate icon themes from WhiteSur (image build time).

Usage:
  make-goldengate-icons.py --src WHITESUR_DIR --out ICONS_DIR --applications DIR [DIR ...]
                           --license WHITESUR_COPYING --source-note "REPO TAG COMMIT"
                           [--extra NAME ...] [--sizes 16,22,24,32,48,64,128,256] [--jobs N] [--emit-svg]

Novrin Lucent's icons are WhiteSur's app icons (GPL-3.0, vinceliuice) with a "Golden Gate"
glass polish: a lit glass rim, a soft top gloss, a little more colour and contrast, and one of
four modes. KDE draws icons with QtSvg, which cannot render SVG filters, so each icon is wrapped
in the polish as SVG here and rendered to PNG with rsvg-convert at every size.

The icon set is the Icon= name (a bare name: no path, no extension) of every .desktop file under
--applications ([Desktop Entry] group only) that WhiteSur draws as <src>/apps/scalable/<name>.svg,
plus every --extra name WhiteSur draws. Names starting with org.novrin. or novrin are never taken:
Novrin's own apps keep Novrin's drawings from hicolor. A name that is a link in WhiteSur is
rendered once, as its real target; the names become relative links to that PNG.

Four themes are written under --out, each with index.theme, COPYING (WhiteSur's licence) and
NOTICE (where it comes from, what Novrin changed), and apps/<size>/<name>.png:
  NovrinGoldenGate         light                                       Inherits=WhiteSur
  NovrinGoldenGate-Dark    dark: hue-keeping invert for DARK_INVERT    Inherits=WhiteSur-dark
  NovrinGoldenGate-Tinted  greyscale washed into a blue tint           Inherits=WhiteSur-dark
  NovrinGoldenGate-Clear   pale, slightly see-through greyscale        Inherits=WhiteSur-dark
--emit-svg also keeps each wrapper SVG as <theme>/wrappers/<name>.svg (outside Directories, so
icon lookups never see it), for tests.

Exits non-zero if rsvg-convert is missing, nothing is found to render, or any render fails.
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

# Icons whose light drawing is mostly white or pale, so in the dark theme they are inverted
# with their hue kept (dark body, same accent colour). Every other icon gets the polish only.
# build.sh adds the names of apps it installs itself with --dark-invert.
DARK_INVERT = frozenset({
    "libreoffice-writer", "libreoffice-calc", "libreoffice-impress", "libreoffice-draw",
    "libreoffice-startcenter",
    "org.kde.kate",
    "systemsettings", "preferences-system",
})

# theme id, mode, display name, Inherits
THEMES = (
    ("NovrinGoldenGate", "light", "Novrin Golden Gate", "WhiteSur"),
    ("NovrinGoldenGate-Dark", "dark", "Novrin Golden Gate Dark", "WhiteSur-dark"),
    ("NovrinGoldenGate-Tinted", "tinted", "Novrin Golden Gate Tinted", "WhiteSur-dark"),
    ("NovrinGoldenGate-Clear", "clear", "Novrin Golden Gate Clear", "WhiteSur-dark"),
)
COMMENT = "Novrin Golden Gate — WhiteSur with a glass polish"
SOURCE_URL = "https://github.com/vinceliuice/WhiteSur-icon-theme"

RIM_LIGHT = {"light": ".85", "dark": ".6", "tinted": ".6", "clear": ".6"}   # arithmetic k3
GLOSS = {"light": ".16", "dark": ".08", "tinted": ".08", "clear": ".08"}    # top stop opacity
INVERT = ('<feComponentTransfer><feFuncR type="table" tableValues="1 0"/>'
          '<feFuncG type="table" tableValues="1 0"/><feFuncB type="table" tableValues="1 0"/>'
          '</feComponentTransfer><feColorMatrix type="hueRotate" values="180"/>'
          '<feColorMatrix type="saturate" values="1.3"/><feComponentTransfer>'
          '<feFuncR type="linear" slope="1.05"/><feFuncG type="linear" slope="1.05"/>'
          '<feFuncB type="linear" slope="1.05"/></feComponentTransfer>')
MODE_AFTER = {
    "tinted": ('<feColorMatrix type="saturate" values="0"/><feComponentTransfer>'
               '<feFuncR type="table" tableValues=".14 .9"/><feFuncG type="table" tableValues=".2 .93"/>'
               '<feFuncB type="table" tableValues=".55 1"/></feComponentTransfer>'),
    "clear": ('<feColorMatrix type="saturate" values="0"/><feComponentTransfer>'
              '<feFuncR type="table" tableValues=".62 1"/><feFuncG type="table" tableValues=".64 1"/>'
              '<feFuncB type="table" tableValues=".7 1"/><feFuncA type="linear" slope=".85"/>'
              '</feComponentTransfer>'),
}


def excluded(name):
    return name.lower().startswith(("org.novrin.", "novrin"))


def wrap(text, mode, invert):
    """The polish around one WhiteSur SVG (its text), as a 64x64 SVG with no external refs."""
    text = re.sub(r"<\?xml.*?\?>", "", text, flags=re.S)
    text = re.sub(r"<!DOCTYPE[^\[>]*(\[.*?\])?\s*>", "", text, flags=re.S)
    p = "ngg-"  # id prefix of the polish; never one the icon already uses
    i = 0
    while p in text:
        i += 1
        p = f"ngg{i}-"
    m = re.search(r"<svg\b([^>]*)>", text)
    if not m:
        raise ValueError("no <svg> element")
    attrs = m.group(1)
    vb = re.search(r'\bviewBox\s*=\s*["\']([^"\']+)', attrs)
    w = re.search(r'\bwidth\s*=\s*["\']([\d.]+)', attrs)
    h = re.search(r'\bheight\s*=\s*["\']([\d.]+)', attrs)
    vbox = vb.group(1) if vb else f"0 0 {w.group(1) if w else 64} {h.group(1) if h else 64}"
    attrs = re.sub(r'\s(width|height|viewBox|x|y|id)\s*=\s*("[^"]*"|\'[^\']*\')', "", attrs)
    original = (text[:m.start()] + f'<svg id="{p}o" x="0" y="0" width="64" height="64" viewBox="{vbox}"{attrs}>'
                + text[m.end():])
    before = INVERT if mode == "dark" and invert else ""
    after = MODE_AFTER.get(mode, "")
    return f'''<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="64" height="64" viewBox="0 0 64 64">
<defs>
<filter id="{p}mode" x="0" y="0" width="64" height="64" filterUnits="userSpaceOnUse" color-interpolation-filters="sRGB">{before}{after or '<feOffset/>'}</filter>
<filter id="{p}p" x="-4" y="-4" width="72" height="72" filterUnits="userSpaceOnUse" color-interpolation-filters="sRGB">
<feMorphology in="SourceAlpha" operator="erode" radius="1.1" result="in"/><feComposite in="SourceAlpha" in2="in" operator="out" result="rim"/>
<feGaussianBlur in="SourceAlpha" stdDeviation=".9" result="b"/>
<feSpecularLighting in="b" surfaceScale="3" specularConstant="1.2" specularExponent="34" lighting-color="#fff" result="s"><feDistantLight azimuth="235" elevation="28"/></feSpecularLighting>
<feComposite in="s" in2="rim" operator="in" result="s2"/>
<feColorMatrix in="SourceGraphic" type="saturate" values="1.18" result="sat"/>
<feComponentTransfer in="sat" result="con"><feFuncR type="linear" slope="1.08" intercept="-.035"/><feFuncG type="linear" slope="1.08" intercept="-.035"/><feFuncB type="linear" slope="1.08" intercept="-.035"/></feComponentTransfer>
<feComposite in="con" in2="s2" operator="arithmetic" k2="1" k3="{RIM_LIGHT[mode]}"/></filter>
<filter id="{p}w" x="0" y="0" width="64" height="64" filterUnits="userSpaceOnUse"><feColorMatrix type="matrix" values="0 0 0 0 1 0 0 0 0 1 0 0 0 0 1 0 0 0 1 0"/></filter>
<linearGradient id="{p}g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="{GLOSS[mode]}"/><stop offset=".45" stop-color="#fff" stop-opacity=".02"/><stop offset=".55" stop-color="#fff" stop-opacity="0"/></linearGradient>
<mask id="{p}m" maskUnits="userSpaceOnUse" x="0" y="0" width="64" height="64"><use xlink:href="#{p}o" filter="url(#{p}w)"/></mask>
</defs>
<g filter="url(#{p}mode)"><g filter="url(#{p}p)"><g>{original}</g></g>
<rect width="64" height="64" fill="url(#{p}g)" mask="url(#{p}m)"/></g></svg>
'''


def desktop_icons(dirs):
    """Icon= of the [Desktop Entry] group of every .desktop file under dirs (bare names only)."""
    names = set()
    for top in dirs:
        for root, _, files in os.walk(top):
            for f in files:
                if not f.endswith(".desktop"):
                    continue
                group = None
                try:
                    lines = Path(root, f).read_text(encoding="utf-8", errors="replace").splitlines()
                except OSError:
                    continue
                for line in lines:
                    line = line.strip()
                    if line.startswith("["):
                        group = line
                    elif group == "[Desktop Entry]" and line.startswith("Icon="):
                        value = line[len("Icon="):].strip()
                        if value and "/" not in value and not re.search(r"\.(svgz?|png|xpm)$", value):
                            names.add(value)
    return names


def plan(src, names):
    """{rendered name: [alias names]} for every name WhiteSur draws; links resolved."""
    scalable = src / "apps" / "scalable"
    real_dir = scalable.resolve()
    # Icon lookup ignores Context and these themes come before WhiteSur, so a name WhiteSur also
    # draws as an action, status, device, place or mime icon (printer, utilities-terminal,
    # dialog-information) would turn toolbars and the tray into glossy app tiles: leave those,
    # and every -symbolic name (it must stay recolourable), to WhiteSur.
    elsewhere = {Path(f).stem for top in src.iterdir() if top.is_dir() and top.name not in ("apps", "apps@2x")
                 for _, _, files in os.walk(top) for f in files}
    by_target = {}
    for name in sorted(names):
        path = scalable / f"{name}.svg"
        if excluded(name) or name.endswith("-symbolic") or name in elsewhere or not path.exists():
            continue
        by_target.setdefault(path.resolve(), []).append(name)
    renders = {}
    for target, aliases in by_target.items():
        own = target.stem
        if target.parent != real_dir or target.suffix != ".svg" or excluded(own):
            own = aliases[0]  # drawn outside apps/scalable: named after the first name using it
        renders[own] = (target, [a for a in aliases if a != own])
    return renders


def write_theme(theme_dir, theme, name, inherits, sizes, license_text, source_note, status):
    dirs = [f"apps/{s}" for s in sizes] + (["status"] if status else [])
    index = ["[Icon Theme]", f"Name={name}", f"Comment={COMMENT}", f"Inherits={inherits}",
             f"Directories={','.join(dirs)}", ""]
    for s in sizes:
        index += [f"[apps/{s}]", f"Size={s}", "Type=Fixed", "Context=Applications", ""]
    if status:  # Novrin's own tray and status icons, linked in so they win over WhiteSur's
        index += ["[status]", "Size=64", "MinSize=16", "MaxSize=512", "Type=Scalable", "Context=Status", ""]
        (theme_dir / "status").symlink_to(status.resolve(), target_is_directory=True)
    (theme_dir / "index.theme").write_text("\n".join(index), encoding="utf-8")
    (theme_dir / "COPYING").write_text(license_text, encoding="utf-8")
    (theme_dir / "NOTICE").write_text(
        f"{name} ({theme})\n\n"
        "These icons are derived from WhiteSur-icon-theme by vinceliuice, licensed under the\n"
        "GNU General Public License version 3 (GPL-3.0); the licence text is in COPYING.\n"
        f"Source: {SOURCE_URL}\n"
        f"Version used: {source_note}\n\n"
        "What Novrin changed (desktop/shell/runtime/tools/make-goldengate-icons.py):\n"
        "- a lit glass rim around each icon's edge and a soft gloss over its top half;\n"
        "- colour and contrast raised slightly (saturation 1.18, contrast 1.08);\n"
        "- a filter per mode: light as drawn; dark inverts a few pale icons with their hue kept;\n"
        "  tinted washes the icon into a blue tint; clear makes it pale and slightly see-through;\n"
        "- the SVGs are rendered to PNG at fixed sizes with rsvg-convert.\n"
        "Novrin's changes are under the same licence, GPL-3.0.\n",
        encoding="utf-8")


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--src", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--applications", required=True, nargs="+", type=Path)
    ap.add_argument("--extra", nargs="*", default=[])
    ap.add_argument("--sizes", default="16,22,24,32,48,64,128,256")
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 1)
    ap.add_argument("--license", required=True, type=Path)
    ap.add_argument("--source-note", required=True)
    ap.add_argument("--emit-svg", action="store_true")
    ap.add_argument("--dark-invert", nargs="*", default=[], metavar="NAME",
                    help="more names to invert in the dark theme, besides DARK_INVERT")
    ap.add_argument("--status-from", nargs=2, type=Path, metavar=("LIGHT", "DARK"),
                    help="status-icon folders to link in: LIGHT for the light theme, DARK for the others")
    a = ap.parse_args(argv)

    dark_invert = DARK_INVERT | set(a.dark_invert)
    rsvg = shutil.which("rsvg-convert")
    if not rsvg:
        sys.exit("make-goldengate-icons: rsvg-convert is missing (librsvg2-tools)")
    sizes = sorted({int(s) for s in a.sizes.split(",") if s.strip()})
    if not sizes or min(sizes) < 1:
        sys.exit(f"make-goldengate-icons: bad --sizes {a.sizes}")
    license_text = a.license.read_text(encoding="utf-8")
    renders = plan(a.src, desktop_icons(a.applications) | set(a.extra))
    if not renders:
        sys.exit(f"make-goldengate-icons: no icon of the applications is in {a.src}/apps/scalable")

    jobs = []
    for theme, mode, name, inherits in THEMES:
        theme_dir = a.out / theme
        if theme_dir.exists():
            shutil.rmtree(theme_dir)
        for s in sizes:
            (theme_dir / "apps" / str(s)).mkdir(parents=True)
        status = (a.status_from[0] if mode == "light" else a.status_from[1]) if a.status_from else None
        write_theme(theme_dir, theme, name, inherits, sizes, license_text, a.source_note, status)
        if a.emit_svg:
            (theme_dir / "wrappers").mkdir()
        for own, (target, aliases) in renders.items():
            invert = own in dark_invert or any(x in dark_invert for x in aliases)
            svg = wrap(target.read_text(encoding="utf-8"), mode, invert)
            if a.emit_svg:
                (theme_dir / "wrappers" / f"{own}.svg").write_text(svg, encoding="utf-8")
            for s in sizes:
                jobs.append((svg, s, theme_dir / "apps" / str(s), own, aliases))

    def render(job):
        svg, size, folder, own, aliases = job
        out = folder / f"{own}.png"
        r = subprocess.run([rsvg, "-w", str(size), "-h", str(size), "-o", str(out)],
                           input=svg.encode("utf-8"), capture_output=True)
        if r.returncode != 0 or not out.is_file() or out.stat().st_size == 0:
            return f"{out}: {r.stderr.decode('utf-8', 'replace').strip() or 'no output'}"
        for alias in aliases:
            (folder / f"{alias}.png").symlink_to(f"{own}.png")
        return None

    with ThreadPoolExecutor(max_workers=max(1, a.jobs)) as pool:
        errors = [e for e in pool.map(render, jobs) if e]
    if errors:
        for e in errors:
            print(f"make-goldengate-icons: render failed: {e}", file=sys.stderr)
        sys.exit(f"make-goldengate-icons: {len(errors)} of {len(jobs)} renders failed")
    names = len(renders) + sum(len(al) for _, al in renders.values())
    files = sum(1 for theme, *_ in THEMES for f in (a.out / theme).rglob("*") if not f.is_dir())
    print(f"make-goldengate-icons: {names} icons ({len(renders)} drawings), {len(sizes)} sizes, "
          f"{len(THEMES)} themes, {files} files in {a.out}")


if __name__ == "__main__":
    main(sys.argv[1:])
