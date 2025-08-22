#!/usr/bin/env bash
set -euo pipefail

# This script prepares Nginx reverse proxy with local Basic Auth and
# installs the User Admin service to manage htpasswd files.
#
# Requirements (run as root):
# - Nginx installed: apt-get install -y nginx (or equivalent on your distro)
# - Python 3 available at /usr/bin/python3
# - Flowise reachable on http://127.0.0.1:3000 (via docker-compose mapping)

NGINX_SITE_SRC="$(dirname "$0")/../systemd/nginx/flowise.conf"
NGINX_SITE_DST="/etc/nginx/conf.d/flowise.conf"
AUTH_DIR="/etc/kansabako-auth"
USERADMIN_DST="/opt/kansabako-useradmin"
USERADMIN_SRC_DIR="$(dirname "$0")/useradmin"
USERADMIN_SERVICE_SRC="$(dirname "$0")/../systemd/kansabako-useradmin.service"
USERADMIN_SERVICE_DST="/etc/systemd/system/kansabako-useradmin.service"
SYSADMIN_MD_SRC="$(dirname "$0")/../docs/sysadmin.md"

echo "==> Creating auth directory: ${AUTH_DIR}"
mkdir -p "$AUTH_DIR"
chown root:www-data "$AUTH_DIR" || true
chmod 770 "$AUTH_DIR"

if [ ! -f "$AUTH_DIR/users.htpasswd" ]; then
  echo "==> Initializing users.htpasswd"
  touch "$AUTH_DIR/users.htpasswd"
  chown root:www-data "$AUTH_DIR/users.htpasswd" || true
  chmod 660 "$AUTH_DIR/users.htpasswd"
fi

if [ ! -f "$AUTH_DIR/admins.htpasswd" ]; then
  echo "==> Initializing admins.htpasswd"
  touch "$AUTH_DIR/admins.htpasswd"
  chown root:www-data "$AUTH_DIR/admins.htpasswd" || true
  chmod 660 "$AUTH_DIR/admins.htpasswd"
fi

echo "==> Deploying Nginx site config"
install -m 0644 "$NGINX_SITE_SRC" "$NGINX_SITE_DST"

echo "==> Deploying UserAdmin app to ${USERADMIN_DST}"
mkdir -p "$USERADMIN_DST"
install -m 0755 "$USERADMIN_SRC_DIR/app.py" "$USERADMIN_DST/app.py"
if [ -f "$SYSADMIN_MD_SRC" ]; then
  install -m 0644 "$SYSADMIN_MD_SRC" "$USERADMIN_DST/sysadmin.md"
fi

echo "==> Writing /etc/kansabako-auth/useradmin.env"
cat >"$AUTH_DIR/useradmin.env" <<EOF
USERS_FILE=${AUTH_DIR}/users.htpasswd
ADMINS_FILE=${AUTH_DIR}/admins.htpasswd
USERADMIN_HOST=127.0.0.1
USERADMIN_PORT=8081
EOF

echo "==> Installing systemd service"
install -m 0644 "$USERADMIN_SERVICE_SRC" "$USERADMIN_SERVICE_DST"
systemctl daemon-reload
systemctl enable --now kansabako-useradmin.service

echo "==> Testing Nginx config"
nginx -t

echo "==> Restarting Nginx"
systemctl enable nginx || true
systemctl restart nginx

cat <<'EON'

Setup complete.

Next steps:
1) Create an initial admin account (replace admin/password):
   sudo /usr/bin/python3 /opt/kansabako-useradmin/app.py --add-admin admin password

2) Access admin UI:
   http://kansabako.local/admin/
   Use the admin credentials you created.

3) Add general users via the admin UI, then access Flowise at:
   http://kansabako.local/

If Flowise runs on a different port or host, adjust proxy_pass in /etc/nginx/conf.d/flowise.conf
and reload Nginx: sudo systemctl reload nginx
EON
