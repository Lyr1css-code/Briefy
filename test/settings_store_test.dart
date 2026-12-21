import 'package:flutter_test/flutter_test.dart';
import 'package:lecture_tutor/models.dart';
import 'package:lecture_tutor/services/ai_service.dart';
import 'package:lecture_tutor/services/gemini.dart';
import 'package:lecture_tutor/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('провайдеры и бейджи возможностей', () {
    expect(AiProvider.gemini.capabilityLabel, 'Фото + Текст');
    expect(AiProvider.openrouter.capabilityLabel, 'Фото + Текст');
    expect(AiProvider.groq.capabilityLabel, 'Только текст');
    expect(AiProvider.fromId('openai'), AiProvider.openrouter);
    expect(AiProvider.fromId('groq'), AiProvider.groq);
    expect(AiProvider.fromId('unknown'), isNull);
  });

  test('миграция настроек v1.1.x: ключ и модель → провайдеру', () async {
    SharedPreferences.setMockInitialValues({
      'ai_provider': 'openai',
      'ai_api_key': 'sk-or-123',
      'ai_model': 'some/model',
      'ai_base_url': '',
    });
    final s = await SettingsStore().load();
    expect(s.provider, AiProvider.openrouter);
    expect(s.apiKey, 'sk-or-123');
    expect(s.model, 'some/model');
    expect(s.apiKeyFor(AiProvider.groq), '');
  });

  test('выбор провайдера и ключи сохраняются раздельно', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SettingsStore();
    var s = await store.load();
    expect(s.provider, AiProvider.gemini);
    s = s
        .withProviderConfig(AiProvider.gemini, apiKey: 'AIza')
        .copyWith(provider: AiProvider.groq)
        .withProviderConfig(AiProvider.groq, model: 'llama-3.1-8b-instant');
    await store.save(s);
    final loaded = await store.load();
    expect(loaded.provider, AiProvider.groq);
    expect(loaded.apiKey, '');
    expect(loaded.model, 'llama-3.1-8b-instant');
    expect(loaded.apiKeyFor(AiProvider.gemini), 'AIza');
  });

  test('альтернативы после 429 берутся из ответа воркера', () {
    const s = AppSettings(
      provider: AiProvider.gemini,
      apiKeys: {AiProvider.groq: 'gsk_1'},
    );
    final e = GeminiException('limit',
        isRateLimit: true, alternatives: ['openrouter', 'gemini']);
    expect(AiService.alternativesFor(s, e),
        [AiProvider.openrouter, AiProvider.groq]);
  });

  test('provider_used сохраняется в истории', () {
    const r = LectureResult(title: 't', cards: [], quiz: []);
    final json = r.withProvider('groq', 'llama').toJson();
    final back = LectureResult.fromJson(json);
    expect(back.providerUsed, 'groq');
    expect(back.modelUsed, 'llama');
  });
}
