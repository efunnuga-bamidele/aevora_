#!/usr/bin/env python3
"""Remove the stock (Fedora, Aurora, KDE) looks so every theme list offers Novrin's only.

Usage: prune-looks.py ROOT    (ROOT is / in the image build; a scratch tree in the tests)

Each folder is pruned by an allow-list: anything named novrin... (any case) stays, and so
do the named fallbacks Plasma needs (checked against Plasma 6.8 sources, FIXES R5-looks):
  - Global Theme org.kde.breeze.desktop: the hard-coded fallback package of every Global
    Theme (lock screen, logout, OSD, window switcher, prelayout). It cannot be hidden: a
    package marked isHidden is invalid to KPackage, so it would stop being a fallback.
  - Plasma style "default" (Breeze): libplasma's fallback for any missing SVG. The Plasma
    style list reads metadata.json and has no hidden flag, so it stays listed.
  - Icon themes hicolor, default, breeze, breeze-dark, Adwaita and every theme a kept theme
    inherits: the fallback chain (Novrin inherits breeze, NovrinDark breeze-dark). They are
    marked Hidden=true, which the Icons and Cursors pages honour and lookups ignore.
  - breeze_cursors: the cursor of every Novrin look.
  - The looks Novrin offers on purpose (WhiteSur, Fluent, Colloid, Papirus).
Then it checks that every remaining Global Theme, and the system defaults, name only items
that still exist, and stops the build (exit 1) if not.
"""
import configparser
import os
import pathlib
import re
import shutil
import sys

ROOT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "/")
SHARE = ROOT / "usr/share"
PROFILE = SHARE / "kde-settings/kde-profile/default/xdg"
LOOK_SETS = ("WhiteSur", "Fluent", "Colloid", "Papirus", "ePapirus")  # Novrin's curated looks

LNF = SHARE / "plasma/look-and-feel"
DESKTOPTHEME = SHARE / "plasma/desktoptheme"
COLORS = SHARE / "color-schemes"
ICONS = SHARE / "icons"
AURORAE = SHARE / "aurorae/themes"
KVANTUM = SHARE / "Kvantum"
WALLPAPERS = SHARE / "wallpapers"
BACKGROUNDS = SHARE / "backgrounds"
SDDM_THEMES = SHARE / "sddm/themes"

ICON_FALLBACKS = {"hicolor", "default", "breeze", "breeze-dark", "breeze_cursors", "Adwaita"}
# Kept for the fallback chain only, so hidden from the Icons and Cursors pages.
ICON_HIDE = {"breeze", "breeze-dark", "Adwaita"}

removed = []
failures = []


def is_novrin(name):
    return name.lower().startswith(("novrin", "org.novrin."))


def is_look_set(name):
    # Fluent's install.sh keeps the icons in hidden shared bases (.Fluent-base, .Fluent-light-base,
    # .Fluent-dark-base) that Fluent, Fluent-light and Fluent-dark link into (R22: pruning them
    # left every Fluent icon a dangling link).
    return name.lstrip(".").startswith(LOOK_SETS)


def remove(path):
    rel = "/" + str(path.relative_to(ROOT)).lstrip("/")
    print(f"prune-looks: removing {rel}")
    if path.is_symlink() or path.is_file():
        path.unlink()
    else:
        shutil.rmtree(path)
    removed.append(rel)


def prune(folder, keep):
    if not folder.is_dir():
        return
    for entry in sorted(folder.iterdir()):
        if not keep(entry.name):
            remove(entry)


def ini(path):
    c = configparser.ConfigParser(interpolation=None, strict=False, delimiters=("=",))
    c.optionxform = str
    try:
        c.read(path, encoding="utf-8")
    except (configparser.Error, UnicodeDecodeError):
        pass
    return c


def inherits(theme):
    c = ini(ICONS / theme / "index.theme")
    value = c.get("Icon Theme", "Inherits", fallback="")
    return [t.strip() for t in value.split(",") if t.strip()]


def set_hidden(index):
    text = index.read_text(encoding="utf-8")
    lines = text.splitlines()
    try:
        start = lines.index("[Icon Theme]")
    except ValueError:
        failures.append(f"{index}: no [Icon Theme] group to hide")
        return
    end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("[")), len(lines))
    body = [line for line in lines[start + 1:end] if not re.match(r"^Hidden\s*=", line)]
    lines[start + 1:end] = ["Hidden=true"] + body
    if index.is_symlink():  # write our own copy, never through a link
        index.unlink()
    index.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"prune-looks: hiding /{index.relative_to(ROOT)}")


# --- Removal ------------------------------------------------------------------------
prune(LNF, lambda n: is_novrin(n) or n == "org.kde.breeze.desktop")
prune(DESKTOPTHEME, lambda n: is_novrin(n) or n == "default")
prune(COLORS, is_novrin)
prune(AURORAE, lambda n: is_novrin(n) or is_look_set(n))
prune(KVANTUM, is_novrin)
prune(BACKGROUNDS, is_novrin)

# Icon and cursor themes: the allow-list plus everything it inherits, however deep.
if ICONS.is_dir():
    present = {p.name for p in ICONS.iterdir()}
    keep = {n for n in present if is_novrin(n) or is_look_set(n) or n in ICON_FALLBACKS}
    queue = list(keep)
    while queue:
        for parent in inherits(queue.pop()):
            if parent in present and parent not in keep:
                keep.add(parent)
                queue.append(parent)
    prune(ICONS, lambda n: n in keep)
    for theme in sorted(ICON_HIDE):
        if (ICONS / theme / "index.theme").is_file():
            set_hidden(ICONS / theme / "index.theme")

# Wallpapers: Novrin's, the Default link to it, and Next as a link to it too: Next is the
# Breeze Global Theme's wallpaper and libplasma's last resort. The wallpaper page lists a
# linked folder once, by its target.
prune(WALLPAPERS, lambda n: is_novrin(n) or n == "Default")
if (WALLPAPERS / "Novrin").is_dir():
    (WALLPAPERS / "Next").symlink_to("Novrin")

# SDDM themes only where SDDM is not the login screen (Novrin uses Plasma Login).
dm = ROOT / "etc/systemd/system/display-manager.service"
if SDDM_THEMES.is_dir():
    if dm.is_symlink() and "sddm" in os.readlink(dm):
        print("prune-looks: SDDM is the login screen; its themes stay")
    else:
        prune(SDDM_THEMES, is_novrin)

# The Breeze Global Theme stays (fallback, see above); its colour scheme is gone, so if it
# is chosen it brings Novrin Dawn's colours instead of naming a missing scheme.
breeze_defaults = LNF / "org.kde.breeze.desktop/contents/defaults"
if breeze_defaults.is_file():
    text = breeze_defaults.read_text(encoding="utf-8")
    new = re.sub(r"(?m)^ColorScheme=Breeze\w*$", "ColorScheme=NovrinDawn", text)
    if new != text:
        breeze_defaults.write_text(new, encoding="utf-8")
        print("prune-looks: Breeze Global Theme now names the NovrinDawn colour scheme")

# --- Checks -------------------------------------------------------------------------
def names(folder):
    return sorted(p.name for p in folder.iterdir()) if folder.is_dir() else []


def need(ok, message):
    if not ok:
        failures.append(message)


need((LNF / "org.kde.breeze.desktop/metadata.json").is_file(), "Breeze fallback Global Theme missing")
need((DESKTOPTHEME / "default").is_dir(), "Plasma fallback style 'default' missing")
for theme in ("breeze", "breeze-dark"):
    need(ini(ICONS / theme / "index.theme").get("Icon Theme", "Hidden", fallback="") == "true",
         f"icon theme {theme} missing or not hidden")
need((ICONS / "breeze_cursors/cursors").is_dir(), "breeze_cursors missing")
for n in names(LNF):
    need(is_novrin(n) or n == "org.kde.breeze.desktop", f"stock Global Theme left: {n}")
for n in names(COLORS):
    need(is_novrin(n), f"stock colour scheme left: {n}")
for n in names(DESKTOPTHEME):
    need(is_novrin(n) or n == "default", f"stock Plasma style left: {n}")
for n in names(KVANTUM):
    need(is_novrin(n), f"stock Kvantum theme left: {n}")
for n in names(WALLPAPERS):
    target = (WALLPAPERS / n).resolve()
    need(is_novrin(n) or ((WALLPAPERS / n).is_symlink() and target == (WALLPAPERS / "Novrin").resolve()),
         f"stock wallpaper left: {n}")
for theme in names(ICONS):
    for parent in inherits(theme):
        need("/usr/share/icons/" + parent not in removed, f"icon theme {theme} inherits removed {parent}")


def lookup(kind, value):
    """Path that must exist for a setting, or None when the setting names nothing removable."""
    if not value:
        return None
    if kind == "lnf":
        return LNF / value / "metadata.json"
    if kind == "colors":
        return COLORS / f"{value}.colors"
    if kind == "icons":
        return ICONS / value / "index.theme"
    if kind == "cursor":
        return ICONS / value / "cursors"
    if kind == "plasma":
        return DESKTOPTHEME / value
    if kind == "aurorae":
        return AURORAE / value[len("__aurorae__svg__"):] if value.startswith("__aurorae__svg__") else None
    if kind == "splash":
        return None if value == "None" else LNF / value / "contents/splash/Splash.qml"
    if kind == "wallpaper":
        if value.startswith(("file://", "/")):
            return ROOT / value.removeprefix("file://").lstrip("/")
        return WALLPAPERS / value
    if kind == "style":
        return KVANTUM if value.startswith("kvantum") else None
    return None


SETTINGS = {  # (config file, group, key): kind
    ("kdeglobals", "KDE", "LookAndFeelPackage"): "lnf",
    ("kdeglobals", "KDE", "DefaultLightLookAndFeel"): "lnf",
    ("kdeglobals", "KDE", "DefaultDarkLookAndFeel"): "lnf",
    ("kdeglobals", "KDE", "widgetStyle"): "style",
    ("kdeglobals", "General", "ColorScheme"): "colors",
    ("kdeglobals", "Icons", "Theme"): "icons",
    ("plasmarc", "Theme", "name"): "plasma",
    ("kcminputrc", "Mouse", "cursorTheme"): "cursor",
    ("kwinrc", "org.kde.kdecoration2", "theme"): "aurorae",
    ("ksplashrc", "KSplash", "Theme"): "splash",
    (None, "Wallpaper", "Image"): "wallpaper",
}


def check_settings(where, lookup_value):
    for (cfg, group, key), kind in SETTINGS.items():
        path = lookup(kind, lookup_value(cfg, group, key))
        if path is not None and not (path.exists() and (kind != "style" or any(path.iterdir()))):
            failures.append(f"{where}: {cfg or ''}[{group}] {key} names a missing item ({path.relative_to(ROOT)})")


# Every remaining Global Theme's defaults ("[kdeglobals][General]" groups, "[Wallpaper]").
for n in names(LNF):
    d = ini(LNF / n / "contents/defaults")

    def from_defaults(cfg, group, key, d=d):
        section = f"{cfg}][{group}" if cfg else group
        return d.get(section, key, fallback="")
    check_settings(f"Global Theme {n}", from_defaults)

# The system defaults new users start from.
for folder in (ROOT / "etc/xdg", PROFILE):
    def from_config(cfg, group, key, folder=folder):
        return ini(folder / cfg).get(group, key, fallback="") if cfg else ""
    check_settings(str(folder.relative_to(ROOT)), from_config)

# No configuration file may still point at a removed wallpaper, background or theme path.
removed_paths = [p for p in removed if p.startswith(("/usr/share/wallpapers/", "/usr/share/backgrounds/"))]
for folder in (ROOT / "etc/xdg", PROFILE, ROOT / "usr/lib/plasmalogin", ROOT / "etc/plasmalogin.conf.d", LNF):
    if not folder.is_dir():
        continue
    for f in folder.rglob("*"):
        if not f.is_file() or f.is_symlink() or f.stat().st_size > 1_000_000:
            continue
        try:
            text = f.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        for p in removed_paths:
            if re.search(re.escape(p) + r"(?=$|[/\"'\s])", text, re.M):
                failures.append(f"/{f.relative_to(ROOT)} still points at removed {p}")

print(f"prune-looks: {len(removed)} removed")
for message in failures:
    print(f"prune-looks: FAIL {message}", file=sys.stderr)
sys.exit(1 if failures else 0)
