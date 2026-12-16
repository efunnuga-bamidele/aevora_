# Private network

Two ways to reach Novrin Server from outside your home: Tailscale (on by default, nothing to set up on
the router) and the server's own WireGuard VPN, described here.

## VPN server (WireGuard)

Your phone or laptop connects straight to this machine over WireGuard, without an outside service.
Connected devices reach the same apps as on your home network (the web apps, SSH, remote desktop and
the apps' own ports), use this machine's DNS (Shield's Quad9 resolver, or AdGuard Home when
`novrin-server dns53 on` is in use), and browse the internet through your home connection.

### Turn it on

```
sudo novrin-server enable vpn       # or: sudo novrin-server vpn enable
```

This listens on UDP 51820, opens that port in the firewall and switches on IP forwarding. Each device
gets an address in 10.66.0.0/24 and in a private IPv6 range made for this machine.

### The router: forward 51820/udp

In your router's settings, forward **UDP port 51820** to this machine's LAN address. Without that,
the VPN works on your home network only. Give the machine a fixed LAN address (a DHCP reservation in
the router) so the forward keeps pointing at it.

### The endpoint is your public name

Devices connect to the server's public name (`NOVRIN_PUBLIC_NAME` in
`/var/lib/novrin-server/caddy.env`, a dynamic DNS name that follows your home's IP address), on port
51820. Set it before you add devices: without it, a new device gets the machine's LAN address and
works only at home. If you set or change the name later, remove and add the devices again.

### Add a device

```
sudo novrin-server vpn add-device phone
```

Names use letters, digits, `_`, `.` and `-` (up to 32). The command prints where it saved the
device's config file (in `~/.local/share/novrin-server/wireguard/`, readable by you only) and, in a
terminal, shows a QR code.

- **Phone or tablet:** install the official WireGuard app (App Store or Google Play), tap +, and
  scan the QR code.
- **Laptop or PC:** install WireGuard from wireguard.com (Windows, macOS) or your distribution
  (`wireguard-tools` on Linux), and import the `.conf` file.

The file holds the device's private key: treat it like a password and delete it once imported.

Other commands: `novrin-server vpn status` (any user), `sudo novrin-server vpn list`,
`sudo novrin-server vpn remove-device phone` (the device can no longer connect) and
`sudo novrin-server vpn disable` (the keys and devices are kept for next time).

### A commercial VPN on the server conflicts with this

Do not run a commercial VPN (NordVPN, Surfshark, Proton VPN and the like) on the server while the VPN
server is on. It takes over the machine's routes and DNS, so replies to your devices leave through the
commercial tunnel instead of your home connection and the connection fails. On the server, turn the
commercial VPN off; on a device, use one VPN at a time.

## AdGuard Home (`adguard`): ad and tracker blocking DNS

- Address: `https://<server>:8415/`. Network-wide ad and tracker blocking DNS.
- DNS: `novrin-server dns53 on` lets it answer DNS on port 53 for Tailscale and VPN devices
  (`--lan` for the LAN too); `novrin-server dns53 off` hands DNS back.
- RAM: about 60 MB.
- Data: `/var/lib/novrin-server/adguard`.
