# Novrin layer on the desktop image — plan (Phase 3)

Status: **plan, nothing built yet.** Implements D27 (themes, Signature default) on the image from
ADR-0001. Design is owned by ChatGPT (D11); this file records how it maps onto the pinned image.

## 1. What the pinned image ships today (inventory, 30 Nov 2026)

Read from `localhost/novrin:dev` (Aurora `45.20261124.1`, Plasma and KWin **6.8.3**).

| Item | Where it comes from | Owned by a package? |
|---|---|---|
| OS name and identity (`NAME="Aurora"`, `ID=aurora`, URLs, `DEFAULT_HOSTNAME`, `LOGO`) | `/usr/lib/os-release` | Image layer |
| Default Global Theme `dev.getaurora.aurora.desktop` (a Breeze Dark variant, GPLv2+) and `…auroralight.desktop` | `/usr/share/plasma/look-and-feel/` | No (image layer) |
| Which Global Theme, splash and favourites are default | `/usr/share/kde-settings/kde-profile/default/xdg/` `kdeglobals`, `ksplashrc`, `kicker-extra-favoritesrc` | Image layer over `kde-settings` |
| Aurora wallpapers (`aurora-wallpaper-1…12`, `aurora`) and `/usr/share/backgrounds/aurora` | wallpaper directories | No (image layer) |
| Fedora and KDE wallpapers | `f45-backgrounds-*`, `desktop-backgrounds-kde`, `plasma-workspace-wallpapers`, `fedora-workstation-backgrounds` | Yes |
| About-page logo | `/etc/xdg/kcm-about-distrorc` → `system-logo-white.png` (`generic-logos`) | Mixed |
| Aurora banner | `/usr/share/pixmaps/aurora-banner.svg` | No |
| Boot splash | Plymouth `bgrt` / `spinner` (Fedora) | Yes |
| Panel launcher icon (the Novrin "N" mark) | Set by the Aurora layout script | Image layer |
| Aurora settings tools | `kcm_ublue`, `/usr/share/ublue-os/just/` recipes | Mixed |
| Colour schemes | Breeze and Oxygen only | Yes |

Aurora's own artwork and names cannot ship as Novrin's (trademark and identity). Upstream
(Fedora, KDE) artwork can stay available but is not the Novrin default.

## 2. Steps, each built, booted in the test VM and reviewed

| Step | Adds | Depends on |
|---|---|---|
| **A. Identity** | `os-release` (NAME, ID, PRETTY_NAME, URLs, DEFAULT_HOSTNAME), About-page logo, hostname default. `ID_LIKE` keeps `fedora` | Logo from ChatGPT; URLs need domains (R61), so placeholders until clearance |
| **B. Remove Aurora branding as default** | Novrin becomes the default Global Theme, splash and wallpaper; Aurora's look-and-feel, wallpapers and banner removed or hidden in the image layer | Step C; Aurora audit for anything else that names Aurora |
| **C. Novrin Global Theme (light and dark)** | Colour schemes from the D27 tokens, Plasma Style (panels and pop-ups, frosted with the 92 % / 88 % backing floors), window decoration settings, splash, wallpaper pair, adaptive light/dark switching | Wallpapers and tokens from ChatGPT |
| **D. Signature layout** | Slim top panel (workspaces, search, tray, clock) and floating centred launcher (icons with labels) via the Global Theme's layout script | Step C |
| **E. Classic and Developer layouts** | Bottom taskbar with Kickoff; Developer panels and optional side launcher; switching keeps windows and desktops | Step D |
| **F. Boot and login** | Plymouth theme and SDDM login styling with the Novrin logo | Logo; ADR-0001 Secure Boot notes |

## 3. Build mechanics

- Assets live under `desktop/shell/` (sources) and are installed by `desktop/image/build_files/` into
  `/usr/share/...` in the image layer. Nothing is written under `/etc/skel` or a user's home.
- **Security boundary (035):** `desktop/image/**` (identity metadata, defaults, installers, build-time
  selection) and `desktop/shell/runtime/**` (Global Theme layout scripts, QML or JavaScript, runtime
  metadata and configuration) are security paths. Only inert artwork is outside the gate:
  `desktop/shell/artwork/**` and `design/brand/**`. The reviewed installer copies named artwork files
  only, refuses symlinks, and rejects SVGs that contain scripts or external references.
- No unresolved URLs go into shipping identity files until real project URLs and clearance exist (R61).
- Each step: local build (cached, about two minutes), new test disk, boot in the VM, screenshots,
  Codex review.

## 4. Open points

1. **Name clash (resolved in 035, pending Dele):** Novrin Dawn and Novrin Dusk, identifiers `novrin-dawn`
   and `novrin-dusk`. Original note: the approved theme name "Aurora Light / Aurora Dark" collides with the parent
   distribution's name and its own `auroralight` Global Theme. Proposed to ChatGPT: rename the Novrin
   themes before they ship (for example "Novrin Dawn" and "Novrin Dusk"). Colours unchanged.
2. Version drift: earlier documents name Plasma 6.6; the pinned image has 6.8.3. Feasibility notes in
   message 029 need re-checking against 6.8.
3. Licence and provenance of every new asset (R62), including AI-generated artwork.
