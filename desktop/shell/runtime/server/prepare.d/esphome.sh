# shellcheck shell=bash
# ESPHome: the dashboard login. USERNAME and PASSWORD are read from secrets/esphome.env (EnvironmentFile=).
# The password is generated once and never overwritten.
secret_put esphome PASSWORD
kv_put "${SECRETS}/esphome.env" USERNAME admin
