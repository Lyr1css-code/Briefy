import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Информация о свежем релизе.
class ReleaseInfo {
  final String tagName;
  final String version;
  final String body;
  final String apkUrl;
  final String apkName;

  const ReleaseInfo({
    required this.tagName,
    required this.version,
    required this.body,
    required this.apkUrl,
    required this.apkName,
  });
}

enum UpdateStatus { upToDate, available, error }

class UpdateCheckResult {
  final UpdateStatus status;
  final ReleaseInfo? release;
  final String? error;

  const UpdateCheckResult._(this.status, {this.release, this.error});

  const UpdateCheckResult.upToDate() : this._(UpdateStatus.upToDate);
  const UpdateCheckResult.available(ReleaseInfo r)
      : this._(UpdateStatus.available, release: r);
  const UpdateCheckResult.error(String e)
      : this._(UpdateStatus.error, error: e);
}

/// Проверка обновлений через GitHub Releases.
class UpdateService {
  static const repoApi =
      'https://api.github.com/repos/Lyr1css-code/lecture-tutor/releases/latest';

  /// Токен для приватного репозитория (через --dart-define=GITHUB_TOKEN=...).
  /// Для публичного репозитория не нужен.
  static const githubToken = String.fromEnvironment('GITHUB_TOKEN');

  /// Тихая проверка: при любой ошибке возвращает error, сеть не падает.
  static Future<UpdateCheckResult> checkForUpdate() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final current = info.version;

      final resp = await http
          .get(
            Uri.parse(repoApi),
            headers: {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'briefy-app',
              if (githubToken.isNotEmpty)
                'Authorization': 'Bearer $githubToken',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (resp.statusCode == 404) {
        return const UpdateCheckResult.upToDate();
      }
      if (resp.statusCode != 200) {
        return UpdateCheckResult.error(
            'GitHub API вернул ${resp.statusCode}');
      }

      // Ручной разбор, чтобы не тянуть типы GitHub.
      final tag = _extract(resp.body, '"tag_name"');
      final body = _extract(resp.body, '"body"') ?? '';
      if (tag == null) return const UpdateCheckResult.upToDate();

      // Ищем .apk среди assets.
      String? apkUrl;
      var apkName = 'briefy-update.apk';
      final assetsIdx = resp.body.indexOf('"assets"');
      if (assetsIdx >= 0) {
        final section = resp.body.substring(assetsIdx);
        final urlMatch =
            RegExp(r'"browser_download_url"\s*:\s*"([^"]+\.apk)"')
                .firstMatch(section);
        final nameMatch = RegExp(r'"name"\s*:\s*"([^"]+\.apk)"')
            .firstMatch(section);
        apkUrl = urlMatch?.group(1);
        if (nameMatch != null) {
          apkName = nameMatch.group(1)!;
        } else if (apkUrl != null) {
          apkName = apkUrl.split('/').last;
        }
      }
      if (apkUrl == null) {
        return const UpdateCheckResult.upToDate();
      }

      final latest = tag.replaceFirst(RegExp(r'^[vV]'), '');
      if (!_isNewer(latest, current)) {
        return const UpdateCheckResult.upToDate();
      }
      return UpdateCheckResult.available(ReleaseInfo(
        tagName: tag,
        version: latest,
        body: body,
        apkUrl: apkUrl,
        apkName: apkName,
      ));
    } on SocketException {
      return const UpdateCheckResult.error('Нет соединения с интернетом');
    } on TimeoutException {
      return const UpdateCheckResult.error('Таймаут запроса к GitHub');
    } catch (e) {
      return UpdateCheckResult.error('Не удалось проверить обновления: $e');
    }
  }

  /// Скачивает APK во временную папку с прогрессом 0..1.
  static Future<String> downloadApk(
    ReleaseInfo release,
    void Function(double progress) onProgress,
  ) async {
    final tmp = Directory.systemTemp;
    final dest = File('${tmp.path}/${release.apkName}');
    if (await dest.exists()) await dest.delete();

    final req = http.Request('GET', Uri.parse(release.apkUrl));
    if (githubToken.isNotEmpty) {
      req.headers['Authorization'] = 'Bearer $githubToken';
    }
    req.headers['User-Agent'] = 'briefy-app';

    final resp = await http.Client().send(req).timeout(
        const Duration(minutes: 5));
    if (resp.statusCode != 200) {
      throw Exception('Не удалось скачать APK (HTTP ${resp.statusCode})');
    }
    final total = resp.contentLength ?? 0;
    var received = 0;
    final sink = dest.openWrite();
    try {
      await for (final chunk in resp.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress(received / total);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    onProgress(1.0);
    return dest.path;
  }

  /// Открывает системный установщик для скачанного APK.
  static Future<void> installApk(String path) async {
    final result = await OpenFilex.open(path,
        type: 'application/vnd.android.package-archive');
    if (result.type != ResultType.done) {
      throw Exception('Не удалось запустить установщик: ${result.message}');
    }
  }

  /// Извлекает строковое значение по ключу из JSON-текста (без полного парсера).
  static String? _extract(String json, String key) {
    final idx = json.indexOf(key);
    if (idx < 0) return null;
    final colon = json.indexOf(':', idx);
    if (colon < 0) return null;
    final q1 = json.indexOf('"', colon);
    if (q1 < 0) return null;
    final q2 = json.indexOf('"', q1 + 1);
    if (q2 < 0) return null;
    final raw = json.substring(q1 + 1, q2);
    return raw
        .replaceAll('\\n', '\n')
        .replaceAll('\\"', '"')
        .replaceAll('\\\\', '\\');
  }

  /// Сравнение semver-подобных версий "1.2.3" > "1.2.0".
  static bool _isNewer(String latest, String current) {
    List<int> parse(String v) {
      final core = v.split('+').first.split('-').first;
      return core
          .split('.')
          .map((p) => int.tryParse(p) ?? 0)
          .toList();
    }

    final a = parse(latest);
    final b = parse(current);
    final len = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < len; i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      if (av != bv) return av > bv;
    }
    return false;
  }
}
