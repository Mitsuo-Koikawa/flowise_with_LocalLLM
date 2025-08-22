#!/usr/bin/env bash
set -euo pipefail

# Env defaults
MDNS_HOSTNAME=${MDNS_HOSTNAME:-kansabako}
MDNS_DOMAIN=${MDNS_DOMAIN:-local}
SERVICE_NAME=${SERVICE_NAME:-Flowise}
SERVICE_TYPE=${SERVICE_TYPE:-_http._tcp}
SERVICE_PORT=${SERVICE_PORT:-3000}
SERVICE_TXT=${SERVICE_TXT:-}

# Configure avahi-daemon
cat >/etc/avahi/avahi-daemon.conf <<EOF
[server]
host-name=${MDNS_HOSTNAME}
domain-name=${MDNS_DOMAIN}
use-ipv4=yes
use-ipv6=no
ratelimit-interval-usec=1000000
ratelimit-burst=1000

[wide-area]
enable-wide-area=no

[publish]
disable-publishing=no
publish-addresses=yes
publish-hinfo=no
publish-workstation=no
publish-domain=yes
publish-dns-servers=no
publish-resolv-conf-dns-servers=no

[reflector]
enable-reflector=no
reflect-ipv=no

[rlimits]
rlimit-nproc=64
rlimit-nofile=4096
EOF

# Ensure runtime dirs
mkdir -p /run/dbus

echo "Starting dbus-daemon..."
dbus-daemon --system --nofork --nopidfile --syslog-only &
sleep 1

echo "Starting avahi-daemon..."
avahi-daemon --no-drop-root --debug &

# Wait until avahi-daemon is up
for i in $(seq 1 20); do
  if avahi-browse -a -t >/dev/null 2>&1; then
    break
  fi
  sleep 0.3
done

# Build TXT args if provided
TXT_ARGS=()
if [ -n "$SERVICE_TXT" ]; then
  IFS=',' read -ra parts <<< "$SERVICE_TXT"
  for p in "${parts[@]}"; do
    # trim spaces
    p_trimmed="$(echo "$p" | sed 's/^ *//;s/ *$//')"
    [ -n "$p_trimmed" ] && TXT_ARGS+=("-t" "$p_trimmed")
  done
fi

echo "Publishing mDNS service ${SERVICE_NAME} (${SERVICE_TYPE}) on port ${SERVICE_PORT} as ${MDNS_HOSTNAME}.${MDNS_DOMAIN}"
avahi-publish-service -s "${SERVICE_NAME}" "${SERVICE_TYPE}" ${SERVICE_PORT} "${TXT_ARGS[@]}" &

# Keep foreground process to hold container
wait -n

