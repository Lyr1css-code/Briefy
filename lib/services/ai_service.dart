import '../models.dart';
import '../storage.dart';
import 'file_parser.dart';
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
    List<ParseResult> images = const [],
    bool googleSearch = false,
  }) {
    // 1. Пользовательский ключ — прямой запрос.
    if (settings.apiKey.trim().isNotEmpty) {
      return _direct(settings, settings.apiKey.trim(), lectureText, sourceName,
          quizCount, images, googleSearch);
    }
    // 2. Прокси-воркер — ключ живёт на сервере.
    if (SettingsStore.useProxy(settings)) {
      return ProxyService.analyze(
        settings: settings,
        lectureText: lectureText,
        sourceName: sourceName,
        quizCount: quizCount,
        images: images,
        googleSearch: googleSearch,
      );
    }
    // 3. Встроенный ключ из --dart-define.
    return _direct(settings, SettingsStore.effectiveKey(settings), lectureText,
        sourceName, quizCount, images, googleSearch);
  }

  static Future<LectureResult> _direct(
      AppSettings settings,
      String apiKey,
      String lectureText,
      String sourceName,
      int quizCount,
      List<ParseResult> images,
      bool googleSearch) {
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
          images: images,
          googleSearch: googleSearch,
        );
      case AiProvider.openrouter:
      case AiProvider.groq:
        return OpenAiService.analyze(
          provider: settings.provider,
          apiKey: apiKey,
          baseUrl: SettingsStore.effectiveBaseUrl(settings),
          model: model,
          lectureText: lectureText,
          sourceName: sourceName,
          quizCount: quizCount,
          style: settings.explainStyle,
          images: images,
        );
    }
  }

  /// Провайдеры, на которые можно переключиться после ошибки [e]
  /// (лимит / недоступность): предложенные воркером, а также те,
  /// для которых есть свой или встроенный ключ.
  static List<AiProvider> alternativesFor(
      AppSettings settings, GeminiException e) {
    final current = settings.provider;
    final viaProxy = SettingsStore.useProxy(settings);
    final fromServer = {
      for (final id in e.alternatives) AiProvider.fromId(id),
    };
    return [
      for (final p in AiProvider.values)
        if (p != current &&
            (fromServer.contains(p) ||
                settings.apiKeyFor(p).trim().isNotEmpty ||
                // Без своего ключа повтор снова пойдёт через прокси, поэтому
                // встроенный ключ учитываем, только если прокси не используется.
                (!viaProxy &&
                    (SettingsStore.builtInKeyFor(p).isNotEmpty ||
                        SettingsStore.proxyUrl.trim().isNotEmpty))))
          p,
    ];
  }
}
