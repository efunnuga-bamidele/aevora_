#!/usr/bin/env python3
"""Novrin R22: clean up what the removed Chromium left in a person's home.

1. ~/.local/share/applications/org.chromium.Chromium.flextop.chrome-*.desktop whose Exec runs
   org.chromium.Chromium are removed, only while that Flatpak is installed nowhere: not in
   /var/lib/flatpak, $XDG_DATA_HOME/flatpak or ~/.local/share/flatpak, and, where flatpak is on the
   PATH, neither "flatpak info --user" nor "flatpak info" finds it (no answer counts as installed).
2. The user's mimeinfo.cache is refreshed (update-desktop-database) or, without that tool, deleted;
   the system cache stays authoritative. Only when it names a Chromium launcher that is gone.
3. ~/.config/mimeapps.list: in [Default Applications] and [Added Associations], org.chromium.Chromium.desktop
   and chromium-browser.desktop are dropped from a list when that launcher no longer exists. Nothing else.
4. ~/.config/kdeglobals: keys with an empty value in [ColorEffects:Disabled] and [ColorEffects:Inactive]
   are removed, so the scheme defaults apply.
Other launchers are never touched. Runs once per person: kconf_update (named at each login by
novrin-user-updates) records the update's Id as done after the script ends, whatever its exit code
(kconfig's kconf_update.cpp leaves an Id for another try only when its script runs over 60 seconds),
so a run that fails is not tried again. On an error the script prints what failed to stderr, exits 1
and writes no stamp; the stamp in ~/.local/state/novrin only keeps a successful run from repeating.
Test hook: NOVRIN_FLATPAK_DIR replaces /var/lib/flatpak.
"""
import glob
import os
import shutil
import subprocess
import sys
import tempfile

CHROMIUM = "org.chromium.Chromium"
TARGETS = ("org.chromium.Chromium.desktop", "chromium-browser.desktop")
MIME_SECTIONS = ("[Default Applications]", "[Added Associations]")
COLOR_SECTIONS = ("[ColorEffects:Disabled]", "[ColorEffects:Inactive]")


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
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".novrin-cleanup-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="") as fh:
            fh.writelines(lines)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except OSError:
        os.unlink(tmp)
        raise


def desktop_exists(name, app_dirs):
    return any(os.path.exists(os.path.join(d, name)) for d in app_dirs)


def edit_sections(path, sections, keep_line):
    """Rewrite path, keeping each line inside `sections` only when keep_line(line body) returns the
    text to keep (or None to drop it); lines elsewhere are kept as they are."""
    lines = read_lines(path)
    if lines is None:
        return False
    out, current, changed = [], None, False
    for line in lines:
        body = line.rstrip("\r\n")
        if body.startswith("["):
            current = body.strip()
        elif current in sections:
            new = keep_line(body)
            if new != body:
                changed = True
                if new is None:
                    continue
                line = new + line[len(body):]
        out.append(line)
    if changed:
        write_lines(path, out)
    return changed


def main():
    home = os.path.expanduser("~")
    data = os.environ.get("XDG_DATA_HOME") or os.path.join(home, ".local", "share")
    state = os.environ.get("XDG_STATE_HOME") or os.path.join(home, ".local", "state")
    config = os.environ.get("XDG_CONFIG_HOME") or os.path.join(home, ".config")
    stamp = os.path.join(state, "novrin", "chromium-leftovers-cleaned")
    if os.path.exists(stamp):
        return 0
    flat_sys = os.environ.get("NOVRIN_FLATPAK_DIR") or "/var/lib/flatpak"
    flat_usr = list(dict.fromkeys([os.path.join(data, "flatpak"), os.path.join(home, ".local", "share", "flatpak")]))
    xdg_dirs = (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
    apps = os.path.join(data, "applications")
    app_dirs = [apps, os.path.join(flat_sys, "exports", "share", "applications")]
    app_dirs += [os.path.join(d, "exports", "share", "applications") for d in flat_usr]
    app_dirs += [os.path.join(d, "applications") for d in xdg_dirs if d]
    errors = 0

    def attempt(label, fn):
        nonlocal errors
        try:
            fn()
        except OSError as e:
            print(f"aevora-chromium-leftovers: {label}: {e}", file=sys.stderr)
            errors += 1

    def chromium_installed():
        if any(os.path.exists(os.path.join(d, "app", CHROMIUM)) for d in [flat_sys] + flat_usr):
            return True
        tool = shutil.which("flatpak")
        if not tool:
            return False
        for args in (["info", "--user", CHROMIUM], ["info", CHROMIUM]):
            try:
                if subprocess.run([tool] + args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                  check=False, timeout=15).returncode == 0:
                    return True
            except subprocess.TimeoutExpired:
                return True
        return False

    def launchers():
        stale = []
        for path in sorted(glob.glob(os.path.join(glob.escape(apps), f"{CHROMIUM}.flextop.chrome-*.desktop"))):
            lines = read_lines(path)
            if lines and any(l.startswith("Exec=") and CHROMIUM in l for l in lines):
                stale.append(path)
        if not stale or chromium_installed():
            return
        for path in stale:
            os.unlink(path)

    def mimeapps():
        def keep(body):
            if "=" not in body or body.lstrip().startswith("#"):
                return body
            key, _, value = body.partition("=")
            items = value.split(";")
            kept = [i for i in items if not (i in TARGETS and not desktop_exists(i, app_dirs))]
            if kept == items:
                return body
            if not any(kept):
                return None
            return f"{key}={';'.join(kept)}"
        edit_sections(os.path.join(config, "mimeapps.list"), MIME_SECTIONS, keep)

    def kdeglobals():
        def keep(body):
            key, sep, value = body.partition("=")
            return None if sep and key.strip() and not value.strip() else body
        edit_sections(os.path.join(config, "kdeglobals"), COLOR_SECTIONS, keep)

    def mimecache():
        cache = os.path.join(apps, "mimeinfo.cache")
        lines = read_lines(cache)
        if lines is None:
            return
        gone = [t for t in TARGETS if any(t in l for l in lines) and not desktop_exists(t, app_dirs)]
        if not gone:
            return
        tool = shutil.which("update-desktop-database")
        if tool and subprocess.run([tool, apps], check=False).returncode == 0:
            return
        os.unlink(cache)

    attempt("launchers", launchers)
    attempt("mimeapps.list", mimeapps)
    attempt("kdeglobals", kdeglobals)
    attempt("mimeinfo.cache", mimecache)
    if errors:
        return 1
    os.makedirs(os.path.dirname(stamp), exist_ok=True)
    with open(stamp, "w", encoding="utf-8") as fh:
        fh.write("done\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
