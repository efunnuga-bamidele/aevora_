# Novrin Server: files, photos, media, passwords and documents

Six apps ship installed but off. Turn one on with `novrin-server enable <id>` (it turns on what it
needs first) and off with `novrin-server disable <id>`; its data stays in `/var/lib/novrin-server/<id>`.
`<server>` below is the LAN name (`novrin-server list` shows each address). With
`novrin-server remote on`, the same ports also answer on the Tailscale name.

Generated logins are shown by `sudo novrin-server secret <id>`. RAM figures are rough, for a 16 GB
laptop; no app has a memory ceiling.

## Nextcloud (`nextcloud`): files, calendar, contacts

- Address: `https://<server>:8402`. Turns on PostgreSQL too (its own `nextcloud` role and database).
- First login: user `admin`, password `NEXTCLOUD_ADMIN_PASSWORD` from `novrin-server secret nextcloud`.
  Change it in Nextcloud afterwards; the secret file is only read at the first install.
- RAM: about 250 MB plus PostgreSQL (about 60 MB); more while previews are generated.
- Files: upload in the web app or the desktop/phone clients. The data is in
  `/var/lib/novrin-server/nextcloud/data` (owned by the container's www-data); do not copy files in
  there by hand, Nextcloud would not see them.
- Background jobs run every 5 minutes (`novrin-nextcloud-cron.timer`, only while Nextcloud runs).
- Limits: the trusted domains are set at the first install (LAN name, Tailscale name if remote was
  already on, localhost). To add the Tailscale name later:
  `sudo podman exec -u www-data novrin-nextcloud php occ config:system:set trusted_domains 5 --value=<name>.ts.net`.

## Syncthing (`syncthing`): folders in sync between devices

- Address: `https://<server>:8403` (the GUI itself only listens on 127.0.0.1:8384).
- First login: the browser asks for user `admin` and the web password (`WEB_PASSWORD` from
  `sudo novrin-server secret caddy`). You can still add Syncthing's own GUI user and password
  (Actions > Settings > GUI) as a second login.
- RAM: about 80 MB, more while scanning large folders.
- Files: folders live under `/var/lib/novrin-server/syncthing` (inside the app: `/var/syncthing`);
  add new folders there, e.g. `/var/syncthing/Photos`. Files belong to UID/GID 1000, the first user
  of this machine, so you can open them with your own account.
- Limits: the app uses the host network. Devices on the LAN sync directly over 22000/tcp+udp and find
  each other over 21027/udp, which need those ports open in the firewall; otherwise Syncthing falls back
  to its relays (slower). Through Tailscale, add the device by its Tailscale address.

## Immich (`immich`): photo and video backup

- Address: `https://<server>:8404`. Turns on Valkey too; runs three containers (server, machine
  learning, its own PostgreSQL with vector search).
- First login: the first visit creates the admin account (your own e-mail and password). Install the
  Immich phone app and enter the address above.
- RAM: about 1.5–3 GB, most of it machine learning (search, faces, OCR) while it is working. Models are
  unloaded after 5 minutes idle (`MACHINE_LEARNING_MODEL_TTL=300` in `novrin-immich-ml.container`), so
  idle use drops back. To keep it lighter, turn off Smart Search, Facial Recognition or OCR in
  Administration > Settings > Machine Learning, or lower the job concurrency in Administration > Jobs.
- Files: uploads are in `/var/lib/novrin-server/immich/library`, the database in
  `/var/lib/novrin-server/immich/postgres`. Import an existing folder with Immich's external libraries
  or the Immich CLI rather than copying into the library folder.
- Limits: the first import of a large library keeps the CPU busy for hours.

## Jellyfin (`jellyfin`): films, shows and music

- Address: `https://<server>:8405`.
- First login: the first-run wizard creates the admin. Add libraries from `/media` (inside the app).
- RAM: about 250 MB, 1 GB or more while transcoding.
- Files: put media in `/var/lib/novrin-server/media`, for example with Cockpit Files
  (`https://<server>:9090` > Files): `media/Movies`, `media/Shows`, `media/Music`. Jellyfin reads it
  read-only and never changes your files.
- Hardware transcoding: the Intel GPU (`/dev/dri`) is passed in when the machine has one; turn it on in
  Dashboard > Playback > Transcoding (Intel QuickSync or VA-API). Without a GPU it transcodes on the CPU.

## Vaultwarden (`vaultwarden`): passwords (Bitwarden-compatible)

- Address: `https://<server>:8408`. Use it in the Bitwarden apps and browser extension as a
  self-hosted server with this address. Trust Caddy's certificate on the device first
  (`novrin-server ca`), or use the Tailscale name.
- First login: none generated. Create your account on the web page. Sign-ups are open until you close
  them: once your accounts exist, set `SIGNUPS_ALLOWED=false` in `/var/lib/novrin-server/vaultwarden.env`
  (as root) and run `sudo systemctl restart novrin-vaultwarden`. The setting stays across restarts.
- RAM: about 30 MB.
- Files: the vault is in `/var/lib/novrin-server/vaultwarden/data`; include it in your backups.
- Limits: the admin page (`/admin`) is off. It needs an `ADMIN_TOKEN` hashed with `vaultwarden hash`,
  which only runs inside the container; Novrin Server does not put a plain token in the environment.

## Paperless-ngx (`paperless`): scanned documents with OCR

- Address: `https://<server>:8409`. Turns on Valkey too (its task queue); the database is SQLite in
  the data folder.
- First login: user `admin`, password `PAPERLESS_ADMIN_PASSWORD` from `novrin-server secret paperless`.
- RAM: about 600 MB idle. OCR takes noticeably more (roughly 1 GB or more per large document) while a
  job runs; large batches run one after another.
- Files: drop scans and PDFs into `/var/lib/novrin-server/paperless/consume` (for example with Cockpit
  Files) and Paperless imports them. Originals and archived copies are in `paperless/media`, exports in
  `paperless/export`.
- Limits: OCR language is English (`eng`). Other languages need `PAPERLESS_OCR_LANGUAGE` and
  `PAPERLESS_OCR_LANGUAGES` changed in `novrin-paperless.container`.

## Samba shares (`samba`): a Windows and macOS file share

- Address: `smb://<server>/novrin`. Samba answers on port 445 itself, not through Caddy.
- What it shares: `/var/lib/novrin-server/share`.
- First run: after `novrin-server enable samba`, give your user a Samba password with
  `sudo smbpasswd -a <you>`; connect with that user and password.
- RAM: about 30 MB.
