import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';
import 'file_parser.dart';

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
  }) async {
    if (apiKey.isEmpty) {
      throw GeminiException(
          'Не задан Gemini API Key. Откройте настройки и введите ключ '
          '(или соберите приложение с --dart-define=GEMINI_API_KEY=...).');
    }
    if (lectureText.trim().isEmpty) {
      throw GeminiException('Текст лекции пуст — нечего разбирать.');
    }

    final prompt = _buildPrompt(
        sourceName, lectureText, quizCount);

    final uri = Uri.parse('$_baseUrl/$model:generateContent?key=$apiKey');
    final body = jsonEncode({
      'contents': [
        {'role': 'user', 'parts': [{'text': prompt}]}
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
    } catch (e) {
      throw GeminiException(
          'Нет соединения с интернетом или запрос прерван. Проверьте сеть '
          'и попробуйте ещё раз.',
          isNetwork: true);
    }

    if (resp.statusCode != 200) {
      throw _apiError(resp);
    }

    String rawText;
    try {
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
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

  static String _buildPrompt(
      String sourceName, String text, int quizCount) {
    final truncatedNote = text.length >= maxTextLength
        ? '\n\n(Текст обрезан до первых $maxTextLength символов.)'
        : '';
    return '''Ты — ассистент, который помогает первокурсникам быстро и интересно осваивать учебный материал.

Источник: "$sourceName".$truncatedNote

Ниже — текст лекции/конспекта:
"""
$text
"""

Задача:
1. Выдели САМУЮ ВАЖНУЮ теорию без воды — то, что реально нужно знать и понимать.
2. Подай её живо, интересно и понятно для студента 1 курса: простые аналогии, бытовые примеры, лёгкий тон — но без фактических ошибок.
3. В конце составь проверочный тест на понимание ровно из $quizCount вопросов.

Ответь СТРОГО валидным JSON без markdown и пояснений, в формате:
{
  "title": "Краткое название темы",
  "summary_cards": [
    {
      "topic": "Заголовок карточки",
      "explanation": "Понятное и интересное объяснение с примером",
      "takeaway": "Главная мысль в 1 предложении"
    }
  ],
  "quiz": [
    {
      "question": "Вопрос",
      "options": ["Вариант 1", "Вариант 2", "Вариант 3", "Вариант 4"],
      "correct_index": 0,
      "explanation": "Почему этот ответ правильный"
    }
  ]
}

Требования:
- 4–10 карточек теории.
- Ровно $quizCount вопросов в quiz, у каждого ровно 4 варианта ответа.
- correct_index — целое число от 0 до 3.
- Все тексты на русском языке.''';
  }
}
