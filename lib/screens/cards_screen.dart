import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../storage.dart';
import 'quiz_screen.dart';

class CardsScreen extends StatefulWidget {
  final SavedLecture lecture;
  final AppSettings settings;

  const CardsScreen({super.key, required this.lecture, required this.settings});

  @override
  State<CardsScreen> createState() => _CardsScreenState();
}

class _CardsScreenState extends State<CardsScreen> {
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Блок «Источники проверки» — groundingMetadata от Google Search.
  Widget _sourcesBlock(BuildContext context) {
    final theme = Theme.of(context);
    final sources = widget.lecture.result.sources;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.travel_explore_outlined,
                  size: 16, color: theme.hintColor),
              const SizedBox(width: 6),
              Text('Источники проверки',
                  style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.hintColor,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5)),
            ],
          ),
          const SizedBox(height: 8),
          for (final s in sources)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('• $s',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.hintColor, height: 1.4)),
            ),
        ],
      ),
    );
  }

  /// «Ответила: Gemini · gemini-2.5-flash» — из provider_used.
  String? get _modelCaption {
    final r = widget.lecture.result;
    final id = r.providerUsed;
    if (id == null || id.isEmpty) return null;
    final name = AiProvider.fromId(id)?.label ?? id;
    final model = r.modelUsed;
    return model == null || model.isEmpty
        ? 'Ответила: $name'
        : 'Ответила: $name · $model';
  }

  @override
  Widget build(BuildContext context) {
    final cards = widget.lecture.result.cards;
    final total = cards.length;
    final isLast = _page >= total - 1;

    return Scaffold(
      appBar: AppBar(
        title:
            Text(widget.lecture.result.title, overflow: TextOverflow.ellipsis),
      ),
      body: SafeArea(
          child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Row(
              children: [
                Text('${_page + 1} / $total',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(width: 12),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: total == 0 ? 0 : (_page + 1) / total,
                      minHeight: 6,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_modelCaption != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(_modelCaption!,
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: Theme.of(context).hintColor)),
              ),
            ),
          Expanded(
            child: PageView.builder(
              controller: _controller,
              itemCount: total,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (context, i) {
                final c = cards[i];
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Карточка ${i + 1}',
                          style: Theme.of(context)
                              .textTheme
                              .labelMedium
                              ?.copyWith(
                                  color: Theme.of(context).hintColor,
                                  letterSpacing: 0.5)),
                      const SizedBox(height: 8),
                      Text(c.topic,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 16),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Text(c.explanation,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyLarge
                                  ?.copyWith(height: 1.5)),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border(
                            left: BorderSide(
                                color: Theme.of(context).colorScheme.primary,
                                width: 4),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Запомни',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                    letterSpacing: 0.5)),
                            const SizedBox(height: 4),
                            Text(c.takeaway,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                      if (i == total - 1 &&
                          widget.lecture.result.sources.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _sourcesBlock(context),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Row(
                children: [
                  if (_page > 0)
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _controller.previousPage(
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeOut),
                        child: const Text('Назад'),
                      ),
                    ),
                  if (_page > 0) const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: isLast
                          ? () async {
                              final nav = Navigator.of(context);
                              final retake =
                                  await nav.push<bool>(MaterialPageRoute(
                                      builder: (_) => QuizScreen(
                                            lecture: widget.lecture,
                                            settings: widget.settings,
                                          )));
                              if (!mounted) return;
                              if (retake == true) {
                                nav.pop(true);
                              }
                            }
                          : () => _controller.nextPage(
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeOut),
                      child: Text(isLast ? 'Перейти к тесту' : 'Далее'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      )),
    );
  }
}
