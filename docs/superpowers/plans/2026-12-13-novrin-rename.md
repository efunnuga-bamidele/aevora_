# Novrin Rename (Release Twenty-Four) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rename the OS from Aevora to Novrin everywhere, in what users see and in internal identifiers, without losing anything on machines that already run Aevora.

**Architecture:** One rename map drives a scripted, reviewable rename of file contents and paths. A brand guard test fails on any "aevora" left outside an explicit allowlist. Installed systems are carried over by one kconf_update script (config keys and state folders) and one Plasma update script (widgets and dock pins). Compatibility shims for old command names and desktop-file IDs last one release. The bootc image is published under both names until the Chuwi has switched.

**Tech Stack:** bash, Python 3 (kconf_update), Plasma scripting JS (tested under node), bootc/OCI, GitHub Actions.

**Spec:** this document. The decision record is in memory `brand-name-novrin`: the brand is Novrin, the company stays BJTM Technologies, and Aevora was dropped because aevora.com is a cybersecurity firm.

## Global Constraints

- Brand spelling: **Novrin** (capital N). All-caps only where the old text was all caps (`NOVRIN_`).
- Company line, on the Welcome and About screens only: `Novrin OS, by BJTM Technologies`.
- Rename map, applied longest match first and case-preserving: `org.aevora.` → `org.novrin.`; `aevora` → `novrin`; `Aevora` → `Novrin`; `AEVORA` → `NOVRIN`. This covers `/usr/share/aevora`, `/usr/libexec/aevora`, `/usr/lib/aevora`, `/var/cache/aevora`, `~/.config/aevora`, `~/.local/state/aevora`, `$XDG_DATA_HOME/aevora`, all `aevora-*` commands and units, and theme IDs (`AevoraDawn` → `NovrinDawn` and so on).
- **ECHO keeps its name.** ECHO is a product, not the brand.
- **Frozen, never renamed:** the filenames of every file that exists today in `desktop/shell/runtime/plasma-updates/` and `desktop/shell/runtime/kconf_update/`, and every `Id=` inside those `.upd` files. Plasma and kconf_update remember what already ran by file name and Id, so renaming one would run it again on the Chuwi. Their *contents* do get the new IDs (the `.upd` `Script=` lines keep pointing at the frozen `.py` names).
- `ghcr.io/<owner>/aevora` keeps being published alongside `ghcr.io/<owner>/novrin` until the Chuwi has switched and run one Novrin build. Dropping it is a later release.
- Migration code must be idempotent. A second run, or a run after an interrupted first run, leaves the same result. It never overwrites a file that already exists at the new location.
- Shims for old names (`aevora-*` commands, `org.aevora.*.desktop`) exist for this release only and live under `desktop/shell/runtime/compat/`.

## Review Focus

1. **Dock pins and Home favourites from before the update.** They name `org.aevora.*.desktop`. After the update every pin must still show its icon and launch. This is pinned in Task 4 (`pins_rewritten`) and Task 5 (alias desktop files).
2. **Typing an old command from habit** (`aevora-quick dock classic`). It must still work and print the new name once. Pinned in Task 5 (`test-compat-shims.sh`).
3. **Old update scripts running a second time** because their filename or Id changed. Pinned in Task 1, where the guard's allowlist checks the frozen names exist unchanged, and in Task 3, where the rename tool skips them.
4. **Migration interrupted or run twice**, or `~/.config/novrin` already present. The result must be the same and nothing at the new location may be overwritten. Pinned in Task 4 (`idempotent_second_run`, `keeps_existing_target`).
5. **`bootc upgrade` on the Chuwi right after the rename.** It must still receive a build. Pinned in Task 7 (dual publish) and Task 8 (manual check).

---

### Task 1: Brand guard test

**Files:**
- Create: `tools/tests/test-brand-name.sh`, `tools/brand-allowlist.txt`

**Interfaces:**
- Produces: `bash tools/tests/test-brand-name.sh`, which exits 0 only when `git grep -il aevora` and `git ls-files | grep -i aevora` list nothing outside the allowlist. The allowlist has one glob per line, with `#` comments. It also fails if any frozen name from Global Constraints is missing.

- [ ] **Step 1:** Write the allowlist: the frozen plasma-updates filenames, the kconf_update `.upd` files (for their Ids), `desktop/shell/runtime/compat/**`, the migration files from Task 4, `tools/rebrand/**`, the tests that carry old names as fixtures (`test-brand-name.sh`, `test-apply-rename.sh`, `test-novrin-rename-config.sh`, `test-plasma-update-rename.js`, `test-compat-shims.sh`), `PROJECT_STATE.md`, `FIXES.md`, `docs/RELEASE-ONE-DECISIONS.md`, `docs/ROADMAP.md` (history), `.github/workflows/publish.yml` (old image name), this plan, and `tools/brand-allowlist.txt` itself.
- [ ] **Step 2:** Write the test. For each hit it prints `aevora left: <path>[:<line>]`, then `brand: N left`, and exits 1 if N > 0.
- [ ] **Step 3:** Run it. Expected: FAIL with roughly 490 files and roughly 2,000 paths (measured on main at fb23f4f).
- [ ] **Step 4:** Commit: `test(brand): guard against Aevora outside the allowlist`.

### Task 2: Rename map and tool

**Files:**
- Create: `tools/rebrand/rename-map.tsv`, `tools/rebrand/apply-rename.py`, `tools/tests/test-apply-rename.sh`

**Interfaces:**
- Produces: `python3 tools/rebrand/apply-rename.py [--dry-run] <repo-root>`. It reads the map and the allowlist, rewrites contents of tracked text files, then `git mv`s every tracked path whose components match. It skips binary files and allowlisted paths. It prints `renamed N paths, rewrote M files`.

- [ ] **Step 1:** Write `test-apply-rename.sh` on a temporary git repo. It must check that:
  - `org.aevora.dock` becomes `org.novrin.dock`;
  - `AevoraDawn` becomes `NovrinDawn`;
  - `AEVORA_DOCK_TO` becomes `NOVRIN_DOCK_TO`;
  - the path `runtime/bin/aevora-quick` becomes `runtime/bin/novrin-quick`;
  - a nested path `icons/aevora-mac/aevora.svg` becomes `icons/novrin-mac/novrin.svg`;
  - an allowlisted file and the frozen `plasma-updates/aevora-2026-12-dock.js` keep their names, while the frozen file's contents are rewritten;
  - a PNG is byte-identical afterwards;
  - `--dry-run` changes nothing.

  The test strips `GIT_*` from its environment and asserts the temp repo is inside its own temp directory.
- [ ] **Step 2:** Run it. Expected: FAIL, because the script doesn't exist yet.
- [ ] **Step 3:** Implement the tool. Rename paths deepest-first so parent moves don't break child paths. Treat a file as binary if it contains a NUL byte in its first 8 KiB.
- [ ] **Step 4:** Run it. Expected: PASS.
- [ ] **Step 5:** Commit: `feat(rebrand): rename map and apply tool`.

### Task 3: Apply the rename

**Files:** all of `desktop/`, `tools/`, `docs/`, `.github/` (mechanical).

**Interfaces:**
- Consumes: Task 2's tool and Task 1's guard.
- Produces: the renamed tree. Later tasks use these names: `org.novrin.dock`, `org.novrin.dockstrut`, `org.novrin.home`, `org.novrin.workspaces`, `org.novrin.controlcentre`, `org.novrin.snaplayouts`, `org.novrin.dawn.desktop`, `NovrinDawn`, `NovrinDusk`, `novrin-quick`, `/usr/share/novrin`, `~/.config/novrin`.

- [ ] **Step 1:** Run `python3 tools/rebrand/apply-rename.py --dry-run .` and save the output in the task report.
- [ ] **Step 2:** Run it for real.
- [ ] **Step 3:** Hand-fix the prose where a plain swap reads wrongly. Examples: "Aevora Aevora", and the Welcome and About text, which gets the company line from Global Constraints.
- [ ] **Step 4:** Run every check in `premerge.yml` locally. Expected: all pass, and the renamed tests (`test-novrin-*.sh`) run under their new names.
- [ ] **Step 5:** Run `bash tools/tests/test-brand-name.sh`. Expected: the only remaining hits are the files Tasks 4 to 7 create or edit.
- [ ] **Step 6:** Commit: `refactor(brand): rename Aevora to Novrin across the tree`.

### Task 4: Carry over installed systems

**Files:**
- Create: `desktop/shell/runtime/kconf_update/novrin-rename.upd`, `desktop/shell/runtime/kconf_update/novrin-rename.py`, `desktop/shell/runtime/plasma-updates/novrin-2027-01-rename.js`
- Test: `tools/tests/test-novrin-rename-config.sh`, `tools/tests/test-plasma-update-rename.js`
- Modify: `desktop/image/build_files/build.sh` (install both, next to the existing `put` lines next to the existing kconf_update `put` lines)

**Interfaces:**
- Consumes: the old→new pairs from `tools/rebrand/rename-map.tsv` (copied into each script as a literal table, because scripts on the image can't read the repo).
- Produces: kconf_update `Id=novrin-2027-01-rename`, and a Plasma update that runs once per user.

`novrin-rename.py` changes three things:
- **Settings values** that name an old ID:
  - `kdeglobals`: `[KDE] LookAndFeelPackage`, `[General] ColorScheme`, `[Icons] Theme`, `[KDE] widgetStyle`
  - `kcminputrc`: `[Mouse] cursorTheme`
  - `kwinrc`: `[org.kde.kdecoration2] theme`, plus `[Plugins] *Enabled` keys for `aevora`-named scripts
  - `plasmarc`: `[Theme] name`
  - `~/.config/Kvantum/kvantum.kvconfig`: `theme`
  - `mimeapps.list` and `~/.config/autostart/*.desktop` entries that point at `org.aevora.*.desktop`
- **Folders:** it moves `~/.config/aevora`, `~/.local/state/aevora` and `~/.local/share/aevora` to their `novrin` names. If the target already exists, it leaves both in place and logs `kept <old>: <new> exists`.
- **Systemd user units:** it re-enables any user units it finds enabled under `aevora-*` names under their `novrin-*` names.

`novrin-2027-01-rename.js` swaps every widget whose type starts with `org.aevora.` for its `org.novrin.` twin, at the same index and with the same config. It reuses the add-check-remove approach of `aevora-2026-12-dock.js`, so a missing twin leaves the old widget alone. It also rewrites `launchers` and favourites entries `applications:org.aevora.X.desktop` to `applications:org.novrin.X.desktop`.

- [ ] **Step 1:** Write `test-novrin-rename-config.sh` against a fixture home made with `mktemp -d`, with `HOME` and the `XDG_*` variables pointed into it. It covers these cases:
  - `values_rewritten`: each setting listed above
  - `dirs_moved`
  - `keeps_existing_target`: a pre-made `~/.config/novrin/x` survives, and `~/.config/aevora` stays
  - `idempotent_second_run`: a second run produces a byte-identical tree
  - `untouched_unrelated`: a `kdeglobals` without aevora values is byte-identical afterwards
- [ ] **Step 2:** Write `test-plasma-update-rename.js` using `makePanel` from `test-plasma-update-dock.js`. It covers:
  - `dock_swapped_keeps_config`: `org.aevora.dock` with magnify settings becomes `org.novrin.dock` with the same settings at the same index
  - `pins_rewritten`
  - `missing_twin_left_alone` (uses `failAdd`)
  - `idempotent_second_run`
- [ ] **Step 3:** Run both. Expected: FAIL.
- [ ] **Step 4:** Implement both scripts and wire them into `build.sh`.
- [ ] **Step 5:** Run both. Expected: PASS. Add both to `premerge.yml` next to the other `tools/tests` lines.
- [ ] **Step 6:** Commit: `feat(brand): carry Aevora settings, folders and widgets over to Novrin`.

### Task 5: One-release compatibility shims

**Files:**
- Create: `desktop/shell/runtime/compat/bin/aevora-*`, one per renamed command, generated by `tools/rebrand/make-shims.sh` from the map
- Create: `desktop/shell/runtime/compat/applications/org.aevora.*.desktop` (`NoDisplay=true`, with `Exec=` and `Icon=` matching the Novrin twin)
- Test: `tools/tests/test-compat-shims.sh`
- Modify: `build.sh` to install them to `/usr/bin` and `/usr/share/applications`

**Interfaces:**
- Produces: each `aevora-X` prints `aevora-X is now novrin-X` to stderr once per session (marker under `$XDG_RUNTIME_DIR/novrin-compat/`), then runs `exec novrin-X "$@"`.

- [ ] **Step 1:** Write the test. For every command in the map, the shim exists, is executable and execs the new name, which you can check with a stub `novrin-X` on `PATH` that echoes its arguments. For every `org.novrin.*.desktop` that replaced an `org.aevora.*.desktop`, an alias exists with `NoDisplay=true`.
- [ ] **Step 2:** Run it. Expected: FAIL.
- [ ] **Step 3:** Write `make-shims.sh`, run it, and wire the shims into `build.sh`.
- [ ] **Step 4:** Run it. Expected: PASS. Add it to `premerge.yml`.
- [ ] **Step 5:** Commit: `feat(brand): one-release shims for Aevora command and app names`.

### Task 6: New mark and artwork

**Files:**
- Replace: `desktop/shell/artwork/logos/novrin-mark.svg`, `novrin-launcher-symbolic.svg`, `novrin-logo-256.png`, `novrin-boot-white-256.png` (already renamed by Task 3)
- Modify: the wallpaper pack's `metadata.json` names; the artwork manifest that `validate-artwork.py` reads

**Decision needed from Dele before this task:** the current mark is an "A" with a light-blue crossbar. The proposal is an "N" in the same style: the same blue tile, a white stroke and the light-blue accent on the diagonal. A draft gets shown before it's committed.

- [ ] **Step 1:** Draw the N mark as SVG with the same tile, radius, colours and stroke width as the A, then export the PNGs at the existing sizes.
- [ ] **Step 2:** Show Dele previews (logo, boot screen and launcher) and get a yes.
- [ ] **Step 3:** Run `python3 desktop/image/build_files/validate-artwork.py desktop/shell/artwork`, `bash tools/tests/test-validate-artwork.sh` and `bash tools/tests/test-boot-logo.sh`. Expected: PASS.
- [ ] **Step 4:** Commit: `feat(brand): Novrin mark and artwork`.

### Task 7: Image identity and publishing

**Files:**
- Modify: `desktop/image/build_files/build.sh` (os-release at about lines 71 to 80, with the asserts at about lines 1614 to 1616), `.github/workflows/publish.yml`, `tools/build-installer.sh`, `tools/installer-config.sh`, `PROJECT_STATE.md` (a new top section only; history stays)

**Interfaces:**
- Produces: `NAME="Novrin"`, `PRETTY_NAME="Novrin"` and `DEFAULT_HOSTNAME="novrin"` in os-release; boot menu entries reading "Novrin"; the installer's product name "Novrin"; images pushed to both `ghcr.io/<owner>/novrin` and `ghcr.io/<owner>/aevora`, each also under its commit tag.

- [ ] **Step 1:** Confirm Task 3 already turned the os-release edits and their asserts into the Novrin values; hand-fix the installer product name if the swap left it reading wrongly.
- [ ] **Step 2:** Make `publish.yml` push each tag to both repositories (it is allowlisted, so Task 3 left it alone).
- [ ] **Step 3:** Run the smoke build. Expected: PASS. Run `bash tools/tests/test-brand-name.sh`. Expected: PASS with 0 left. Add it to `premerge.yml`.
- [ ] **Step 4:** Add a "Release twenty-four: Novrin" section to `PROJECT_STATE.md` covering the switch command, the shims ending next release, and the old image name ending once the Chuwi has switched.
- [ ] **Step 5:** Commit: `feat(brand): Novrin image identity, dual publishing`.

### Task 8: Rollout on the Chuwi (manual gate)

- [ ] **Step 1:** Merge `feat/novrin-rename` to `main` through a PR once `premerge.yml` is green, and wait for `publish.yml`.
- [ ] **Step 2:** On the Chuwi, run `sudo bootc switch ghcr.io/efunnuga-bamidele/novrin:latest` and restart.
- [ ] **Step 3:** Check on the machine:
  - the login and boot menu say Novrin;
  - the dock, its pins and the magnification are as before;
  - Home's favourites launch;
  - the look (Dawn or Dusk, icons, cursor, Kvantum) is unchanged;
  - ECHO opens with its chats;
  - `~/.config/novrin` exists and `~/.config/aevora` is gone;
  - `aevora-quick` prints its notice and works;
  - `plasmashellrc [Updates] performed` doesn't list an old script twice.
- [ ] **Step 4:** Run `sudo bootc upgrade` once more. Expected: it finds the next build from `novrin`.

## Outside this repo (separate follow-ups, not in this release)

- Rename the GitHub repo `efunnuga-bamidele/aevora_` to `novrin`. GitHub redirects the old URL. Update `bootc switch` and the docs.
- Rename the local folder `~/aevora_`. Claude Code's project memory is keyed by that path, so copy `~/.claude/projects/-var-home-ebamidele-aevora-/memory/` to the new key at the same time.
- Rename the Aevora Hub phone and laptop app and its connector, the tablet launcher `Aevora-TabS9FE`, and the documents in Google Drive.
- Business and legal: register novrinos.com and the `novrinos` GitHub handle, register the CAC trading name, and file a trademark in Classes 9 and 42 under BJTM Technologies.
