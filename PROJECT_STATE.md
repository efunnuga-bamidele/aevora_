# Aevora: project state (handover)

Last updated: 5 Dec 2026, 23:59. Read this first in any new session.

## Where things stand

- **Aevora 0.1** was built, VM-tested by Dele and made into an installer on 5 Dec 2026.
- It is being installed on Dele's Chuwi laptop (NVMe `AirDisk 1TB`, plus a 58 GB internal
  drive that holds `/boot` and `/boot/efi`). The installer's default selected both internal
  disks, so Windows on the NVMe was replaced. BitLocker was off.
- The Windows build workshop (WSL, repo with git history, Claude desktop bridge) went with it.
  This tree is the surviving source: complete for the desktop image, without git history.
- Not in this tree (to recover from the SSD, phone or tablet): `ROADMAP.md`, ADRs,
  `CHANGELOG.md`, `Mobile/`, the tablet launcher (`Aevora-TabS9FE`), `design/tokens.json`.

## Order of work

1. **File recovery** from the NVMe to the external WD Elements drive: documents, images and
   source text only (TestDisk first for named folders, then PhotoRec with a file-type list).
   Write to the WD only. Keep use of Aevora light until it has run.
2. **Build home on GitHub** (private repo): push this tree, run `premerge.yml`, publish the
   image to GHCR, then `bootc switch` once on the laptop so `bootc upgrade` delivers changes.
3. **Installer hardening** (see FIXES.md, I1-I4), before the installer is used again.
4. **Aevora Agent**: screen control for Claude Code (screenshot portal, ydotool, KWin/D-Bus)
   as a local tool; the same machinery ECHO will use.
5. Roadmap items: wallpapers for Coast, Sage, Ember, Graphite; ECHO desktop port; mobile.

## How Dele wants this run

Results, solutions and the way forward. State what happened once, then move on.
Soft, considerate tone. Lead with outcomes. End milestones with
`Phase | Done | Next | Blockers`. Dele approves; nothing that erases a disk is automated.

## Build and test

- Image: `podman build -f desktop/image/Containerfile -t localhost/aevora:dev .` (rootful).
- Tests: `for t in tools/tests/test-*.sh; do bash "$t"; done` and ShellCheck (see premerge).
- Plasmoid load test: `plasmawindowed <id>` inside the image under `dbus-run-session`
  (needs `dbus-daemon` added to a test copy of the image), with a broken copy as control.
- Installer: `tools/build-installer.sh` (do not use on a machine with data until I1-I4 land).
