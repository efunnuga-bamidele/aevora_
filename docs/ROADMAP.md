# Nova OS — Development Roadmap

> Recovered copy of the original roadmap (written under the working name Nova OS). Kept for reference; `PROJECT_STATE.md` and `FIXES.md` hold the current plan.

> Working name: **Nova OS**. Rename it whenever you like.
> Base: **Aurora (Universal Blue, Fedora KDE, bootc)**. Code editor: **Nova Code** (VSCodium first, then Eclipse Theia).

## Who does what

| Owner | Role | Label to use on GitHub issues |
|---|---|---|
| **ChatGPT** | Graphic design, look and feel: logos, icons, colours, wallpapers, layouts, mockups | `design` · `owner:chatgpt` |
| **Claude** | Code and features: build system, apps, AI integration, security, performance | `dev` · `owner:claude` |
| **Dele** | Decisions, hardware testing, GitHub admin, passing work between ChatGPT and Claude | `decision` / `testing` · `owner:dele` |

### How to tick things off
- Change `- [ ]` to `- [x]` and add who finished it and the date, for example:
  `- [x] Logo and app icon set — done by ChatGPT (2026-12-04)`
- **Handover rule:** ChatGPT saves finished designs in `/design` (SVG or PNG files plus a `tokens.json` with colours, fonts and spacing). Claude builds from those files only, so the look stays consistent.
- Every change goes through a pull request. Dele approves before anything is merged.

---

## Phase 0 — Project setup
- [ ] Create the GitHub repository `nova-os` and enable Issues and Projects — **Dele**
- [ ] Choose the licence (GPL-3.0 or Apache-2.0) — **Dele**
- [ ] Write `README.md`, `AGENTS.md` (shared instructions for both AIs) and `CONTRIBUTING.md` — **Claude**
- [ ] Create the labels (`design`, `dev`, `decision`, `testing`, `owner:*`) and a project board — **Claude**
- [ ] Confirm the final OS name — **Dele**

## Phase 1 — Brand and design system
- [ ] Logo, wordmark and app icon style — **ChatGPT**
- [ ] Colour palette (dark and light), fonts and spacing, exported as `design/tokens.json` — **ChatGPT**
- [ ] Wallpapers (desktop, lock screen) and boot splash — **ChatGPT**
- [ ] Refine the mockups: Windows-style, macOS-style and Linux-style layouts — **ChatGPT**
- [ ] Icons for the Nova apps: Assistant, AI Hub, Shield, VPN, Store, Nova Code — **ChatGPT**
- [ ] Review the designs and approve them — **Dele**

## Phase 2 — Base OS image
- [ ] Start from `ublue-os/image-template`, based on Aurora — **Claude**
- [ ] `Containerfile` with Nova packages, plus removal of unneeded extras to save battery — **Claude**
- [ ] GitHub Actions: daily automatic build and image signing (cosign) — **Claude**
- [ ] Generate an installable ISO — **Claude**
- [ ] Test in a virtual machine — **Claude**
- [ ] Test on real hardware: Wi-Fi, sound, GPU, printer, sleep — **Dele**

## Phase 3 — Desktop look and feel
- [ ] Build the KDE theme from `design/tokens.json` (colours, window style, icons) — **Claude**
- [ ] Three layout presets: Windows, macOS and Linux style — **Claude** (design: **ChatGPT**)
- [ ] Layout Switcher in Settings — **Claude**
- [ ] First-boot welcome wizard: language, layout, AI model, privacy choices — **Claude** (design: **ChatGPT**)
- [ ] Final visual polish pass — **ChatGPT** reviews, **Claude** fixes

## Phase 4 — AI layer (AI-first)
- [ ] Ollama preinstalled as a system service — **Claude**
- [ ] Download a suitable model on first boot, chosen by RAM and GPU — **Claude**
- [ ] **Nova Assistant** side panel: chat, voice, PC actions (battery, Wi-Fi, file search) — **Claude** (design: **ChatGPT**)
- [ ] **AI Hub** app — **Claude** (design: **ChatGPT**)
- [ ] Default AI apps with auto-update: Ollama, Jan, LM Studio (downloaded on first boot), Speech Note, Upscayl — **Claude**
- [ ] One-click extras: Open WebUI, AnythingLLM, ComfyUI, Krita AI Diffusion, Claude / ChatGPT / Gemini web apps — **Claude**
- [ ] Privacy page: what runs locally and what uses the cloud — **Claude**

## Phase 5 — Apps and compatibility
- [ ] Windows app support via Bottles / Wine, plus Steam with Proton — **Claude**
- [ ] Curate the app store (Bazaar / Flathub) with a "Nova picks" section — **Claude**
- [ ] Nova extension / installer format (`.nova` packages on top of Flatpak) — **Claude**
- [ ] Test the 20 most-used Windows apps and record the results — **Dele**

## Phase 6 — Security and privacy
- [ ] Firewall enabled by default (firewalld), with a simple interface — **Claude**
- [ ] **Nova Shield**: antivirus built on ClamAV, with scheduled and on-download scans — **Claude** (design: **ChatGPT**)
- [ ] **Nova VPN**: WireGuard app that imports any provider's config — **Claude** (design: **ChatGPT**)
- [ ] Automatic security updates, plus one-click rollback from the boot menu — **Claude**

## Phase 7 — Performance and battery
- [ ] Power profiles: battery, balanced and performance, switching automatically — **Claude**
- [ ] zram, faster boot and trimmed background services — **Claude**
- [ ] Battery test: hours of browsing and video, before and after — **Dele**

## Phase 8 — Nova Browser
- [ ] Choose the base: Brave or ungoogled-chromium — **Dele** (Claude advises)
- [ ] Branding, default settings and start page — **Claude** (design: **ChatGPT**)
- [ ] Chrome Web Store extensions working by default — **Claude**
- [ ] Automated builds that follow upstream security updates — **Claude**

## Phase 9 — Nova Code (editor)
- [ ] Stage 1: VSCodium with a Nova theme, an extension pack and AI connected to Ollama — **Claude** (theme: **ChatGPT**)
- [ ] Stage 2: Nova Code built on Eclipse Theia, with Open VSX extensions — **Claude** (design: **ChatGPT**)
- [ ] Model picker: local, Claude or ChatGPT (with your own key) — **Claude**

## Phase 10 — Release
- [ ] Website and download page — **Claude** (design: **ChatGPT**)
- [ ] User guide and screenshots — **Claude** (screenshots and graphics: **ChatGPT**)
- [ ] Beta test with friends — **Dele**
- [ ] Version 1.0 release — **Dele**

## Phase 11 — Nova Mobile (research, optional)
- [x] Confirm the exact phone model and codename — POCO X7 EEA (24095PCADG), Dimensity 7300-Ultra, codename **malachite** — done by Dele (2026-11-30)
- [ ] Check bootloader unlock eligibility through the Xiaomi Community app (account active for 30+ days) — **Dele**
- [ ] Choose the base: unofficial LineageOS 24 / crDroid / Evolution X device trees for malachite (Android 17) — **Claude** (advice) and **Dele** (decision)
- [ ] Set up a Linux build machine for Android (plenty of RAM and disk space needed) — **Dele** and **Claude**
- [ ] Nova launcher, icons and wallpapers so the phone matches the desktop — **ChatGPT** (design) and **Claude** (launcher app)
- [ ] Phone ↔ PC link: KDE Connect plus Nova Assistant — **Claude**
