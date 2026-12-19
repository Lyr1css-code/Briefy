import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../storage.dart';
import 'result_screen.dart';

class QuizScreen extends StatefulWidget {
  final SavedLecture lecture;
  final AppSettings settings;

  const QuizScreen(
      {super.key, required this.lecture, required this.settings});

  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> {
  final _controller = PageController();
  late List<int?> _answers; // null = не отвечено
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _answers = List.filled(widget.lecture.result.quiz.length, null);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int get _total => widget.lecture.result.quiz.length;

  bool get _answered => _answers[_page] != null;
  bool get _isLast => _page >= _total - 1;
  bool get _allAnswered => _answers.every((a) => a != null);

  void _select(int index) {
    if (_answered) return;
    setState(() => _answers[_page] = index);
  }

  Future<void> _finish() async {
    int correct = 0;
    for (var i = 0; i < _total; i++) {
      if (_answers[i] == widget.lecture.result.quiz[i].correctIndex) {
        correct++;
      }
    }
    final percent = (_total == 0) ? 0 : (correct * 100 / _total).round();
    await HistoryStore()
        .updateScore(widget.lecture.id, percent);
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => ResultScreen(
              lecture: widget.lecture,
              settings: widget.settings,
              answers: List.of(_answers),
            )));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text('Тест · ${_page + 1}/$_total'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Row(
              children: [
                Text('${_page + 1} / $_total',
                    style: theme.textTheme.bodySmall),
                const SizedBox(width: 12),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: _total == 0 ? 0 : (_page + 1) / _total,
                      minHeight: 6,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: PageView.builder(
              controller: _controller,
              itemCount: _total,
              physics: const NeverScrollableScrollPhysics(),
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (context, i) {
                final question = widget.lecture.result.quiz[i];
                final selected = _answers[i];
                final revealed = selected != null;
                final isCorrect =
                    revealed && selected == question.correctIndex;

                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Вопрос ${i + 1}',
                          style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.hintColor,
                              letterSpacing: 0.5)),
                      const SizedBox(height: 8),
                      Text(question.question,
                          style: theme.textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 20),
                      for (var oi = 0; oi < question.options.length; oi++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _OptionTile(
                            index: oi,
                            text: question.options[oi],
                            revealed: revealed,
                            selected: selected == oi,
                            isCorrectOption: question.correctIndex == oi,
                            onTap: () {
                              if (i == _page) _select(oi);
                            },
                          ),
                        ),
                      if (revealed && question.explanation.isNotEmpty)
                        Card(
                          color: isCorrect
                              ? Colors.green.withValues(alpha: 0.08)
                              : Colors.orange.withValues(alpha: 0.08),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  isCorrect
                                      ? Icons.check_circle_outline
                                      : Icons.info_outline,
                                  size: 20,
                                  color: isCorrect
                                      ? Colors.green.shade700
                                      : Colors.orange.shade800,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(question.explanation,
                                      style: theme.textTheme.bodyMedium),
                                ),
                              ],
                            ),
                          ),
                        ),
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
                      onPressed: _isLast
                          ? (_allAnswered ? _finish : null)
                          : (_answered
                              ? () => _controller.nextPage(
                                  duration:
                                      const Duration(milliseconds: 250),
                                  curve: Curves.easeOut)
                              : null),
                      child: Text(_isLast ? 'Завершить тест' : 'Далее'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  final int index;
  final String text;
  final bool revealed;
  final bool selected;
  final bool isCorrectOption;
  final VoidCallback onTap;

  const _OptionTile({
    required this.index,
    required this.text,
    required this.revealed,
    required this.selected,
    required this.isCorrectOption,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Color? bg;
    Color? border;
    Color? fg;
    IconData? trailing;

    if (revealed) {
      if (isCorrectOption) {
        bg = Colors.green.withValues(alpha: 0.12);
        border = Colors.green.shade400;
        trailing = Icons.check_circle;
        fg = Colors.green.shade800;
      } else if (selected) {
        bg = Colors.red.withValues(alpha: 0.10);
        border = Colors.red.shade300;
        trailing = Icons.cancel;
        fg = Colors.red.shade700;
      }
    } else if (selected) {
      bg = theme.colorScheme.primary.withValues(alpha: 0.10);
      border = theme.colorScheme.primary;
    }

    return Material(
      color: bg ?? theme.cardTheme.color ?? theme.cardColor,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: revealed ? null : onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: border ?? theme.dividerColor,
              width: selected || (revealed && isCorrectOption) ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: revealed && isCorrectOption
                    ? Colors.green.shade400
                    : (selected && !revealed
                        ? theme.colorScheme.primary
                        : theme.colorScheme.surfaceContainerHighest),
                child: Text(
                  String.fromCharCode(65 + index), // A, B, C, D
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: revealed && isCorrectOption
                          ? Colors.white
                          : (selected && !revealed
                              ? Colors.white
                              : theme.colorScheme.onSurfaceVariant)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(text,
                    style: theme.textTheme.bodyLarge?.copyWith(
                        color: fg, fontWeight: FontWeight.w500)),
              ),
              if (trailing != null)
                Icon(trailing, color: fg ?? Colors.green.shade600, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}
