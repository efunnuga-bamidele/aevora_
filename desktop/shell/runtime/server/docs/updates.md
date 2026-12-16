# Novrin Server: updates

## The OS

The system itself updates through bootc / rpm-ostree, as on the desktop. Nothing here changes that.
This page is about the containers of the self-hosted apps.

## What ships

Every container image in Novrin Server is pinned by digest when the image is built
(`repo:tag@sha256:...`). A fresh install runs exactly what was tested.

## Nightly updates

Containers follow their tag, not the digest. `podman-auto-update.timer` runs every night at 04:00
(up to 20 minutes later; backups run at 03:00). It pulls each followed tag, and an app whose image
changed is restarted on the new one.

- Core apps (Homepage, ntfy) follow their tag from the first boot.
- Other apps start following their tag when you run `novrin-server enable <id>`.
- ntfy gets one message after a run that changed something, listing the updated apps. A run that
  changed nothing sends nothing.

`novrin-server autoupdate status` shows the next run, the apps that follow their tag and the pinned
ones. `sudo novrin-server autoupdate now` runs the update immediately. `novrin-server list` shows
`auto`, `pinned` or `shipped` for each app.

## Failed updates roll back

If the restarted app does not come up, podman puts the previous image back and restarts it again. You
get an ntfy message at high priority ("Rolled back"), and the update service is marked failed
(`systemctl status podman-auto-update.service`).

"Does not come up" means "does not become healthy" only for apps that have a health check and wait
for it (`HealthCmd` plus `Notify=healthy`). These do: headscale, homepage, immich (and its database
and machine-learning units), jellyfin, mariadb, ntfy, paperless, postgres, syncthing, vaultwarden.

These apps have no health check, so a bad image that starts and then misbehaves is not rolled back:
adminer, dozzle, esphome, garage, headplane, homeassistant, mongodb, mosquitto, nextcloud, nodered,
portainer, rustdesk (and its relay), valkey, zigbee2mqtt. Uptime Kuma has a health check, but its
unit does not wait for it, so it is in the same group. For these, pin the app if an update ever
breaks it.

## Pin and unpin

```
sudo novrin-server pin <id>      stay on the image Novrin Server shipped; no automatic updates
sudo novrin-server unpin <id>    follow the tag again
```

A pin survives reboots and OS updates. Pinning an app that is running restarts it on the shipped
digest.
