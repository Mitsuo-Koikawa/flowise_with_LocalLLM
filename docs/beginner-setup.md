はじめての Flowise × LM Studio（オンプレ）
====================================

対象読者: 今年 IT を始めた新人エンジニア向け。手順通りに進めれば動作します。

ゴール
----
- Flowise を Docker で動かし、LM Studio（ホストPC）のモデルに接続します。
- `systemctl` で起動/停止でき、自動更新（Git Pull）も有効にします。

1. 準備（インストール）
--------------------
- Linux にログイン（管理者権限があるユーザーで実施）。
- Docker をインストール（公式手順）。
- `docker compose` が使えることを確認:
  - `docker compose version`
- Git をインストール:
  - `git --version`

2. LM Studio をホストで起動
-------------------------
- Windows などホスト OS で LM Studio を起動し、モデルをロードします。
- 「OpenAI 互換サーバー」を有効にし、URL を確認（例: `http://localhost:1234/v1`）。

3. リポジトリをクローン（flowise_with_LocalLLM を参照元に）
--------------------
```
sudo mkdir -p /opt/flowise
sudo chown -R $USER:$USER /opt/flowise
git clone git@github.com:Mitsuo-Koikawa/flowise_with_LocalLLM.git /opt/flowise
cd /opt/flowise
```

4. Flowise の環境設定
------------------
```
cp .env.example .env
# 必要なら Flowise のログイン用ユーザー/パスワードを設定
```

5. Deploy Key（自動更新用、推奨）
-----------------------------
- GitHub の Private リポジトリから自動で pull するための鍵を作ります。
```
# (A) キー作成のみ（手動登録する場合）
./scripts/setup_deploy_key.sh -o Mitsuo-Koikawa -r flowise_with_LocalLLM

# (B) キー作成＋APIで自動登録（リポジトリ管理権限のトークンが必要）
./scripts/setup_deploy_key.sh -o Mitsuo-Koikawa -r flowise_with_LocalLLM -t <GitHubトークン> -n "<サーバー名など>"
```
- うまくいかない場合は、GitHub のリポジトリ画面 → Settings → Deploy keys から公開鍵を貼り付けて登録してください（Read-onlyでOK）。

6. systemd に登録（自動起動＋自動更新）
-------------------------------
```
sudo ./scripts/install_systemd.sh -d /opt/flowise -u flowise -b main -R git@github.com:Mitsuo-Koikawa/flowise_with_LocalLLM.git
```
- これで以下が有効になります:
  - `flowise.service`: Flowise を起動/停止
  - `flowise-auto-update.timer`: 5分ごとに Git Pull と反映

7. 動作確認
----------
```
sudo systemctl status flowise
journalctl -u flowise -f   # ログを見る
```
- ブラウザで `http://<サーバーIP>:3000` を開きます（Flowise UI）。
- LLM ノードの設定で `OpenAI Base Path` に `http://host.docker.internal:1234/v1` を入力します。
- プロンプトテンプレートと接続して、チャットが動くかテストします。

8. API で呼び出す
----------------
```
curl -X POST \
  http://<サーバーIP>:3000/api/v1/prediction/<chatflowId> \
  -H 'Content-Type: application/json' \
  -d '{"question":"こんにちは"}'
```

9. よくあるエラーと直し方
----------------------
- Flowise に入れない: サーバーIP:3000 にアクセスしているか確認。ファイアウォールも確認。
- 返答が遅い/ない: LM Studio でモデルがロード済みか確認。`maxTokens` を小さめに。
- 接続エラー: LLM の `OpenAI Base Path` が `http://host.docker.internal:1234/v1` になっているか確認。
- 自動更新しない: `sudo systemctl start flowise-auto-update.service` を実行してログ確認。

10. 停止/再起動の方法
-------------------
```
sudo systemctl stop flowise
sudo systemctl start flowise
sudo systemctl restart flowise
```

補足
----
- `host.docker.internal` はコンテナからホストの LM Studio に繋ぐための特別な名前です。`docker-compose.yml` に設定済みです。
- 詳細な運用やトラブルシュートは `docs/systemd-and-auto-update.md` を参照してください。

補足（80番公開とユーザー認証）
---------------------------
- 社内から `http://kansabako.local/` でアクセスしたい場合は、ホスト上に Nginx を導入し 80→3000 のリバースプロキシと Basic 認証を設定します。
- 手順（root 権限）:
  1) `sudo apt-get install -y nginx python3`
  2) `sudo bash scripts/install_nginx_and_auth.sh`
  3) 管理者作成: `sudo python3 /opt/kansabako-useradmin/app.py --add-admin admin <password>`
- 以後:
  - 一般ユーザー: `http://kansabako.local/`（Basic 認証）
  - 管理 UI: `http://kansabako.local/admin/`（管理者のみ）
  - マニュアル: 管理ページの「システム管理者向けマニュアル」か `docs/sysadmin.md`
