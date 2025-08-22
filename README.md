Flowise × LM Studio (On-Prem)
=============================

目的
----
- 既存の n8n ワークフロー（`/webhook/lmstudio-chatbot` → LM Studio の OpenAI 互換 API）を、Flowise ベースの構成に置き換えます。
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
- 目的: n8n の `lmstudio-chatbot.json` と同等の「System + History + User Message → LM Studio(ChatCompletions) → 応答」を実装。

- 推奨ノード構成（例）:
  - Text Input（名前: `message`）: リクエスト本文のメッセージ
  - Text Input（任意, `system`）: システムプロンプト
  - Memory（Conversation Buffer など）: 履歴保持が必要なら追加
  - OpenAI Chat（LLM）:
    - OpenAI Base Path: `http://host.docker.internal:1234/v1`
    - OpenAI API Key: 任意文字（LM Studio は通常キー不要。空不可の場合は `lm-studio` など）
    - Model: LM Studio でロードしたモデル名（例: `local-model`）
    - Temperature / Max Tokens などは n8n と同値に設定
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

互換エンドポイント（任意）
------------------------
- 既存クライアントが `POST /webhook/lmstudio-chatbot` に依存している場合は、以下のいずれかで吸収できます:
  - リバースプロキシ（Nginx/Caddy 等）で `/webhook/lmstudio-chatbot` → Flowise の `/api/v1/prediction/{chatflowId}` へ転送
  - もしくは軽量ゲートウェイ（Node/Express）を別コンテナで用意し、同様に転送

メモ/注意点
----------
- Linux で Docker からホストの LM Studio に接続するには、本 compose に含む `extra_hosts: host.docker.internal:host-gateway` が必要です。
- Flowise の LLM ノードでは、`OpenAI Base Path` に `http://host.docker.internal:1234/v1` を設定してください。
- LM Studio はモデル読込後でないと応答が来ない場合があります。応答がない/遅い場合はモデル稼働状態や `max_tokens`/`temperature` を見直してください。

移行の観点（n8n → Flowise）
---------------------------
- n8n Webhook（POST）: Flowise ではチャットフローの REST エンドポイントを利用
- Function ノードのロジック: Flowise では Prompt Template + LLM 設定で置換（必要に応じて Code/Function ノードも利用可）
- LM Studio 呼び出し: OpenAI 互換（`/v1/chat/completions`）→ Flowise LLM ノードの Base Path で同等化

運用
----
- 起動: `docker compose up -d`
- 停止: `docker compose down`
- データ永続化: `flowise_data` ボリューム

systemd での運用と自動更新
------------------------
- 本リポジトリには、`systemd/flowise.service` と自動更新用の `flowise-auto-update.(service|timer)`、ならびに関連スクリプトを含みます。
- 導入手順と Private リポジトリでの運用詳細は `docs/systemd-and-auto-update.md` を参照してください。

新人向けガイド
------------
- はじめてセットアップする場合は、画像なし・手順重視の入門ガイド `docs/beginner-setup.md` をご利用ください。
