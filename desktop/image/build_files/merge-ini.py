#!/usr/bin/env python3
"""merge-ini.py TARGET SOURCE: set every key of SOURCE in TARGET (KDE config files),
keeping the target's other keys and groups. Creates TARGET if it does not exist."""
import configparser
import os
import sys


def load(path):
    c = configparser.ConfigParser(interpolation=None, strict=False, delimiters=("=",))
    c.optionxform = str
    if os.path.exists(path):
        c.read(path, encoding="utf-8")
    return c


target, source = sys.argv[1], sys.argv[2]
t, s = load(target), load(source)
if not s.sections():
    sys.exit(f"{source}: no groups")
for section in s.sections():
    if not t.has_section(section):
        t.add_section(section)
    for key, value in s.items(section):
        t.set(section, key, value)
os.makedirs(os.path.dirname(target), exist_ok=True)
with open(target, "w", encoding="utf-8") as fh:
    t.write(fh, space_around_delimiters=False)
