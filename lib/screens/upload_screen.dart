import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/file_parser.dart';
import '../services/gemini.dart';
import '../storage.dart';
import 'cards_screen.dart';

class UploadScreen extends StatefulWidget {
  final AppSettings settings;

  const UploadScreen({super.key, required this.settings});

  @override
  State<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends State<UploadScreen> {
  final _textController = TextEditingController();
  String? _fileName;
  String? _pickedText;
  int _quizCount = 10;
  bool _loading = false;
  String _status = '';
  String? _error;
  bool _truncated = false;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  String get _manualText => _textController.text.trim();
  String get _sourceName =>
      _fileName ?? (_manualText.isNotEmpty ? 'Вставленный текст' : '');
  String get _sourceText => (_pickedText ?? _manualText);

  bool get _canAnalyze =>
      !_loading && _sourceText.isNotEmpty && _sourceName.isNotEmpty;

  Future<void> _pickFile() async {
    setState(() {
      _error = null;
      _status = 'Читаю файл...';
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
          'Не задан Gemini API Key. Откройте настройки и введите ключ.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _status = 'Отправляю материал в Gemini...';
    });
    try {
      final result = await GeminiService.analyze(
        apiKey: apiKey,
        model: widget.settings.model,
        lectureText: _sourceText,
        sourceName: _sourceName,
        quizCount: _quizCount,
      );
      if (!mounted) return;
      final saved = SavedLecture(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        title: result.title.isNotEmpty ? result.title : _sourceName,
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
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Новая лекция')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          OutlinedButton.icon(
            onPressed: _loading ? null : _pickFile,
            icon: const Icon(Icons.upload_file_outlined),
            label: const Text('Выбрать файл (.txt, .pdf, .docx)'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              side: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
          ),
          if (_fileName != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.description_outlined,
                    size: 18, color: Theme.of(context).hintColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$_fileName · ${_pickedText!.length} символов',
                    style: Theme.of(context).textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => setState(() {
                    _pickedText = null;
                    _fileName = null;
                    _truncated = false;
                  }),
                ),
              ],
            ),
            if (_truncated)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Текст обрезан до $maxTextLength символов — этого хватит '
                  'для качественного разбора.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.orange.shade700),
                ),
              ),
          ],
          const SizedBox(height: 20),
          Text('или вставьте текст вручную',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Theme.of(context).hintColor)),
          const SizedBox(height: 8),
          TextField(
            controller: _textController,
            maxLines: 10,
            minLines: 6,
            enabled: !_loading,
            decoration: InputDecoration(
              hintText:
                  'Вставьте сюда текст лекции, конспекта или методички...',
              filled: true,
              fillColor: Theme.of(context).cardTheme.color,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 20),
          Text('Вопросов в тесте',
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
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
          const SizedBox(height: 20),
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
                    child: Text(_status,
                        style: Theme.of(context).textTheme.bodyMedium),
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
      ),
    );
  }
}
