import 'update_types.dart';

export 'update_types.dart';

/// Web-заглушка: OTA-установка APK недоступна в браузере.
/// PWA обновляется перезагрузкой страницы.
class UpdateService {
  static const githubToken = '';

  static Future<UpdateCheckResult> checkForUpdate() async {
    return const UpdateCheckResult.upToDate();
  }

  static Future<String> downloadApk(
    ReleaseInfo release,
    void Function(double progress) onProgress,
  ) {
    throw UnsupportedError('Скачивание APK недоступно в веб-версии');
  }

  static Future<void> installApk(String path) {
    throw UnsupportedError('Установка APK недоступна в веб-версии');
  }
}
