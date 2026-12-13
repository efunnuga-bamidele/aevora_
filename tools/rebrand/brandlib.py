#!/usr/bin/env python3
"""Brand-name rules shared by the guard (tools/tests/test-brand-name.sh) and the rename tool
(tools/rebrand/apply-rename.py), so both read the allowlist and the protected tokens the same way.

- The allowlist (tools/brand-allowlist.txt): ordinary entries exempt path and content; the "# frozen"
  section exempts the path only; the "# frozen ids" section records each frozen .upd's Id, one
  "<path> Id=<id>" per line.
- Protected tokens: the file name of every frozen entry, that name without its extension (build.sh
  loops over stems and appends ".upd"), and every Id of the frozen .upd files. An
  "aevora" inside one of them is never rewritten and never counted, so kconf_update and Plasma do not
  run an update again and install paths keep pointing at the frozen files.
- A file is binary when its first 8 KiB hold a NUL byte; only its path is checked or renamed.

Usage: python3 -I tools/rebrand/brandlib.py check <repo-root>
"""
import fnmatch
import os
import re
import subprocess
import sys
from pathlib import Path

ALLOWLIST = "tools/brand-allowlist.txt"
BINARY_PROBE = 8192
GUARD_KEY = rb"(?i:aevora)"


def git(root, *args):
    """Run git in root with no GIT_* from the caller (a hook's GIT_DIR would point elsewhere)."""
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env["GIT_LITERAL_PATHSPECS"] = "1"
    return subprocess.run(["git", "-C", str(root), *args], env=env, check=True,
                          stdout=subprocess.PIPE).stdout


def tracked_paths(root):
    """Tracked paths, NUL-separated so ':', newlines and non-ASCII survive."""
    return [os.fsdecode(p) for p in git(root, "ls-files", "-z").split(b"\0") if p]


class Allowlist:
    def __init__(self, path, globs, frozen, frozen_ids):
        self.path = path
        self.globs = globs            # exempt path and content
        self.frozen = frozen          # exempt path only
        self.frozen_ids = frozen_ids  # [(path, id)]

    def exempt_content(self, path):
        return any(fnmatch.fnmatchcase(path, g) for g in self.globs)

    def exempt_path(self, path):
        return self.exempt_content(path) or any(fnmatch.fnmatchcase(path, g) for g in self.frozen)


def load_allowlist(path):
    globs, frozen, ids, section = [], [], [], None
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        line = line.rstrip()
        if line.startswith("# frozen ids"):
            section = "ids"
        elif line.startswith("# end frozen"):      # also "# end frozen ids"
            section = None
        elif line.startswith("# frozen"):
            section = "frozen"
        elif not line or line.startswith("#"):
            continue
        elif section == "frozen":
            frozen.append(line)
        elif section == "ids":
            p, _, idfield = line.rpartition(" ")
            if not p.strip() or not idfield.startswith("Id=") or len(idfield) == 3:
                sys.exit(f"{path}: frozen id lines are '<path> Id=<id>', got: {line}")
            ids.append((p.strip(), idfield[3:]))
        else:
            globs.append(line)
    return Allowlist(path, globs, frozen, ids)


def upd_ids(file):
    if not file.is_file():
        return []
    return [line[3:] for line in file.read_bytes().splitlines() if line.startswith(b"Id=")]


def protected_tokens(root, allow):
    """Frozen file names, their stems (name without extension), and frozen .upd Ids (recorded and as
    found in the files), as bytes. Matched longest first, so a whole name wins over its stem."""
    names = [os.path.basename(p) for p in allow.frozen]
    toks = {os.fsencode(n) for n in names} | {os.fsencode(os.path.splitext(n)[0]) for n in names}
    toks |= {i.encode() for _, i in allow.frozen_ids}
    for p in allow.frozen:
        if p.endswith(".upd"):
            toks.update(upd_ids(Path(root) / p))
    return sorted(t for t in toks if b"aevora" in t.lower())


def matcher(tokens, keys):
    """One regex: at each position the longest protected token (group "tok"), else a key (group "key")."""
    alts = []
    if tokens:
        alts.append(b"(?P<tok>" + b"|".join(re.escape(t) for t in sorted(tokens, key=len, reverse=True)) + b")")
    alts.append(b"(?P<key>" + b"|".join(keys) + b")")
    return re.compile(b"|".join(alts))


def rewriter(tokens, mapping):
    """bytes -> bytes applying mapping (longest key first, case-sensitive) outside protected tokens."""
    keys = sorted(mapping, key=len, reverse=True)
    rx = matcher(tokens, [re.escape(k) for k in keys])

    def sub(m):
        return m.group(0) if m.lastgroup == "tok" else mapping[m.group(0)]
    return lambda data: rx.sub(sub, data)


def is_binary(data):
    return b"\0" in data[:BINARY_PROBE]


def find_hits(root, allow, tokens, paths):
    """["path", ...] for paths and ["path:line", ...] for contents holding "aevora" outside protected tokens."""
    rx = matcher(tokens, [GUARD_KEY])

    def hit(data):
        return any(m.lastgroup == "key" for m in rx.finditer(data))

    hits = [p for p in paths if not allow.exempt_path(p) and hit(os.fsencode(p))]
    for p in paths:
        f = Path(root) / p
        if allow.exempt_content(p) or f.is_symlink() or not f.is_file():
            continue
        data = f.read_bytes()
        if b"aevora" not in data.lower() or is_binary(data):
            continue
        hits += [f"{p}:{n}" for n, line in enumerate(data.split(b"\n"), 1) if hit(line)]
    return hits


def check(root):
    """The brand guard. Prints its findings; returns the exit status."""
    root = Path(root)
    allow = load_allowlist(root / ALLOWLIST)
    paths = tracked_paths(root)
    tracked = set(paths)
    fail = 0

    missing = 0
    for f in allow.frozen:
        if f not in tracked:
            print(f"FAIL frozen name missing: {f}")
            missing += 1
    if not allow.frozen:
        print(f"FAIL no frozen names listed in {allow.path}")
        missing += 1
    if missing == 0:
        print(f"ok   frozen update-script names present ({len(allow.frozen)})")
    fail += missing

    bad = 0
    recorded = {p for p, _ in allow.frozen_ids}
    for p in allow.frozen:
        if p.endswith(".upd") and p not in recorded:
            print(f"FAIL frozen id not recorded: {p}")
            bad += 1
    for p, i in allow.frozen_ids:
        f = root / p
        if not f.is_file() or f"Id={i}".encode() not in f.read_bytes().splitlines():
            print(f"FAIL frozen id changed: {p}")
            bad += 1
    if bad == 0:
        print(f"ok   frozen update-script ids unchanged ({len(allow.frozen_ids)})")
    fail += bad

    hits = find_hits(root, allow, protected_tokens(root, allow), paths)
    for h in hits:
        print(f"aevora left: {h}")
    print(f"brand: {len(hits)} left")
    fail += len(hits)
    return 1 if fail else 0


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] != "check":
        sys.exit("usage: brandlib.py check <repo-root>")
    sys.stdout.reconfigure(errors="surrogateescape")
    sys.exit(check(sys.argv[2]))
