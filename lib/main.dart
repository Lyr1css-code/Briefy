import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'storage.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LectureTutorApp());
}

class LectureTutorApp extends StatefulWidget {
  const LectureTutorApp({super.key});

  @override
  State<LectureTutorApp> createState() => _LectureTutorAppState();
}

class _LectureTutorAppState extends State<LectureTutorApp> {
  final _settingsStore = SettingsStore();
  late Future<AppSettings> _settingsFuture;

  @override
  void initState() {
    super.initState();
    _settingsFuture = _settingsStore.load();
  }

  Future<void> _reloadSettings() async {
    setState(() {
      _settingsFuture = _settingsStore.load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppSettings>(
      future: _settingsFuture,
      builder: (context, snap) {
        final settings = snap.data ??
            const AppSettings(
                apiKey: '', model: SettingsStore.defaultModel, darkTheme: false);
        return MaterialApp(
          title: 'Lecture Tutor',
          debugShowCheckedModeBanner: false,
          themeMode: settings.darkTheme ? ThemeMode.dark : ThemeMode.light,
          theme: _buildTheme(Brightness.light),
          darkTheme: _buildTheme(Brightness.dark),
          home: HomeScreen(
            settings: settings,
            onOpenSettings: () async {
              await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => SettingsScreen(
                      settings: settings,
                      onChanged: _reloadSettings)));
              _reloadSettings();
            },
          ),
        );
      },
    );
  }

  ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF5B7C99),
      brightness: brightness,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor:
          isDark ? const Color(0xFF14181D) : const Color(0xFFF7F8FA),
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
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
      dividerTheme: DividerThemeData(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06),
      ),
    );
  }
}
