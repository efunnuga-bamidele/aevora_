# Novrin Server: the core

Six parts are on from the first boot: they are what every other app needs, and together they use
about 220 MB when idle. `<server>` below is the LAN name (`<host>.local`; `novrin-server list` shows
each address). With `novrin-server remote on`, the proxied ports also answer on the Tailscale name.
Everything under `/var/lib/novrin-server` is in the nightly backups once they are set up (see
"Nightly backups"). RAM figures are rough, for a 16 GB laptop; no app has a memory ceiling.

## Cockpit (`cockpit`): manage the machine in a browser

- Address: `https://<server>:9090/`, `https://<Tailscale name>:9090/` or, over the VPN, `https://10.66.0.1:9090/`.
  Cockpit answers on this port itself, with a certificate signed by Caddy's root (`novrin-server cockpit-cert`,
  renewed by `novrin-cockpit-cert.timer`), so a device that trusts the server sees no warning.
- Novrin Server Control: Cockpit's "Novrin Server" page, `https://<server>:9090/novrin-server`, has every
  app and setting with switches; open it from its Homepage tile, or on the server from the menu, the dock or
  Home, where it opens in its own window with no login page (cockpit-desktop) and the same menu as in the
  browser (Cockpit's Overview, Logs, Storage, Terminal...). It asks for your password
  as it opens (administrative access); skipped, "Turn on administrative access" asks again.
- What it does: services, logs, storage, networking and OS updates, in a browser.
- First login: your own Linux user name and password, the ones you log in to the desktop with.
- RAM: about 0 while idle (`cockpit.socket` starts it on the first visit), about 60 MB while open.
- Data: none of its own; it shows and changes the machine's settings.
- Security: anyone who can reach port 9090 sees the login page. An administrator account can change
  everything, so keep Cockpit off the public internet.

## Caddy (`caddy`): HTTPS for every web app

- What it does: puts every web app behind HTTPS on the LAN and, with `novrin-server remote on`, on
  the Tailscale name. The apps themselves listen on `127.0.0.1` only.
- Certificates: on the LAN, Caddy signs them with its own local root certificate. This server
  trusts it by itself (system store, and each person's Chromium-browser database at login; restart the
  browser once). Other devices download it from `https://<host>.local/novrin-ca.crt`;
  `novrin-server ca` prints that address, its SHA-256 fingerprint to check on the device, and how
  to trust it on each kind of device.
- Web login: apps without a login of their own get one from Caddy, user `admin`; the password is
  shown by `sudo novrin-server secret caddy`.
- RAM: about 40 MB.
- Settings: `/usr/share/novrin-server/caddy/Caddyfile`, plus the sites `novrin-server` adds in
  `/etc/novrin-server/caddy/`. The certificates are in Caddy's own storage; `novrin-server ca`
  prints where the root certificate is.

## Podman (`podman`): the apps run as containers

- What it does: runs every app as a Podman container, started by systemd from a quadlet in
  `/usr/share/containers/systemd`. `podman.socket` also offers a Docker-compatible API, so the
  `docker` command and Docker Compose work.
- RAM: about 0 while idle; each app's containers count towards that app's RAM.
- Data: the images and volumes live in Podman's own storage; each app's files are in
  `/var/lib/novrin-server/<id>`.

## Tailscale (`tailscale`): private remote access

- What it does: reach the server from your own devices anywhere, without opening router ports.
- First run: `sudo tailscale up` and log in; turn on HTTPS certificates in the Tailscale admin
  console (DNS, then HTTPS Certificates); then `sudo novrin-server remote on` gives every app a real
  certificate on `https://<host>.<tailnet>.ts.net/`, and checks that the certificate arrived.
  `novrin-server remote off` stops it. The `novrin-tailscale` SELinux module lets Caddy reach
  tailscaled's socket for those certificates.
- Public: `novrin-server funnel on <id>` publishes one app on the public internet; it is off until
  you turn it on. See the "Remote access" chapter.
- RAM: about 40 MB.

## Homepage (`homepage`): one page with every app

- Address: `https://<server>/`.
- What it shows: every app in the catalog, its address and whether it is on. The list is written
  from the catalog by `novrin-server`; changes made by hand to its `services.yaml` are overwritten.
- RAM: about 120 MB.
- Data: `/var/lib/novrin-server/homepage/config`.

## ntfy (`ntfy`): push alerts to your phone

- Address: `https://<server>:8420/`.
- First run: ntfy denies everyone by default. Add your own admin user with
  `novrin-server ntfy-user <name>` (ntfy asks for the password), then subscribe to the topic
  `novrin-alerts` in the ntfy app.
- What it sends: "<service> failed" when an app's service fails, and the warnings of the backups,
  DuckDNS and the reach check. Send one yourself with `novrin-server notify <title> <message>`.
- RAM: about 20 MB.
- Data: `/var/lib/novrin-server/ntfy` (users and cached messages).
