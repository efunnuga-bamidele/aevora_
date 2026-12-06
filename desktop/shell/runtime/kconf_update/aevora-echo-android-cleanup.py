#!/usr/bin/env python3
"""Aevora R8-9: the Android ECHO (ECHO through Waydroid) was removed; the native ECHO is the only one.

The Android launcher (aevora-echo) left files in the person's home that nothing reads any more:
its icon copy of its launcher, ~/.local/share/applications/org.aevora.echo-android.desktop
(removed only if it is aevora-echo's, Exec=aevora-echo; a copy the person made is left alone),
and its state: ~/.config/aevora/echo.conf, ~/.local/state/aevora/echo.lock and echo.log.
They are removed once, by kconf_update. The native ECHO keeps its own folders
(~/.config/aevora/echo/, ~/.local/share/aevora/echo/), which are never touched here.
"""
import os
import sys


def xdg(variable, *fallback):
    return os.environ.get(variable) or os.path.join(os.path.expanduser("~"), *fallback)


def remove_file(path):
    try:
        if os.path.isfile(path) and not os.path.islink(path):
            os.remove(path)
    except OSError:
        pass


def main():
    launcher = os.path.join(xdg("XDG_DATA_HOME", ".local", "share"), "applications", "org.aevora.echo-android.desktop")
    try:
        with open(launcher, encoding="utf-8") as fh:
            lines = fh.read().splitlines()
    except (OSError, UnicodeDecodeError):
        lines = []
    if "Exec=aevora-echo" in lines:  # the copy aevora-echo wrote
        remove_file(launcher)
    remove_file(os.path.join(xdg("XDG_CONFIG_HOME", ".config"), "aevora", "echo.conf"))
    state = os.path.join(xdg("XDG_STATE_HOME", ".local", "state"), "aevora")
    for name in ("echo.lock", "echo.log"):
        remove_file(os.path.join(state, name))
    return 0


if __name__ == "__main__":
    sys.exit(main())
