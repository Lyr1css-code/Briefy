import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'storage.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BriefyApp());
}

class BriefyApp extends StatefulWidget {
  const BriefyApp({super.key});

  @override
  State<BriefyApp> createState() => _BriefyAppState();
}

class _BriefyAppState extends State<BriefyApp> {
  final _settingsStore = SettingsStore();
  final _navKey = GlobalKey<NavigatorState>();
  late Future<AppSettings> _settingsFuture;

  @override
  void initState() {
    super.initState();
    _settingsFuture = _settingsStore.load();
    SettingsStore.revision.addListener(_reloadSettings);
  }

  @override
  void dispose() {
    SettingsStore.revision.removeListener(_reloadSettings);
    super.dispose();
  }

  Future<void> _reloadSettings() async {
    if (!mounted) return;
    setState(() {
      _settingsFuture = _settingsStore.load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppSettings>(
      future: _settingsFuture,
      builder: (context, snap) {
        final settings = snap.data ?? const AppSettings();
        final themeMode = switch (settings.theme) {
          ThemeChoice.system => ThemeMode.system,
          ThemeChoice.light => ThemeMode.light,
          ThemeChoice.dark => ThemeMode.dark,
        };
        final textScale = switch (settings.fontScale) {
          FontScale.compact => 0.9,
          FontScale.normal => 1.0,
          FontScale.large => 1.15,
        };
        return MaterialApp(
          title: 'Briefy',
          navigatorKey: _navKey,
          debugShowCheckedModeBanner: false,
          themeMode: themeMode,
          theme: _buildTheme(Brightness.light),
          darkTheme: _buildTheme(Brightness.dark),
          builder: (context, child) {
            return MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: HomeScreen(
            settings: settings,
            onOpenSettings: () async {
              try {
                final nav = _navKey.currentState;
                if (nav == null) return;
                await nav.push(MaterialPageRoute(
                    builder: (_) => SettingsScreen(
                        settings: settings, onChanged: _reloadSettings)));
                _reloadSettings();
              } catch (e) {
                final ctx = _navKey.currentContext;
                if (ctx != null && ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                      content: Text('Не удалось открыть настройки: $e')));
                }
              }
            },
          ),
        );
      },
    );
  }

  ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF6C5CE7),
      brightness: brightness,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor:
          isDark ? const Color(0xFF12141B) : const Color(0xFFF6F7FC),
      cardTheme: CardThemeData(
        elevation: 0,
        color: isDark ? const Color(0xFF1E242B) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.black.withValues(alpha: 0.05),
          ),
        ),
        margin: EdgeInsets.zero,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      snackBarTheme:
          const SnackBarThemeData(behavior: SnackBarBehavior.floating),
      dividerTheme: DividerThemeData(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06),
      ),
    );
  }
}
