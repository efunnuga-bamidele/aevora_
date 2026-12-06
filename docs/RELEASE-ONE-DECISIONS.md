# Release one: decisions for Dele

**Decided 6 Dec 2026, 08:13: Dele chose "all recommended".**

| # | Item | Decision |
|---|---|---|
| 1 | Setup screen title (H5) | A: ask upstream (KDE, and Aurora who patch the file); no own package |
| 2 | Installer safety (I1-I4) | A: keep Anaconda, add the `%pre` Windows-disk guard, rescue entry; test in a VM first |
| 3 | Claude Desktop | A: Ubuntu container via Distrobox, Anthropic's apt repository, launcher exported to the dock |
| 4 | Aevora Agent | Yes: build after Claude Desktop; off by default, switched on from the Control Centre, visible indicator; Dele says yes to the `/dev/uinput` rule for one group |
| 5 | Aevora browser | A: Flathub Chromium, Aevora-configured (policies, start page, colours, ECHO side panel, install page as app) |

Written overnight, 6–7 Dec 2026. Each item says what is blocked, the options, and the one
I recommend. Nothing here has been built yet; say which way to go and it gets built.

## 1. Setup screen title (H5)

The background is fixed (Aevora wallpaper). The heading "Welcome to Plasma Desktop" is
text compiled into the `plasma-setup` program (`LandingComponent.qml`, lines 135–136); no
setting changes it. "Powered by Aevora" underneath already reads the system name.

- **A. Ask upstream (recommended).** A one-line change, `i18n("Welcome to<br/><b>%1</b>",
  distroName)`, sent to KDE (and Aurora, who already patch this file). Free, but takes weeks.
- B. Rebuild `plasma-setup` ourselves with that line. Works now, but we then own a package
  and must rebuild it on every Plasma update.
- C. An English (UK) translation file that "translates" the heading. Unverified; only
  works for en_GB, and hides that language's other translations of the program.

## 2. Installer safety (I1–I4)

Needs root (bootc-image-builder runs rootful) and a VM to test; neither was available
overnight, and nothing that erases a disk is changed without a test. Options:

- **A. Keep Anaconda, add a pre-install guard (recommended to try first).** A kickstart
  `%pre` script checks every disk for Windows (NTFS, Microsoft EFI entries) and the
  installer's own summary is kept. Expected limits (to confirm in a VM): Anaconda's storage screen pre-selects
  the only disk on single-disk machines, and a `%pre` script cannot ask for typed
  confirmation in the graphical installer, so I1/I2 are only partly met.
- B. A small Aevora installer on the live stick (Qt/QML): choose disk (none selected),
  plain summary, typed confirmation for a Windows disk, then `bootc install to-disk`.
  Meets I1–I4 fully and looks like Aevora (I5), but it is new software that erases disks
  and needs careful testing in VMs with fake Windows disks.
- The rescue entry (I4) is the same in both: a second boot entry on the stick with
  testdisk, photorec, ntfs-3g and efibootmgr.

To do either: one evening with sudo for the ISO build, and a VM (QEMU works here inside
a container with /dev/kvm).

## 3. Claude Desktop (item 7)

Anthropic ships the Linux app as a `.deb` from its own apt repository, for Ubuntu 22.04+ /
Debian 12+ (beta since 30 Jun 2026). Repackaging it into the image means redistributing
Anthropic's software in a public image, which needs Anthropic's permission.

- **A. Ubuntu container via Distrobox (recommended).** Distrobox is already in the image. A
  "Set up Claude Desktop" launcher creates an Ubuntu 24.04 container, adds Anthropic's apt
  repository there, installs `claude-desktop`, and exports its launcher to the dock. The
  app stays unchanged and is updated by Anthropic's repository; nothing is redistributed.
- B. Convert the `.deb` at first start on the laptop (not in the image). Works, but it is
  unsupported and breaks on every library mismatch.
- C. Put it in the image. Not without written permission from Anthropic.

**Built (A)** (branch `feat/l3-claude-desktop`, from the prototype on `feat/claude-desktop`):
`aevora-claude-desktop` and the "Claude Desktop" launcher. Installed for real on the Chuwi on
6 Dec 2026 with the helper itself: box `aevora-claude` created, claude-desktop 18.35363.2 from
Anthropic's repository, entry exported, the app opened and ran; a second run just opened it.
Choices made:

- Image `docker.io/library/ubuntu:24.04` by tag, not digest: it is only the starting point, and
  apt installs current packages anyway, so a digest would make nothing reproducible and would
  start new boxes from an ever older base.
- Key and repository exactly as Anthropic's guide; the key's fingerprint is checked
  (`31DDDE24…1A7ECACE`) with a throwaway gpg home (the box shares the person's home).
- Installed without Recommends, keeping sound, tray, certificates and Claude Code's tools: about
  500 MB to download, 1.7 GB on disk. Left out: gnome-keyring (conflicts with KDE Wallet; the
  app reaches the host's wallet, notifications, tray and portal over the shared session bus, all
  checked) and QEMU for Cowork (about 400 MB; Cowork untested in a container).
- Updates: at most once a day, when opened, `apt-get update && apt-get upgrade` in the box in the
  background (Anthropic's documented update), with a notification when the app changed.
- Electron 45 picks Wayland by itself; no extra flags. The host system bus is not in the box
  (a harmless log line). Sign-in staying saved in KDE Wallet: check at the first real sign-in.
- The exported entry (icon, `claude://` sign-in handler) is hidden only when Aevora's own
  launcher is installed, so a machine on an older image still has a menu entry; it is hidden
  on the first open after the image brings the launcher, and exported again if it goes missing.
- Before changing anything, setup stops with a plain message when downloads.claude.ai can't be
  reached, or when a container called `aevora-claude` exists from another image (left alone).
- Removal: `distrobox enter aevora-claude -- distrobox-export --app
  /usr/share/applications/com.anthropic.Claude.desktop --delete`, then
  `distrobox rm --force aevora-claude`.

## 4. Aevora Agent (item 8)

Local screen control for Claude Desktop and Claude Code (screenshot portal, ydotool, KWin
D-Bus) as an MCP server. It can see and act on everything on screen, so the design matters
more than the code:

- Off by default; switched on per session from the Control Centre; a visible indicator
  while on; switching off kills the server.
- ydotool needs access to /dev/uinput (root daemon or a udev rule for one group); that rule
  is the security boundary and needs your yes.
- Screenshots through the desktop portal, which shows KDE's own consent prompt.

Recommended: build it after Claude Desktop (option 3A) is in, so it can be tested with the
real client.

## 5. Aevora browser (item 9)

A real Chromium fork means building Chromium (hours per build, large servers) and rebasing
on every security release; one missed update is a security hole. Options:

- **A. Chromium from Flathub, Aevora-configured (recommended).** Policies for the start page,
  theme colours, ECHO side panel as an extension, "Install page as app" (Chromium's own
  feature; needs the Flatpak permission for `~/.local/share/applications` and icons).
  Security updates come from upstream the same day.
- B. A Chromium fork. Full control of the look; needs build servers and a maintainer.

## 6. Start at login (item 10)

Nothing to build: System Settings → Autostart → Add… → pick the app.
