#!/usr/bin/env python3
"""Aevora release seven: the ECHO pinned in the dock and Home opens the native ECHO.

The pin's id stays org.aevora.echo.desktop; only the system launcher behind it changed (it now
runs aevora-echo-native). Earlier versions of aevora-echo copied that launcher into
~/.local/share/applications/ to give it the Android app's icon, and that copy (Exec=aevora-echo)
would hide the new one. It is removed, once, by kconf_update; aevora-echo now writes its icon
copy as org.aevora.echo-android.desktop instead. A copy the person made themselves (any other
Exec line) is left alone.
"""
import os
import sys


def main():
    base = os.environ.get("XDG_DATA_HOME") or os.path.join(os.path.expanduser("~"), ".local", "share")
    path = os.path.join(base, "applications", "org.aevora.echo.desktop")
    try:
        with open(path, encoding="utf-8") as fh:
            lines = fh.read().splitlines()
    except (OSError, UnicodeDecodeError):
        return 0
    if "Exec=aevora-echo" in lines:  # the Android launcher's copy, as aevora-echo wrote it
        os.remove(path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
