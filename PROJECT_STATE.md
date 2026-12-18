# Aevora: project state (handover)

Last updated: 17 Dec 2026. Read this first in any new session.

## Release forty-eight: Lucent works when picked in System Settings

- **What changed:** a Lucent look picked in System Settings > Global Theme now gets its full set of settings: dimmed background windows, 16 px corners, buttons on the right, blur and the Glass see-through, and the stored icon mode. The style-sync run that follows every look change takes the same snapshot `novrin-quick theme` does, and leaving Lucent there restores it.
- **Found live:** on Release 47, Dele picked Lucent Dark in System Settings. The look applied, but kwinrc had no dimming and no snapshot existed.
- **Still to check live:** the Glass slider. `novrinrc` did not exist afterwards, so `novrin-quick glass` never ran. The slider's wiring and the command are correct in isolation.

## Release forty-seven: Novrin Golden Gate icons (Novrin Lucent, part B of two)

- **What changed:** Novrin Lucent now uses "Novrin Golden Gate", four icon themes generated at image build time from WhiteSur (GPL-3.0, vinceliuice; Dele's choice, 17 Dec).
  - `make-goldengate-icons.py` wraps each app's WhiteSur SVG in a glass rim and gloss and renders PNGs with rsvg-convert. KDE's QtSvg cannot draw SVG filters, so the polish is baked in.
  - Modes: light, dark (a hue-keeping invert for a short allow-list of pale icons), tinted and clear.
  - Novrin's own apps keep Novrin's drawings. Novrin's tray and status icons are linked in.
  - Each theme carries COPYING and a NOTICE.
- **Choosing:** `novrin-quick icons auto|light|dark|tinted|clear`, and an Icons row under the Glass slider in the Control Centre while Lucent is on. Auto follows the look (Light for Lucent, Dark for Lucent Dark).
- **Cost:** about 60 icons × 8 sizes (16 to 256 px) × 4 themes, about 7 MB. Names WhiteSur also draws as toolbar, status, device or settings icons, and `-symbolic` names, are left to WhiteSur.
- **After merge:** pick Lucent and try the four Icons pills live.

## Release forty-six: Novrin Lucent (Golden Gate style, part A of two)

- **What changed:** a new optional desktop style, Novrin Lucent, light and dark (`org.novrin.lucent*`), inspired by the ideas of macOS 27 "Golden Gate" and drawn in Novrin's own glass language:
  - one 16 px window corner;
  - title bars in the window colour, so they and the toolbar read as one strip;
  - Novrin's own gem window buttons on the right;
  - stronger blur;
  - dimmed background windows;
  - a Glass slider, Solid to Clear.

  It is picked in the Control Centre (the "Lucent" dots) and works in both editions. Mockups and decisions are in the shared notes, `golden-gate/`.
- **Switching back:** picking Lucent snapshots the person's KWin values in `~/.local/state/novrin/lucent-restore.ini`. Any other look writes them back exactly.
- **Limits (KDE):** the title row and the toolbar stay two rows in most apps. Sidebars cannot run under the title row. Background windows are dimmed, not desaturated.
- **Part B (next):** a "Novrin Golden Gate" icon theme generated from WhiteSur (Dele's choice, 17 Dec; GPL-3.0) with a glass polish, in light, dark, tinted and clear modes.
- **After merge:** pick Lucent in the Control Centre on the laptop and check the slider and dimming live.

## Release twenty-four: Novrin

The OS is now called **Novrin** (the company stays BJTM Technologies). Aevora was dropped because
aevora.com is a cybersecurity firm.

- **What changed:** every name, path, command, unit, theme ID and app ID moved from `aevora` to
  `novrin` (`org.aevora.*` to `org.novrin.*`), by one scripted rename with a brand guard
  (`tools/tests/test-brand-name.sh`, in `premerge.yml`). os-release reads Novrin, the boot menu
  and installer say Novrin, and there is a new mark. ECHO keeps its name. The old update-script
  file names and `Id=` values are frozen so nothing re-runs.
- **Carried over on the laptop:** a kconf_update script and a Plasma update script move the
  settings, state folders, widgets and dock pins to the new names on first login.
- **One-time switch on the Chuwi** (the image name changed), then restart. It works only after
  this release is merged and its first `publish.yml` run has pushed the novrin image:
  `sudo bootc switch ghcr.io/efunnuga-bamidele/novrin:latest`
- **Old names still work:** the `aevora-*` commands and `org.aevora.*` app IDs are shims under
  `desktop/shell/runtime/compat/`. The command shims go next release. Two parts must wait (see
  `compat/README`): `compat/applications` stays until Start favourites are moved in the
  KActivities database, and `compat/distrobox-old-prefix` stays until the old `aevora-chatgpt`
  and `aevora-claude` containers are moved, or the apps reinstall themselves.
- **Permanent, never removed:** `desktop/shell/runtime/frozen/` holds the old names the system
  must keep finding: the frozen `aevora-*.upd` glob for new accounts, and removed update scripts
  the build checks stay out.
- **One image name:** the Chuwi switched to `.../novrin` and runs Novrin builds (13 Dec 2026), so
  `publish.yml` no longer pushes the old `.../aevora` name. Its last builds stay on GitHub, private.
- **After merge:** the folder renames (`~/aevora_` to `~/novrin_`, the folder the Claude Code launcher opens, and the others) are done by hand.

## Where things stand

- **Aevora 0.1** is installed and running on Dele's Chuwi laptop (NVMe only: EFI, `/boot`,
  btrfs root). User `ebamidele`. Keyboard is US with Portuguese second legends.
- **Build home:** `efunnuga-bamidele/novrin` (public, by choice; renamed from `aevora_`). `premerge.yml`
  checks every pull request and `main`; `publish.yml` pushes `ghcr.io/efunnuga-bamidele/novrin:latest`
  (public).
- **Updates:** the laptop was switched to that image on 6 Dec 2026 and booted it. From here
  `sudo bootc upgrade` and a restart deliver changes; the previous build stays in the boot menu.
- Windows and the old WSL workshop are gone and its files are not recoverable (the SSD was
  trimmed). Key documents exist in Dele's Google Drive.
- Not in this tree: git history before 5 Dec, ADRs, `CHANGELOG.md`, `Mobile/`, the tablet
  launcher (`Aevora-TabS9FE`), `design/tokens.json`. The original roadmap is in `docs/ROADMAP.md`.

## Releases two to seven are on `main` (6 Dec 2026, evening)

Everything below this section describes how the day was planned; this is where it ended.
Each release went to `main` by pull request after `premerge.yml` passed (lint and the smoke
image build, about 25 minutes), and `publish.yml` pushed the image.

- **Release two** (#7): the release-two list below, all of it.
- **Release three** (#8): dock icons full size (margin hints in `widgets/tasks.svg`); dock pins
  and Home favourites moved to Aevora's Claude and ChatGPT tiles.
- **Release four** (#9): Plasma's theme and icon caches cleared once per image build
  (`aevora-theme-cache.service`, `/usr/share/aevora/build-id`), so new artwork shows after updates.
- **Release five** (#10): Aevora Dock with macOS magnification and bounce (`org.aevora.dock`,
  way back: `aevora-quick dock classic`), motion, Tahoe colours, Mac and Eleven looks, Aevora's own
  Kvantum and cursor styles, browser round two (ad blocking, privacy defaults, ECHO page actions).
- **Release six** (#11): the dock's root item asks for its resting width, so the panel builds it.
- **Release seven** (#12, merged 19:41): native ECHO (Kirigami app on llama.cpp, E6-E9), dock pins
  rearranged by drag (R7-3), `aevora-layout signature` keeps pins and clock settings (R7-4), live
  fixes R7-1 to R7-9. Of the day's laptop findings: R7-8 inotify limits (a sysctl drop-in, 1024
  instances; the initramfs parity check lists it as the one file a rebuild may add) and R7-9
  (running apps kept the Kvantum theme they started with after a look change, so dialogs showed
  Dusk controls on Dawn colours; `aevora-quick sync-style` now bounces widgetStyle through Fusion
  and back with the KGlobalSettings StyleChanged signal; Dele confirmed on the open clock dialog).

**ECHO E15:** the Android ECHO (Waydroid launcher) and the old Claude/ChatGPT web-launcher migrations were removed; native ECHO is the only ECHO (`aevora-home echo_kind` is `native` or `missing`). Waydroid stays for other Android apps.

**Open after release seven** (all in `FIXES.md`):
- R7-10: the top-bar clock turned 12-hour when OK was pressed in Digital Clock Settings with
  Time display "Use region defaults", on an en_GB session. Workaround: 24-hour. Check whether
  Home's clock (same `Qt.locale()` call) agrees; if so the session locale is at fault.
- R7-3: Escape during a dock drag and the slide feel need a look on the Chuwi.
- L3b: VS Code with the Copilot extension (ask Dele); ChatGPT window class unverified.
- L4: Aevora Agent input stays off until Dele says yes to `ydotool` in the image.
- L5: I4 rescue entry; before any ISO ships, a rootful ISO build and an in-Anaconda VM run.
- E10: ECHO chat sealing, deferred.

**The Chuwi runs Release six** (checked 6 Dec 18:00: no `<Theme>Dark` aliases in `/usr/share/Kvantum`);
Release seven arrives with the next `bootc upgrade` once `publish.yml` finishes.

## Release two (Dele, 6 Dec 2026, 08:51): everything pending, shipped as ONE update

Release one, part 1 is on `main` and installed on the Chuwi (snap layouts, ECHO, boot logo...).
Dele: "add all that is needed to the next update and begin that now". Integration branch:
**`release/two`** (from `main`). Each piece is built on its own branch from `release/two`, checked,
then merged into `release/two`. `release/two` goes to `main` once, when everything is in and
Dele has seen previews. Already in `release/two`: top bar 40 px + Inter clock + trash tile (H14, H15).

**Cloud session (claude.ai) builds:**
- R1 (superseded) The Android ECHO is removed: ECHO is the native app, and `aevora-echo` no longer
  runs `waydroid init` (Waydroid itself stays installed for Android apps).
- R2 System locale `en_GB.UTF-8` by default (login screen showed 12 h US time); boot menu entries
  read "Aevora" not "Aevora (development build)"; screenshot keys: Print = whole screen,
  Meta+Shift+S = region, Meta+Print = window.
- R3 Snap layouts: 8 px gaps between snapped windows and at screen edges; subtle outline on the
  focused window; the layout picker shows every layout clearly.
- R4 Dock and tray: rounded task highlight inside the dock and a dot under open apps
  (`widgets/tasks.svg`); Aevora status icons (wifi, battery, bluetooth, sound, brightness,
  night light, notifications, clipboard, media, phone); tray shows battery, wifi, sound and phone,
  the rest behind the arrow.
- R5 Looks: icon sets WhiteSur (macOS), Fluent (Windows 11), Papirus, Colloid; window styles
  WhiteSur, Fluent, Klassy; global themes "Aevora Mac" and "Aevora Eleven". Pinned versions.
- R6 Login and lock screen: Aevora wallpaper (H6), larger rounded password box, Aevora icons,
  default account picture.

**Laptop session (Claude Code on the Chuwi) builds**, because they need the real machine,
sudo or a VM:
- L1 H16 pop-up shadow (branch `fix/h16-popup-shadow`, in progress): finish, check live, merge
  into `release/two`.
- L2 Aevora browser (prototype `feat/aevora-browser`, option A): finish, check on the Chuwi
  (start page, colours, ECHO side panel, Install page as app), merge into `release/two`.
- L3 Claude Desktop (prototype `feat/claude-desktop`, Distrobox option A): finish, install it
  on the Chuwi, check it signs in, merge into `release/two`.
- L3b AI desktop apps (Dele, 6 Dec 09:06: "do the same for gpt, gemini, deepseek, copilot both
  microsoft and github"; Claude Desktop is installed and working on the Chuwi):
  - ChatGPT: OpenAI's official Linux desktop app (preview since 11 Aug 2026, .deb/.rpm, closed
    source): same route as Claude Desktop, installed on first use into the Distrobox, launcher
    exported to Home and the dock. Not redistributed in the image.
  - Gemini, DeepSeek, Microsoft Copilot: check for an official Linux desktop app; where there is
    none, a standalone app window (the Aevora browser's "app" mode: own window, own icon, no
    tabs), replacing today's open-in-browser launchers in `ai/applications/`.
  - GitHub Copilot: Copilot CLI (`brew install copilot-cli`, needs a Copilot subscription) with a
    "GitHub Copilot" launcher that opens it in Konsole; VS Code from Flathub with the Copilot
    extension: Dele wants both (6 Dec, 09:09).
  - Icons: an Aevora tile per service with its initial and its own colour; no company logos.
- L4 Aevora Agent (decision 4): build after L3; ask Dele before the `/dev/uinput` rule goes in.
- L5 Installer guard I1-I4 (decision 2A), tested in a VM with a fake Windows disk.
- Also on the Chuwi: snap layouts TESTING.md, Ctrl+Shift+Esc, ECHO with the APK.

**Laptop session state (6 Dec 2026, evening): L1-L5 and L3b merged into `release/two`**, each after an
independent review and a fix round; all test suites and ShellCheck pass; the full image builds
(`localhost/aevora:release-two`, "Aevora defaults verified", bootc lint 12 passed).
- L1 H16 shadow: done, checked live with notify-send.
- L2 browser: Chromium default with Firefox as fallback until Chromium is installed; ECHO side panel
  force-installed (extension id changes per image build: key is generated and deleted at build time;
  a fixed id needs a build secret, Dele's call). Chuwi checks: "Ask ECHO" end to end, web-page prompt,
  `flatpak info --show-metadata org.chromium.Chromium` still shows the Policy extension `version=1`.
- L3 Claude Desktop: installed on the Chuwi (container `aevora-claude`, claude-desktop 18.35363.2);
  Dele signed in. L3b: ChatGPT installed on the Chuwi (container `aevora-chatgpt`, 26.1201.41126,
  .deb signature and repo key pinned to 3BFA0E4AE8B8CC16A2D9BA684A3B4A566C4660E4); Gemini, DeepSeek,
  Microsoft Copilot as Chromium app windows; GitHub Copilot CLI launcher (checksum-verified download,
  not installed); letter-tile icons; one-time update script moves old dock pins to the desktop apps.
  Open: VS Code + Copilot extension (ask Dele); ChatGPT window class `ChatGPT` unverified on a live window.
- L4 Aevora Agent: built and checked live (window list; refuses when off). Input is NOT enabled:
  the parent image's udev rules already give the seat user /dev/uinput, so adding `ydotool` to the
  image is the real yes; waiting for Dele.
- L5 installer guard: I1-I3 done, VM-tested against disk-image files only. WARNING: ISOs built by the
  old build-installer.sh (no kickstart) wipe every disk unattended; never use them. Owed before any
  ISO ships: rootful ISO build and an in-Anaconda VM run (see FIXES.md). I4 rescue entry open.

Rules for both: rebase on `release/two` before merging into it; never merge to `main` without
Dele's word; nothing that erases a disk is automated.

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
      default for video files and Elisa for music in `kde-mimeapps.list`. R19 kept Elisa.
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
Started from Claude Desktop, Claude Code's shell is **inside the `aevora-claude` Distrobox
(Ubuntu)**: `/etc/os-release` says Ubuntu, there is no `rpm`, `/usr/share/Kvantum` is missing,
and `apt` works with sudo (ShellCheck was installed there on 6 Dec). The host is one call away:
`distrobox-host-exec <command>` (same `$HOME`, so `~/.config` and `~/.cache` are shared;
`spectacle -b -n -a -o ~/.cache/x.png` screenshots the active host window for a look).
Test suites run in the container; the one that needs `python3-dbus` is covered by CI.
`gh` lives in `~/.local/bin` (the old Homebrew one went with WSL); `gh auth setup-git` points
git's credential helper at it. `dnf` cannot install anything: the image is read-only.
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
