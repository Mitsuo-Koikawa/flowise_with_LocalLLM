#!/usr/bin/env bash
set -euo pipefail

# Generate an SSH deploy key and (optionally) register it to GitHub via API.
# Usage:
#   ./scripts/setup_deploy_key.sh -o <org_or_user> -r <repo> [-n "Server A Key"] [-k ~/.ssh/id_ed25519_flowise] [-t <github_pat>] [-s github.com]

OWNER=""
REPO=""
TITLE="Flowise Deploy Key"
KEYFILE="$HOME/.ssh/id_ed25519_flowise"
GITHUB_PAT=""
GITHUB_HOST="github.com"

while getopts ":o:r:n:k:t:s:" opt; do
  case $opt in
    o) OWNER="$OPTARG" ;;
    r) REPO="$OPTARG" ;;
    n) TITLE="$OPTARG" ;;
    k) KEYFILE="$OPTARG" ;;
    t) GITHUB_PAT="$OPTARG" ;;
    s) GITHUB_HOST="$OPTARG" ;;
    *) echo "Usage: $0 -o <owner> -r <repo> [-n <title>] [-k <keyfile>] [-t <token>] [-s <github_host>]" >&2; exit 2 ;;
  esac
done

if [[ -z "$OWNER" || -z "$REPO" ]]; then
  echo "ERROR: owner and repo are required." >&2
  exit 1
fi

mkdir -p "$(dirname "$KEYFILE")"
chmod 700 "$(dirname "$KEYFILE")"

if [[ -f "$KEYFILE" ]]; then
  echo "[deploy-key] key already exists: $KEYFILE"
else
  echo "[deploy-key] generating key: $KEYFILE"
  ssh-keygen -t ed25519 -f "$KEYFILE" -N "" -C "$TITLE" >/dev/null
fi

PUB="$KEYFILE.pub"
echo "[deploy-key] public key: $PUB"
echo "------------------------------------------------------------"
cat "$PUB"
echo "\n------------------------------------------------------------"

echo "[deploy-key] Adding github.com to known_hosts if missing"
mkdir -p "$HOME/.ssh"
touch "$HOME/.ssh/known_hosts"
chmod 600 "$HOME/.ssh/known_hosts"
ssh-keygen -F "$GITHUB_HOST" >/dev/null || ssh-keyscan -t rsa "$GITHUB_HOST" >> "$HOME/.ssh/known_hosts" 2>/dev/null || true

if [[ -z "${GITHUB_PAT}" ]]; then
  echo "[deploy-key] Skipping GitHub API registration (no token provided)."
  echo "To register via API later, run with -t <token> or use GitHub UI:"
  echo "  Settings -> Deploy keys -> Add deploy key (paste the public key above)."
  exit 0
fi

echo "[deploy-key] Registering deploy key via GitHub API"
API_BASE="https://api.${GITHUB_HOST}"
DATA=$(jq -n --arg title "$TITLE" --arg key "$(cat "$PUB")" '{title:$title, key:$key, read_only:true}')

HTTP_CODE=$(curl -sS -o /tmp/deploy_key_resp.json -w "%{http_code}" \
  -H "Authorization: token ${GITHUB_PAT}" \
  -H "Accept: application/vnd.github+json" \
  -X POST "${API_BASE}/repos/${OWNER}/${REPO}/keys" \
  -d "$DATA") || true

if [[ "$HTTP_CODE" == "201" ]]; then
  echo "[deploy-key] Deploy key registered successfully."
else
  echo "[deploy-key] Failed to register deploy key (HTTP $HTTP_CODE). Response:"
  cat /tmp/deploy_key_resp.json
  echo
  echo "Make sure the token has permissions to administer the repository (Repo admin), and the OWNER/REPO are correct."
  exit 1
fi

echo "[deploy-key] Done. Configure git to use this key, for example:"
echo "  GIT_SSH_COMMAND='ssh -i $KEYFILE' git clone git@${GITHUB_HOST}:${OWNER}/${REPO}.git"

