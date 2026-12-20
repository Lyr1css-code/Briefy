import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Провайдер ИИ.
enum AiProvider { gemini, openai }

/// Стиль объяснения в промпте.
enum ExplainStyle { simple, brief, exam }

/// Масштаб шрифта карточек.
enum FontScale { compact, normal, large }

/// Режим темы.
enum ThemeChoice { system, light, dark }

/// Настройки приложения.
class AppSettings {
  final AiProvider provider;
  final String apiKey; // пусто = использовать встроенный ключ из --dart-define
  final String baseUrl; // для OpenAI-совместимого провайдера
  final String model;
  final ThemeChoice theme;
  final ExplainStyle explainStyle;
  final FontScale fontScale;

  /// Сверять факты с интернетом через Google Search (только Gemini).
  final bool googleSearch;

  const AppSettings({
    this.provider = AiProvider.gemini,
    this.apiKey = '',
    this.baseUrl = '',
    this.model = '',
    this.theme = ThemeChoice.system,
    this.explainStyle = ExplainStyle.simple,
    this.fontScale = FontScale.normal,
    this.googleSearch = true,
  });

  AppSettings copyWith({
    AiProvider? provider,
    String? apiKey,
    String? baseUrl,
    String? model,
    ThemeChoice? theme,
    ExplainStyle? explainStyle,
    FontScale? fontScale,
    bool? googleSearch,
  }) {
    return AppSettings(
      provider: provider ?? this.provider,
      apiKey: apiKey ?? this.apiKey,
      baseUrl: baseUrl ?? this.baseUrl,
      model: model ?? this.model,
      theme: theme ?? this.theme,
      explainStyle: explainStyle ?? this.explainStyle,
      fontScale: fontScale ?? this.fontScale,
      googleSearch: googleSearch ?? this.googleSearch,
    );
  }
}

class SettingsStore {
  static const _kProvider = 'ai_provider';
  static const _kApiKey = 'ai_api_key';
  static const _kBaseUrl = 'ai_base_url';
  static const _kModel = 'ai_model';
  static const _kTheme = 'theme_choice';
  static const _kStyle = 'explain_style';
  static const _kFontScale = 'font_scale';
  static const _kGoogleSearch = 'google_search';

  // --- Встроенные значения из --dart-define ---
  static const geminiApiKey = String.fromEnvironment('GEMINI_API_KEY');
  static const openAiApiKey = String.fromEnvironment('OPENAI_API_KEY');
  static const envDefaultProvider = String.fromEnvironment('DEFAULT_PROVIDER');
  static const envBaseUrl = String.fromEnvironment('DEFAULT_BASE_URL');
  static const envModel = String.fromEnvironment('DEFAULT_MODEL');
  static const proxyUrl = String.fromEnvironment('DEFAULT_PROXY_URL');

  static const defaultGeminiModel = 'gemini-2.5-flash';
  static const defaultOpenAiModel = 'deepseek/deepseek-chat-v3-0324:free';
  static const defaultBaseUrl = 'https://openrouter.ai/api/v1';

  static AiProvider defaultProvider() {
    final p = envDefaultProvider.trim().toLowerCase();
    if (p == 'openai' || p == 'openai_compatible') return AiProvider.openai;
    return AiProvider.gemini;
  }

  /// Модель по умолчанию для провайдера.
  static String defaultModelFor(AiProvider p) {
    final env = envModel.trim();
    if (env.isNotEmpty) return env;
    return p == AiProvider.gemini ? defaultGeminiModel : defaultOpenAiModel;
  }

  /// Base URL по умолчанию для OpenAI-совместимого провайдера.
  static String defaultBaseUrlFor() {
    final env = envBaseUrl.trim();
    return env.isNotEmpty ? env : defaultBaseUrl;
  }

  Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final providerRaw = prefs.getString(_kProvider);
    final provider = providerRaw == null
        ? defaultProvider()
        : (providerRaw == 'openai' ? AiProvider.openai : AiProvider.gemini);
    return AppSettings(
      provider: provider,
      apiKey: prefs.getString(_kApiKey) ?? '',
      baseUrl: prefs.getString(_kBaseUrl) ?? '',
      model: prefs.getString(_kModel) ?? '',
      theme: ThemeChoice.values[prefs.getInt(_kTheme) ?? 0],
      explainStyle: ExplainStyle.values[prefs.getInt(_kStyle) ?? 0],
      fontScale: FontScale.values[prefs.getInt(_kFontScale) ?? 1],
      googleSearch: prefs.getBool(_kGoogleSearch) ?? true,
    );
  }

  Future<void> save(AppSettings s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _kProvider, s.provider == AiProvider.gemini ? 'gemini' : 'openai');
    await prefs.setString(_kApiKey, s.apiKey);
    await prefs.setString(_kBaseUrl, s.baseUrl);
    await prefs.setString(_kModel, s.model);
    await prefs.setInt(_kTheme, s.theme.index);
    await prefs.setInt(_kStyle, s.explainStyle.index);
    await prefs.setInt(_kFontScale, s.fontScale.index);
    await prefs.setBool(_kGoogleSearch, s.googleSearch);
  }

  /// Итоговый API-ключ: пользовательский, иначе встроенный для провайдера.
  static String effectiveKey(AppSettings s) {
    final user = s.apiKey.trim();
    if (user.isNotEmpty) return user;
    return s.provider == AiProvider.gemini ? geminiApiKey : openAiApiKey;
  }

  /// Используется ли встроенный ключ (поле пользователя пустое).
  static bool usesBuiltInKey(AppSettings s) => s.apiKey.trim().isEmpty;

  /// Идёт ли запрос через прокси-воркер: нет своего ключа и задан proxy URL.
  static bool useProxy(AppSettings s) =>
      s.apiKey.trim().isEmpty && proxyUrl.trim().isNotEmpty;

  /// Статус источника API для UI.
  static String keyStatus(AppSettings s) {
    if (s.apiKey.trim().isNotEmpty) return 'Используется ваш ключ';
    if (useProxy(s)) return 'Используется встроенный сервер';
    final builtIn =
        s.provider == AiProvider.gemini ? geminiApiKey : openAiApiKey;
    return builtIn.isNotEmpty
        ? 'Используется встроенный ключ'
        : 'Ключ не задан';
  }

  /// Итоговый base URL.
  static String effectiveBaseUrl(AppSettings s) {
    final user = s.baseUrl.trim();
    if (user.isNotEmpty) return user;
    return defaultBaseUrlFor();
  }

  /// Итоговое имя модели.
  static String effectiveModel(AppSettings s) {
    final user = s.model.trim();
    return user.isNotEmpty ? user : defaultModelFor(s.provider);
  }

  /// Встроенный ключ для текущего провайдера (для кнопки «сбросить»).
  static String builtInKeyFor(AiProvider p) =>
      p == AiProvider.gemini ? geminiApiKey : openAiApiKey;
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
