# Back ends, databases and remote desktop: Garage, PocketBase, RustDesk Server, the databases

Three apps for people who build things or help others with their computers. All three are off
until you turn them on, and none of them is reachable from the internet: they answer on the LAN
and over Tailscale only. `<server>` below is the machine's LAN name (`<host>.local`, or
`NOVRIN_SERVER_NAME`) or its Tailscale name.

## Garage (S3 storage)

S3-compatible object storage, for your own apps, for backups that speak S3, and for anything that
wants a bucket.

- **Turn on:** `novrin-server enable garage`
- **First run:** `sudo novrin-server garage init [--capacity SIZE] [BUCKET...]`. It does the one-time
  layout (this machine is the single node, zone `dc1`, capacity 100G unless you give `--capacity`),
  makes the access key `novrin` and prints its key ID and secret key, and creates each `BUCKET` with
  read, write and owner rights for that key. Run it again to add buckets or to show the key again.
  Anything else (more keys, quotas, website buckets) is Garage's own CLI:
  `sudo podman exec novrin-garage /garage help`.
- **Connect:** endpoint `https://<server>:8418`, region `garage`, **path-style** addressing
  (`https://<server>:8418/<bucket>/<key>`; virtual-host-style needs DNS that Novrin does not set
  up). The certificate comes from Caddy's local CA: trust it with `novrin-server ca`.
- **RAM:** ~50 MB.
- **Data:** `/var/lib/novrin-server/garage` (`meta/` is the SQLite metadata, `data/` the objects;
  both in the backups). The config is rendered on every start into `garage.toml` there (0600) from
  `/usr/share/novrin-server/config/garage/garage.toml`.
- **Security:** the RPC secret and the admin and metrics tokens are made on this machine the first
  time Garage starts, in `/var/lib/novrin-server/secrets/garage.env` (0600), and never change. Garage
  listens on 127.0.0.1 only (S3 13018, admin 13017, RPC 13016); Caddy serves the S3 API over HTTPS
  on 8418. Every S3 request is signed with an access key; there is no anonymous access.

## Garage Web UI (`garagewebui`): Garage in a browser

A web page for Garage: see the cluster's health, create and delete buckets, make access keys and
give them rights, and browse, upload and delete objects.

- **Turn on:** `novrin-server enable garagewebui` (it turns Garage on first).
- **Address:** `https://<server>:8423`.
- **Login:** the browser asks for user `admin` and the web password (`WEB_PASSWORD` from
  `sudo novrin-server secret caddy`). The app's own login is not used.
- **RAM:** ~30 MB.
- **Data:** none of its own; everything it shows and changes is Garage's.
- **Security:** it talks to Garage's admin API with Garage's admin token, so whoever has the web
  password can do anything to the storage: every bucket, key and object. The token and the
  endpoints are written on every start into `/var/lib/novrin-server/secrets/garagewebui.env`
  (0600) from Garage's own secrets and config, and the container reads them from that file. Like
  Garage it runs on the host network (Garage's APIs listen on 127.0.0.1 only) and listens on
  127.0.0.1:13033 only; Caddy serves it over HTTPS on 8423, on the LAN and Tailscale.

## PocketBase

A whole back end in one binary: SQLite database, auth, file storage, realtime and an admin UI.

- **Turn on:** `novrin-server enable pocketbase`
- **First run:** make the first superuser, either with the installer link that PocketBase prints
  in `journalctl -u novrin-pocketbase` on its first start (open it with `<server>:8419` in place of
  `127.0.0.1:13019`), or on the server:

  ```
  sudo -u novrin-pocketbase /usr/libexec/novrin-server/pocketbase superuser upsert <email> <password> \
      --dir /var/lib/novrin-server/pocketbase/pb_data
  ```
- **Connect:** admin UI `https://<server>:8419/_/`, API `https://<server>:8419/api/` (the
  PocketBase SDKs take `https://<server>:8419`).
- **RAM:** ~30–100 MB.
- **Data:** `/var/lib/novrin-server/pocketbase/pb_data` (in the backups). PocketBase 0.40.6 is
  part of the image (`/usr/libexec/novrin-server/pocketbase`, checked against its release
  checksum when the image is built) and changes with image updates.
- **Security:** runs as the system user `novrin-pocketbase`, with the rest of the system read-only
  to it (`ProtectSystem=strict`, no home folders, private /tmp, no new privileges). It listens on
  127.0.0.1:13019 only; Caddy serves it over HTTPS on 8419.

## RustDesk Server

Your own ID (rendezvous) and relay server for the [RustDesk](https://rustdesk.com) remote-desktop
client, so connections between your devices do not go through RustDesk's public servers.

- **Turn on:** `novrin-server enable rustdesk` (two containers: `novrin-rustdesk`, the ID server
  hbbs, and `novrin-rustdesk-relay`, the relay hbbr).
- **First run:** `sudo novrin-server rustdesk key` prints what to type in each client under
  Settings > Network > ID/Relay server: **ID server** = `<server>` (the LAN name, or the tailnet
  name for devices away from home), **Key** = the server's public key. Leave the relay server
  empty: the client uses the ID server's host.
- **Ports:** 21115–21117/tcp and 21116/udp, on the host network (no Caddy: RustDesk is not HTTP).
- **RAM:** ~30 MB for both.
- **Data:** `/var/lib/novrin-server/rustdesk`: the key pair (`id_ed25519`, `id_ed25519.pub`), made
  on the first start, and the peer database. Keep `id_ed25519` private; if it changes, every client
  needs the new key.
- **Security:** both servers run with `-k _`: a client without the server's key cannot use them,
  and connections are encrypted. Nothing is opened to the internet: Shield's LAN zone already allows
  ports 1025–65535 from the local network, and `tailscale0` is a trusted interface, so the ports are
  reachable from the LAN and the tailnet only. To reach them from elsewhere, use Tailscale (or
  `novrin-server remote`), not port forwarding.

## Databases: PostgreSQL, MariaDB, Valkey, MongoDB and their browser tools

Shared databases for the apps and for your own projects. All are off until you turn them on (an app
that needs one turns it on first), and the four databases listen on `127.0.0.1` only: they are
reachable from this machine, not from the LAN or the tailnet. Their generated passwords are shown
by `sudo novrin-server secret <id>`, and their data is in `/var/lib/novrin-server/<id>`. The nightly
backups dump PostgreSQL, MariaDB and MongoDB just before each run, and `novrin-server restore <id>`
brings the dump back (see "Nightly backups").

### PostgreSQL (`postgres`)

- Address: `127.0.0.1:5432` (this machine only). Nextcloud uses it.
- RAM: about 60 MB.

### MariaDB (`mariadb`)

- Address: `127.0.0.1:3306` (this machine only). MySQL-compatible.
- RAM: about 150 MB.

### Valkey (`valkey`)

- Address: `127.0.0.1:6379` (this machine only). In-memory key-value store and job queue,
  Redis-compatible. Immich and Paperless-ngx use it.
- RAM: about 15 MB.

### MongoDB (`mongodb`)

- Address: `127.0.0.1:27017` (this machine only). Document database.
- RAM: about 300 MB.

### Adminer (`adminer`)

- Address: `https://<server>:8401/`. Browse and edit the databases in a browser; log in with the
  user and password from `sudo novrin-server secret <id>` of the database you open.
- RAM: about 20 MB.

### Mongo Express (`mongoexpress`)

- Address: `https://<server>:8421/`. Browse and edit the MongoDB databases and documents in a
  browser.
- Login: the browser asks for user `admin` and the web password (`WEB_PASSWORD` from
  `sudo novrin-server secret caddy`). Mongo Express's own login is off; it connects to MongoDB as
  `root` with MongoDB's generated password, copied in each time it starts.
- Turning it on turns MongoDB on first, if it is off.
- RAM: about 60 MB.

### RedisInsight (`redisinsight`)

- Address: `https://<server>:8422/`. Browse and edit the Valkey keys in a browser, with a command
  line, a memory analysis and a live view of the commands. RedisInsight is made for Redis, and it
  works with Valkey because Valkey speaks the Redis protocol.
- Login: the browser asks for user `admin` and the web password (`WEB_PASSWORD` from
  `sudo novrin-server secret caddy`); RedisInsight has no login of its own. The connection
  "Valkey (Novrin)" is already set up with Valkey's generated password, copied in each time it starts.
- Turning it on turns Valkey on first, if it is off.
- RAM: about 150 MB.
