/**
 * Briefy AI Proxy — Cloudflare Worker.
 *
 * Принимает POST с JSON:
 *   {
 *     "provider": "gemini" | "openrouter" | "groq",   // опционально, по умолчанию "gemini"
 *     "model": "имя модели",                          // опционально, иначе модель по умолчанию
 *     "body": { ...upstream request body... },
 *     "images": [ { "mimeType": "image/jpeg", "data": "<base64>" } ]  // опционально
 *   }
 *
 * Тело `body` — в формате выбранного провайдера: Gemini `generateContent`
 * для "gemini", OpenAI `chat/completions` для "openrouter" и "groq".
 * Если передан `images`, воркер добавляет их в конец user-сообщения
 * строго в порядке массива, перед каждым изображением вставляя метку
 * «Страница i из N».
 *
 * Ответ — тело апстрима с добавленными полями `provider_used` и
 * `model_used` (и заголовком `X-Provider-Used`).
 *
 * При HTTP 429 воркер возвращает 429 с `code: "RATE_LIMIT"` и
 * `alternatives` — списком других провайдеров, у которых настроены ключи.
 *
 * `GET /` — список провайдеров и их доступность (без ключей).
 *
 * Устаревший провайдер "openai" (OPENAI_API_KEY + OPENAI_BASE_URL)
 * поддерживается для приложений версий до 1.2.0.
 */

const DEFAULT_OPENROUTER_BASE = 'https://openrouter.ai/api/v1';

const PROVIDERS = {
  gemini: {
    vision: true,
    format: 'gemini',
    defaultModel: 'gemini-2.5-flash',
    modelEnv: 'GEMINI_MODEL',
    key: (env) => env.GEMINI_API_KEY,
  },
  openrouter: {
    vision: true,
    format: 'openai',
    base: DEFAULT_OPENROUTER_BASE,
    defaultModel: 'google/gemma-3-27b-it:free',
    modelEnv: 'OPENROUTER_MODEL',
    key: (env) =>
      env.OPENROUTER_API_KEY ||
      (isOpenRouterBase(env.OPENAI_BASE_URL) ? env.OPENAI_API_KEY : ''),
  },
  groq: {
    vision: false,
    format: 'openai',
    base: 'https://api.groq.com/openai/v1',
    defaultModel: 'llama-3.3-70b-versatile',
    modelEnv: 'GROQ_MODEL',
    key: (env) => env.GROQ_API_KEY,
  },
};

const GEMINI_UPSTREAM =
  'https://generativelanguage.googleapis.com/v1beta/models';

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
  'Access-Control-Expose-Headers': 'Retry-After, X-Provider-Used',
};

function isOpenRouterBase(url) {
  return !url || String(url).includes('openrouter.ai');
}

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

/** Провайдеры с настроенными ключами (кроме `except`). */
function configuredProviders(env, except) {
  return Object.keys(PROVIDERS).filter(
    (id) => id !== except && Boolean(PROVIDERS[id].key(env)),
  );
}

/** Вставляет фото страниц в upstream-тело в формате провайдера. */
function attachImages(format, body, images) {
  const valid = images.filter(
    (img) => img && img.mimeType && typeof img.data === 'string',
  );
  const total = valid.length;
  if (total === 0) return;
  if (format === 'gemini') {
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
  } else {
    if (!Array.isArray(body.messages) || body.messages.length === 0) {
      body.messages = [{ role: 'user', content: '' }];
    }
    const lastMsg = body.messages[body.messages.length - 1];
    const content = Array.isArray(lastMsg.content)
      ? lastMsg.content
      : [{ type: 'text', text: String(lastMsg.content ?? '') }];
    lastMsg.content = content;
    valid.forEach((img, i) => {
      content.push({ type: 'text', text: `Страница ${i + 1} из ${total}.` });
      content.push({
        type: 'image_url',
        image_url: { url: `data:${img.mimeType};base64,${img.data}` },
      });
    });
  }
}

function hasImages(images) {
  return Array.isArray(images) && images.some((img) => img && img.data);
}

export default {
  async fetch(request, env) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }
    if (request.method === 'GET') {
      return jsonResponse({
        providers: Object.entries(PROVIDERS).map(([id, p]) => ({
          id,
          vision: p.vision,
          configured: Boolean(p.key(env)),
        })),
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

    const { baseUrl, body, images } = payload || {};
    const provider = String(payload?.provider || 'gemini').toLowerCase();
    if (!body || typeof body !== 'object') {
      return jsonResponse({ error: 'Required field: body' }, 400);
    }

    let format;
    let model;
    let upstream;
    const headers = { 'Content-Type': 'application/json' };

    if (provider === 'openai') {
      // Устаревший режим (приложение < 1.2.0).
      const key = env.OPENAI_API_KEY;
      if (!key) {
        return jsonResponse({ error: 'OPENAI_API_KEY is not configured' }, 500);
      }
      const base = String(
        baseUrl || env.OPENAI_BASE_URL || DEFAULT_OPENROUTER_BASE,
      ).replace(/\/+$/, '');
      if (!base.startsWith('https://')) {
        return jsonResponse({ error: 'baseUrl must use https://' }, 400);
      }
      format = 'openai';
      model = payload.model || body.model;
      if (!model) {
        return jsonResponse({ error: 'Required field: model' }, 400);
      }
      upstream = `${base}/chat/completions`;
      headers['Authorization'] = `Bearer ${key}`;
    } else {
      const cfg = PROVIDERS[provider];
      if (!cfg) {
        return jsonResponse(
          {
            error: `Unknown provider "${provider}". ` +
              `Use one of: ${Object.keys(PROVIDERS).join(', ')}`,
            code: 'UNKNOWN_PROVIDER',
            alternatives: configuredProviders(env),
          },
          400,
        );
      }
      const key = cfg.key(env);
      if (!key) {
        return jsonResponse(
          {
            error: `Provider "${provider}" is not configured on the server`,
            code: 'PROVIDER_NOT_CONFIGURED',
            provider_used: provider,
            alternatives: configuredProviders(env, provider),
          },
          503,
        );
      }
      if (!cfg.vision && hasImages(images)) {
        return jsonResponse(
          {
            error: `Provider "${provider}" does not support images`,
            code: 'VISION_UNSUPPORTED',
            provider_used: provider,
            alternatives: configuredProviders(env, provider).filter(
              (id) => PROVIDERS[id].vision,
            ),
          },
          400,
        );
      }
      format = cfg.format;
      model = payload.model || env[cfg.modelEnv] || cfg.defaultModel;
      if (format === 'gemini') {
        upstream =
          `${GEMINI_UPSTREAM}/${encodeURIComponent(model)}:generateContent` +
          `?key=${encodeURIComponent(key)}`;
      } else {
        // Ключи сервера уходят только на фиксированный адрес провайдера.
        upstream = `${cfg.base}/chat/completions`;
        headers['Authorization'] = `Bearer ${key}`;
        if (provider === 'openrouter') headers['X-Title'] = 'Briefy';
      }
    }

    if (format === 'openai') body.model = model;
    if (Array.isArray(images) && images.length > 0) {
      attachImages(format, body, images);
    }

    let upstreamResp;
    try {
      upstreamResp = await fetch(upstream, {
        method: 'POST',
        headers,
        body: JSON.stringify(body),
      });
    } catch (e) {
      return jsonResponse(
        { error: `Upstream request failed: ${e}`, provider_used: provider },
        502,
      );
    }

    const text = await upstreamResp.text();
    // Retry-After сохраняем — приложение показывает таймер до сброса лимита.
    const passthrough = { 'X-Provider-Used': provider };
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
          provider_used: provider,
          model_used: model,
          retry_after: retryAfter || null,
          alternatives: configuredProviders(env, provider),
        },
        429,
        passthrough,
      );
    }

    if (isObject) {
      return jsonResponse(
        { ...data, provider_used: provider, model_used: model },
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
