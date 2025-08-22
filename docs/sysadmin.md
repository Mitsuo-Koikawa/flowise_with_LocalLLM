システム管理者向けマニュアル（Kansabako / Flowise）
===============================================

概要
----
本マニュアルは、オンプレミス環境で運用する Flowise（Docker）と、Nginx リバースプロキシ（Basic 認証）および管理 UI（ユーザー/管理者管理）を安全に維持するための手引きです。mDNS によるローカルドメイン `kansabako.local` の広告についても記載します。

構成要素
------
- Flowise（Docker Compose, ポート 3000 → ホスト 3000 に公開）
- Nginx（ホスト, ポート 80 公開, `/` → Flowise へプロキシ, `/admin/` → 管理 UI）
- 管理 UI（Python/WSGI, `127.0.0.1:8081` で待受, Basic 認証は Nginx）
- 認証情報（htpasswd）
  - 一般ユーザー: `/etc/kansabako-auth/users.htpasswd`
  - 管理者: `/etc/kansabako-auth/admins.htpasswd`
- mDNS 広告（Avahi in Docker, `kansabako.local:80` を広告）

初期セットアップ（要 root）
-----------------------
1) 依存パッケージ
```
apt-get update && apt-get install -y nginx python3
```
2) インストールスクリプト実行（リポジトリ直下で）
```
sudo bash scripts/install_nginx_and_auth.sh
```
3) 管理者作成
```
sudo /usr/bin/python3 /opt/kansabako-useradmin/app.py --add-admin admin <password>
```
4) 動作確認
- 管理: http://kansabako.local/admin/
- 本体: http://kansabako.local/

運用コマンド
----------
- Nginx
  - 起動/停止/再読み込み: `systemctl start|stop|reload nginx`
  - 設定テスト: `nginx -t`
- 管理 UI サービス
  - ステータス: `systemctl status kansabako-useradmin.service`
  - 再起動: `systemctl restart kansabako-useradmin.service`
- Flowise（Docker Compose 経由）
  - 起動/停止: `docker compose up -d` / `docker compose down`
  - ログ: `docker compose logs -f flowise`

ユーザー/管理者の管理
----------------
基本は `/admin/` の UI から追加・削除できます。CLI で直接操作する場合:
- 一般ユーザー追加/更新
```
sudo /usr/bin/python3 /opt/kansabako-useradmin/app.py --add-user <user> <pass>
```
- 管理者追加/更新
```
sudo /usr/bin/python3 /opt/kansabako-useradmin/app.py --add-admin <user> <pass>
```

セキュリティ指針
-------------
- 認証ファイル権限
  - `/etc/kansabako-auth` は 750, `*.htpasswd` は 640 を推奨。
- パスワード強度
  - 十分な長さと複雑性を確保。定期的な変更ルールを運用側で定めてください。
- 管理 UI の到達制御
  - 社内からのみアクセス可能なネットワーク・ファイアウォール構成にしてください。
- HTTPS 化（任意）
  - 社内 CA もしくは自己署名証明書で Nginx を 443/TLS 化できます。`server` ブロックを追加し `ssl_certificate` 等を設定してください。
- 監査
  - Nginx アクセスログや `journalctl -u kansabako-useradmin` を定期監査。

バックアップ
--------
- 認証情報: `/etc/kansabako-auth/*.htpasswd`
- Flowise データ: Docker ボリューム `flowise_data`（`/var/lib/docker/volumes/flowise_flowise_data/_data` など）
- Nginx 設定: `/etc/nginx/conf.d/flowise.conf`
- 管理 UI: `/opt/kansabako-useradmin/`

障害対応（よくある事象）
-------------------
- 80番にアクセスできない
  - ファイアウォール（ufw, firewalld, セキュリティ機器）で 80/TCP を許可
  - `systemctl status nginx` / `nginx -t` で構文と起動状況を確認
- `/admin/` が表示されない
  - `systemctl status kansabako-useradmin` でポート 8081 の常駐確認
  - Nginx の `/admin/` ロケーションの `proxy_pass` が `http://127.0.0.1:8081/` か確認
- 認証が通らない
  - 対象の htpasswd が正しいか（一般ユーザー: users.htpasswd、管理者: admins.htpasswd）
  - 末尾の空白や全角文字の混入に注意
- `kansabako.local` が解決できない
  - mDNS（UDP 5353）を許可、クライアントが `.local` 解決対応か確認（Win10/11, macOS, Linux）
  - ネットワークでマルチキャストが抑止されている場合は、社内 DNS に A レコードを作成

設定ファイルの所在
--------------
- Nginx サイト: `/etc/nginx/conf.d/flowise.conf`
- 認証: `/etc/kansabako-auth/users.htpasswd`, `/etc/kansabako-auth/admins.htpasswd`
- 管理 UI: `/opt/kansabako-useradmin/app.py`（systemd で 127.0.0.1:8081）
- mDNS（Docker）: `docker-compose.yml` の `mdns` サービス（`SERVICE_PORT=80`）

更新とリリース
-----------
- Flowise イメージの更新は `docker compose pull && docker compose up -d` で反映
- 設定変更（Nginx/管理 UI スクリプト）反映: `systemctl reload nginx` / `systemctl restart kansabako-useradmin`

拡張（任意）
---------
- HTTPS/TLS 終端（Let's Encrypt もしくは社内 CA）
- 監査ログ転送（syslog, SIEM 連携）
- 二要素認証（Reverse Proxy 前段に IDP を置くなど、現状の「オンプレ完結」の要件と相談）

