# Aevora: project state (handover)

Last updated: 6 Dec 2026, 02:30. Read this first in any new session.

## Where things stand

- **Aevora 0.1** is installed and running on Dele's Chuwi laptop (NVMe only: EFI, `/boot`,
  btrfs root). User `ebamidele`. Keyboard is US with Portuguese second legends.
- **Build home:** `efunnuga-bamidele/aevora_` (private). `premerge.yml` checks every pull
  request and `main`; `publish.yml` pushes `ghcr.io/efunnuga-bamidele/aevora:latest`.
- **Updates:** the laptop was switched to that image on 6 Dec 2026 and booted it. From here
  `sudo bootc upgrade` and a restart deliver changes; the previous build stays in the boot menu.
- Windows and the old WSL workshop are gone and its files are not recoverable (the SSD was
  trimmed). Key documents exist in Dele's Google Drive.
- Not in this tree: git history before 5 Dec, ADRs, `CHANGELOG.md`, `Mobile/`, the tablet
  launcher (`Aevora-TabS9FE`), `design/tokens.json`. The original roadmap is in `docs/ROADMAP.md`.

## Order of work

1. **First-boot findings** (FIXES.md, H1-H9). The boot splash (H4) rebuilds the initramfs,
   so it is tested in a VM before it ships.
2. **Installer hardening** (FIXES.md, I1-I4), before the installer is used again.
3. **Aevora Agent**: screen control for Claude Code (screenshot portal, ydotool, KWin/D-Bus)
   as a local tool; the same machinery ECHO will use.
4. ECHO on the desktop (Waydroid with the APK from Drive, then a native build); snap layouts
   (D10, D11); wallpapers for Coast, Sage, Ember, Graphite; mobile.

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
- The image is also built and published by GitHub Actions on every merge to `main`.
