import 'package:material_ui/material_ui.dart';

import 'screens/home_shell.dart';
import 'state/roster_controller.dart';
import 'theme/app_theme.dart';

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
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return MaterialApp(
          title: '飛行班表小幫手',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(_controller.themeStyle),
          home: HomeShell(controller: _controller),
        );
      },
    );
  }
}
