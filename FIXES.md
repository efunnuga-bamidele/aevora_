# Aevora: fixes and improvements list

Status: **done** = in this tree and covered by a test; **built** = also seen in a built image;
**open** = not started; **check** = in the tree, needs a look on real hardware.

## Installer (do first)

| # | Item | Status |
|---|------|--------|
| I1 | No disk pre-selected: the person must choose the target | open |
| I2 | A disk holding Windows (NTFS / Microsoft EFI entry) needs typed confirmation, named in plain words | open |
| I3 | Plain summary before writing: target disk, size, what will be erased | open |
| I4 | Rescue entry on the stick (shell with testdisk, photorec, ntfs-3g, efibootmgr) | open |
| I5 | Aevora branding in the installer (the side panel still shows the Fedora logo) | open |
| I6 | English (UK) and UK keyboard as the defaults | open |
| I7 | Progress that moves during the image copy (or a note that it takes 20-40 minutes) | open |
| I8 | Show internal disks the firmware hides from Windows (the 58 GB drive) clearly labelled | open |

## Look and feel

| # | Item | Status |
|---|------|--------|
| L1 | Top bar and dock: no shadow at all (was a smudge past the edges) | done, check |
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
| D10 | Snap layouts: drag a window to the top middle, choose from several split layouts | open (KWin script to write) |
| D11 | Snap assist: after placing one window, offer the other open apps for the remaining space | open (same script) |
| D6 | Aevora Files opens a folder path, then becomes the default file manager | open |

## ECHO (offline AI)

| # | Item | Status |
|---|------|--------|
| E1 | ECHO launcher in the dock, Home favourites and AI menu (`org.aevora.echo.desktop`) | done, not built |
| E2 | Android ECHO via Waydroid: add Waydroid to the image, first-run setup, install the APK | open (needs the APK) |
| E3 | Native ECHO for the desktop (`aevora-echo`): Linux build of the engine | open (needs the engine source) |
| E4 | Aevora Agent: ECHO and Claude Code can see and act on the desktop | open |

## Platform

| # | Item | Status |
|---|------|--------|
| P1 | Source on GitHub (private), premerge on every push | open (needs the repository) |
| P2 | Image published to GHCR; `bootc switch` once; `bootc upgrade` after | open |
| P3 | Claude Code preinstalled in the image | open |
| P4 | os-release ID `aurora` to `aevora` once nothing depends on it | open |
