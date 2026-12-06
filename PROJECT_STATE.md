# Aevora: project state (handover)

Last updated: 6 Dec 2026, 03:15. Read this first in any new session.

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

## Release one: state after the night of 6–7 Dec 2026

On `release/one` (pushed, not merged to `main`), full image builds and passes its checks:
H13 square title-bar corners; H4 boot logo (full image booted in a VM: Aevora mark on the
splash, reaches setup); H5 setup screen wallpaper (seen in a VM) and no welcome tour or
update offer in the setup session; D10/D11 snap layouts and assist; E2 ECHO via Waydroid;
item 10 everyday tools (Task Manager + Ctrl+Shift+Esc, Claude Code launcher, VLC/Elisa,
Aevora Link). Prototypes waiting for Dele's choice, not merged: `feat/claude-desktop`
(Distrobox), `feat/aevora-browser` (Flathub Chromium). Decisions: `docs/RELEASE-ONE-DECISIONS.md`.
Still open: installer I1–I4 (needs sudo + VM), Aevora Agent E4, H5 title text.
**Dele's decisions (6 Dec, 08:13): all recommended** (see `docs/RELEASE-ONE-DECISIONS.md`): next build
Claude Desktop (3A), then the Aevora Agent (4), the browser (5A), installer guard (2A), and send the
H5 heading change upstream (1A).
Checks only the Chuwi can do: `desktop/shell/runtime/kwin-scripts/org.aevora.snaplayouts/TESTING.md`
(Escape, items 7–8, must pass), ECHO first run on the Rust binder kernel, Ctrl+Shift+Esc.
Rootless VM boot harness: see the H4/H5 notes in FIXES.md and the agent scratch scripts.

## Order of work: one big release (Dele, 6 Dec 2026)

Dele wants everything below built, tested and shipped as **one update** he installs once.
Work on the branch `release/one` (based on `main`). If a part cannot reach the same quality
in time, tell Dele and let him choose: wait, or ship without it.

1. **Small fixes** (branch `feat/first-boot-polish`, pushed, not merged; merge it into
   `release/one`): fingerprint default (H11), first-start dock icons (H9), no window outline
   (H12). Square title-bar corners (H13) done on `release/one`.
2. **Snap layouts** (D10, D11): drag a window to the top middle, choose a split, then offer the
   other open apps for the remaining space (KWin script).
3. **Boot logo** (H4): Plymouth `bgrt`/`spinner` watermark is Aurora's and sits in the
   initramfs; replace it and rebuild the initramfs. Test in a VM before it ships.
4. **Setup screen** (H5): "Welcome to Aevora" on the Aevora background (`plasma-setup`).
5. **Installer safety** (I1-I4): no disk pre-selected, typed confirmation for a Windows disk,
   plain summary before writing, rescue entry.
6. **ECHO on the desktop** (E2): Waydroid in the image, first-run setup, install the ECHO APK
   ("Aevora ECHO.apk" in Dele's Google Drive), launcher in the dock.
7. **Claude Desktop** (P3): Anthropic's official Linux app is Ubuntu/Debian only (beta since
   30 Jun 2026); repackage it unchanged for Aevora. Computer Use is not in the Linux app.
8. **Aevora Agent** (E4): local screen control (screenshot portal, ydotool, KWin D-Bus) as an
   MCP server for Claude Desktop and Claude Code; on only when Dele switches it on, with a
   visible indicator.
9. **Aevora browser**: Chromium-based, Aevora look, start page, ECHO sidebar; security
   updates from upstream.
10. **Everyday tools** (Dele, 6 Dec, 03:45):
    - **Task Manager**: System Monitor named "Task Manager", pinned to the dock, Ctrl+Shift+Esc.
    - **Claude Code – Aevora** launcher built in (opens Konsole in `~/aevora_` and runs
      `claude --continue || claude`); Dele made one by hand in `~/.local/share/applications`.
    - **Start at login**: point Dele to System Settings > Autostart; nothing extra to build.
    - **Media players** (Dele said yes, 6 Dec): VLC (`org.videolan.VLC`) and Elisa
      (`org.kde.elisa`) preinstalled on first start (`flatpak/aevora-media.preinstall`), VLC the
      default for video files and Elisa for music in `kde-mimeapps.list`.
    - **Phone link** (Dele, 6 Dec): KDE Connect for his Android phones (POCO X7 and others):
      check it is in the image (`kdeconnectd`), firewall open for ports 1714-1764 TCP/UDP
      (`firewalld` service `kdeconnect`), shown in the tray, and a "Phone" tile in the
      Control Centre. Name it "Aevora Link" in Home.
    - **Websites as apps**: "Install page as app" in the Aevora browser (Chromium-based), with
      Flatpak permission to write `~/.local/share/applications` and `~/.local/share/icons`.
11. **Final test** of everything together on the Chuwi, then merge `release/one` to `main`.

Merging: Dele said "merge" for the pieces built on 6 Dec. For the big release, merge to
`main` only when all parts are ready and Dele agrees.

## Working on the laptop

From 6 Dec Claude Code runs on the Chuwi itself (clone in `~/aevora_`). Look-and-feel can be
tried live with `kwriteconfig6` and `qdbus-qt6 org.kde.KWin /KWin reconfigure`; permanent
changes still go through the image (`/usr` is read-only), then `bootc upgrade`.
Updates on the laptop: the Control Centre's **Auto updates** and **Check now** (U1), built on
Aurora's `uupd`; no terminal needed.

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
