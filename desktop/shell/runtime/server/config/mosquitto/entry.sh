#!/bin/sh
# Hash the first-start password once; an existing passwd is never hashed again.
if [ ! -f /mosquitto/config/passwd ]; then
    cp /mosquitto/config/passwd.plain /mosquitto/config/passwd
    mosquitto_passwd -U /mosquitto/config/passwd
    rm -f /mosquitto/config/passwd.plain
fi
exec /docker-entrypoint.sh /usr/sbin/mosquitto -c /mosquitto/config/mosquitto.conf
