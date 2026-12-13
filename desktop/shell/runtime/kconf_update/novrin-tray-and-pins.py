#!/usr/bin/env python3
"""Novrin rename, second pass: the system tray's item lists and the launcher pins and Start
favourites in plasma-org.kde.plasma.desktop-appletsrc name the Novrin widgets and launchers.

The first pass (novrin-rename.py, Id novrin-2027-01-rename) missed these on Plasma 6.8, where the
tray is a containment nested in the panel's applet slot and the pins sit in each applet's
[Configuration][General]. kconf_update never runs an Id twice, so this update has its own Id and
runs only lists() from novrin-rename.py (next to this file): the same rules, the same log lines,
nothing else touched, and a second run finds nothing left to do.
"""
import importlib.util
import os
import sys

sys.dont_write_bytecode = True  # /usr/share/kconf_update is read-only
_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "novrin-rename.py")
_spec = importlib.util.spec_from_file_location("novrin_rename", _path)
rename = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(rename)

if __name__ == "__main__":
    sys.exit(rename.main((("lists", rename.lists),)))
