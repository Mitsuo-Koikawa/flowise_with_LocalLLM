Flowise でのフロー作成手順（LM Studio 連携）
=========================================

目的
----
`/workflows/lmstudio-chatbot.json`（n8n）と同等の処理を Flowise で構成します。

前提
----
- Flowise が起動済み（UI: `http://<サーバーIP>:3000`）
- LM Studio の OpenAI 互換サーバー: `http://<ホストIP>:1234/v1`（Docker からは `http://host.docker.internal:1234/v1`）

作成ステップ
------------
1) 新規 Chatflow 作成
- 画面右上「New Chatflow」

2) 入力ノード（任意）
- Text Input（名前: `message`）: ユーザーからの入力文
- Text Input（任意, `system`）: システムメッセージ（なければ空で可）

3) メモリ（履歴を使う場合のみ）
- 「Conversation Buffer Memory」または「Summary Buffer Memory」を追加

4) プロンプトテンプレート
- 「Prompt Template」を配置し、以下のようなテンプレートにします（例）:

  System: {{system}}
  {{history}}
  User: {{message}}

- 入力に `system` / `message`（+ メモリを使うなら `history`）を接続

5) LLM ノード（OpenAI Chat）
- ノード: 「OpenAI Chat」
- OpenAI Base Path: `http://host.docker.internal:1234/v1`
- OpenAI API Key: 空不可の場合は `lm-studio` など任意文字
- Model: LM Studio でロード中のモデル名（例: `local-model`）
- Temperature / Max Tokens 等: n8n と同等に設定（例: 0.7 / 512）
- Prompt Template を LLM ノードの入力に接続

6) 出力
- LLM ノードの出力を「Chatflow」出力に接続
- 右上「Save」→ フロー ID が発行されます

API 呼び出し例
--------------
`POST /api/v1/prediction/{chatflowId}`

```
curl -X POST \
  http://<サーバーIP>:3000/api/v1/prediction/<chatflowId> \
  -H 'Content-Type: application/json' \
  -d '{
    "question": "こんにちは！",
    "overrideConfig": {"temperature": 0.7, "maxTokens": 512},
    "metadata": {"system": "あなたは丁寧なアシスタントです"}
  }'
```

互換パラメータの取り扱い
----------------------
- `temperature`, `max_tokens`, `top_p`, `presence_penalty`, `frequency_penalty` は Flowise では
  - フロー側の LLM ノードに固定値として設定するか
  - `overrideConfig` でリクエスト毎に上書き可能です（UI の「Settings」→ 「Expose Config」参照）。

既存エンドポイント互換（任意）
---------------------------
- もしクライアントを変更せず `POST /webhook/lmstudio-chatbot` を維持する場合は、
  - リバースプロキシで `/webhook/lmstudio-chatbot` → `/api/v1/prediction/{chatflowId}` へリライト
  - もしくは小さなゲートウェイ（Node/Express）を用意

