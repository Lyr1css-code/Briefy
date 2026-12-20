import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../storage.dart';
import '../widgets/lecture_tile.dart';
import 'cards_screen.dart';
import 'quiz_screen.dart';
import 'upload_screen.dart';

/// Экран папки-предмета. [folder] == null → раздел «Без папки».
class FolderScreen extends StatefulWidget {
  final AppSettings settings;
  final Folder? folder;

  const FolderScreen({super.key, required this.settings, this.folder});

  @override
  State<FolderScreen> createState() => _FolderScreenState();
}

class _FolderScreenState extends State<FolderScreen> {
  final _history = HistoryStore();
  late Future<List<SavedLecture>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = _history.loadAll().then((all) => all
          .where((l) => l.folderId == widget.folder?.id)
          .toList());
    });
  }

  @override
  Widget build(BuildContext context) {
    final folder = widget.folder;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Icon(
              folder == null
                  ? Icons.folder_off_outlined
                  : Icons.folder_outlined,
              color: folder == null
                  ? Theme.of(context).hintColor
                  : Color(folder.color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(folder?.name ?? 'Без папки',
                  overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => UploadScreen(
                  settings: widget.settings, folderId: folder?.id)));
          _reload();
        },
        icon: const Icon(Icons.add),
        label: const Text('Добавить лекцию'),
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
                    Icon(Icons.folder_open_outlined,
                        size: 56,
                        color: Theme.of(context).hintColor),
                    const SizedBox(height: 12),
                    Text(
                      folder == null
                          ? 'Здесь будут лекции без папки'
                          : 'В папке пока нет лекций',
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: Theme.of(context).hintColor),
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
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  LectureTile(
                    lecture: items[i],
                    onTap: () => _openLecture(items[i]),
                    onRename: () => _renameLecture(items[i]),
                    onDelete: () => _deleteLecture(items[i]),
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
    }
    _reload();
  }

  Future<void> _renameLecture(SavedLecture l) async {
    final controller = TextEditingController(text: l.title);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Переименовать лекцию'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Название'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () =>
                  Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Сохранить')),
        ],
      ),
    );
    if (name == null || name.isEmpty || name == l.title) return;
    await _history.rename(l.id, name);
    _reload();
  }

  Future<void> _deleteLecture(SavedLecture l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить лекцию?'),
        content: Text('«${l.title}» будет удалена безвозвратно.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Удалить')),
        ],
      ),
    );
    if (ok != true) return;
    await _history.delete(l.id);
    _reload();
  }
}
