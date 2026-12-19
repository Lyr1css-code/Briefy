import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/update_flow.dart';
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
    // Тихая проверка обновлений при запуске.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) runUpdateCheck(context, silent: true);
    });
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
        title: const Text('Briefy'),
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
                    Text('Briefy',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    Text(
                      'Загрузите конспект или вставьте текст лекции — '
                      'я разберу его в карточки и составлю тест.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).hintColor),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: () async {
                        await Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) =>
                                UploadScreen(settings: widget.settings)));
                        _reload();
                      },
                      icon: const Icon(Icons.upload_file_outlined),
                      label: const Text('Начать первую лекцию'),
                    ),
                  ],
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                _StatsCard(items: items),
                const SizedBox(height: 16),
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _LectureTile(
                    lecture: items[i],
                    onTap: () => _openLecture(items[i]),
                    onDelete: () async {
                      await _history.delete(items[i].id);
                      _reload();
                    },
                  ),
                ],
              ],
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
}

class _StatsCard extends StatelessWidget {
  final List<SavedLecture> items;
  const _StatsCard({required this.items});

  @override
  Widget build(BuildContext context) {
    final scored = items.where((l) => l.lastScorePercent != null).toList();
    final avg = scored.isEmpty
        ? null
        : scored.fold<int>(0, (s, l) => s + l.lastScorePercent!) ~/
            scored.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Row(
          children: [
            Expanded(
              child: _Stat(
                icon: Icons.menu_book_outlined,
                label: 'Лекций разобрано',
                value: '${items.length}',
              ),
            ),
            Container(
                width: 1,
                height: 36,
                color: Theme.of(context).dividerColor),
            Expanded(
              child: _Stat(
                icon: Icons.emoji_events_outlined,
                label: 'Средний балл',
                value: avg == null ? '—' : '$avg%',
              ),
            ),
            Container(
                width: 1,
                height: 36,
                color: Theme.of(context).dividerColor),
            Expanded(
              child: _Stat(
                icon: Icons.quiz_outlined,
                label: 'Тестов пройдено',
                value: '${scored.length}',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _Stat(
      {required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icon, size: 22, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 6),
        Text(value,
            style: Theme.of(context)
                .textTheme
                .titleLarge
                ?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).hintColor)),
      ],
    );
  }
}

class _LectureTile extends StatelessWidget {
  final SavedLecture lecture;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _LectureTile(
      {required this.lecture, required this.onTap, required this.onDelete});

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
                    _ScoreChip(percent: l.lastScorePercent!),
                  PopupMenuButton<String>(
                    iconSize: 20,
                    padding: EdgeInsets.zero,
                    onSelected: (v) {
                      if (v == 'delete') onDelete();
                    },
                    itemBuilder: (_) => const [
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
