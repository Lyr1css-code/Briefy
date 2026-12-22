/**
 * Briefy AI Proxy — Cloudflare Worker.
 *
 * Принимает POST с JSON:
 *   {
 *     "provider": "gemini",                           // опционально, единственный провайдер
 *     "model": "имя модели",                          // опционально, иначе модель по умолчанию
 *     "body": { ...Gemini generateContent body... },
 *     "images": [ { "mimeType": "image/jpeg", "data": "<base64>" } ]  // опционально
 *   }
 *
 * Все запросы уходят в Gemini (ключ — секрет `GEMINI_API_KEY`).
 * Если передан `images`, воркер добавляет их в конец user-сообщения
 * строго в порядке массива, перед каждым изображением вставляя метку
 * «Страница i из N».
 *
 * Ответ — тело апстрима с добавленными полями `provider_used` и
 * `model_used` (и заголовком `X-Provider-Used`).
 *
 * При HTTP 429 воркер возвращает 429 с `code: "RATE_LIMIT"`.
 *
 * `GET /` — доступность провайдера (без ключей).
 */

const PROVIDER = 'gemini';
const DEFAULT_MODEL = 'gemini-2.5-flash';
const GEMINI_UPSTREAM =
  'https://generativelanguage.googleapis.com/v1beta/models';

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
  'Access-Control-Expose-Headers': 'Retry-After, X-Provider-Used',
};

function jsonResponse(data, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json',
      ...extraHeaders,
      ...CORS_HEADERS,
    },
  });
}

/** Вставляет фото страниц в Gemini-тело запроса. */
function attachImages(body, images) {
  const valid = images.filter(
    (img) => img && img.mimeType && typeof img.data === 'string',
  );
  const total = valid.length;
  if (total === 0) return;
  if (!Array.isArray(body.contents) || body.contents.length === 0) {
    body.contents = [{ role: 'user', parts: [] }];
  }
  const last = body.contents[body.contents.length - 1];
  if (!Array.isArray(last.parts)) last.parts = [];
  valid.forEach((img, i) => {
    last.parts.push({ text: `Страница ${i + 1} из ${total}.` });
    last.parts.push({
      inline_data: { mime_type: img.mimeType, data: img.data },
    });
  });
}

export default {
  async fetch(request, env) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }
    if (request.method === 'GET') {
      return jsonResponse({
        providers: [
          { id: PROVIDER, vision: true, configured: Boolean(env.GEMINI_API_KEY) },
        ],
      });
    }
    if (request.method !== 'POST') {
      return jsonResponse({ error: 'Method not allowed' }, 405);
    }

    let payload;
    try {
      payload = await request.json();
    } catch (_) {
      return jsonResponse({ error: 'Invalid JSON body' }, 400);
    }

    const { body, images } = payload || {};
    const requested = String(payload?.provider || PROVIDER).toLowerCase();
    if (!body || typeof body !== 'object') {
      return jsonResponse({ error: 'Required field: body' }, 400);
    }

    const key = env.GEMINI_API_KEY;
    if (requested !== PROVIDER) {
      // Старые версии приложения с другими провайдерами шлют тело в другом
      // формате — предлагаем им переключиться на Gemini.
      return jsonResponse(
        {
          error: `Provider "${requested}" is no longer supported. Use "${PROVIDER}".`,
          code: 'PROVIDER_NOT_CONFIGURED',
          provider_used: requested,
          alternatives: key ? [PROVIDER] : [],
        },
        503,
      );
    }
    if (!key) {
      return jsonResponse(
        {
          error: 'GEMINI_API_KEY is not configured on the server',
          code: 'PROVIDER_NOT_CONFIGURED',
          provider_used: PROVIDER,
          alternatives: [],
        },
        503,
      );
    }

    const model = payload.model || env.GEMINI_MODEL || DEFAULT_MODEL;
    const upstream =
      `${GEMINI_UPSTREAM}/${encodeURIComponent(model)}:generateContent` +
      `?key=${encodeURIComponent(key)}`;
    if (Array.isArray(images) && images.length > 0) {
      attachImages(body, images);
    }

    let upstreamResp;
    try {
      upstreamResp = await fetch(upstream, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(body),
      });
    } catch (e) {
      return jsonResponse(
        { error: `Upstream request failed: ${e}`, provider_used: PROVIDER },
        502,
      );
    }

    const text = await upstreamResp.text();
    // Retry-After сохраняем — приложение показывает таймер до сброса лимита.
    const passthrough = { 'X-Provider-Used': PROVIDER };
    const retryAfter = upstreamResp.headers.get('Retry-After');
    if (retryAfter) passthrough['Retry-After'] = retryAfter;

    let data = null;
    try {
      data = JSON.parse(text);
    } catch (_) {}
    const isObject = data && typeof data === 'object' && !Array.isArray(data);

    if (upstreamResp.status === 429) {
      const base = isObject ? data : { error: { message: text } };
      return jsonResponse(
        {
          ...base,
          code: 'RATE_LIMIT',
          provider_used: PROVIDER,
          model_used: model,
          retry_after: retryAfter || null,
          alternatives: [],
        },
        429,
        passthrough,
      );
    }

    if (isObject) {
      return jsonResponse(
        { ...data, provider_used: PROVIDER, model_used: model },
        upstreamResp.status,
        passthrough,
      );
    }
    return new Response(text, {
      status: upstreamResp.status,
      headers: {
        'Content-Type':
          upstreamResp.headers.get('Content-Type') || 'application/json',
        ...passthrough,
        ...CORS_HEADERS,
      },
    });
  },
};
