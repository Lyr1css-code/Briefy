import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../storage.dart';
import 'cards_screen.dart';
import 'quiz_screen.dart';
import 'upload_screen.dart';

class HomeScreen extends StatefulWidget {
  final AppSettings settings;
  final VoidCallback onOpenSettings;

  const HomeScreen(
      {super.key, required this.settings, required this.onOpenSettings});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _history = HistoryStore();
  late Future<List<SavedLecture>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = _history.loadAll();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Мои лекции'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: widget.onOpenSettings,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => UploadScreen(settings: widget.settings)));
          _reload();
        },
        icon: const Icon(Icons.add),
        label: const Text('Новая лекция'),
      ),
      body: FutureBuilder<List<SavedLecture>>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = snap.data!;
          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.school_outlined,
                        size: 64,
                        color: Theme.of(context).hintColor),
                    const SizedBox(height: 16),
                    Text('Пока пусто',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(
                      'Загрузите конспект или вставьте текст лекции — '
                      'я разберу его в карточки и составлю тест.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).hintColor),
                    ),
                  ],
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final l = items[i];
                return Card(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _openLecture(l),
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
                                        ?.copyWith(
                                            fontWeight: FontWeight.w700)),
                              ),
                              if (l.lastScorePercent != null)
                                _ScoreChip(percent: l.lastScorePercent!),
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
              },
            ),
          );
        },
      ),
    );
  }

  Future<void> _openLecture(SavedLecture l) async {
    final retake = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => CardsScreen(lecture: l, settings: widget.settings)));
    if (!mounted) return;
    if (retake == true) {
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => QuizScreen(lecture: l, settings: widget.settings)));
      _reload();
    } else {
      _reload();
    }
  }

  String _fmtDate(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$day.$m.${d.year}';
  }
}

class _ScoreChip extends StatelessWidget {
  final int percent;
  const _ScoreChip({required this.percent});

  @override
  Widget build(BuildContext context) {
    final color = percent >= 80
        ? Colors.green
        : percent >= 50
            ? Colors.orange
            : Colors.red;
    return Container(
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
