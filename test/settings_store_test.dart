import 'package:flutter_test/flutter_test.dart';
import 'package:lecture_tutor/models.dart';
import 'package:lecture_tutor/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('остался только Gemini', () {
    expect(AiProvider.values, [AiProvider.gemini]);
    expect(AiProvider.gemini.capabilityLabel, 'Фото + Текст');
    expect(AiProvider.fromId('gemini'), AiProvider.gemini);
    expect(AiProvider.fromId('groq'), isNull);
    expect(AiProvider.fromId('openrouter'), isNull);
    expect(AiProvider.fromId('openai'), isNull);
  });

  test('сохранённый groq сбрасывается на Gemini и очищается', () async {
    SharedPreferences.setMockInitialValues({
      'ai_provider': 'groq',
      'ai_api_key_gemini': 'AIza',
      'ai_api_key_groq': 'gsk_1',
      'ai_model_groq': 'llama-3.3-70b-versatile',
      'ai_base_url_groq': 'https://api.groq.com/openai/v1',
    });
    final s = await SettingsStore().load();
    expect(s.provider, AiProvider.gemini);
    expect(s.apiKey, 'AIza');
    expect(s.model, '');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('ai_provider'), 'gemini');
    expect(prefs.containsKey('ai_api_key_groq'), isFalse);
    expect(prefs.containsKey('ai_model_groq'), isFalse);
    expect(prefs.containsKey('ai_base_url_groq'), isFalse);
  });

  test('миграция v1.1.x: старый OpenAI-ключ не попадает в Gemini', () async {
    SharedPreferences.setMockInitialValues({
      'ai_provider': 'openai',
      'ai_api_key': 'sk-or-123',
      'ai_model': 'some/model',
      'ai_base_url': '',
    });
    final s = await SettingsStore().load();
    expect(s.provider, AiProvider.gemini);
    expect(s.apiKey, '');
    expect(s.model, '');
  });

  test('миграция v1.1.x: ключ и модель Gemini сохраняются', () async {
    SharedPreferences.setMockInitialValues({
      'ai_provider': 'gemini',
      'ai_api_key': 'AIza',
      'ai_model': 'gemini-2.0-flash',
    });
    final s = await SettingsStore().load();
    expect(s.apiKey, 'AIza');
    expect(s.model, 'gemini-2.0-flash');
  });

  test('provider_used сохраняется в истории', () {
    const r = LectureResult(title: 't', cards: [], quiz: []);
    final json = r.withProvider('gemini', 'gemini-2.5-flash').toJson();
    final back = LectureResult.fromJson(json);
    expect(back.providerUsed, 'gemini');
    expect(back.modelUsed, 'gemini-2.5-flash');
  });
}
