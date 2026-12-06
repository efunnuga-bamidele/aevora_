#!/usr/bin/env python3
"""Aevora R5-motion: give Meta+Tab to Overview (Mission Control); Walk Through Windows keeps Alt+Tab.

kglobalacceld reads only the user's kglobalshortcutsrc (no /etc/xdg layer), so the default is
written there, once, by kconf_update. Only an unset or untouched (KWin stock) value is changed:
if the person set either shortcut themselves, neither is changed. To undo: System Settings > Shortcuts > KWin.
Lines are "active keys,default keys,friendly name"; several keys are separated by a tab, written
as the two characters backslash and t.
"""
import os
import sys

NAME = "kwin"
OVERVIEW = ("Overview", "Meta+W,Meta+W,Toggle Overview", "Meta+Tab,Meta+W,Toggle Overview")
WALK = ("Walk Through Windows",
        "Meta+Tab\\tAlt+Tab,Meta+Tab\\tAlt+Tab,Walk Through Windows",
        "Alt+Tab,Meta+Tab\\tAlt+Tab,Walk Through Windows")


def main():
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    path = os.path.join(base, "kglobalshortcutsrc")
    lines = []
    if os.path.exists(path):
        with open(path, encoding="utf-8") as fh:
            lines = fh.read().split("\n")
    start = next((i for i, ln in enumerate(lines) if ln.strip() == f"[{NAME}]"), None)
    if start is None:
        if lines and lines[-1] == "":
            lines.pop()
        lines += [f"[{NAME}]"]
        start = len(lines) - 1
    end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("[")), len(lines))
    section = lines[start + 1:end]
    found = []
    for key, stock, wanted in (OVERVIEW, WALK):
        idx = next((i for i, ln in enumerate(section) if ln.startswith(key + "=")), None)
        if idx is not None and section[idx] != f"{key}={stock}":
            return 0  # the person set one of the two shortcuts themselves: change neither
        found.append((idx, key, wanted))
    for idx, key, wanted in found:
        if idx is None:
            section.append(f"{key}={wanted}")
        else:
            section[idx] = f"{key}={wanted}"
    lines[start + 1:end] = section
    os.makedirs(base, exist_ok=True)
    tmp = path + ".aevora-tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines).rstrip("\n") + "\n")
    os.replace(tmp, path)


if __name__ == "__main__":
    sys.exit(main())
