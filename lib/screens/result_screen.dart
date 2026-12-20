import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../storage.dart';
import 'quiz_screen.dart';

class ResultScreen extends StatelessWidget {
  final SavedLecture lecture;
  final AppSettings settings;
  final List<int?> answers;

  const ResultScreen(
      {super.key,
      required this.lecture,
      required this.settings,
      required this.answers});

  @override
  Widget build(BuildContext context) {
    final quiz = lecture.result.quiz;
    var correct = 0;
    final wrong = <int>[];
    for (var i = 0; i < quiz.length; i++) {
      if (answers[i] == quiz[i].correctIndex) {
        correct++;
      } else {
        wrong.add(i);
      }
    }
    final percent = quiz.isEmpty ? 0 : (correct * 100 / quiz.length).round();
    final theme = Theme.of(context);

    final verdict = percent >= 80
        ? (
            'Отлично! Материал усвоен',
            Icons.emoji_events_outlined,
            Colors.green.shade600
          )
        : percent >= 50
            ? (
                'Неплохо, но стоит повторить',
                Icons.trending_up,
                Colors.orange.shade700
              )
            : (
                'Пока тяжело — давай повторим',
                Icons.replay_outlined,
                Colors.red.shade400
              );

    return Scaffold(
      appBar: AppBar(title: const Text('Результат')),
      body: SafeArea(
          child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(verdict.$2, size: 56, color: verdict.$3),
                  const SizedBox(height: 12),
                  Text('$percent%',
                      style: theme.textTheme.displaySmall
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(
                    '$correct из ${quiz.length} правильных',
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(color: theme.hintColor),
                  ),
                  const SizedBox(height: 8),
                  Text(verdict.$1,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ),
          if (wrong.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('Ошибки для повторения',
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            for (final i in wrong)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Вопрос ${i + 1}',
                          style: theme.textTheme.labelMedium
                              ?.copyWith(color: theme.hintColor)),
                      const SizedBox(height: 4),
                      Text(quiz[i].question,
                          style: theme.textTheme.bodyLarge
                              ?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      Text(
                        'Правильный ответ: ${quiz[i].options[quiz[i].correctIndex]}',
                        style: TextStyle(
                            color: Colors.green.shade700,
                            fontWeight: FontWeight.w600),
                      ),
                      if (answers[i] != null)
                        Text(
                          'Ваш ответ: ${quiz[i].options[answers[i]!]}',
                          style: TextStyle(color: Colors.red.shade400),
                        ),
                      if (quiz[i].explanation.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(quiz[i].explanation,
                            style: theme.textTheme.bodySmall),
                      ],
                    ],
                  ),
                ),
              ),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(context).pushReplacement(MaterialPageRoute(
                  builder: (_) => QuizScreen(
                        lecture: lecture,
                        settings: settings,
                      )));
            },
            icon: const Icon(Icons.replay),
            label: const Text('Пройти заново'),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
            child: const Text('На главную'),
          ),
        ],
      )),
    );
  }
}
