import 'package:material_ui/material_ui.dart';

import '../models.dart';

/// Карточка сохранённой лекции: название, статистика, балл, меню ⋮.
class LectureTile extends StatelessWidget {
  final SavedLecture lecture;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  const LectureTile({
    super.key,
    required this.lecture,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final l = lecture;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(l.title,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  if (l.lastScorePercent != null)
                    ScoreChip(percent: l.lastScorePercent!),
                  PopupMenuButton<String>(
                    iconSize: 20,
                    padding: EdgeInsets.zero,
                    onSelected: (v) {
                      if (v == 'rename') onRename();
                      if (v == 'delete') onDelete();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                          value: 'rename', child: Text('Переименовать')),
                      PopupMenuItem(
                          value: 'delete', child: Text('Удалить')),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${l.result.cards.length} карточек · '
                '${l.result.quiz.length} вопросов · '
                '${_fmtDate(l.createdAt)}',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Theme.of(context).hintColor),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _fmtDate(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$day.$m.${d.year}';
  }
}

class ScoreChip extends StatelessWidget {
  final int percent;
  const ScoreChip({super.key, required this.percent});

  @override
  Widget build(BuildContext context) {
    final color = percent >= 80
        ? Colors.green
        : percent >= 50
            ? Colors.orange
            : Colors.red;
    return Container(
      margin: const EdgeInsets.only(right: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text('$percent%',
          style: TextStyle(
              fontSize: 13, fontWeight: FontWeight.w700, color: color)),
    );
  }
}
