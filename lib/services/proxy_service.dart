import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';
import '../storage.dart';
import 'file_parser.dart';
import 'gemini.dart';
import 'net_errors.dart';
import 'openai.dart';
import 'prompt.dart';

/// Запрос к ИИ через прокси-воркер (Cloudflare Worker).
/// Воркер подставляет серверный ключ и проксирует в Gemini/OpenRouter.
class ProxyService {
  static Future<LectureResult> analyze({
    required AppSettings settings,
    required String lectureText,
    required String sourceName,
    required int quizCount,
    List<ParseResult> images = const [],
    bool googleSearch = false,
  }) async {
    final proxy = SettingsStore.proxyUrl.trim();
    if (proxy.isEmpty) {
      throw GeminiException('Прокси-воркер не настроен (DEFAULT_PROXY_URL).');
    }
    final validImages = [
      for (final img in images)
        if (img.imageBytes != null && img.imageMimeType != null) img,
    ];
    final hasImage = validImages.isNotEmpty;
    if (lectureText.trim().isEmpty && !hasImage) {
      throw GeminiException('Текст лекции пуст — нечего разбирать.');
    }

    final provider = settings.provider;
    final isGemini = provider.isGeminiFormat;
    // Свою модель отправляем явно; иначе модель выбирает воркер
    // (GEMINI_MODEL / OPENROUTER_MODEL / GROQ_MODEL или встроенная).
    final defaultModel = SettingsStore.defaultModelFor(provider);
    final String? model = settings.model.trim().isNotEmpty
        ? settings.model.trim()
        : (defaultModel != provider.defaultModel ? defaultModel : null);
    final prompt = buildLecturePrompt(
      sourceName: sourceName,
      lectureText: lectureText,
      quizCount: quizCount,
      style: settings.explainStyle,
      imageSource: hasImage,
      grounding: isGemini && googleSearch,
    );

    // Собираем «upstream»-тело запроса в формате провайдера.
    final Map<String, dynamic> upstreamBody;
    if (isGemini) {
      // Сами изображения воркер добавит в parts из поля `images`
      // (с текстовыми метками «Страница i из N»).
      upstreamBody = {
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': prompt},
            ]
          }
        ],
        'generationConfig': {
          'responseMimeType': 'application/json',
          'temperature': 0.7,
          'maxOutputTokens': 8192,
        },
      };
      if (googleSearch) {
        upstreamBody['tools'] = [
          {'google_search': <String, dynamic>{}}
        ];
      }
    } else {
      upstreamBody = {
        'model': model ?? provider.defaultModel,
        'messages': [
          {'role': 'user', 'content': prompt}
        ],
        'temperature': 0.7,
        'response_format': {'type': 'json_object'},
      };
    }

    final uri = Uri.parse('${proxy.replaceAll(RegExp(r'/+$'), '')}/');
    final imagesPayload = [
      for (final img in validImages)
        {
          'mimeType': img.imageMimeType,
          'data': base64Encode(img.imageBytes!),
        },
    ];

    Future<http.Response> send(Map<String, dynamic> upBody) => http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'provider': provider.id,
            if (model != null) 'model': model,
            'body': upBody,
            // Страницы фото в порядке списка — воркер вставит их
            // в upstream-запрос с подписями «Страница i из N».
            'images': imagesPayload,
          }),
        )
        .timeout(const Duration(seconds: 120));

    http.Response resp;
    var currentUpstream = upstreamBody;
    while (true) {
      try {
        resp = await send(currentUpstream);
      } on TimeoutException {
        throw GeminiException(
            'Сервер не ответил за 120 секунд. Возможно, лекция слишком '
            'большая — попробуйте файл покороче.',
            isNetwork: true);
      } catch (e) {
        if (isSocketError(e)) {
          throw GeminiException(
              'Нет соединения с интернетом. Проверьте сеть и попробуйте '
              'ещё раз.',
              isNetwork: true);
        }
        throw GeminiException('Ошибка соединения с прокси: $e',
            isNetwork: true);
      }

      // Если ключ/тариф Gemini не поддерживает Google Search (400/429),
      // делаем один повтор без tools, чтобы разбор не падал.
      if (resp.statusCode != 200 &&
          isGemini &&
          currentUpstream.containsKey('tools') &&
          (resp.statusCode == 400 || resp.statusCode == 429)) {
        currentUpstream = Map.of(currentUpstream)..remove('tools');
        continue;
      }
      break;
    }

    Map<String, dynamic>? data;
    try {
      final decoded = jsonDecode(resp.body);
      if (decoded is Map<String, dynamic>) data = decoded;
    } catch (_) {}
    final code = data?['code']?.toString();
    final alternatives = [
      for (final a in (data?['alternatives'] as List?) ?? const []) '$a',
    ];

    if (resp.statusCode != 200) {
      if (resp.statusCode == 429 ||
          code == 'RATE_LIMIT' ||
          (isGemini && resp.body.contains('RESOURCE_EXHAUSTED'))) {
        throw GeminiService.rateLimitMessage(
            statusCode: resp.statusCode,
            body: resp.body,
            retryAfter:
                resp.headers['retry-after'] ?? data?['retry_after']?.toString(),
            apiName: '${provider.label} API',
            alternatives: alternatives);
      }
      if (code == 'PROVIDER_NOT_CONFIGURED') {
        throw GeminiException(
            '${provider.label} сейчас недоступен на сервере Briefy.',
            isUnavailable: true,
            alternatives: alternatives);
      }
      if (code == 'VISION_UNSUPPORTED') {
        throw GeminiException(
            '${provider.label} не умеет распознавать фото. Выберите в '
            'настройках модель с пометкой «Фото + Текст».',
            alternatives: alternatives);
      }
      String detail = '';
      final err = data?['error'];
      detail = err is Map
          ? (err['message'] ?? '').toString()
          : (err ?? data?['message'] ?? '').toString();
      throw GeminiException('Ошибка прокси-сервера (${resp.statusCode}). '
          '${detail.isNotEmpty ? detail : 'Попробуйте позже.'}');
    }

    // Ответ воркера — «сырой» ответ апстрим-API + provider_used/model_used.
    final raw = resp.body;
    final result = isGemini
        ? GeminiService.parseResponseBody(raw)
        : OpenAiService.parseResponseBody(raw);
    return result.withProvider(
      data?['provider_used']?.toString() ??
          resp.headers['x-provider-used'] ??
          provider.id,
      data?['model_used']?.toString() ?? model,
    );
  }
}
