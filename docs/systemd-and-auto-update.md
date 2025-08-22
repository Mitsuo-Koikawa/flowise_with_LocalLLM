Flowise の systemd サービス化と自動更新
=====================================

概要
----
- Docker Compose で動く Flowise を `systemctl` で制御できるようにします。
- GitHub Private リポジトリを原本とし、オンプレ環境は定期 Pull により自動更新します（pull ベース）。

インストール前提（新人向けチェックリスト）
--------------
- OS: systemd が使える Linux（Ubuntu, Debian など）
- 必要コマンド: `docker`, `docker compose`（v2）, `git`
- リポジトリ: GitHub の Private リポジトリ（SSH で pull する）
  - 推奨: Deploy Key（読み取り専用）を使う
  - 各オンプレサーバーに秘密鍵を置き、`known_hosts` に github.com を登録

ディレクトリとユーザー
--------------------
- 既定の作業ディレクトリ: `/opt/flowise`
- 実行ユーザー: `flowise`（システムユーザー、ログイン不可）

セットアップ手順（簡単）
--------------
1) オンプレに原本リポジトリをクローン（SSH 推奨）
```
sudo mkdir -p /opt/flowise
sudo chown -R $USER:$USER /opt/flowise
git clone git@github.com:Mitsuo-Koikawa/flowise_with_LocalLLM.git /opt/flowise
cd /opt/flowise
```

2) 環境ファイルを準備（UI ログインを設定可能）
```
cp .env.example .env
# 必要に応じて FLOWISE_USERNAME/PASSWORD を設定
```

3) Deploy Key を作成（自動更新用、推奨）
```
# キー作成＋API自動登録（トークンがあれば）
./scripts/setup_deploy_key.sh -o Mitsuo-Koikawa -r flowise_with_LocalLLM -t <GitHubトークン> -n "<サーバー名>"
# またはキー作成のみ（公開鍵をGitHubに手動登録）
./scripts/setup_deploy_key.sh -o Mitsuo-Koikawa -r flowise_with_LocalLLM
```

4) systemd ユニットのインストール（まだクローンしていない場合は -R を指定）
```
sudo ./scripts/install_systemd.sh -d /opt/flowise -u flowise -b main -R git@github.com:Mitsuo-Koikawa/flowise_with_LocalLLM.git
```

これにより:
- `/etc/systemd/system/flowise.service` が配置され、`docker compose up` を前面で実行（systemd が監視）
- `/etc/systemd/system/flowise-auto-update.service`（oneshot）と `flowise-auto-update.timer`（5 分間隔）が配置
- `/etc/default/flowise` に下記が書き出されます
  - `WORKDIR=/opt/flowise`, `BRANCH=main`, `REMOTE=origin`, `COMPOSE_CMD=/usr/bin/docker compose`, `PULL_IMAGES=true`

主要コマンド
----------
- 起動/停止: `sudo systemctl start|stop flowise`
- 状態/ログ: `sudo systemctl status flowise` / `journalctl -u flowise -f`
- 自動更新: `sudo systemctl list-timers | grep flowise`（タイマー確認）
- 即時更新: `sudo systemctl start flowise-auto-update.service`

自動更新の仕組み
--------------
- `flowise-auto-update.timer` → 5 分ごとに `flowise-auto-update.service` を起動
- `scripts/update_flowise.sh` が以下を実行:
  1. `git fetch --prune origin`
  2. `origin/<BRANCH>` と `HEAD` の差分を比較
  3. 差分があれば `git reset --hard origin/<BRANCH>` で同期
  4. `docker compose pull`（必要に応じて）と `docker compose up -d` で反映

リポジトリの認証（SSH）
---------------------
- 各サーバーに Deploy Key を配置し、`/opt/flowise` の `.git/config` を `git@github.com:Mitsuo-Koikawa/flowise_with_LocalLLM.git` に設定
- 例: `sudo -u flowise ssh-keygen -t ed25519 -f /home/flowise/.ssh/id_ed25519 -N ''`
- GitHub の該当リポジトリ Settings → Deploy keys に公開鍵を登録（Allow write off）
- `sudo -u flowise ssh -T git@github.com` で疎通確認（初回は known_hosts 登録）

アップデートポリシーの調整
-----------------------
- 間隔変更: `systemd/flowise-auto-update.timer` の `OnUnitActiveSec` を編集
- イメージ Pull 無効化: `/etc/default/flowise` の `PULL_IMAGES=false`
- ブランチ変更: `/etc/default/flowise` の `BRANCH=main` を変更

ロールバックと安全性
------------------
- `git reset --hard origin/<BRANCH>` を採用しているため、未コミット変更は保持されません
- ローカル編集を許容する場合は `update_flowise.sh` の挙動（stash→rebase など）に変更してください

トラブルシュート
--------------
- `flowise` サービスが即終了する: `docker compose` が見つからない → `/usr/bin/docker compose` のパス確認
- LM Studio に接続不可: `OpenAI Base Path` が `http://host.docker.internal:1234/v1` になっているか確認
- 自動更新されない: `journalctl -u flowise-auto-update -r` で実行ログ確認、SSH 認証やブランチ設定を見直し

Nginx（80番公開）との併用
----------------------
- `docs/sysadmin.md` の手順でホスト側に Nginx を導入すると、`http://kansabako.local/` でポート番号なしアクセスと Basic 認証が使えます。
- 反映手順の目安:
  - 設定変更後の再読み込み: `sudo systemctl reload nginx`
  - 管理 UI（/admin/）の再起動: `sudo systemctl restart kansabako-useradmin`
