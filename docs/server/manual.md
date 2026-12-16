---
title: Novrin Server Manual
subtitle: Every app, how to turn it on and off, and how to get back to Normal
lang: en-GB
---

<!-- The manual's order. tools/build-server-manual.sh replaces each "include" line with that file
     (shift=1 moves its headings one level down) and builds docs/server/Novrin-Server-Manual.pdf.
     The per-app docs stay where they ship in the image; this file only orders them. -->

# Overview

Novrin Server is the self-hosting edition of Novrin, a Fedora 45 bootc desktop. It is the same
desktop as Normal, plus a stack for running your own services at home: Caddy for HTTPS, Podman for
the apps, Tailscale for remote access, and a catalog of apps that you turn on one at a time with the
`novrin-server` command.

## Editions

Novrin comes as two images built from the same source: **Normal**, the everyday desktop, and
**Server**, the same desktop plus the self-hosting stack. `cat /usr/share/novrin/edition` says
which one a computer runs (`personal` for Normal, `server` for Server). Switching is one command and
a restart in either direction; the chapter "Going back to Normal" has the commands.

## The lean core

Six parts are on from the first boot, because every other app relies on them: Cockpit (web admin),
Caddy (HTTPS), Podman (containers and the Docker API), Tailscale, Homepage (the dashboard) and ntfy
(push alerts). Together they use about 220 MB of RAM while idle. Everything else is off.

## How off by default works

Every app ships in the image already, with its container image pinned to an exact digest, but
nothing starts it. Its quadlet in `/usr/share/containers/systemd` has no `[Install]` section.

- `novrin-server enable <id>` writes a small drop-in with `[Install]` to
  `/etc/containers/systemd/<unit>.container.d/50-novrin-enable.conf`, turns on the apps it needs
  first, and starts it. It stays on after a restart.
- `novrin-server disable <id>` removes the drop-in and stops the app. Its data in
  `/var/lib/novrin-server/<id>` stays; nothing in `novrin-server` deletes data.
- Passwords an app needs are generated on this machine the first time it starts and shown by
  `sudo novrin-server secret <id>`. None is in the image, the repository or this manual.

## Memory

- **No memory ceilings.** No app is given a memory limit, so plan with the figures below rather
  than counting on a limit to hold an app back.
- **RAM figures are rough.** They are what each app uses idle on a small home server; the App
  reference lists them all. Most apps use 10 to 250 MB. The large ones are Immich (1.5 to 3 GB,
  machine learning), Supabase (2 to 4 GB), Paperless-ngx (about 600 MB), Home Assistant (about
  400 MB) and Jellyfin while it transcodes (1 GB or more).
- **Turn on what you use.** On a 16 GB machine the core plus a dozen small apps fits easily; add the
  large ones one at a time and watch `free -h` or Cockpit.

## How to read this manual

The chapter "Novrin Server" is the first-day guide. The App reference has one section per app with
its default state, address, port, RAM, units, data folder and on and off commands, and links to the
chapter that covers its first run, backup and security. The Command reference lists every
`novrin-server` command.

<!-- include: desktop/shell/runtime/server/README.md -->

<!-- include: docs/server/apps-reference.md -->

<!-- include: desktop/shell/runtime/server/docs/core.md -->

<!-- include: desktop/shell/runtime/server/docs/files-media.md -->

<!-- include: desktop/shell/runtime/server/docs/home-and-tools.md -->

<!-- include: desktop/shell/runtime/server/docs/forgejo.md -->

<!-- include: desktop/shell/runtime/server/docs/backends.md -->

<!-- include: desktop/shell/runtime/server/docs/supabase.md -->

<!-- include: desktop/shell/runtime/server/docs/backups.md -->

<!-- include: desktop/shell/runtime/server/docs/updates.md -->

<!-- include: desktop/shell/runtime/server/docs/remote-access.md -->

<!-- include: desktop/shell/runtime/server/docs/private-network.md -->

<!-- include: docs/server/commands.md -->

# Going back to Normal

Server and Normal are two images of the same system, so going back is a rebase and a restart. Your
files stay, and the apps' data in `/var/lib/novrin-server` stays on disk for when you come back.

<!-- include: docs/EDITIONS.md shift=1 -->
