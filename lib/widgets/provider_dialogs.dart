import 'package:material_ui/material_ui.dart';

import '../storage.dart';

/// Бейдж возможностей провайдера: «Фото + Текст» / «Только текст».
class CapabilityBadge extends StatelessWidget {
  final AiProvider provider;
  const CapabilityBadge(this.provider, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color =
        provider.vision ? theme.colorScheme.primary : theme.colorScheme.outline;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
              provider.vision
                  ? Icons.photo_camera_outlined
                  : Icons.notes_outlined,
              size: 12,
              color: color),
          const SizedBox(width: 4),
          Text(provider.capabilityLabel,
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// Выбор пользователя в диалоге смены ИИ.
sealed class ProviderChoice {
  const ProviderChoice();
}

/// Переключиться на провайдера и повторить запрос.
class SwitchToProvider extends ProviderChoice {
  final AiProvider provider;
  const SwitchToProvider(this.provider);
}

/// Открыть экран «Настройки».
class OpenAiSettings extends ProviderChoice {
  const OpenAiSettings();
}

/// Диалог «Лимиты <модель> закончились. Переключиться на другую ИИ?».
/// [needsVision] — в запросе есть фото: текстовые модели неактивны.
Future<ProviderChoice?> showProviderSwitchDialog(
  BuildContext context, {
  required AiProvider current,
  required List<AiProvider> alternatives,
  required String details,
  bool unavailable = false,
  bool needsVision = false,
}) {
  return _showChoiceDialog(
    context,
    icon: unavailable ? Icons.cloud_off_outlined : Icons.hourglass_bottom,
    title: unavailable
        ? '${current.label} сейчас недоступна. Переключиться на другую ИИ?'
        : 'Лимиты ${current.label} закончились. '
            'Переключиться на другую ИИ?',
    details: details,
    alternatives: alternatives,
    needsVision: needsVision,
  );
}

/// Мягкое предупреждение: выбрана текстовая модель, а в запросе есть фото.
Future<ProviderChoice?> showVisionRequiredDialog(
  BuildContext context, {
  required AiProvider current,
  required List<AiProvider> alternatives,
}) {
  return _showChoiceDialog(
    context,
    icon: Icons.photo_camera_outlined,
    title: '${current.label} понимает только текст',
    details: 'Чтобы разобрать фото конспекта, нужна модель с поддержкой '
        'фото (Vision). Переключитесь на неё или выберите другую в '
        'настройках.',
    alternatives: alternatives,
    needsVision: true,
  );
}

Future<ProviderChoice?> _showChoiceDialog(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String details,
  required List<AiProvider> alternatives,
  required bool needsVision,
}) {
  return showDialog<ProviderChoice>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      return AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        icon: Icon(icon, color: theme.colorScheme.primary),
        title: Text(title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700)),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (details.isNotEmpty)
                  Text(details,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.hintColor)),
                if (alternatives.isNotEmpty) const SizedBox(height: 14),
                for (final p in alternatives)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: OutlinedButton(
                      key: ValueKey('switch-${p.id}'),
                      onPressed: needsVision && !p.vision
                          ? null
                          : () => Navigator.of(ctx).pop(SwitchToProvider(p)),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text('Переключиться на ${p.label}',
                                overflow: TextOverflow.ellipsis),
                          ),
                          const SizedBox(width: 8),
                          CapabilityBadge(p),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(const OpenAiSettings()),
            child: const Text('Настройки'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Отмена'),
          ),
        ],
      );
    },
  );
}
