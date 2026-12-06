# Aevora: fixes and improvements list

Status: **done** = in this tree and covered by a test; **built** = also seen in a built image;
**open** = not started; **check** = in the tree, needs a look on real hardware.

## Installer (do first)

| # | Item | Status |
|---|------|--------|
| I1 | No disk pre-selected: the person must choose the target | done: `desktop/installer/aevora-disk-guard`, run from the kickstart %pre (`tools/installer-config.sh`), covered by `test-installer-guard.sh`; ISO not built yet, not yet seen inside Anaconda |
| I2 | A disk holding Windows (NTFS / Microsoft EFI entry) needs typed confirmation, named in plain words | done: listed as "has Windows on it" (NTFS, BitLocker, Microsoft reserved/recovery, dynamic disk, Storage Spaces, Microsoft/Boot on the EFI partition, also inside an Intel RST or other RAID set), needs ERASE WINDOWS (ERASE alone refused); any RAID member disk needs ERASE WINDOWS too; disks under 32 GB listed as too small and refused; same guard and test; ISO not built yet |
| I3 | Plain summary before writing: target disk, size, what will be erased | done: same guard and test; ISO not built yet |
| I4 | Rescue entry on the stick (shell with testdisk, photorec, ntfs-3g, efibootmgr) | open: bootc-image-builder has no setting for extra boot entries or extra installer packages; needs a follow-up |
| I5 | Aevora branding in the installer (the side panel still shows the Fedora logo) | open |
| I6 | English (UK) formats as the default; keyboard stays US (Dele's Chuwi is US with Portuguese second legends) | open |
| I7 | Progress that moves during the image copy (or a note that it takes 20-40 minutes) | open |
| I8 | Show internal disks the firmware hides from Windows (the 58 GB drive) clearly labelled | open |

**Do not use an installer ISO built before the disk guard.** An ISO made by the earlier
`tools/build-installer.sh` (no kickstart in its config) gets bootc-image-builder's own
kickstart: `clearpart --all` and automatic partitioning, so it erases **every disk** in the
computer without asking. Delete any such ISO and any stick written from it.

**Still owed before any ISO with the guard ships** (stand-in tests and the VM harness check
the guard on its own, not inside Anaconda). One run in a VM, ISO built by bootc-image-builder
(the pinned build, bib v89), two virtual disks, checking:
- Cancel (C, or no answer) restarts the VM and clears nothing: both disks unchanged after.
- A guard that exits 0 without writing `/tmp/aevora-storage.ks` stops Anaconda (a missing
  `%include` is fatal in the main kickstart pass), rather than installing with defaults.
- Whether a getty (login prompt) on tty6 competes with the guard for the keyboard.
- Whether Anaconda starts installing straight after the guard (the kickstart is complete
  enough to skip the hub) or stops on its summary screen first; the docs say which.

## Look and feel

| # | Item | Status |
|---|------|--------|
| L1 | Top bar and dock: no shadow at all (was a smudge past the edges) | built, seen clean on the Chuwi (photo, 6 Dec) |
| L2 | Top bar and dock edges smooth on real hardware (scale 1.0, 1.25, 1.5) | check |
| L3 | Only the six Aevora themes offered: Breeze Dark/Twilight Global Themes and stock colour schemes removed (Breeze itself kept as Plasma's fallback) | done, not built |
| L4 | Padding in buttons, list rows and dialogs (all ten styles) | built, check |
| L5 | Login screen shows the Aevora wallpaper (`WallpaperPluginId`) | built, check |
| L6 | Dusk: tray icon contrast after a fresh login | check |
| L7 | Wallpapers for Coast, Sage, Ember, Graphite | open (artwork) |
| L8 | Home: footer icons sized and spaced as in the tablet design | check |

## Desktop

| # | Item | Status |
|---|------|--------|
| D1 | Aevora Home replaces Kickoff; Meta opens it | built, check |
| D2 | Home search matches names only; ECHO card | done, not built |
| D3 | Workspace pills respond to clicks (MouseArea) | built, check |
| D4 | Control Centre: six theme dots; popup opens | built, check |
| D5 | Windows apps on double-click (Bottles) with a real .exe | check |
| D7 | Screen corners: top left Overview, bottom left this workspace's windows, bottom right show desktop | done, not built |
| D8 | Alt+Tab with large live previews (thumbnail grid) | done, not built |
| D9 | Drag to side, corner or top edge for half, quarter or full screen | done, not built |
| D10 | Snap layouts: drag a window to the top middle, choose from several split layouts | done, not built |
| D11 | Snap assist: after placing one window, offer the other open apps for the remaining space | done, not built |
| D6 | Aevora Files opens a folder path, then becomes the default file manager | open |

## Everyday tools (PROJECT_STATE item 10)

| # | Item | Status |
|---|------|--------|
| T1 | Task Manager: System Monitor renamed (every language), pinned in the dock (Signature, Classic), Ctrl+Shift+Esc as well as Meta+Esc (the entry's own `X-KDE-Shortcuts`) | done, not built |
| T2 | Claude Code – Aevora launcher: Konsole in `~/aevora_` (home folder if missing, with a note), `claude --continue` or a new conversation, a clear message if Claude Code is not installed | done, not built |
| T3 | Media players: VLC and Elisa from Flathub on first start (`aevora-media.preinstall`); VLC default for video, Elisa for music | done, not built |
| T4 | Phone link: KDE Connect named Aevora Link, `kdeconnect` firewall service in the default zone (FedoraWorkstation), tray entry on by default, Phone tile in the Control Centre | done, not built |

## ECHO (offline AI)

| # | Item | Status |
|---|------|--------|
| E1 | ECHO launcher in the dock, Home favourites and AI menu (`org.aevora.echo.desktop`) | done, not built |
| E2 | Android ECHO via Waydroid: add Waydroid to the image, first-run setup, install the APK | done, not built; needs a check on the Chuwi |
| E3 | Native ECHO for the desktop (`aevora-echo`): Linux build of the engine | open (needs the engine source) |
| E4 | Aevora Agent: ECHO and Claude Code can see and act on the desktop | open |
| E5 | ECHO (native), phase 1 foundation: llama-server built from llama.cpp b13032 into the image, Python core (engine, catalogue, resumable checked downloads, E4B/E2B speed check, chat history), Kirigami window with chats, Models and first run (`aevora-echo-native`, `org.aevora.echo-native.desktop`); Waydroid ECHO unchanged | done, not built: unit tests in pre-merge (fake llama-server); needs the image build and a real model run on the Chuwi |
| E6 | Native ECHO is "the" ECHO (Dele, 6 Dec): `org.aevora.echo.desktop` (the id the dock and Home pin) now opens `aevora-echo-native`; the Waydroid one stays installed as "ECHO (Android)", `org.aevora.echo-android.desktop`. A one-time kconf_update drops the Android launcher's old icon copy of `org.aevora.echo.desktop` from `~/.local/share/applications`, which would otherwise keep the pin on Android | done, not built: `test-echo-native-launcher.sh`; check on the Chuwi that the existing dock pin opens the native window |
| E7 | Home's "Ask ECHO" box, its chips, Open and the browser's `aevora-echo:` links hand the question to native ECHO: `aevora-echo-native --ask TEXT` (one argument, never through a shell or Qt's option parsing) opens a new chat with it in the composer; one window per person, a second start hands over through a private Unix socket and brings the window forward | done, not built: `test_handoff.py`, `test_bridge_ask.py` (needs PySide6, skipped in CI), Home and browser cases; window raise on Wayland to check on the Chuwi |
| E8 | ECHO's icon is Dele's companion avatar (`org.aevora.echo`, hicolor PNG 16-512 from `dele-aevora.png`, `tools/make-echo-icon.py`) in the dock, Home and the window; the 16 companion characters and 3 pet sheets copied from the ECHO app into `echo/companions/` and installed to `/usr/share/aevora/echo/companions/` (Dele's art, his go-ahead 6 Dec) | done, not built |
| E9 | ECHO (Android) shows the Android app's own icon: `aevora-echo` writes its icon copy as `org.aevora.echo-android.desktop` on every start (no longer over the native ECHO's id) | done, not built: `test-aevora-echo.sh` cases 15-16 |
| E10 | Chat history sealed at rest (AES-256-GCM, key from the Secret Service/KWallet, ARCHITECTURE section 8) through the history codec seam | open: next phase (needs `python3-cryptography` and a Secret Service client in the image, a plain-to-sealed migration and the locked-wallet pause) |

## Platform

| # | Item | Status |
|---|------|--------|
| P1 | Source on GitHub (private), premerge on every push | done (`efunnuga-bamidele/aevora_`) |
| P2 | Image published to GHCR; `bootc switch` once; `bootc upgrade` after | done; the Chuwi switched on 6 Dec and booted the published build |
| P3 | Claude Code preinstalled in the image | open |
| P4 | os-release ID `aurora` to `aevora` once nothing depends on it | open |
| P5 | Claude Desktop via Distrobox (Dele chose 3A): `aevora-claude-desktop` sets up an Ubuntu 24.04 box with Anthropic's apt repository on first use, then just opens the app; stops plainly with no internet or a same-named non-Ubuntu container; details in `docs/RELEASE-ONE-DECISIONS.md` section 3 | done, not built (branch `feat/l3-claude-desktop`); installed for real on the Chuwi 6 Dec (claude-desktop 18.35363.2) |
| P6 | ChatGPT via Distrobox: `aevora-chatgpt-desktop` sets up its own Ubuntu 24.04 box on first use, downloads OpenAI's .deb and checks its `_gpgorigin` signature against OpenAI's key (shipped as `/usr/share/aevora/keys/openai-codex-linux.asc`, fingerprint pinned) before installing; removes OpenAI's repository if the key the package installs, or any update brings, isn't that key; the exported entry only handles `codex://`. The Claude and ChatGPT web launchers are replaced by the desktop apps (AI menu, dock, Home) | done, not built (branch `feat/l3b-chatgpt`); signature check run on the real chatgpt 26.1201.41126 .deb |

## Found on the first hardware boot (Chuwi, 6 Dec 2026)

| # | Item | Status |
|---|------|--------|
| H1 | Office suite: LibreOffice installs on first boot (Flathub) | done, not built |
| H2 | Dates, numbers and currency in British format by default (`plasma-localerc`) | done, not built |
| H3 | Aurora terminal greeting (name, links, tips) removed | done, not built |
| H4 | Boot splash shows the Aurora mark: Plymouth `bgrt` theme, `spinner/watermark.png`, also inside the initramfs. Needs the watermark replaced and the initramfs rebuilt; test in a VM before it ships | built, seen in a VM (6 Dec, local rootless build installed with `bcvk to-disk`, booted under QEMU/OVMF): the splash shows the Aevora mark from the first frame, then first-run setup. The initramfs is rebuilt in its own build step (`initramfs.sh`) and must match the parent's apart from the logos, `initrd-release` and the setuid bit on `usr/bin/mount` and `usr/bin/umount`, which dracut's copies lose in rootless builds (harmless: the initramfs runs as root). LUKS, TPM2 and FIDO2 unlock not tested in the VM |
| H5 | First-run setup says "Welcome to Plasma Desktop" on a white background (`plasma-setup`, `/etc/xdg/plasmasetuprc`) | partly done, seen in a VM: background is the Aevora wallpaper (dark), linked into the setup user's data folder under both names the screen looks for (`/usr/lib/tmpfiles.d/aevora-plasma-setup.conf`; with only the portrait `.png` name a landscape screen stayed grey); the build fails if plasma-setup stops looking there. The Aevora Welcome tour no longer opens in the setup wizard's own session (user `plasma-setup`), only at a real account's first login. Title open: "Welcome to Plasma Desktop" is text inside the plasma-setup program; "Powered by" already shows Aevora |
| H6 | Login screen background: was white on the installer build; confirm on the published build before changing anything (`/usr/lib/plasmalogin/defaults.conf` has the Aevora image and both plugin keys) | check |
| H7 | Hostname reads `aurora` on the installed machine: written by the installer, not by the image. Laptop: `sudo hostnamectl set-hostname aevora`. Installer: set it in the kickstart | open |
| H8 | Ragged right edge on selected list rows (Kvantum) | open |
| H9 | Dock icons blank until the first-boot Flatpaks arrive (browser, Bazaar): stand-in launchers with the icon and a "still installing" note | done, not built |
| H10 | KWin crashed once at login while the mouse moved (`InputRedirection::syncTabletWithMouse`, KWin 6.8.3, upstream). Watch; pin a fixed KWin if it repeats | check |
| U1 | Aevora Updates: Auto updates switch, Check now / Restart to update in the Control Centre, "update ready" notification with Restart now; no password (built on Aurora's uupd) | done, not built |
| H11 | Fingerprint sign-in on by default (`authselect` with-fingerprint); Dele enabled it by hand on the Chuwi, 6 Dec | done, not built |
| H12 | Dark line round every window (rounded-corners effect outline): outline off, soft shadow kept; Dele fixed it by hand on the Chuwi, 6 Dec | done, not built |
| H13 | Dark fringe on the top window corners: the title bar (Aurorae) draws its own arc and the shadow shows through its edge pixels. Fix: square title-bar corners, let the rounded-corners effect draw the one curve | done, not built |
| H14 | Top bar 27 px felt cramped and the clock text was scaled up in another face: bar 40 px (Dele chose 40), clock in Inter 10, no auto-size; existing desktops via a one-time Plasma update script | done, not built |
| H15 | Dock trash much smaller than the app icons and a bare can: now a silver tile like the apps. Still to check on the Chuwi: whether the trash widget itself sits smaller than the launchers | done, not built |
| H16 | Square light band under pop-ups (notifications especially): the shadow's bottom margin (s+4) was larger than its edge piece, leaving a bare band, and the other sides ran 4 px under the glass with square corners. Fix: margins equal the edge thickness on every side, corner pieces cut out the 18 px corner. Tuned live on the Chuwi, 6 Dec | done, not built |
| R5 | More looks: WhiteSur, Fluent, Colloid and Papirus icon sets; WhiteSur and Fluent window styles; global themes Aevora Mac (WhiteSur, top bar and dock) and Aevora Eleven (Fluent, Windows 11-like taskbar); all pinned and checked. Klassy still to come | done, not built |
| R1 | ECHO first run: Waydroid init gets the download addresses (Fedora has none built in) | done, not built |
| R2 | Boot menu and About read "Aevora"; Print = whole screen, Meta+Shift+S = box, Meta+Print = window; system language British English (login screen) | done, not built |
| R3 | Snap layouts: 8 px gaps between snapped windows and at the edges (picker and assist outlines match); thin accent outline on the focused window only, existing desktops via a one-time update | done, not built |
| H17 | Dock task highlight square and poking out of the dock: rounded tile inside the dock and a short bar under running apps (widgets/tasks.svg) | done, not built |
| H18 | Home: ECHO chips overlap the hint text and the power row crowds the ECHO card; ECHO shows the Aevora A, not its avatar; "Claude" has a compass icon | fixed in release/two: cards sized to content, footer below a spacer (render checked); ECHO uses its own Android icon once installed; AI apps get Aevora letter tiles (L3b) |
| H19 | ECHO (APK) is ARM-only (arm64-v8a): needs libhoudini on Intel (waydroid_script, installed by hand 6 Dec, not in the image: proprietary). ECHO setup should offer it, and pick org.aevora.pocket itself instead of asking | fixed in release/two: aevora-echo picks org.aevora.pocket; for an ARM-only APK without a native bridge it explains and runs /usr/libexec/aevora/aevora-echo-arm via pkexec (waydroid_script pinned to 4a50dab). Tests 37/37 |
| H20 | ECHO opens Android full screen with no minimise: set persist.waydroid.multi_windows true | fixed in release/two: set once, Android restarted once. Check on the Chuwi |
| R4 | Aevora status icons (184: Wi-Fi, wired, battery and charging, Bluetooth, sound, microphone, brightness, night light, notifications, clipboard, media, phone) in light and dark; tidy tray: phone, sound, network, battery shown, the rest behind the arrow (layout and one-time update) | done, not built |
| R6 | Login screen plain white (Chuwi, 6 Dec): Image= pointed at the wallpaper folder | fixed in release/two: login screen gets the picture file (images/3840x2160.png), asserted in build.sh. Password box restyle and default avatar not in this release |
| L3b review | ShellCheck SC2016 disables (reasoned) on the `sh -c` calls in `distrobox-app.sh` and `aevora-claude-desktop`, all new scripts in the CI lint list | done |
| L3b review | ChatGPT launcher in the dock (`signature.js`) and Home's default favourites (`aevora-home`) | done, test-aevora-home |
| L3b review | Claude and ChatGPT launchers use the Aevora tiles (`Icon=org.aevora.ai.claude` / `.chatgpt`), asserted in `build.sh` | done |
| L3b review | No `__pycache__`/`.pyc` tracked; root `.gitignore` | done |
| L3b review | Home favourites saved for the old web launchers (`org.aevora.ai.claude.desktop`, `org.aevora.ai.chatgpt.desktop`) map to the desktop apps | done, test-aevora-home |
| L3b review | ChatGPT helper deletes a partly downloaded .deb before reporting the failure | done, test-chatgpt-desktop |
| L3b review | A key listing that fails (container error) is logged and leaves the vendor's repository in place; only a listed key with another fingerprint removes it (`key_has_fingerprint` returns 2 for an unreadable key) | done, test-chatgpt-desktop |
| R3-1 | Release two on the Chuwi (6 Dec, 12:37): dock icons tiny inside the dock | fixed in release/three: tasks.svg had no margin hints, so Plasma padded each task by the 18 px frame pieces; every state now has 4–6 px margins (test-plasma-theme checks it) |
| R3-2 | Dock shows the official Claude and ChatGPT icons beside Aevora's Claude tile; Home favourites lack ChatGPT | fixed in release/three: one-time update aevora-2026-12-ai-pins.js moves exported Claude/ChatGPT pins to Aevora's launchers and adds ChatGPT beside Claude; saved Home favourites get ChatGPT beside Claude once (removing it sticks) |
| R4-1 | Dock icons still tiny after Release three (Chuwi, 6 Dec, 14:39) | fixed in release/four: Plasma refreshes theme/icon caches only when a file date changes, and image files keep one fixed date. Each image now has /usr/share/aevora/build-id; aevora-theme-cache (user unit before plasmashell) forgets plasma_theme_*, plasma-svgelements*, ksvg-elements* and icon-cache.kcache once per build. test-aevora-theme-cache |
| R4-2 | Release three dock update treated aevora-claude-code.desktop as Claude Desktop | fixed in release/four for docks not yet updated; Claude Code was not in the default dock |
| R5-colour-1 | Top bar icons "too plain" (Dele, 6 Dec 14:49): macOS Tahoe state colours | done, test-status-colours: tray glyphs stay ColorScheme-Text; fixed accents only for state, Dawn and Dusk values each ≥3:1 on the theme surface. Wi-Fi connected (network-wireless-0…100, plasma-nm) and Bluetooth with a device connected (network-bluetooth-activated, bluedevil) blue; battery -charging green, battery-010 (6–14 %) amber, battery-000 (≤5 %) red sliver (powerdevil/plasma-workspace BatteryIcon); microphone-sensitivity-low/medium/high (plasma-pa in-use indicator) orange; new camera-on/-ready/-off (camera indicator), camera-on green; muted speaker greyed. Check on the Chuwi |
| R5-colour-2 | Control Centre tiles fill with their own colour when on | done, test-status-colours: Wi-Fi and Bluetooth blue, Light/Dark orange, Auto updates green, Aevora Agent red-orange, Phone green while a paired phone is in reach (aevora-quick `phone=connected`, test-aevora-quick); glyph white, or near-black where white is under 3:1. No Do Not Disturb tile exists, so none added |
| R5-colour-3 | Top bar clearer glass, like Tahoe's menu bar | done, test-plasma-theme: only the `north-` panel frame is lighter (0.40 → 0.22 with blur, 0.84 → 0.72 without); the dock is unchanged. A solid top bar is already Plasma's own panel setting (Opacity: Opaque), so no new switch. Camera indicator no longer hidden behind the tray arrow (signature.js; one-time aevora-2026-12-camera.js for existing desktops). Readability over busy wallpapers: check on the Chuwi |
| R5-looks-1 | Dark macOS look (Dele, 6 Dec 14:47): "Aevora Mac" becomes Aevora Mac Dawn (same id, Dawn colours, WhiteSur icons and buttons) and Aevora Mac Dusk is added (Dusk colours, kvantum-dark, WhiteSur-dark icons and buttons); not added to the Control Centre picker (six colour dots fill it; the Mac looks are in System Settings > Global Themes) | done, not built: test-looks |
| R5-looks-2 | Old Fedora/Aurora/KDE themes removed from every theme list (Dele, 6 Dec 14:54): build_files/prune-looks.py keeps aevora* (any case), the curated WhiteSur/Fluent/Colloid/Papirus sets and Plasma's fallbacks, logs each removal, then checks every remaining Global Theme and system default names only installed items. Breeze icons/Breeze Dark/Adwaita hidden (Hidden=true); Breeze Global Theme and "default" Plasma style stay listed (Plasma 6.8 has no way to hide them that keeps them working as fallbacks); Next wallpaper is a link to Aevora's | done, not built: test-looks; the PR smoke build is the real check |
| R5-looks-3 | People whose look, colours, icons, Plasma style, window style or cursor was removed | done, not built: aevora-looks-fallback (user unit after plasmashell, once per person) applies Aevora Dawn without resetting panels; test-looks |
| R5-styles-1 | Dele, 6 Dec 14:56: Aevora's own Plasma styles | done, not built: make-plasma-theme.py writes aevora (unchanged), aevora-mac (clear glass, large corners, soft shadows) and aevora-eleven (frosted, flat, 8 px); all follow Dawn/Dusk. test-plasma-theme |
| R5-styles-2 | Aevora's own application styles | done, not built: Kvantum AevoraMacDawn/AevoraMacDusk (pill buttons, gradient, accent menu rows, overlay scroll bars) and AevoraElevenDawn/AevoraElevenDusk (flat, 4 px, accent underline on focused fields). test-kvantum-themes |
| R5-styles-3 | Aevora's own pointer styles | done, not built: AevoraCursors (Aevora), AevoraCursorsDark (Aevora Dark), AevoraMacCursors (Aevora Mac), AevoraElevenCursors (Aevora Eleven); Plasma 6 SVG cursors plus Xcursor made at image build (make-cursors.py, rsvg-convert); all 115 Breeze cursor names. test-cursors |
| R5-dock | Dock too small; wanted macOS behaviour (Dele, 6 Dec 14:46): 64 px icons magnifying up to 1.75x under the pointer (neighbours pushed aside), bounce while an app starts and on attention, small running dots, name above the hovered icon | done, not built: org.aevora.dock replaces icontasks in the Signature dock (panel 130 px: the strip above the dock is reserved for the zoom, as agreed); one-time update aevora-2026-12-dock.js moves existing docks with their pins; `aevora-dock classic` (or `aevora-quick dock classic`) goes back. test-dock-magnify, test-plasma-update-dock, test-aevora-dock; needs a look on the Chuwi |
| R5-dock review | Reduced motion: animation speed "instant" leaves Kirigami's longDuration at 1 ms, not 0 (libplasma clamps it), so the dock still magnified and bounced | done, not built: dock.js reducedMotion (longDuration <= 1, as Plasma's own QML): no magnification, no bounce, a faded starting dot instead; a hop is never shorter than 300 ms. test-dock-magnify |
| R5-dock review | Panel background given back only in Component.onDestruction, when the widget may already be gone | done, not built: given back on libplasma's destroyedChanged(true) (Remove, with Undo putting it back; a script's remove()), and `aevora-dock classic` sets releasePanel on the dock first; onDestruction is a guarded fallback. Behaviour checked with the preview stand-ins; check on the Chuwi |
| R5-dock review | Dock update swapped widgets without checking the dock was installed (Plasma adds a "Could not find" placeholder instead) | done, not built: does nothing unless knownWidgetTypes lists the dock to switch to and the added widget is really that type; `aevora-dock` says the dock is not installed. test-plasma-update-dock, test-aevora-dock |
| R5-dock review | A running app pinned under another launcher (Dolphin as preferred://filemanager) offered "Keep in Dock" again | done, not built: the menu uses the task model's HasLauncher role; such an app shows neither Keep nor Remove (its own URL cannot unpin it). test-dock-magnify |
| R5-dock review | Trash icon for a new user (no ~/.local/share/Trash/files yet): FolderListModel then listed its working directory, so the trash looked full and never updated | done, not built: full only while the trash folder itself is listed; looks again every 10 s until it exists (never creates it) |
| R5-dock review | Dock shows apps from all virtual desktops | kept on purpose: macOS behaviour (owner's choice) |
| R6-1 | Release five on the Chuwi (6 Dec, 16:25): no dock. The panel was there (130 px) but the Aevora Dock measured 0×0 and its view was never built | fixed in release/six: Plasma builds a panel widget's view only once the widget has a size (libplasma compactRepresentationCheck ignores 0 sizes) and sizes it from the root item's Layout; the dock now asks for its resting width on its root, as Plasma's task manager does. Confirmed on the Chuwi with a user-local copy: 686×130, view built. test-aevora-dock checks it |

## Browser (PROJECT_STATE items 9 and 10, option A; docs/AEVORA-BROWSER.md)

| # | Item | Status |
|---|------|--------|
| B1 | Aevora browser: Chromium from Flathub on first start, default for web pages and links (dock, Home); Firefox kept installed | prototype, not merged |
| B2 | Aevora settings as recommended policies (Aevora blue, start page on home, new tab and startup) through Flatpak's `org.chromium.Chromium.Policy` extension, linked in at boot | prototype, not merged; seen applied in Flathub Chromium 158 (headless) |
| B3 | Offline start page: greeting, clock, the person's own shortcuts; no search box, no network | prototype, not merged |
| B4 | Websites as apps: Chromium's "Install page as app"; Flathub's Chromium already has home access, so no override | prototype, not merged; check on the Chuwi |
| B5 | ECHO side panel: a small extension (text box, Ask ECHO) force-installed by policy, signed at build time with a key that is not kept; it opens `aevora-echo:ask?q=...`, which `aevora-home ask-url` alone accepts and hands to ECHO as data; only the extension may open that link without a prompt | done, not built; seen installed and enabled in Flathub Chromium 158 (headless); the button end to end is a Chuwi check |
| R5-motion | macOS-like motion (Dele, 6 Dec): genie minimise, windows zoom, Mission Control, smooth pop-ups, launch feedback | done, not built; look/kwinrc turns on magiclamp, scale, overview, slide, slidingpopups, fadingpopups, startupfeedback and turns off squash and fade; klaunchrc keeps the bouncing cursor and task-manager feedback; Overview stays on the top-left corner (BorderActivate=7; bottom right still shows the desktop); Meta+Tab opens Overview via a once-per-user kconf_update script (only if the person had not set either shortcut). Animation speed untouched. test-macos-motion; feel on the laptop is a manual check |
| B6 | Ad and tracker blocking: uBlock Origin Lite (`ddkjiahejlhfcafbddmgiahcphecmpfh`, from its project page) force-installed from the Chrome Web Store in the one forcelist `pack-echo.py` writes; pausable per site in its own panel | done, not built; install from the Web Store in Flathub Chromium is a Chuwi check |
| B7 | Privacy defaults as recommended policies (third-party cookies blocked, HTTPS-First balanced, no metrics or crash reports, no search suggestions, Safe Browsing standard), names checked against Chromium's policy_definitions; promotions and sign-in interception managed off (cannot be recommended); `BrowserSignin` left to the person | done, not built |
| B8 | "Aevora Browser" with its own tile in menu, dock and Home: a per-person copy of the entry under Chromium's id, written at login (Flatpak exports outrank /usr/share), Flathub's command, hidden until installed | done, not built; check on the Chuwi |
| B9 | ECHO page actions: Summarise this page, Explain selection, Translate selection (activeTab + scripting, text trimmed to ask-url's 2000 characters) | done, not built; activeTab from the panel button is a Chuwi check |
| B10 | Start page polish: Aevora glow, even shortcut grid with per-site hues, quiet wordmark; Dawn/Dusk with the system | done, not built; previews rendered headless |
| B11 | `aevora-open-web` decided "a browser is installed" by the launcher file alone, but the login step now writes Aevora's Chromium entry for everyone, so on an offline first boot the "Web browser needed" offer never showed; it now also requires the entry's TryExec target to be runnable (absolute path, or PATH plus the two Flatpak export bin folders); no TryExec counts as installed (Firefox) | done, not built; test-aevora-browser.sh case "Aevora's browser entry without Chromium installed offers the install" |
| B12 | `aevora-browser-launcher` rewrote the copy whenever it carried the mark, undoing a person's edit at each login (menu editor keeps the mark); the stamp now holds the sha256 of what was last written and the copy is refreshed only while it still matches, otherwise left alone for good (a deleted copy stays deleted; a stamp from before this change counts as edited) | done, not built; cases "edited Aevora copy is kept across logins" and "untouched copy is refreshed when the image's version changes" |
| R7-1 | Mac Dusk on the Chuwi (6 Dec): white, unstyled menus. `~/.config/kdeglobals` had no `[KDE] widgetStyle`, Qt fell back to kvantum-dark, which looks for `<theme>Dark` (AevoraMacDuskDark, missing) and drew Kvantum's default | fixed: every look's defaults sets `widgetStyle=kvantum` (dusk, ember, graphite were kvantum-dark; their theme is now named in full by `aevora-quick sync-style`: AevoraDark, AevoraEmberDark, AevoraGraphiteDark), sync-style also writes `[KDE] widgetStyle=kvantum` into kdeglobals when absent or different, build.sh installs a `<Theme>Dark` alias (file links inside a real folder) for every theme without a dark twin (Dawn themes point at their Dusk) and asserts them; prune-looks keeps them. test-looks, test-aevora-quick, test-kvantum-themes |
| R7-2 | Claude Desktop's window showed the vendor's orange logo as a second dock icon: the Distrobox export (hidden by NoDisplay) still carried `StartupWMClass=com.anthropic.Claude`, so the window matched it, not Aevora's tile | fixed: `export_entry` (shared by Claude Desktop and ChatGPT) drops StartupWMClass from the hidden export on every start, so machines already set up are repaired at the next open; Aevora's launchers already name the window class (Claude `com.anthropic.Claude`, ChatGPT `ChatGPT`, ChatGPT's real class not confirmed). test-claude-desktop, test-chatgpt-desktop |
| R7-3 | Dock icons could not be rearranged (Dele, 6 Dec 17:25) | done, not built: drag an icon along the Aevora Dock, macOS style: it follows the pointer (magnified), the others slide aside (reorder.js slots over magnify.js layout), the drop calls TasksModel.move() and, for a pinned app, syncLaunchers(), so `launchers` keeps the new order; an open app that is not pinned moves among the open apps for the session only (as macOS; Plasma's move() keeps pins before open apps). Escape gives the drag up (the dock asks for the keyboard while dragging: AcceptingInputStatus); the trash stays at the end; no slide with reduced motion. test-dock-reorder; previews r7-dock-drag. Escape and the slide feel need a look on the Chuwi |
| R7-4 | Apps removed from the dock came back, and the clock's 12-hour setting went back to the default, after a theme change and the update (Dele, 6 Dec) | fixed for the path found: nothing in `aevora-quick theme`/aevora-looks-fallback resets panels (Plasma 6.8 `plasma-apply-lookandfeel -a` applies the layout only with --resetLayout, lnftool.cpp), the dock update and `aevora-dock` carry the widget's own pins, libtaskmanager keeps pins whose app is missing, the dock writes only after `ready`. Pins and clock both at their defaults mean the panels were rebuilt by signature.js: `aevora-layout signature` (menu: Desktop layout) built the new dock with AEVORA_LAUNCHERS and a fresh clock. signature.js now carries the existing dock's pins and the top bar clock's Appearance settings; a desktop rebuilt from empty (Global Theme with its layout, first login) still gets Aevora's. test-signature-layout. Which rebuild happened on the Chuwi is a laptop check (layout-backups) |
| R7-5 | Release five's motion did nothing on the Chuwi: animation speed was Instant (AnimationDurationFactor=0) | done, not built: the person's setting is never changed by itself; `aevora-quick status` reports `animations=off` at Instant and the Control Centre then shows an "Animations: Instant" tile whose tap runs `aevora-quick animations on` (factor 1, with --notify). test-aevora-quick |
| R7-7 | A file picker opened from an app kept Dusk colours after switching to Dawn (Chuwi, 6 Dec) | fixed in release/seven: `aevora-quick theme` restarts plasma-xdg-desktop-portal-kde after applying a look; test-aevora-quick |
| R7-8 | "Inotify Instance Capacity Low" pop-up on the Chuwi (6 Dec, 17:50): the per-user inotify instance limit is Fedora's 256 and Chromium, Claude Desktop, ChatGPT, Plasma and the Distrobox apps held 115 at the time, more while the pop-up showed | fixed: `/usr/lib/sysctl.d/60-aevora-inotify.conf` raises `fs.inotify.max_user_instances` to 1024 and `max_user_watches` to 524288 (the image sets no inotify limits otherwise); build.sh asserts the file. The pop-up is KDE's kde-inotify-survey; its "Increase Instance Limit" button wrote `/etc/sysctl.d/50-kde-inotify-survey-max_user_instances.conf` with the same 256 on the Chuwi (17:50), and sysctl.d sorts by file name across directories, so Aevora's 60- file wins. dracut copies sysctl.d into the initramfs, so initramfs.sh's parity check lists the file as one the rebuild may add (test-boot-logo). Takes effect on the next boot of the image; `sudo sysctl -w fs.inotify.max_user_instances=1024` now |
| R7-9 | Digital Clock Settings on Mac Dawn: the date-format field, combo boxes and buttons dark with light text inside a light dialog ("dark and white at the same time", Dele, 6 Dec 17:51). Kvantum reads its theme once, when an app creates the style; plasmashell started 17:23 under the Dusk theme, the look changed at 17:29 (kvantum.kvconfig) and the palette followed live at 17:43, so plasmashell's own dialogs drew Dusk controls on Dawn colours. Reproduced on a fresh `kcmshell6 kcm_fonts` started under AevoraMacDusk | fixed: when `sync_style` changes the Kvantum theme it bounces `[KDE] widgetStyle` through Qt's Fusion and back to kvantum with a `KGlobalSettings.notifyChange(StyleChanged)` D-Bus signal each (plasma-integration recreates the style only on a name change; the signal alone and `kwriteconfig6 --notify` did nothing, checked live). A runtime lock keeps `aevora-style-sync.path` from undoing the bounce. Costs a half-second Fusion flash in open windows. The bounce run by hand on the Chuwi put the open clock dialog right (Dele, 6 Dec 18:15: "its ok"). test-aevora-quick |
| R7-10 | Top-bar clock went to 12-hour ("05:55 PM") at 17:51 when Dele pressed OK in Digital Clock Settings with Time display "Use region defaults": appletsrc now holds `use24hFormat=0`, plasmashell's LANG and plasma-localerc are en_GB.UTF-8 (24-hour), yet plasmashell's region default renders 12-hour. Likely what R7-4 saw as "the clock's 12-hour setting went back to the default" | open: plasmashell's Qt.locale() could not be probed from the scripting console (no `Qt`). Workaround: Time display → 24-hour. Check on the Chuwi whether Home's clock (same Qt.locale() call) also shows 12-hour; if so the session locale, not the applet, is at fault |
