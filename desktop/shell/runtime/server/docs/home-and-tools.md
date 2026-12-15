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
