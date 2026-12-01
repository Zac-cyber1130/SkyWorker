import 'package:material_ui/material_ui.dart';

import 'screens/home_shell.dart';
import 'state/roster_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FlightRosterSyncApp());
}

class FlightRosterSyncApp extends StatefulWidget {
  final RosterController? controller;

  const FlightRosterSyncApp({
    super.key,
    this.controller,
  });

  @override
  State<FlightRosterSyncApp> createState() => _FlightRosterSyncAppState();
}

class _FlightRosterSyncAppState extends State<FlightRosterSyncApp> {
  late final RosterController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? RosterController();
    if (_controller.isLoading) {
      _controller.initialize();
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0F2942),
      secondary: const Color(0xFFC89B3C),
      brightness: Brightness.light,
    );

    return MaterialApp(
      title: '飛行班表小幫手',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        scaffoldBackgroundColor: const Color(0xFFF4F7FA),
        appBarTheme: AppBarTheme(
          centerTitle: false,
          backgroundColor: colorScheme.surface,
          foregroundColor: colorScheme.onSurface,
          elevation: 0,
          scrolledUnderElevation: 1,
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: colorScheme.surface,
          indicatorColor: colorScheme.primaryContainer,
        ),
      ),
      home: HomeShell(controller: _controller),
    );
  }
}
