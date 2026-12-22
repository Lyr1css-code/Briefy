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

```bash
wrangler secret put GEMINI_API_KEY
```

Модель по умолчанию (`gemini-2.5-flash`) можно переопределить переменной
`GEMINI_MODEL` (см. `wrangler.toml`).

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

- `provider` — необязательно, только `gemini` (по умолчанию).
- `model` — необязательно, иначе модель по умолчанию.
- `body` — в формате Gemini `generateContent`.
- `images` — необязательно, фото страниц по порядку.

Ответ — тело апстрима с полями `provider_used` и `model_used`
(и заголовок `X-Provider-Used`). CORS разрешён (`*`).

Ошибки:

| Статус | `code` | Когда |
|---|---|---|
| `429` | `RATE_LIMIT` | у Gemini закончились лимиты (сохраняются `error` апстрима и `Retry-After`) |
| `503` | `PROVIDER_NOT_CONFIGURED` | не задан `GEMINI_API_KEY` или запрошен другой `provider` (старые версии приложения) |

```json
{
  "error": { "message": "..." },
  "code": "RATE_LIMIT",
  "provider_used": "gemini",
  "retry_after": "31",
  "alternatives": []
}
```
