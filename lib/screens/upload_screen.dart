import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/ai_service.dart';
import '../services/file_parser.dart';
import '../services/gemini.dart';
import '../storage.dart';
import '../widgets/provider_dialogs.dart';
import 'cards_screen.dart';
import 'settings_screen.dart';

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

  /// Фото страниц лекции в порядке следования (можно переставлять).
  final List<ParseResult> _images = [];
  int _quizCount = 10;
  late bool _googleSearch;

  /// Актуальные настройки: ИИ можно сменить прямо из диалогов экрана.
  late AppSettings _settings;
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
  void initState() {
    super.initState();
    _settings = widget.settings;
    _googleSearch = _settings.googleSearch;
    // Экран папки может передать устаревшие настройки (ИИ сменили в диалоге).
    _reloadSettings();
  }

  @override
  void dispose() {
    _textController.dispose();
    _statusTimer?.cancel();
    super.dispose();
  }

  String get _manualText => _textController.text.trim();
  String get _sourceName =>
      _fileName ??
      (_images.isNotEmpty
          ? 'Фото конспекта (${_images.length} стр.)'
          : (_manualText.isNotEmpty ? 'Вставленный текст' : ''));

  /// При фото ручной текст уходит как дополнительный контекст к страницам.
  String get _sourceText =>
      _images.isNotEmpty ? _manualText : (_pickedText ?? _manualText);

  bool get _hasPhotos => _images.isNotEmpty;

  bool get _canAnalyze =>
      !_loading &&
      _sourceName.isNotEmpty &&
      (_hasPhotos || _sourceText.isNotEmpty);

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
        if (res.isImage) {
          // Фото добавляем в список страниц; документ/текст сбрасываем.
          _images.add(res);
          _pickedText = null;
          _fileName = null;
          _fileExt = null;
          _fileSize = null;
          _truncated = false;
        } else {
          _images.clear();
          _pickedText = res.text;
          _fileName = res.fileName ?? 'Файл';
          _fileExt = res.fileName != null && res.fileName!.contains('.')
              ? res.fileName!.split('.').last.toLowerCase()
              : null;
          _fileSize = res.fileSize;
          _truncated = res.truncated;
          _textController.clear();
        }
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

  /// Множественный выбор фото — добавляем в конец списка страниц.
  Future<void> _addPhotos() async {
    if (_loading) return;
    setState(() {
      _error = null;
      _status = 'Выбираем фото…';
    });
    try {
      final imgs = await FileParser.pickImages();
      if (!mounted) return;
      if (imgs.isEmpty) {
        setState(() => _status = '');
        return;
      }
      setState(() {
        _images.addAll(imgs);
        _pickedText = null;
        _fileName = null;
        _fileExt = null;
        _fileSize = null;
        _truncated = false;
        _status = '';
        _error = null;
      });
    } catch (e) {
      setState(() {
        _error = 'Не удалось выбрать фото: $e';
        _status = '';
      });
    }
  }

  void _movePhoto(int index, int delta) {
    final j = index + delta;
    if (j < 0 || j >= _images.length) return;
    setState(() {
      final tmp = _images[index];
      _images[index] = _images[j];
      _images[j] = tmp;
    });
  }

  void _removePhoto(int index) {
    setState(() => _images.removeAt(index));
  }

  Future<void> _reloadSettings() async {
    final s = await SettingsStore().load();
    if (!mounted) return;
    setState(() {
      _settings = s;
      _googleSearch = s.googleSearch;
    });
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            SettingsScreen(settings: _settings, onChanged: _reloadSettings)));
    await _reloadSettings();
  }

  Future<void> _switchProvider(AiProvider p) async {
    final s = _settings.copyWith(provider: p);
    await SettingsStore().save(s);
    if (!mounted) return;
    setState(() => _settings = s);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Активная ИИ: ${p.label}')));
  }

  /// Обрабатывает выбор в диалоге смены ИИ.
  /// Возвращает true, если провайдер сменён и запрос нужно повторить.
  Future<bool> _applyChoice(ProviderChoice? choice) async {
    switch (choice) {
      case SwitchToProvider(:final provider):
        await _switchProvider(provider);
        return mounted;
      case OpenAiSettings():
        await _openSettings();
        return false;
      case null:
        return false;
    }
  }

  Future<void> _analyze() async {
    // Фото + текстовая модель — мягко предлагаем Vision-модель.
    if (_hasPhotos && !_settings.provider.vision) {
      final choice = await showVisionRequiredDialog(
        context,
        current: _settings.provider,
        alternatives: [
          for (final p in AiProvider.values)
            if (p.vision && SettingsStore.canUse(_settings, p)) p,
        ],
      );
      if (!await _applyChoice(choice) || !_settings.provider.vision) return;
    }

    final apiKey = SettingsStore.effectiveKey(_settings);
    // Запрос может идти без ключа, если настроен прокси-воркер
    // (DEFAULT_PROXY_URL) — AiService сам выберет ProxyService.
    if (apiKey.isEmpty && !SettingsStore.useProxy(_settings)) {
      setState(() =>
          _error = 'Не задан API-ключ. Откройте настройки и введите ключ.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _status = _statusSteps.first;
    });
    _startStatusRotation();
    GeminiException? switchable;
    try {
      final result = await AiService.analyze(
        settings: _settings,
        lectureText: _sourceText,
        sourceName: _sourceName,
        quizCount: _quizCount,
        images: List.of(_images),
        googleSearch: _googleSearch,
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
          builder: (_) => CardsScreen(lecture: saved, settings: _settings)));
    } on GeminiException catch (e) {
      if (e.isRateLimit || e.isUnavailable) switchable = e;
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

    // HTTP 429 / RATE_LIMIT: предлагаем другую ИИ и повторяем запрос.
    if (switchable == null || !mounted) return;
    final alternatives = AiService.alternativesFor(_settings, switchable);
    if (alternatives.isEmpty) return;
    final choice = await showProviderSwitchDialog(
      context,
      current: _settings.provider,
      alternatives: alternatives,
      details: switchable.message,
      unavailable: switchable.isUnavailable,
      needsVision: _hasPhotos,
    );
    if (await _applyChoice(choice)) await _analyze();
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
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
        return Icons.image_outlined;
      default:
        return Icons.description_outlined;
    }
  }

  Widget _photoTile(int index, ThemeData theme) {
    final img = _images[index];
    final bytes = img.imageBytes;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text('${index + 1}',
                style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: bytes != null
                ? Image.memory(bytes, width: 40, height: 40, fit: BoxFit.cover)
                : Container(
                    width: 40,
                    height: 40,
                    color: theme.colorScheme.outlineVariant
                        .withValues(alpha: 0.3)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(img.fileName ?? 'Фото ${index + 1}',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis),
                Text('стр. ${index + 1} · ${_fmtSize(img.fileSize)}',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.hintColor)),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.arrow_upward, size: 18),
            visualDensity: VisualDensity.compact,
            onPressed: index == 0 ? null : () => _movePhoto(index, -1),
          ),
          IconButton(
            icon: const Icon(Icons.arrow_downward, size: 18),
            visualDensity: VisualDensity.compact,
            onPressed:
                index == _images.length - 1 ? null : () => _movePhoto(index, 1),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 18),
            visualDensity: VisualDensity.compact,
            onPressed: () => _removePhoto(index),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Новая лекция')),
      body: SafeArea(
          child: ListView(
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
                    label: const Text('Выбрать файл или фото (.txt, .pdf, '
                        '.docx, .jpg, .png, .webp)'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      side: BorderSide(color: theme.colorScheme.outlineVariant),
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
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_fileName!,
                                  style: theme.textTheme.bodyMedium
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                  overflow: TextOverflow.ellipsis),
                              Text(
                                [
                                  if (_fileExt != null) _fileExt!.toUpperCase(),
                                  _fmtSize(_fileSize),
                                  if (_pickedText != null)
                                    '${_pickedText!.length} символов',
                                ].where((s) => s.isNotEmpty).join(' · '),
                                style: theme.textTheme.bodySmall
                                    ?.copyWith(color: theme.hintColor),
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
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: Colors.orange.shade700),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          // --- Фото страниц лекции ---
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.photo_library_outlined,
                          size: 18, color: theme.colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('Фото страниц лекции',
                            style: theme.textTheme.titleSmall),
                      ),
                      if (_images.isNotEmpty)
                        Text('${_images.length} стр.',
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: theme.hintColor)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_images.isEmpty)
                    OutlinedButton.icon(
                      onPressed: _loading ? null : _addPhotos,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: const Text('Выбрать фото (.jpg, .png, .webp — '
                          'можно несколько)'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        side:
                            BorderSide(color: theme.colorScheme.outlineVariant),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    )
                  else ...[
                    for (var i = 0; i < _images.length; i++)
                      _photoTile(i, theme),
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed: _loading ? null : _addPhotos,
                      icon: const Icon(Icons.add),
                      label: const Text('Добавить ещё фото'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        side:
                            BorderSide(color: theme.colorScheme.outlineVariant),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline,
                            size: 14, color: theme.hintColor),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Распознавание с фото может работать неточно '
                            '(особенно для рукописного текста) — '
                            'рекомендуем проверять термины и формулы.',
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: theme.hintColor),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          // --- Ручной ввод ---
          Text('или вставьте текст вручную',
              style:
                  theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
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
          // --- Сверка фактов с интернетом (только Gemini) ---
          if (_settings.provider == AiProvider.gemini)
            Card(
              child: SwitchListTile(
                value: _googleSearch,
                onChanged: _loading
                    ? null
                    : (v) {
                        setState(() {
                          _googleSearch = v;
                          _settings = _settings.copyWith(googleSearch: v);
                        });
                        unawaited(SettingsStore().save(_settings));
                      },
                secondary: Icon(Icons.travel_explore_outlined,
                    color: theme.colorScheme.primary),
                title: const Text('Сверять факты с интернетом '
                    '(Google Search)'),
                subtitle: const Text(
                    'Gemini проверит термины, даты и формулы через поиск. '
                    'Если лимит не позволяет — повторит без сверки.'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              ),
            ),
          if (_settings.provider == AiProvider.gemini)
            const SizedBox(height: 20),
          // --- Выбор числа вопросов ---
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Вопросов в тесте', style: theme.textTheme.titleSmall),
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
                      child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(_status, style: theme.textTheme.bodyMedium),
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
                            style: TextStyle(color: Colors.red.shade700)),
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
      )),
    );
  }
}
