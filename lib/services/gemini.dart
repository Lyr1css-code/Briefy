import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';
import '../storage.dart';
import 'file_parser.dart';
import 'net_errors.dart';
import 'prompt.dart';

class GeminiException implements Exception {
  final String message;
  final bool isNetwork;
  GeminiException(this.message, {this.isNetwork = false});

  @override
  String toString() => message;
}

class GeminiService {
  static const _baseUrl =
      'https://generativelanguage.googleapis.com/v1beta/models';

  /// Разбирает текст лекции в карточки теории + тест.
  /// [quizCount] — желаемое число вопросов (5/10/15).
  static Future<LectureResult> analyze({
    required String apiKey,
    required String model,
    required String lectureText,
    required String sourceName,
    required int quizCount,
    required ExplainStyle style,
    List<ParseResult> images = const [],
  }) async {
    if (apiKey.isEmpty) {
      throw GeminiException(
          'Не задан Gemini API Key. Откройте настройки и введите ключ '
          '(или соберите приложение с --dart-define=GEMINI_API_KEY=...).');
    }
    final validImages = [
      for (final img in images)
        if (img.imageBytes != null && img.imageMimeType != null) img,
    ];
    final hasImage = validImages.isNotEmpty;
    if (lectureText.trim().isEmpty && !hasImage) {
      throw GeminiException('Текст лекции пуст — нечего разбирать.');
    }

    final prompt = buildLecturePrompt(
      sourceName: sourceName,
      lectureText: lectureText,
      quizCount: quizCount,
      style: style,
      imageSource: hasImage,
    );

    // Страницы идут строго в порядке списка: текст-метка + inline_data.
    final parts = <Map<String, dynamic>>[
      {'text': prompt},
      for (var i = 0; i < validImages.length; i++) ...[
        {'text': 'Страница ${i + 1} из ${validImages.length}.'},
        {
          'inline_data': {
            'mime_type': validImages[i].imageMimeType,
            'data': base64Encode(validImages[i].imageBytes!),
          }
        },
      ],
    ];

    final uri = Uri.parse('$_baseUrl/$model:generateContent?key=$apiKey');
    final body = jsonEncode({
      'contents': [
        {'role': 'user', 'parts': parts}
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.7,
        'maxOutputTokens': 8192,
      },
    });

    http.Response resp;
    try {
      resp = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(const Duration(seconds: 120));
    } on TimeoutException {
      throw GeminiException(
          'Сервер не ответил за 120 секунд. Возможно, лекция слишком '
          'большая — попробуйте файл покороче.',
          isNetwork: true);
    } on http.ClientException catch (e) {
      throw GeminiException(
          'Ошибка соединения: ${e.message}. Проверьте интернет и '
          'попробуйте ещё раз.',
          isNetwork: true);
    } catch (e) {
      if (isSocketError(e)) {
        throw GeminiException(
            'Нет соединения с интернетом. Проверьте Wi-Fi/мобильную сеть '
            'и попробуйте ещё раз.',
            isNetwork: true);
      }
      throw GeminiException(
          'Не удалось выполнить запрос: $e',
          isNetwork: true);
    }

    if (resp.statusCode != 200) {
      throw _apiError(resp);
    }

    return parseResponseBody(resp.body);
  }

  /// Разбирает JSON-тело ответа Gemini generateContent.
  /// Используется и прямыми запросами, и через прокси-воркер.
  static LectureResult parseResponseBody(String body) {
    String rawText;
    try {
      final data = jsonDecode(body) as Map<String, dynamic>;
      final candidates = (data['candidates'] as List?) ?? const [];
      if (candidates.isEmpty) {
        throw GeminiException(
            'Gemini не вернул ответ. Попробуйте ещё раз или измените модель.');
      }
      final parts =
          ((candidates.first as Map)['content'] as Map?)?['parts'] as List?;
      if (parts == null || parts.isEmpty) {
        throw GeminiException('Пустой ответ от Gemini API.');
      }
      rawText = (parts.first as Map)['text']?.toString() ?? '';
      // Если первый кандидат заблокирован — берём finishReason.
      final finish = (candidates.first as Map)['finishReason']?.toString();
      if (rawText.trim().isEmpty) {
        throw GeminiException(
            'Gemini вернул пустой ответ (finishReason: $finish). '
            'Возможно, текст слишком большой — попробуйте файл покороче.');
      }
    } catch (e) {
      if (e is GeminiException) rethrow;
      throw GeminiException('Не удалось разобрать ответ сервера: $e');
    }

    LectureResult result;
    try {
      final jsonText = cleanJsonResponse(rawText);
      final parsed = jsonDecode(jsonText) as Map<String, dynamic>;
      result = LectureResult.fromJson(parsed);
      if (result.cards.isEmpty && result.quiz.isEmpty) {
        throw GeminiException('Модель вернула пустой результат.');
      }
    } catch (e) {
      if (e is GeminiException) rethrow;
      throw GeminiException(
          'Gemini вернул ответ в неожиданном формате. Попробуйте ещё раз.');
    }
    return result;
  }

  static GeminiException _apiError(http.Response resp) {
    String detail = '';
    try {
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final err = data['error'] as Map<String, dynamic>?;
      detail = (err?['message'] ?? '').toString();
    } catch (_) {}
    switch (resp.statusCode) {
      case 400:
        return GeminiException(
            'Ошибка запроса (400). Возможно, выбранная модель недоступна. '
            '${detail.isNotEmpty ? detail : ''}'.trim());
      case 401:
      case 403:
        return GeminiException(
            'Неверный или заблокированный API-ключ. Проверьте ключ в '
            'настройках.');
      case 404:
        return GeminiException(
            'Модель "$detail" не найдена. Проверьте название модели '
            'в настройках.');
      case 429:
        return GeminiException(
            'Превышен лимит запросов Gemini API. Подождите немного и '
            'попробуйте снова.');
      default:
        return GeminiException(
            'Ошибка сервера Gemini (${resp.statusCode}). '
            '${detail.isNotEmpty ? detail : 'Попробуйте позже.'}');
    }
  }
}
