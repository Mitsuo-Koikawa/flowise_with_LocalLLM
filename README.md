Flowise × LM Studio (On-Prem)
=============================

目的
----
- Flowise をベースに、LM Studio の OpenAI 互換 API を呼び出すチャット構成を提供します。
- クラウドは使わず、オンプレミス（Hyper-V 上の最小 Linux + Docker）で動作させます。

構成概要
--------
- `docker-compose.yml` で Flowise を起動（データはボリューム永続化）。
- LM Studio はホスト OS 側で OpenAI 互換サーバーを起動（例: `http://localhost:1234/v1`）。
- コンテナからホスト上の LM Studio にアクセスするため、`host.docker.internal` を `host-gateway` に解決。

前提
----
- ホスト上で LM Studio の OpenAI 互換サーバーが稼働中（例: ポート `1234`）。
- Docker / Docker Compose が利用可能。

セットアップ（最短手順）
------------------------
1) 環境ファイル
- `.env.example` を `.env` にコピーし、必要なら UI ログイン（`FLOWISE_USERNAME/PASSWORD`）を設定。

2) 起動
- `docker compose up -d`
- Flowise UI: `http://<サーバーIP>:3000`

3) Flowise でチャットフロー作成（UI）
- 目的: 「System + History + User Message → LM Studio(ChatCompletions) → 応答」を実装。

- 推奨ノード構成（例）:
  - Text Input（名前: `message`）: リクエスト本文のメッセージ
  - Text Input（任意, `system`）: システムプロンプト
  - Memory（Conversation Buffer など）: 履歴保持が必要なら追加
  - OpenAI Chat（LLM）:
    - OpenAI Base Path: `http://host.docker.internal:1234/v1`
  - OpenAI API Key: 任意文字（LM Studio は通常キー不要。空不可の場合は `lm-studio` など）
  - Model: LM Studio でロードしたモデル名（例: `local-model`）
    - Temperature / Max Tokens などは要件に応じて設定
  - Prompt Template: `system` と `message`（+必要なら `history`）をテンプレートとして束ね、LLM に接続

- UI で保存すると、フロー固有の ID が付与され、REST API が有効になります。

4) REST API（Flowise 標準）
- エンドポイント: `POST /api/v1/prediction/{chatflowId}`
- 例:
```
curl -X POST \
  http://<サーバーIP>:3000/api/v1/prediction/<chatflowId> \
  -H 'Content-Type: application/json' \
  -d '{
    "question": "こんにちは！",
    "overrideConfig": {
      "temperature": 0.7,
      "maxTokens": 512
    },
    "metadata": {
      "system": "あなたは丁寧なアシスタントです"
    }
  }'
```

メモ/注意点
----------
- Linux で Docker からホストの LM Studio に接続するには、本 compose に含む `extra_hosts: host.docker.internal:host-gateway` が必要です。
- Flowise の LLM ノードでは、`OpenAI Base Path` に `http://host.docker.internal:1234/v1` を設定してください。
- LM Studio はモデル読込後でないと応答が来ない場合があります。応答がない/遅い場合はモデル稼働状態や `max_tokens`/`temperature` を見直してください。

運用
----
- 起動: `docker compose up -d`
- 停止: `docker compose down`
- データ永続化: `flowise_data` ボリューム

ローカルドメイン（kansabako.local）
------------------------------
- 同一ネットワーク内の PC から、自動で `kansabako.local` でアクセスできるよう、mDNS 広告用コンテナ（Avahi）を同梱しました。
- 仕組み: `mdns` コンテナがホストネットワーク上で mDNS を配信し、`kansabako.local` と HTTP サービス（`_http._tcp`, ポート `80`）を告知します。

前提/要件
- Docker ホストは Linux（`network_mode: host` を使用）。
- ホストのファイアウォールで UDP 5353（mDNS）と TCP 80（Nginx/HTTP）を許可。
- クライアントは mDNS 対応（Windows 10/11、macOS、ほとんどの Linux デスクトップ）。

使い方
1) 初回ビルドを含め起動: `docker compose up -d --build mdns flowise`
2) ブラウザで `http://kansabako.local/` にアクセス

オプション
- ポート番号を省略したい場合は、`docker-compose.yml` の `flowise.ports` を `"80:3000"` に変更してください（要: ホストの 80/TCP 開放）。その場合、`http://kansabako.local/` でアクセス可能です。

注意点
- Windows Server もしくは Windows コンテナ環境では `network_mode: host` が使えません。その場合はホスト OS 側で mDNS を有効化する（Linux なら Avahi を導入）か、社内 DNS に `kansabako.local → <サーバーIP>` の A レコードを追加してください。
- ネットワークでマルチキャストが制限されていると、`.local` の自動解決が働かないことがあります。その場合は DNS レコード追加を検討してください。

ポート80で公開（Nginx + Basic認証 + 管理UI）
---------------------------------------
本構成では、ホスト側に Nginx を systemd 管理で常駐させ、以下を実現します。
- `http://kansabako.local/` → Nginx(80) → Flowise(3000) へリバースプロキシ
- 一般ユーザー向け Basic 認証（`/etc/kansabako-auth/users.htpasswd`）
- 管理者向け UI（`/admin/`）と管理者認証（`/etc/kansabako-auth/admins.htpasswd`）
- 管理 UI から、ユーザー/管理者の追加・削除をオンプレミスで完結

セットアップ（root 権限でホスト上）
1) Nginx をインストール（Debian/Ubuntu 例）
   `sudo apt-get update && sudo apt-get install -y nginx python3`
2) 本リポジトリ直下で以下を実行
   `sudo bash scripts/install_nginx_and_auth.sh`
3) 初期管理者を作成（例: admin / パスワード任意）
   `sudo /usr/bin/python3 /opt/kansabako-useradmin/app.py --add-admin admin <password>`
4) アクセス確認
   - 管理 UI: `http://kansabako.local/admin/`（管理者の Basic 認証）
   - Flowise: `http://kansabako.local/`（一般ユーザーの Basic 認証）

配置/動作の詳細
- Nginx サイト設定: `/etc/nginx/conf.d/flowise.conf`（本リポジトリ `systemd/nginx/flowise.conf` を配置）
- 認証ファイル: `/etc/kansabako-auth/{users,admins}.htpasswd`
- 管理 UI（Python, 依存なし）: `/opt/kansabako-useradmin/app.py` を `kansabako-useradmin.service` で 127.0.0.1:8081 に常駐
- systemd ユニット: `/etc/systemd/system/kansabako-useradmin.service`
- Nginx は標準の `nginx.service` を利用（本スクリプトで有効化/再起動）

注意
- Flowise はホスト 3000/TCP で待受（compose で `3000:3000` マッピング）。Nginx は 80/TCP を外部公開。
- ファイアウォールにて 80/TCP と mDNS(UDP 5353) を許可。
- mDNS の広告はポート 80 を指すよう compose の `mdns` サービスを更新済みです。

関連ドキュメント
- システム管理者向けマニュアル: `docs/sysadmin.md`（管理 UI の「システム管理者向けマニュアル」からも参照可能）

systemd での運用と自動更新
------------------------
- 本リポジトリには、`systemd/flowise.service` と自動更新用の `flowise-auto-update.(service|timer)`、ならびに関連スクリプトを含みます。
- 導入手順と Private リポジトリでの運用詳細は `docs/systemd-and-auto-update.md` を参照してください。

新人向けガイド
------------
- はじめてセットアップする場合は、画像なし・手順重視の入門ガイド `docs/beginner-setup.md` をご利用ください。
