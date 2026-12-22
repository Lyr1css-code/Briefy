import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/update_flow.dart';
import '../storage.dart';
import '../widgets/provider_dialogs.dart';

class SettingsScreen extends StatefulWidget {
  final AppSettings settings;
  final VoidCallback onChanged;

  const SettingsScreen(
      {super.key, required this.settings, required this.onChanged});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _store = SettingsStore();
  late final TextEditingController _keyController;
  late final TextEditingController _modelController;
  late final TextEditingController _baseUrlController;
  late bool _obscureKey;
  bool _saving = false;
  late final Future<PackageInfo?> _pkgInfo;

  late AppSettings _s;

  @override
  void initState() {
    super.initState();
    _s = widget.settings;
    _pkgInfo = kIsWeb ? Future.value(null) : PackageInfo.fromPlatform();
    _keyController = TextEditingController(text: _s.apiKey);
    _modelController = TextEditingController(text: _s.model);
    _baseUrlController = TextEditingController(text: _s.baseUrl);
    _obscureKey = true;
  }

  @override
  void dispose() {
    _keyController.dispose();
    _modelController.dispose();
    _baseUrlController.dispose();
    super.dispose();
  }

  Future<void> _persist(AppSettings s) async {
    setState(() {
      _saving = true;
      _s = s;
    });
    await _store.save(s);
    widget.onChanged();
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _saveTextFields() async {
    await _persist(_s.withProviderConfig(
      _s.provider,
      apiKey: _keyController.text.trim(),
      baseUrl: _baseUrlController.text.trim(),
      model: _modelController.text.trim(),
    ));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Настройки сохранены')));
    }
  }

  Future<void> _confirmClearHistory() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить все лекции?'),
        content: const Text(
            'Вся история разобранных лекций и результаты тестов будут '
            'удалены безвозвратно.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Удалить')),
        ],
      ),
    );
    if (ok == true) {
      await HistoryStore().clearAll();
      widget.onChanged();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('История очищена')));
      }
    }
  }

  /// Смена активной ИИ: поля ключа/модели/Base URL — свои у каждой.
  Future<void> _selectProvider(AiProvider p) async {
    if (p == _s.provider) return;
    await _persist(_s.copyWith(provider: p));
    _keyController.text = _s.apiKeyFor(p);
    _modelController.text = _s.modelFor(p);
    _baseUrlController.text = _s.baseUrlFor(p);
  }

  String get _modelHint => switch (_s.provider) {
        AiProvider.gemini => 'Например: gemini-2.5-flash, '
            'gemini-2.5-flash-lite, gemini-2.0-flash',
        AiProvider.groq => 'Например: llama-3.3-70b-versatile, '
            'llama-3.1-8b-instant',
      };

  String get _keyHint => switch (_s.provider) {
        AiProvider.gemini => 'AIza...',
        AiProvider.groq => 'gsk_...',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isGemini = _s.provider == AiProvider.gemini;

    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: SafeArea(
          child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          // ---------- ИИ-модель ----------
          const _SectionTitle('ИИ-модель'),
          const SizedBox(height: 8),
          Card(
            child: RadioGroup<AiProvider>(
              groupValue: _s.provider,
              onChanged: (v) {
                if (v != null) _selectProvider(v);
              },
              child: Column(
                children: [
                  for (final p in AiProvider.values)
                    RadioListTile<AiProvider>(
                      key: ValueKey('provider-${p.id}'),
                      value: p,
                      title: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [Text(p.label), CapabilityBadge(p)],
                      ),
                      subtitle: Text(p.description,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: theme.hintColor)),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Если лимиты выбранной ИИ закончатся, Briefy предложит '
            'переключиться на другую и повторит запрос.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
          ),
          const SizedBox(height: 20),

          // ---------- API Key ----------
          const _SectionTitle('Свой API Key (необязательно)'),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _keyController,
                    obscureText: _obscureKey,
                    decoration: InputDecoration(
                      labelText: '${_s.provider.label} API Key',
                      hintText: _keyHint,
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(_obscureKey
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined),
                        onPressed: () =>
                            setState(() => _obscureKey = !_obscureKey),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        SettingsStore.usesBuiltInKey(_s)
                            ? Icons.key_outlined
                            : Icons.key,
                        size: 16,
                        color: theme.hintColor,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          SettingsStore.keyStatus(_s),
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: theme.hintColor),
                        ),
                      ),
                    ],
                  ),
                  if (SettingsStore.useProxy(_s))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Прокси: https://your-proxy.workers.dev',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.hintColor),
                      ),
                    ),
                  if (SettingsStore.builtInKeyFor(_s.provider).isNotEmpty) ...[
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () {
                        _keyController.clear();
                        _saveTextFields();
                      },
                      icon: const Icon(Icons.restart_alt, size: 18),
                      label: const Text('Сбросить на встроенный'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // ---------- Модель ----------
          const _SectionTitle('Модель'),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _modelController,
                    decoration: InputDecoration(
                      labelText: 'Название модели',
                      hintText: _modelHint,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Если оставить пустым — будет использована модель '
                    'по умолчанию: ${SettingsStore.defaultModelFor(_s.provider)}',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.hintColor),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // ---------- Base URL (только OpenAI-совместимый) ----------
          if (!isGemini) ...[
            const _SectionTitle('Base URL'),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _baseUrlController,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        labelText: 'Base URL',
                        hintText: _s.provider.defaultBaseUrl,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Если оставить пустым — '
                      '${SettingsStore.defaultBaseUrlFor(_s.provider)}. '
                      'Применяется только вместе со своим ключом.',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.hintColor),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
          ],

          FilledButton(
            onPressed: _saving ? null : _saveTextFields,
            child: Text(_saving ? 'Сохраняю...' : 'Сохранить ключ и модель'),
          ),
          const SizedBox(height: 24),

          // ---------- Тема ----------
          const _SectionTitle('Тема'),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SegmentedButton<ThemeChoice>(
                segments: const [
                  ButtonSegment(
                      value: ThemeChoice.system,
                      label: Text('Системная'),
                      icon: Icon(Icons.settings_brightness, size: 18)),
                  ButtonSegment(
                      value: ThemeChoice.light,
                      label: Text('Светлая'),
                      icon: Icon(Icons.light_mode_outlined, size: 18)),
                  ButtonSegment(
                      value: ThemeChoice.dark,
                      label: Text('Тёмная'),
                      icon: Icon(Icons.dark_mode_outlined, size: 18)),
                ],
                selected: {_s.theme},
                onSelectionChanged: (v) =>
                    _persist(_s.copyWith(theme: v.first)),
              ),
            ),
          ),
          const SizedBox(height: 20),

          // ---------- Стиль объяснения ----------
          const _SectionTitle('Стиль объяснения'),
          const SizedBox(height: 8),
          Card(
            child: RadioGroup<ExplainStyle>(
              groupValue: _s.explainStyle,
              onChanged: (v) {
                if (v != null) {
                  _persist(_s.copyWith(explainStyle: v));
                }
              },
              child: Column(
                children: [
                  for (final (style, title, sub) in [
                    (
                      ExplainStyle.simple,
                      'Просто и с аналогиями',
                      'Живые примеры и бытовые сравнения'
                    ),
                    (
                      ExplainStyle.brief,
                      'Кратко по фактам',
                      'Только суть, без воды'
                    ),
                    (
                      ExplainStyle.exam,
                      'Подробно для экзамена',
                      'Точные формулировки и нюансы'
                    ),
                  ])
                    RadioListTile<ExplainStyle>(
                      title: Text(title),
                      subtitle: Text(sub,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: theme.hintColor)),
                      value: style,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // ---------- Размер шрифта ----------
          const _SectionTitle('Размер шрифта карточек'),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SegmentedButton<FontScale>(
                segments: const [
                  ButtonSegment(
                      value: FontScale.compact,
                      label: Text('Компактный'),
                      icon: Icon(Icons.text_decrease, size: 18)),
                  ButtonSegment(
                      value: FontScale.normal,
                      label: Text('Обычный'),
                      icon: Icon(Icons.text_fields, size: 18)),
                  ButtonSegment(
                      value: FontScale.large,
                      label: Text('Крупный'),
                      icon: Icon(Icons.text_increase, size: 18)),
                ],
                selected: {_s.fontScale},
                onSelectionChanged: (v) =>
                    _persist(_s.copyWith(fontScale: v.first)),
              ),
            ),
          ),
          const SizedBox(height: 24),

          // ---------- Данные ----------
          const _SectionTitle('Данные'),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: Icon(Icons.delete_outline, color: Colors.red.shade400),
              title: Text('Удалить все лекции',
                  style: TextStyle(color: Colors.red.shade400)),
              subtitle: const Text('Очистить историю и результаты тестов'),
              onTap: _confirmClearHistory,
            ),
          ),
          const SizedBox(height: 24),

          // ---------- О приложении ----------
          const _SectionTitle('О приложении'),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                FutureBuilder<PackageInfo?>(
                  future: _pkgInfo,
                  builder: (context, snap) {
                    final v = snap.hasData && snap.data != null
                        ? '${snap.data!.version} (${snap.data!.buildNumber})'
                        : kIsWeb
                            ? 'веб'
                            : '…';
                    return ListTile(
                      leading: const Icon(Icons.info_outline),
                      title: const Text('Briefy'),
                      subtitle: Text('Версия $v'),
                    );
                  },
                ),
                if (!kIsWeb) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.system_update_alt),
                    title: const Text('Проверить обновления'),
                    subtitle: const Text('Скачивание и установка нового APK'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => runUpdateCheck(context),
                  ),
                ],
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.favorite_outline,
                              color: theme.colorScheme.primary),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Поддержать проект',
                                    style: theme.textTheme.titleMedium),
                                const SizedBox(height: 2),
                                Text(
                                  'Briefy бесплатный. Если приложение помогает '
                                  'в учёбе — можно поддержать развитие',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                      color:
                                          theme.colorScheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: () => _openDonateLink(context),
                              icon: const Icon(Icons.open_in_new, size: 18),
                              label: const Text(
                                'Поддержать',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Скопировать ссылку',
                            icon: const Icon(Icons.copy_outlined, size: 20),
                            onPressed: () => _copyDonateLink(context),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      )),
    );
  }
}

const _donateUrl = 'https://pay.cloudtips.ru/p/425e1fd8';

Future<void> _openDonateLink(BuildContext context) async {
  var opened = false;
  try {
    opened = await launchUrl(Uri.parse(_donateUrl),
        mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    await _copyDonateLink(context,
        message: 'Не удалось открыть браузер — ссылка скопирована');
  }
}

Future<void> _copyDonateLink(BuildContext context,
    {String message = 'Ссылка скопирована'}) async {
  await Clipboard.setData(const ClipboardData(text: _donateUrl));
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(text,
        style: Theme.of(context)
            .textTheme
            .titleMedium
            ?.copyWith(fontWeight: FontWeight.w700));
  }
}
