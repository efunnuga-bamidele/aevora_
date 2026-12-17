# Novrin Server

Novrin Server is the Novrin desktop plus a self-hosting stack: Caddy for HTTPS, Podman for the
apps, Tailscale for remote access, and a catalog of apps that are off until you turn them on.
`novrin-server` (in `/usr/bin`) turns them on and off. Commands that change something ask for
the administrator password.

```
novrin-server list              # every app: on/off, image updates, RAM, address
novrin-server enable <id>       # turn an app on (its dependencies first); stays on after a reboot
novrin-server disable <id>      # turn it off; its data in /var/lib/novrin-server/<id> stays
novrin-server status [<id>]     # on/off and whether its services are running
```

## The apps

`<host>` is this machine's name (`hostname`). Addresses in `https://` go through Caddy, which
serves the LAN name and, with `novrin-server remote on`, the Tailscale name. "(direct)" means the
app answers on that port itself, and "this machine only" means it is not reachable from other
devices. The RAM figures are rough: what the app uses when idle on a small home server. This is a
16 GB laptop, so turn on what you use.

| Id | App | What it is | Default | Address | RAM | Turn it on |
|----|-----|------------|---------|---------|-----|------------|
| `cockpit` | Cockpit (web admin) | Manage the machine in a browser: services, logs, storage, updates | on | `https://<host>.local:9090/` (direct) | ~0 idle, ~60 MB open | on by default |
| `caddy` | Caddy (HTTPS proxy) | Puts every web app behind HTTPS on the LAN and Tailscale | on | - | ~40 MB | on by default |
| `podman` | Podman + Docker API | Runs the apps as containers; Docker-compatible API socket | on | - | ~0 idle | on by default |
| `tailscale` | Tailscale | Private remote access from your own devices | on | - | ~40 MB | on by default |
| `homepage` | Homepage (dashboard) | One page with every app, its address and whether it is on | on | `https://<host>.local/` | ~120 MB | on by default |
| `ntfy` | ntfy (push alerts) | Push alerts to your phone, including the server's own warnings | on | `https://<host>.local:8420/` | ~20 MB | on by default |
| `postgres` | PostgreSQL | Shared SQL database for the apps (and for you) | off | `127.0.0.1:5432` (this machine only) | ~60 MB | `novrin-server enable postgres` |
| `mariadb` | MariaDB | MySQL-compatible database | off | `127.0.0.1:3306` (this machine only) | ~150 MB | `novrin-server enable mariadb` |
| `valkey` | Valkey (Redis) | In-memory key-value store and job queue (Redis-compatible) | off | `127.0.0.1:6379` (this machine only) | ~15 MB | `novrin-server enable valkey` |
| `redisinsight` | RedisInsight (Valkey UI) | Browse and edit the Valkey keys in a browser | off | `https://<host>.local:8422/` | ~150 MB | `novrin-server enable redisinsight` |
| `mongodb` | MongoDB | Document database | off | `127.0.0.1:27017` (this machine only) | ~300 MB | `novrin-server enable mongodb` |
| `mongoexpress` | Mongo Express (MongoDB UI) | Browse and edit the MongoDB databases in a browser | off | `https://<host>.local:8421/` | ~60 MB | `novrin-server enable mongoexpress` |
| `adminer` | Adminer (database UI) | Browse and edit the databases in a browser | off | `https://<host>.local:8401/` | ~20 MB | `novrin-server enable adminer` |
| `nextcloud` | Nextcloud (files, calendar, contacts) | Your own cloud: files, calendar and contacts | off | `https://<host>.local:8402/` | ~250 MB + PostgreSQL | `novrin-server enable nextcloud` |
| `syncthing` | Syncthing | Keeps folders in sync between your devices | off | `https://<host>.local:8403/` | ~80 MB | `novrin-server enable syncthing` |
| `samba` | Samba shares | Windows/macOS file share of /var/lib/novrin-server/share | off | `smb://<host>.local/novrin` (direct) | ~30 MB | `novrin-server enable samba`, then `sudo smbpasswd -a <you>` |
| `immich` | Immich (photos) | Photo and video backup from your phone | off | `https://<host>.local:8404/` | ~1.5–3 GB (machine learning) | `novrin-server enable immich` |
| `jellyfin` | Jellyfin (media) | Stream your films, shows and music | off | `https://<host>.local:8405/` | ~250 MB, ~1 GB+ transcoding | `novrin-server enable jellyfin` |
| `homeassistant` | Home Assistant | Home automation hub | off | `http://<host>.local:8123/` (direct) | ~400 MB | `novrin-server enable homeassistant` |
| `mosquitto` | Mosquitto (MQTT) | MQTT message broker for smart-home devices | off | `mqtt://<host>.local:1883` (direct) | ~10 MB | `novrin-server enable mosquitto` |
| `mqttweb` | MQTTX Web (MQTT client) | MQTT client in the browser; connect to `wss://<host>.local:8424/mqtt` with a Mosquitto login ([docs/home-and-tools.md](docs/home-and-tools.md)) | off | `https://<host>.local:8424/` (web password) | ~60 MB | `novrin-server enable mqttweb` (turns on mosquitto) |
| `zigbee2mqtt` | Zigbee2MQTT | Zigbee devices over a USB stick, without vendor hubs | off | `https://<host>.local:8407/` | ~150 MB | `novrin-server enable zigbee2mqtt` |
| `nodered` | Node-RED | Wire up automations with a visual editor | off | `https://<host>.local:8406/` | ~120 MB | `novrin-server enable nodered` |
| `esphome` | ESPHome | Firmware for ESP32/ESP8266 sensors | off | `http://<host>.local:6052/` (direct) | ~150 MB, ~1 GB compiling | `novrin-server enable esphome` |
| `vaultwarden` | Vaultwarden (passwords) | Bitwarden-compatible password manager | off | `https://<host>.local:8408/` | ~30 MB | `novrin-server enable vaultwarden` |
| `paperless` | Paperless-ngx (documents) | Scan, OCR and search your paper documents | off | `https://<host>.local:8409/` | ~600 MB | `novrin-server enable paperless` |
| `forgejo` | Forgejo (Git) | Self-hosted Git forge | off | `https://<host>.local:8410/` | ~150 MB | `novrin-server enable forgejo` |
| `forgejorunner` | Forgejo Runner (CI jobs) | Runs Forgejo Actions jobs in rootless containers | off | - | ~100 MB idle | `novrin-server enable forgejorunner` |
| `uptimekuma` | Uptime Kuma | Watches sites and services and alerts when they go down | off | `https://<host>.local:8411/` | ~150 MB | `novrin-server enable uptimekuma` |
| `netdata` | Netdata | Live charts of CPU, memory, disks and network | off | `https://<host>.local:8412/` | ~200 MB | `novrin-server enable netdata` |
| `dozzle` | Dozzle (container logs) | Live logs of the running containers | off | `https://<host>.local:8413/` | ~30 MB | `novrin-server enable dozzle` |
| `portainer` | Portainer CE | Manage containers in a browser | off | `https://<host>.local:8414/` | ~60 MB | `novrin-server enable portainer` |
| `adguard` | AdGuard Home | Network-wide ad and tracker blocking DNS | off | `https://<host>.local:8415/` | ~60 MB | `novrin-server enable adguard` |
| `headscale` | Headscale (your own Tailscale server) | Your own coordination server for the stock Tailscale apps; needs a public name ([docs/remote-access.md](docs/remote-access.md)) | off | `https://<public name>/` | ~50 MB | `novrin-server public-name <name>` (or `duckdns <sub>`), then `novrin-server enable headscale` |
| `headplane` | Headplane (Headscale web UI) | Manage Headscale's users, devices and routes in a browser | off | `https://<host>.local:8417/` | ~80 MB | `novrin-server enable headplane`; log in with a key from `novrin-server headscale apikey` |
| `vpn` | VPN server (WireGuard) | Your own VPN: reach your apps and browse through home from anywhere | off | UDP 51820 ([docs/private-network.md](docs/private-network.md)) | ~5 MB (kernel) | `novrin-server enable vpn` |
| `supabase` | Supabase | Postgres back end with auth, storage, realtime and Studio ([docs/supabase.md](docs/supabase.md)) | off | `https://<host>.local:8430/` | ~2–4 GB | `novrin-server enable supabase` |
| `garage` | Garage (S3 storage) | S3-compatible object storage; set up with `novrin-server garage init` ([docs/backends.md](docs/backends.md)) | off | `https://<host>.local:8418/` (S3 API) | ~50 MB | `novrin-server enable garage` |
| `garagewebui` | Garage Web UI | Manage Garage's buckets, keys and objects in a browser ([docs/backends.md](docs/backends.md)) | off | `https://<host>.local:8423/` (web password) | ~30 MB | `novrin-server enable garagewebui` (turns on garage) |
| `pocketbase` | PocketBase | Backend in one file: database, auth, file storage, realtime ([docs/backends.md](docs/backends.md)) | off | `https://<host>.local:8419/_/` | ~30–100 MB | `novrin-server enable pocketbase` |
| `rustdesk` | RustDesk Server | Your own ID and relay server for RustDesk; key: `novrin-server rustdesk key` ([docs/backends.md](docs/backends.md)) | off | `<host>.local` in the client (ports 21115–21117, direct) | ~30 MB | `novrin-server enable rustdesk` |
| `fail2ban` | fail2ban (ban repeated bad logins) | Bans an address for an hour after 5 failed logins in 10 minutes: SSH, the web login (Caddy), Vaultwarden. The LAN is not exempt | off | - | ~40 MB | `novrin-server enable fail2ban` (on by itself with `novrin-server public-name`) |
| `backups` | Nightly backups (restic) | Nightly encrypted restic backups to a USB drive or over the tailnet ([docs/backups.md](docs/backups.md)) | off | - | ~0 idle, ~300 MB while backing up | `novrin-server backup setup usb` (or `rest <url>`, `sftp <user@host:/path>`) |

An app that `novrin-server list` shows as `soon` is in the catalog but not yet in this version;
`novrin-server enable` says "not available yet" for it and changes nothing.

## First login

Apps that need a password get one generated on this machine the first time they start. It is
never in the image or the repository, and it is not changed later. Show it with:

```
sudo novrin-server secret <id>        # e.g. postgres, mariadb, mongodb, valkey
sudo novrin-server secret caddy       # user admin: the web login Caddy puts in front of apps without their own
```

The files are `/var/lib/novrin-server/secrets/<id>.env`, readable only by root.

ntfy denies everyone by default. Add your own admin user (ntfy asks for the password):
`novrin-server ntfy-user <name>`.

## Novrin Server Control

Novrin Server Control is the "Novrin Server" page in Cockpit: every app and setting of this
server in one place, with a switch for each app.

- **On the server itself**, open Novrin Server Control from the menu, the dock or Home. It opens in
  its own window, already signed in as you, with no login page, and with the same menu as in the
  browser: Cockpit's own Overview, Logs, Storage, Terminal and the rest beside it. It asks for your password as it
  opens (administrative access, for turning apps on or off and changing settings); skip it to just
  look around, and press **Turn on administrative access** at the top later. Links (an app's Open
  button) open in your usual browser, and a new VPN device's file is saved in
  `~/.local/share/novrin-server/wireguard/`.
- **From a phone or another computer**, open `https://<host>.local:9090/novrin-server` (or its tile in
  Homepage), over the LAN, Tailscale or the VPN. It signs in with your own login, the user name and
  password you use on the desktop; turn on administrative access at the top of Cockpit.
- It asks before anything destructive, and names what it is about to change.

## Trust this server (HTTPS certificates)

On the LAN, Caddy signs the certificates with its own local root certificate, so a browser warns
until the device trusts it. That covers Cockpit and Novrin Server Control on port 9090 too: their
certificate is signed by the same root (for the `.local` name, the Tailscale name and the VPN's
10.66.0.1) and renewed by itself (`novrin-cockpit-cert`).

- **This server** trusts it by itself. Once Caddy has made its root (on its first start), it is
  added to the system's trusted certificates, and again whenever it changes (`novrin-ca-trust`).
  Chromium-based browsers read only each person's own certificate database, so the root is also added
  there at every login and when it changes (`novrin-ca-trust-user`). Restart the browser once
  afterwards.
- **Phones and other PCs**: open `https://<host>.local/novrin-ca.crt` on the device (it warns once,
  since it does not trust the server yet). `novrin-server ca` prints that address, the certificate's
  SHA-256 fingerprint, and how to install it on Linux, Windows, macOS, Android and iPhone. Check
  that the fingerprint the device shows matches before you trust it. The file is public: copying
  it is safe.

Trusting a root lets whoever holds its private key make certificates your device accepts for any
site. The key never leaves this server: it stays in Caddy's own folder, readable by root only.

## Remote access through Tailscale

Caddy can answer on this machine's Tailscale name (`https://<host>.<tailnet>.ts.net/`, with
`:<port>` for each app) with real certificates. In this order:

1. `sudo tailscale up`, and log in.
2. Turn on HTTPS certificates in the Tailscale admin console (DNS, then HTTPS Certificates).
3. `sudo novrin-server remote on` (or press Turn on in Novrin Server Control's Public name & DuckDNS section (Remote access)). It now checks the certificate: it waits up to a minute for
   `https://<host>.<tailnet>.ts.net/` to answer with a trusted certificate, and if none arrives it
   says so and where to look (`journalctl -u caddy`, `ausearch -m avc -ts recent`).

Only your own Tailscale devices can reach those names. `novrin-server remote off` stops it. A small
SELinux module (`novrin-tailscale`) lets Caddy reach tailscaled's socket for the certificates. If you
have changed SELinux settings yourself (`setsebool -P`, `semanage`) and `remote on` still fails, load it
again after the update: `sudo semodule -i /usr/share/novrin-server/selinux/novrin-tailscale.cil`.

A second module (`novrin-ports`) labels the apps' ports, 8400-8439, as web ports, so Caddy may serve
them. If an app's site ever stops Caddy from loading its settings, `novrin-server enable` takes that site
out again at once and says so, and the other sites keep working. To load the module again by hand:
`sudo semodule -i /usr/share/novrin-server/selinux/novrin-ports.cil`.

## Funnel: public, and off by default

`novrin-server funnel on <id>` publishes ONE app on the public internet through Tailscale Funnel.
Anyone who finds the address can reach it, without Tailscale and without the admin login Caddy adds
to some apps. It is off until you turn it on, it asks you to type `yes` first, and it is only for
apps with a strong login of their own. `novrin-server funnel off` takes it down again;
`novrin-server funnel status` shows what is published.

## Updates: automatic, or pinned

Every app image ships pinned to an exact digest. When you turn an app on, it follows its image tag
instead (for example `postgres:17-alpine`), and `podman auto-update` updates it, rolling back an
update that fails to start. To stay on the image Novrin Server shipped:

```
novrin-server pin <id>      # no automatic updates for this app
novrin-server unpin <id>    # follow the tag again
```

`novrin-server list` shows `auto`, `pinned` (by you) or `shipped` (on the shipped digest; the apps
that are on by default stay there until you run `novrin-server enable <id>` for them).

## Alerts on your phone (ntfy)

When an app's service fails, Novrin Server posts "<service> failed" to the ntfy topic
`novrin-alerts`. Subscribe to it in the ntfy app (server `https://<host>.local:8420`, with the user
from `novrin-server ntfy-user`). With ntfy off, alerts are skipped silently. Send one yourself with
`novrin-server notify <title> <message> [priority]`.

## For builders: adding an app

Everything for an app is named after its id in `apps.tsv`. `tools/tests/test-novrin-server.sh`
reads the catalog and checks every rule below for each app whose quadlet is in the tree.

1. **`apps.tsv`**: one row, ten tab-separated columns: `id name category default ram port internal
   units deps description` (`-` for none). `port` is the HTTPS port Caddy serves (84xx), `443` for
   Homepage, or `direct:<port>` when the app answers itself (host networking). `internal` is the
   port the container publishes on `127.0.0.1` (13xxx, or `127.0.0.1:<port>` for databases).
   Ids, ports and internal ports are unique. `units` are `novrin-<id>.service` (comma-separated
   for apps with several containers); `deps` are app ids turned on first.
2. **`quadlets/novrin-<id>.container`**, one per unit. Required lines:
   ```
   [Unit]
   OnFailure=novrin-server-alert@%n.service
   [Container]
   ContainerName=novrin-<id>
   Image=<registry>/<repo>:<tag>@sha256:<64 hex>
   Network=novrin.network
   PublishPort=127.0.0.1:<internal>:<container port>
   [Service]
   ExecStartPre=/usr/bin/novrin-server prepare <id>
   ```
   - The image is always pinned by digest; `novrin-server enable` writes a drop-in that follows the
     tag (`40-novrin-autoupdate.conf`) unless the owner pinned the app.
   - No `[Install]` section unless the app is on by default: `enable` adds it through
     `/etc/containers/systemd/novrin-<id>.container.d/50-novrin-enable.conf`.
   - Published ports are only on `127.0.0.1`: Podman's published ports are DNAT'd past
     firewalld's zone rules, so LAN and Tailscale access goes through Caddy, a host process.
   - No memory ceilings (no `MemoryHigh`, `MemoryMax` or `MemorySwapMax`): systemd-oomd on this
     machine kills a cgroup that is being throttled. Cap the app's own caches instead (see
     MongoDB's `--wiredTigerCacheSizeGB`).
   - No passwords in the unit: use `EnvironmentFile=/var/lib/novrin-server/secrets/<id>.env` or
     a config file that the hook renders.
   - Data goes in `/var/lib/novrin-server/<id>/...` with `:Z`.
3. **`caddy/apps/<id>.caddyfile`** for an app with a port:
   ```
   {$NOVRIN_SERVER_NAME}:<port>, {$NOVRIN_SERVER_TS_NAME:localhost}:<port> {
   	reverse_proxy 127.0.0.1:<internal>
   }
   ```
   Apps without a login of their own add `basic_auth { admin {$NOVRIN_WEB_HASH} }`.
4. **`prepare.d/<id>.sh`** (optional): sourced by `novrin-server prepare <id>` as root before each
   start. It runs inside novrin-server, so these are available:
   - `APP_ID` (the id), `APP_DIR` (`/var/lib/novrin-server/<id>`, already created) and
     `CONFIG_DIR` (`/usr/share/novrin-server/config/<id>`).
   - `secret_put ID KEY` generates a 32-character password into `secrets/ID.env` once (0600, never
     overwritten); `secret_get ID KEY` reads it.
   - `env_put ID KEY VALUE` / `env_get ID KEY`: non-secret per-machine values in
     `/var/lib/novrin-server/ID.env`.
   - `server_name`: the LAN name (`<host>.local`).
   - `render_template SRC DST [MODE]`: copies `SRC` (usually under `CONFIG_DIR`) to `DST`,
     replacing `@KEY@` with the app's env and secret values and `@SERVER_NAME@` with the LAN name.
   - `pg_ensure_db DB USER PASSWORD`: a role and database in the shared PostgreSQL if absent. An
     app using it lists `postgres` in `deps` and has `Requires=novrin-postgres.service` and
     `After=novrin-postgres.service` in `[Unit]`, so PostgreSQL is up before its prepare runs.
   Hooks must be safe to run on every start: generate once, render every time.
5. **`config/<id>/`**: templates for `render_template`, with `@KEY@` placeholders, never values.
6. **This README**: one row in the table above, with the RAM text exactly as in `apps.tsv`.

**Host networking** (`Network=host`, `port` = `direct:<port>`) is only for apps that must see the
LAN themselves: Home Assistant and ESPHome discover devices by mDNS and multicast, and Mosquitto
serves MQTT, which Caddy does not proxy. Shield's `novrin-home` zone already opens 1025-65535 on
the home LAN (and `novrin-public` drops everything), so a host port above 1024 needs no firewall
change; a port below 1025 is added to the `novrin-server-lan` policy by the app's `hooks.d` file.
They bring their own login.

Run `bash tools/tests/test-novrin-server.sh` and `shellcheck` on the script and hooks before
committing.
