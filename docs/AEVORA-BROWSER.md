# Aevora browser (option A)

Status: on `feat/l2-aevora-browser` (release two, L2), not merged. Dele chose option A (5A):
Chromium from Flathub, configured for Aevora, with the ECHO side panel. This page says what it
gives, what it cannot give, and the evidence for each claim. Round two (`feat/browser-r2`, 6 Dec):
ad and tracker blocking, privacy defaults, the name "Aevora Browser", ECHO page actions and a
polished start page; see [What's new in round two](#whats-new-in-round-two).

## Is it up to date?

Yes, as long as updates run. The browser engine is Flathub's Chromium, unchanged (158.0.8127.107
in Flathub's manifest on 6 Dec 2026), so security fixes and new versions arrive from Flathub with
every other app: **Aevora Updates** (Control Centre) and Flatpak's own updates install them, with
no step from Aevora. uBlock Origin Lite updates itself from the Chrome Web Store. Aevora's own
parts (settings, start page, ECHO panel, the name and icon) change with each Aevora image update.
To see the version: the menu, Help, About Chromium, or `flatpak info org.chromium.Chromium`.

The menu entry is a copy that freezes Flathub's Exec, MimeType and Actions (including `--arch=x86_64`); Aevora refreshes it with image updates, so a Flathub change to its own entry reaches the menu with the next Aevora update (an entry you have edited yourself is left as it is).

## What it is

Chromium from Flathub (`org.chromium.Chromium`), unchanged. Aevora adds settings and a start
page and nothing else, so security fixes arrive from Flathub the same way as any other app
update. Nobody at Aevora builds or signs a browser.

| Piece | Where |
|-------|-------|
| Google Chrome (RPM `google-chrome-stable`, R20) is in the image; the Chromium Flatpak is no longer preinstalled (R21, [below](#chromium-is-removed-r21)) | `desktop/image/build_files/build.sh` |
| Default for web pages and links, so the dock's browser icon (`preferred://browser`) opens it; each web type lists `com.google.Chrome.desktop` only (R21: the entry Chrome's windows resolve to, through the base image's KWin rule `chrome-fix`; `google-chrome.desktop` is hidden; Firefox went in R19) | `desktop/shell/runtime/kde-mimeapps.list` |
| Opening a link from the AI launchers | `aevora-open-web` runs `google-chrome-stable`; if it is somehow missing, it says so and falls back to `xdg-open` |
| Home favourite | `bin/aevora-home` |
| Aevora settings (policies) | `desktop/shell/runtime/browser/chromium/policies/recommended/aevora.json` |
| Start page (offline) | `desktop/shell/runtime/browser/chromium/start/index.html` |
| How Chrome and Brave get them | `build.sh` copies these files with the sandbox path rewritten to `/usr/share/aevora/chromium` |
| ECHO side panel (extension) | `desktop/shell/runtime/browser/echo-extension/` |
| ECHO packed, signed and named in policy at build time | `desktop/image/build_files/pack-echo.py` |
| `aevora-echo:` link handler | `bin/aevora-home ask-url`, `applications/org.aevora.echo-link.desktop`, `kde-mimeapps.list` |
| Name "Aevora Browser" and its icon (round two) | `browser/org.chromium.Chromium.desktop`, `libexec/aevora-browser-launcher`, `systemd/aevora-browser-launcher.service`, `tools/make-icons.py` (`org.aevora.browser`) |
| Privacy settings Chromium will not take as suggestions (round two) | `browser/chromium/policies/managed/aevora-quiet.json` |
| Ad and tracker blocking (round two) | uBlock Origin Lite, in the forcelist `pack-echo.py` writes |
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
| `BlockThirdPartyCookies` | true | Third-party cookies blocked (round two) |
| `HttpsOnlyMode` | `force_balanced_enabled` | HTTPS-First, balanced: sites open over HTTPS, with a warning before an insecure one (round two) |
| `MetricsReportingEnabled` | false | No usage or crash reports (round two) |
| `SearchSuggestEnabled` | false | What is typed in the address bar is not sent for suggestions (round two) |
| `SafeBrowsingProtectionLevel` | 1 | Safe Browsing stays at standard protection (round two) |

Each round-two name and value is from Chromium's own policy list
(`components/policy/resources/templates/policy_definitions/`, main branch, read 6 Dec): each has
`can_be_recommended: true` and `supported_on: chrome.*` from version 10, 94, 8, 8 and 83, and
`HttpsOnlyMode` says "force_balanced_enabled ... supported from M129 ... can be recommended to
users too". Flathub ships 158.

Three asked-for settings **cannot be recommended** (no `can_be_recommended` in their
definitions): `BrowserSignin`, `PromotionsEnabled` (which replaced the deprecated
`PromotionalTabsEnabled`) and `SigninInterceptionEnabled`. Two of them have no setting the person
could change anyway, so they are managed (enforced) in `policies/managed/aevora-quiet.json`:
`PromotionsEnabled: false` (no promotional tabs or welcome pages, including the ones that ask
you to sign in or make Chromium the default) and `SigninInterceptionEnabled: false` (no "move
this account to a new profile" dialog). `BrowserSignin` is **not set**: enforcing it would take
sign-in and sync away for good; the person can turn off "Allow Chromium sign-in" in settings.

### Start page

Greeting, clock and date, and shortcuts the person adds themselves (kept in the browser's own
storage). Colours are Aevora Dawn and Dusk. It loads nothing from the network: its content
security policy is `default-src 'none'`. It has no search box, because a page cannot use the
person's chosen search engine without naming one; the address bar searches.

### How the settings reach a sandboxed browser

History (R21): the Flatpak policy extension described here was removed with the Chromium Flatpak. Chrome and
Brave read the same files, copied by `build.sh` with the sandbox path rewritten.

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

## What's new in round two

- **Ad and tracker blocking.** uBlock Origin Lite (open source, Manifest V3; filter lists
  uBlock's own, EasyList, EasyPrivacy, Peter Lowe's) is force-installed: the person cannot remove
  it, and can turn filtering down or off for any site in its own panel (the toolbar's uBO Lite
  button). Its id, `ddkjiahejlhfcafbddmgiahcphecmpfh`, is the one its project page
  (github.com/uBlockOrigin/uBOL-home) links to on the Chrome Web Store; it installs and updates
  from the Web Store's update service (`https://clients2.google.com/service/update2/crx`, the
  default and the example in the `ExtensionInstallForcelist` definition). It is in the same
  forcelist as ECHO, written by `pack-echo.py`: Chromium takes each policy from one file only
  (`config_dir_policy_loader.cc`: the last file by name wins), so a second file naming
  `ExtensionInstallForcelist` would have dropped ECHO or uBlock. Not yet seen on a machine: this
  sandbox could not reach Flathub or the Web Store (see the checks below).
- **Privacy defaults** (above): third-party cookies blocked, HTTPS-First, no reports, no search
  suggestions, Safe Browsing standard; promotions and sign-in interception off.
- **The name "Aevora Browser"** with its own tile (`org.aevora.browser`, the AI tiles' letter
  style, Aevora blue) in the menu, the dock and Home. See below.
- **ECHO page actions**: Summarise this page, Explain selection, Translate selection.
- **Start page**: a soft Aevora-blue glow, the person's shortcuts in an even grid (each site
  keeps a colour from the Aevora icon hues), and a quiet AEVORA wordmark at the foot. It still
  follows the system's light or dark setting (Dawn, Dusk) and loads nothing from the network.

### The name "Aevora Browser" (the Chromium Flatpak launcher; R20)

Since R20 this describes the old Chromium launcher: the default browser is Chrome, whose own
`google-chrome.desktop` and `com.google.Chrome.desktop` are renamed to "Aevora Browser" in the image by `build.sh`. The build no longer ships that Chromium entry, and the login
unit now only removes its own unedited copy of it from the person's `~/.local/share/applications`; it writes nothing.
The rest of this section describes how that copy worked before R20.

Flatpak's exported launchers come before `/usr/share` in `XDG_DATA_DIRS`, so an entry in the
image cannot replace or hide Chromium's; only the person's own `~/.local/share/applications`
comes first. So at each login, before the desktop starts, the user unit
`aevora-browser-launcher.service` copies `/usr/share/aevora/browser/org.chromium.Chromium.desktop`
there, **under Chromium's own id**. That gives one browser in the menu (no duplicate to hide),
and everything that already names that id keeps working and shows the new name: the default
browser in `kde-mimeapps.list`, the dock's `preferred://browser`, Home's favourites. The entry
runs Flathub's own command line (`flatpak run ... --file-forwarding org.chromium.Chromium @@u %U @@`);
Aevora adds **no command-line flags**: everything Aevora sets is a policy, which the person
can see on `chrome://policy`, and a flag in the entry would not reach windows opened another way. `TryExec=/var/lib/flatpak/exports/bin/org.chromium.Chromium` hides
it until Chromium has downloaded (Home honours `TryExec` too). The copy carries `X-Aevora-Managed=browser`: it is refreshed after an image
update; a file the person made themselves (no mark) or a link is never touched; if the person
deletes it, it stays deleted (a stamp in `~/.local/state/aevora` remembers).

## R19: more ad and tracker blocking; vertical tabs

Checked against Flathub's Chromium 159.0.8154.58 (`flatpak info`, 11 Dec 2026).

- **Managed policies, `policies/managed/aevora-privacy.json`.** None of them can be recommended
  (no `can_be_recommended` in their `policy_definitions`, read 11 Dec), and each name is in the
  159 binary:

  | Policy | Value | Effect |
  |--------|-------|--------|
  | `AdsSettingForIntrusiveAdsSites` | 2 | Ads blocked on sites with intrusive ads (needs Safe Browsing, which stays on) |
  | `PrivacySandboxAdTopicsEnabled`, `PrivacySandboxSiteEnabledAdsEnabled`, `PrivacySandboxAdMeasurementEnabled` | false | The Privacy Sandbox ad features are off |
  | `PrivacySandboxPromptEnabled` | false | Its "ad privacy" prompt is not shown |
  | `DnsOverHttpsMode` | `off` | Chromium's own DoH is off: lookups go to the system resolver, where Shield already sends them to Quad9 over TLS (`DNSOverTLS=opportunistic`, `aevora-dns.resolved.conf`). Chromium's DoH would go around Shield's DNS switch and a VPN's DNS. The person cannot pick a DoH provider in Chromium. |

  `BlockThirdPartyCookies` stays recommended (round two).
- **uBlock Origin Lite** is unchanged: still force-installed from `pack-echo.py`'s single
  forcelist. The Web Store page for `ddkjiahejlhfcafbddmgiahcphecmpfh` was fetched again on
  11 Dec and is titled "uBlock Origin Lite - Chrome Web Store". The person cannot remove it but
  can pause it for a site from its panel. The new file names no forcelist, and build.sh and the
  test check that only `aevora-echo.json` does.
- **Vertical tabs are not set by Aevora.** Chromium 159 has them built in ("Show tabs vertically"
  when you right-click the tab strip, and in Settings, Appearance). It has no enterprise policy for
  them and no `chrome://flags` entry: its binary has the `VerticalTabs` feature and the profile
  pref `vertical_tabs.enabled`, but no `vertical-tabs` flag name and no policy name, while other
  flag names (`enable-parallel-downloading`) and policy names (`HttpsOnlyMode`) are found the
  same way. A profile pref cannot be preset from the policy folder, so the person turns them on.
  Aevora still adds no command-line flags.

## ECHO side panel

The panel does not talk to ECHO directly: it hands the question to the native ECHO app
(`aevora-echo-native`). It is a small Manifest V3 extension named ECHO: the toolbar button opens a side panel with a text box
and an **Ask ECHO** button. Sending opens the link `aevora-echo:ask?q=<question, URL-encoded>`.
On the desktop that link goes to `aevora-home ask-url`, which does what Home's ECHO search does
(`aevora-home ask`): it opens `aevora-echo-native --ask QUESTION`, so the question arrives in
the app as one argument.

- **The link is untrusted.** Any web page can try to open an `aevora-echo:` link. Chromium asks
  the person first for those; the policy `AutoLaunchProtocolsFromOrigins` lets only the ECHO
  extension's own origin (`chrome-extension://<id>`) open it without asking. The handler
  accepts exactly `aevora-echo:ask` with at most one parameter, `q`, and refuses everything
  else (another action, a host part, other parameters, a fragment, bad encoding: exit 2). The
  question is passed on as one argument, never through a shell; control characters become
  spaces and it is cut to 2000 characters. The worst a web page can do, after the person says
  yes, is open ECHO with a question of its choosing.
- **The extension** asks for `sidePanel`, `activeTab` and `scripting` only: no host permissions,
  no content scripts, nothing loaded from the network.

### Page actions (round two)

Above the text box: **Summarise this page**, **Explain selection** and **Translate selection**
(into the browser's language). Pressing one reads the tab in front through `activeTab` and
`scripting`: a small function runs in the page and returns its title, its visible text and the
selection, as text, capped at 20 000 characters. `echo-link.js` then builds the question (an
instruction, then the text, tidied: no control or invisible characters, folded spaces) and trims
it to 2000 characters, the most `aevora-home ask-url` keeps, ending a trimmed text with "…". It
leaves the browser only as the same `aevora-echo:ask?q=` link. `activeTab` is given when the
person clicks the ECHO button in the toolbar while the page is open; on another tab, or on pages
no extension may read (`chrome://`, the Web Store, the start page), the panel says to click the
ECHO button on that page and try again. The test builds each action's link from oversize text
with node and runs it through the real `ask-url`: accepted, and ECHO gets the question whole.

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
   it, and it replaces Firefox in Home's favourites. **R19: Firefox is no longer preinstalled.**
   `flatpak preinstall` synchronises, so dropping it from the list also uninstalls it from
   machines that have it, as the user chose.
2. **The name in menus is "Aevora Browser"** (round two), from a per-person copy of the entry
   under Chromium's id (above). About Chromium and the window title still say Chromium.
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

7. **uBlock Origin Lite cannot be removed** (force-installed). Filtering can be turned off per
   site in its panel. If Dele prefers it removable, it can move to a recommended install
   (`ExtensionSettings` with `installation_mode: normal_installed`).
8. **Promotions and sign-in interception are enforced off** (they cannot be suggestions); sign-in
   itself is left to the person.

## What option A cannot give

- **ECHO answering inside the panel.** Native ECHO has no local endpoint for the panel yet, so
  the panel hands the question over and ECHO opens beside the browser. Once it has one, the same
  panel can show its answers.
- **A full Aevora look** (tab strip, toolbar, icons, the name in About) needs a fork, which is
  option B. Option A changes only the colour Chromium builds its theme from.
- **Start page tiles for Aevora apps**: a web page cannot open desktop apps.

## Check on the Chuwi before merging

(Chromium Flatpak, kept until its removal.) After `bootc upgrade` and a restart: `flatpak info --show-metadata org.chromium.Chromium` still
shows `[Extension org.chromium.Chromium.Policy]` with `version=1` (the tmpfiles rule links the
policy folder in as version 1; build.sh cannot check this); `ls -l /var/lib/flatpak/extension/org.chromium.Chromium.Policy.aevora/x86_64/`
shows the link; Chromium opens on the start page; `chrome://policy` lists the Aevora policies;
install one site as an app and open it from Home. Round two: the menu, dock and Home show
"Aevora Browser" with the blue A tile and no second Chromium entry
(`ls ~/.local/share/applications/org.chromium.Chromium.desktop`); its windows group under that
icon in the dock; `chrome://policy` lists the five new recommended policies and
`PromotionsEnabled`, `SigninInterceptionEnabled` and the two-entry forcelist as OK; uBlock Origin
Lite is installed, cannot be removed, and its panel offers "No filtering" for a site;
`chrome://settings/security` shows "Always use secure connections" on (balanced) and standard
protection. ECHO page actions: click the ECHO button on a web page, then Summarise this page
(ECHO opens with the instruction and text copied); select words, then Explain and Translate.
Whether clicking the ECHO button (which opens the panel) grants `activeTab` in Chromium 158 is
only visible there; if not, the panel will say so on every page. ECHO: the extension appears in the
extensions menu; its panel's **Ask ECHO** opens ECHO with the question copied and no prompt.
Whether the desktop portal opens the link straight away or first asks which app to use (it
can, the first time, for a link type) is only visible there. From a web page, an
`aevora-echo:` link must still bring up Chromium's prompt.

## R20: Google Chrome

- **Chrome is the default** (`google-chrome-stable`, shown as "Aevora Browser"). The reason is Google
  account sync: bookmarks, passwords, history and extensions follow the person across devices.
- **Policies** are read from `/etc/opt/chrome/policies` (`managed/` and `recommended/`). `build.sh`
  writes them from the same files Chromium reads, with the folder as the host sees it
  (`/usr/share/aevora/chromium`). See `chrome://policy`.
- **Sign-in, sync and the password manager are allowed.** No Aevora policy blocks them, and
  `build.sh` fails the image if one does.
- **Web apps are migrated** from Chromium to Chrome by `kconf_update/aevora-chrome-web-apps.py`.
- **Brave is a second browser** (the `feat/r20-brave` branch adds it); Chrome stays the default.
- **Chromium is removed** (R21): see [Chromium is removed (R21)](#chromium-is-removed-r21).
- **Vertical tabs: no policy.** A search of Google's policy list
  (`chromeenterprise.google/policies`, no match for "vertical" and "tab strip") and the web found no
  Chrome policy for vertical tabs (Edge has `VerticalTabsAllowed`; Chrome has no equivalent
  that could be confirmed). Aevora sets nothing; the person turns it on in Chrome itself.

### Moving data from Chromium

1. Try Chrome's Settings -> "Import bookmarks and settings" first. Chrome's import list may not
   list Chromium (not confirmed: Google's help page does not name the browsers it offers), so if
   Chromium is missing, use steps 2 and 3.
2. Bookmarks: in Chromium, Bookmark manager (three-dot menu) -> Export bookmarks. In Chrome, import
   the HTML file from the same menu.
3. Passwords: in Chromium, `chrome://password-manager/settings` -> Export passwords. In Chrome, open
   the same page and import the CSV. Then delete the CSV: it holds the passwords in plain text.

### Chromium is removed (R21)

The Chromium Flatpak (`org.chromium.Chromium`) is no longer preinstalled, and `flatpak preinstall`
uninstalls it from machines that had it. Its profile data is kept (no `--delete-data`) in
`~/.var/app/org.chromium.Chromium`, so bookmarks and passwords can still be recovered:

1. Run `flatpak install flathub org.chromium.Chromium`.
2. In Chromium, export the bookmarks (Bookmark manager, Export bookmarks) and the passwords
   (`chrome://password-manager/settings`, Export passwords).
3. Import both into Chrome (steps 2 and 3 of "Moving data from Chromium" above), then delete the
   password CSV: it holds the passwords in plain text.
