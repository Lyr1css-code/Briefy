import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Провайдер ИИ.
enum AiProvider {
  gemini(
    id: 'gemini',
    label: 'Gemini',
    vision: true,
    defaultModel: 'gemini-2.5-flash',
    defaultBaseUrl: '',
    description: 'Google Gemini — быстрый, понимает фото конспектов, '
        'умеет сверять факты через Google Search.',
  ),
  openrouter(
    id: 'openrouter',
    label: 'OpenRouter',
    vision: true,
    defaultModel: 'google/gemma-3-27b-it:free',
    defaultBaseUrl: 'https://openrouter.ai/api/v1',
    description: 'Бесплатные модели через OpenRouter, в т.ч. с поддержкой '
        'фото (Vision). Подойдёт любой OpenAI-совместимый API.',
  ),
  groq(
    id: 'groq',
    label: 'Groq',
    vision: false,
    defaultModel: 'llama-3.3-70b-versatile',
    defaultBaseUrl: 'https://api.groq.com/openai/v1',
    description: 'Очень быстрые текстовые модели (Llama). '
        'Фото не поддерживает.',
  );

  const AiProvider({
    required this.id,
    required this.label,
    required this.vision,
    required this.defaultModel,
    required this.defaultBaseUrl,
    required this.description,
  });

  /// Идентификатор провайдера в API воркера и в настройках.
  final String id;
  final String label;

  /// Поддерживает ли распознавание фото (Vision).
  final bool vision;
  final String defaultModel;
  final String defaultBaseUrl;
  final String description;

  /// Короткий бейдж возможностей для UI.
  String get capabilityLabel => vision ? 'Фото + Текст' : 'Только текст';

  /// Формат запроса: Gemini generateContent или OpenAI chat/completions.
  bool get isGeminiFormat => this == AiProvider.gemini;

  /// Провайдер по id; `openai` (до v1.2.0) → OpenRouter.
  static AiProvider? fromId(String? raw) {
    final v = (raw ?? '').trim().toLowerCase();
    if (v == 'openai' || v == 'openai_compatible') return AiProvider.openrouter;
    for (final p in AiProvider.values) {
      if (p.id == v) return p;
    }
    return null;
  }
}

/// Стиль объяснения в промпте.
enum ExplainStyle { simple, brief, exam }

/// Масштаб шрифта карточек.
enum FontScale { compact, normal, large }

/// Режим темы.
enum ThemeChoice { system, light, dark }

/// Настройки приложения.
class AppSettings {
  /// Активный провайдер ИИ.
  final AiProvider provider;

  /// Свои ключи / модели / Base URL — отдельно для каждого провайдера,
  /// чтобы при переключении ИИ ничего не терялось.
  final Map<AiProvider, String> apiKeys;
  final Map<AiProvider, String> models;
  final Map<AiProvider, String> baseUrls;
  final ThemeChoice theme;
  final ExplainStyle explainStyle;
  final FontScale fontScale;

  /// Сверять факты с интернетом через Google Search (только Gemini).
  final bool googleSearch;

  const AppSettings({
    this.provider = AiProvider.gemini,
    this.apiKeys = const {},
    this.models = const {},
    this.baseUrls = const {},
    this.theme = ThemeChoice.system,
    this.explainStyle = ExplainStyle.simple,
    this.fontScale = FontScale.normal,
    this.googleSearch = true,
  });

  /// Свой ключ активного провайдера (пусто = встроенный сервер/ключ).
  String get apiKey => apiKeyFor(provider);
  String get model => modelFor(provider);
  String get baseUrl => baseUrlFor(provider);

  String apiKeyFor(AiProvider p) => apiKeys[p] ?? '';
  String modelFor(AiProvider p) => models[p] ?? '';
  String baseUrlFor(AiProvider p) => baseUrls[p] ?? '';

  AppSettings copyWith({
    AiProvider? provider,
    Map<AiProvider, String>? apiKeys,
    Map<AiProvider, String>? models,
    Map<AiProvider, String>? baseUrls,
    ThemeChoice? theme,
    ExplainStyle? explainStyle,
    FontScale? fontScale,
    bool? googleSearch,
  }) {
    return AppSettings(
      provider: provider ?? this.provider,
      apiKeys: apiKeys ?? this.apiKeys,
      models: models ?? this.models,
      baseUrls: baseUrls ?? this.baseUrls,
      theme: theme ?? this.theme,
      explainStyle: explainStyle ?? this.explainStyle,
      fontScale: fontScale ?? this.fontScale,
      googleSearch: googleSearch ?? this.googleSearch,
    );
  }

  /// Обновляет ключ/модель/Base URL для провайдера [p].
  AppSettings withProviderConfig(
    AiProvider p, {
    String? apiKey,
    String? model,
    String? baseUrl,
  }) {
    Map<AiProvider, String> put(Map<AiProvider, String> m, String? v) =>
        v == null ? m : ({...m, p: v});
    return copyWith(
      apiKeys: put(apiKeys, apiKey),
      models: put(models, model),
      baseUrls: put(baseUrls, baseUrl),
    );
  }
}

class SettingsStore {
  static const _kProvider = 'ai_provider';
  // До v1.2.0 ключ/модель/Base URL хранились одни на всех провайдеров.
  static const _kLegacyApiKey = 'ai_api_key';
  static const _kLegacyBaseUrl = 'ai_base_url';
  static const _kLegacyModel = 'ai_model';
  static const _kTheme = 'theme_choice';
  static const _kStyle = 'explain_style';
  static const _kFontScale = 'font_scale';
  static const _kGoogleSearch = 'google_search';

  static String _kApiKeyFor(AiProvider p) => 'ai_api_key_${p.id}';
  static String _kModelFor(AiProvider p) => 'ai_model_${p.id}';
  static String _kBaseUrlFor(AiProvider p) => 'ai_base_url_${p.id}';

  /// Срабатывает после каждого сохранения настроек — корень приложения
  /// перечитывает их, даже если смена пришла не с экрана «Настройки».
  static final ValueNotifier<int> revision = ValueNotifier(0);

  // --- Встроенные значения из --dart-define ---
  static const geminiApiKey = String.fromEnvironment('GEMINI_API_KEY');
  static const openAiApiKey = String.fromEnvironment('OPENAI_API_KEY');
  static const openRouterApiKey = String.fromEnvironment('OPENROUTER_API_KEY');
  static const groqApiKey = String.fromEnvironment('GROQ_API_KEY');
  static const envDefaultProvider = String.fromEnvironment('DEFAULT_PROVIDER');
  static const envBaseUrl = String.fromEnvironment('DEFAULT_BASE_URL');
  static const envModel = String.fromEnvironment('DEFAULT_MODEL');
  static const proxyUrl = String.fromEnvironment('DEFAULT_PROXY_URL');

  static AiProvider defaultProvider() =>
      AiProvider.fromId(envDefaultProvider) ?? AiProvider.gemini;

  /// Модель по умолчанию для провайдера.
  /// DEFAULT_MODEL из --dart-define относится только к DEFAULT_PROVIDER.
  static String defaultModelFor(AiProvider p) {
    final env = envModel.trim();
    if (env.isNotEmpty && p == defaultProvider()) return env;
    return p.defaultModel;
  }

  /// Base URL по умолчанию для OpenAI-совместимого провайдера.
  static String defaultBaseUrlFor(AiProvider p) {
    final env = envBaseUrl.trim();
    if (env.isNotEmpty && p == defaultProvider()) return env;
    return p.defaultBaseUrl;
  }

  Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final storedProvider = AiProvider.fromId(prefs.getString(_kProvider));
    final provider = storedProvider ?? defaultProvider();

    final apiKeys = <AiProvider, String>{};
    final models = <AiProvider, String>{};
    final baseUrls = <AiProvider, String>{};
    for (final p in AiProvider.values) {
      final k = prefs.getString(_kApiKeyFor(p));
      final m = prefs.getString(_kModelFor(p));
      final b = prefs.getString(_kBaseUrlFor(p));
      if (k != null) apiKeys[p] = k;
      if (m != null) models[p] = m;
      if (b != null) baseUrls[p] = b;
    }
    // Миграция с v1.1.x: общие поля принадлежали сохранённому провайдеру.
    if (storedProvider != null) {
      void migrate(Map<AiProvider, String> m, String legacyKey) {
        final v = prefs.getString(legacyKey);
        if (v != null && !m.containsKey(storedProvider)) {
          m[storedProvider] = v;
        }
      }

      migrate(apiKeys, _kLegacyApiKey);
      migrate(models, _kLegacyModel);
      migrate(baseUrls, _kLegacyBaseUrl);
    }

    return AppSettings(
      provider: provider,
      apiKeys: apiKeys,
      models: models,
      baseUrls: baseUrls,
      theme: ThemeChoice.values[prefs.getInt(_kTheme) ?? 0],
      explainStyle: ExplainStyle.values[prefs.getInt(_kStyle) ?? 0],
      fontScale: FontScale.values[prefs.getInt(_kFontScale) ?? 1],
      googleSearch: prefs.getBool(_kGoogleSearch) ?? true,
    );
  }

  Future<void> save(AppSettings s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kProvider, s.provider.id);
    for (final p in AiProvider.values) {
      await prefs.setString(_kApiKeyFor(p), s.apiKeyFor(p));
      await prefs.setString(_kModelFor(p), s.modelFor(p));
      await prefs.setString(_kBaseUrlFor(p), s.baseUrlFor(p));
    }
    await prefs.setInt(_kTheme, s.theme.index);
    await prefs.setInt(_kStyle, s.explainStyle.index);
    await prefs.setInt(_kFontScale, s.fontScale.index);
    await prefs.setBool(_kGoogleSearch, s.googleSearch);
    revision.value++;
  }

  /// Встроенный ключ (--dart-define) для провайдера.
  static String builtInKeyFor(AiProvider p) => switch (p) {
        AiProvider.gemini => geminiApiKey,
        AiProvider.openrouter =>
          openRouterApiKey.isNotEmpty ? openRouterApiKey : openAiApiKey,
        AiProvider.groq => groqApiKey,
      };

  /// Итоговый API-ключ: пользовательский, иначе встроенный для провайдера.
  static String effectiveKey(AppSettings s) {
    final user = s.apiKey.trim();
    if (user.isNotEmpty) return user;
    return builtInKeyFor(s.provider);
  }

  /// Используется ли встроенный ключ (поле пользователя пустое).
  static bool usesBuiltInKey(AppSettings s) => s.apiKey.trim().isEmpty;

  /// Идёт ли запрос через прокси-воркер: нет своего ключа и задан proxy URL.
  static bool useProxy(AppSettings s) =>
      s.apiKey.trim().isEmpty && proxyUrl.trim().isNotEmpty;

  /// Можно ли в принципе отправить запрос провайдеру [p].
  static bool canUse(AppSettings s, AiProvider p) =>
      s.apiKeyFor(p).trim().isNotEmpty ||
      proxyUrl.trim().isNotEmpty ||
      builtInKeyFor(p).isNotEmpty;

  /// Статус источника API для UI.
  static String keyStatus(AppSettings s) {
    if (s.apiKey.trim().isNotEmpty) return 'Используется ваш ключ';
    if (useProxy(s)) return 'Используется встроенный сервер';
    return builtInKeyFor(s.provider).isNotEmpty
        ? 'Используется встроенный ключ'
        : 'Ключ не задан';
  }

  /// Итоговый base URL.
  static String effectiveBaseUrl(AppSettings s) {
    final user = s.baseUrl.trim();
    if (user.isNotEmpty) return user;
    return defaultBaseUrlFor(s.provider);
  }

  /// Итоговое имя модели.
  static String effectiveModel(AppSettings s) {
    final user = s.model.trim();
    return user.isNotEmpty ? user : defaultModelFor(s.provider);
  }
}

/// Локальная история лекций (shared_preferences, JSON).
class HistoryStore {
  static const _kHistory = 'lecture_history';

  Future<List<SavedLecture>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kHistory);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      final items = list
          .whereType<Map<String, dynamic>>()
          .map(SavedLecture.fromJson)
          .toList();
      items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return items;
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveAll(List<SavedLecture> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _kHistory, jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  Future<void> add(SavedLecture lecture) async {
    final items = await loadAll();
    items.removeWhere((e) => e.id == lecture.id);
    items.insert(0, lecture);
    await _saveAll(items);
  }

  Future<void> updateScore(String id, int percent) async {
    final items = await loadAll();
    for (final l in items) {
      if (l.id == id) {
        l.lastScorePercent = percent;
        break;
      }
    }
    await _saveAll(items);
  }

  Future<void> rename(String id, String title) async {
    final items = await loadAll();
    for (final l in items) {
      if (l.id == id) {
        l.title = title;
        break;
      }
    }
    await _saveAll(items);
  }

  /// Отвязывает все лекции от папки (папка удалена → «Без папки»).
  Future<void> clearFolder(String folderId) async {
    final items = await loadAll();
    var changed = false;
    for (final l in items) {
      if (l.folderId == folderId) {
        l.folderId = null;
        changed = true;
      }
    }
    if (changed) await _saveAll(items);
  }

  Future<void> delete(String id) async {
    final items = await loadAll();
    items.removeWhere((e) => e.id == id);
    await _saveAll(items);
  }

  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kHistory);
  }
}

/// Локальное хранилище папок-предметов (shared_preferences, JSON).
class FolderStore {
  static const _kFolders = 'lecture_folders';

  Future<List<Folder>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kFolders);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map<String, dynamic>>()
          .map(Folder.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveAll(List<Folder> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _kFolders, jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  Future<void> add(Folder folder) async {
    final items = await loadAll();
    items.removeWhere((e) => e.id == folder.id);
    items.add(folder);
    await _saveAll(items);
  }

  Future<void> rename(String id, String name) async {
    final items = await loadAll();
    for (final f in items) {
      if (f.id == id) {
        f.name = name;
        break;
      }
    }
    await _saveAll(items);
  }

  Future<void> updateColor(String id, int color) async {
    final items = await loadAll();
    for (final f in items) {
      if (f.id == id) {
        f.color = color;
        break;
      }
    }
    await _saveAll(items);
  }

  Future<void> delete(String id) async {
    final items = await loadAll();
    items.removeWhere((e) => e.id == id);
    await _saveAll(items);
  }
}
