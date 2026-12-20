import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/ai_service.dart';
import '../services/file_parser.dart';
import '../services/gemini.dart';
import '../storage.dart';
import 'cards_screen.dart';

class UploadScreen extends StatefulWidget {
  final AppSettings settings;
  final String? folderId;

  const UploadScreen({super.key, required this.settings, this.folderId});

  @override
  State<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends State<UploadScreen> {
  final _textController = TextEditingController();
  String? _fileName;
  String? _fileExt;
  int? _fileSize;
  String? _pickedText;
  int _quizCount = 10;
  bool _loading = false;
  String _status = '';
  String? _error;
  bool _truncated = false;
  Timer? _statusTimer;
  int _statusStep = 0;

  static const _statusSteps = [
    'Анализируем лекцию…',
    'Выделяем главную теорию…',
    'Готовим тест…',
  ];

  @override
  void dispose() {
    _textController.dispose();
    _statusTimer?.cancel();
    super.dispose();
  }

  String get _manualText => _textController.text.trim();
  String get _sourceName =>
      _fileName ?? (_manualText.isNotEmpty ? 'Вставленный текст' : '');
  String get _sourceText => (_pickedText ?? _manualText);

  bool get _canAnalyze =>
      !_loading && _sourceText.isNotEmpty && _sourceName.isNotEmpty;

  void _startStatusRotation() {
    _statusStep = 0;
    _statusTimer?.cancel();
    _statusTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      setState(() {
        _statusStep = (_statusStep + 1) % _statusSteps.length;
        _status = _statusSteps[_statusStep];
      });
    });
  }

  void _stopStatusRotation() {
    _statusTimer?.cancel();
    _statusTimer = null;
  }

  Future<void> _pickFile() async {
    setState(() {
      _error = null;
      _status = 'Читаем файл…';
    });
    try {
      final res = await FileParser.pickAndParse();
      if (res == null) {
        setState(() => _status = '');
        return;
      }
      if (res.error != null) {
        setState(() {
          _error = res.errorMessage;
          _status = '';
        });
        return;
      }
      setState(() {
        _pickedText = res.text;
        _fileName = res.fileName ?? 'Файл';
        _fileExt = res.fileName != null && res.fileName!.contains('.')
            ? res.fileName!.split('.').last.toLowerCase()
            : null;
        _fileSize = res.fileSize;
        _truncated = res.truncated;
        _textController.clear();
        _status = '';
        _error = null;
      });
    } catch (e) {
      setState(() {
        _error = 'Не удалось обработать файл: $e';
        _status = '';
      });
    }
  }

  Future<void> _analyze() async {
    final apiKey = SettingsStore.effectiveKey(widget.settings);
    if (apiKey.isEmpty) {
      setState(() => _error =
          'Не задан API-ключ. Откройте настройки и введите ключ.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _status = _statusSteps.first;
    });
    _startStatusRotation();
    try {
      final result = await AiService.analyze(
        settings: widget.settings,
        lectureText: _sourceText,
        sourceName: _sourceName,
        quizCount: _quizCount,
      );
      if (!mounted) return;
      final saved = SavedLecture(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        title: result.title.isNotEmpty ? result.title : _sourceName,
        folderId: widget.folderId,
        createdAt: DateTime.now(),
        result: result,
      );
      await HistoryStore().add(saved);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(MaterialPageRoute(
          builder: (_) =>
              CardsScreen(lecture: saved, settings: widget.settings)));
    } on GeminiException catch (e) {
      setState(() {
        _error = e.message;
        _status = '';
      });
    } catch (e) {
      setState(() {
        _error = 'Что-то пошло не так: $e';
        _status = '';
      });
    } finally {
      _stopStatusRotation();
      if (mounted) setState(() => _loading = false);
    }
  }

  String _fmtSize(int? bytes) {
    if (bytes == null) return '';
    if (bytes < 1024) return '$bytes Б';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} КБ';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} МБ';
  }

  IconData _fileIcon(String? ext) {
    switch (ext) {
      case 'pdf':
        return Icons.picture_as_pdf_outlined;
      case 'docx':
        return Icons.article_outlined;
      case 'txt':
        return Icons.notes_outlined;
      default:
        return Icons.description_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Новая лекция')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // --- Зона загрузки файла ---
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: _loading ? null : _pickFile,
                    icon: const Icon(Icons.upload_file_outlined),
                    label: const Text('Выбрать файл (.txt, .pdf, .docx)'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      side: BorderSide(
                          color:
                              theme.colorScheme.outlineVariant),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                  if (_fileName != null) ...[
                    const SizedBox(height: 14),
                    Divider(color: theme.dividerColor, height: 1),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary
                                .withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(_fileIcon(_fileExt),
                              color: theme.colorScheme.primary),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.start,
                            children: [
                              Text(_fileName!,
                                  style: theme.textTheme.bodyMedium
                                      ?.copyWith(
                                          fontWeight:
                                              FontWeight.w600),
                                  overflow: TextOverflow.ellipsis),
                              Text(
                                [
                                  if (_fileExt != null)
                                    _fileExt!.toUpperCase(),
                                  _fmtSize(_fileSize),
                                  '${_pickedText!.length} символов',
                                ].where((s) => s.isNotEmpty).join(' · '),
                                style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.hintColor),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(() {
                            _pickedText = null;
                            _fileName = null;
                            _fileExt = null;
                            _fileSize = null;
                            _truncated = false;
                          }),
                        ),
                      ],
                    ),
                    if (_truncated)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          'Текст обрезан до $maxTextLength символов — этого '
                          'хватит для качественного разбора.',
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.orange.shade700),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          // --- Ручной ввод ---
          Text('или вставьте текст вручную',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.hintColor)),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: TextField(
                controller: _textController,
                maxLines: 10,
                minLines: 6,
                enabled: !_loading,
                decoration: const InputDecoration(
                  hintText:
                      'Вставьте сюда текст лекции, конспекта или методички...',
                  border: InputBorder.none,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ),
          const SizedBox(height: 20),
          // --- Выбор числа вопросов ---
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Вопросов в тесте',
                      style: theme.textTheme.titleSmall),
                  const SizedBox(height: 10),
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 5, label: Text('5')),
                      ButtonSegment(value: 10, label: Text('10')),
                      ButtonSegment(value: 15, label: Text('15')),
                    ],
                    selected: {_quizCount},
                    onSelectionChanged: _loading
                        ? null
                        : (s) => setState(() => _quizCount = s.first),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          // --- Статус / ошибка ---
          if (_status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  const SizedBox(
                      width: 18,
                      height: 18,
                      child:
                          CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(_status,
                        style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                color: Colors.red.withValues(alpha: 0.08),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.error_outline,
                          color: Colors.red.shade400, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(_error!,
                            style:
                                TextStyle(color: Colors.red.shade700)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          FilledButton.icon(
            onPressed: _canAnalyze ? _analyze : null,
            icon: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.auto_awesome),
            label: Text(_loading ? 'Разбираю...' : 'Разобрать'),
          ),
        ],
      ),
    );
  }
}
