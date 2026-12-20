import 'package:material_ui/material_ui.dart';

import '../data/changelog.dart';

/// Единоразовый диалог «Что нового в vX.X.X» после обновления приложения.
Future<void> showWhatsNewDialog(BuildContext context, String version) {
  // Ищем запись для текущей версии; если нет — берём самую свежую.
  final note = changelog.firstWhere(
    (r) => r.version == version,
    orElse: () => changelog.isNotEmpty
        ? changelog.first
        : ReleaseNote(version: version, title: '', bullets: const []),
  );
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Theme.of(ctx)
                  .colorScheme
                  .primary
                  .withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.celebration_outlined,
                color: Theme.of(ctx).colorScheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text('Что нового в v${note.version}',
                style: Theme.of(ctx)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (note.title.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(note.title,
                      style: Theme.of(ctx)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ),
              for (final b in note.bullets)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Icon(Icons.circle,
                            size: 6, color: Theme.of(ctx).hintColor),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(b,
                            style: Theme.of(ctx).textTheme.bodyMedium),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Круто, понятно!'),
          ),
        ),
      ],
    ),
  );
}
