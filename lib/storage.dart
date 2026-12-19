import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Настройки приложения (API-ключ, модель, тема).
class AppSettings {
  final String apiKey; // пусто = использовать defaultApiKey из --dart-define
  final String model;
  final bool darkTheme;

  const AppSettings({
    required this.apiKey,
    required this.model,
    required this.darkTheme,
  });

  AppSettings copyWith({String? apiKey, String? model, bool? darkTheme}) {
    return AppSettings(
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      darkTheme: darkTheme ?? this.darkTheme,
    );
  }
}

class SettingsStore {
  static const _kApiKey = 'gemini_api_key';
  static const _kModel = 'gemini_model';
  static const _kDark = 'dark_theme';
  static const defaultModel = 'gemini-2.5-flash';

  /// Ключ по умолчанию, зашитый через --dart-define=GEMINI_API_KEY=...
  static const defaultApiKey = String.fromEnvironment('GEMINI_API_KEY');

  Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AppSettings(
      apiKey: prefs.getString(_kApiKey) ?? '',
      model: prefs.getString(_kModel) ?? defaultModel,
      darkTheme: prefs.getBool(_kDark) ?? false,
    );
  }

  Future<void> save(AppSettings s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kApiKey, s.apiKey);
    await prefs.setString(_kModel, s.model);
    await prefs.setBool(_kDark, s.darkTheme);
  }

  /// Итоговый ключ: пользовательский, иначе из dart-define.
  static String effectiveKey(AppSettings s) =>
      s.apiKey.trim().isNotEmpty ? s.apiKey.trim() : defaultApiKey;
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

  Future<void> delete(String id) async {
    final items = await loadAll();
    items.removeWhere((e) => e.id == id);
    await _saveAll(items);
  }
}
