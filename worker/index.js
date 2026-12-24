/**
 * Konsvy AI Proxy — Cloudflare Worker.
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
 * Перегрузку и лимиты Gemini воркер сглаживает сам:
 *   - 503 / 429 / UNAVAILABLE / RESOURCE_EXHAUSTED — до 2 повторов с паузой;
 *   - долгий 429 (ждать > 10 с) — сразу переход на lite-модель;
 *   - после повторов — fallback на `gemini-2.5-flash-lite`;
 *   - 400 / 401 / 403 / 404 не повторяются: это ошибка запроса, а не нагрузки.
 *
 * Ответ — тело апстрима с добавленными полями `provider_used` и
 * `model_used` (и заголовком `X-Provider-Used`).
 *
 * При HTTP 429 воркер возвращает 429 с `code: "RATE_LIMIT"` и `retry_after`.
 * Если Gemini ответил без текста, возвращается 502 с `code: "EMPTY_RESPONSE"`
 * и реальной причиной (`finishReason` / `blockReason`).
 *
 * `GET /` — доступность провайдера (без ключей).
 */

const PROVIDER = 'gemini';
const DEFAULT_MODEL = 'gemini-2.5-flash';
/** Запасная модель: дешевле и с более щедрыми лимитами. */
const FALLBACK_MODEL = 'gemini-2.5-flash-lite';
const GEMINI_UPSTREAM =
  'https://generativelanguage.googleapis.com/v1beta/models';

/** Повторы одной модели: 1 попытка + 2 повтора. */
const MAX_RETRIES = 2;
const RETRY_DELAY_MS = 1500;
/** Если Gemini просит ждать дольше — не ждём, сразу уходим на lite-модель. */
const LONG_RETRY_AFTER_SEC = 10;

const RETRYABLE_STATUS = [429, 503];
const RETRYABLE_ERROR_STATUS = [
  'UNAVAILABLE',
  'RESOURCE_EXHAUSTED',
  'OVERLOADED',
];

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

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/** Убирает API-ключ из текста, чтобы он не утёк в приложение. */
function redact(text, key) {
  const s = String(text ?? '');
  if (!key) return s;
  return s.split(key).join('[redacted]');
}

/** То же для JSON-объекта ошибки апстрима (ключ может быть в message). */
function redactDeep(value, key) {
  if (!key) return value;
  if (typeof value === 'string') return redact(value, key);
  if (Array.isArray(value)) return value.map((v) => redactDeep(v, key));
  if (value && typeof value === 'object') {
    const out = {};
    for (const [k, v] of Object.entries(value)) out[k] = redactDeep(v, key);
    return out;
  }
  return value;
}

function parseJson(text) {
  try {
    return JSON.parse(text);
  } catch (_) {
    return null;
  }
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

/** Склеивает все непустые текстовые части первого кандидата. */
function responseText(data) {
  const parts = data?.candidates?.[0]?.content?.parts;
  if (!Array.isArray(parts)) return '';
  return parts
    .map((p) => (p && typeof p.text === 'string' ? p.text : ''))
    .filter((t) => t.trim().length > 0)
    .join('');
}

function errorStatusOf(data) {
  const raw = data?.error?.status;
  return typeof raw === 'string' ? raw.toUpperCase() : '';
}

/** Пауза, которую просит апстрим: Retry-After или error.details.retryDelay. */
function retryAfterSeconds(resp, data) {
  const candidates = [resp?.headers?.get('Retry-After')];
  const details = data?.error?.details;
  if (Array.isArray(details)) {
    for (const d of details) {
      if (d && typeof d === 'object' && d.retryDelay) {
        candidates.push(String(d.retryDelay));
      }
    }
  }
  for (const raw of candidates) {
    const secs = parseDelaySeconds(raw);
    if (secs !== null) return secs;
  }
  return null;
}

/** «31s» / «1.5s» / «31» / HTTP-date → секунды. */
function parseDelaySeconds(raw) {
  if (raw == null) return null;
  const s = String(raw).trim();
  if (s === '') return null;
  const dur = /^(\d+(?:\.\d+)?)s$/i.exec(s);
  if (dur) return Number.parseFloat(dur[1]);
  const num = Number.parseFloat(s);
  if (!Number.isNaN(num)) return num;
  const date = Date.parse(s);
  if (!Number.isNaN(date)) {
    const diff = (date - Date.now()) / 1000;
    return diff > 0 ? diff : 0;
  }
  return null;
}

async function callGemini(model, body, key) {
  const url =
    `${GEMINI_UPSTREAM}/${encodeURIComponent(model)}:generateContent` +
    `?key=${encodeURIComponent(key)}`;
  const resp = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  const text = await resp.text();
  return { model, resp, text, data: parseJson(text) };
}

function isRetryable(result) {
  if (result.networkError) return true;
  if (RETRYABLE_STATUS.includes(result.resp.status)) return true;
  return RETRYABLE_ERROR_STATUS.includes(errorStatusOf(result.data));
}

/** Одна модель: попытка + до MAX_RETRIES повторов с паузой. */
async function attemptModel(model, body, key) {
  let result = null;
  for (let attempt = 0; attempt <= MAX_RETRIES; attempt++) {
    if (attempt > 0) await sleep(RETRY_DELAY_MS);
    try {
      result = await callGemini(model, body, key);
    } catch (e) {
      result = { model, networkError: String(e) };
      continue;
    }
    if (!isRetryable(result)) break;
    if (result.resp.status === 429) {
      const wait = retryAfterSeconds(result.resp, result.data);
      // Долгий лимит — ждать бессмысленно, лучше сразу попробовать lite-модель.
      if (wait !== null && wait > LONG_RETRY_AFTER_SEC) break;
    }
  }
  return result;
}

function emptyResponse(model, data) {
  const finishReason = data?.candidates?.[0]?.finishReason ?? null;
  const blockReason = data?.promptFeedback?.blockReason ?? null;
  let message = 'Gemini не вернул текст ответа. Попробуйте ещё раз.';
  if (blockReason) {
    message =
      `Gemini заблокировал запрос (blockReason: ${blockReason}). ` +
      'Попробуйте другой текст или отключите сверку фактов.';
  } else if (finishReason === 'MAX_TOKENS') {
    message =
      'Ответ Gemini обрезан по лимиту токенов (finishReason: MAX_TOKENS). ' +
      'Попробуйте файл покороче или меньше вопросов.';
  } else if (
    finishReason === 'SAFETY' ||
    finishReason === 'PROHIBITED_CONTENT'
  ) {
    message =
      `Gemini заблокировал ответ фильтром безопасности ` +
      `(finishReason: ${finishReason}). Попробуйте другой текст.`;
  } else if (finishReason) {
    message =
      `Gemini вернул пустой ответ (finishReason: ${finishReason}). ` +
      'Попробуйте ещё раз или выберите другую модель.';
  }
  return {
    error: { message, finishReason, blockReason },
    code: 'EMPTY_RESPONSE',
    provider_used: PROVIDER,
    model_used: model,
    finish_reason: finishReason,
    block_reason: blockReason,
  };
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

    const requestedModel = payload.model || env.GEMINI_MODEL || DEFAULT_MODEL;
    const modelChain =
      requestedModel === FALLBACK_MODEL
        ? [requestedModel]
        : [requestedModel, FALLBACK_MODEL];
    if (Array.isArray(images) && images.length > 0) {
      attachImages(body, images);
    }

    let result = null;
    for (const model of modelChain) {
      result = await attemptModel(model, body, key);
      // Успех или ошибка запроса (400/403/404) — другие модели не помогут.
      if (!isRetryable(result)) break;
    }

    const model = result.model;
    const passthrough = { 'X-Provider-Used': PROVIDER };
    const retryAfterHeader = result.resp?.headers.get('Retry-After') ?? null;
    if (retryAfterHeader) passthrough['Retry-After'] = retryAfterHeader;

    if (result.networkError) {
      return jsonResponse(
        {
          error: `Upstream request failed: ${redact(result.networkError, key)}`,
          code: 'UPSTREAM_ERROR',
          provider_used: PROVIDER,
          model_used: model,
        },
        502,
        passthrough,
      );
    }

    const { resp, data, text } = result;
    const isObject = data && typeof data === 'object' && !Array.isArray(data);

    if (resp.status === 429) {
      const base = isObject
        ? redactDeep(data, key)
        : { error: { message: redact(text, key) } };
      return jsonResponse(
        {
          ...base,
          code: 'RATE_LIMIT',
          provider_used: PROVIDER,
          model_used: model,
          retry_after: retryAfterSeconds(resp, data) ?? retryAfterHeader ?? null,
          alternatives: [],
        },
        429,
        passthrough,
      );
    }

    if (resp.status === 200 && !isObject) {
      return jsonResponse(
        {
          error: `Gemini вернул не JSON: ${redact(text, key).slice(0, 300)}`,
          code: 'BAD_UPSTREAM_RESPONSE',
          provider_used: PROVIDER,
          model_used: model,
        },
        502,
        passthrough,
      );
    }

    if (isObject) {
      if (resp.status === 200 && responseText(data).trim() === '') {
        return jsonResponse(emptyResponse(model, data), 502, passthrough);
      }
      return jsonResponse(
        {
          ...(resp.status === 200 ? data : redactDeep(data, key)),
          provider_used: PROVIDER,
          model_used: model,
        },
        resp.status,
        passthrough,
      );
    }

    return new Response(redact(text, key), {
      status: resp.status,
      headers: {
        'Content-Type': resp.headers.get('Content-Type') || 'application/json',
        ...passthrough,
        ...CORS_HEADERS,
      },
    });
  },
};
