FROM debian:stable-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        avahi-daemon avahi-utils dbus \
    && rm -rf /var/lib/apt/lists/*

# Minimal avahi config directory
RUN mkdir -p /etc/avahi/services

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]

