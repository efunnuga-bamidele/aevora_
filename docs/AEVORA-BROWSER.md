# Aevora browser (option A): a prototype

Status: prototype on `feat/aevora-browser`, not merged. Dele has not chosen between option A
and option B yet (`docs/RELEASE-ONE-DECISIONS.md`, section 5). This page says what option A
gives, what it cannot give, and the evidence for each claim.

## What it is

Chromium from Flathub (`org.chromium.Chromium`), unchanged. Aevora adds settings and a start
page and nothing else, so security fixes arrive from Flathub the same way as any other app
update. Nobody at Aevora builds or signs a browser.

| Piece | Where |
|-------|-------|
| Installed on first start (Flathub) | `desktop/shell/runtime/flatpak/aevora-browser.preinstall` |
| Default for web pages and links, so the dock's browser icon (`preferred://browser`) opens it | `desktop/shell/runtime/kde-mimeapps.list` |
| Dock icon before it has finished installing | `desktop/shell/runtime/applications/first-boot/org.chromium.Chromium.desktop` |
| Home favourite, the AI launchers' "no browser yet" offer | `bin/aevora-home`, `bundles/browser.list`, `bin/aevora-open-web` |
| Aevora settings (policies) | `desktop/shell/runtime/browser/chromium/policies/recommended/aevora.json` |
| Start page (offline) | `desktop/shell/runtime/browser/chromium/start/index.html` |
| How Flatpak finds them | `desktop/shell/runtime/browser/aevora-chromium-policy.conf` (tmpfiles rule) |
| Checks | `tools/tests/test-aevora-browser.sh`; build.sh asserts the installed files |

### Settings

All are **recommended** policies: they are the starting point, and the person can change each
one in Chromium's settings. Nothing is enforced and no search engine is chosen for them.

| Policy | Value | Effect |
|--------|-------|--------|
| `BrowserThemeColor` | `#2F6FEB` | Chromium builds its colours from Aevora blue (light and dark follow the system) |
| `HomepageLocation`, `ShowHomeButton`, `HomepageIsNewTabPage` | start page, on, off | Home button opens the Aevora start page |
| `RestoreOnStartup`, `RestoreOnStartupURLs` | 4, start page | A new window opens on the start page |
| `NewTabPageLocation` | start page | New tabs show the start page |

### Start page

Greeting, clock and date, and shortcuts the person adds themselves (kept in the browser's own
storage). Colours are Aevora Dawn and Dusk. It loads nothing from the network: its content
security policy is `default-src 'none'`. It has no search box, because a page cannot use the
person's chosen search engine without naming one; the address bar searches.

### How the settings reach a sandboxed browser

Flathub's Chromium cannot read the host's `/etc/chromium`. Its own metadata declares the
extension point it reads instead (`flatpak info --show-metadata org.chromium.Chromium`):

    [Extension org.chromium.Chromium.Policy]
    directory=chromium/policies
    subdirectories=true
    merge-dirs=policies/managed;policies/recommended
    version=1

and the Chromium binary is built to read `/app/chromium/extensions/policies`, which the app
links to `/app/chromium/policies/policies` (the merged folder). Flatpak loads an extension that
was not installed from a remote from `<installation>/extension/<name>/<arch>/<version>`. On
Aevora `/var` is machine state, not image, so the image ships the files in
`/usr/share/aevora/chromium` and a tmpfiles rule links
`/var/lib/flatpak/extension/org.chromium.Chromium.Policy.aevora/x86_64/1` to that folder at
every boot. An image update changes the settings with no step on the machine. Inside the
sandbox the folder appears as `/app/chromium/policies/aevora`, which is why the start page
address is `file:///app/chromium/policies/aevora/start/index.html`.

### Websites as apps

Chromium's own "Install page as app" needs to write `~/.local/share/applications` and
`~/.local/share/icons`. Flathub's Chromium already has `filesystems=home` in its metadata, which
covers both, so **no Flatpak override is needed** (and none is shipped). The app's
`xdg-desktop-menu` is Flathub's helper (`flextop`), which marks the entries it writes with
`X-Flatpak-Part-Of` and checks their `Exec=` line, so an installed web app starts through the
Flatpak. Not yet seen on the Chuwi: install one page as an app and check it opens from Home.

## Evidence (Chromium 158.0.8127.107 from Flathub, 6 Dec 2026)

Installed into a throwaway Flatpak installation (`FLATPAK_USER_DIR` in a scratch folder, its
own `HOME`), the shipped `browser/chromium` folder linked in as
`extension/org.chromium.Chromium.Policy.aevora/x86_64/1`, exactly as the tmpfiles rule does on
a real machine. Then:

- Inside the sandbox: `/app/chromium/extensions/policies/recommended/aevora.json ->
  /app/chromium/policies/aevora/policies/recommended/aevora.json`, and
  `/app/chromium/policies/aevora/start/index.html` present.
- Run headless (`--headless=new --remote-debugging-port`, no window), `chrome://policy` read
  over the DevTools protocol listed every Aevora policy as *Platform, Machine, Recommended, OK*:
  `BrowserThemeColor #2F6FEB`, `HomepageIsNewTabPage false`, `HomepageLocation`,
  `NewTabPageLocation`, `RestoreOnStartupURLs` (all the start page), `RestoreOnStartup 4`,
  `ShowHomeButton true`.
- The first tab at start-up was `file:///app/chromium/policies/aevora/start/index.html`,
  title "Aevora", and a new tab (`chrome://newtab/`) also showed the page titled "Aevora".

## Decisions for Dele

1. **Chromium becomes the default browser**: the dock's browser icon, links and web pages open
   it, and it replaces Firefox in Home's favourites. **Firefox stays installed**: `flatpak
   preinstall` synchronises, so removing Firefox from the list would uninstall it from the
   Chuwi on the next start. Say if Firefox should go (new installs only is not possible with
   preinstall alone).
2. **The name in menus is "Chromium"**, from Flathub's own launcher. Calling it "Aevora
   browser" would need Aevora's own launcher in front of Flathub's.
3. **"Managed by your organisation"**: Chromium shows this line in its menu and on
   `chrome://management` whenever any policy is present, recommended ones included (seen in
   the evidence run). This is the cost of setting the start page and colour without a fork.
4. **Settings are suggestions, not locks** (recommended, not mandatory). If the colour and
   start page should stay put, they can move to `policies/managed`.

## What option A cannot give

- **ECHO sidebar: deferred until E3.** A side panel is a Chromium extension page (`side_panel`,
  Manifest V3). ECHO today is the Android app in Waydroid with no web interface, and a web page
  cannot start a desktop app, so the panel could only show a link that does nothing useful.
  Once native ECHO (E3) offers a local HTTP endpoint, a small extension can show it in the side
  panel. Shipping it then needs an extension in the same Flatpak extension folder (the
  `org.chromium.Chromium.Extension` point merges `extensions`) or a force-install policy;
  `ExtensionInstallForcelist` needs an update address, which Chromium expects to be a web
  address, so that part needs a check when it is built. Nothing is built for it now.
- **A full Aevora look** (tab strip, toolbar, icons, the name in About) needs a fork, which is
  option B. Option A changes only the colour Chromium builds its theme from.
- **Start page tiles for Aevora apps**: a web page cannot open desktop apps.

## Check on the Chuwi before merging

After `bootc upgrade` and a restart: `ls -l /var/lib/flatpak/extension/org.chromium.Chromium.Policy.aevora/x86_64/`
shows the link; Chromium opens on the start page; `chrome://policy` lists the Aevora policies;
install one site as an app and open it from Home.
