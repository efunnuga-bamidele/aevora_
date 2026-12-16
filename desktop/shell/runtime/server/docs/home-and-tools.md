# Novrin Server: smart home and tools

Apps here ship installed but off. Turn one on with `novrin-server enable <id>` (it turns on what it
needs first) and off with `novrin-server disable <id>`. `<server>` below is the LAN name
(`novrin-server list` shows each address). With `novrin-server remote on`, the proxied ports also
answer on the Tailscale name. Generated logins are shown by `sudo novrin-server secret <id>`. RAM
figures are rough, for a 16 GB laptop; no app has a memory ceiling.

## Mosquitto (`mosquitto`): MQTT message broker

- Address: `<server>:1883` (plain MQTT, no web page). It runs on the host network, so devices on the
  home LAN reach it directly; the Shield zone decides who on the LAN may connect.
- First login: user `novrin`, password `MQTT_PASSWORD` from `sudo novrin-server secret mosquitto`.
  Anonymous connections are refused.
- RAM: about 10 MB.
- Data: `/var/lib/novrin-server/mosquitto` (`config/` holds the hashed `passwd`, `data/` the retained
  messages). The password is hashed once, at the first start; changing the secret afterwards does not
  change the login. To add users run `mosquitto_passwd` inside the container.
- Security: MQTT on 1883 is not encrypted; keep it on a trusted home network and use the Tailscale
  name for anything remote. Zigbee2MQTT and Home Assistant use the same login.

## Zigbee2MQTT (`zigbee2mqtt`): Zigbee devices without vendor hubs

- Address: `https://<server>:8407`. Turns on Mosquitto too.
- First login: the browser asks for user `admin` and the web password (`WEB_PASSWORD` from
  `sudo novrin-server secret caddy`); Zigbee2MQTT's own frontend has no login.
- You need a USB Zigbee adapter. Pass it in with
  `sudo novrin-server device zigbee2mqtt /dev/serial/by-id/<yours>`, then set `port:` under `serial:` in
  `/var/lib/novrin-server/zigbee2mqtt/configuration.yaml`. Until then the start stops with that message
  and one alert, rather than looping.
- RAM: about 150 MB.
- Data: `/var/lib/novrin-server/zigbee2mqtt` (`configuration.yaml`, paired devices, `secret.yaml`).
  The file is written once; after that it is yours. `secret.yaml` (mode 0600) holds the MQTT password.
- Security: back up the whole folder, it holds the network key; losing it means re-pairing every
  device.

## Node-RED (`nodered`): automations with a visual editor

- Address: `https://<server>:8406`.
- First login: user `admin`, password `ADMIN_PASSWORD` from `sudo novrin-server secret nodered`. The
  login is set up once, when `settings.js` is first written (only a bcrypt hash is stored there).
- RAM: about 120 MB.
- Data: `/var/lib/novrin-server/nodered` (flows, `settings.js`, installed nodes).
- Security: flows can run code and call anything the container can reach (on the `novrin` network and
  out to the internet). Give the editor only to people you trust, and keep credentials in Node-RED's
  credential store rather than in function nodes.

## ESPHome (`esphome`): firmware for ESP32/ESP8266 sensors

- Address: `http://<server>:6052`, straight from the container (host network, so mDNS discovery of your
  devices works). There is no Caddy snippet, so it is plain HTTP on the LAN.
- First login: user `admin`, password `PASSWORD` from `sudo novrin-server secret esphome`. The password
  is generated once and kept.
- RAM: about 150 MB, about 1 GB while compiling firmware.
- Data: `/var/lib/novrin-server/esphome` (device configs, `secrets.yaml`, build cache). The login is in
  `/var/lib/novrin-server/secrets/esphome.env` (mode 0600).
- Security: the login is sent unencrypted on the LAN; keep 6052 on a trusted network. Device configs hold
  your Wi-Fi password and API keys, so back the folder up and do not share it.

## Uptime Kuma (`uptimekuma`): is it up?

- Address: `https://<server>:8411`.
- First login: the first visit asks you to create the admin user and password. Do that straight away,
  until then anyone who can reach the page can.
- RAM: about 150 MB.
- Data: `/var/lib/novrin-server/uptimekuma` (monitors, history, users).
- Security: monitors can reach anything this server can reach, including `127.0.0.1` services. Give
  accounts only to people you trust.

## Portainer CE (`portainer`): manage containers in a browser

- Address: `https://<server>:8414`.
- First login: create the admin user on first visit, **within 5 minutes of the first start**. After that
  Portainer locks itself and shows a timeout page; run `sudo systemctl restart novrin-portainer` and
  create the admin at once.
- RAM: about 60 MB.
- Data: `/var/lib/novrin-server/portainer` (users, settings).
- Security: Portainer gets the Podman socket, which is root-equivalent access to Podman on this
  machine: anyone who logs in can start a privileged container and read or change any file on the
  server. SELinux separation is switched off for this container (the socket cannot be relabelled). Use a
  long password and keep Portainer off the Funnel.

## Dozzle (`dozzle`): live container logs

- Address: `https://<server>:8413`.
- First login: the browser asks for user `admin` and the web password (`WEB_PASSWORD` from
  `sudo novrin-server secret caddy`); Dozzle has no login of its own.
- RAM: about 30 MB.
- Data: none, Dozzle keeps no state.
- Security: the Podman socket is mounted read-only, but it still lets Dozzle see every container, its
  settings and its logs, and logs can contain secrets. SELinux separation is switched off for this
  container (the socket cannot be relabelled). Whoever has the web password can read all logs.

## Home Assistant (`homeassistant`): home automation hub

- Address: `http://<server>:8123/`. Home Assistant answers on this port itself, not through Caddy.
- First run: Home Assistant's onboarding asks you to create the owner account on the first visit.
- RAM: about 400 MB.
- Data: `/var/lib/novrin-server/homeassistant`.

## Forgejo (`forgejo`): self-hosted Git forge

- Address: `https://<server>:8410/`.
- RAM: about 150 MB.
- Data: `/var/lib/novrin-server/forgejo`.

## Netdata (`netdata`): live charts of the machine

- Address: `https://<server>:8412/`. Live charts of CPU, memory, disks and network.
- RAM: about 200 MB.
- Data: `/var/lib/novrin-server/netdata`.
