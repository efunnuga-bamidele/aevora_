# Aevora browser (option A)

Status: on `feat/l2-aevora-browser` (release two, L2), not merged. Dele chose option A (5A):
Chromium from Flathub, configured for Aevora, with the ECHO side panel. This page says what it
gives, what it cannot give, and the evidence for each claim.

## What it is

Chromium from Flathub (`org.chromium.Chromium`), unchanged. Aevora adds settings and a start
page and nothing else, so security fixes arrive from Flathub the same way as any other app
update. Nobody at Aevora builds or signs a browser.

| Piece | Where |
|-------|-------|
| Installed on first start (Flathub) | `desktop/shell/runtime/flatpak/aevora-browser.preinstall` |
| Default for web pages and links, so the dock's browser icon (`preferred://browser`) opens it; each web type lists Chromium, then Firefox | `desktop/shell/runtime/kde-mimeapps.list` |
| Until Chromium has downloaded | Firefox stays the default (second in each web type's list in `kde-mimeapps.list`); no stand-in launcher for the browser |
| Home favourite, the AI launchers' "no browser yet" offer | `bin/aevora-home`, `bundles/browser.list`, `bin/aevora-open-web` |
| Aevora settings (policies) | `desktop/shell/runtime/browser/chromium/policies/recommended/aevora.json` |
| Start page (offline) | `desktop/shell/runtime/browser/chromium/start/index.html` |
| How Flatpak finds them | `desktop/shell/runtime/browser/aevora-chromium-policy.conf` (tmpfiles rule) |
| ECHO side panel (extension) | `desktop/shell/runtime/browser/echo-extension/` |
| ECHO packed, signed and named in policy at build time | `desktop/image/build_files/pack-echo.py` |
| `aevora-echo:` link handler | `bin/aevora-home ask-url`, `applications/org.aevora.echo-link.desktop`, `kde-mimeapps.list` |
| Checks | `tools/tests/test-aevora-browser.sh`; build.sh asserts the installed files |

### Settings

All are **recommended** policies: they are the starting point, and the person can change each
one in Chromium's settings. No search engine is chosen for them. The only enforced
(managed) policies are the two that install the ECHO side panel and let it open its links (below).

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
`~/.local/share/icons`. Flathub's Chromium already has `filesystems=home` in its metadata (checked again
for 158.0.8127.107 on 6 Dec: `filesystems=home;/run/.heim_org.h5l.kcm-socket;`), which covers both, so **no Flatpak override is needed** (and none is shipped). The app's
`xdg-desktop-menu` is Flathub's helper (`flextop`), which marks the entries it writes with
`X-Flatpak-Part-Of` and checks their `Exec=` line, so an installed web app starts through the
Flatpak. Not yet seen on the Chuwi: install one page as an app and check it opens from Home.

## ECHO side panel

ECHO is still the Android app in Waydroid, so the panel does not talk to it directly. It is a
small Manifest V3 extension named ECHO: the toolbar button opens a side panel with a text box
and an **Ask ECHO** button. Sending opens the link `aevora-echo:ask?q=<question, URL-encoded>`.
On the desktop that link goes to `aevora-home ask-url`, which does what Home's ECHO search does
(`aevora-home ask`): sets ECHO up on first use, opens it and copies the question for pasting.

- **The link is untrusted.** Any web page can try to open an `aevora-echo:` link. Chromium asks
  the person first for those; the policy `AutoLaunchProtocolsFromOrigins` lets only the ECHO
  extension's own origin (`chrome-extension://<id>`) open it without asking. The handler
  accepts exactly `aevora-echo:ask` with at most one parameter, `q`, and refuses everything
  else (another action, a host part, other parameters, a fragment, bad encoding: exit 2). The
  question is passed on as one argument, never through a shell; control characters become
  spaces and it is cut to 2000 characters. The worst a web page can do, after the person says
  yes, is open ECHO with some text on the clipboard.
- **The extension** asks for the `sidePanel` permission only: no access to any site, no content
  scripts, nothing loaded from the network.

### How the ECHO extension is installed

What Flathub's Chromium 158 offers, from its metadata and binary:

| Way | Verdict |
|-----|---------|
| `ExtensionInstallForcelist` with a `file://` update manifest | **Used.** Verified: installed and enabled at first start |
| External-extension JSON (`<id>.json` in `/app/chromium/extensions/extensions`, fed by the `org.chromium.Chromium.Extension` point) | Not used: a second Flatpak extension and boot link, and the person could remove ECHO only for it to come back with the next image's new id |
| An unpacked extension with a public `key` in its manifest | Not possible: neither path above takes an unpacked folder; both need a signed CRX |
| `--load-extension` | Not possible: Flathub's launcher is not Aevora's to change |

So the extension ships as a signed CRX3 file next to the policies, in the same Policy
extension folder (`/usr/share/aevora/chromium/echo/`, seen as
`/app/chromium/policies/aevora/echo/`), with an update manifest pointing at it by `file://`.
`policies/managed/aevora-echo.json` force-installs it from that manifest and holds the
`AutoLaunchProtocolsFromOrigins` rule. Both are **managed** (mandatory) policies:
`ExtensionInstallForcelist` cannot be recommended, and keeping the link rule beside it means it
always names the installed id.

**No private key is in the repository or the image.** A CRX must be signed, and the extension id
is derived from the signing key. `pack-echo.py` generates a key during the image build, signs
the CRX, writes the id into the update manifest and the policies, and deletes the key. The cost:
every image build gives ECHO a new id. Chromium removes the old copy when its id leaves the
force-install list and installs the new one, so nothing is left behind, but anything tied to the
id (the toolbar pin, the panel left open) starts fresh after each update. A fixed id would need
the key kept as a build secret; that is Dele's call, not made here.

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
- ECHO side panel (L2, same method, a fresh profile; the folder made by `pack-echo.py` exactly
  as build.sh runs it, id `kklcekajlkjdbfaloegcjbnclninkckn` for that run): `chrome://policy`
  listed `ExtensionInstallForcelist` and `AutoLaunchProtocolsFromOrigins` as *Platform, Machine,
  Mandatory, OK* beside the seven recommended ones, all OK. DevTools `Target.getTargets` showed
  the service worker `chrome-extension://kklcekajlkjdbfaloegcjbnclninkckn/background.js`, and
  `chrome://extensions-internals` showed ECHO 1.0, `EXTERNAL_POLICY_DOWNLOAD`, `ENABLED`, no
  disable reasons, permissions `sidePanel` only. `panel.html` opened as a page titled "ECHO".
  (DevTools may not attach to a force-installed extension's pages, Chromium's own rule, so the
  button was not pressed headless: that would also have asked the real desktop to open the link.)

## Decisions for Dele

1. **Chromium becomes the default browser**: the dock's browser icon, links and web pages open
   it, and it replaces Firefox in Home's favourites. **Firefox stays installed**, and is the
   default while Chromium is still downloading, so an existing machine never has no browser: `flatpak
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

5. **ECHO is force-installed**: the person cannot remove or turn off the ECHO extension, and
   its button is not pinned to the toolbar (it sits in the extensions menu; the panel is also in
   Chromium's side panel list). Pinning it (`ExtensionSettings` `toolbar_pin: force_pinned`)
   would stop the person unpinning it.
6. **ECHO's id changes with every image build** (no key is kept; see above).

## What option A cannot give

- **ECHO answering inside the panel.** ECHO is an Android app with no local endpoint, so the
  panel hands the question over and ECHO opens beside the browser. Once native ECHO (E3) has a
  local endpoint, the same panel can show its answers.
- **A full Aevora look** (tab strip, toolbar, icons, the name in About) needs a fork, which is
  option B. Option A changes only the colour Chromium builds its theme from.
- **Start page tiles for Aevora apps**: a web page cannot open desktop apps.

## Check on the Chuwi before merging

After `bootc upgrade` and a restart: `flatpak info --show-metadata org.chromium.Chromium` still
shows `[Extension org.chromium.Chromium.Policy]` with `version=1` (the tmpfiles rule links the
policy folder in as version 1; build.sh cannot check this); `ls -l /var/lib/flatpak/extension/org.chromium.Chromium.Policy.aevora/x86_64/`
shows the link; Chromium opens on the start page; `chrome://policy` lists the Aevora policies;
install one site as an app and open it from Home. ECHO: the extension appears in the
extensions menu; its panel's **Ask ECHO** opens ECHO with the question copied and no prompt.
Whether the desktop portal opens the link straight away or first asks which app to use (it
can, the first time, for a link type) is only visible there. From a web page, an
`aevora-echo:` link must still bring up Chromium's prompt.
