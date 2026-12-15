# Remote access

## Headscale and Headplane: your own Tailscale server

**Headscale** is a self-hosted coordination server for Tailscale: your devices sign in to this
machine instead of to Tailscale's servers, and the tailnet (its users, devices and keys) is yours.
**Headplane** is its web UI, on `https://<host>.local:8417/`. Both are off by default.

Only two ports face the internet, and only while Headscale is on:

| Port | What answers | Why |
|------|--------------|-----|
| 443/tcp | Caddy, on your public name, with a Let's Encrypt certificate | Devices sign in and keep in touch; the DERP relay runs over it |
| 3478/udp | Headscale's STUN | Helps devices behind NAT find a direct path |

Headscale's own API, metrics and gRPC listen on 127.0.0.1 only; Headplane is LAN and Tailscale only.
Headscale relays only through its own DERP relay (Tailscale's public relays are off; the line to
turn them on is in `/usr/share/novrin-server/config/headscale/config.yaml`).

### Setting it up

1. **A public name** that points at your home's public address:
   `sudo novrin-server public-name <your.domain>`, or a free DuckDNS name with
   `sudo novrin-server duckdns <sub>` (gives `<sub>.duckdns.org`).
2. **Router port forwards** to this machine's LAN address: TCP 443 and UDP 3478. Nothing else.
   Caddy gets its certificate over 443 (TLS-ALPN), so port 80 need not be forwarded.
3. **Turn it on**: `sudo novrin-server enable headscale`. It refuses without a public name. Turning
   it on adds the public Caddy site and opens 3478/udp; `disable headscale` removes both.
4. **A user and a key**: `sudo novrin-server headscale user add <name>`, then
   `sudo novrin-server headscale key <name>` (reusable, valid 90 days). The key is shown once and
   not stored.
5. **Optional, the web UI**: `sudo novrin-server enable headplane`, then log in on
   `https://<host>.local:8417/` with a key from `sudo novrin-server headscale apikey` (90 days).

### Joining devices

`sudo novrin-server headscale join-help` prints these steps with your public name filled in.

- **Linux**: `sudo tailscale up --login-server https://<public name>` (add `--authkey <key>` to skip
  the browser step).
- **Android**: in the official Tailscale app, Settings > Accounts > the three-dot menu > Use an
  alternate server, then enter `https://<public name>`.
- **iPad and iPhone**: in the official Tailscale app, the account icon > Log in..., then the options
  menu > Use custom coordination server, then enter `https://<public name>`.
- **Windows**: in a terminal, `tailscale login --login-server https://<public name>`.

When the sign-in page shows a `headscale nodes register ...` command, run it on this machine as
`sudo podman exec novrin-headscale headscale nodes register ...`.

The stock Tailscale client works with either Tailscale's servers or Headscale, one at a time. To
move a device over: `tailscale logout`, then `tailscale up --login-server https://<public name>`.
To go back, `tailscale logout` and `tailscale up` without `--login-server`.

**Exit node**: on the device, `tailscale up --login-server https://<public name> --advertise-exit-node`;
then here, `sudo novrin-server headscale nodes` for its ID and
`sudo novrin-server headscale approve-exit <id>`.

### What is and is not watched

There is no fail2ban jail for Headscale itself: it does not log the client's address when a
pre-auth key is wrong, so there is nothing to match. Pre-auth and API keys are long random
strings and expire after 90 days. Requests to Headscale's API that are refused (401) do appear,
with the client's address, in Caddy's access log.
