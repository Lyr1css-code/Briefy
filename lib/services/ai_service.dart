import '../models.dart';
import '../storage.dart';
import 'gemini.dart';
import 'openai.dart';

/// Единая точка входа для разбора лекции — выбирает провайдера.
class AiService {
  static Future<LectureResult> analyze({
    required AppSettings settings,
    required String lectureText,
    required String sourceName,
    required int quizCount,
  }) {
    final apiKey = SettingsStore.effectiveKey(settings);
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
        );
    }
  }
}
