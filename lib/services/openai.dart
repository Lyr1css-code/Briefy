import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';
import '../storage.dart';
import 'file_parser.dart';
import 'gemini.dart' show GeminiException, GeminiService;
import 'net_errors.dart';
import 'prompt.dart';

/// Разбор через OpenAI-совместимый API (OpenRouter, DeepSeek, Groq и т.п.).
class OpenAiService {
  static Future<LectureResult> analyze({
    required AiProvider provider,
    required String apiKey,
    required String baseUrl,
    required String model,
    required String lectureText,
    required String sourceName,
    required int quizCount,
    required ExplainStyle style,
    List<ParseResult> images = const [],
  }) async {
    if (apiKey.isEmpty) {
      throw GeminiException(
          'Не задан API-ключ для выбранного провайдера. Откройте '
          'настройки и введите ключ (или соберите приложение с '
          '--dart-define=OPENAI_API_KEY=...).');
    }
    final validImages = [
      for (final img in images)
        if (img.imageBytes != null && img.imageMimeType != null) img,
    ];
    final hasImage = validImages.isNotEmpty;
    if (lectureText.trim().isEmpty && !hasImage) {
      throw GeminiException('Текст лекции пуст — нечего разбирать.');
    }

    final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/chat/completions');
    final prompt = buildLecturePrompt(
      sourceName: sourceName,
      lectureText: lectureText,
      quizCount: quizCount,
      style: style,
      imageSource: hasImage,
    );

    // Для фото используем vision-формат content (data URI с base64),
    // страницы — строго в порядке списка с текстовой меткой.
    final Object content = hasImage
        ? [
            {'type': 'text', 'text': prompt},
            for (var i = 0; i < validImages.length; i++) ...[
              {
                'type': 'text',
                'text': 'Страница ${i + 1} из ${validImages.length}.'
              },
              {
                'type': 'image_url',
                'image_url': {
                  'url':
                      'data:${validImages[i].imageMimeType};base64,${base64Encode(validImages[i].imageBytes!)}'
                }
              },
            ],
          ]
        : prompt;

    final body = jsonEncode({
      'model': model,
      'messages': [
        {'role': 'user', 'content': content}
      ],
      'temperature': 0.7,
      'response_format': {'type': 'json_object'},
    });

    http.Response resp;
    try {
      resp = await http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $apiKey',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 120));
    } on TimeoutException {
      throw GeminiException(
          'Сервер не ответил за 120 секунд. Возможно, лекция слишком '
          'большая — попробуйте файл покороче.',
          isNetwork: true);
    } catch (e) {
      if (isSocketError(e)) {
        throw GeminiException(
            'Нет соединения с интернетом. Проверьте Wi-Fi/мобильную сеть '
            'и попробуйте ещё раз.',
            isNetwork: true);
      }
      throw GeminiException(
          'Ошибка сети: $e. Проверьте подключение и попробуйте ещё раз.',
          isNetwork: true);
    }

    if (resp.statusCode != 200) {
      throw _apiError(resp, provider);
    }

    return parseResponseBody(resp.body).withProvider(provider.id, model);
  }

  /// Разбирает JSON-тело ответа chat/completions.
  /// Используется и прямыми запросами, и через прокси-воркер.
  static LectureResult parseResponseBody(String body) {
    String rawText;
    try {
      final data = jsonDecode(body) as Map<String, dynamic>;
      final choices = (data['choices'] as List?) ?? const [];
      if (choices.isEmpty) {
        throw GeminiException('API не вернул ответ. Попробуйте ещё раз.');
      }
      final msg = (choices.first as Map)['message'] as Map?;
      rawText = (msg?['content'] ?? '').toString();
      if (rawText.trim().isEmpty) {
        throw GeminiException('Пустой ответ от API.');
      }
    } catch (e) {
      if (e is GeminiException) rethrow;
      throw GeminiException('Не удалось разобрать ответ сервера: $e');
    }

    try {
      final parsed =
          jsonDecode(cleanJsonResponse(rawText)) as Map<String, dynamic>;
      final result = LectureResult.fromJson(parsed);
      if (result.cards.isEmpty && result.quiz.isEmpty) {
        throw GeminiException('Модель вернула пустой результат.');
      }
      return result;
    } catch (e) {
      if (e is GeminiException) rethrow;
      throw GeminiException(
          'Модель вернула ответ в неожиданном формате. Попробуйте ещё раз.');
    }
  }

  static GeminiException _apiError(http.Response resp, AiProvider provider) {
    String detail = '';
    try {
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final err = data['error'];
      if (err is Map) {
        detail = (err['message'] ?? '').toString();
      } else if (err != null) {
        detail = err.toString();
      }
    } catch (_) {}
    switch (resp.statusCode) {
      case 400:
        return GeminiException(
            'Ошибка запроса (400). Проверьте модель и Base URL. '
                    '${detail.isNotEmpty ? detail : ''}'
                .trim());
      case 401:
      case 403:
        return GeminiException(
            'Неверный или заблокированный API-ключ. Проверьте ключ в '
                    'настройках. ${detail.isNotEmpty ? detail : ''}'
                .trim());
      case 404:
        return GeminiException(
            'Модель или эндпоинт не найдены. Проверьте Base URL и имя '
            'модели в настройках.');
      case 429:
        return GeminiService.rateLimitMessage(
            statusCode: resp.statusCode,
            body: resp.body,
            retryAfter: resp.headers['retry-after'],
            apiName: '${provider.label} API');
      default:
        return GeminiException('Ошибка API (${resp.statusCode}). '
            '${detail.isNotEmpty ? detail : 'Попробуйте позже.'}');
    }
  }
}
