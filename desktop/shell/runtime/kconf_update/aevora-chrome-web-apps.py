#!/usr/bin/env python3
"""Aevora R20: web apps made with Chromium open in Google Chrome, the Aevora browser.

Launchers in ~/.local/share/applications whose Exec line runs Flathub's Chromium with
--app=ADDRESS (a site in its own window) are rewritten to "google-chrome-stable --app=ADDRESS".
The --app argument is kept exactly as written (its quoting and %% escapes), and a TryExec that
names Chromium in such a file follows it. Installed web apps (--app-id=) belong to Chromium's own
profile and are left alone, as is any file that is not a plain file or not UTF-8.
A launcher that also passes --incognito, --user-data-dir= or --profile-directory= is left as it is
(it keeps opening Chromium) and is logged: Chrome would not keep that mode or that profile.
Runs once per person: a stamp in ~/.local/state/aevora keeps it from running again. The stamp is
written only when nothing failed; on an error the script exits 1 and the next run tries again.
"""
import os
import sys
import tempfile

CHROMIUM = "org.chromium.Chromium"
CHROME = "google-chrome-stable"
KEEPS_CHROMIUM = ("--incognito", "--user-data-dir=", "--profile-directory=")


class Skip(Exception):
    """A launcher that must keep opening Chromium."""


def split_exec(value):
    """Split an Exec value into its arguments, each as (raw text, unquoted text).

    Desktop Entry quoting: whitespace separates arguments; inside double quotes a backslash
    escapes the next character.
    """
    args, raw, plain, quoted, i = [], "", "", False, 0
    while i < len(value):
        c = value[i]
        if quoted and c == "\\" and i + 1 < len(value):
            raw += value[i:i + 2]
            plain += value[i + 1]
            i += 2
            continue
        if c == '"':
            quoted = not quoted
            raw += c
        elif c in " \t" and not quoted:
            if raw:
                args.append((raw, plain))
            raw, plain = "", ""
        else:
            raw += c
            plain += c
        i += 1
    if raw:
        args.append((raw, plain))
    return args


def chrome_exec(value):
    """The Chrome line for a Chromium --app line, or None when the line is not one."""
    args = split_exec(value)
    plain = [p for _, p in args]
    if not plain or os.path.basename(plain[0]) != "flatpak" or "run" not in plain or CHROMIUM not in plain:
        return None
    if any(p.startswith("--app-id=") for p in plain):
        return None
    apps = [raw for raw, p in args if p.startswith("--app=") and len(p) > len("--app=")]
    if len(apps) != 1:
        return None
    if any(p == KEEPS_CHROMIUM[0] or p.startswith(KEEPS_CHROMIUM[1:]) for p in plain):
        raise Skip
    return f"{CHROME} {apps[0]}"


def migrate(path):
    """Rewrite one launcher; True when it changed."""
    if os.path.islink(path) or not os.path.isfile(path):
        return False
    try:
        with open(path, encoding="utf-8", newline="") as fh:
            lines = fh.read().splitlines(keepends=True)
    except (OSError, UnicodeDecodeError):
        return False
    changed = False
    for n, line in enumerate(lines):
        body = line.rstrip("\r\n")
        if body.startswith("Exec="):
            try:
                new = chrome_exec(body[len("Exec="):])
            except Skip:
                print(f"aevora-chrome-web-apps: {os.path.basename(path)}: has --incognito, --user-data-dir= "
                      "or --profile-directory=, left opening Chromium", file=sys.stderr)
                return False
            if new is not None:
                lines[n] = f"Exec={new}{line[len(body):]}"
                changed = True
    if not changed:
        return False
    for n, line in enumerate(lines):
        body = line.rstrip("\r\n")
        if body.startswith("TryExec=") and CHROMIUM in body:
            lines[n] = f"TryExec={CHROME}{line[len(body):]}"
    mode = os.stat(path).st_mode & 0o7777
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".aevora-chrome-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="") as fh:
            fh.writelines(lines)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except OSError:
        os.unlink(tmp)
        raise
    return True


def main():
    home = os.path.expanduser("~")
    data = os.environ.get("XDG_DATA_HOME") or os.path.join(home, ".local", "share")
    state = os.environ.get("XDG_STATE_HOME") or os.path.join(home, ".local", "state")
    stamp = os.path.join(state, "aevora", "chrome-web-apps-migrated")
    if os.path.exists(stamp):
        return 0
    apps = os.path.join(data, "applications")
    errors = 0
    try:
        names = sorted(n for n in os.listdir(apps) if n.endswith(".desktop"))
    except FileNotFoundError:
        names = []
    except OSError as e:
        print(f"aevora-chrome-web-apps: {apps}: {e}", file=sys.stderr)
        return 1
    for name in names:
        try:
            migrate(os.path.join(apps, name))
        except OSError as e:
            print(f"aevora-chrome-web-apps: {name}: {e}", file=sys.stderr)
            errors += 1
    if errors:
        return 1
    os.makedirs(os.path.dirname(stamp), exist_ok=True)
    with open(stamp, "w", encoding="utf-8") as fh:
        fh.write("done\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
