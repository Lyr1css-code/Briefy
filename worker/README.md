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
wrangler secret put GEMINI_API_KEY     # ключ Gemini (обязателен для gemini)
wrangler secret put OPENAI_API_KEY     # ключ OpenRouter/DeepSeek/Groq (опционально)
wrangler secret put OPENAI_BASE_URL    # опционально, по умолчанию https://openrouter.ai/api/v1
```

## Использование в приложении

Соберите APK с адресом воркера:

```bash
flutter build apk --release \
  --dart-define=DEFAULT_PROXY_URL=https://briefy-proxy.<твой-subdomain>.workers.dev
```

В CI это переменная `vars.DEFAULT_PROXY_URL` / секрет
`DEFAULT_PROXY_URL` в workflow `build_apk.yml`.

## API воркера

`POST /` с JSON:

```json
{
  "provider": "gemini",
  "model": "gemini-2.5-flash",
  "baseUrl": null,
  "body": { "...upstream request body...": "..." }
}
```

Воркер подставляет ключ и проксирует запрос в Gemini
(`generateContent`) или OpenAI-совместимый `chat/completions`,
возвращая ответ апстрима как есть. CORS разрешён (`*`).
