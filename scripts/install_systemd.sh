#!/usr/bin/env bash
set -euo pipefail

# This script installs systemd units and optionally clones the repo into /opt/flowise
# Usage:
#   sudo ./scripts/install_systemd.sh [-d /opt/flowise] [-u flowise] [-b main] [-R git@github.com:ORG/REPO.git]

WORKDIR=/opt/flowise
RUNUSER=flowise
BRANCH=main
REPO_URL=""

while getopts ":d:u:b:R:" opt; do
  case $opt in
    d) WORKDIR="$OPTARG" ;;
    u) RUNUSER="$OPTARG" ;;
    b) BRANCH="$OPTARG" ;;
    R) REPO_URL="$OPTARG" ;;
    *) echo "Usage: $0 [-d workdir] [-u user] [-b branch]" >&2; exit 2 ;;
  esac
done

echo "[install] workdir=$WORKDIR user=$RUNUSER branch=$BRANCH repo=$REPO_URL"

if ! id "$RUNUSER" >/dev/null 2>&1; then
  echo "[install] creating user $RUNUSER"
  useradd -r -m -d "$WORKDIR" -s /usr/sbin/nologin "$RUNUSER" || true
fi

mkdir -p "$WORKDIR"
chown -R "$RUNUSER":"$RUNUSER" "$WORKDIR"

# Ensure user can access Docker
if getent group docker >/dev/null 2>&1; then
  usermod -aG docker "$RUNUSER" || true
else
  echo "[install] WARNING: group 'docker' not found. Install Docker first."
fi

# Optionally clone repo if not present
if [[ ! -d "$WORKDIR/.git" ]]; then
  if [[ -n "$REPO_URL" ]]; then
    echo "[install] cloning $REPO_URL into $WORKDIR"
    sudo -u "$RUNUSER" git clone "$REPO_URL" "$WORKDIR"
  else
    echo "[install] NOTE: $WORKDIR is not a git repo. You can clone later or re-run with -R <repo_ssh_url>."
  fi
fi

echo "[install] installing systemd units"
install -o root -g root -m 0644 systemd/flowise.service /etc/systemd/system/flowise.service
install -o root -g root -m 0644 systemd/flowise-auto-update.service /etc/systemd/system/flowise-auto-update.service
install -o root -g root -m 0644 systemd/flowise-auto-update.timer /etc/systemd/system/flowise-auto-update.timer

echo "[install] writing /etc/default/flowise"
cat >/etc/default/flowise <<EOF
# Flowise systemd configuration
WORKDIR=$WORKDIR
BRANCH=$BRANCH
REMOTE=origin
COMPOSE_CMD=/usr/bin/docker compose
PULL_IMAGES=true
EOF

echo "[install] reloading systemd"
systemctl daemon-reload

echo "[install] enabling services"
systemctl enable flowise.service
systemctl enable flowise-auto-update.timer

echo "[install] starting services"
systemctl start flowise.service
systemctl start flowise-auto-update.timer

echo "[install] complete"
