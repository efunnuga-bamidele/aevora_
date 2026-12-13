#!/usr/bin/env python3
"""Rename the brand in a repository with tools/rebrand/rename-map.tsv.

Rewrites the contents of tracked text files, then `git mv`s every tracked path the map changes.
Skips binary contents (NUL in the first 8 KiB), allowlisted paths (tools/brand-allowlist.txt) and
any "aevora" inside a protected token (frozen update-script names and Ids); frozen files keep their
names but their contents are rewritten. Refuses a tree with uncommitted changes to tracked files,
and checks every rename target is free before changing anything.

Usage: python3 tools/rebrand/apply-rename.py [--dry-run] <repo-root>
Prints "renamed N paths, rewrote M files" (with --dry-run, what it would do, changing nothing).
"""
import argparse
import importlib.util
import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
_spec = importlib.util.spec_from_file_location("brandlib", HERE / "brandlib.py")  # works under python3 -I
brandlib = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(brandlib)


def load_map(path):
    mapping = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        old, new = line.split("\t")
        mapping[old.encode()] = new.encode()
    return mapping


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--dry-run", action="store_true", help="report what would change, change nothing")
    ap.add_argument("root", help="top level of the git repository")
    args = ap.parse_args()

    root = Path(args.root).resolve()
    top = Path(os.fsdecode(brandlib.git(root, "rev-parse", "--show-toplevel").rstrip(b"\n"))).resolve()
    if top != root:
        sys.exit(f"apply-rename: {root} is not the top level of a git repository (that is {top})")
    if not args.dry_run and brandlib.git(root, "status", "--porcelain", "--untracked-files=no"):
        sys.exit("apply-rename: tracked files have uncommitted changes; commit or discard them first")

    allow = brandlib.load_allowlist(root / brandlib.ALLOWLIST)
    rewrite = brandlib.rewriter(brandlib.protected_tokens(root, allow), load_map(HERE / "rename-map.tsv"))
    paths = brandlib.tracked_paths(root)

    rewrites = []
    for p in paths:
        f = root / p
        if allow.exempt_content(p) or f.is_symlink() or not f.is_file():
            continue
        data = f.read_bytes()
        if brandlib.is_binary(data):
            continue
        new = rewrite(data)
        if new != data:
            rewrites.append((p, new))

    moves = []
    for p in paths:
        new = os.fsdecode(rewrite(os.fsencode(p)))
        if new != p and not allow.exempt_path(p):
            moves.append((p, new))
    taken = {}
    for old, new in moves:
        if new in taken or os.path.lexists(root / new):
            sys.exit(f"apply-rename: cannot rename {old} to {new}: the target is already taken")
        taken[new] = old

    if args.dry_run:
        for p, _ in rewrites:
            print(f"would rewrite: {p}")
        for old, new in moves:
            print(f"would rename: {old} -> {new}")
    else:
        for p, new in rewrites:
            (root / p).write_bytes(new)   # in place, so the file mode is kept
        # Deepest first, each file straight to its final path: no parent move can strand a child.
        for old, new in sorted(moves, key=lambda m: m[0].count("/"), reverse=True):
            (root / new).parent.mkdir(parents=True, exist_ok=True)
            brandlib.git(root, "mv", "--", old, new)
    print(f"renamed {len(moves)} paths, rewrote {len(rewrites)} files")


if __name__ == "__main__":
    sys.stdout.reconfigure(errors="surrogateescape")
    main()
