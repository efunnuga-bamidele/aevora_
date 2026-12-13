#!/usr/bin/env python3
"""Novrin rename: carry what a person set up under the Aevora names over to the Novrin names.

1. Settings values that name an old theme, package, script or launcher get the Novrin name, only
   where the Novrin twin is installed (otherwise the value stays and a line is logged):
   kdeglobals [KDE] LookAndFeelPackage, DefaultLightLookAndFeel, DefaultDarkLookAndFeel, widgetStyle,
   [General] ColorScheme, [Icons] Theme; kcminputrc [Mouse] cursorTheme; kwinrc
   [org.kde.kdecoration2] theme and [Plugins] <script>Enabled keys; plasmarc [Theme] name;
   ksplashrc [KSplash] Theme; the lock screen's and the desktop's wallpaper (kscreenlockerrc and
   plasma-org.kde.plasma.desktop-appletsrc, which plasmashell has not read yet: novrin-user-updates
   runs before it); widget and containment plugin= in that file (twin under plasma/plasmoids);
   Kvantum/kvantum.kvconfig theme; desktop IDs in mimeapps.list.
   The lists in that file (lists(), also run alone by novrin-tray-and-pins.py): the system tray's
   item lists (shownItems, hiddenItems, extraItems, knownItems), on its inner containment (older
   Plasma) or on the tray itself (a containment nested in the panel's applet, Plasma 6.8), and the
   dock's launchers and Start's favorites (applications:org.aevora.X.desktop, or the bare desktop
   ID, twin under applications/), item by item, in order, a duplicate the rename leaves keeping its
   first place.
2. ~/.config/autostart entries named after an old launcher take the new name (contents renamed,
   so a hidden override still hides the Novrin entry); a symlink points at the renamed target.
3. Folders: ~/.config/aevora, ~/.local/state/aevora, ~/.local/share/aevora (and Shield's
   aevora-shield folders, Welcome's done marker) move to their novrin names.
4. Units a person enabled under an aevora-* name (novrin-shield realtime on) are enabled under the
   novrin-* name and started; the old link goes when its unit is gone.
Nothing that already exists at a new name is ever overwritten: the old one stays and
"kept <old>: <new> exists" is logged. A new folder that already exists (made at login before this
ran) gets each old entry it lacks; the old folder goes once it is empty. A second run, or one after an interrupted run, finds nothing
left to do. Log lines go to stderr (kconf_update reads a script's stdout as settings).
The rename rules are tools/rebrand/rename-map.tsv, case-preserving, copied here (the image cannot
read the repository). XDG_DATA_DIRS, XDG_CONFIG_DIRS and the XDG_*_HOME variables are honoured.
"""
import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile

PAIRS = (("aevora", "novrin"), ("Aevora", "Novrin"), ("AEVORA", "NOVRIN"))  # org.aevora. is covered by aevora
LOG = "novrin-rename"


def renamed(text):
    for old, new in PAIRS:
        text = text.replace(old, new)
    return text


def is_old(text):
    return any(old in text for old, _ in PAIRS)


def log(msg):
    print(f"{LOG}: {msg}", file=sys.stderr)


class Home:
    def __init__(self):
        home = os.path.expanduser("~")
        self.config = os.environ.get("XDG_CONFIG_HOME") or os.path.join(home, ".config")
        self.data = os.environ.get("XDG_DATA_HOME") or os.path.join(home, ".local", "share")
        self.state = os.environ.get("XDG_STATE_HOME") or os.path.join(home, ".local", "state")
        sys_data = (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
        self.data_dirs = [self.data] + [d for d in sys_data if d]
        sys_conf = (os.environ.get("XDG_CONFIG_DIRS") or "/etc/xdg").split(":")
        self.config_dirs = [self.config] + [d for d in sys_conf if d]
        self.icon_dirs = [os.path.join(home, ".icons")] + [os.path.join(d, "icons") for d in self.data_dirs]

    def in_data(self, rel):
        return any(os.path.exists(os.path.join(d, rel)) for d in self.data_dirs)


def twin_check(home, kind):
    """A function telling whether the Novrin value `v` is installed, for one kind of setting."""
    def wallpaper(v):
        if v.startswith("file://") or v.startswith("/"):
            return os.path.exists(v[7:] if v.startswith("file://") else v)
        return home.in_data(os.path.join("wallpapers", v))
    return {
        "lnf": lambda v: home.in_data(os.path.join("plasma", "look-and-feel", v)),
        "colors": lambda v: home.in_data(os.path.join("color-schemes", v + ".colors")),
        "icons": lambda v: any(os.path.isdir(os.path.join(d, v)) for d in home.icon_dirs),
        "aurorae": lambda v: v.startswith("__aurorae__svg__")
        and home.in_data(os.path.join("aurorae", "themes", v[len("__aurorae__svg__"):])),
        "desktoptheme": lambda v: home.in_data(os.path.join("plasma", "desktoptheme", v)),
        "kvantum": lambda v: os.path.isdir(os.path.join(home.config, "Kvantum", v)) or home.in_data(os.path.join("Kvantum", v)),
        # widgetStyle names a Qt style plugin; the image sets "kvantum" and no Novrin-named style exists.
        "style": lambda v: False,
        "wallpaper": wallpaper,
        "plasmoid": lambda v: home.in_data(os.path.join("plasma", "plasmoids", v)),
    }[kind]


# (file under ~/.config, section (exact, or a regex when it starts with ^), keys, kind)
SETTINGS = (
    ("kdeglobals", "[KDE]", ("LookAndFeelPackage", "DefaultLightLookAndFeel", "DefaultDarkLookAndFeel"), "lnf"),
    ("kdeglobals", "[KDE]", ("widgetStyle",), "style"),
    ("kdeglobals", "[General]", ("ColorScheme",), "colors"),
    ("kdeglobals", "[Icons]", ("Theme",), "icons"),
    ("kcminputrc", "[Mouse]", ("cursorTheme",), "icons"),
    ("kwinrc", "[org.kde.kdecoration2]", ("theme",), "aurorae"),
    ("plasmarc", "[Theme]", ("name",), "desktoptheme"),
    ("ksplashrc", "[KSplash]", ("Theme",), "lnf"),
    ("kscreenlockerrc", "[Greeter][Wallpaper][org.kde.image][General]", ("Image", "PreviewImage"), "wallpaper"),
    ("plasma-org.kde.plasma.desktop-appletsrc", r"^\[Containments\]\[[^]]+\]\[Wallpaper\]\[org\.kde\.image\]\[General\]$",
     ("Image", "PreviewImage"), "wallpaper"),
    (os.path.join("Kvantum", "kvantum.kvconfig"), "[General]", ("theme",), "kvantum"),
    # Widgets and containments: a plugin that is not installed loads as a placeholder that does not
    # report its type, so the Plasma update could not find it; renamed here, before plasmashell
    # starts, the applet keeps its id (settings, shortcuts, panel order, desktop position).
    ("plasma-org.kde.plasma.desktop-appletsrc", r"^\[Containments\]\[[^]]+\](\[Applets\]\[[^]]+\])*$", ("plugin",), "plasmoid"),
)
MIME_SECTIONS = ("[Default Applications]", "[Added Associations]", "[Removed Associations]")
# The system tray's item lists, comma-separated widget ids, live in its containment's General group:
# a containment of its own ([Containments][N][General], the one the panel's tray names in
# SystrayContainmentId) on older Plasma, or the tray itself, a containment nested in the panel's
# applet slot ([Containments][N][Applets][M][General], no SystrayContainmentId) on Plasma 6.8.
TRAY_SECTION = r"^\[Containments\]\[[^]]+\](\[Applets\]\[[^]]+\])*\[General\]$"
TRAY_LISTS = ("shownItems", "hiddenItems", "extraItems", "knownItems")
# Launcher pins (dock, task manager) and Start favourites: an applet's [Configuration][General],
# comma-separated, each applications:<desktop ID> or a bare desktop ID.
PIN_SECTION = r"^\[Containments\]\[[^]]+\](\[Applets\]\[[^]]+\])*\[Configuration\]\[General\]$"
PIN_LISTS = ("launchers", "favorites")
# The tray cap (lib/novrin/tray-cap.js) keeps its state in four keys of the same General group; on a
# renamed machine they are still stored under the old prefix, so the cap saw no limit.
TRAY_KEYS = tuple(PAIRS[0][0] + suffix for suffix in ("AppIconLimit", "CappedItems", "UserReleased", "LastWritten"))
DROP = object()  # edit() returns it to delete the line
# A pin's desktop ID after the rename: org.novrin.<name>.desktop or novrin-<name>.desktop, as the
# old ones were org.aevora.<name>.desktop and aevora-<name>.desktop.
PIN = re.compile(rf"^(applications:)?((?:org\.{PAIRS[0][1]}\.|{PAIRS[0][1]}-)[^/:,]+\.desktop)$")


def pin_id(item):
    """A pin without its applications: prefix, so the bare and the prefixed form compare equal."""
    return item[len("applications:"):] if item.startswith("applications:") else item


def tray_items(value, installed, where, key=lambda item: item):
    """Each old id whose twin is installed takes the new id, in place. When the old and the new id
    both end up in the list, the first stays and the later ones go (items compare by key(item)).
    Every other item stays."""
    items = value.split(",") if value else []
    targets = set()
    for item in items:
        if is_old(item):
            if installed(renamed(item)):
                targets.add(key(renamed(item)))
            else:
                log(f"kept {where}={item}: {renamed(item)} is not installed")
    out = []
    for item in items:
        item = renamed(item) if key(renamed(item)) in targets and is_old(item) else item
        if key(item) in targets and key(item) in [key(o) for o in out]:
            continue
        out.append(item)
    return ",".join(out)


def read_lines(path):
    if os.path.islink(path) or not os.path.isfile(path):
        return None
    try:
        with open(path, encoding="utf-8", newline="") as fh:
            return fh.read().splitlines(keepends=True)
    except UnicodeDecodeError:
        return None


def write_lines(path, lines):
    mode = os.stat(path).st_mode & 0o7777
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".novrin-rename-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="") as fh:
            fh.writelines(lines)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except OSError:
        os.unlink(tmp)
        raise


def section_matches(want, current):
    if current is None:
        return False
    return re.match(want, current) is not None if want.startswith("^") else want == current


def edit_file(path, edit):
    """edit(section, key, value, section_keys) returns a new (key, value) or None to keep the line.
    section_keys: the keys already in the line's section, so a renamed key never replaces one."""
    lines = read_lines(path)
    if lines is None:
        return
    keys, current = {}, None
    for line in lines:
        body = line.rstrip("\r\n")
        if body.startswith("["):
            current = body.strip()
        elif "=" in body and not body.lstrip().startswith("#"):
            keys.setdefault(current, set()).add(body.split("=", 1)[0].strip())
    out, current, changed = [], None, False
    for line in lines:
        body = line.rstrip("\r\n")
        if body.startswith("["):
            current = body.strip()
        elif "=" in body and not body.lstrip().startswith("#"):
            key, _, value = body.partition("=")
            new = edit(current, key.strip(), value, keys.get(current, set()))
            if new is DROP:
                changed = True
                continue
            if new is not None and new != (key.strip(), value):
                line = f"{new[0]}={new[1]}" + line[len(body):]
                changed = True
        out.append(line)
    if changed:
        write_lines(path, out)


def settings(home):
    by_file = {}
    for name, section, keys, kind in SETTINGS:
        by_file.setdefault(name, []).append((section, keys, twin_check(home, kind)))

    for name, rules in by_file.items():
        path = os.path.join(home.config, name)

        def edit(current, key, value, _keys, rules=rules, path=path):
            for section, keys, installed in rules:
                if key in keys and section_matches(section, current) and is_old(value):
                    if installed(renamed(value)):
                        return key, renamed(value)
                    log(f"kept {path} {current} {key}={value}: {renamed(value)} is not installed")
            return None
        edit_file(path, edit)

    kwinrc = os.path.join(home.config, "kwinrc")

    def plugins(current, key, value, keys):
        if current != "[Plugins]" or not key.endswith("Enabled") or not is_old(key):
            return None
        new = renamed(key)
        script = new[:-len("Enabled")]
        if new in keys:
            log(f"kept {kwinrc} [Plugins] {key}: {new} exists")
        elif not home.in_data(os.path.join("kwin", "scripts", script)):
            log(f"kept {kwinrc} [Plugins] {key}: {script} is not installed")
        else:
            return new, value
        return None
    edit_file(kwinrc, plugins)

    lists(home)

    apps = app_check(home)
    mimeapps = os.path.join(home.config, "mimeapps.list")

    def mime(current, key, value, _keys):
        if current not in MIME_SECTIONS:
            return None
        items = []
        for item in value.split(";"):
            if is_old(item):
                if apps(renamed(item)):
                    item = renamed(item)
                else:
                    log(f"kept {mimeapps} {key}={item}: {renamed(item)} is not installed")
            items.append(item)
        return key, ";".join(items)
    edit_file(mimeapps, mime)


def app_check(home):
    """A function telling whether the desktop ID `d` is installed (under any applications/ folder)."""
    return lambda d: any(os.path.exists(os.path.join(x, "applications", d)) for x in home.data_dirs)


def lists(home):
    """The tray's item lists and cap keys and the launcher pins and favourites in the applets file."""
    appletsrc = os.path.join(home.config, "plasma-org.kde.plasma.desktop-appletsrc")
    plasmoid = twin_check(home, "plasmoid")
    apps = app_check(home)

    def pinned(item):
        match = PIN.match(item)
        return match is not None and apps(match.group(2))

    def edit(current, key, value, keys):
        if key in TRAY_KEYS and section_matches(TRAY_SECTION, current):
            # the value stays as it is; a key already at the new name wins and the old line goes
            return DROP if renamed(key) in keys else (renamed(key), value)
        if key in TRAY_LISTS and section_matches(TRAY_SECTION, current):
            return key, tray_items(value, plasmoid, f"{appletsrc} {current} {key}")
        if key in PIN_LISTS and section_matches(PIN_SECTION, current):
            return key, tray_items(value, pinned, f"{appletsrc} {current} {key}", pin_id)
        return None
    edit_file(appletsrc, edit)


def autostart(home):
    folder = os.path.join(home.config, "autostart")
    for old in sorted(glob.glob(os.path.join(glob.escape(folder), "*.desktop"))):
        name = os.path.basename(old)
        if not is_old(name):
            continue
        new = os.path.join(folder, renamed(name))
        if os.path.lexists(new):
            log(f"kept {old}: {new} exists")
            continue
        twin = [os.path.join(d, "applications", renamed(name)) for d in home.data_dirs]
        twin += [os.path.join(d, "autostart", renamed(name)) for d in home.config_dirs[1:]]
        if not any(os.path.exists(t) for t in twin):
            log(f"kept {old}: {renamed(name)} is not installed")
            continue
        if os.path.islink(old):
            target = renamed(os.readlink(old))
            if not os.path.exists(os.path.join(folder, target)):
                log(f"kept {old}: {target} does not exist")
                continue
            os.symlink(target, new)
        else:
            lines = read_lines(old)
            if lines is None:
                continue
            with open(new, "x", encoding="utf-8", newline="") as fh:
                fh.writelines(renamed(l) for l in lines)
            os.chmod(new, os.stat(old).st_mode & 0o7777)
        os.unlink(old)
        log(f"moved {old} to {new}")


def folders(home):
    moves = [(home.config, "aevora"), (home.state, "aevora"), (home.data, "aevora"),
             (home.state, "aevora-shield"), (home.data, "aevora-shield"), (home.config, "aevora-welcome-done")]
    for base, name in moves:
        old, new = os.path.join(base, name), os.path.join(base, renamed(name))
        if not os.path.lexists(old):
            continue
        if not os.path.lexists(new):
            os.rename(old, new)
            log(f"moved {old} to {new}")
        elif os.path.isdir(old) and not os.path.islink(old) and os.path.isdir(new) and not os.path.islink(new):
            merge(old, new)
        else:
            log(f"kept {old}: {new} exists")


def merge(old, new):
    """Something at login made the new folder first: each old entry missing there moves in, a clash
    stays where it is (logged), and the old folder goes once it is empty."""
    for entry in sorted(os.listdir(old)):
        src, dst = os.path.join(old, entry), os.path.join(new, entry)
        if os.path.lexists(dst):
            log(f"kept {src}: {dst} exists")
            continue
        os.rename(src, dst)
        log(f"moved {src} to {dst}")
    if not os.listdir(old):
        os.rmdir(old)
        log(f"removed {old}: everything moved to {new}")


def units(home):
    started = []
    for wants in sorted(glob.glob(os.path.join(glob.escape(os.path.join(home.config, "systemd", "user")), "*.wants"))
                        + glob.glob(os.path.join(glob.escape(os.path.join(home.config, "systemd", "user")), "*.requires"))):
        for name in sorted(os.listdir(wants)):
            old = os.path.join(wants, name)
            if not is_old(name) or not os.path.islink(old):
                continue
            new = os.path.join(wants, renamed(name))
            target = os.readlink(old)
            new_target = os.path.join(os.path.dirname(target), renamed(os.path.basename(target)))
            if os.path.lexists(new):
                log(f"kept {old}: {new} exists")
                continue
            if not os.path.exists(os.path.join(wants, new_target)):
                log(f"kept {old}: {new_target} is not installed")
                continue
            os.symlink(new_target, new)
            if not os.path.exists(os.path.join(wants, target)):
                os.unlink(old)
            started.append(renamed(name))
            log(f"enabled {renamed(name)} in place of {name}")
    tool = shutil.which("systemctl")
    if started and tool:
        try:
            subprocess.run([tool, "--user", "daemon-reload"], check=False, timeout=15,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            subprocess.run([tool, "--user", "start", "--no-block"] + started, check=False, timeout=15,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except subprocess.TimeoutExpired:
            log("systemctl did not answer; the units start at the next login")


STEPS = (("settings", settings), ("autostart", autostart), ("folders", folders), ("units", units))


def main(steps=STEPS):
    home = Home()
    errors = 0
    for label, step in steps:
        try:
            step(home)
        except OSError as e:
            log(f"{label}: {e}")
            errors += 1
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
