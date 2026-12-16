# Novrin editions

Novrin comes as two images, built from the same files every time `main` changes.

| Edition | Image | What it is |
|---|---|---|
| Normal | `ghcr.io/efunnuga-bamidele/novrin:latest` | The everyday desktop. |
| Server | `ghcr.io/efunnuga-bamidele/novrin-server:latest` | The same desktop plus the self-hosting stack: Cockpit (web admin), Caddy, Podman with the Docker command, a Homepage dashboard, backups (borgmatic, restic) and the `novrin-server` helper. The apps it offers are listed in [desktop/shell/runtime/server/README.md](../desktop/shell/runtime/server/README.md). |

`cat /usr/share/novrin/edition` says which one a computer runs (`personal` for Normal, `server` for Server).

## The saved Normal snapshot

Normal as it was at Release 35 is kept under its own name, so it can always be installed again
exactly, whatever `latest` becomes:

- image tag `ghcr.io/efunnuga-bamidele/novrin:normal-2026-12-15`
- digest `sha256:2e2376ef79c8fbcd8573cb48efbf48213f746b6d7f0d6f6d69898898861bccfd`
- git tag `normal-2026-12-15` (the source it was built from)

## Switching

Run one of these, then restart the computer. Nothing changes until the restart.

- To Server:
  `sudo rpm-ostree rebase ostree-unverified-registry:ghcr.io/efunnuga-bamidele/novrin-server:latest`
- Back to Normal:
  `sudo rpm-ostree rebase ostree-unverified-registry:ghcr.io/efunnuga-bamidele/novrin:latest`
- To the exact saved snapshot:
  `sudo rpm-ostree rebase ostree-unverified-registry:ghcr.io/efunnuga-bamidele/novrin:normal-2026-12-15`

Changed your mind after restarting? `sudo rpm-ostree rollback`, then restart, returns to the
system you were on before (the previous deployment).

Your files and settings stay as they are when you switch. The server apps' data lives in
`/var/lib/novrin-server` and stays on disk too: on Normal it is simply not used, and it is there
again when you switch back to Server.

## Saving a snapshot

A snapshot is a lasting tag on an image that is already published. In GitHub, open
Actions, then "Tag an image", then "Run workflow", and give:

- image: `novrin` or `novrin-server`
- digest: the `sha256:…` of the build to keep (shown in the package's page on GitHub, or by
  `rpm-ostree status` on a computer running it)
- tag: the new name, for example `normal-2026-12-15` (never `latest`)

The workflow copies that exact image to the new tag and fails unless the tag then points at the
same digest. Tag the source as well (`git tag normal-2026-12-15 <commit>`), so the files behind
the snapshot can be found again.
