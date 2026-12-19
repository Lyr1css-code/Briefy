import 'package:material_ui/material_ui.dart';

import '../storage.dart';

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
  late bool _dark;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _keyController = TextEditingController(text: widget.settings.apiKey);
    _modelController = TextEditingController(text: widget.settings.model);
    _dark = widget.settings.darkTheme;
  }

  @override
  void dispose() {
    _keyController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final s = AppSettings(
      apiKey: _keyController.text.trim(),
      model: _modelController.text.trim().isEmpty
          ? SettingsStore.defaultModel
          : _modelController.text.trim(),
      darkTheme: _dark,
    );
    await _store.save(s);
    widget.onChanged();
    if (mounted) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Настройки сохранены')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasDefaultKey = SettingsStore.defaultApiKey.isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Text('Gemini API',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _keyController,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'API Key',
                      hintText: 'AIza...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    hasDefaultKey
                        ? 'Ключ встроен в сборку (--dart-define). '
                            'Поле выше позволяет его переопределить.'
                        : 'Ключ не встроен в сборку. Получите бесплатный '
                            'ключ на aistudio.google.com и вставьте его сюда.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.hintColor),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text('Модель',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _modelController,
                    decoration: const InputDecoration(
                      labelText: 'Название модели',
                      hintText: 'gemini-2.5-flash',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Например: gemini-2.5-flash, gemini-2.5-flash-lite, '
                    'gemini-2.0-flash. Список моделей: '
                    'aistudio.google.com/apikey',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.hintColor),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Card(
            child: SwitchListTile(
              title: const Text('Тёмная тема'),
              subtitle: Text(
                _dark ? 'Включена' : 'Выключена',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.hintColor),
              ),
              value: _dark,
              onChanged: (v) => setState(() => _dark = v),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Сохраняю...' : 'Сохранить'),
          ),
        ],
      ),
    );
  }
}
