import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/changelog.dart';
import '../models.dart';
import '../services/update_flow.dart';
import '../storage.dart';
import '../widgets/help_sheet.dart';
import '../widgets/lecture_tile.dart';
import '../widgets/whats_new.dart';
import 'cards_screen.dart';
import 'folder_screen.dart';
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
  final _folders = FolderStore();
  late Future<(List<Folder>, List<SavedLecture>)> _future;

  /// Палитра цветов для папок.
  static const folderColors = [
    0xFF6C5CE7, // фиолетовый
    0xFF0984E3, // синий
    0xFF00B894, // зелёный
    0xFFE17055, // оранжевый
    0xFFFD79A8, // розовый
    0xFF00CEC9, // бирюзовый
    0xFFFDCB6E, // жёлтый
    0xFF636E72, // серый
  ];

  @override
  void initState() {
    super.initState();
    _reload();
    // Тихая проверка обновлений при запуске, затем онбординг/«Что нового».
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await runUpdateCheck(context, silent: true);
      if (!mounted) return;
      await _runFirstLaunchFlow();
    });
  }

  /// Мини-обучение при первом запуске и единоразовое окно «Что нового»
  /// после обновления версии.
  Future<void> _runFirstLaunchFlow() async {
    final prefs = await SharedPreferences.getInstance();
    String version;
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      version = changelog.first.version;
    }
    final seen = prefs.getBool('onboarding_seen') ?? false;
    final lastVersion = prefs.getString('last_seen_version');

    if (!seen) {
      // Совсем новый пользователь: показываем только мини-обучение
      // и молча фиксируем текущую версию.
      await prefs.setBool('onboarding_seen', true);
      await prefs.setString('last_seen_version', version);
      if (mounted) await showHelpSheet(context);
      return;
    }

    if (lastVersion != null && lastVersion != version) {
      // Обновление после пройденного онбординга — окно «Что нового».
      await prefs.setString('last_seen_version', version);
      if (mounted) await showWhatsNewDialog(context, version);
      return;
    }

    // Онбординг пройден, версия неизвестна — просто фиксируем её.
    if (lastVersion == null) {
      await prefs.setString('last_seen_version', version);
    }
  }

  void _reload() {
    setState(() {
      _future = Future.wait([_folders.loadAll(), _history.loadAll()])
          .then((r) => (r[0] as List<Folder>, r[1] as List<SavedLecture>));
    });
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
          appBar: AppBar(
            title: const Text('Konsvy'),
            bottom: const TabBar(
              tabs: [
                Tab(text: 'Папки'),
                Tab(text: 'Лекции'),
              ],
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.help_outline),
                tooltip: 'Как это работает',
                onPressed: () => showHelpSheet(context),
              ),
              IconButton(
                icon: const Icon(Icons.settings_outlined),
                onPressed: widget.onOpenSettings,
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _openUpload(null),
            icon: const Icon(Icons.add),
            label: const Text('Новая лекция'),
          ),
          body: SafeArea(
            child: FutureBuilder<(List<Folder>, List<SavedLecture>)>(
              future: _future,
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final folders = snap.data!.$1;
                final lectures = snap.data!.$2;
                return TabBarView(
                  children: [
                    _FoldersTab(
                      folders: folders,
                      lectures: lectures,
                      onRefresh: () async => _reload(),
                      onOpenFolder: (f) => _openFolder(f),
                      onOpenUnfiled: _openUnfiled,
                      onCreateFolder: _createFolder,
                      onRenameFolder: _renameFolder,
                      onDeleteFolder: _deleteFolder,
                    ),
                    _LecturesTab(
                      items: lectures,
                      onRefresh: () async => _reload(),
                      onNewLecture: () => _openUpload(null),
                      onOpenLecture: _openLecture,
                      onRenameLecture: _renameLecture,
                      onDeleteLecture: _deleteLecture,
                    ),
                  ],
                );
              },
            ),
          )),
    );
  }

  Future<void> _openUpload(String? folderId) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            UploadScreen(settings: widget.settings, folderId: folderId)));
    _reload();
  }

  Future<void> _openFolder(Folder f) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => FolderScreen(settings: widget.settings, folder: f)));
    _reload();
  }

  Future<void> _openUnfiled() async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => FolderScreen(settings: widget.settings)));
    _reload();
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

  // ---------- Папки ----------

  Future<({String name, int color})?> _folderDialog(
      {String? initialName, int? initialColor}) {
    final controller = TextEditingController(text: initialName ?? '');
    var color = initialColor ?? folderColors.first;
    return showDialog<({String name, int color})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title:
              Text(initialName == null ? 'Новая папка' : 'Переименовать папку'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Название'),
                onChanged: (_) => setDlg(() {}),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final c in folderColors)
                    GestureDetector(
                      onTap: () => setDlg(() => color = c),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: Color(c),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color:
                                color == c ? Colors.white : Colors.transparent,
                            width: 3,
                          ),
                          boxShadow: color == c
                              ? [
                                  BoxShadow(
                                      color: Color(c).withValues(alpha: 0.5),
                                      blurRadius: 6)
                                ]
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Отмена')),
            FilledButton(
                onPressed: controller.text.trim().isEmpty
                    ? null
                    : () => Navigator.pop(
                        ctx, (name: controller.text.trim(), color: color)),
                child: const Text('Сохранить')),
          ],
        ),
      ),
    );
  }

  Future<void> _createFolder() async {
    final draft = await _folderDialog();
    if (draft == null || !mounted) return;
    await _folders.add(Folder(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: draft.name,
      color: draft.color,
      createdAt: DateTime.now(),
    ));
    _reload();
  }

  Future<void> _renameFolder(Folder f) async {
    final draft =
        await _folderDialog(initialName: f.name, initialColor: f.color);
    if (draft == null || !mounted) return;
    if (draft.name != f.name) await _folders.rename(f.id, draft.name);
    if (draft.color != f.color) {
      await _folders.updateColor(f.id, draft.color);
    }
    _reload();
  }

  Future<void> _deleteFolder(Folder f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить папку «${f.name}»?'),
        content: const Text('Сама папка будет удалена, а лекции внутри '
            'переместятся в «Без папки».'),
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
    if (ok != true || !mounted) return;
    await _history.clearFolder(f.id);
    await _folders.delete(f.id);
    _reload();
  }

  // ---------- Лекции ----------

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
              onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Сохранить')),
        ],
      ),
    );
    if (name == null || name.isEmpty || name == l.title || !mounted) {
      return;
    }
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
    if (ok != true || !mounted) return;
    await _history.delete(l.id);
    _reload();
  }
}

// ===================== Вкладка «Папки» =====================

class _FoldersTab extends StatelessWidget {
  final List<Folder> folders;
  final List<SavedLecture> lectures;
  final Future<void> Function() onRefresh;
  final void Function(Folder) onOpenFolder;
  final VoidCallback onOpenUnfiled;
  final VoidCallback onCreateFolder;
  final void Function(Folder) onRenameFolder;
  final void Function(Folder) onDeleteFolder;

  const _FoldersTab({
    required this.folders,
    required this.lectures,
    required this.onRefresh,
    required this.onOpenFolder,
    required this.onOpenUnfiled,
    required this.onCreateFolder,
    required this.onRenameFolder,
    required this.onDeleteFolder,
  });

  @override
  Widget build(BuildContext context) {
    final unfiled = lectures.where((l) => l.folderId == null).length;
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          Text('Предметы',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          for (final f in folders) ...[
            _FolderCard(
              folder: f,
              count: lectures.where((l) => l.folderId == f.id).length,
              onTap: () => onOpenFolder(f),
              onRename: () => onRenameFolder(f),
              onDelete: () => onDeleteFolder(f),
            ),
            const SizedBox(height: 10),
          ],
          _FolderCard(
            folder: null,
            count: unfiled,
            onTap: onOpenUnfiled,
            onRename: null,
            onDelete: null,
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onCreateFolder,
            icon: const Icon(Icons.create_new_folder_outlined),
            label: const Text('Новая папка'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
          ),
          if (folders.isEmpty && unfiled == 0)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Text(
                'Создайте папку для предмета (например, «Ботаника») '
                'и загружайте в неё лекции — всё будет храниться '
                'локально на устройстве.',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Theme.of(context).hintColor),
              ),
            ),
        ],
      ),
    );
  }
}

class _FolderCard extends StatelessWidget {
  final Folder? folder; // null → «Без папки»
  final int count;
  final VoidCallback onTap;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  const _FolderCard({
    required this.folder,
    required this.count,
    required this.onTap,
    this.onRename,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final f = folder;
    final color = f == null ? Theme.of(context).hintColor : Color(f.color);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  f == null ? Icons.folder_off_outlined : Icons.folder_outlined,
                  color: color,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(f?.name ?? 'Без папки',
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      '$count ${_pluralLectures(count)}',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: Theme.of(context).hintColor),
                    ),
                  ],
                ),
              ),
              if (f != null)
                PopupMenuButton<String>(
                  iconSize: 20,
                  padding: EdgeInsets.zero,
                  onSelected: (v) {
                    if (v == 'rename') onRename?.call();
                    if (v == 'delete') onDelete?.call();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                        value: 'rename', child: Text('Переименовать')),
                    PopupMenuItem(value: 'delete', child: Text('Удалить')),
                  ],
                )
              else
                const Icon(Icons.chevron_right, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }

  String _pluralLectures(int n) {
    final m10 = n % 10;
    final m100 = n % 100;
    if (m10 == 1 && m100 != 11) return 'лекция';
    if (m10 >= 2 && m10 <= 4 && (m100 < 10 || m100 >= 20)) {
      return 'лекции';
    }
    return 'лекций';
  }
}

// ===================== Вкладка «Лекции» =====================

class _LecturesTab extends StatelessWidget {
  final List<SavedLecture> items;
  final Future<void> Function() onRefresh;
  final VoidCallback onNewLecture;
  final void Function(SavedLecture) onOpenLecture;
  final void Function(SavedLecture) onRenameLecture;
  final void Function(SavedLecture) onDeleteLecture;

  const _LecturesTab({
    required this.items,
    required this.onRefresh,
    required this.onNewLecture,
    required this.onOpenLecture,
    required this.onRenameLecture,
    required this.onDeleteLecture,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.school_outlined,
                  size: 64, color: Theme.of(context).hintColor),
              const SizedBox(height: 16),
              Text('Konsvy',
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(
                'Загрузите конспект или вставьте текст лекции — '
                'я разберу его в карточки и составлю тест.',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: Theme.of(context).hintColor),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: onNewLecture,
                icon: const Icon(Icons.upload_file_outlined),
                label: const Text('Начать первую лекцию'),
              ),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          _StatsCard(items: items),
          const SizedBox(height: 16),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            LectureTile(
              lecture: items[i],
              onTap: () => onOpenLecture(items[i]),
              onRename: () => onRenameLecture(items[i]),
              onDelete: () => onDeleteLecture(items[i]),
            ),
          ],
        ],
      ),
    );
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
                width: 1, height: 36, color: Theme.of(context).dividerColor),
            Expanded(
              child: _Stat(
                icon: Icons.emoji_events_outlined,
                label: 'Средний балл',
                value: avg == null ? '—' : '$avg%',
              ),
            ),
            Container(
                width: 1, height: 36, color: Theme.of(context).dividerColor),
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
  const _Stat({required this.icon, required this.label, required this.value});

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
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: Theme.of(context).hintColor)),
      ],
    );
  }
}
