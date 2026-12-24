# Konsvy AI Proxy (Cloudflare Worker)

Тонкий прокси, который позволяет приложению Konsvy работать без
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

Имя воркера (`briefy-proxy`) намеренно не переименовывается: оно зашито
в `DEFAULT_PROXY_URL` уже установленных приложений.

## Повторы и фолбэк

- `503` / `429` / `UNAVAILABLE` / `RESOURCE_EXHAUSTED` — до 2 повторов
  с паузой 1.5 с;
- долгий `429` (`Retry-After` > 10 с) — повторов нет, сразу переход
  на `gemini-2.5-flash-lite`;
- после повторов модель меняется на `gemini-2.5-flash-lite` (если
  запрошена не она);
- `400` / `401` / `403` / `404` не повторяются — это ошибки запроса;
- API-ключ вырезается из любого текста ошибки перед отправкой клиенту.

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
| `429` | `RATE_LIMIT` | у Gemini закончились лимиты (сохраняются `error` апстрима и `retry_after`) |
| `502` | `EMPTY_RESPONSE` | Gemini ответил без текста: в `error.message` и полях `finish_reason` / `block_reason` — реальная причина |
| `502` | `UPSTREAM_ERROR` | сетевой сбой до Gemini после всех повторов |
| `502` | `BAD_UPSTREAM_RESPONSE` | апстрим вернул не JSON |
| `503` | `PROVIDER_NOT_CONFIGURED` | не задан `GEMINI_API_KEY` или запрошен другой `provider` (старые версии приложения) |

```json
{
  "error": { "message": "..." },
  "code": "RATE_LIMIT",
  "provider_used": "gemini",
  "model_used": "gemini-2.5-flash",
  "retry_after": 31,
  "alternatives": []
}
```

Пустой ответ модели:

```json
{
  "error": { "message": "…", "finishReason": "MAX_TOKENS", "blockReason": null },
  "code": "EMPTY_RESPONSE",
  "provider_used": "gemini",
  "model_used": "gemini-2.5-flash-lite",
  "finish_reason": "MAX_TOKENS",
  "block_reason": null
}
```
