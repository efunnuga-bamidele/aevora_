#!/usr/bin/env python3
"""Novrin release seven: the ECHO pinned in the dock and Home opens the native ECHO.

The pin's id stays org.novrin.echo.desktop; only the system launcher behind it changed (it now
runs novrin-echo-native). Earlier versions of novrin-echo copied that launcher into
~/.local/share/applications/ to give it the Android app's icon, and that copy (Exec=novrin-echo)
would hide the new one. It is removed, once, by kconf_update (novrin-echo itself was removed in
E15). A copy the person made themselves (any other Exec line) is left alone.
"""
import os
import sys


def main():
    base = os.environ.get("XDG_DATA_HOME") or os.path.join(os.path.expanduser("~"), ".local", "share")
    path = os.path.join(base, "applications", "org.novrin.echo.desktop")
    try:
        with open(path, encoding="utf-8") as fh:
            lines = fh.read().splitlines()
    except (OSError, UnicodeDecodeError):
        return 0
    if "Exec=novrin-echo" in lines:  # the Android launcher's copy, as novrin-echo wrote it
        os.remove(path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
