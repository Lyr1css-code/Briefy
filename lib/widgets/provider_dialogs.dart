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
