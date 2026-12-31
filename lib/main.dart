import 'package:material_ui/material_ui.dart';

import 'core/api_client.dart';
import 'core/app_settings.dart';
import 'core/formatters.dart';
import 'screens/coinvid_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/profit_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/vn169_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await AppSettings.load();
  runApp(PepperApp(initialSettings: settings));
}

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.green,
    brightness: Brightness.dark,
  ).copyWith(
    primary: AppColors.green,
    onPrimary: const Color(0xFF04231A),
    secondary: AppColors.teal,
    error: AppColors.red,
    surface: AppColors.bg,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bg,
    dividerColor: AppColors.border,
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: AppColors.green,
      selectionColor: Color(0x552ECC8F),
    ),
    snackBarTheme: const SnackBarThemeData(
      contentTextStyle: TextStyle(color: Colors.white, fontSize: 13),
    ),
  );
}

class PepperApp extends StatefulWidget {
  final AppSettings initialSettings;

  const PepperApp({super.key, required this.initialSettings});

  @override
  State<PepperApp> createState() => _PepperAppState();
}

class _PepperAppState extends State<PepperApp> {
  late AppSettings _settings;

  @override
  void initState() {
    super.initState();
    _settings = widget.initialSettings;
  }

  void _applySettings(AppSettings s) {
    setState(() => _settings = s);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pepper Bots',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: HomeShell(
        settings: _settings,
        onSettingsChanged: _applySettings,
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  final AppSettings settings;
  final ValueChanged<AppSettings> onSettingsChanged;

  const HomeShell({
    super.key,
    required this.settings,
    required this.onSettingsChanged,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  void _openTab(int i) {
    if (!mounted) return;
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    final apiKey = '${s.baseUrl}|${s.token}|${s.refreshSec}';
    final api = ApiClient(baseUrl: s.baseUrl, token: s.token);

    final screens = <Widget>[
      DashboardScreen(
        key: ValueKey('dash-$apiKey'),
        api: api,
        settings: s,
        onOpenTab: _openTab,
      ),
      CoinVidScreen(
        key: ValueKey('coinvid-$apiKey'),
        api: api,
        settings: s,
      ),
      Vn169Screen(
        key: ValueKey('vn169-$apiKey'),
        api: api,
        settings: s,
      ),
      ProfitScreen(
        key: ValueKey('profit-$apiKey'),
        api: api,
        settings: s,
      ),
      SettingsScreen(
        key: ValueKey('settings-$apiKey'),
        settings: s,
        onSettingsChanged: widget.onSettingsChanged,
      ),
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(index: _index, children: screens),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _openTab,
        backgroundColor: const Color(0xFF10161D),
        indicatorColor: AppColors.green.withValues(alpha: 0.18),
        surfaceTintColor: Colors.transparent,
        height: 66,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard_rounded, color: AppColors.green),
            label: 'Tổng quan',
          ),
          NavigationDestination(
            icon: Icon(Icons.sports_esports_outlined),
            selectedIcon: Icon(Icons.sports_esports_rounded, color: AppColors.green),
            label: 'CoinVid',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights_rounded, color: AppColors.green),
            label: 'VN169',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month_rounded, color: AppColors.green),
            label: 'Lợi nhuận',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune_rounded, color: AppColors.green),
            label: 'Cài đặt',
          ),
        ],
      ),
    );
  }
}
