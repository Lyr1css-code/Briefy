import 'package:material_ui/material_ui.dart';

/// Компактный bottom sheet «Как это работает» — шпаргалка по интерфейсу.
Future<void> showHelpSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => const _HelpSheet(),
  );
}

class _HelpSheet extends StatelessWidget {
  const _HelpSheet();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Как это работает',
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            const _HelpItem(
              icon: Icons.photo_library_outlined,
              title: 'Фото и текст',
              text:
                  'Загружайте до 10+ страниц конспекта — приложение '
                  'само сожмёт их без потери чёткости букв.',
            ),
            const _HelpItem(
              icon: Icons.help_outline,
              title: 'Пометка [?]',
              text:
                  'Если слово на фото написано неразборчиво, ИИ не '
                  'выдумывает его, а аккуратно помечает [?].',
            ),
            const _HelpItem(
              icon: Icons.fact_check_outlined,
              title: 'Пометка «Проверка»',
              text:
                  'Если включена сверка с Google Search, ИИ проверяет '
                  'факты, даты и формулы и помечает ошибки прямо в '
                  'тексте, а ссылки выводит внизу карточки.',
            ),
            const _HelpItem(
              icon: Icons.schedule_outlined,
              title: 'Лимиты API',
              text:
                  'Если бесплатный лимит закончится, приложение само '
                  'покажет, сколько ждать до его обновления.',
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Понятно'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HelpItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;

  const _HelpItem({
    required this.icon,
    required this.title,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 20, color: theme.colorScheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(text,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.hintColor)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
