import 'dart:typed_data';

import '../models.dart';
import '../storage.dart';
import 'gemini.dart';
import 'openai.dart';
import 'proxy_service.dart';

/// Единая точка входа для разбора лекции.
/// Приоритет: свой ключ → прокси-воркер → встроенный ключ (--dart-define).
class AiService {
  static Future<LectureResult> analyze({
    required AppSettings settings,
    required String lectureText,
    required String sourceName,
    required int quizCount,
    Uint8List? imageBytes,
    String? imageMimeType,
  }) {
    // 1. Пользовательский ключ — прямой запрос.
    if (settings.apiKey.trim().isNotEmpty) {
      return _direct(settings, settings.apiKey.trim(), lectureText,
          sourceName, quizCount, imageBytes, imageMimeType);
    }
    // 2. Прокси-воркер — ключ живёт на сервере.
    if (SettingsStore.useProxy(settings)) {
      return ProxyService.analyze(
        settings: settings,
        lectureText: lectureText,
        sourceName: sourceName,
        quizCount: quizCount,
        imageBytes: imageBytes,
        imageMimeType: imageMimeType,
      );
    }
    // 3. Встроенный ключ из --dart-define.
    return _direct(settings, SettingsStore.effectiveKey(settings),
        lectureText, sourceName, quizCount, imageBytes, imageMimeType);
  }

  static Future<LectureResult> _direct(AppSettings settings, String apiKey,
      String lectureText, String sourceName, int quizCount,
      Uint8List? imageBytes, String? imageMimeType) {
    final model = SettingsStore.effectiveModel(settings);
    switch (settings.provider) {
      case AiProvider.gemini:
        return GeminiService.analyze(
          apiKey: apiKey,
          model: model,
          lectureText: lectureText,
          sourceName: sourceName,
          quizCount: quizCount,
          style: settings.explainStyle,
          imageBytes: imageBytes,
          imageMimeType: imageMimeType,
        );
      case AiProvider.openai:
        return OpenAiService.analyze(
          apiKey: apiKey,
          baseUrl: SettingsStore.effectiveBaseUrl(settings),
          model: model,
          lectureText: lectureText,
          sourceName: sourceName,
          quizCount: quizCount,
          style: settings.explainStyle,
          imageBytes: imageBytes,
          imageMimeType: imageMimeType,
        );
    }
  }
}
