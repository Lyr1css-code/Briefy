/**
 * Briefy AI Proxy — Cloudflare Worker.
 *
 * Принимает POST с JSON:
 *   {
 *     "provider": "gemini" | "openai",
 *     "model": "имя модели",
 *     "baseUrl": "https://openrouter.ai/api/v1",   // только для openai
 *     "body": { ...upstream request body... },
 *     "images": [ { "mimeType": "image/jpeg", "data": "<base64>" } ]  // опционально
 *   }
 *
 * Если передан `images`, воркер добавляет их в конец user-сообщения
 * upstream-запроса строго в порядке массива, перед каждым изображением
 * вставляя текстовую метку «Страница i из N».
 *
 * Подставляет секретный ключ (GEMINI_API_KEY / OPENAI_API_KEY) и
 * проксирует запрос в соответствующий API, возвращая ответ как есть.
 */

const GEMINI_UPSTREAM =
  'https://generativelanguage.googleapis.com/v1beta/models';
const DEFAULT_OPENAI_BASE = 'https://openrouter.ai/api/v1';

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
};

function jsonResponse(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'Content-Type': 'application/json', ...CORS_HEADERS },
  });
}

export default {
  async fetch(request, env) {
    // CORS preflight.
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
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

    const { provider, model, baseUrl, body, images } = payload || {};
    if (!provider || !model || !body) {
      return jsonResponse(
        { error: 'Required fields: provider, model, body' },
        400,
      );
    }

    let upstream;
    let headers = { 'Content-Type': 'application/json' };

    if (provider === 'gemini') {
      const key = env.GEMINI_API_KEY;
      if (!key) {
        return jsonResponse({ error: 'GEMINI_API_KEY is not configured' }, 500);
      }
      upstream =
        `${GEMINI_UPSTREAM}/${encodeURIComponent(model)}:generateContent` +
        `?key=${encodeURIComponent(key)}`;
    } else if (provider === 'openai') {
      const key = env.OPENAI_API_KEY;
      if (!key) {
        return jsonResponse({ error: 'OPENAI_API_KEY is not configured' }, 500);
      }
      const base = String(baseUrl || env.OPENAI_BASE_URL || DEFAULT_OPENAI_BASE)
        .replace(/\/+$/, '');
      if (!base.startsWith('https://')) {
        return jsonResponse({ error: 'baseUrl must use https://' }, 400);
      }
      upstream = `${base}/chat/completions`;
      headers['Authorization'] = `Bearer ${key}`;
    } else {
      return jsonResponse(
        { error: 'Unknown provider. Use "gemini" or "openai"' },
        400,
      );
    }

    // Встраиваем фото страниц в upstream-тело: для Gemini — parts
    // с inline_data, для OpenAI-совместимых — content-массив
    // с image_url (data URI). Порядок массива = порядок страниц.
    if (
      Array.isArray(images) &&
      images.length > 0 &&
      body &&
      typeof body === 'object'
    ) {
      const valid = images.filter(
        (img) => img && img.mimeType && typeof img.data === 'string',
      );
      const total = valid.length;
      if (provider === 'gemini') {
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
      } else if (provider === 'openai') {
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
            image_url: {
              url: `data:${img.mimeType};base64,${img.data}`,
            },
          });
        });
      }
    }

    let upstreamResp;
    try {
      upstreamResp = await fetch(upstream, {
        method: 'POST',
        headers,
        body: JSON.stringify(body),
      });
    } catch (e) {
      return jsonResponse({ error: `Upstream request failed: ${e}` }, 502);
    }

    // Проксируем статус и тело ответа как есть.
    // Retry-After сохраняем — приложение показывает таймер до сброса лимита.
    const text = await upstreamResp.text();
    const passthrough = {};
    const retryAfter = upstreamResp.headers.get('Retry-After');
    if (retryAfter) passthrough['Retry-After'] = retryAfter;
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
