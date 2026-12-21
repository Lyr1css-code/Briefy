# Briefy AI Proxy (Cloudflare Worker)

Тонкий прокси, который позволяет приложению Briefy работать без
вшивания API-ключей в APK: ключи хранятся в секретах воркера.

## Деплой

```bash
cd worker
npm install -g wrangler   # или npx wrangler
wrangler login
wrangler deploy
```

## Секреты

Каждый провайдер включается своим ключом — настройте один или несколько:

```bash
wrangler secret put GEMINI_API_KEY       # gemini — текст и фото (Vision)
wrangler secret put OPENROUTER_API_KEY   # openrouter — текст и Vision-модели
wrangler secret put GROQ_API_KEY         # groq — быстрые текстовые модели
```

Модели по умолчанию можно переопределить переменными `GEMINI_MODEL`,
`OPENROUTER_MODEL`, `GROQ_MODEL` (см. `wrangler.toml`).

Устаревшие `OPENAI_API_KEY` / `OPENAI_BASE_URL` по-прежнему работают
для приложений до v1.2.0 (провайдер `openai`); если `OPENAI_BASE_URL`
не задан или указывает на OpenRouter, `OPENAI_API_KEY` используется и
как ключ `openrouter`.

## Использование в приложении

Соберите APK с адресом воркера:

```bash
flutter build apk --release \
  --dart-define=DEFAULT_PROXY_URL=https://briefy-proxy.<твой-subdomain>.workers.dev
```

В CI это переменная `vars.DEFAULT_PROXY_URL` / секрет
`DEFAULT_PROXY_URL` в workflow `build_apk.yml`.

## API воркера

`GET /` — список провайдеров и их доступность (без ключей):

```json
{ "providers": [ { "id": "gemini", "vision": true, "configured": true } ] }
```

`POST /` с JSON:

```json
{
  "provider": "gemini",
  "model": "gemini-2.5-flash",
  "body": { "...upstream request body...": "..." },
  "images": [ { "mimeType": "image/jpeg", "data": "<base64>" } ]
}
```

- `provider` — `gemini` (по умолчанию), `openrouter` или `groq`.
- `model` — необязательно, иначе модель по умолчанию для провайдера.
- `body` — в формате Gemini `generateContent` для `gemini` и OpenAI
  `chat/completions` для `openrouter`/`groq`.
- `images` — необязательно; `groq` фото не поддерживает
  (ответ `400`, `code: "VISION_UNSUPPORTED"`).

Ответ — тело апстрима с полями `provider_used` и `model_used`
(и заголовок `X-Provider-Used`). CORS разрешён (`*`).

Ошибки с подсказкой, на что переключиться (`alternatives` — провайдеры
с настроенными ключами, кроме текущего):

| Статус | `code` | Когда |
|---|---|---|
| `429` | `RATE_LIMIT` | у провайдера закончились лимиты (сохраняются `error` апстрима и `Retry-After`) |
| `503` | `PROVIDER_NOT_CONFIGURED` | для провайдера не задан ключ |
| `400` | `VISION_UNSUPPORTED` | фото отправлены текстовому провайдеру |
| `400` | `UNKNOWN_PROVIDER` | неизвестный `provider` |

```json
{
  "error": { "message": "..." },
  "code": "RATE_LIMIT",
  "provider_used": "gemini",
  "retry_after": "31",
  "alternatives": ["openrouter", "groq"]
}
```
