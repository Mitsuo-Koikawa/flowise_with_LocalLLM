#!/usr/bin/env python3
import base64
import hashlib
import os
import random
import re
import string
import sys
import threading
from functools import partial
from http import HTTPStatus
from io import BytesIO
from urllib.parse import parse_qs
from wsgiref.simple_server import make_server, WSGIServer, WSGIRequestHandler

try:
    import fcntl  # type: ignore
except Exception:  # pragma: no cover
    fcntl = None


USERS_FILE = os.environ.get("USERS_FILE", "/etc/kansabako-auth/users.htpasswd")
ADMINS_FILE = os.environ.get("ADMINS_FILE", "/etc/kansabako-auth/admins.htpasswd")
LISTEN_HOST = os.environ.get("USERADMIN_HOST", "127.0.0.1")
LISTEN_PORT = int(os.environ.get("USERADMIN_PORT", "8081"))


def _apr1_md5(password: str, salt: str = None) -> str:
    # Apache APR1-MD5 implementation (compatible with htpasswd -m)
    # Adapted to pure Python from public domain implementations.
    if salt is None:
        salt = ''.join(random.choice(string.ascii_letters + string.digits) for _ in range(8))
    salt = salt[:8]

    pw = password.encode('utf-8')
    salt_b = salt.encode('utf-8')
    magic = b"$apr1$"

    m = hashlib.md5()
    m.update(pw + magic + salt_b)

    mixin = hashlib.md5(pw + salt_b + pw).digest()
    for i in range(len(pw)):
        m.update(mixin[i % 16:i % 16 + 1])

    i = len(pw)
    while i:
        if i & 1:
            m.update(b"\x00")
        else:
            m.update(pw[:1])
        i >>= 1

    final = m.digest()

    for i in range(1000):
        md = hashlib.md5()
        if i & 1:
            md.update(pw)
        else:
            md.update(final)
        if i % 3:
            md.update(salt_b)
        if i % 7:
            md.update(pw)
        if i & 1:
            md.update(final)
        else:
            md.update(pw)
        final = md.digest()

    itoa64 = b"./0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"

    def _to64(v: int, n: int) -> bytes:
        out = b""
        while n > 0:
            out += itoa64[v & 0x3f: (v & 0x3f) + 1]
            v >>= 6
            n -= 1
        return out

    l = [
        (final[0] << 16) | (final[6] << 8) | final[12],
        (final[1] << 16) | (final[7] << 8) | final[13],
        (final[2] << 16) | (final[8] << 8) | final[14],
        (final[3] << 16) | (final[9] << 8) | final[15],
        (final[4] << 16) | (final[10] << 8) | final[5],
        final[11],
    ]

    out = magic + salt_b + b"$"
    out += _to64(l[0], 4)
    out += _to64(l[1], 4)
    out += _to64(l[2], 4)
    out += _to64(l[3], 4)
    out += _to64(l[4], 4)
    out += _to64(l[5], 2)
    return out.decode('ascii')


def ensure_files():
    for path in (USERS_FILE, ADMINS_FILE):
        d = os.path.dirname(path)
        os.makedirs(d, exist_ok=True)
        if not os.path.exists(path):
            with open(path, 'w'):
                pass
            os.chmod(path, 0o640)


def _lock_file(f):
    if fcntl:
        fcntl.flock(f.fileno(), fcntl.LOCK_EX)


def read_htpasswd(path: str) -> dict:
    users = {}
    if not os.path.exists(path):
        return users
    with open(path, 'r', encoding='utf-8', errors='ignore') as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith('#'):
                continue
            if ':' in line:
                u, h = line.split(':', 1)
                users[u] = h
    return users


def write_htpasswd(path: str, users: dict):
    d = os.path.dirname(path)
    os.makedirs(d, exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, 'w', encoding='utf-8') as f:
        _lock_file(f)
        for u, h in users.items():
            f.write(f"{u}:{h}\n")
    os.replace(tmp, path)


def add_or_update_user(path: str, username: str, password: str):
    users = read_htpasswd(path)
    users[username] = _apr1_md5(password)
    write_htpasswd(path, users)


def remove_user(path: str, username: str):
    users = read_htpasswd(path)
    if username in users:
        del users[username]
        write_htpasswd(path, users)


def render_html(users: dict, admins: dict, message: str = "") -> bytes:
    def esc(s: str) -> str:
        return (
            s.replace("&", "&amp;")
             .replace("<", "&lt;")
             .replace(">", "&gt;")
             .replace('"', "&quot;")
        )

    users_list = ''.join(f"<li>{esc(u)}</li>" for u in sorted(users.keys()))
    admins_list = ''.join(f"<li>{esc(u)}</li>" for u in sorted(admins.keys()))

    html = f"""
<!doctype html>
<html lang=ja>
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Kansabako 管理</title>
  <style>
    body {{ font-family: system-ui, -apple-system, Segoe UI, sans-serif; margin: 2rem; }}
    h1 {{ margin-top: 0; }}
    form {{ margin: 1rem 0; }}
    input, button {{ padding: .4rem .6rem; }}
    .grid {{ display: grid; grid-template-columns: 1fr 1fr; gap: 2rem; }}
    .msg {{ color: #0a7; margin: .5rem 0; }}
    .error {{ color: #b00; }}
    .card {{ border: 1px solid #ddd; padding: 1rem; border-radius: .4rem; }}
    ul {{ margin: .3rem 0 .6rem 1.2rem; }}
  </style>
  <meta http-equiv="Content-Security-Policy" content="default-src 'self'; style-src 'unsafe-inline'">
</head>
<body>
  <h1>Kansabako 管理</h1>
  <p>このページは管理者のみアクセス可能です（Nginx Basic 認証）。</p>
  <p><a href="/manual" rel="noopener">システム管理者向けマニュアル</a>（別タブ推奨）</p>
  {f'<div class="msg">{esc(message)}</div>' if message else ''}
  <div class="grid">
    <div class="card">
      <h2>一般ユーザー</h2>
      <ul>{users_list or '<li>(なし)</li>'}</ul>
      <form method="post" action="/add_user">
        <input name="username" placeholder="username" required />
        <input name="password" placeholder="password" type="password" required />
        <button type="submit">追加/更新</button>
      </form>
      <form method="post" action="/delete_user">
        <input name="username" placeholder="username" required />
        <button type="submit">削除</button>
      </form>
    </div>
    <div class="card">
      <h2>管理者</h2>
      <ul>{admins_list or '<li>(なし)</li>'}</ul>
      <form method="post" action="/add_admin">
        <input name="username" placeholder="username" required />
        <input name="password" placeholder="password" type="password" required />
        <button type="submit">追加/更新</button>
      </form>
      <form method="post" action="/delete_admin">
        <input name="username" placeholder="username" required />
        <button type="submit">削除</button>
      </form>
    </div>
  </div>
  <hr />
  <p>Flowise: <a href="/" rel="noopener">トップへ</a></p>
</body>
</html>
"""
    return html.encode('utf-8')


def render_manual() -> bytes:
    # 簡易 Markdown → HTML 変換（必要最低限）
    manual_path_candidates = [
        os.environ.get('SYSADMIN_MANUAL', ''),
        os.path.join(os.path.dirname(__file__), 'sysadmin.md'),
        '/opt/kansabako-useradmin/sysadmin.md',
    ]
    md = None
    for p in manual_path_candidates:
        if p and os.path.exists(p):
            with open(p, 'r', encoding='utf-8') as f:
                md = f.read()
            break
    if md is None:
        md = "# システム管理者向けマニュアル\n\n手順書が見つかりません。設置場所を確認してください。"

    def esc(s: str) -> str:
        return (
            s.replace("&", "&amp;")
             .replace("<", "&lt;")
             .replace(">", "&gt;")
        )

    lines = md.splitlines()
    html_lines = [
        "<!doctype html>",
        "<html lang=ja><head><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'>",
        "<title>システム管理者向けマニュアル</title>",
        "<style>body{font-family:system-ui,-apple-system,Segoe UI,sans-serif;margin:2rem;line-height:1.6} pre,code{font-family:ui-monospace,Menlo,Consolas,monospace} pre{background:#f6f8fa;padding:1rem;overflow:auto} h1,h2,h3{margin-top:1.2rem} ul{margin-left:1.4rem} a{color:#06c}</style>",
        "</head><body>",
        "<p><a href='/admin/'>← 管理ページに戻る</a></p>",
    ]

    in_list = False
    in_code = False
    for raw in lines:
        line = raw.rstrip('\n')
        if line.startswith("```"):
            if in_code:
                html_lines.append("</pre>")
                in_code = False
            else:
                html_lines.append("<pre>")
                in_code = True
            continue
        if in_code:
            html_lines.append(esc(line))
            continue
        if line.startswith('# '):
            if in_list:
                html_lines.append("</ul>")
                in_list = False
            html_lines.append(f"<h1>{esc(line[2:].strip())}</h1>")
        elif line.startswith('## '):
            if in_list:
                html_lines.append("</ul>")
                in_list = False
            html_lines.append(f"<h2>{esc(line[3:].strip())}</h2>")
        elif line.startswith('### '):
            if in_list:
                html_lines.append("</ul>")
                in_list = False
            html_lines.append(f"<h3>{esc(line[4:].strip())}</h3>")
        elif line.startswith('- '):
            if not in_list:
                html_lines.append("<ul>")
                in_list = True
            html_lines.append(f"<li>{esc(line[2:].strip())}</li>")
        elif line.strip() == '':
            if in_list:
                html_lines.append("</ul>")
                in_list = False
            html_lines.append("<p></p>")
        else:
            if in_list:
                html_lines.append("</ul>")
                in_list = False
            html_lines.append(f"<p>{esc(line)}</p>")
    if in_list:
        html_lines.append("</ul>")
    if in_code:
        html_lines.append("</pre>")
    html_lines.append("</body></html>")
    return "\n".join(html_lines).encode('utf-8')


def parse_form(environ) -> dict:
    try:
        size = int(environ.get('CONTENT_LENGTH', '0') or '0')
    except Exception:
        size = 0
    body = environ['wsgi.input'].read(size) if size > 0 else b''
    ctype = environ.get('CONTENT_TYPE', '')
    if 'application/x-www-form-urlencoded' in ctype:
        params = parse_qs(body.decode('utf-8'), keep_blank_values=True)
        return {k: v[0] if v else '' for k, v in params.items()}
    return {}


def app(environ, start_response):
    ensure_files()
    path = environ.get('PATH_INFO', '/')
    method = environ.get('REQUEST_METHOD', 'GET').upper()

    users = read_htpasswd(USERS_FILE)
    admins = read_htpasswd(ADMINS_FILE)

    def respond(status: HTTPStatus, body: bytes, headers=None):
        h = [('Content-Type', 'text/html; charset=utf-8'), ('Content-Length', str(len(body)))]
        if headers:
            h.extend(headers)
        start_response(f"{status.value} {status.phrase}", h)
        return [body]

    if method == 'GET' and path in ('/', '/index.html'):
        return respond(HTTPStatus.OK, render_html(users, admins))
    if method == 'GET' and path == '/manual':
        return respond(HTTPStatus.OK, render_manual())

    if method == 'POST' and path in ('/add_user', '/delete_user', '/add_admin', '/delete_admin'):
        form = parse_form(environ)
        username = (form.get('username') or '').strip()
        password = (form.get('password') or '').strip()

        if not re.match(r'^[A-Za-z0-9_.-]{1,64}$', username or ''):
            return respond(HTTPStatus.BAD_REQUEST, render_html(users, admins, message='無効なユーザー名です'))

        if path in ('/add_user', '/add_admin') and not password:
            return respond(HTTPStatus.BAD_REQUEST, render_html(users, admins, message='パスワードが必要です'))

        if path == '/add_user':
            add_or_update_user(USERS_FILE, username, password)
            users = read_htpasswd(USERS_FILE)
            return respond(HTTPStatus.OK, render_html(users, admins, message=f'ユーザー {username} を追加/更新しました'))
        elif path == '/delete_user':
            remove_user(USERS_FILE, username)
            users = read_htpasswd(USERS_FILE)
            return respond(HTTPStatus.OK, render_html(users, admins, message=f'ユーザー {username} を削除しました'))
        elif path == '/add_admin':
            add_or_update_user(ADMINS_FILE, username, password)
            admins = read_htpasswd(ADMINS_FILE)
            return respond(HTTPStatus.OK, render_html(users, admins, message=f'管理者 {username} を追加/更新しました'))
        elif path == '/delete_admin':
            remove_user(ADMINS_FILE, username)
            admins = read_htpasswd(ADMINS_FILE)
            return respond(HTTPStatus.OK, render_html(users, admins, message=f'管理者 {username} を削除しました'))

    return respond(HTTPStatus.NOT_FOUND, b"Not Found")


def main():
    if len(sys.argv) > 1:
        # Simple CLI helpers
        if sys.argv[1] == '--add-user' and len(sys.argv) >= 4:
            ensure_files()
            add_or_update_user(USERS_FILE, sys.argv[2], sys.argv[3])
            print(f"Added/updated user {sys.argv[2]} in {USERS_FILE}")
            return
        if sys.argv[1] == '--add-admin' and len(sys.argv) >= 4:
            ensure_files()
            add_or_update_user(ADMINS_FILE, sys.argv[2], sys.argv[3])
            print(f"Added/updated admin {sys.argv[2]} in {ADMINS_FILE}")
            return

    httpd = make_server(LISTEN_HOST, LISTEN_PORT, app)
    print(f"UserAdmin listening on http://{LISTEN_HOST}:{LISTEN_PORT}")
    httpd.serve_forever()


if __name__ == '__main__':
    main()
