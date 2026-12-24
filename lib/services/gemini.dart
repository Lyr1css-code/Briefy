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

  /// Исчерпан лимит провайдера (HTTP 429 / RATE_LIMIT).
  final bool isRateLimit;

  /// Провайдер не настроен на сервере (PROVIDER_NOT_CONFIGURED).
  final bool isUnavailable;

  /// Альтернативные провайдеры (id), которые предложил прокси-воркер.
  final List<String> alternatives;

  GeminiException(
    this.message, {
    this.isNetwork = false,
    this.isRateLimit = false,
    this.isUnavailable = false,
    this.alternatives = const [],
  });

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
    bool googleSearch = false,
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
      grounding: googleSearch,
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
    final payload = <String, dynamic>{
      'contents': [
        {'role': 'user', 'parts': parts}
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.7,
        'maxOutputTokens': 8192,
      },
    };
    if (googleSearch) {
      payload['tools'] = [
        {'google_search': <String, dynamic>{}}
      ];
    }

    http.Response resp;
    var currentPayload = payload;
    while (true) {
      try {
        resp = await http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(currentPayload),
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
        throw GeminiException('Не удалось выполнить запрос: $e',
            isNetwork: true);
      }

      // Если ключ/тариф не поддерживает Google Search (400/429),
      // делаем один повтор без tools, чтобы разбор не падал.
      if (resp.statusCode != 200 &&
          currentPayload.containsKey('tools') &&
          (resp.statusCode == 400 || resp.statusCode == 429)) {
        currentPayload = Map.of(currentPayload)..remove('tools');
        continue;
      }
      break;
    }

    if (resp.statusCode != 200) {
      throw _apiError(resp);
    }

    return parseResponseBody(resp.body)
        .withProvider(AiProvider.gemini.id, model);
  }

  /// Разбирает JSON-тело ответа Gemini generateContent.
  /// Используется и прямыми запросами, и через прокси-воркер.
  static LectureResult parseResponseBody(String body) {
    String rawText;
    final sources = <String>[];
    try {
      final data = jsonDecode(body) as Map<String, dynamic>;
      // Ошибка сервера тоже приходит JSON-ом — показываем её текст как есть.
      final apiError = data['error'];
      if (apiError != null) {
        throw GeminiException(_errorMessage(apiError));
      }
      final candidates = (data['candidates'] as List?) ?? const [];
      final first = candidates.isEmpty ? null : candidates.first;
      final candidate = first is Map ? first : null;
      if (candidate != null) {
        sources.addAll(_extractSources(candidate['groundingMetadata']));
      }
      rawText = _joinTextParts(candidate?['content']);
      if (rawText.trim().isEmpty) {
        throw GeminiException(_emptyResponseMessage(
          finishReason: candidate?['finishReason']?.toString(),
          blockReason:
              (data['promptFeedback'] as Map?)?['blockReason']?.toString(),
        ));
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
      if (sources.isNotEmpty) {
        result = LectureResult(
          title: result.title,
          cards: result.cards,
          quiz: result.quiz,
          sources: sources,
        );
      }
      if (result.cards.isEmpty && result.quiz.isEmpty) {
        throw GeminiException('Модель вернула пустой результат.');
      }
    } catch (e) {
      if (e is GeminiException) rethrow;
      throw GeminiException('Gemini вернул ответ в неожиданном формате '
          '(${_shortError(e)}). Попробуйте ещё раз.');
    }
    return result;
  }

  /// Текст ошибки из JSON-ответа: `{error: {message, status}}` или строка.
  static String _errorMessage(Object apiError) {
    String message = '';
    String? status;
    if (apiError is Map) {
      message = (apiError['message'] ?? '').toString().trim();
      status = apiError['status']?.toString();
      if (message.isEmpty) {
        message = (apiError['code']?.toString() ?? '').trim();
      }
    } else {
      message = apiError.toString().trim();
    }
    if (message.isEmpty) message = 'Сервис вернул ошибку без описания.';
    if (status != null && status.isNotEmpty && !message.contains(status)) {
      message = '$message ($status)';
    }
    return message;
  }

  static String _shortError(Object e) {
    final text = e is FormatException
        ? (e.message.isEmpty ? 'некорректный JSON' : e.message)
        : e.toString();
    return text.length > 200 ? '${text.substring(0, 200)}…' : text;
  }

  /// Склеивает все непустые текстовые части ответа: модель иногда отдаёт
  /// JSON несколькими частями (или добавляет пустые перед ним).
  static String _joinTextParts(Object? content) {
    if (content is! Map) return '';
    final parts = content['parts'];
    if (parts is! List) return '';
    final buffer = StringBuffer();
    for (final part in parts) {
      if (part is! Map) continue;
      final text = part['text'];
      if (text is String && text.trim().isNotEmpty) buffer.write(text);
    }
    return buffer.toString().trim();
  }

  /// Понятное сообщение, когда модель ответила без текста.
  static String _emptyResponseMessage({
    String? finishReason,
    String? blockReason,
  }) {
    if (blockReason != null && blockReason.isNotEmpty) {
      return 'Gemini заблокировал запрос (blockReason: $blockReason). '
          'Попробуйте другой текст или отключите сверку фактов.';
    }
    switch (finishReason) {
      case 'MAX_TOKENS':
        return 'Ответ Gemini обрезан по лимиту токенов '
            '(finishReason: MAX_TOKENS) — попробуйте файл покороче '
            'или меньше вопросов.';
      case 'SAFETY':
      case 'PROHIBITED_CONTENT':
        return 'Gemini заблокировал ответ фильтром безопасности '
            '(finishReason: $finishReason). Попробуйте другой текст.';
      case 'RECITATION':
        return 'Gemini отказался отвечать из-за возможного копирования '
            '(finishReason: RECITATION). Попробуйте переформулировать текст.';
    }
    if (finishReason != null && finishReason.isNotEmpty) {
      return 'Gemini вернул пустой ответ (finishReason: $finishReason). '
          'Попробуйте ещё раз или выберите другую модель.';
    }
    return 'Gemini не вернул текст ответа. Попробуйте ещё раз '
        'или измените модель.';
  }

  static GeminiException _apiError(http.Response resp) {
    String detail = '';
    try {
      final data = jsonDecode(resp.body);
      if (data is Map && data['error'] != null) {
        detail = _errorMessage(data['error']);
      } else if (data is Map) {
        detail = (data['message'] ?? '').toString().trim();
      }
    } catch (_) {
      detail = resp.body.trim();
    }
    if (detail.length > 300) detail = '${detail.substring(0, 300)}…';
    switch (resp.statusCode) {
      case 400:
        return GeminiException(
            'Ошибка запроса (400). Возможно, выбранная модель недоступна. '
                    '${detail.isNotEmpty ? detail : ''}'
                .trim());
      case 401:
      case 403:
        return GeminiException(
            'Неверный или заблокированный API-ключ. Проверьте ключ в '
            'настройках.');
      case 404:
        return GeminiException('Модель не найдена (404). '
            '${detail.isNotEmpty ? detail : 'Проверьте название модели.'}');
      case 429:
        return rateLimitMessage(
            statusCode: resp.statusCode,
            body: resp.body,
            retryAfter: resp.headers['retry-after']);
      default:
        return GeminiException('Ошибка сервера Gemini (${resp.statusCode}). '
            '${detail.isNotEmpty ? detail : 'Попробуйте позже.'}');
    }
  }

  /// Извлекает источники из groundingMetadata кандидата
  /// (блоки вида {web: {uri, title}}).
  static List<String> _extractSources(Object? groundingMetadata) {
    if (groundingMetadata is! Map) return const [];
    final chunks = groundingMetadata['groundingChunks'];
    if (chunks is! List) return const [];
    final out = <String>[];
    for (final ch in chunks) {
      if (ch is! Map) continue;
      final web = ch['web'];
      if (web is! Map) continue;
      final uri = (web['uri'] ?? '').toString();
      if (uri.isEmpty) continue;
      final title = (web['title'] ?? '').toString();
      out.add(title.isNotEmpty ? '$title — $uri' : uri);
    }
    return out;
  }

  /// Понятное сообщение при HTTP 429 / RESOURCE_EXHAUSTED от Gemini API.
  /// Учитывает Retry-After / retryDelay и распознаёт суточный лимит.
  static GeminiException rateLimitMessage({
    required int statusCode,
    required String body,
    String? retryAfter,
    String apiName = 'Gemini API',
    List<String> alternatives = const [],
  }) {
    GeminiException limit(String message) =>
        GeminiException(message, isRateLimit: true, alternatives: alternatives);
    final isGemini = apiName.startsWith('Gemini');
    var detail = '';
    String? retryDelay;
    try {
      final data = jsonDecode(body);
      if (data is Map) {
        final err = data['error'];
        if (err is Map) {
          detail = (err['message'] ?? '').toString();
          final details = err['details'];
          if (details is List) {
            for (final d in details) {
              if (d is Map) {
                final rd = d['retryDelay']?.toString();
                if (rd != null && rd.trim().isNotEmpty) {
                  retryDelay = rd.trim();
                }
              }
            }
          }
        }
        if (detail.isEmpty) {
          detail = (data['message'] ?? data['status'] ?? '').toString();
        }
      }
    } catch (_) {}
    if (detail.isEmpty) detail = body;

    final hay = detail.toLowerCase();
    final isDaily = hay.contains('per day') ||
        hay.contains('perday') ||
        hay.contains('daily') ||
        hay.contains('generaterequestsperday') ||
        hay.contains('generatecontentrequestsperday') ||
        RegExp(r'\brpd\b').hasMatch(hay);
    if (isDaily && isGemini) {
      return limit('Исчерпан дневной лимит Gemini API. Лимит сбрасывается в '
          'полночь по тихоокеанскому времени (00:00 PT) — '
          '${_formatWait(_untilNextPacificMidnight(DateTime.now()))}.');
    }

    final delayRaw = retryDelay ?? retryAfter;
    if (delayRaw != null) {
      final secs = _parseDelaySeconds(delayRaw);
      if (secs != null && secs > 0) {
        return limit('Превышен лимит запросов к $apiName. Попробуй снова '
            '${_formatWait(Duration(milliseconds: (secs * 1000).round()))}.');
      }
    }
    if (!isGemini) {
      return limit('Превышен лимит $apiName. Подожди немного и попробуй '
          'снова или переключись на другую ИИ.');
    }
    return limit('Превышен лимит Gemini API. Подожди 1 минуту и попробуй снова '
        '(если ошибка повторится — вероятно, исчерпан дневной лимит, '
        'он обновляется в 00:00 PT).');
  }

  /// «через ~30 сек» / «через ~5 мин» / «через ~14 ч 25 мин».
  static String _formatWait(Duration d) {
    var secs = d.inSeconds;
    if (secs < 0) secs = 0;
    if (secs < 60) return 'через ~$secs сек';
    if (secs < 3600) return 'через ~${(secs / 60).round()} мин';
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    return m > 0 ? 'через ~$h ч $m мин' : 'через ~$h ч';
  }

  /// Парсит retryDelay («31s», «1.5s») или Retry-After (секунды / HTTP-date).
  static double? _parseDelaySeconds(String raw) {
    final s = raw.trim();
    final dur =
        RegExp(r'^(\d+(?:\.\d+)?)s$', caseSensitive: false).firstMatch(s);
    if (dur != null) return double.tryParse(dur.group(1)!);
    final num = double.tryParse(s);
    if (num != null) return num;
    final dt = DateTime.tryParse(s);
    if (dt != null) {
      final diff = dt.difference(DateTime.now());
      if (!diff.isNegative) return diff.inSeconds.toDouble();
    }
    return null;
  }

  /// Смещение тихоокеанского времени в часах (-8 PST / -7 PDT).
  static int _pacificOffsetHours(DateTime utc) => _isPacificDst(utc) ? -7 : -8;

  /// PDT: со второго воскресенья марта 10:00 UTC
  /// по первое воскресенье ноября 09:00 UTC.
  static bool _isPacificDst(DateTime utc) {
    final y = utc.year;
    final start = DateTime.utc(y, 3, _nthSunday(y, 3, 2), 10);
    final end = DateTime.utc(y, 11, _nthSunday(y, 11, 1), 9);
    return !utc.isBefore(start) && utc.isBefore(end);
  }

  /// День месяца n-го воскресенья (n=1 — первое).
  static int _nthSunday(int year, int month, int n) {
    var day = 1;
    var seen = 0;
    while (true) {
      if (DateTime.utc(year, month, day).weekday == DateTime.sunday) {
        seen++;
        if (seen == n) return day;
      }
      day++;
    }
  }

  /// Время до ближайшей полуночи по тихоокеанскому времени (00:00 PT).
  static Duration _untilNextPacificMidnight(DateTime now) {
    final nowUtc = now.toUtc();
    var offset = _pacificOffsetHours(nowUtc);
    var candidate = _pacificMidnightUtc(nowUtc, offset);
    // На случай смены DST между «сейчас» и полуночью — пересчёт.
    final offset2 = _pacificOffsetHours(candidate);
    if (offset2 != offset) {
      candidate = _pacificMidnightUtc(nowUtc, offset2);
    }
    final diff = candidate.difference(nowUtc);
    return diff.isNegative ? Duration.zero : diff;
  }

  /// UTC-момент ближайшей полуночи PT для заданного смещения.
  static DateTime _pacificMidnightUtc(DateTime nowUtc, int offsetHours) {
    final ptWall = nowUtc.add(Duration(hours: offsetHours));
    return DateTime.utc(ptWall.year, ptWall.month, ptWall.day + 1)
        .subtract(Duration(hours: offsetHours));
  }
}
