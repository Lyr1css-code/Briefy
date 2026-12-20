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

    final model = SettingsStore.effectiveModel(settings);
    final prompt = buildLecturePrompt(
      sourceName: sourceName,
      lectureText: lectureText,
      quizCount: quizCount,
      style: settings.explainStyle,
      imageSource: hasImage,
    );

    // Собираем «upstream»-тело запроса — воркер пересылает его как есть.
    final Map<String, dynamic> upstreamBody;
    final String provider;
    String? baseUrl;
    if (settings.provider == AiProvider.gemini) {
      provider = 'gemini';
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
    } else {
      provider = 'openai';
      baseUrl = SettingsStore.effectiveBaseUrl(settings);
      upstreamBody = {
        'model': model,
        'messages': [
          {'role': 'user', 'content': prompt}
        ],
        'temperature': 0.7,
        'response_format': {'type': 'json_object'},
      };
    }

    final uri = Uri.parse('${proxy.replaceAll(RegExp(r'/+$'), '')}/');
    http.Response resp;
    try {
      resp = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'provider': provider,
              'model': model,
              'baseUrl': baseUrl,
              'body': upstreamBody,
              // Страницы фото в порядке списка — воркер вставит их
              // в upstream-запрос с подписями «Страница i из N».
              'images': [
                for (final img in validImages)
                  {
                    'mimeType': img.imageMimeType,
                    'data': base64Encode(img.imageBytes!),
                  },
              ],
            }),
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
            'Нет соединения с интернетом. Проверьте сеть и попробуйте '
            'ещё раз.',
            isNetwork: true);
      }
      throw GeminiException(
          'Ошибка соединения с прокси: $e',
          isNetwork: true);
    }

    if (resp.statusCode != 200) {
      String detail = '';
      try {
        final data = jsonDecode(resp.body);
        detail = data is Map
            ? (data['error']?.toString() ?? data['message']?.toString() ?? '')
            : '';
      } catch (_) {}
      throw GeminiException(
          'Ошибка прокси-сервера (${resp.statusCode}). '
          '${detail.isNotEmpty ? detail : 'Попробуйте позже.'}');
    }

    // Ответ воркера — это «сырой» ответ апстрим-API.
    final raw = resp.body;
    if (settings.provider == AiProvider.gemini) {
      return GeminiService.parseResponseBody(raw);
    }
    return OpenAiService.parseResponseBody(raw);
  }
}
