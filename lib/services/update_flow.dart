import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'update_service.dart';

/// Проверяет обновления и при наличии новой версии показывает диалог.
/// [silent]=true — без snackbar'ов (автопроверка при запуске),
/// но диалог обновления всё равно показывается.
Future<void> runUpdateCheck(BuildContext context,
    {bool silent = false}) async {
  // OTA-обновление APK актуально только для нативных сборок.
  if (kIsWeb) return;
  UpdateCheckResult result;
  if (!silent) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Проверяю обновления...')));
  }
  result = await UpdateService.checkForUpdate();
  if (!context.mounted) return;

  switch (result.status) {
    case UpdateStatus.error:
      if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(result.error ?? 'Не удалось проверить обновления')));
      }
    case UpdateStatus.upToDate:
      if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Установлена последняя версия')));
      }
    case UpdateStatus.available:
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _UpdateDialog(release: result.release!),
      );
  }
}

class _UpdateDialog extends StatefulWidget {
  final ReleaseInfo release;
  const _UpdateDialog({required this.release});

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _downloading = false;
  double _progress = 0;
  String? _error;

  Future<void> _downloadAndInstall() async {
    setState(() {
      _downloading = true;
      _progress = 0;
      _error = null;
    });
    try {
      final path = await UpdateService.downloadApk(
        widget.release,
        (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      await UpdateService.installApk(path);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final notes = widget.release.body.trim();
    return AlertDialog(
      title: Text('Доступна версия ${widget.release.version}'),
      content: SizedBox(
        width: double.maxFinite,
        child: _downloading
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Скачиваю обновление...'),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: _progress),
                  const SizedBox(height: 8),
                  Text('${(_progress * 100).round()}%',
                      style: theme.textTheme.bodySmall),
                ],
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (notes.isNotEmpty) ...[
                      Text('Что нового:',
                          style: theme.textTheme.titleSmall),
                      const SizedBox(height: 6),
                      Text(notes, style: theme.textTheme.bodyMedium),
                    ] else
                      const Text('Новая версия приложения.'),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!,
                          style: TextStyle(color: Colors.red.shade400)),
                    ],
                  ],
                ),
              ),
      ),
      actions: _downloading
          ? null
          : [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Позже'),
              ),
              FilledButton(
                onPressed: _downloadAndInstall,
                child: const Text('Обновить'),
              ),
            ],
    );
  }
}
