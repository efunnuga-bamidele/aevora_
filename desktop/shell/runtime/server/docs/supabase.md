# Supabase (self-hosted)

**Heavy:** about 2–4 GB of RAM with everything idle, more under load. On a 16 GB laptop, turn it
on when you need it and off afterwards (`sudo novrin-server disable supabase`; the data stays).

## What runs
The official Supabase compose project (upstream tag v1.26.08, see `config/supabase/NOTICE`), run by
`novrin-supabase.service` with `docker compose` against Podman: Postgres 17, Auth (GoTrue), PostgREST,
Realtime, Storage, imgproxy, Kong (API gateway and Studio), Studio, postgres-meta, Edge Functions and
Supavisor (connection pooler). Analytics (Logflare and Vector) is **off**: Studio works without it
(only its Logs pages are empty). The project lives in `/var/lib/novrin-server/supabase` (your copy:
edit it freely; image updates only add files that are new and log the ones that differ).

Turn on: `sudo novrin-server enable supabase` (the first start downloads about 3 GB of images).

## Studio and credentials
Open `https://<server name>:8430/` on the LAN, or `https://<tailscale name>:8430/` from your tailnet
(after `novrin-server remote on`). Log in as `supabase` with `DASHBOARD_PASSWORD` from
`sudo novrin-server secret supabase`. Ports are on 127.0.0.1 only; Caddy serves 8430.

## API URL and keys for your apps
- URL: `https://<server name>:8430` (or the Tailscale name).
- Browser/mobile apps: `ANON_KEY`. Servers only: `SERVICE_ROLE_KEY` (never ship it to clients).
Both are in `sudo novrin-server secret supabase`, generated on the first start along with the JWT
secret, Postgres and dashboard passwords and the encryption keys
(`/var/lib/novrin-server/secrets/supabase.env`, 0600). Settings (URLs, SMTP, sign-up options) are in
`/var/lib/novrin-server/supabase.env`; edit, then `sudo systemctl restart novrin-supabase`.
Without SMTP, e-mail sign-ups are confirmed automatically; to send confirmation mail set the `SMTP_*`
values and `ENABLE_EMAIL_AUTOCONFIRM=false`. The newer opaque keys (`sb_publishable_…`) are not made;
upstream's `utils/add-new-auth-keys.sh` creates them if you want them.

## Other machines on the tailnet
- API and Studio: `https://<tailscale name>:8430`.
- Postgres: through Supavisor, on 127.0.0.1:15432 (session) and 16543 (transaction) of the server,
  user `postgres.novrin`, password `POSTGRES_PASSWORD`. To reach it from other machines, run
  `sudo novrin-server expose supabase`.

## Backup
    sudo podman exec supabase-db pg_dumpall -U postgres > supabase-$(date +%F).sql
Also keep `/var/lib/novrin-server/supabase/volumes/storage` (files), the secrets file, and the
Podman volume `novrin-supabase_db-config` (the database's pgsodium key).

## Analytics (optional, about +1 GB)
`sudo systemctl edit novrin-supabase` and add:

    [Service]
    Environment=COMPOSE_FILE=docker-compose.yml:docker-compose.logs.yml

then `sudo systemctl restart novrin-supabase`.

## Updating
Supabase moves only when Novrin Server moves its pinned commit: vendor upstream's `docker/` directory at
the new release tag into `config/supabase`, pin each `image:` by digest again, keep the ports on
127.0.0.1, and update NOTICE. Your copy in `/var/lib/novrin-server/supabase` is not overwritten: the
journal lists the files that differ; merge them by hand, then restart.
