#!/usr/bin/env bash
set -euo pipefail

# Configurable via environment or /etc/default/flowise
WORKDIR=${WORKDIR:-/opt/flowise}
BRANCH=${BRANCH:-main}
REMOTE=${REMOTE:-origin}
COMPOSE_CMD=${COMPOSE_CMD:-/usr/bin/docker compose}
PULL_IMAGES=${PULL_IMAGES:-true}

echo "[update] working dir: $WORKDIR, remote: $REMOTE, branch: $BRANCH"

if [[ ! -d "$WORKDIR/.git" ]]; then
  echo "[update] ERROR: $WORKDIR is not a git repo" >&2
  exit 1
fi

cd "$WORKDIR"

# Ensure we have the remote
git remote get-url "$REMOTE" >/dev/null 2>&1 || {
  echo "[update] ERROR: git remote '$REMOTE' not found" >&2
  exit 1
}

echo "[update] fetching updates..."
git fetch --prune "$REMOTE"

LOCAL=$(git rev-parse HEAD)
REMOTE_HASH=$(git rev-parse "$REMOTE/$BRANCH")

if [[ "$LOCAL" == "$REMOTE_HASH" ]]; then
  echo "[update] up-to-date ($LOCAL)"
  exit 0
fi

echo "[update] updating repo to $REMOTE/$BRANCH"
git stash push -u -m auto-update-stash || true
git checkout "$BRANCH" || git checkout -b "$BRANCH"
git reset --hard "$REMOTE/$BRANCH"

echo "[update] applying compose changes"
if [[ "$PULL_IMAGES" == "true" ]]; then
  $COMPOSE_CMD pull || true
fi
$COMPOSE_CMD up -d

echo "[update] done: $(git rev-parse HEAD)"

